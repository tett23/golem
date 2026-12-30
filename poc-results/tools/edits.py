#!/usr/bin/env python3
"""edits.py BIN BOOK EDIT : one small change to a copy of BOOK, built warm after the unchanged book.
Prints instructions, times, how many pages of runs moved. EDIT: none char para frame columns grid"""
import sys, os, re, json, shutil, subprocess, hashlib
from collections import defaultdict
binp, book, edit = sys.argv[1:4]
P = "/private/tmp/claude-clones/ps-logs"; name = os.path.basename(book); w = f"{P}/edits/{name}-{edit}"
shutil.rmtree(w, ignore_errors=True); os.makedirs(P + "/edits", exist_ok=True)
subprocess.run(["cp", "-Rc", book, w], check=True)
cache = f"{P}/edits/xdg-{name}"
def rd(p): return open(f"{w}/{p}", encoding="utf8").read()
def wr(p, s): open(f"{w}/{p}", "w", encoding="utf8").write(s)
def sub(p, a, b):
    s = rd(p); assert re.search(a, s, re.M), f"{a} not in {p}"; wr(p, re.sub(a, b, s, count=1, flags=re.M))
def run():
    r = subprocess.run(["/usr/bin/time", "-l", binp, "build", "--target", "pdf", "--format", "json", "--no-notices", "--source-map"], cwd=w, env={**os.environ, "XDG_CACHE_HOME": cache}, capture_output=True, text=True)
    g = lambda q: float(re.search(q, r.stderr).group(1))
    if r.returncode: sys.exit(f"{name} {edit} failed: {(r.stdout + r.stderr)[:600]}")
    m = json.load(open(f"{w}/build/pdf/layout-map.json")); d = defaultdict(list)
    for x in m["runs"]: d[x["page"]].append((tuple(x["rect"]), x["role"]))
    h = hashlib.sha256()
    for q in sorted(os.listdir(f"{w}/build/pdf")):
        if q.endswith((".pdf", "layout-map.json", "pages.json")): h.update(open(f"{w}/build/pdf/{q}", "rb").read())
    global H; H = h.hexdigest()[:10]
    return g(r"(\d+)  instructions") / 1e9, g(r"([\d.]+) user") + g(r"([\d.]+) sys"), g(r"([\d.]+) real"), len(m["pages"]), d
E = {"manual": {"char": lambda: sub("chapters/02-basics.gm", r"^([ぁ-ん一-龥]{4})", r"\1々"),
  "para": lambda: sub("style.toml", r'(\[paragraph-styles.memo\]\nfont = "heading"\nsize = )"11Q"', r'\1"12Q"'),
  "frame": lambda: sub("style.toml", r'top = "22mm"', 'top = "21mm"'),
  "columns": lambda: sub("style.toml", r'^lines = 31', 'lines = 30')}}
E["manual"]["wrap"] = lambda: sub("chapters/01-first-book.gm", r"wrap=end width=9zw", "wrap=end width=10zw")
E["manual"]["side"] = lambda: sub("chapters/01-first-book.gm", r"wrap=end width=9zw", "wrap=start width=9zw")
E["golem-suite-slides"] = {"char": lambda: sub("slides.gm", r"^([ぁ-ん一-龥]{4})", r"\1々"),
  "para": lambda: sub("style.toml", r'^(first-line-indent = )"[^"]*"', r'\1"1zw"'),
  "frame": lambda: sub("style.toml", r'left = "24mm"', 'left = "25mm"'),
  "columns": lambda: sub("style.toml", r'^lines = 17', 'lines = 16')}
E["golem-suite-slides"]["move"] = lambda: sub("style.toml", r'(\[frames.bg-content\]\nx = )"0mm"', r'\1"1mm"')
E["golem-suite-slides"]["fit"] = lambda: sub("style.toml", r'(bg-content.svg"\nfit = )"fill-proportionally"', r'\1"fit-proportionally"')
base = run()
if edit != "none": E[name][edit]()
L = os.getloadavg()[0]; r = run(); ps = set(base[4]) | set(r[4])
moved = sum(base[4].get(p) != r[4].get(p) for p in ps)
print(f"{name}\t{edit}\tload={L:.0f}\tGinstr={base[0]:.1f}->{r[0]:.1f}\tcpu={r[1]:.1f}\treal={r[2]:.1f}\tpages={r[3]}\tmoved={moved}\t{H}", flush=True)
