# ADR 0581: シェイピングとフォント処理に sofel を使う

Status: superseded [{"part":"実装すること の シェイピングに渡す言語の空文字の扱い","by":["docs/adr/0585-keep-shaping-language-independent-of-process-locale.md"],"kind":"replace"},{"part":"実装すること の ビルドと配布 の版","by":["docs/adr/0633-update-sofel-to-v1.0.0-rc4.md"],"kind":"replace"},{"part":"CI での arm 版 sofel のビルド共有","by":["docs/adr/0749-share-emet-sofel-builds-and-rebalance-ci-legs.md"],"kind":"supplement","note":"ASSET_SHA 未設定時は native-deps で 1 回ビルドし SHA256SUMS 検証付きで配布する"},{"part":"CI での sofel のビルドの共有","by":["docs/adr/0815-share-emet-and-sofel-with-every-job-that-builds-golem.md"],"kind":"supplement","note":"両方のアーキテクチャに広げる"}]

## 文脈

Golem は、シェイピングに HarfBuzz を使い、グリフの寸法や字形の取得に FreeType を使う。
sofel v1.0.0-rc1 がこれらの処理を C ABI で提供したので、Golem の呼び出し先を切り替える。

## 調査した事項

- [sofel v1.0.0-rc1](https://github.com/tett23/sofel/releases/tag/v1.0.0-rc1) は、macOS arm64、Linux x86_64、WASI の配布資材と SHA-256 一覧を公開している。公開タグはコミット `e07b6b9906` を指す。
- sofel の C ABI は native と WASI の静的ライブラリを作れる。ヘッダーとライブラリは同じ revision を使う。 [sofel rc1 のビルド手順](https://github.com/tett23/sofel/blob/v1.0.0-rc1/README.md#use-the-library)
- Golem の Haskell FFI には 24 件の C 関数の宣言がある。HarfBuzz と FreeType は同じ C ラッパーを通して呼ぶ。 [Haskell FFI](../../modules/golem-font/src/Golem/Font.hs) [C ラッパー](../../modules/golem-font/cbits/golem/golem_font.c)
- sofel のフォントハンドルは入力バイト列を借りる。シェイピングでは、計画、可変フォントの位置、スケールを明示する。FreeType と同じ単位のグリフ寸法を得る問い合わせと、sofel が確保したサブセットを解放する手段を備える。 [sofel rc1 の移行ガイド](https://github.com/tett23/sofel/blob/v1.0.0-rc1/docs/api.en.md#differences-from-harfbuzz-and-freetype)
- macOS arm64 の配布物は公開の SHA-256 一覧と一致した。同梱の C API で `tempest` の Source Serif を開いて `office` を組むと、四つのグリフを得た。先頭の送りは 548 フォント単位で、FreeType 相当のメトリクスの値と一致した。 [試したフォント](../../examples/driver/tempest/fonts/SourceSerifVariable-Roman.ttf)
- sofel は MIT ライセンスで、一部の実装には FreeType License と Unicode License の通知が付く。 [sofel rc1 の第三者の通知](https://github.com/tett23/sofel/blob/v1.0.0-rc1/THIRD_PARTY_NOTICES.md)

## 実装すること

### フォント処理

`golem-font` の内部 C ラッパーを sofel の公開 C ABI に移す。
既存の Haskell API、寸法の単位、エラーの返し方を維持する。
ラッパーが確保したフォントのバイト列は、それを借りる sofel のハンドルを解放するまで保持する。
sofel が確保するサブセットのバイト列などは、同じライブラリの解放関数で解放する。

シェイピング計画、文字方向、スクリプト、言語、OpenType の機能、可変フォントの位置を現在と同じ規則で渡す。
グリフの寸法、外接矩形、cmap の優先順位は、それぞれ従来の HarfBuzz または FreeType の呼び出しに対応する sofel の問い合わせを選ぶ。
CFF のメトリクスは、同じフォント、軸の値、グリフで呼び出し順序によらないようにする。
サブセットは PDF に必要なグリフと CID の対応を維持する。
フォントの実データと変換オプションを固定しても出力の差が残る場合は、発生するフォント、入力、出力差を記録し、その差が仕様に合うか確かめてから参照値を更新する。

### ビルドと配布

すべてのターゲットで sofel v1.0.0-rc1 の同じソースを使う。
ヘッダーは同じタグから取得し、静的ライブラリはタグの `Cargo.lock` と Rust ツールチェーン指定に沿って生成する。
配布済みの静的ライブラリを使う場合は、公開 SHA-256 とターゲットが一致するアーカイブを使う。
配布資材がないターゲットでは固定したソースからビルドし、Cabal には対象の静的ライブラリを渡す。
native、Wasm、配布用ビルドでシステムの HarfBuzz と FreeType にリンクしない。
旧ライブラリのビルド設定と WASI のために追加した設定は、他の利用箇所があるか調べて整理する。
配布のライセンス文書には sofel および sofel の使用部分に適用される第三者の通知を載せる。

この変更で、[root ADR 0002](0002-determinism.md) と [golem-font ADR 0001](../golem-font/adr/0001-shaping-and-metrics.md) の、HarfBuzz と FreeType の版を固定して同梱する決定を改める。

## 実装しないこと

実行時に HarfBuzz と FreeType に切り替える設定。
sofel への移行と関係のない組版規則や、フォントファイルの探索規則の変更。

## 不変条件

- I1: すべての出力ターゲットで、同じフォント処理は固定した同一 revision の sofel を使う。
- I2: Golem がフォントハンドルを使う間は、sofel が借りているデータを解放しない。
- I3: 同じフォント、文字列、書字方向、言語、OpenType の機能、軸の値でシェイピングを繰り返すと、同じグリフと配置を得る。
- I4: PDF に埋め込んだサブセットで、描画する CID とテキスト抽出の対応を維持する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| native と WASI に同じフォントと文字列を渡す | 同じグリフと配置を得る | I1, I3 |
| 同じフォントから複数の可変フォントの位置を交互に使う | 他の位置の設定や解放の影響を受けない | I2, I3 |
| CID キーの CFF を PDF に埋め込む | 描画とテキスト抽出の対応を維持する | I4 |

## 受けいれ条件

- A1: macOS arm64、Linux x86_64 と arm64、WASI で Golem をビルドし、既存のフォントテストと対象の組版検査が通る。
- A2: 和文縦組み、欧文横組み、可変フォントの PDF を、グリフ配置、改ページ、埋め込み、テキスト抽出で照合できる。
- A3: native と Wasm の配布物がシステムの HarfBuzz と FreeType に依存せず、同梱するライセンス文書を確かめられる。

## テスト設計

golem-font の既存テストに加え、可変フォントの位置、縦書き送りとベースライン、未収録グリフ、CID、サブセットを従来のビルドと照合する。
既存の PDF と Wasm の回帰検査を実行し、バイナリ比較が変わった場合は構造とテキスト抽出を比べる。
メトリクスの並行読み込み、不要になったフォントハンドルの破棄、出力バイト列の解放を確かめる。
配布物のリンク情報と第三者ライセンスの一覧を検査する。
変更前後を同じ CI 環境で計測し、既存の時間予算に収まることを確かめる。
テスト名には `root ADR 0581` と不変条件または受けいれ条件の番号を入れる。

## トレードオフ

Golem が直接呼ぶフォントライブラリは一つになる。
ソースからフォントライブラリを作る環境では、Cabal に加えて Rust のビルド環境が要る。
サブセットのバイト列が変わる場合は、同じグリフを描くか、別に確認する手間がかかる。

## 参考文献

- [sofel rc1 の移行ガイド](https://github.com/tett23/sofel/blob/v1.0.0-rc1/docs/api.en.md#differences-from-harfbuzz-and-freetype)
- [root ADR 0002](0002-determinism.md)
- [golem-font ADR 0001](../golem-font/adr/0001-shaping-and-metrics.md)
