import PosArgLoweringCorrespondence
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
example (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :=
  PosArgLoweringCorrespondence.I1_capture_lower fuel input rest fields hit
example : ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar 100 "cinder]".toList) =
    .ok (some ([']'],[ArgumentTrace.Argument.positional (.word "cinder".toList)])) := by rfl
example : ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar 100 "\"λ\"]".toList) =
    .ok (some ([']'],[ArgumentTrace.Argument.positional (.string "λ".toList)])) := by rfl
example : PosArgTrace.read Generated.pegGrammar 100 "key=value]".toList = .ok none := by rfl
example (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    ArgumentTrace.read Generated.pegGrammar (fuel-2) input = .ok (some (rest,fields)) :=
  (PosArgLoweringCorrespondence.I1_capture_lower fuel input rest fields hit).1
