import ExpressionTriviaLossless
import VarPathTraceModel
variable [PegModel.ParseEnv]
namespace VarPathLossless
open PegModel CstWrapper KeywordTrace VarPathTrace CstTokenLossless
set_option autoImplicit false

private theorem append_lossless (input middle : List Char) (front : List Element) (result : Result)
    (first : CstRender.render front ++ middle = input) (later : Lossless middle result) :
    Lossless input (appendFields front result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change CstRender.render (front ++ fields) ++ rest = input
      change CstRender.render fields ++ rest = middle at later
      rw [CstRender.render_append,List.append_assoc,later,first]

private theorem sequence_lossless (read : Expr → List Char → Result) (items : List Expr) (input : List Char)
    (contract : ∀ item ∈ items, ∀ input, Lossless input (read item input)) :
    Lossless input (VarPathTrace.sequence read items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have first := contract item (by simp) input
    have later : ∀ item ∈ items, ∀ source, Lossless source (read item source) :=
      fun item member => contract item (by simp [member])
    simp only [VarPathTrace.sequence]
    cases hit : read item input with
    | error reason => trivial
    | ok value => cases value with
      | none => trivial
      | some pair =>
        rcases pair with ⟨rest,fields⟩
        rw [hit] at first
        exact append_lossless input rest fields _ first (ih rest later)

private theorem choices_lossless {α : Type} (read : α → Result) (items : List α) (input : List Char)
    (contract : ∀ item ∈ items, Lossless input (read item)) :
    Lossless input (foldChoice read items) := by
  induction items with
  | nil => trivial
  | cons item items ih =>
    have first := contract item (by simp)
    have later : ∀ item ∈ items, Lossless input (read item) := fun item member => contract item (by simp [member])
    simp only [foldChoice,List.foldlM]
    cases hit : read item with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih later
      | some pair =>
        rw [hit] at first
        change Lossless input (items.foldlM _ (some pair))
        clear ih contract later hit
        induction items with
        | nil => exact first
        | cons _ _ ih => exact ih

private theorem actual_supported : Supported (.choice (rule.alts.map Alt.items)) := by
  change Supported (.choice [[.notPred (.ref "Keyword" []), .ref "ExprIdent" [],
    .star (.choice [[.ref "ES" [], .ref "Dot" [], .ref "ES" [], .ref "ExprIdent" []]])]])
  apply Supported.choices
  intro items member item found
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  subst items
  simp only [List.mem_cons,List.not_mem_nil,or_false] at found
  rcases found with h | h | h
  · subst item; exact .negative _
  · subst item; exact .reference _ (by decide)
  · subst item
    apply Supported.repetition
    apply Supported.choices
    intro items member item found
    simp only [List.mem_cons,List.not_mem_nil,or_false] at member
    subst items
    simp only [List.mem_cons,List.not_mem_nil,or_false] at found
    rcases found with h | h | h | h <;> subst item <;> exact .reference _ (by decide)

theorem readExpr_lossless (fuel : Nat) (expr : Expr) (input : List Char) (supported : Supported expr) :
    Lossless input (readExpr fuel expr input) := by
  induction fuel generalizing expr input with
  | zero => trivial
  | succ fuel ih =>
    cases supported with
    | reference name allowed =>
      by_cases es : name = "ES"
      · subst name
        change Lossless input (ExpressionTriviaTrace.capture (fuel+1) input)
        exact ExpressionTriviaLossless.capture_lossless _ _
      · have notEs : (name == "ES") = false := by
          cases h : name == "ES" with
          | false => rfl
          | true => exact False.elim (es (eq_of_beq h))
        have leaf : (name == "Dot" || name == "ExprIdent") = true := by simpa [notEs] using allowed
        simp only [readExpr,notEs,ite_false,leaf,ite_true]
        apply project_lossless
        · simp at leaf
          rcases leaf with h | h <;> subst name <;> decide
        · simp at leaf
          rcases leaf with h | h <;> subst name <;> decide
    | negative child =>
      change Lossless input ((match recognizeEnv Generated.pegGrammar [] fuel child input with
        | .error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
        | .ok none => Except.ok (some input)
        | .ok (some _) => Except.ok none).map (Option.map fun rest => (rest,[])))
      cases recognizeEnv Generated.pegGrammar [] fuel child input with
      | error reason =>
        simp only
        split
        · rfl
        · trivial
      | ok value => cases value with
        | none => rfl
        | some rest => trivial
    | choices alts children =>
      simp only [readExpr]
      apply choices_lossless
      intro items member
      exact sequence_lossless _ items input (fun item found source => ih item source (children items member item found))
    | repetition child supported =>
      simp only [readExpr]
      have childSafe := ih child input supported
      cases hit : readExpr fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => rfl
        | some pair =>
          rcases pair with ⟨rest,fields⟩
          rw [hit] at childSafe
          simp only
          split
          · exact append_lossless input rest fields _ childSafe (ih (.star child) rest (.repetition child supported))
          · trivial

private theorem finish_lossless (input : List Char) (result : Result) (child : Lossless input result) :
    Lossless input (finish Generated.pegGrammar "VarExpr" input result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change CstRender.render (wrap Generated.pegGrammar "VarExpr" input rest fields) ++ rest = input
      rw [CstRender.render_wrap]
      exact child

theorem capture_lossless (fuel : Nat) (input : List Char) : Lossless input (capture fuel input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => exact finish_lossless input _ (readExpr_lossless fuel _ input actual_supported)

theorem I1_capture (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := capture_lossless fuel input
  rw [hit] at all
  exact all
#print axioms I1_capture
end VarPathLossless
