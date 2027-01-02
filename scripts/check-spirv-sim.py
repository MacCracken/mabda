#!/usr/bin/env python3
"""check-spirv-sim.py — run what the two native SPIR-V compilers make, without a card.

build/spirv_batch (programs/diagnostics/spirv_batch.cyr) compiles the kernels for native AMD (GFX9)
and native NVIDIA (SM75); scripts/spirv_sim/ runs both programs on simulated hardware and compares
every word of memory with the right answer:

  corpus    tests/spirv/control_flow/: each kernel's `; want:` line, 64 lanes, and the exact code of
            each `; refuse:` one. Nothing but the lanes' own words may have changed, and no word may hang on
            what SPIR-V leaves open: the integer that a NaN, an infinity or a number that does not fit becomes.
  random    structured kernels from fixed seeds (spirv_sim/kernels.py) against a run of the same
            program by SPIR-V's rules, for two workgroups of eight invocations. A refusal is right only
            with a code of REFUSED below, and only few may be refused.
  glsl      random GLSL (spirv_sim/glsl.py) as glslang writes it and after spirv-opt -O, the same way
  group     random GLSL with Workgroup memory and barriers, groups of 8 to 192 invocations

The simulators also fail a program for what a card forgives now and then: a load read before it has
arrived, a register nobody wrote, an empty EXEC (see the head of gfx9.py and sm75.py). They know what we
believe about the hardware: they find wrong code, not a wrong belief. That is what the card gates
(make test-native-spirv-control-flow-e2e, make test-nvidia-spirv-compute-e2e) are for, and a wrong loop
can hang a GPU, so this check comes first.

GFX9 needs llvm-mc (LLVM), the corpus spirv-as and spirv-val, the GLSL glslangValidator and spirv-opt.
Where one is missing, what needs it is reported SKIPPED with the tool's name; with --require-tools (CI) it fails.

USAGE
    scripts/check-spirv-sim.py                the whole check (make check-spirv-sim)
    scripts/check-spirv-sim.py --write DIR    the corpus' programs as files, DIR/<kernel>.sass and .gfx9: what
                                              scripts/disasm-sass.sh DIR/*.sass reads on a machine with nvdisasm
    scripts/check-spirv-sim.py --self-test    break a few programs and see that each is caught
    scripts/check-spirv-sim.py --only corpus|random|glsl|group  --seeds LO:HI  --jobs N  --batch FILE
"""
import argparse
import collections
import functools
import importlib.util
import multiprocessing
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(ROOT, "scripts", "spirv_sim"))
import gfx9  # noqa: E402
import glsl  # noqa: E402
import kernels  # noqa: E402
import sm75  # noqa: E402
from spv import Hazard, Mem, b2d, b2f, d2b, f2b, open_answers, set_flush  # noqa: E402

TARGETS = ("gfx9", "sm75")
SEEDS = {"random": (0, 600), "glsl": (0, 300), "group": (0, 200)}          # what `make check-spirv-sim` runs
CHUNK = 50                # kernels compiled and disassembled at once
VALIDATE = 10             # every so many of them goes through spirv-val, so the generator writes real SPIR-V
# What the random kernels may hold, and the codes a compiler may refuse one with.
SHAPES = {"p_vector": .35, "p_unary": .2, "p_agg": .1, "p_var": .15, "p_bool": .35, "p_reorder": .3, "p_dead": .2,
          "p_escape": .4, "p_inverted": .3, "p_shared_merge": .35, "p_return": .12, "p_switch": .1}
REFUSED = {
    "gfx9": ("RA_ERR_VGPR_OVERFLOW", "RA_ERR_SGPR_OVERFLOW", "MIR_ERR_CAP_EXCEEDED", "MIR_ERR_ID_OOR",
             "CMP_ERR_TABLE"),
    "sm75": ("SM75_ERR_REG_OVERFLOW", "MIR_ERR_CAP_EXCEEDED", "MIR_ERR_ID_OOR", "CMP_ERR_TABLE"),
}
MAX_REFUSED = 0.01        # of the random kernels
MAX_IDS = 256             # the modules the compilers take; glslang's own output passes it soon


def error_names():
    """{code: name} of every error constant of the compilers."""
    out = {}
    for name in sorted(os.listdir(os.path.join(ROOT, "src"))):
        text = open(os.path.join(ROOT, "src", name)).read()
        for m in re.finditer(r"^const ((?:MIR|LOWER|CMP|GISEL|RA|WC|ABI|SM75|SPIRV)_ERR_\w+)\s*=\s*(\d+);", text, re.M):
            out[int(m.group(2))] = m.group(1)
    return out


class Compiled:
    """One module's result for one target."""

    def __init__(self, rc, code, four):
        self.rc, self.code, self.four, self.program = rc, code, four, None


def compile_all(batch, modules):
    """[{target: Compiled}] for each module (a list of words). GFX9 code comes disassembled."""
    with tempfile.TemporaryDirectory() as td:
        src, out = os.path.join(td, "in"), os.path.join(td, "out")
        with open(src, "wb") as f:
            f.write(struct.pack("<I", len(modules)))
            for w in modules:
                f.write(struct.pack("<I%dI" % len(w), 4 * len(w), *w))
        rc = subprocess.run([batch, src, out]).returncode
        if rc != 0:
            raise SystemExit("check-spirv-sim: %s exited with %d" % (batch, rc))
        data = open(out, "rb").read()
    p, results = 0, []
    for _ in modules:
        one = {}
        for target in TARGETS:
            rc, n, *four = struct.unpack_from("<iI4I", data, p)
            one[target] = Compiled(rc, data[p + 24:p + 24 + n], four)
            p += 24 + n
        results.append(one)
    if shutil.which("llvm-mc"):
        good = [r["gfx9"] for r in results if r["gfx9"].rc == 0]
        table = gfx9.disassemble(b"".join(c.code for c in good)) if good else {}
        at = 0
        for c in good:          # every program's own offsets, out of the one disassembly
            c.program = {}
            pc = 0
            while pc < len(c.code):
                c.program[pc] = table[at + pc]
                pc += table[at + pc][1]
            at += len(c.code)
    return results


def execute(target, compiled, mem, local_size, wgid, seed):
    """Run one workgroup over `mem`; raises Hazard."""
    if target == "gfx9":
        rsrc1, rsrc2, user, _ = compiled.four
        gfx9.run_group(compiled.program, (rsrc1, rsrc2, user), mem, local_size, wgid, seed)
    else:
        regs, _, shared, bars = compiled.four
        sm75.run_group(compiled.code, (regs, shared, bars), mem, local_size, wgid, seed)


def differences(want, got, n=3):
    """The first n words that differ: (binding, byte): got / want. '' when memory is the same."""
    keys = sorted(k for k in set(want.d) | set(got.d) if want.d.get(k) != got.d.get(k))
    show = ["%d+%d: %s, not %s" % (*k, *("unset" if m.d.get(k) is None else "0x%X" % m.d[k] for m in (got, want)))
            for k in keys[:n]]
    return "%d words wrong, %s" % (len(keys), "; ".join(show)) if keys else ""


# ---- the corpus -------------------------------------------------------------------------------
@functools.lru_cache(maxsize=None)
def fixtures():
    spec = importlib.util.spec_from_file_location("fixtures", os.path.join(ROOT, "scripts", "gen-spirv-cf-fixtures.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def corpus_memory(untouched):
    mem = Mem()
    for i in range(fixtures().SEED_WORDS):
        mem.wr(0, 4 * i, i)
        mem.wr(1, 4 * i, untouched)
    return mem


def run_corpus_kernel(job):
    """'' when the lanes are right, else what is wrong."""
    target, compiled, size, lanes, untouched = job
    want = corpus_memory(untouched)
    for i, x in enumerate(lanes):
        want.wr(1, 4 * i, x)

    def run(instead):
        """What is wrong, and how many conversions SPIR-V left open, when those give `instead`."""
        mem, wrong = corpus_memory(untouched), ""
        open_answers(instead)
        try:
            execute(target, compiled, mem, size, (0, 0, 0), 1)
        except Hazard as e:
            wrong = str(e)
        return wrong or differences(want, mem), open_answers()
    wrong, asked = run(None)
    if wrong or asked == 0:
        return wrong
    # A NaN, an infinity or a number that does not fit became an integer: the kernel may not store what that gave.
    wrong, _ = run(0x5AFE5AFE)
    return wrong and "it asks for an integer that SPIR-V leaves open, %s" % wrong


def check_corpus(batch, targets, pool):
    fx, names = fixtures(), error_names()
    found, words, nv = fx.collect()
    results = compile_all(batch, [words[name] for name, *_ in found])
    jobs, who, bad, refused = [], [], [], 0
    for (name, _, _, meta), one in zip(found, results):
        for target in targets:
            kind, value = (nv.get(name) or meta) if target == "sm75" else meta
            rc = one[target].rc
            if kind == "refuse":
                refused += 1
                if names.get(-rc) != value:
                    bad.append("%s on %s: %s, not %s" % (name, target, names.get(-rc, "compiled"), value))
            elif rc != 0:
                bad.append("%s on %s: refused with %s" % (name, target, names.get(-rc, rc)))
            else:
                size = fx.size_of(words[name])
                jobs.append((target, one[target], size, fx.lanes(value, size), fx.D))
                who.append("%s on %s" % (name, target))
    for name, wrong in zip(who, pool.imap(run_corpus_kernel, jobs)):
        if wrong:
            bad.append("%s: %s" % (name, wrong))
    print("corpus: %d kernels, %d programs run, %d refusals checked, %d wrong" % (len(found), len(jobs), refused, len(bad)))
    return bad, len(jobs)


# ---- random kernels ---------------------------------------------------------------------------
def run_random(target, compiled, seed, memory, reference, size):
    """'' when two groups of a random program leave in memory what its reference leaves, else what is wrong."""
    set_flush(target == "gfx9")
    for group in (0, 3):
        mem, want = memory(seed), memory(seed)
        reference(want, group)
        try:
            execute(target, compiled, mem, size, (group, 0, 0), seed)
            wrong = differences(want, mem)
        except Hazard as e:
            wrong = str(e)
        if wrong:
            return "group %d: %s" % (group, wrong)
    return ""


def each_lane(program, lanes):
    """The reference of a program whose invocations do not meet: one after another."""
    def run(mem, group):
        for lane in range(lanes):
            program.reference(mem, group * lanes + lane, group, lane)
    return run


def run_random_chunk(job):
    """Compile and run the kernels of seeds lo .. hi - 1. Returns (counts, what went wrong)."""
    batch, targets, lo, hi = job
    made = [kernels.Kernel(seed, kernels.shapes(seed, **SHAPES)) for seed in range(lo, hi)]
    counts, bad = collections.Counter(), []
    for seed in range(lo, hi, VALIDATE) if shutil.which("spirv-val") else ():
        # Without the blocks that nothing reaches: spirv-val of 2023 and 2024 wants such a block inside of the loop
        # whose continue target it goes to. SPIR-V asks that only of blocks that can be reached.
        w = kernels.Kernel(seed, kernels.shapes(seed, **{**SHAPES, "p_dead": 0}), one_int=True).words
        said = subprocess.run(["spirv-val", "--target-env", "vulkan1.1", "-"], input=struct.pack("<%dI" % len(w), *w),
                              capture_output=True)
        if said.returncode != 0:
            bad.append("seed %d is not valid SPIR-V: %s" % (seed, said.stderr.decode().strip()[:120]))
    for seed, kernel, one in zip(range(lo, hi), made, compile_all(batch, [k.words for k in made])):
        for target in targets:
            if one[target].rc != 0:
                counts[(target, -one[target].rc)] += 1
                continue
            counts[(target, 0)] += 1
            wrong = run_random(target, one[target], seed, kernels.memory, each_lane(kernel, kernels.LANES), (kernels.LANES, 1, 1))
            if wrong:
                bad.append("seed %d on %s, %s" % (seed, target, wrong))
    counts["made"] = hi - lo
    return counts, bad


def glslang(source):
    """{"raw": words, "-O": words} of one GLSL kernel."""
    with tempfile.TemporaryDirectory() as td:
        comp, raw, best = (os.path.join(td, n) for n in ("k.comp", "k.spv", "k.opt"))
        with open(comp, "w") as f:
            f.write(source)
        for tool in (["glslangValidator", "-V", comp, "-o", raw], ["spirv-opt", "-O", "--compact-ids", raw, "-o", best]):
            said = subprocess.run(tool, capture_output=True, text=True)
            if said.returncode != 0:
                raise SystemExit("check-spirv-sim: %s: %s" % (tool[0], said.stdout + said.stderr))
        out = {}
        for what, path in (("raw", raw), ("-O", best)):
            data = open(path, "rb").read()
            out[what] = list(struct.unpack("<%dI" % (len(data) // 4), data))
        return out


def run_glsl_chunk(job):
    return run_glsl(job, glsl.Program, "GLSL", lambda p: (glsl.memory, each_lane(p, glsl.LANES), (glsl.LANES, 1, 1)))


def run_group_chunk(job):
    return run_glsl(job, glsl.GroupProgram, "group",
                    lambda p: (functools.partial(glsl.memory, lanes=p.n), p.reference, p.size))


def run_glsl(job, make, kind, how):
    """Random GLSL programs make(seed); how(program) gives their memory, reference and group size."""
    batch, targets, lo, hi = job
    counts, bad, made = collections.Counter(), [], []
    for seed in range(lo, hi):
        program = make(seed)
        for what, w in glslang(program.source).items():
            if w[3] > MAX_IDS:
                counts["ids"] += 1
            else:
                made.append((seed, what, program, w))
    for (seed, what, program, _), one in zip(made, compile_all(batch, [x[3] for x in made])):
        for target in targets:
            counts[(target, -one[target].rc)] += 1
            if one[target].rc == 0:
                wrong = run_random(target, one[target], seed, *how(program))
                if wrong:
                    bad.append("%s seed %d (%s) on %s, %s" % (kind, seed, what, target, wrong))
    counts["made"] = len(made)
    return counts, bad


def check_random(batch, targets, pool, seeds, what, run):
    names, counts, bad = error_names(), collections.Counter(), []
    jobs = [(batch, targets, lo, min(lo + CHUNK, seeds[1])) for lo in range(seeds[0], seeds[1], CHUNK)]
    for c, b in pool.imap(run, jobs):
        counts += c
        bad += b
    total = counts["made"]
    for target in targets:
        refused = {names.get(k[1], k[1]): n for k, n in counts.items() if k[0] == target and k[1] != 0}
        for name, n in refused.items():
            if name not in REFUSED[target]:
                bad.append("%d %s kernels refused on %s with %s" % (n, what, target, name))
        if sum(refused.values()) > MAX_REFUSED * total:
            bad.append("%s refused %d of %d %s kernels" % (target, sum(refused.values()), total, what))
        print("%s: %s ran %d of %d kernels%s" % (what, target, counts[(target, 0)], total,
                                                 "".join(", %d %s" % (n, name) for name, n in refused.items())))
    if counts["ids"]:
        print("%s: %d more modules have over %d ids, which neither compiler takes" % (what, counts["ids"], MAX_IDS))
    return bad, total


# ---- the self-test ----------------------------------------------------------------------------
def self_test(batch):
    """Each of these breaks a right program in the way a compiler fault would, and must be caught."""
    fx = fixtures()
    found, words, _ = fx.collect()
    want = {name: fx.lanes(meta[1], fx.size_of(words[name])) for name, _, _, meta in found if meta[0] == "want"}

    def broken_gfx9(name, pattern, which=0):
        """Kernel `name` with the first (or a later) instruction that matches `pattern` made an s_nop."""
        c = compile_all(batch, [words[name]])[0]["gfx9"]
        at = [pc for pc, (text, _) in sorted(c.program.items()) if re.match(pattern, text)][which]
        c.program[at] = ("s_nop 0", c.program[at][1])
        return "gfx9", c

    def broken_sm75(name):
        """Kernel `name` with the first wait on a scoreboard taken out (bits 116..121)."""
        c = compile_all(batch, [words[name]])[0]["sm75"]
        code = [int.from_bytes(c.code[i:i + 16], "little") for i in range(0, len(c.code), 16)]
        at = next(i for i, w in enumerate(code) if (w >> 116) & 63)
        code[at] &= ~(63 << 116)
        c.code = b"".join(w.to_bytes(16, "little") for w in code)
        return "sm75", c

    def without_bar(name):
        """Kernel `name` with every BAR made a MEMBAR, which waits for nobody."""
        c = compile_all(batch, [words[name]])[0]["sm75"]
        code = [int.from_bytes(c.code[i:i + 16], "little") for i in range(0, len(c.code), 16)]
        c.code = b"".join((w & ~4095 | 0x992 if w & 4095 == 0xB1D else w).to_bytes(16, "little") for w in code)
        return "sm75", c

    def wrong_answer(name):
        c = compile_all(batch, [words[name]])[0]["sm75"]
        return "sm75", c

    tests = [("sm75: a wait taken out", "if_div", lambda n: broken_sm75(n), None),
             ("sm75: another answer expected", "if_div", wrong_answer, 40),
             ("sm75: the barriers taken out", "wg_reverse", without_bar, None),
             ("sm75: a loop's barriers taken out", "wg_barrier_in_loop", without_bar, None)]
    if shutil.which("llvm-mc"):
        tests += [("gfx9: an EXEC restore taken out", "if_nest_shared", lambda n: broken_gfx9(n, r"s_or_b64 exec, exec"), None),
                  ("gfx9: a wait taken out", "if_div", lambda n: broken_gfx9(n, r"s_waitcnt"), None),
                  ("gfx9: a barrier taken out", "wg_reverse", lambda n: broken_gfx9(n, r"s_barrier"), None),
                  ("gfx9: the loop's second barrier taken out", "wg_barrier_in_loop",
                   lambda n: broken_gfx9(n, r"s_barrier", 1), None),
                  ("gfx9: the wait before a barrier taken out", "wg_reverse",
                   lambda n: broken_gfx9(n, r"s_waitcnt vmcnt\(0\) lgkmcnt\(0\)"), None)]
    failed = 0
    for what, name, breaks, lane in tests:
        lanes = list(want[name])
        target = "gfx9" if what.startswith("gfx9") else "sm75"
        whole = compile_all(batch, [words[name]])[0][target]
        size = fx.size_of(words[name])
        right = run_corpus_kernel((target, whole, size, lanes, fx.D))
        if lane is not None:
            lanes[lane] ^= 1
        seen = run_corpus_kernel((*breaks(name), size, lanes, fx.D))
        ok = right == "" and seen != ""
        failed += not ok
        print("self-test: %s: %s" % (what, "caught (%s)" % seen if ok else "NOT CAUGHT" if right == "" else "broken before: " + right))

    # A double that does not fit: both cards hold it inside of a u32, but no kernel of the corpus may ask for that.
    w, top = list(words["cvt_f64_to_u"]), d2b(4294967327.5)
    at = next(i for i in range(len(w)) if w[i] | w[i + 1] << 32 == top)
    w[at + 1] = d2b(2.0**40) >> 32
    w[at] = 0
    one = compile_all(batch, [w])[0]
    for target in TARGETS if shutil.which("llvm-mc") else ("sm75",):
        lanes = [0xFFFFFFFF if 32 <= i < 48 else x for i, x in enumerate(want["cvt_f64_to_u"])]
        seen = run_corpus_kernel((target, one[target], (64, 1, 1), lanes, fx.D))
        ok = "SPIR-V leaves open" in seen and "0x5AFE5AFE" in seen
        failed += not ok
        print("self-test: %s: a kernel that asks for what SPIR-V leaves open: %s" % (
            target, "caught (%s)" % seen if ok else "NOT CAUGHT"))

    # The simulated F2I against what the card gave.
    wrong = []
    for x, y, *gave in sm75.TU116_F2I:
        for k, said in enumerate(gave):
            wide, signed = k < 2, k & 1
            got = sm75.f2i(signed << 72 | (not wide) << 77, b2d(d2b(x)) if wide else b2f(f2b(y)), wide)
            if got != said:
                wrong.append("%s32 of the %s %r is 0x%X, not 0x%X" % (
                    "ui"[signed], "f64" if wide else "f32", x if wide else y, got, said))
    failed += bool(wrong)
    print("self-test: sm75: F2I of %d floats: %s" % (len(sm75.TU116_F2I), "; ".join(wrong[:3]) or "what the TU116 gave"))

    # What an older llvm-mc prints for a literal 0 is the short form, as 4 bytes. The program has 8.
    blob = bytes.fromhex("ff02047e00000000" "000081bf")
    listing = "\tv_mov_b32_e32 v%d, 0 // encoding: [0x80,0x02,0x0%d,0x7e]\n\ts_endpgm // encoding: [0x00,0x00,0x81,0xbf]\n"
    ok = gfx9.read_listing(listing % (2, 4), blob) == {0: ("v_mov_b32_e32 v2, 0", 8), 8: ("s_endpgm", 4)}
    try:
        gfx9.read_listing((listing % (2, 4)).replace("0x81", "0x8c"), blob)
        ok = False
    except Hazard:
        pass
    failed += not ok
    print("self-test: gfx9: a literal that llvm-mc writes short, and another instruction than the program's: %s" % (
        "told apart" if ok else "NOT TOLD APART"))
    return failed


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--write", metavar="DIR")
    ap.add_argument("--require-tools", action="store_true")
    ap.add_argument("--only", choices=("corpus", "random", "glsl", "group"))
    ap.add_argument("--seeds")
    ap.add_argument("--jobs", type=int, default=min(4, os.cpu_count() or 1))
    ap.add_argument("--batch", default=os.path.join(ROOT, "build", "spirv_batch"))
    args = ap.parse_args()
    if not os.access(args.batch, os.X_OK):
        raise SystemExit("check-spirv-sim: %s is missing; `make build/spirv_batch` builds it" % args.batch)

    missing = [t for t in ("llvm-mc", "spirv-as", "spirv-val", "glslangValidator", "spirv-opt") if not shutil.which(t)]
    if missing and args.require_tools:
        raise SystemExit("check-spirv-sim: %s not on PATH" % ", ".join(missing))
    assembler = "spirv-as" not in missing and "spirv-val" not in missing
    targets = TARGETS if "llvm-mc" not in missing else ("sm75",)
    if "llvm-mc" in missing:
        print("check-spirv-sim: GFX9 SKIPPED (llvm-mc not on PATH; install LLVM)")
    if not assembler:
        print("check-spirv-sim: the corpus SKIPPED (spirv-as / spirv-val not on PATH; install SPIRV-Tools)")
    compiler = "glslangValidator" not in missing and "spirv-opt" not in missing
    if not compiler:
        print("check-spirv-sim: the GLSL SKIPPED (glslangValidator / spirv-opt not on PATH; install glslang, SPIRV-Tools)")
    if args.write:
        found, words, _ = fixtures().collect()
        for (name, *_), one in zip(found, compile_all(args.batch, [words[name] for name, *_ in found])):
            for target, suffix in (("sm75", "sass"), ("gfx9", "gfx9")):
                if one[target].rc == 0:
                    with open(os.path.join(args.write, "%s.%s" % (name, suffix)), "wb") as f:
                        f.write(one[target].code)
        return 0
    if args.self_test:
        return self_test(args.batch) if assembler else 0

    bad, ran = [], 0
    with multiprocessing.Pool(args.jobs) as pool:
        if args.only in (None, "corpus") and assembler:
            b, n = check_corpus(args.batch, targets, pool)
            bad, ran = bad + b, ran + n
        for what, run in (("random", run_random_chunk), ("glsl", run_glsl_chunk), ("group", run_group_chunk)):
            if args.only in (None, what) and (what == "random" or compiler):
                seeds = tuple(int(x) for x in args.seeds.split(":")) if args.seeds else SEEDS[what]
                b, n = check_random(args.batch, targets, pool, seeds, what, run)
                bad, ran = bad + b, ran + n
    for line in bad[:20]:
        print("FAIL " + line)
    if len(bad) > 20:
        print("FAIL ... and %d more" % (len(bad) - 20))
    print("check-spirv-sim: %s" % ("%d FAILED" % len(bad) if bad else "ok" if ran else "nothing ran"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
