import re,zlib,sys
OBJ=re.compile(rb'(\d+) 0 obj\b'); END=re.compile(rb'endobj|stream\r?\n')
def streams(path):
    b=open(path,'rb').read(); p=0
    while True:
        m=OBJ.search(b,p)
        if not m: return
        e=END.search(b,m.end()); 
        if not e: return
        if e.group().startswith(b'endobj'): p=e.end(); continue
        d=b[m.end():e.start()]; n=int(re.search(rb'/Length (\d+)',d).group(1))
        yield int(m.group(1)),d.strip(),b[e.end():e.end()+n]; p=e.end()+n
def pages(path):
    out=[]
    for i,d,s in streams(path):
        if b'/Type' in d or b'/Subtype' in d or b'/Length1' in d: continue
        try: x=zlib.decompress(s) if b'Flate' in d else s
        except Exception: continue
        if b' BDC' in x: out.append((i,x))
    return out
if __name__=='__main__':
    k={}
    for i,d,s in streams(sys.argv[1]):
        dd=re.sub(rb'\d+',b'#',d)[:90]
        c=k.setdefault(dd,[0,0]);c[0]+=1;c[1]+=len(s)
    for a,c in sorted(k.items(),key=lambda x:-x[1][1])[:12]:print(c,a)
    pg=pages(sys.argv[1]);print(len(pg),sum(len(x) for _,x in pg)); print(pg[int(sys.argv[2])][1][:3000].decode('latin1'))
