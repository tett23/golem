"""tj_sim.py IN.pdf OUT.pdf DECIMALS SLACK(1e-7pt) : the text of a PDF of golem rewritten as trial 1 would write it"""
import re,sys,zlib
from fractions import Fraction as F
inp,out,K,SL=sys.argv[1],sys.argv[2],int(sys.argv[3]),int(sys.argv[4])
d=open(inp,'rb').read()
objs={}
p=0
R=re.compile(rb'(\d+) 0 obj\n')
order=[]
while True:
    m=R.match(d,p) if p else R.search(d,p)
    if not m: break
    if p==0: head=d[:m.start()]
    e=re.compile(rb'\nendobj\n|\nstream\n').search(d,m.end())
    if e.group()==b'\nendobj\n': objs[int(m[1])]=(d[m.end():e.start()],None);p=e.end()
    else:
        dic=d[m.end():e.start()];n=int(re.search(rb'/Length (\d+)',dic)[1]);objs[int(m[1])]=(dic,d[e.end():e.end()+n]);p=e.end()+n+len(b'\nendstream\nendobj\n')
    order.append(int(m[1]))
trailer=re.search(rb'trailer\n(.*)\nstartxref',d[p:],re.S)[1]
fonts={}
for n,(b,s) in objs.items():
    if b'/Subtype /Type0' in b:
        vert=b'Identity-V' in b;df=objs[int(re.search(rb'/DescendantFonts \[(\d+)',b)[1])][0]
        if vert:
            w=[x for x in re.findall(rb'/W2 \[(.*?)\]',df)];t=w[0].split() if w else []
            W={int(t[i]):-F(t[i+2].decode()) for i in range(0,len(t),5)};miss=-F(re.search(rb'/DW2 \[\S+ (\S+)\]',df)[1].decode())
        else:
            W={int(a):F(b2.decode()) for a,b2 in re.findall(rb'(\d+) \[([^\]]+)\]',re.search(rb'/W \[(.*?\])\]',df,re.S)[1])};miss=F(1000)
        fonts[n]=(vert,W,miss)
names={}
for n,(b,s) in objs.items():
    if b'/Type /Page ' in b or b'/Type /Page>' in b or b'/Contents' in b:
        for a,o in re.findall(rb'/(F\d+) (\d+) 0 R',b): names[a]=int(o)
U=10**8
f4=lambda t:int(round(F(t.decode())*10000))
RUN=re.compile(rb'BT /(F\d+) (\S+) Tf\n((?:(?:1 0 0 1|0 -1 1 0) \S+ \S+ Tm <[0-9A-F]{4}> Tj\n)+)ET\n')
G=re.compile(rb'(1 0 0 1|0 -1 1 0) (\S+) (\S+) Tm <([0-9A-F]{4})> Tj\n')
stat=[0]*4
def dec(a):
    s='-' if a<0 else '';a=abs(a);i,f=divmod(a,U);t=('%08d'%f).rstrip('0')
    return (s+((str(i) if i or not t else '')+('.'+t if t else ''))).encode()
def show(f,size,gs):
    vert,W,miss=fonts[names[f]];S=f4(size);o=[];i=0
    while i<len(gs):
        m,x,y,g=gs[i];fl=lambda q:(f4(q[1]),f4(q[2])) if (not vert and q[0][:1]==b'1') else (-f4(q[2]),f4(q[1]))
        a0,c0=fl(gs[i]);at=0;t=b'<'+g;moved=False;j=i+1
        while j<len(gs) and gs[j][0]==m:
            a,c=fl(gs[j]);w=W.get(int(gs[j-1][3],16),miss)*U
            if c!=c0 or w.denominator!=1: break
            w=int(w);want=(a-a0)*10**11
            if abs(want-(at+w*S))<=SL*10**8: at+=w*S;t+=gs[j][3];stat[0]+=1
            else:
                st=10**(8-K);q=(2*(want-at)+S)//(2*S);nu=w-q;nu=st*((2*nu+st)//(2*st))
                at+=(w-nu)*S
                if nu: t+=b'>'+dec(-nu if vert else nu)+b'<'+gs[j][3];moved=True;stat[1]+=1
                else: t+=gs[j][3];stat[0]+=1
            j+=1
        o.append(m+b' '+x+b' '+y+b' Tm '+(b'['+t+b'>] TJ\n' if moved else t+b'> Tj\n'));stat[2]+=1;i=j
    return b''.join(o)
def page(s):
    r=[];p=0;cur=None
    def flush():
        nonlocal cur
        if cur: r.append(b'BT /'+cur[0]+b' '+cur[1]+b' Tf\n'+show(*cur)+b'ET\n');stat[3]+=1
        cur=None
    for m in RUN.finditer(s):
        if m.start()!=p: flush();r.append(s[p:m.start()])
        gs=G.findall(m[3])
        if cur and cur[:2]==(m[1],m[2]): cur[2].extend(gs)
        else: flush();cur=(m[1],m[2],gs)
        p=m.end()
    flush();r.append(s[p:]);return b''.join(r)
b0=b1=0
buf=bytearray(head);off={}
for n in order:
    b,s=objs[n];off[n]=len(buf)
    if s is not None and b.startswith(b'<< /Filter /FlateDecode /Length ') and b.count(b'/')==3:
        t=zlib.decompress(s)
        if b' BDC\n' in t:
            u=page(t);b0+=len(t);b1+=len(u);s=zlib.compress(u,6);b=b'<< /Filter /FlateDecode /Length %d >>'%len(s)
    buf+=b'%d 0 obj\n'%n+b+(b'\nstream\n'+s+b'\nendstream' if s is not None else b'')+b'\nendobj\n'
x=len(buf);N=max(order)+1
buf+=b'xref\n0 %d\n0000000000 65535 f \n'%N+b''.join(b'%010d 00000 n \n'%off[i] for i in range(1,N))+b'trailer\n'+trailer+b'\nstartxref\n%d\n%%%%EOF\n'%x
open(out,'wb').write(buf);print(out.split('/')[-1],'content',b0,'->',b1,'pdf',len(d),'->',len(buf),'joined without number',stat[0],'with number',stat[1],'show operators',stat[2],'BT',stat[3])
