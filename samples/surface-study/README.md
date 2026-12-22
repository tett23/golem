# Surface Studies

Surface Studies は、線、粒子、格子、波形など 16 種のベクトルパターンを、CMYK と特殊加工で刷り比べるための見本である。
176 × 250 mm の本文 12 ページと、マット PP を指定した表紙で構成する。
模様ごとにシード値を固定した。

[本文PDF](surface-process.pdf) · [ページ一覧](overview.png) · [表紙](cover/cover.pdf) · [表紙プレビュー](cover-preview.png)

## 検査項目

| 入力 | 検査できること |
| --- | --- |
| [加工版入り本文](body-rip/surface-rip.pdf) | 3〜10ページの16パターンで、細線の欠け、点のつぶれ、濃度差、CMYKの絵柄と加工版の見当を比較する。加工版が空のページも確認する。 |
| [加工版入り表紙](cover-rip/surface-cover-rip.pdf) | 表1、背、表4の向きと裁断位置を確認する。表紙の広い面で加工版の見当と濃度差を比較する。 |
| [表紙設定](cover.json) と [加工指示](cover/finishing.json) | 9 mmで指定した背幅、塗り足しを含む表紙の寸法、マットPPの加工指定、表紙PDFとの対応を確認する。 |

加工版はニスの `OP Varnish`、疑似エンボスの `Pseudo Emboss`、2.5D 用の `Relief Height` の 3 版である。
高さ版は同心状の濃度段を持ち、上限は 150 µm である。
マット PP は表紙の加工指示データに記載した。
本紙での PP との相性、実機での発色、光沢、触感は未確認である。

## RIP で分版する

`rip` サブコマンドを備えた Shem を使う。
各ジョブは、CMYK を各 8 ビット、加工 3 版を各 16 ビットのグレースケール TIFF に出力する。

```sh
(cd body-rip && shem rip surface-rip.pdf --plates plates.json --job job.json --output tiff-100dpi)
(cd cover-rip && shem rip surface-cover-rip.pdf --plates plates.json --job job.json --output tiff-150dpi)
```

本文と表紙の RIP 用 PDF には、PDF/X-4 識別情報と XMP メタデータを、元の PDF の後ろに増分更新で足した（[本文](body-rip/identify.sh)、[表紙](cover-rip/identify.sh)）。
Shem 0.1.0-rc13 の `rip-check` で、本文 100 dpi の TIFF 84 枚と表紙 150 dpi の TIFF 7 枚が、それぞれ再計算結果と一致した。
どの TIFF も、識別情報を足す前の PDF を Shem 0.1.0-rc12 で分版したものと同じバイト列だった。
識別情報を足す前の PDF では、Acrobat Pro の PDF/X-4 プリフライトで、本文に 3 件、表紙に 2 件のエラーが出た。
本文と表紙に PDF/X-4 識別情報と XMP メタデータの指摘があり、本文にはトラッピング設定の不一致もあった。
識別情報を足した後の PDF は、Acrobat Pro の PDF/X-4 プリフライトで、本文も表紙もエラー、警告、情報が 0 件だった。

[Shem 本文](verification/surface-body-head-report.json)、[Shem 表紙](verification/surface-cover-head-report.json)、[Acrobat 本文](verification/surface-body-acrobat-pdfx4.txt)、[Acrobat 表紙](verification/surface-cover-acrobat-pdfx4.txt) のレポートを置いた。

[本文600 dpi](body-rip/job-600dpi.json) と [表紙600 dpi](cover-rip/job-600dpi.json) は高解像度での試験用の設定である。
600 dpi での出力は未確認である。
