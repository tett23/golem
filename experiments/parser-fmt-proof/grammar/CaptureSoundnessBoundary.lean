import CaptureSoundness
attribute [local instance] PegModel.undeclaredEnv
#check CaptureSoundness.I1_argument
example (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "Argument" ["False","ind"]) input = .ok (some rest) :=
  CaptureSoundness.I1_argument ind fuel input rest fields hit
example : PegModel.recognizeEnv Generated.pegGrammar [("ind", 0)] 100 (.ref "Argument" ["False","ind"]) "cinder]".toList =
    .ok (some [']']) := CaptureSoundness.I1_argument 0 100 _ _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [("ind", 0)] 100 (.ref "Argument" ["False","ind"]) "\"星\"]".toList =
    .ok (some [']']) := CaptureSoundness.I1_argument 0 100 _ _ _ (by rfl)
example : ArgumentTrace.read Generated.pegGrammar 0 0 [] = .error "fuel" := by rfl
example : ArgumentTrace.read Generated.pegGrammar 0 100 "[=1 + 2]]".toList =
    .error "unmodeled non-token capture" := by rfl
example : PegModel.recognizeEnv Generated.pegGrammar [("ind", 0)] 100 (.ref "Argument" ["False","ind"]) "[=1 + 2]]".toList =
    .ok (some [']']) := by rfl
