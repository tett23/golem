"""bench.py MODE BOOK BIN... : one build each, in turn. MODE: sm | det | n1, n2, n4, ... (+RTS -N) | plain (no --source-map). Prints one TSV line per build."""
import hashlib, json, os, re, subprocess, sys
P = os.path.dirname(os.path.abspath(__file__))
mode, book, bins = sys.argv[1], sys.argv[2], sys.argv[3:]
d = {"manual": "manual", "kanikosen": "samples/kanikosen", "logic": "samples/math/logic", "green": "samples/green-inks"}[book]
d = os.path.join(P, "books", d)
for b in bins:
    cache = os.path.join(P, "xdg-" + b); os.makedirs(cache, exist_ok=True)
    args = ["build", "--target", "pdf", "--no-notices", "--source-map"]
    if mode.startswith("plain"): args.remove("--source-map")
    if mode == "det": args += ["--timings-detail", "--timings", os.path.join(P, f"det-{b}.json")]
    if re.fullmatch(r"(plain-)?n\d+", mode): args += ["+RTS", "-N" + mode.rsplit("n", 1)[1], "-RTS"]
    if mode == "det" and os.path.exists(f"{P}/det-{b}.json"): os.remove(f"{P}/det-{b}.json")
    r = subprocess.run(["/usr/bin/time", "-l", os.path.join(P, b), *args], cwd=d, env={**os.environ, "XDG_CACHE_HOME": cache}, capture_output=True, text=True)
    e = r.stderr; g = lambda p: float(re.search(p, e).group(1))
    out = os.path.join(d, "build/pdf")
    h = [f + ":" + hashlib.sha256(open(os.path.join(out, f), "rb").read()).hexdigest()[:12] for f in sorted(os.listdir(out)) if f.endswith((".pdf", ".json"))]
    print(mode, book, b, "exit=%d" % r.returncode, "load=%.1f" % os.getloadavg()[0], "real=%.2f" % g(r"([\d.]+) real"), "cpu=%.2f" % (g(r"([\d.]+) user") + g(r"([\d.]+) sys")), "G=%.2f" % (g(r"(\d+)  instructions") / 1e9), "rss=%.0f" % (g(r"(\d+)  maximum") / 1e6), *h, sep="\t", flush=True)
    if mode == "det":
        t = json.load(open(os.path.join(P, f"det-{b}.json")))
        def walk(x):
            if isinstance(x, dict):
                if "pdf.sourceMap" in x.values(): print("  ", "sourceMap elapsed=%.3f cpu=%.3f par=%s runpar=%s" % (x["elapsedNs"]/1e9, x["cpuNs"]/1e9, x["parallelism"], x["runnableParallelism"]), flush=True)
                for v in x.values(): walk(v)
            elif isinstance(x, list):
                for v in x: walk(v)
        walk(t)
    if r.returncode: print(r.stdout[-800:], e[:800])
