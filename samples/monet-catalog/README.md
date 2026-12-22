# 水面の庭

『水面の庭』は、クロード・モネと同時代の画家が描いた川、庭、水面を題材に、絵画図録の組版と高解像度の図版を含む RIP 入力を試すためのサンプルである。
元の持ち込み用 PDF は全 55 ページで、メトロポリタン美術館 7 点、シカゴ美術館 1 点、ワシントン・ナショナル・ギャラリー 42 点を収録した。
掲載寸法から算出した図版の実効解像度は約 523〜723 ppi である。
作品ごとの値と画像の出典を台帳に記載した。
後半の作品一覧では、1 ページに 1 点を掲載し、作品名と所蔵情報を図版の下にまとめた。

[作品台帳](works.tsv) · [巻頭の組版見本](monet-catalog.pdf)

## 検査項目

| ファイル | 検査できること |
| --- | --- |
| [作品一覧の原稿](collection.gm) | A4 の誌面で、縦横比の異なる作品の配置とキャプションを確認する。 |
| [Golem 組版の抜粋](monet-catalog.pdf) | 巻頭8ページの和文組版、作品比較、ノンブルを確認する。 [ページ一覧](overview.png) |
| [加工版入りPDF](rip/monet-rip.pdf) | 8ページの抜粋で、CMYK出力用の絵柄とベクトルの加工版の重なり、オーバープリント、塗り足し範囲を確認する。 |
| [加工版だけの校正PDF](rip/finish-proof/proof.pdf) | 抜粋の1、4、6ページにある加工版を順に取り出し、RIP出力で版の有無と濃度を確認する。 |

加工版はニスの `OP Varnish`、疑似エンボスの `Pseudo Emboss`、2.5D 用の `Relief Height` の 3 版である。
高さ版は図版をもとに合成した試験用の濃度で、最大 150 µm に対応させた。
原画の絵具の厚さの測定値は使っていない。
出力インテントには試験用に Japan Color 2001 Coated を選んだ。

## RIP で分版する

`rip` サブコマンドを備えた Shem を使う。
`plates.json` は加工版の名前と役割を PDF の SHA-256 に結び付ける。
下のジョブは加工版だけの校正 PDF を対象に、CMYK を各 8 ビット、加工 3 版を各 16 ビットのグレースケール TIFF に出力する。

```sh
cd rip/finish-proof
shem rip proof.pdf --plates plates.json --job job.json --output tiff-150dpi
```

図版を含む入稿サンプルには、[96 dpi の確認用設定](rip/job.json) と [600 dpi の試験用設定](rip/job-600dpi.json) を用意した。
加工版だけの校正 PDF は 150 dpi と 300 dpi で分版し、3 ページそれぞれで対応する版だけに濃度があることを確認した。
300 dpi の 16 ビット TIFF を作り直すには、同じ校正 PDF に [300 dpi の設定](rip/finish-proof/job-300dpi.json) を使う。

図版を含む 8 ページの加工版入り PDF は、Acrobat Pro の PDF/X-4 プリフライトでエラーと警告が 0 件だった。
加工版だけの校正 PDF には、PDF/X-4 識別情報と XMP メタデータを、元の PDF の後ろに増分更新で足した（[identify.sh](rip/finish-proof/identify.sh)）。
識別情報を足した校正 PDF は、Acrobat Pro の PDF/X-4 プリフライトでエラー、警告、情報が 0 件だった。
Shem 0.1.0-rc13 の `rip-check` は、300 dpi の校正 TIFF 21 枚の再計算結果との一致を確認した。
どの TIFF も、識別情報を足す前の PDF を Shem 0.1.0-rc12 で分版したものと同じバイト列だった。
図版を含む 8 ページの分版は、96 dpi の試行で高解像度画像の ICC 変換に時間がかかったため中断した。

[Acrobat のレポート](rip/verification/monet-acrobat-pdfx4.txt)、[校正 PDF の Acrobat のレポート](rip/verification/monet-finish-proof-acrobat-pdfx4.txt)、 [Shem の加工版検査レポート](rip/verification/monet-finish-head-report.json) を置いた。
実機での色、見当、ニスの光沢、盛り上がりは未確認である。

## 出典と組版データ

図版は各館のオープンアクセス資料から取り、本文と作品解説はこの見本用に書いた。
収録したファイルの来歴は台帳に記載した。

[メトロポリタン美術館の画像利用方針](https://www.metmuseum.org/ja/policies/image-resources) · [シカゴ美術館のオープンデータ](https://api.artic.edu/docs/) · [ワシントン・ナショナル・ギャラリーのオープンアクセス](https://www.nga.gov/artworks/free-images-and-open-access)

抜粋組版のソースは [catalog.gm](catalog.gm)、[style.toml](style.toml)、[manifest.toml](manifest.toml) である。
日本語の見出しには、しっぽり明朝 B1 Medium を使う。
本文は Noto Serif JP のカーニングとプロポーショナルメトリクスを有効にし、左揃えで組む。

全 50 点の Golem 原稿を組むには、このディレクトリで次を実行する。

```sh
ICC_PROFILE=/path/to/JapanColor2001Coated.icc sh prepare.sh
golem build --target pdf
```

`prepare.sh` は同梱のフォントを配置し、追加 46 点の高解像度画像を出典から取り、台帳の SHA-256 と照合する。
実行には `curl`、`jq` と `sha256sum` または `shasum` が要る。
試験で使った ICC プロファイルは再配布に含めていない。
この原稿から出る PDF は Golem で再組版した図録であり、元の持ち込み用 PDF のページ割りやバイト列は固定していない。

追加 46 点の画像と掲載情報は [gallery-records.json](gallery-records.json) で対応を確認できる。
加工版は組版済み PDF に追加した。

## 製本なしと手製本の組版例

製本なしの配布資料は、[左右固定の設定](binding-examples/unbound/style.toml) を使って A5 の 2 ページを出力する。
`binding-examples/unbound` で `golem build --target pdf-screen` を実行する。

手製本用の豆本は、[左綴じの設定](binding-examples/hand-mini/style.toml) を使って仕上がり 55 × 75 mm の 2 ページを出力する。
`binding-examples/hand-mini` で `golem build --target pdf --marks japanese` を実行する。
版面のノド余白は 8 mm で、隠しノンブルは無効である。
この例の出力は単ページ順の本文で、面付け、針穴、折り線は手製本の工程で決める。
