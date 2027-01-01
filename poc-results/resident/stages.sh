#!/bin/sh
# stages.sh TIMINGS.json...: CPU ms (self) of each stage, a column for each file.
python3 -I -c '
import json,sys
cols=[]
for f in sys.argv[1:]:
    d={}
    def go(n):
        d[n["phase"]]=d.get(n["phase"],0)+n["selfCpuNs"]/1e6
        for c in n["children"]: go(c)
    go(json.load(open(f))["root"]); cols.append(d)
keys=sorted({k for d in cols for k in d},key=lambda k:-max(d.get(k,0) for d in cols))
for k in keys[:int(__import__("os").environ.get("TOP","40"))]: print("%-34s"%k," ".join("%8.1f"%d.get(k,0) for d in cols))
print("%-34s"%"total"," ".join("%8.1f"%sum(d.values()) for d in cols))
' "$@"
