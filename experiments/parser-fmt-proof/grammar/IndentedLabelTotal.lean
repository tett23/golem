import IndentTotal
import ThrowingPrefixTotal
import FormulaComposition
variable [PegModel.ParseEnv]

namespace IndentedLabelTotal

open PegModel

theorem and_pred (grammar : Grammar) (env : Params) (fuel : Nat) (child : Expr) (input : List Char) :
    recognizeEnv grammar env (fuel + 1) (.andPred child) input =
      match recognizeEnv grammar env fuel child input with
      | .error reason => if isLabelFailure reason then .ok none else .error reason
      | .ok none => .ok none
      | .ok (some _) => .ok (some input) := by
  change (match recognizeEnv grammar env fuel child input with
    | .error reason => if isLabelFailure reason then Except.ok none else Except.error reason
    | .ok none => Except.ok none
    | .ok (some _) => Except.ok (some input)) = _
  rfl

theorem not_pred_of_miss (grammar : Grammar) (env : Params) (fuel : Nat) (child : Expr)
    (input : List Char) (miss : recognizeEnv grammar env fuel child input = .ok none) :
    recognizeEnv grammar env (fuel + 1) (.notPred child) input = .ok (some input) := by
  change (match recognizeEnv grammar env fuel child input with
    | .error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
    | .ok none => Except.ok (some input)
    | .ok (some _) => Except.ok none) = _
  rw [miss]

theorem semantic_of_false (grammar : Grammar) (env : Params) (fuel : Nat) (code : String)
    (input : List Char) (off : predicate env code = some false) :
    recognizeEnv grammar env (fuel + 1) (.semanticPred true code) input = .ok none := by
  conv => lhs; unfold recognizeEnv
  dsimp only
  rw [off]
  rfl

def items (marker written label : String) : List Expr :=
  [.ref "Ind" ["ind"], .andPred (.lit marker written),
   .label (.choice [[.semanticPred true " False ", .lit marker written]]) label]

def outcome (n : Nat) (marker label : String) (input : List Char) : ParseResult :=
  match IndentTotal.expected n input with
  | none => .ok none
  | some rest => if marker.toList.isPrefixOf rest then .error ("label: " ++ label) else .ok none

theorem after_indent (n extra : Nat) (marker written label : String) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", n)] (2*n + 5 + extra)
      (.choice [items marker written label]) input = outcome n marker label input := by
  let fuel := 2*n + 4 + extra
  have ind := IndentTotal.generated_indent n input [("ind", n)] "ind" (extra+1) (by rfl)
  rw [show 2*n + 3 + (extra+1) = fuel by dsimp [fuel]; omega] at ind
  rw [show 2*n + 5 + extra = fuel + 1 by dsimp [fuel]; omega]
  change runChoices (fun xs => runSequence
    (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
    (fun _ _ _ => .ok none) [("ind", n)] xs input) [items marker written label] = _
  cases found : IndentTotal.expected n input with
  | none =>
      simp [items, outcome, found, runChoices, runSequence, foldChoice, List.foldlM, ind,
        Bind.bind, Except.bind, pure, Except.pure, Except.map]
  | some rest =>
      have look := ThrowingPrefixTotal.literal_lookahead_total Generated.pegGrammar [("ind", n)]
        (2*n + 2 + extra) marker written rest
      have thrown := ThrowingPrefixTotal.false_then_literal_label Generated.pegGrammar [("ind", n)]
        (2*n + extra) marker written label rest
      rw [show 2*n + 2 + extra + 2 = fuel by dsimp [fuel]; omega] at look
      rw [show 2*n + extra + 4 = fuel by dsimp [fuel]; omega] at thrown
      cases hit : marker.toList.isPrefixOf rest <;>
        simp [items, outcome, found, hit, runChoices, runSequence, foldChoice, List.foldlM, ind,
          look, thrown, Bind.bind, Except.bind, pure, Except.pure, Except.map]

theorem generated_indented_labels (name marker written label arg : String)
    (selected : (name = "OrphanDef" ∧ marker = "=:" ∧ written = "'=:'" ∧ label = "def_orphan") ∨
      (name = "ReservedBlock" ∧ marker = "@!" ∧ written = "'@!'" ∧ label = "reserved"))
    (env : Params) (n extra : Nat) (input : List Char) (value : integer env arg = some n) :
    recognizeEnv Generated.pegGrammar env (2*n + 6 + extra) (.ref name [arg]) input =
      outcome n marker label input := by
  have args : [arg].mapM (integer env) = some [n] := by simp [List.mapM, List.mapM.loop, value]
  rw [show 2*n + 6 + extra = (2*n + 5 + extra) + 1 by omega]
  rcases selected with ⟨rfl, rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl, rfl⟩
  all_goals
    change (match [arg].mapM (integer env) with
      | none => Except.error _
      | some vs => recognizeEnv Generated.pegGrammar (List.zip ["ind"] vs) (2*n + 5 + extra)
          (.choice [items _ _ _]) input) = _
    rw [args]
    exact after_indent _ _ _ _ _ _

private def spaces : List (Nat × Nat) := [(32, 32), (9, 9)]
private def spaceClass := Expr.charClass spaces "[ \\t]"
private def spaceHit (c : Char) := spaces.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi)
private def indentError := Expr.label (.choice [[.semanticPred true " False ", spaceClass]]) "indent"
private def badItems : List Expr := [.ref "Ind" ["ind"], .andPred (.ref "Deeper" ["ind"]), indentError]
private def displayGuard := Expr.choice [[.semanticPred true " displays ind ", .ref "DisplayStart" []]]

/-- The result after the indentation, from the result of `Deeper` there. -/
def badOutcomeOf (deeper : List Char → ParseResult) (n : Nat) (input : List Char) : ParseResult :=
  match IndentTotal.expected n input with
  | none => .ok none
  | some rest =>
      match deeper rest with
      | .error reason => if isLabelFailure reason then .ok none else .error reason
      | .ok none => .ok none
      | .ok (some _) => .error "label: indent"

/-- For every indentation parameter, delimiters included: BadIndent throws its
    label exactly where Deeper matches after the indentation. A label thrown in
    the lookahead is a mismatch, and any other error of Deeper is passed on. -/
theorem generated_bad_indent_of (env : Params) (arg : String) (n extra : Nat) (input : List Char)
    (value : integer env arg = some n) :
    recognizeEnv Generated.pegGrammar env (2*n + 6 + extra) (.ref "BadIndent" [arg]) input =
      badOutcomeOf (recognizeEnv Generated.pegGrammar [("ind", n)] (2*n + 3 + extra)
        (.ref "Deeper" ["ind"])) n input := by
  let fuel := 2*n + 4 + extra
  have args : [arg].mapM (integer env) = some [n] := by simp [List.mapM, List.mapM.loop, value]
  rw [show 2*n + 6 + extra = fuel + 1 + 1 by dsimp [fuel]; omega]
  change (match [arg].mapM (integer env) with
    | none => Except.error "opaque argument for BadIndent"
    | some vs => recognizeEnv Generated.pegGrammar (List.zip ["ind"] vs) (fuel + 1) (.choice [badItems]) input) = _
  rw [args]
  let scope := [("ind", n)]
  change runChoices (fun xs => runSequence (fun e item rest => recognizeEnv Generated.pegGrammar e fuel item rest)
    (fun _ _ _ => .ok none) scope xs input) [badItems] = _
  have ind := IndentTotal.generated_indent n input scope "ind" (extra+1) (by rfl)
  rw [show 2*n + 3 + (extra+1) = fuel by dsimp [fuel]; omega] at ind
  cases found : IndentTotal.expected n input with
  | none =>
      simp [badItems, badOutcomeOf, ind, found, runChoices, runSequence, foldChoice, List.foldlM,
        Bind.bind, Except.bind, pure, Except.pure, Except.map]
  | some rest =>
      have look : recognizeEnv Generated.pegGrammar scope fuel (.andPred (.ref "Deeper" ["ind"])) rest =
          match recognizeEnv Generated.pegGrammar scope (2*n + 3 + extra) (.ref "Deeper" ["ind"]) rest with
          | .error reason => if isLabelFailure reason then .ok none else .error reason
          | .ok none => .ok none
          | .ok (some _) => .ok (some rest) := by
        rw [show fuel = (2*n + 3 + extra) + 1 by dsimp [fuel]; omega]
        exact and_pred _ _ _ _ _
      have label : recognizeEnv Generated.pegGrammar scope fuel indentError rest = .error "label: indent" := by
        rw [show fuel = (2*n + extra) + 4 by dsimp [fuel]; omega]
        exact label_of_miss _ _ _ _ _ _ (by rfl)
      cases read : recognizeEnv Generated.pegGrammar scope (2*n + 3 + extra) (.ref "Deeper" ["ind"]) rest with
      | error reason =>
          rw [read] at look
          cases thrown : isLabelFailure reason <;>
          simp [badItems, badOutcomeOf, ind, found, look, read, thrown, runChoices, runSequence, foldChoice,
            List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map]
      | ok result =>
          rw [read] at look
          cases result <;>
            simp [badItems, badOutcomeOf, ind, found, look, read, label, runChoices, runSequence,
              foldChoice, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map]

/-- Deeper reads one space or tab where $$ is not a delimiter. -/
theorem generated_deeper_plain (n fuel : Nat) (input : List Char) (plain : n < displayBit) :
    recognizeEnv Generated.pegGrammar [("ind", n)] (fuel + 6) (.ref "Deeper" ["ind"]) input =
      .ok (match input with
        | [] => none
        | c :: rest => if spaceHit c then some rest else none) := by
  rw [show fuel + 6 = (fuel + 4) + 2 by omega, FormulaComposition.deeper]
  have off : predicate [("ind", n)] " displays ind " = some false := by
    show some (decide (displayBit ≤ n)) = some false
    simp [Nat.not_le.mpr plain]
  have semantic : recognizeEnv Generated.pegGrammar [("ind", n)] (fuel + 2)
      (.semanticPred true " displays ind ") input = .ok none :=
    semantic_of_false _ _ _ _ _ off
  have guard : recognizeEnv Generated.pegGrammar [("ind", n)] (fuel + 3) displayGuard input = .ok none := by
    rw [show fuel + 3 = (fuel + 2) + 1 by omega]
    unfold displayGuard
    rw [FormulaComposition.choice _ _ _ _ _ (by rfl)]
    simp [FormulaComposition.branches, foldChoice, UnboundSequenceTotal.follow, List.foldlM, semantic,
      Bind.bind, Except.bind, pure, Except.pure]
  have open_ : recognizeEnv Generated.pegGrammar [("ind", n)] (fuel + 4) (.notPred displayGuard) input =
      .ok (some input) := not_pred_of_miss _ _ _ _ _ guard
  have cls := PegModelTest.class_total Generated.pegGrammar [("ind", n)] (fuel + 3) spaces "[ \\t]" input
  show FormulaComposition.branches _ [[.notPred displayGuard, spaceClass]] input = _
  cases input with
  | nil =>
      simp [FormulaComposition.branches, foldChoice, UnboundSequenceTotal.follow, List.foldlM, open_,
        spaceClass, cls, Bind.bind, Except.bind, pure, Except.pure]
  | cons c tail =>
      have cls' : recognizeEnv Generated.pegGrammar [("ind", n)] (fuel + 4) spaceClass (c :: tail) =
          .ok (if spaceHit c then some tail else none) := cls
      cases hit : spaceHit c <;>
        simp [FormulaComposition.branches, foldChoice, UnboundSequenceTotal.follow, List.foldlM, open_,
          cls', hit, Bind.bind, Except.bind, pure, Except.pure]

def badOutcome (n : Nat) (input : List Char) : ParseResult :=
  match IndentTotal.expected n input with
  | some (c :: _) => if spaceHit c then .error "label: indent" else .ok none
  | _ => .ok none

/-- Where $$ is not a delimiter, BadIndent is the total function it was
    before Deeper excluded a display: no result of a child is assumed. -/
theorem generated_bad_indent (env : Params) (arg : String) (n extra : Nat) (input : List Char)
    (value : integer env arg = some n) (plain : n < displayBit) :
    recognizeEnv Generated.pegGrammar env (2*n + 9 + extra) (.ref "BadIndent" [arg]) input =
      badOutcome n input := by
  rw [show 2*n + 9 + extra = 2*n + 6 + (extra + 3) by omega,
    generated_bad_indent_of env arg n (extra + 3) input value]
  unfold badOutcomeOf badOutcome
  cases IndentTotal.expected n input with
  | none => rfl
  | some rest =>
      show (match recognizeEnv _ _ (2*n + 3 + (extra + 3)) _ rest with
        | .error reason => _
        | .ok none => _
        | .ok (some _) => _) = _
      rw [show 2*n + 3 + (extra + 3) = (2*n + extra) + 6 by omega, generated_deeper_plain n _ rest plain]
      cases rest with
      | nil => rfl
      | cons c tail => cases hit : spaceHit c <;> simp [hit]

end IndentedLabelTotal
