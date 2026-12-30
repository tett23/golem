#!/usr/bin/env python3
"""measure.py BIN BOOKDIR LABEL [--runs N] [--edit FILE] [--cold] [-- golem args]
Runs golem build on a book and prints one TSV line per run: CPU s, real s, instructions (1e9), max RSS MB."""
import os, re, shutil, subprocess, sys, tempfile
a = sys.argv[1:]
extra = a[a.index("--")+1:] if "--" in a else []
a = a[:a.index("--")] if "--" in a else a
binp, book, label = a[:3]
def opt(n, d=None): return a[a.index(n)+1] if n in a else d
runs = int(opt("--runs", 1)); edit = opt("--edit"); cold = "--cold" in a
cache = opt("--cache", "/private/tmp/claude-clones/ps-logs/xdg-" + os.path.basename(book))
for i in range(runs):
    if cold:
        shutil.rmtree(cache, ignore_errors=True)
        shutil.rmtree(os.path.join(book, ".golem"), ignore_errors=True)
    os.makedirs(cache, exist_ok=True)
    if edit:  # one character changed at the end of the file, as a save would do
        p = os.path.join(book, edit); t = open(p, encoding="utf8").read()
        m = re.search(r"\n計測の一行[^\n]*。\n$", t)
        t = t[:m.start()] if m else t.rstrip("\n") + "\n"
        n = "あいうえお"[(int(open(cache + ".n").read()) if os.path.exists(cache + ".n") else 0) % 5]
        open(cache + ".n", "w").write(str("あいうえお".index(n) + 1))
        open(p, "w", encoding="utf8").write(t.rstrip("\n") + "\n\n計測の一行" + n + "。\n")
    r = subprocess.run(["/usr/bin/time", "-l", binp, "build", "--target", "pdf", "--format", "json", "--no-notices", *extra],
                       cwd=book, env={**os.environ, "XDG_CACHE_HOME": cache}, capture_output=True, text=True)
    e = r.stderr
    g = lambda pat: float(re.search(pat, e).group(1))
    real, user, sy = g(r"([\d.]+) real"), g(r"([\d.]+) user"), g(r"([\d.]+) sys")
    print(f"{label}\t{r.returncode}\tcpu={user+sy:.2f}\treal={real:.2f}\tGinstr={g(r'(\d+)  instructions')/1e9:.1f}\tRSS={g(r'(\d+)  maximum')/1e6:.0f}\tload={os.getloadavg()[0]:.0f}", flush=True)
    if r.returncode: print(r.stdout[-600:], e[:600])
