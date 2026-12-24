import ExprIdentPayloadNonempty
attribute [local instance] PegModel.undeclaredEnv
#check ExprIdentPayloadNonempty.I1_recognition_nonempty
#check ExprIdentPayloadNonempty.I1_capture_nonempty
example (fuel : Nat) (input rest : List Char)
    (hit : PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input = .ok (some rest)) :
    CstWrapper.consumed input rest ≠ [] := ExprIdentPayloadNonempty.I1_recognition_nonempty fuel input rest hit
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ chars, fields = [.token "ExprIdent" chars] ∧ chars ≠ [] :=
  ExprIdentPayloadNonempty.I1_capture_nonempty fuel input rest fields hit
example : CstWrapper.consumed "a]".toList [']'] ≠ [] :=
  ExprIdentPayloadNonempty.I1_recognition_nonempty 30 _ _ (by rfl)
example : ExprIdentTrace.capture 30 "_7星".toList = .ok (some (['星'],[.token "ExprIdent" "_7".toList])) := by rfl
example : ExprIdentTrace.capture 30 [] = .ok none := by rfl
example : ExprIdentTrace.capture 0 "a".toList = .error "fuel exhausted" := by rfl
