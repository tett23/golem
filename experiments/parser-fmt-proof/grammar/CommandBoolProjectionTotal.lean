import PayloadSequenceTotal
import CommandRecognitionTotal
variable [PegModel.ParseEnv]
namespace CommandBoolProjectionTotal
open PegModel OptionalBoolTotal PayloadSequenceTotal
private def lineTextPrefix : List Expr := CommandRecognitionTotal.lineTextItems.take 7
private def callPrefix : List Expr := CommandRecognitionTotal.callItems.take 8
private def body : Expr := .ref "CommandBody" ["ind"]
private theorem lineText_shape : CommandRecognitionTotal.lineTextItems =
    lineTextPrefix ++ [.bind (some "b") (.opt body)] := by rfl
private theorem call_shape : CommandRecognitionTotal.callItems =
    callPrefix ++ [.bind (some "b") (.opt body)] := by rfl

def runPrefix (read : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (items : List Expr) (input : List Char) : Except String (Option (List Char × Params)) :=
  items.foldlM (fun state item =>
    match state with
    | none => pure none
    | some (rest, scope) => do
        match read scope item rest with
        | .error reason => Except.error reason
        | .ok none => pure none
        | .ok (some next) =>
            match item with
            | .bind (some name) _ =>
                match bound scope item rest with
                | .error reason => Except.error reason
                | .ok none => pure (some (next, scope))
                | .ok (some value) => pure (some (next, (name, value) :: scope))
            | _ => pure (some (next, scope))) (some (input, env))

private theorem foldlM_append_opt (read : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (items : List Expr) (state : Option (List Char × Params))
    (unbound : ∀ scope before, bound scope (.bind (some "b") (.opt body)) before = .ok none) :
    Except.map (Option.map Prod.fst) (List.foldlM (m := Except String) (fun state item =>
      match state with
      | none => pure none
      | some (rest, scope) => do
          match read scope item rest with
          | .error reason => Except.error reason
          | .ok none => pure none
          | .ok (some next) =>
              match item with
              | .bind (some name) _ =>
                  match bound scope item rest with
                  | .error reason => Except.error reason
                  | .ok none => pure (some (next, scope))
                  | .ok (some value) => pure (some (next, (name, value) :: scope))
              | _ => pure (some (next, scope))) state (items ++ [.bind (some "b") (.opt body)])) =
      match (List.foldlM (m := Except String) (fun state item =>
        match state with
        | none => pure none
        | some (rest, scope) => do
            match read scope item rest with
            | .error reason => Except.error reason
            | .ok none => pure none
            | .ok (some next) =>
                match item with
                | .bind (some name) _ =>
                    match bound scope item rest with
                    | .error reason => Except.error reason
                    | .ok none => pure (some (next, scope))
                    | .ok (some value) => pure (some (next, (name, value) :: scope))
                | _ => pure (some (next, scope))) state items) with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest, scope)) => read scope (.bind (some "b") (.opt body)) rest := by
  induction items generalizing state with
  | nil =>
    cases state with
    | none => rfl
    | some pair =>
      rcases pair with ⟨rest, scope⟩
      dsimp only [List.nil_append, List.foldlM, bind, pure, Except.bind, Except.pure, Except.map]
      cases hread : read scope (.bind (some "b") (.opt body)) rest with
      | error reason => rfl
      | ok val => cases val with
        | none => rfl
        | some next =>
          rw [unbound scope rest]
          rfl
  | cons item items ih =>
    simp only [List.cons_append, List.foldlM]
    cases state with
    | none => exact ih none
    | some pair =>
      rcases pair with ⟨rest, scope⟩
      dsimp only [bind, pure, Except.bind, Except.pure]
      cases hread : read scope item rest with
      | error reason => rfl
      | ok val => cases val with
        | none => exact ih none
        | some next =>
          cases item with
          | bind name child =>
            cases name with
            | none => exact ih (some (next, scope))
            | some n =>
              cases bound scope (.bind (some n) child) rest with
              | error reason => rfl
              | ok v => cases v with
                | none => exact ih (some (next, scope))
                | some val => exact ih (some (next, (n, val) :: scope))
          | _ => exact ih (some (next, scope))

theorem runSequence_append_opt (read : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (items : List Expr) (input : List Char)
    (unbound : ∀ scope before, bound scope (.bind (some "b") (.opt body)) before = .ok none) :
    runSequence read bound env (items ++ [.bind (some "b") (.opt body)]) input =
      match runPrefix read bound env items input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest, scope)) => read scope (.bind (some "b") (.opt body)) rest :=
  foldlM_append_opt read bound items (some (input, env)) unbound

def lineText (ind fuel : Nat) (input : List Char) : BoolResult :=
  match runPrefix (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
      (CommandRecognitionTotal.boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
      [("ind",ind)] lineTextPrefix input with
  | .error reason => .error reason
  | .ok none => .ok none
  | .ok (some (rest, scope)) => capturedOptional Generated.pegGrammar scope fuel body rest

def call (ind fuel : Nat) (input : List Char) : BoolResult :=
  match runPrefix (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
      (CommandRecognitionTotal.boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
      [("ind",ind)] callPrefix input with
  | .error reason => .error reason
  | .ok none => .ok none
  | .ok (some (rest, scope)) => capturedOptional Generated.pegGrammar scope fuel body rest

theorem erase_lineText (ind fuel : Nat) (input : List Char) :
    erase (lineText ind fuel input) = runSequence
      (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
      (CommandRecognitionTotal.boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
      [("ind",ind)] CommandRecognitionTotal.lineTextItems input := by
  rw [lineText_shape, runSequence_append_opt _ _ _ _ _ (fun _ _ => rfl)]
  unfold lineText
  cases result : runPrefix _ _ [("ind",ind)] lineTextPrefix input with
  | error reason => rfl
  | ok value => cases value with
    | none => rfl
    | some pair => exact erase_captured _ _ _ _ _ _

theorem erase_call (ind fuel : Nat) (input : List Char) :
    erase (call ind fuel input) = runSequence
      (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
      (CommandRecognitionTotal.boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
      [("ind",ind)] CommandRecognitionTotal.callItems input := by
  rw [call_shape, runSequence_append_opt _ _ _ _ _ (fun _ _ => rfl)]
  unfold call
  cases result : runPrefix _ _ [("ind",ind)] callPrefix input with
  | error reason => rfl
  | ok value => cases value with
    | none => rfl
    | some pair => exact erase_captured _ _ _ _ _ _

inductive AltKind where
  | set | lineText | call

def reader (ind fuel : Nat) (input : List Char) : AltKind → BoolResult
  | .set => markFalse (UnboundSequenceTotal.follow
    (fun item rest => recognizeEnv Generated.pegGrammar [("ind",ind)] fuel item rest)
    CommandRecognitionTotal.setItems input)
  | .lineText => lineText ind fuel input
  | .call => call ind fuel input

def command (ind fuel : Nat) (input : List Char) : BoolResult :=
  foldChoice (reader ind fuel input) [.set, .lineText, .call]
private theorem erase_map (result : BoolResult) :
    erase result = result.map (Option.map Prod.fst) := by
  cases result <;> rfl

theorem erase_command (ind fuel : Nat) (input : List Char) :
    erase (command ind fuel input) =
      recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+2) (.ref "BlockCommand" ["ind"]) input := by
  rw [erase_map]
  unfold command
  rw [ChoicePayloadTotal.choice_map]
  have projection : (fun kind => (reader ind fuel input kind).map (Option.map Prod.fst)) =
      (fun kind => runSequence
        (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
        (CommandRecognitionTotal.boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
        [("ind",ind)] (match kind with
          | .set => CommandRecognitionTotal.setItems
          | .lineText => CommandRecognitionTotal.lineTextItems
          | .call => CommandRecognitionTotal.callItems) input) := by
    funext kind
    rw [← erase_map]
    cases kind with
    | set =>
      dsimp only [reader]
      rw [erase_false]
      exact (InertCaptureSequenceTotal.sequence
        (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
        (CommandRecognitionTotal.boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
        [("ind", ind)] CommandRecognitionTotal.setItems input
        (fun item member scope before => by
          simp [CommandRecognitionTotal.setItems] at member
          rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl)).symm
    | lineText => exact erase_lineText _ _ _
    | call => exact erase_call _ _ _
  rw [projection, CommandRecognitionTotal.generated]
  rfl
#print axioms erase_lineText
#print axioms erase_call
#print axioms erase_command
end CommandBoolProjectionTotal
