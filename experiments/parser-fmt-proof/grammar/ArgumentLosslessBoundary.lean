import ArgumentLossless
attribute [local instance] PegModel.undeclaredEnv
namespace ArgumentLosslessBoundary

theorem root_adr0351_i1_all_grammars (grammar : PegModel.Grammar) (ind fuel : Nat) (input : List Char) :
    CstTokenLossless.Lossless input (ArgumentTrace.read grammar ind fuel input) :=
  ArgumentLossless.read_lossless grammar ind fuel input

theorem root_adr0351_i1_actual (ind fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := ArgumentLossless.I1_capture ind fuel input rest fields hit

theorem root_adr0351_i1_string :
    CstRender.render [.node "Argument" [.token "StringLit" "\"x\"".toList]] ++ [']'] = "\"x\"]".toList :=
  ArgumentLossless.I1_capture 0 100 _ _ _ (by rfl)
theorem root_adr0351_i1_word :
    CstRender.render [.node "Argument" [.token "Word" "cinder".toList]] ++ [']'] = "cinder]".toList :=
  ArgumentLossless.I1_capture 0 100 _ _ _ (by rfl)
theorem root_adr0351_i1_empty_string :
    CstRender.render [.node "Argument" [.token "StringLit" "\"\"".toList]] ++ [']'] = "\"\"]".toList :=
  ArgumentLossless.I1_capture 0 100 _ _ _ (by rfl)
theorem root_adr0351_i1_unicode :
    CstRender.render [.node "Argument" [.token "StringLit" "\"星\"".toList]] ++ "]𠮷".toList = "\"星\"]𠮷".toList :=
  ArgumentLossless.I1_capture 0 100 _ _ _ (by rfl)
theorem root_adr0351_i1_fuel_error : ArgumentTrace.read Generated.pegGrammar 0 0 [] = .error "fuel" := by rfl
theorem root_adr0351_i1_non_token_error :
    ArgumentTrace.read Generated.pegGrammar 0 100 "[=1 + 2]]".toList =
      .error "unmodeled non-token capture" := by rfl
end ArgumentLosslessBoundary
