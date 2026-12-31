"""sheet33.py: the sheets of the manual by golem/sheetPdf, without kept units and with those the build of the book kept."""
import json,subprocess,sys,os,hashlib,time,shutil,re
P="/private/tmp/claude-clones/ps-logs"; D=P+"/edits33"; BOOK=P+"/books20/manual"; W=D+"/sheet"; F=D+"/sheetflow"; X=D+"/sheetxdg"
for p in (W,F,X): shutil.rmtree(p,ignore_errors=True)
subprocess.run(["cp","-Rcp",BOOK,W],check=True); shutil.rmtree(W+"/build",ignore_errors=True); shutil.rmtree(W+"/.golem",ignore_errors=True); os.makedirs(X); os.makedirs(F)
env={k:v for k,v in os.environ.items() if not k.startswith("GOLEM_POC")}; env["XDG_CACHE_HOME"]=X
class C:
    def __init__(s,b,flow):
        s.p=subprocess.Popen([f"{P}/bin31/golem-{b}","lsp"],cwd=W,env=dict(env,**({"GOLEM_POC_FLOW_CACHE":F,"GOLEM_POC_STAT":F+".stat"} if flow else {})),stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=open(D+"/sheet.err","ab")); s.n=0
        s.ask("initialize",dict(processId=None,rootUri="file://"+W,capabilities={})); s.put(dict(jsonrpc="2.0",method="initialized",params={}))
    def put(s,m): b=json.dumps(m).encode(); s.p.stdin.write(b"Content-Length: %d\r\n\r\n"%len(b)+b); s.p.stdin.flush()
    def ask(s,m,ps):
        s.n+=1; s.put(dict(jsonrpc="2.0",id=s.n,method=m,params=ps))
        while True:
            n=0
            while (l:=s.p.stdout.readline().strip()): n=int(l.split(b":")[1]) if l.startswith(b"Content-Length") else n
            r=json.loads(s.p.stdout.read(n))
            if "method" not in r and r.get("id")==s.n: return r
    def sheet(s,f,out):
        t=time.time(); os.path.exists(F+".stat") and os.remove(F+".stat")
        ps=dict(textDocument=dict(uri=f"file://{W}/{f}"),outputDir=out,approvedFonts=approved,pageValues=W+"/build/pdf/page-values.json"); r=s.ask("golem/sheetPdf",ps); k=r.get("result",{}).get("kind")
        if k!="built": return (str(r)[:300],),time.time()-t,[]
        hs=tuple(hashlib.sha256(open(f"{out}/{q}","rb").read()).hexdigest()[:10] for q in ("sheet.pdf","layout-map.json")); st=[re.sub(r" sealedUnits.*?cpu"," cpu",l.strip()) for l in open(F+".stat")] if os.path.exists(F+".stat") else []
        return hs,time.time()-t,st
def edit(c,f,v):
    s=open(f"{W}/{f}",encoding="utf8").read(); at=re.search(r"\n\n(?=[ぁ-んァ-ヶ一-龥][^\n]{10,}\n)",s).end(); t=s[:at]+"足した段落である。\n\n"+s[at:]
    c.put(dict(jsonrpc="2.0",method="textDocument/didOpen",params=dict(textDocument=dict(uri=f"file://{W}/{f}",languageId="golem",version=1,text=s)))); c.put(dict(jsonrpc="2.0",method="textDocument/didChange",params=dict(textDocument=dict(uri=f"file://{W}/{f}",version=2),contentChanges=[dict(text=t)])))
b=subprocess.run([f"{P}/bin31/golem-unit6","build","--target","pdf","--no-notices","--source-map"],cwd=W,env=dict(env,GOLEM_POC_FLOW_CACHE=F),capture_output=True); print("book",b.returncode,flush=True)
import glob
approved=[dict(path=os.path.relpath(p,W),face=0,sha256=hashlib.sha256(open(p,"rb").read()).hexdigest()) for p in glob.glob(W+"/fonts/*.[ot]t[fc]")]
fs=["chapters/02-basics.gm","chapters/05-style.gm","chapters/09-editor.gm","toc.gm"]
c={"base":C("base",False),"unit":C("unit6",True)}
for step in ("first","again","edited"):
    for f in fs:
        if step=="edited" and f=="toc.gm": continue
        if step=="edited": [edit(x,f,2) for x in c.values()]
        r={k:x.sheet(f,f"{D}/sheet-{k}") for k,x in c.items()}
        print("==",step,f,"SAME" if r["base"][0]==r["unit"][0] else "DIFFERENT",r["base"][0],{k:round(v[1],2) for k,v in r.items()},r["unit"][2][:2],flush=True)
[x.p.kill() for x in c.values()]; print("DONE")
