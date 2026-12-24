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

private theorem leaf_valid (name : String) (fuel : Nat) (input : List Char)
    (tokenFlag : Generated.pegGrammar.tokens.contains name = true)
    (inlineFlag : Generated.pegGrammar.inline.contains name = false)
    (P : List Element → Prop) (good : ∀ chars, P [.token name chars]) :
    Valid P (leaf Generated.pegGrammar fuel name [] input) := by
  simp only [leaf,tokenFlag,inlineFlag,Bool.not_false,Bool.and_self,ite_true]
  cases recognizeEnv Generated.pegGrammar [] fuel (.ref name []) input with
  | error _ => trivial
  | ok v => cases v with
    | none => trivial
    | some rest =>
      change P (wrap Generated.pegGrammar name input rest [])
      simpa [wrap,tokenFlag,inlineFlag] using good (consumed input rest)

private theorem leaf_nontoken (name : String) (args : List String) (fuel : Nat) (input : List Char)
    (flag : Generated.pegGrammar.tokens.contains name = false) (P : List Element → Prop) :
    Valid P (leaf Generated.pegGrammar fuel name args input) := by
  simp only [leaf,flag,Bool.false_and,ite_false]
  cases recognizeEnv Generated.pegGrammar [] fuel (.ref name args) input with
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

theorem valueEnv_shape (fuel : Nat) (args : List String) (input : List Char) :
    Valid (if args == ["False"] then ValueFields else KeywordValueFields)
      (valueEnv Generated.pegGrammar fuel args input) := by
  unfold valueEnv
  by_cases hfuel : fuel < 2
  · simp only [hfuel, ite_true]; split <;> trivial
  · simp only [hfuel, ite_false]
    unfold bodyEnv
    rw [QuotedArgumentRules.value_found]
    have htpl : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).templateParams = [] := by rfl
    have hpar : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).params = ["allowSymbol"] := by rfl
    have halts : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).alts.map (·.items) =
        QuotedArgumentRules.valueItems := by rfl
    dsimp only
    rw [htpl, hpar, halts]
    dsimp only [List.isEmpty, ite_true]
    cases hmap : List.mapM (integer []) args with
    | none => split <;> trivial
    | some values =>
      dsimp only
      by_cases hlen : (values.length == ["allowSymbol"].length) = true
      · simp only [hlen, ite_true]
        have hfin : Valid (if args == ["False"] then ValueFields else KeywordValueFields)
            (finish Generated.pegGrammar "ArgValue" input
              (choicesEnv (["allowSymbol"].zip values) (fun x => leaf Generated.pegGrammar (fuel-2))
                QuotedArgumentRules.valueItems input)) := by
          apply finish_valid _ _ _ _ _
          · apply choicesEnv_valid
            intro items member
            simp only [QuotedArgumentRules.valueItems,List.mem_cons,List.not_mem_nil,or_false] at member
            rcases member with rfl | rfl | rfl | rfl | rfl | rfl
            · simp only [KeywordTrace.sequenceEnv]
              cases hpred : predicate (List.zip ["allowSymbol"] values) " allowSymbol " with
              | none => trivial
              | some actual =>
                dsimp only
                split
                · have hsym : Valid (if args == ["False"] then ValueFields else KeywordValueFields)
                      (leaf Generated.pegGrammar (fuel-2) "SymbolLit" [] input) := by
                    have hne : args ≠ ["False"] := by
                      intro heq; subst heq
                      have hzero : List.mapM (integer []) ["False"] = some [0] := by rfl
                      rw [hzero] at hmap
                      obtain ⟨rfl⟩ := Option.some.inj hmap
                      have hf : predicate [("allowSymbol", 0)] " allowSymbol " = some false := by rfl
                      simp only [List.zip, List.zipWith, hf, Option.some.injEq] at hpred
                      subst hpred; contradiction
                    have hlf := leaf_valid "SymbolLit" (fuel-2) input (by decide) (by decide) KeywordValueFields
                      (fun chars => Or.inr ⟨chars, rfl⟩)
                    simpa [hne] using hlf
                  cases hit : leaf Generated.pegGrammar (fuel-2) "SymbolLit" [] input with
                  | error _ => trivial
                  | ok v => cases v with
                    | none => trivial
                    | some pair =>
                      rw [hit] at hsym
                      simpa [Valid] using hsym
                · trivial
            · simp only [KeywordTrace.sequenceEnv]
              have hlf : Valid (if args == ["False"] then ValueFields else KeywordValueFields)
                  (leaf Generated.pegGrammar (fuel-2) "StringLit" [] input) := by
                split
                · exact leaf_valid "StringLit" (fuel-2) input CstWrapper.string_token CstWrapper.string_not_inline _
                    (fun chars => Or.inr ⟨chars,rfl⟩)
                · exact leaf_valid "StringLit" (fuel-2) input CstWrapper.string_token CstWrapper.string_not_inline _
                    (fun chars => Or.inl (Or.inr ⟨chars,rfl⟩))
              cases hit : leaf Generated.pegGrammar (fuel-2) "StringLit" [] input with
              | error _ => trivial
              | ok v => cases v with
                | none => trivial
                | some pair => rw [hit] at hlf; simpa [Valid] using hlf
            · simp only [KeywordTrace.sequenceEnv]
              have hlf := leaf_nontoken "ExprCtx" [] (fuel-2) input (by decide)
                (if args == ["False"] then ValueFields else KeywordValueFields)
              cases hit : leaf Generated.pegGrammar (fuel-2) "ExprCtx" [] input with
              | error _ => trivial
              | ok v => cases v with
                | none => trivial
                | some pair => rw [hit] at hlf; simpa [Valid] using hlf
            · simp only [KeywordTrace.sequenceEnv]
              have hlf := leaf_nontoken "ReservedBracket" [] (fuel-2) input (by decide)
                (if args == ["False"] then ValueFields else KeywordValueFields)
              cases hit : leaf Generated.pegGrammar (fuel-2) "ReservedBracket" [] input with
              | error _ => trivial
              | ok v => cases v with
                | none => trivial
                | some pair => rw [hit] at hlf; simpa [Valid] using hlf
            · simp only [KeywordTrace.sequenceEnv]
              have hlf := leaf_nontoken "InlineCommand" ["0"] (fuel-2) input (by decide)
                (if args == ["False"] then ValueFields else KeywordValueFields)
              cases hit : leaf Generated.pegGrammar (fuel-2) "InlineCommand" ["0"] input with
              | error _ => trivial
              | ok v => cases v with
                | none => trivial
                | some pair => rw [hit] at hlf; simpa [Valid] using hlf
            · simp only [KeywordTrace.sequenceEnv]
              have hlf : Valid (if args == ["False"] then ValueFields else KeywordValueFields)
                  (leaf Generated.pegGrammar (fuel-2) "Word" [] input) := by
                split
                · exact leaf_valid "Word" (fuel-2) input CstWrapper.word_token CstWrapper.word_not_inline _
                    (fun chars => Or.inl ⟨chars,rfl⟩)
                · exact leaf_valid "Word" (fuel-2) input CstWrapper.word_token CstWrapper.word_not_inline _
                    (fun chars => Or.inl (Or.inl ⟨chars,rfl⟩))
              cases hit : leaf Generated.pegGrammar (fuel-2) "Word" [] input with
              | error _ => trivial
              | ok v => cases v with
                | none => trivial
                | some pair => rw [hit] at hlf; simpa [Valid] using hlf
          · intro rest fields good
            simpa [CstWrapper.I1_generated_argvalue_inline] using good
        by_cases harg : (args == ["False"]) = true <;> simpa [harg] using hfin
      · simp only [hlen, ite_false]; split <;> trivial

theorem value_shape (fuel : Nat) (input : List Char) :
    Valid KeywordValueFields (value Generated.pegGrammar fuel input) := by
  simpa [value] using valueEnv_shape fuel ["True"] input

def CaptureFields (fields : List Element) : Prop :=
  ∃ children, fields = [.node "Argument" children] ∧ ValueFields children

theorem capture_shape (fuel : Nat) (input : List Char) :
    Valid CaptureFields (ArgumentTrace.read Generated.pegGrammar fuel input) := by
  unfold ArgumentTrace.read
  split
  · trivial
  · unfold bodyEnv
    rw [ArgumentTrace.argument_found]
    have htpl : (ArgumentTrace.layout ArgumentTrace.sourceRule).templateParams = [] := by rfl
    have hpar : (ArgumentTrace.layout ArgumentTrace.sourceRule).params = ["allowSymbol"] := by rfl
    have halts : (ArgumentTrace.layout ArgumentTrace.sourceRule).alts.map (·.items) =
        [[.ref "ArgValue" ["allowSymbol"]]] := by rfl
    have hmap : List.mapM (integer []) ["False"] = some [0] := by rfl
    dsimp only
    rw [htpl, hpar, halts, hmap]
    dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
    apply finish_valid _ _ _ ValueFields CaptureFields
    · apply choicesEnv_valid
      intro items member
      have eq : items = [.ref "ArgValue" ["allowSymbol"]] := by simpa using member
      rw [eq]
      simp only [KeywordTrace.sequenceEnv]
      have hmap2 : List.mapM (integer [("allowSymbol", 0)]) ["allowSymbol"] = some [0] := by rfl
      rw [if_pos (by decide), hmap2]
      dsimp only [List.mapM, List.mapM.loop, List.map, beq_self_eq_true, ite_true]
      have hv := valueEnv_shape (fuel-2) ["False"] input
      simp only [beq_self_eq_true, ite_true] at hv
      simp only [List.map, beq_self_eq_true, ite_true]
      cases hit : valueEnv Generated.pegGrammar (fuel-2) ["False"] input with
      | error _ => simp [hit]; trivial
      | ok v => cases v with
        | none => simp [hit]; trivial
        | some pair => rw [hit] at hv; simp [hit, Valid]; exact hv
    · intro rest fields good
      simp only [wrap,ArgumentTrace.argument_not_inline,ArgumentTrace.argument_not_token]
      exact ⟨fields,rfl,good⟩

theorem I1_capture_shape (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    (∃ chars, fields = [.node "Argument" [.token "Word" chars]]) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]]) := by
  have shape := capture_shape fuel input
  rw [hit] at shape
  obtain ⟨children,eq,good⟩ := shape
  rcases good with ⟨chars,childEq⟩ | ⟨chars,childEq⟩
  · exact Or.inl ⟨chars,by rw [eq,childEq]⟩
  · exact Or.inr ⟨chars,by rw [eq,childEq]⟩

theorem I1_lower_singleton (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    ∃ value, ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar fuel input) =
      .ok (some (rest,[ArgumentTrace.Argument.positional value])) := by
  rcases I1_capture_shape fuel input rest fields hit with ⟨chars,eq⟩ | ⟨chars,eq⟩
  · refine ⟨.word chars,?_⟩
    rw [hit,eq]
    rfl
  · refine ⟨.string (KeywordLowering.unquote chars),?_⟩
    rw [hit,eq]
    rfl
#print axioms I1_capture_shape
#print axioms I1_lower_singleton
end ArgumentLoweringShape
