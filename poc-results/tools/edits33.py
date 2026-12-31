#!/usr/bin/env python3
"""edits31.py PHASE [N]: the manual built by bin31/golem-base and bin31/golem-unit in turn.
Every second build starts from a copy of the same state: the files and the caches just after one build of the unchanged book.
modes: base (no kept units), carry (kept units, assumed.bin), nocarry (kept units, assumed.bin removed).
PHASE: snap (first builds, caches empty; the last ones are kept as the states), warmfirst (caches of XDG warm, no kept units),
main (none char addpara para), extra (figmove head tail delpara image), diag (every edit, once, without --no-notices)."""
import sys, os, re, shutil, subprocess, hashlib
P = "/private/tmp/claude-clones/ps-logs"; D = P + "/edits33"; BOOK = P + "/books20/manual"; W, X, F = D + "/manual", D + "/xdg", D + "/flow"
def rm(*ps): [shutil.rmtree(p, ignore_errors=True) for p in ps]
def cp(a, b): subprocess.run(["cp", "-Rcp", a, b], check=True)
def sub(p, a, b):
    p = f"{W}/{p}"; s = open(p, encoding="utf8").read(); t, n = re.subn(a, b, s, count=1, flags=re.M); assert n == 1 and s != t, p
    open(p, "w", encoding="utf8").write(t)
EDITS = {"image-short": lambda: subprocess.run(["sips","-c","180","357",f"{W}/images/new-project.png"],check=True,capture_output=True),
  "none": lambda: None,
  "char": lambda: sub("chapters/02-basics.gm", r"^([ぁ-ん一-龥]{4})", r"\1々"),
  "addpara": lambda: sub("chapters/02-basics.gm", r"^([ぁ-ん一-龥]{4}.*)$", r"足した段落である。\n\n\1"),
  "para": lambda: sub("style.toml", r'(\[paragraph-styles.memo\]\nfont = "heading"\nsize = )"11Q"', r'\1"12Q"'),
  "figmove": lambda: sub("chapters/01-first-book.gm", r"(^@label fig-new-project\n@figure .*\n  .*\n\n)((?:.+\n)+\n)", r"\2\1"),
  "head": lambda: sub("chapters/05-style.gm", r"(は、紙面の体裁)(を書くファイルです)", r"\1々\2"),
  "tail": lambda: sub("chapters/05-style.gm", r"(ブラウザーの組み方)(で組みます。\n)\Z", r"\1々\2"),
  "delpara": lambda: sub("chapters/02-basics.gm", r"\n\n[ぁ-ん一-龥]{4}(?:.+\n)+\n", "\n\n"),
  "image": lambda: shutil.copyfile(f"{W}/images/crop-marks.png", f"{W}/images/new-project.png")}
def run(mode, case, notices=False):
    env = {k: v for k, v in os.environ.items() if k != "GOLEM_POC_FLOW_CACHE"}; env["XDG_CACHE_HOME"] = X
    if mode != "base": env["GOLEM_POC_FLOW_CACHE"] = F; os.makedirs(F, exist_ok=True); os.environ.get('STAT') and env.update(GOLEM_POC_STAT=os.environ['STAT'])
    b = f"{P}/bin31/golem-{'base' if mode == 'base' else os.environ.get('UNIT','unit4')}"; load = os.getloadavg()[0]
    r = subprocess.run(["/usr/bin/time", "-l", b, "build", "--target", "pdf", "--format", "json", *([] if notices else ["--no-notices"]), "--source-map"], cwd=W, env=env, capture_output=True)
    e = r.stderr.decode(); g = lambda q: float(re.search(q, e).group(1)); o = f"{W}/build/pdf"
    h = lambda b: hashlib.sha256(b).hexdigest()[:10]
    hs = " ".join(f"{q}={h(open(f'{o}/{q}', 'rb').read())}" for q in sorted(os.listdir(o)) if os.path.isfile(f"{o}/{q}")) if os.path.isdir(o) else "NONE"
    err = e[:re.search(r"^\s+[\d.]+ real", e, re.M).start()]
    if os.environ.get('STAT'): print(open(os.environ['STAT']).read() if os.path.exists(os.environ['STAT']) else '', end=''); os.path.exists(os.environ['STAT']) and os.remove(os.environ['STAT'])
    flow = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(F) for f in fs) if mode != "base" else 0
    open(f"{D}/diag-{case}-{mode}{'-notices' if notices else ''}.txt", "wb").write(r.stdout + b"\n--stderr--\n" + err.encode())
    line = f"{case}\t{mode}\tnotices={int(notices)}\texit={r.returncode}\tload={load:.1f}\tGinstr={g(r'([0-9]+)  instructions')/1e9:.2f}\tcpu={g(r'([0-9.]+) user')+g(r'([0-9.]+) sys'):.2f}\treal={g(r'([0-9.]+) real'):.2f}\trss={g(r'([0-9]+)  maximum')/1e6:.0f}\tflowMB={flow/1e6:.2f}\tout={h(r.stdout)} err={h(err.encode())} {hs}"
    print(line, flush=True); open(f"{D}/runs.tsv", "a").write(line + "\n")
def second(mode, case, notices=False):
    s = f"{D}/snap-{'base' if mode == 'base' else 'unit'}"; rm(W, X, F)
    cp(s + "/manual", W); cp(s + "/xdg", X)
    if mode != "base":
        cp(s + "/flow", F)
        if mode == "nocarry": os.remove(F + "/assumed.bin")
    EDITS[case](); run(mode, case, notices)
phase = sys.argv[1]; n = int(sys.argv[2]) if len(sys.argv) > 2 else 3; modes = ["base", "nocarry", "carry"]
if phase == "snap":
    for i in range(n):
        for m in ["base", "unit"]:
            rm(W, X, F); cp(BOOK, W); os.makedirs(X); run(m, "first"); s = f"{D}/snap-{m}"; rm(s); os.makedirs(s)
            cp(W, s + "/manual"); cp(X, s + "/xdg"); m == "unit" and cp(F, s + "/flow")
elif phase == "warmfirst":
    for i in range(n):
        rm(W, X, F); cp(D + "/snap-unit/manual", W); cp(D + "/snap-unit/xdg", X); run("unit", "warmfirst")
else:
    for i in range(n):
        for c in {"none1": ["none"], "main": ["none", "char", "addpara", "para", "delpara", "image-short"], "extra": ["figmove", "head", "tail", "image"], "diag": list(EDITS)}[phase]:
            for m in modes: second(m, c, phase == "diag")
print("DONE")
