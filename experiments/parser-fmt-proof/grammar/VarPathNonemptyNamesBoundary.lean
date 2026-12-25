import VarPathNonemptyNames
attribute [local instance] PegModel.undeclaredEnv
#check VarPathNonemptyNames.I1_capture_head
#check VarPathNonemptyNames.I1_names_nonempty
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ chars tail, fields = [.node "VarExpr" (.token "ExprIdent" chars :: tail)] :=
  VarPathNonemptyNames.I1_capture_head fuel input rest fields hit
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    VarPathTrace.names fields ≠ [] := VarPathNonemptyNames.I1_names_nonempty fuel input rest fields hit
example : VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" []]] ≠ [] := by decide
example : VarPathTrace.read 100 "cinder]".toList = .ok (some ([']'],["cinder".toList])) := by rfl
example : VarPathTrace.read 100 "cinder . value7]".toList = .ok (some ([']'],["cinder".toList,"value7".toList])) := by rfl
