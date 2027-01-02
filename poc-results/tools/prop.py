"""prop.py: how many pages each edit at a random place moves."""
import subprocess,os,re,glob,shutil,hashlib,random,sys
P=os.path.dirname(os.path.abspath(__file__)); G=P+"/golem-main0102c"; W=P+"/prop-w"; X=P+"/xdg-prop"; T=P+"/prop-pages"
B={"kanikosen":("books/samples/kanikosen",25),"math":("books/samples/math",12),"manual":("books/manual",25)}
def rm(p): shutil.rmtree(p,ignore_errors=True)
def build():
    x=subprocess.run([G,"build","--target","pdf","--no-notices"],cwd=W,env={**os.environ,"XDG_CACHE_HOME":X},capture_output=True,text=True)
    if x.returncode: return None
    rm(T); os.makedirs(T); subprocess.run(["shem","render","--dpi","72",glob.glob(W+"/build/pdf/*.pdf")[0],T],check=True,capture_output=True)
    return [hashlib.md5(open(T+"/"+f,"rb").read()).hexdigest() for f in sorted(os.listdir(T))]
def plain(l): return len(l)>40 and l.endswith("。") and not re.search(r"[\[\]{}$@#%*`|\\<>]",l)
out=open(P+"/prop.tsv","a")
for b,(src,n) in B.items():
    rm(W); subprocess.run(["cp","-cR",P+"/"+src,W],check=True); rm(W+"/build"); base=build(); assert base,b
    C=[]
    for f in sorted(glob.glob(W+"/**/*.gm",recursive=True)):
        L=open(f,encoding="utf8").read().split("\n"); C+=[(f,i) for i in range(1,len(L)-1) if plain(L[i]) and not L[i-1].startswith("```")]
    R=random.Random(2027); print(b,len(base),"pages",len(C),"places",flush=True)
    for k,(f,i) in enumerate(R.sample(C,min(n,len(C)))):
        o=open(f,encoding="utf8").read(); L=o.split("\n")
        for e in ("char","paragraph"):
            M=list(L)
            if e=="char": c=len(M[i])//2; M[i]=M[i][:c]+"々"+M[i][c:]
            else: M[i+1:i+1]=["","変更の波及を測るために足した段落である。"*4,""]
            open(f,"w",encoding="utf8").write("\n".join(M)); h=build()
            if h is None: print(b,k,e,"FAIL",sep="\t",file=out,flush=True); continue
            d=[j for j in range(max(len(h),len(base))) if (h[j] if j<len(h) else 0)!=(base[j] if j<len(base) else 0)]
            # the run of changed pages from the first one, and the others
            run=0
            if d:
                while d[0]+run in set(d): run+=1
            print(b,k,e,len(base),len(h),len(d),d[0]+1 if d else 0,run,os.path.basename(f),i+1,sep="\t",file=out,flush=True)
        open(f,"w",encoding="utf8").write(o)
