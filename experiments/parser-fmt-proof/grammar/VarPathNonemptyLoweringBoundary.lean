import VarPathNonemptyLowering
attribute [local instance] PegModel.undeclaredEnv
set_option autoImplicit false
example (fuel : Nat) (input rest : List Char)
    (recognized : PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input = .ok (some rest)) :=
  VarPathNonemptyLowering.I1_recognition_nonempty_lowering fuel input rest recognized
example := VarPathNonemptyLowering.I1_recognition_nonempty_lowering 100 "cinder.value7]".toList [']'] (by rfl)
example : ¬ (∀ name ∈ ExprIdentConvertedNames.names [.token "ExprIdent" []], name ≠ []) := by
  intro claim
  exact claim [] (by decide) rfl
