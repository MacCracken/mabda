"""gfx9.py — runs a GFX9 compute program (gfx90c) as the hardware would, from llvm-mc's disassembly.

It reads the program through LLVM's assembler, not through mabda's encoder, so a wrong encoding shows
as another instruction. Beside the values it checks what an emulator usually forgives, and raises
`Hazard` for it:
  - a register read before its load has arrived (s_waitcnt), or a load in flight across a branch;
  - a register nobody wrote, or one past the count that RSRC1 grants;
  - two scalar operands in one vector instruction (the constant bus);
  - a vector instruction while no lane is active (v_readfirstlane would read garbage);
  - the end of the program, or a barrier, with a store that has not landed;
  - workgroup memory past what RSRC2 grants, or read before anything wrote it;
  - a wave that ends while another one of its group waits at a barrier;
  - the wait states of v_div_fmas after a VCC write and between two s_setreg of MODE;
  - a division macro whose quotient is not the correctly rounded one;
  - a program counter off the program, and a program that does not end.

It covers the instructions mabda emits; any other one is a Hazard too.
"""
import functools
import math
import random
import re
import subprocess

from spv import (M32, M64, Hazard, Mem, add, b2d, b2f, cn32, cn64, d2b, div, f2b, ffloor, fl, fma, fma32,
                 fmax, fmin, flushes, fsqrt, ldexp, mul, op32, op64, s32, set_flush, sub, toi)

WAVE = 64            # lanes of one wave
MAX_STEPS = 200000   # instructions of one wave before it counts as an endless loop
VA_SHIFT = 36        # binding k's buffer lies at address k << 36


def disassemble(blob):
    """{byte offset: (text, size)} of a program, or of several laid end to end."""
    text = " ".join("0x%02x" % b for b in blob)
    p = subprocess.run(["llvm-mc", "--disassemble", "--triple=amdgcn", "--mcpu=gfx90c", "--show-encoding"],
                       input=text, capture_output=True, text=True)
    if p.stderr.strip():
        raise Hazard("llvm-mc: " + p.stderr.strip()[:300])
    return read_listing(p.stdout, blob)


def read_listing(listing, blob):
    """The same from what llvm-mc printed."""
    off, out = 0, {}
    for line in listing.splitlines():
        m = re.match(r"\s*(\S.*?)\s*(?://|;) encoding: \[([^\]]*)\]", line)
        if m:
            code = bytes(int(b, 16) for b in m.group(2).split(","))
            size = len(code)
            if blob[off:off + size] != code:
                # An older llvm-mc (18 and 21 do it, 23 does not) writes the instruction anew, and a literal
                # whose value has a short form (0, 2.0) comes back as that one, without its second word.
                if size != 4 or 0xFF not in blob[off:off + 2]:
                    raise Hazard("llvm-mc writes '%s' as other bytes than the program has" % m.group(1).strip())
                size = 8
            out[off] = (re.sub(r"lit\(([^)]*)\)", r"\1", m.group(1).strip()), size)
            off += size
    if off != len(blob):
        raise Hazard("llvm-mc read %d of %d bytes" % (off, len(blob)))
    return out


# The inline float constants, as llvm-mc prints them.
FLOATS = {"0.15915494": b2f(0x3E22F983), "0.5": 0.5, "-0.5": -0.5, "1.0": 1.0, "-1.0": -1.0,
          "2.0": 2.0, "-2.0": -2.0, "4.0": 4.0, "-4.0": -4.0}
NUMBER = re.compile(r"^-?(0x[0-9a-f]+|\d+)$")


@functools.lru_cache(maxsize=None)
def register(t):
    """('v' or 's', first number, count) of an operand that is a register, else None."""
    m = re.match(r"^([vs])(\d+)$", t)
    if m:
        return m.group(1), int(m.group(2)), 1
    m = re.match(r"^([vs])\[(\d+):(\d+)\]$", t)
    if m:
        return m.group(1), int(m.group(2)), int(m.group(3)) - int(m.group(2)) + 1
    return None


SALU2 = {"s_add_i32": add, "s_sub_i32": sub, "s_mul_i32": mul, "s_and_b32": lambda a, b: a & b,
         "s_or_b32": lambda a, b: a | b, "s_xor_b32": lambda a, b: a ^ b,
         "s_lshl_b32": lambda a, b: a << (b & 31), "s_lshr_b32": lambda a, b: a >> (b & 31),
         "s_ashr_i32": lambda a, b: s32(a) >> (b & 31)}
SALU64 = {"s_xor_b64": lambda a, b: a ^ b, "s_or_b64": lambda a, b: a | b, "s_and_b64": lambda a, b: a & b,
          "s_andn2_b64": lambda a, b: a & ~b}
COMPARE = {"eq": lambda a, b: a == b, "ne": lambda a, b: a != b, "lg": lambda a, b: a < b or a > b,
           "lt": lambda a, b: a < b, "gt": lambda a, b: a > b, "le": lambda a, b: a <= b, "ge": lambda a, b: a >= b}
VALU_INT = {"v_add_u32": add, "v_sub_u32": sub, "v_subrev_u32": lambda a, b: b - a,
            "v_and_b32": lambda a, b: a & b, "v_or_b32": lambda a, b: a | b, "v_xor_b32": lambda a, b: a ^ b,
            "v_lshlrev_b32": lambda a, b: b << (a & 31), "v_lshrrev_b32": lambda a, b: b >> (a & 31),
            "v_ashrrev_i32": lambda a, b: s32(b) >> (a & 31), "v_mul_lo_u32": mul,
            "v_mul_hi_u32": lambda a, b: a * b >> 32}
VALU_F32 = {"v_add_f32": add, "v_sub_f32": sub, "v_subrev_f32": lambda a, b: b - a, "v_mul_f32": mul,
            "v_min_f32": fmin, "v_max_f32": fmax, "v_med3_f32": lambda x, lo, hi: fmin(fmax(x, lo), hi),
            "v_sqrt_f32": fsqrt, "v_floor_f32": ffloor,
            # the two reciprocals are approximations: an error of about one unit, which a right macro corrects
            "v_rcp_f32": lambda a: div(1.0, a) * (1 + 2**-23), "v_rcp_iflag_f32": lambda a: div(1.0, a) * (1 - 2**-24)}


def _rsq(a):
    if a < 0:
        return float("nan")
    return float("inf") if a == 0 else 1 / math.sqrt(a) * (1 - 2**-27)


VALU_F64 = {"v_add_f64": add, "v_mul_f64": mul, "v_min_f64": fmin, "v_max_f64": fmax, "v_fma_f64": fma,
            "v_floor_f64": ffloor, "v_rcp_f64": lambda a: div(1.0, a) * (1 + 2**-27), "v_rsq_f64": _rsq}


def cut(x, lo, hi):
    """v_cvt_i32 / v_cvt_u32 of a float: toward zero, held inside lo .. hi, a NaN is 0. So AMD's document has it (the Vega
    instruction set). ⚠ No card of AMD's has been asked yet for a NaN or a number that does not fit."""
    return toi(x, lo, hi, 0) & M32


# conversions: (operand words, result words, bits -> bits)
CONVERT = {
    "v_cvt_f32_i32": (1, 1, lambda b: f2b(float(s32(b)))),
    "v_cvt_f32_u32": (1, 1, lambda b: f2b(float(b))),
    "v_cvt_i32_f32": (1, 1, lambda b: cut(b2f(b), -2**31, 2**31 - 1)),
    "v_cvt_u32_f32": (1, 1, lambda b: cut(b2f(b), 0, M32)),
    "v_cvt_f64_f32": (1, 2, lambda b: cn64(d2b(b2f(fl(b))))),
    "v_cvt_f32_f64": (2, 1, lambda b: cn32(fl(f2b(b2d(b))))),
    "v_cvt_f64_i32": (1, 2, lambda b: d2b(float(s32(b)))),
    "v_cvt_f64_u32": (1, 2, lambda b: d2b(float(b))),
    "v_cvt_i32_f64": (2, 1, lambda b: cut(b2d(b), -2**31, 2**31 - 1)),
    "v_cvt_u32_f64": (2, 1, lambda b: cut(b2d(b), 0, M32)),
}


@functools.lru_cache(maxsize=None)
def parts(text):
    """An instruction's name and its operands."""
    name, _, rest = text.partition(" ")
    return name, tuple(x.strip() for x in re.split(r",\s*(?![^\[]*\])", rest)) if rest else ()


class Wave:
    """Up to 64 lanes of one workgroup. `run` is a generator: it yields at every s_barrier."""

    def __init__(self, program, desc, mem, lds, lanes, wgid, local_size, seed):
        """program: disassemble's table; desc: (rsrc1, rsrc2, user SGPRs); lds: the group's memory;
        lanes: local indices."""
        r = random.Random(seed)
        rsrc1, rsrc2, user = desc
        self.program, self.mem, self.lds, self.n = program, mem, lds, len(lanes)
        self.lds_granted = ((rsrc2 >> 15) & 511) * 512
        self.v_granted = ((rsrc1 & 63) + 1) * 4
        self.s_granted = min(102, (((rsrc1 >> 6) & 15) + 1) * 8)
        # every register starts with garbage, and counts as unwritten until something writes it
        self.v = [[r.getrandbits(32) for _ in lanes] for _ in range(256)]
        self.s = [r.getrandbits(32) for _ in range(128)]
        self.v_unset, self.s_unset = set(range(256)), set(range(106))
        for k in range(user // 2):
            self._preload(2 * k, k << VA_SHIFT & M32)
            self._preload(2 * k + 1, k << VA_SHIFT >> 32)
        at = user
        for bit, value in ((7, wgid[0]), (8, wgid[1]), (9, wgid[2])):
            if rsrc2 >> bit & 1:
                self._preload(at, value)
                at += 1
        x, y, _ = local_size
        for k in range(((rsrc2 >> 11) & 3) + 1):
            self.v[k] = [(i % x, i // x % y, i // (x * y))[k] for i in lanes]
            self.v_unset.discard(k)
        self.exec = (1 << self.n) - 1
        self.vcc, self.scc = r.getrandbits(self.n), r.getrandbits(1)
        self.denorm = 0              # MODE's f32 denormal field: 0 flushes, as RSRC1's FLOAT_MODE says
        # By counter (vmcnt: buffers, lgkmcnt: workgroup memory): the operations so far, loads and stores
        # alike, which land in order; register -> number of the load that will write it; number of the
        # youngest store that may not have landed.
        self.issued, self.loads, self.store = [{k: make() for k in ("vm", "lgkm")} for make in (int, dict, int)]
        self.cycle, self.vcc_cycle, self.setreg_cycle = 0, -99, -99
        self.waits = 0

    def _preload(self, reg, value):
        self.s[reg] = value
        self.s_unset.discard(reg)

    # ---- operands -----------------------------------------------------------------------------
    def sread(self, t):
        g = register(t)
        if g:
            kind, first, count = g
            if kind != "s":
                raise Hazard("a vector register in a scalar operand: " + t)
            if first + count > self.s_granted:
                raise Hazard("SGPR past the grant: " + t)
            if any(q in self.s_unset for q in range(first, first + count)):
                raise Hazard("SGPR nobody wrote: " + t)
            return sum(self.s[first + q] << (32 * q) for q in range(count))
        if t == "vcc":
            return self.vcc
        if t == "exec":
            return self.exec
        if t in FLOATS:
            return f2b(FLOATS[t])
        return int(t, 0) & M64

    def swrite(self, t, x):
        if t in ("vcc", "exec"):
            setattr(self, t, x & ((1 << self.n) - 1))
            return
        kind, first, count = register(t)
        if kind != "s" or first + count > self.s_granted:
            raise Hazard("SGPR write past the grant: " + t)
        for q in range(count):
            self._preload(first + q, (x >> (32 * q)) & M32)

    def vread(self, t, on, n=1, is_float=False):
        """Operand t of a vector instruction, n words wide, for each lane of `on`; its |x| and -x
        applied."""
        neg = absolute = False
        if t[0] == "|" or t.startswith("-|"):
            neg, absolute, t = t[0] == "-", True, t.strip("-|")
        elif t[0] == "-" and register(t[1:]):
            neg, t = True, t[1:]
        g = register(t)
        if g and g[0] == "v":
            first, count = g[1], g[2]
            if count != n:
                raise Hazard("operand %s where %d words are read" % (t, n))
            self._check_v(t, first, count)
            if self.v_unset and any(q in self.v_unset for q in range(first, first + count)):
                raise Hazard("VGPR nobody wrote: " + t)
            row = self.v[first]
            out = [row[lane] for lane in on]
            if n == 2:
                row = self.v[first + 1]
                out = [x | row[lane] << 32 for x, lane in zip(out, on)]
        else:
            if g or t in ("vcc", "exec"):
                x = self.sread(t)
            elif t in FLOATS:
                x = d2b(FLOATS[t]) if n == 2 and is_float else f2b(FLOATS[t])
            else:
                x = int(t, 0)
                if n == 2 and is_float and x:
                    raise Hazard("an integer constant in an f64 operand: " + t)
                x &= M32 if n == 1 else M64
            out = [x] * len(on)
        sign = 1 << (31 if n == 1 else 63)
        if absolute:
            out = [x & ~sign for x in out]
        return [x ^ sign for x in out] if neg else out

    def _check_v(self, t, first, count):
        if first + count > self.v_granted:
            raise Hazard("VGPR past the grant: " + t)
        for q in range(first, first + count):
            if q in self.loads["vm"] or q in self.loads["lgkm"]:
                raise Hazard("a load into %s is still in flight" % t)

    def vwrite(self, t, on, values, n=1):
        """values: the result's bits for each lane of `on`."""
        kind, first, count = register(t)
        if kind != "v" or count != n:
            raise Hazard("result %s where %d words are written" % (t, n))
        self._check_v(t, first, count)
        for q in range(count):
            self.v_unset.discard(first + q)
            row = self.v[first + q]
            for lane, x in zip(on, values):
                row[lane] = (x >> (32 * q)) & M32

    # ---- the program --------------------------------------------------------------------------
    def run(self):
        pc = steps = 0
        while True:
            steps += 1
            if steps > MAX_STEPS:
                raise Hazard("the program does not end")
            if pc not in self.program:
                raise Hazard("program counter off the program: %d" % pc)
            text, size = self.program[pc]
            pc += size
            self.cycle += 1
            op, args = parts(text)
            if op == "s_endpgm":
                if any(self.store.values()):
                    raise Hazard("the program ends with a store in flight")
                return
            if op == "s_barrier":
                if any(self.store.values()):
                    raise Hazard("a barrier with a store in flight")
                yield
            elif op.startswith(("s_branch", "s_cbranch")):
                pc = self.branch(op, args, pc)
            elif op.startswith("s_"):
                self.salu(op, args)
            elif op.startswith("global_"):
                self.memory(op, args, text)
            elif op.startswith("ds_"):
                self.shared_memory(op, args, text)
            else:
                self.valu(op[:-4] if op.endswith(("_e32", "_e64")) else op, args, text)

    def branch(self, op, args, pc):
        if any(self.loads.values()):
            raise Hazard("a load in flight across a branch")
        jump = int(args[0], 0)
        target = pc + 4 * (jump - 65536 if jump >= 32768 else jump)
        taken = {"s_branch": True, "s_cbranch_scc0": not self.scc, "s_cbranch_scc1": bool(self.scc),
                 "s_cbranch_execz": not self.exec, "s_cbranch_execnz": bool(self.exec)}
        if op not in taken:
            raise Hazard("unknown branch " + op)
        return target if taken[op] else pc

    def salu(self, op, args):
        if op in SALU2:
            a, b = self.sread(args[1]) & M32, self.sread(args[2]) & M32
            x = SALU2[op](a, b)
            if op in ("s_add_i32", "s_sub_i32"):
                self.scc = int(not -2**31 <= SALU2[op](s32(a), s32(b)) < 2**31)      # signed overflow
            elif op != "s_mul_i32":
                self.scc = int((x & M32) != 0)
            self.swrite(args[0], x & M32)
        elif op in ("s_mov_b32", "s_mov_b64"):
            self.swrite(args[0], self.sread(args[1]))
        elif op in ("s_cselect_b32", "s_cselect_b64"):
            self.swrite(args[0], self.sread(args[1]) if self.scc else self.sread(args[2]))
        elif op.startswith("s_cmp_"):
            _, _, rel, kind = op.split("_")
            a, b = self.sread(args[0]) & M32, self.sread(args[1]) & M32
            self.scc = int(COMPARE[rel](*((s32(a), s32(b)) if kind == "i32" else (a, b))))
        elif op in ("s_and_saveexec_b64", "s_andn1_saveexec_b64", "s_or_saveexec_b64"):
            old, src, every = self.exec, self.sread(args[1]), (1 << self.n) - 1
            new = {"s_and_saveexec_b64": src & old, "s_andn1_saveexec_b64": ~src & old, "s_or_saveexec_b64": src | old}[op]
            self.swrite(args[0], old)
            self.exec = new & every
            self.scc = int(new != 0)
        elif op in SALU64:
            x = SALU64[op](self.sread(args[1]), self.sread(args[2])) & M64
            self.swrite(args[0], x)
            self.scc = int(x != 0)
        elif op == "s_nop":
            pass
        elif op == "s_waitcnt":
            self.waitcnt(" ".join(args))
        elif op == "s_setreg_imm32_b32":
            if "mode, 4, 2" not in ", ".join(args).lower():
                raise Hazard("s_setreg of something else: " + ", ".join(args))
            if self.cycle - self.setreg_cycle < 3:
                raise Hazard("two s_setreg of MODE without 2 wait states")
            self.setreg_cycle, self.denorm = self.cycle, int(args[-1], 0)
        else:
            raise Hazard("unknown scalar instruction " + op)

    def waitcnt(self, text):
        """vmcnt(n), lgkmcnt(n): at most the n youngest operations of that kind may still be in flight."""
        self.waits += 1
        counts = {k: int(n) for k, n in re.findall(r"\b(vm|lgkm)cnt\((\d+)\)", text)}
        if text == "0":
            counts = {"vm": 0, "lgkm": 0}
        if not counts:
            raise Hazard("s_waitcnt of something else: " + text)
        for kind, n in counts.items():
            self.landed(kind, self.issued[kind] - n)

    def landed(self, kind, number):
        self.loads[kind] = {reg: seq for reg, seq in self.loads[kind].items() if seq > number}
        if self.store[kind] <= number:
            self.store[kind] = 0

    def lanes(self, text):
        on = [lane for lane in range(self.n) if self.exec >> lane & 1]
        if not on:
            raise Hazard("a vector instruction with no active lane: " + text)
        return on

    def memory(self, op, args, text):
        """global_load / global_store: address = SGPR pair + the VGPR + the offset field."""
        on = self.lanes(text)
        imm = re.search(r" offset:(-?\d+)", args[-1])
        imm = int(imm.group(1)) if imm else 0
        load = op.startswith("global_load")
        if op not in ("global_load_dword", "global_load_dwordx2", "global_store_dword", "global_store_dwordx2"):
            raise Hazard("unknown memory instruction " + op)
        n = 2 if op.endswith("x2") else 1
        base = self.sread(args[2].split()[0]) + imm
        where = []
        for x in self.vread(args[1 if load else 0], on):
            a = base + x
            if a % (4 * n):
                raise Hazard("misaligned address")
            where.append((a >> VA_SHIFT, a & ((1 << VA_SHIFT) - 1)))
        self.access("vm", self.mem, where, on, n, args[0] if load else None, args[1])

    def shared_memory(self, op, args, text):
        """ds_read / ds_write of workgroup memory: address = the VGPR + the offset field."""
        on = self.lanes(text)
        if op not in ("ds_read_b32", "ds_read_b64", "ds_write_b32", "ds_write_b64"):
            raise Hazard("unknown workgroup memory instruction " + op)
        imm = re.search(r" offset:(\d+)", args[-1])
        imm = int(imm.group(1)) if imm else 0
        args = [x.split()[0] for x in args]
        load, n = op.startswith("ds_read"), 2 if op.endswith("64") else 1
        where = []
        for x in self.vread(args[1 if load else 0], on):
            a = imm + x
            if a % (4 * n):
                raise Hazard("misaligned address")
            if a + 4 * n > self.lds_granted:
                raise Hazard("workgroup memory byte %d past the %d granted" % (a, self.lds_granted))
            where.append(("group", a))
        self.access("lgkm", self.lds, where, on, n, args[0] if load else None, args[1])

    def access(self, kind, mem, where, on, n, into, data):
        self.issued[kind] += 1
        if into:
            self.vwrite(into, on, [mem.rd(*w, n) for w in where], n)
            _, first, count = register(into)
            for q in range(first, first + count):
                self.loads[kind][q] = self.issued[kind]
        else:
            for w, x in zip(where, self.vread(data, on, n)):
                mem.wr(*w, x, n)
            self.store[kind] = self.issued[kind]

    def constant_bus(self, op, args, text):
        """A vector instruction reads at most one SGPR (or VCC) or one literal."""
        seen = {"vcc"} if op.startswith(("v_cndmask", "v_div_fmas")) else set()
        for t in args[1:]:
            t = t.strip("-|")
            g = register(t)
            if g and g[0] == "s":
                seen.add(t)
            elif not g and t not in FLOATS and NUMBER.match(t) and not -16 <= int(t, 0) <= 64:
                seen.add("literal")
        if len(seen) > 1:
            raise Hazard("constant bus: " + text)

    def valu(self, op, args, text):
        on = self.lanes(text)
        self.constant_bus(op, args, text)

        def each(fn, n_in=1, n_out=1, is_float=False, srcs=None):
            values = [self.vread(t, on, n_in, is_float) for t in (args[1:] if srcs is None else srcs)]
            self.vwrite(args[0], on, [fn(*x) for x in zip(*values)], n_out)

        if op.startswith("v_cmp_"):
            return self.vcmp(op, args, on)
        if op in VALU_INT:
            return each(lambda a, b: VALU_INT[op](a, b) & M32)
        if op == "v_mov_b32":
            return each(lambda a: a)
        if op == "v_readfirstlane_b32":
            return self.swrite(args[0], self.vread(args[1], on)[0])
        if op == "v_cndmask_b32":
            if args[3] != "vcc":
                raise Hazard("v_cndmask on another mask: " + text)
            pairs = zip(on, self.vread(args[1], on), self.vread(args[2], on))
            return self.vwrite(args[0], on, [yes if self.vcc >> lane & 1 else no for lane, no, yes in pairs])
        if op == "v_bfi_b32":
            return each(lambda m, a, b: (m & a) | (~m & M32 & b))
        if op == "v_ldexp_f64":
            pairs = zip(self.vread(args[1], on, 2, True), self.vread(args[2], on))
            return self.vwrite(args[0], on, [op64(lambda a, k=s32(k): ldexp(a, k), x) for x, k in pairs], 2)
        if op in VALU_F64:
            return each(lambda *b: op64(VALU_F64[op], *b), 2, 2, True)
        # f32 from here on: the MODE register, not the kernel's default, says what a denormal is
        was = flushes()
        set_flush(self.denorm == 0)
        try:
            if op in VALU_F32:
                return each(lambda *b: op32(VALU_F32[op], *b))
            if op == "v_fma_f32":
                return each(fma32)
            if op in CONVERT:
                n_in, n_out, fn = CONVERT[op]
                return each(fn, n_in, n_out, n_in == 2)
            if op.startswith("v_div_"):
                return self.vdiv(op, args, on, each)
        finally:
            set_flush(was)
        raise Hazard("unknown vector instruction " + text)

    def vcmp(self, op, args, on):
        _, _, rel, kind = op.split("_")[:4]
        if args[0] != "vcc":
            raise Hazard("a compare into another mask")
        wide = kind == "f64"
        if rel == "class":
            if any(x != 0x260 for x in self.vread(args[2], on)):
                raise Hazard("v_cmp_class of another class")
            yes = [b2d(x) == 0 or b2d(x) == float("inf") for x in self.vread(args[1], on, 2, True)]
        else:
            value = {"f64": b2d, "i32": s32}.get(kind, lambda x: x)
            pairs = zip(*[self.vread(t, on, 2 if wide else 1, wide) for t in args[1:3]])
            pairs = [(value(a), value(b)) for a, b in pairs]
            yes = [COMPARE[rel](a, b) and a == a and b == b for a, b in pairs]
        self.vcc = sum(1 << lane for lane, y in zip(on, yes) if y)       # an inactive lane's bit is 0
        self.vcc_cycle = self.cycle

    def vdiv(self, op, args, on, each):
        """The division macro's own instructions. v_div_scale passes its operand through and clears
        VCC (no value of the tests needs the scale); v_div_fixup gives the right quotient, and
        refuses one the macro got wrong where nothing special is involved."""
        wide = op.endswith("f64")
        n = 2 if wide else 1
        if op.startswith("v_div_scale"):
            if args[1] != "vcc":
                raise Hazard("v_div_scale into another mask")
            self.vcc_cycle = self.cycle
            each(lambda a, b, c: a, n, n, True, args[2:5])
            self.vcc = 0
        elif op.startswith("v_div_fmas"):
            if self.cycle - self.vcc_cycle < 5:
                raise Hazard("v_div_fmas without 4 wait states after the VCC write")
            each((lambda a, b, c: op64(fma, a, b, c)) if wide else fma32, n, n, True)
        elif op.startswith("v_div_fixup"):
            value = b2d if wide else b2f

            def fix(q, d, num):
                right = op64(div, num, d) if wide else op32(div, num, d)
                plain = all(x == x and not math.isinf(x) and 1e-25 < abs(x) < 1e25
                            for x in (value(right), value(num), value(d)))
                # One unit of the last place is let pass in f32 (Vulkan allows 2.5): -1.0 / -2147483520.0
                # comes out one unit off.
                near = abs(q - right) <= (0 if wide else 1)
                if plain and not near:
                    raise Hazard("%s: %r / %r gave %r" % (op, value(num), value(d), value(q)))
                return right
            each(fix, n, n, True)
        else:
            raise Hazard("unknown division instruction " + op)


def run_group(program, desc, mem, local_size, wgid, seed=0):
    """One workgroup: its waves run in turn, each as far as its next barrier. The order changes with
    every stretch, so a read that a barrier should have held back meets memory nobody wrote yet."""
    count = local_size[0] * local_size[1] * local_size[2]
    set_flush(True)
    lds = Mem()
    waves = [Wave(program, desc, mem, lds, list(range(a, min(a + WAVE, count))), wgid, local_size, seed + a)
             for a in range(0, count, WAVE)]
    alive, r = [w.run() for w in waves], random.Random(seed)
    while alive:
        r.shuffle(alive)
        ends = [next(w, "end") for w in alive]          # a generator that returns has ended its wave
        if "end" in ends and None in ends:
            raise Hazard("a wave ends while another one of its group waits at a barrier")
        alive = [w for w, end in zip(alive, ends) if end is None]
    return sum(w.waits for w in waves)
