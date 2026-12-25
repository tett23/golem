import ExpressionTriviaLossless
attribute [local instance] PegModel.undeclaredEnv
namespace ExpressionTriviaLosslessBoundary

theorem root_adr0351_i1_es (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ExpressionTriviaTrace.capture fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := ExpressionTriviaLossless.I1_capture fuel input rest fields hit

theorem root_adr0351_i1_token (grammar : PegModel.Grammar) (name : String) (fuel : Nat)
    (input rest : List Char) (children fields : List CstWrapper.Element)
    (notInline : grammar.inline.contains name = false) (isToken : grammar.tokens.contains name = true)
    (hit : CstWrapper.project grammar name fuel input children = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := CstTokenLossless.I1_token grammar name fuel input rest children fields notInline isToken hit

theorem root_adr0351_i1_empty : CstRender.render [] ++ ([] : List Char) = [] :=
  ExpressionTriviaLossless.I1_capture 100 [] [] [] (by rfl)
theorem root_adr0351_i1_whitespace : CstRender.render [.token "Ws" " \t".toList] ++ [']'] = " \t]".toList :=
  ExpressionTriviaLossless.I1_capture 100 _ _ _ (by rfl)
theorem root_adr0351_i1_comment : CstRender.render [.token "Comment" "%%a%%".toList] ++ [']'] = "%%a%%]".toList :=
  ExpressionTriviaLossless.I1_capture 100 _ _ _ (by rfl)
theorem root_adr0351_i1_mixed : CstRender.render [
    .token "Ws" " \t".toList, .token "Comment" "%%a%%".toList,
    .token "Ws" [' '],.token "ProofComment" "%%=b%%".toList,.token "Ws" [' ']] ++ [']'] =
    " \t%%a%% %%=b%% ]".toList := ExpressionTriviaLossless.I1_capture 100 _ _ _ (by rfl)
end ExpressionTriviaLosslessBoundary
