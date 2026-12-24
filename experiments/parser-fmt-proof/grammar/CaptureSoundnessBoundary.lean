import CaptureSoundness
attribute [local instance] PegModel.undeclaredEnv
#check CaptureSoundness.I1_argument
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "Argument" ["False"]) input = .ok (some rest) :=
  CaptureSoundness.I1_argument fuel input rest fields hit
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "Argument" ["False"]) "cinder]".toList =
    .ok (some [']']) := CaptureSoundness.I1_argument 100 _ _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "Argument" ["False"]) "\"星\"]".toList =
    .ok (some [']']) := CaptureSoundness.I1_argument 100 _ _ _ (by rfl)
example : ArgumentTrace.read Generated.pegGrammar 0 [] = .error "fuel" := by rfl
example : ArgumentTrace.read Generated.pegGrammar 100 "[=1 + 2]]".toList =
    .error "unmodeled non-token capture" := by rfl
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "Argument" ["False"]) "[=1 + 2]]".toList =
    .ok (some [']']) := by rfl
