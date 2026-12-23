# 刑法175条から考える法哲学入門

『刑法175条から考える法哲学入門』は、わいせつ物頒布等の罪を定めた条文を一つだけ使い、法と倫理がどこで食い違うのかを考える、約 300 ページの読み物である。
古書店の店主が三冊の本を売ってよいかを考えながら、判例、害と道徳と不快、表現の自由、裁判官、摘発のしかた、刑罰、データをめぐる問題を順に読み、最後に別の条文を書く。
四六判の縦組みで、まえがき、凡例、目次、部と章の扉、脚注、コラム、表と図、付録、参考文献、索引、奥付と、カバーと表紙を持つ。

文章、図、カバーと表紙の意匠は、Anthropic の人工知能 Claude が作成した。
法律の助言ではない。
法令は 2026 年 12 月 23 日の時点のものである。

## 組み方

```sh
sh samples/law-philosophy/prepare-fonts.sh
cd samples/law-philosophy && golem build --target pdf
```

フォントは、マニュアルと同じものを `scripts/manual/fetch-fonts.sh` で、書名だけに使う Shippori Mincho ExtraBold を `prepare-fonts.sh` で取得する。

## カバーと表紙

カバーと表紙の図柄は、別の見本の本として組み、`golem cover` で表紙の寸法に合わせた PDF にする。

| ディレクトリ | 中身 |
| --- | --- |
| [cover/jacket](cover/jacket) | カバー。表の袖、表1、背、表4、裏の袖を一枚に並べる |
| [cover/case](cover/case) | カバーの下の表紙。表1、背、表4 を一枚に並べる |

```sh
cd samples/law-philosophy/cover/jacket
golem build --target pdf
golem cover jacket.json --output build/cover
```

表紙も同じ手順で、`cover/case` の `case.json` から作る。
背幅は、本文のページ数と、仮定した紙の厚さ 0.1 mm から求めている。
本文のページ数か紙を変えたら、JSON の `spine` と、`style.toml` の判型、背の位置を合わせて直す。

## ライセンス

文章、図、表、カバーと表紙の意匠は、[CC0 1.0 全世界](LICENSE) で公有に置く。
判決文、法令、他の人の著作から引用した部分と、フォントには、CC0 は及ばない。
