import ArgumentTrace
variable [PegModel.ParseEnv]
namespace ArgumentLoweringShape
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

def ValueFields (fields : List Element) : Prop :=
  (∃ chars, fields = [.token "Word" chars]) ∨ (∃ chars, fields = [.token "StringLit" chars])
def Valid (P : List Element → Prop) : Result → Prop
  | .ok (some (_,fields)) => P fields
  | _ => True

private theorem leaf_valid (env : Params) (name : String) (fuel : Nat) (input : List Char)
    (tokenFlag : Generated.pegGrammar.tokens.contains name = true)
    (inlineFlag : Generated.pegGrammar.inline.contains name = false)
    (P : List Element → Prop) (good : ∀ chars, P [.token name chars]) :
    Valid P (leaf Generated.pegGrammar env fuel name [] input) := by
  simp only [leaf,tokenFlag,inlineFlag,Bool.not_false,Bool.and_self,ite_true]
  cases recognizeEnv Generated.pegGrammar env fuel (.ref name []) input with
  | error _ => trivial
  | ok v => cases v with
    | none => trivial
    | some rest =>
      change P (wrap Generated.pegGrammar name input rest [])
      simpa [wrap,tokenFlag,inlineFlag] using good (consumed input rest)

private theorem leaf_nontoken (env : Params) (name : String) (args : List String) (fuel : Nat) (input : List Char)
    (flag : Generated.pegGrammar.tokens.contains name = false) (P : List Element → Prop) :
    Valid P (leaf Generated.pegGrammar env fuel name args input) := by
  simp only [leaf,flag,Bool.false_and,ite_false]
  cases recognizeEnv Generated.pegGrammar env fuel (.ref name args) input with
  | error _ => trivial
  | ok v => cases v <;> trivial

private theorem singleton_valid (read : Reader) (name : String) (args : List String)
    (input : List Char) (P : List Element → Prop) (good : Valid P (read name args input)) :
    Valid P (KeywordTrace.sequence read [.ref name args] input) := by
  simp only [KeywordTrace.sequence]
  cases hit : read name args input with
  | error _ => trivial
  | ok v => cases v with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      rw [hit] at good
      simpa [Valid] using good

private theorem choices_valid (read : Reader) (alts : List (List Expr)) (input : List Char)
    (P : List Element → Prop)
    (good : ∀ items ∈ alts, Valid P (KeywordTrace.sequence read items input)) :
    Valid P (choices read alts input) := by
  induction alts with
  | nil => trivial
  | cons items alts ih =>
    have first := good items (by simp)
    simp only [choices]
    cases hit : KeywordTrace.sequence read items input with
    | error _ => trivial
    | ok v => cases v with
      | none => exact ih (fun item member => good item (by simp [member]))
      | some pair => rw [hit] at first; exact first

private theorem finish_valid (name : String) (input : List Char) (result : Result)
    (P Q : List Element → Prop) (good : Valid P result)
    (wrapped : ∀ rest fields, P fields → Q (wrap Generated.pegGrammar name input rest fields)) :
    Valid Q (finish Generated.pegGrammar name input result) := by
  cases result with
  | error _ => trivial
  | ok v => cases v with
    | none => trivial
    | some pair => exact wrapped pair.1 pair.2 good

private theorem choicesEnv_valid (env : Params) (read : ReaderEnv) (alts : List (List Expr)) (input : List Char)
    (P : List Element → Prop)
    (good : ∀ items ∈ alts, Valid P (KeywordTrace.sequenceEnv env read items input)) :
    Valid P (choicesEnv env read alts input) := by
  induction alts with
  | nil => trivial
  | cons items alts ih =>
    have first := good items (by simp)
    simp only [choicesEnv]
    cases hit : KeywordTrace.sequenceEnv env read items input with
    | error _ => trivial
    | ok v => cases v with
      | none => exact ih (fun item member => good item (by simp [member]))
      | some pair => rw [hit] at first; exact first

def KeywordValueFields (fields : List Element) : Prop :=
  ValueFields fields ∨ (∃ chars, fields = [.token "SymbolLit" chars])

private theorem singletonEnv_valid (env : Params) (read : ReaderEnv) (name : String) (args : List String)
    (input : List Char) (P : List Element → Prop) (good : Valid P (read env name args input)) :
    Valid P (KeywordTrace.sequenceEnv env read [.ref name args] input) := by
  simp only [KeywordTrace.sequenceEnv]
  cases hit : read env name args input with
  | error _ => trivial
  | ok v => cases v with
    | none => trivial
    | some pair =>
      rcases pair with ⟨rest,fields⟩
      rw [hit] at good
      simpa [Valid] using good

private theorem valueEnv_fields (env : Params) (fuel : Nat) (args : List String) (input : List Char)
    (P : List Element → Prop) (word : ∀ chars, P [.token "Word" chars])
    (string : ∀ chars, P [.token "StringLit" chars])
    (symbol : (∃ allow ind, args.mapM (integer env) = some [allow,ind] ∧
        predicate [("allowSymbol", allow),("ind", ind)] " allowSymbol " = some true) →
      ∀ chars, P [.token "SymbolLit" chars]) :
    Valid P (valueEnv Generated.pegGrammar env fuel args input) := by
  unfold valueEnv
  by_cases hfuel : fuel < 2
  · simp only [hfuel, ite_true]; trivial
  · simp only [hfuel, ite_false]
    unfold bodyEnv
    rw [QuotedArgumentRules.value_found]
    have htpl : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).templateParams = [] := by rfl
    have hpar : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).params = ["allowSymbol","ind"] := by rfl
    have halts : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).alts.map (·.items) =
        QuotedArgumentRules.valueItems := by rfl
    dsimp only
    rw [htpl, hpar, halts]
    dsimp only [List.isEmpty, ite_true]
    cases hmap : List.mapM (integer env) args with
    | none => trivial
    | some values =>
      match values with
      | [] => trivial
      | [_] => trivial
      | _ :: _ :: _ :: _ => simp [Valid]
      | [allow,ind] =>
        change Valid P (finish Generated.pegGrammar "ArgValue" input
          (choicesEnv [("allowSymbol", allow),("ind", ind)]
            (fun scope => leaf Generated.pegGrammar scope (fuel-2)) QuotedArgumentRules.valueItems input))
        apply finish_valid _ _ _ P
        · apply choicesEnv_valid
          intro items member
          simp only [QuotedArgumentRules.valueItems,List.mem_cons,List.not_mem_nil,or_false] at member
          rcases member with rfl | rfl | rfl | rfl | rfl | rfl
          · rw [KeywordTrace.sequenceEnv]
            cases hpred : predicate [("allowSymbol", allow),("ind", ind)] " allowSymbol " with
            | none => trivial
            | some actual => cases actual with
              | false => trivial
              | true =>
                exact singletonEnv_valid _ (fun scope => leaf Generated.pegGrammar scope (fuel-2)) _ _ _ _
                  (leaf_valid _ "SymbolLit" (fuel-2) input (by decide) (by decide) P
                    (symbol ⟨allow,ind,hmap,hpred⟩))
          · exact singletonEnv_valid _ (fun scope => leaf Generated.pegGrammar scope (fuel-2)) _ _ _ _
              (leaf_valid _ "StringLit" (fuel-2) input CstWrapper.string_token CstWrapper.string_not_inline P string)
          · exact singletonEnv_valid _ (fun scope => leaf Generated.pegGrammar scope (fuel-2)) _ _ _ _
              (leaf_nontoken _ "ExprCtx" [] (fuel-2) input (by decide) P)
          · exact singletonEnv_valid _ (fun scope => leaf Generated.pegGrammar scope (fuel-2)) _ _ _ _
              (leaf_nontoken _ "ReservedBracket" [] (fuel-2) input (by decide) P)
          · exact singletonEnv_valid _ (fun scope => leaf Generated.pegGrammar scope (fuel-2)) _ _ _ _
              (leaf_nontoken _ "InlineCommand" ["ind"] (fuel-2) input (by decide) P)
          · exact singletonEnv_valid _ (fun scope => leaf Generated.pegGrammar scope (fuel-2)) _ _ _ _
              (leaf_valid _ "Word" (fuel-2) input CstWrapper.word_token CstWrapper.word_not_inline P word)
        · intro rest fields good
          simpa [CstWrapper.I1_generated_argvalue_inline] using good

theorem valueEnv_shape (env : Params) (fuel : Nat) (args : List String) (input : List Char) :
    Valid KeywordValueFields (valueEnv Generated.pegGrammar env fuel args input) :=
  valueEnv_fields env fuel args input _ (fun chars => Or.inl (Or.inl ⟨chars,rfl⟩))
    (fun chars => Or.inl (Or.inr ⟨chars,rfl⟩)) (fun _ chars => Or.inr ⟨chars,rfl⟩)

/-- Without `allowSymbol` a symbol is not read. -/
theorem valueEnv_plain_shape (env : Params) (fuel ind : Nat) (args : List String) (input : List Char)
    (plain : args.mapM (integer env) = some [0,ind]) :
    Valid ValueFields (valueEnv Generated.pegGrammar env fuel args input) := by
  apply valueEnv_fields env fuel args input ValueFields (fun chars => Or.inl ⟨chars,rfl⟩)
    (fun chars => Or.inr ⟨chars,rfl⟩)
  intro possible
  obtain ⟨allow,inner,values,allowed⟩ := possible
  rw [plain] at values
  injection values with values
  injection values with zero _
  subst zero
  have refused : predicate [("allowSymbol", 0),("ind", inner)] " allowSymbol " = some false := by rfl
  rw [refused] at allowed
  cases allowed

theorem value_shape (ind fuel : Nat) (input : List Char) :
    Valid KeywordValueFields (value Generated.pegGrammar ind fuel input) :=
  valueEnv_shape _ fuel _ input

def CaptureFields (fields : List Element) : Prop :=
  ∃ children, fields = [.node "Argument" children] ∧ ValueFields children

theorem capture_shape (ind fuel : Nat) (input : List Char) :
    Valid CaptureFields (ArgumentTrace.read Generated.pegGrammar ind fuel input) := by
  unfold ArgumentTrace.read ArgumentTrace.readEnv
  split
  · trivial
  · unfold bodyEnv
    rw [ArgumentTrace.argument_found]
    change Valid CaptureFields (finish Generated.pegGrammar "Argument" input
      (choicesEnv [("allowSymbol", 0),("ind", ind)] _ [[.ref "ArgValue" ["allowSymbol","ind"]]] input))
    apply finish_valid _ _ _ ValueFields CaptureFields
    · apply choicesEnv_valid
      intro items member
      have eq : items = [.ref "ArgValue" ["allowSymbol","ind"]] := by simpa using member
      subst items
      apply singletonEnv_valid
      exact valueEnv_plain_shape _ (fuel-2) ind _ input (by rfl)
    · intro rest fields good
      simp only [wrap,ArgumentTrace.argument_not_inline,ArgumentTrace.argument_not_token]
      exact ⟨fields,rfl,good⟩

theorem I1_capture_shape (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    (∃ chars, fields = [.node "Argument" [.token "Word" chars]]) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]]) := by
  have shape := capture_shape ind fuel input
  rw [hit] at shape
  obtain ⟨children,eq,good⟩ := shape
  rcases good with ⟨chars,childEq⟩ | ⟨chars,childEq⟩
  · exact Or.inl ⟨chars,by rw [eq,childEq]⟩
  · exact Or.inr ⟨chars,by rw [eq,childEq]⟩

theorem I1_lower_singleton (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    ∃ value, ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar ind fuel input) =
      .ok (some (rest,[ArgumentTrace.Argument.positional value])) := by
  rcases I1_capture_shape ind fuel input rest fields hit with ⟨chars,eq⟩ | ⟨chars,eq⟩
  · refine ⟨.word chars,?_⟩
    rw [hit,eq]
    rfl
  · refine ⟨.string (KeywordLowering.unquote chars),?_⟩
    rw [hit,eq]
    rfl
#print axioms I1_capture_shape
#print axioms I1_lower_singleton
end ArgumentLoweringShape
