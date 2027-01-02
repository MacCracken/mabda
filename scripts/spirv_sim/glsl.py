"""glsl.py — random GLSL kernels, and the answer each must give.

kernels.py writes SPIR-V of its own; this writes what a programmer would, and glslang turns it into SPIR-V: every
local variable in Function memory, `&&` and `||` as blocks, chains into arrays of structs, and with spirv-opt -O the
phis, the merged blocks and the folded selects that a shipped kernel has. `Program(seed)` holds the text and the same
program as Python functions over a dict of variables.

A kernel has uint variables v0 .. v3 and some of: a uvec3 w, an array q[4], a struct p and two more in s[2], bools b0
and b1, a constant table tab[6] and a global g. Everything is 32-bit arithmetic, so there is one right answer. Each invocation
reads WORDS words of a[] and writes WORDS words of o[]; an early return leaves o[] as it was.
"""
import math
import random

from spv import M32, Mem

WORDS = 8
LANES = 8
UNTOUCHED = 0xDEADBEEF
TABLE = (1, 0x80000000, 7, 100, M32, 3)
NUMBERS = (0, 1, 2, 3, 7, M32, 0x80000000, 100)
ARITHMETIC = {"+": lambda x, y: x + y, "-": lambda x, y: x - y, "*": lambda x, y: x * y,
              "^": lambda x, y: x ^ y, "&": lambda x, y: x & y, "|": lambda x, y: x | y}
COMPARE = {"<": lambda x, y: x < y, ">": lambda x, y: x > y, "==": lambda x, y: x == y,
           "!=": lambda x, y: x != y, "<=": lambda x, y: x <= y, ">=": lambda x, y: x >= y}

HEAD = """#version 450
layout(local_size_x = %d) in;
layout(std430, binding = 0) buffer O { uint o[]; };
layout(std430, binding = 1) buffer A { uint a[]; };
%svoid main() {
  uint x = gl_GlobalInvocationID.x;
  uint at = x * 8u;
  uint v0 = a[at], v1 = a[at + 1u], v2 = x, v3 = gl_WorkGroupID.x;
"""
# What a kernel may have beside v0 .. v3: ahead of main, at its start, the words it leaves in o[].
PARTS = {
    "w": ("", "uvec3 w = uvec3(a[at + 2u], gl_LocalInvocationID.x, 3u);", ["w.x ^ w.y ^ w.z"]),
    "q": ("", "uint q[4]; for (uint k = 0u; k < 4u; k++) q[k] = a[at + 3u + k];", ["q[0] + q[1] * 3u + q[2] * 5u + q[3] * 7u"]),
    "p": ("struct P { uint n; uvec2 c; uint d[2]; };\n", "P p; p.n = v1; p.c = uvec2(v0, 6u); p.d = uint[2](1u, x);",
          ["p.n + p.c.x * 3u + p.c.y * 5u + p.d[0] * 7u + p.d[1] * 9u"]),
    "s": ("", "P s[2]; s[0] = p; s[1] = P(v2, uvec2(4u, v0), uint[2](9u, 8u));",
          ["s[0].n + s[0].c.y * 3u + s[0].d[1] * 5u + s[1].n * 7u + s[1].c.x * 9u + s[1].d[0] * 11u"]),
    "b": ("", "bool b0 = v0 < v1, b1 = false;", ["(b0 ? 1u : 0u) + (b1 ? 2u : 0u)"]),
    "g": ("uint g = 5u;\n", "", ["g"]),
    "tab": ("const uint tab[6] = uint[6](%s);\n" % ", ".join("%du" % x for x in TABLE), "", []),
}


class Leave(Exception):
    """A break, a continue or a return on its way out."""


class Program:
    def __init__(self, seed):
        self.r, self.depth, self.loops, self.counters, self.size = random.Random(seed), 0, 0, 0, 0
        self.parts = [k for k in PARTS if self.chance(.35)]
        if "s" in self.parts and "p" not in self.parts:
            self.parts.insert(self.parts.index("s"), "p")
        text, self.body = self.block(self.r.randrange(2, 5))
        out = ["v0 ^ v1", "v2 + v3 * 3u"] + [x for k in self.parts for x in PARTS[k][2]]
        self.source = "%s%s  %s\n%s}\n" % (
            HEAD % (LANES, "".join(PARTS[k][0] for k in self.parts)),
            "".join("  %s\n" % PARTS[k][1] for k in self.parts if PARTS[k][1]), text,
            "".join("  o[at + %du] = %s;\n" % (k, x) for k, x in enumerate(out)))

    # Everything below returns GLSL text and a function of the dict of variables.
    def place(self):
        """A uint that can be assigned: text, read, write."""
        r, k = self.r, self.r.randrange(4)
        kind = r.choice([x for x in ("v", "v", "v", "w", "q", "q[]", "p", "p.d[]", "s", "s[].d[]", "g")
                         if x == "v" or x[0] in self.parts])
        i, j = r.randrange(2), r.randrange(2)
        if kind == "v":
            return self.slot("v%d" % k, lambda e: (e["v"], k))
        if kind == "w":
            return self.slot("w." + "xyz"[k % 3], lambda e: (e["w"], k % 3))
        if kind == "q":
            return self.slot("q[%d]" % k, lambda e: (e["q"], k))
        if kind == "q[]":
            return self.slot("q[v%d & 3u]" % k, lambda e: (e["q"], e["v"][k] & 3))
        if kind == "p":
            return self.slot(*self.member("p", lambda e: e["p"], i, j))
        if kind == "p.d[]":
            return self.slot("p.d[v%d & 1u]" % k, lambda e: (e["p"][2], e["v"][k] & 1))
        if kind == "s":
            return self.slot(*self.member("s[v%d & 1u]" % k, lambda e: e["s"][e["v"][k] & 1], i, j))
        if kind == "s[].d[]":
            return self.slot("s[%d].d[v%d & 1u]" % (i, k), lambda e: (e["s"][i][2], e["v"][k] & 1))
        return self.slot("g", lambda e: (e["g"], 0))

    @staticmethod
    def slot(text, find):
        """find(e) gives (a list, an index)."""
        def write(e, x):
            held, k = find(e)
            held[k] = x

        def read(e):
            held, k = find(e)
            return held[k]
        return text, read, write

    def member(self, text, find, i, j):
        which = self.r.choice("ncd")
        if which == "n":
            return text + ".n", lambda e: (find(e), 0)
        if which == "c":
            return text + ".c." + "xy"[j], lambda e: (find(e)[1], j)
        return text + ".d[%d]" % j, lambda e: (find(e)[2], j)

    def number(self, depth=0):
        r, self.size = self.r, self.size + 1
        q = r.random()
        if depth > 2 or q < .32:
            text, read, _ = self.place()
            return text, read
        if q < .42:
            c = r.choice(NUMBERS)
            return "%du" % c, lambda e: c
        if q < .48 and "tab" in self.parts:
            k = r.randrange(4)
            return "tab[v%d %% 6u]" % k, lambda e: TABLE[e["v"][k] % 6]
        if q < .55:
            c, fc = self.condition(depth + 1)
            a, fa = self.number(depth + 1)
            b, fb = self.number(depth + 1)
            return "(%s ? %s : %s)" % (c, a, b), lambda e: fa(e) if fc(e) else fb(e)
        o = r.choice(list(ARITHMETIC))
        a, fa = self.number(depth + 1)
        b, fb = self.number(depth + 1)
        return "(%s %s %s)" % (a, o, b), lambda e: ARITHMETIC[o](fa(e), fb(e)) & M32

    def condition(self, depth=0):
        r = self.r
        q = r.random()
        if q < .15 and "b" in self.parts:
            k = r.randrange(2)
            return "b%d" % k, lambda e: e["b"][k]
        if q < .35 and depth < 2:
            o = r.choice(["&&", "||"])
            a, fa = self.condition(depth + 1)
            b, fb = self.condition(depth + 1)
            return "(%s %s %s)" % (a, o, b), (lambda e: fa(e) and fb(e)) if o == "&&" else (lambda e: fa(e) or fb(e))
        if q < .45:
            a, fa = self.condition(depth + 1)
            return "!" + a, lambda e: not fa(e)
        o = r.choice(list(COMPARE))
        a, fa = self.number(depth + 1)
        b, fb = self.number(depth + 1)
        return "(%s %s %s)" % (a, o, b), lambda e: COMPARE[o](fa(e), fb(e))

    def assignment(self):
        r = self.r
        q = r.random()
        if q < .1 and "b" in self.parts:
            k, (c, fc) = r.randrange(2), self.condition()
            return "b%d = %s;" % (k, c), lambda e: e["b"].__setitem__(k, bool(fc(e)))
        if q < .2 and "s" in self.parts:           # a whole struct, in or out of the array
            k, out = r.randrange(4), self.chance(.5)

            def copy(e):
                i = e["v"][k] & 1
                if out:
                    e["p"] = clone(e["s"][i])
                else:
                    e["s"][i] = clone(e["p"])
            return ("p = s[v%d & 1u];" if out else "s[v%d & 1u] = p;") % k, copy
        if q < .27 and "w" in self.parts:
            k, (x, fx) = r.randrange(4), self.number(1)

            def spread(e):
                v = fx(e)
                e["w"] = [(v + y) & M32 for y in (e["w"][2], e["w"][0], e["w"][1])]
            return "w = uvec3(%s) + w.zxy;" % x, spread
        text, _, write = self.place()
        x, fx = self.number()
        return "%s = %s;" % (text, x), lambda e: write(e, fx(e))

    def chance(self, p):
        return self.r.random() < p

    def block(self, n):
        texts, runs = [], []
        for _ in range(n):
            q = self.r.random()
            if q < .62 or self.depth >= 3 or self.size > 40:
                text, run = self.assignment()
            elif q < .86:
                text, run = self.branch()
            else:
                text, run = self.loop()
            texts.append(text)
            runs.append(run)

        def go(e):
            for run in runs:
                run(e)
        return " ".join(texts), go

    def branch(self):
        self.depth += 1
        c, fc = self.condition()
        a, fa = self.block(self.r.randrange(1, 3))
        b, fb = self.block(self.r.randrange(1, 3)) if self.chance(.4) else ("", lambda e: None)
        self.depth -= 1
        leave = None
        if self.loops and self.chance(.35):
            leave = self.r.choice(["break", "continue"])
        elif self.chance(.06):
            leave = "return"

        def go(e):
            if fc(e):
                fa(e)
                if leave:
                    raise Leave(leave)
            else:
                fb(e)
        return "if (%s) { %s%s }" % (c, a, " %s;" % leave if leave else "") + (" else { %s }" % b if b else ""), go

    def loop(self):
        """for, while (true) and do .. while, never more than four turns, and do .. while (false), a loop in name only."""
        self.depth += 1
        self.loops += 1
        i, self.counters = "i%d" % self.counters, self.counters + 1
        k, most, kind = self.r.randrange(4), self.r.randrange(1, 5), self.r.choice(["for", "for", "while", "do", "once"])
        varies = self.chance(.6)         # the limit is read again on every turn, as GLSL does
        limit = "(v%d & %du)" % (k, most) if varies else "%du" % most

        def bound(e):
            return e["v"][k] & most if varies else most
        body, run = self.block(self.r.randrange(1, 4))
        self.loops -= 1
        self.depth -= 1
        if kind == "for":
            text = "for (uint %s = 0u; %s < %s; %s++) { %s }" % (i, i, limit, i, body)
        elif kind == "while":
            text = "uint %s = 0u; while (true) { if (%s >= %s) break; %s++; %s }" % (i, i, limit, i, body)
        elif kind == "once":
            text = "do { %s } while (false);" % body
        else:
            text = "uint %s = 0u; do { %s++; %s } while (%s < %s);" % (i, i, body, i, limit)

        def go(e):
            turn = 0
            while True:
                if kind in ("for", "while") and turn >= bound(e):
                    return
                turn += 1
                try:
                    run(e)
                except Leave as way:
                    if way.args[0] == "break":
                        return
                    if way.args[0] == "return":
                        raise
                if kind == "once" or kind == "do" and turn >= bound(e):
                    return
        return text, go

    # ---- the answer ---------------------------------------------------------------------------
    def reference(self, mem, gx, wx, lx):
        """Run invocation gx (lane lx of group wx) over `mem`."""
        a = [mem.rd(1, 4 * (WORDS * gx + k)) for k in range(WORDS)]
        p = [a[1], [a[0], 6], [1, gx]]
        e = dict(v=[a[0], a[1], gx, wx], w=[a[2], lx, 3], q=a[3:7], p=p, s=[clone(p), [gx, [4, a[0]], [9, 8]]],
                 b=[a[0] < a[1], False], g=[5])
        try:
            self.body(e)
        except Leave:
            return
        v, w, q, p, (s, t) = e["v"], e["w"], e["q"], e["p"], e["s"]
        left = {"w": w[0] ^ w[1] ^ w[2], "q": q[0] + q[1] * 3 + q[2] * 5 + q[3] * 7,
                "p": p[0] + p[1][0] * 3 + p[1][1] * 5 + p[2][0] * 7 + p[2][1] * 9,
                "s": s[0] + s[1][1] * 3 + s[2][1] * 5 + t[0] * 7 + t[1][0] * 9 + t[2][0] * 11,
                "b": e["b"][0] + 2 * e["b"][1], "g": e["g"][0]}
        out = [v[0] ^ v[1], v[2] + v[3] * 3] + [left[k] for k in self.parts if k in left]
        for k, x in enumerate(out):
            mem.wr(0, 4 * (WORDS * gx + k), x & M32)


def clone(p):
    return [p[0], p[1][:], p[2][:]]


# ---- kernels whose invocations talk to each other ---------------------------------------------
GROUP_HEAD = """#version 450
layout(local_size_x = %d, local_size_y = %d, local_size_z = %d) in;
layout(std430, binding = 0) coherent buffer O { uint o[]; };
layout(std430, binding = 1) buffer A { uint a[]; };
%svoid main() {
  uint i = gl_LocalInvocationIndex, first = gl_WorkGroupID.x * %du, at = (first + i) * 8u;
  uint v0 = a[at], v1 = a[at + 1u], v2 = i;
"""
SIZES = ((8, 1, 1), (64, 1, 1), (65, 1, 1), (100, 1, 1), (128, 1, 1), (4, 8, 5), (2, 3, 32), (130, 1, 1))
SHARED = {
    "s": "shared uint s[%d];\n",
    "t": "struct T { uint n; bool f; uvec2 c; uint d[2]; };\nshared T t[%d];\n",
    "b": "shared bool b[%d];\n",
    "one": "shared uint one;\n",
}


class GroupProgram:
    """Workgroup memory and barriers. In turns, every invocation writes places that are its own this time (i * M + C
    modulo the group's size, M prime to it), the group stops, and every invocation reads whatever place its own
    numbers say; and the same through o[]. Turns stand in loops and in ifs whose condition is the same for the
    whole group, which the compiler cannot know. `barrier` is in the text only between turns."""

    def __init__(self, seed):
        self.r = random.Random(seed)
        r = self.r
        self.size = r.choice(SIZES)
        self.n = self.size[0] * self.size[1] * self.size[2]
        self.has = [k for k in SHARED if r.random() < .5] or ["s"]
        self.loops = 0
        text, self.steps = self.turns(r.randrange(1, 4), 0)
        # every place is written before anything reads it
        start, self.start = self.write(all_of=True)
        names = "".join(SHARED[k] % self.n if "%" in SHARED[k] else SHARED[k] for k in self.has)
        self.source = "%s  %s barrier();\n  %s\n  o[at] = v0; o[at + 1u] = v1; o[at + 2u] = v2;\n}\n" % (
            GROUP_HEAD % (*self.size, names, self.n), start, text)

    def number(self, depth=0):
        r, q = self.r, self.r.random()
        if depth > 1 or q < .5:
            k = r.randrange(3)
            return "v%d" % k, lambda e: e["v"][k]
        if q < .6:
            c = r.choice(NUMBERS)
            return "%du" % c, lambda e: c
        o = r.choice(list(ARITHMETIC))
        a, fa = self.number(depth + 1)
        b, fb = self.number(depth + 1)
        return "(%s %s %s)" % (a, o, b), lambda e: ARITHMETIC[o](fa(e), fb(e)) & M32

    def own_place(self):
        """A place of each invocation's own: text, function."""
        m = self.r.choice([m for m in (1, 1, 3, 7, 11, self.n - 1) if math.gcd(m, self.n) == 1])
        c, turn = self.r.randrange(self.n), self.loops and self.r.random() < .5
        text = "(i * %du + %du%s) %% %du" % (m, c, " + r%d" % self.loops if turn else "", self.n)
        depth = self.loops
        return text, lambda e: (e["i"] * m + c + (e["r"][depth] if turn else 0)) % self.n

    def write(self, all_of=False):
        """What one turn writes: text, a function of (an invocation's variables, the group's memory)."""
        r, texts, runs = self.r, [], []
        for what in self.has if all_of else r.sample(self.has, r.randrange(1, len(self.has) + 1)):
            at, place = self.own_place()
            x, fx = self.number()
            y, fy = self.number()
            bare = all_of or r.random() < .6
            guard = "" if bare else "if ((%s & 1u) != 0u) " % y

            def put(e, g, what=what, place=place, fx=fx, fy=fy, bare=bare, part=r.randrange(4), lane=r.randrange(self.n)):
                if what == "one":
                    if e["i"] == lane:
                        g["one"] = fx(e)
                    return
                if not bare and not fy(e) & 1:
                    return
                k, v = place(e), fx(e)
                if what == "s":
                    g["s"][k] = v
                elif what == "b":
                    g["b"][k] = v > 5
                elif all_of:
                    g["t"][k] = [v, v > 7, [e["i"], v], [3, v ^ 9]]
                elif part == 0:
                    g["t"][k][0] = v
                elif part == 1:
                    g["t"][k][1] = v > 9
                elif part == 2:
                    g["t"][k][2] = [v, 1]
                else:
                    g["t"][k][3][e["v"][2] & 1] = v
            part, lane = put.__defaults__[-2:]
            if what == "one":
                texts.append("if (i == %du) one = %s;" % (lane, x))
            elif what == "s":
                texts.append("%ss[%s] = %s;" % (guard, at, x))
            elif what == "b":
                texts.append("%sb[%s] = %s > 5u;" % (guard, at, x))
            elif all_of:
                texts.append("{ uint h = %s; t[%s] = T(h, h > 7u, uvec2(i, h), uint[2](3u, h ^ 9u)); }" % (x, at))
            else:
                texts.append(guard + ["t[%s].n = %s;", "t[%s].f = %s > 9u;", "t[%s].c = uvec2(%s, 1u);",
                                      "t[%s].d[v2 & 1u] = %s;"][part] % (at, x))
            runs.append(put)

        def go(e, g):
            for run in runs:
                run(e, g)
        return " ".join(texts), go

    def read(self):
        """Take a few numbers out of the group's memory, from any place."""
        r, texts, runs = self.r, [], []
        for _ in range(r.randrange(1, 3)):
            what, into, (x, fx) = r.choice(self.has), r.randrange(3), self.number(1)
            part = r.randrange(4)
            o = r.choice(["+", "^", "-"])
            here = "(%s) %% %du" % (x, self.n)
            text = {"s": "s[%s]" % here, "b": "(b[%s] ? 3u : 8u)" % here, "one": "one",
                    "t": ["t[%s].n", "(t[%s].f ? 5u : 6u)", "t[%s].c.y", "t[%s].d[v0 & 1u]"][part] % here}[what]

            def get(e, g, what=what, into=into, fx=fx, part=part, o=o):
                k, v = fx(e) % self.n, e["v"]
                if what == "one":
                    got = g["one"]
                elif what == "s":
                    got = g["s"][k]
                elif what == "b":
                    got = 3 if g["b"][k] else 8
                else:
                    t = g["t"][k]
                    got = [t[0], 5 if t[1] else 6, t[2][1], t[3][v[0] & 1]][part]
                v[into] = ARITHMETIC[o](v[into], got) & M32
            texts.append("v%d = v%d %s %s;" % (into, into, o, text))
            runs.append(get)

        def go(e, g):
            for run in runs:
                run(e, g)
        return " ".join(texts), go

    def through_buffer(self):
        """Each writes its own word of o[], all stop, each reads another's."""
        x, fx = self.number()
        y, fy = self.number(1)
        k = self.r.randrange(3)
        text = ("o[at + 7u] = %s; memoryBarrierBuffer(); barrier(); v%d ^= o[(first + (%s) %% %du) * 8u + 7u]; "
                "memoryBarrierBuffer(); barrier();" % (x, k, y, self.n))

        def put(e, g):
            g["o"][e["i"]] = fx(e)

        def get(e, g):
            e["v"][k] ^= g["o"][fy(e) % self.n]
        return text, [("each", put), ("each", get)]

    def turns(self, n, depth):
        """Returns text and steps: ("each", f) for every invocation, ("loop", turns, steps), ("if", f, steps)."""
        r, texts, steps = self.r, [], []
        for _ in range(n):
            q = r.random()
            if q < .25 and depth < 2:
                self.loops += 1
                name, many = self.loops, r.randrange(1, 4)
                body, inner = self.turns(r.randrange(1, 3), depth + 1)
                self.loops -= 1
                varies = r.random() < .4
                limit = "gl_WorkGroupID.x %% 2u + %du" % many if varies else "%du" % many
                texts.append("for (uint r%d = 0u; r%d < %s; r%d++) { %s }" % (name, name, limit, name, body))
                steps.append(("loop", lambda wx, many=many, varies=varies: wx % 2 + many if varies else many, name, inner))
            elif q < .4 and depth < 2:
                body, inner = self.turns(1, depth + 1)
                k, here = r.randrange(self.n), "s" in self.has and r.random() < .6
                # no one may write s[] again before all have read it
                texts.append(("{ bool c = (s[%du] & 1u) == 0u; barrier(); if (c) { %s } }" % (k, body)) if here
                             else "if (gl_WorkGroupID.x == 0u) { %s }" % body)
                steps.append(("if", lambda g, wx, k=k, here=here: not g["s"][k] & 1 if here else wx == 0, inner))
            elif q < .5:
                text, inner = self.through_buffer()
                texts.append(text)
                steps += inner
            else:
                a, fa = self.write()
                b, fb = self.read()
                texts.append("%s barrier(); %s barrier();" % (a, b))
                steps += [("each", fa), ("each", fb)]
        return " ".join(texts), steps

    def reference(self, mem, wx):
        """Run group wx over `mem`, every step by every invocation before the next."""
        lanes = []
        for i in range(self.n):
            at = WORDS * (wx * self.n + i)
            lanes.append(dict(i=i, v=[mem.rd(1, 4 * at), mem.rd(1, 4 * at + 4), i], r={}))
        g = dict(s=[0] * self.n, b=[False] * self.n, t=[None] * self.n, one=0, o={})

        def run(steps):
            for step in steps:
                if step[0] == "each":
                    for e in lanes:
                        step[1](e, g)
                elif step[0] == "if":
                    if step[1](g, wx):
                        run(step[2])
                else:
                    for turn in range(step[1](wx)):
                        for e in lanes:
                            e["r"][step[2]] = turn
                        run(step[3])
        run([("each", self.start)] + self.steps)
        for e in lanes:
            at = WORDS * (wx * self.n + e["i"])
            for k in range(3):
                mem.wr(0, 4 * (at + k), e["v"][k])
            if e["i"] in g["o"]:
                mem.wr(0, 4 * (at + 7), g["o"][e["i"]])


def memory(seed, lanes=LANES):
    """What the buffers hold before a run, for four groups."""
    r, mem = random.Random(seed * 11 + 3), Mem()
    for i in range(4 * lanes * WORDS):
        mem.wr(0, 4 * i, UNTOUCHED)
        mem.wr(1, 4 * i, r.choice([0, 1, 2, 3, 5, M32, r.getrandbits(32), r.getrandbits(4)]))
    return mem
