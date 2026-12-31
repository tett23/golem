"""more33.py PART...: chapters, warnings, broken files, the limit, twenty edits in a row, the galley, the sheets of the language server."""
src=open("/private/tmp/claude-clones/ps-logs/edits33.py").read(); exec(src[:src.index("phase = sys.argv")])
import json, time, random
def last(): return open(D+"/runs.tsv").readlines()[-1].rstrip("\n").split("\t")
def g(r): return r[5].split("=")[1]
def flow(): return sorted(glob.glob(F+"/flow/*"))
import glob
def verdict(name, rs): print("==",name,"SAME" if len({r[10] for r in rs})==1 else "DIFFERENT",[r[3] for r in rs],[g(r) for r in rs],[r[9] for r in rs],flush=True)
def mf(f): p=W+"/manifest.toml"; s=open(p,encoding="utf8").read(); t=f(s); assert s!=t; open(p,"w",encoding="utf8").write(t)
def addchap():
    open(W+"/chapters/00-added.gm","w",encoding="utf8").write("# 足した章\n\n足した段落である。\n\n- 一つ\n- 二つ\n\n1. 三つ\n2. 四つ\n\n足した段落の二つ目である。\n")
    mf(lambda s: s.replace('[[chapters]]\nfile = "chapters/02-basics.gm"','[[chapters]]\nfile = "chapters/00-added.gm"\n\n[[chapters]]\nfile = "chapters/02-basics.gm"'))
def swap(): mf(lambda s: s.replace("chapters/03-markup.gm","@@").replace("chapters/07-check.gm","chapters/03-markup.gm").replace("@@","chapters/07-check.gm"))
def dropchap(): mf(lambda s: re.sub(r'\[\[chapters\]\]\nfile = "chapters/08-git-ci.gm"\n\n',"",s))
EDITS.update(addchap=addchap,swap=swap,dropchap=dropchap)
def wide():
    p=W+"/chapters/02-basics.gm"; s=open(p,encoding="utf8").read(); at=s.index("\n\n",200)+2
    open(p,"w",encoding="utf8").write(s[:at]+"`"+"A"*90+"` と、[[長い]{なががががががががががが}]である。\n\n"+"W"*120+"\n\n"+s[at:])
def narrow(): sub("style.toml","characters = 32","characters = 9")
EDITS.update(wide=wide,narrow=narrow)
def chapters():
    for c in ["addchap","swap","dropchap"]:
        rs=[]
        for m in ["base","nocarry"]: second(m,c); rs.append(last())
        verdict(c,rs)
def nar(n): return lambda: sub("style.toml","characters = 32",f"characters = {n}")
EDITS.update(narrow24=nar(24),narrow18=nar(18))
def loose(): sub("chapters/02-basics.gm", r"^([ぁ-ん一-龥]{4}.*)$", r"`"+"A"*90+r"`である。\n\n"+"W"*120+r"\n\n@table\n| "+"X"*80+" | "+"Y"*80+r" |\n| --- | --- |\n| a | b |\n\n\\1")
EDITS.update(loose=loose)
def loose2(): sub("chapters/02-basics.gm", r"^([ぁ-ん一-龥]{4}.*)$", r"`"+"A"*90+r"`である。\n\n"+"W"*120+r"\n\n\1")
EDITS.update(loose=loose2)
def dropped():
    rs=[]
    for m in ["base","nocarry"]:
        s=f"{D}/snap-{'base' if m=='base' else 'unit'}"; rm(W,X,F); cp(s+"/manual",W); cp(s+"/xdg",X); m=="base" or (cp(s+"/flow",F),os.remove(F+"/assumed.bin")); addchap(); run(m,"dropped-before"); os.path.exists(F+"/assumed.bin") and os.remove(F+"/assumed.bin")
        shutil.copyfile(s+"/manual/manifest.toml",W+"/manifest.toml"); os.remove(W+"/chapters/00-added.gm"); run(m,"dropped"); rs.append(last())
    verdict("dropped",rs)
def warnings():
    for c in ["loose","narrow24","narrow18"]:
        rs=[]; second("base",c,True); rs.append(last()); second("nocarry",c,True); rs.append(last())
        os.path.exists(F+"/assumed.bin") and os.remove(F+"/assumed.bin"); run("nocarry",c,True); rs.append(last()); verdict("warnings-"+c,rs)
        t=open(f"{D}/diag-{c}-nocarry-notices.txt").read(); print("  codes",{k:t.count(k) for k in sorted(set(re.findall(r"G\d{5}",t)))},flush=True)
def broken():
    def each(f): return lambda: [f(p) for p in flow()]
    def cut(p): b=open(p,"rb").read(); open(p,"wb").write(b[:-1])
    def bit(p): b=bytearray(open(p,"rb").read()); b[len(b)//2]^=1; open(p,"wb").write(b)
    def headbit(p): b=bytearray(open(p,"rb").read()); b[12]^=1; open(p,"wb").write(b)
    kinds=dict(empty=lambda p:open(p,"wb").close(),cut=cut,bit=bit,form=headbit,short=lambda p:open(p,"wb").write(b"golem units 1\nabc"),noise=lambda p:open(p,"wb").write(random.Random(1).randbytes(50000)),directory=lambda p:(os.remove(p),os.mkdir(p)),unreadable=lambda p:os.chmod(p,0))
    second("base","none"); b=last()
    for k,f in kinds.items():
        EDITS["broken-"+k]=each(f); second("nocarry","broken-"+k); r=last(); left=len(flow()); os.remove(F+"/assumed.bin"); run("nocarry","broken-"+k+"-again"); r2=last(); verdict("broken-"+k,[b,r,r2]); print("  files",left,flush=True)
    EDITS["locked"]=lambda: os.chmod(F+"/flow",0o500); second("nocarry","locked"); os.chmod(F+"/flow",0o700); verdict("locked-directory",[b,last()])
def limit():
    s=lambda: sum(os.path.getsize(p) for p in flow())
    def fill():
        for i in range(10): p=f"{F}/flow/0000-{i}.units"; open(p,"wb").write(bytes(6_000_000)); os.utime(p,(1e9+i,1e9+i))
        print("  before",s(),flush=True)
    EDITS["fill"]=lambda:(EDITS["char"](),fill()); second("base","char"); b=last(); second("nocarry","fill"); r=last(); verdict("limit",[b,r]); print("  after",s(),len([p for p in flow() if "/0000-" in p]),"old files left",flush=True)
def twenty():
    A=D+"/two"; rm(A); rs={}
    chs=["01-first-book","02-basics","03-markup","04-manifest","05-style","06-output","07-check"]
    rnd=random.Random(7)
    def para(i):
        c=rnd.choice(chs); p=f"{W}/chapters/{c}.gm"; s=open(p,encoding="utf8").read(); ms=list(re.finditer(r"\n\n(?=[ぁ-んァ-ヶ一-龥][^\n]{10,}\n)",s)); m=ms[rnd.randrange(len(ms))]; return c,p,s,m.end()
    def edit(i,state):
        rnd.seed(1000+i); kind=["char","add","char","delete","style","char","add","same"][i%8]
        c,p,s,at=para(i)
        if kind=="char": t=s[:at]+"々"+s[at:]
        elif kind=="add": t=s[:at]+f"足した段落の{i}である。\n\n"+s[at:]
        elif kind=="delete":
            j=s.find("足した段落の"); t=s if j<0 else s[:j]+s[s.index("\n\n",j)+2:]
            if j<0:
                for q in sorted(glob.glob(W+"/chapters/*.gm")):
                    u=open(q,encoding="utf8").read(); j=u.find("足した段落の")
                    if j>=0: p,t=q,u[:j]+u[u.index("\n\n",j)+2:]; break
        elif kind=="style": sub("style.toml",r'(\[paragraph-styles.memo\]\nfont = "heading"\nsize = )"1[0-9]Q"',lambda m:m.group(1)+f'"{[12,10,11][i//8]}Q"'); return kind
        else: return kind
        open(p,"w",encoding="utf8").write(t); return kind+" "+c
    for m in ["base","unit"]:
        s=f"{D}/snap-{m}"; os.makedirs(f"{A}/{m}"); cp(s+"/manual",f"{A}/{m}/manual"); cp(s+"/xdg",f"{A}/{m}/xdg"); m=="unit" and cp(s+"/flow",f"{A}/{m}/flow")
    for i in range(1,21):
        out=[]
        for m,mode in [("base","base"),("unit","nocarry")]:
            rm(W,X,F); os.rename(f"{A}/{m}/manual",W); os.rename(f"{A}/{m}/xdg",X)
            if m=="unit": os.rename(f"{A}/{m}/flow",F); os.path.exists(F+"/assumed.bin") and os.remove(F+"/assumed.bin")
            k=edit(i,None); run(mode,f"twenty-{i:02d}"); out.append(last()); n=len(flow()) if m=="unit" else 0
            os.rename(W,f"{A}/{m}/manual"); os.rename(X,f"{A}/{m}/xdg"); m=="unit" and os.rename(F,f"{A}/{m}/flow")
        verdict(f"twenty {i} {k} files={n}",out)
def galley():
    def go(name,unit):
        env={k:v for k,v in os.environ.items() if not k.startswith("GOLEM_POC")}; env["XDG_CACHE_HOME"]=X
        r=subprocess.run(["/usr/bin/time","-l",f"{P}/bin31/golem-{unit}","build","--galley"],cwd=W,env=env,capture_output=True); e=r.stderr.decode(); at=re.search(r"^\s+[\d.]+ real",e,re.M).start()
        hs={os.path.relpath(p,W):hashlib.sha256(open(p,"rb").read()).hexdigest()[:10] for p in sorted(glob.glob(W+"/build/**/*",recursive=True)) if os.path.isfile(p)}
        G=float(re.search(r"([0-9]+)  instructions",e).group(1))/1e9; fl=glob.glob(W+"/.golem/**/*.units",recursive=True)
        print(" ",name,"exit",r.returncode,f"{G:.1f}G",len(fl),f"{sum(map(os.path.getsize,fl))/1e6:.1f}MB",hs,hashlib.sha256(r.stdout+e[:at].encode()).hexdigest()[:10],(e[:300] if r.returncode else ""),flush=True); return hs,r.returncode,r.stdout,e[:at]
    def fresh(): rm(W); cp(BOOK,W); rm(W+"/build",W+"/.golem"); rm(X); os.makedirs(X)
    fresh(); a=go("base first","base"); EDITS["addpara"](); rm(W+"/.golem",W+"/build"); b=go("base edited, no cache","base")
    fresh(); c=go("unit first","unit6"); rm(W+"/build"); d=go("unit again","unit6"); EDITS["addpara"](); rm(W+"/build"); e=go("unit edited","unit6")
    print("== galley same", "SAME" if a==c==d else "DIFFERENT", "edited", "SAME" if b==e else "DIFFERENT",flush=True)
for p in sys.argv[1:]: print("#",p,flush=True); globals()[p]()
print("DONE")
