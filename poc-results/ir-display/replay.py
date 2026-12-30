"""replay.py A.pdf B.pdf : first differences of the state (font, scale, fill, stroke, matrix) at each glyph shown"""
import sys,re;sys.path.insert(0,'/private/tmp/claude-clones/ps-logs/ir-counts/tools')
from pdfstreams import pages
TOK=re.compile(rb'\((?:\\.|[^()\\])*\)|<<|>>|<[0-9A-Fa-f]*>|\[|\]|/[^\s/<>\[\]()]+|[^\s/<>\[\]()]+')
def shows(x):
    st=[];g=dict(f=None,z=b'100',k=None,K=None,r=None,w=None);s=[];out=[]
    for m in TOK.finditer(x):
        t=m[0]
        if t[:1] in b'(</[]>' or re.match(rb'^[-+.0-9]',t): s.append(t);continue
        if t==b'q': st.append(dict(g))
        elif t==b'Q': g=st.pop()
        elif t==b'Tf': g['f']=tuple(s[-2:])
        elif t==b'Tz': g['z']=s[-1]
        elif t==b'Tr': g['r']=s[-1]
        elif t==b'w': g['w']=s[-1]
        elif t in(b'k',b'g',b'rg',b'cs',b'sc',b'scn'): g['k']=tuple(s[-4:])
        elif t in(b'K',b'G',b'RG'): g['K']=tuple(s[-4:])
        elif t==b'Tm': tm=tuple(s[-6:])
        elif t in(b'Tj',b'S',b'f',b'B',b's',b'f*',b'b',b'Do',b're'):
            d=dict(g)
            if d['r'] in(None,b'0') and t==b'Tj': d['K']=0
            if t!=b'Tj': d['f']=d['z']=d['r']=0
            if t in(b'f',b'f*',b're',b'Do'): d['K']=0
            out.append((t,d,s[-1] if t==b'Tj' else 0,tm if t==b'Tj' else 0,m.start()))
        s=[]
    return out
A=list(pages(sys.argv[1]));B=list(pages(sys.argv[2]));n=0
for i,((_,a),(_,b)) in enumerate(zip(A,B)):
    x,y=shows(a),shows(b)
    for p,q in zip(x,y):
        if p[:4]!=q[:4]:
            n+=1
            if n<=6: print('page',i+1,p,'\n    ',q,'\n A',a[max(0,p[4]-250):p[4]+10],'\n B',b[max(0,q[4]-250):q[4]+10])
            break
    if len(x)!=len(y): print('len',i,len(x),len(y))
print('pages with a difference',n,'of',len(A))
