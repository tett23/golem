# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 脇の段落が渡す表の進み

## 対象と範囲

この文書は、[表から番号を振る脇の段落](0352-jobs-runs-aligned-dependencies.md) で前提として残した表の進み（`RunCountsT` の欄 `next`）を、本体の段落について導く。
表の進みは、段落が返す表で、次の段落の先頭 id が、段落を置いた後のカーソルまでの本文の数と等しくなることである。
基準は `aa0d42ba9dc95a0d18d5d07567ee4e4a15767d48` と、この文書と同じ変更に含める `JobsRunsAdvance.lean` である。
Lean 4.7.0 で、公開定理 7 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体の [parts](https://github.com/tett23/golem/blob/aa0d42ba9dc95a0d18d5d07567ee4e4a15767d48/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5572-L5619) は、試すたびに、確定済みの行と組み直した行を合わせた値（`combined`）を表に入れ、段落を終える試しの表（`updated`）を返す。
したがって、次の段落の先頭 id は、最後の試しが入れた値の行数で決まる。
`PhysicalPagination.parts` は状態だけを返すので、最後の試しがどれかを表せなかった。

## 定理と公理

`JobsRunsAdvance.lean` は、`parts` の写し `partsK` を定める。
`partsK` は `parts` と同じ分岐をたどり、段落を終える試しのカーソル、確定済みの行数、項目（`at'`、`before`、`start`）を状態と一緒に返す。

公開定理は次の七つで、完全名は次の名前に `JobsRunsAdvance.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `partsK_parts` | [76 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L76) | `partsK` が返す状態は `parts` の結果である。 |
| `partsK_lines` | [159 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L159) | `I5_parts_lines` の前提のもとで、`partsK` が試し `(a, b, t)` を返すなら、`before ≤ b` であり、置いた行は `base + before` からの連番で、その数は `b - before` と、その試しの組版の行数の和である。 |
| `countsFor_append` | [278 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L278) | キーの列をつないだ行数の列は、それぞれの行数の列をつないだものである。 |
| `besideFirst_value` | [283 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L283) | 脇の段落の先頭 id は、外側の走査の和に 1 を足し、前の段落の行数を足した値である。 |
| `root_adr0352_i5_first_advance` | [294 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L294) | 所有の条件 `typed`、`figure`、`earlier` と、所有者が選ぶキーの列が `before ++ i :: j :: after` であることのもとで、段落 `i` の値を変えた表での `j` の先頭 id は、元の表での `i` の先頭 id と、新しい表での `i` の行数の和である。 |
| `root_adr0352_i5_engine_paragraph_advance` | [320 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L320) | `Owned` と、所有者が選ぶキーの列で `i` の次が `j` であること（`hafter`）と、`i` の値があることと、入れる値の行数が確定済みの行数と組み直した行数の和であること（`hsize`）のもとで、本体の段落は先頭 id から `b` と組版の行数の和だけの行を置き、返す表では次のキー `j` の先頭 id がその分だけ進む。 |
| `root_adr0352_i5_engine_paragraph_next` | [348 行](../../experiments/pagination-proof/JobsRunsAdvance.lean#L348) | 同じ前提と、段落の先頭 id がカーソルまでの本文の数と等しいことのもとで、返す表での `j` の先頭 id は、段落を置いた後のカーソルまでの本文の数と等しい。 |

`hsize` は、本体の `combined` が `cLines` を確定済みの行（`committed`）と組み直した行の連結にすることに対応する。
確定済みの行数が `before` と等しいことは、本体の `countBefore = length committed` と、続きの試しが確定済みの行に置いた行数だけを足すことに対応する。
`root_adr0352_i5_engine_paragraph_next` は、`JobsRunsAligned` の `Aligned` を、段落の後のカーソルと返す表について述べたものである。

`#print axioms` の結果では、`countsFor_append` は公理に依存しない。
`besideFirst_value` は `propext` だけに、ほかの五つは標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`JobsRunsAdvance.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  P[Physical.parts] --> PP[partsK_parts]
  TW[Physical.trialWrap_placed_step] --> PL[partsK_lines]
  TM[Physical.trialWrap_moved_step] --> PL
  TV[CausalFirstIds.root_adr0352_i5_two_pass_first_value] --> BV[besideFirst_value]
  BV --> FA[first_advance]
  PU[BesideReuse.root_adr0352_i5_prior_unit_contributions_unchanged] --> FA
  SC[BesideOwnership.root_adr0352_i5_selected_count_prefix] --> FA
  CA[countsFor_append] --> FA
  HB[PartsFirstIds.root_adr0352_i5_engine_breaker_hb] --> EA[engine_paragraph_advance]
  PL --> EA
  FA --> EA
  EA --> EN[engine_paragraph_next]
```

## 検証と再現

[JobsRunsAdvanceBoundary.lean](../../experiments/pagination-proof/JobsRunsAdvanceBoundary.lean) は、閉じた比較 7 件（うち対照 1 件）と、`root_adr0352_i5_first_advance` の適用 1 件を持ち、手元で 1 秒未満で終わる。
境界の表では、図版 1 が 2 行、0 行、5 行の段落 2、3、4 を持ち、その前に 10 個の id がある。
境界は、段落が 7 行を入れたときに次のキーと二つ後のキーの先頭 id が段落の先頭 id から 7 だけ後になること、0 行を入れたときに次のキーが段落の先頭 id に留まること、段落自身と前のキーが動かないことを比べる。
対照の 1 件は、変える前の表で次のキーが古い行数で数えることを示す。
期待値は `besideFirsts` の数え方から別に書き、`decide` で比べる。
境界は `partsK` を評価しないので、`partsK` の誤りは定理の証明だけが拒否する。

`partsK` に入れた四つの変異は、すべて定理の証明で失敗した。
最初に返す試しの確定済みの行数に 1 を足す変異、続きの試しで確定済みの行数を増やさない変異、カーソルを動かした後の試しを返す変異、`checkWaits` を通さない状態を返す変異である。

本体との一致は、写した五行が Flow.hs にそのまま一度ずつあることを [check-jobs-runs-advance-shape.sh](../../experiments/pagination-proof/check-jobs-runs-advance-shape.sh) で確かめる。
五行は、`countBefore`、`combined`、段落を終える二つの `Right (updated, held)`、続きの試しの呼び出しである。
本体に一時的に入れた四つの変異は、この検査がすべて拒否した。
`combined` から確定済みの行を外す変異、二つの `Right` で `updated` でなく `current` を返す二つの変異、続きの試しで確定済みの行を 1 行多く取る変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。
`partsK` と Flow.hs の `parts` の一致は定理ではなく、`parts` の既存の照合と、この五行の検査で確かめる。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsAdvance.lean
sh experiments/pagination-proof/check-jobs-runs-advance-shape.sh
```

## 証明の穴と残る接続

「定理と公理」の節のとおり、公理の依存に証明の穴は現れなかった。
本体の段落について、表の進みは定理になった。
残る前提は次のとおりである。

- `JobsRunsAligned.RunCountsT` の欄 `next` は、どの表とどの添字の組についても表の進みを求める。本体では、表のキーの列が実行を始めるときの列と等しく、`later` の先頭が所有者の選ぶ次のキーであるときだけ成り立つ。欄 `next` をこの条件のもとに弱め、本体の表の型で `RunAtT` を組んで、`root_adr0352_i5_engine_paragraph_next` から欄を導く接続は、まだない。
- `hsize` と、段落のキーに値があること。
- 詩の表の進み（欄 `stanzaNext`）。
- 最初の脇の段落の先頭 id（`h0`）と、図版の id（`ha`）を本体の表から導く接続と、表を図版の実行の間で渡す `jobsFrom` の写し。
