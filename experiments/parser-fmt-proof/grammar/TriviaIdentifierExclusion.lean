import ExprIdentConvertedNames
import ExpressionTriviaTraceModel
variable [PegModel.ParseEnv]
namespace TriviaIdentifierExclusion
open PegModel CstWrapper KeywordTrace ExpressionTriviaTrace
set_option autoImplicit false

def Fields (fields : List Element) : Prop :=
  ∀ field ∈ fields, ∃ name chars, field = .token name chars ∧
    (name == "Ws" || name == "Comment" || name == "ProofComment") = true
def Excluded : Result → Prop
  | .ok (some (_,fields)) => Fields fields
  | _ => True

private theorem project_excluded (name : String) (fuel : Nat) (input : List Char)
    (allowed : name == "Ws" || name == "Comment" || name == "ProofComment") :
    Excluded (project Generated.pegGrammar name fuel input []) := by
  simp at allowed
  rcases allowed with (h | h) | h <;> subst name
  all_goals
    unfold project
    split
    · trivial
    · trivial
    · rename_i rest hit
      change Fields (wrap Generated.pegGrammar _ input rest [])
      rw [wrap_token _ _ _ _ [] (by decide) (by decide)]
      intro field member
      simp only [List.mem_cons,List.not_mem_nil,or_false] at member
      subst field
      exact ⟨_,_,rfl,by decide⟩


private theorem append_excluded (input middle : List Char) (front : List Element) (result : Result)
    (first : Fields front) (later : Excluded result) :
    Excluded (appendFields front result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change Fields (front ++ fields)
      change Fields fields at later
      induction front with
      | nil => exact later
      | cons head tail ih =>
        intro field member
        simp only [List.cons_append,List.mem_cons] at member
        rcases member with equal | member
        · subst field; exact first head (by simp)
        · exact ih (fun child member => first child (by simp [member])) field member

private theorem sequence_excluded (read : Expr → List Char → Result) (items : List Expr) (input : List Char)
    (contract : ∀ item ∈ items, ∀ input, Excluded (read item input)) :
    Excluded (ExpressionTriviaTrace.sequence read items input) := by
  induction items generalizing input with
  | nil => intro field member; cases member
  | cons item items ih =>
    have first := contract item (by simp) input
    have later : ∀ item ∈ items, ∀ source, Excluded (read item source) :=
      fun item member => contract item (by simp [member])
    simp only [ExpressionTriviaTrace.sequence]
    cases hit : read item input with
    | error reason => trivial
    | ok value => cases value with
      | none => trivial
      | some pair =>
        rcases pair with ⟨rest,fields⟩
        rw [hit] at first
        exact append_excluded input rest fields _ first (ih rest later)

private theorem choices_excluded {α : Type} (read : α → Result) (items : List α) (input : List Char)
    (contract : ∀ item ∈ items, Excluded (read item)) :
    Excluded (foldChoice read items) := by
  induction items with
  | nil => trivial
  | cons item items ih =>
    have first := contract item (by simp)
    have later : ∀ item ∈ items, Excluded (read item) := fun item member => contract item (by simp [member])
    simp only [foldChoice,List.foldlM]
    cases hit : read item with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih later
      | some pair =>
        rw [hit] at first
        change Excluded (items.foldlM _ (some pair))
        clear ih contract later hit
        induction items with
        | nil => exact first
        | cons _ _ ih => exact ih

private theorem finish_excluded (name : String) (input : List Char) (result : Result)
    (inlineFlag : Generated.pegGrammar.inline.contains name = true) (child : Excluded result) :
    Excluded (finish Generated.pegGrammar name input result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change Fields (wrap Generated.pegGrammar name input rest fields)
      rw [wrap_inline _ _ _ _ _ inlineFlag]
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

theorem readExpr_excluded (fuel : Nat) (expr : Expr) (input : List Char) (supported : Supported expr) :
    Excluded (readExpr fuel expr input) := by
  induction fuel generalizing expr input with
  | zero => trivial
  | succ fuel ih =>
    cases supported with
    | token name allowed =>
      simp only [readExpr,allowed,ite_true]
      exact project_excluded name (fuel+1) input allowed
    | es =>
      change Excluded (finish Generated.pegGrammar "ES" input (readExpr fuel (body "ES") input))
      exact finish_excluded _ _ _ (by decide) (ih _ input es_supported)
    | comment =>
      change Excluded (finish Generated.pegGrammar "ExprComment" input (readExpr fuel (body "ExprComment") input))
      exact finish_excluded _ _ _ (by decide) (ih _ input comment_supported)
    | choices alts children =>
      simp only [readExpr]
      apply choices_excluded (input := input)
      intro items member
      exact sequence_excluded _ items input (fun item found source => ih item source (children items member item found))
    | optional child supported =>
      simp only [readExpr]
      have childSafe := ih child input supported
      cases hit : readExpr fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => intro field member; cases member
        | some pair => rw [hit] at childSafe; exact childSafe
    | repetition child supported =>
      simp only [readExpr]
      have childSafe := ih child input supported
      cases hit : readExpr fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => intro field member; cases member
        | some pair =>
          rcases pair with ⟨rest,fields⟩
          rw [hit] at childSafe
          simp only
          split
          · exact append_excluded input rest fields _ childSafe (ih (.star child) rest (.repetition child supported))
          · trivial

theorem capture_excluded (fuel : Nat) (input : List Char) : Excluded (capture fuel input) :=
  readExpr_excluded fuel _ input .es

theorem I1_token_tags (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    Fields fields := by
  have all := capture_excluded fuel input
  rw [hit] at all
  exact all
private theorem fields_empty (fields : List Element) (safe : Fields fields) :
    ExprIdentConvertedNames.names fields = [] ∧ ExprIdentTrace.lower fields = [] := by
  induction fields with
  | nil => exact ⟨rfl,rfl⟩
  | cons field fields ih =>
    have first := safe field (by simp)
    have tail : Fields fields := fun child member => safe child (by simp [member])
    rcases first with ⟨name,chars,rfl,allowed⟩
    simp at allowed
    rcases allowed with (h | h) | h <;> subst name
    all_goals exact ih tail

theorem I1_capture (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    ExprIdentConvertedNames.names fields = [] ∧ ExprIdentTrace.lower fields = [] :=
  fields_empty fields (I1_token_tags fuel input rest fields hit)
#print axioms I1_token_tags
#print axioms I1_capture
end TriviaIdentifierExclusion
