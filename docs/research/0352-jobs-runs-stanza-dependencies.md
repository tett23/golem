# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 二つ目からの詩の行

## 対象と範囲

この文書は、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) の「`OtherOk` を広げる計画」の三段目を扱う。
三段目の目的は、二つ目からの詩の行（連の続きの行）を含む原稿で `OtherOk` が成り立つ写しを作ることである。
基準は `338244fb4a84090b58fe7d79bc021d298cbdad74`（Build.hs の行番号はこのコミットのもの）と、この文書を書いた変更に含める Lean の変更である。
Lean 4.7.0 で、定理の証明と公理の依存を確認した（「定理と公理」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`sideFlow`、`sideP`、`rekey`、`CA`、`remainingOn`、`beforeOn`、`atOn` は、[自由な配置の `FContinued` の所有者](0352-jobs-runs-side-dependencies.md) と [流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) の定義に従う。
`nextK`、`preK`、`beforeK`、`restK`、`GW` は [本体のキーで回すループ](0352-jobs-runs-sideloop-dependencies.md) の、`placedCount` は [置いた id の数](0352-jobs-runs-idcount-dependencies.md) の定義に従う。

結果は三つある。
第一に、写しは単位ごとの流れを残し、その後で連の続きの行を前の連に足す（`joinStanzas`）。
続きの行の単位は、自分の行の `FStanza` を出す写しで `OtherOk` を満たす。
第二に、足した後の流れを本体のキーで読むループで、[`root_adr0352_i5_committed_values_inputs`](0352-jobs-runs-committed-dependencies.md) と同じ結論が成り立つ（`root_adr0352_i5_stanza_values_inputs`）。
第三に、その代わりに、足す二つの流れが同じキーを持つという前提 `hjoin` が入った。
続く変更で、`hjoin` を、詩の行の持ち主についての前提 H1 と、隣り合う連の単位についての前提 H2 から導いた（「`hjoin` を導く前提」の節）。

## 本体の振る舞い

本体の `numberText` は、二つ目からの詩の行に新しい流れを出さない（[1340 行から 1344 行](https://github.com/tett23/golem/blob/338244fb4a84090b58fe7d79bc021d298cbdad74/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1340-L1344)）。
その行の単位（`uStanza u` が `Just i` で `i > 0`）は、それまでの流れが `FStanza` で終わるときはその `FStanza` に、`FStanza` だけを持つ `FBoxed` で終わるときはその中の `FStanza` に、行 `boxes` を一つの連の行として足す。
足した流れは、元の流れの保持と箱を保ち、単位の後の `FKeepNext`（`after`）はその後に続く。
それまでの流れがどちらでもないときは、新しい `FStanza`（単位に箱があれば `FBoxed` に入れたもの）を出す。

二つ目からの詩の行の前には、`FSection`（`before`）が出ない。
前の連に足す 1341 行と 1343 行の分岐は、`before` を含まない。
新しい `FStanza` を出す 1344 行の分岐は `before` を含むが、続きの行ではそれが空になる。
詩の行は、罫のない、行を保つ段落の部分ごとの単位で、連続する番号を持つ（[674 行から 677 行](https://github.com/tett23/golem/blob/338244fb4a84090b58fe7d79bc021d298cbdad74/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L674-L677)）。
`before` は段落の最初の部分だけに出し、最初の部分かどうかは前の単位が同じ段落の部分かで決まる（[1252 行から 1254 行](https://github.com/tett23/golem/blob/338244fb4a84090b58fe7d79bc021d298cbdad74/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1252-L1254)）。
これはコードを読んで確かめたことで、観測器では確かめていない。

## 写し

`JobsRunsStanza.lean` は、次のものを定める。

- `stanzaRows f`: `f` が `FStanza` か、`FStanza` だけを持つ `FBoxed` のときの、その連の行の列。
- `addRows r f`: その `FStanza` に連の行 `r` を足した流れ。
- `joinStanzas cont P`: 単位で印を付けた流れの列 `P` で、`cont` が真の単位（二つ目からの詩の行）の連を、直前の流れが `stanzaRows` を持つときにその流れに足した列。
- `stanzaFlow m sd cont t`: `sideFlow` の印付きの列（`sideP`）に `joinStanzas` をかけた、本体の流れの写し。
- `JoinKeys cont P`: `joinStanzas` が足す、隣り合う二つの流れが同じキーを持つこと。

`joinStanzas` は、列の後ろから順に足す。
後ろの流れが先に前の連に足されても、連の行の並びは本体と同じになる。
写した 4 行と Build.hs の一致は、`check-jobs-runs-stanza-shape.sh` で確かめる。

続きの行の単位について、写しの `other` は、その単位の id の行を持つ `FStanza` を一つ出せばよい。
この流れは単位の id を取り、`FContinued` で始まらず、取る id の数だけ置くので、`OtherOk` を満たす（境界の `root_adr0352_i5_stanza_other_ok`）。
前の段までの写しは、本体に合わせて続きの行の単位に流れを出させなかったので、`OtherOk` の一つ目の条件（取る id の条件）を満たさなかった。

## 足した流れが変えないもの

`Joined L M` は、流れの列 `M` が `L` のいくつかの連に後の連を同じキーのもとで足した列であることを表す。
`JoinKeys` のもとで、`joinStanzas` の結果はこの関係を満たす（`joinStanzas_joined`）。
`Joined` は、次のものを変えない。

- 本文と図版の列（`joined_text`、`joined_figs`）と、置く id の数（`joined_placed`）。
- `FWrapped` の位置。`FWrapped` は連でないので足されず、その前と後で列が分かれる（`joined_plain`、`joined_anchor`）。
- ループが読む列。`remainingOn`、`beforeOn`、`atOn`、項目の終わりの流れ `inside` は、元の列の同じ列に `Joined` で対応する（`joined_remainingOn`、`joined_beforeOn`、`joined_atOn`、`joined_inside`）。`outside` は本文と図版が等しい（`joined_outside`）。
- 項目がまとまること（`joined_CA`）。足した後の流れのキーは、元の列の流れのキーを順に選んだものである。

足す二つの流れが同じキーを持つことは、項目の終わりを読む `inside` と、完了した項目を飛ばす `remainingOn` に要る。
キーが違うと、足した流れは前の流れの項目に入り、続きの行が別の項目として読まれなくなる。

## 本体のキーで読むループ

足した後の流れを `itemOwners` のキーで読む列は、`rekey (stanzaFlow m sd cont t)` である。
足した `FStanza` は、本体と同じく、最初の詩の行の単位のキーを持ち、続きの行の単位の流れは消える。
`root_adr0352_i5_stanza_ca` は、`rekey` をかける前の列 `stanzaFlow m sd cont t` の項目がまとまることを、`sideFlow` の `CA` から導く。
そのうえで、`rekey` をかけた列について、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) と [自由な配置の `FContinued` の所有者](0352-jobs-runs-side-dependencies.md) の、任意の `CA` の列についての定理（`root_adr0352_i5_side_ca_remaining`、`root_adr0352_i5_side_ca_before`）を、足した後の列に使う。

ループが読むものは、次の定理で `rekey (sideFlow m sd t)` のものと等しいか、同じ性質を持つ。

| 定理 | 内容 |
| --- | --- |
| `root_adr0352_i5_stanza_at` | 図版で最初に読む流れは、単位の項目のキーを持つ |
| `root_adr0352_i5_stanza_remaining` | `remainingKeyed` の本文と図版 |
| `stanza_before_content` | 図版の前の流れの本文と図版 |
| `root_adr0352_i5_stanza_before` | 図版の前の流れの `inside` と `outside` の本文と図版 |
| `stanza_next`、`stanza_next_none` | ループが読む次の単位の先頭 id |
| `stanza_pre_count`、`stanza_outside_count` | 図版の前と項目の前に置く流れの id の数 |

ループの判断と本体は、任意のキー付きの流れの列で述べ直した。
`root_adr0352_i5_stanza_jobsFrom` は、`root_adr0352_i5_side_jobsFrom` の前提 `SameW` を、図版で最初に読む流れがその単位の項目のキーを持つという前提に替えたものである。
`root_adr0352_i5_stanza_keys` は、`root_adr0352_i5_sideloop_keys` の、本体のキーで求める先頭 id と置く id の数を、前提（`hnext`、`hnone`、`hpreC`、`houtC`）に替えたものである。
`root_adr0352_i5_stanza_values_inputs` は、この二つと上の表の定理から、`root_adr0352_i5_committed_values_inputs` の結論を、`rekey (stanzaFlow ...)` で読むループについて導く。
前提は `root_adr0352_i5_committed_values_inputs` のものに、`cont` と `hjoin` を足したものである。

## `hjoin` を導く前提

`root_adr0352_i5_stanza_values_inputs` の前提 `hjoin` は、写しの流れについての前提だった。
続く変更で、`hjoin`（`JoinKeys`）を次の二つの前提から導き（`root_adr0352_i5_stanza_joinKeys`）、`hjoin` を外した定理 `root_adr0352_i5_stanza_raw_values_inputs` を置いた。

- H1（`StanzaRaw cont raw`）: 続きの行の単位 `i` は `0 < i` で、`raw` の `i` 番と `i - 1` 番は、同じ持ち主 `some lead` である。
- H2（`NextStanzas cont (tags m sd t)`）: 写しの印付きの流れで、続きの行の連 `b` の直前の流れ `a` が連なら、`a` の単位は `b` の単位か、その一つ前である。

H2 は、連で終わる流れを出す単位 `u` と続きの行 `i` の間の単位がどれも流れを出さないなら `u` は `i` か `i - 1` である、という性質を、印付きの流れの隣接で述べたものである。
この性質は、本体で成り立つと見込み、観測器で確かめたもので、証明していない。
隣り合う二つの流れの間の単位は、どれも流れを出さないからである。

導き方は次のとおりである。
`sideP` の流れのキーは、その流れの単位のキーである（`sideP_keys`）。
持ち主のある単位のキーは、その持ち主の項目である（`itemKey_some`）。
H2 で `a` の単位が `b` の単位と同じときは、キーは自明に等しい。
`a` の単位が `b` の単位の一つ前のときは、H1 で二つの単位は同じ持ち主を持つので、キーが等しい。

観測器は、H1 と H2 を本体で確かめる。
H1 は、本体の各単位の `uStanza` が `Just i`（`i > 0`）である単位について、その単位と一つ前の単位が先頭 id を持ち、`listToMaybe . itemPaths` が等しいことである。
H2 は、本体の流れを詩の行ごとに分けた印付きの列で、続きの行の連の直前の連の単位が、同じか一つ前であることである。
結果は、H1 が続きの行 10 行で、H2 が詩の行ごとに分けた流れの隣り合う組 3 組で成り立った。
続きの行 10 行には、図版の脇から続く行 7 行を含む。

### 前提を外す道筋

H1 と H2 は写しの前提として残る。
外すには、次の三つを今の前提から示す必要がある。

- `cont` が本体の続きの行に当たることを、単位の写しから定めること。今の `cont` は任意の関数で、H1 はその性質を前提にしている。これは「残る前提」の節の一つ目の対応と同じである。
- 続きの行の一つ前の単位が流れを出さないのは、その単位の数え分が 0 のとき、つまり回り込みの図版の脇の段落として図版の数え分に入るときであること。これには、`unitContributions` と `classifiedParts` が脇の段落に 0 を与えることの補題が要る。
- そのとき、前に回り込みの図版 `j` があり、`j + 1` から `i - 1` までの単位が流れを出さず、`j` の流れが `FWrapped` か `FContinued` で終わること。これには、表のキー（`(t u).isSome`）から `besideGo` が脇に取る図版を引く補題と、`wrappedFlows` の形の補題が要る。

この三つがあれば、直前の流れが連であるときは単位 `i - 1` のものだけになり、H2 は定理になる。

## 定理と公理

`#print axioms` の結果では、境界（[JobsRunsStanzaBoundary.lean](../../experiments/pagination-proof/JobsRunsStanzaBoundary.lean)）が出力する 12 個の定理は、どれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` のうちのものだけに依存する。
12 個は、`joinStanzas_joined`、`joined_CA`、`root_adr0352_i5_stanza_at`、`root_adr0352_i5_stanza_remaining`、`root_adr0352_i5_stanza_before`、`root_adr0352_i5_stanza_jobsFrom`、`root_adr0352_i5_stanza_keys`、`root_adr0352_i5_stanza_values_inputs`、`root_adr0352_i5_stanza_other_ok`、`itemKey_some`、`root_adr0352_i5_stanza_joinKeys`、`root_adr0352_i5_stanza_raw_values_inputs` である。
`check.sh` は、`JobsRunsStanza.lean` に `sorry`、`admit`、`axiom` などがないことと、境界の出力が標準三公理のほかに依存しないことを確かめる。

## 検証と再現

### 写しの境界

境界は、`#eval` で `joinStanzas` の 13 の場合を比べる。
期待値は、本体の `flow'` の分岐から手で書いた。
場合は、流れのない列、一行と三行の連、段落の後の連、連の後の新しい連、段落の後、`FKeepNext` の後、`FWrapped` の後、`FContinued` の後の続きの行、箱の連が次の行を取る場合、箱のある続きの行が前の連に箱を外して足される場合、前に連がないときに続きの行が箱を保つ場合、二つの流れを持つ箱が行を取らない場合である。
境界は、最初の詩の行と続きの行二つの、`OtherOk` を満たす流れ三つを足すと一つの連になり、本文が変わらないことも確かめる。

### 本体との比較

[StanzaFonts.hs](../../experiments/pagination-proof/StanzaFonts.hs)（以下、観測器）は、実フォントの原稿を本体の `buildFlow` で組む。
原稿は、段落、三行の連（最後の詩の行は二行に折り返す）、間を空けない一行の連と二行の連、段落、回り込みの図版とその脇から続く八行の連の順である。
観測器は、本体の流れの各連を詩の行ごとの流れに分け、詩の行の最初の id を持つ単位で印を付ける。
そのうえで、`joinStanzas` の写しで足し直した流れが、本体の流れと同じ連と行を持つことを確かめる。
結果は、三つの連が `[[1],[2],[3,4]]`、`[[5]]`、`[[6],[7]]` で、足し直した流れは本体の流れと同じ構成子と行の id を持つ。
観測器が比べるのは構成子と行の id で、保持と箱の id は比べない。
隣り合う二つ目と三つ目の連は、三つ目の連の最初の行が続きの行でないので、足されない。
図版の脇から続く八行の連は、本体では図版の `FWrapped` と `FContinued` の行になり、連を作らない。

観測器は `check.sh` から呼ばない。
再現には、check.sh と同じ cabal の環境で、プロジェクトのパッケージを読む runghc を `RUNGHC` に置く。

```sh
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh experiments/pagination-proof/StanzaFonts.hs
```

### 変異

Lean に手で入れた変異は、次のとおりである。

- `joins` の `cont` の条件を常に真にする変異は、証明は通り、境界の比較（連の後の新しい連）が失敗した。
- `Joined` の足す場合のキーが等しい条件を `True` に替える変異は、`joined_takeWhile`、`joined_dropWhile`、`joined_all`、`joined_inside` が失敗した。
- `addRows` が `FStanza` に行を足さない変異は、`addRows_text` が失敗した。
- `addRows` が箱の中の連に行を足さず、箱に新しい `FStanza` を足す変異は、`stanzaRows_addRows` が失敗した。
- `stanzaRows` が箱の中の `FStanza` を読まない変異は、`stanza_not_wrapped` が失敗した。

観測器に一時的に入れた二つの変異は、どちらも比較が失敗した。
一つは `joinStanzas` が `cont` を読まない変異、もう一つは何も足さない変異である。
本体に一時的に入れた二つの変異も、どちらも検査が失敗した。
`FStanza` に足す条件を `i > 0` から `i >= 0` にする変異では、観測器の比較と `check-jobs-runs-stanza-shape.sh` が失敗した。
箱の中の `FStanza` に足さずに新しい `FStanza` を出す変異では、`check-jobs-runs-stanza-shape.sh` が失敗した。
H1 と H2 を導く変更でも、変異を入れた。
Lean では、H1 から一つ前の単位の持ち主の条件を落とす変異と、H2 を `a.1 ≤ b.1` に弱める変異で `root_adr0352_i5_stanza_joinKeys` が、`itemKey_some` で持ち主を `none` にする変異で `itemKey_some` が失敗した。
観測器では、H1 を二つ前の単位と比べる変異と、H2 を二つ前の単位と比べる変異で、検査が失敗した。
変異はコミットに含めていない。

## 残る前提

三段目で、二つ目からの詩の行の分の `OtherOk` の前提が外れた。
代わりに、詩の行の持ち主についての H1 と、隣り合う連の単位についての H2 が前提に入った（「`hjoin` を導く前提」の節）。
どちらも観測器で本体について確かめたが、写しの前提として残る。

次の二つの対応も、証明していない。
一つは、`cont` が本体の `uStanza u = Just i`（`i > 0`）の単位で真になることである。
もう一つは、続きの行の写しの `other` が、`joinStanzas` が読む `FStanza`（箱の中のものを含む）を出すことである。
どちらも、境界と観測器で確かめただけである。

罫のない二行以上の見出しは `Placed` を満たさず、行のない見出しと罫のある二行以上の見出しは取る id の条件を満たさないので、これらを含む原稿では `OtherOk` が前提に残る。
