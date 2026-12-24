import ExprIdentCaptureLexical
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
example (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ initial tail, fields = [.token "ExprIdent" (initial::tail)] ∧
      ExpressionIdentTotal.starts initial = true ∧
      ∀ c ∈ tail, ExpressionIdentTotal.continues c = true :=
  ExprIdentCaptureLexical.I1_capture_lexical fuel input rest fields hit
example : ∃ initial tail, [Element.token "ExprIdent" "cinder7".toList] = [.token "ExprIdent" (initial::tail)] ∧
    ExpressionIdentTotal.starts initial = true ∧ ∀ c ∈ tail, ExpressionIdentTotal.continues c = true :=
  ExprIdentCaptureLexical.I1_capture_lexical 20 "cinder7]".toList [']'] _ (by rfl)
example : ∃ initial tail, [Element.token "ExprIdent" ['_']] = [.token "ExprIdent" (initial::tail)] ∧
    ExpressionIdentTotal.starts initial = true ∧ ∀ c ∈ tail, ExpressionIdentTotal.continues c = true :=
  ExprIdentCaptureLexical.I1_capture_lexical 20 "_]".toList [']'] _ (by rfl)
