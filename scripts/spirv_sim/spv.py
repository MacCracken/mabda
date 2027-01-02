"""spv.py — what both simulators and the kernel generator share: IEEE bit patterns, the value of
each operation as GLSL.std.450 and the two cards define it, and a small SPIR-V assembler (`Mod`).

A u32 / i32 / f32 value is its 32 bits as a Python int, an f64 its 64 bits, a bool True or False, a
vector a tuple. f32 denormals: GFX9 kernels run with them FLUSHED (FLOAT_MODE 0xC0), SM75 kernels
keep them. `set_flush` says which card the next f32 operations belong to.
"""
import math
import struct
from fractions import Fraction

M32 = 0xFFFFFFFF
M64 = 0xFFFFFFFFFFFFFFFF


class Hazard(Exception):
    """The program did something the hardware gives no answer for: a read of a load still in
    flight, a register nobody wrote, one past the grant, a wait state or a scoreboard missed."""


# ---- bits <-> floats --------------------------------------------------------------------------
def s32(x):
    x &= M32
    return x - (1 << 32) if x >> 31 else x


def f2b(f):
    """The f32 bits of a Python float (rounded to nearest even; past the range, an infinity)."""
    try:
        return struct.unpack("<I", struct.pack("<f", f))[0]
    except OverflowError:
        return 0x7F800000 if f > 0 else 0xFF800000


def b2f(b):
    return struct.unpack("<f", struct.pack("<I", b & M32))[0]


def d2b(d):
    return struct.unpack("<Q", struct.pack("<d", d))[0]


def b2d(b):
    return struct.unpack("<d", struct.pack("<Q", b & M64))[0]


_flush = True


def set_flush(on):
    """f32 denormals: True flushes them, in and out (GFX9); False keeps them (SM75)."""
    global _flush
    _flush = on


def flushes():
    return _flush


def fl(b):
    """An f32 operand or result under the card's denormal rule."""
    if _flush and (b & 0x7F800000) == 0:
        return b & 0x80000000
    return b


def cn32(b):
    """One bit pattern for every f32 NaN, so that two right answers compare equal."""
    return 0x7FC00000 if (b & 0x7FFFFFFF) > 0x7F800000 else b


def cn64(b):
    return 0x7FF8000000000000 if (b & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000 else b


def op32(fn, *bits):
    """fn over f32 operands, rounded once to f32. Right for + - * / sqrt: a double holds enough."""
    try:
        r = fn(*[b2f(fl(x)) for x in bits])
    except (ValueError, OverflowError):
        r = float("nan")
    return cn32(fl(f2b(r)))


def op64(fn, *bits):
    try:
        r = fn(*[b2d(x) for x in bits])
    except OverflowError:
        r = float("inf")
    except ValueError:
        r = float("nan")
    return cn64(d2b(r))


# ---- operations over Python floats ------------------------------------------------------------
def add(a, b):
    return a + b


def sub(a, b):
    return a - b


def mul(a, b):
    return a * b


def div(a, b):
    if b == 0:
        if a == 0 or a != a:
            return float("nan")
        return math.copysign(float("inf"), math.copysign(1, a) * math.copysign(1, b))
    return a / b


def fmin(a, b):
    if a != a:
        return b
    if b != b:
        return a
    if a == b == 0:
        return a if math.copysign(1, a) < 0 else b
    return a if a < b else b


def fmax(a, b):
    if a != a:
        return b
    if b != b:
        return a
    if a == b == 0:
        return b if math.copysign(1, a) < 0 else a
    return a if a > b else b


def _fma_exact(a, b, c):
    """a * b + c rounded once (math.fma came with Python 3.13). Fraction -> float rounds right."""
    if math.isinf(c) and not (math.isinf(a) or math.isinf(b) or a != a or b != b):
        return c
    if any(v != v or math.isinf(v) for v in (a, b, c)):
        return a * b + c
    e = Fraction(a) * Fraction(b) + Fraction(c)
    if e == 0:
        return a * b + c if (a == 0 or b == 0) else 0.0
    try:
        r = float(e)
    except OverflowError:
        return math.copysign(float("inf"), 1 if e > 0 else -1)
    return math.copysign(r, 1 if e > 0 else -1)


def fma(a, b, c):
    try:
        return math.fma(a, b, c)
    except (AttributeError, OverflowError):
        return _fma_exact(a, b, c)
    except ValueError:
        return float("nan")


def fma32(a, b, c):
    """The f32 fma, rounded ONCE: through a double it would round twice, so the neighbours of the
    double's answer are compared with the exact value."""
    a, b, c = fl(a), fl(b), fl(c)
    x, y, z = b2f(a), b2f(b), b2f(c)
    if any(v != v or math.isinf(v) for v in (x, y, z)):
        return cn32(f2b(fma(x, y, z)))
    e = Fraction(x) * Fraction(y) + Fraction(z)
    near = f2b(fma(x, y, z))
    if e == 0:
        return near
    best = near
    for q in (near - 1, near, near + 1):
        if q < 0 or (q & 0x7F800000) == 0x7F800000 or (q ^ near) >> 31:
            continue
        if (best & 0x7F800000) == 0x7F800000:
            break
        dq, db = abs(Fraction(b2f(q)) - e), abs(Fraction(b2f(best)) - e)
        if dq < db or (dq == db and q & 1 == 0):
            best = q
    return cn32(fl(best))


def ldexp(a, k):
    try:
        return math.ldexp(a, k)
    except OverflowError:
        return math.copysign(float("inf"), a)


def fsqrt(a):
    return math.sqrt(a) if a >= 0 else float("nan")


def ffloor(a):
    if a != a or math.isinf(a) or a == 0:
        return a
    r = float(math.floor(a))
    return math.copysign(r, a) if r == 0 else r


def is_open(f, lo, hi):
    """True where SPIR-V (OpConvertFToS, OpConvertFToU) leaves open which integer of lo .. hi the float f becomes: a NaN, or
    a number that, cut toward zero, does not fit."""
    return not lo - 1 < f < hi + 1


_instead, _open = None, 0


def open_answers(instead=None):
    """What an open conversion gives from now on: the card's own answer, or the number `instead`. Returns how many
    there were since the last call."""
    global _instead, _open
    seen, _instead, _open = _open, instead, 0
    return seen


def toi(f, lo, hi, nan):
    """A float to an integer, toward zero, held inside lo .. hi; a NaN is `nan`, which each card does in its own way."""
    global _open
    if is_open(f, lo, hi):
        _open += 1
        if _instead is not None:
            return _instead
    if f != f:
        return nan
    if f <= lo:
        return lo
    if f >= hi:
        return hi
    return int(f)


# ---- SPIR-V -----------------------------------------------------------------------------------
OPC = {
    "IAdd": 128, "FAdd": 129, "ISub": 130, "FSub": 131, "IMul": 132, "FMul": 133, "UDiv": 134,
    "SDiv": 135, "FDiv": 136, "UMod": 137, "SRem": 138, "SMod": 139, "Shr": 194, "Shl": 196,
    "Or": 197, "Xor": 198, "And": 199, "IEqual": 170, "INotEqual": 171, "UGT": 172, "SGT": 173,
    "UGE": 174, "SGE": 175, "ULT": 176, "SLT": 177, "ULE": 178, "SLE": 179, "FOE": 180, "FONE": 182,
    "FOLT": 184, "FUNE": 183, "FOGT": 186, "FOLE": 188, "FOGE": 190, "Select": 169, "LEq": 164, "LNe": 165,
    "LOr": 166, "LAnd": 167, "LNot": 168, "SToF": 111, "UToF": 112, "FToS": 110, "FToU": 109, "FConv": 115,
    "Not": 200, "SNeg": 126, "FNeg": 127, "Bitcast": 124, "Copy": 83, "Sra": 195, "Any": 154, "All": 155, "Dot": 148,
    "Times": 142,
}
EXT = {"FAbs": 4, "Floor": 8, "Sqrt": 31, "FMin": 37, "FMax": 40, "FClamp": 43, "Fma": 50, "Ldexp": 53}
SC_INPUT, SC_BUFFER = 1, 12


def words(op, *operands):
    return [((len(operands) + 1) << 16) | op, *operands]


def stride(elem):
    """std430's ArrayStride for a scalar or a ('vec', scalar, n) element."""
    if isinstance(elem, str):
        return 8 if elem == "f64" else 4
    return (8 if elem[1] == "f64" else 4) * (2 if elem[2] == 2 else 4)


class Mod:
    """A compute module under construction: types, constants and variables on demand, the body
    given to `build`. Types are names ('u32', 'f64', 'bool') or tuples: ('vec', 'f32', 3),
    ('ptr', storage class, type), ('rta', element), ('arr', element, n), ('fn',); ('st', member...) is
    a buffer's block and ('agg', member...) a struct that lies in no buffer."""

    def __init__(self, one_int=False):
        """one_int: i32 is u32. The compilers do not care, and the generator mixes the two freely, which
        SPIR-V's own rules for types do not allow; a module made this way passes spirv-val."""
        self.one_int = one_int
        self.bound = 1
        self.types, self.deco = [], []
        self.type_id, self.const_id, self.const_val = {}, {}, {}
        self.builtins = []
        self.laid_out = set()
        self.glsl, self.entry = self.id(), self.id()

    def id(self):
        self.bound += 1
        return self.bound - 1

    def ty(self, t):
        if t == "i32" and self.one_int:
            t = "u32"
        if t in self.type_id:
            return self.type_id[t]
        part = []
        if isinstance(t, tuple) and t[0] != "fn":
            part = [self.ty(x) for x in (t[1:2] if t[0] in ("vec", "rta", "arr") else t[2:] if t[0] == "ptr" else t[1:])]
            if t[0] == "arr":
                self.const("u32", t[2])
        if t == ("fn",):
            part = [self.ty("void")]
        i = self.id()
        self.type_id[t] = i
        scalar = {"void": (19,), "bool": (20,), "u32": (21, 32, 0), "i32": (21, 32, 1), "f32": (22, 32), "f64": (22, 64)}
        if isinstance(t, str):
            self.types += words(scalar[t][0], i, *scalar[t][1:])
        elif t[0] == "vec":
            self.types += words(23, i, part[0], t[2])
        elif t[0] == "fn":
            self.types += words(33, i, part[0])
        elif t[0] == "ptr":
            self.types += words(32, i, t[1], part[0])
        elif t[0] == "rta":
            self.types += words(29, i, part[0])
            self.deco += words(71, i, 6, stride(t[1]))
        elif t[0] == "arr":
            self.types += words(28, i, part[0], self.const("u32", t[2]))
        elif t[0] == "agg":
            self.types += words(30, i, *part)
        elif t[0] == "st":
            self.types += words(30, i, *part)
            self.deco += words(71, i, 2)
        return i

    def const(self, t, v):
        if t == "i32" and self.one_int:
            t = "u32"
        if (t, v) in self.const_id:
            return self.const_id[(t, v)]
        ti, i = self.ty(t), self.id()
        if t == "bool":
            self.types += words(41 if v else 42, ti, i)
        elif t == "f64":
            self.types += words(43, ti, i, v & M32, (v >> 32) & M32)
        else:
            self.types += words(43, ti, i, v & M32)
        self.const_id[(t, v)] = i
        self.const_val[i] = bool(v) if t == "bool" else v
        return i

    def buf(self, binding, elem):
        """layout(std430, binding = ...) buffer { elem data[]; }"""
        t = ("st", ("rta", elem))
        p, i = self.ty(("ptr", SC_BUFFER, t)), self.id()
        self.types += words(59, p, i, SC_BUFFER)
        self.deco += words(71, i, 34, 0) + words(71, i, 33, binding)
        if t not in self.laid_out:
            self.laid_out.add(t)
            self.deco += words(72, self.type_id[t], 0, 35, 0)
        return i

    def builtin(self, number):
        p, i = self.ty(("ptr", SC_INPUT, ("vec", "u32", 3))), self.id()
        self.types += words(59, p, i, SC_INPUT)
        self.deco += words(71, i, 11, number)
        self.builtins.append(i)
        return i

    def build(self, body, local_size):
        w = words(17, 1)
        if "f64" in self.type_id:
            w += words(17, 10)
        w += words(11, self.glsl, 0x4C534C47, 0x6474732E, 0x3035342E, 0) + words(14, 0, 1)
        w += words(15, 5, self.entry, 0x6E69616D, 0, *self.builtins)
        w += words(16, self.entry, 17, *local_size)
        ft, void = self.ty(("fn",)), self.ty("void")
        w += self.deco + self.types + words(54, void, self.entry, 0, ft) + body + words(56)
        return [0x07230203, 0x00010300, 0, self.bound, 0] + w


class Mem:
    """Storage buffers as 32-bit words: (binding, byte offset) -> bits."""

    def __init__(self, d=None):
        self.d = dict(d or {})

    def rd(self, binding, off, n=1):
        """n 1 or 2 words, as one int."""
        if (binding, off) not in self.d:
            raise Hazard("read of unset memory, binding %s byte %d" % (binding, off))
        x = self.d[(binding, off)]
        return x if n == 1 else x | self.d[(binding, off + 4)] << 32

    def wr(self, binding, off, x, n=1):
        self.d[(binding, off)] = x & M32
        if n == 2:
            self.d[(binding, off + 4)] = (x >> 32) & M32
