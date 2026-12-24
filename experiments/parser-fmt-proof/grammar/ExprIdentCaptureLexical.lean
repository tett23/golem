import ExprIdentLexicalSuccess
import ExprIdentLoweringShape
variable [PegModel.ParseEnv]
set_option autoImplicit false
namespace ExprIdentCaptureLexical
open PegModel CstWrapper

theorem I1_capture_lexical (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ initial tail, fields = [.token "ExprIdent" (initial :: tail)] ∧
      ExpressionIdentTotal.starts initial = true ∧
      ∀ c ∈ tail, ExpressionIdentTotal.continues c = true := by
  have shape := ExprIdentLoweringShape.I1_capture_shape fuel input rest fields hit
  have recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input = .ok (some rest) := by
    unfold ExprIdentTrace.capture CstWrapper.project at hit
    cases raw : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input with
    | error reason => simp [raw] at hit
    | ok answer => cases answer with
      | none => simp [raw] at hit
      | some after =>
        have same : after = rest ∧ wrap Generated.pegGrammar "ExprIdent" input after [] = fields := by simpa [raw] using hit
        simpa [same.1] using raw
  obtain ⟨initial,tail,payload,head,valid⟩ := ExprIdentLexicalSuccess.I1_recognition_lexical fuel input rest recognized
  exact ⟨initial,tail,by simpa [payload] using shape,head,valid⟩
end ExprIdentCaptureLexical
#print axioms ExprIdentCaptureLexical.I1_capture_lexical
