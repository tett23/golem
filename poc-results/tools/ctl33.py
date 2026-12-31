"""ctl33.py: is a build without kept units the same in the two binaries? One XDG cache for each, warm."""
src=open("/private/tmp/claude-clones/ps-logs/edits33.py").read(); exec(src[:src.index("phase = sys.argv")])
def go(b,env,W,X):
    e={k:v for k,v in os.environ.items() if not k.startswith("GOLEM_POC")}; e["XDG_CACHE_HOME"]=X; e.update(env)
    r=subprocess.run(["/usr/bin/time","-l",f"{P}/bin31/{b}","build","--target","pdf","--format","json","--no-notices","--source-map"],cwd=W,env=e,capture_output=True)
    return float(re.search(r"([0-9]+)  instructions",r.stderr.decode()).group(1))/1e9
for bk in sys.argv[1:]:
    out=[]
    for name,b,kept in [("base","golem-base",0),("unit7, nothing kept","golem-unit7",0),("unit7, kept","golem-unit7",1)]:
        T=f"{D}/ctl"; rm(T); os.makedirs(T+"/x"); os.makedirs(T+"/f"); cp(BOOK if bk=="manual" else f"{P}/reading/src/{bk}",T+"/w"); rm(T+"/w/build",T+"/w/.golem")
        env={"GOLEM_POC_FLOW_CACHE":T+"/f","GOLEM_POC_NOCARRY":"1"} if kept else {}
        out.append((name,[round(go(b,env,T+"/w",T+"/x"),1) for _ in range(3)]))
    print(bk,out,flush=True)
