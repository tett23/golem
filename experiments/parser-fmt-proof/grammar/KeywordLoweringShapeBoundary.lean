import KeywordLoweringShape
attribute [local instance] PegModel.undeclaredEnv
#check KeywordLoweringShape.I1_keyword
#check KeywordLoweringShape.I1_kwarg
example (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : KeywordTrace.keyword Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    KeywordLoweringShape.Corresponds fields rest
      (KeywordTrace.lower (KeywordTrace.keyword Generated.pegGrammar ind fuel input)) :=
  KeywordLoweringShape.I1_keyword ind fuel input rest fields hit
example (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : KwArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    KeywordLoweringShape.Corresponds fields rest
      (KeywordTrace.lower (KwArgTrace.read Generated.pegGrammar ind fuel input)) :=
  KeywordLoweringShape.I1_kwarg ind fuel input rest fields hit
example : KeywordLoweringShape.Corresponds
    [.node "KeywordArgument" [.token "Word" "key".toList,.token "Eq" ['='],.token "Word" "cinder".toList]] [']']
    (KeywordTrace.lower (KeywordTrace.keyword Generated.pegGrammar 0 100 "key=cinder]".toList)) :=
  KeywordLoweringShape.I1_keyword 0 100 _ _ _ (by rfl)
example : KeywordLoweringShape.Corresponds
    [.node "KeywordArgument" [.token "Word" "key".toList,.token "Eq" ['='],.token "StringLit" "\"星\"".toList]] [']']
    (KeywordTrace.lower (KwArgTrace.read Generated.pegGrammar 0 100 "key=\"星\"]".toList)) :=
  KeywordLoweringShape.I1_kwarg 0 100 _ _ _ (by rfl)
example : KeywordTrace.keyword Generated.pegGrammar 0 100 "key=[=1 + 2]]".toList =
    .error "unmodeled non-token capture" := by rfl
example : KwArgTrace.read Generated.pegGrammar 0 100 "**[cinder]]".toList =
    .error "unmodeled non-reference expression" := by rfl
