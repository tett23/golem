#!/bin/sh
# summary.sh DIR NAME BASE.output: G instructions of each edit, in a new
# process of the base and in one process with the parts 0 1 3 7 15 31.
python3 -I -c '
import sys,json,re,os
d,name,base=sys.argv[1:4]
fresh={}
for l in open(base):
    m=re.match(r"(\w+) ([\w-]+) rss (\d+) MB ([\d.]+) G",l)
    if m: fresh[m[1],m[2]]=(float(m[4]),int(m[3]))
for b in ["manual","kanikosen","logic","slides"]:
    cols={}; bad=0; n=0
    for p in [0,1,3,7,15,31]:
        f="%s/%s-%s-%d.txt"%(d,name,b,p)
        if not os.path.exists(f): continue
        hs=[l.split()[1:3] for l in open(f) if "{\"" in l]
        ds=[json.loads(l) for l in open("%s/%s-%d/%s/lines.json"%(d,name,p,b))]
        n+=len(hs); bad+=sum(h[1]!="same" for h in hs)
        for h,x in zip(hs,ds): cols[p,h[0]]=x
        edits=[h[0] for h in hs]
        print("#",b,p,"peak rss MB",max(x["rss"] for x in ds)>>20)
    ps=sorted({p for p,_ in cols}); edits=[h for h in "none same char same-char para-add para-del heading char-early char-late style lines char-after figure para-early back-lines char-last".split()]
    print("%-10s outputs %d, different %d"%(b,n,bad))
    print("%-11s%7s"%("edit","base"),"".join("%7d"%p for p in ps),"  changed pages")
    for e in edits:
        last=cols.get((31,e),{})
        print("%-11s%7.1f"%(e,fresh.get((b,e),(0,0))[0]),"".join("%7.1f"%cols[p,e]["G"] if (p,e) in cols else "      -" for p in ps)," ",len(last.get("streamsChanged",[])),"/",(last.get("pages") or [0])[0],"cpu %.1f real %.1f"%(last.get("cpu",0),last.get("real",0)))
' "$@"
