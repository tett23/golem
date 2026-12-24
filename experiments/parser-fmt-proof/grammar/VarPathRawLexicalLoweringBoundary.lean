import VarPathRawLexicalLowering
attribute [local instance] PegModel.undeclaredEnv
open PegModel CstWrapper
set_option autoImplicit false
example (fuel : Nat) (input rest : List Char)
    (recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input = .ok (some rest)) :
    ∃ fields children,
      VarPathTrace.capture fuel input = .ok (some (rest,fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields ∧
      ∀ name ∈ ExprIdentConvertedNames.names children,
        ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name :=
  VarPathRawLexicalLowering.I1_recognition_lexical_lowering fuel input rest recognized
example : ∃ fields children,
      VarPathTrace.capture 100 "cinder7]".toList = .ok (some ([']'],fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields ∧
      ∀ name ∈ ExprIdentConvertedNames.names children,
        ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name :=
  VarPathRawLexicalLowering.I1_recognition_lexical_lowering 100 "cinder7]".toList [']'] (by rfl)
example : ∃ fields children,
      VarPathTrace.capture 100 "_.A7]星".toList = .ok (some ("]星".toList,fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields ∧
      ∀ name ∈ ExprIdentConvertedNames.names children,
        ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name :=
  VarPathRawLexicalLowering.I1_recognition_lexical_lowering 100 "_.A7]星".toList "]星".toList (by rfl)
