import ExprIdentConvertedNames
attribute [local instance] PegModel.undeclaredEnv
#check ExprIdentConvertedNames.I1_capture_names
#check ExprIdentConvertedNames.I1_capture_lower
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    ExprIdentConvertedNames.names fields = [CstWrapper.consumed input rest] :=
  ExprIdentConvertedNames.I1_capture_names fuel input rest fields hit
example : ExprIdentConvertedNames.names [.token "ExprIdent" "cinder".toList] = ["cinder".toList] := by rfl
example : ExprIdentConvertedNames.names [.token "Ident" ['x']] ≠ ExprIdentTrace.lower [.token "Ident" ['x']] := by decide
example : ExprIdentConvertedNames.names [.token "SetIdent" ['x']] ≠ ExprIdentTrace.lower [.token "SetIdent" ['x']] := by decide
example : ExprIdentConvertedNames.names [.node "VarExpr" [.token "ExprIdent" ['x']]] = [] := by rfl
example : ExprIdentConvertedNames.names [.token "Ws" [' '],.token "ExprIdent" ['_'],.token "Dot" ['.']] = [['_']] := by rfl
