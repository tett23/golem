import sys, json, os, subprocess
sys.argv=["x","none31"]; src=open("/private/tmp/claude-clones/ps-logs/edits31.py").read(); src=src[:src.index("phase = sys.argv")]; exec(src)
def run(mode, case, notices=False):
    env = {k: v for k, v in os.environ.items() if k != "GOLEM_POC_FLOW_CACHE"}; env["XDG_CACHE_HOME"] = X
    if mode != "base": env["GOLEM_POC_FLOW_CACHE"] = F
    t=f"{D}/tm-{case}-{mode}.json"
    r=subprocess.run([f"{P}/bin31/golem-{'base' if mode=='base' else 'unit'}","build","--target","pdf","--no-notices","--source-map","--timings",t,"--timings-detail"],cwd=W,env=env,capture_output=True); assert r.returncode==0,r.stderr[:500]
    print("==",case,mode,flush=True)
    def walk(n,k):
        if any(s in n["phase"] for s in ("layout","round","unit","compos","number","pagin")): print("  "*k,n["phase"],"%.2fs cpu %.2f"%(n["elapsedNs"]/1e9,n.get("selfCpuNs",0)/1e9),{a:b for a,b in n.items() if a not in("phase","elapsedNs","selfNs","selfCpuNs","children","start")},flush=True)
        for c in n["children"]: walk(c,k+1)
    walk(json.load(open(t))["root"],0)
for c in ["none","char","addpara","para","figmove"]:
    for m in ["base","nocarry","carry"]: second(m,c)
