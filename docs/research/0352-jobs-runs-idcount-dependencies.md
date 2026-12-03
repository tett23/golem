# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 置いた id の数

## 対象と範囲

この文書は、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) の「`OtherOk` を広げる計画」の二段目を扱う。
二段目は、ループの不変条件が次の単位の先頭 id を数える量を、カーソルの本文の長さから、カーソルに置いた行と図版の id の数に替えることである。
二段目は三つの変更に分ける。
この文書が記録するのは、その一つ目である。
一つ目は、置いた id の数 `idCount` を定め、`JobsRunsAligned.lean` から `JobsRunsStart.lean` までの定理に `idCount` の版を足す。
基準は `eda02386f68ae8ecf051285be65f7598c285eaaa`（Build.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める Lean の変更である。
Lean 4.7.0 で、足した定理の証明と公理の依存を確認した（「定理と公理」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`Step`、`Counts`、`RunCountsT`、`RunInvT`、`runPlacedT`、`EngineRun.Inv` は、[表から番号を振る脇の段落](0352-jobs-runs-aligned-dependencies.md) と [ループが運ぶ表の不変条件](0352-jobs-runs-next-dependencies.md) の定義に従う。

結果は二つある。
第一に、本体の単位の先頭 id は、その前に置いた行と図版の id の数に等しく、本文の長さには等しくない。
回り込みでない図版の後の単位で、二つは食い違う。
第二に、`idCount` で数える版の定理は、本文の長さで数える版と同じ証明の形で成り立つ。
ループの定理はまだ本文の長さの版を使うので、この変更で外れた前提はない。

## 本文の長さと id の数が食い違う理由

本体の番号付けは、単位ごとに取る id の数だけ `nuNext` を進める。
回り込みでない図版は id を一つ取り（[1214 行](https://github.com/tett23/golem/blob/eda02386f68ae8ecf051285be65f7598c285eaaa/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1214)）、見出しは行の数だけ取る（[1342 行](https://github.com/tett23/golem/blob/eda02386f68ae8ecf051285be65f7598c285eaaa/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1342)）。

一方、写しのカーソルは、行の id を本文 `text` に、図版の id を図版の列 `figs` に置く。
回り込みでない図版の id は本文に入らないので、図版の後では、本文の長さは次の単位の先頭 id より小さい。
`idCount` は本文の長さと図版の列の長さの和なので、図版の id も数える。

ただし、見出しの二つ目からの行の id は、本文にも図版の列にも置かれない。
写しの見出しの流れは、本文に最初の行の id だけを持つからである。
したがって、二行以上の見出しの後では、`idCount` も先頭 id より小さく、見出しは二段目の後も前提に残る。

## 定義と定理

`JobsRunsAligned.lean` に、次の定義を足した。

- `idCount st`: カーソル `st` に置いた id の数（`(text st).length + (figs st).length`）。
- `placedCount l`: 流れの列 `l` が置く id の数（`(sourceText l).length + (sourceFigs l).length`）。
- `CountsN c s`: `c` から `s` までに、`idCount c` から続く番号の行が足され、図版は足されないこと。`Counts` の `idCount` の版である。
- `AlignedN`、`RunCountsTN`、`runPlacedTN`: `Aligned`、`RunCountsT`、`runPlacedT` の、本文の長さを `idCount` に、前の流れの本文の長さを `placedCount` に替えた版。

`idCount_step` は、`Step c s t g` から `idCount s = idCount c + t.length + g.length` を導く。
本文の長さについての `text_of_step` は行と図版の足されない `Step` にしか使えないが、`idCount_step` は図版を置く `Step` にも使える。
図版の前の流れを置いた後の `idCount` は、この式から求まる（`idCount_anchored`）。

本文の長さで数える定理には、名前の末尾に `N` を付けた `idCount` の版を、元の定理の隣に足した。
証明は元の定理と同じ形で、`text_of_step` を `idCount_of_step` に、本文の長さの算術を `idCount_step` に替えた。

| ファイル | 足した定理 |
| --- | --- |
| JobsRunsAligned.lean | `I5_paragraphsT_countsN`、`engine_paragraph_countsN`、`I5_runAtT_stepsN`、`engine_paragraph_fieldN` |
| JobsRunsAdvance.lean | `root_adr0352_i5_engine_paragraph_nextN` |
| JobsRunsNext.lean | `I5_paragraphsT_invN`、`RunInvTN`、`runCountsTN_inv`、`I5_runAtT_inv_stepsN`、`root_adr0352_i5_engine_paragraph_invN`、`root_adr0352_i5_engine_next_invN`、`root_adr0352_i5_engine_runAtT_stepsN` |
| JobsRunsStart.lean | `root_adr0352_i5_engine_runAtT_startN` |

`I5_runAtT_stepsN` の前提 `ha` は、図版の id が `idCount c + placedCount r.pre` に等しいことである。
結論の `runPlacedTN` は、脇の行の番号が `idCount c + placedCount r.pre + 1` から続くことである。

## 定理と公理

`#print axioms` の結果では、上の表の定理と `idCount_step`、`CountsN.trans`、`idCount_anchored` は、どれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`check.sh` は、四つのファイルに `sorry`、`admit`、`axiom` がないことを確かめる。

## 検証と再現

### 写しの境界

[JobsRunsAlignedBoundary.lean](../../experiments/pagination-proof/JobsRunsAlignedBoundary.lean) は、`#eval` で三つの実行を比べる。
期待値は、本体の番号付けの規則から手で書いた。

- 図版 0 の後に回り込みの図版と二つの脇の段落を置く実行は、図版の id を `idCount` の 1 とすると、本文 1 から 5、図版の列 0、`idCount` 6 を残す。置いた id は 0 から 5 を一度ずつで、`runPlacedTN` の述べるとおりである。
- 前の流れのない実行は、本文 0 から 2 を残す。
- 対照として、図版の id を本文の長さの 0 とする実行は、図版 0 と同じ id を回り込みの図版に振る。

### 本体との比較

[IdCountFonts.hs](../../experiments/pagination-proof/IdCountFonts.hs) は、実フォントの原稿を本体の `buildFlow` で組み、各単位の先頭 id（`bUnitFirsts`）を、その前に置いた行と図版の id の数と比べる。
原稿は、段落、回り込みでない図版、段落、回り込みの図版と脇の二つの段落、段落、二行の見出し、段落の順である。
置いた id の数は、本体の流れ（`bFlow`）のうち、その単位の id を持つ流れより前の流れの `flowSlotIds` の長さの和に、その流れの中で前にある id の数を足した値である。
`flowSlotIds` は golem-layout の非公開の関数なので、観測器は写しを持ち、写した十三行が BookParts.hs にそのままあることも確かめる。

結果は次のとおりである。

- 見出しより前の 8 個の単位では、先頭 id は置いた id の数に等しい。
- そのうち回り込みでない図版の後の単位では、先頭 id は本文だけの数より一つ大きい。
- 見出しの後の 1 個の単位では、先頭 id は置いた id の数より一つ大きい。二行の見出しの二つ目の行の id が数えられないためである。

再現には、check.sh と同じ cabal の環境で、プロジェクトのパッケージを読む runghc を `RUNGHC` に置く。

```sh
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh experiments/pagination-proof/IdCountFonts.hs
```

### 変異

Lean に手で入れた四つの変異は、どれも証明が失敗した。

- `idCount` から図版の列の長さを落とす変異（`idCount_step` の `omega` が失敗する）。
- `placedCount` から図版の数を落とす変異（`idCount_anchored` が失敗する）。
- `CountsN` の番号を本文の長さから振る変異（`CountsN.trans` が失敗する）。
- `runPlacedTN` の脇の行の番号から図版の id の一つを落とす変異（`I5_runAtT_stepsN` が失敗する）。

観測器に一時的に入れた二つの変異は、どちらも比較が失敗した。
一つは `slotIds` が図版の id を数えない変異、もう一つは本文だけの数が図版の id も数える変異である。
変異はコミットに含めていない。

## 残る前提と次の段

この変更で外れた前提はない。
二つ目の変更では、`JobsRunsOuter.lean` から `JobsRunsCommitted.lean` までのループの定理を `idCount` の版に移し、`OtherOk` の三つ目の条件（各流れの id が本文であること）を、各流れが取る id の数が置く id の数に等しいことに弱める。
回り込みでない図版はこの弱めた条件を満たすので、その前提が外れる見込みである。
三つ目の変更では、本文の長さで数える版の定理を消す。
