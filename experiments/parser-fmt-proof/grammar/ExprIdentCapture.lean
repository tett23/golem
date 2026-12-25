import ExpressionIdentTotal
import ExprIdentTrace
import KeywordTrace
variable [PegModel.ParseEnv]
namespace ExprIdentCapture
set_option autoImplicit false
private theorem token : Generated.pegGrammar.tokens.contains "ExprIdent" = true := by decide
private theorem notInline : Generated.pegGrammar.inline.contains "ExprIdent" = false := by decide

theorem I1_generated_ident_token (initial : Char) (tail suffix : List Char) (extra : Nat)
    (head : ExpressionIdentTotal.starts initial = true)
    (valid : ∀ c ∈ tail, ExpressionIdentTotal.continues c = true)
    (boundary : ∀ c rest, suffix = c :: rest → ExpressionIdentTotal.continues c = false) :
    let front := initial :: tail
    let input := front ++ suffix
    ExprIdentTrace.capture (input.length+4+extra) input =
      .ok (some (suffix,[CstWrapper.Element.token "ExprIdent" front])) := by
  dsimp only
  have hit := (ExpressionIdentTotal.I1_ident_round_trip [] initial tail suffix extra head valid boundary).1
  simp only [List.cons_append] at hit ⊢
  unfold ExprIdentTrace.capture CstWrapper.project
  rw [hit]
  simp only
  rw [CstWrapper.wrap_token _ _ _ _ _ notInline token]
  have same := CstWrapper.consumed_append (initial::tail) suffix
  simpa only [List.cons_append] using congrArg
    (fun raw => (Except.ok (some (suffix,[CstWrapper.Element.token "ExprIdent" raw])) :
      Except String (Option (List Char × List CstWrapper.Element)))) same
theorem I1_generated_ident_lowering (initial : Char) (tail suffix : List Char) (extra : Nat)
    (head : ExpressionIdentTotal.starts initial = true)
    (valid : ∀ c ∈ tail, ExpressionIdentTotal.continues c = true)
    (boundary : ∀ c rest, suffix = c :: rest → ExpressionIdentTotal.continues c = false) :
    let input := (initial::tail) ++ suffix
    ExprIdentTrace.read (input.length+4+extra) input = .ok (some (suffix,[initial::tail])) := by
  dsimp only
  unfold ExprIdentTrace.read
  rw [I1_generated_ident_token initial tail suffix extra head valid boundary]
  rfl

theorem I1_ident_erasure (input : List Char) (fuel : Nat) :
    KeywordTrace.erase (ExprIdentTrace.capture fuel input) =
      PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input := by
  exact KeywordTrace.project_erasure _ _ _ _ _

#print axioms I1_generated_ident_token
#print axioms I1_generated_ident_lowering
#print axioms I1_ident_erasure
end ExprIdentCapture
