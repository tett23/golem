# ADR 0620: 頼んだ形式を書かずに終わったら、エラーにする

Status: accepted-pending

## 文脈

2026-12-08 に、`golem build --target pdf-screen` が終了コード 0 で終わったのに、`build/pdf-screen/` が空だったことが一度あった。
同じビルドを 40 回動かしても、再現しなかった。
原因は分からないが、利用者は終了コード 0 を見て、PDF ができたと思う。

仕様書は、書き手の入力と違う出力を黙って作らないと決めている（`docs/specifications.md` の「入力が仕様に反するとき」の段落）。
また、終了コードは、成功が 0、diagnostic によるエラーが 1 であると決めている（`docs/specifications.md` の「diagnostics と終了コード」の節）。
しかし、頼んだ形式を書かずに、エラーも出さずに終わることを禁じる決まりは、ADR にも仕様書にも無い。

この ADR は、頼んだ形式を書かなかったビルドが、必ずエラーで終わるようにする。

## 調査した事項

`golem build` の終了コードは、エラーの diagnostic の有無だけで決まる（[BuildCommand.hs#L20-L23](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-cli/shared/Golem/Cli/BuildCommand.hs#L20-L23)）。
書いた形式を確かめてから終了コードを決める処理は無い。

golem-driver の `buildCore` には、形式を書かずに戻る経路がいくつもある（[Driver.hs#L606-L662](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L606-L662)、[Driver.hs#L1320-L1327](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L1320-L1327)）。
コードを読んで、経路を三つに分けた。

- 頼んでいない形式を書かない経路。`pdf` と一緒に頼んだ `pdf-screen` は `pdf` の書き出しが書くので、`pdf-screen` の経路では何もしない。`--check` と、メモリーの中だけで組む `golem preflight` も書かない。
- エラーの diagnostic を伴って書かない経路。形式ごとのエラー、リストの番号のエラー、出力先が安全でないとき、などである。これらは終了コード 1 になる。
- 書かない理由の diagnostic がエラーであることを、型で保証していない経路。
  - `pdf-screen` を止める `screenStops`（[Driver.hs#L576](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L576)）は、`writable` で `pdf-screen` を外すのに、報告の列（[Driver.hs#L661](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L661)）に入っていない。今は、同じ検査の上位集合である `marksDiags` が報告されるので、実際には通らないと読める。
  - Markdown は、`webDiags` があると出力のディレクトリを空にして、diagnostic を返さない（[Driver.hs#L1323](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L1323)）。`webDiags` は別の箇所でまとめて報告されるが、その中にエラーがあることは型で決まらない。
  - PDF の描画の `Left ds` は、`ds` がエラーを含むことを型で保証していない。今のコードの `Left` は、どれもエラーの diagnostic を返す。
  - フォントの承認の経路で、`webWritable` が頼んだ形式と違うときは、何も書かずに `listDiags` だけを返す（[Driver.hs#L655-L656](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L655-L656)）。
  - フォントの承認の経路で、PDF が何も書かずエラーも無いときは、ほかの形式を書かずに戻る（[Driver.hs#L1359](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L1359)）。
  - `pdf-screen` を頼んだのに、組んだ結果に画面用の PDF（`screenOutput`）が無いときは、黙って書かない（[Driver.hs#L1828-L1834](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L1828-L1834)）。
  - PDF を止めるかどうかは、プロファイルで重大度を変えた diagnostic と `pdfSidenoteIndents` の diagnostic で決め、止めるときは前の出力のディレクトリを空にする（[Driver.hs#L1808-L1810](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-driver/src/Golem/Driver.hs#L1808-L1810)）。
    `pdfSidenoteIndents` の diagnostic は、この経路では返さず、`buildCore` が別に報告するとコメントに書かれている。
    止めた判定と報告した diagnostics の重大度が食い違えば、空のディレクトリが残り終了コード 0 になりうるが、食い違う入力は見つけていない。

2026-12-08 の症状（空のディレクトリが残り、終了コード 0）になる入力は、上の経路からは見つけられなかった。
型で保証していない経路のどれかを通った可能性は残るので、症状の原因は分からないままである。

## 実装すること

- golem-driver の `buildCore` の最後で、頼んだ形式ごとに、出力を一つでも書いたかを確かめる。
  エラーの diagnostic が一つも無く、`--check` でもメモリーの中だけで組むのでもないのに、頼んだ形式の出力が一つも無いとき、新しいエラー G08136 を出す。
  出力があるかは、出力の根（ふつうはプロジェクトの根、フォントの承認の経路では承認の待ち場所 `approvalStage`）の下の、その形式の出力のディレクトリ（`targetOutputDir`）の下に、`brWritten` のファイルがあるかで決める。
  フォントの承認の経路でも、同じく確かめる。
  - メッセージ: `頼んだ形式 <形式> の出力を書きませんでした`
  - 位置: マニフェスト
  - 重大度: エラー。終了コードは 1 になる。
  - `pdf` と一緒に頼んだ `pdf-screen` は、`build/pdf-screen/` に PDF があれば書いたものとする。
- `screenStops` を、`pdf-screen` を外したときの報告の列に足す。
  `marksDiags` と重なる diagnostic は、今の `nub` のとおり一つにまとめる。
- `docs/diagnostics.md` に G08136 を足し、`docs/specifications.md` の「diagnostics と終了コード」の節に、頼んだ形式を書かなかったら G08136 で終わることを書く。
  埋め込みの文書（`sh scripts/gen-embedded.sh`）も作り直す。

## 実装しないこと

- 2026-12-08 の症状の原因を突き止めること。
  再現しないので、原因を探す代わりに、同じ症状が起きたら G08136 で止まるようにする。
- 書いたファイルの中身（PDF が壊れていないか）を確かめること。
  G08136 は、出力があるかだけを見る。

## 不変条件

次の三つは、どれも `--check` でなく、メモリーの中だけで組むのでもないビルドについての性質である。
出力があるとは、上の「実装すること」の決め方で、その形式の出力のディレクトリの下に `brWritten` のファイルが一つ以上あることをいう。

- I1: ビルドがエラーの diagnostic を一つも出さないとき、頼んだ形式のどれにも出力がある。
- I2: 出力の無い形式があり、G08136 のほかにエラーが無いとき、G08136 は出力の無い形式ごとにちょうど一つ出て、終了コードは 1 になる。
- I3: 出力の無い形式があるビルドの diagnostics には、エラーが一つ以上ある。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `--target pdf-screen` だけを頼んだ、正しいプロジェクト | `build/pdf-screen/` に PDF、G08136 は出ない | I1 |
| `--target pdf --target pdf-screen` | 両方に PDF、G08136 は出ない | I1 |
| G08136 を決める関数に、頼んだ形式が一つで、書いたファイルが空で、エラーの無い入力を渡す | G08136 が一つ | I2, I3 |
| 同じ関数に、頼んだ形式が二つで、一つだけ書いた入力を渡す | 書かなかった形式の G08136 が一つ | I2, I3 |
| 同じ関数に、書いたファイルが空で、エラーのある入力を渡す | G08136 は出ない | I3 |
| Markdown の書き出しが `webDiags` で止まるプロジェクト | 止めた理由のエラーが diagnostics にある | I3 |
| `--check` | 何も書かず、G08136 は出ない | 対象外 |
| エラーのある原稿 | 何も書かず、元のエラーが出て、G08136 は出ない | I2, I3 |

## 受けいれ条件

なし。
I1 から I3 は自動のテストで確かめる。

## テスト設計

テスト名は `root ADR 0620` と、確かめる不変条件の番号で始める。

- I1: golem-driver のテストで、形式ごとに一つの見本を組み、`brWritten` を確かめる。
- I2、I3: 書き出しを差し替える口を src に足すことはしない（[root ADR 0495](0495-no-src-code-only-for-tests.md)）。
  G08136 を決める関数（頼んだ形式、書いたファイル、diagnostics から、足す diagnostic を返す純粋な関数）を製品の経路に置いて公開し、golem-driver のテストから直に呼ぶ。
  境界の表の、何も書かないビルドの行は、この関数に、書いたファイルが無い入力を渡して確かめる。
- Markdown の `webDiags` の行は、G08127 になるプロジェクトを Markdown で組んで確かめる。

## トレードオフ

G08136 は、原因の分からない失敗を、原因を言わないエラーにする。
利用者は G08136 だけでは直し方が分からない。
その代わりに、出力ができていないのに成功として終わることは無くなり、CI がそのビルドを失敗として扱う。

## 参考文献

- `docs/specifications.md` の「入力が仕様に反するとき」の段落と、「diagnostics と終了コード」の節
- [root ADR 0431](0431-plain-pdf-1-7-target.md)
- [root ADR 0495](0495-no-src-code-only-for-tests.md)
