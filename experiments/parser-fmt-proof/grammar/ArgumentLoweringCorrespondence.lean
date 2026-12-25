import ArgumentLoweringShape
variable [PegModel.ParseEnv]
namespace ArgumentLoweringCorrespondence
open CstWrapper
set_option autoImplicit false

theorem I1_capture_lower (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    (∃ chars, fields = [.node "Argument" [.token "Word" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar ind fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.word chars)]))) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar ind fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote chars))]))) := by
  rcases ArgumentLoweringShape.I1_capture_shape ind fuel input rest fields hit with
    ⟨chars,eq⟩ | ⟨chars,eq⟩
  · refine Or.inl ⟨chars,eq,?_⟩
    rw [hit,eq]
    rfl
  · refine Or.inr ⟨chars,eq,?_⟩
    rw [hit,eq]
    rfl
#print axioms I1_capture_lower
end ArgumentLoweringCorrespondence
