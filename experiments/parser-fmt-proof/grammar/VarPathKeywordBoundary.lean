import VarPathKeyword
attribute [local instance] PegModel.undeclaredEnv
namespace VarPathKeywordBoundary
open VarPathKeyword
set_option autoImplicit false
example (input : List Char) (extra : Nat) (safe : startsKeyword input = false) :
    PegModel.recognizeEnv Generated.pegGrammar [] (extra+5) (.ref "Keyword" []) input = .ok none :=
  keyword_miss input extra safe
example (input : List Char) (extra : Nat) (safe : startsKeyword input = false) :
    VarPathTrace.readExpr (extra+6) (.notPred (.ref "Keyword" [])) input = .ok (some (input,[])) :=
  negative_capture input extra safe
example : startsKeyword "true".toList = true := by rfl
example : startsKeyword "false]".toList = true := by rfl
example : startsKeyword "nilBox]".toList = true := by rfl
example : startsKeyword "true7]".toList = false := by rfl
example : startsKeyword "truex]".toList = false := by rfl
example : startsKeyword "False]".toList = false := by rfl
example : startsKeyword "nil_]".toList = false := by rfl
example : startsKeyword "cinder.true]".toList = false := by rfl
example : startsKeyword "".toList = false := by rfl
example : startsKeyword "nil 星".toList = true := by rfl
end VarPathKeywordBoundary
