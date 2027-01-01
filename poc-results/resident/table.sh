#!/bin/sh
# table.sh RESULT.txt OUT/BOOK...: a line for each build of resident.sh.
while [ $# -gt 1 ]; do echo "== $1"; python3 -I -c '
import sys,json
hs=[l.split(" load")[0] for l in open(sys.argv[1]) if "{\"" in l]
for h,l in zip(hs,open(sys.argv[2]+"/lines.json")):
    d=json.loads(l)
    g=lambda k:(d.get(k) or ["-"])[0]
    n=lambda k:len(d[k]) if k in d else "-"
    print("%-24s G %7.2f cpu %6.2f real %6.2f fp %5d MB rounds %s sheets %s/%s units %s/%s pages %s/%s streams %s map %s changed %s"%(h[-60:],d["G"],d["cpu"],d["real"],d["footprint"]>>20,g("rounds"),g("sheetsKept"),g("sheets"),g("unitsKept"),g("unitsSet"),g("pagesKept"),g("pages"),g("streamsKept"),g("mapPagesKept"),n("streamsChanged")), "" if d["ok"] else "FAILED "+d.get("report","")[:150])
' "$1" "$2"; shift 2; done
