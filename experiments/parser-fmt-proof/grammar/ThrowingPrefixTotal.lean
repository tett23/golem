import PegModelTest
variable [PegModel.ParseEnv]

open PegModelTest
set_option maxHeartbeats 1000000

namespace ThrowingPrefixTotal

theorem false_then_literal_label (grammar : PegModel.Grammar) (env : PegModel.Params)
    (fuel : Nat) (value written name : String) (input : List Char) :
    PegModel.recognizeEnv grammar env (fuel + 4)
      (.label (.choice [[.semanticPred true " False ", .lit value written]]) name) input =
      .error ("label: " ++ name) := by
  have miss : PegModel.recognizeEnv grammar env (fuel + 3)
      (.choice [[.semanticPred true " False ", .lit value written]]) input = .ok none := by
    rfl
  simpa using PegModel.label_of_miss grammar env (fuel + 3)
    (.choice [[.semanticPred true " False ", .lit value written]]) input name miss

theorem literal_lookahead_total (grammar : PegModel.Grammar) (env : PegModel.Params)
    (fuel : Nat) (value written : String) (input : List Char) :
    PegModel.recognizeEnv grammar env (fuel + 2)
      (.andPred (.lit value written)) input =
      .ok (if value.toList.isPrefixOf input then some input else none) := by
  have literal := PegModelTest.literal_total grammar env fuel value written input
  change (match PegModel.recognizeEnv grammar env (fuel + 1) (.lit value written) input with
    | Except.error reason => if PegModel.isLabelFailure reason then Except.ok none else Except.error reason
    | Except.ok none => Except.ok none
    | Except.ok (some _) => Except.ok (some input)) = _
  rw [literal]
  cases h : value.toList.isPrefixOf input <;> simp [h]

theorem throwing_prefix_choice (grammar : PegModel.Grammar) (env : PegModel.Params)
    (fuel : Nat) (value written name : String) (input : List Char) :
    PegModel.recognizeEnv grammar env (fuel + 6)
      (.choice [[.andPred (.lit value written),
        .label (.choice [[.semanticPred true " False ", .lit value written]]) name]]) input =
      (if value.toList.isPrefixOf input then .error ("label: " ++ name) else .ok none) := by
  have look := literal_lookahead_total grammar env (fuel + 3) value written input
  have lookFuel : fuel + 3 + 2 = fuel + 5 := by omega
  rw [lookFuel] at look
  have outerFuel : fuel + 6 = (fuel + 5) + 1 := by omega
  rw [outerFuel]
  change PegModel.runChoices
    (fun items => PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv grammar scope (fuel + 5) item rest)
      _ env items input)
    [[.andPred (.lit value written),
      .label (.choice [[.semanticPred true " False ", .lit value written]]) name]] = _
  cases hit : value.toList.isPrefixOf input with
  | false =>
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, look, hit]
      rfl
  | true =>
      have labelAt : PegModel.recognizeEnv grammar env (fuel + 5)
          (.label (.choice [[.semanticPred true " False ", .lit value written]]) name) input =
          .error ("label: " ++ name) := by
        simpa [Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using
          false_then_literal_label grammar env (fuel + 1) value written name input
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence,
        look, hit, labelAt]
      rfl

theorem generated_too_deep (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 7)
      (.ref "TooDeep" []) input =
      (if ("#".toList).isPrefixOf input then .error "label: heading_level" else .ok none) := by
  have refFuel : fuel + 7 = (fuel + 6) + 1 := by omega
  rw [refFuel]
  change PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 6)
    (.choice [[.andPred (.lit "#" "'#'"),
      .label (.choice [[.semanticPred true " False ", .lit "#" "'#'"]]) "heading_level"]]) input = _
  simpa using throwing_prefix_choice Generated.pegGrammar [] fuel "#" "'#'" "heading_level" input

theorem generated_reserved_bracket (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 7)
      (.ref "ReservedBracket" []) input =
      (if ("[!".toList).isPrefixOf input then .error "label: reserved" else .ok none) := by
  have refFuel : fuel + 7 = (fuel + 6) + 1 := by omega
  rw [refFuel]
  change PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 6)
    (.choice [[.andPred (.lit "[!" "'[!'"),
      .label (.choice [[.semanticPred true " False ", .lit "[!" "'[!'"]]) "reserved"]]) input = _
  simpa using throwing_prefix_choice Generated.pegGrammar [] fuel "[!" "'[!'" "reserved" input

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "TooDeep" []) "# title".toList = .error "label: heading_level" := by
  simpa using generated_too_deep "# title".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "TooDeep" []) "title".toList = .ok none := by
  simpa using generated_too_deep "title".toList 0

theorem literal_then_false_label (grammar : PegModel.Grammar) (env : PegModel.Params)
    (fuel : Nat) (value written name : String) (input : List Char) :
    PegModel.recognizeEnv grammar env (fuel + 5)
      (.choice [[.lit value written,
        .label (.choice [[.semanticPred true " False "]]) name]]) input =
      (if value.toList.isPrefixOf input then .error ("label: " ++ name) else .ok none) := by
  have literal := PegModelTest.literal_total grammar env (fuel + 3) value written input
  have literalFuel : fuel + 3 + 1 = fuel + 4 := by omega
  rw [literalFuel] at literal
  have outerFuel : fuel + 5 = (fuel + 4) + 1 := by omega
  rw [outerFuel]
  change PegModel.runChoices
    (fun items => PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv grammar scope (fuel + 4) item rest)
      _ env items input)
    [[.lit value written,
      .label (.choice [[.semanticPred true " False "]]) name]] = _
  cases hit : value.toList.isPrefixOf input with
  | false =>
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, literal, hit]
      rfl
  | true =>
      have thrown : PegModel.recognizeEnv grammar env (fuel + 4)
          (.label (.choice [[.semanticPred true " False "]]) name)
          (input.drop value.toList.length) = .error ("label: " ++ name) := by
        rfl
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence,
        literal, hit, thrown]
      rfl

theorem generated_bad_break (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 6)
      (.ref "BadBreak" []) input =
      (if ("\\".toList).isPrefixOf input then .error "label: hard_break" else .ok none) := by
  have refFuel : fuel + 6 = (fuel + 5) + 1 := by omega
  rw [refFuel]
  change PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 5)
    (.choice [[.lit "\\" "'\\\\'",
      .label (.choice [[.semanticPred true " False "]]) "hard_break"]]) input = _
  simpa using literal_then_false_label Generated.pegGrammar [] fuel "\\" "'\\\\'" "hard_break" input

example : PegModel.recognizeEnv Generated.pegGrammar [] 6
    (.ref "BadBreak" []) "\\x".toList = .error "label: hard_break" := by
  simpa using generated_bad_break "\\x".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 6
    (.ref "BadBreak" []) "x".toList = .ok none := by
  simpa using generated_bad_break "x".toList 0

theorem generated_lbr_total (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 4)
      (.ref "LBr" []) input =
      .ok (if ("[".toList).isPrefixOf input then some (input.drop 1) else none) := by
  calc
    _ = PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 3)
      (.choice [[.lit "[" "'['"]]) input := by rfl
    _ = PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 2)
      (.lit "[" "'['") input :=
        PegModelTest.single_literal_choice Generated.pegGrammar [] (fuel + 1) "[" "'['" input
    _ = _ := by
      simpa using PegModelTest.literal_total Generated.pegGrammar [] (fuel + 1) "[" "'['" input

theorem false_then_child_label (grammar : PegModel.Grammar) (env : PegModel.Params)
    (fuel : Nat) (child : PegModel.Expr) (name : String) (input : List Char) :
    PegModel.recognizeEnv grammar env (fuel + 4)
      (.label (.choice [[.semanticPred true " False ", child]]) name) input =
      .error ("label: " ++ name) := by
  have miss : PegModel.recognizeEnv grammar env (fuel + 3)
      (.choice [[.semanticPred true " False ", child]]) input = .ok none := by rfl
  simpa using PegModel.label_of_miss grammar env (fuel + 3)
    (.choice [[.semanticPred true " False ", child]]) input name miss

theorem generated_bad_bracket (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 7)
      (.ref "BadBracket" []) input =
      (if ("[".toList).isPrefixOf input then .error "label: bracket" else .ok none) := by
  have refFuel : fuel + 7 = (fuel + 6) + 1 := by omega
  rw [refFuel]
  change PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 6)
    (.choice [[.andPred (.ref "LBr" []),
      .label (.choice [[.semanticPred true " False ", .ref "LBr" []]]) "bracket"]]) input = _
  have choiceFuel : fuel + 6 = (fuel + 5) + 1 := by omega
  rw [choiceFuel]
  change PegModel.runChoices
    (fun items => PegModel.runSequence
      (fun scope item rest => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 5) item rest)
      _ [] items input)
    [[.andPred (.ref "LBr" []),
      .label (.choice [[.semanticPred true " False ", .ref "LBr" []]]) "bracket"]] = _
  have child := generated_lbr_total input (fuel + 1)
  have childFuel : fuel + 1 + 4 = fuel + 5 := by omega
  rw [childFuel] at child
  have look : PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 5)
      (.andPred (.ref "LBr" [])) input =
      .ok (if ("[".toList).isPrefixOf input then some input else none) := by
    have innerFuel : fuel + 5 = (fuel + 4) + 1 := by omega
    rw [innerFuel]
    change (match PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 4)
      (.ref "LBr" []) input with
      | Except.error reason => if PegModel.isLabelFailure reason then Except.ok none else Except.error reason
      | Except.ok none => Except.ok none
      | Except.ok (some _) => Except.ok (some input)) = _
    have childAt := generated_lbr_total input fuel
    rw [childAt]
    cases h : ("[".toList).isPrefixOf input <;> simp [h]
  cases hit : ("[".toList).isPrefixOf input with
  | false =>
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, look, hit]
      rfl
  | true =>
      have labelAt : PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 5)
          (.label (.choice [[.semanticPred true " False ", .ref "LBr" []]]) "bracket") input =
          .error "label: bracket" := by
        simpa using false_then_child_label Generated.pegGrammar [] (fuel + 1)
          (.ref "LBr" []) "bracket" input
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence,
        look, hit, labelAt]
      rfl

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "BadBracket" []) "[x".toList = .error "label: bracket" := by
  simpa using generated_bad_bracket "[x".toList 0

example : PegModel.recognizeEnv Generated.pegGrammar [] 7
    (.ref "BadBracket" []) "x".toList = .ok none := by
  simpa using generated_bad_bracket "x".toList 0

private def rangeOpening : List PegModel.Expr :=
  ((Generated.pegGrammar.rules.find? (fun r => r.name == "RangeExpr")).bind
    (fun rule => rule.alts.head?)).map (·.items) |>.getD []

theorem generated_range_opening (env : PegModel.Params) (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar env (fuel + 6) (.choice [rangeOpening]) input =
      (if "...".toList.isPrefixOf input then .error "label: range_end" else .ok none) := by
  exact throwing_prefix_choice Generated.pegGrammar env fuel "..." "'...'" "range_end" input

private def lineEnd : PegModel.Expr := .choice [[.ref "Nl" []], [.notPred .any]]
private def slashLineEnd : PegModel.Expr := .choice [[.lit "\\" "'\\\\'", lineEnd]]

private def endsLine : List Char → Bool
  | [] | '\n' :: _ | '\r' :: '\n' :: _ => true
  | _ => false

private theorem slash_line_end_guard (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel+8) (.andPred slashLineEnd) input =
      .ok (if "\\".toList.isPrefixOf input && endsLine (input.drop 1) then some input else none) := by
  have parse : PegModel.recognizeEnv Generated.pegGrammar [] (fuel+7) slashLineEnd input =
      .ok (if "\\".toList.isPrefixOf input then
        match input.drop 1 with
        | [] => some []
        | '\r' :: '\n' :: rest => some rest
        | '\n' :: rest => some rest
        | _ => none
      else none) := by
    change PegModel.runChoices (fun items => PegModel.runSequence
      (fun env e x => PegModel.recognizeEnv Generated.pegGrammar env (fuel+6) e x) _ [] items input)
      [[.lit "\\" "'\\\\'", lineEnd]] = _
    have lit := PegModelTest.literal_total Generated.pegGrammar [] (fuel+5) "\\" "'\\\\'" input
    have size : "\\".toList.length = 1 := rfl
    have endAt := PegModelTest.generated_newline_or_eof [] fuel
    cases hit : "\\".toList.isPrefixOf input with
    | false => simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit]; rfl
    | true =>
        cases tail : input.drop 1 with
        | nil => simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit, size, lineEnd, endAt, tail]; rfl
        | cons c rest =>
            by_cases nl : c = '\n'
            · subst c; simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit, size, lineEnd, endAt, tail]; rfl
            · by_cases hr : c = '\r'
              · subst hr
                cases rest with
                | nil => simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit, size, lineEnd, endAt, tail, nl]; rfl
                | cons c2 rest2 =>
                    by_cases h2 : c2 = '\n'
                    · subst h2; simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit, size, lineEnd, endAt, tail]; rfl
                    · simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit, size, lineEnd, endAt, tail, h2]; rfl
              · simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, lit, hit, size, lineEnd, endAt, tail, nl, hr]; rfl
  change (match PegModel.recognizeEnv Generated.pegGrammar [] (fuel+7) slashLineEnd input with
    | .error reason => if PegModel.isLabelFailure reason then Except.ok none else Except.error reason
    | .ok none => Except.ok none
    | .ok (some _) => Except.ok (some input)) = _
  rw [parse]
  cases "\\".toList.isPrefixOf input <;> cases input.drop 1 with
  | nil => rfl
  | cons c rest =>
      by_cases h : c = '\n'
      · subst h; simp [endsLine]
      · by_cases hr : c = '\r'
        · subst hr; cases rest with
          | nil => simp [endsLine]
          | cons c2 rest2 => by_cases h2 : c2 = '\n' <;> simp [endsLine, h2]
        · simp [endsLine, h, hr]

theorem generated_row_break (env : PegModel.Params) (input : List Char) (fuel : Nat) :
    PegModel.recognizeEnv Generated.pegGrammar env (fuel+10) (.ref "RowBreak" []) input =
      (if "\\".toList.isPrefixOf input && endsLine (input.drop 1) then .error "label: hard_break" else .ok none) := by
  change PegModel.runChoices (fun items => PegModel.runSequence
    (fun env e x => PegModel.recognizeEnv Generated.pegGrammar env (fuel+8) e x) _ [] items input)
    [[.andPred slashLineEnd, .ref "BadBreak" []]] = _
  have guardAt := slash_line_end_guard input fuel
  have badAt := generated_bad_break input (fuel+2)
  cases a : "\\".toList.isPrefixOf input <;> cases b : endsLine (input.drop 1) <;>
    simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, guardAt, badAt, a, b] <;> rfl

namespace HeadingProof

open PegModel

private def thenRead (result : ParseResult) (next : List Char → ParseResult) : ParseResult :=
  match result with
  | .ok (some rest) => next rest
  | other => other

private def alternatives : List (List Expr) :=
  [[.ref "TooDeep" []], [.ref "Ws" [], .star (.ref "HeadInline" ["ind"]), .ref "EOL" []]]

private def headingTail (ind fuel : Nat) (input : List Char) : ParseResult :=
  let read := recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7)
  if "#".toList.isPrefixOf input then .error "label: heading_level" else
    thenRead (read (.ref "Ws" []) input) (fun rest =>
      thenRead (read (.star (.ref "HeadInline" ["ind"])) rest) (read (.ref "EOL" [])))

private theorem choose_tail (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+8) (.choice alternatives) input =
      headingTail ind fuel input := by
  have deep : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7) (.ref "TooDeep" []) input =
      (if "#".toList.isPrefixOf input then .error "label: heading_level" else .ok none) :=
    generated_too_deep input fuel
  change runChoices (fun items => runSequence (fun scope e x => recognizeEnv Generated.pegGrammar scope (fuel+7) e x)
    _ [("ind", ind)] items input) alternatives = _
  cases hash : "#".toList.isPrefixOf input with
  | true => simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail]; rfl
  | false =>
      cases ws : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7) (.ref "Ws" []) input with
      | error reason => simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail, ws, thenRead]; rfl
      | ok value =>
          cases value with
          | none => simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail, ws, thenRead]; rfl
          | some a =>
              cases content : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7) (.star (.ref "HeadInline" ["ind"])) a with
              | error reason => simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail, ws, thenRead, content]; rfl
              | ok val =>
                  cases val with
                  | none => simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail, ws, thenRead, content]; rfl
                  | some b =>
                      cases eol : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+7) (.ref "EOL" []) b with
                      | error reason => simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail, ws, thenRead, content, eol]; rfl
                      | ok tail => cases tail <;> simp [alternatives, runChoices, foldChoice, runSequence, deep, hash, headingTail, ws, thenRead, content, eol] <;> rfl

theorem generated_heading (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+10) (.ref "Heading" ["ind"]) input =
      thenRead (recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+8) (.ref "Ind" ["ind"]) input)
        (fun rest => thenRead (recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+8) (.ref "HashMark" []) rest)
          (headingTail ind fuel)) := by
  change runChoices (fun items => runSequence (fun scope e x => recognizeEnv Generated.pegGrammar scope (fuel+8) e x)
    _ [("ind", ind)] items input) [[.ref "Ind" ["ind"], .ref "HashMark" [], .choice alternatives]] = _
  cases indent : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+8) (.ref "Ind" ["ind"]) input with
  | error reason => simp [runChoices, foldChoice, runSequence, indent, thenRead]; rfl
  | ok v =>
      cases v with
      | none => simp [runChoices, foldChoice, runSequence, indent, thenRead]; rfl
      | some a =>
          cases mark : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+8) (.ref "HashMark" []) a with
          | error reason => simp [runChoices, foldChoice, runSequence, indent, thenRead, mark]; rfl
          | ok val =>
              cases val with
              | none => simp [runChoices, foldChoice, runSequence, indent, thenRead, mark]; rfl
              | some b =>
                  cases tail : headingTail ind fuel b with
                  | error reason => simp [runChoices, foldChoice, runSequence, indent, thenRead, mark, choose_tail, tail]; rfl
                  | ok endVal => cases endVal <;> simp [runChoices, foldChoice, runSequence, indent, thenRead, mark, choose_tail, tail] <;> rfl

end HeadingProof

end ThrowingPrefixTotal
