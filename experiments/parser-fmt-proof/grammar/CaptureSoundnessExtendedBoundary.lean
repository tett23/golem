import CaptureSoundnessExtended
attribute [local instance] PegModel.undeclaredEnv
#check CaptureSoundnessExtended.I1_keyword
#check CaptureSoundnessExtended.I1_kwarg
#check CaptureSoundnessExtended.I1_posarg
example (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : KeywordTrace.keyword Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "KeywordArgument" ["ind"]) input = .ok (some rest) :=
  CaptureSoundnessExtended.I1_keyword ind fuel input rest fields hit
example (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : KwArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "KwArg" ["ind"]) input = .ok (some rest) :=
  CaptureSoundnessExtended.I1_kwarg ind fuel input rest fields hit
example (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : PosArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "PosArg" ["False","ind"]) input = .ok (some rest) :=
  CaptureSoundnessExtended.I1_posarg ind fuel input rest fields hit
example : PegModel.recognizeEnv Generated.pegGrammar [("ind", 0)] 100 (.ref "KeywordArgument" ["ind"]) "key=cinder]".toList =
    .ok (some [']']) := CaptureSoundnessExtended.I1_keyword 0 100 _ _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [("ind", 0)] 100 (.ref "KwArg" ["ind"]) "key=\"星\"]".toList =
    .ok (some [']']) := CaptureSoundnessExtended.I1_kwarg 0 100 _ _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [("ind", 0)] 100 (.ref "PosArg" ["False","ind"]) "cinder]".toList =
    .ok (some [']']) := CaptureSoundnessExtended.I1_posarg 0 100 _ _ _ (by rfl)
example : PosArgTrace.read Generated.pegGrammar 0 100 "key=cinder]".toList = .ok none := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "%%comment%%]".toList = .ok none := by rfl
example : KwArgTrace.read Generated.pegGrammar 0 100 "**[cinder]]".toList =
    .error "unmodeled non-reference expression" := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "*[cinder]]".toList =
    .error "unmodeled non-token capture" := by rfl
