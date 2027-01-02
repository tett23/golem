import json,os,subprocess,sys,bisect
d=json.loads(open(sys.argv[1]).read().split("\n",1)[1]); im=d["usedImages"][0]; base=im["base"]
L=[(int(l.split()[0],16),l.split()[2]) for l in open("nm1987.txt") if len(l.split())==3]; K=[s[0] for s in L]
def sym(v):
    o=v-base
    if 0<=o<im["size"]:
        a=o+0x100000000; i=bisect.bisect_right(K,a)-1
        j=next((j for j in range(i,max(0,i-40000),-1) if "zmz" in L[j][1] or "_Golem" in L[j][1] or "zm0" in L[j][1]),i)
        return L[i][1]+"+%d"%(a-K[i])+(" ~ "+L[j][1] if j!=i else "")
    return ""
print(d["exception"],d["captureTime"],d["procLaunch"])
for t in d["threads"]:
    f=t["frames"][0]; n=sym(base+f["imageOffset"]) if f["imageIndex"]==0 else f.get("symbol")
    if t.get("triggered") or f["imageIndex"]==0: print("*" if t.get("triggered") else " ",t.get("name"),n,"|",[g.get("symbol") for g in t["frames"][1:5]])
r=next(x for x in d["threads"] if x.get("triggered"))["threadState"]
for i,x in enumerate(r["x"]): print("x%d"%i,hex(x["value"]),sym(x["value"]))
for k in("pc","lr","far"): print(k,hex(r[k]["value"]),sym(r[k]["value"]))
