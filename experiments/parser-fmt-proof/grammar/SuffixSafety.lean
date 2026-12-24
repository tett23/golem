import PegModel
variable [PegModel.ParseEnv]
namespace SuffixSafety
open PegModel
set_option autoImplicit false

def Suffix (input rest : List Char) : Prop := ∃ front, input = front ++ rest

def Safe (input : List Char) : ParseResult → Prop
  | .error _ => True
  | .ok none => True
  | .ok (some rest) => Suffix input rest

theorem suffix_refl (input : List Char) : Suffix input input := ⟨[],rfl⟩
theorem suffix_trans (input middle rest : List Char)
    (first : Suffix input middle) (second : Suffix middle rest) : Suffix input rest := by
  rcases first with ⟨front,h⟩
  rcases second with ⟨next,k⟩
  exact ⟨front++next,by rw [h,k,List.append_assoc]⟩

theorem safe_trans (input middle : List Char) (result : ParseResult)
    (first : Suffix input middle) (second : Safe middle result) : Safe input result := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some rest => exact suffix_trans _ _ _ first second

def Lift {α : Type} (predicate : α → Prop) : Except String α → Prop
  | .error _ => True
  | .ok value => predicate value

theorem foldlM_safe {α β : Type} (step : α → β → Except String α) (predicate : α → Prop)
    (preserves : ∀ state item, predicate state → Lift predicate (step state item))
    (items : List β) (state : α) (initial : predicate state) :
    Lift predicate (items.foldlM step state) := by
  induction items generalizing state with
  | nil => exact initial
  | cons item items ih =>
    have next := preserves state item initial
    simp only [List.foldlM]
    cases hit : step state item with
    | error reason => trivial
    | ok value =>
      rw [hit] at next
      exact ih value next

def ScopeSafe (input : List Char) : Option (List Char × Params) → Prop
  | none => True
  | some (rest,_) => Suffix input rest

def scopeStep (parse : Params → Expr → List Char → ParseResult)
    (boundLength : Params → Expr → List Char → Except String (Option Nat))
    (state : Option (List Char × Params)) (item : Expr) : Except String (Option (List Char × Params)) :=
  match state with
  | none => pure none
  | some (rest, scope) => do
    match parse scope item rest with
    | .error reason => Except.error reason
    | .ok none => pure none
    | .ok (some next) =>
      match item with
      | .bind (some name) _ =>
        match boundLength scope item rest with
        | .error reason => Except.error reason
        | .ok none => pure (some (next,scope))
        | .ok (some value) => pure (some (next,(name,value)::scope))
      | _ => pure (some (next,scope))

theorem sequence_safe (parse : Params → Expr → List Char → ParseResult)
    (boundLength : Params → Expr → List Char → Except String (Option Nat))
    (contract : ∀ env expr input, Safe input (parse env expr input))
    (env : Params) (items : List Expr) (input : List Char) :
    Safe input (runSequence parse boundLength env items input) := by
  have step : ∀ state item, ScopeSafe input state →
      Lift (ScopeSafe input) (scopeStep parse boundLength state item) := by
    intro state item safe
    cases state with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,scope⟩
      have localSafe := contract scope item rest
      simp only [scopeStep]
      cases hit : parse scope item rest with
      | error reason => trivial
      | ok value => cases value with
        | none => trivial
        | some next =>
          rw [hit] at localSafe
          have nextSafe := suffix_trans input rest next safe localSafe
          simp only
          split
          · split
            · trivial
            · exact nextSafe
            · exact nextSafe
          · exact nextSafe
  have result := foldlM_safe (scopeStep parse boundLength) (ScopeSafe input) step items
    (some (input,env)) (suffix_refl input)
  change Safe input ((items.foldlM (scopeStep parse boundLength) (some (input,env))).map (Option.map Prod.fst))
  cases hit : items.foldlM (scopeStep parse boundLength) (some (input,env)) with
  | error reason => trivial
  | ok value =>
    rw [hit] at result
    cases value with
    | none => trivial
    | some pair => exact result

theorem safe_lift (input : List Char) (result : ParseResult) :
    Safe input result ↔ Lift (fun state => match state with | none => True | some rest => Suffix input rest) result := by
  cases result with
  | error reason => rfl
  | ok value => cases value <;> rfl

theorem choices_safe {α : Type} (parse : α → ParseResult) (items : List α) (input : List Char)
    (contract : ∀ item, Safe input (parse item)) : Safe input (foldChoice parse items) := by
  apply (safe_lift input _).mpr
  unfold foldChoice
  apply foldlM_safe
  · intro state item safe
    cases state with
    | none => exact (safe_lift input (parse item)).mp (contract item)
    | some rest => exact safe
  · trivial

theorem grow_step_safe (parse : List Char → ParseResult) (input : List Char)
    (contract : ∀ rest, Safe rest (parse rest)) (state : ParseResult × Bool) (index : Nat)
    (safe : Safe input state.1) : Safe input (growLeftStep parse state index).1 := by
  rcases state with ⟨result,done⟩
  cases done with
  | true => simpa only [growLeftStep] using safe
  | false => cases result with
    | error reason => trivial
    | ok value => cases value with
      | none => trivial
      | some rest =>
        have next := safe_trans input rest (parse rest) safe (contract rest)
        simp only [growLeftStep]
        cases hit : parse rest with
        | error reason => trivial
        | ok value => cases value with
          | none => exact safe
          | some rest =>
            rw [hit] at next
            simp only
            split
            · exact next
            · trivial

theorem grow_safe (parse : List Char → ParseResult) (input : List Char) (fuel : Nat) (seed : ParseResult)
    (contract : ∀ rest, Safe rest (parse rest)) (safe : Safe input seed) :
    Safe input (growLeft parse fuel seed) := by
  have folded (items : List Nat) (state : ParseResult × Bool) (safe : Safe input state.1) :
      Safe input (items.foldl (growLeftStep parse) state).1 := by
    induction items generalizing state with
    | nil => exact safe
    | cons item _ ih => exact ih _ (grow_step_safe parse input contract state item safe)
  have result := folded (List.range fuel) (seed,false) safe
  simp only [growLeft]
  split
  · exact result
  · trivial

theorem recognize_safe (grammar : Grammar) (env : Params) (fuel : Nat) (expr : Expr) (input : List Char) :
    Safe input (recognizeEnv grammar env fuel expr input) := by
  induction fuel generalizing env expr input with
  | zero => trivial
  | succ fuel ih =>
    cases expr with
    | lit value written =>
      change Safe input (.ok (if value.toList.isPrefixOf input then some (input.drop value.toList.length) else none))
      split
      · exact ⟨input.take value.toList.length,(List.take_append_drop _ _).symm⟩
      · trivial
    | charClass ranges written =>
      cases input with
      | nil => trivial
      | cons c rest =>
        change Safe (c::rest) (.ok (if ranges.any (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi) then some rest else none))
        split
        · exact ⟨[c],rfl⟩
        · trivial
    | any =>
      cases input with
      | nil => trivial
      | cons c rest => exact ⟨[c],rfl⟩
    | ref name args =>
      change Safe input (match grammar.rules.find? (fun rule => rule.name == name) with
        | none => .error s!"unknown rule {name}"
        | some rule =>
          if !rule.templateParams.isEmpty then .error s!"template rule {name}"
          else if args.length != rule.params.length then .error s!"argument count for {name}"
          else match args.mapM (integer env) with
          | none => .error s!"opaque argument for {name}"
          | some values =>
            let bindings := List.zip rule.params values
            let recursive := rule.alts.filterMap (directSuffix name)
            if recursive.isEmpty then
              recognizeEnv grammar bindings fuel (.choice (rule.alts.map Alt.items)) input
            else
              let bases := rule.alts.filter (fun alt => (directSuffix name alt).isNone)
              let seed := recognizeEnv grammar bindings fuel (.choice (bases.map Alt.items)) input
              growLeft (fun rest => recognizeEnv grammar bindings fuel (.choice recursive) rest) fuel seed)
      split
      · trivial
      · split
        · trivial
        · split
          · trivial
          · split
            · trivial
            · dsimp only
              split
              · exact ih _ _ input
              · apply grow_safe
                · intro rest; exact ih _ _ rest
                · exact ih _ _ input
    | choice alts =>
      change Safe input (runChoices (fun items => runSequence _ _ env items input) alts)
      apply choices_safe
      intro items
      exact sequence_safe _ _ (fun env expr input => ih env expr input) env items input
    | star child =>
      change Safe input (match recognizeEnv grammar env fuel child input with
        | .error reason => .error reason
        | .ok none => .ok (some input)
        | .ok (some rest) => if rest.length < input.length then
            recognizeEnv grammar env fuel (.star child) rest
          else .error "zero-width repetition")
      have first := ih env child input
      cases hit : recognizeEnv grammar env fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => exact suffix_refl input
        | some rest =>
          rw [hit] at first
          simp only
          split
          · exact safe_trans input rest _ first (ih env (.star child) rest)
          · trivial
    | plus child =>
      change Safe input (match recognizeEnv grammar env fuel child input with
        | .error reason => .error reason
        | .ok none => .ok none
        | .ok (some rest) => if rest.length < input.length then
            recognizeEnv grammar env fuel (.star child) rest
          else .error "zero-width repetition")
      have first := ih env child input
      cases hit : recognizeEnv grammar env fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => trivial
        | some rest =>
          rw [hit] at first
          simp only
          split
          · exact safe_trans input rest _ first (ih env (.star child) rest)
          · trivial
    | opt child =>
      change Safe input (match recognizeEnv grammar env fuel child input with
        | .error reason => .error reason
        | .ok none => .ok (some input)
        | .ok hit => .ok hit)
      have childSafe := ih env child input
      cases hit : recognizeEnv grammar env fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => exact suffix_refl input
        | some rest => rw [hit] at childSafe; exact childSafe
    | andPred child =>
      change Safe input (match recognizeEnv grammar env fuel child input with
        | .error reason => if isLabelFailure reason then .ok none else .error reason
        | .ok none => .ok none
        | .ok (some _) => .ok (some input))
      cases recognizeEnv grammar env fuel child input with
      | error reason => simp only; split <;> trivial
      | ok value => cases value with
        | none => trivial
        | some rest => exact suffix_refl input
    | notPred child =>
      change Safe input (match recognizeEnv grammar env fuel child input with
        | .error reason => if isLabelFailure reason then .ok (some input) else .error reason
        | .ok none => .ok (some input)
        | .ok (some _) => .ok none)
      cases recognizeEnv grammar env fuel child input with
      | error reason =>
        simp only
        split
        · exact suffix_refl input
        · trivial
      | ok value => cases value with
        | none => exact suffix_refl input
        | some rest => trivial
    | capture child => exact ih env child input
    | discard child => exact ih env child input
    | bind name child => exact ih env child input
    | label child name =>
      change Safe input (match recognizeEnv grammar env fuel child input with
        | .ok none => .error ("label: " ++ name)
        | result => result)
      have childSafe := ih env child input
      cases hit : recognizeEnv grammar env fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => trivial
        | some rest => rw [hit] at childSafe; exact childSafe
    | semanticPred positive source =>
      change Safe input (match predicate env source with
        | none => .error "opaque semantic predicate"
        | some hit => .ok (if hit == positive then some input else none))
      split
      · trivial
      · split
        · exact suffix_refl input
        · trivial
    | template name children args => trivial

theorem I1_recognize_suffix (grammar : Grammar) (env : Params) (fuel : Nat)
    (expr : Expr) (input rest : List Char)
    (hit : recognizeEnv grammar env fuel expr input = .ok (some rest)) :
    ∃ front, input = front ++ rest := by
  have safe := recognize_safe grammar env fuel expr input
  rw [hit] at safe
  exact safe

#print axioms I1_recognize_suffix
end SuffixSafety
