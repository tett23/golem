# ADR 0633: sofel を v1.0.0-rc4 に上げる

Status: accepted-pending

## 文脈

Golem は、シェイピングとフォント処理に sofel v1.0.0-rc1 を使っている（[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)）。
[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) は「ビルドと配布」の節で、すべてのターゲットで rc1 の同じソースを使うと決めた。
その後、sofel は v1.0.0-rc2、rc3、rc4 を出した。
rc4 には、フォントを読むときの上限（命令の数、輪郭の点の数、OT-SVG の大きさなど）と、フォント処理の速さの改善が入っている。
版を上げるには、[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) の版の決定を変える必要がある。

## 調査した事項

sofel のリリースとソース（`ghq` で取得した `tett23/sofel`）を読んで確かめた。

- rc4 のタグはコミット `fd98015e8fb2399c91abb00666a9c2ee04f02b70` を指す（`git rev-parse v1.0.0-rc4^{commit}`）。
- rc4 のリリースには、rc1 と同じく、macOS arm64、Linux x86_64、WASI の配布資材と `SHA256SUMS` がある（`gh release view v1.0.0-rc4`）。`SHA256SUMS` の値は次のとおりである。
  - `sofel-v1.0.0-rc4-aarch64-apple-darwin.tar.gz`：`48d498129b62a5b59a68238f3dc78b183711461ffd0881e8659cee7873fc7e13`
  - `sofel-v1.0.0-rc4-x86_64-unknown-linux-gnu.tar.gz`：`dfabf7da5c06404718a08eba31de309698f39613128e6e021013b6161d8e248c`
  - `sofel-v1.0.0-rc4-wasm32-wasip1.tar.gz`：`1ab352f2da40b39892315c14ad3af25128baa21febfa99a97c71dab268f83ea5`
- rc1 から rc4 までの C のヘッダー（`crates/sofel-capi/include/sofel.h`）の差は、足した宣言だけである（`git diff v1.0.0-rc1 v1.0.0-rc4 -- crates/sofel-capi/include/sofel.h`）。
  - 足したのは、カラーの描画の作業領域（`sofel_color_scratch_t` とその作成、消去、破棄）、それを使う `sofel_render_color_glyph_with`、サブセットの印 `SOFEL_SUBSET_FLAGS_PDF_REQUIRED_TABLES` である。
  - 消した宣言と、引数を変えた宣言は無い。
- `rust-toolchain.toml` の版は 1.99 のままである。Golem の `scripts/fetch-sofel.sh` が使う Rust の版（1.99.1）と同じ系列である。
- `THIRD_PARTY_NOTICES.md` は rc1 から変わっていない（`git diff --stat`）。
- rc4 のリリースノートの「Security」の節は、Type 1 と CID の charstring の命令とサブルーチンの深さ、輪郭の点の数（65,535）、合成グリフの部品、TrueType のバイトコードの `LOOPCALL` と負の飛び先、OT-SVG の文書の大きさ（16 MiB）に、FreeType か HarfBuzz と同じ上限を設けたとしている。
- rc4 の `PDF_REQUIRED_TABLES` は、`glyf` を持つサブセットに、無い `cvt `、`prep`、`fpgm` を長さ 0 の表として足す印である。Golem の仕様は、この三つの表を持たないフォントに三つの表を足さないと定めている（[docs/specifications.md の PDF のフォントの節](../specifications.md)）。

## 実装すること

`scripts/fetch-sofel.sh` の版、コミット、配布資材の SHA-256、ソースの SHA-256 を rc4 のものにする。
ソースの SHA-256 は、`codeload.github.com` からコミット `fd98015e8fb2399c91abb00666a9c2ee04f02b70` の tarball を取って計算し、二度取って同じ値になることを確かめてから書く。
ビルドの手順、ターゲットの扱い、配布資材が無いターゲットでソースからビルドする扱いは、[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) のとおりとする。

Golem が呼ぶ sofel の関数と、渡す引数は変えない。
rc4 で足された `PDF_REQUIRED_TABLES` は使わない。
仕様が `cvt `、`prep`、`fpgm` を足さないと定めているからである。
`sofel_render_color_glyph_with` も、この ADR では使わない。

版を上げて出力が変わったときは、[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) の決まりのとおり、変わったフォント、入力、出力の差を記録し、その差が仕様に合うかを確かめてから参照値を更新する。
README.md の依存の表（sofel の行）の版を rc4 にする。仕様書とマニュアルに sofel の版を書いている箇所があれば、それも rc4 にする。

この ADR を採択したら、[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) のステータスに、「実装すること の ビルドと配布 の版」をこの ADR が置き換えた（`replace`）ことを記録する。

## 実装しないこと

- sofel の新しい関数（カラーの描画の作業領域、フォントの検証、`sofel info`）を Golem から使うこと。
- 数式のための MATH 表の関数を使うこと（数式組版の ADR で決める）。
- 配布資材の無いターゲットを増やすこと。

## 不変条件

なし。
この ADR は依存の版だけを決め、Golem の振る舞いを変えない。
振る舞いが変わらないことは、既存のテストと参照値で確かめる。

## 受けいれ条件

- A1: macOS arm64 と WASI で、`scripts/fetch-sofel.sh` が rc4 の配布資材を SHA-256 の照合を通して取り、Golem がビルドできる。
- A2: 既存のテストスイートが、参照値を変えずにすべて通る。参照値が変わったときは、上の決まりのとおり差を記録して確かめる。
- A3: Linux x86_64 と arm64 のビルドは CI で確かめる（ローカルでは動かせない）。

## テスト設計

- A1：`scripts/fetch-sofel.sh` と `scripts/fetch-sofel.sh --wasm` を動かし、`third_party/sofel/*/VERSION` が rc4 の版とコミットを持つことを確かめる。
- A2：ローカルで全スイートを一回ずつ動かす。失敗は再実行せずに調べる。
- A3：CI の結果で確かめる。

## トレードオフ

- rc4 の速さの改善と上限が入る。そのかわり、上限に当たるフォントは、rc1 では読めていても rc4 では読めなくなるおそれがある。上限は FreeType と HarfBuzz と同じなので、Golem が sofel に移る前に読めていたフォントの範囲は変わらないと見込む（推測）。
- rc のあいだは版を上げるたびに ADR が要る。sofel の v1.0.0 が出たら、版の上げ方の決まりを別に決めてよい。

## 参考文献

- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- sofel v1.0.0-rc2、rc3、rc4 のリリースノート：https://github.com/tett23/sofel/releases/tag/v1.0.0-rc4
- sofel rc4 の C のヘッダー：https://github.com/tett23/sofel/blob/fd98015e8fb2399c91abb00666a9c2ee04f02b70/crates/sofel-capi/include/sofel.h
