import ArgumentTrace
variable [PegModel.ParseEnv]
namespace CaptureSoundness
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

def Compatible : Result → ParseResult → Prop
  | .error _,_ => True
  | .ok value,raw => raw = .ok (value.map Prod.fst)

theorem leaf_compatible (grammar : Grammar) (env : Params) (fuel : Nat) (name : String)
    (args : List String) (input : List Char) :
    Compatible (leaf grammar env fuel name args input) (recognizeEnv grammar env fuel (.ref name args) input) := by
  unfold leaf
  cases recognizeEnv grammar env fuel (.ref name args) input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rfl
    | some rest =>
      simp only
      split <;> first | rfl | trivial

private theorem finish_compatible (grammar : Grammar) (name : String) (input : List Char)
    (result : Result) (raw : ParseResult) (good : Compatible result raw) :
    Compatible (finish grammar name input result) raw := by
  cases result with
  | error _ => trivial
  | ok answer => cases answer <;> exact good

private theorem keep (step : Option (List Char) → List Expr → ParseResult)
    (alts : List (List Expr)) (rest : List Char)
    (fixed : ∀ item, step (some rest) item = .ok (some rest)) :
    alts.foldlM step (some rest) = .ok (some rest) := by
  induction alts with
  | nil => rfl
  | cons item alts ih => simpa [List.foldlM,fixed,bind,Except.bind] using ih

private theorem choice_cons (raw : List Expr → ParseResult) (items : List Expr) (alts : List (List Expr)) :
    runChoices raw (items::alts) = match raw items with
      | .ok none => runChoices raw alts
      | result => result := by
  unfold runChoices foldChoice
  simp only [List.foldlM]
  cases hit : raw items with
  | error reason => rfl
  | ok answer => cases answer with
    | none => rfl
    | some rest =>
      simp only [bind,Except.bind]
      apply keep
      intro item
      rfl

private theorem singleEnv_compatible (env : Params) (read : ReaderEnv) (name : String) (args : List String)
    (input : List Char) (raw : ParseResult) (good : Compatible (read env name args input) raw) :
    Compatible (KeywordTrace.sequenceEnv env read [.ref name args] input) raw := by
  simp only [KeywordTrace.sequenceEnv]
  cases hit : read env name args input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rw [hit] at good; exact good
    | some pair => rw [hit] at good; exact good

private theorem choicesEnv_compatible (env : Params) (read : ReaderEnv) (raw : List Expr → ParseResult)
    (alts : List (List Expr)) (input : List Char)
    (good : ∀ items ∈ alts, Compatible (KeywordTrace.sequenceEnv env read items input) (raw items)) :
    Compatible (choicesEnv env read alts input) (runChoices raw alts) := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    have first := good items (by simp)
    simp only [choicesEnv,choice_cons]
    cases hit : KeywordTrace.sequenceEnv env read items input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change raw items = .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => exact ih (fun items member => good items (by simp [member]))
      | some pair => rfl

private theorem raw_single (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (name : String) (args : List String) (input : List Char) :
    runSequence parse bound env [.ref name args] input = parse env (.ref name args) input := by
  unfold runSequence
  simp only [List.foldlM]
  cases parse env (.ref name args) input with
  | error _ => rfl
  | ok answer => cases answer <;> rfl

private theorem bound_length (env : Params) : ∀ (args : List String) (front values : List Nat),
    List.mapM.loop (integer env) args front = some values → values.length = front.length + args.length
  | [],front,values,hit => by
    simp only [List.mapM.loop,pure,Option.some.injEq] at hit
    subst values
    simp
  | arg::args,front,values,hit => by
    simp only [List.mapM.loop] at hit
    cases bound : integer env arg with
    | none => simp [bound,bind,Option.bind] at hit
    | some value =>
      simp only [bound,bind,Option.bind] at hit
      have later := bound_length env args (value::front) values hit
      simp only [List.length_cons] at later ⊢
      omega

/-- A reference reads the values of its arguments, whatever the scope spells. -/
theorem ref_values (grammar : Grammar) (env other : Params) (args others : List String)
    (values : List Nat) (bound : args.mapM (integer env) = some values)
    (otherBound : others.mapM (integer other) = some values)
    (fuel : Nat) (name : String) (input : List Char) :
    recognizeEnv grammar env fuel (.ref name args) input =
      recognizeEnv grammar other fuel (.ref name others) input := by
  have count := bound_length env args [] values bound
  have otherCount := bound_length other others [] values otherBound
  have same : args.length = others.length := by simp only [List.length_nil] at count otherCount; omega
  cases fuel with
  | zero => rfl
  | succ fuel =>
    conv => lhs; unfold recognizeEnv
    conv => rhs; unfold recognizeEnv
    simp only [bound,otherBound,same]

private theorem value_choices_compatible (allow ind fuel : Nat) (input : List Char) :
    Compatible (choicesEnv [("allowSymbol", allow),("ind", ind)]
        (fun scope => leaf Generated.pegGrammar scope fuel) QuotedArgumentRules.valueItems input)
      (recognizeEnv Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] (fuel+1)
        (.choice QuotedArgumentRules.valueItems) input) := by
  cases fuel with
  | zero =>
    simp only [QuotedArgumentRules.valueItems, KeywordTrace.choicesEnv, KeywordTrace.sequenceEnv,
      leaf, recognizeEnv]
    cases hp : predicate [("allowSymbol", allow),("ind", ind)] " allowSymbol " with
    | none => trivial
    | some actual => cases actual <;> trivial
  | succ fuel =>
    unfold recognizeEnv
    change Compatible _
      (runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope (fuel+1) item source)
        _ [("allowSymbol", allow),("ind", ind)] items input) QuotedArgumentRules.valueItems)
    apply choicesEnv_compatible
    intro items member
    simp only [QuotedArgumentRules.valueItems,List.mem_cons,List.not_mem_nil,or_false] at member
    rcases member with rfl | rfl | rfl | rfl | rfl | rfl
    · simp only [KeywordTrace.sequenceEnv, runSequence, List.foldlM]
      cases hp : predicate [("allowSymbol", allow),("ind", ind)] " allowSymbol " with
      | none => trivial
      | some actual =>
        have hsem : recognizeEnv Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] (fuel+1)
            (.semanticPred true " allowSymbol ") input =
            if actual == true then .ok (some input) else .ok none := by
          unfold recognizeEnv
          dsimp only
          rw [hp]
          cases actual <;> rfl
        have symbol := leaf_compatible Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] (fuel+1)
          "SymbolLit" [] input
        cases actual with
        | false => simp only [hsem]; rfl
        | true =>
          simp only [hsem]
          cases traced : leaf Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] (fuel+1)
              "SymbolLit" [] input with
          | error _ => trivial
          | ok answer =>
            rw [traced] at symbol
            change recognizeEnv Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] (fuel+1)
              (.ref "SymbolLit" []) input = .ok (answer.map Prod.fst) at symbol
            cases answer with
            | none =>
              simp only [Option.map] at symbol
              simp [symbol,bind,Except.bind,pure,Except.pure,Except.map,Compatible]
            | some pair =>
              simp only [Option.map] at symbol
              simp [symbol,bind,Except.bind,pure,Except.pure,Except.map,Compatible]
    all_goals
      rw [raw_single]
      exact singleEnv_compatible _ (fun scope => leaf Generated.pegGrammar scope (fuel+1)) _ _ _ _
        (leaf_compatible _ _ _ _ _ _)

theorem valueEnv_compatible (env : Params) (fuel : Nat) (args : List String) (input : List Char) :
    Compatible (valueEnv Generated.pegGrammar env fuel args input)
      (recognizeEnv Generated.pegGrammar env fuel (.ref "ArgValue" args) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold valueEnv
      rw [if_neg (by omega)]
      unfold bodyEnv
      rw [QuotedArgumentRules.value_found]
      cases hmap : List.mapM (integer env) args with
      | none => simp only [hmap]; trivial
      | some values =>
        match values, hmap with
        | [],_ => trivial
        | [_],_ => trivial
        | _::_::_::_,_ => trivial
        | [allow,ind],hmap =>
          rw [ref_values _ env [("allowSymbol", allow),("ind", ind)] args ["allowSymbol","ind"]
            [allow,ind] hmap (by rfl)]
          rw [QuotedArgumentRules.value_ref _ [("allowSymbol", allow),("ind", ind)] "allowSymbol" "ind"
            allow ind (by rfl) (by rfl) (fuel+1) _
            (QuotedArgumentRules.sourceRule "ArgValue") QuotedArgumentRules.value_found]
          change Compatible (finish Generated.pegGrammar "ArgValue" input
            (choicesEnv [("allowSymbol", allow),("ind", ind)]
              (fun scope => leaf Generated.pegGrammar scope fuel) QuotedArgumentRules.valueItems input)) _
          exact finish_compatible _ _ _ _ _ (value_choices_compatible allow ind fuel input)

theorem value_compatible (ind fuel : Nat) (input : List Char) :
    Compatible (value Generated.pegGrammar ind fuel input)
      (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "ArgValue" ["True","ind"]) input) :=
  valueEnv_compatible _ fuel _ input

private theorem argument_ref (allow ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] (fuel+1)
        (.ref "Argument" ["allowSymbol","ind"]) input =
      recognizeEnv Generated.pegGrammar [("allowSymbol", allow),("ind", ind)] fuel
        (.choice [[.ref "ArgValue" ["allowSymbol","ind"]]]) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [ArgumentTrace.argument_found]

theorem argumentEnv_compatible (env : Params) (fuel : Nat) (args : List String) (input : List Char) :
    Compatible (ArgumentTrace.readEnv Generated.pegGrammar env fuel args input)
      (recognizeEnv Generated.pegGrammar env fuel (.ref "Argument" args) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold ArgumentTrace.readEnv
      rw [if_neg (by omega)]
      unfold bodyEnv
      rw [ArgumentTrace.argument_found]
      cases hmap : List.mapM (integer env) args with
      | none => simp only [hmap]; trivial
      | some values =>
        match values, hmap with
        | [],_ => trivial
        | [_],_ => trivial
        | _::_::_::_,_ => trivial
        | [allow,ind],hmap =>
          rw [ref_values _ env [("allowSymbol", allow),("ind", ind)] args ["allowSymbol","ind"]
            [allow,ind] hmap (by rfl)]
          rw [argument_ref allow ind (fuel+1) input]
          change Compatible (finish Generated.pegGrammar "Argument" input
            (choicesEnv [("allowSymbol", allow),("ind", ind)]
              (fun scope name childArgs source =>
                if name == "ArgValue" then valueEnv Generated.pegGrammar scope fuel childArgs source
                else leaf Generated.pegGrammar scope fuel name childArgs source)
              [[.ref "ArgValue" ["allowSymbol","ind"]]] input)) _
          apply finish_compatible
          unfold recognizeEnv
          change Compatible _
            (runChoices (fun items => runSequence
              (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
              _ [("allowSymbol", allow),("ind", ind)] items input) [[.ref "ArgValue" ["allowSymbol","ind"]]])
          apply choicesEnv_compatible
          intro items member
          have eq : items = [.ref "ArgValue" ["allowSymbol","ind"]] := by simpa using member
          rw [eq, raw_single]
          apply singleEnv_compatible
          exact valueEnv_compatible _ fuel _ input

theorem argument_compatible (ind fuel : Nat) (input : List Char) :
    Compatible (ArgumentTrace.read Generated.pegGrammar ind fuel input)
      (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "Argument" ["False","ind"]) input) :=
  argumentEnv_compatible _ fuel _ input

theorem I1_argument (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "Argument" ["False","ind"]) input =
      .ok (some rest) := by
  have all := argument_compatible ind fuel input
  rw [hit] at all
  exact all
#print axioms I1_argument
end CaptureSoundness
