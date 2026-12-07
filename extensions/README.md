# extensions

このディレクトリは、顔文字、AA（文字で描いた絵）、絵文字の短縮名を組む Emet の関数を置く（[root ADR 0602](../docs/adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)、[root ADR 0603](../docs/adr/0603-move-sugar-syntax-into-emet-filters.md)）。
Golem は、これらを組み込みの命令にしない。
使う人が、必要なファイルをプロジェクトに写して取り込む。

## ファイル

| ファイル | 中身 |
| --- | --- |
| `kaomoji.emet` | 顔文字を一塊のインラインにする `kaomoji` |
| `aa.emet` | 本体の行を文字で描いた絵にする `aa` |
| `emoji.emet` | `:tada:` のような短縮名を絵文字に置き換える `emoji` |
| `emoji-names.emet` | `emoji` が引く短縮名と絵文字の表。`gen-emoji-names.sh` で作る |
| `gemoji-LICENSE` | 表の元にした gemoji の MIT のライセンス文 |
| `gen-emoji-names.sh` | gemoji の `db/emoji.json` から `emoji-names.emet` を作るスクリプト |

## 使い方

使うファイルを、プロジェクトの `functions/` に写す。
`emoji.emet` は `functions/emoji-names.emet` を `import` するので、二つを一緒に写す。
原稿では、使う関数を名前空間なしで取り込む。

```text
@import functions/kaomoji.emet { kaomoji }
@import functions/aa.emet { aa }
@import functions/emoji.emet { emoji }

[kaomoji: (´・ω・`)]
[kaomoji vertical=upright alt="喜ぶ顔": ヽ(°∀°)ノ]
[emoji: 完成しました :tada:]

@aa alt="こちらを見る猫"
:::
　　∧＿∧
　 （　´∀｀）
:::
```

`aa` は、本体の段落を強制改行で分けた行と、本体のコードブロックの行を、絵の行にする。
改行の様式の原稿では、本体の一行が一つの段落なので、一行が絵の一行になる。
空の行を残すときと、空行の様式の原稿では、本体をコードブロック（```）で書く。
各関数の引数と振る舞いは、仕様書の「[一塊のインラインと文字で描いた絵](../docs/specifications.md#一塊のインラインと文字で描いた絵)」の節にある。

## 短縮名の表を作り直す

表は、GitHub の [gemoji](https://github.com/github/gemoji) の `db/emoji.json` から作る。
今の表は、コミット fadaeaf1f1a9be82b321316a6c5502e43138b2f6 の `db/emoji.json` から作った。
作り直しには、`jq` と GitHub CLI（`gh`）を使う。

1. 使うコミットの `db/emoji.json` と `LICENSE` を取得する。

   ```sh
   commit=fadaeaf1f1a9be82b321316a6c5502e43138b2f6
   gh api -H "Accept: application/vnd.github.raw" "repos/github/gemoji/contents/db/emoji.json?ref=$commit" > /tmp/emoji.json
   gh api -H "Accept: application/vnd.github.raw" "repos/github/gemoji/contents/LICENSE?ref=$commit" > extensions/gemoji-LICENSE
   ```

2. コミットを変えたときは、`gen-emoji-names.sh` の `COMMIT` の値と、この文書のコミットを同じ値に直す。
3. 表を書き出す。

   ```sh
   sh extensions/gen-emoji-names.sh /tmp/emoji.json > extensions/emoji-names.emet
   ```

スクリプトは、別名に英小文字、数字、`_`、`+`、`-` のほかの字があるとき、同じ別名が二つあるとき、絵文字の文字列に `"` か `\` があるときに、標準エラー出力に理由を書いて、終了コード 1 で終わる。
