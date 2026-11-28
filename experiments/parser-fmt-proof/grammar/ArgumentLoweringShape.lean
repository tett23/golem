import ArgumentTrace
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

theorem value_shape (fuel : Nat) (input : List Char) :
    Valid ValueFields (value Generated.pegGrammar fuel input) := by
  unfold value
  split
  · trivial
  · unfold body
    rw [QuotedArgumentRules.value_found]
    change Valid ValueFields (finish Generated.pegGrammar "ArgValue" input
      (choices (leaf Generated.pegGrammar (fuel-2)) QuotedArgumentRules.valueItems input))
    apply finish_valid _ _ _ ValueFields ValueFields
    · apply choices_valid
      intro items member
      simp only [QuotedArgumentRules.valueItems,List.mem_cons,List.not_mem_nil,or_false] at member
      rcases member with rfl | rfl | rfl | rfl | rfl
      · apply singleton_valid
        exact leaf_valid "StringLit" _ _ CstWrapper.string_token CstWrapper.string_not_inline _
          (fun chars => Or.inr ⟨chars,rfl⟩)
      · apply singleton_valid
        exact leaf_nontoken "ExprCtx" [] _ _ (by decide) _
      · apply singleton_valid
        exact leaf_nontoken "ReservedBracket" [] _ _ (by decide) _
      · apply singleton_valid
        exact leaf_nontoken "InlineCommand" ["0"] _ _ (by decide) _
      · apply singleton_valid
        exact leaf_valid "Word" _ _ CstWrapper.word_token CstWrapper.word_not_inline _
          (fun chars => Or.inl ⟨chars,rfl⟩)
    · intro rest fields good
      simpa [CstWrapper.I1_generated_argvalue_inline] using good

def CaptureFields (fields : List Element) : Prop :=
  ∃ children, fields = [.node "Argument" children] ∧ ValueFields children

theorem capture_shape (fuel : Nat) (input : List Char) :
    Valid CaptureFields (ArgumentTrace.read Generated.pegGrammar fuel input) := by
  unfold ArgumentTrace.read
  split
  · trivial
  · unfold body
    rw [ArgumentTrace.argument_found]
    change Valid CaptureFields (finish Generated.pegGrammar "Argument" input
      (choices _ [[.ref "ArgValue" []]] input))
    apply finish_valid _ _ _ ValueFields CaptureFields
    · apply choices_valid
      intro items member
      have eq : items = [.ref "ArgValue" []] := by simpa using member
      rw [eq]
      apply singleton_valid
      exact value_shape (fuel-2) input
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
