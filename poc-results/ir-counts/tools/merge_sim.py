"""merge_sim.py PDF: bytes and Flate size of the page contents when adjacent BT/Tf runs are joined, and when joined glyphs go in one TJ (positions as numbers)"""
import re,sys,zlib
from pdfstreams import pages
R=re.compile(rb'ET\nBT (/F\d+ [\d.]+ Tf)\n')
G=re.compile(rb'^1 0 0 1 (\S+) (\S+) Tm <([0-9A-F]+)> Tj$')
a=b=c=za=zb=zc=0;segs=0;joined=0
z=lambda x:len(zlib.compress(x,6))
for _,x in pages(sys.argv[1]):
    a+=len(x);za+=z(x)
    out=[];font=None;inbt=False
    lines=x.split(b'\n');i=0
    while i<len(lines):
        l=lines[i]
        if l==b'ET' and i+1<len(lines) and lines[i+1].startswith(b'BT ') and lines[i+1]==font: i+=2;continue
        if l.startswith(b'BT '): font=l
        elif not (G.match(l) or l==b'ET'): font=None
        out.append(l);i+=1
    y=b'\n'.join(out);b+=len(y);zb+=z(y)
    o2=[];cur=None
    def flush():
        global segs,joined
        if cur:
            ax,pos,arr=cur;segs+=1;joined+=len(arr)-1
            size=float(font2.split()[2])
            s=b'';
            for k,(p,g) in enumerate(arr):
                if k: s+=b'%g'%(-round((p-arr[k-1][0])/size*1000-1000,2)) if abs((p-arr[k-1][0])/size*1000-1000)>0.02 else b''
                s+=b'<'+g+b'>'
            s=s.replace(b'><',b'')
            o2.append((b'1 0 0 1 %s %s Tm ['%pos)+s+b'] TJ')
    font2=b'/ / 1'
    for l in out:
        m=G.match(l)
        if m:
            X,Y,g=m.groups();fx,fy=float(X),float(Y)
            if cur and cur[0] in('x',None) and cur[1][1]==Y: cur=('x',cur[1],cur[2]+[(fx,g)]);continue
            if cur and cur[0] in('y',None) and cur[1][0]==X:
                if cur[0] is None: cur=('y',cur[1],[(-float(cur[1][1]),cur[2][0][1])])
                cur=('y',cur[1],cur[2]+[(-fy,g)]);continue
            flush();cur=(None,(X,Y),[(fx,g)])
        else:
            flush();cur=None
            if l.startswith(b'BT '): font2=l
            o2.append(l)
    w=b'\n'.join(o2);c+=len(w);zc+=z(w)
print(f'now {a} / {za}\njoined BT {b} ({100*(b-a)/a:.1f}%) / {zb} ({100*(zb-za)/za:.1f}%)\nTJ {c} ({100*(c-a)/a:.1f}%) / {zc} ({100*(zc-za)/za:.1f}%)\nTJ operators {segs}, glyphs joined {joined}')
