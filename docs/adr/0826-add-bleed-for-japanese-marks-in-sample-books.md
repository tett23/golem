# ADR 0826: 配布するサンプルに日本式トンボ用の塗り足しを設ける

Status: accepted-pending

## 文脈

配布するサンプルの PDF は、[root ADR 0825](0825-build-release-sample-pdfs-with-prod-profile.md) に従って本番プロファイルで組む。
サンプルの原稿を入稿向けに試し組みするときは、日本式のトンボを選べる必要がある。
日本式のトンボは仕上がりの線と塗り足しの線で幅を示すため、Golem は塗り足しがゼロなら G07002 を出す（[golem-pdf ADR 0010](../golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)、[root ADR 0332](0332-positive-bleed-in-japanese-crop-mark-message.md)）。

## 調査した事項

公開対象の 25 冊を `golem build --target pdf --profile prod --marks japanese` で組んだ。
`[page].bleed` のない 22 冊で G07002 が出た。
残る 3 冊には `bleed = "3mm"` が設定されていた。

## 実装すること

公開対象のうち塗り足しを指定していない 22 冊の `style.toml` に、`[page]` の `bleed = "3mm"` を足す。
既存の設定値を引き継ぎ、仕上がり判型と原稿を維持する。
配布スクリプトは既存のトンボ指定で組み、日本式のトンボはコマンドで選べるようにする。

塗り足しを設定した印刷用 PDF では、トンボなしの場合も仕上がりの外側に MediaBox と BleedBox が広がる。
この用紙寸法の変化は、塗り足しがある PDF の既存の仕様に従う。

見た目の回帰テストでは、『蟹工船』と『テンペスト』の塗り足しのない入力を作業用のコピーで再現する。
日本式トンボ付きの『蟹工船』は、サンプルで指定した塗り足しをそのまま使う。

## 不変条件

- I1: 公開対象の 25 冊はすべて、正の塗り足しを持つ。
- I2: 原稿と仕上がり判型は、塗り足しの追加前後で同じである。
- I3: 配布スクリプトのトンボ指定は以前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 塗り足しが未指定の公開サンプル | 3mm の塗り足しを設定する | I1, I2 |
| 3mm の塗り足しが指定済みの公開サンプル | 指定済みの値を使う | I1, I2 |
| トンボなしの配布用ビルド | 塗り足し分の用紙寸法を持つ PDF を既存のトンボ指定で作る | I2, I3 |

## 受けいれ条件

- A1: 公開対象の 25 冊で `golem build --target pdf --profile prod --marks japanese` が終了コード 0 で終わり、印刷用 PDF が作られる。
- A2: サンプルの差分が公開対象 22 冊の `[page].bleed` の追加に収まり、配布スクリプトと仕上がり判型が維持される。

## テスト設計

配布に使う入力とフォントを揃え、公開一覧の 25 冊を本番プロファイルと日本式のトンボ指定で実際に組む（A1）。
原稿と設定の差分から 22 冊の変更を照合し、対応する PDF の TrimBox は設定した仕上がり判型の寸法を保つことを確かめる（A2）。
トンボを指定しない場合も塗り足しを追加した代表のサンプルを組み、MediaBox と BleedBox の寸法を TrimBox と比べる（I2、I3）。

## トレードオフ

塗り足しの追加によって、日本式のトンボを選んだ入稿向けの試し組みが通る。
塗り足しを加えたサンプルの PDF では、仕上がり寸法を維持しつつ従来より用紙が広くなる。

## 参考文献

- [golem-pdf ADR 0010](../golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)
- [root ADR 0332](0332-positive-bleed-in-japanese-crop-mark-message.md)
- [root ADR 0825](0825-build-release-sample-pdfs-with-prod-profile.md)
