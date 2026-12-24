import PegModelTest
variable [PegModel.ParseEnv]

namespace ReservedCommentTotal

open PegModel PegModelTest

private def bodyItems (value written : String) : List Expr :=
  [.notPred (.lit value written), .notPred (.ref "Nl" []), .any]
private def body (value written : String) := Expr.choice [bodyItems value written]

def stops (value : String) (input : List Char) : Bool :=
  value.toList.isPrefixOf input || match input with
    | '\n' :: _ => true
    | '\r' :: '\n' :: _ => true
    | _ => false

def suffix (value : String) : List Char → List Char
  | [] => []
  | c :: rest => if stops value (c :: rest) then c :: rest else suffix value rest

private theorem step (env : Params) (value written : String)
    (input : List Char) (fuel : Nat) :
    recognizeEnv Generated.pegGrammar env (fuel + 7) (body value written) input =
      .ok (if stops value input then none else input.tail?) := by
  change runChoices (fun xs => runSequence
    (fun sc item rest => recognizeEnv Generated.pegGrammar sc (fuel + 6) item rest)
    _ env xs input) [bodyItems value written] = _
  have delim := not_literal_total Generated.pegGrammar env (fuel + 4) value written input
  have nl := generated_nl_eval env (fuel + 1) input
  rw [show fuel + 1 + 4 = fuel + 5 by omega] at nl
  have notNl : recognizeEnv Generated.pegGrammar env (fuel + 6) (.notPred (.ref "Nl" [])) input =
      .ok (match input with
        | '\r' :: '\n' :: _ => none
        | '\n' :: _ => none
        | _ => some input) := by
    change (match recognizeEnv Generated.pegGrammar env (fuel + 5) (.ref "Nl" []) input with
      | Except.error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
      | Except.ok none => Except.ok (some input)
      | Except.ok (some _) => Except.ok none) = _
    rw [nl]
    cases input with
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
  have any : recognizeEnv Generated.pegGrammar env (fuel + 6) .any input = .ok input.tail? := by
    cases input <;> rfl
  cases input with
  | nil =>
      cases d : value.toList.isPrefixOf [] <;>
        simp [bodyItems, stops, delim, notNl, any, d, runChoices, foldChoice,
          runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl
  | cons c rest =>
      by_cases hn : c = '\n'
      · subst c
        cases d : value.toList.isPrefixOf ('\n' :: rest) <;>
          simp [bodyItems, stops, delim, notNl, any, d, runChoices, foldChoice,
            runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl
      · by_cases hr : c = '\r'
        · subst c
          cases rest with
          | nil =>
              cases d : value.toList.isPrefixOf ['\r'] <;>
                simp [bodyItems, stops, delim, notNl, any, d, hn, runChoices, foldChoice,
                  runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl
          | cons c2 rest2 =>
              by_cases h2 : c2 = '\n'
              · subst c2
                cases d : value.toList.isPrefixOf ('\r' :: '\n' :: rest2) <;>
                  simp [bodyItems, stops, delim, notNl, any, d, runChoices, foldChoice,
                    runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl
              · cases d : value.toList.isPrefixOf ('\r' :: c2 :: rest2) <;>
                  simp [bodyItems, stops, delim, notNl, any, d, h2, runChoices, foldChoice,
                    runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl
        · cases d : value.toList.isPrefixOf (c :: rest) <;>
            simp [bodyItems, stops, delim, notNl, any, d, hn, hr, runChoices, foldChoice,
              runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl

theorem repeated (env : Params) (value written : String)
    (input : List Char) (extra : Nat) :
    recognizeEnv Generated.pegGrammar env (input.length + 8 + extra) (.star (body value written)) input =
      .ok (some (suffix value input)) := by
  induction input with
  | nil =>
      rw [show ([] : List Char).length + 8 + extra = extra + 7 + 1 by simp; omega]
      conv => lhs; unfold recognizeEnv
      have first := step env value written [] extra
      simp only [List.tail?, ite_self] at first
      simp [first, suffix]; rfl
  | cons c rest ih =>
      let inner := rest.length + 8 + extra
      rw [show (c :: rest).length + 8 + extra = inner + 1 by dsimp [inner]; omega]
      have first := step env value written (c :: rest) (rest.length + 1 + extra)
      rw [show rest.length + 1 + extra + 7 = inner by dsimp [inner]; omega] at first
      change recognizeEnv _ _ inner _ rest = _ at ih
      conv => lhs; unfold recognizeEnv
      cases stop : stops value (c :: rest) <;> simp [first, stop, ih, suffix, Id.run]

private theorem repeated_at (env : Params) (value written : String)
    (input : List Char) (fuel : Nat) (enough : input.length + 8 ≤ fuel) :
    recognizeEnv Generated.pegGrammar env fuel (.star (body value written)) input =
      .ok (some (suffix value input)) := by
  have result := repeated env value written input (fuel - (input.length + 8))
  simpa [show input.length + 8 + (fuel - (input.length + 8)) = fuel by omega] using result

def commentItems (value written : String) : List Expr :=
  [.lit value written, .star (body value written), .lit value written]

def result (value : String) (input : List Char) : Option (List Char) :=
  if value.toList.isPrefixOf input then
    let rest := suffix value (input.drop value.toList.length)
    if value.toList.isPrefixOf rest then some (rest.drop value.toList.length) else none
  else none

theorem delimited_line_comment (env : Params)
    (boundLength : Params → Expr → List Char → Except String (Option Nat))
    (value written : String) (input : List Char) (extra : Nat) :
    runSequence (fun sc item rest => recognizeEnv Generated.pegGrammar sc (input.length + 9 + extra) item rest)
      boundLength env (commentItems value written) input = .ok (result value input) := by
  have opening := literal_total Generated.pegGrammar env (input.length + 8 + extra) value written input
  have remaining := repeated_at env value written (input.drop value.toList.length)
    (input.length + 9 + extra) (by simp only [List.length_drop]; omega)
  have closing := literal_total Generated.pegGrammar env (input.length + 8 + extra) value written
    (suffix value (input.drop value.toList.length))
  rw [show input.length + 8 + extra + 1 = input.length + 9 + extra by omega] at opening closing
  cases first : value.toList.isPrefixOf input <;>
    cases last : value.toList.isPrefixOf (suffix value (input.drop value.toList.length)) <;>
    simp [commentItems, result, opening, remaining, closing, first, last, runSequence,
      List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map]

private def exportedCommentItems : Option (List Expr) :=
    (Generated.pegGrammar.rules.find? (fun r => r.name == "ReservedBracketBody")).bind
      (fun r => match r.alts with
        | [alt] => match alt.items with
          | [.star (.choice alts)] => alts[1]?
          | _ => none
        | _ => none)

theorem generated_comment_shape :
    exportedCommentItems = some (commentItems "%%" "'%%'") := by rfl

theorem generated_comment (input : List Char) (extra : Nat) :
    runSequence
      (fun sc item rest => recognizeEnv Generated.pegGrammar sc (input.length + 9 + extra) item rest)
      (fun _ _ _ => .ok none) [] (exportedCommentItems.getD []) input =
      .ok (result "%%" input) := by
  rw [generated_comment_shape]
  exact delimited_line_comment _ _ _ _ _ _

example : result "%%" "%%%%tail".toList = some "tail".toList := by decide
example : result "%%" "%%]text%%tail".toList = some "tail".toList := by decide
example : result "%%" "%%unfinished".toList = none := by decide
example : result "%%" "%%line\nbreak%%".toList = none := by decide

#print axioms delimited_line_comment
#print axioms generated_comment

end ReservedCommentTotal
