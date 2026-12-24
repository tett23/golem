import VarPathTrace
import VarPathLoweringShape
variable [PegModel.ParseEnv]
namespace VarPathRecognitionLowering
open PegModel CstWrapper
set_option autoImplicit false

theorem I1_recognition_lowering (fuel : Nat) (input rest : List Char)
    (recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input = .ok (some rest)) :
    ∃ fields children,
      VarPathTrace.capture fuel input = .ok (some (rest,fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields := by
  have erased := VarPathTrace.I1_erasure fuel input
  rw [recognized] at erased
  cases hit : VarPathTrace.capture fuel input with
  | error reason => simp [hit,KeywordTrace.erase,Except.map,Option.map] at erased
  | ok answer => cases answer with
    | none => simp [hit,KeywordTrace.erase,Except.map,Option.map] at erased
    | some pair =>
      rcases pair with ⟨after,fields⟩
      have same : after = rest := by simpa [hit,KeywordTrace.erase,Except.map,Option.map] using erased
      subst after
      rcases VarPathLoweringShape.I1_names fuel input rest fields hit with ⟨children,shape,_,names⟩
      exact ⟨fields,children,rfl,shape,names.symm⟩
end VarPathRecognitionLowering
#print axioms VarPathRecognitionLowering.I1_recognition_lowering
#print VarPathRecognitionLowering.I1_recognition_lowering
