import CharacterClassStar
attribute [local instance] PegModel.undeclaredEnv
open PegModel
example (g : Grammar) (env : Params) (fuel : Nat) (ranges : List (Nat × Nat))
    (written : String) (input rest : List Char)
    (hit : recognizeEnv g env fuel (.star (.charClass ranges written)) input = .ok (some rest)) :
    ∃ front, input = front ++ rest ∧ ∀ c ∈ front, CharacterClassStar.Matches ranges c :=
  CharacterClassStar.I1_consumed_characters g env fuel ranges written input rest hit
example : recognizeEnv ⟨"",[],[],[],[]⟩ [] 5 (.star (.charClass [(97,122)] "letters")) "az]".toList = .ok (some [']']) := by rfl
