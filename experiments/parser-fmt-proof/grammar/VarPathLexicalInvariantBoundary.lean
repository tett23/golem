import VarPathLexicalInvariant
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
set_option autoImplicit false
example (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    ∀ name ∈ VarPathTrace.names fields, ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name :=
  VarPathLexicalInvariant.I1_all_names_lexical fuel input rest fields hit
example : ∀ name ∈ VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" "cinder7".toList]],
    ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name :=
  VarPathLexicalInvariant.I1_all_names_lexical 100 "cinder7]".toList [']'] _ (by rfl)
example : ∀ name ∈ VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" ['_'], .token "Dot" ['.'], .token "ExprIdent" "A7".toList]],
    ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name :=
  VarPathLexicalInvariant.I1_all_names_lexical 100 "_.A7]".toList [']'] _ (by rfl)
example : VarPathTrace.read 100 "7cinder]".toList = .ok none := by rfl
