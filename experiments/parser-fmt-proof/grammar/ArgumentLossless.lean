import ArgumentTraceModel
import CstTokenLossless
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

private theorem sequence_lossless (read : Reader)
    (contract : ∀ name args input, Lossless input (read name args input))
    (items : List Expr) (input : List Char) : Lossless input (KeywordTrace.sequence read items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    cases item <;> try trivial
    case ref name args =>
      have first := contract name args input
      simp only [KeywordTrace.sequence]
      cases hit : read name args input with
      | error reason => trivial
      | ok value => cases value with
        | none => trivial
        | some pair =>
          rcases pair with ⟨after,front⟩
          rw [hit] at first
          have later := ih after
          simp only
          cases tailHit : KeywordTrace.sequence read items after with
          | error reason => trivial
          | ok value => cases value with
            | none => trivial
            | some pair =>
              rcases pair with ⟨rest,back⟩
              rw [tailHit] at later
              change CstRender.render (front ++ back) ++ rest = input
              change CstRender.render front ++ after = input at first
              change CstRender.render back ++ rest = after at later
              rw [CstRender.render_append,List.append_assoc,later,first]

private theorem choices_lossless (read : Reader)
    (contract : ∀ name args input, Lossless input (read name args input))
    (alts : List (List Expr)) (input : List Char) : Lossless input (choices read alts input) := by
  induction alts with
  | nil => trivial
  | cons items alts ih =>
    have first := sequence_lossless read contract items input
    simp only [choices]
    cases hit : KeywordTrace.sequence read items input with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih
      | some pair => rw [hit] at first; exact first

theorem finish_lossless (grammar : Grammar) (name : String) (input : List Char) (result : Result)
    (child : Lossless input result) : Lossless input (finish grammar name input result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change CstRender.render (wrap grammar name input rest fields) ++ rest = input
      change CstRender.render fields ++ rest = input at child
      rw [CstRender.render_wrap]
      cases grammar.inline.contains name with
      | true => exact child
      | false => cases grammar.tokens.contains name with
        | false => exact child
        | true =>
          change consumed input rest ++ rest = input
          rw [←child,consumed_append]

private theorem body_lossless (grammar : Grammar) (name : String) (read : Reader) (input : List Char)
    (contract : ∀ name args input, Lossless input (read name args input)) :
    Lossless input (body grammar name read input) := by
  simp only [body]
  split
  · trivial
  · split
    · exact finish_lossless _ _ _ _ (choices_lossless read contract _ input)
    · trivial

theorem value_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (value grammar fuel input) := by
  simp only [value]
  split
  · trivial
  · exact body_lossless _ _ _ _ (leaf_lossless grammar (fuel-2))

theorem read_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (ArgumentTrace.read grammar fuel input) := by
  simp only [ArgumentTrace.read]
  split
  · trivial
  · apply body_lossless
    intro name args source
    split
    · exact value_lossless grammar (fuel-2) source
    · exact leaf_lossless grammar (fuel-2) name args source

theorem I1_capture (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := read_lossless Generated.pegGrammar fuel input
  rw [hit] at all
  exact all
#print axioms read_lossless
#print axioms I1_capture
end ArgumentLossless
