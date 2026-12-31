import re,subprocess,ast
P="/private/tmp/claude-clones/ps-logs"; o=subprocess.run(["python3",P+"/mkbench.py"],capture_output=True,text=True).stdout.split("\n")
i=next(k for k,l in enumerate(o) if l.startswith("| 場合")); main="\n".join(o[i:i+8])
names={"s-body-indent":"本文の字下げ","s-bold-font":"太字の書体","s-code-color":"コードの文字の大きさ","s-caption":"キャプションの大きさ","s-sidenote":"傍注の大きさ","s-heading3":"見出し 3 の大きさ","s-hanging":"ぶら下げ","s-notemark":"注の印の大きさ","s-pitch":"行送り","s-chars":"行長","s-newstyle":"段落スタイル（例）の追加","s-aki":"段落スタイル（定義）の追加","s-frame":"枠の高さ","s-hyphen":"ハイフネーションの例外","s-list":"箇条書きの印","font-swap":"書体のファイルの中身","m-lang":"本の言語"}
miss="\n".join(re.sub(r"^\| (\S+) \|",lambda m:f"| {names[m[1]]} |",l) for l in o if re.match(r"\| (s-|font|m-)",l))
tw="\n".join(re.sub(r"^\| 0?(\d+)",r"| \1",l) for l in o if re.match(r"\| \d\d \|",l))
ctl=[(l.split(" [",1)[0],ast.literal_eval(l[l.index("["):])) for f in ("ctl1.log","ctl2.log") for l in open(f"{P}/edits33/{f}") if "[" in l]
nm={"magazine":"雑誌の見本","play":"戯曲の見本","tempest":"テンペスト","kanikosen":"蟹工船","logic":"数理論理学","golem-suite-slides":"スライド","law-philosophy":"刑法の法哲学","chemistry":"化学入門","manual":"マニュアル"}
rows=[]
for b,c in ctl:
    base,_,kept=[x[1] for x in c]; m=lambda v:(v[1]+v[2])/2; rows.append(f"| {nm[b]} | {base[0]:.1f} | {kept[0]:.1f} | {m(base):.1f} | {m(kept):.1f} | {(m(kept)/m(base)-1)*100:+.0f}% |")
open(P+"/ctl-table.txt","w").write("\n".join(rows))
open(P+"/2026-12-31-keep-composed-units.md","w").write(f"""# 組んだ単位をビルドの間に残す試作の計測（2026-12-31）

root ADR 0866（草案）の試作を、残した単位を使わない版と比べた。
結論として、マニュアルの二度目のビルドの命令数は約 5% 減り、出力はどの場合もバイト単位で一致した。
生データは [2026-12-31-keep-composed-units.tsv](2026-12-31-keep-composed-units.tsv) にある。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3。`cabal build exe:golem` でビルドした。
- 残した単位なし（`none`）: 枝 `poc/seven-base` の `e7a919198`
- 残した単位あり（`yes`）: 枝 `poc/unit-cache-3` の `09c78ba7d`
- 残した単位と引き継ぎあり（`yes+pages`）: 同じ版で、前のビルドで落ち着いたページ番号から周を始める。
- 書籍: ユーザーマニュアル（576 ページ、4,844 単位）
- コマンド: `golem build --target pdf --format json --no-notices --source-map` を `/usr/bin/time -l` の下で動かした。

二度目のビルドは、変えない原稿を一度組んだ直後の写しから毎回始めた。
三つの版を交互に動かした。
生データの `none` と `char` の四つめの `none` の行は、壊れたファイルと上限の確かめで動かしたもので、下の表には入れていない。
ほかの仕事が同じマシンで動いていて、各回の直前の 1 分の平均負荷は 8 から 33 だった。
このため、経過時間は参考にとどめる。
`c5b6490c7` は、実行ファイルを読めないときの扱いだけを `09c78ba7d` に足した版で、テストに使った。

## 二度目のビルド

各 3 回の中央値と範囲を示す。
命令数の G は 10 億である。

{main}

キャッシュが空の一度目のビルドは、なしが 217.5 G（217.2〜218.8）、ありが 225.6 G（221.8〜225.8）だった。
最大の常駐メモリは、一度目がなしで 2,887 MB、ありで 3,022 MB だった。
二度目は、どの版も 2,688〜3,105 MB の間だった（中央値）。

## 設定、書体、言語の変更

各 1 回である。
残したファイルが約 29 MB の行では、すべての単位が外れて書き直しになった。

| 変えたもの | なし（G） | あり（G） | 差 | 残したファイル（MB） |
| --- | ---: | ---: | ---: | ---: |
{miss}

## 編集を 20 回重ねたとき

文字の追加、段落の追加と削除、スタイルの変更、変更なしを決まった順に、章を変えながら 20 回重ねた。
版ごとに一つの原稿とキャッシュを使い続けた。

| 回 | なし（G） | あり（G） | 残したファイル（MB） |
| ---: | ---: | ---: | ---: |
{tw}

## ほかの本

同じ原稿を三回続けて組んだ。
一度目はキャッシュがすべて空で、二度目以降は 2 回の平均である。
この表の「あり」は `c5b6490c7` で測った。
この表の値は、生データのファイルには入っていない。

| 本 | 一度目 なし（G） | 一度目 あり（G） | 二度目以降 なし（G） | 二度目以降 あり（G） | 差 |
| --- | ---: | ---: | ---: | ---: | ---: |
"""+"\n".join(rows)+"""

生データの `book-` で始まる行は、三つのビルドがほかのキャッシュを共有し、残した単位なしを先に動かしているので、命令数を比べる値には使わない。
出力が一致するかを見るためだけに使った。

## 残した単位をもう一度組む確かめ

`GOLEM_POC_VERIFY` を付けて、記録に無い値を読むと止まる環境で、残す単位をすべてもう一度組んだ。
マニュアルと上の 8 冊の約 12,000 単位で、止まったものも、バイト列が変わったものも無かった。

## 出力

PDF、`layout-map.json`、`pages.json`、`page-values.json`、標準出力、標準エラー出力の SHA-256 は、同じ場合の中ですべて一致した。
終了コードも一致した。
""")
