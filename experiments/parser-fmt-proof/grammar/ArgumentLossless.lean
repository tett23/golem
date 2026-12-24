import ArgumentTraceModel
import TraceReaderLossless
variable [PegModel.ParseEnv]
namespace ArgumentLossless
open PegModel CstWrapper KeywordTrace CstTokenLossless
set_option autoImplicit false

theorem leaf_lossless (grammar : Grammar) (env : Params) (fuel : Nat) (name : String) (args : List String)
    (input : List Char) : Lossless input (leaf grammar env fuel name args input) := by
  unfold leaf
  cases hit : recognizeEnv grammar env fuel (.ref name args) input with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some rest =>
      simp only
      split
      · rename_i flags
        have both : grammar.tokens.contains name = true ∧ grammar.inline.contains name = false := by simpa using flags
        have tokenFlag := both.1
        have inlineFlag := both.2
        change CstRender.render (wrap grammar name input rest []) ++ rest = input
        rw [CstRender.render_wrap,inlineFlag,tokenFlag]
        change consumed input rest ++ rest = input
        obtain ⟨front,source⟩ := SuffixSafety.I1_recognize_suffix grammar env fuel (.ref name args) input rest hit
        rw [source,consumed_append]
      · trivial

theorem finish_lossless (grammar : Grammar) (name : String) (input : List Char) (result : Result)
    (child : Lossless input result) : Lossless input (finish grammar name input result) := by
  exact TraceReaderLossless.finish_lossless grammar name input result child

theorem valueEnv_lossless (grammar : Grammar) (env : Params) (fuel : Nat) (args : List String) (input : List Char) :
    Lossless input (valueEnv grammar env fuel args input) := by
  simp only [valueEnv]
  split
  · trivial
  · exact TraceReaderLossless.bodyEnv_lossless _ _ _ _ _ _ (fun scope => leaf_lossless grammar scope (fuel-2))

theorem value_lossless (grammar : Grammar) (ind fuel : Nat) (input : List Char) :
    Lossless input (value grammar ind fuel input) :=
  valueEnv_lossless grammar _ fuel _ input

theorem readEnv_lossless (grammar : Grammar) (env : Params) (fuel : Nat) (args : List String) (input : List Char) :
    Lossless input (ArgumentTrace.readEnv grammar env fuel args input) := by
  simp only [ArgumentTrace.readEnv]
  split
  · trivial
  · apply TraceReaderLossless.bodyEnv_lossless
    intro env name childArgs source
    split
    · exact valueEnv_lossless grammar env (fuel-2) childArgs source
    · exact leaf_lossless grammar env (fuel-2) name childArgs source

theorem read_lossless (grammar : Grammar) (ind fuel : Nat) (input : List Char) :
    Lossless input (ArgumentTrace.read grammar ind fuel input) :=
  readEnv_lossless grammar _ fuel _ input

theorem I1_capture (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := read_lossless Generated.pegGrammar ind fuel input
  rw [hit] at all
  exact all
#print axioms read_lossless
#print axioms I1_capture
end ArgumentLossless
