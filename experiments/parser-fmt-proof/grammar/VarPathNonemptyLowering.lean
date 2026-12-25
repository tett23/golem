import VarPathRecognitionLowering
import VarPathNonemptyNames
import VarPathAllNonempty
variable [PegModel.ParseEnv]
namespace VarPathNonemptyLowering
open PegModel CstWrapper
set_option autoImplicit false

theorem I1_recognition_nonempty_lowering (fuel : Nat) (input rest : List Char)
    (recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input = .ok (some rest)) :
    ∃ fields children,
      VarPathTrace.capture fuel input = .ok (some (rest,fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields ∧
      ExprIdentConvertedNames.names children ≠ [] ∧
      ∀ name ∈ ExprIdentConvertedNames.names children, name ≠ [] := by
  rcases VarPathRecognitionLowering.I1_recognition_lowering fuel input rest recognized with
    ⟨fields,children,captured,shape,names⟩
  have nonempty := VarPathNonemptyNames.I1_names_nonempty fuel input rest fields captured
  have each := VarPathAllNonempty.I1_all_names_nonempty fuel input rest fields captured
  refine ⟨fields,children,captured,shape,names,?_,?_⟩
  · rw [names]
    exact nonempty
  · rw [names]
    exact each
end VarPathNonemptyLowering
#print axioms VarPathNonemptyLowering.I1_recognition_nonempty_lowering
