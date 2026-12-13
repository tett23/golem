# 図録とアート見本の印刷用 PDF の検査

2026 年 12 月 13 日に、図録「水面の庭」とアート見本「Surface Studies」の出力を検査した。
基準の出力には、[root ADR 0660 の版出力検査記録](2026-12-13-print-plate-verification.md) に記載した Golem の見本を使った。
検査ツールは Acrobat Pro 26.0032211 と、Shem の main の `60a3a806ab6263d15f0057819680d310c218f7f3` からビルドした `shem rip-check` である。

## Acrobat Pro の PDF/X-4 プリフライト

組み込みプロファイル「PDF/X-4 への準拠を確認」を、各 PDF の複製にプリフライト API から実行した。
すべての PDF で検査の前後の SHA-256 が一致した。
表の件数はプロファイルの結果である。

| PDF | ページ | エラー | 警告 | レポート |
| --- | ---: | ---: | ---: | --- |
| Golem の版出力見本 | 1 | 0 | 0 | [Acrobat](2026-12-13-print-sample-evidence/acrobat-pdfx4.txt) |
| 図録の図版入り加工抜粋 | 8 | 0 | 0 | [Acrobat](2026-12-13-print-sample-evidence/monet-acrobat-pdfx4.txt) |
| アート見本の本文 | 12 | 3 | 0 | [Acrobat](2026-12-13-print-sample-evidence/surface-body-acrobat-pdfx4.txt) |
| アート見本の表紙 | 1 | 2 | 0 | [Acrobat](2026-12-13-print-sample-evidence/surface-cover-acrobat-pdfx4.txt) |

アート見本の本文と表紙には、PDF/X-4 の識別情報と XMP メタデータについて指摘が出た。
本文には、文書情報と XMP のトラッピング設定が一致しないという指摘も出た。

## Shem の分版検査

PDF と版定義の SHA-256 の対応を確かめた上で、Shem が再計算した分版を、出力済み TIFF と照合した。
表の TIFF 枚数は、CMYK と加工 3 版を全ページに出力した合計である。

| 入力 | dpi | TIFF | 通過した検査 | レポート |
| --- | ---: | ---: | ---: | --- |
| Golem の版出力見本 | 72 | 7 | 18 | [Shem](2026-12-13-print-sample-evidence/native-head-report.json) |
| 図録の加工版だけの校正 PDF | 300 | 21 | 24 | [Shem](2026-12-13-print-sample-evidence/monet-finish-head-report.json) |
| アート見本の本文 | 100 | 84 | 87 | [Shem](2026-12-13-print-sample-evidence/surface-body-head-report.json) |
| アート見本の表紙 | 150 | 7 | 10 | [Shem](2026-12-13-print-sample-evidence/surface-cover-head-report.json) |

4 回の `rip-check` はすべて終了コード 0 だった。
Golem の見本には [PDF/X-4 用の計画](2026-12-13-print-sample-evidence/native-pdfx4-plan.json) を、他の 3 件には [加工版の比較用の計画](2026-12-13-print-sample-evidence/monet-finish-plan.json) を使った。
図版を含む図録 8 ページの 96 dpi 分版は、画像の ICC 変換中に中断したため、表には含めていない。
印刷機の出力は未確認である。
