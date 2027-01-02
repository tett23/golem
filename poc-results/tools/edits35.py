"""edits34.py BIN ROUNDS: after one build of the unchanged book, each edit is built from a copy of that state (the files and the cache), then all pages are rendered at 156 dpi."""
import subprocess,sys,os,re,glob,shutil,hashlib,json,statistics as s,collections
P=os.path.dirname(os.path.abspath(__file__)); B=f"{P}/{sys.argv[1]}"; n=int(sys.argv[2]); D=P+"/edits35"; W,X,T=D+"/w",D+"/xdg",D+"/pages"
def sub(p,a,b):
    p=f"{W}/{p}"; t=open(p,encoding="utf8").read(); u,k=re.subn(a,b,t,count=1,flags=re.M); assert k==1 and u!=t,(p,a); open(p,"w",encoding="utf8").write(u)
S="style.toml"
E={"samples/golem-suite-slides":{"none":lambda:None,
 "frame-move":lambda:sub(S,r'(\[frames\.bg-content\]\nx = )"0mm"',r'\1"2mm"'),
 "frame-fit":lambda:sub(S,r'(\[frames\.bg-content\](?:\n.+)*?\nfit = )"fill-proportionally"',r'\1"none"')},
"samples/vertical/magazine":{"none":lambda:None,
 "frame-move":lambda:sub(S,r'(\[frames\.lead\]\nx = "20mm"\ny = )"36mm"',r'\1"40mm"'),
 "frame-width":lambda:sub(S,r'(\[frames\.opener-body\](?:\n.+)*?\nwidth = )"217pt"',r'\1"153pt"'),
 "column-gap":lambda:(sub(S,r'^column-gap = "2zw"',r'column-gap = "3zw"'),sub(S,r'^height = "504pt"',r'height = "513pt"'))}}
def rm(*p): [shutil.rmtree(q,ignore_errors=True) for q in p]
def cp(a,b): subprocess.run(["cp","-Rcp",a,b],check=True)
def t(cmd,**k):
    x=subprocess.run(["/usr/bin/time","-l",*cmd],capture_output=True,text=True,**k)
    if x.returncode: print("FAIL",cmd[:3],x.stdout[-600:],x.stderr[:600],flush=True); return None
    g=lambda p:float(re.search(p,x.stderr).group(1)); return g(r"([\d.]+) real"),g(r"(\d+)  instructions")/1e9
def build():
    os.makedirs(X,exist_ok=True); return t([B,"build","--target","pdf","--no-notices","--source-map"],cwd=W,env={**os.environ,"XDG_CACHE_HOME":X})
def pages():
    rm(T); os.makedirs(T); pdf=glob.glob(W+"/build/pdf/*.pdf"); assert len(pdf)==1,pdf
    c=t(["shem","render","--dpi","156",pdf[0],T]); h=[hashlib.md5(open(T+"/"+f,"rb").read()).hexdigest() for f in sorted(os.listdir(T))]; rm(T); return c,h
os.makedirs(D,exist_ok=True); r=collections.defaultdict(list); f=open(P+"/edits35.tsv","a")
for bk,ed in E.items():
    k=bk.split("/")[-1]; rm(W,X,D+"/s-"+k); cp(f"{P}/books/{bk}",W); rm(W+"/build")
    if not build() or not build(): continue
    _,base=pages(); os.makedirs(D+"/s-"+k); cp(W,f"{D}/s-{k}/w"); cp(X,f"{D}/s-{k}/xdg")
    for i in range(n):
        for e in (list(ed) if i%2==0 else list(ed)[::-1]):
            rm(W,X); cp(f"{D}/s-{k}/w",W); cp(f"{D}/s-{k}/xdg",X); ed[e](); l=os.getloadavg()[0]; a=build()
            if not a: continue
            c,h=pages(); moved=sum(x!=y for x,y in zip(h,base))+abs(len(h)-len(base))
            row=(k,e,i,"%.1f"%l,*("%.2f"%z for z in (*a,*c)),len(h),moved); print(*row,sep="\t",file=f,flush=True); r[k,e].append((l,*a,*c,a[0]+c[0],len(h),moved))
for q,v in r.items(): print(*q,len(v),*("%s %.2f[%.1f-%.1f]"%(m,s.median(x),min(x),max(x)) for m,x in zip("load g_real g_G s_real s_G total pages moved".split(),zip(*v))))
