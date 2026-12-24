import VarPathTraceModel
import TriviaIdentifierExclusion
variable [PegModel.ParseEnv]
namespace VarPathNameInvariant
open PegModel CstWrapper KeywordTrace VarPathTrace
set_option autoImplicit false

def Good (P : List Char → Prop) (fields : List Element) : Prop :=
  ∀ name ∈ ExprIdentTrace.lower fields, P name
def Excluded (P : List Char → Prop) : Result → Prop
  | .ok (some (_,fields)) => Good P fields
  | _ => True

variable {P : List Char → Prop}

private theorem mem_append {α : Type} {value : α} {front later : List α}
    (member : value ∈ front ++ later) : value ∈ front ∨ value ∈ later := by
  induction front with
  | nil => exact Or.inr member
  | cons head tail ih =>
    simp only [List.cons_append,List.mem_cons] at member
    rcases member with equal | member
    · exact Or.inl (by simp [equal])
    · cases ih member with
      | inl found => exact Or.inl (by simp [found])
      | inr found => exact Or.inr found

private theorem filterMap_append {α β : Type} (f : α → Option β) (front later : List α) :
    (front ++ later).filterMap f = front.filterMap f ++ later.filterMap f := by
  induction front with
  | nil => rfl
  | cons head tail ih =>
    cases found : f head with
    | none => simpa [List.filterMap,found] using ih
    | some value => simpa [List.filterMap,found] using congrArg (List.cons value) ih

private theorem lower_append (front later : List Element) :
    ExprIdentTrace.lower (front ++ later) = ExprIdentTrace.lower front ++ ExprIdentTrace.lower later :=
  filterMap_append _ _ _

private theorem project_good (leaf : ∀ fuel input rest fields, ExprIdentTrace.capture fuel input = .ok (some (rest,fields)) → Good P fields) (name : String) (fuel : Nat) (input : List Char)
    (allowed : name == "Dot" || name == "ExprIdent") :
    Excluded P (project Generated.pegGrammar name fuel input []) := by
  simp at allowed
  rcases allowed with same | same
  · subst name
    unfold project
    split
    · trivial
    · trivial
    · rename_i rest hit
      change Good P (wrap Generated.pegGrammar "Dot" input rest [])
      rw [wrap_token _ _ _ _ [] (by decide) (by decide)]
      intro name member
      cases member
  · subst name
    change Excluded P (ExprIdentTrace.capture fuel input)
    cases hit : ExprIdentTrace.capture fuel input with
    | error reason => trivial
    | ok answer => cases answer with
      | none => trivial
      | some pair =>
        rcases pair with ⟨rest,fields⟩
        exact leaf fuel input rest fields hit

private theorem trivia_good (fuel : Nat) (input : List Char) :
    Excluded P (ExpressionTriviaTrace.capture fuel input) := by
  cases hit : ExpressionTriviaTrace.capture fuel input with
  | error reason => trivial
  | ok answer => cases answer with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      have empty := (TriviaIdentifierExclusion.I1_capture fuel input rest fields hit).2
      intro name member
      rw [empty] at member
      cases member

private theorem append_excluded (input middle : List Char) (front : List Element) (result : Result)
    (first : Good P front) (later : Excluded P result) :
    Excluded P (appendFields front result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change Good P (front ++ fields)
      change Good P fields at later
      intro name member
      rw [lower_append] at member
      have splitMember : name ∈ ExprIdentTrace.lower front ∨ name ∈ ExprIdentTrace.lower fields := by
        exact mem_append member
      cases splitMember with
      | inl member => exact first name member
      | inr member => exact later name member

private theorem sequence_excluded (read : Expr → List Char → Result) (items : List Expr) (input : List Char)
    (contract : ∀ item ∈ items, ∀ input, Excluded P (read item input)) :
    Excluded P (VarPathTrace.sequence read items input) := by
  induction items generalizing input with
  | nil => intro field member; cases member
  | cons item items ih =>
    have first := contract item (by simp) input
    have later : ∀ item ∈ items, ∀ source, Excluded P (read item source) :=
      fun item member => contract item (by simp [member])
    simp only [VarPathTrace.sequence]
    cases hit : read item input with
    | error reason => trivial
    | ok value => cases value with
      | none => trivial
      | some pair =>
        rcases pair with ⟨rest,fields⟩
        rw [hit] at first
        exact append_excluded input rest fields _ first (ih rest later)

private theorem choices_excluded {α : Type} (read : α → Result) (items : List α) (input : List Char)
    (contract : ∀ item ∈ items, Excluded P (read item)) :
    Excluded P (foldChoice read items) := by
  induction items with
  | nil => trivial
  | cons item items ih =>
    have first := contract item (by simp)
    have later : ∀ item ∈ items, Excluded P (read item) := fun item member => contract item (by simp [member])
    simp only [foldChoice,List.foldlM]
    cases hit : read item with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih later
      | some pair =>
        rw [hit] at first
        change Excluded P (items.foldlM _ (some pair))
        clear ih contract later hit
        induction items with
        | nil => exact first
        | cons _ _ ih => exact ih

private theorem actual_supported : Supported (.choice (rule.alts.map Alt.items)) := by
  change Supported (.choice [[.notPred (.ref "Keyword" []), .ref "ExprIdent" [],
    .star (.choice [[.ref "ES" [], .ref "Dot" [], .ref "ES" [], .ref "ExprIdent" []]])]])
  apply Supported.choices
  intro items member item found
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  subst items
  simp only [List.mem_cons,List.not_mem_nil,or_false] at found
  rcases found with h | h | h
  · subst item; exact .negative _
  · subst item; exact .reference _ (by decide)
  · subst item
    apply Supported.repetition
    apply Supported.choices
    intro items member item found
    simp only [List.mem_cons,List.not_mem_nil,or_false] at member
    subst items
    simp only [List.mem_cons,List.not_mem_nil,or_false] at found
    rcases found with h | h | h | h <;> subst item <;> exact .reference _ (by decide)

private theorem readExpr_excluded (leaf : ∀ fuel input rest fields, ExprIdentTrace.capture fuel input = .ok (some (rest,fields)) → Good P fields) (fuel : Nat) (expr : Expr) (input : List Char) (supported : Supported expr) :
    Excluded P (readExpr fuel expr input) := by
  induction fuel generalizing expr input with
  | zero => trivial
  | succ fuel ih =>
    cases supported with
    | reference name allowed =>
      by_cases es : name = "ES"
      · subst name
        change Excluded P (ExpressionTriviaTrace.capture (fuel+1) input)
        exact trivia_good _ _
      · have notEs : (name == "ES") = false := by
          cases h : name == "ES" with
          | false => rfl
          | true => exact False.elim (es (eq_of_beq h))
        have leafAllowed : (name == "Dot" || name == "ExprIdent") = true := by simpa [notEs] using allowed
        simp only [readExpr,notEs,ite_false,leafAllowed,ite_true]
        exact project_good leaf name (fuel+1) input leafAllowed
    | negative child =>
      change Excluded P ((match recognizeEnv Generated.pegGrammar [] fuel child input with
        | .error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
        | .ok none => Except.ok (some input)
        | .ok (some _) => Except.ok none).map (Option.map fun rest => (rest,[])))
      cases recognizeEnv Generated.pegGrammar [] fuel child input with
      | error reason =>
        simp only
        split
        · intro field member; cases member
        · trivial
      | ok value => cases value with
        | none => intro field member; cases member
        | some rest => trivial
    | choices alts children =>
      simp only [readExpr]
      apply choices_excluded (input := input)
      intro items member
      exact sequence_excluded _ items input (fun item found source => ih item source (children items member item found))
    | repetition child supported =>
      simp only [readExpr]
      have childSafe := ih child input supported
      cases hit : readExpr fuel child input with
      | error reason => trivial
      | ok value => cases value with
        | none => intro field member; cases member
        | some pair =>
          rcases pair with ⟨rest,fields⟩
          rw [hit] at childSafe
          simp only
          split
          · exact append_excluded input rest fields _ childSafe (ih (.star child) rest (.repetition child supported))
          · trivial



theorem I1_names_property (leaf : ∀ fuel input rest fields, ExprIdentTrace.capture fuel input = .ok (some (rest,fields)) → Good P fields) (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    ∀ name ∈ VarPathTrace.names fields, P name := by
  cases fuel with
  | zero => simp [capture] at hit
  | succ fuel =>
    have safe := readExpr_excluded leaf fuel _ input actual_supported
    change finish Generated.pegGrammar "VarExpr" input
      (readExpr fuel (.choice (rule.alts.map Alt.items)) input) = _ at hit
    cases raw : readExpr fuel (.choice (rule.alts.map Alt.items)) input with
    | error reason => simp [finish,raw,Except.map] at hit
    | ok answer => cases answer with
      | none => simp [finish,raw,Except.map] at hit
      | some pair =>
        rcases pair with ⟨after,children⟩
        have same : after = rest ∧ wrap Generated.pegGrammar "VarExpr" input after children = fields := by
          simpa [finish,raw,Except.map,Option.map] using hit
        rcases same with ⟨rfl,rfl⟩
        rw [wrap_node _ _ _ _ _ (by decide) (by decide)]
        intro name member
        change name ∈ ExprIdentTrace.lower children ++ [] at member
        rw [List.append_nil] at member
        rw [raw] at safe
        exact safe name member
#print axioms I1_names_property

end VarPathNameInvariant
