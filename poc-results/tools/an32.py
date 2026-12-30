import statistics as st, collections, re, sys
R=collections.OrderedDict(); H=collections.defaultdict(set)
for l in open("/private/tmp/claude-clones/ps-logs/edits32/runs.tsv"):
    f=l.rstrip("\n").split("\t"); d=dict(x.split("=",1) for x in f[2:10]); 
    if d["notices"]=="0": R.setdefault((f[0],f[1]),[]).append(d)
    c="none" if f[0] in("first","warmfirst") else f[0]; H[(c,d["notices"])].add(f[10])
    if d["exit"]!="0": print("EXIT",f[:5])
for k,v in R.items():
    s=lambda n:(lambda x:f"{st.median(x):.1f} [{min(x):.1f}-{max(x):.1f}]")([float(q[n]) for q in v])
    print(*k,"n=%d"%len(v),"G",s("Ginstr"),"real",s("real"),"cpu",s("cpu"),"rss",s("rss"),"load",s("load"),"flow",s("flowMB"),sep="\t")
for k,v in H.items(): print(k,"distinct outputs:",len(v),*(v if len(v)>1 else []),sep="\n   " if len(v)>1 else " ")
