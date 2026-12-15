# ADR 0715: Windows でも名前付きの PDF の出力を置き換えられるようにする

Status: accepted-pending

## 文脈

[root ADR 0689](0689-build-multiple-named-pdf-outputs.md) は、名前付きの PDF の出力を `build/pdf-outputs/<名前>` に書くと決めた（0689 の 66 行目）。
同じ名前で組み直したときは、実装が前の出力を置き換える。
実装は、親のディレクトリに一時のディレクトリを作って書き、既にある出力を退避の名前へ移してから、一時のディレクトリを出力の名前へ移す。
[root ADR 0668](0668-native-windows-ci.md) の Windows の CI（PR #1554）では、二度目の組版で前の出力を移すところが、権限の拒否で失敗した。
そのため、テスト `duplicate and reordered selections keep one PDF per name` を Windows で外している。

0689 は、ディレクトリを移して置き換えることも、Windows での扱いも書いていない。
この ADR は、Windows で置き換えが失敗する原因を確かめ、置き換えをどの OS でも成り立たせる手順を決める。

## 調査した事項

- 置き換えは [`Driver.hs` の 1845〜1859 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-driver/src/Golem/Driver.hs#L1845-L1859) の `publishPdfDirectory` にある。`withTempDirectory parent ".golem-pdf-"` に書き、`mask_` の中で、既にある出力を `renameDirectory dir backup` で移し、`renameDirectory staging dir` で一時のディレクトリを移す。失敗したら元に戻す。
- 失敗は `IOException` として捕まえ、G08123「PDF を書き出せません」にする（同 1835〜1838 行目）。
- Windows の CI は、`MoveFileEx of build/pdf-outputs/<name> is denied` として、`root_adr0689_i2_named: duplicate and reordered selections keep one PDF per name`（`modules/golem-cli/test/Main.hs` の 845 行目）を外している（`.github/workflows/windows.yml` の 286〜287 行目）。
- どのハンドルが移動を妨げたかは、まだ調べていない。

## 推測

Windows の `MoveFileEx` は、ディレクトリの中のファイルがほかのハンドルで開かれていると、そのディレクトリを移せない。
CI の実行機では、書いたばかりのファイルを Windows Defender などが読んでいることがある。
また、Golem 自身が前の組版で開いた PDF のハンドルを閉じ忘れている可能性もある。
どちらであるかは、下の手順で確かめる。

## 実装すること

### 原因を確かめる

Windows の CI で、外したテストだけを動かし、移動が失敗したときに、出力のディレクトリの中のファイルを開いているプロセスを記録する（Sysinternals の `handle.exe` か、`Get-Process` と `openfiles` で調べる）。
Golem 自身が開いていたら、そのハンドルを閉じる不具合として直す。

### 置き換えの手順

原因が外のプロセスによる一時的な読み取りであれば、Windows でだけ、ディレクトリの移動を、権限の拒否と共有の違反のときに限って、短い間を置いて数回やり直す。
やり直しは最大 4 回とし、間を 100、200、400、800 ミリ秒とする（合わせて 1.5 秒）。
やり直しても移せないときは、今と同じく前の出力を残し、G08123 を出す。
どの OS でも、置き換えに失敗したときに前の出力が壊れない、という今の性質は保つ。

## 実装しないこと

- 置き換えをファイルごとの上書きに変えること。途中で失敗すると、前と新しい出力が混ざるからである。
- Windows 以外の OS でやり直すこと。

## 不変条件

- I1: 同じ名前で二度組んだとき、どの OS でも、`build/pdf-outputs/<名前>` には二度目の出力だけがある。
- I2: 置き換えに失敗したとき、`build/pdf-outputs/<名前>` は一度目の出力のままで、G08123 が一つ出る。
- I3: Windows でのやり直しは 4 回以内で、合計の待ち時間は 1.5 秒以内である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 同じ名前で二度組む（Linux、macOS、Windows） | 二度目の出力だけ | I1 |
| 出力のファイルを開いたまま組み直す（Windows） | 一度目のまま、G08123 | I2, I3 |
| 一度だけ移動を拒まれる（Windows） | 二度目の出力だけ | I1, I3 |

## 受けいれ条件

- A1: `windows.yml` の除外のパターンから `duplicate and reordered selections keep one PDF per name` を消して、Windows の CI が通る。

## テスト設計

`windows.yml` の除外のパターンから上のテストを消し、Windows で I1 を確かめる。
golem-cli のテストに `root_adr0715_i2_kept_on_failure` を足し、Windows では出力のファイルを開いたまま組み直し、Linux と macOS では出力のディレクトリを読み取り専用にして、置き換えの失敗を作る。
I3 は、やり直しの間隔の列を返す関数（`retryDelays`）を golem-driver に置き、その単体テスト `root_adr0715_i3_delays` で確かめる。
A1 は CI で確かめる。

## トレードオフ

やり直しを入れると、Windows で置き換えが失敗するときに、最大 1.5 秒だけ組版が遅くなる。
原因が Golem 自身のハンドルなら、やり直しは要らず、ハンドルを閉じるだけで済む。

## 参考文献

- [root ADR 0668](0668-native-windows-ci.md)
- [root ADR 0689](0689-build-multiple-named-pdf-outputs.md)
- [MoveFileExW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw)
