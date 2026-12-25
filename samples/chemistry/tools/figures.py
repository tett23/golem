#!/usr/bin/env python3
"""Expand the figure macros of the drafts: a line that is one upper-case word
is replaced by TikZ paths computed here. Used while the drafts were written;
the chapters hold the results."""
import math, random, re, sys

def brown():
    rnd = random.Random(7)
    x, y = 2.6, 2.4
    pts = [(x, y)]
    for _ in range(150):
        x += rnd.gauss(0, 0.33); y += rnd.gauss(0, 0.33)
        x = min(max(x, 0.1), 5.9); y = min(max(y, 0.1), 5.9)
        pts.append((x, y))
    out = []
    for i in range(0, 150, 50):
        out.append(r"\draw[ai] " + " -- ".join("(%.2f,%.2f)" % p for p in pts[i:i+51]) + ";")
    out.append(r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.12);" % pts[0])
    out.append(r"\fill (%.2f,%.2f) circle (0.12);" % pts[-1])
    return out

def pack(n, seed):
    # relax n unit discs into a compact cluster
    rnd = random.Random(seed)
    p = [[rnd.uniform(-1, 1), rnd.uniform(-1, 1)] for _ in range(n)]
    d = 0.62
    for _ in range(4000):
        for i in range(n):
            p[i][0] *= 0.995; p[i][1] *= 0.995
            for j in range(i):
                dx, dy = p[i][0]-p[j][0], p[i][1]-p[j][1]
                r = math.hypot(dx, dy) or 1e-6
                if r < d:
                    k = (d-r)/r/2
                    p[i][0] += dx*k; p[i][1] += dy*k
                    p[j][0] -= dx*k; p[j][1] -= dy*k
    return p

def cluster(z, n, cx, cy, seed, scale=1.0):
    p = pack(z+n, seed)
    kinds = [1]*z + [0]*n
    random.Random(seed+1).shuffle(kinds)
    return [r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (%.2f);" % ("ai-mid" if k else "paper", cx+scale*x, cy+scale*y, 0.33*scale) for (x, y), k in zip(p, kinds)]

def carbon():
    return cluster(6, 6, 1.5, 0, 3) + cluster(6, 7, 6.0, 0, 4) + cluster(6, 8, 10.5, 0, 5)


def poly(pts, opts, close=False):
    return r"\draw[%s] " % opts + " -- ".join("(%.2f,%.2f)" % p for p in pts) + (" -- cycle;" if close else ";")

def lobes():
    # contours of |psi| of the hydrogen 2p orbital, in a plane through the axis
    out = []
    for level, style in ((0.15, "ai-light,thick"), (0.35, "ai-mid,thick"), (0.6, "ai,thick"), (0.85, "ai,very thick")):
        k = level * 2 / math.e
        up = []
        tmax = math.acos(level)
        n = 40
        inner, outer = [], []
        for i in range(-n, n + 1):
            th = tmax * i / n
            g = min(k / math.cos(th), 2 / math.e)
            def root(lo, hi):
                rising = lo < hi
                for _ in range(60):
                    m = (lo + hi) / 2
                    if m * math.exp(-m / 2) < g: lo = m
                    else: hi = m
                return m
            a, b = root(0, 2), root(40, 2)
            inner.append((a * math.sin(th), a * math.cos(th)))
            outer.append((b * math.sin(th), b * math.cos(th)))
        s = 0.42
        for sign in (1, -1):
            pts = [(5.9 + s * x, sign * s * z) for x, z in outer + inner[::-1]]
            out.append(poly(pts, style, True))
    return out

def elements():
    rows = [l.rstrip("\n").split("\t") for l in open("data/elements.tsv", encoding="utf-8")][1:]
    return rows

def ionization():
    head = open("data/elements.tsv", encoding="utf-8").readline().rstrip("\n").split("\t")
    col = [i for i, h in enumerate(head) if h.startswith("第一イオン化エネルギー")][0]
    pts = [(int(r[0]), float(r[col])) for r in elements() if len(r) > col and r[col] and int(r[0]) <= 103]
    X, Y = 0.128, 0.25
    out = [r"\draw[->] (0,0) -- (13.7,0) node[below left] {原子番号};", r"\draw[->] (0,0) -- (0,6.9) node[above] {eV};"]
    for y in (5, 10, 15, 20, 25):
        out.append(r"\draw[ink-pale] (0,%.2f) -- (13.4,%.2f);" % (y*Y, y*Y))
        out.append(r"\node[anchor=east] at (-0.05,%.2f) {%d};" % (y*Y, y))
    for x in (20, 40, 60, 80, 100):
        out.append(r"\draw (%.2f,0) -- (%.2f,-0.1);" % (x*X, x*X))
    out.append(poly([(z*X, e*Y) for z, e in pts], "ai,thick"))
    d = dict(pts)
    for z, name, dx, dy in ((2, "He", .25, .15), (10, "Ne", 0, .3), (18, "Ar", 0, .3), (36, "Kr", 0, .3), (54, "Xe", 0, .3), (86, "Rn", 0, .3)):
        out.append(r"\fill[ai] (%.2f,%.2f) circle (0.09);" % (z*X, d[z]*Y))
        out.append(r"\node at (%.2f,%.2f) {%s %d};" % (z*X+dx+0.25, d[z]*Y+dy, name, z))
    for z, name in ((3, "Li"), (11, "Na"), (19, "K"), (37, "Rb"), (55, "Cs"), (87, "Fr")):
        out.append(r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.08);" % (z*X, d[z]*Y))
        out.append(r"\node[below] at (%.2f,%.2f) {%s};" % (z*X, d[z]*Y-0.05, name))
    return out

def ptable_pos(z):
    table = [(1, 1, 1), (2, 1, 18)]
    if z == 1: return 1, 1
    if z == 2: return 1, 18
    for start, period in ((3, 2), (11, 3)):
        if start <= z < start + 8:
            k = z - start
            return period, (k + 1 if k < 2 else k + 11)
    for start, period in ((19, 4), (37, 5)):
        if start <= z < start + 18: return period, z - start + 1
    for start, period in ((55, 6), (87, 7)):
        if start <= z < start + 32:
            k = z - start
            if k < 2: return period, k + 1
            if k < 16: return period + 2.5, k + 1.0 + 0.0
            return period, k - 13
    return None

def blocks():
    out = []
    w, h = 0.74, 0.8
    fills = {"s": "ai-light", "p": "ai-pale", "d": "ink-pale", "f": "paper"}
    for r in elements():
        z = int(r[0]); per, col = ptable_pos(z)
        if per > 8: b = "f"
        elif col <= 2 or z == 2: b = "s"
        elif col >= 13: b = "p"
        else: b = "d"
        x, y = (col - 1) * w, -per * h
        closed = z in (2, 10, 18, 36, 54, 86, 118)
        out.append(r"\filldraw[fill=%s,draw=%s%s] (%.2f,%.2f) rectangle (%.2f,%.2f);" % (fills[b], "ink" if closed else "ink-mid", ",very thick" if closed else "", x, y, x + w, y + h))
        out.append(r"\node at (%.2f,%.2f) {%s};" % (x + w/2, y + h/2, r[1]))
    for n in range(1, 8):
        out.append(r"\node[anchor=east] at (-0.1,%.2f) {%d};" % (-n * h + h/2, n))
    return out

def boxes():
    out = []
    names = [("H", "水素"), ("He", "ヘリウム"), ("Li", "リチウム"), ("Be", "ベリリウム"), ("B", "ホウ素"), ("C", "炭素"), ("N", "窒素"), ("O", "酸素"), ("F", "ふっ素"), ("Ne", "ネオン")]
    xs = [4.0, 5.6, 7.2, 8.0, 8.8]
    for x, l in ((4.4, "1s"), (6.0, "2s"), (8.4, "2p")):
        out.append(r"\node at (%.2f,0.55) {%s};" % (x, l))
    for i, (s, ja) in enumerate(names):
        z = i + 1; y = -0.95 * i
        occ = [0] * 5
        left = z
        for k in (0, 1):
            occ[k] = min(2, left); left -= occ[k]
        for k in range(2, 5):
            if left: occ[k] += 1; left -= 1
        for k in range(2, 5):
            if left: occ[k] += 1; left -= 1
        out.append(r"\node[anchor=west] at (0,%.2f) {%d};" % (y - 0.32, z))
        out.append(r"\node[anchor=west] at (0.8,%.2f) {%s %s};" % (y - 0.32, s, ja))
        for k, x in enumerate(xs):
            out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) rectangle (%.2f,%.2f);" % ("ai-pale" if occ[k] == 2 else "paper", x, y - 0.68, x + 0.8, y + 0.04))
            if occ[k] >= 1: out.append(r"\draw[ai,thick,->] (%.2f,%.2f) -- (%.2f,%.2f);" % (x + 0.27, y - 0.58, x + 0.27, y - 0.06))
            if occ[k] == 2: out.append(r"\draw[ai,thick,<-] (%.2f,%.2f) -- (%.2f,%.2f);" % (x + 0.53, y - 0.58, x + 0.53, y - 0.06))
    out.append(r"\node[anchor=west] at (10.0,%.2f) {1s が埋まる};" % (-0.95 - 0.32))
    out.append(r"\node[anchor=west] at (10.0,%.2f) {一つずつ入る};" % (-0.95*6 - 0.32))
    out.append(r"\node[anchor=west] at (10.0,%.2f) {2p まで埋まる};" % (-0.95*9 - 0.32))
    return out

def core():
    pts = [(1.1*x/20, 18*(x/20)**2*math.exp(-x/10)) for x in range(0, 121)]
    return [r"\fill[ai-light] " + " -- ".join("(%.2f,%.2f)" % q for q in pts) + " -- cycle;"]


def mol(atoms, bonds, lone=(), dx=0, dy=0, gap=0.34):
    """atoms: name -> (x, y, text); bonds: (a, b, order); lone: (atom, angle)."""
    out = []
    if isinstance(atoms, list): atoms = {i: (x, y, s) for i, (s, x, y) in enumerate(atoms)}
    for a, b, k in bonds:
        (x1, y1, _), (x2, y2, _) = atoms[a], atoms[b]
        L = math.hypot(x2 - x1, y2 - y1); ux, uy = (x2 - x1) / L, (y2 - y1) / L
        for s in {1: (0,), 2: (-.09, .09), 3: (-.14, 0, .14)}[k]:
            out.append(r"\draw[thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (dx + x1 + ux*gap - uy*s, dy + y1 + uy*gap + ux*s, dx + x2 - ux*gap - uy*s, dy + y2 - uy*gap + ux*s))
    for a, ang in lone:
        x, y, _ = atoms[a]; r = math.radians(ang)
        cx, cy = dx + x + 0.36 * math.cos(r), dy + y + 0.36 * math.sin(r)
        for s in (-.11, .11):
            out.append(r"\fill[ai] (%.2f,%.2f) circle (0.055);" % (cx - s * math.sin(r), cy + s * math.cos(r)))
    for x, y, txt in atoms.values():
        out.append(r"\node at (%.2f,%.2f) {%s};" % (dx + x, dy + y, txt))
    return out

def arms():
    out = []
    data = [("H", 1, "水素"), ("O", 2, "酸素"), ("N", 3, "窒素"), ("C", 4, "炭素")]
    angs = {1: [0], 2: [-37, -143], 3: [-90, 30, 150], 4: [0, 90, 180, 270]}
    names = [r"$\text{H}_2$", r"$\text{H}_2\text{O}$", r"$\text{NH}_3$", r"$\text{CH}_4$"]
    for i, (s, k, ja) in enumerate(data):
        cx = 1.2 + 3.4 * i
        for a in angs[k]:
            r = math.radians(a)
            out.append(r"\draw[ai,very thick] (%.2f,3) -- (%.2f,%.2f);" % (cx, cx + 0.85*math.cos(r), 3 + 0.85*math.sin(r)))
        out.append(r"\filldraw[fill=ai-pale,draw=ink] (%.2f,3) circle (0.4);" % cx)
        out.append(r"\node at (%.2f,3) {%s};" % (cx, s))
        out.append(r"\node at (%.2f,1.45) {%s %d 本};" % (cx, ja, k))
        at = {"c": (0, 0, s)}; bo = []
        for j, a in enumerate(angs[k]):
            r = math.radians(a)
            at["h%d" % j] = (1.0*math.cos(r), 1.0*math.sin(r), "H"); bo.append(("c", "h%d" % j, 1))
        if k == 1: at = {"c": (-.5, 0, "H"), "h": (.5, 0, "H")}; bo = [("c", "h", 1)]
        out += mol(at, bo, (), cx, -0.4)
        out.append(r"\node at (%.2f,-2.0) {%s};" % (cx, names[i]))
    return out

def isomers():
    e = {"a": (0, 0, "C"), "b": (1.1, 0, "C"), "o": (2.2, 0, "O"), "h": (3.3, 0, "H"), "1": (-1.1, 0, "H"), "2": (0, 1, "H"), "3": (0, -1, "H"), "4": (1.1, 1, "H"), "5": (1.1, -1, "H")}
    out = mol(e, [("1", "a", 1), ("a", "b", 1), ("b", "o", 1), ("o", "h", 1), ("a", "2", 1), ("a", "3", 1), ("b", "4", 1), ("b", "5", 1)], [("o", 90), ("o", 270)], 1.4, 0)
    m = {"a": (0, 0, "C"), "o": (1.1, 0, "O"), "b": (2.2, 0, "C"), "1": (-1.1, 0, "H"), "2": (0, 1, "H"), "3": (0, -1, "H"), "4": (3.3, 0, "H"), "5": (2.2, 1, "H"), "6": (2.2, -1, "H")}
    out += mol(m, [("1", "a", 1), ("a", "o", 1), ("o", "b", 1), ("b", "4", 1), ("a", "2", 1), ("a", "3", 1), ("b", "5", 1), ("b", "6", 1)], [("o", 90), ("o", 270)], 8.6, 0)
    return out

def lewisset():
    out = []
    w = {"o": (0, 0, "O"), "1": (-.8, -.65, "H"), "2": (.8, -.65, "H")}
    out += mol(w, [("o", "1", 1), ("o", "2", 1)], [("o", 55), ("o", 125)], 1.0, 0)
    n = {"n": (0, 0, "N"), "1": (-1, 0, "H"), "2": (1, 0, "H"), "3": (0, -1, "H")}
    out += mol(n, [("n", "1", 1), ("n", "2", 1), ("n", "3", 1)], [("n", 90)], 4.1, 0)
    c = {"c": (0, 0, "C"), "1": (-1.1, 0, "O"), "2": (1.1, 0, "O")}
    out += mol(c, [("c", "1", 2), ("c", "2", 2)], [("1", 130), ("1", 230), ("2", 50), ("2", 310)], 7.6, 0)
    m = {"a": (-.55, 0, "N"), "b": (.55, 0, "N")}
    out += mol(m, [("a", "b", 3)], [("a", 180), ("b", 0)], 11.3, 0)
    for x, t in ((1.0, r"$\text{H}_2\text{O}$"), (4.1, r"$\text{NH}_3$"), (7.6, r"$\text{CO}_2$"), (11.3, r"$\text{N}_2$")):
        out.append(r"\node at (%.2f,-1.8) {%s};" % (x, t))
    return out

def ozone():
    s = {"a": (-1.05, -.6, "O"), "o": (0, 0, "O"), "b": (1.05, -.6, "O")}
    out = mol(s, [("a", "o", 2), ("o", "b", 1)], [("a", 100), ("a", 260), ("o", 90), ("b", 80), ("b", 330), ("b", 260)], 1.8, 0)
    out += mol(s, [("a", "o", 1), ("o", "b", 2)], [("a", 100), ("a", 210), ("a", 280), ("o", 90), ("b", 80), ("b", 280)], 6.4, 0)
    out.append(r"\draw[<->,ai,thick] (3.6,-0.3) -- (4.6,-0.3);")
    x = 10.9
    out.append(r"\filldraw[fill=ai-pale,draw=ai,thick] (%.2f,-0.75) .. controls (%.2f,0.6) and (%.2f,0.6) .. (%.2f,-0.75) .. controls (%.2f,-1.3) and (%.2f,-0.25) .. (%.2f,-0.25) .. controls (%.2f,-0.25) and (%.2f,-1.3) .. (%.2f,-0.75);" % (x-1.55, x-1.0, x+1.0, x+1.55, x+.9, x+.6, x, x-.6, x-.9, x-1.55))
    for a, b in ((x-1.05, -.6), (x, 0), (x+1.05, -.6)):
        out.append(r"\node at (%.2f,%.2f) {O};" % (a, b))
    out.append(r"\node at (4.1,-1.9) {二つの式};")
    out.append(r"\node at (%.2f,-1.9) {一つの分子};" % x)
    return out

def benzene():
    out = []
    def ring(cx, start, circle=False):
        p = [(cx + 1.25*math.cos(math.radians(90+60*i)), 1.25*math.sin(math.radians(90+60*i))) for i in range(6)]
        for i in range(6):
            a, b = p[i], p[(i+1) % 6]
            out.append(r"\draw[thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (a + b))
            if not circle and i % 2 == start:
                f = 0.82
                mx, my = (a[0]+b[0])/2, (a[1]+b[1])/2
                q = lambda u: (cx + (u[0]-cx)*f, u[1]*f)
                A, B = q(a), q(b)
                out.append(r"\draw[ai,very thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (A[0]*.9+B[0]*.1, A[1]*.9+B[1]*.1, B[0]*.9+A[0]*.1, B[1]*.9+A[1]*.1))
        if circle: out.append(r"\draw[ai,very thick] (%.2f,0) circle (0.78);" % cx)
    ring(1.6, 0); ring(5.6, 1); ring(11.0, 0, True)
    out.append(r"\draw[<->,ai,thick] (3.1,0) -- (4.1,0);")
    out.append(r"\node at (3.6,-2.0) {二つの式};")
    out.append(r"\node at (11.0,-2.0) {一つの分子};")
    return out


def eneg():
    val = {r[1]: r[-1] for r in elements()}
    rows = [(["Li", "Be", "B", "C", "N", "O", "F"], "ai,very thick", [0,1,2,3,4,5,6]), (["Na", "Mg", "Al", "Si", "P", "S", "Cl"], "ink-mid,thick", [0,1,2,3,4,5,6]), (["K", "Ca", "Ga", "Ge", "As", "Se", "Br"], "ink-light,thick", [0,1,2,3,4,5,6])]
    out = [r"\draw[->] (0,0) -- (13.2,0);", r"\draw[->] (0,0) -- (0,6.2) node[above] {電気陰性度};"]
    for y in (1, 2, 3, 4):
        out.append(r"\draw[ink-pale] (0,%.2f) -- (12.9,%.2f);" % (1.35*y, 1.35*y))
        out.append(r"\node[anchor=east] at (-0.1,%.2f) {%d};" % (1.35*y, y))
    for names, st, ks in rows:
        out.append(poly([(0.9 + 1.9*k, 1.35*float(val[n])) for n, k in zip(names, ks)], st))
    for names, st, ks in rows:
        for n, k in zip(names, ks):
            x, y = 0.9 + 1.9*k, 1.35*float(val[n])
            fill = "ai-light" if st.startswith("ai") else "paper"
            out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (0.24);" % (fill, x, y))
            out.append(r"\node at (%.2f,%.2f) {%s};" % (x, y, n))
    h = 1.35*float(val["H"])
    out.append(r"\draw[dashed] (0,%.2f) -- (12.9,%.2f);" % (h, h))
    out.append(r"\node[anchor=west] at (0.1,%.2f) {水素};" % (h + 0.25))
    for k, l in enumerate(["1 族", "2 族", "13 族", "14 族", "15 族", "16 族", "17 族"]):
        out.append(r"\node[below] at (%.2f,-0.1) {%s};" % (0.9 + 1.9*k, l))
    return out


def haber():
    # sodium chloride, kJ/mol
    k = 0.0082
    steps = [(0, "金属と気体"), (107.5, "Na の気体"), (107.5+121.3, "Cl の原子"), (107.5+121.3+495.85, "電子を剥がす"), (107.5+121.3+495.85-348.58, "電子を渡す"), (-411.1, "結晶")]
    out = [r"\draw[->] (0,%.2f) -- (0,%.2f) node[above] {エネルギー};" % (-450*k, 790*k)]
    w = 1.62
    for i, (e, l) in enumerate(steps):
        x = 0.5 + i * 2.1
        out.append(r"\draw[%svery thick] (%.2f,%.2f) -- (%.2f,%.2f);" % ("ai," if i == 5 else "", x, e*k, x + w, e*k))
        up = i in (0, 1, 2, 3, 4)
        out.append(r"\node[%s] at (%.2f,%.2f) {%s};" % ("below" if i in (0, 1, 2, 5) else ("above" if i == 3 else "below"), x + w/2, e*k, l))
        if i:
            p = steps[i-1][0]
            xx = x - 0.24
            out.append(r"\draw[%s->] (%.2f,%.2f) -- (%.2f,%.2f);" % ("" if e > p else "ai,thick,", xx, p*k, xx, e*k))
            d = e - p
            yy = (p + e)/2*k
            out.append(r"\node[anchor=%s] at (%.2f,%.2f) {$%s%d$};" % ("west" if i in (4, ) else "east", xx + (0.08 if i == 4 else -0.05), yy + (0.12 if i in (1, 2) else 0), "+" if d > 0 else "-", round(abs(d))))
    out.append(r"\draw[dashed] (%.2f,0) -- (12.8,0);" % (0.5 + w))
    out.append(r"\draw[<->] (12.8,0) -- (12.8,%.2f);" % (-411.1*k))
    out.append(r"\node[anchor=west] at (12.85,%.2f) {$-411$};" % (-205*k))
    return out

def graphene():
    out, seen = [], set()
    a = 0.75
    for i in range(4):
        for j in range(3):
            cx = 0.9 + i * a * math.sqrt(3) + (j % 2) * a * math.sqrt(3) / 2
            cy = 0.9 + j * 1.5 * a
            p = [(round(cx + a*math.cos(math.radians(30+60*k)), 2), round(cy + a*math.sin(math.radians(30+60*k)), 2)) for k in range(6)]
            for k in range(6):
                e = tuple(sorted((p[k], p[(k+1) % 6])))
                key = tuple((round(u*10), round(v*10)) for u, v in e)
                if key not in seen:
                    seen.add(key)
                    out.append(r"\draw[ai,very thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (e[0] + e[1]))
    pts = {}
    for l in out:
        q = re.findall(r"\(([\d.]+),([\d.]+)\)", l)
        for x, y in q: pts[(round(float(x)*10), round(float(y)*10))] = (float(x), float(y))
    out += [r"\filldraw[fill=ink-light,draw=ink] (%.2f,%.2f) circle (0.14);" % v for v in pts.values()]
    return out

def packing():
    out = []
    r = 0.7; h = r * math.sqrt(3)
    for j in range(4):
        for i in range(6):
            out.append(r"\filldraw[fill=paper,draw=ink-mid] (%.2f,%.2f) circle (%.2f);" % (i*2*r + (j % 2)*r, j*h, r))
    for j, i in ((0, 1), (0, 2), (1, 1), (1, 2)):
        x = i*2*r + (j % 2)*r + r; y = j*h + h/3
        out.append(r"\filldraw[fill=ai-light,draw=ai,fill opacity=0.75] (%.2f,%.2f) circle (%.2f);" % (x, y, r))
    # hollow of the second layer above a ball of the first, and above a hollow of the first
    out.append(r"\node at (%.2f,%.2f) {甲};" % (4*r + r - 0*r, h))
    out.append(r"\node at (%.2f,%.2f) {乙};" % (4*r, h/3*2 - 0.0))
    out.append(r"\filldraw[fill=paper,draw=ink-mid] (10.6,2.4) circle (0.3);")
    out.append(r"\filldraw[fill=ai-light,draw=ai] (10.6,1.4) circle (0.3);")
    out.append(r"\node[anchor=west] at (11.0,2.4) {一段め};")
    out.append(r"\node[anchor=west] at (11.0,1.4) {二段め};")
    return out

def ice():
    out = []
    a = 1.5
    verts, edges = {}, set()
    for i in range(3):
        for j in range(2):
            cx = i * a * math.sqrt(3) + (j % 2) * a * math.sqrt(3) / 2
            cy = j * 1.5 * a
            p = [(cx + a*math.cos(math.radians(30+60*k)), cy + a*math.sin(math.radians(30+60*k))) for k in range(6)]
            ks = [(round(x*5), round(y*5)) for x, y in p]
            for k in range(6):
                verts[ks[k]] = p[k]; edges.add(tuple(sorted((ks[k], ks[(k+1) % 6]))))
    give = {v: 0 for v in verts}
    for u, v in sorted(edges):
        d = (u, v) if give[u] <= give[v] else (v, u)
        if give[d[0]] >= 2: d = d[::-1]
        give[d[0]] += 1
        (x1, y1), (x2, y2) = verts[d[0]], verts[d[1]]
        hx, hy = x1 + (x2-x1)*0.36, y1 + (y2-y1)*0.36
        out.append(r"\draw[very thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (x1, y1, hx, hy))
        out.append(r"\draw[ai,dashed,thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (hx, hy, x2, y2))
        out.append(r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.15);" % (hx, hy))
    out += [r"\filldraw[fill=ai-light,draw=ink] (%.2f,%.2f) circle (0.27);" % v for v in verts.values()]
    return out

def hydrophobic():
    out = []
    def ring(cx, cy, R, n, skip=None):
        for i in range(n):
            t = 2*math.pi*i/n
            out.append(r"\filldraw[fill=ink-light,draw=ink] (%.2f,%.2f) circle (0.17);" % (cx + R*math.cos(t), cy + R*math.sin(t)))
    for cx, cy in ((1.3, 2.6), (3.9, 0.9)):
        out.append(r"\filldraw[fill=ai-mid,draw=ink] (%.2f,%.2f) circle (0.8);" % (cx, cy))
        ring(cx, cy, 1.05, 16)
    a, b = (9.2, 1.75), (10.75, 1.75)
    for c in (a, b): out.append(r"\filldraw[fill=ai-mid,draw=ink] (%.2f,%.2f) circle (0.8);" % c)
    n = 0
    for c, o in ((a, b), (b, a)):
        for i in range(16):
            t = 2*math.pi*(i+0.5)/16
            x, y = c[0] + 1.05*math.cos(t), c[1] + 1.05*math.sin(t)
            if math.hypot(x-o[0], y-o[1]) > 1.02:
                out.append(r"\filldraw[fill=ink-light,draw=ink] (%.2f,%.2f) circle (0.17);" % (x, y)); n += 1
    rnd = random.Random(5)
    free = []
    while len(free) < 32 - n:
        x, y = rnd.uniform(7.4, 12.8), rnd.uniform(-0.2, 3.8)
        if all(math.hypot(x-c[0], y-c[1]) > 1.45 for c in (a, b)) and all(math.hypot(x-u, y-v) > .45 for u, v in free): free.append((x, y))
    out += [r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.17);" % p for p in free]
    out.append(r"\draw[very thick,->] (5.6,1.75) -- (6.9,1.75);")
    return out

def micelle():
    out = []
    def lip(x, y, ang, L=0.95):
        t = math.radians(ang); dx, dy = math.cos(t), math.sin(t)
        nx, ny = -dy, dx
        pts = [(x + dx*(0.12 + L*k/6) + nx*0.05*(-1)**k, y + dy*(0.12 + L*k/6) + ny*0.05*(-1)**k) for k in range(7)]
        out.append(poly(pts, "ai,thick"))
        out.append(r"\filldraw[fill=ai-pale,draw=ink] (%.2f,%.2f) circle (0.15);" % (x, y))
    out.append(r"\fill[ink-pale] (0,0) rectangle (3.6,1.7);")
    for i in range(9): lip(0.25 + 0.39*i, 1.7, 90)
    for i in range(18):
        a = 20*i; lip(6.3 + 1.4*math.cos(math.radians(a)), 1.5 + 1.4*math.sin(math.radians(a)), a + 180, 0.9)
    for i in range(10):
        lip(9.4 + 0.38*i, 2.65, 270, 0.92); lip(9.4 + 0.38*i, 0.35, 90, 0.92)
    out.append(r"\node at (1.8,-0.6) {水面};"); out.append(r"\node at (6.3,-0.6) {ミセル};"); out.append(r"\node at (11.1,-0.6) {二重の膜};")
    return out


def coins():
    out = []
    for n, x0 in ((4, 0), (20, 4.6), (200, 9.2)):
        w = 3.8
        out.append(r"\draw (%.2f,0) -- (%.2f,0);" % (x0, x0 + w))
        m = math.comb(n, n // 2)
        step = 1 if n < 100 else 2
        for k in range(0, n + 1, step):
            h = 3.2 * math.comb(n, k) / m
            if h < 0.012: continue
            x = x0 + 0.25 + (w - 0.5) * k / n
            out.append(r"\draw[ai,line width=%.1fpt] (%.3f,0) -- (%.3f,%.3f);" % (9 if n == 4 else 3 if n == 20 else 0.7, x, x, h))
        for f, l in ((0, "0"), (0.5, "0.5"), (1, "1")):
            x = x0 + 0.25 + (w - 0.5) * f
            out.append(r"\draw (%.2f,0) -- (%.2f,-0.1);" % (x, x)); out.append(r"\node[below] at (%.2f,-0.1) {%s};" % (x, l))
    return out

def extent():
    pts = []
    rt = 2.479
    for i in range(0, 101):
        x = min(max(i / 100, 1e-6), 1 - 1e-6)
        g = -3 * x + rt * (x * math.log(x) + (1 - x) * math.log(1 - x))
        pts.append((10 * i / 100, 4.5 + 0.6 * g))
    return [poly(pts, "ai,very thick")]

def maxwell():
    out = []
    for T, st in ((300, "ai,very thick"), (600, "thick")):
        rt = 8.314e-3 * T
        pts = [(e / 2, 24 * 2 * math.sqrt(e / math.pi) * rt ** -1.5 * math.exp(-e / rt)) for e in [i * 0.2 for i in range(0, 124)]]
        if T == 600:
            tail = [q for q in pts if q[0] >= 7.5]
            out.append(r"\fill[ink-light] (7.5,0) -- " + " -- ".join("(%.2f,%.3f)" % q for q in tail) + r" -- (%.2f,0) -- cycle;" % tail[-1][0])
        out.append(poly(pts, st))
    return out

def branch():
    out, dots = [], []
    ys = [[0]]
    span = [0, 1.5, 0.5, 0.167]
    pts = [(0.5, 2.3)]
    dots += pts
    for lv in range(1, 4):
        new = []
        for x, y in pts:
            for d in (-1, 0, 1):
                q = (x + 3.4, y + d * span[lv]); new.append(q)
                out.append(r"\draw[ai] (%.2f,%.3f) -- (%.2f,%.3f);" % (x, y, q[0], q[1]))
        pts = new; dots += new
    out += [r"\fill (%.2f,%.3f) circle (%.2f);" % (x, y, 0.14 if x < 10 else 0.06) for x, y in dots]
    for i, l in enumerate(("1", "3", "9", "27")):
        out.append(r"\node at (%.2f,-0.6) {%s};" % (0.5 + 3.4 * i, l))
    return out


def monomer():
    F = "F"
    a = [("C", 1.0, 0), ("C", 2.3, 0), (F, 0.3, 1.0), (F, 0.3, -1.0), (F, 3.0, 1.0), (F, 3.0, -1.0)]
    out = mol(a, [(0, 1, 2), (0, 2, 1), (0, 3, 1), (1, 4, 1), (1, 5, 1)], [], 0, 0)
    out.append(r"\draw[very thick,->] (4.0,0) -- (5.4,0);")
    at, bo = [], []
    for i in range(6):
        x = 6.7 + 1.05 * i
        at += [("C", x, 0), (F, x, 1.05), (F, x, -1.05)]
        bo += [(3*i, 3*i+1, 1), (3*i, 3*i+2, 1)]
        if i: bo.append((3*i-3, 3*i, 1))
    out += mol(at, bo, [], 0, 0)
    out += [r"\draw[dashed,thick] (5.9,0) -- (6.4,0);", r"\draw[dashed,thick] (12.25,0) -- (12.8,0);"]
    return out

def sheath():
    out = []
    n = 16
    for i in range(n):
        x, y = 0.5 + 0.78*i, 3.6 + 0.2*(-1)**i
        if i: out.append(r"\draw[very thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (x-0.78, 3.6 - 0.2*(-1)**i, x, y))
    for i in range(n):
        x, y = 0.5 + 0.78*i, 3.6 + 0.2*(-1)**i
        s = (-1)**i
        for d in (-0.13, 0.13):
            out.append(r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.2);" % (x + d, y + 0.42*s))
        out.append(r"\filldraw[fill=ink-light,draw=ink] (%.2f,%.2f) circle (0.17);" % (x, y))
    items = []
    for i in range(n):
        x = 0.5 + 0.78*i
        for b in (90 + 55, 90 - 55):
            t = math.radians(b + 180*(i % 2) + 13.85*i)
            items.append((math.sin(t+0)*0 + math.cos(t), x, 0.9 + 0.55*math.sin(t)))
    for i in range(n): items.append((0, 0.5 + 0.78*i, None))
    for z, x, y in sorted(items, key=lambda q: q[0]):
        if y is None: out.append(r"\filldraw[fill=ink-light,draw=ink] (%.2f,0.9) circle (0.17);" % x)
        else: out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (0.4);" % ("ai-light" if z > 0 else "ai-mid", x, y))
    return out

def coating():
    rnd = random.Random(11)
    out = []
    W = 9.4
    out.append(r"\fill[ink-pale] (0,0.6) rectangle (%.1f,2.1);" % W)
    prof = [(0, 1.0)]
    x = 0
    while x < W:
        x = min(W, x + rnd.uniform(0.25, 0.5)); prof.append((x, rnd.uniform(0.7, 1.35)))
    out.append(r"\fill[ai-pale] (0,2.1) rectangle (%.1f,4.9);" % W)
    def dots(y0, y1, n, frac, r=0.12):
        pts = []
        tries = 0
        while len(pts) < n and tries < 20000:
            tries += 1
            q = (rnd.uniform(r, W - r), rnd.uniform(y0 + r, y1 - r))
            if all(math.hypot(q[0]-u, q[1]-v) > 2*r for u, v in pts): pts.append(q)
        for q in pts:
            out.append(r"\fill[%s] (%.2f,%.2f) circle (%.2f);" % ("ai-mid" if rnd.random() < frac else "ink-mid", q[0], q[1], r))
    dots(1.0, 2.1, 78, 0.55); dots(2.1, 3.4, 105, 0.85); dots(3.4, 4.9, 125, 1.0)
    out.append(r"\filldraw[fill=ink-light,draw=ink] (0,-0.4) -- " + " -- ".join("(%.2f,%.2f)" % q for q in prof) + r" -- (%.1f,-0.4) -- cycle;" % W)
    out += [r"\draw (0,2.1) -- (%.1f,2.1);" % W, r"\draw (0,3.4) -- (%.1f,3.4);" % W, r"\draw (0,4.9) -- (%.1f,4.9);" % W]
    for y, l in ((4.15, "上塗り"), (2.75, "中塗り"), (1.6, "下塗り"), (0.1, "アルミニウム")):
        out.append(r"\node[anchor=west] at (%.1f,%.2f) {%s};" % (W + 0.2, y, l))
    return out

def pfoa():
    out = []
    def chain(x0, y0, n, sp=0.9):
        for i in range(n):
            x, y = x0 + sp*i, y0 + 0.16*(-1)**i
            if i: out.append(r"\draw[very thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (x-sp, y0 - 0.16*(-1)**i, x, y))
        for i in range(n):
            x, y = x0 + sp*i, y0 + 0.16*(-1)**i
            for s in (1, -1):
                out.append(r"\draw (%.2f,%.2f) -- (%.2f,%.2f);" % (x, y, x, y0 + 0.85*s))
                out.append(r"\filldraw[fill=ai-light,draw=ink] (%.2f,%.2f) circle (0.24);" % (x, y0 + 0.85*s))
            out.append(r"\filldraw[fill=ink-light,draw=ink] (%.2f,%.2f) circle (0.16);" % (x, y))
    chain(2.2, 3.4, 7)
    out.append(r"\filldraw[fill=ai-light,draw=ink] (1.4,3.4) circle (0.24);"); out.append(r"\draw (1.64,3.4) -- (2.04,3.5);")
    out.append(r"\draw[very thick] (7.75,3.5) -- (8.6,3.4);")
    out.append(r"\filldraw[fill=ink-mid,draw=ink] (9.0,3.4) circle (0.42);")
    chain(0.9, 0.4, 13)
    out += [r"\draw[dashed,thick] (0.1,0.4) -- (0.75,0.5);", r"\draw[dashed,thick] (11.85,0.5) -- (12.6,0.4);"]
    return out

def peptide():
    a = [("N",0,0),("H",-0.75,0.7),("H",-0.75,-0.7),("C",1.1,0),("R",1.1,1.1),("H",1.1,-1.1),("C",2.2,0),("O",2.2,1.1),("O",3.2,-0.5),("H",4.0,0)]
    b = [(0,1,1),(0,2,1),(0,3,1),(3,4,1),(3,5,1),(3,6,1),(6,7,2),(6,8,1),(8,9,1)]
    out = mol(a, b, [], 0.4, 3.4)
    out += mol(a, b, [], 7.0, 3.4)
    out.append(r"\node at (5.5,3.4) {$+$};")
    out.append(r"\draw[very thick,->] (5.6,1.7) -- (5.6,0.7);")
    c = [("N",0,0),("H",-0.75,0.7),("H",-0.75,-0.7),("C",1.1,0),("R",1.1,1.1),("H",1.1,-1.1),("C",2.2,0),("O",2.2,1.1),("N",3.4,0),("H",3.4,-1.1),("C",4.5,0),("R",4.5,1.1),("H",4.5,-1.1),("C",5.6,0),("O",5.6,1.1),("O",6.6,-0.5),("H",7.4,0)]
    d = [(0,1,1),(0,2,1),(0,3,1),(3,4,1),(3,5,1),(3,6,1),(6,7,2),(8,9,1),(8,10,1),(10,11,1),(10,12,1),(10,13,1),(13,14,2),(13,15,1),(15,16,1)]
    out += mol(c, d, [], 0.9, -1.0)
    out.append(r"\draw[ai,line width=2.6pt] (3.4,-1.0) -- (4.0,-1.0);")
    out.append(r"\node at (9.2,-1.0) {$+$};")
    out += mol([("O",0,0.2),("H",-0.75,-0.4),("H",0.75,-0.4)], [(0,1,1),(0,2,1)], [], 10.8, -1.0)
    return out

def helix():
    out = []
    # projected helix, axis vertical: 3.6 residues per turn, 1.5 A rise
    R, s = 1.05, 0.52
    N = 19
    def P(i): 
        t = math.radians(100*i); return (2.2 + R*math.cos(t), 0.3 + 0.29*i, math.sin(t))
    segs = []
    for k in range((N-1)*8):
        a, b = P(k/8), P((k+1)/8); segs.append(((a[2]+b[2])/2, a, b))
    for z, a, b in sorted(segs, key=lambda q: q[0]):
        out.append(r"\draw[%s,line width=%.1fpt] (%.2f,%.2f) -- (%.2f,%.2f);" % ("ai" if z > 0 else "ai-light", 2.4 if z > 0 else 1.4, a[0], a[1], b[0], b[1]))
    for i in range(N-4):
        a, b = P(i), P(i+4)
        if a[2] > -0.35: out.append(r"\draw[dashed] (%.2f,%.2f) -- (%.2f,%.2f);" % (a[0], a[1], b[0], b[1]))
    for i in range(N):
        a = P(i)
        out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (%.2f);" % ("paper" if a[2] > 0 else "ink-pale", a[0], a[1], 0.15 if a[2] > 0 else 0.11))
    for c in range(3):
        x0 = 6.2 + 1.75*c
        pts = [(x0 + 0.24*(-1)**k, 0.3 + 0.52*k) for k in range(11)]
        out.append(poly(pts, "ai,line width=2pt"))
        if c < 2:
            for k in range(0, 11, 1):
                if k % 2 == 0: out.append(r"\draw[dashed] (%.2f,%.2f) -- (%.2f,%.2f);" % (x0 + 0.24, 0.3 + 0.52*k, x0 + 1.75 - 0.24 + (0.48 if True else 0), 0.3 + 0.52*k))
        out += [r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.13);" % q for q in pts]
    return out

HP = "HPPHPPHHPPHPPH"
def _fold(seq):
    n = len(seq); best = [0, []]; count = [0]
    D = [(1,0),(0,1),(-1,0),(0,-1)]
    pos = {(0,0): 0, (1,0): 1}; path = [(0,0),(1,0)]
    def rec(i, sc, turned):
        if i == n:
            count[0] += 1
            if sc > best[0]: best[0], best[1] = sc, [list(path)]
            elif sc == best[0]: best[1].append(list(path))
            return
        x, y = path[-1]
        for dx, dy in D:
            if not turned and dy == -1: continue
            q = (x+dx, y+dy)
            if q in pos: continue
            add = 0
            if seq[i] == "H":
                for ex, ey in D:
                    j = pos.get((q[0]+ex, q[1]+ey))
                    if j is not None and j < i-1 and seq[j] == "H": add += 1
            pos[q] = i; path.append(q)
            rec(i+1, sc+add, turned or dy != 0)
            path.pop(); del pos[q]
    rec(2, 0, False)
    return best[0], best[1], count[0]

def lattice():
    score, folds, count = _fold(HP)
    out = []
    def show(path, ox, oy, u):
        P = [(ox + u*x, oy + u*y) for x, y in path]
        idx = {q: i for i, q in enumerate(path)}
        for i, (x, y) in enumerate(path):
            for dx, dy in ((1,0),(0,1)):
                j = idx.get((x+dx, y+dy))
                if j is not None and abs(i-j) > 1 and HP[i] == HP[j] == "H":
                    out.append(r"\draw[ai,dashed,thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (P[i] + P[j]))
        out.append(poly(P, "line width=2pt"))
        for i, q in enumerate(P):
            out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (0.25);" % ("ai-mid" if HP[i] == "H" else "paper", q[0], q[1]))
    line = [(0,0),(1,0),(1,1),(2,1),(3,1),(3,0),(4,0),(5,0),(5,1),(6,1),(6,2),(7,2),(8,2),(8,3)]
    show(line, 0.3, 0.6, 0.85)
    f = folds[0]
    mx, my = min(x for x, y in f), min(y for x, y in f)
    show([(x-mx, y-my) for x, y in f], 9.3, 0.4, 0.85)
    out.append(r"\draw[very thick,->] (7.6,1.0) -- (8.7,1.0);")
    print("lattice", HP, score, len(folds), count)
    return out

def stability():
    H, Tm, Cp = 419.0, 328.15, 5.86
    def g(c):
        T = c + 273.15
        return H*(1 - T/Tm) - Cp*((Tm - T) + T*math.log(T/Tm))
    X = lambda c: 5.0 + c/15
    out = [poly([(X(c), g(c)/10) for c in range(-68, 1)], "ai,thick,dashed"), poly([(X(c), g(c)/10) for c in range(0, 69)], "ai,very thick")]
    return out

MACROS = {"MONOMER": monomer, "SHEATH": sheath, "COATING": coating, "PFOA": pfoa, "PEPTIDE": peptide, "HELIX": helix, "LATTICE": lattice, "STABILITY": stability, "COINS": coins, "EXTENT": extent, "MAXWELL": maxwell, "BRANCH": branch, "HABER": haber, "GRAPHENE": graphene, "PACKING": packing, "ICE": ice, "HYDROPHOBIC": hydrophobic, "MICELLE": micelle, "ENEG": eneg, "ARMS": arms, "ISOMERS": isomers, "LEWISSET": lewisset, "OZONE": ozone, "BENZENE": benzene, "BOXES": boxes, "CORE": core, "BROWN": brown, "CARBON": carbon, "LOBES": lobes, "IONIZATION": ionization, "BLOCKS": blocks}

if __name__ == "__main__":
    for path in sys.argv[1:]:
        t = open(path, encoding="utf-8").read()
        t = re.sub(r"^([A-Z]{3,})$", lambda m: "\n".join(MACROS[m[1]]()) if m[1] in MACROS else m[0], t, flags=re.M)
        open(path, "w", encoding="utf-8").write(t)
