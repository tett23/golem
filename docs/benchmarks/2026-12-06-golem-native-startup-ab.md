# ネイティブ CLI の最大 RSS と応答

先行調査と同じ原稿を使い、最大 RSS が減り、応答が一致するかを確かめた。 [先行調査](../research/2026-12-06-golem-cli-memory.md) [root ADR 0590](../adr/0590-select-rts-capabilities-before-cli-startup.md)

- 基準のコミットは 9da63a991。実行ファイルの SHA-256 は `f8ba8cf2461a0ba34a2d1babee932cebcd827e10eddacd1ddc7a1e64453dba99`。
- 候補のコミットは b661452fb。実行ファイルの SHA-256 は `3c1ab0916109e7d29b104062cec62615e68e35ee89389c5e1e0b3536d16a8512`。
- macOS arm64 の `/usr/bin/time -lp` で最大 RSS を取得した。環境から `GHCRTS` を取り除き、それぞれの既定の RTS 設定で実行した。
- 同じ原稿とメッセージ列を使って 3 往復した。
  経過時間は CLI を起動してから終了するまで測った。

| 入力 | 基準 RSS（MiB） | 候補 RSS（MiB） | 基準時間（ミリ秒） | 候補時間（ミリ秒） |
| --- | --- | --- | --- | --- |
| 『蟹工船』の check | 708.1 / 708.1 / 708.0 | 262.7 / 262.7 / 262.7 | 964 / 353 / 393 | 3734 / 267 / 574 |
| 利用者向けマニュアルの LSP | 795.7 / 795.7 / 795.7 | 334.1 / 355.2 / 334.1 | 2497 / 2575 / 2562 | 2050 / 2867 / 3190 |

## 判定

- A1 に適合した。
  最大 RSS の中央値は `check` で 708.1 MiB から 262.7 MiB、LSP で 795.7 MiB から 334.1 MiB に減った。
  両方の入力で 3 往復とも候補の最大 RSS が少なかった。
- A2 に適合した。
  `check` の終了コード 0 と JSON、LSP の初期化、diagnostics、ホバーが全実行で一致した。

### 応答の SHA-256

- 『蟹工船』の check は `22eb413d335a4af14b399512109d5bdec0d974c96f7d7d5c005da9ba74453709`。
- 利用者向けマニュアルの LSP は `47c76fd100b8612dfb4e9b5e42c74d8ca2f7203913cd436a040b304e97fa7fd5`。

候補でマニュアル全体に `golem check --format json` を実行し、終了コード 0 と空の diagnostics を確認した。
候補を使った `RtsSpec` は 5 件すべて通った。

[各回の計測値](2026-12-06-golem-native-startup-ab.tsv) に最大 RSS のバイト数、経過時間、応答の SHA-256 を記録した。
