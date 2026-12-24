import PosArgLoweringCorrespondence
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
example (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :=
  PosArgLoweringCorrespondence.I1_capture_lower ind fuel input rest fields hit
example : ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar 0 100 "cinder]".toList) =
    .ok (some ([']'],[ArgumentTrace.Argument.positional (.word "cinder".toList)])) := by rfl
example : ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar 0 100 "\"λ\"]".toList) =
    .ok (some ([']'],[ArgumentTrace.Argument.positional (.string "λ".toList)])) := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "key=value]".toList = .ok none := by rfl
example (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    ArgumentTrace.read Generated.pegGrammar ind (fuel-2) input = .ok (some (rest,fields)) :=
  (PosArgLoweringCorrespondence.I1_capture_lower ind fuel input rest fields hit).1
