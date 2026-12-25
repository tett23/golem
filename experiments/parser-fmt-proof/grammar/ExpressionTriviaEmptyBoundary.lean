import ExpressionTriviaEmpty
attribute [local instance] PegModel.undeclaredEnv
example (input : List Char) (extra : Nat)
    (clean : ∀ c rest, input = c::rest → LineBoundaryTotal.whitespace c = false ∧ c ≠ '%') :
    PegModel.recognizeEnv Generated.pegGrammar [] (input.length+21+extra) (.ref "ES" []) input =
      .ok (some input) := ExpressionTriviaEmpty.I1_generated_empty_trivia input extra clean

example (tail : List Char) :
    PegModel.recognizeEnv Generated.pegGrammar [] ((('a'::tail).length)+21) (.ref "ES" []) ('a'::tail) = .ok (some ('a'::tail)) := by
  exact ExpressionTriviaEmpty.I1_generated_empty_trivia ('a'::tail) 0 (by intro c rest same; cases same; constructor <;> decide)
example : PegModel.recognizeEnv Generated.pegGrammar [] 21 (.ref "ES" []) [] = .ok (some []) := by
  exact ExpressionTriviaEmpty.I1_generated_empty_trivia [] 0 (by intro c rest impossible; cases impossible)
