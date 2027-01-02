"""prev.py OUT ROUNDS BIN... : golem build + shem render --dpi 156 of the manual, the order turned each round; first build of each round set thrown away."""
import subprocess,sys,os,re,glob,shutil,statistics as s,collections
P=os.path.dirname(os.path.abspath(__file__)); out,n,bins=sys.argv[1],int(sys.argv[2]),sys.argv[3:]
d=P+"/books/manual"; r=collections.defaultdict(list); T=P+"/prev-pages"
def t(cmd,**k):
    x=subprocess.run(["/usr/bin/time","-l",*cmd],capture_output=True,text=True,**k); assert x.returncode==0,x.stderr[-500:]
    g=lambda p:float(re.search(p,x.stderr).group(1)); return g(r"([\d.]+) real"),g(r"([\d.]+) user")+g(r"([\d.]+) sys"),g(r"(\d+)  instructions")/1e9,g(r"(\d+)  maximum")/1e6
f=open(out,"a")
for i in range(-1,n):
    for b in (bins[:1] if i<0 else bins[i%len(bins):]+bins[:i%len(bins)]):
        l=os.getloadavg()[0]
        a=t([f"{P}/{b}","build","--target","pdf","--no-notices","--source-map"],cwd=d,env={**os.environ,"XDG_CACHE_HOME":f"{P}/xdg-{b}"})
        os.makedirs(T); pdf=max(glob.glob(d+"/build/pdf/*.pdf"),key=os.path.getmtime)
        c=t(["shem","render","--dpi","156",pdf,T])
        k=len(os.listdir(T)); shutil.rmtree(T)
        print("warmup" if i<0 else i,b,"%.1f"%l,*("%.2f"%x for x in a),*("%.2f"%x for x in c),k,sep="\t",file=f,flush=True)
        if i>=0: r[b].append((l,*a,*c,a[0]+c[0]))
for b,v in r.items(): print(b,len(v),*("%s %.2f[%.1f-%.1f]"%(m,s.median(x),min(x),max(x)) for m,x in zip("load g_real g_cpu g_G g_rss s_real s_cpu s_G s_rss total".split(),zip(*v))))
