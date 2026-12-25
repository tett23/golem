import PegModelTest
variable [PegModel.ParseEnv]

open PegModelTest
set_option maxHeartbeats 1000000

namespace EscapeTotal

def expected (value : String) (ranges : List (Nat × Nat))
    (input : List Char) : Option (List Char) :=
  if value.toList.isPrefixOf input then
    match input.drop value.toList.length with
    | [] => none
    | c :: rest => if ranges.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi)
      then none else some rest
  else none

theorem literal_not_class_any (grammar : PegModel.Grammar) (env : PegModel.Params)
    (boundLength : PegModel.Params → PegModel.Expr → List Char → Except String (Option Nat))
    (value written classWritten : String) (ranges : List (Nat × Nat))
    (input : List Char) (fuel : Nat) :
    PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv grammar scope (fuel + 2) item rest)
      boundLength env
        [.lit value written, .notPred (.charClass ranges classWritten), .any] input =
      .ok (expected value ranges input) := by
  have literal := PegModelTest.literal_total grammar env (fuel + 1) value written input
  have literalFuel : fuel + 1 + 1 = fuel + 2 := by omega
  rw [literalFuel] at literal
  cases hp : value.toList.isPrefixOf input with
  | false => simp [PegModel.runSequence, literal, hp, expected] <;> rfl
  | true =>
      have notClass := PegModelTest.not_class grammar env fuel ranges classWritten
        (input.drop value.toList.length)
      cases rest : input.drop value.toList.length with
      | nil =>
          rw [rest] at notClass
          have anyAt : PegModel.recognizeEnv grammar env (fuel + 2) .any [] = .ok none := by rfl
          simp [PegModel.runSequence, literal, notClass, anyAt, hp, expected, rest] <;> rfl
      | cons c tail =>
          rw [rest] at notClass
          have anyAt : PegModel.recognizeEnv grammar env (fuel + 2) .any (c :: tail) =
              .ok (some tail) := by rfl
          cases hc : ranges.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) <;>
            simp [PegModel.runSequence, literal, notClass, anyAt, hp, expected, rest, hc] <;> rfl

def escapeExpected (value : String) (input : List Char) : Option (List Char) :=
  if value.toList.isPrefixOf input then
    match input.drop value.toList.length with
    | [] => none
    | '\n' :: _ => none
    | '\r' :: '\n' :: _ => none
    | _ :: rest => some rest
  else none

private theorem not_nl_eval_pred (env : PegModel.Params) (fuel : Nat) (tail : List Char) :
    PegModel.recognizeEnv Generated.pegGrammar env (fuel + 6) (.notPred (.ref "Nl" [])) tail =
      .ok (match tail with
        | '\r' :: '\n' :: _ => none
        | '\n' :: _ => none
        | _ => some tail) := by
  have nl := PegModelTest.generated_nl_eval env (fuel + 1) tail
  have nlFuel : fuel + 1 + 4 = fuel + 5 := by omega
  rw [nlFuel] at nl
  change (match PegModel.recognizeEnv Generated.pegGrammar env (fuel + 5) (.ref "Nl" []) tail with
    | Except.error reason => if PegModel.isLabelFailure reason then Except.ok (some tail) else Except.error reason
    | Except.ok none => Except.ok (some tail)
    | Except.ok (some _) => Except.ok none) = _
  rw [nl]
  cases tail with
  | nil => rfl
  | cons c rest =>
      by_cases hn : c = '\n'
      · subst c; simp
      · by_cases hr : c = '\r'
        · subst c
          cases rest with
          | nil => simp [hn]
          | cons c2 rest2 =>
              by_cases h2 : c2 = '\n'
              · subst c2; simp
              · simp [h2]
        · simp [hn, hr]

theorem literal_not_nl_any (env : PegModel.Params)
    (boundLength : PegModel.Params → PegModel.Expr → List Char → Except String (Option Nat))
    (value written : String) (input : List Char) (fuel : Nat) :
    PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 6) item rest)
      boundLength env
        [.lit value written, .notPred (.ref "Nl" []), .any] input =
      .ok (escapeExpected value input) := by
  have literal := PegModelTest.literal_total Generated.pegGrammar env (fuel + 5) value written input
  have literalFuel : fuel + 5 + 1 = fuel + 6 := by omega
  rw [literalFuel] at literal
  cases hp : value.toList.isPrefixOf input with
  | false => simp [PegModel.runSequence, literal, hp, escapeExpected] <;> rfl
  | true =>
      cases ht : input.drop value.toList.length with
      | nil =>
          have notNl := not_nl_eval_pred env fuel []
          have anyAt : PegModel.recognizeEnv Generated.pegGrammar env (fuel + 6) .any [] = .ok none := by rfl
          simp [PegModel.runSequence, literal, notNl, anyAt, hp, escapeExpected, ht] <;> rfl
      | cons c rest =>
          have notNl := not_nl_eval_pred env fuel (c :: rest)
          have anyAt : PegModel.recognizeEnv Generated.pegGrammar env (fuel + 6) .any (c :: rest) =
              .ok (some rest) := by rfl
          by_cases hn : c = '\n'
          · subst c
            simp [PegModel.runSequence, literal, notNl, hp, escapeExpected, ht] <;> rfl
          · by_cases hr : c = '\r'
            · subst c
              cases rest with
              | nil =>
                  simp [PegModel.runSequence, literal, notNl, anyAt, hp, escapeExpected, ht, hn] <;> rfl
              | cons c2 rest2 =>
                  by_cases h2 : c2 = '\n'
                  · subst c2
                    simp [PegModel.runSequence, literal, notNl, hp, escapeExpected, ht] <;> rfl
                  · simp [PegModel.runSequence, literal, notNl, anyAt, hp, escapeExpected, ht, h2] <;> rfl
            · simp [PegModel.runSequence, literal, notNl, anyAt, hp, escapeExpected, ht, hn, hr] <;> rfl

def escapeItems : List PegModel.Expr :=
  [.lit "\\" "'\\\\'", .notPred (.ref "Nl" []), .any]

theorem generated_escape (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 8)
      (.ref "Escape" []) input =
      .ok (escapeExpected "\\" input) := by
  have refFuel : fuel + 8 = (fuel + 7) + 1 := by omega
  rw [refFuel]
  change PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 7)
    (.choice [escapeItems]) input = _
  have choiceFuel : fuel + 7 = (fuel + 6) + 1 := by omega
  rw [choiceFuel]
  change PegModel.runChoices
    (fun items => PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 6) item rest)
      _ [] items input) [escapeItems] = _
  simp only [PegModel.runChoices, PegModel.foldChoice, List.foldlM]
  rw [show escapeItems = [.lit "\\" "'\\\\'", .notPred (.ref "Nl" []), .any] from rfl]
  rw [literal_not_nl_any [] _ "\\" "'\\\\'" input fuel]
  rfl

theorem generated_reserved_body_escape_shape :
    ((Generated.pegGrammar.rules.find? (fun rule => rule.name == "ReservedBracketBody")).map
      (fun rule => match rule.alts with
        | [alt] => match alt.items with
          | [.star (.choice (first :: _))] => first
          | _ => []
        | _ => [])) = some escapeItems := by rfl

theorem generated_reserved_body_escape (input : List Char) (fuel : Nat) :
    PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 6) item rest)
      (fun _ _ _ => .ok none) [] escapeItems input =
      .ok (escapeExpected "\\" input) := by
  simpa [escapeItems] using literal_not_nl_any [] (fun _ _ _ => .ok none) "\\" "'\\\\'" input fuel

example : PegModel.recognizeEnv Generated.pegGrammar [] 8
    (.ref "Escape" []) "\\x".toList = .ok (some []) := by
  simpa using generated_escape "\\x".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 8
    (.ref "Escape" []) "\\\n".toList = .ok none := by
  simpa using generated_escape "\\\n".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 8
    (.ref "Escape" []) "\\\r\n".toList = .ok none := by
  simpa using generated_escape "\\\r\n".toList 0

def reservedOrdinary : List PegModel.Expr :=
  [.notPred (.charClass [(91, 91), (93, 93), (92, 92), (10, 10)] "[\\[\\]\\\\\\n]"),
   .notPred (.lit "\r\n" "'\\r\\n'"), .any]

theorem generated_reserved_body_ordinary_shape :
    ((Generated.pegGrammar.rules.find? (fun rule => rule.name == "ReservedBracketBody")).bind
      (fun rule => match rule.alts with
        | [alt] => match alt.items with
          | [.star (.choice alts)] => alts[3]?
          | _ => none
        | _ => none)) = some reservedOrdinary := by rfl

theorem generated_reserved_body_ordinary (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 4)
      (.choice [reservedOrdinary]) input =
      .ok (match input with
        | [] => none
        | '\r' :: '\n' :: _ => none
        | c :: rest => if [(91, 91), (93, 93), (92, 92), (10, 10)].any
            (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) then none else some rest) := by
  exact PegModelTest.nonclass_crlf_any _ _ _ _ _ _

/- After the longer recovery alternative fails, SkippedReserved can
   consume its opening delimiter alone. The last alternative consumes "..". -/
theorem generated_skipped_literal_shapes :
    ((Generated.pegGrammar.rules.find? (fun r => r.name == "SkippedReserved")).map
      (fun r => (r.alts[1]?.map (fun a => a.items), r.alts[3]?.map (fun a => a.items)))) =
      some (some [.lit "[!" "'[!'"], some [.lit ".." "'..'"]) := by rfl

def skippedAtItems : List PegModel.Expr :=
  [.lit "@!" "'@!'", .star (.choice [[.notPred (.ref "Nl" []), .any]])]

theorem generated_skipped_at_shape :
    ((Generated.pegGrammar.rules.find? (fun r => r.name == "SkippedReserved")).bind
      (fun r => r.alts[2]?.map (fun a => a.items))) = some skippedAtItems := by rfl

theorem generated_skipped_at (input : List Char) (extra : Nat)
    (boundLength : PegModel.Params → PegModel.Expr → List Char → Except String (Option Nat)) :
    PegModel.runSequence (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope
      ((input.drop 2).length + 8 + extra) item rest) boundLength [] skippedAtItems input =
      .ok (if "@!".toList.isPrefixOf input then
        some (skipLineExpected (input.drop 2)) else none) := by
  have lit := literal_total Generated.pegGrammar [] ((input.drop 2).length + 7 + extra)
    "@!" "'@!'" input
  rw [show (input.drop 2).length + 7 + extra + 1 = (input.drop 2).length + 8 + extra by omega] at lit
  have star := star_not_nl_total (input.drop 2) extra
  simp only [List.length_drop] at lit star
  cases hp : "@!".toList.isPrefixOf input <;>
    simp [skippedAtItems, PegModel.runSequence, lit, hp, show "@!".toList.length = 2 by rfl,
      Except.bind, Bind.bind, pure, Except.pure, star] <;> rfl

end EscapeTotal
