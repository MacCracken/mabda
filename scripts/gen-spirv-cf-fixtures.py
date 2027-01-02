#!/usr/bin/env python3
"""gen-spirv-cf-fixtures.py — build tests/tcyr/spirv_cf_kernels.cyr from tests/spirv/control_flow/.

The v4.4.0 control-flow kernels (divergent if / else, nested ifs, divergent loops, int-compare
OpSelect, conditions whose flag a later instruction overwrote) are written in SPIR-V assembly so
their instruction order is exact. This script assembles each one (`spirv-as`), checks it with
`spirv-val`, and writes a Cyrius fixture both the CPU suite (tests/tcyr/compiler_compile.tcyr)
and the hardware gate (programs/native_spirv_control_flow_e2e.cyr) include.

Each kernel is head.spvasm + <name>.body (or head_<h>.spvasm with a `; head: <h>` line). A
body's first lines say what it must do:
    ; want: <python expression over lane i>   (D = 0xDEADBEEF, the untouched seed; max, min, sum,
                                              range, lcg(x, steps) and the functions below)
    ; refuse: <mabda error constant>          (the compile must fail with exactly that code)
and may override either for the NVIDIA (SM75) compiler, where the hardware differs:
    ; nv-want: <python expression over lane i>
    ; nv-refuse: <mabda error constant>
(e.g. nine nested divergent ifs are refused on AMD and legal on NVIDIA).
A body that needs a type, a constant, a variable or a decoration the head does not have brings it:
    ; decl: <one SPIR-V instruction>          (goes behind the head's own, ahead of %main)
    ; deco: <one SPIR-V instruction>          (goes behind the head's own decorations)
    ; size: <x> <y> <z>                       (LocalSize, in place of the head's 64 1 1)
    ; val: <flag of spirv-val>                (a feature that the kernel needs, as --scalar-block-layout)
    ; input: %<name>                          (an Input variable of its own, for the OpEntryPoint)
Seven kernels are generated here rather than written: if_nest8 (eight nested divergent ifs,
the GISEL_CF_MAX_DEPTH limit), if_nest9 (one past it), one_turn_loops_8 (eight loops of one turn in a row, which
nest in nothing), oob_label (if_div with its merge label renumbered past id_bound — the crafted module that
crashed the compile frame before 4.4.0), and three past a cap that stood until 4.6.0: phi_65 (64 phis in a
block), phi_lines_131 (130 debug lines among them) and ns_imports_9 (8 NonSemantic.* imports).

Needs spirv-as / spirv-val (SPIRV-Tools) to regenerate AND to --check: the check re-assembles
every kernel and compares the result with the checked-in file. CI installs SPIRV-Tools for
`make check-cf-fixtures`; `make check-fixtures` (test-all) reports the check SKIPPED without them.

USAGE
    scripts/gen-spirv-cf-fixtures.py           write the fixture
    scripts/gen-spirv-cf-fixtures.py --check   exit 1 if the checked-in fixture is stale
"""
import os
import re
import struct
import subprocess
import sys
import tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = os.path.join(ROOT, "tests", "spirv", "control_flow")
OUT = os.path.join(ROOT, "tests", "tcyr", "spirv_cf_kernels.cyr")
D = 0xDEADBEEF
LANES = 64
SEED_WORDS = 2048           # of a[] and of o[], in both card programs and the simulation


def nest_body(depth):
    """`depth` nested divergent ifs; level k's then-block stores k, then opens level k+1."""
    consts = {1: "%c1", 2: "%c2", 3: "%c3", 4: "%c4", 5: "%c5", 6: "%c6", 7: "%c7", 8: "%c8", 9: "%c9"}
    lines = []
    for k in range(1, depth + 1):
        lines += [
            f"        %n{k} = OpUGreaterThanEqual %bool %av {consts[k]}",
            f"               OpSelectionMerge %m{k} None",
            f"               OpBranchConditional %n{k} %t{k} %m{k}",
            f"        %t{k} = OpLabel",
            f"               OpStore %po {consts[k]}",
        ]
    for k in range(depth, 0, -1):
        lines += [f"               OpBranch %m{k}", f"        %m{k} = OpLabel"]
    lines += ["               OpReturn", "               OpFunctionEnd"]
    return "\n".join(lines) + "\n"


# The head's u32 constants, and their names.
CONSTANTS = [(v, "%%c%d" % v) for v in (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 32, 48, 64, 111, 222, 333, 444, 1000, 2000)]


def phi_65_body():
    """A loop of x & 7 turns that carries 65 values round, each taking its neighbour's: every copy of the
    back-edge reads what another one writes. Value k starts as constant k % 20."""
    n, c = 65, [name for _, name in CONSTANTS]
    lines = ["%n = OpBitwiseAnd %uint %av %c7", "OpBranch %h", "%h = OpLabel", "%j = OpPhi %uint %c0 %entry %jn %l"]
    lines += [f"%p{k} = OpPhi %uint {c[k % 20]} %entry %p{(k + 1) % n} %l" for k in range(n)]
    lines += ["%lc = OpULessThan %bool %j %n", "OpLoopMerge %x1 %l None", "OpBranchConditional %lc %l %x1",
              "%l = OpLabel", "%jn = OpIAdd %uint %j %c1", "OpBranch %h", "%x1 = OpLabel",
              "%m = OpIMul %uint %p64 %c2000", "%r = OpIAdd %uint %p0 %m", "OpStore %po %r", "OpReturn", "OpFunctionEnd"]
    return "\n".join(lines) + "\n"


def phi_65_want(i):
    start = [CONSTANTS[k % 20][0] for k in range(65)]
    return start[(i & 7) % 65] + 2000 * start[((i & 7) + 64) % 65]


def phi_lines_body():
    """An if whose merge block has 131 OpLines between its label and its second phi."""
    lines = ["%c = OpULessThan %bool %av %c32", "OpSelectionMerge %m None", "OpBranchConditional %c %t %m",
             "%t = OpLabel", "%y = OpIAdd %uint %av %c5", "OpBranch %m", "%m = OpLabel", "%p = OpPhi %uint %c111 %entry %y %t"]
    lines += [f"OpLine %file {k + 1} 1" for k in range(131)]
    lines += ["%q = OpPhi %uint %c0 %entry %c1000 %t", "%r = OpIAdd %uint %p %q", "OpStore %po %r", "OpReturn", "OpFunctionEnd"]
    return "\n".join(lines) + "\n"


def one_turn_loops_body(n):
    """n loops of one turn, one after another: `do { if (h & k) { h += 111; if (h > 222) break; h++; continue; } h *= 3;
    if (h > 444) break; h++; } while (false);`, k the next power of two up to 32. In each, lanes wait for its continue target and for
    its merge block."""
    lines, h = [], "%av"
    for k in range(n):
        lines += [f"OpBranch %h{k}", f"%h{k} = OpLabel", f"OpLoopMerge %m{k} %l{k} None", f"OpBranch %b{k}", f"%b{k} = OpLabel",
                  f"%a{k} = OpBitwiseAnd %uint {h} %c{1 << k % 6}", f"%p{k} = OpINotEqual %bool %a{k} %c0",
                  f"OpSelectionMerge %s{k} None", f"OpBranchConditional %p{k} %i{k} %s{k}", f"%i{k} = OpLabel",
                  f"%v{k} = OpIAdd %uint {h} %c111", f"%q{k} = OpUGreaterThan %bool %v{k} %c222",
                  f"OpSelectionMerge %u{k} None", f"OpBranchConditional %q{k} %x{k} %u{k}", f"%x{k} = OpLabel", f"OpBranch %m{k}",
                  f"%u{k} = OpLabel", f"%w{k} = OpIAdd %uint %v{k} %c1", f"OpBranch %l{k}",
                  f"%s{k} = OpLabel", f"%z{k} = OpIMul %uint {h} %c3", f"%g{k} = OpUGreaterThan %bool %z{k} %c444",
                  f"OpSelectionMerge %t{k} None", f"OpBranchConditional %g{k} %y{k} %t{k}", f"%y{k} = OpLabel", f"OpBranch %m{k}",
                  f"%t{k} = OpLabel", f"%j{k} = OpIAdd %uint %z{k} %c1", f"OpBranch %l{k}",
                  f"%l{k} = OpLabel", f"%o{k} = OpPhi %uint %w{k} %u{k} %j{k} %t{k}", f"OpBranchConditional %no %h{k} %m{k}",
                  f"%m{k} = OpLabel", f"%r{k} = OpPhi %uint %v{k} %x{k} %z{k} %y{k} %o{k} %l{k}"]
        h = f"%r{k}"
    return "\n".join(lines + [f"OpStore %po {h}", "OpReturn", "OpFunctionEnd"]) + "\n"


def one_turn_loops(i, n):
    for k in range(n):
        odd = i & 1 << k % 6
        i = i + 111 if odd else i * 3
        if i <= (222 if odd else 444):
            i += 1
    return i


def ns_imports_text():
    """if_div's answer in a module with nine NonSemantic.* imports, an instruction of the last among them."""
    head = head_text("").replace("               OpMemoryModel", '               OpExtension "SPV_KHR_non_semantic_info"\n' + "".join(
        f'        %ns{k} = OpExtInstImport "NonSemantic.Mabda.Test{k}"\n' for k in range(1, 10)) + "               OpMemoryModel")
    return head + """
         %dbg = OpExtInst %void %ns9 1 %c5
           %c = OpUGreaterThanEqual %bool %av %c32
                OpSelectionMerge %m None
                OpBranchConditional %c %t %m
           %t = OpLabel
                OpStore %po %c111
                OpBranch %m
           %m = OpLabel
                OpReturn
                OpFunctionEnd
"""


# What the kernels with a break or a `continue` inside an if compute, as the loop their comment describes.
def brk_nested(i):
    s = 0
    for j in range(6):
        if j >= (i & 7):
            s += 1
            if not i & 8:
                return s * 9 + j
            s += 16 + 48
        s += 1000
    return s * 9 + 6


def brk_after_cont(i):
    s = 0
    for j in range(9):
        if (j ^ i) & 1 == 0:
            continue
        if j > (i & 7):
            return s + j
        s += 16
    return s + 9


def cont_nested(i):
    s = 0
    for j in range(6):
        if j < (i & 7):
            if (j ^ i) & 1 == 0:
                s += 1
                continue
            s += 16
        s += 1000
    return s


def cont_else(i):
    s = 0
    for j in range(6):
        if j < (i & 7):
            s += 1
        else:
            s += 16
            if (j ^ i) & 1:
                continue
            s += 48
        s += 1000
    return s


def ret_nested(i):
    s = 0
    for j in range(4):
        for k in range(i & 7):
            s += 1
            if j + k == i & 9:
                return s
        s += 16
    return s + 1000


def un_ops(i):
    m = 0xFFFFFFFF
    sra = lambda x, n: ((x ^ 0x80000000) - 0x80000000) >> n & m
    x = (-i & m) ^ (~i & m) ^ sra(-i & m, 2) ^ (-5 & m) ^ (~5 & m) ^ sra(0xFFFFFFFB, 1)
    x ^= struct.unpack("<I", struct.pack("<f", -float(i)))[0]
    return x + (~-i & m) + 4 * i * i + 36


def f64_hi(x):
    return struct.unpack("<2I", struct.pack("<d", x))[1]


def ring(i, n, turns):
    """What lane i of n has after `turns` rounds of a[i] += a[(i + round) % n]."""
    a = list(range(n))
    for r in range(1, turns + 1):
        a = [a[k] + a[(k + r) % n] for k in range(n)]
    return a[i]


def lcg(x, steps, by=5, plus=7):
    """`steps` of x = x * by + plus mod 2^32 (loop_lcg's chain)."""
    for _ in range(steps):
        x = (x * by + plus) & 0xFFFFFFFF
    return x


def two_loads(v, turns):
    """loop_two_loads over a[i] = i: p[k] is the words 4 k .. 4 k + 3."""
    for _ in range(turns):
        k = v & 127
        v = (((4 * k + 1) * 5 + v) * 5 + 7 & 0xFFFFFFFF) ^ (4 * k + 3)
    return v


def assemble(text):
    """The module's words. A head says `; env: <target environment>` when it needs another than Vulkan 1.1, a body
    `; val: <flag of spirv-val>` when it needs a feature that the validator asks for."""
    found = re.search(r"^; env: (\S+)", text, re.M)
    env = found.group(1) if found else "vulkan1.1"
    flags = re.findall(r"^; val: (\S+)", text, re.M)
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "k.spvasm")
        out = os.path.join(td, "k.spv")
        open(src, "w").write(text)
        try:
            subprocess.run(["spirv-as", "--target-env", env, src, "-o", out], check=True)
            subprocess.run(["spirv-val", "--target-env", env, *flags, out], check=True)
        except FileNotFoundError as e:
            raise SystemExit(f"gen-spirv-cf-fixtures: {e.filename} not found — install SPIRV-Tools "
                             "(needed to regenerate and to --check)") from None
        data = open(out, "rb").read()
    return list(struct.unpack("<%dI" % (len(data) // 4), data))


def head_of(body):
    for line in body.splitlines():
        s = line.strip()
        if s.startswith("; head:"):
            return s[len("; head:"):].strip()
    return ""


def meta_of(body):
    kind, val = None, None
    for line in body.splitlines():
        s = line.strip()
        if s.startswith("; want:"):
            kind, val = "want", s[len("; want:"):].strip()
        if s.startswith("; refuse:"):
            kind, val = "refuse", s[len("; refuse:"):].strip()
    if kind is None:
        raise SystemExit("kernel body has no '; want:' or '; refuse:' line")
    return kind, val


def nv_meta_of(body):
    for line in body.splitlines():
        s = line.strip()
        if s.startswith("; nv-want:"):
            return "want", s[len("; nv-want:"):].strip()
        if s.startswith("; nv-refuse:"):
            return "refuse", s[len("; nv-refuse:"):].strip()
    return None


def renumber_label(words, old, new):
    """Rewrite label <id> `old` to `new` wherever OpLabel / OpBranch / OpBranchConditional /
    OpSelectionMerge name it (the header's id_bound is left alone)."""
    w = words[:]
    i = 5
    while i < len(w):
        wc, op = w[i] >> 16, w[i] & 0xFFFF
        if op in (247, 248, 249, 250):
            for j in range(1, wc):
                if w[i + j] == old:
                    w[i + j] = new
        i += wc
    return w


def labels_of(words):
    out, i = [], 5
    while i < len(words):
        wc, op = words[i] >> 16, words[i] & 0xFFFF
        if op == 248:
            out.append(words[i + 1])
        i += wc
    return out


def w4_lines(fn_off_var, words, start):
    lines = []
    for j in range(0, len(words), 4):
        chunk = words[j:j + 4] + [0] * (4 - len(words[j:j + 4]))
        n = min(4, len(words) - j)
        vals = ", ".join("0x%08X" % x for x in chunk)
        lines.append(f"    _cfk_w4({fn_off_var}, {start + j}, {n}, {vals});")
    return lines


def head_text(h):
    return open(os.path.join(SRC, "head_%s.spvasm" % h if h else "head.spvasm")).read()


def extras_of(body, what):
    """The body's `; decl:` or `; deco:` lines, without their marker."""
    mark = "; %s:" % what
    return [line.strip()[len(mark):].strip() for line in body.splitlines() if line.strip().startswith(mark)]


def module_text(h, body):
    """The kernel's whole assembly: its head, what the body declares, the body."""
    head = head_text(h)
    for size in extras_of(body, "size"):
        head = head.replace("LocalSize 64 1 1", "LocalSize " + size)
    for name in extras_of(body, "input"):
        head = re.sub(r'(OpEntryPoint .*)', lambda m: m.group(1) + " " + name, head, count=1)
    for what, before in (("deco", r"^ *%void = "), ("decl", r"^ *%main = OpFunction ")):
        lines = extras_of(body, what)
        if lines:
            at = re.search(before, head, re.M).start()
            head = head[:at] + "".join("               %s\n" % x for x in lines) + head[at:]
    # a function's variables are the first instructions of its first block, which the head begins
    variable = re.compile(r"^ *%\w+ = OpVariable %\w+ Function.*\n", re.M)
    lines = "".join(variable.findall(body))
    if lines:
        head = re.sub(r"(%entry = OpLabel\n)", lambda m: m.group(1) + lines, head, count=1)
    return head + variable.sub("", body)


def collect():
    """Every kernel, assembled: kernels = [(name, head group, text, (kind, value))], words = {name:
    the module}, nv = {name: the (kind, value) for NVIDIA where it differs, else None}. The fixture
    is written from it, and scripts/check-spirv-sim.py runs the same kernels."""
    kernels = []
    nv = {}
    for fn in sorted(os.listdir(SRC)):
        if fn.endswith(".body"):
            body = open(os.path.join(SRC, fn)).read()
            h = head_of(body)
            # a kernel that brings its own declarations shares a shorter start with its like
            early = any(extras_of(body, what) for what in ("deco", "size", "input"))
            g = h + ("+deco" if early else "+decl" if extras_of(body, "decl") else "")
            kernels.append((fn[:-5], g, module_text(h, body), meta_of(body)))
            nv[fn[:-5]] = nv_meta_of(body)
    kernels.append(("if_nest8", "", head_text("") + nest_body(8), ("want", "D if i == 0 else min(i, 8)")))
    kernels.append(("if_nest9", "", head_text("") + nest_body(9), ("refuse", "GISEL_ERR_NESTED_SELECTION")))
    kernels.append(("phi_65", "", head_text("") + phi_65_body(), ("want", "phi_65_want(i)")))
    kernels.append(("phi_lines_131", "dbg", head_text("dbg") + phi_lines_body(), ("want", "1005 + i if i < 32 else 111")))
    kernels.append(("ns_imports_9", "+deco", ns_imports_text(), ("want", "111 if i >= 32 else D")))
    no = "; decl: %no = OpConstantFalse %bool\n"
    kernels.append(("one_turn_loops_8", "+decl", module_text("", no + one_turn_loops_body(8)), ("want", "one_turn_loops(i, 8)")))
    for name in ("phi_65", "phi_lines_131", "ns_imports_9", "one_turn_loops_8"):
        nv[name] = None
    # NVIDIA keeps a PC per thread: no saved-EXEC pairs, so no nesting limit.
    nv["if_nest9"] = ("want", "D if i == 0 else min(i, 9)")
    words = {}
    for name, _, text, _ in kernels:
        try:
            words[name] = assemble(text)
        except subprocess.CalledProcessError:
            raise SystemExit(f"gen-spirv-cf-fixtures: {name} is not valid SPIR-V") from None
    # oob_label: if_div with its merge label renumbered to 5000 while the header still says id_bound.
    base = words["if_div"]
    words["oob_label"] = renumber_label(base, labels_of(base)[-1], 5000)
    kernels.append(("oob_label", "", None, ("refuse", "MIR_ERR_ID_OOR")))
    return kernels, words, nv


def lanes(val, size=(64, 1, 1)):
    """What o[0 .. 127] must hold: the `want` expression for each lane of a 64-lane group, and nothing behind it;
    for each lane of another group, at most 128."""
    many = min(size[0] * size[1] * size[2], 2 * LANES)
    names = {"D": D, "max": max, "min": min, "sum": sum, "range": range, "int": int}
    names.update((f.__name__, f) for f in (lcg, phi_65_want, brk_nested, brk_after_cont, cont_nested, cont_else,
                                                 ret_nested, un_ops, f64_hi, ring, one_turn_loops, two_loads))
    return [eval(val, names, {"i": i}) & 0xFFFFFFFF if i < many else D for i in range(2 * LANES)]


def size_of(words):
    """The three words of a module's OpExecutionMode LocalSize."""
    at = 5
    while words[at] & 0xFFFF != 16 or words[at + 2] != 17:
        at += words[at] >> 16
    return tuple(words[at + 3:at + 6])


def head_fn(group):
    return "_cfk_head" + ("_" + group.replace("+", "_").strip("_") if group else "")


def build():
    kernels, words, nv = collect()
    # Per head group, the shared prefix (bound word zeroed) every kernel of the group starts with.
    names = [k[0] for k in kernels]
    groups = sorted(set(k[1] for k in kernels))
    prefix = {}
    for g in groups:
        members = [k[0] for k in kernels if k[1] == g]
        norm = {n: [0 if i == 3 else x for i, x in enumerate(words[n])] for n in members}
        pre = norm[members[0]]
        for n in members[1:]:
            k = 0
            while k < min(len(pre), len(norm[n])) and pre[k] == norm[n][k]:
                k += 1
            pre = pre[:k]
        prefix[g] = pre

    o = []
    o.append("# GENERATED by scripts/gen-spirv-cf-fixtures.py from tests/spirv/control_flow/ — do not edit.")
    o.append("# Regenerate after changing a kernel; `--check` (in `make check-cf-fixtures`) catches drift.")
    o.append("#")
    o.append("# The v4.4.0 control-flow kernels. cfk_build(k, buf) writes kernel k's SPIR-V into buf")
    o.append(f"# (>= {max(len(words[n]) for n in names) * 4} bytes) and returns its byte length;")
    o.append("# cfk_want(k, out) fills out[CFK_WANT_WORDS] (u32) with what a run must leave in o[], or")
    o.append("# cfk_refuse(k) is the NEGATED error the compile must return (0 = must compile).")
    o.append("")
    o.append(f"var CFK_COUNT = {len(names)};")
    o.append(f"var CFK_MAX_BYTES = {max(len(words[n]) for n in names) * 4};")
    o.append(f"var CFK_WANT_WORDS = {2 * LANES};")
    o.append(f"var CFK_SEED_WORDS = {SEED_WORDS};")
    o.append("")
    o.append("fn _cfk_w4(b, i, n, w0, w1, w2, w3): i64 {")
    o.append("    store32(b + i * 4, w0);")
    o.append("    if (n > 1) { store32(b + i * 4 + 4, w1); }")
    o.append("    if (n > 2) { store32(b + i * 4 + 8, w2); }")
    o.append("    if (n > 3) { store32(b + i * 4 + 12, w3); }")
    o.append("    return 0;")
    o.append("}")
    o.append("")
    for g in groups:
        pre = prefix[g]
        h, _, more = g.partition("+")
        hname = "head_%s.spvasm" % h if h else "head.spvasm"
        what = f"{hname}, as far as its kernels with `; {more}:` lines share it" if more else f"{hname} + the entry block prologue"
        o.append(f"# {what} ({len(pre)} words; word 3, id_bound, is per kernel).")
        o.append(f"fn {head_fn(g)}(b): i64 {{")
        o += w4_lines("b", pre, 0)
        o.append(f"    return {len(pre)};")
        o.append("}")
        o.append("")
    for idx, (name, g, _, (kind, val)) in enumerate(kernels):
        w = words[name]
        plen = len(prefix[g])
        says = f"# [{idx}] {name} — {kind}: {val}"
        o.append(says if len(says) <= 116 else says[:113] + "...")
        o.append(f"fn _cfk_{name}(b): i64 {{")
        o.append(f"    {head_fn(g)}(b);")
        o.append(f"    store32(b + 12, {w[3]});   # id_bound")
        o += w4_lines("b", w[plen:], plen)
        o.append(f"    return {len(w) * 4};")
        o.append("}")
        o.append("")
    o.append("fn cfk_build(k, b): i64 {")
    for idx, (name, _, _, _) in enumerate(kernels):
        o.append(f"    if (k == {idx}) {{ return _cfk_{name}(b); }}")
    o.append("    return 0;")
    o.append("}")
    o.append("")
    o.append("fn cfk_name(k): i64 {")
    for idx, (name, _, _, _) in enumerate(kernels):
        o.append(f'    if (k == {idx}) {{ return "{name}"; }}')
    o.append('    return "?";')
    o.append("}")
    o.append("")
    o.append("fn cfk_refuse(k): i64 {")
    for idx, (name, _, _, (kind, val)) in enumerate(kernels):
        if kind == "refuse":
            o.append(f"    if (k == {idx}) {{ return 0 - {val}; }}")
    o.append("    return 0;")
    o.append("}")
    o.append("")
    def want_fn(fname, pick):
        o.append(f"fn {fname}(k, out): i64 {{")
        o.append("    for (var i = 0; i < CFK_WANT_WORDS; i = i + 1) { store32(out + i * 4, 0x%X); }" % D)
        for idx, (name, _, _, meta) in enumerate(kernels):
            kind, val = pick(name, meta)
            if kind != "want":
                continue
            vals = lanes(val, size_of(words[name]))
            while vals and vals[-1] == D:
                vals.pop()
            o.append(f"    if (k == {idx}) {{")
            o.extend(["    " + line for line in w4_lines("out", vals, 0)])
            o.append("        return 1;")
            o.append("    }")
        o.append("    return 0;")
        o.append("}")

    want_fn("cfk_want", lambda name, meta: meta)
    o.append("")
    o.append("# The NVIDIA (SM75) expectations: the shared ones, except where a body says `; nv-want:` /")
    o.append("# `; nv-refuse:` (deep nesting is legal there).")
    o.append("fn cfk_nv_refuse(k): i64 {")
    for idx, (name, _, _, (kind, val)) in enumerate(kernels):
        ov = nv.get(name)
        if ov is not None:
            kind, val = ov
        if kind == "refuse":
            o.append(f"    if (k == {idx}) {{ return 0 - {val}; }}")
    o.append("    return 0;")
    o.append("}")
    o.append("")
    want_fn("cfk_nv_want", lambda name, meta: nv.get(name) or meta)
    return "\n".join(o) + "\n"


def main():
    text = build()
    if "--check" in sys.argv:
        cur = open(OUT).read() if os.path.exists(OUT) else ""
        if cur != text:
            print(f"{OUT} is stale — run scripts/gen-spirv-cf-fixtures.py")
            return 1
        print("spirv_cf_kernels.cyr up to date")
        return 0
    open(OUT, "w").write(text)
    print(f"wrote {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
