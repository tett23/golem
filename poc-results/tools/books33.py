"""books32.py: other books: base, the kept units written, read, and read after a paragraph is added to a chapter."""
import glob
src=open("/private/tmp/claude-clones/ps-logs/edits33.py").read(); exec(src[:src.index("phase = sys.argv")])
import collections
for bk in sys.argv[1:]:
    B=f"{P}/reading/src/{bk}"; rm(W,X,F); cp(B,W); rm(W+"/build",W+"/.golem"); os.makedirs(X)
    def last(): return open(D+"/runs.tsv").readlines()[-1].rstrip("\n").split("\t")
    def edit():
        gs=sorted(glob.glob(W+"/**/*.gm",recursive=True),key=os.path.getsize)[-1]; s=open(gs,encoding="utf8").read(); m=re.search(r"\n\n(?=[ぁ-んァ-ヶ一-龥A-Z][^\n]{10,}\n)",s); at=m.end() if m else s.index("\n\n",len(s)//2)+2; t=s[:at]+("One paragraph more.\n\n" if bk=="tempest" else "足した段落である。\n\n")+s[at:]; open(gs,"w",encoding="utf8").write(t)
    out=[]
    for ed in (False,True):
        if ed: edit()
        for mode in ["base","nocarry","nocarry"]:
            if mode!="base" and os.path.exists(F+"/assumed.bin"): os.remove(F+"/assumed.bin")
            run(mode,"book-"+bk+("-add" if ed else "")); out.append(last())
    for k in (0,3): print("==",bk,"add" if k else "same","SAME" if len({o[10] for o in out[k:k+3]})==1 else "DIFFERENT",out[k][3],[o[5] for o in out[k:k+3]],[o[9] for o in out[k:k+3]],flush=True)
