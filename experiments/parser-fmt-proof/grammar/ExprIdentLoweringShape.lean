import ExprIdentTrace
variable [PegModel.ParseEnv]
namespace ExprIdentLoweringShape
open CstWrapper
set_option autoImplicit false

theorem I1_capture_shape (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    fields = [.token "ExprIdent" (consumed input rest)] := by
  unfold ExprIdentTrace.capture CstWrapper.project at hit
  cases raw : PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input with
  | error reason => simp [raw,Except.map,Option.map] at hit
  | ok answer => cases answer with
    | none => simp [raw,Except.map,Option.map] at hit
    | some after =>
      have same : after = rest ∧ wrap Generated.pegGrammar "ExprIdent" input after [] = fields := by simpa [raw,Except.map,Option.map] using hit
      rcases same with ⟨rfl,rfl⟩
      exact wrap_token Generated.pegGrammar "ExprIdent" input after [] (by decide) (by decide)

theorem I1_read_value (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    ExprIdentTrace.read fuel input = .ok (some (rest,[consumed input rest])) := by
  have shape := I1_capture_shape fuel input rest fields hit
  simp [ExprIdentTrace.read,hit,shape,ExprIdentTrace.lower,Except.map,Option.map,List.filterMap]
end ExprIdentLoweringShape
#print axioms ExprIdentLoweringShape.I1_capture_shape
#print axioms ExprIdentLoweringShape.I1_read_value
