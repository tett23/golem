import TraceReaderLossless
import ArgumentLossless
import KwArgTraceModel
variable [PegModel.ParseEnv]
namespace KeywordLossless
open PegModel CstWrapper KeywordTrace CstTokenLossless
set_option autoImplicit false

theorem keyword_lossless (grammar : Grammar) (ind fuel : Nat) (input : List Char) :
    Lossless input (keyword grammar ind fuel input) := by
  simp only [keyword]
  split
  · trivial
  · apply TraceReaderLossless.bodyEnv_lossless
    intro scope name args source
    split
    · exact ArgumentLossless.valueEnv_lossless grammar scope (fuel-2) args source
    · exact ArgumentLossless.leaf_lossless grammar scope (fuel-2) name args source

theorem kwarg_lossless (grammar : Grammar) (ind fuel : Nat) (input : List Char) :
    Lossless input (KwArgTrace.read grammar ind fuel input) := by
  simp only [KwArgTrace.read]
  split
  · trivial
  · apply TraceReaderLossless.bodyEnv_lossless
    intro scope name args source
    split
    · split
      · exact keyword_lossless grammar _ (fuel-2) source
      · trivial
    · exact ArgumentLossless.leaf_lossless grammar scope (fuel-2) name args source

theorem I1_keyword (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : keyword Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := keyword_lossless Generated.pegGrammar ind fuel input
  rw [hit] at all
  exact all

theorem I1_kwarg (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : KwArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := kwarg_lossless Generated.pegGrammar ind fuel input
  rw [hit] at all
  exact all
#print axioms I1_keyword
#print axioms I1_kwarg
end KeywordLossless
