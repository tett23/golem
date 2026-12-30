"""prof2.py SAMPLE SYMS BIN [REGEX]: leaves of a sample by module, by address"""
import re,sys,bisect
from collections import Counter
t=open(sys.argv[1]).read();b=sys.argv[3]
base=int(re.search(r'(0x[0-9a-f]+)\s+-\s+0x[0-9a-f]+\s+\+?'+re.escape(b),t)[1],16)
A=[];N=[];last='?'
for l in open(sys.argv[2]):
    p=l.split()
    if len(p)<3 or p[1] not in 'tT':continue
    n=p[2].lstrip('_');m=re.match(r'(golem\w*?zm\w*?)_(Golem\w*?)_(\w+)',n) or re.match(r'(\w+?zm[\w]*?)_([A-Z]\w*?)_(\w+)',n)
    if m: last=(m[2].replace('zi','.'),m[3])
    elif not re.match(r'L\w+$',n): last=('rts/rust',n)
    A.append(int(p[0],16));N.append(last)
body=t[t.index('Call graph:'):t.index('Total number in stack')]
st=[];leaf=Counter()
rows=[]
for l in body.split('\n'):
    m=re.match(r'^([\s+!:|]*)(\d+)\s+(.*)$',l)
    if m: rows.append((len(m[1]),int(m[2]),m[3]))
for i,(d,n,x) in enumerate(rows):
    s=0;j=i+1;cd=None
    while j<len(rows) and rows[j][0]>d:
        if cd is None: cd=rows[j][0]
        if rows[j][0]==cd: s+=rows[j][1]
        j+=1
    if n>s: leaf[x]+=n-s
g=Counter();f=Counter();tot=0
for x,n in leaf.items():
    if re.match(r'(kevent|poll|__psynch|__ulock|__semwait|mach_msg|thread_start|start_wqthread|__workq)',x): continue
    tot+=n
    m=re.search(r'\[0x([0-9a-f]+)',x)
    if '(in '+b+')' in x and m:
        a=int(m[1],16)-base+0x100000000;k=bisect.bisect_right(A,a)-1;g[N[k][0]]+=n;f[N[k]]+=n
    else: g['system']+=n
print('samples',tot)
for k,v in g.most_common(30): print(f'{100*v/tot:5.2f}% {k}')
if len(sys.argv)>4:
    for k,v in f.most_common():
        if re.search(sys.argv[4],k[0]) and v/tot>0.0002: print(f'   {100*v/tot:5.2f}% {k[0]} {k[1]}')
