import VarPathAllNonempty
attribute [local instance] PegModel.undeclaredEnv
#check VarPathAllNonempty.I1_all_names_nonempty
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    ∀ name ∈ VarPathTrace.names fields, name ≠ [] :=
  VarPathAllNonempty.I1_all_names_nonempty fuel input rest fields hit
example : ∀ name ∈ VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" "cinder".toList]], name ≠ [] :=
  VarPathAllNonempty.I1_all_names_nonempty 100 "cinder]".toList [']'] _ (by rfl)
example : VarPathTrace.read 100 "cinder.value7]".toList = .ok (some ([']'],["cinder".toList,"value7".toList])) := by rfl
example : VarPathTrace.read 100 "cinder %%a%% . %%=b%% value7]星".toList = .ok (some ("]星".toList,["cinder".toList,"value7".toList])) := by rfl
example : ¬ (∀ name ∈ VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" []]], name ≠ []) := by
  intro claim
  exact claim [] (by decide) rfl
