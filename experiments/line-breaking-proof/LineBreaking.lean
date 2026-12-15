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
    ∀ a ∈ finals, ChainOK inp ps a := by
  induction fuel generalizing actives rest with
  | zero => simp [Input.goAux] at h
  | succ fuel ih =>
    cases rest with
    | nil =>
      simp only [Input.goAux, Option.some.injEq] at h
      subst h; exact hc
    | cons b rest =>
      have hbc := (inp.mem_candidates).mp (hr b (List.mem_cons_self _ _))
      have ⟨hlt, hasc⟩ := ascending_cons_iff.mp hs
      have hrest : ∀ c ∈ rest, c ∈ inp.candidates ps.number :=
        fun c hc' => hr c (List.mem_cons_of_mem _ hc')
      simp only [Input.goAux] at h
      split at h
      · split at h
        · rename_i hallow
          split at h
          · rename_i node hpush
            obtain ⟨a, ha, p, f, g, d, rfl, hp, _, hpa, hfit⟩ :=
              L6_pushOut_spec inp ps _ actives b _ hpush
            refine ih [_] _ ?_ ?_ (ascending_filter _ (inp.candidates_ascending _)) ?_ h
            · intro x hx
              rw [mem_singleton_iff.mp hx]
              exact ⟨hc a ha, (inp.mem_candidates).mp hp, inp.before_of_lineStart_lt hpa, rfl,
                fun _ => (L4_fits_iff inp ps a p).mp hfit, fun _ => hallow,
                (by intro h; cases h)⟩
            · exact fun c hc' => (List.mem_filter.mp hc').1
            · intro x hx c hc'
              rw [mem_singleton_iff.mp hx]
              exact (List.mem_filter.mp hc').2
          · rename_i hpush
            refine ih _ rest ?_ hrest hasc ?_ h
            · intro x hx
              obtain ⟨a, ha, g, d, rfl⟩ := L8_rescue_spec inp actives b x hx
              refine ⟨hc a ha, hbc, hb a ha b (List.mem_cons_self _ _), rfl,
                fun h => absurd rfl h, (by intro h; cases h), fun _ => ⟨hallow, ?_⟩⟩
              intro c hcc hsc hcb hfits
              have := L7_pushOut_none inp ps _ actives b hpush a ha c
                ((inp.mem_candidates).mpr hcc) hcb hsc
              rw [(L4_fits_iff inp ps a c).mpr hfits] at this
              cases this
            · intro x hx c hc'
              obtain ⟨a, _, g, d, rfl⟩ := L8_rescue_spec inp actives b x hx
              simp only [Node.before, decide_eq_true_eq]
              exact hlt c hc'
        · exact ih [] rest (fun _ h => by cases h) hrest hasc (fun _ h => by cases h) h
      · refine ih _ rest ?_ hrest hasc ?_ h
        · intro x hx
          rcases L5_step_spec inp ps actives b x hx with ⟨hx, _⟩ | ⟨a, ha, f, g, d, rfl, hfe⟩
          · exact hc x hx
          · exact ⟨hc a ha, hbc, hb a ha b (List.mem_cons_self _ _), rfl,
              fun _ => (L4_fits_iff inp ps a b).mp (inp.fits_of_feasible ps a b hfe),
              (by intro h; cases h), (by intro h; cases h)⟩
        · intro x hx c hc'
          rcases L5_step_spec inp ps actives b x hx with ⟨hx, _⟩ | ⟨a, _, f, g, d, rfl, _⟩
          · exact hb x hx c (List.mem_cons_of_mem _ hc')
          · simp only [Node.before, decide_eq_true_eq]
            exact hlt c hc'

/-- L10 の帰納法。`m` は節点の後の行の始まりと残りの候補の下限で、追い出しのたびに増える。
燃料は `(n - m) * (n + 1) + 残りの候補の数` より多ければ足りる。 -/
theorem go_ne_none_measure (inp : Input) (ps : Pass) :
    ∀ (fuel : Nat) (actives : List Node) (rest : List Nat) (m : Nat),
      (∀ a ∈ actives, m ≤ a.lineStart inp) →
      (∀ c ∈ rest, m ≤ c ∧ c ∈ inp.candidates ps.number) →
      ascending rest →
      m ≤ inp.n →
      (inp.n - m) * (inp.n + 1) + rest.length < fuel →
      inp.goAux ps (inp.candidates ps.number) fuel actives rest ≠ none
  | 0, _, _, _, _, _, _, _, hf => absurd hf (Nat.not_lt_zero _)
  | _ + 1, _, [], _, _, _, _, _, _ => by simp [Input.goAux]
  | fuel + 1, actives, b :: rest, m, ha, hr, hs, hm, hf => by
    have hasc := (ascending_cons_iff.mp hs).2
    have hmb := (hr b (List.mem_cons_self _ _)).1
    have hrest : ∀ c ∈ rest, m ≤ c ∧ c ∈ inp.candidates ps.number :=
      fun c hc => hr c (List.mem_cons_of_mem _ hc)
    simp only [List.length_cons] at hf
    simp only [Input.goAux]
    split
    · split
      · split
        · rename_i node hpush
          obtain ⟨a, ha', p, f, g, d, rfl, hp, _, hpa, _⟩ :=
            L6_pushOut_spec inp ps _ actives b _ hpush
          have hpn := inp.isBreak_lt (inp.isBreak_of_isCandidate ((inp.mem_candidates).mp hp))
          have hma := ha a ha'
          have hrest' : ∀ c ∈ (inp.candidates ps.number).filter
              (fun c => (Node.brk p (a.lines + 1) f g d .pushedOut a).before c),
              p + 1 ≤ c ∧ c ∈ inp.candidates ps.number := by
            intro c hc
            have ⟨hc1, hc2⟩ := List.mem_filter.mp hc
            simp only [Node.before, decide_eq_true_eq] at hc2
            exact ⟨hc2, hc1⟩
          have hasc' := ascending_filter (fun c =>
            (Node.brk p (a.lines + 1) f g d .pushedOut a).before c) (inp.candidates_ascending ps.number)
          have hlen := ascending_length_le (m := p + 1) (n := inp.n) hasc' (fun c hc =>
            ⟨(hrest' c hc).1,
              inp.isBreak_lt (inp.isBreak_of_isCandidate ((inp.mem_candidates).mp (hrest' c hc).2))⟩)
          refine go_ne_none_measure inp ps fuel _ _ (p + 1) ?_ hrest' hasc' (by omega) ?_
          · intro x hx
            rw [mem_singleton_iff.mp hx]
            simp only [Node.lineStart]
            exact L1_after_gt inp p
          · have hk : inp.n - (p + 1) + 2 ≤ inp.n - m := by omega
            have := Nat.mul_le_mul_right (inp.n + 1) hk
            rw [Nat.add_mul] at this
            omega
        · refine go_ne_none_measure inp ps fuel _ rest m ?_ hrest hasc hm (by omega)
          intro x hx
          obtain ⟨a, _, g, d, rfl⟩ := inp.rescue_mem actives b x hx
          simp only [Node.lineStart]
          have := L1_after_gt inp b
          omega
      · exact go_ne_none_measure inp ps fuel [] rest m (fun _ h => by cases h) hrest hasc hm
          (by omega)
    · refine go_ne_none_measure inp ps fuel _ rest m ?_ hrest hasc hm (by omega)
      intro x hx
      rcases inp.step_mem ps actives b x hx with ⟨hx, _⟩ | ⟨a, _, f, g, d, rfl, _⟩
      · exact ha x hx
      · simp only [Node.lineStart]
        have := L1_after_gt inp b
        omega

/-- 停止: 燃料 `fuel` で足りる。追い出しは始まりを前へ進め、それ以外は候補を一つ消費する。 -/
theorem L10_go_terminates (inp : Input) (ps : Pass) :
    inp.goAux ps (inp.candidates ps.number) inp.fuel [.start] (inp.candidates ps.number)
      ≠ none := by
  have hasc := inp.candidates_ascending ps.number
  have hlen := ascending_length_le (m := 0) (n := inp.n) hasc (fun c hc =>
    ⟨Nat.zero_le _, inp.isBreak_lt (inp.isBreak_of_isCandidate ((inp.mem_candidates).mp hc))⟩)
  apply go_ne_none_measure inp ps _ _ _ 0 (fun _ _ => Nat.zero_le _)
    (fun c hc => ⟨Nat.zero_le _, hc⟩) hasc (Nat.zero_le _)
  unfold Input.fuel
  have := Nat.succ_mul inp.n (inp.n + 1)
  simp only [Nat.succ_eq_add_one] at this
  simp only [Nat.sub_zero] at hlen ⊢
  omega

/-- L11 の帰納法。節点は空にならず、段落の終わりの候補を消費するまで残りの候補にある。 -/
theorem go_reaches_end (inp : Input) (wf : WellFormed inp) (ps : Pass)
    (hps : ps.allowOverfull = true) :
    ∀ (fuel : Nat) (actives : List Node) (rest : List Nat) (finals : List Node),
      actives ≠ [] →
      (∀ c ∈ rest, c ∈ inp.candidates ps.number) →
      ascending rest →
      (rest ≠ [] → inp.n - 1 ∈ rest) →
      (rest = [] → ∃ e ∈ actives, e.pos? = some (inp.n - 1)) →
      inp.goAux ps (inp.candidates ps.number) fuel actives rest = some finals →
      ∃ e ∈ finals, e.pos? = some (inp.n - 1)
  | 0, _, _, _, _, _, _, _, _, h => by simp [Input.goAux] at h
  | _ + 1, actives, [], finals, _, _, _, _, he, h => by
    simp only [Input.goAux, Option.some.injEq] at h
    subst h
    exact he rfl
  | fuel + 1, actives, b :: rest, finals, hne, hr, hs, hlast, _, h => by
    have ⟨hlt, hasc⟩ := ascending_cons_iff.mp hs
    have ⟨_, hforced⟩ := inp.last_forced wf
    have hrest : ∀ c ∈ rest, c ∈ inp.candidates ps.number :=
      fun c hc => hr c (List.mem_cons_of_mem _ hc)
    have hn1 := hlast (by intro h; cases h)
    have hcase : (b = inp.n - 1 ∧ rest = []) ∨ inp.n - 1 ∈ rest := by
      rcases List.mem_cons.mp hn1 with h1 | h1
      · left
        refine ⟨h1.symm, ?_⟩
        cases rest with
        | nil => rfl
        | cons c cs =>
          have hc := hlt c (List.mem_cons_self _ _)
          have := inp.isBreak_lt (inp.isBreak_of_isCandidate
            ((inp.mem_candidates).mp (hrest c (List.mem_cons_self _ _))))
          omega
      · exact Or.inr h1
    simp only [Input.goAux] at h
    split at h
    · split at h
      · split at h
        · rename_i node hpush
          obtain ⟨a, _, p, f, g, d, rfl, _, hpb, _, _⟩ := inp.pushOut_mem ps _ actives b _ hpush
          have hbn := inp.isBreak_lt (inp.isBreak_of_isCandidate
            ((inp.mem_candidates).mp (hr b (List.mem_cons_self _ _))))
          have hlastc : inp.n - 1 ∈ (inp.candidates ps.number).filter
              (fun c => (Node.brk p (a.lines + 1) f g d .pushedOut a).before c) := by
            apply List.mem_filter.mpr
            refine ⟨(inp.mem_candidates).mpr (inp.isCandidate_of_forced wf _ hforced), ?_⟩
            simp only [Node.before, decide_eq_true_eq]
            omega
          exact go_reaches_end inp wf ps hps fuel _ _ finals (by intro h; cases h)
            (fun c hc => (List.mem_filter.mp hc).1)
            (ascending_filter _ (inp.candidates_ascending _)) (fun _ => hlastc)
            (fun h => by rw [h] at hlastc; cases hlastc) h
        · have hne' := inp.rescue_ne_nil actives b hne
          refine go_reaches_end inp wf ps hps fuel _ rest finals hne' hrest hasc ?_ ?_ h
          · intro hr'
            rcases hcase with ⟨_, h2⟩ | h2
            · exact absurd h2 hr'
            · exact h2
          · intro hr'
            rcases hcase with ⟨h1, _⟩ | h2
            · cases hres : inp.overfullRescue actives b with
              | nil => exact absurd hres hne'
              | cons x xs =>
                obtain ⟨a, _, g, d, hx⟩ :=
                  L8_rescue_spec inp actives b x (by rw [hres]; exact List.mem_cons_self _ _)
                exact ⟨x, List.mem_cons_self _ _, by rw [hx, ← h1]; rfl⟩
            · rw [hr'] at h2; cases h2
      · rename_i hallow
        exact absurd hps hallow
    · rename_i hnext
      refine go_reaches_end inp wf ps hps fuel _ rest finals hnext hrest hasc ?_ ?_ h
      · intro hr'
        rcases hcase with ⟨_, h2⟩ | h2
        · exact absurd h2 hr'
        · exact h2
      · intro hr'
        rcases hcase with ⟨h1, _⟩ | h2
        · cases hst : inp.step ps actives b with
          | nil => exact absurd hst hnext
          | cons x xs =>
            rcases L5_step_spec inp ps actives b x (by rw [hst]; exact List.mem_cons_self _ _) with
              ⟨_, hf⟩ | ⟨a, _, f, g, d, hx, _⟩
            · rw [h1, hforced] at hf; cases hf
            · exact ⟨x, List.mem_cons_self _ _, by rw [hx, ← h1]; rfl⟩
        · rw [hr'] at h2; cases h2

/-- はみ出しを許す最後の段階は、段落の終わりで分けた節点を必ず残す。 -/
theorem L11_last_pass_reaches_end (inp : Input) (wf : WellFormed inp) (ps : Pass)
    (hps : ps.allowOverfull = true) :
    ∃ finals, inp.goAux ps (inp.candidates ps.number) inp.fuel [.start]
        (inp.candidates ps.number) = some finals
      ∧ ∃ e ∈ finals, e.pos? = some (inp.n - 1) := by
  have ⟨_, hforced⟩ := inp.last_forced wf
  have hn1 : inp.n - 1 ∈ inp.candidates ps.number :=
    (inp.mem_candidates).mpr (inp.isCandidate_of_forced wf _ hforced)
  cases hg : inp.goAux ps (inp.candidates ps.number) inp.fuel [.start] (inp.candidates ps.number) with
  | none => exact absurd hg (L10_go_terminates inp ps)
  | some finals =>
    refine ⟨finals, rfl, go_reaches_end inp wf ps hps _ _ _ finals (by intro h; cases h)
      (fun _ hc => hc) (inp.candidates_ascending _) (fun _ => hn1) ?_ hg⟩
    intro h
    rw [h] at hn1
    cases hn1

/-- L12 の帰納法。残りの候補は `t` 以上の候補のすべてで、`t` より前の強制の分割は
どの節点の分割点列にもある。 -/
theorem go_forced (inp : Input) (ps : Pass)
    (hfc : ∀ i, inp.isForced i = true → inp.isCandidate ps.number i = true) :
    ∀ (fuel : Nat) (actives : List Node) (rest : List Nat) (t : Nat) (finals : List Node),
      (∀ c, c ∈ rest ↔ c ∈ inp.candidates ps.number ∧ t ≤ c) →
      ascending rest →
      (∀ a ∈ actives, ∀ i, i < t → inp.isForced i = true → i ∈ a.positions) →
      inp.goAux ps (inp.candidates ps.number) fuel actives rest = some finals →
      ∀ a ∈ finals, ∀ i, inp.isForced i = true → i ∈ a.positions
  | 0, _, _, _, _, _, _, _, h => by simp [Input.goAux] at h
  | _ + 1, actives, [], t, finals, hr, _, ha, h => by
    simp only [Input.goAux, Option.some.injEq] at h
    subst h
    intro a hfa i hi
    apply ha a hfa i _ hi
    apply Nat.lt_of_not_le
    intro hti
    have := (hr i).mpr ⟨(inp.mem_candidates).mpr (hfc i hi), hti⟩
    cases this
  | fuel + 1, actives, b :: rest, t, finals, hr, hs, ha, h => by
    have ⟨hlt, hasc⟩ := ascending_cons_iff.mp hs
    have hmin : ∀ c, inp.isCandidate ps.number c = true → t ≤ c → b ≤ c := by
      intro c hc htc
      rcases List.mem_cons.mp ((hr c).mpr ⟨(inp.mem_candidates).mpr hc, htc⟩) with h1 | h1
      · omega
      · have := hlt c h1; omega
    have htb : t ≤ b := ((hr b).mp (List.mem_cons_self _ _)).2
    have hrest : ∀ c, c ∈ rest ↔ c ∈ inp.candidates ps.number ∧ b + 1 ≤ c := by
      intro c
      constructor
      · intro hc
        exact ⟨((hr c).mp (List.mem_cons_of_mem _ hc)).1, hlt c hc⟩
      · intro ⟨hc, hbc⟩
        rcases List.mem_cons.mp ((hr c).mpr ⟨hc, by omega⟩) with h1 | h1
        · omega
        · exact h1
    -- 位置 `b` で分けた節点
    have hnew : ∀ a ∈ actives, ∀ (k f : Nat) (g : Bool) (d : Int) (r : Reason),
        ∀ i, i < b + 1 → inp.isForced i = true → i ∈ (Node.brk b k f g d r a).positions := by
      intro a hfa k f g d r i hi hfi
      simp only [Node.positions]
      apply mem_append_iff.mpr
      by_cases hti : i < t
      · exact Or.inl (ha a hfa i hti hfi)
      · have := hmin i (hfc i hfi) (by omega)
        exact Or.inr (mem_singleton_iff.mpr (by omega))
    simp only [Input.goAux] at h
    split at h
    · split at h
      · split at h
        · rename_i node hpush
          obtain ⟨a, hfa, p, f, g, d, rfl, _, hpb, _, _⟩ := inp.pushOut_mem ps _ actives b _ hpush
          refine go_forced inp ps hfc fuel _ _ (p + 1) finals ?_
            (ascending_filter _ (inp.candidates_ascending _)) ?_ h
          · intro c
            rw [List.mem_filter]
            simp only [Node.before, decide_eq_true_eq]
            constructor
            · intro ⟨h1, h2⟩; exact ⟨h1, h2⟩
            · intro ⟨h1, h2⟩; exact ⟨h1, h2⟩
          · intro x hx i hi hfi
            rw [mem_singleton_iff.mp hx]
            simp only [Node.positions]
            apply mem_append_iff.mpr
            by_cases hti : i < t
            · exact Or.inl (ha a hfa i hti hfi)
            · have := hmin i (hfc i hfi) (by omega)
              omega
        · refine go_forced inp ps hfc fuel _ rest (b + 1) finals hrest hasc ?_ h
          intro x hx
          obtain ⟨a, hfa, g, d, rfl⟩ := inp.rescue_mem actives b x hx
          exact hnew a hfa _ _ _ _ _
      · exact go_forced inp ps hfc fuel [] rest (b + 1) finals hrest hasc
          (fun _ h => by cases h) h
    · refine go_forced inp ps hfc fuel _ rest (b + 1) finals hrest hasc ?_ h
      intro x hx
      rcases L5_step_spec inp ps actives b x hx with ⟨hx, hnf⟩ | ⟨a, hfa, f, g, d, rfl, _⟩
      · intro i hi hfi
        by_cases hti : i < t
        · exact ha x hx i hti hfi
        · have := hmin i (hfc i hfi) (by omega)
          have hib : i = b := by omega
          rw [hib, hnf] at hfi
          cases hfi
      · exact hnew a hfa _ _ _ _ _

/-- 消費した後に残る節点の鎖は、強制の分割をすべて通る。 -/
theorem L12_forced_cut (inp : Input) (wf : WellFormed inp) (ps : Pass) (finals : List Node)
    (h : inp.goAux ps (inp.candidates ps.number) inp.fuel [.start]
        (inp.candidates ps.number) = some finals)
    (e : Node) (he : e ∈ finals) (hend : e.pos? = some (inp.n - 1)) :
    ∀ i, i < inp.n → inp.isForced i = true → i ∈ e.positions := by
  intro i _ hi
  exact go_forced inp ps (fun i h => inp.isCandidate_of_forced wf _ h) _ _ _ 0 finals
    (fun c => ⟨fun h => ⟨h, Nat.zero_le _⟩, fun h => h.1⟩) (inp.candidates_ascending _)
    (fun _ _ _ h => absurd h (Nat.not_lt_zero _)) h e he i hi

/-- 正しく組まれた鎖の行の数は、終わりの節点の `lines` である。 -/
theorem chain_lines_length (inp : Input) (ps : Pass) :
    ∀ (e : Node), ChainOK inp ps e → (inp.toLines e).length = e.lines
  | .start, _ => rfl
  | .brk b k f g d r prev, h => by
    have ⟨hp, _, _, hk, _⟩ := h
    simp only [Input.toLines, List.length_append, Node.lines]
    rw [chain_lines_length inp ps prev hp, hk]
    rfl

/-- 正しく組まれた鎖の行は、通常と追い出しなら収まり、はみ出しなら収まる候補がない。 -/
theorem L13_chain_lines (inp : Input) (ps : Pass) (e : Node) (h : ChainOK inp ps e) :
    ∀ k l, (inp.toLines e).get? k = some l →
      (l.reason ≠ .overfull → inp.fitsLine l.start l.stop k)
      ∧ (l.reason = .pushedOut → ps.allowOverfull = true)
      ∧ (l.reason = .overfull → ps.allowOverfull = true
          ∧ ∀ c, inp.isCandidate ps.number c = true → l.start < c → c < l.stop →
              ¬ inp.fitsLine l.start c k) := by
  induction e with
  | start => intro k l hl; simp [Input.toLines] at hl
  | brk b k' f g d r prev ih =>
    have ⟨hp, _, _, _, hfit, hpush, hover⟩ := h
    intro k l hl
    simp only [Input.toLines] at hl
    by_cases hk : k < (inp.toLines prev).length
    · rw [List.get?_append hk] at hl
      exact ih hp k l hl
    · rw [List.get?_append_right (Nat.le_of_not_lt hk)] at hl
      have hlen := chain_lines_length inp ps prev hp
      cases hkk : k - (inp.toLines prev).length with
      | succ j => rw [hkk] at hl; simp at hl
      | zero =>
        rw [hkk] at hl
        simp only [List.get?, Option.some.injEq] at hl
        subst hl
        have : k = prev.lines := by simp only [Nat.zero_eq] at hkk; omega
        subst this
        exact ⟨hfit, hpush, hover⟩

/-- 鎖の行の箱をつなぐと、段落の頭から終わりの節点の後の行の始まりまでの箱になる。 -/
theorem chain_boxes_upto (inp : Input) (ps : Pass) :
    ∀ (e : Node), ChainOK inp ps e →
      (inp.toLines e).bind (fun l => inp.boxesIn l.start l.stop) = inp.boxesIn 0 (e.lineStart inp)
  | .start, _ => by simp [Input.toLines, Node.lineStart, Input.boxesIn_empty]
  | .brk b k f g d r prev, h => by
    have ⟨hp, hc, hbef, _⟩ := h
    rw [show (Node.brk b k f g d r prev).lineStart inp = inp.after b from rfl]
    simp only [Input.toLines, List.append_bind, List.cons_bind, List.nil_bind, List.append_nil]
    rw [chain_boxes_upto inp ps prev hp]
    have hb := L1_after_gt inp b
    -- `[b, after b)` に箱はない
    have hnob : ∀ j, b ≤ j → j < inp.after b → inp.isBoxAt j = false := by
      intro j h1 h2
      by_cases hj : j = b
      · subst hj; exact L3_candidate_not_box inp _ _ hc
      · exact L2_skipped_not_box inp b j (by omega) h2
    have hafter : inp.boxesIn 0 (inp.after b) = inp.boxesIn 0 b :=
      inp.boxesIn_no_box (Nat.zero_le _) _ (Nat.le_of_lt hb) hnob
    rw [hafter]
    by_cases hsb : prev.lineStart inp ≤ b
    · exact inp.boxesIn_split (Nat.zero_le _) b hsb
    · rw [inp.boxesIn_empty (show b ≤ prev.lineStart inp by omega), List.append_nil]
      cases prev with
      | start => simp [Node.lineStart] at hsb
      | brk q _ _ _ _ _ _ =>
        simp only [Node.before, decide_eq_true_eq] at hbef
        simp only [Node.lineStart] at hsb ⊢
        apply inp.boxesIn_no_box (Nat.zero_le _) _ (by omega)
        intro j h1 h2
        by_cases hj : j = b
        · subst hj; exact L3_candidate_not_box inp _ _ hc
        · exact L2_skipped_not_box inp q j (by omega) h2

/-- 段落の終わりで分けた鎖の行は、入力の箱を順に一度ずつ持つ。 -/
theorem L14_chain_boxes (inp : Input) (ps : Pass) (e : Node) (h : ChainOK inp ps e)
    (hend : e.pos? = some (inp.n - 1)) :
    (inp.toLines e).bind (fun l => inp.boxesIn l.start l.stop) = inp.boxesIn 0 inp.n := by
  rw [chain_boxes_upto inp ps e h]
  cases e with
  | start => cases hend
  | brk b k f g d r prev =>
    simp only [Node.pos?, Option.some.injEq] at hend
    subst hend
    have hc := h.2.1
    have hn := inp.isBreak_lt (inp.isBreak_of_isCandidate hc)
    simp only [Node.lineStart]
    rw [inp.after_last (by omega)]

/-- 鎖の分割点列は狭義に増え、各点は段階の候補である。 -/
theorem L15_chain_positions (inp : Input) (ps : Pass) (e : Node) (h : ChainOK inp ps e) :
    ascending e.positions
      ∧ ∀ b ∈ e.positions, inp.isCandidate ps.number b = true := by
  have key : ∀ (e : Node), ChainOK inp ps e →
      ascending e.positions
        ∧ (∀ b ∈ e.positions, inp.isCandidate ps.number b = true)
        ∧ ∀ c, e.before c = true → ∀ x ∈ e.positions, x < c := by
    intro e
    induction e with
    | start => intro _; simp [Node.positions, ascending]
    | brk b k f g d r prev ih =>
      intro h
      have ⟨hp, hc, hbef, _⟩ := h
      have ⟨ha, hcs, hlt⟩ := ih hp
      simp only [Node.positions]
      refine ⟨ascending_append_single.mpr ⟨ha, hlt b hbef⟩, ?_, ?_⟩
      · intro x hx
        rcases mem_append_iff.mp hx with hx | hx
        · exact hcs x hx
        · rw [mem_singleton_iff.mp hx]; exact hc
      · intro c hbc x hx
        simp only [Node.before, decide_eq_true_eq] at hbc
        rcases mem_append_iff.mp hx with hx | hx
        · have := hlt b hbef x hx; omega
        · rw [mem_singleton_iff.mp hx]; exact hbc
  have ⟨h1, h2, _⟩ := key e h
  exact ⟨h1, h2⟩

/-- 一つの段階の結果は、その段階の `goAux` が残した、段落の終わりで分ける鎖から作る。 -/
theorem run_chain (inp : Input) (ps : Pass) (bs : Breaks) (h : inp.run ps = some bs) :
    ∃ finals e,
      inp.goAux ps (inp.candidates ps.number) inp.fuel [.start] (inp.candidates ps.number)
          = some finals
      ∧ e ∈ finals ∧ ChainOK inp ps e ∧ e.pos? = some (inp.n - 1)
      ∧ bs.lines = inp.toLines e ∧ bs.positions = e.positions
      ∧ bs.pass = ps.number := by
  unfold Input.run at h
  simp only at h
  split at h
  · cases h
  · rename_i finals hg
    obtain ⟨e, hbest, hbs⟩ := Option.map_eq_some'.mp h
    have he : e ∈ finals.filter (fun a => a.pos? == some (inp.n - 1)) := by
      rcases foldl_pick _ (by
          intro best x r hr
          cases best with
          | none => exact Or.inl (Option.some.inj hr).symm
          | some y =>
            simp only at hr
            split at hr
            · exact Or.inl (Option.some.inj hr).symm
            · exact Or.inr hr) _ _ _ hbest with hb | hb
      · cases hb
      · exact hb
    have ⟨hef, hpos⟩ := List.mem_filter.mp he
    have hchain := L9_go_chain inp ps _ [.start] _ finals (fun a ha => by
        rw [mem_singleton_iff.mp ha]; trivial)
      (fun _ hb => hb) (inp.candidates_ascending _) (fun a ha _ _ => by
        rw [mem_singleton_iff.mp ha]; rfl) hg e hef
    subst hbs
    exact ⟨finals, e, hg, hef, hchain, by simpa using hpos, rfl, rfl, rfl⟩

/-- 結果は、ある段階の `run` の結果である。その鎖は正しく組まれ、段落の終わりで分ける。 -/
theorem L16_result_chain (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∃ ps ∈ inp.passes, ∃ finals e,
      inp.goAux ps (inp.candidates ps.number) inp.fuel [.start] (inp.candidates ps.number)
          = some finals
      ∧ e ∈ finals ∧ ChainOK inp ps e ∧ e.pos? = some (inp.n - 1)
      ∧ bs.lines = inp.toLines e ∧ bs.positions = e.positions
      ∧ bs.pass = ps.number := by
  unfold Input.breakParagraph at h
  rcases inp.foldl_first_some _ none bs h with h1 | ⟨ps, hps, hrun⟩
  · cases h1
  · exact ⟨ps, hps, run_chain inp ps bs hrun⟩

/-! ## 結論 -/

/-- 停止と全域性: 前提を満たす入力では、どこかの段階が必ず結果を返す。 -/
theorem C1_total (inp : Input) (wf : WellFormed inp) :
    ∃ bs, inp.breakParagraph = some bs := by
  obtain ⟨finals, hg, e, he, hpos⟩ := L11_last_pass_reaches_end inp wf
    ⟨4, infPenalty - 1, inp.params.emergencyStretch, true⟩ rfl
  have hrun : inp.run ⟨4, infPenalty - 1, inp.params.emergencyStretch, true⟩ ≠ none := by
    unfold Input.run
    simp only
    rw [hg]
    simp only
    intro hn
    have hne : finals.filter (fun a => a.pos? == some (inp.n - 1)) ≠ [] := by
      intro hnil
      have := List.filter_eq_nil.mp hnil e he
      simp [hpos] at this
    cases hb : Input.best (finals.filter (fun a => a.pos? == some (inp.n - 1))) with
    | none => exact Input.best_ne_none hne hb
    | some y => rw [hb] at hn; cases hn
  cases hbp : inp.breakParagraph with
  | some bs => exact ⟨bs, rfl⟩
  | none =>
    exact absurd hbp (inp.foldl_first_some_ne_none _ none ⟨_, inp.mem_passes_last, hrun⟩)

/-- 分割点列は狭義に増え、段落の終わりで終わる。 -/
theorem C2_positions_ordered (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ascending bs.positions ∧ bs.positions.getLast? = some (inp.n - 1) := by
  obtain ⟨ps, _, finals, e, _, _, hc, hpos, _, hp, _⟩ := L16_result_chain inp bs h
  rw [hp]
  refine ⟨(L15_chain_positions inp ps e hc).1, ?_⟩
  cases e with
  | start => cases hpos
  | brk b k f g d r prev =>
    simp only [Node.pos?, Option.some.injEq] at hpos
    simp only [Node.positions]
    rw [List.getLast?_concat, hpos]

/-- 禁止点を選ばない: 分割点はすべて、成功した段階の候補である。
第一段階では、分綴のパターンの罰点で分けない。 -/
theorem C3_breaks_legal (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ b ∈ bs.positions, inp.isCandidate bs.pass b = true := by
  obtain ⟨ps, _, finals, e, _, _, hc, _, _, hp, hpass⟩ := L16_result_chain inp bs h
  rw [hp, hpass]
  exact (L15_chain_positions inp ps e hc).2

/-- 強制点を越えない: 強制の分割はすべて分割点になる。 -/
theorem C4_forced_kept (inp : Input) (wf : WellFormed inp) (bs : Breaks)
    (h : inp.breakParagraph = some bs) :
    ∀ i, i < inp.n → inp.isForced i = true → i ∈ bs.positions := by
  obtain ⟨ps, _, finals, e, hg, he, _, hpos, _, hp, _⟩ := L16_result_chain inp bs h
  rw [hp]
  exact L12_forced_cut inp wf ps finals hg e he hpos

/-- 通常の幅制約: はみ出しでない行は行長に収まる。追い出しは最後の段階だけで起きる。 -/
theorem C5_normal_fits (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ k l, bs.lines.get? k = some l →
      (l.reason ≠ .overfull → inp.fitsLine l.start l.stop k)
      ∧ (l.reason = .pushedOut → bs.pass = 4) := by
  obtain ⟨ps, hps, finals, e, _, _, hc, _, hl, _, hpass⟩ := L16_result_chain inp bs h
  intro k l hkl
  rw [hl] at hkl
  have ⟨h1, h2, _⟩ := L13_chain_lines inp ps e hc k l hkl
  exact ⟨h1, fun hr => by rw [hpass]; exact inp.pass_four hps (h2 hr)⟩

/-- 合法候補のない行: はみ出しの行は最後の段階だけで作られ、その行の始まりから
分割点までのどの候補で終えても行長に収まらない。 -/
theorem C6_overfull_without_fitting_candidate (inp : Input) (bs : Breaks)
    (h : inp.breakParagraph = some bs) :
    ∀ k l, bs.lines.get? k = some l → l.reason = .overfull →
      bs.pass = 4
      ∧ ∀ c, inp.isCandidate bs.pass c = true → l.start < c → c < l.stop →
          ¬ inp.fitsLine l.start c k := by
  obtain ⟨ps, hps, finals, e, _, _, hc, _, hl, _, hpass⟩ := L16_result_chain inp bs h
  intro k l hkl hr
  rw [hl] at hkl
  have ⟨_, _, h3⟩ := L13_chain_lines inp ps e hc k l hkl
  have ⟨ha, hno⟩ := h3 hr
  rw [hpass]
  exact ⟨inp.pass_four hps ha, hno⟩

/-- 収まらない単独の箱: 箱が一つだけの行が行長に収まらなければ、その行ははみ出しである。 -/
theorem C7_lone_box_overfull (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ k l, bs.lines.get? k = some l → (inp.boxesIn l.start l.stop).length = 1 →
      ¬ inp.fitsLine l.start l.stop k → l.reason = .overfull := by
  intro k l hkl _ hfit
  by_cases hr : l.reason = .overfull
  · exact hr
  · exact absurd ((C5_normal_fits inp bs h k l hkl).1 hr) hfit

/-- 入力の箱を順序どおり一度ずつ保存する。 -/
theorem C8_boxes_preserved (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    bs.lines.bind (fun l => inp.boxesIn l.start l.stop) = inp.boxesIn 0 inp.n := by
  obtain ⟨ps, _, finals, e, _, _, hc, hpos, hl, _, _⟩ := L16_result_chain inp bs h
  rw [hl]
  exact L14_chain_boxes inp ps e hc hpos

/-- 分綴記号と落とす空白は、元の箱と別に記録する。末尾の記号は分けた位置の罰点から
作り、分けた位置と落とした項目は箱ではない。 -/
theorem C9_marks_and_drops_apart (inp : Input) (bs : Breaks) (h : inp.breakParagraph = some bs) :
    ∀ l ∈ bs.lines,
      l.mark = inp.markAt l.stop
      ∧ inp.isBoxAt l.stop = false
      ∧ ∀ j ∈ l.dropped, inp.isBoxAt j = false := by
  obtain ⟨ps, _, finals, e, _, _, hc, _, hl, _, _⟩ := L16_result_chain inp bs h
  rw [hl]
  have shape : ∀ (e : Node), ChainOK inp ps e → ∀ l ∈ inp.toLines e,
      l.mark = inp.markAt l.stop
      ∧ inp.isCandidate ps.number l.stop = true
      ∧ l.dropped = (List.range (inp.after l.stop - (l.stop + 1))).map (· + (l.stop + 1)) := by
    intro e
    induction e with
    | start => intro _ l hl; cases hl
    | brk b k f g d r prev ih =>
      intro h l hl
      have ⟨hp, hcb, _⟩ := h
      simp only [Input.toLines] at hl
      rcases mem_append_iff.mp hl with hl | hl
      · exact ih hp l hl
      · rw [mem_singleton_iff.mp hl]
        exact ⟨rfl, hcb, rfl⟩
  intro l hl
  have ⟨hm, hcand, hd⟩ := shape e hc l hl
  refine ⟨hm, L3_candidate_not_box inp _ _ hcand, ?_⟩
  intro j hj
  rw [hd] at hj
  obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hj
  have := mem_range_iff.mp hx
  exact L2_skipped_not_box inp l.stop _ (by omega) (by omega)

end LineBreaking
