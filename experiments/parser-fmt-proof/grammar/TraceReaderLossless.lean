import KeywordTraceModel
import CstTokenLossless
variable [PegModel.ParseEnv]
namespace TraceReaderLossless
open PegModel CstWrapper KeywordTrace CstTokenLossless
set_option autoImplicit false

theorem sequence_lossless (read : Reader)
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

theorem choices_lossless (read : Reader)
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

theorem body_lossless (grammar : Grammar) (name : String) (read : Reader) (input : List Char)
    (contract : ∀ name args input, Lossless input (read name args input)) :
    Lossless input (body grammar name read input) := by
  simp only [body]
  split
  · trivial
  · split
    · exact finish_lossless _ _ _ _ (choices_lossless read contract _ input)
    · trivial

theorem sequenceEnv_lossless (env : Params) (read : ReaderEnv)
    (contract : ∀ scope name args input, Lossless input (read scope name args input))
    (items : List Expr) (input : List Char) : Lossless input (KeywordTrace.sequenceEnv env read items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    cases item <;> try trivial
    case semanticPred expected cond =>
      simp only [KeywordTrace.sequenceEnv]
      cases predicate env cond with
      | none => trivial
      | some actual =>
        dsimp only
        split
        · exact ih input
        · trivial
    case ref name args =>
      have first := contract env name args input
      simp only [KeywordTrace.sequenceEnv]
      cases hit : read env name args input with
      | error reason => trivial
      | ok value => cases value with
        | none => trivial
        | some pair =>
          rcases pair with ⟨after,front⟩
          rw [hit] at first
          have later := ih after
          simp only
          cases tailHit : KeywordTrace.sequenceEnv env read items after with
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

theorem choicesEnv_lossless (env : Params) (read : ReaderEnv)
    (contract : ∀ scope name args input, Lossless input (read scope name args input))
    (alts : List (List Expr)) (input : List Char) : Lossless input (choicesEnv env read alts input) := by
  induction alts with
  | nil => trivial
  | cons items alts ih =>
    have first := sequenceEnv_lossless env read contract items input
    simp only [choicesEnv]
    cases hit : KeywordTrace.sequenceEnv env read items input with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih
      | some pair => rw [hit] at first; exact first

theorem bodyEnv_lossless (grammar : Grammar) (env : Params) (name : String) (args : List String)
    (read : ReaderEnv) (input : List Char)
    (contract : ∀ scope name args input, Lossless input (read scope name args input)) :
    Lossless input (bodyEnv grammar env name args read input) := by
  simp only [bodyEnv]
  cases grammar.rules.find? (fun rule => rule.name == name) with
  | none => trivial
  | some rule =>
    dsimp only
    split
    · cases args.mapM (integer env) with
      | none => trivial
      | some values =>
        dsimp only
        split
        · exact finish_lossless _ _ _ _ (choicesEnv_lossless _ read contract _ input)
        · trivial
    · trivial

end TraceReaderLossless
