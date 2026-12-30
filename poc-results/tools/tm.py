import json,sys
from collections import OrderedDict
runs=[json.load(open(f))["root"] for f in sys.argv[1:]]
def flat(n,path="",out=None,cnt=None):
    if out is None: out,cnt=OrderedDict(),{}
    k=path+"/"+n["phase"]; c=cnt.get(k,0); cnt[k]=c+1; kk=f"{k}#{c}" if c else k
    out[kk]=(n["elapsedNs"]/1e9,n["selfNs"]/1e9,n["selfCpuNs"]/1e9)
    for ch in n["children"]: flat(ch,kk,out,cnt)
    return out
fs=[flat(r) for r in runs]
for k in fs[0]:
    v=[f[k] for f in fs if k in f]; m=min(x[1] for x in v)
    if m>0.05: print(f"{min(x[0] for x in v):7.2f} self={m:6.2f} cpu={min(x[2] for x in v):6.2f} {k.count('/')*' '}{k.split('/')[-1]}")
