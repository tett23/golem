import ExpressionTriviaTrace
attribute [local instance] PegModel.undeclaredEnv
namespace ExpressionTriviaTraceBoundary
open ExpressionTriviaTrace

theorem root_adr0351_i1_fuel_zero : capture 0 [] = .error "fuel exhausted" := by rfl
theorem root_adr0351_i1_fuel_one : capture 1 [] = .error "fuel exhausted" := by rfl
theorem root_adr0351_i1_empty : capture 100 [] = .ok (some ([],[])) := by rfl
theorem root_adr0351_i1_whitespace : capture 100 " \t]".toList =
    .ok (some ([']'],[.token "Ws" " \t".toList])) := by rfl
theorem root_adr0351_i1_comment : capture 100 "%%a%%]".toList =
    .ok (some ([']'],[.token "Comment" "%%a%%".toList])) := by rfl
theorem root_adr0351_i1_proof_comment : capture 100 "%%=b%%]".toList =
    .ok (some ([']'],[.token "ProofComment" "%%=b%%".toList])) := by rfl
theorem root_adr0351_i1_mixed : capture 100 " \t%%a%% %%=b%% ]".toList =
    .ok (some ([']'],[.token "Ws" " \t".toList,.token "Comment" "%%a%%".toList,
      .token "Ws" [' '],.token "ProofComment" "%%=b%%".toList,.token "Ws" [' ']])) := by rfl
theorem root_adr0351_i1_adjacent : capture 100 "%%a%%%%b%%]".toList =
    .ok (some ([']'],[.token "Comment" "%%a%%".toList,.token "Comment" "%%b%%".toList])) := by rfl
theorem root_adr0351_i1_unclosed : capture 100 "%%x".toList =
    .error "label: comment_close" := by rfl
theorem root_adr0351_i1_unknown : readExpr 100 (.ref "Word" []) [] =
    .error "unsupported trivia reference" := by rfl
theorem root_adr0351_i1_zero_width : readExpr 100 (.star (.opt (.ref "Ws" []))) [']'] =
    .error "zero-width repetition" := by rfl
theorem root_adr0351_i1_erasure (fuel : Nat) (input : List Char) :
    KeywordTrace.erase (capture fuel input) =
      PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "ES" []) input :=
  I1_erasure fuel input
theorem root_adr0351_i1_clean_empty_capture (input : List Char) (extra : Nat)
    (clean : ExpressionTriviaEmpty.Clean input) :
    capture (input.length+21+extra) input = .ok (some (input,[])) := empty_capture input extra clean
end ExpressionTriviaTraceBoundary
