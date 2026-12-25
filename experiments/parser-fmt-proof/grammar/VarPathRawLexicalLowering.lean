import VarPathRecognitionLowering
import VarPathLexicalInvariant
variable [PegModel.ParseEnv]
namespace VarPathRawLexicalLowering
open PegModel CstWrapper
set_option autoImplicit false

theorem I1_recognition_lexical_lowering (fuel : Nat) (input rest : List Char)
    (recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input = .ok (some rest)) :
    ∃ fields children,
      VarPathTrace.capture fuel input = .ok (some (rest,fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields ∧
      ∀ name ∈ ExprIdentConvertedNames.names children,
        ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name := by
  obtain ⟨fields,children,captured,shape,names⟩ :=
    VarPathRecognitionLowering.I1_recognition_lowering fuel input rest recognized
  refine ⟨fields,children,captured,shape,names,?_⟩
  rw [names]
  exact VarPathLexicalInvariant.I1_all_names_lexical fuel input rest fields captured
end VarPathRawLexicalLowering
#print axioms VarPathRawLexicalLowering.I1_recognition_lexical_lowering
#print VarPathRawLexicalLowering.I1_recognition_lexical_lowering
