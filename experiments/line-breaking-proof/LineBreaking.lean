/-
root ADR 0670: 行分割の命題と証明。

結論 (C) と補題 (L) の命題、定義と予定の依存関係は、指示者が 2026-12-15 に承認した
設計 (approved.txt) である。第二段で証明を書き、まだ書いていない証明は仮置きの
`sorry` のまま残す。証明だけが使う補助の定理は、`L` と `C` で始まらない名前にする。
実際の依存関係は docs/lean-dependencies.md に図で示す。
-/
import LineBreakingFacts

namespace LineBreaking

open Input

/-- 節点の鎖が、段階 `ps` の候補の上で正しく組まれている。
行の番号は、その行を終える節点の前の節点の `lines` である。 -/
def ChainOK (inp : Input) (ps : Pass) : Node → Prop
  | .start => True
  | .brk b k _ _ _ r prev =>
    ChainOK inp ps prev
      ∧ inp.isCandidate ps.number b = true
      ∧ prev.before b = true
      ∧ k = prev.lines + 1
      ∧ (r ≠ .overfull → inp.fitsLine (prev.lineStart inp) b prev.lines)
      ∧ (r = .pushedOut → ps.allowOverfull = true)
      ∧ (r = .overfull → ps.allowOverfull = true
          ∧ ∀ c, inp.isCandidate ps.number c = true → prev.lineStart inp < c → c < b →
              ¬ inp.fitsLine (prev.lineStart inp) c prev.lines)

/-! ## 補題 -/

/-- 分けた位置の後の行は、分けた位置より後から始まる。 -/
theorem L1_after_gt (inp : Input) (i : Nat) : i < inp.after i := inp.after_gt i

/-- 分けた位置と次の行の始まりのあいだで落とす項目は、箱ではない。 -/
theorem L2_skipped_not_box (inp : Input) (i j : Nat) (hij : i < j) (hj : j < inp.after i) :
    inp.isBoxAt j = false :=
  inp.skipAux_not_box inp.n (i + 1) j (by omega) hj

/-- 分割の候補は箱ではない。 -/
theorem L3_candidate_not_box (inp : Input) (pass i : Nat) (h : inp.isCandidate pass i = true) :
    inp.isBoxAt i = false :=
  inp.isBreak_not_box (inp.isBreak_of_isCandidate h)

/-- `evaluate` の「はみ出さない」は `fitsLine` と同じである。 -/
theorem L4_fits_iff (inp : Input) (ps : Pass) (a : Node) (b : Nat) :
    (inp.evaluate ps a b).fits = true ↔ inp.fitsLine (a.lineStart inp) b a.lines := by
  rw [inp.fits_eq]
  unfold Input.fitsLine
  generalize inp.natural (a.lineStart inp) b = N
  generalize inp.lineWidth a.lines = W
  generalize inp.sumOver Item.shrink (a.lineStart inp) b = S
  by_cases h1 : W - N < 0 <;> by_cases h3 : -(W - N) > S <;> simp [h1, h3] <;> omega

/-- `step` の結果は、生き残った節点か、`b` で分けた通常の節点である。
強制の分割の後には、生き残った節点はない。 -/
theorem L5_step_spec (inp : Input) (ps : Pass) (actives : List Node) (b : Nat) (node : Node)
    (h : node ∈ inp.step ps actives b) :
    (node ∈ actives ∧ inp.isForced b = false)
      ∨ ∃ a ∈ actives, ∃ f g d, node = .brk b (a.lines + 1) f g d .normal a
          ∧ (inp.evaluate ps a b).feasible = true :=
  inp.step_mem ps actives b node h

/-- 追い出しは、`b` より前の、はみ出さずに終えられる候補で行を終える。 -/
theorem L6_pushOut_spec (inp : Input) (ps : Pass) (cands : List Nat) (actives : List Node)
    (b : Nat) (node : Node) (h : inp.pushOut ps cands actives b = some node) :
    ∃ a ∈ actives, ∃ p f g d, node = .brk p (a.lines + 1) f g d .pushedOut a
      ∧ p ∈ cands ∧ p < b ∧ a.lineStart inp < p
      ∧ (inp.evaluate ps a p).fits = true :=
  inp.pushOut_mem ps cands actives b node h

/-- 追い出せないのは、どの節点からも `b` より前の候補がはみ出すときだけである。 -/
theorem L7_pushOut_none (inp : Input) (ps : Pass) (cands : List Nat) (actives : List Node)
    (b : Nat) (h : inp.pushOut ps cands actives b = none) :
    ∀ a ∈ actives, ∀ p ∈ cands, p < b → a.lineStart inp < p →
      (inp.evaluate ps a p).fits = false :=
  inp.pushOut_none ps cands actives b h

/-- はみ出しの救済は、`b` で分けたはみ出しの節点を一つ作る。 -/
theorem L8_rescue_spec (inp : Input) (actives : List Node) (b : Nat) (node : Node)
    (h : node ∈ inp.overfullRescue actives b) :
    ∃ a ∈ actives, ∃ g d, node = .brk b (a.lines + 1) 3 g d .overfull a :=
  inp.rescue_mem actives b node h

/-- 候補を順に消費するあいだ、すべての節点の鎖が正しく組まれている。 -/
theorem L9_go_chain (inp : Input) (ps : Pass) (fuel : Nat) (actives : List Node)
    (rest : List Nat) (finals : List Node)
    (hc : ∀ a ∈ actives, ChainOK inp ps a)
    (hr : ∀ b ∈ rest, b ∈ inp.candidates ps.number)
    (hs : ascending rest)
    (hb : ∀ a ∈ actives, ∀ b ∈ rest, a.before b = true)
    (h : inp.goAux ps (inp.candidates ps.number) fuel actives rest = some finals) :
    ∀ a ∈ finals, ChainOK inp ps a := by sorry

/-- 停止: 燃料 `fuel` で足りる。追い出しは始まりを前へ進め、それ以外は候補を一つ消費する。 -/
theorem L10_go_terminates (inp : Input) (ps : Pass) :
    inp.goAux ps (inp.candidates ps.number) inp.fuel [.start] (inp.candidates ps.number)
      ≠ none := by sorry

/-- はみ出しを許す最後の段階は、段落の終わりで分けた節点を必ず残す。 -/
theorem L11_last_pass_reaches_end (inp : Input) (wf : WellFormed inp) (ps : Pass)
    (hps : ps.allowOverfull = true) :
    ∃ finals, inp.goAux ps (inp.candidates ps.number) inp.fuel [.start]
        (inp.candidates ps.number) = some finals
      ∧ ∃ e ∈ finals, e.pos? = some (inp.n - 1) := by sorry

/-- 消費した後に残る節点の鎖は、強制の分割をすべて通る。 -/
theorem L12_forced_cut (inp : Input) (wf : WellFormed inp) (ps : Pass) (finals : List Node)
    (h : inp.goAux ps (inp.candidates ps.number) inp.fuel [.start]
        (inp.candidates ps.number) = some finals)
    (e : Node) (he : e ∈ finals) (hend : e.pos? = some (inp.n - 1)) :
    ∀ i, i < inp.n → inp.isForced i = true → i ∈ e.positions := by sorry

/-- 正しく組まれた鎖の行は、通常と追い出しなら収まり、はみ出しなら収まる候補がない。 -/
theorem L13_chain_lines (inp : Input) (ps : Pass) (e : Node) (h : ChainOK inp ps e) :
    ∀ k l, (inp.toLines e).get? k = some l →
      (l.reason ≠ .overfull → inp.fitsLine l.start l.stop k)
      ∧ (l.reason = .pushedOut → ps.allowOverfull = true)
      ∧ (l.reason = .overfull → ps.allowOverfull = true
          ∧ ∀ c, inp.isCandidate ps.number c = true → l.start < c → c < l.stop →
              ¬ inp.fitsLine l.start c k) := by sorry

/-- 段落の終わりで分けた鎖の行は、入力の箱を順に一度ずつ持つ。 -/
theorem L14_chain_boxes (inp : Input) (ps : Pass) (e : Node) (h : ChainOK inp ps e)
    (hend : e.pos? = some (inp.n - 1)) :
    (inp.toLines e).bind (fun l => inp.boxesIn l.start l.stop) = inp.boxesIn 0 inp.n := by sorry

/-- 鎖の分割点列は狭義に増え、各点は段階の候補である。 -/
theorem L15_chain_positions (inp : Input) (ps : Pass) (e : Node) (h : ChainOK inp ps e) :
    ascending e.positions
      ∧ ∀ b ∈ e.positions, inp.isCandidate ps.number b = true := by sorry

/-- 結果は、ある段階の `run` の結果である。その鎖は正しく組まれ、段落の終わりで分ける。 -/
theorem L16_result_chain (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∃ ps ∈ inp.passes, ∃ finals e,
      inp.goAux ps (inp.candidates ps.number) inp.fuel [.start] (inp.candidates ps.number)
          = some finals
      ∧ e ∈ finals ∧ ChainOK inp ps e ∧ e.pos? = some (inp.n - 1)
      ∧ bs.lines = inp.toLines e ∧ bs.positions = e.positions
      ∧ bs.pass = ps.number := by sorry

/-! ## 結論 -/

/-- 停止と全域性: 前提を満たす入力では、どこかの段階が必ず結果を返す。 -/
theorem C1_total (inp : Input) (wf : WellFormed inp) :
    ∃ bs, inp.breakParagraph = some bs := by sorry

/-- 分割点列は狭義に増え、段落の終わりで終わる。 -/
theorem C2_positions_ordered (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ascending bs.positions ∧ bs.positions.getLast? = some (inp.n - 1) := by sorry

/-- 禁止点を選ばない: 分割点はすべて、成功した段階の候補である。
第一段階では、分綴のパターンの罰点で分けない。 -/
theorem C3_breaks_legal (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ b ∈ bs.positions, inp.isCandidate bs.pass b = true := by sorry

/-- 強制点を越えない: 強制の分割はすべて分割点になる。 -/
theorem C4_forced_kept (inp : Input) (wf : WellFormed inp) (bs : Breaks)
    (h : inp.breakParagraph = some bs) :
    ∀ i, i < inp.n → inp.isForced i = true → i ∈ bs.positions := by sorry

/-- 通常の幅制約: はみ出しでない行は行長に収まる。追い出しは最後の段階だけで起きる。 -/
theorem C5_normal_fits (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ k l, bs.lines.get? k = some l →
      (l.reason ≠ .overfull → inp.fitsLine l.start l.stop k)
      ∧ (l.reason = .pushedOut → bs.pass = 4) := by sorry

/-- 合法候補のない行: はみ出しの行は最後の段階だけで作られ、その行の始まりから
分割点までのどの候補で終えても行長に収まらない。 -/
theorem C6_overfull_without_fitting_candidate (inp : Input) (bs : Breaks)
    (h : inp.breakParagraph = some bs) :
    ∀ k l, bs.lines.get? k = some l → l.reason = .overfull →
      bs.pass = 4
      ∧ ∀ c, inp.isCandidate bs.pass c = true → l.start < c → c < l.stop →
          ¬ inp.fitsLine l.start c k := by sorry

/-- 収まらない単独の箱: 箱が一つだけの行が行長に収まらなければ、その行ははみ出しである。 -/
theorem C7_lone_box_overfull (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ k l, bs.lines.get? k = some l → (inp.boxesIn l.start l.stop).length = 1 →
      ¬ inp.fitsLine l.start l.stop k → l.reason = .overfull := by sorry

/-- 入力の箱を順序どおり一度ずつ保存する。 -/
theorem C8_boxes_preserved (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    bs.lines.bind (fun l => inp.boxesIn l.start l.stop) = inp.boxesIn 0 inp.n := by sorry

/-- 分綴記号と落とす空白は、元の箱と別に記録する。末尾の記号は分けた位置の罰点から
作り、分けた位置と落とした項目は箱ではない。 -/
theorem C9_marks_and_drops_apart (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ l ∈ bs.lines,
      l.mark = inp.markAt l.stop
      ∧ inp.isBoxAt l.stop = false
      ∧ ∀ j ∈ l.dropped, inp.isBoxAt j = false := by sorry

end LineBreaking
