"""pium.py IN.pdf : PDFium and pypdf: the text of every page, as JSON lines"""
import json, sys, pypdf, pypdfium2 as P, logging
logging.disable(logging.CRITICAL)
d = P.PdfDocument(sys.argv[1]); print(json.dumps({'pdfium': str(P.PDFIUM_INFO), 'pypdf': pypdf.__version__}))
for i in range(len(d)): t = d[i].get_textpage(); n = t.count_chars(); print(json.dumps({'pdfium page': i + 1, 'n': n, 'text': t.get_text_range() if n else '', 'boxes': [t.get_charbox(k) for k in range(n)]}, ensure_ascii=False))
for i, p in enumerate(pypdf.PdfReader(sys.argv[1]).pages): print(json.dumps({'pypdf page': i + 1, 'text': p.extract_text()}, ensure_ascii=False))
