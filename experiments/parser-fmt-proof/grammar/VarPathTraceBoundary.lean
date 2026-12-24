import VarPathTrace
attribute [local instance] PegModel.undeclaredEnv
namespace VarPathTraceBoundary
open VarPathTrace

theorem root_adr0351_i1_fuel_zero : read 0 [] = .error "fuel exhausted" := by rfl
theorem root_adr0351_i1_fuel_one : read 1 "cinder".toList = .error "fuel exhausted" := by rfl
theorem root_adr0351_i1_empty : read 100 [] = .ok none := by rfl
theorem root_adr0351_i1_keyword_true : read 100 "true".toList = .ok none := by rfl
theorem root_adr0351_i1_keyword_nil_uppercase : read 100 "nilBox".toList = .ok none := by rfl
theorem root_adr0351_i1_keyword_extension : read 100 "true7".toList = .ok (some ([],["true7".toList])) := by rfl
theorem root_adr0351_i1_single_name : read 100 "cinder".toList = .ok (some ([],["cinder".toList])) := by rfl
theorem root_adr0351_i1_dotted_names : read 100 "cinder.value7".toList =
    .ok (some ([],["cinder".toList,"value7".toList])) := by rfl
theorem root_adr0351_i1_spaces : read 100 "cinder . value7]".toList =
    .ok (some ([']'],["cinder".toList,"value7".toList])) := by rfl
theorem root_adr0351_i1_comments : read 100 "cinder %%left%% . %%=right%% value7]".toList =
    .ok (some ([']'],["cinder".toList,"value7".toList])) := by rfl
theorem root_adr0351_i1_keyword_after_dot : read 100 "cinder.true".toList =
    .ok (some ([],["cinder".toList,"true".toList])) := by rfl
theorem root_adr0351_i1_incomplete_dot : read 100 "cinder.".toList =
    .ok (some (['.'],["cinder".toList])) := by rfl
theorem root_adr0351_i1_invalid_initial : read 100 "7cinder".toList = .ok none := by rfl
theorem root_adr0351_i1_unicode_suffix : read 100 "cinder 星".toList =
    .ok (some (" 星".toList,["cinder".toList])) := by rfl
theorem root_adr0351_i1_unsupported_reference : readExpr 100 (.ref "Word" []) "cinder".toList =
    .error "unsupported path reference" := by rfl
theorem root_adr0351_i1_unsupported_expression : readExpr 100 (.lit "x" "'x'") ['x'] =
    .error "unsupported path expression" := by rfl
theorem root_adr0351_i1_zero_width : readExpr 100 (.star (.notPred (.lit "x" "'x'"))) ['y'] =
    .error "zero-width repetition" := by rfl
theorem root_adr0351_i1_field_order : capture 100 "cinder.value7".toList = .ok (some ([],
    [.node "VarExpr" [.token "ExprIdent" "cinder".toList,
      .token "Dot" ['.'], .token "ExprIdent" "value7".toList]])) := by rfl
theorem root_adr0351_i1_all_fuels_inputs_erasure (fuel : Nat) (input : List Char) :
    KeywordTrace.erase (capture fuel input) =
      PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input :=
  I1_erasure fuel input
theorem root_adr0351_i1_trivia_fields : capture 100 "cinder %%left%% . %%=right%% value7]".toList = .ok (some ([']'],
    [.node "VarExpr" [.token "ExprIdent" "cinder".toList,
      .token "Ws" [' '],.token "Comment" "%%left%%".toList,.token "Ws" [' '],
      .token "Dot" ['.'],.token "Ws" [' '],.token "ProofComment" "%%=right%%".toList,
      .token "Ws" [' '],.token "ExprIdent" "value7".toList]])) := by rfl
end VarPathTraceBoundary
