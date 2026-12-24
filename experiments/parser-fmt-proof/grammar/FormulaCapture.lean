import FormulaComposition
variable [PegModel.ParseEnv]
namespace FormulaCapture
open PegModel FormulaComposition

private theorem one_choice (sequence : List Expr → ParseResult) (items : List Expr) :
    runChoices sequence [items] = sequence items := by
  cases result : sequence items with
  | error reason => simp [runChoices, foldChoice, List.foldlM, result]
  | ok value => simp [runChoices, foldChoice, List.foldlM, result]

private theorem missed (step : Option (List Char × Params) → Expr → Except String (Option (List Char × Params)))
    (stays : ∀ item, step none item = .ok none) (items : List Expr) :
    items.foldlM step none = .ok none := by
  induction items with
  | nil => rfl
  | cons item items ih => rw [List.foldlM, stays]; exact ih

/-- One item without a named binding, then the rest of the sequence. -/
theorem sequence_plain (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (item : Expr) (items : List Expr) (input : List Char) (plain : free item = true) :
    runSequence parse bound env (item :: items) input =
      match parse env item input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some rest) => runSequence parse bound env items rest := by
  unfold runSequence
  rw [List.foldlM]
  dsimp only
  cases parse env item input with
  | error reason => rfl
  | ok value => cases value with
    | none =>
        show Except.map _ (List.foldlM _ none items) = _
        rw [missed _ (fun _ => rfl)]; rfl
    | some rest =>
        cases item with
        | bind name child => cases name with
          | none => rfl
          | some name => simp [free] at plain
        | _ => rfl

def extend (env : Params) (name : String) : Option Nat → Params
  | none => env
  | some value => (name, value) :: env

/-- One item with a named binding, whose value the rest of the sequence sees. -/
theorem sequence_bound (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (name : String) (child : Expr) (items : List Expr) (input : List Char)
    (value : Option Nat) (known : bound env (.bind (some name) child) input = .ok value) :
    runSequence parse bound env (.bind (some name) child :: items) input =
      match parse env (.bind (some name) child) input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some rest) => runSequence parse bound (extend env name value) items rest := by
  unfold runSequence
  rw [List.foldlM]
  dsimp only
  cases parse env (.bind (some name) child) input with
  | error reason => rfl
  | ok hit => cases hit with
    | none =>
        show Except.map _ (List.foldlM _ none items) = _
        rw [missed _ (fun _ => rfl)]; rfl
    | some rest => dsimp only; rw [known]; cases value <;> rfl

private theorem space_hit (env : Params) (fuel : Nat) (cs : List Char) :
    recognizeEnv Generated.pegGrammar env (fuel + 1) (.lit " " "' '") (' ' :: cs) = .ok (some cs) := by
  cases cs <;> rfl

private theorem space_miss (env : Params) (fuel : Nat) (c : Char) (cs : List Char) (h : c ≠ ' ') :
    recognizeEnv Generated.pegGrammar env (fuel + 1) (.lit " " "' '") (c :: cs) = .ok none := by
  have miss : (' ' == c) = false := by
    cases same : (' ' == c) with
    | false => rfl
    | true => exact absurd (eq_of_beq same).symm h
  have chars : " ".toList = [' '] := rfl
  unfold recognizeEnv
  simp [Id.run, chars, List.isPrefixOf, miss, pure, Except.pure]

/-- Spaces reads every space and always succeeds, for every input. -/
theorem spaces (env : Params) (input : List Char) (extra : Nat) :
    recognizeEnv Generated.pegGrammar env (3 * input.length + 4 + extra) (.ref "Spaces" []) input =
      .ok (some (input.dropWhile (· == ' '))) := by
  induction input generalizing env with
  | nil =>
      rw [show 3 * ([] : List Char).length + 4 + extra = extra + 4 by simp; omega]
      rfl
  | cons c cs ih =>
      rw [show 3 * (c :: cs).length + 4 + extra = (3 * cs.length + 3 + extra + 1) + 3 by simp; omega]
      have next := ih []
      rw [show 3 * cs.length + 4 + extra = 3 * cs.length + 3 + extra + 1 by omega] at next
      generalize 3 * cs.length + 3 + extra = inner at next ⊢
      change runChoices (fun xs => runSequence (fun sc item rest =>
        recognizeEnv Generated.pegGrammar sc (inner + 1 + 1) item rest) _ [] xs (c :: cs))
        [[.lit " " "' '", .bind (some "n") (.ref "Spaces" [])], [.notPred (.lit " " "' '")]] = _
      by_cases h : c = ' '
      · subst h
        have bound : recognizeEnv Generated.pegGrammar [] (inner + 1 + 1) (.bind (some "n") (.ref "Spaces" [])) cs =
            .ok (some (cs.dropWhile (· == ' '))) := next
        simp only [runChoices, foldChoice, runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure,
          space_hit, bound]
        rfl
      · have miss := space_miss [] inner c cs h
        have first := space_miss [] (inner + 1) c cs h
        have stop : recognizeEnv Generated.pegGrammar [] (inner + 1 + 1) (.notPred (.lit " " "' '")) (c :: cs) =
            .ok (some (c :: cs)) := by
          change (match recognizeEnv Generated.pegGrammar [] (inner + 1) (.lit " " "' '") (c :: cs) with
            | .error reason => if isLabelFailure reason then Except.ok (some (c :: cs)) else Except.error reason
            | .ok none => Except.ok (some (c :: cs))
            | .ok (some _) => Except.ok none) = _
          rw [miss]
        have other : (c == ' ') = false := by
          cases same : (c == ' ') with
          | false => rfl
          | true => exact absurd (eq_of_beq same) h
        have keep : (c :: cs).dropWhile (· == ' ') = c :: cs := by simp [List.dropWhile, other]
        rw [keep]
        simp only [runChoices, foldChoice, runSequence, List.foldlM, Bind.bind, Except.bind, pure, Except.pure,
          first, stop]
        rfl

/-- The number bound by extra:Spaces is the number of the characters read. -/
theorem spaces_count (input : List Char) :
    leadingSpaces input + (input.dropWhile (· == ' ')).length = input.length := by
  unfold leadingSpaces
  induction input with
  | nil => rfl
  | cons c cs ih =>
      cases h : (c == ' ') <;> simp [List.takeWhile, List.dropWhile, h] <;> omega

theorem spaces_counted :
    (Generated.pegGrammar.rules.find? (fun rule => rule.name == "Spaces")).map countsSpaces = some true := by rfl

/-- DisplayMath reads its body at the indentation plus the counted spaces.
    A miss or an error of a child is kept. -/
def displayMathResult (ind fuel : Nat) (input : List Char) : ParseResult :=
  if displayBit ≤ ind then
    match recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "Ind" ["ind"]) input with
    | .error reason => .error reason
    | .ok none => .ok none
    | .ok (some line) =>
        match recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.bind (some "extra") (.ref "Spaces" [])) line with
        | .error reason => .error reason
        | .ok none => .ok none
        | .ok (some body) =>
            recognizeEnv Generated.pegGrammar [("extra", leadingSpaces line), ("ind", ind)] fuel
              (.ref "DisplayBody" ["ind + extra"]) body
  else .ok none

theorem displayMath (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 3) (.ref "DisplayMath" ["ind"]) input =
      displayMathResult ind (fuel + 1) input := by
  change runChoices (fun xs => runSequence (fun sc item rest =>
    recognizeEnv Generated.pegGrammar sc (fuel + 1) item rest) _ [("ind", ind)] xs input)
    [[.semanticPred true " displays ind ", .ref "Ind" ["ind"], .bind (some "extra") (.ref "Spaces" []),
      .ref "DisplayBody" ["ind + extra"]]] = _
  rw [one_choice]
  have gate : recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 1) (.semanticPred true " displays ind ") input =
      .ok (if displayBit ≤ ind then some input else none) := by
    change Except.ok (if decide (displayBit ≤ ind) == true then some input else none) = _
    by_cases h : displayBit ≤ ind <;> simp [h]
  unfold displayMathResult
  by_cases h : displayBit ≤ ind
  · simp only [h, ite_true] at gate ⊢
    rw [sequence_plain _ _ _ _ _ _ (by rfl), gate]
    dsimp only
    rw [sequence_plain _ _ _ _ _ _ (by rfl)]
    cases recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 1) (.ref "Ind" ["ind"]) input with
    | error reason => rfl
    | ok value => cases value with
      | none => rfl
      | some line =>
        dsimp only
        rw [sequence_bound _ _ _ _ _ _ _ (some (leadingSpaces line)) (by rfl)]
        cases recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 1) (.bind (some "extra") (.ref "Spaces" [])) line with
        | error reason => rfl
        | ok value => cases value with
          | none => rfl
          | some body =>
            dsimp only [extend]
            rw [sequence_plain _ _ _ _ _ _ (by rfl)]
            cases recognizeEnv Generated.pegGrammar [("extra", leadingSpaces line), ("ind", ind)] (fuel + 1)
              (.ref "DisplayBody" ["ind + extra"]) body with
            | error reason => rfl
            | ok value => cases value <;> rfl
  · simp only [h, ite_false] at gate ⊢
    rw [sequence_plain _ _ _ _ _ _ (by rfl), gate]

theorem display_argument (ind extra : Nat) :
    ["ind + extra"].mapM (integer [("extra", extra), ("ind", ind)]) = some [ind + extra] := by rfl

/-- In [code: ...] the slots are read without the delimiters. -/
theorem slot_argument (code symbols ind : Nat) :
    ["if code then undelimited ind else ind"].mapM
        (integer [("code", code), ("symbols", symbols), ("ind", ind)]) =
      some [if code ≠ 0 then ind % dollarBit else ind] := by rfl

def symbolBranch : List Expr :=
  [.andPred (.choice [[.lit "style" "'style'"], [.lit "color" "'color'"]]),
   .notPred (.choice [[.choice [[.lit "style" "'style'"], [.lit "color" "'color'"]],
     .charClass [(97, 122), (48, 57), (46, 46), (45, 45)] "[a-z0-9.\\-]"]])]
def codeBranch : List Expr :=
  [.andPred (.choice [[.lit "code" "'code'",
    .notPred (.charClass [(97, 122), (48, 57), (46, 46), (45, 45)] "[a-z0-9.\\-]")]])]

def flag (result : ParseResult) : Except String (Option Nat) :=
  match result with
  | .error reason => .error reason
  | .ok none => .ok (some 0)
  | .ok (some _) => .ok (some 1)

/-- The values of symbols: and code: at the place where they are bound. -/
def commandFlags (fuel : Nat) : Params → Expr → List Char → Except String (Option Nat)
  | _, .bind (some _) (.ref "SymbolCommand" []), before =>
      flag (recognizeEnv Generated.pegGrammar [] fuel (.choice [symbolBranch]) before)
  | _, .bind (some _) (.ref "CodeCommand" []), before =>
      flag (recognizeEnv Generated.pegGrammar [] fuel (.choice [codeBranch]) before)
  | _, _, _ => .ok none

def namedItems : List Expr :=
  [.ref "LBr" [], .notPred (.ref "MathHead" []), .bind (some "symbols") (.ref "SymbolCommand" []),
   .bind (some "code") (.ref "CodeCommand" []), .ref "Ident" [],
   .ref "Arguments" ["symbols", "delimiters ind"],
   .opt (.ref "ProseSlots" ["if code then undelimited ind else ind"]),
   .label (.choice [[.ref "Sp" [], .ref "RBr" []]]) "close"]

theorem named_shape :
    (Generated.pegGrammar.rules.find? (fun rule => rule.name == "NamedCommand")).map
      (fun rule => (rule.params, rule.alts.map Alt.items)) = some (["ind"], [namedItems]) := by rfl

/-- NamedCommand for every indentation, input and fuel: the formula guard, then
    the command with the values of symbols: and code: in scope. -/
theorem namedCommand (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "NamedCommand" ["ind"]) input =
      runSequence (fun sc item rest => recognizeEnv Generated.pegGrammar sc fuel item rest)
        (commandFlags fuel) [("ind", ind)] namedItems input := by
  change runChoices (fun xs => runSequence (fun sc item rest =>
    recognizeEnv Generated.pegGrammar sc fuel item rest) _ [("ind", ind)] xs input) [namedItems] = _
  rw [one_choice]
  rfl

#print axioms spaces
#print axioms displayMath
#print axioms namedCommand
end FormulaCapture
