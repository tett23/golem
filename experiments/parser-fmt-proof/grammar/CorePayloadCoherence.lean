import CoreWalkerCoherence
import GenericBoolPayloadTotal
variable [PegModel.ParseEnv]
namespace CorePayloadCoherence
open PegModel OptionalBoolTotal

theorem optional (read : BoolPayload.Read) (env : Params) (fuel : Nat)
    (child : Expr) (input : List Char) :
    BoolPayload.optional read env fuel child input = GenericBoolPayloadTotal.optional read env fuel child input := by
  cases fuel with
  | zero => rfl
  | succ n => cases n <;> rfl

theorem command (read : BoolPayload.Read) (ind fuel : Nat) (input : List Char) :
    BoolPayload.command read ind fuel input = GenericBoolPayloadTotal.command read ind fuel input := by
  dsimp only [BoolPayload.command, GenericBoolPayloadTotal.command, foldChoice, List.foldlM]
  have hsym : BoolPayload.symCheck read fuel =
      CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest) := by
    funext scope item before
    cases item with
    | bind name child =>
      cases name with
      | none => rfl
      | some s =>
        by_cases hs : s = "symbols"
        · subst hs
          cases child with
          | ref target args =>
            by_cases ht : target = "BlockSymbolCommand"
            · subst ht
              cases args with
              | nil => rfl
              | cons _ _ => rfl
            · simp [BoolPayload.symCheck, CommandRecognitionTotal.boundSym, ht]
          | _ => rfl
        · simp [BoolPayload.symCheck, CommandRecognitionTotal.boundSym, hs]
    | _ => rfl
  have h0 : (BoolPayload.walk (fun item rest => read [("ind", ind)] fuel item rest) BoolPayload.setItems input).map
        (Option.map (fun rest => (rest, false))) =
      GenericBoolPayloadTotal.reader read ind fuel input .set := by
    simp only [GenericBoolPayloadTotal.reader, CoreWalkerCoherence.walk]
    rfl
  have h1 : (match BoolPayload.walkScope (fun scope item rest => read scope fuel item rest) (BoolPayload.symCheck read fuel)
        [("ind", ind)] BoolPayload.lineTextPrefix input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest, scope)) => BoolPayload.optional read scope fuel (.ref "CommandBody" ["ind"]) rest) =
      GenericBoolPayloadTotal.reader read ind fuel input .lineText := by
    simp only [GenericBoolPayloadTotal.reader, GenericBoolPayloadTotal.lineText, hsym]
    rw [show GenericBoolPayloadTotal.lineTextPrefix = BoolPayload.lineTextPrefix from rfl,
        show GenericBoolPayloadTotal.body = .ref "CommandBody" ["ind"] from rfl]
    change (match BoolPayload.walkScope (fun scope item rest => read scope fuel item rest)
        (CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest))
        [("ind", ind)] BoolPayload.lineTextPrefix input with
      | Except.error reason => Except.error reason
      | Except.ok Option.none => Except.ok Option.none
      | Except.ok (Option.some (rest, scope)) => BoolPayload.optional read scope fuel (.ref "CommandBody" ["ind"]) rest) =
      (match BoolPayload.walkScope (fun scope item rest => read scope fuel item rest)
          (CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest))
          [("ind", ind)] BoolPayload.lineTextPrefix input with
        | Except.error reason => Except.error reason
        | Except.ok Option.none => Except.ok Option.none
        | Except.ok (Option.some (rest, scope)) => GenericBoolPayloadTotal.optional read scope fuel (.ref "CommandBody" ["ind"]) rest)
    cases BoolPayload.walkScope (fun scope item rest => read scope fuel item rest)
        (CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest))
        [("ind", ind)] BoolPayload.lineTextPrefix input with
    | error _ => rfl
    | ok v => cases v with
      | none => rfl
      | some pair => simp [optional]
  have h2 : (match BoolPayload.walkScope (fun scope item rest => read scope fuel item rest) (BoolPayload.symCheck read fuel)
        [("ind", ind)] BoolPayload.callPrefix input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest, scope)) => BoolPayload.optional read scope fuel (.ref "CommandBody" ["ind"]) rest) =
      GenericBoolPayloadTotal.reader read ind fuel input .call := by
    simp only [GenericBoolPayloadTotal.reader, GenericBoolPayloadTotal.call, hsym]
    rw [show GenericBoolPayloadTotal.callPrefix = BoolPayload.callPrefix from rfl,
        show GenericBoolPayloadTotal.body = .ref "CommandBody" ["ind"] from rfl]
    change (match BoolPayload.walkScope (fun scope item rest => read scope fuel item rest)
        (CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest))
        [("ind", ind)] BoolPayload.callPrefix input with
      | Except.error reason => Except.error reason
      | Except.ok Option.none => Except.ok Option.none
      | Except.ok (Option.some (rest, scope)) => BoolPayload.optional read scope fuel (.ref "CommandBody" ["ind"]) rest) =
      (match BoolPayload.walkScope (fun scope item rest => read scope fuel item rest)
          (CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest))
          [("ind", ind)] BoolPayload.callPrefix input with
        | Except.error reason => Except.error reason
        | Except.ok Option.none => Except.ok Option.none
        | Except.ok (Option.some (rest, scope)) => GenericBoolPayloadTotal.optional read scope fuel (.ref "CommandBody" ["ind"]) rest)
    cases BoolPayload.walkScope (fun scope item rest => read scope fuel item rest)
        (CommandRecognitionTotal.boundSym (fun scope item rest => read scope fuel item rest))
        [("ind", ind)] BoolPayload.callPrefix input with
    | error _ => rfl
    | ok v => cases v with
      | none => rfl
      | some pair => simp [optional]
  rw [h0]
  congr 1

theorem reference (read : BoolPayload.Read) (ind fuel : Nat) (input : List Char) :
    BoolPayload.reference read ind fuel input = GenericBoolPayloadTotal.reference read ind fuel input := by
  cases fuel with
  | zero => rfl
  | succ n => cases n with
    | zero => rfl
    | succ fuel => exact command read ind fuel input

theorem scan (read : BoolPayload.Read) (ind fuel : Nat) (input : List Char) :
    BoolPayload.scan read ind fuel input =
      BoolRepetitionTotal.scan (GenericBoolPayloadTotal.reference read ind) fuel input := by
  induction fuel generalizing input with
  | zero => rfl
  | succ fuel ih =>
    simp only [BoolPayload.scan,BoolRepetitionTotal.scan,reference]
    cases result : GenericBoolPayloadTotal.reference read ind fuel input with
    | error reason => rfl
    | ok value => cases value with
      | none => rfl
      | some pair =>
        rcases pair with ⟨rest,value⟩
        by_cases progress : rest.length < input.length
        · simp only [if_pos progress,ih]
          rfl
        · simp only [if_neg progress]

theorem plus (read : BoolPayload.Read) (ind fuel : Nat) (input : List Char) :
    BoolPayload.plus read ind fuel input =
      BoolRepetitionTotal.plus (GenericBoolPayloadTotal.reference read ind) fuel input := by
  simp only [BoolPayload.plus,BoolRepetitionTotal.plus,reference]
  cases result : GenericBoolPayloadTotal.reference read ind fuel input with
  | error reason => rfl
  | ok value => cases value with
    | none => rfl
    | some pair =>
      rcases pair with ⟨rest,value⟩
      by_cases progress : rest.length < input.length
      · simp only [if_pos progress,scan]
        rfl
      · simp only [if_neg progress]

theorem captured (read : BoolPayload.Read) (ind fuel : Nat) (input : List Char) :
    BoolPayload.captured read ind fuel input = GenericBoolPayloadTotal.captured read ind fuel input := by
  cases fuel with
  | zero => rfl
  | succ n => cases n with
    | zero => rfl
    | succ fuel => exact plus read ind fuel input
#print axioms captured
end CorePayloadCoherence
