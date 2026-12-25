import VarPathLossless
attribute [local instance] PegModel.undeclaredEnv
namespace VarPathLosslessBoundary

theorem root_adr0351_i1_actual (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := VarPathLossless.I1_capture fuel input rest fields hit

theorem root_adr0351_i1_single : CstRender.render [.node "VarExpr" [.token "ExprIdent" "cinder".toList]] ++ [']'] = "cinder]".toList :=
  VarPathLossless.I1_capture 100 _ _ _ (by rfl)

theorem root_adr0351_i1_spaces : CstRender.render [.node "VarExpr" [
    .token "ExprIdent" "cinder".toList,.token "Ws" [' '],.token "Dot" ['.'],
    .token "Ws" [' '],.token "ExprIdent" "value7".toList]] ++ [']'] = "cinder . value7]".toList :=
  VarPathLossless.I1_capture 100 _ _ _ (by rfl)

theorem root_adr0351_i1_comments : CstRender.render [.node "VarExpr" [
    .token "ExprIdent" "cinder".toList,.token "Ws" [' '],.token "Comment" "%%left%%".toList,
    .token "Ws" [' '],.token "Dot" ['.'],.token "Ws" [' '],.token "ProofComment" "%%=right%%".toList,
    .token "Ws" [' '],.token "ExprIdent" "value7".toList]] ++ [']'] = "cinder %%left%% . %%=right%% value7]".toList :=
  VarPathLossless.I1_capture 100 _ _ _ (by rfl)

theorem root_adr0351_i1_unfinished_dot : CstRender.render [.node "VarExpr" [.token "ExprIdent" "cinder".toList]] ++ ".]".toList = "cinder.]".toList :=
  VarPathLossless.I1_capture 100 _ _ _ (by rfl)
end VarPathLosslessBoundary
