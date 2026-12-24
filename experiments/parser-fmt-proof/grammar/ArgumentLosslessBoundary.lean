import ArgumentLossless
attribute [local instance] PegModel.undeclaredEnv
namespace ArgumentLosslessBoundary

theorem root_adr0351_i1_all_grammars (grammar : PegModel.Grammar) (fuel : Nat) (input : List Char) :
    CstTokenLossless.Lossless input (ArgumentTrace.read grammar fuel input) :=
  ArgumentLossless.read_lossless grammar fuel input

theorem root_adr0351_i1_actual (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := ArgumentLossless.I1_capture fuel input rest fields hit

theorem root_adr0351_i1_string :
    CstRender.render [.node "Argument" [.token "StringLit" "\"x\"".toList]] ++ [']'] = "\"x\"]".toList :=
  ArgumentLossless.I1_capture 100 _ _ _ (by rfl)
theorem root_adr0351_i1_word :
    CstRender.render [.node "Argument" [.token "Word" "cinder".toList]] ++ [']'] = "cinder]".toList :=
  ArgumentLossless.I1_capture 100 _ _ _ (by rfl)
theorem root_adr0351_i1_empty_string :
    CstRender.render [.node "Argument" [.token "StringLit" "\"\"".toList]] ++ [']'] = "\"\"]".toList :=
  ArgumentLossless.I1_capture 100 _ _ _ (by rfl)
theorem root_adr0351_i1_unicode :
    CstRender.render [.node "Argument" [.token "StringLit" "\"星\"".toList]] ++ "]𠮷".toList = "\"星\"]𠮷".toList :=
  ArgumentLossless.I1_capture 100 _ _ _ (by rfl)
theorem root_adr0351_i1_fuel_error : ArgumentTrace.read Generated.pegGrammar 0 [] = .error "fuel" := by rfl
theorem root_adr0351_i1_non_token_error :
    ArgumentTrace.read Generated.pegGrammar 100 "[=1 + 2]]".toList =
      .error "unmodeled non-token capture" := by rfl
end ArgumentLosslessBoundary
