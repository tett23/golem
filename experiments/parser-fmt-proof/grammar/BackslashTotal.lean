import ThrowingPrefixTotal
variable [PegModel.ParseEnv]

open PegModelTest ThrowingPrefixTotal
set_option maxHeartbeats 1000000

namespace BackslashTotal

def nlStarts : List Char → Bool
  | '\r' :: '\n' :: _ => true
  | '\n' :: _ => true
  | _ => false

def expected (value : String) (input : List Char) : Option (List Char) :=
  if value.toList.isPrefixOf input then
    let rest := input.drop value.toList.length
    if nlStarts rest then some rest else none
  else none

theorem literal_then_nl_lookahead (env : PegModel.Params)
    (boundLength : PegModel.Params → PegModel.Expr → List Char → Except String (Option Nat))
    (value written : String) (input : List Char) (fuel : Nat) :
    PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 5) item rest)
      boundLength env [.lit value written, .andPred (.ref "Nl" [])] input =
      .ok (expected value input) := by
  have literal := PegModelTest.literal_total Generated.pegGrammar env (fuel + 4) value written input
  have literalFuel : fuel + 4 + 1 = fuel + 5 := by omega
  rw [literalFuel] at literal
  cases hp : value.toList.isPrefixOf input with
  | false => simp [PegModel.runSequence, literal, hp, expected] <;> rfl
  | true =>
      let rest := input.drop value.toList.length
      have nl := PegModelTest.generated_nl_eval env fuel rest
      have look : PegModel.recognizeEnv Generated.pegGrammar env (fuel + 5) (.andPred (.ref "Nl" [])) rest =
          .ok (if nlStarts rest then some rest else none) := by
        change (match PegModel.recognizeEnv Generated.pegGrammar env (fuel + 4) (.ref "Nl" []) rest with
          | Except.error reason => if PegModel.isLabelFailure reason then Except.ok none else Except.error reason
          | Except.ok none => Except.ok none
          | Except.ok (some _) => Except.ok (some rest)) = _
        rw [nl]
        cases rest with
        | nil => rfl
        | cons c tail =>
            by_cases hn : c = '\n'
            · subst c; simp [nlStarts]
            · by_cases hr : c = '\r'
              · subst c
                cases tail with
                | nil => simp [nlStarts, hn]
                | cons c2 tail2 =>
                    by_cases h2 : c2 = '\n'
                    · subst c2; simp [nlStarts]
                    · simp [nlStarts, h2]
              · simp [nlStarts, hn, hr]
      cases hn : nlStarts rest <;>
        simp [PegModel.runSequence, literal, look, hp, hn, expected, rest] <;> rfl

theorem generated_backslash (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 7)
      (.ref "Backslash" []) input =
      .ok (expected "\\" input) := by
  have refFuel : fuel + 7 = (fuel + 6) + 1 := by omega
  rw [refFuel]
  change PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 6)
    (.choice [[.lit "\\" "'\\\\'", .andPred (.ref "Nl" [])]]) input = _
  have choiceFuel : fuel + 6 = (fuel + 5) + 1 := by omega
  rw [choiceFuel]
  change PegModel.runChoices
    (fun items => PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 5) item rest)
      _ [] items input)
    [[.lit "\\" "'\\\\'", .andPred (.ref "Nl" [])]] = _
  simp only [PegModel.runChoices, PegModel.foldChoice, List.foldlM]
  rw [literal_then_nl_lookahead [] _ "\\" "'\\\\'" input fuel]
  rfl

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "Backslash" []) "\\\n".toList = .ok (some "\n".toList) := by
  simpa using generated_backslash "\\\n".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "Backslash" []) "\\\r\n".toList = .ok (some "\r\n".toList) := by
  simpa using generated_backslash "\\\r\n".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "Backslash" []) "\\x".toList = .ok none := by
  simpa using generated_backslash "\\x".toList 0

open PegModel

private theorem backslash_in_scope (env : Params) (input : List Char) (fuel : Nat) :
    recognizeEnv Generated.pegGrammar env (fuel+7) (.ref "Backslash" []) input =
      .ok (expected "\\" input) := by
  exact generated_backslash input fuel

private def hasNext (result : ParseResult) : ParseResult :=
  match result with
  | .ok (some []) => .ok none
  | other => other

private theorem look_any (env : Params) (input : List Char) (fuel : Nat) :
    recognizeEnv Generated.pegGrammar env (fuel+7) (.andPred .any) input =
      (match input with | [] => .ok none | _ :: _ => .ok (some input)) := by
  cases input <;> rfl

theorem generated_hard_break (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+9) (.ref "HardBreak" ["ind"]) input =
      match expected "\\" input with
      | none => .ok none
      | some tail => hasNext (recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7)
          (.ref "LineContinuation" ["ind"]) tail) := by
  change runChoices (fun items => runSequence (fun scope e x => recognizeEnv Generated.pegGrammar scope (fuel+7) e x)
    _ [("ind", ind)] items input)
    [[.ref "Backslash" [], .ref "LineContinuation" ["ind"], .andPred .any]] = _
  have opening := backslash_in_scope [("ind", ind)] input fuel
  cases slash : expected "\\" input with
  | none => simp [runChoices, foldChoice, runSequence, opening, slash]; rfl
  | some tail =>
      cases line : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7) (.ref "LineContinuation" ["ind"]) tail with
      | error reason => simp [runChoices, foldChoice, runSequence, opening, slash, line, hasNext]; rfl
      | ok value =>
          cases value with
          | none => simp [runChoices, foldChoice, runSequence, opening, slash, line, hasNext]; rfl
          | some rest => cases rest <;> simp [runChoices, foldChoice, runSequence, opening, slash, line, look_any, hasNext] <;> rfl

end BackslashTotal
