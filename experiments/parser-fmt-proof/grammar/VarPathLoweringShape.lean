import TriviaIdentifierExclusion
import VarPathTraceModel
variable [PegModel.ParseEnv]
namespace VarPathLoweringShape
open PegModel CstWrapper KeywordTrace VarPathTrace
set_option autoImplicit false

def Fields (fields : List Element) : Prop :=
  ∀ field ∈ fields, ∃ name chars, field = .token name chars ∧
    (name == "ExprIdent" || name == "Dot" || name == "Ws" || name == "Comment" || name == "ProofComment") = true
def Excluded : Result → Prop
  | .ok (some (_,fields)) => Fields fields
  | _ => True

private theorem project_excluded (name : String) (fuel : Nat) (input : List Char)
    (allowed : name == "Dot" || name == "ExprIdent") :
    Excluded (project Generated.pegGrammar name fuel input []) := by
  simp at allowed
  rcases allowed with h | h <;> subst name
  all_goals
    unfold project
    split
    · trivial
    · trivial
    · rename_i rest hit
      change Fields (wrap Generated.pegGrammar _ input rest [])
      rw [wrap_token _ _ _ _ [] (by decide) (by decide)]
      intro field member
      simp only [List.mem_cons,List.not_mem_nil,or_false] at member
      subst field
      exact ⟨_,_,rfl,by decide⟩

private theorem trivia_excluded (fuel : Nat) (input : List Char) :
    Excluded (ExpressionTriviaTrace.capture fuel input) := by
  cases hit : ExpressionTriviaTrace.capture fuel input with
  | error reason => trivial
  | ok answer => cases answer with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      have safe := TriviaIdentifierExclusion.I1_token_tags fuel input rest fields hit
      intro field member
      rcases safe field member with ⟨name,chars,equal,allowed⟩
      refine ⟨name,chars,equal,?_⟩
      simp at allowed
      rcases allowed with (h | h) | h <;> subst name <;> decide

private theorem append_excluded (input middle : List Char) (front : List Element) (result : Result)
    (first : Fields front) (later : Excluded result) :
    Excluded (appendFields front result) := by
  cases result with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      change Fields (front ++ fields)
      change Fields fields at later
      induction front with
      | nil => exact later
      | cons head tail ih =>
        intro field member
        simp only [List.cons_append,List.mem_cons] at member
        rcases member with equal | member
        · subst field; exact first head (by simp)
        · exact ih (fun child member => first child (by simp [member])) field member

private theorem sequence_excluded (read : Expr → List Char → Result) (items : List Expr) (input : List Char)
    (contract : ∀ item ∈ items, ∀ input, Excluded (read item input)) :
    Excluded (VarPathTrace.sequence read items input) := by
  induction items generalizing input with
  | nil => intro field member; cases member
  | cons item items ih =>
    have first := contract item (by simp) input
    have later : ∀ item ∈ items, ∀ source, Excluded (read item source) :=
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
    (contract : ∀ item ∈ items, Excluded (read item)) :
    Excluded (foldChoice read items) := by
  induction items with
  | nil => trivial
  | cons item items ih =>
    have first := contract item (by simp)
    have later : ∀ item ∈ items, Excluded (read item) := fun item member => contract item (by simp [member])
    simp only [foldChoice,List.foldlM]
    cases hit : read item with
    | error reason => trivial
    | ok value => cases value with
      | none => exact ih later
      | some pair =>
        rw [hit] at first
        change Excluded (items.foldlM _ (some pair))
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

theorem readExpr_excluded (fuel : Nat) (expr : Expr) (input : List Char) (supported : Supported expr) :
    Excluded (readExpr fuel expr input) := by
  induction fuel generalizing expr input with
  | zero => trivial
  | succ fuel ih =>
    cases supported with
    | reference name allowed =>
      by_cases es : name = "ES"
      · subst name
        change Excluded (ExpressionTriviaTrace.capture (fuel+1) input)
        exact trivia_excluded _ _
      · have notEs : (name == "ES") = false := by
          cases h : name == "ES" with
          | false => rfl
          | true => exact False.elim (es (eq_of_beq h))
        have leaf : (name == "Dot" || name == "ExprIdent") = true := by simpa [notEs] using allowed
        simp only [readExpr,notEs,ite_false,leaf,ite_true]
        exact project_excluded name (fuel+1) input leaf
    | negative child =>
      change Excluded ((match recognizeEnv Generated.pegGrammar [] fuel child input with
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


theorem I1_capture_shape (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    ∃ children, fields = [.node "VarExpr" children] ∧ Fields children := by
  cases fuel with
  | zero => simp [capture] at hit
  | succ fuel =>
    have safe := readExpr_excluded fuel _ input actual_supported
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
        refine ⟨children,?_,?_⟩
        · exact wrap_node Generated.pegGrammar "VarExpr" input after children (by decide) (by decide)
        · rw [raw] at safe
          exact safe

private theorem fields_names (fields : List Element) (safe : Fields fields) :
    ExprIdentConvertedNames.names fields = ExprIdentTrace.lower fields := by
  induction fields with
  | nil => rfl
  | cons field fields ih =>
    have first := safe field (by simp)
    have tail : Fields fields := fun child member => safe child (by simp [member])
    rcases first with ⟨name,chars,rfl,allowed⟩
    simp at allowed
    rcases allowed with (((h | h) | h) | h) | h <;> subst name
    all_goals first | exact ih tail | exact congrArg (List.cons chars) (ih tail)

theorem I1_names (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    ∃ children, fields = [.node "VarExpr" children] ∧ Fields children ∧
      VarPathTrace.names fields = ExprIdentConvertedNames.names children := by
  rcases I1_capture_shape fuel input rest fields hit with ⟨children,equal,safe⟩
  refine ⟨children,equal,safe,?_⟩
  rw [equal]
  change ExprIdentTrace.lower children ++ [] = ExprIdentConvertedNames.names children
  rw [List.append_nil]
  exact (fields_names children safe).symm

#print axioms I1_capture_shape
#print axioms I1_names

end VarPathLoweringShape
