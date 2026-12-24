import ExprIdentLoweringShape
attribute [local instance] PegModel.undeclaredEnv
#check ExprIdentLoweringShape.I1_capture_shape
#check ExprIdentLoweringShape.I1_read_value
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    fields = [.token "ExprIdent" (CstWrapper.consumed input rest)] :=
  ExprIdentLoweringShape.I1_capture_shape fuel input rest fields hit
example : ExprIdentTrace.read 30 "cinder]".toList = .ok (some ([']'],["cinder".toList])) := by rfl
example : ExprIdentTrace.read 30 "_7星".toList = .ok (some (['星'],["_7".toList])) := by rfl
example : ExprIdentTrace.capture 30 "星]".toList = .ok none := by rfl
example : ExprIdentTrace.capture 0 [] = .error "fuel exhausted" := by rfl
