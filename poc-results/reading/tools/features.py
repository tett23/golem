"""features.py BOOK... : how often each feature occurs in out/BOOK/d3-off.pdf"""
import sys, os, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import tagcmp as T
for b in sys.argv[1:]:
    P = T.Pdf(f'/private/tmp/claude-clones/ps-logs/reading/out/{b}/d3-off.pdf'); wc = {}; r = dict(pages=len(P.pages), vertical=0, glyphs=0, ligature=0, kenten=0, hyphen_end=0, actual=0)
    for n, p, res in P.pages:
        c = p['Contents']; c = T.Content(P, b'\n'.join(P.data(x) for x in (c if isinstance(c, list) else [c])), res or {}, wc); g = [e for e in c.ev if e[0] == 'g']
        r['actual'] += sum(e[0] == 'm' and e[1] == 'BDC' and 'ActualText' in dict(e[3] or ()) for e in c.ev)
        for i, e in enumerate(g):
            t = P.cmap(e[1]).get(e[2]) or ''; r['glyphs'] += 1; r['vertical'] += P.widths(e[1])[0] == 'v' if False else wc[e[1]][0] == 'v'; r['ligature'] += t in ('ff', 'fi', 'fl', 'ffi', 'ffl', 'Th', 'ft', 'fj'); r['kenten'] += t in tuple('﹅﹆●○◉◎▲△•◦') and i > 0 and e[4][0] < g[i-1][4][0]
            if t in ('-', '\u2010', '\u00ad') and i + 1 < len(g):
                m, k = e[3], g[i+1][3]; r['hyphen_end'] += abs(m[5] - k[5]) > 5 if m[1] == 0 else abs(m[4] - k[4]) > 5
    for k in ('Ruby', 'Note', 'Formula', 'Warichu', 'Link', 'Table', 'Figure'): r[k] = sum(re.search(rb'/S /%s\b' % k.encode(), v) is not None for v in P.raw.values())
    print(b, r, flush=True)
