"""stages.py BOOK : cpu of the stages (s) per label, last run"""
import json,sys,glob,os
b=sys.argv[1];rows={}
def walk(n,acc):
    acc[n['phase']]=acc.get(n['phase'],0)+n['cpuNs']/1e9
    for c in n.get('children',[]): walk(c,acc)
want=['pdf.layout','pdf.draw','pdf.serialize','pdf.sourceMap']
for f in sys.argv[2:]:
    d=json.load(open(f'out/tm-{b}-{f}.json'))['root'];a={};walk(d,a);print(b,f,'total %.2f'%(d['cpuNs']/1e9),*['%s %.2f'%(w,a.get(w,0)) for w in want])
