#!/usr/bin/env python3
"""tagcmp.py BEFORE.pdf AFTER.pdf [--dump DIR] : compares all that a screen reader or a text extractor can use.

Reads both files with its own parser (no library), and compares
  objects    every object that is not a page or form content, byte by byte (structure tree, Alt, ActualText, E, Lang,
             ParentTree, IDTree, RoleMap, ToUnicode, fonts, annotations, outlines, metadata), and the trailer without /ID
  marks      the sequence of BMC, BDC (tag and properties), EMC, MP and DP of every page
  glyphs     the sequence of glyphs: font object, code, matrix (exact fractions), size, colour and state, marked content they are in
  between    the place of every mark among the glyphs and the other operators
  paint      the other painting operators with their state
  text       the text of every page by ToUnicode, with ActualText in place of what it covers
  mcid       the text of every MCID, of every artifact, and of what is outside of all marks
  tree       the structure tree walked from the root: type, attributes, nesting, order, MCIDs and their text
and checks that BT/ET and BDC/EMC are balanced and do not cross. Every difference is printed; the exit status is 1 if there is one."""
import sys, re, zlib, os
from fractions import Fraction as F

class Name(str): pass
class Ref(tuple): pass
class Op(str): pass
WS = b'\0\t\n\f\r '; DELIM = b'()<>[]{}/%'
def tokens(d, p=0):
    """yields (value, end) of the objects and operators from p"""
    n = len(d); stack = []
    while True:
        while p < n and d[p] in WS: p += 1
        if p >= n: return
        c = d[p:p+1]
        if c == b'%':
            while p < n and d[p] not in b'\r\n': p += 1
            continue
        if d[p:p+2] == b'<<': stack.append(('d', [])); p += 2; continue
        if c == b'[': stack.append(('a', [])); p += 1; continue
        if d[p:p+2] == b'>>' or c == b']':
            k, v = stack.pop(); v = refs(v)
            assert (k == 'd') == (c == b'>'), 'unbalanced brackets'
            p += 2 if k == 'd' else 1
            if k == 'd': v = {v[i]: v[i+1] for i in range(0, len(v), 2)}
        elif c == b'/':
            q = p + 1
            while q < n and d[q] not in WS and d[q] not in DELIM: q += 1
            v = Name(re.sub(rb'#(..)', lambda m: bytes([int(m[1], 16)]), d[p+1:q]).decode('latin1')); p = q
        elif c == b'<':
            q = d.index(b'>', p); h = re.sub(rb'\s', b'', d[p+1:q]); v = bytes.fromhex((h + b'0' * (len(h) % 2)).decode()); p = q + 1
        elif c == b'(':
            o = bytearray(); lv = 1; p += 1
            while True:
                x = d[p]
                if x == 0x5c:
                    y = d[p+1:p+2]; m = re.compile(rb'[0-7]{1,3}').match(d, p + 1)
                    if m: o.append(int(m[0], 8) & 255); p = m.end(); continue
                    if y in b'\r\n': p += 3 if d[p+1:p+3] == b'\r\n' else 2; continue
                    o += {b'n': b'\n', b'r': b'\r', b't': b'\t', b'b': b'\b', b'f': b'\f'}.get(y, y); p += 2; continue
                if x == 0x28: lv += 1
                if x == 0x29:
                    lv -= 1
                    if not lv: p += 1; break
                o.append(x); p += 1
            v = bytes(o)
        else:
            q = p
            while q < n and d[q] not in WS and d[q] not in DELIM: q += 1
            if q == p: raise ValueError(f'bad byte {d[p:p+20]!r}')
            t = d[p:q]; p = q
            if re.fullmatch(rb'[+-]?(\d+\.?\d*|\.\d+)', t): v = F(t.decode())
            else: v = {b'true': True, b'false': False, b'null': None}.get(t, Op(t.decode('latin1')))
        if stack: stack[-1][1].append(v)
        else: yield v, p
def refs(v):
    o = []
    for x in v:
        if isinstance(x, Op) and x == 'R': g = o.pop(); o.append(Ref((int(o.pop()), int(g))))
        else: o.append(x)
    return o

class Pdf:
    def __init__(s, path):
        d = open(path, 'rb').read(); s.raw = {}; s.obj = {}; s.dic = {}; s.stm = {}
        x = int(re.findall(rb'startxref\s+(\d+)', d)[-1]); m = re.compile(rb'xref\s+0 (\d+)\s+').match(d, x)
        assert m, 'only a plain cross-reference table is read'
        t = d.index(b'trailer', x); s.trailer = next(tokens(d, t + 7))[0]; assert 'Prev' not in s.trailer
        for i in range(1, int(m[1])):
            e = d[m.end()+20*i:m.end()+20*i+20]
            if e[17:18] != b'n': continue
            p = int(e[:10]); h = re.compile(rb'(\d+) \d+ obj').match(d, p); assert int(h[1]) == i
            l = []
            v, q = next(tokens(d, h.end())); s.obj[i] = v
            r = re.compile(rb'\s*stream\r?\n').match(d, q)
            if r:
                n = v['Length']; assert not isinstance(n, Ref); n = int(n)
                s.stm[i] = d[r.end():r.end()+n]; assert re.compile(rb'\s*endstream').match(d, r.end() + n)
            s.raw[i] = d[h.end():q]
        s.cm = {}
        s.pages = []; s.walk(s.trailer['Root'], None)
    def g(s, v):
        while isinstance(v, Ref): v = s.obj.get(v[0])
        return v
    def data(s, r):
        n = r[0]; v = s.stm[n]; f = s.g(s.obj[n].get('Filter')); f = f if isinstance(f, list) else [f] if f else []
        for k in f:
            if k != 'FlateDecode': return None
            v = zlib.decompress(v)
        return v
    def walk(s, r, inh):
        c = s.g(r)
        def go(r, res):
            n = s.g(r); res = n.get('Resources', res)
            if n['Type'] == 'Page': s.pages.append((r[0], n, s.g(res)))
            else:
                for k in s.g(n['Kids']): go(k, res)
        go(c['Pages'], None)
    def cmap(s, fr):
        """code -> text of a font by its ToUnicode"""
        if fr in s.cm: return s.cm[fr]
        f = s.g(fr); u = f.get('ToUnicode'); m = {}
        if u:
            a = [v for v, _ in tokens(re.sub(rb'(?m)^.*(?:defineresource|findresource).*$', b'', s.data(u)))]; dec = lambda b: b.decode('utf-16-be'); i = 0
            while i < len(a):
                if isinstance(a[i], Op) and a[i] == 'beginbfchar':
                    i += 1
                    while not isinstance(a[i], Op): m[a[i]] = dec(a[i+1]); i += 2
                elif isinstance(a[i], Op) and a[i] == 'beginbfrange':
                    i += 1
                    while not isinstance(a[i], Op):
                        lo, hi, t = a[i:i+3]; i += 3; L = len(lo); lo = int.from_bytes(lo, 'big')
                        for k in range(lo, int.from_bytes(hi, 'big') + 1):
                            m[k.to_bytes(L, 'big')] = dec(t[k-lo]) if isinstance(t, list) else dec(t[:-2] + (int.from_bytes(t[-2:], 'big') + k - lo).to_bytes(2, 'big'))
                i += 1
        s.cm[fr] = m; return m
    def widths(s, fr):
        f = s.g(fr); w = {}
        if f['Subtype'] != 'Type0': return ('simple', {int(s.g(f['FirstChar'])) + i: s.g(x) for i, x in enumerate(s.g(f.get('Widths')) or [])}, F(0))
        v = f['Encoding'] == 'Identity-V'; assert f['Encoding'] in ('Identity-V', 'Identity-H'), f['Encoding']
        c = s.g(s.g(f['DescendantFonts'])[0]); a = s.g(c.get('W2' if v else 'W')) or []; i = 0; k = 3 if v else 1
        while i < len(a):
            y = s.g(a[i+1])
            if isinstance(y, list):
                for j in range(0, len(y), k): w[int(a[i]) + j // k] = y[j]
                i += 2
            else:
                for j in range(int(a[i]), int(y) + 1): w[j] = a[i+2]
                i += 2 + k
        return ('v' if v else 'h', w, (s.g(c.get('DW2')) or [F(880), F(-1000)])[1] if v else s.g(c.get('DW', F(1000))))

def mul(a, b): return (a[0]*b[0]+a[1]*b[2], a[0]*b[1]+a[1]*b[3], a[2]*b[0]+a[3]*b[2], a[2]*b[1]+a[3]*b[3], a[4]*b[0]+a[5]*b[2]+b[4], a[4]*b[1]+a[5]*b[3]+b[5])
ID = (F(1), F(0), F(0), F(1), F(0), F(0))
def freeze(v):
    if isinstance(v, dict): return tuple(sorted((k, freeze(x)) for k, x in v.items()))
    if isinstance(v, list): return tuple(map(freeze, v))
    return v
GS = dict(ctm=ID, font=None, size=F(0), Tc=F(0), Tw=F(0), Tz=F(100), TL=F(0), Ts=F(0), Tr=F(0), fill=None, stroke=None, cs=None, CS=None, w=None, d=None, J=None, j=None, M=None, gs=(), ri=None, i=None, clip=())
class Content:
    """events of one content stream: ('m', ...) marks, ('g', ...) glyphs, ('p', ...) other painting"""
    def __init__(s, pdf, data, res, wcache):
        s.ev = []; s.bt = 0; s.errors = []; s.ops = {}
        g = dict(GS); st = []; tm = tl = ID; a = []; mark = []; seq = 0; intext = False; path = []
        R = lambda k, n: pdf.g(res.get(k) or {})[n]
        def show(b):
            nonlocal tm
            f = g['font']
            if f not in wcache: wcache[f] = pdf.widths(f)
            k, W, dw = wcache[f]; n = 1 if k == 'simple' else 2; h = g['Tz'] / 100
            state = (g['size'], g['Tz'], g['Ts'], g['Tr'], g['fill'], g['stroke'] if g['Tr'] in (1, 2, 5, 6) else None, g['w'] if g['Tr'] in (1, 2, 5, 6) else None, g['gs'], g['clip'])
            for i in range(0, len(b), n):
                c = b[i:i+n]; s.ev.append(('g', f, c, mul(tm, g['ctm']), state, tuple(m[0] for m in mark)))
                w = W.get(int.from_bytes(c, 'big'), dw) / 1000 * g['size'] + g['Tc'] + (g['Tw'] if c == b' ' else 0)
                tm = mul((F(1), F(0), F(0), F(1), F(0), w) if k == 'v' else (F(1), F(0), F(0), F(1), w * h, F(0)), tm)
        for v, e in tokens(data):
            if not isinstance(v, Op): a.append(v); continue
            o = str(v); s.ops[o] = s.ops.get(o, 0) + 1
            if o in ('BMC', 'BDC'):
                p = a[1] if o == 'BDC' else None
                if isinstance(p, Name): p = R('Properties', p)
                seq += 1; mark.append((seq, intext)); s.ev.append(('m', o, str(a[0]), freeze(p), len(mark), intext))
            elif o == 'EMC':
                if not mark: s.errors.append('EMC without a start')
                else:
                    if mark.pop()[1] != intext: s.errors.append('marked content crosses BT or ET')
                s.ev.append(('m', 'EMC', intext))
            elif o in ('MP', 'DP'): s.ev.append(('m', o, freeze(a)))
            elif o == 'BT':
                if intext: s.errors.append('nested BT')
                intext = True; s.bt += 1; tm = tl = ID
            elif o == 'ET':
                if not intext: s.errors.append('ET without BT')
                intext = False
            elif o == 'q': st.append((dict(g), len(mark)))
            elif o == 'Q': g, l = st.pop(); (l == len(mark)) or s.errors.append('marked content crosses q or Q')
            elif o == 'cm': g['ctm'] = mul(tuple(a), g['ctm'])
            elif o == 'Tf': g['font'] = R('Font', a[0]); g['size'] = a[1]
            elif o in ('Tc', 'Tw', 'Tz', 'TL', 'Ts', 'Tr', 'w', 'J', 'j', 'M', 'ri', 'i'): g[o] = a[0]
            elif o == 'd': g['d'] = freeze(a)
            elif o == 'gs': g['gs'] = g['gs'] + (freeze(R('ExtGState', a[0])),) if freeze(R('ExtGState', a[0])) not in g['gs'][-1:] else g['gs']
            elif o == 'Tm': tm = tl = tuple(a)
            elif o in ('Td', 'TD'): 
                if o == 'TD': g['TL'] = -a[1]
                tl = tm = mul((F(1), F(0), F(0), F(1), a[0], a[1]), tl)
            elif o == 'T*': tl = tm = mul((F(1), F(0), F(0), F(1), F(0), -g['TL']), tl)
            elif o == 'Tj': show(a[0])
            elif o == 'TJ':
                for x in a[0]:
                    if isinstance(x, bytes): show(x)
                    else:
                        if g['font'] not in wcache: wcache[g['font']] = pdf.widths(g['font'])
                        x = -x / 1000 * g['size']; tm = mul((F(1), F(0), F(0), F(1), F(0), x) if wcache[g['font']][0] == 'v' else (F(1), F(0), F(0), F(1), x * g['Tz'] / 100, F(0)), tm)
            elif o in ('g', 'rg', 'k'): g['fill'] = (o, freeze(a)); g['cs'] = None
            elif o in ('G', 'RG', 'K'): g['stroke'] = (o, freeze(a)); g['CS'] = None
            elif o in ('cs', 'CS'): g[o] = freeze(a); g['fill' if o == 'cs' else 'stroke'] = (g[o], None)
            elif o in ('sc', 'scn'): g['fill'] = (g['cs'], freeze(a))
            elif o in ('SC', 'SCN'): g['stroke'] = (g['CS'], freeze(a))
            elif o in ('m', 'l', 'c', 'v', 'y', 'h', 're'): path.append((o, tuple(a)))
            elif o in ('W', 'W*'): g['clip'] = g['clip'] + ((o, tuple(path), g['ctm']),)
            elif o == 'n': path = []
            elif o in ('S', 's', 'f', 'F', 'f*', 'B', 'B*', 'b', 'b*', 'Do', 'sh'):
                s.ev.append(('p', o, tuple(path) if o not in ('Do', 'sh') else R('XObject' if o == 'Do' else 'Shading', a[0]), freeze(g), tuple(m[0] for m in mark), intext)); path = []
            else: raise ValueError('operator ' + o)
            a = []
        if mark or intext or st: s.errors.append(f'open at the end: marks {len(mark)}, BT {intext}, q {len(st)}')

def ustr(b):
    if not isinstance(b, bytes): return b
    return b[2:].decode('utf-16-be') if b[:2] == b'\xfe\xff' else b.decode('latin1')
def texts(pdf, ev):
    """(text of the page, text by MCID, text of artifacts, text outside marks, glyphs without a text)"""
    out = []; mc = {}; art = []; free = []; none = 0; stack = []
    def put(t):
        out.append(t); ids = [m[1] for m in stack if m[1] is not None]
        if any(m[0] == 'Artifact' for m in stack): art.append(t)
        elif ids: mc.setdefault(int(ids[-1]), []).append(t)
        else: free.append(t)
    for e in ev:
        if e[0] == 'm' and e[1] in ('BDC', 'BMC'):
            p = dict(e[3] or ()); hid = any(m[2] for m in stack); at = p.get('ActualText')
            if at is not None and not hid: stack.append((e[2], p.get('MCID'), True)); put(ustr(at))
            else: stack.append((e[2], p.get('MCID'), False))
        elif e[0] == 'm' and e[1] == 'EMC': stack.pop()
        elif e[0] == 'g':
            t = pdf.cmap(e[1]).get(e[2])
            if any(m[2] for m in stack): continue
            if t is None: none += 1; t = '\ufffd'
            put(t)
    return ''.join(out), {k: ''.join(v) for k, v in mc.items()}, ''.join(art), ''.join(free), none
def tree(pdf, mctext, pageno):
    out = []; used = set()
    root = pdf.g(pdf.g(pdf.trailer['Root']).get('StructTreeRoot'))
    if not root: return ['no structure tree'], used
    out.append('root ' + repr({k: freeze(v) for k, v in root.items() if k not in ('K', 'ParentTree', 'IDTree')}))
    def go(k, d, pg):
        v = pdf.g(k)
        if isinstance(v, list):
            for x in v: go(x, d, pg)
        elif isinstance(v, F):
            used.add((pg, int(v))); out.append('  ' * d + f'MCID page {pg} #{int(v)} {mctext[pg].get(int(v), "")!r}')
        elif v.get('Type') == 'MCR': go(v['MCID'], d, pageno[v['Pg'][0]] if 'Pg' in v else pg)
        elif v.get('Type') == 'OBJR': out.append('  ' * d + f'OBJR {freeze(v)!r}')
        else:
            q = pageno[v['Pg'][0]] if 'Pg' in v else pg
            at = {a: ustr(pdf.g(b)) if isinstance(pdf.g(b), bytes) else freeze(pdf.g(b)) for a, b in v.items() if a not in ('K', 'P', 'Pg', 'S', 'Type')}
            out.append('  ' * d + f'{v["S"]} {at!r}')
            if 'K' in v: go(v['K'], d + 1, q)
    go(root['K'], 0, None); return out, used

def main():
    sys.setrecursionlimit(10000); A, B = Pdf(sys.argv[1]), Pdf(sys.argv[2]); dump = sys.argv[sys.argv.index('--dump')+1] if '--dump' in sys.argv else None
    bad = 0; res = {}
    def diff(k, msg):
        nonlocal bad; bad += 1; res[k] = res.get(k, 0) + 1; print(f'DIFF {k}: {msg[:400]}')
    def first(k, where, x, y, f=repr):
        for i in range(max(len(x), len(y))):
            u = x[i] if i < len(x) else None; v = y[i] if i < len(y) else None
            if u != v: diff(k, f'{where} #{i}: {f(u)} -> {f(v)}')
    def contents(P):
        s = set()
        for n, p, r in P.pages: c = p.get('Contents'); s |= {x[0] for x in (c if isinstance(c, list) else [c]) if x}
        return s
    ca, cb = contents(A), contents(B)
    if len(A.pages) != len(B.pages): diff('pages', f'{len(A.pages)} -> {len(B.pages)}')
    if ca != cb: diff('objects', 'object numbers of the contents differ')
    same = 0; kinds = {}
    for n in sorted(set(A.raw) | set(B.raw)):
        if n in ca & cb:
            strip = lambda P: {k: v for k, v in P.obj[n].items() if k != 'Length'}
            if strip(A) != strip(B): diff('objects', f'dictionary of content {n}')
            continue
        if A.raw.get(n) != B.raw.get(n): diff('objects', f'{n}: {A.raw.get(n)!r} -> {B.raw.get(n)!r}')
        elif A.stm.get(n) != B.stm.get(n): diff('objects', f'stream of {n}')
        else:
            same += 1; o = A.obj[n]; k = (o.get('Type') or o.get('Subtype') or ('CMap' if n in A.stm else 'other')) if isinstance(o, dict) else 'other'; kinds[k] = kinds.get(k, 0) + 1
    ta, tb = ({k: v for k, v in P.trailer.items() if k != 'ID'} for P in (A, B))
    if ta != tb: diff('trailer', f'{ta} -> {tb}')
    st = dict(glyphs=0, marks=0, actual=0, artifact=0, paint=0, mcid=0, free=0, none=0); bts = [0, 0]; tfs = [0, 0]; mt = [{}, {}]; wc = [{}, {}]; T = [[], []]; allm = set(); forms = 0; bybytes = 0
    for i, ((na, pa, ra), (nb, pb, rb)) in enumerate(zip(A.pages, B.pages), 1):
        cs = []; tx = []
        for s, (P, p, r) in enumerate(((A, pa, ra), (B, pb, rb))):
            c = p.get('Contents'); d = b'\n'.join(P.data(x) for x in (c if isinstance(c, list) else [c]) if x)
            c = Content(P, d, r or {}, wc[s]); cs.append(c); bts[s] += c.bt; tfs[s] += c.ops.get('Tf', 0); t = texts(P, c.ev); tx.append(t); mt[s][i] = t[1]; T[s].append(t[0]); cs[s].d = d
        bybytes += cs[0].d == cs[1].d
        a, b = cs; w = f'page {i}'
        for s, c in enumerate(cs):
            for e in c.errors: diff('nesting', f'{w} {"before after".split()[s]}: {e}')
        sel = lambda c, k: [e for e in c.ev if e[0] == k]
        first('marks', w, sel(a, 'm'), sel(b, 'm')); first('glyphs', w, sel(a, 'g'), sel(b, 'g')); first('paint', w, sel(a, 'p'), sel(b, 'p'))
        if a.ev != b.ev: diff('between', f'{w}: the order of marks, glyphs and paint differs')
        if tx[0][0] != tx[1][0]: diff('text', w)
        for k in sorted(set(tx[0][1]) | set(tx[1][1])):
            if tx[0][1].get(k) != tx[1][1].get(k): diff('mcid', f'{w} MCID {k}: {tx[0][1].get(k)!r} -> {tx[1][1].get(k)!r}')
        for q, name in ((2, 'artifact'), (3, 'unmarked')):
            if tx[0][q] != tx[1][q]: diff('mcid', f'{w} {name}: {tx[0][q]!r} -> {tx[1][q]!r}')
        for e in a.ev:
            if e[0] == 'g': st['glyphs'] += 1
            elif e[0] == 'p': st['paint'] += 1
            elif e[1] != 'EMC':
                st['marks'] += 1; q = dict(e[3] or ()) if e[1] == 'BDC' else {}
                st['actual'] += 'ActualText' in q; st['artifact'] += e[2] == 'Artifact'
                if 'MCID' in q: st['mcid'] += 1; allm.add((i, int(q['MCID'])))
        st['free'] += len(tx[0][3]); st['none'] += tx[0][4]
    trees = []
    for s, P in enumerate((A, B)): trees.append(tree(P, mt[s], {p[0]: i for i, p in enumerate(P.pages, 1)}))
    first('tree', 'line', trees[0][0], trees[1][0])
    ty = {}
    for l in trees[0][0][1:]: k = l.split()[0]; ty[k] = ty.get(k, 0) + 1
    alltree = '\n'.join(trees[0][0])
    print(f'pages {len(A.pages)}, content streams with the same bytes {bybytes}; other objects equal {same} {kinds}')
    print(f'before: {st}; BT {bts[0]} -> {bts[1]}, Tf {tfs[0]} -> {tfs[1]}; characters {sum(map(len, T[0]))}')
    print(f'tree: lines {len(trees[0][0])}, types {ty}; Alt {alltree.count(chr(39)+"Alt"+chr(39))}, ActualText {alltree.count(chr(39)+"ActualText"+chr(39))}, E {alltree.count(chr(39)+"E"+chr(39)+":")}, Lang {alltree.count(chr(39)+"Lang"+chr(39))}; MCIDs in the contents not in the tree {len(allm - trees[0][1])}, in the tree not in the contents {len(trees[0][1] - allm)}')
    if dump:
        os.makedirs(dump, exist_ok=True)
        for s, n in enumerate(('before', 'after')):
            open(f'{dump}/{n}.tree.txt', 'w').write('\n'.join(trees[s][0])); open(f'{dump}/{n}.text.txt', 'w', newline='').write('\f'.join(T[s]))
    print('RESULT', 'the same' if not bad else f'{bad} differences {res}'); sys.exit(bool(bad))
if __name__ == '__main__': main()
