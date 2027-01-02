"""sm75.py — runs an SM75 compute program (Turing) from its 128-bit instructions.

It decodes the instructions itself, and keeps a program counter per thread as the hardware does:
threads split at a branch and meet again at a BSYNC. Beside the values it checks what an emulator
usually forgives, and raises `Hazard` for it:
  - a result read before its stall count or its scoreboard says it is there, and a register
    written over while an older read or write of it is open;
  - a register or predicate nobody wrote, one past the program's count, an odd register pair;
  - a BSYNC that no thread can leave, a BAR that not every thread reaches, two different BARs reached
    at once, and a program that does not end;
  - workgroup memory past what the program says it has, or read before anything wrote it.

The warps of a group run one after another in a random order, each as far as its next BAR, so a read that
a barrier should have held back meets memory nobody wrote yet.

It covers the instructions mabda emits; any other one is a Hazard too.
"""
import math
import random

from spv import (M32, M64, Hazard, Mem, add, b2d, b2f, cn32, cn64, d2b, div, f2b, ffloor, fma, fma32, fmax,
                 fmin, fsqrt, mul, op32, op64, s32, set_flush, sub, toi)

MAX_STEPS = 400000
RZ, PT, URZ = 255, 7, 63
WARP = 32
CBUF_BASE = 0x160         # the constant-buffer byte where binding 0's address stands


def bits(w, lo, n):
    return (w >> lo) & ((1 << n) - 1)


# Opcodes of one form (12 bits), and the ones whose bits 9..11 say where the operands stand (9 bits).
FIXED = {0x919: "S2R", 0x981: "LDG", 0x986: "STG", 0xAB9: "ULDC", 0x947: "BRA", 0x94D: "EXIT",
         0x918: "NOP", 0x355: "BCLEAR", 0x945: "BSSY", 0x941: "BSYNC", 0x984: "LDS", 0x988: "STS",
         0xB1D: "BAR", 0x992: "MEMBAR"}
FORMED = {0x20: "FMUL", 0x21: "FADD", 0x23: "FFMA", 9: "FMNMX", 0x10: "IADD3", 0x12: "LOP3", 0x19: "SHF",
          0x24: "IMAD", 0x27: "IMADHI", 0xC: "ISETP", 7: "SEL", 2: "MOV", 0x105: "F2I", 0x106: "I2F",
          0x107: "FRND", 0x108: "MUFU", 0x28: "DMUL", 0x29: "DADD", 0x2A: "DSETP", 0x2B: "DFMA",
          0x110: "F2F", 0x111: "F2I64", 0x112: "I2F64", 0x113: "FRND64"}
# The pipe an operation runs in: how long its result takes, and whether a scoreboard must say so.
ALU, FMA, DECOUPLED, F64 = "alu", "fma", "decoupled", "f64"
PIPE = {**dict.fromkeys(("IADD3", "LOP3", "SHF", "ISETP", "SEL", "MOV", "FMNMX"), ALU),
        **dict.fromkeys(("FADD", "FMUL", "FFMA", "IMAD", "IMADHI"), FMA),
        **dict.fromkeys(("DADD", "DMUL", "DFMA", "DSETP"), F64)}

# What a TU116 gives for the floats that have no integer, or are at the edge of one: asked on 2027-01-01 (nouveau), one
# instruction of mabda's for each column, which nvdisasm reads as F2I.U32.F64.TRUNC, F2I.F64.TRUNC, F2I.U32.TRUNC.NTZ and
# F2I.TRUNC.NTZ. SPIR-V leaves open what a NaN, an infinity and a number that does not fit gives: this is no promise
# to a program. A signalling NaN and one with every bit set gave the same. Every other float was cut toward zero.
NAN = float("nan")
TU116_F2I = (  # the f64, the f32 (the next one toward zero or past the edge), then u32(f64), i32(f64), u32(f32), i32(f32)
    (NAN, NAN, 0x80000000, 0x80000000, 0, 0),
    (-NAN, -NAN, 0x80000000, 0x80000000, 0, 0),
    (math.inf, math.inf, 0xFFFFFFFF, 0x7FFFFFFF, 0xFFFFFFFF, 0x7FFFFFFF),
    (-math.inf, -math.inf, 0, 0x80000000, 0, 0x80000000),
    (-0.0, -0.0, 0, 0, 0, 0),
    (-0.5, -0.5, 0, 0, 0, 0),
    (-1.0, -1.0, 0, 0xFFFFFFFF, 0, 0xFFFFFFFF),
    (2.0**31 - 1, 2.0**31 - 128, 0x7FFFFFFF, 0x7FFFFFFF, 0x7FFFFF80, 0x7FFFFF80),
    (2.0**31, 2.0**31, 0x80000000, 0x7FFFFFFF, 0x80000000, 0x7FFFFFFF),
    (-2.0**31, -2.0**31, 0, 0x80000000, 0, 0x80000000),
    (-2.0**31 - 1, -2.0**31 - 256, 0, 0x80000000, 0, 0x80000000),
    (2.0**32 - 1, 2.0**32 - 256, 0xFFFFFFFF, 0x7FFFFFFF, 0xFFFFFF00, 0x7FFFFFFF),
    (2.0**32, 2.0**32, 0xFFFFFFFF, 0x7FFFFFFF, 0xFFFFFFFF, 0x7FFFFFFF),
    (1e30, 1e30, 0xFFFFFFFF, 0x7FFFFFFF, 0xFFFFFFFF, 0x7FFFFFFF),
)


def f2i(w, x, wide):
    """F2I of the float x, an f64 where `wide`, by TU116_F2I: held inside the integer's range; a NaN is 0 with .NTZ (bit 77)
    and 0x80000000 without it, for a u32 too."""
    ntz = bits(w, 77, 1)
    if ntz == wide:
        raise Hazard("F2I of an %s .NTZ: no card was asked what a NaN gives there" % ("f64 with" if wide else "f32 without"))
    return toi(x, *((-2**31, 2**31 - 1) if bits(w, 72, 1) else (0, M32)), 0 if ntz else 0x80000000) & M32


def latency(writer, reader):
    """Cycles from a fixed-latency write to a read, by the two pipes."""
    if writer == F64:
        return 8 if reader == F64 else 9
    if reader in (F64, DECOUPLED):
        return 6
    return 4 if writer == reader else 5


def decode(w):
    low = bits(w, 0, 12)
    d = {"raw": w, "guard": bits(w, 12, 3), "guard_not": bits(w, 15, 1), "stall": bits(w, 105, 4),
         "wr_sb": bits(w, 110, 3), "rd_sb": bits(w, 113, 3), "wait": bits(w, 116, 6),
         "d": bits(w, 16, 8), "a": bits(w, 24, 8)}
    if low in FIXED:
        d["op"] = FIXED[low]
        return d
    if low & 0x1FF not in FORMED:
        raise Hazard("unknown opcode 0x%03x" % low)
    d["op"] = FORMED[low & 0x1FF]
    form = low >> 9
    if form == 1:
        d["b"], d["c"] = ("r", bits(w, 32, 8)), ("r", bits(w, 64, 8))
    elif form == 4:
        d["b"], d["c"] = ("i", bits(w, 32, 32)), ("r", bits(w, 64, 8))
    elif form == 2:
        d["b"], d["c"] = ("r", bits(w, 64, 8)), ("i", bits(w, 32, 32))
    else:
        raise Hazard("unknown operand form %d" % form)
    return d


class Thread:
    def __init__(self, index, lid, r):
        self.index, self.lid = index, lid
        self.R = [r.getrandbits(32) for _ in range(256)]
        self.P = [r.getrandbits(1) for _ in range(7)]
        self.written = set()       # registers with a value
        self.ready = {}            # register -> (cycle, pipe) of its last fixed-latency write
        self.open_w = {}           # register (or ("P", n)) -> scoreboard of a write not waited for
        self.open_r = {}           # register -> scoreboard of a read not waited for
        self.pred = {}             # predicate -> (cycle, pipe) of its last write
        self.B = [set() for _ in range(16)]
        self.time = self.now = 0


class Group:
    """The threads of one workgroup, and the program they run."""

    def __init__(self, sass, regs, shared, bars, mem, local_size, wgid, seed):
        """shared: bytes of workgroup memory; bars: may the program hold a BAR?"""
        r = self.r = random.Random(seed)
        count = local_size[0] * local_size[1] * local_size[2]
        x, y, _ = local_size
        self.code = [decode(int.from_bytes(sass[i:i + 16], "little")) for i in range(0, len(sass), 16)]
        self.T = [Thread(i, (i % x, i // x % y, i // (x * y)), r) for i in range(count)]
        self.mem, self.wgid, self.regs, self.U = mem, wgid, regs, {}
        self.lds, self.shared, self.bars = Mem(), shared + 255 & ~255, bars

    # ---- which threads run what ---------------------------------------------------------------
    def run(self):
        everyone = range(len(self.T))
        ready = [(0, frozenset(everyone[a:a + WARP])) for a in range(0, len(self.T), WARP)]
        self.r.shuffle(ready)
        # parked: at a BSYNC; stopped: at a BAR, as (where to go on, threads)
        parked, done, stopped = {}, set(), []
        steps = 0
        while ready or parked or stopped:
            if not ready:
                free = self.release(parked, done)
                ready = [free] if free else self.start_again(stopped, len(everyone) - len(done))
            pc, group = ready.pop()
            while True:
                steps += 1
                if steps > MAX_STEPS:
                    raise Hazard("the program does not end")
                i = self.code[pc]
                op = i["op"]
                on = {t for t in group if self.guard(t, i)}
                for t in group:
                    self.tick(self.T[t], i)
                if op == "BRA":
                    target = pc + 1 + self.relative(i, 48) * 4 // 16
                    if target == pc and on == group:
                        raise Hazard("a branch to itself")
                    if on and on != group:
                        ready.append((target, frozenset(on)))
                        group = frozenset(group - on)
                        pc += 1
                    else:
                        pc = target if on else pc + 1
                    continue
                if op == "EXIT":
                    done |= on
                    group = frozenset(group - on)
                    if not group:
                        break
                elif op == "BCLEAR":
                    for t in group:
                        self.T[t].B[bits(i["raw"], 24, 4)] = set()
                elif op == "BSSY":
                    if self.code[pc + self.relative(i, 30) * 4 // 16]["op"] != "BSYNC":
                        raise Hazard("a BSSY that names no BSYNC")
                    for t in group:
                        self.T[t].B[bits(i["raw"], 16, 4)] |= group
                elif op == "BSYNC":
                    key = (pc, bits(i["raw"], 16, 4))
                    parked[key] = parked.get(key, frozenset()) | group
                    group = self.leave(parked, key, done)
                    if not group:
                        break
                elif op == "NOP":
                    if self.code[pc - 1]["op"] not in ("BAR", "MEMBAR"):
                        raise Hazard("the program runs into its padding")
                elif op in ("BAR", "MEMBAR"):
                    self.check_stop(i, self.code[pc + 1])
                    if op == "BAR":
                        stopped.append((pc + 1, group))
                        break
                else:
                    for t in on:
                        self.execute(self.T[t], i)
                pc += 1

    @staticmethod
    def relative(i, n):
        rel = bits(i["raw"], 34, n)
        return rel - (1 << n) if rel >> (n - 1) else rel

    def leave(self, parked, key, done):
        """The threads that may go on past BSYNC `key`: every thread they wait for is there or gone."""
        there = parked[key]
        free = frozenset(t for t in there if self.T[t].B[key[1]] - done <= there)
        if free == there:
            del parked[key]
        else:
            parked[key] = there - free
        return free

    def release(self, parked, done):
        """The next threads that can leave a BSYNC, or None."""
        for key in list(parked):
            free = self.leave(parked, key, done)
            if free:
                return key[0] + 1, free
        return None

    def start_again(self, stopped, alive):
        """Every thread that has not ended stands at one BAR: they go on, in another order."""
        if sum(len(group) for _, group in stopped) != alive:
            raise Hazard("no thread can leave its BSYNC" + " or its BAR" * bool(stopped))
        if len({pc for pc, _ in stopped}) != 1:
            raise Hazard("the threads of a group stand at different BARs")
        out = stopped[:]
        stopped.clear()
        self.r.shuffle(out)
        return out

    def check_stop(self, i, behind):
        if i["op"] == "BAR" and not self.bars:
            raise Hazard("a BAR in a program that says it has none")
        if bits(i["raw"], 16, 60) or bits(i["raw"], 79, 26) or i["op"] == "BAR" and bits(i["raw"], 76, 3):
            raise Hazard("unknown form of " + i["op"])
        if i["stall"] < 5 or behind["op"] != "NOP" or behind["stall"] < 2:
            raise Hazard("%s without the cycles it takes" % i["op"])

    # ---- time, scoreboards --------------------------------------------------------------------
    def tick(self, t, i):
        for sb in range(6):
            if i["wait"] >> sb & 1:
                t.open_w = {r: q for r, q in t.open_w.items() if q != sb}
                t.open_r = {r: q for r, q in t.open_r.items() if q != sb}
        t.now = t.time
        t.time += i["stall"] or 1

    def read(self, t, i, r, pipe):
        if r == RZ:
            return 0
        if r not in t.written:
            raise Hazard("R%d, which nobody wrote" % r)
        if r in t.open_w:
            raise Hazard("R%d read before its scoreboard" % r)
        if r in t.ready and t.now < t.ready[r][0] + latency(t.ready[r][1], pipe):
            raise Hazard("R%d read too early" % r)
        if i["rd_sb"] != 7:
            t.open_r[r] = i["rd_sb"]
        return t.R[r]

    def write(self, t, i, r, x, pipe):
        if r == RZ:
            return
        if self.regs > 4 and r >= self.regs - 2:
            raise Hazard("R%d past the program's %d registers" % (r, self.regs))
        if r in t.open_w and t.open_w[r] != i["wr_sb"]:
            raise Hazard("R%d written over an open write" % r)
        if r in t.open_r and t.open_r[r] != i["rd_sb"]:
            raise Hazard("R%d written over an open read" % r)
        t.R[r] = x & M32
        t.written.add(r)
        if pipe in (DECOUPLED, F64):
            if i["wr_sb"] == 7:
                raise Hazard("%s without a write scoreboard" % i["op"])
            t.open_w[r] = i["wr_sb"]
            t.ready.pop(r, None)
        else:
            t.ready[r] = (t.now, pipe)

    def guard(self, t, i):
        """Is the thread's guard predicate true? (Asked before the instruction's own waits count.)"""
        if i["guard"] == PT:
            return not i["guard_not"]
        t = self.T[t]
        return self.predicate(t, i, i["guard"], t.time, {ALU: 12, F64: 15}, i["wait"]) != bool(i["guard_not"])

    def predicate(self, t, i, p, now, need, waited=0):
        if p not in t.pred:
            raise Hazard("P%d, which nobody wrote" % p)
        when, pipe = t.pred[p]
        if now < when + need[pipe]:
            raise Hazard("P%d read too early" % p)
        if ("P", p) in t.open_w and not waited >> t.open_w[("P", p)] & 1:
            raise Hazard("P%d read before its scoreboard" % p)
        return bool(t.P[p])

    def set_predicate(self, t, i, p, v, pipe):
        if ("P", p) in t.open_w and t.open_w[("P", p)] != i["wr_sb"]:
            raise Hazard("P%d written over an open write" % p)
        t.P[p], t.pred[p] = int(v), (t.now, pipe)
        t.open_w.pop(("P", p), None)
        if pipe == F64:
            if i["wr_sb"] == 7:
                raise Hazard("DSETP without a write scoreboard")
            t.open_w[("P", p)] = i["wr_sb"]

    # ---- one instruction, one thread ----------------------------------------------------------
    def execute(self, t, i):
        op, w = i["op"], i["raw"]
        pipe = PIPE.get(op, DECOUPLED)

        def reg(r):
            return self.read(t, i, r, pipe)

        def pair(r):
            if r == RZ:
                return 0
            if r % 2:
                raise Hazard("an odd register pair R%d" % r)
            return reg(r) | reg(r + 1) << 32

        def src(x):
            return x[1] if x[0] == "i" else reg(x[1])

        def put(x):
            self.write(t, i, i["d"], x, pipe)

        def put2(x):
            if i["d"] % 2:
                raise Hazard("an odd register pair R%d" % i["d"])
            self.write(t, i, i["d"], x & M32, pipe)
            self.write(t, i, i["d"] + 1, x >> 32, pipe)

        if op == "ULDC":
            self.U[bits(w, 16, 6)] = (bits(w, 38, 16) - CBUF_BASE) // 8
        elif op == "S2R":
            special = {0x21: t.lid[0], 0x22: t.lid[1], 0x23: t.lid[2], 0x25: self.wgid[0], 0x26: self.wgid[1], 0x27: self.wgid[2]}
            if bits(w, 72, 8) not in special:
                raise Hazard("unknown special register 0x%02x" % bits(w, 72, 8))
            put(special[bits(w, 72, 8)])
        elif op in ("LDG", "STG"):
            self.memory(t, i, reg, pair, put, put2)
        elif op in ("LDS", "STS"):
            self.shared_memory(i, reg, pair, put, put2)
        elif op == "MOV":
            put(src(i["b"]))
        elif op == "IADD3":
            b = src(i["b"])
            put(reg(i["a"]) + (-b if i["b"][0] == "r" and bits(w, 63, 1) else b) + src(i["c"]))
        elif op == "IMAD":
            put(reg(i["a"]) * src(i["b"]) + src(i["c"]))
        elif op == "IMADHI":
            put((reg(i["a"]) * src(i["b"]) >> 32) + src(i["c"]))
        elif op == "LOP3":
            a, b, c, lut, x = reg(i["a"]), src(i["b"]), src(i["c"]), bits(w, 72, 8), 0
            for k in range(8):
                if lut >> k & 1:
                    x |= (a if k & 4 else ~a) & (b if k & 2 else ~b) & (c if k & 1 else ~c)
            put(x & M32)
        elif op == "SHF":
            self.shift(t, i, reg, src, put)
        elif op == "ISETP":
            a, b = reg(i["a"]), src(i["b"])
            if bits(w, 73, 1):
                a, b = s32(a), s32(b)
            self.set_predicate(t, i, bits(w, 81, 3), compare(bits(w, 76, 3), a, b), pipe)
        elif op == "DSETP":
            a, b, rel = b2d(pair(i["a"])), b2d(pair(bits(w, 32, 8))), bits(w, 76, 4)
            nan = a != a or b != b
            self.set_predicate(t, i, bits(w, 81, 3), nan if rel == 8 else not nan and compare(rel, a, b), pipe)
        elif op == "SEL":
            p = self.predicate(t, i, bits(w, 87, 3), t.now, {ALU: 4, F64: 9}) != bool(bits(w, 90, 1))
            a, b = reg(i["a"]), src(i["b"])
            put(a if p else b)
        elif pipe == F64 or op in ("F2F", "F2I64", "I2F64", "FRND64"):
            self.double(i, reg, pair, put, put2)
        else:
            self.single(i, reg, src, put)

    def memory(self, t, i, reg, pair, put, put2):
        """LDG / STG: address = the uniform register's buffer + Ra + the 24-bit offset."""
        w, load = i["raw"], i["op"] == "LDG"
        size = {4: 1, 5: 2}.get(bits(w, 73, 3))
        u = bits(w, 32, 6) if load else bits(w, 64, 6)
        if size is None or u not in self.U:
            raise Hazard("%s of an unknown size, or through an unset UR%d" % (i["op"], u))
        imm = bits(w, 40, 24)
        imm -= 1 << 24 if imm >> 23 else 0
        at = (reg(i["a"]) + imm) & M32 if i["a"] != RZ else imm
        if at % (4 * size):
            raise Hazard("misaligned address")
        if load:
            x = self.mem.rd(self.U[u], at, size)
            (put2 if size == 2 else put)(x)
        else:
            data = bits(w, 32, 8)
            self.mem.wr(self.U[u], at, pair(data) if size == 2 else reg(data), size)

    def shared_memory(self, i, reg, pair, put, put2):
        """LDS / STS: address = Ra + URZ + the 24-bit offset, inside the group's own memory."""
        w, load = i["raw"], i["op"] == "LDS"
        size = {4: 1, 5: 2}.get(bits(w, 73, 3))
        if size is None or bits(w, 32 if load else 64, 6) != URZ or not bits(w, 91, 1) or bits(w, 78, 2) or bits(w, 87, 1):
            raise Hazard("unknown form of " + i["op"])
        at = ((0 if i["a"] == RZ else reg(i["a"])) + bits(w, 40, 24)) & M32
        if at % (4 * size):
            raise Hazard("misaligned address")
        if at + 4 * size > self.shared:
            raise Hazard("workgroup memory byte %d past the %d there are" % (at, self.shared))
        if load:
            (put2 if size == 2 else put)(self.lds.rd("group", at, size))
        else:
            data = bits(w, 32, 8)
            self.lds.wr("group", at, pair(data) if size == 2 else reg(data), size)

    def shift(self, t, i, reg, src, put):
        w = i["raw"]
        lo, n, hi = reg(i["a"]), src(i["b"]), reg(i["c"][1])
        n = n & 31 if bits(w, 75, 1) else min(n, 32)
        if not bits(w, 76, 1):
            if bits(w, 73, 2) != 3 or bits(w, 80, 1) or i["c"][1] != RZ:
                raise Hazard("unknown SHF.L")
            return put(lo << n)
        if not bits(w, 80, 1) or i["a"] != RZ:
            raise Hazard("unknown SHF.R")
        return put((s32(hi) if bits(w, 73, 2) == 2 else hi) >> n)

    def single(self, i, reg, src, put):
        op, w = i["op"], i["raw"]
        if op == "FADD":
            b = src(i["b"])
            if i["c"][0] == "i":
                b = src(i["c"])
            elif bits(w, 63, 1):
                b ^= 0x80000000
            put(op32(add, reg(i["a"]), b))
        elif op == "FMUL":
            put(op32(mul, reg(i["a"]), src(i["b"])))
        elif op == "FFMA":
            put(fma32(reg(i["a"]), src(i["b"]), src(i["c"])))
        elif op == "FMNMX":
            put(op32(fmax if bits(w, 90, 1) else fmin, reg(i["a"]), src(i["b"])))
        elif op == "MUFU":
            fn = bits(w, 74, 6)
            if fn in (6, 7):       # the high words of 1 / x and 1 / sqrt(x), to about 22 bits
                x = b2d(src(i["b"]) << 32)
                r = div(1.0, x) if fn == 6 else (1 / math.sqrt(x) if x > 0 else float("nan"))
                return put(d2b(r * (1 + 2**-22)) >> 32)
            if fn not in (4, 8):
                raise Hazard("unknown MUFU function %d" % fn)
            put(op32({4: lambda a: div(1.0, a) * (1 - 2**-24), 8: fsqrt}[fn], src(i["b"])))
        elif op == "FRND":
            if bits(w, 78, 2) != 1:
                raise Hazard("FRND toward another way than down")
            put(op32(ffloor, src(i["b"])))
        elif op == "F2I":
            put(f2i(w, b2f(src(i["b"])), False))
        elif op == "I2F":
            x = src(i["b"])
            put(f2b(float(s32(x) if bits(w, 74, 1) else x)))
        else:
            raise Hazard("unknown operation " + op)

    def double(self, i, reg, pair, put, put2):
        op, w = i["op"], i["raw"]
        b, c = bits(w, 32, 8), bits(w, 64, 8)
        if op == "F2I64":
            put(f2i(w, b2d(pair(b)), True))
        elif op == "I2F64":
            x = reg(b)
            put2(d2b(float(s32(x) if bits(w, 74, 1) else x)))
        elif op == "F2F":
            if bits(w, 75, 2) == 3:
                return put2(cn64(d2b(b2f(reg(b)))))
            put(cn32(f2b(b2d(pair(b)))))
        elif op == "FRND64":
            put2(op64(ffloor if bits(w, 78, 2) == 1 else nearest_even, pair(b)))
        elif op == "DADD":
            put2(op64(sub if bits(w, 75, 1) else add, pair(i["a"]), pair(c)))
        elif op == "DMUL":
            put2(op64(mul, pair(i["a"]), pair(b)))
        elif op == "DFMA":
            put2(op64(fma, pair(i["a"]) ^ (bits(w, 72, 1) << 63) & M64, pair(b), pair(c)))
        else:
            raise Hazard("unknown operation " + op)


def compare(rel, a, b):
    table = {1: a < b, 2: a == b, 3: a <= b, 4: a > b, 5: a < b or a > b, 6: a >= b}
    if rel not in table:
        raise Hazard("unknown relation %d" % rel)
    return table[rel]


def nearest_even(x):
    if x != x or math.isinf(x) or abs(x) >= 2**52:
        return x
    return math.copysign(float(round(x)), x)


def run_group(sass, desc, mem, local_size, wgid, seed=0):
    """One workgroup of a compiled program: `sass` its instructions, `desc` what the module's record says:
    its register count, the bytes of workgroup memory, whether it has a BAR."""
    set_flush(False)
    Group(sass, *desc, mem, local_size, wgid, seed).run()
