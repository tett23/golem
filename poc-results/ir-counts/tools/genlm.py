# generated text of the source map by line: reads the PDF ToUnicode? no: which lines have both source and no-source runs
import json,sys
from collections import Counter
d=json.load(open(sys.argv[1]));c=Counter()
import itertools
R=[r for r in d['runs']]
for (pg,col,y),g in itertools.groupby(R,key=lambda r:(r['page'],r['column'],r['rect'][1])):
    g=list(g);e=[r for r in g if not r['sources']]
    if not e: continue
    if len(e)==len(g): c['whole line without source, column '+('none' if col is None else 'body')]+=len(e)
    else:
        lead=len(list(itertools.takewhile(lambda r:not r['sources'],g)));tail=len(list(itertools.takewhile(lambda r:not r['sources'],g[::-1])))
        c['at line start']+=lead;c['at line end']+=tail;c['inside line']+=len(e)-lead-tail
print(sys.argv[1].split('/')[1:],len(R),dict(c))
