import ArgumentTrace
namespace CaptureSoundness
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

def Compatible : Result → ParseResult → Prop
  | .error _,_ => True
  | .ok value,raw => raw = .ok (value.map Prod.fst)

theorem leaf_compatible (grammar : Grammar) (fuel : Nat) (name : String)
    (args : List String) (input : List Char) :
    Compatible (leaf grammar fuel name args input) (recognizeEnv grammar [] fuel (.ref name args) input) := by
  unfold leaf
  cases recognizeEnv grammar [] fuel (.ref name args) input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rfl
    | some rest =>
      simp only
      split <;> first | rfl | trivial

private theorem finish_compatible (grammar : Grammar) (name : String) (input : List Char)
    (result : Result) (raw : ParseResult) (good : Compatible result raw) :
    Compatible (finish grammar name input result) raw := by
  cases result with
  | error _ => trivial
  | ok answer => cases answer <;> exact good

private theorem single_compatible (read : Reader) (name : String) (args : List String)
    (input : List Char) (raw : ParseResult) (good : Compatible (read name args input) raw) :
    Compatible (KeywordTrace.sequence read [.ref name args] input) raw := by
  simp only [KeywordTrace.sequence]
  cases hit : read name args input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rw [hit] at good; exact good
    | some pair => rw [hit] at good; exact good

private theorem keep (step : Option (List Char) → List Expr → ParseResult)
    (alts : List (List Expr)) (rest : List Char)
    (fixed : ∀ item, step (some rest) item = .ok (some rest)) :
    alts.foldlM step (some rest) = .ok (some rest) := by
  induction alts with
  | nil => rfl
  | cons item alts ih => simpa [List.foldlM,fixed,bind,Except.bind] using ih

private theorem choice_cons (raw : List Expr → ParseResult) (items : List Expr) (alts : List (List Expr)) :
    runChoices raw (items::alts) = match raw items with
      | .ok none => runChoices raw alts
      | result => result := by
  unfold runChoices foldChoice
  simp only [List.foldlM]
  cases hit : raw items with
  | error reason => rfl
  | ok answer => cases answer with
    | none => rfl
    | some rest =>
      simp only [bind,Except.bind]
      apply keep
      intro item
      rfl

private theorem choices_compatible (read : Reader) (raw : List Expr → ParseResult)
    (alts : List (List Expr)) (input : List Char)
    (good : ∀ items ∈ alts, Compatible (KeywordTrace.sequence read items input) (raw items)) :
    Compatible (choices read alts input) (runChoices raw alts) := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    have first := good items (by simp)
    simp only [choices,choice_cons]
    cases hit : KeywordTrace.sequence read items input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change raw items = .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => exact ih (fun items member => good items (by simp [member]))
      | some pair => rfl

private theorem raw_single (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (name : String) (args : List String) (input : List Char) :
    runSequence parse bound [] [.ref name args] input = parse [] (.ref name args) input := by
  unfold runSequence
  simp only [List.foldlM]
  cases parse [] (.ref name args) input with
  | error _ => rfl
  | ok answer => cases answer <;> rfl

theorem value_compatible (fuel : Nat) (input : List Char) :
    Compatible (value Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "ArgValue" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold value
      rw [if_neg (by omega)]
      unfold body
      rw [QuotedArgumentRules.value_found]
      change Compatible (finish Generated.pegGrammar "ArgValue" input
        (choices (leaf Generated.pegGrammar fuel) QuotedArgumentRules.valueItems input)) _
      apply finish_compatible
      rw [QuotedArgumentRules.value_ref _ (fuel+1) _ _ QuotedArgumentRules.value_found]
      unfold recognizeEnv
      change Compatible (choices (leaf Generated.pegGrammar fuel) QuotedArgumentRules.valueItems input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) QuotedArgumentRules.valueItems)
      apply choices_compatible
      intro items member
      simp only [QuotedArgumentRules.valueItems,List.mem_cons,List.not_mem_nil,or_false] at member
      rcases member with rfl | rfl | rfl | rfl | rfl <;>
        rw [raw_single] <;> apply single_compatible <;> exact leaf_compatible _ _ _ _ _

private theorem argument_ref (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "Argument" []) input =
      recognizeEnv Generated.pegGrammar [] fuel (.choice [[.ref "ArgValue" []]]) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [ArgumentTrace.argument_found]

theorem argument_compatible (fuel : Nat) (input : List Char) :
    Compatible (ArgumentTrace.read Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "Argument" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold ArgumentTrace.read
      rw [if_neg (by omega)]
      unfold body
      rw [ArgumentTrace.argument_found]
      change Compatible (finish Generated.pegGrammar "Argument" input
        (choices _ [[.ref "ArgValue" []]] input)) _
      apply finish_compatible
      rw [argument_ref (fuel+1) input]
      unfold recognizeEnv
      change Compatible (choices _ [[.ref "ArgValue" []]] input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) [[.ref "ArgValue" []]])
      apply choices_compatible
      intro items member
      have eq : items = [.ref "ArgValue" []] := by simpa using member
      rw [eq,raw_single]
      apply single_compatible
      exact value_compatible fuel input

theorem I1_argument (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "Argument" []) input = .ok (some rest) := by
  have all := argument_compatible fuel input
  rw [hit] at all
  exact all
#print axioms I1_argument
end CaptureSoundness
