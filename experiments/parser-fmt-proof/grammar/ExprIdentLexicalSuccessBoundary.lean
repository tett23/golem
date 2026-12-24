import ExprIdentLexicalSuccess
attribute [local instance] PegModel.undeclaredEnv
open PegModel CstWrapper
example (fuel : Nat) (input rest : List Char)
    (hit : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input = .ok (some rest)) :
    ∃ initial tail, consumed input rest = initial :: tail ∧
      ExpressionIdentTotal.starts initial = true ∧
      ∀ c ∈ tail, ExpressionIdentTotal.continues c = true :=
  ExprIdentLexicalSuccess.I1_recognition_lexical fuel input rest hit
example : recognizeEnv Generated.pegGrammar [] 20 (.ref "ExprIdent" []) "cinder7]".toList = .ok (some [']']) := by rfl
example : recognizeEnv Generated.pegGrammar [] 20 (.ref "ExprIdent" []) "7bad]".toList = .ok none := by rfl
example : recognizeEnv Generated.pegGrammar [] 20 (.ref "ExprIdent" []) "λ]".toList = .ok none := by rfl
example : recognizeEnv Generated.pegGrammar [] 0 (.ref "ExprIdent" []) "cinder]".toList = .error "fuel exhausted" := by rfl
