import KeywordLossless
attribute [local instance] PegModel.undeclaredEnv
example (g : PegModel.Grammar) (ind fuel : Nat) (input : List Char) :
    CstTokenLossless.Lossless input (KeywordTrace.keyword g ind fuel input) :=
  KeywordLossless.keyword_lossless g ind fuel input
example (g : PegModel.Grammar) (ind fuel : Nat) (input : List Char) :
    CstTokenLossless.Lossless input (KwArgTrace.read g ind fuel input) :=
  KeywordLossless.kwarg_lossless g ind fuel input
example : KeywordTrace.keyword Generated.pegGrammar 0 100 "key=cinder]".toList =
    .ok (some ([']'],[.node "KeywordArgument" [.token "Word" "key".toList,
      .token "Eq" ['='],.token "Word" "cinder".toList]])) := by rfl
example : KwArgTrace.read Generated.pegGrammar 0 100 "key=\"星\"]".toList =
    .ok (some ([']'],[.node "KeywordArgument" [.token "Word" "key".toList,
      .token "Eq" ['='],.token "StringLit" "\"星\"".toList]])) := by rfl
example : KeywordTrace.keyword Generated.pegGrammar 0 100 "key=[=1 + 2]]".toList =
    .error "unmodeled non-token capture" := by rfl
example : KwArgTrace.read Generated.pegGrammar 0 100 "**[cinder]]".toList =
    .error "unmodeled non-reference expression" := by rfl
example : KwArgTrace.read Generated.pegGrammar 0 0 [] = .error "fuel" := by rfl
example : CstRender.render [.node "KeywordArgument" [.token "Word" "key".toList,
      .token "Eq" ['='],.token "Word" "cinder".toList]] ++ [']'] = "key=cinder]".toList :=
  KeywordLossless.I1_keyword 0 100 _ _ _ (by rfl)
example : CstRender.render [.node "KeywordArgument" [.token "Word" "key".toList,
      .token "Eq" ['='],.token "StringLit" "\"星\"".toList]] ++ [']'] = "key=\"星\"]".toList :=
  KeywordLossless.I1_kwarg 0 100 _ _ _ (by rfl)
