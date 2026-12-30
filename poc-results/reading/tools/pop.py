"""pop.py IN.pdf : poppler (poppler-glib by ctypes): the text of every page, and the structure tree with its text and attributes, as JSON lines
(the structure only when it has under 4000 elements: poppler draws a page again for each)"""
import ctypes as C, glob, json, sys
L = C.CDLL(sorted(glob.glob('/nix/store/*-poppler-glib-*/lib/libpoppler-glib.8.dylib'))[-1]); P = C.c_void_p; S = C.c_char_p
def f(n, r, *a): x = getattr(L, n); x.restype = r; x.argtypes = a; return x
err = P(); d = f('poppler_document_new_from_file', P, S, S, P)(('file://' + sys.argv[1]).encode(), None, C.byref(err)); assert d
s = lambda b: b.decode() if b else None
print(json.dumps({'poppler': s(f('poppler_get_version', S)())}))
gp = f('poppler_document_get_page', P, P, C.c_int); gt = f('poppler_page_get_text', S, P); un = C.CDLL(None)
for i in range(f('poppler_document_get_n_pages', C.c_int, P)(d)): print(json.dumps({'page': i + 1, 'text': s(gt(gp(d, i)))}, ensure_ascii=False))
new = f('poppler_structure_element_iter_new', P, P); nx = f('poppler_structure_element_iter_next', C.c_int, P); el = f('poppler_structure_element_iter_get_element', P, P); ch = f('poppler_structure_element_iter_get_child', P, P)
G = {k: f('poppler_structure_element_get_' + k, r, P) for k, r in (('kind', C.c_int), ('page', C.c_int), ('id', S), ('title', S), ('abbreviation', S), ('language', S), ('alt_text', S), ('actual_text', S))}
tx = f('poppler_structure_element_get_text', S, P, C.c_int)
def go(it, k):
    while True:
        e = el(it); a = {n: g(e) for n, g in G.items()}; a = {n: s(v) if isinstance(v, bytes) else v for n, v in a.items() if v is not None}
        print(json.dumps({'depth': k, **a, 'text': s(tx(e, 0))}, ensure_ascii=False)); c = ch(it)
        if c: go(c, k + 1)
        if not nx(it): return
it = new(d) if open(sys.argv[1], 'rb').read().count(b'/Type /StructElem') < 4000 else None
print(json.dumps({'structure read': bool(it)})); it and go(it, 0)
