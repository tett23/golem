# 履歴書の見本

この見本は、A4 の二枚組の履歴書を四つ組む。
様式は JIS の様式と厚生労働省の様式の二つで、それぞれに写真の欄のあるものと無いものを置く。
欄の罫は [root ADR 0525](../../docs/adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md) のパスと線のスタイル、写真は [root ADR 0527](../../docs/adr/0527-images-as-the-content-of-frames.md) の画像のフレーム、一枚目と二枚目の切り替えは [root ADR 0530](../../docs/adr/0530-master-pages-from-manuscripts-and-based-on-masters.md) の `@master`、欄に入れる氏名や住所は [root ADR 0531](../../docs/adr/0531-content-variables-declared-by-set.md) の内容の変数で書く。
記入した人物、住所、学校、会社、資格はどれも架空のものであり、写真の欄の画像は見本と分かる人影の図である。

| ファイル | 様式 | 写真の欄 |
| --- | --- | --- |
| [jis-photo.gm](jis-photo.gm) | JIS | あり |
| [jis.gm](jis.gm) | JIS | なし |
| [mhlw-photo.gm](mhlw-photo.gm) | 厚生労働省 | あり |
| [mhlw.gm](mhlw.gm) | 厚生労働省 | なし |

リポジトリのルートで次を実行する。
`golem` には、このチェックアウトからビルドした実行ファイルを使う。
フォントは、`examples/driver/kanikosen/fonts/` の Noto Serif JP を `fonts/` に写して使い、Git には含めない。

```sh
sh samples/resumes/prepare-fonts.sh
cd samples/resumes
golem build --target pdf
```

PDF は `build/pdf/` に出て、四つの履歴書が二ページずつ、表の順に並ぶ。
各ファイルは `@page-break` で始まるので、履歴書ごとに新しいページから組む。
`scripts/determinism.sh` もこの見本を組み、出力のハッシュを `scripts/determinism/hashes.txt` と比べる。

様式の罫、見出しの文字、欄の名前は、`style.toml` のマスターページが置く。
`page-1` と `page-2` は四つに共通の部分であり、様式ごとのマスターページが `based-on` でそれを引き継いで、様式に固有の欄を足す。
原稿は、ファイルの先頭の `@master` で一枚目のマスターページを選び、学歴の見出しの後の `@master` で二枚目のマスターページを選ぶ。
学歴と職歴は原稿の本文であり、マスターフレーム `p1-body` と `p2-body` が表の行の高さで一行ずつ受け取る。
本文が一枚目の二十行を超えると、二枚目の表の続きに流れる。

学歴と職歴の行は、全角の数字と全角の空白で年と月の欄にそろえる。
年を四字、空白を一字、月を二字、空白を一字とし、その後に内容を書くと、罫の位置と字の位置が合う。
内容が欄の幅を超えて二行になると、次の行の年と月の欄に字が入るので、一行に収まる長さで書く。

二つの様式の違いは次のとおりである。

- JIS の様式は、一枚目に性別の欄を、二枚目に通勤時間、扶養家族数、配偶者、配偶者の扶養義務の欄を持つ。
- 厚生労働省の様式は、性別の欄を任意の記入とし、その注記を一枚目の下に置く。二枚目は、志望の動機の欄を全幅にし、通勤時間などの欄を持たない。見本では性別を記入していない。

この見本の目視の確かめは、まだ済んでいない。
[docs/roadmap.md](../../docs/roadmap.md) の「手で確かめる項目」に、メンテナーが PDF で確かめる点を挙げている。
