import TraceReaderLossless
import ArgumentLossless
import KwArgTraceModel
variable [PegModel.ParseEnv]
namespace KeywordLossless
open PegModel CstWrapper KeywordTrace CstTokenLossless
set_option autoImplicit false

theorem keyword_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (keyword grammar fuel input) := by
  simp only [keyword]
  split
  · trivial
  · apply TraceReaderLossless.bodyEnv_lossless
    intro _ name args source
    split
    · exact ArgumentLossless.value_lossless grammar (fuel-2) source
    · exact ArgumentLossless.leaf_lossless grammar (fuel-2) name args source

theorem kwarg_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (KwArgTrace.read grammar fuel input) := by
  simp only [KwArgTrace.read]
  split
  · trivial
  · apply TraceReaderLossless.body_lossless
    intro name args source
    split
    · exact keyword_lossless grammar (fuel-2) source
    · exact ArgumentLossless.leaf_lossless grammar (fuel-2) name args source

theorem I1_keyword (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : keyword Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := keyword_lossless Generated.pegGrammar fuel input
  rw [hit] at all
  exact all

theorem I1_kwarg (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : KwArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := kwarg_lossless Generated.pegGrammar fuel input
  rw [hit] at all
  exact all
#print axioms I1_keyword
#print axioms I1_kwarg
end KeywordLossless
