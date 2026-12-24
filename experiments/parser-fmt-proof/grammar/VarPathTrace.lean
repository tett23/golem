import VarPathTraceModel
import ExpressionTriviaTrace
import UnboundSequenceTotal
variable [PegModel.ParseEnv]
namespace VarPathTrace
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

private theorem append_erasure (fields : List Element) (result : Result) :
    erase (appendFields fields result) = erase result := by
  cases result with
  | error reason => rfl
  | ok value => cases value <;> rfl

private theorem sequence_erasure (read : Expr → List Char → Result)
    (raw : Expr → List Char → ParseResult) (items : List Expr) (input : List Char)
    (same : ∀ item ∈ items, ∀ source, erase (read item source) = raw item source) :
    erase (sequence read items input) = UnboundSequenceTotal.follow raw items input := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have head := same item (by simp) input
    have tail : ∀ item ∈ items, ∀ source, erase (read item source) = raw item source :=
      fun item member => same item (by simp [member])
    simp only [sequence,UnboundSequenceTotal.follow,←head]
    cases hit : read item input with
    | error reason => rfl
    | ok value => cases value with
      | none => rfl
      | some pair =>
        rcases pair with ⟨rest,fields⟩
        rw [append_erasure]
        exact ih rest tail

private theorem choices_erasure {α : Type} (read : α → Result) (raw : α → ParseResult)
    (items : List α) (same : ∀ item ∈ items, erase (read item) = raw item) :
    erase (foldChoice read items) = foldChoice raw items := by
  induction items with
  | nil => rfl
  | cons item items ih =>
    have head := same item (by simp)
    have tail : ∀ item ∈ items, erase (read item) = raw item := fun item member => same item (by simp [member])
    simp only [foldChoice,List.foldlM]
    cases hit : read item with
    | error reason =>
      have bad : raw item = .error reason := by rw [←head,hit]; rfl
      rw [bad]; rfl
    | ok value => cases value with
      | none =>
        have miss : raw item = .ok none := by rw [←head,hit]; rfl
        rw [miss]
        exact ih tail
      | some pair =>
        have yes : raw item = .ok (some pair.1) := by rw [←head,hit]; rfl
        rw [yes]
        change erase (items.foldlM _ (some pair)) = items.foldlM _ (some pair.1)
        clear ih same head tail hit yes
        induction items with
        | nil => rfl
        | cons _ _ ih => exact ih

private theorem fold_congr {α β : Type} (left right : α → Except String (Option β))
    (items : List α) (same : ∀ item ∈ items, left item = right item) :
    foldChoice left items = foldChoice right items := by
  induction items with
  | nil => rfl
  | cons item items ih =>
    have head := same item (by simp)
    have tail : ∀ item ∈ items, left item = right item := fun item member => same item (by simp [member])
    simp only [foldChoice,List.foldlM,head]
    cases right item with
    | error reason => rfl
    | ok value => cases value with
      | none => exact ih tail
      | some value =>
        change items.foldlM _ (some value) = items.foldlM _ (some value)
        clear ih same head tail
        induction items with
        | nil => rfl
        | cons _ _ ih => exact ih

private theorem unbound (item : Expr) (supported : Supported item) :
    ∀ name child, item ≠ .bind (some name) child := by
  cases supported <;> intros <;> simp

theorem readExpr_erasure (fuel : Nat) (expr : Expr) (input : List Char)
    (supported : Supported expr) :
    erase (readExpr fuel expr input) = recognizeEnv Generated.pegGrammar [] fuel expr input := by
  induction fuel generalizing expr input with
  | zero => rfl
  | succ fuel ih =>
    cases supported with
    | reference name allowed =>
      by_cases es : name = "ES"
      · subst name
        change erase (ExpressionTriviaTrace.capture (fuel+1) input) = _
        exact ExpressionTriviaTrace.I1_erasure _ _
      · have notEs : (name == "ES") = false := by
          cases h : name == "ES" with
          | false => rfl
          | true => exact False.elim (es (eq_of_beq h))
        have leaf : (name == "Dot" || name == "ExprIdent") = true := by simpa [notEs] using allowed
        simp only [readExpr,notEs,ite_false,leaf,ite_true]
        exact project_erasure _ _ _ _ _
    | negative child =>
      simp only [readExpr]
      cases recognizeEnv Generated.pegGrammar [] (fuel+1) (.notPred child) input with
      | error reason => rfl
      | ok value => cases value <;> rfl
    | choices alts children =>
      simp only [readExpr]
      rw [choices_erasure (raw := fun items =>
        UnboundSequenceTotal.follow (recognizeEnv Generated.pegGrammar [] fuel) items input)
        _ alts (fun items member => sequence_erasure _ _ items input
          (fun item found source => ih item source (children items member item found)))]
      change foldChoice _ alts = foldChoice (fun items => runSequence _ _ [] items input) alts
      apply fold_congr
      intro items member
      exact (UnboundSequenceTotal.sequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) _ [] items input
        (fun item found => unbound item (children items member item found))).symm
    | repetition child supported =>
      simp only [readExpr]
      have childEq := ih child input supported
      change _ = (match recognizeEnv Generated.pegGrammar [] fuel child input with
        | .error reason => .error reason
        | .ok none => .ok (some input)
        | .ok (some rest) => if rest.length < input.length then
            recognizeEnv Generated.pegGrammar [] fuel (.star child) rest
          else .error "zero-width repetition")
      rw [←childEq]
      cases hit : readExpr fuel child input with
      | error reason => rfl
      | ok value => cases value with
        | none => rfl
        | some pair =>
          rcases pair with ⟨rest,fields⟩
          change erase (if rest.length < input.length then _ else _) =
            if rest.length < input.length then _ else _
          split
          · rw [append_erasure]; exact ih (.star child) rest (.repetition child supported)
          · rfl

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

theorem I1_erasure (fuel : Nat) (input : List Char) :
    erase (capture fuel input) =
      recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input := by
  cases fuel with
  | zero => rfl
  | succ fuel =>
    have raw : recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "VarExpr" []) input =
        recognizeEnv Generated.pegGrammar [] fuel (.choice (rule.alts.map Alt.items)) input := by rfl
    rw [raw]
    change erase (finish Generated.pegGrammar "VarExpr" input _) = _
    have finished (result : Result) : erase (finish Generated.pegGrammar "VarExpr" input result) = erase result := by
      cases result with
      | error reason => rfl
      | ok value => cases value <;> rfl
    rw [finished]
    exact readExpr_erasure fuel _ input actual_supported

#print axioms I1_erasure
end VarPathTrace
