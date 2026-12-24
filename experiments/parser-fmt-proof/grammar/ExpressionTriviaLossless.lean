import CstTokenLossless
import ExpressionTriviaTraceModel
variable [PegModel.ParseEnv]
namespace ExpressionTriviaLossless
open PegModel CstWrapper KeywordTrace ExpressionTriviaTrace CstTokenLossless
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
    Lossless input (ExpressionTriviaTrace.sequence read items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have first := contract item (by simp) input
    have later : ∀ item ∈ items, ∀ source, Lossless source (read item source) :=
      fun item member => contract item (by simp [member])
    simp only [ExpressionTriviaTrace.sequence]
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

private theorem finish_lossless (name : String) (input : List Char) (result : Result)
    (inlineFlag : Generated.pegGrammar.inline.contains name = true) (child : Lossless input result) :
    Lossless input (finish Generated.pegGrammar name input result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change CstRender.render (wrap Generated.pegGrammar name input rest fields) ++ rest = input
      rw [CstRender.render_wrap,inlineFlag]
      exact child

private theorem es_supported : Supported (body "ES") := by
  change Supported (.choice [[.star (.choice [[.opt (.ref "Ws" []),.ref "ExprComment" []]]),.opt (.ref "Ws" [])]])
  apply Supported.choices
  intro items member item found
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  subst items
  simp only [List.mem_cons,List.not_mem_nil,or_false] at found
  rcases found with h | h
  · subst item
    apply Supported.repetition
    apply Supported.choices
    intro items member item found
    simp only [List.mem_cons,List.not_mem_nil,or_false] at member
    subst items
    simp only [List.mem_cons,List.not_mem_nil,or_false] at found
    rcases found with h | h
    · subst item; exact .optional _ (.token _ (by decide))
    · subst item; exact .comment
  · subst item; exact .optional _ (.token _ (by decide))

private theorem comment_supported : Supported (body "ExprComment") := by
  change Supported (.choice [[.ref "ProofComment" []],[.ref "Comment" []]])
  apply Supported.choices
  intro items member item found
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with h | h <;> subst items <;>
    simp only [List.mem_cons,List.not_mem_nil,or_false] at found <;>
    subst item <;> exact .token _ (by decide)

theorem readExpr_lossless (fuel : Nat) (expr : Expr) (input : List Char) (supported : Supported expr) :
    Lossless input (readExpr fuel expr input) := by
  induction fuel generalizing expr input with
  | zero => trivial
  | succ fuel ih =>
    cases supported with
    | token name allowed =>
      simp only [readExpr,allowed,ite_true]
      apply project_lossless
      · simp at allowed
        rcases allowed with (h | h) | h <;> subst name <;> decide
      · simp at allowed
        rcases allowed with (h | h) | h <;> subst name <;> decide
    | es =>
      change Lossless input (finish Generated.pegGrammar "ES" input (readExpr fuel (body "ES") input))
      exact finish_lossless _ _ _ (by decide) (ih _ input es_supported)
    | comment =>
      change Lossless input (finish Generated.pegGrammar "ExprComment" input (readExpr fuel (body "ExprComment") input))
      exact finish_lossless _ _ _ (by decide) (ih _ input comment_supported)
    | choices alts children =>
      simp only [readExpr]
      apply choices_lossless
      intro items member
      exact sequence_lossless _ items input (fun item found source => ih item source (children items member item found))
    | optional child supported =>
      simp only [readExpr]
      have childSafe := ih child input supported
      cases hit : readExpr fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => rfl
        | some pair => rw [hit] at childSafe; exact childSafe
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

theorem capture_lossless (fuel : Nat) (input : List Char) : Lossless input (capture fuel input) :=
  readExpr_lossless fuel _ input .es

theorem I1_capture (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := capture_lossless fuel input
  rw [hit] at all
  exact all
#print axioms I1_capture
end ExpressionTriviaLossless
