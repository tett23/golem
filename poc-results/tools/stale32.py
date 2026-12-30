"""stale32.py: from the kept units of the unchanged manual, one change each; the outputs of the kept units and of none are compared."""
src=open("/private/tmp/claude-clones/ps-logs/edits32.py").read(); exec(src[:src.index("phase = sys.argv")])
S=lambda a,b: (lambda: sub("style.toml",a,b))
app=lambda t: (lambda: open(f"{W}/style.toml","a").write("\n"+t+"\n"))
EDITS.update({
 "s-body-indent":S(r'(body\]\nfirst-line-indent = )"1zw"',r'\1"2zw"'), "s-bold-font":S(r'(styles.bold\]\nfont = )"heading"',r'\1"code"'),
 "s-code-color":S(r'(styles.code\]\n)color = "code"',r'\1size = "0.9zw"'), "s-caption":S(r'(styles.caption\]\nsize = )"11Q"',r'\1"10Q"'),
 "s-sidenote":S(r'(styles.sidenote\]\nsize = )"10Q"',r'\1"9Q"'), "s-heading3":S(r'(headings.3\]\n)',r'\1size = "14Q"\n'), "s-hanging":S("hanging-punctuation = true","hanging-punctuation = false"),
 "s-notemark":S(r'size = "0.65zw"','size = "0.7zw"'), "s-pitch":S(r'line-pitch = "22H"','line-pitch = "23H"'), "s-chars":S("characters = 32","characters = 31"),
 "s-newstyle":app('[paragraph-styles.example]\nsize = "10Q"'), "s-aki":app('[paragraph-styles.definition]\nindent = "3zw"'), "s-frame":S(r'height = "5mm"','height = "6mm"'),
 "s-hyphen":S("hanging-punctuation = true",'hanging-punctuation = true\nhyphenation-exceptions = { en = ["man-i-fest"] }'),
 "s-list":app('[lists]\nbullets = ["※"]'), "font-swap":lambda: shutil.copyfile(f"{W}/fonts/NotoSansJP-Bold.otf",f"{W}/fonts/NotoSansJP-Regular.otf"),
 "m-lang":lambda: sub("manifest.toml",r'language = "ja"','language = "en"'),
})
import collections
for c in (sys.argv[1:] or [k for k in EDITS if k[:2] in ("s-","m-","fo")]):
    n=sum(1 for _ in open(D+"/runs.tsv"))
    try:
        for m in ["base","nocarry"]: second(m,c)
    except (AssertionError,AttributeError,Exception) as e: print(c,"FAILED",repr(e)[:200]); print(open(f"{D}/diag-{c}-{m}.txt").read()[:300] if os.path.exists(f"{D}/diag-{c}-{m}.txt") else ""); continue
    r=[l.rstrip("\n").split("\t") for l in open(D+"/runs.tsv")][n:]; print("==",c,"SAME" if r[0][10]==r[1][10] else "DIFFERENT",r[0][3],flush=True)
