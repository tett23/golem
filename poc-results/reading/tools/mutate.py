"""mutate.py IN.pdf : checks tagcmp.py: writes copies of a PDF with one change each, and shows that every change is found (and that a harmless one is not)"""
import sys, re, zlib, subprocess, os, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import tagcmp
P = tagcmp.Pdf(sys.argv[1]); d = open(sys.argv[1], 'rb').read(); page = P.pages[0][1]['Contents'][0]; body = P.data(tagcmp.Ref((page, 0)))
def build(raw=None, content=None):
    out = bytearray(d[:re.search(rb'(?m)^1 0 obj', d).start()]); off = {}
    for i in sorted(P.raw):
        r, s = (raw or {}).get(i, P.raw[i]), P.stm.get(i)
        if i == page and content is not None: s = zlib.compress(content); r = b'\n<< /Filter /FlateDecode /Length %d >>' % len(s)
        off[i] = len(out); out += b'%d 0 obj' % i + r + (b'\nstream\n' + s + b'\nendstream' if s is not None else b'') + b'\nendobj\n'
    x = len(out); n = max(P.raw) + 1
    out += b'xref\n0 %d\n0000000000 65535 f \n' % n + b''.join(b'%010d 00000 n \n' % off[i] for i in range(1, n)) + d[d.rindex(b'trailer'):d.rindex(b'startxref')] + b'startxref\n%d\n%%%%EOF\n' % x
    return bytes(out)
def sub(p, r, n=1): t, k = re.subn(p, r, body, count=n, flags=re.S); assert k; return t
alt = next(i for i, r in P.raw.items() if b'/Alt' in r); fc = next(i for i, r in P.raw.items() if b'/S /RT' in r)
tests = {
 'none': dict(), 'font set twice (harmless)': dict(content=sub(rb'(/F\d+ \S+ Tf\n)', rb'\1\1')),
 'two glyphs change places': dict(content=sub(rb'<([0-9A-F]{4})> Tj(.*?)<([0-9A-F]{4})> Tj', rb'<\3> Tj\2<\1> Tj')),
 'a glyph moves by 0.0001 pt': dict(content=sub(rb'(1 0 0 1 \d+\.)(\d+)', lambda m: m[1] + m[2] + b'1')),
 'a glyph leaves its marked content': dict(content=sub(rb'(BT [^B]*?ET\n)(EMC\n)', rb'\2\1')),
 'an MCID changes': dict(content=sub(rb'/MCID 5 ', b'/MCID 7005 ')), 'an ActualText is lost': dict(content=sub(rb'/ActualText', b'/ActualTexx')),
 'an artifact becomes content': dict(content=sub(rb'/Artifact << [^>]*>> BDC', b'/Artifacx << >> BDC')),
 'a space is added': dict(content=sub(rb'(<[0-9A-F]{4}> Tj\n)', rb'\1<0001> Tj\n')),
 'the Alt changes': dict(raw={alt: re.sub(rb'/Alt (.)..', rb'/Alt \1FF', P.raw[alt])}), 'a type in the tree changes': dict(raw={fc: P.raw[fc].replace(b'/S /RT', b'/S /RP')}),
}
keep = sys.argv[2] if len(sys.argv) > 2 else None  # a directory for the changed copies
for n, (k, a) in enumerate(tests.items()):
    if keep: os.makedirs(keep, exist_ok=True); open(f'{keep}/{n}.pdf', 'wb').write(build(**a))
    with tempfile.NamedTemporaryFile(suffix='.pdf') as f:
        f.write(build(**a)); f.flush(); r = subprocess.run([sys.executable, tagcmp.__file__, sys.argv[1], f.name], capture_output=True, text=True)
        print(f'{k:38}', (r.stdout.strip().split('\n')[-1] if r.stdout else r.stderr[-200:]))
