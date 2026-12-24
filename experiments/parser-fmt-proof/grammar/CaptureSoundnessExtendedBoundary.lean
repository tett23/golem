import CaptureSoundnessExtended
attribute [local instance] PegModel.undeclaredEnv
#check CaptureSoundnessExtended.I1_keyword
#check CaptureSoundnessExtended.I1_kwarg
#check CaptureSoundnessExtended.I1_posarg
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : KeywordTrace.keyword Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "KeywordArgument" []) input = .ok (some rest) :=
  CaptureSoundnessExtended.I1_keyword fuel input rest fields hit
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : KwArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "KwArg" []) input = .ok (some rest) :=
  CaptureSoundnessExtended.I1_kwarg fuel input rest fields hit
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "PosArg" ["False"]) input = .ok (some rest) :=
  CaptureSoundnessExtended.I1_posarg fuel input rest fields hit
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "KeywordArgument" []) "key=cinder]".toList =
    .ok (some [']']) := CaptureSoundnessExtended.I1_keyword 100 _ _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "KwArg" []) "key=\"星\"]".toList =
    .ok (some [']']) := CaptureSoundnessExtended.I1_kwarg 100 _ _ _ (by rfl)
example : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "PosArg" ["False"]) "cinder]".toList =
    .ok (some [']']) := CaptureSoundnessExtended.I1_posarg 100 _ _ _ (by rfl)
example : PosArgTrace.read Generated.pegGrammar 100 "key=cinder]".toList = .ok none := by rfl
example : PosArgTrace.read Generated.pegGrammar 100 "%%comment%%]".toList = .ok none := by rfl
example : KwArgTrace.read Generated.pegGrammar 100 "**[cinder]]".toList =
    .error "unmodeled non-reference expression" := by rfl
example : PosArgTrace.read Generated.pegGrammar 100 "*[cinder]]".toList =
    .error "unmodeled non-token capture" := by rfl
