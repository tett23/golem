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
        t = -math.radians(100*i); return (2.2 + R*math.cos(t), 0.3 + 0.29*i, math.sin(t))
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


def nuclides():
    out = {}
    for l in open("data/nuclides.tsv").read().split("\n")[1:]:
        if not l: continue
        z, n, mode, hl, obs, b, s, q = l.split("\t")
        f = lambda v: float(v) if v else None
        out[int(z), int(n)] = dict(mode=mode, hl=hl, obs=obs == "1", b=f(b), s=f(s), q=f(q))
    return out

def seconds(v):
    if v == "stable": return math.inf
    try: return float(v.lstrip("<>~"))
    except ValueError: return 0.0

def frame(x0, x1, y0, y1, xs, ys, X, Y, xl, yl, base=None):
    """axes with ticks; xs, ys: lists of (value, text)"""
    out = [r"\draw[->] (%.2f,%.2f) -- (%.2f,%.2f) node[above] {%s};" % (x0, y0, x0, y1, yl), r"\draw[->] (%.2f,%.2f) -- (%.2f,%.2f);" % (x0, y0, x1, y0)]
    out.append(r"\node[anchor=east] at (%.2f,%.2f) {%s};" % (x1, y0 - 0.95, xl))
    for v, l in xs: out += [r"\draw (%.2f,%.2f) -- (%.2f,%.2f);" % (X(v), y0, X(v), y0 - .1), r"\node[below] at (%.2f,%.2f) {%s};" % (X(v), y0 - .1, l)]
    for v, l in ys: out += [r"\draw (%.2f,%.2f) -- (%.2f,%.2f);" % (x0, Y(v), x0 - .1, Y(v)), r"\node[anchor=east] at (%.2f,%.2f) {%s};" % (x0 - .15, Y(v), l)]
    return out

def binding():
    best = {}
    for (z, n), r in nuclides().items():
        if r["b"] and r["b"] > 0: best[z+n] = max(best.get(z+n, 0), r["b"]/1000)
    X = lambda a: 0.047*a; Y = lambda b: 0.62*b
    out = frame(0, 12.9, 0, 6.3, [(a, a) for a in (50, 100, 150, 200, 250)], [(b, b) for b in (2, 4, 6, 8)], X, Y, "質量数", "一粒あたり（MeV）")
    out += [r"\fill[ai] (%.3f,%.3f) circle (0.045);" % (X(a), Y(b)) for a, b in sorted(best.items())]
    out += [r"\node[anchor=west] at (%.2f,%.2f) {ヘリウム 4};" % (X(4)+.2, Y(7.07)-0.25), r"\node[above] at (%.2f,%.2f) {ニッケル 62};" % (X(62), Y(8.8)+.05), r"\node[above] at (%.2f,%.2f) {ウラン 238};" % (X(238)-.1, Y(7.57)+.1), r"\node[anchor=west] at (%.2f,%.2f) {重水素};" % (X(2)+.15, Y(1.11))]
    out += [r"\draw[thick,->] (1.5,2.2) -- (2.7,4.0);", r"\node[anchor=west] at (2.2,2.7) {融合で落ちる};", r"\draw[thick,->] (10.6,3.6) -- (6.2,4.5);", r"\node at (9.2,3.2) {分裂で落ちる};"]
    return out

def runs(cells, c, colour):
    """cells: set of (z, n); one \fill with a rectangle for each horizontal run"""
    rect = []
    for z in sorted({k[0] for k in cells}):
        ns = sorted(n for zz, n in cells if zz == z)
        s = p = ns[0]
        for n in ns[1:] + [10**6]:
            if n != p + 1:
                rect.append(r"(%.3f,%.3f) rectangle (%.3f,%.3f)" % (c*s, c*z, c*(p+1), c*(z+1))); s = n
            p = n
    return [r"\fill[%s] %s;" % (colour, " ".join(rect))]

def chart():
    c = 0.071
    g = {"beta-": "ai-light", "beta+": "ink-light", "alpha": "ai", "stable": "ink", "other": "ink-mid"}
    S = {k: set() for k in g}
    for k, r in nuclides().items():
        if not r["obs"]: continue
        m = r["mode"]
        S["beta-" if m == "beta-" else "beta+" if m.startswith("beta+") else "alpha" if m == "alpha" else "stable" if m == "stable" else "other"].add(k)
    X = Y = lambda v: c*v
    out = frame(0, 13.0, 0, 8.9, [(v, v) for v in (50, 100, 150)], [(v, v) for v in (20, 40, 60, 80, 100)], X, Y, "中性子の数", "陽子の数")
    for k in ("beta+", "beta-", "alpha", "other", "stable"): out += runs(S[k], c, g[k])
    out.append(r"\draw[dashed] (0,0) -- (%.2f,%.2f);" % (c*100, c*100))
    out += [r"\node[anchor=west] at (%.2f,%.2f) {同じ数};" % (c*72, c*106)]
    return out

def isobar():
    N = nuclides(); A = 137
    pts = []
    for z in range(50, 64):
        r = N.get((z, A - z))
        if r and r["b"]: pts.append((z, -0.78235*z - A*r["b"]/1000))
    m = min(e for _, e in pts)
    X = lambda z: 0.6 + 1.05*(z - 52); Y = lambda e: 0.27*e
    pts = [(z, e - m) for z, e in pts if 52 <= z <= 62 and e - m < 19]
    names = dict(zip(range(50, 64), "Sn Sb Te I Xe Cs Ba La Ce Pr Nd Pm Sm Eu".split()))
    out = frame(0, 12.0, -0.5, 5.3, [(z, z) for z in range(52, 63)], [(e, e) for e in (0, 5, 10, 15)], X, Y, "陽子の数", "底からの高さ（MeV）")
    out.append(poly([(X(z), Y(e)) for z, e in pts], "ai,thick"))
    for z, e in pts:
        out.append(r"\fill[%s] (%.2f,%.2f) circle (0.11);" % ("ink" if e == 0 else "ai", X(z), Y(e)))
        out.append(r"\node[%s] at (%.2f,%.2f) {%s};" % ("anchor=west" if z > 56 else "anchor=east" if z < 55 else "above", X(z) + (.12 if z > 56 else -.12 if z < 55 else 0), Y(e) + (-0.1 if z > 56 or z < 55 else 0.1), names[z]))
    return out

def tunnel():
    out = [r"\draw[->] (0,-2.6) -- (0,4.4) node[above] {エネルギー};", r"\draw (0,0) -- (12.6,0);", r"\node[anchor=east] at (12.6,-0.5) {核の中心からの距離};"]
    a = 2.0
    pot = [(0.0, -2.3), (a, -2.3), (a, 3.9)] + [(a + 0.1*i, 3.9*a/(a + 0.1*i)) for i in range(1, 104)]
    out.append(poly(pot, "very thick"))
    E = 1.05; b = 3.9*a/E
    out.append(r"\draw[dashed] (0,%.2f) -- (12.4,%.2f);" % (E, E))
    w = []
    amp, k = 0.75, 7.2
    for i in range(0, 621):
        x = i*0.02
        if x <= a: y = amp*math.sin(k*x)
        elif x <= b:
            s0, d0 = math.sin(k*a), math.cos(k*a)
            t = (x - a)/(b - a)
            y = amp*s0*math.exp(-2.4*t*1.0 - 0.0)
            last = y
        else: y = last*math.cos(4.2*(x - b))
        w.append((x, E + y))
    out.append(poly(w, "ai,thick"))
    out += [r"\node[anchor=west] at (3.6,2.9) {電気の山};", r"\draw[thick,->] (9.6,1.75) -- (11.2,1.75);", r"\node[above] at (10.4,1.8) {出ていく};"]
    return out

def geiger():
    N = nuclides()
    X = lambda q: 1.9*(q - 3.8); Y = lambda t: 0.19*(t + 8)
    out = frame(0, 12.6, 0, 6.2, [(q, q) for q in (4, 5, 6, 7, 8, 9, 10)], [(t, "$10^{%d}$" % t) for t in (-5, 0, 5, 10, 15, 20)], X, Y, "エネルギー（MeV）", "半減期（秒）")
    names = {84: "Po", 86: "Rn", 88: "Ra", 90: "Th", 92: "U", 94: "Pu", 98: "Cf"}
    for z, nm in names.items():
        pts = sorted((r["q"]/1000, math.log10(seconds(r["hl"]))) for (zz, n), r in N.items() if zz == z and n % 2 == 0 and r["mode"] == "alpha" and r["q"] and 0 < seconds(r["hl"]) < math.inf and (z >= 90 or n >= 126 + (z == 84)*2 or z < 0) )
        pts = [p for p in pts if 3.8 < p[0] < 10.2]
        if len(pts) < 2: continue
        out.append(poly([(X(q), Y(t)) for q, t in pts], "ai,thick"))
        out += [r"\fill[ai] (%.2f,%.2f) circle (0.07);" % (X(q), Y(t)) for q, t in pts]
        q, t = pts[0]
        out.append(r"\node[above] at (%.2f,%.2f) {%s};" % (X(q), Y(t) + .05, nm))
    return out

def decay():
    rnd = random.Random(29)
    life = [rnd.expovariate(math.log(2)) for _ in range(100)]
    out = []
    for k in range(4):
        x0 = 3.3*k; m = 0
        for i, t in enumerate(life):
            alive = t > k; m += alive
            out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (0.115);" % ("ai-mid" if alive else "paper", x0 + 0.28*(i % 10), 0.28*(i // 10)))
        out.append(r"\node at (%.2f,-0.7) {%d 個};" % (x0 + 1.26, m))
    return out

def drop(z, n):
    a = z + n
    d = 1 if z % 2 == 0 and n % 2 == 0 else -1 if z % 2 and n % 2 else 0
    return 14.9297*a - 15.0580*a**(2/3) - 0.6615*z*z/a**(1/3) - 21.6091*(a - 2*z)**2/a + d*10.1744/a**.5

def residual():
    X = lambda n: 0.078*n; Y = lambda e: 2.7 + 0.2*e
    out = frame(0, 12.8, 0, 6.0, [(v, v) for v in (20, 40, 60, 80, 100, 120, 140)], [(e, "$%d$" % e) for e in (-10, -5, 0, 5, 10, 15)], X, Y, "中性子の数", "残り（MeV）")
    for v in (28, 50, 82, 126):
        out += [r"\draw[dashed] (%.2f,0) -- (%.2f,5.4);" % (X(v), X(v)), r"\node[above] at (%.2f,5.4) {%d};" % (X(v), v)]
    dots = []
    for (z, n), r in nuclides().items():
        if r["b"] and z % 2 == 0 and n % 2 == 0 and n >= 14 and z >= 10:
            e = r["b"]*(z+n)/1000 - drop(z, n)
            if Y(e) > 0.05: dots.append((X(n), Y(e)))
    out += [r"\fill[ai] (%.2f,%.2f) circle (0.04);" % p for p in dots]
    return out

def stwon():
    X = lambda n: 0.085*(n - 4); Y = lambda e: 0.155*e
    N = nuclides()
    out = frame(0, 12.3, 0, 6.6, [(v, v) for v in (20, 28, 50, 82, 126)], [(e, e) for e in (10, 20, 30, 40)], X, Y, "中性子の数", "二つはがすエネルギー（MeV）")
    for v in (20, 28, 82, 126): out.append(r"\draw[dashed] (%.2f,0) -- (%.2f,%.2f);" % (X(v), X(v), 5.9 if v < 30 else 3.9))
    for z, nm in ((20, "カルシウム"), (50, "すず"), (82, "鉛")):
        pts = sorted((n, r["s"]/1000) for (zz, n), r in N.items() if zz == z and r["s"] and n % 2 == 0)
        pts = [p for p in pts if Y(p[1]) < 6.2]
        out.append(poly([(X(n), Y(e)) for n, e in pts], "ai,thick"))
        out += [r"\fill[ai] (%.2f,%.2f) circle (0.06);" % (X(n), Y(e)) for n, e in pts]
        n, e = pts[len(pts)//2]
        out.append(r"\node[anchor=west] at (%.2f,%.2f) {%s};" % (X(n) + .25, Y(e) + .75, nm))
    return out

def twoplus():
    out = [r"\draw (0,0) -- (12.4,0);"]
    data = [("Ca", [(44, 1.157, 0), (46, 1.346, 0), (48, 3.832, 1), (50, 1.027, 0)]), ("Sn", [(120, 1.171, 0), (130, 1.221, 0), (132, 4.041, 1), (134, .726, 0)]), ("Pb", [(204, .899, 0), (206, .803, 0), (208, 4.086, 1), (210, .800, 0)])]
    for i, (s, l) in enumerate(data):
        for j, (a, e, m) in enumerate(l):
            x = 0.2 + 4.3*i + 0.95*j
            out += [r"\fill[%s] (%.2f,0) rectangle (%.2f,%.2f);" % ("ai-mid" if m else "ink-light", x, x + .7, e), r"\node[below] at (%.2f,-0.05) {%d};" % (x + .35, a), r"\node[above] at (%.2f,%.2f) {%.1f};" % (x + .35, e, e)]
        out.append(r"\node at (%.2f,-1.0) {%s};" % (0.2 + 4.3*i + 1.8, {"Ca": "カルシウム", "Sn": "すず", "Pb": "鉛"}[s]))
    return out

def shellmodel():
    # oscillator shells and the levels after the spin-orbit splitting (schematic heights)
    left = [(0.0, 2), (1.35, 6), (2.7, 12), (4.2, 20), (5.75, 30), (7.4, 42)]
    lv = [("1s", 0.0, 2, 0, 0), ("1p", 1.15, 4, 1, 0), ("1p", 1.5, 2, 1, 0), ("1d", 2.4, 6, 2, 0), ("2s", 2.65, 2, 2, 0), ("1d", 2.9, 4, 2, 0),
          ("1f", 3.55, 8, 3, 1), ("2p", 4.15, 4, 3, 0), ("1f", 4.4, 6, 3, 0), ("2p", 4.65, 2, 3, 0), ("1g", 4.9, 10, 4, 1),
          ("1g", 5.65, 8, 4, 0), ("2d", 5.9, 6, 4, 0), ("2d", 6.15, 4, 4, 0), ("3s", 6.35, 2, 4, 0), ("1h", 6.6, 12, 5, 1),
          ("1h", 7.35, 10, 5, 0), ("2f", 7.58, 8, 5, 0), ("2f", 7.81, 6, 5, 0), ("3p", 8.0, 4, 5, 0), ("3p", 8.18, 2, 5, 0), ("1i", 8.42, 14, 6, 1)]
    out = []
    for i, (y, n) in enumerate(left):
        out += [r"\draw[very thick] (1.2,%.2f) -- (3.6,%.2f);" % (y, y), r"\node[anchor=east] at (1.05,%.2f) {%d 席};" % (y, n)]
    out += [r"\draw[very thick,dashed] (1.2,9.1) -- (3.6,9.1);"]
    for s, y, n, src, m in lv:
        y0 = left[src][0] if src < 6 else 9.1
        out.append(r"\draw[%s] (3.6,%.2f) -- (5.6,%.2f);" % ("ai,thick" if m else "ink-light", y0, y))
        out += [r"\draw[%svery thick] (5.6,%.2f) -- (8.4,%.2f);" % ("ai," if m else "", y, y)]
        out.append(r"\node[anchor=west] at (%.2f,%.2f) {%d};" % (8.5 if True else 9.1, y, n))
    for y, n in ((0.6, 2), (1.95, 8), (3.22, 20), (3.85, 28), (5.27, 50), (6.97, 82), (8.85, 126)):
        out += [r"\filldraw[fill=ai-pale,draw=ai] (10.9,%.2f) circle (0.36);" % y, r"\node at (10.9,%.2f) {%d};" % (y, n), r"\draw[dotted,thick] (9.4,%.2f) -- (10.5,%.2f);" % (y, y)]
    out += [r"\node at (2.4,-0.7) {丸い入れ物};", r"\node at (7.0,-0.7) {回る向きも入れる};", r"\node at (10.9,-0.7) {閉じる数};"]
    return out

def doubly():
    c = 0.071
    cells = {k for k, r in nuclides().items() if r["obs"]}
    X = Y = lambda v: c*v
    out = runs(cells, c, "ink-pale")
    out += frame(0, 13.0, 0, 8.9, [(v, v) for v in (20, 50, 82, 126)], [(v, v) for v in (20, 28, 50, 82)], X, Y, "中性子の数", "陽子の数")
    for v in (8, 20, 28, 50, 82, 126): out.append(r"\draw[ink-mid] (%.2f,0) -- (%.2f,8.2);" % (c*(v+.5), c*(v+.5)))
    for v in (8, 20, 28, 50, 82): out.append(r"\draw[ink-mid] (0,%.2f) -- (12.6,%.2f);" % (c*(v+.5), c*(v+.5)))
    for z, n, l, st in ((2,2,"",1),(8,8,"O 16",1),(8,20,"O 28",0),(20,20,"Ca 40",1),(20,28,"Ca 48",1),(28,28,"Ni 56",0),(28,50,"Ni 78",0),(50,50,"Sn 100",0),(50,82,"Sn 132",0),(82,126,"Pb 208",1)):
        out.append(r"\filldraw[fill=%s,draw=ink] (%.2f,%.2f) circle (0.13);" % ("ink" if st else "ai-mid", c*(n+.5), c*(z+.5)))
        if l: out.append(r"\node[anchor=%s] at (%.2f,%.2f) {%s};" % (("east", c*n - .1, c*z + .4, l) if (z, n) in ((20,20),(28,28),(8,8),(50,50)) else ("west", c*n + .2, c*z - .3, l)))
    return out


def longest():
    best = {}
    for (z, n), r in nuclides().items():
        if r["obs"]: best[z] = max(best.get(z, (-1, 0)), (seconds(r["hl"]), n))
    return best

YEAR = 3.1557e7

def lifetable():
    best = longest(); out = []
    w, h = 0.70, 0.74
    for r in elements():
        z = int(r[0]); per, col = ptable_pos(z); t = best[z][0]
        c = "paper" if t == math.inf else "ai-pale" if t >= 1e8*YEAR else "ai-mid" if t >= 86400 else "ink-light"
        x, y = w*(col - 1), -h*per
        out.append(r"\filldraw[fill=%s,draw=ink-mid] (%.2f,%.2f) rectangle (%.2f,%.2f);" % (c, x, y, x + w, y + h))
        out.append(r"\node at (%.2f,%.2f) {%s};" % (x + w/2, y + h/2, r[1]))
    return out

def capture():
    c = 2.1; out = []
    cells = {(92, 146): ("U 238", "ai-pale"), (92, 147): ("U 239", "paper"), (93, 146): ("Np 239", "paper"), (94, 145): ("Pu 239", "ai-pale"), (93, 145): ("Np 238", "paper"), (94, 144): ("Pu 238", "paper"), (92, 145): ("U 237", "paper"), (92, 144): ("U 236", "paper"), (93, 144): ("Np 237", "paper"), (93, 147): ("Np 240", "paper"), (94, 146): ("Pu 240", "paper"), (94, 147): ("Pu 241", "paper")}
    f = lambda z, n: (c*(n - 144), 1.25*(z - 92))
    for (z, n), (l, col) in cells.items():
        x, y = f(z, n)
        out += [r"\filldraw[fill=%s,draw=ink-mid] (%.2f,%.2f) rectangle (%.2f,%.2f);" % (col, x, y, x + c, y + 1.25), r"\node at (%.2f,%.2f) {%s};" % (x + c/2, y + .9, l)]
    def arrow(a, b):
        (x0, y0), (x1, y1) = f(*a), f(*b)
        return r"\draw[ai,very thick,->] (%.2f,%.2f) -- (%.2f,%.2f);" % (x0 + c/2 + (.35 if y0 == y1 else -.3), y0 + (.35 if y0 == y1 else .55), x1 + c/2 - (.35 if y0 == y1 else -.35), y1 + .35)
    out += [arrow((92, 146), (92, 147)), arrow((92, 147), (93, 146)), arrow((93, 146), (94, 145))]
    out += [r"\node at (%.2f,-0.45) {中性子を一つ食べる};" % (c*3), r"\node[anchor=west] at (%.2f,1.9) {β崩壊};" % (c*4 + .15), r"\node[anchor=west] at (%.2f,3.1) {β崩壊};" % (c*4 + .15)]
    return out

def fission():
    out = []
    def shape(cx, half, neck, a, col="ai-light"):
        # two lobes joined by a neck: r(x) for |x| <= half
        up = []
        for i in range(-30, 31):
            u = i/30.0
            r = a*math.sqrt(max(0, 1 - u**2)) * (1 - neck*(1 - u*u)**2)
            up.append((cx + half*u, 5.4 + r))
        lo = [(x, 10.8 - y) for x, y in reversed(up)]
        return r"\filldraw[fill=%s,draw=ai] " % col + " -- ".join("(%.2f,%.2f)" % p for p in up + lo) + " -- cycle;"
    out += [shape(1.2, .8, 0, .8), shape(3.7, 1.05, .05, .74), shape(6.7, 1.35, .62, .85)]
    out += [r"\filldraw[fill=ai-light,draw=ai] (%.2f,5.4) circle (0.62);" % x for x in (9.6, 11.4)]
    base = lambda x: 1.7 + 0.95*math.exp(-((x - 5.0)/2.0)**2) - 0.035*max(0, x - 5.0)**2.0*1.0 - (0.0 if x > 1.2 else 0) + 0.10*(1.2 - x)**2*(x < 1.2)
    shell = lambda x: base(x) - 1.25*math.exp(-((x - 1.2)/0.9)**2) + 0.25*math.exp(-((x - 3.4)/0.7)**2)
    xs = [0.3 + 0.1*i for i in range(0, 119)]
    P = lambda f: [(x, f(x)) for x in xs if f(x) > 0.05]
    out += [r"\draw[->] (0,0) -- (0,4.0) node[above] {エネルギー};", r"\draw[->] (0,0) -- (12.4,0);", r"\node[anchor=east] at (12.4,-0.45) {伸び};"]
    out += [poly(P(base), "dashed,thick"), poly(P(shell), "ai,very thick")]
    out += [r"\node[anchor=west] at (6.6,2.7) {しずくだけの山（破線）};", r"\node[anchor=west] at (1.9,0.65) {殻の隙間でくぼむ};"]
    return out

def barrier():
    best = longest()
    X = lambda z: 0.45*(z - 86); Y = lambda e: 0.72*e
    pts = []
    for z in range(88, 117, 2):
        a = z + best[z][1]
        es = 15.0580*a**(2/3); x = 0.6615*z*z/a**(1/3)/(2*es)
        pts.append((z, 98/135*max(0, 1 - x)**3*es))
    out = frame(0, 12.6, 0, 6.2, [(z, z) for z in (90, 95, 100, 105, 110)], [(e, e) for e in (2, 4, 6, 8)], X, Y, "陽子の数", "山の高さ（MeV）")
    pts = [p for p in pts if Y(p[1]) < 6 and p[0] <= 114]
    print([(z, round(e, 2)) for z, e in pts], file=sys.stderr)
    out.append(poly([(X(z), Y(e)) for z, e in pts], "ai,very thick"))
    out += [r"\fill[ai] (%.2f,%.2f) circle (0.09);" % (X(z), Y(e)) for z, e in pts]
    names = {90: "Th", 92: "U", 100: "Fm", 104: "Rf", 112: "Cn"}
    out += [r"\node[anchor=west] at (%.2f,%.2f) {%s};" % (X(z) + .1, Y(e) + .28, names[z]) for z, e in pts if z in names]
    return out

def fusion():
    out = cluster(6, 9, 0.6, 1.6, 5, .5) + [r"\draw[ai,very thick,->] (1.6,1.6) -- (2.6,1.6);"] + cluster(22, 34, 4.1, 1.6, 6, .5)
    out += [r"\draw[thick,->] (5.5,1.6) -- (6.2,1.6);"] + cluster(28, 43, 7.7, 1.6, 7, .5)
    out += [r"\draw[thick,->] (7.9,3.2) -- (8.6,4.3);"] + cluster(13, 21, 9.6, 5.0, 8, .5) + cluster(15, 22, 11.6, 5.0, 9, .5)
    out += [r"\draw[ai,very thick,->] (9.2,1.6) -- (9.9,1.6);"] + cluster(28, 41, 11.4, 1.6, 7, .5)
    for x, y in ((9.7, 0.3), (10.0, 3.0), (9.4, 2.7)): out.append(r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.165);" % (x, y))
    out += [r"\node at (0.6,-0.5) {カルシウム 48};", r"\node at (4.1,-0.5) {標的};", r"\node at (7.7,-0.5) {熱い核};", r"\node at (11.4,-0.5) {残った核};", r"\node[anchor=east] at (8.0,4.6) {ほとんどは割れる};"]
    return out

def logbars(rows, X, ticks, unit, x1, gap=.8):
    out = []
    H = gap*len(rows)
    out += [r"\draw[->] (0,0) -- (%.2f,0);" % x1, r"\draw (0,0) -- (0,%.2f);" % (H + .1), r"\node[anchor=east] at (%.2f,-1.0) {%s};" % (x1, unit)]
    for v, l in ticks: out += [r"\draw (%.2f,0) -- (%.2f,-0.1);" % (X(v), X(v)), r"\node[below] at (%.2f,-0.1) {%s};" % (X(v), l)]
    for i, (name, v, lab, kind) in enumerate(rows):
        y = H - gap*(i + .5)
        out.append(r"\node[anchor=east] at (-0.15,%.2f) {%s};" % (y, name))
        if kind == "limit": out += [r"\draw[thick,->] (%.2f,%.2f) -- (%.2f,%.2f);" % (X(v), y, X(v) - .8, y), r"\draw[thick] (%.2f,%.2f) -- (%.2f,%.2f);" % (X(v), y - .2, X(v), y + .2)]
        else: out.append(r"\fill[%s] (0,%.2f) rectangle (%.2f,%.2f);" % (kind, y - .24, X(v), y + .24))
        out.append(r"\node[anchor=west] at (%.2f,%.2f) {%s};" % (X(v) + .12, y, lab))
    return out

def cross():
    X = lambda v: 2.4*(math.log10(v) + 2)
    return logbars([("115 番（Ca 48）", 17.1, "17", "ai-mid"), ("114 番（Ca 48）", 10.4, "10", "ai-mid"), ("118 番（Ca 48）", .5, "0.5", "ai-mid"), ("116 番（Ti 50）", .44, "0.44", "ai-light"), ("120 番（Ti 50）", .2, "0.2 より小さい", "limit")], X, [(.01, "0.01"), (.1, "0.1"), (1, "1"), (10, "10"), (100, "100")], "ピコバーン", 10.2)

def limits():
    X = lambda v: 2.7*math.log10(v)
    rows = [("Pu 244 と Fe 58（120 番）", 400, "400", "limit"), ("Cf 249 と Ti 50（120 番）", 200, "200", "limit"), ("U 238 と Ni 64（120 番）", 90, "90", "limit"), ("Bk 249 と Ti 50（119 番）", 65, "65", "limit")]
    return [r"\fill[ink-pale] (0,0) rectangle (%.2f,3.2);" % X(50)] + logbars(rows, X, [(1, "1"), (10, "10"), (100, "100"), (1000, "1000")], "フェムトバーン", 8.9)

def chain():
    out = []
    rows = [("Og 294", "0.7 ミリ秒", "11.9 MeV"), ("Lv 290", "9 ミリ秒", "11.0 MeV"), ("Fl 286", "0.13 秒", "10.4 MeV"), ("Cn 282", "1.1 ミリ秒", "")]
    for i, (n, t, q) in enumerate(rows):
        x, y = 9.6 - 3.1*i, 5.2 - 1.55*i
        out += [r"\filldraw[fill=%s,draw=ai] (%.2f,%.2f) rectangle (%.2f,%.2f);" % ("ai-pale" if i < 3 else "ink-light", x, y, x + 2.3, y + 1.25), r"\node at (%.2f,%.2f) {%s};" % (x + 1.15, y + .85, n), r"\node at (%.2f,%.2f) {%s};" % (x + 1.15, y + .38, t)]
        if q: out += [r"\draw[ai,very thick,->] (%.2f,%.2f) -- (%.2f,%.2f);" % (x - .05, y + .3, x - .75, y - .25), r"\node[anchor=west] at (%.2f,%.2f) {α、%s};" % (x - .1, y - .4, q)]
    x, y = 0.3, 0.55
    out += [r"\draw[thick,->] (1.2,0.45) -- (0.7,-0.35);", r"\draw[thick,->] (1.6,0.45) -- (2.1,-0.35);", r"\filldraw[fill=ink-light,draw=ink] (0.5,-0.75) circle (0.32);", r"\filldraw[fill=ink-light,draw=ink] (2.3,-0.75) circle (0.36);", r"\node[anchor=west] at (3.0,-0.75) {二つに割れる};"]
    return out

def column():
    rnd = random.Random(5); out = [r"\filldraw[fill=ai-pale,draw=ai] (0,0) rectangle (12,1.8);"]
    for mean, sd, n in ((2.4, .6, 46), (6.4, .7, 26), (10.2, .7, 12)):
        for _ in range(n):
            x = min(11.7, max(.3, rnd.gauss(mean, sd))); top = rnd.random() < .5
            y = (1.68 - .16*rnd.randrange(3)) if top else (.12 + .16*rnd.randrange(3))
            out.append(r"\fill[ai] (%.2f,%.2f) circle (0.075);" % (x, y))
    out += [r"\draw[very thick,->] (-1.2,0.9) -- (-0.1,0.9);", r"\draw[thick,->] (4.0,0.9) -- (5.2,0.9);", r"\draw[thick,->] (7.9,0.9) -- (9.1,0.9);", r"\node at (-0.7,1.35) {気体};", r"\node at (1.0,-0.45) {熱い};", r"\node at (11.0,-0.45) {冷たい};", r"\node at (2.4,2.25) {よく付く原子};", r"\node at (10.2,2.25) {付きにくい原子};"]
    return out

def sea():
    out = []
    def blob(cx, cy, a, b, rot, k, opts, seed):
        rnd = random.Random(seed); ph = [rnd.uniform(0, 6.28) for _ in range(4)]
        pts = []
        for i in range(73):
            t = 2*math.pi*i/72
            r = 1 + sum(.05/(j + 1)*math.sin((j + 2)*t + ph[j]) for j in range(4))
            x, y = k*a*r*math.cos(t), k*b*r*math.sin(t)
            pts.append((cx + x*math.cos(rot) - y*math.sin(rot), cy + x*math.sin(rot) + y*math.cos(rot)))
        return poly(pts, opts, True).replace(r"\draw", r"\filldraw", 1)
    rot = math.radians(33)
    out.append(r"\fill[ai-pale] (0,0) rectangle (12.6,7.4);")
    for k, col in ((1.0, "ai-light"), (.76, "paper"), (.5, "ink-pale"), (.24, "ink-light")):
        out.append(blob(3.5, 2.6, 3.5, .95, rot, k, "fill=%s,draw=ai" % col, 3))
    for k, col in ((1.0, "ai-light"), (.6, "paper")): out.append(blob(7.7, 4.75, 1.15, .55, rot, k, "fill=%s,draw=ai" % col, 8))
    for k, col in ((1.0, "ai-light"), (.62, "paper")): out.append(blob(11.0, 5.95, .95, .7, 0.2, k, "fill=%s,draw=ai,dashed" % col, 5))
    out += [r"\node at (3.2,2.5) {安定な核};", r"\filldraw[fill=ink,draw=ink] (6.0,4.2) circle (0.08);", r"\node[anchor=east] at (5.9,4.55) {鉛 208};", r"\node at (8.4,3.75) {トリウム、ウラン};", r"\node at (10.9,4.75) {予想される島};", r"\node at (9.4,1.2) {中性子がこぼれる海};", r"\node at (2.4,6.2) {陽子がこぼれる海};", r"\draw[->] (0,-0.25) -- (12.6,-0.25);", r"\node[anchor=east] at (12.6,-0.65) {中性子の数};", r"\draw[->] (-0.25,0) -- (-0.25,7.4) node[above] {陽子の数};"]
    return out

def cnlife():
    N = nuclides()
    X = lambda n: 1.15*(n - 164); Y = lambda t: 1.0*(t + 4)
    out = frame(0, 11.6, 0, 6.2, [(n, n) for n in range(165, 174)], [(t, l) for t, l in ((-3, "1 ミリ秒"), (-2, "10 ミリ秒"), (-1, "0.1 秒"), (0, "1 秒"), (1, "10 秒"))], X, Y, "中性子の数", "半減期")
    raw = {l.split("\t")[1]: l.split("\t")[3] for l in open("data/nuclides.tsv") if l.startswith("112\t")}
    pts = []
    for n in range(165, 174):
        r = N.get((112, n))
        if r and r["obs"] and re.fullmatch(r"[0-9.e+-]+", r["hl"]): pts.append((n, math.log10(float(r["hl"]))))
    print("Cn", pts, file=sys.stderr)
    out.append(poly([(X(n), Y(t)) for n, t in pts if n % 2], "ai,thick"))
    out += [r"\filldraw[fill=%s,draw=ai] (%.2f,%.2f) circle (0.13);" % ("ai" if n % 2 else "paper", X(n), Y(t)) for n, t in pts]
    return out

def superheavy():
    a, b = 0.30, 0.235
    X = lambda n: a*(n - 146); Y = lambda z: b*(z - 99)
    out = frame(0, 12.6, 0, 7.2, [(n + .5, n) for n in (150, 160, 170, 177, 184)], [(z + .5, z) for z in (100, 104, 108, 112, 118, 120, 126)], X, Y, "中性子の数", "陽子の数")
    for (z, n), r in sorted(nuclides().items()):
        if not (z >= 100 and n >= 146 and r["obs"]) or z + n > 294: continue
        t = seconds(r["hl"])
        c = "paper" if t < 1e-3 else "ai-pale" if t < 1 else "ai-light" if t < 60 else "ai-mid" if t < 3600 else "ai"
        out.append(r"\filldraw[fill=%s,draw=ink-mid] (%.2f,%.3f) rectangle (%.2f,%.3f);" % (c, X(n), Y(z), X(n + 1), Y(z + 1)))
    out.append(r"\draw[dashed,thick] (%.2f,0) -- (%.2f,7.0);" % (X(184.5), X(184.5)))
    for z, n in ((114, 184), (120, 172), (126, 184)): out.append(r"\draw[very thick,ink] (%.2f,%.2f) circle (0.24);" % (X(n + .5), Y(z + .5)))
    return out

def predict():
    X = lambda s: 1.05*(math.log10(s) + 1)/3*1.9
    X = lambda s: 0.62*(math.log10(s) + 1)
    out = [r"\draw[->] (0,0) -- (12.2,0);", r"\node[anchor=east] at (12.2,-1.0) {時間};"]
    for s, l in ((1, "1 秒"), (3600, "1 時間"), (YEAR, "1 年"), (1000*YEAR, "千年"), (1e6*YEAR, "百万年"), (1e9*YEAR, "十億年")): out += [r"\draw (%.2f,0) -- (%.2f,-0.1);" % (X(s), X(s)), r"\node[below] at (%.2f,-0.1) {%s};" % (X(s), l)]
    rows = [("1972 年の計算（Ds 294）", 10**9.4*YEAR, 0), ("2012 年の計算（Cn 291、293）", 100*YEAR, 0), ("測定（Db 268）", 16*3600, 1), ("測定（Cn 285）", 30, 1)]
    for i, (l, s, m) in enumerate(rows):
        y = 3.5 - .85*i
        out += [r"\fill[%s] (0,%.2f) rectangle (%.2f,%.2f);" % ("ai-mid" if m else "ai-pale", y - .2, X(s), y + .2), r"\node[anchor=%s] at (%.2f,%.2f) {%s};" % (("east", X(s) - .1, y, l) if X(s) > 6 else ("west", X(s) + .1, y, l))]
    return out

def reach():
    a, b = 0.55, 0.40
    X = lambda n: a*(n - 166); Y = lambda z: b*(z - 105)
    out = frame(0, 12.4, 0, 6.6, [(n, n) for n in (168, 172, 176, 180, 184)], [(z, z) for z in (106, 108, 110, 112, 114, 116, 118, 120)], X, Y, "中性子の数", "陽子の数")
    out.append(r"\draw[dashed,thick] (%.2f,0) -- (%.2f,6.2);" % (X(184), X(184)))
    line = []
    for A in range(250, 330, 2):
        z = 4*21.6091/(8*21.6091/A + 2*.6615/A**(1/3))
        if 105 <= z and X(A - z) > 0.05 and X(A - z) < 12.2: line.append((X(A - z), Y(z)))
    out.append(poly(line, "ink-mid,very thick"))
    ca = [(92, 146), (93, 144), (94, 150), (95, 148), (96, 152), (97, 152), (98, 151)]
    for z, n in ca: out.append(r"\filldraw[fill=ai-mid,draw=ai] (%.2f,%.2f) circle (0.16);" % (X(n + 28 - 3), Y(z + 20)))
    for z, n in ((22 + 97, 28 + 152), (22 + 98, 28 + 151), (23 + 96, 28 + 152 + .0), (24 + 95, 30 + 148)): out.append(r"\filldraw[fill=paper,draw=ink] (%.2f,%.2f) circle (0.16);" % (X(n - 3), Y(z)))
    out += [r"\draw[very thick,ink] (%.2f,%.2f) circle (0.3);" % (X(184), Y(114)), r"\node[anchor=west] at (%.2f,%.2f) {島の候補};" % (X(184) + .4, Y(114) + .5), r"\node[anchor=west] at (%.2f,%.2f) {谷底};" % (line[0][0] + .3, line[0][1] + .1)]
    print("line", line[:2], line[-1], file=sys.stderr)
    return out

def isomer():
    out = [r"\draw[->] (0,0) -- (0,5.6) node[above] {エネルギー};", r"\draw[->] (0,0) -- (11.4,0);", r"\node[anchor=east] at (11.4,-0.45) {伸び};"]
    g = [(0.6 + .1*i, 1.0 + 1.5*math.exp(-((.1*i - 3.2)/.9)**2) + .5*(max(0, 1 - .1*i))**2 - .05*max(0, .1*i - 4.2)**2) for i in range(0, 86)]
    e = [(0.6 + .1*i, 2.5 + 2.0*math.exp(-((.1*i - 3.9)/1.7)**2) + .5*(max(0, 1 - .1*i))**2 - .05*max(0, .1*i - 4.6)**2) for i in range(0, 86)]
    out += [poly([p for p in g if p[1] > .05], "very thick"), poly([p for p in e if p[1] > .05], "ai,very thick")]
    out += [r"\filldraw[fill=paper,draw=ink] (1.6,1.18) circle (0.17);", r"\filldraw[fill=ai-mid,draw=ai] (1.6,2.88) circle (0.17);", r"\node[anchor=west] at (0.2,0.5) {60 ナノ秒};", r"\node[anchor=east] at (3.4,3.9) {13 マイクロ秒};", r"\node[anchor=west] at (7.0,4.1) {励起した状態};", r"\node[anchor=west] at (4.9,0.55) {基底状態};"]
    return out

def times():
    # vertical logarithmic axis, 10^-13 s to 10^42 s
    Y = lambda s: 0.30*(math.log10(s) + 13)
    d, y = 86400, YEAR
    items = [(1e-12, "水の中の一本の水素結合", 0), (2.1e-11, "アンモニアの傘が裏返る", 0), (1.6e-9, "2p にいる電子", 0), (6e-8, "ラザホージウム 252 の基底状態", 1), (1.3e-5, "励起したラザホージウム 252", 1), (7e-4, "オガネソン 294", 1), (.12, "2s にいる電子", 0), (30, "コペルニシウム 285", 1), (610, "自由な中性子", 1), (57600, "ドブニウム 268", 1), (53*d, "ベリリウム 7", 1), (30*y, "セシウム 137", 1), (440*y, "水の中のショ糖", 0), (5700*y, "炭素 14", 1), (4.2e6*y, "テクネチウム 98", 1), (4.5e9*y, "ウラン 238", 1), (1e9*y, "地表のダイヤモンド", 2), (2e19*y, "ビスマス 209", 1), (2.25e24*y, "テルル 128", 1), (2.4e34*y, "陽子", 3)]
    items.sort()
    out = [r"\draw[->] (0,-0.2) -- (0,16.9);"]
    for s, l in ((1e-12, "一兆分の一秒"), (1e-9, "十億分の一秒"), (1e-6, "百万分の一秒"), (1e-3, "千分の一秒"), (1, "1 秒"), (3600, "1 時間"), (y, "1 年"), (1e3*y, "千年"), (1e6*y, "百万年"), (1.38e10*y, "宇宙の年齢"), (1e18*y, "$10^{18}$ 年"), (1e24*y, "$10^{24}$ 年"), (1e30*y, "$10^{30}$ 年")): out += [r"\draw (-0.12,%.2f) -- (0,%.2f);" % (Y(s), Y(s)), r"\node[anchor=east] at (-0.2,%.2f) {%s};" % (Y(s), l)]
    last = -9
    for s, l, k in items:
        yy = Y(s); ly = max(yy, last + .52); last = ly
        out += [r"\draw[ink-mid] (0.14,%.2f) -- (1.5,%.2f);" % (yy, ly), r"\filldraw[fill=%s,draw=ai] (0,%.2f) circle (0.13);" % ("ai-mid" if k % 2 else "paper", yy), r"\node[anchor=west] at (1.6,%.2f) {%s};" % (ly, l)]
        if k >= 2: out.append(r"\draw[ai,thick,->] (0.0,%.2f) -- (0.0,%.2f);" % (yy + .13, yy + .6))
    return out

def four():
    f = lambda x: 1.0 + 1.9*math.exp(-((x - 5.2)/1.3)**2) + .9/(1 + math.exp((x - 5.6)*1.6)) + .28*max(0, 1.4 - x)**2 + .28*max(0, x - 10.2)**2 - .55*math.exp(-((x - 2.0)/1.1)**2) - .4*math.exp(-((x - 9.4)/1.2)**2)
    pts = [(.2 + .1*i, f(.2 + .1*i)) for i in range(0, 119)]
    a, b = min(pts[:35], key=lambda p: p[1]), min(pts[70:], key=lambda p: p[1])
    top = max(pts[30:75], key=lambda p: p[1])
    out = [poly(pts, "ai,very thick"), r"\filldraw[fill=ai-mid,draw=ai] (%.2f,%.2f) circle (0.24);" % (a[0], a[1] + .26)]
    out += [r"\draw[dashed] (%.2f,%.2f) -- (%.2f,%.2f);" % (a[0], a[1], b[0] + 1.6, a[1]), r"\draw[thick,<->] (%.2f,%.2f) -- (%.2f,%.2f);" % (b[0], b[1] + .08, b[0], a[1]), r"\node[anchor=west] at (%.2f,%.2f) {一　低さ};" % (b[0] + .15, (a[1] + b[1])/2 + .12)]
    out += [r"\draw[thick,->] (%.2f,%.2f) .. controls (%.2f,%.2f) and (%.2f,%.2f) .. (%.2f,%.2f);" % (a[0] + .5, a[1] + .7, a[0] + 1.6, top[1] + 1.2, b[0] - 2.0, top[1] + 1.2, b[0] - .4, a[1] + .6), r"\node at (%.2f,%.2f) {二　道};" % (7.4, top[1] + .75), r"\node at (%.2f,%.2f) {三　ふさぐもの};" % (top[0], a[1] - .5), r"\node at (%.2f,%.2f) {四　もつ時間};" % (a[0], a[1] + 1.15)]
    return out

MACROS = {"LIFETABLE": lifetable, "CAPTURE": capture, "FISSION": fission, "BARRIER": barrier, "FUSION": fusion, "CROSS": cross, "CHAIN": chain, "COLUMN": column, "SEA": sea, "CNLIFE": cnlife, "SUPERHEAVY": superheavy, "PREDICT": predict, "REACH": reach, "LIMITS": limits, "ISOMER": isomer, "TIMES": times, "FOUR": four, "BINDING": binding, "CHART": chart, "ISOBAR": isobar, "TUNNEL": tunnel, "GEIGER": geiger, "DECAY": decay, "RESIDUAL": residual, "STWON": stwon, "TWOPLUS": twoplus, "SHELLMODEL": shellmodel, "DOUBLY": doubly, "MONOMER": monomer, "SHEATH": sheath, "COATING": coating, "PFOA": pfoa, "PEPTIDE": peptide, "HELIX": helix, "LATTICE": lattice, "STABILITY": stability, "COINS": coins, "EXTENT": extent, "MAXWELL": maxwell, "BRANCH": branch, "HABER": haber, "GRAPHENE": graphene, "PACKING": packing, "ICE": ice, "HYDROPHOBIC": hydrophobic, "MICELLE": micelle, "ENEG": eneg, "ARMS": arms, "ISOMERS": isomers, "LEWISSET": lewisset, "OZONE": ozone, "BENZENE": benzene, "BOXES": boxes, "CORE": core, "BROWN": brown, "CARBON": carbon, "LOBES": lobes, "IONIZATION": ionization, "BLOCKS": blocks}

if __name__ == "__main__":
    for path in sys.argv[1:]:
        t = open(path, encoding="utf-8").read()
        t = re.sub(r"^([A-Z]{3,})$", lambda m: "\n".join(MACROS[m[1]]()) if m[1] in MACROS else m[0], t, flags=re.M)
        open(path, "w", encoding="utf-8").write(t)
