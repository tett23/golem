import TriviaIdentifierExclusion
attribute [local instance] PegModel.undeclaredEnv
#check TriviaIdentifierExclusion.I1_capture
#check TriviaIdentifierExclusion.I1_token_tags
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ExpressionTriviaTrace.capture fuel input = .ok (some (rest,fields))) :
    ExprIdentConvertedNames.names fields = [] ∧ ExprIdentTrace.lower fields = [] :=
  TriviaIdentifierExclusion.I1_capture fuel input rest fields hit
example : ExpressionTriviaTrace.capture 30 "]".toList = .ok (some ([']'],[])) := by rfl
example : ExpressionTriviaTrace.capture 30 " ]".toList = .ok (some ([']'],[.token "Ws" [' ']])) := by rfl
example : ExprIdentConvertedNames.names [.token "Comment" "%%a%%".toList,.token "ProofComment" "%%=b%%".toList] = [] := by rfl
example : ExprIdentConvertedNames.names [.node "ES" [.token "Ident" ['x']]] = [] ∧
    ExprIdentTrace.lower [.node "ES" [.token "Ident" ['x']]] = [] := by constructor <;> rfl
example : ExprIdentConvertedNames.names [.token "Ident" ['x']] = [['x']] := by rfl
