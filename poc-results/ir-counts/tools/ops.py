"""ops.py PDF : page content operators and the ones that repeat a state or can be merged"""
import re,sys,zlib
from collections import Counter
from pdfstreams import pages
TOK=re.compile(rb'\((?:\\.|[^()\\])*\)|<<|>>|<[0-9A-Fa-f]*>|\[|\]|/[^\s/<>\[\]()]+|[^\s/<>\[\]()]+')
NUM=re.compile(rb'^[-+.0-9]')
def run(path):
    ops=Counter();r=Counter();raw=new=newc=rawc=0
    for _,x in pages(path):
        st=[];font=None;scale=(b'100',);fill=stroke=None;out=[];args=[];stack=[];intext=False
        prev=None # last glyph (font,mtx,base) while nothing but BT/ET/same Tf came between
        pend_et=False;sinceET=False
        for t in TOK.findall(x):
            if t in(b'<<',b'>>',b'[',b']') or t[:1] in b'(</' or NUM.match(t): args.append(t);continue
            ops[t]+=1;o=t
            if o==b'q': stack.append((font,scale,fill,stroke,))
            elif o==b'Q':
                if stack: font,scale,fill,stroke=stack.pop()
                prev=None
            elif o==b'BT':
                if sinceET: r['ET BT adjacent']+=1
            elif o==b'Tf':
                k=tuple(args[-2:])
                if k==font:r['Tf same as state']+=1
                else: prev=None
                font=k
            elif o==b'Tm':
                a=tuple(args[-6:]);cur=(font,scale,a[:4],a[5] if a[0]!=b'0' and True else a[4])
                vert=None
                if prev is not None and prev[:3]==cur[:3]:
                    if a[5]==prev[4]: r['glyph joins previous (same y)']+=1
                    elif a[4]==prev[3]: r['glyph joins previous (same x)']+=1
                    else: r['glyph same font other line']+=1
                else: r['glyph first of its run']+=1
                prev=(font,scale,a[:4],a[4],a[5])
            elif o==b'k' or o==b'rg' or o==b'scn' or o==b'sc':
                v=(o,tuple(args));r['fill set']+=1
                if v==fill:r['fill same as state']+=1
                if v==lastfill if (lastfill:=globals().get('_lf')) else False:r['fill same as last set']+=1
                globals()['_lf']=v;fill=v;prev=None
            elif o in(b'K',b'RG',b'SCN',b'SC'): stroke=o;r['stroke set']+=1;pendK=True;globals()['_pk']=1
            elif o in(b'S',b's',b'B',b'b',b'B*',b'b*'):
                if globals().get('_pk'):r['stroke set used']+=1;globals()['_pk']=0
            elif o==b'Tz': scale=tuple(args[-1:])
            elif o in(b'BDC',b'EMC'):
                prev=None
            elif o not in(b'Tj',b'ET'): prev=None
            sinceET=o==b'ET'
            args=[]
        globals()['_lf']=None
        raw+=len(x)
    return ops,r,raw
if __name__=='__main__':
    ops,r,raw=run(sys.argv[1]);n=sum(ops.values())
    print('bytes',raw,'ops',n)
    for k,v in ops.most_common(): print(f"{k.decode()}\t{v}\t{100*v/n:.1f}%")
    for k,v in r.most_common(): print(f"  {k}\t{v}")
