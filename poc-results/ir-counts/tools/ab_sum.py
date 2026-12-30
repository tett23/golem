"""ab_sum.py ab.tsv : median of each configuration of each book, and the difference of the instructions from 'off'"""
import sys,statistics as S
from collections import OrderedDict
R=OrderedDict()
for l in open(sys.argv[1]):
    p=l.rstrip('\n').split('\t');R.setdefault((p[1],p[0]),[]).append((p[2],dict(x.split('=') for x in p[3:])))
for (b,c),v in R.items():
    f=lambda k:S.median(float(x[1][k]) for x in v)
    o=R.get((b,'off'));d=f('instr')-S.median(float(x[1]['instr']) for x in o) if o else 0
    cpu=S.median(float(x[1]['mut'])+float(x[1]['gc']) for x in v)
    print(b,c,f"n={len(v)}",'exit='+'/'.join({x[0] for x in v}),f"instr={f('instr'):.1f}",f"d_off={d:+.1f}",f"alloc={f('alloc'):.2f}",f"copied={f('copied'):.2f}",f"cpu={cpu:.2f}",f"rss={f('rss'):.0f}",'load='+'/'.join(x[1]['load'] for x in v),'pdf='+'/'.join(sorted({x[1]['pdf'] for x in v})),'map='+'/'.join(sorted({x[1]['map'] for x in v})),f"pdfbytes={f('pdfbytes'):.0f}",sep='\t')
