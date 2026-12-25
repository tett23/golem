# 安定から考える化学入門

『安定から考える化学入門』は、「安定」という一つの言葉を追いかけて、原子から超重元素までを読む、約 300 ページの化学の入門書である。
電子の雲、腕の本数、ルイス式、分子の形、焦げつかないフライパン、たんぱく質を順に取り上げ、魔法数を経て、安定の島を探す研究までを扱う。
A5 判の横組み、二色刷りで、章ごとの問いと答え、元素の表、軌道の図鑑、核図表、年表、用語、参考文献、索引を持つ。

およそ 130 点の図は、すべて Golem の中で描いている。
電子の雲とルイス式は Emet の関数で、エネルギーの曲線、分子の模型、核図表は TikZ の記法で書いた。
外の画像は使っていない。

文章と図は、Anthropic の人工知能 Claude が作成した。
健康や調理の助言ではない。
研究の現状は 2026 年 12 月 25 日の時点のものである。

## 組み方

```sh
sh samples/chemistry/prepare-fonts.sh
cd samples/chemistry && golem build --target pdf
```

フォントは、マニュアルと同じものを `scripts/manual/fetch-fonts.sh` で取得する。
数式の STIX Two Math は、`samples/math/fonts/` から写す。

## 図とデータ

| 場所 | 中身 |
| --- | --- |
| [functions](functions) | 電子の雲、ルイス式、章の扉の図を描く Emet の関数 |
| [data](data) | 元素、原子核、結合エネルギーの表 |
| [tools/figures.py](tools/figures.py) | 章の図の TikZ を、データと式から書き出す |
| [tools/appendices.py](tools/appendices.py) | 付録 A から C を書き出す |
| [tools/nuclides.py](tools/nuclides.py) | AME2020 と NUBASE2020 の配布ファイルから `data/nuclides.tsv` を作る |

付録 A から C は、データを直した後に `python3 tools/appendices.py` で作りなおす。

## ライセンス

この見本の文章、図、プログラムは、[CC0 1.0](LICENSE) で公開する。
[data](data) の数値は、NIST Atomic Spectra Database、IUPAC の標準原子量、AME2020、NUBASE2020 による。
