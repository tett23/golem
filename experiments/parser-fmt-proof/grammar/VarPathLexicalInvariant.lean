import VarPathNameInvariant
import ExprIdentCaptureLexical
import VarPathLexical
variable [PegModel.ParseEnv]
namespace VarPathLexicalInvariant
open CstWrapper
set_option autoImplicit false

theorem I1_all_names_lexical (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : VarPathTrace.capture fuel input = .ok (some (rest,fields))) :
    ∀ name ∈ VarPathTrace.names fields, ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name := by
  apply VarPathNameInvariant.I1_names_property (P := fun name => ∃ good : VarPathLexical.Name, VarPathLexical.chars good = name) ?_ fuel input rest fields hit
  intro leafFuel source after children captured
  obtain ⟨initial,tail,shape,head,valid⟩ := ExprIdentCaptureLexical.I1_capture_lexical leafFuel source after children captured
  rw [shape]
  intro name member
  change name ∈ [initial::tail] at member
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  subst name
  exact ⟨⟨initial,tail,head,valid⟩,rfl⟩
end VarPathLexicalInvariant
#print axioms VarPathLexicalInvariant.I1_all_names_lexical
