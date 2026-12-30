import sys,os,subprocess,collections
src=open("/private/tmp/claude-clones/ps-logs/edits31.py").read(); exec(src[:src.index("phase = sys.argv")])
def load(c):
    rm(W); cp(BOOK,W); os.makedirs(X,exist_ok=True); EDITS[c](); f=f"{D}/keys-{c}.txt"
    r=subprocess.run([P+"/bin31/golem-dump","build","--target","pdf","--no-notices","--source-map"],cwd=W,env={**os.environ,"XDG_CACHE_HOME":X,"GOLEM_POC_KEYS":f},capture_output=True); assert r.returncode==0,r.stderr[:500]
    return [l.split(" ",8) for l in open(f)]
a=load("none"); kept=lambda r:r[6]=="False" and r[7]!="-"
print("units",len(a),"composed",sum(r[7]!="-" for r in a),"refer to page (composed)",sum(r[7]!="-" and r[6]=="True" for r in a),"tables",sum(r[1]=="7" for r in a),"beside?")
full={r[3] for r in a}; k0={r[4] for r in a}; k00={r[5] for r in a}
b=load("addpara"); B=[r for r in b if kept(r)]
print("addpara kept-able",len(B),"round key same:",a[0][2]==b[0][2])
m=[r for r in B if r[3] not in full]; print("miss",len(m),"index only",sum(r[4] in k0 for r in m),"index and list numbers",sum(r[4] not in k0 and r[5] in k00 for r in m),"else",[(r[0],r[1]) for r in m if r[5] not in k00][:20])
c=load("para"); print("para round key same:",a[0][2]==c[0][2])
d=[(x,y) for x,y in zip(a,c)]; assert all(x[0]==y[0] for x,y in d)
print("unit key without the round key differs",sum(x[3]!=y[3] and kept(y) for x,y in d)); print("composition differs",sum(x[7]!=y[7] for x,y in d), collections.Counter((y[1],y[8]) for x,y in d if x[7]!=y[7]))
print("composition differs but unit key same",sum(x[7]!=y[7] and x[3]==y[3] for x,y in d))
