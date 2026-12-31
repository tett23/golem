"""mkbench.py: the record of the measurements (md and tsv) and the numbers of the draft, from edits33/runs.tsv."""
import collections,statistics as st,re,sys
P="/private/tmp/claude-clones/ps-logs"
num=lambda r,k:float(next(x for x in r if x.startswith(k+"=")).split("=")[1])
rows=[l.rstrip("\n").split("\t") for l in open(P+"/edits33/runs.tsv")]
g=collections.defaultdict(list); o=collections.defaultdict(set)
for r in rows: g[r[0],r[1]].append(r); o[r[0]].add((r[3],r[10]))
with open(P+"/2026-12-31-keep-composed-units.tsv","w") as f:
    f.write("case\tkept_units\texit\tload_before\tinstructions_g\tcpu_s\treal_s\tmax_rss_mb\tkept_mb\toutputs\n")
    name={"base":"none","nocarry":"yes","carry":"yes+pages","unit":"yes"}
    for r in rows: f.write("\t".join([r[0],name[r[1]],r[3][5:],*[r[i].split("=")[1] for i in (4,5,6,7,8,9)],re.sub(r"urn-uuid-[^=]*\.pdf","book.pdf",r[10])])+"\n")
for k in [("none","base"),("char","base")]: g[k]=g[k][:3]  # those after are of the broken files and of the limit
med=lambda c,m:st.median(num(r,"Ginstr") for r in g[c,m]); rng=lambda c,m:(min(num(r,"Ginstr") for r in g[c,m]),max(num(r,"Ginstr") for r in g[c,m]))
real=lambda c,m:st.median(num(r,"real") for r in g[c,m])
def row(n,c,ms):
    b=med(c,"base"); return f"| {n} | "+" | ".join(f"{med(c,m):.1f}"+("" if m=="base" else f"（{med(c,m)/b*100:.0f}%）") for m in ms)+" |"
main=[("同じ原稿","none"),("1 文字を足す","char"),("段落を一つ足す","addpara"),("段落を一つ消す","delpara"),("段落スタイル一つの文字の大きさを変える","para"),("画像の高さを変える","image-short")]
print("NOT THE SAME",[c for c,s in o.items() if len(s)>1])
print("| 二度目のビルド | 残した単位なし | 残した単位あり、引き継ぎなし（本 ADR） | 残した単位と引き継ぎあり |\n| --- | ---: | ---: | ---: |"); [print(row(n,c,["base","nocarry","carry"])) for n,c in main]
print("| 場合 | なし（G） | 範囲 | あり（G） | 範囲 | 引き継ぎも（G） | 範囲 | 経過時間 なし／あり／引き継ぎも（秒） |\n| --- | ---: | --- | ---: | --- | ---: | --- | --- |")
for n,c in main: print(f"| {n} | "+" | ".join(f"{med(c,m):.1f} | {rng(c,m)[0]:.1f}〜{rng(c,m)[1]:.1f}" for m in ("base","nocarry","carry"))+" | "+"／".join(f"{real(c,m):.1f}" for m in ("base","nocarry","carry"))+" |")
print("first",med("first","base"),med("first","unit"),med("first","unit")/med("first","base"),"warm",med("warmfirst","unit") if ("warmfirst","unit") in g else "")
miss=[]; 
for c in [c for (c,m) in g if m=="nocarry" and re.match("s-|font|m-",c)]:
    d=(med(c,"nocarry")/med(c,"base")-1)*100; miss.append((c,d)); print(f"| {c} | {med(c,'base'):.1f} | {med(c,'nocarry'):.1f} | {d:+.1f}% | {num(g[c,'nocarry'][-1],'flowMB'):.1f} |")
print("miss",sorted(miss,key=lambda x:x[1]))
for (c,m) in list(g):
    if c.startswith("twenty") and m=="base": print(f"| {c[7:]} | {med(c,'base'):.1f} | {med(c,'nocarry'):.1f} | {num(g[c,'nocarry'][-1],'flowMB'):.1f} |")
    if c.startswith("book") and m=="base": print("BOOK",c,[f"{num(r,'Ginstr'):.1f}" for r in g[c,'base']+g[c,'nocarry']],[r[3] for r in g[c,'base']+g[c,'nocarry']])
