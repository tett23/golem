# ADR 0769: `golem suite-lock finalize` は検査用ロックのファイルのバイト列の SHA-256 を `verification-sha256` に書く

Status: accepted

## 文脈

[root ADR 0665](0665-suite-lock.md) は、署名の後に決まる配布物のハッシュを署名の前の検査用ロックと分け、最終ロックに検査用ロックのハッシュを含めると決めている（0665 の「アルゴリズム（固定と検査）」の節）。
この ADR では、署名の前に作る `suite.lock.toml` を検査用ロック、`golem suite-lock finalize` が検査用ロックから作る `suite.lock.toml` を最終ロックと呼ぶ。
最終ロックの `verification-sha256` が、最終ロックに含める検査用ロックのハッシュである。

`golem suite-lock finalize` は `verification-sha256` を書き、`golem suite-lock verify --verification-lock` はそれを検査用ロックと照合する。
しかし、下書きの時点の `origin/main`（`7474f2153`）では、二つのコマンドが別のバイト列のハッシュを求める。
そのため、検査用ロックの書き方によっては、`finalize` が作った最終ロックを、同じ検査用ロックで `verify` すると失敗する。

この ADR は、検査用ロックのハッシュを、ファイルのバイト列の SHA-256 に一つに決める。
`finalize` をその定義に合わせ、`verify` と組版の側は今のままにする。

## 調査した事項

下書きの時点の `origin/main`（`7474f2153`）の作業木と、そこから作った `golem 0.1.0-rc4` の実行ファイルで、次のことを確かめた。

### 三つの箇所のハッシュの求め方

| 箇所 | 求め方 |
| --- | --- |
| `finalize`（[SuiteLock.hs#L369-L379](https://github.com/tett23/golem/blob/7474f2153/modules/golem-project/src/Golem/Project/SuiteLock.hs#L369-L379)） | 読んだ検査用ロックを `renderSuiteLock` で書き直したバイト列の SHA-256 |
| `verify`（[SuiteLock.hs#L395-L404](https://github.com/tett23/golem/blob/7474f2153/modules/golem-project/src/Golem/Project/SuiteLock.hs#L395-L404)） | `--verification-lock` のファイルのバイト列の SHA-256 |
| 組版の `suiteSha256`（[Publication.hs#L150-L151](https://github.com/tett23/golem/blob/7474f2153/modules/golem-driver/src/Golem/Driver/Publication.hs#L150-L151)） | 最終ロックなら `verification-sha256`、検査用ロックならファイルのバイト列の SHA-256 |

`finalize` の CLI は、検査用ロックを UTF-8 の文字列として読んでから解釈し、元のバイト列を `finalizeSuiteLock` に渡さない（[SuiteLock.hs#L178-L199](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L178-L199)）。
`renderSuiteLock` は、ID の順に節を並べ、節のあいだに空行を置かず、末尾に改行を一つ付ける（[SuiteLock.hs#L312-L340](https://github.com/tett23/golem/blob/7474f2153/modules/golem-project/src/Golem/Project/SuiteLock.hs#L312-L340)）。
検査用ロックのバイト列が `renderSuiteLock` の出力と同じなら、二つの求め方は同じ値になる。
以下では、このように `renderSuiteLock` の出力と同じバイト列を正規形と呼ぶ。

仕様書は、`suiteSha256` を「最終ロックの `verification-sha256`、無ければ検査用ロック自身の SHA-256」と書く（`docs/specifications.md` の 15511 行）。
`finalize` については「検査用ロック自身の `verification-sha256`」を埋め込むと書き、何のバイト列のハッシュかを書いていない（`docs/specifications.md` の 15531 行）。
0665 は、ロックを ID とターゲットの順、UTF-8、LF、末尾の改行一つで書くと決めている。
ただし、Golem が読む検査用ロックがこの形であることを、`finalize` は確かめない。

### 再現

九つのツールを `source-only = true` で並べた正規形の検査用ロックを手で書き、その写しを四通りに書き換えた。
それぞれで `golem suite-lock finalize --verification-lock <ファイル> --out <最終ロック>` を走らせ、続けて `golem suite-lock verify --lock <最終ロック> --verification-lock <ファイル>` を走らせた。

| 検査用ロック | `finalize` | `verify` | ファイルの SHA-256 の先頭 | 書かれた `verification-sha256` の先頭 |
| --- | --- | --- | --- | --- |
| 正規形 | 0 | 0 | `3fa80b87e960` | `3fa80b87e960` |
| 各節の前に空行を入れる | 0 | 1 | `a4bcead00754` | `3fa80b87e960` |
| 改行を CRLF にする | 0 | 1 | `7110035c5e06` | `3fa80b87e960` |
| 先頭に注釈の行を足す | 0 | 1 | `173d4b803ba2` | `3fa80b87e960` |
| 末尾の改行を除く | 0 | 1 | `224eb70c2ab9` | `3fa80b87e960` |

`verify` は、たとえば空行を入れたものでは次の行を出して 1 で終わった。

```text
検査用ロックの SHA-256 が一致しません（期待: 3fa80b87e96061498420804fa91df94f4dd2e17e0b72819027ddc89aa15f9bbb、実際: a4bcead0075455a398d2d8c0e30bbac019c329d31f3254a4186aa54e5a1f6bbe）
```

正規形でない四つは、どれも `finalize` が受けいれ、同じ `verification-sha256` を書いた。
今のテストは、検査用ロックを `renderSuiteLock` で書くので、正規形の場合だけを試している（[SuiteLockSpec.hs#L133-L142](https://github.com/tett23/golem/blob/7474f2153/modules/golem-project/test/SuiteLockSpec.hs#L133-L142)、[SuiteLockCliSpec.hs#L74-L80](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/test/SuiteLockCliSpec.hs#L74-L80)）。

### 組版の側の食い違い

「三つの箇所のハッシュの求め方」の表の組版の `suiteSha256` の行から、もう一つの食い違いが読める。
正規形でない検査用ロックでは、プロジェクトに検査用ロックを置いたときと、そこから作った最終ロックを置いたときで、`publication.lock.json` の `suiteSha256` が変わる。
これはコードから読んだことで、組版を走らせては確かめていない。

## どちらを正とするか

検査用ロックのハッシュは、ファイルのバイト列の SHA-256 を正とする。
`finalize` の正規形のハッシュは使わない。
理由は次の三つである。

一つ目に、三つの箇所のうち二つが、すでにバイト列を使っている。
`verify` と組版の側はバイト列を使い、仕様書も「検査用ロック自身の SHA-256」と書いて、書き直したバイト列のハッシュとは書いていない。
`finalize` の一箇所を直せば、三つの箇所と仕様書が揃う。
正規形を正とすると、`verify` と組版の側の二箇所と仕様書を変えることになる。

二つ目に、0665 は、最終ロックを、利用者が取得した配布物の照合に使うと決めている。
バイト列の SHA-256 なら、利用者は `shasum -a 256` のような一般の道具で検査用ロックを確かめられる。
正規形のハッシュは、`renderSuiteLock` と同じ書き直しをする Golem が無いと確かめられない。

三つ目に、正規形のハッシュは `renderSuiteLock` の出力に縛られる。
後の版の Golem が書き出しを変えると、前の版で作った最終ロックを新しい版の `verify` が拒むおそれがある（推測）。
バイト列のハッシュは、ファイルが変わらない限り変わらない。

## 実装すること

### 1. `finalizeSuiteLock` に検査用ロックのバイト列を渡す

`Golem.Project.SuiteLock` の `finalizeSuiteLock` は、検査用ロックのファイルのバイト列を引数に取り、その SHA-256 を `verification-sha256` に書く。
正規形のハッシュを求める `verificationDigest` は、ほかに使う箇所が無くなるので消し、エクスポートからも外す。

### 2. `finalize` の CLI はバイト列を一度だけ読む

`golem suite-lock finalize` は、検査用ロックのファイルをバイト列として一度だけ読み、そのバイト列を UTF-8 として解釈して検査し、同じバイト列を `finalizeSuiteLock` に渡す。
UTF-8 として読めないとき、ロックとして解釈できないとき、`verification-sha256` がすでにあるときの扱いと文は変えない。

### 3. 仕様書を直す

仕様書の [`golem suite-lock` の節](../specifications.md#golem-suite-lock) の `finalize` の文（`docs/specifications.md` の 15531 行）を、検査用ロックのファイルのバイト列の SHA-256 を `verification-sha256` に埋め込むと書き直す。
`verify` の文（15532 行）にも、`--verification-lock` のファイルのバイト列の SHA-256 と照合すると書く。
[出版プロファイルの節](../specifications.md#出版プロファイル) の `suiteSha256` の文（15511 行）の「検査用ロック自身の SHA-256」を、「検査用ロックのファイルのバイト列の SHA-256」と書き直す。

コマンドの引数、ヘルプ、終了コードは変えないので、[root ADR 0508](0508-fixed-command-signatures.md) のコマンドのシグネチャは変わらない。

## 実装しないこと

- `verify` と組版の側のハッシュの求め方は変えない。
- `finalize` に、正規形でない検査用ロックを拒む検査を足さない。
  バイト列のハッシュに揃えれば、正規形でなくても `finalize` と `verify` は食い違わないからである。
- 最終ロックの書き出し（`renderSuiteLock`）は変えない。
- すでに配った最終ロックを書き直す移行の手順は作らない。
  正規形の検査用ロックから作った最終ロックは、この ADR の後も同じ `verification-sha256` になり、そのまま通る（I4）。
  正規形でない検査用ロックから作った最終ロックは、今も `verify` を通らないので、この ADR で通らなくなるものは無い。

## 不変条件

ここで、`b` は `verification-sha256` を持たない検査用ロックとして解釈できるバイト列、`f(b)` は `b` から `finalize` が作った最終ロックとする。

- I1: どの `b` でも、`f(b)` の `verification-sha256` は `b` の SHA-256 の小文字十六進である。
- I2: どの `b` でも、`f(b)` を `b` で `verify` すると、`verification-sha256` の照合は通る。
- I3: どの `b` と、`b` と一バイトでも異なる `b'` でも、`f(b)` を `b'` で `verify` すると、「検査用ロックの SHA-256 が一致しません」で 1 で終わる。
- I4: 正規形の `b` では、`f(b)` の `verification-sha256` は、この ADR の前の `finalize` が書いた値と等しい。
- I5: `verification-sha256` をすでに持つ検査用ロックでは、`finalize` は「検査用ロックに既に verification-sha256 が含まれています」で 1 で終わり、最終ロックを書かない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 正規形の `b` | `verification-sha256` は `b` の SHA-256 で、前の値と等しい。`verify` は 0 | I1, I2, I4 |
| 各節の前に空行を入れた `b` | `verification-sha256` は `b` の SHA-256。`verify` は 0 | I1, I2 |
| 改行を CRLF にした `b` | 同上 | I1, I2 |
| 先頭に注釈の行を足した `b` | 同上 | I1, I2 |
| 末尾の改行を除いた `b` | 同上 | I1, I2 |
| `f(b)` を作った後に `b` の末尾に空白を一つ足した `b'` | `verify` は 1 | I3 |
| `verification-sha256` を持つ検査用ロック | `finalize` は今の文で 1 で終わり、最終ロックを書かない | I5 |

## 受けいれ条件

- A1: 不変条件の表の 2 行目から 5 行目の、正規形でない四つの検査用ロックで、`golem suite-lock finalize` の後の `golem suite-lock verify --verification-lock` が 0 で終わる。
- A2: `golem-project` と `golem-cli` と `golem-driver` の今のテストがすべて通る。

## テスト設計

テストの名前は `root ADR 0769 I1: …` のように、この ADR の番号と不変条件の番号で始める。

- `modules/golem-project/test/SuiteLockSpec.hs` に、`root ADR 0769 I1, I2: …` を足し、表の 1 行目から 5 行目のバイト列で `finalizeSuiteLock` の `verification-sha256` と `verifyVerificationHash` の結果を確かめる。
- 同じファイルに `root ADR 0769 I3: …` を足し、表の 6 行目を確かめる。
- 同じファイルに `root ADR 0769 I4: …` を足し、正規形の `b` について、`b` を書き直さずに求めた SHA-256 と、`renderSuiteLock` の出力の SHA-256 が等しく、`verification-sha256` がその値であることを確かめる。
- `modules/golem-cli/test/SuiteLockCliSpec.hs` に `root ADR 0769 A1: …` を足し、各節の前に空行を入れた検査用ロックで `golem suite-lock finalize` と `golem suite-lock verify` がどちらも 0 で終わることを確かめる。
- 同じファイルに `root ADR 0769 I5: …` を足し、表の 7 行目で、終了コードが 1 で `--out` のファイルができないことを確かめる。
- A2 は CI の `build` ジョブで確かめる。

## トレードオフ

正規形でない検査用ロックも受けいれるので、同じ内容の検査用ロックでも、空行や改行の違いで `verification-sha256` が変わる。
最終ロックは、そのバイト列の検査用ロックとしか照合が通らない。
検査用ロックを配るときに、ファイルをそのまま配れば足りる。

代わりに、`finalize` が正規形でない検査用ロックを拒む案もあった。
この案なら、どの検査用ロックでも二つの求め方が同じ値になる。
しかし、`verify` と組版の側は正規形でないロックを今も受けいれるので、拒む規則が `finalize` にだけあることになる。
また、利用者が一般の道具で確かめられることは、バイト列を正とすれば規則を足さずに満たせる。

## 参考文献

- [root ADR 0665](0665-suite-lock.md)
- [SuiteLock.hs（golem-project）](https://github.com/tett23/golem/blob/7474f2153/modules/golem-project/src/Golem/Project/SuiteLock.hs#L369-L404)
- [SuiteLock.hs（golem-cli）](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L176-L257)
- [Publication.hs](https://github.com/tett23/golem/blob/7474f2153/modules/golem-driver/src/Golem/Driver/Publication.hs#L130-L151)
