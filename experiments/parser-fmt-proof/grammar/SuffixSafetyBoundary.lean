import SuffixSafety
attribute [local instance] PegModel.undeclaredEnv
namespace SuffixSafetyBoundary

theorem root_adr0351_i1_actual (grammar : PegModel.Grammar) (env : PegModel.Params) (fuel : Nat)
    (expr : PegModel.Expr) (input rest : List Char)
    (hit : PegModel.recognizeEnv grammar env fuel expr input = .ok (some rest)) :
    ∃ front, input = front ++ rest := SuffixSafety.I1_recognize_suffix grammar env fuel expr input rest hit

private def g : PegModel.Grammar := ⟨"",[],[],[],[]⟩
theorem root_adr0351_i1_literal : PegModel.recognizeEnv g [] 10 (.lit "a" "'a'") ['a','b'] = .ok (some ['b']) := by rfl
theorem root_adr0351_i1_star : PegModel.recognizeEnv g [] 10 (.star (.lit "a" "'a'")) ['a','a','b'] = .ok (some ['b']) := by rfl
theorem root_adr0351_i1_opt_miss : PegModel.recognizeEnv g [] 10 (.opt (.lit "a" "'a'")) ['b'] = .ok (some ['b']) := by rfl
theorem root_adr0351_i1_sequence : PegModel.recognizeEnv g [] 10 (.choice [[.lit "a" "'a'",.any]]) ['a','b','c'] = .ok (some ['c']) := by rfl
private def recursiveGrammar : PegModel.Grammar := ⟨"A",[],[],[],[
  ⟨"A",0,[],[],"()",[
    ⟨0,[.ref "A" [],.lit "a" "'a'"],none,none⟩,
    ⟨0,[.lit "a" "'a'"],none,none⟩]⟩]⟩
theorem root_adr0351_i1_direct_left_recursion :
    PegModel.recognizeEnv recursiveGrammar [] 20 (.ref "A" []) ['a','a','b'] = .ok (some ['b']) := by rfl
end SuffixSafetyBoundary
