import CaptureSoundness
import KwArgTraceModel
import PosArgTrace
import UnboundSequenceTotal
namespace CaptureSoundnessExtended
open PegModel CstWrapper KeywordTrace CaptureSoundness
set_option autoImplicit false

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

private theorem sequence_compatible (read : Reader) (raw : Expr → List Char → ParseResult)
    (contract : ∀ name args input, Compatible (read name args input) (raw (.ref name args) input))
    (items : List Expr) (input : List Char) :
    Compatible (KeywordTrace.sequence read items input) (UnboundSequenceTotal.follow raw items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    cases item <;> try trivial
    case ref name args =>
      have first := contract name args input
      simp only [KeywordTrace.sequence,UnboundSequenceTotal.follow]
      cases hit : read name args input with
      | error _ => trivial
      | ok answer =>
        rw [hit] at first
        change raw (.ref name args) input = .ok (answer.map Prod.fst) at first
        rw [first]
        cases answer with
        | none => rfl
        | some pair =>
          rcases pair with ⟨after,fields⟩
          have later := ih after
          simp only
          cases tailHit : KeywordTrace.sequence read items after with
          | error _ => trivial
          | ok tailAnswer =>
            rw [tailHit] at later
            cases tailAnswer <;> exact later

private theorem choice_follow_compatible (read : Reader) (raw : Expr → List Char → ParseResult)
    (contract : ∀ name args input, Compatible (read name args input) (raw (.ref name args) input))
    (alts : List (List Expr)) (input : List Char) :
    Compatible (choices read alts input)
      (runChoices (fun items => UnboundSequenceTotal.follow raw items input) alts) := by
  apply choices_compatible
  intro items _
  exact sequence_compatible read raw contract items input

private theorem choices_unbound (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (alts : List (List Expr)) (input : List Char)
    (unbound : ∀ items ∈ alts, ∀ item ∈ items, ∀ name child, item ≠ .bind (some name) child) :
    runChoices (fun items => runSequence parse bound [] items input) alts =
      runChoices (fun items => UnboundSequenceTotal.follow (parse []) items input) alts := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    rw [choice_cons,choice_cons,UnboundSequenceTotal.sequence _ _ _ _ _ (unbound items (by simp))]
    cases UnboundSequenceTotal.follow (parse []) items input with
    | error _ => rfl
    | ok answer => cases answer with
      | some _ => rfl
      | none => exact ih (fun items member => unbound items (by simp [member]))

theorem keyword_compatible (fuel : Nat) (input : List Char) :
    Compatible (keyword Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "KeywordArgument" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold keyword
      rw [if_neg (by omega)]
      unfold body
      rw [QuotedArgumentRules.keyword_found]
      change Compatible (finish Generated.pegGrammar "KeywordArgument" input
        (choices _ [QuotedArgumentRules.keywordItems] input)) _
      apply finish_compatible
      rw [QuotedArgumentRules.keyword_ref _ (fuel+1) _ _ QuotedArgumentRules.keyword_found]
      unfold recognizeEnv
      change Compatible (choices _ [QuotedArgumentRules.keywordItems] input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) [QuotedArgumentRules.keywordItems])
      rw [choices_unbound _ _ _ _ (by
        intro items member item memberItem name child
        have eq : items = QuotedArgumentRules.keywordItems := by simpa using member
        subst items
        simp only [QuotedArgumentRules.keywordItems,List.mem_cons,List.not_mem_nil,or_false] at memberItem
        rcases memberItem with rfl | rfl | rfl <;> intro h <;> cases h)]
      apply choice_follow_compatible
      intro name args source
      split
      · rename_i selected
        have both : name = "ArgValue" ∧ args = [] := by cases args <;> simpa [List.isEmpty] using selected
        rcases both with ⟨rfl,rfl⟩
        exact value_compatible fuel source
      · exact leaf_compatible _ _ _ _ _

private def kwargItems : List (List Expr) :=
  [[.ref "KeywordArgument" []],[.andPred (.lit "**[" "'**['"),.ref "SplatArgument" []]]
private theorem kwarg_ref (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "KwArg" []) input =
      recognizeEnv Generated.pegGrammar [] fuel (.choice kwargItems) input := by rfl

theorem kwarg_compatible (fuel : Nat) (input : List Char) :
    Compatible (KwArgTrace.read Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "KwArg" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold KwArgTrace.read
      rw [if_neg (by omega)]
      unfold body
      change Compatible (finish Generated.pegGrammar "KwArg" input
        (choices _ kwargItems input)) _
      apply finish_compatible
      rw [kwarg_ref (fuel+1) input]
      unfold recognizeEnv
      change Compatible (choices _ kwargItems input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) kwargItems)
      rw [choices_unbound _ _ _ _ (by
        intro items member item memberItem name child
        simp only [kwargItems,List.mem_cons,List.not_mem_nil,or_false] at member
        rcases member with rfl | rfl <;>
          simp only [List.mem_cons,List.not_mem_nil,or_false] at memberItem
        · subst item; intro h; cases h
        · rcases memberItem with rfl | rfl <;> intro h <;> cases h)]
      apply choice_follow_compatible
      intro name args source
      split
      · rename_i selected
        have both : name = "KeywordArgument" ∧ args = [] := by cases args <;> simpa [List.isEmpty] using selected
        rcases both with ⟨rfl,rfl⟩
        exact keyword_compatible fuel source
      · exact leaf_compatible _ _ _ _ _

private theorem expression_compatible (fuel : Nat) (read : Reader)
    (contract : ∀ name args input, Compatible (read name args input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref name args) input))
    (expr : Expr) (input : List Char) :
    Compatible (PosArgTrace.expression Generated.pegGrammar fuel read expr input)
      (recognizeEnv Generated.pegGrammar [] fuel expr input) := by
  cases expr <;> try trivial
  case ref name args => exact contract name args input
  case notPred child =>
    simp only [PosArgTrace.expression]
    cases recognizeEnv Generated.pegGrammar [] fuel (.notPred child) input with
    | error _ => trivial
    | ok answer => cases answer <;> rfl

private theorem pos_sequence (fuel : Nat) (read : Reader)
    (contract : ∀ name args input, Compatible (read name args input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref name args) input))
    (items : List Expr) (input : List Char) :
    Compatible (PosArgTrace.sequence Generated.pegGrammar fuel read items input)
      (UnboundSequenceTotal.follow (recognizeEnv Generated.pegGrammar [] fuel) items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have first := expression_compatible fuel read contract item input
    simp only [PosArgTrace.sequence,UnboundSequenceTotal.follow]
    cases hit : PosArgTrace.expression Generated.pegGrammar fuel read item input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change recognizeEnv Generated.pegGrammar [] fuel item input = .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => rfl
      | some pair =>
        rcases pair with ⟨after,fields⟩
        have later := ih after
        simp only
        cases tailHit : PosArgTrace.sequence Generated.pegGrammar fuel read items after with
        | error _ => trivial
        | ok tailAnswer => rw [tailHit] at later; cases tailAnswer <;> exact later

private theorem pos_choices (fuel : Nat) (read : Reader)
    (contract : ∀ name args input, Compatible (read name args input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref name args) input))
    (alts : List (List Expr)) (input : List Char) :
    Compatible (PosArgTrace.choices Generated.pegGrammar fuel read alts input)
      (runChoices (fun items => UnboundSequenceTotal.follow
        (recognizeEnv Generated.pegGrammar [] fuel) items input) alts) := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    have first := pos_sequence fuel read contract items input
    simp only [PosArgTrace.choices,choice_cons]
    cases hit : PosArgTrace.sequence Generated.pegGrammar fuel read items input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change UnboundSequenceTotal.follow (recognizeEnv Generated.pegGrammar [] fuel) items input =
        .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => exact ih
      | some pair => rfl

private theorem posarg_ref (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "PosArg" []) input =
      recognizeEnv Generated.pegGrammar [] fuel (.choice PosArgTrace.branches) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [PosArgTrace.posarg_found]

theorem posarg_compatible (fuel : Nat) (input : List Char) :
    Compatible (PosArgTrace.read Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "PosArg" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold PosArgTrace.read
      rw [if_neg (by omega),PosArgTrace.posarg_found]
      change Compatible (finish Generated.pegGrammar "PosArg" input
        (PosArgTrace.choices Generated.pegGrammar fuel _ PosArgTrace.branches input)) _
      apply finish_compatible
      rw [posarg_ref (fuel+1) input]
      unfold recognizeEnv
      change Compatible (PosArgTrace.choices Generated.pegGrammar fuel _ PosArgTrace.branches input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) PosArgTrace.branches)
      rw [choices_unbound _ _ _ _ (by
        intro items member item memberItem name child
        simp only [PosArgTrace.branches,List.mem_cons,List.not_mem_nil,or_false] at member
        rcases member with rfl | rfl <;>
          simp only [List.mem_cons,List.not_mem_nil,or_false] at memberItem <;>
          rcases memberItem with rfl | rfl | rfl | rfl <;>
          intro h <;> cases h)]
      apply pos_choices
      intro name args source
      split
      · rename_i selected
        have both : name = "Argument" ∧ args = [] := by cases args <;> simpa [List.isEmpty] using selected
        rcases both with ⟨rfl,rfl⟩
        exact argument_compatible fuel source
      · exact leaf_compatible _ _ _ _ _

theorem I1_keyword (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : keyword Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "KeywordArgument" []) input = .ok (some rest) := by
  have all := keyword_compatible fuel input
  rw [hit] at all
  exact all

theorem I1_kwarg (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : KwArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "KwArg" []) input = .ok (some rest) := by
  have all := kwarg_compatible fuel input
  rw [hit] at all
  exact all

theorem I1_posarg (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "PosArg" []) input = .ok (some rest) := by
  have all := posarg_compatible fuel input
  rw [hit] at all
  exact all
#print axioms I1_keyword
#print axioms I1_kwarg
#print axioms I1_posarg
end CaptureSoundnessExtended
