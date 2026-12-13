# 印刷用 PDF の版データの自動検査

[root ADR 0660](../adr/0660-print-plate-contract.md) の A1 を、Acrobat Pro の自動プリフライトと Shem の RIP 検査で確かめた。
Golem の実装は `1640a2ef5` で、Shem は GitHub の main の `60a3a806ab6263d15f0057819680d310c218f7f3` からビルドした。
検査した Golem 出力は 1 ページで、PDF の SHA-256 は `d8e35d0886659d9ceac422a597fcc35c014280e784fd396e15d73596d0c10ad1` である。

Acrobat Pro 26.0032211 のプリフライト API で、組み込みプロファイル「PDF/X-4 への準拠を確認」を実行した。
エラー、警告、情報、修正はすべて 0 件だった。
検査の前後で PDF の SHA-256 が一致した。

Shem の `rip-check` の `pdfx4` モードでは、RIP 検査の 18 項目がすべて通った。
PDF/X-4 の対象条件は 35 件が適合し、4 色 ICCBased のオーバープリントに関する 1 件が適用外だった。
CMYK と `Paper White`、`OP Varnish`、`Relief Height` の計 7 版を照合し、72 dpi の再計算結果が既存 TIFF のサンプルと一致した。
M のサンプルは抜き側が 0、重ね刷り側が 191 だった。
Y のサンプルは抜き側が 0、重ね刷り側が 217 だった。
白版と OP ニス版のサンプルは両側とも 65535 だった。

実際の印刷所の RIP と印刷機での照合は、[root ADR 0667](../adr/0667-verified-printer-presets.md) の実機検査に残る。
