import VarPathLoweringShape
attribute [local instance] PegModel.undeclaredEnv
#check VarPathLoweringShape.I1_capture_shape
#check VarPathLoweringShape.I1_names
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ children, fields = [.node "VarExpr" children] ∧ VarPathLoweringShape.Fields children :=
  VarPathLoweringShape.I1_capture_shape fuel input rest fields hit
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ children, fields = [.node "VarExpr" children] ∧ VarPathLoweringShape.Fields children ∧
      VarPathTrace.names fields = ExprIdentConvertedNames.names children :=
  VarPathLoweringShape.I1_names fuel input rest fields hit
example : VarPathTrace.read 100 "cinder]".toList = .ok (some ([']'],["cinder".toList])) := by rfl
example : VarPathTrace.read 100 "cinder.value7]星".toList = .ok (some ("]星".toList,["cinder".toList,"value7".toList])) := by rfl
example : VarPathTrace.read 100 "cinder %%a%% . %%=b%% value7]".toList = .ok (some ([']'],["cinder".toList,"value7".toList])) := by rfl
example : ExprIdentConvertedNames.names [.token "Ident" ['x']] ≠ ExprIdentTrace.lower [.token "Ident" ['x']] := by decide
example : ExprIdentConvertedNames.names [.token "SetIdent" ['x']] ≠ ExprIdentTrace.lower [.token "SetIdent" ['x']] := by decide
