import EqCaptureShape
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
example (fuel : Nat) (input rest : List Char) (children fields : List Element)
    (hit : project Generated.pegGrammar "Eq" fuel input children = .ok (some (rest,fields))) :
    input = '='::rest ∧ fields = [.token "Eq" ['=']] :=
  EqCaptureShape.I1_capture fuel input rest children fields hit
example : project Generated.pegGrammar "Eq" 3 "=λ]".toList [.node "ignored" []] =
    .ok (some ("λ]".toList,[.token "Eq" ['=']])) := by rfl
example : project Generated.pegGrammar "Eq" 3 "x]".toList [] = .ok none := by rfl
example : project Generated.pegGrammar "Eq" 2 "=]".toList [] = .error "fuel exhausted" := by rfl
