import PosArgTrace
import ArgumentLossless
namespace PosArgLossless
open PegModel CstWrapper KeywordTrace CstTokenLossless
set_option autoImplicit false

theorem expression_lossless (grammar : Grammar) (fuel : Nat) (read : Reader)
    (contract : ∀ name args input, Lossless input (read name args input))
    (expr : Expr) (input : List Char) :
    Lossless input (PosArgTrace.expression grammar fuel read expr input) := by
  cases expr <;> try trivial
  case ref name args => exact contract name args input
  case notPred child =>
    cases fuel with
    | zero => trivial
    | succ fuel =>
      simp only [PosArgTrace.expression,recognizeEnv]
      cases hit : recognizeEnv grammar [] fuel child input with
      | error reason =>
        cases flag : isLabelFailure reason <;>
          simp [flag,Lossless,SuffixSafety.Lift,Payload,CstRender.render,Except.map,Id.run]
      | ok value => cases value <;>
        simp [Lossless,SuffixSafety.Lift,Payload,CstRender.render,Except.map,Id.run]

theorem sequence_lossless (grammar : Grammar) (fuel : Nat) (read : Reader)
    (contract : ∀ name args input, Lossless input (read name args input))
    (items : List Expr) (input : List Char) :
    Lossless input (PosArgTrace.sequence grammar fuel read items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have first := expression_lossless grammar fuel read contract item input
    simp only [PosArgTrace.sequence]
    cases hit : PosArgTrace.expression grammar fuel read item input with
    | error reason => trivial
    | ok value => cases value with
      | none => trivial
      | some pair =>
        rcases pair with ⟨after,front⟩
        rw [hit] at first
        have later := ih after
        simp only
        cases tailHit : PosArgTrace.sequence grammar fuel read items after with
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

theorem choices_lossless (grammar : Grammar) (fuel : Nat) (read : Reader)
    (contract : ∀ name args input, Lossless input (read name args input))
    (alts : List (List Expr)) (input : List Char) :
    Lossless input (PosArgTrace.choices grammar fuel read alts input) := by
  induction alts with
  | nil => trivial
  | cons items alts ih =>
    have first := sequence_lossless grammar fuel read contract items input
    simp only [PosArgTrace.choices]
    cases hit : PosArgTrace.sequence grammar fuel read items input with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih
      | some pair => rw [hit] at first; exact first

theorem read_lossless (grammar : Grammar) (fuel : Nat) (input : List Char) :
    Lossless input (PosArgTrace.read grammar fuel input) := by
  simp only [PosArgTrace.read]
  split
  · trivial
  · split
    · trivial
    · split
      · apply ArgumentLossless.finish_lossless
        apply choices_lossless
        intro name args source
        split
        · exact ArgumentLossless.read_lossless grammar (fuel-2) source
        · exact ArgumentLossless.leaf_lossless grammar (fuel-2) name args source
      · trivial

theorem I1_capture (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have all := read_lossless Generated.pegGrammar fuel input
  rw [hit] at all
  exact all
#print axioms I1_capture
end PosArgLossless
