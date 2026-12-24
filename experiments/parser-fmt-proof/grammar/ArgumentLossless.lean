import ArgumentTraceModel
import TraceReaderLossless
variable [PegModel.ParseEnv]
namespace ArgumentLossless
open PegModel CstWrapper KeywordTrace CstTokenLossless
set_option autoImplicit false

theorem leaf_lossless (grammar : Grammar) (fuel : Nat) (name : String) (args : List String)
    (input : List Char) : Lossless input (leaf grammar fuel name args input) := by
  unfold leaf
  cases hit : recognizeEnv grammar [] fuel (.ref name args) input with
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
        obtain ⟨front,source⟩ := SuffixSafety.I1_recognize_suffix grammar [] fuel (.ref name args) input rest hit
        rw [source,consumed_append]
      · trivial

theorem finish_lossless (grammar : Grammar) (name : String) (input : List Char) (result : Result)
    (child : Lossless input result) : Lossless input (finish grammar name input result) := by
  exact TraceReaderLossless.finish_lossless grammar name input result child

theorem valueEnv_lossless (grammar : Grammar) (fuel : Nat) (args : List String) (input : List Char) :
    Lossless input (valueEnv grammar fuel args input) := by
  simp only [valueEnv]
  split
  · trivial
  · exact TraceReaderLossless.bodyEnv_lossless _ _ _ _ _ _ (fun _ => leaf_lossless grammar (fuel-2))

theorem value_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (value grammar fuel input) :=
  valueEnv_lossless grammar fuel ["True"] input

theorem readEnv_lossless (grammar : Grammar) (fuel : Nat) (args : List String) (input : List Char) :
    Lossless input (ArgumentTrace.read grammar fuel input args) := by
  simp only [ArgumentTrace.read]
  split
  · trivial
  · apply TraceReaderLossless.bodyEnv_lossless
    intro env name childArgs source
    split
    · cases childArgs.mapM (integer env) with
      | none => trivial
      | some values => exact valueEnv_lossless grammar (fuel-2) _ source
    · exact leaf_lossless grammar (fuel-2) name childArgs source

theorem read_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (ArgumentTrace.read grammar fuel input) :=
  readEnv_lossless grammar fuel ["False"] input

theorem I1_capture (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := read_lossless Generated.pegGrammar fuel input
  rw [hit] at all
  exact all
#print axioms read_lossless
#print axioms I1_capture
end ArgumentLossless
