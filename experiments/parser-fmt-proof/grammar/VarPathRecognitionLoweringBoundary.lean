import VarPathRecognitionLowering
attribute [local instance] PegModel.undeclaredEnv
#check VarPathRecognitionLowering.I1_recognition_lowering
example (fuel : Nat) (input rest : List Char)
    (hit : PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input = .ok (some rest)) :
    ∃ fields children,
      VarPathTrace.capture fuel input = .ok (some (rest,fields)) ∧
      fields = [.node "VarExpr" children] ∧
      ExprIdentConvertedNames.names children = VarPathTrace.names fields :=
  VarPathRecognitionLowering.I1_recognition_lowering fuel input rest hit
example : ∃ fields children,
    VarPathTrace.capture 100 "cinder]".toList = .ok (some ([']'],fields)) ∧
    fields = [.node "VarExpr" children] ∧
    ExprIdentConvertedNames.names children = VarPathTrace.names fields :=
  VarPathRecognitionLowering.I1_recognition_lowering 100 _ _ (by rfl)
example : ∃ fields children,
    VarPathTrace.capture 100 "cinder . value7]星".toList = .ok (some ("]星".toList,fields)) ∧
    fields = [.node "VarExpr" children] ∧
    ExprIdentConvertedNames.names children = VarPathTrace.names fields :=
  VarPathRecognitionLowering.I1_recognition_lowering 100 _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "VarExpr" []) "true]".toList = .ok none := by rfl
