"""kernels.py — random compute kernels, and the answer each must give.

`Kernel(seed, shapes)` writes a structured program (arithmetic, selects, loads and stores, ifs,
loops with breaks and continues, phis) as SPIR-V words and keeps its blocks, so that `reference`
can run the same program one invocation at a time. The program is the same on every machine for the
same seed. What a kernel may hold is a dict of chances, `shapes(seed, **more)`:

  ops, depth        instructions to spend, and how deep ifs and loops nest
  f64, vec, vn      an f64 buffer; a vecN buffer and N
  p_if, p_loop, p_store, p_div
  p_vector          operations on whole vectors: conversions, compares, selects, GLSL's math, divisions,
                    what rearranges them, and vectors carried by phis
  p_agg             structs of a number, a bool, a vector, an array and a double: made, changed, read,
                    and carried by phis
  p_unary           ~x, -x, casts of the bits, copies
  p_var             Function and Private variables of any of these types, written and read whole or in part, by
                    indices that are constants or values
  p_bool            bool phis, OpLogical*, compares of constants, bool constants
  p_escape          an if whose last block leaves the loop or the switch, or goes on to the loop's next turn
  p_switch          an OpSwitch with a default alone around a few blocks, as a function with early returns
  p_return          ... or returns
  p_inverted        an if whose TRUE target is the merge block
  p_shared_merge    a loop header that is the merge block before it
  p_reorder         the blocks in another order that SPIR-V allows
  p_dead            blocks that nothing reaches, anywhere among the others

Each invocation owns SLOTS words of the output buffers, so invocations never meet.
"""
import math
import functools
import random

from spv import (EXT, M32, OPC, SC_BUFFER, Mem, Mod, add, b2d, b2f, cn32, cn64, d2b, div, f2b, ffloor,
                 fl, fma, fma32, fmax, fmin, fsqrt, is_open, ldexp, mul, op32, op64, s32, sub, words)

SLOTS = 12
LANES = 8
SC_PRIVATE, SC_FUNCTION = 6, 7
COMPARES = ("IEqual", "INotEqual", "UGT", "SGT", "UGE", "SGE", "ULT", "SLT", "ULE", "SLE")
U32, I32, F32, F64 = "u32", "i32", "f32", "f64"


def shapes(seed, **more):
    r = random.Random(seed ^ 0x5555)
    s = dict(ops=r.choice([8, 14, 20, 30]), f64=r.random() < .45, vec=r.random() < .3, vn=r.choice([2, 3, 4]),
             depth=r.choice([0, 1, 2, 3]), p_if=.2, p_loop=.14, p_store=.12, p_div=.3, p_vector=0, p_unary=0, p_agg=0, p_bool=0, p_var=0, p_escape=0,
             p_return=0, p_switch=0, p_inverted=0, p_shared_merge=0, p_reorder=0, p_dead=0)
    s.update(more)
    return s


class Block:
    """ins: (name, result id, type, operands); term: ('br', label, loop merge or None),
    ('cbr', condition, true, false, merge or None), ('switch', default, merge) or ('ret',)."""

    def __init__(self, label):
        self.label, self.ins, self.term, self.preds = label, [], None, None


class Kernel:
    def __init__(self, seed, shape, one_int=False):
        self.r, self.shape, self.m = random.Random(seed), shape, Mod(one_int)
        m = self.m
        self.gid, self.wid, self.lid = m.builtin(28), m.builtin(26), m.builtin(27)
        self.vec_type = ("vec", F32, shape["vn"])
        self.buffers = {m.buf(0, U32): 0, m.buf(1, U32): 1, m.buf(2, F32): 2}
        self.elem = {0: U32, 1: U32, 2: F32}
        if shape["f64"]:
            self.buffers[m.buf(3, F64)] = 3
            self.elem[3] = F64
        if shape["vec"]:
            self.buffers[m.buf(4, self.vec_type)] = 4
            self.elem[4] = self.vec_type
        self.var_of = {b: i for i, b in self.buffers.items()}
        self.around, self.blocks, self.cur = [], [], None       # the loops and switches the block lies in
        self.stored, self.budget = 0, shape["ops"]
        self.new_block()
        v3 = ("vec", U32, 3)
        self.gx, self.wx, self.lx = [self.ins("Extract", U32, self.ins("Load", v3, v), 0) for v in (self.gid, self.wid, self.lid)]
        self.base = self.ins("IMul", U32, self.gx, m.const(U32, SLOTS))
        # the values an instruction may use here: a flag is a bool an integer compare made, a mask another bool
        self.pool = {U32: [self.gx, self.wx, self.lx], I32: [], F32: [], F64: [], "flag": [], "mask": [], "vec": [], "uvec": [],
                     "bvec": [], "agg": []}
        # a struct of everything: a number, a bool, a vector, an array, and a double if there are any
        self.agg_type = ("agg", U32, "bool", self.vec_type, ("arr", U32, 3)) + ((F64,) if shape["f64"] else ())
        self.make_variables()
        for k in range(2):
            self.pool[U32].append(self.load(1, self.slot(k)))
        for k in range(2):
            self.pool[F32].append(self.load(2, self.slot(k)))
        if shape["f64"]:
            self.pool[F64].append(self.load(3, self.base))
        if shape["vec"]:
            self.pool["vec"].append(self.load(4, self.gx))
        self.sequence(shape["depth"], 100)
        for _ in range(4):
            if self.stored < SLOTS - 3:
                self.output()
        if shape["vec"]:
            self.store(4, self.ins("IAdd", U32, self.gx, m.const(U32, 64)), self.r.choice(self.pool["vec"]))
        self.cur.term = ("ret",)
        if self.chance(shape["p_reorder"]):
            self.reorder()
        if self.chance(shape["p_dead"]):
            self.bury()
        self.words = self.emit()

    # ---- building blocks ----------------------------------------------------------------------
    def chance(self, p):
        return self.r.random() < p

    def new_block(self, label=None, preds=None):
        self.cur = Block(label or self.m.id())
        self.cur.preds = preds
        self.blocks.append(self.cur)
        return self.cur

    def ins(self, name, t, *operands):
        if t:
            self.m.ty(t)
        i = self.m.id() if t else 0
        self.cur.ins.append((name, i, t, operands))
        return i

    def slot(self, k):
        return self.ins("IAdd", U32, self.base, self.m.const(U32, k))

    def load(self, binding, index):
        t = self.elem[binding]
        return self.ins("Load", t, self.ins("Chain", ("ptr", SC_BUFFER, t), self.var_of[binding], index))

    def store(self, binding, index, v):
        p = self.ins("Chain", ("ptr", SC_BUFFER, self.elem[binding]), self.var_of[binding], index)
        self.ins("Store", None, p, v)

    def constant(self, t):
        r = self.r
        if t == U32:
            v = r.choice([0, 1, 2, 3, 5, 16, 31, 64, 65, 255, 0x7FFFFFFF, 0x80000000, M32, 0xFFFFFFF0, r.getrandbits(32)])
        elif t == I32:
            v = r.choice([0, 1, 2, 7, M32, 0xFFFFFFF9, 100, 0x80000001, r.getrandbits(32)])
        elif t == F32:
            v = f2b(r.choice([0.0, -0.0, 0.5, 1.0, -1.0, 2.0, 4.0, -4.0, 3.0, 255.0, 0.1, -7.25, 1e6]))
        else:
            v = d2b(r.choice([0.0, 0.5, 1.0, -1.0, 2.0, 3.0, 0.1, -7.25, 1e10]))
        return self.m.const(t, v)

    def value(self, t, p_const=0.2):
        have = self.pool[t]
        if not have or self.chance(p_const):
            return self.constant(t)
        return self.r.choice(have[-8:]) if self.chance(.7) else self.r.choice(have)

    def integer(self):
        return self.value(U32 if not self.pool[I32] or self.chance(.7) else I32)

    def compare(self):
        r = self.r
        if self.shape["f64"] and self.pool[F64] and self.chance(.25):
            c = self.ins(r.choice(["FOE", "FONE", "FOLT", "FOGT", "FOLE", "FOGE"]), "bool", self.value(F64), self.value(F64))
            self.pool["mask"].append(c)
            return c
        a, b = self.value(U32, 0.0), self.value(U32, 0.4)
        if self.chance(.25):       # one a whole workgroup agrees on, or nearly
            a = self.ins("And", U32, r.choice([self.wx, self.wx, self.lx]), self.m.const(U32, r.choice([1, 3])))
        c = self.ins(r.choice(COMPARES), "bool", a, b)
        self.pool["flag"].append(c)
        return c

    def any_bool(self):
        have, q = self.pool["flag"] + self.pool["mask"], self.r.random()
        if q < .08:
            return self.m.const("bool", self.chance(.5))
        return self.r.choice(have) if have and q < .8 else self.compare()

    def condition(self):
        r = self.r
        if self.chance(self.shape["p_bool"]):
            q = r.random()
            if q < .25:
                c = self.ins("LNot", "bool", self.any_bool())
            elif q < .75:
                c = self.ins(r.choice(["LAnd", "LOr", "LEq", "LNe"]), "bool", self.any_bool(), self.any_bool())
            elif q < .85:
                c = self.ins("Select", "bool", self.any_bool(), self.any_bool(), self.any_bool())
            elif q < .92:
                c = self.ins(r.choice(COMPARES), "bool", self.constant(U32), self.constant(U32))
            else:
                c = self.any_bool()
            self.pool["mask"].append(c)
            return c
        have = self.pool["flag"] + self.pool["mask"]
        return r.choice(have) if have and self.chance(.35) else self.compare()

    # ---- one operation ------------------------------------------------------------------------
    def operation(self):
        r, k = self.r, self.r.random()
        self.budget -= 1
        if self.vars and self.chance(self.shape["p_var"]):
            self.variable_operation()
        elif self.chance(self.shape["p_agg"]):
            self.struct_operation()
        elif self.shape["vec"] and self.chance(self.shape["p_vector"]):
            self.vector_operation()
        elif k < .42:
            self.integer_operation()
        elif k < .62:
            self.float_operation(F32)
        elif k < .70:
            if self.chance(1 / 3):
                low, high = self.m.const(F32, f2b(-1e6)), self.m.const(F32, f2b(1e6))
                self.pool[I32].append(self.ins("FToS", I32, self.ins("FClamp", F32, self.value(F32), low, high)))
            else:
                self.pool[F32].append(self.ins(r.choice(["SToF", "UToF"]), F32, self.integer()))
        elif k < .80 and self.shape["f64"]:
            self.budget -= 2
            if self.chance(.35):
                self.double_conversion()
            else:
                self.float_operation(F64)
        elif k < .92:
            t, c = r.choice([U32, I32, F32, U32] + ([F64] if self.shape["f64"] else [])), self.condition()
            if self.chance(.1) and len(self.pool["mask"]) > 1:
                self.pool["mask"].append(self.ins("Select", "bool", c, r.choice(self.pool["mask"]), r.choice(self.pool["mask"])))
            else:
                self.pool[t].append(self.ins("Select", t, c, self.value(t), self.value(t)))
        elif self.shape["vec"] and self.pool["vec"]:
            q, vecs = r.random(), self.pool["vec"]
            if q < .4:
                vecs.append(self.ins(r.choice(["FAdd", "FSub", "FMul"]), self.vec_type, r.choice(vecs), r.choice(vecs)))
            elif q < .6:
                vecs.append(self.ins("Construct", self.vec_type, *[self.value(F32) for _ in range(self.vec_type[2])]))
            else:
                self.pool[F32].append(self.ins("Extract", F32, r.choice(vecs), r.randrange(self.vec_type[2])))
        else:
            self.compare()
        if self.chance(self.shape["p_store"]) and self.stored < SLOTS - 3:
            self.output()

    def vector_operation(self):
        """One operation on whole vectors. Their width is the kernel's vn; "uvec" and "bvec" are its u32 and
        bool twins."""
        r, pool, n = self.r, self.pool, self.vec_type[2]
        uvec, bvec = ("vec", U32, n), ("vec", "bool", n)

        def one(t, make):
            return r.choice(pool[t][-6:]) if pool[t] and self.chance(.8) else self.ins("Construct", make, *[
                self.integer() if t == "uvec" else self.any_bool() for _ in range(n)])

        def splat(t, v):
            c = self.m.const(t, v)
            return self.ins("Construct", ("vec", t, n), *[c] * n)
        q = r.random()
        if q < .3:
            name = r.choice(["FMin", "FMax", "FAbs", "Fma", "FClamp", "Floor", "Sqrt", "FDiv"])
            args = [r.choice(pool["vec"]) for _ in range({"FAbs": 1, "Floor": 1, "Sqrt": 1, "FClamp": 1, "Fma": 3}.get(name, 2))]
            args += [splat(F32, f2b(-3.5)), splat(F32, f2b(9.5))] if name == "FClamp" else []
            pool["vec"].append(self.ins(name, self.vec_type, *args))
        elif q < .5:
            name, b = r.choice(["IAdd", "IMul", "And", "Shr", "UDiv", "UMod", "SDiv"]), one("uvec", uvec)
            if name in ("UDiv", "UMod", "SDiv"):
                self.budget -= 3
                b = self.ins("Or", uvec, self.ins("And", uvec, b, splat(U32, 0x7FFFFFFF)), splat(U32, 1))
            elif name == "Shr":
                b = splat(U32, r.choice([0, 1, 7, 31]))
            pool["uvec"].append(self.ins(name, uvec, one("uvec", uvec), b))
        elif q < .6:
            pool["uvec"].append(self.ins("FToU", uvec, self.ins("FClamp", self.vec_type, r.choice(pool["vec"]), splat(F32, 0),
                                                                splat(F32, f2b(2.0**32 - 256)))))
        elif q < .7:
            pool["vec"].append(self.ins(r.choice(["UToF", "SToF"]), self.vec_type, one("uvec", uvec)))
        elif q < .8:
            if self.chance(.5):
                pool["bvec"].append(self.ins(r.choice(COMPARES), bvec, one("uvec", uvec), one("uvec", uvec)))
            else:
                pool["bvec"].append(self.ins(r.choice(["FOLT", "FOE", "FOGE", "FUNE"]), bvec, r.choice(pool["vec"]), r.choice(pool["vec"])))
        elif q < .9:
            t = r.choice(["vec", "uvec"])
            a, b = (r.choice(pool["vec"]), r.choice(pool["vec"])) if t == "vec" else (one("uvec", uvec), one("uvec", uvec))
            pool[t].append(self.ins("Select", self.vec_type if t == "vec" else uvec, one("bvec", bvec), a, b))
        elif q < .94:
            kind, t = r.choice([("vec", F32), ("uvec", U32), ("bvec", "bool")])
            v = r.choice(pool["vec"]) if kind == "vec" else one(kind, uvec if kind == "uvec" else bvec)
            if self.chance(.5):
                x = self.value(F32) if t == F32 else self.integer() if t == U32 else self.any_bool()
                pool[kind].append(self.ins("Insert", ("vec", t, n), x, v, r.randrange(n)))
            else:
                w = r.choice(pool["vec"]) if kind == "vec" else one(kind, uvec if kind == "uvec" else bvec)
                pool[kind].append(self.ins("Shuffle", ("vec", t, n), v, w, *[r.randrange(2 * n) for _ in range(n)]))
        elif q < .97:
            if self.chance(.5):
                pool["mask"].append(self.ins(r.choice(["Any", "All"]), "bool", one("bvec", bvec)))
            elif self.chance(.5):
                pool[F32].append(self.ins("Dot", F32, r.choice(pool["vec"]), r.choice(pool["vec"])))
            else:
                pool["vec"].append(self.ins("Times", self.vec_type, r.choice(pool["vec"]), self.value(F32)))
        elif self.chance(.5):
            pool[U32].append(self.ins("Extract", U32, one("uvec", uvec), r.randrange(n)))
        else:
            pool["mask"].append(self.ins("Extract", "bool", one("bvec", bvec), r.randrange(n)))

    def any_vector(self):
        if self.pool["vec"]:
            return self.r.choice(self.pool["vec"])
        return self.ins("Construct", self.vec_type, *[self.value(F32) for _ in range(self.vec_type[2])])

    def any_struct(self):
        """One of the structs there are, or a new one put together from its members."""
        if self.pool["agg"] and self.chance(.85):
            return self.r.choice(self.pool["agg"][-4:])
        array = self.ins("Construct", ("arr", U32, 3), *[self.integer() for _ in range(3)])
        v = self.ins("Construct", self.agg_type, self.integer(), self.any_bool(), self.any_vector(), array,
                     *([self.value(F64)] if self.shape["f64"] else []))
        self.pool["agg"].append(v)
        return v

    def struct_operation(self):
        """Put one part into a struct, or take one out."""
        r, k = self.r, self.r.randrange(len(self.agg_type) - 1)
        t, path = self.agg_type[1 + k], (k,)
        if isinstance(t, tuple) and (t[0] == "arr" or self.chance(.5)):
            t, path = t[1], (k, r.randrange(t[2]))
        kind = "vec" if isinstance(t, tuple) else "mask" if t == "bool" else t
        whole = self.any_struct()
        if self.chance(.5):
            self.pool[kind].append(self.ins("Extract", t, whole, *path))
        else:
            part = self.any_vector() if kind == "vec" else self.any_bool() if t == "bool" else self.value(t)
            self.pool["agg"].append(self.ins("Insert", self.agg_type, part, whole, *path))

    def make_variables(self):
        """Up to five variables: {id: (type, storage class, initializer or None)}. They come first in the entry
        block, or ahead of the function."""
        r, self.vars = self.r, {}
        if not self.chance(min(1, self.shape["p_var"] * 5)):
            return
        pairs = ("arr", ("agg", U32, ("arr", F32, 2), "bool"), 2)
        for _ in range(r.randrange(1, 6)):
            t = r.choice([U32, F32, U32, "bool", self.vec_type, ("arr", U32, 4), ("arr", F32, 8), self.agg_type, pairs] +
                         ([F64, ("arr", F64, 2)] if self.shape["f64"] else []))
            where, init = r.choice([SC_FUNCTION, SC_FUNCTION, SC_PRIVATE]), None
            if t in (U32, F32) and self.chance(.4):
                init = self.constant(t)
            self.m.ty(("ptr", where, t))
            i = self.m.id()
            self.vars[i] = (t, where, init)
            if where == SC_PRIVATE:
                self.m.types += words(59, self.m.ty(("ptr", where, t)), i, where, *([init] if init else []))

    def value_of(self, t):
        """A value of any type."""
        if isinstance(t, str):
            return self.any_bool() if t == "bool" else self.value(t)
        if t[0] == "vec" and t[1] == F32:
            return self.any_vector()
        if t == self.agg_type:
            return self.any_struct()
        return self.ins("Construct", t, *[self.value_of(x) for x in (t[1:] if t[0] == "agg" else [t[1]] * t[2])])

    def variable_operation(self):
        """Write a variable, or a part of one, or read it."""
        r, v = self.r, self.r.choice(list(self.vars))
        t, where, _ = self.vars[v]
        path, p = [], v
        while not isinstance(t, str) and self.chance(.75):
            n = len(t) - 1 if t[0] == "agg" else t[2]
            k = r.randrange(n)
            if t[0] != "agg" and self.chance(.5):
                if n & (n - 1) == 0:
                    path.append(self.ins("And", U32, self.integer(), self.m.const(U32, n - 1)))
                else:
                    path.append(self.ins("UMod", U32, self.integer(), self.m.const(U32, n)))
            else:
                path.append(self.m.const(U32, k))
            t = t[1 + k] if t[0] == "agg" else t[1]
            if self.chance(.2):        # a chain on a chain
                p = self.ins("VChain", ("ptr", where, t), p, *path)
                path = []
        if path:
            p = self.ins("VChain", ("ptr", where, t), p, *path)
        if self.chance(.55):
            self.ins("VStore", None, p, self.value_of(t))
            return
        x = self.ins("VLoad", t, p)
        if t == self.agg_type:
            self.pool["agg"].append(x)
        elif isinstance(t, str):
            self.pool["mask" if t == "bool" else t].append(x)
        elif t == self.vec_type:
            self.pool["vec"].append(x)
        elif t[0] == "arr" and isinstance(t[1], str):
            self.pool[t[1]].append(self.ins("Extract", t[1], x, r.randrange(t[2])))

    def integer_operation(self):
        r, const = self.r, self.m.const
        if self.chance(self.shape["p_unary"]):
            name = r.choice(["Not", "SNeg", "Bitcast", "FNeg", "Copy"])
            if name == "Copy" and self.pool["flag"]:
                self.pool["flag"].append(self.ins("Copy", "bool", r.choice(self.pool["flag"])))
            elif name == "FNeg" or name == "Bitcast" and self.chance(.3):
                a = self.value(F32) if name == "FNeg" else self.integer()
                self.pool[F32].append(self.ins(name, F32, a))
            else:
                a = self.value(F32) if name == "Bitcast" else self.integer()
                self.pool[U32].append(self.ins(name, U32, a))
            return
        names = ["IAdd", "ISub", "IMul", "And", "Or", "Xor", "Shl", "Shr", "Sra"]
        if self.chance(self.shape["p_div"]):
            names += ["IAdd", "ISub", "UDiv", "UMod", "SDiv", "SRem", "SMod"]
        name, t, b = r.choice(names), r.choice([U32, U32, I32]), None
        if name in ("UDiv", "UMod"):
            self.budget -= 3
            b = self.ins("Or", U32, self.integer(), const(U32, 1)) if self.chance(.6) else const(U32, r.choice([1, 3, 7, 10, 255, M32]))
        elif name in ("SDiv", "SRem", "SMod"):       # never by 0, nor INT_MIN by -1: SPIR-V leaves both open
            self.budget -= 4
            if self.chance(.5):
                b = self.ins("Or", U32, self.ins("And", U32, self.integer(), const(U32, 0x7FFFFFFF)), const(U32, 1))
            else:
                b = const(I32, r.choice([1, 3, 7, M32 - 6, M32 - 2]))
        elif name in ("Shl", "Shr", "Sra"):
            b = self.ins("And", U32, self.integer(), const(U32, 31)) if self.chance(.6) else const(U32, r.choice([0, 1, 5, 31, 33]))
        a = self.integer()
        self.pool[t].append(self.ins(name, t, a, self.integer() if b is None else b))

    def float_operation(self, t):
        r = self.r
        bit = f2b if t == F32 else d2b
        name = r.choice(["FAdd", "FSub", "FMul", "FMin", "FMax", "FAbs", "Fma", "FClamp", "Floor", "Sqrt", "FDiv"])
        args = [self.value(t) for _ in range({"FAbs": 1, "Floor": 1, "Sqrt": 1, "FClamp": 1, "Fma": 3}.get(name, 2))]
        if name == "FClamp":
            args += [self.m.const(t, bit(r.choice([0.0, -1.0, -3.5]))), self.m.const(t, bit(r.choice([1.0, 255.0, 9.5])))]
        v = self.ins(name, t, *args)
        if t == F64 and name in ("FMin", "FMax", "FClamp"):
            # GLSL leaves open which zero the smaller of +0.0 and -0.0 is; adding +0.0 makes it one
            v = self.ins("FAdd", t, v, self.m.const(F64, 0))
        self.pool[t].append(v)

    def double_conversion(self):
        r, const = self.r, self.m.const
        name = r.choice(["SToF", "UToF", "widen", "narrow", "Ldexp", "FToS", "FToU"])
        if name in ("SToF", "UToF"):
            self.pool[F64].append(self.ins(name, F64, self.integer()))
        elif name == "widen":
            self.pool[F64].append(self.ins("FConv", F64, self.value(F32)))
        elif name == "narrow":
            self.pool[F32].append(self.ins("FConv", F32, self.value(F64)))
        elif name == "Ldexp":
            k = const(I32, r.choice([1, 5, M32, M32 - 20, 100])) if self.chance(.5) else self.ins("And", I32, self.integer(), const(U32, 15))
            self.pool[F64].append(self.ins("Ldexp", F64, self.value(F64), k))
        elif name == "FToU":
            self.pool[U32].append(self.ins("FToU", U32, self.ins("FClamp", F64, self.value(F64), const(F64, 0), const(F64, d2b(2.0**32 - 1)))))
        else:
            self.pool[I32].append(self.ins("FToS", I32, self.ins("FClamp", F64, self.value(F64), const(F64, d2b(-1e6)), const(F64, d2b(1e6)))))

    def output(self):
        """Store something computed lately into the invocation's next slot; sometimes read it again."""
        r, k = self.r, self.stored
        self.stored += 1
        t = r.choice([t for t in (U32, I32, F32, F64) if self.pool[t]])
        v = r.choice(self.pool[t][-5:])
        if t in (U32, I32):
            index = self.slot(k)
            self.store(0, index, v)
            if self.chance(.2):
                self.pool[U32].append(self.load(0, index))
        elif t == F32:
            self.store(2, self.slot(k + 2 if k + 2 < SLOTS else k), v)
        else:
            self.store(3, self.slot(k + 1), v)

    # ---- control flow -------------------------------------------------------------------------
    def mark(self):
        return {t: len(v) for t, v in self.pool.items()}

    def cut(self, mark):
        """Take the values made since `mark` out of the pool (their block no longer dominates)."""
        taken = {t: v[mark[t]:] for t, v in self.pool.items()}
        for t in self.pool:
            del self.pool[t][mark[t]:]
        return taken

    def since(self, mark):
        return {t: v[mark[t]:] for t, v in self.pool.items()}

    def type_of(self, t):
        n = self.vec_type[2]
        return {"mask": "bool", "vec": self.vec_type, "uvec": ("vec", U32, n), "bvec": ("vec", "bool", n),
                "agg": self.agg_type}.get(t, t)

    def phis(self, edges):
        """Up to three phis at the top of the fresh block. edges: (predecessor, values of its own)."""
        r, bools, made = self.r, self.shape["p_bool"] > 0, []
        for _ in range(r.randrange(0, 4)):
            t = r.choice([U32, F32, I32] + ([F64] if self.shape["f64"] else []) + (["mask"] if self.pool["mask"] else []) +
                         ([v for v in ("vec", "uvec", "bvec") if self.pool[v]] if self.shape["p_vector"] else []) +
                         (["agg"] if self.pool["agg"] else []))
            pairs = []
            for label, own in edges:
                mine = (own.get(t) or []) + ((own.get("flag") or []) if t == "mask" and bools else [])
                if mine and self.chance(.75):
                    v = r.choice(mine)
                elif t == "mask":
                    v = r.choice(self.pool["mask"] + (self.pool["flag"] if bools else []))
                    if bools and self.chance(.1):
                        v = self.m.const("bool", self.chance(.5))
                elif t in ("vec", "uvec", "bvec", "agg"):
                    v = r.choice(self.pool[t])
                else:
                    v = self.value(t)
                pairs += [v, label]
            made.append((t, pairs))
        for t, pairs in made:
            self.pool[t].append(self.ins("Phi", self.type_of(t), *pairs))

    def sequence(self, depth, n):
        for _ in range(n):
            if self.budget <= 0:
                return
            q = self.r.random()
            if depth > 0 and self.chance(self.shape["p_switch"]):
                self.make_switch(depth - 1)
            elif depth > 0 and q < self.shape["p_if"]:
                self.make_if(depth - 1)
            elif depth > 0 and q < self.shape["p_if"] + self.shape["p_loop"]:
                self.make_loop(depth - 1)
            else:
                self.operation()

    def ways_out(self):
        """Where an if's last block may jump from here: [(edges into it, label, values mark)]. The innermost
        switch's merge block, and the innermost loop's merge block and continue target."""
        out = []
        for c in reversed(self.around):
            if c["latch"] is not None:
                return out + [(c["exits"], c["merge"], c["mark"]), (c["continues"], c["latch"], c["mark"])]
            if not out:
                out.append((c["exits"], c["merge"], c["mark"]))
        return out

    def make_switch(self, depth):
        body, merge, mark = self.m.id(), self.m.id(), self.mark()
        self.cur.term = ("switch", body, merge)
        self.new_block(body, [self.cur.label])
        self.around.append(dict(mark=mark, exits=[], merge=merge, latch=None))
        self.sequence(depth, self.r.randrange(1, 4))
        edges = self.around.pop()["exits"]
        edges.append((self.cur.label, self.since(mark)))
        self.cur.term = ("br", merge, None)
        self.cut(mark)
        self.new_block(merge, [e[0] for e in edges])
        self.phis(edges)

    def make_if(self, depth):
        r, c, has_else = self.r, self.condition(), self.chance(.5)
        then, merge = self.m.id(), self.m.id()
        other = self.m.id() if has_else else merge
        head, mark = self.cur.label, self.mark()
        targets = (merge, then) if not has_else and self.chance(self.shape["p_inverted"]) else (then, other)
        self.cur.term = ("cbr", c, *targets, ("if", merge))
        self.new_block(then, [head])
        self.sequence(depth, r.randrange(1, 4))
        last, leaves = self.cur.label, True
        if self.around and self.chance(self.shape["p_escape"]):
            out, where, since = r.choice(self.ways_out())
            out.append((last, self.since(since)))
            self.cur.term = ("br", where, None)
        elif self.chance(self.shape["p_return"]):
            self.cur.term = ("ret",)
        else:
            self.cur.term, leaves = ("br", merge, None), False
        edges = [] if leaves else [(last, self.cut(mark))]
        if leaves:
            self.cut(mark)
        if has_else:
            self.new_block(other, [head])
            self.sequence(depth, r.randrange(1, 4))
            self.cur.term = ("br", merge, None)
            edges.append((self.cur.label, self.cut(mark)))
        else:
            edges.append((head, {}))
        r.shuffle(edges)
        self.new_block(merge, [e[0] for e in edges])
        if not self.chance(self.shape["p_shared_merge"]) and not leaves:
            self.phis(edges)

    def make_loop(self, depth):
        """while (i < n) or do .. while (i < n), at most four turns, with up to three values carried
        round and sometimes a break or a continue on a condition of its own."""
        r, m, shape = self.r, self.m, self.shape
        head, body, latch, merge = m.id(), m.id(), m.id(), m.id()
        before, one, zero = self.cur.label, m.const(U32, 1), m.const(U32, 0)
        self.budget -= 4
        # the block before is a merge block with nothing in it yet: the loop may start right there
        fresh = bool(self.cur.preds) and not self.cur.ins and shape["p_shared_merge"] > 0
        if self.chance(.35) or fresh:
            n = m.const(U32, r.choice([1, 2, 3]))
        else:
            n = self.ins("And", U32, r.choice([self.wx] + self.pool[U32]), m.const(U32, 3))
        counted = self.chance(.5)
        if not counted:
            n = m.const(U32, r.choice([1, 2, 3, 4])) if fresh else self.ins("IAdd", U32, n, one)
        carried = [[t, m.id(), self.value(t)] for t in
                   [r.choice([U32, F32, U32] + ([F64] if shape["f64"] else [])) for _ in range(r.randrange(0, 4))]]
        if shape["p_vector"]:
            for t in ("vec", "uvec"):
                if self.pool[t] and self.chance(.5):
                    carried += [[t, m.id(), r.choice(self.pool[t])] for _ in range(r.randrange(1, 3))]
        if self.pool["agg"] and self.chance(.5):
            carried += [["agg", m.id(), r.choice(self.pool["agg"])] for _ in range(r.randrange(1, 3))]
        entries = [before]
        if fresh and not self.cur.ins and self.chance(shape["p_shared_merge"]):
            entries, head = self.cur.preds, self.cur.label
        else:
            self.cur.term = ("br", head, None)
            self.new_block(head)
        i, i_next = m.id(), m.id()
        self.cur.ins.append(("Phi", i, U32, [i_next, latch] + [x for e in entries for x in (zero, e)]))
        for p in carried:
            p.append([None, latch] + [x for e in entries for x in (p[2], e)])
            m.ty(self.type_of(p[0]))
            self.cur.ins.append(("Phi", p[1], self.type_of(p[0]), p[3]))
        for p in carried:
            self.pool[p[0]].append(p[1])
        self.pool[U32].append(i)
        mark, exits, continues = self.mark(), [], []
        if counted:
            if self.chance(.4):
                self.operation()
            mark = self.mark()
            self.cur.term = ("cbr", self.ins("ULT", "bool", i, n), body, merge, ("loop", merge, latch))
            exits.append((head, {}))
        else:
            self.cur.term = ("br", body, ("loop", merge, latch))
        self.new_block(body, [head])
        self.around.append(dict(mark=mark, exits=exits, continues=continues, merge=merge, latch=latch))
        self.sequence(depth, r.randrange(1, 4))
        if self.chance(.3):
            c, on = self.condition(), m.id()
            here = (self.cur.label, self.since(mark))
            if self.chance(.6):
                exits.append(here)
                self.cur.term = ("cbr", c, on, merge, None) if self.chance(.6) else ("cbr", c, merge, on, None)
            else:
                continues.append(here)
                self.cur.term = ("cbr", c, on, latch, None)
            self.new_block(on)
            self.sequence(depth, r.randrange(1, 3))
        last = self.since(mark)
        self.around.pop()
        if continues:
            self.cut(mark)
        continues.append((self.cur.label, last))
        self.cur.term = ("br", latch, None)
        self.new_block(latch)
        if len(continues) > 1:
            self.phis(continues)
        self.cur.ins.append(("IAdd", i_next, U32, [i, one]))
        for t, _, _, pairs in carried:       # often another carried value: two of them may swap
            q = r.random()
            same = [x[1] for x in carried if x[0] == t]
            last = r.choice(self.pool[t][-6:])
            pairs[0] = r.choice(same) if q < .3 else last if q < .9 or t in ("vec", "uvec", "agg") else self.value(t)
        if counted:
            self.cur.term = ("br", head, None)
        else:
            exits.append((latch, self.since(mark)))
            if self.chance(.6):
                self.cur.term = ("cbr", self.ins("ULT", "bool", i_next, n), head, merge, None)
            else:
                self.cur.term = ("cbr", self.ins("UGE", "bool", i_next, n), merge, head, None)
        if counted or len(exits) > 1 or len(continues) > 1:
            self.cut(mark)
        self.new_block(merge, [e[0] for e in exits])
        if not self.chance(shape["p_shared_merge"]):
            self.phis(exits)

    def reorder(self):
        """Another order of the blocks. SPIR-V asks only that a block come after its dominators."""
        after = {b.label: [b.term[1]] if b.term[0] in ("br", "switch") else list(b.term[2:4]) if b.term[0] == "cbr" else []
                 for b in self.blocks}
        labels = [b.label for b in self.blocks]
        before = {x: [p for p in labels if x in after[p]] for x in labels}
        dom = {x: set(labels) for x in labels}
        dom[labels[0]] = {labels[0]}
        changed = True
        while changed:
            changed = False
            for x in labels[1:]:
                new = (set.intersection(*[dom[p] for p in before[x]]) if before[x] else set()) | {x}
                changed, dom[x] = changed or new != dom[x], new
        by_label, out, left = {b.label: b for b in self.blocks}, [], labels[:]
        r = random.Random(len(labels) * 7 + self.m.bound)
        while left:
            may = [x for x in left if dom[x] - {x} <= set(out)]
            x = may[0] if r.random() < .8 else r.choice(may)
            out.append(x)
            left.remove(x)
        self.blocks = [by_label[x] for x in out]

    def bury(self):
        """Blocks that nothing reaches, anywhere behind the first one. Each goes to a block without a phi, or ends."""
        r = random.Random(self.m.bound)
        there = [b.label for b in self.blocks[1:] if not any(name == "Phi" for name, *_ in b.ins)]
        for _ in range(r.randrange(1, 4)):
            dead = Block(self.m.id())
            dead.term = ("br", r.choice(there), None) if there and r.random() < .8 else ("ret",)
            self.blocks.insert(r.randrange(1, len(self.blocks) + 1), dead)

    def emit(self):
        m, w = self.m, []
        for b in self.blocks:
            w += words(248, b.label)
            if b is self.blocks[0]:
                for i, (t, where, init) in self.vars.items():
                    if where == SC_FUNCTION:
                        w += words(59, m.ty(("ptr", where, t)), i, where, *([init] if init else []))
            for name, i, t, a in b.ins:
                ti = m.ty(t) if t else 0
                if name == "Load":
                    w += words(61, ti, i, a[0])
                elif name == "Store":
                    w += words(62, *a)
                elif name == "Chain":
                    w += words(65, ti, i, a[0], m.const(I32, 0), a[1])
                elif name == "VChain":
                    w += words(65, ti, i, *a)
                elif name == "VLoad":
                    w += words(61, ti, i, a[0])
                elif name == "VStore":
                    w += words(62, *a)
                elif name in ("Extract", "Construct", "Phi", "Insert", "Shuffle"):
                    w += words({"Extract": 81, "Construct": 80, "Phi": 245, "Insert": 82, "Shuffle": 79}[name], ti, i, *a)
                elif name in EXT:
                    w += words(12, ti, i, m.glsl, EXT[name], *a)
                else:
                    w += words(OPC[name], ti, i, *a)
            t = b.term
            if t[0] == "switch":
                w += words(247, t[2], 0) + words(251, m.const(U32, 0), t[1])
                continue
            merge = t[2] if t[0] == "br" else t[4] if t[0] == "cbr" else None
            if merge:
                w += words(247, merge[1], 0) if merge[0] == "if" else words(246, merge[1], merge[2], 0)
            w += words(249, t[1]) if t[0] == "br" else words(250, *t[1:4]) if t[0] == "cbr" else words(253)
        return m.build(w, (LANES, 1, 1))

    # ---- the answer ---------------------------------------------------------------------------
    def reference(self, mem, gx, wx, lx):
        """Run invocation gx (lane lx of group wx) over `mem`, by SPIR-V's own rules."""
        env, types = dict(self.m.const_val), {i: t for (t, _), i in self.m.const_id.items()}
        by_label = {b.label: b for b in self.blocks}
        b, came_from, steps = self.blocks[0], 0, 0
        held = {i: env[init] if init else zero(t) for i, (t, _, init) in self.vars.items()}
        env.update({i: (i, ()) for i in self.vars})        # a pointer: the variable and the way into it
        while True:
            steps += 1
            if steps > 5000:
                raise RuntimeError("the reference does not end")
            # all phis read before one is written; a list is (value, predecessor) pairs
            env.update({i: env[next(a[j - 1] for j in range(1, len(a), 2) if a[j] == came_from)]
                        for name, i, t, a in b.ins if name == "Phi"})
            for name, i, t, a in b.ins:
                types[i] = t
                if name == "Phi":
                    continue
                if name == "Chain":
                    env[i] = (self.buffers[a[0]], env[a[1]])
                elif name == "Load":
                    who = {self.gid: gx, self.wid: wx, self.lid: lx}
                    env[i] = (who[a[0]], 0, 0) if a[0] in who else self.fetch(mem, *env[a[0]])
                elif name == "Store":
                    self.put(mem, *env[a[0]], env[a[1]])
                elif name == "VChain":
                    env[i] = (env[a[0]][0], env[a[0]][1] + tuple(env[x] for x in a[1:]))
                elif name == "VLoad":
                    env[i] = functools.reduce(lambda v, k: v[k], env[a[0]][1], held[env[a[0]][0]])
                elif name == "VStore":
                    v, path = env[a[0]]
                    held[v] = put_at(held[v], path, env[a[1]])
                elif name == "Extract":
                    env[i] = functools.reduce(lambda v, k: v[k], a[1:], env[a[0]])
                elif name == "Construct":
                    env[i] = tuple(env[x] for x in a)
                elif name == "Insert":
                    env[i] = put_at(env[a[1]], a[2:], env[a[0]])
                elif name == "Shuffle":
                    env[i] = tuple((env[a[0]] + env[a[1]])[k] for k in a[2:])
                elif name == "Times":
                    env[i] = tuple(op32(mul, x, env[a[1]]) for x in env[a[0]])
                else:
                    env[i] = evaluate(name, t, [env[x] for x in a], types.get(a[0]))
            t, came_from = b.term, b.label
            if t[0] == "ret":
                return
            b = by_label[t[1] if t[0] in ("br", "switch") else t[2] if env[t[1]] else t[3]]

    def fetch(self, mem, binding, index):
        t = self.elem[binding]
        if t == F64:
            return mem.rd(binding, index * 8 & M32, 2)
        if isinstance(t, tuple):
            step = 4 * (2 if t[2] == 2 else 4)
            return tuple(mem.rd(binding, (index * step & M32) + 4 * q) for q in range(t[2]))
        return mem.rd(binding, index * 4 & M32)

    def put(self, mem, binding, index, v):
        t = self.elem[binding]
        if t == F64:
            mem.wr(binding, index * 8 & M32, v, 2)
        elif isinstance(t, tuple):
            step = 4 * (2 if t[2] == 2 else 4)
            for q in range(t[2]):
                mem.wr(binding, (index * step & M32) + 4 * q, v[q])
        else:
            mem.wr(binding, index * 4 & M32, v)


def zero(t):
    """What a variable without an initializer holds: SPIR-V leaves it open, mabda makes it 0."""
    if isinstance(t, str):
        return False if t == "bool" else 0
    return tuple(zero(x) for x in (t[1:] if t[0] == "agg" else [t[1]] * t[2]))


def put_at(whole, path, part):
    """The tuple `whole` with `part` at `path`."""
    if not path:
        return part
    return tuple(put_at(x, path[1:], part) if k == path[0] else x for k, x in enumerate(whole))


FLOAT = {"FAdd": add, "FSub": sub, "FMul": mul, "FDiv": div, "FMin": fmin, "FMax": fmax, "Fma": fma,
         "Sqrt": fsqrt, "Floor": ffloor, "FClamp": lambda x, lo, hi: fmin(fmax(x, lo), hi)}


def evaluate(name, t, v, first_type):
    """One instruction's result: t its type, v its operands' values, first_type operand 0's type."""
    if isinstance(t, tuple):
        elem = first_type[1] if isinstance(first_type, tuple) else first_type
        return tuple(evaluate(name, t[1], [x[k] for x in v], elem) for k in range(t[2]))
    if name in ("Any", "All"):
        return any(v[0]) if name == "Any" else all(v[0])
    if name == "Dot":
        products = [op32(mul, a, b) for a, b in zip(*v)]
        total = products[0]
        for p in products[1:]:
            total = op32(add, total, p)
        return total
    if name in ("Not", "SNeg", "Bitcast", "Copy"):
        return {"Not": lambda a: ~a & M32, "SNeg": lambda a: -a & M32}.get(name, lambda a: a)(v[0])
    if name == "FNeg":
        return (op64 if t == F64 else op32)(lambda a: -a, v[0])
    if name == "Sra":
        return s32(v[0]) >> (v[1] & 31) & M32
    if name in ("IAdd", "ISub", "IMul", "And", "Or", "Xor"):
        a, b = v
        return {"IAdd": a + b, "ISub": a - b, "IMul": a * b, "And": a & b, "Or": a | b, "Xor": a ^ b}[name] & M32
    if name in ("Shl", "Shr"):
        return (v[0] << (v[1] & 31)) & M32 if name == "Shl" else v[0] >> (v[1] & 31)
    if name in ("UDiv", "UMod"):
        return v[0] // v[1] if name == "UDiv" else v[0] % v[1]
    if name in ("SDiv", "SRem", "SMod"):
        a, b = s32(v[0]), s32(v[1])
        q = abs(a) // abs(b)
        q = -q if (a < 0) != (b < 0) else q
        rem = a - q * b
        if name == "SMod" and rem and (rem < 0) != (b < 0):
            rem += b
        return (q if name == "SDiv" else rem) & M32
    if name in COMPARES:
        a, b = (s32(x) for x in v) if name[0] == "S" else v
        kind = {"IEqual": "==", "INotEqual": "!="}.get(name, name[1:])
        return {"==": a == b, "!=": a != b, "GT": a > b, "GE": a >= b, "LT": a < b, "LE": a <= b}[kind]
    if name.startswith(("FO", "FU")):
        a, b = (b2d(x) if first_type == F64 else b2f(fl(x)) for x in v)
        if a != a or b != b:
            return name[1] == "U"
        return {"E": a == b, "NE": a != b, "LT": a < b, "GT": a > b, "LE": a <= b, "GE": a >= b}[name[2:]]
    if name == "Select":
        return v[1] if v[0] else v[2]
    if name in ("LNot", "LAnd", "LOr", "LEq", "LNe"):
        a, b = v[0], v[-1]
        return {"LNot": not a, "LAnd": a and b, "LOr": a or b, "LEq": a == b, "LNe": a != b}[name]
    wide = t == F64
    if name == "Fma" and not wide:
        return fma32(*v)
    if name in FLOAT:
        return (op64 if wide else op32)(FLOAT[name], *v)
    if name == "FAbs":
        return v[0] & (0x7FFFFFFFFFFFFFFF if wide else 0x7FFFFFFF)
    if name == "Ldexp":
        return op64(lambda x: ldexp(x, s32(v[1])), v[0])
    if name in ("SToF", "UToF"):
        x = float(s32(v[0]) if name == "SToF" else v[0])
        return d2b(x) if wide else f2b(x)
    if name in ("FToS", "FToU"):
        x, (lo, hi) = b2d(v[0]) if first_type == F64 else b2f(v[0]), (-2**31, 2**31 - 1) if name == "FToS" else (0, M32)
        if is_open(x, lo, hi):
            raise RuntimeError("%s of %r, which SPIR-V leaves open" % (name, x))
        return int(x) & M32
    if name == "FConv":
        return cn64(d2b(b2f(fl(v[0])))) if wide else cn32(fl(f2b(b2d(v[0]))))
    raise RuntimeError("no reference for " + name)


def memory(seed):
    """What the buffers hold before a run: every binding the kernel may use, for 32 invocations."""
    r, mem = random.Random(seed * 7 + 1), Mem()
    floats = [0.0, -0.0, 1.0, -1.5, 0.5, 3.25, -7.0, 100.0, 0.1, 1e5, -2.75, 8.0]
    for i in range(32 * SLOTS):
        mem.wr(1, 4 * i, r.choice([0, 1, 2, 5, 31, M32, 0x80000000, r.getrandbits(32), r.getrandbits(8)]))
        mem.wr(2, 4 * i, f2b(r.choice(floats) * r.choice([1, r.random()])))
        mem.wr(3, 8 * i, d2b(r.choice(floats) * r.choice([1, r.random()])), 2)
    for i in range(4 * 32 * 4):
        mem.wr(4, 4 * i, f2b(r.choice(floats) * r.random()))
    return mem
