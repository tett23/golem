import PegModel
variable [PegModel.ParseEnv]
set_option autoImplicit false
namespace CharacterClassStar
open PegModel

def Matches (ranges : List (Nat × Nat)) (c : Char) : Prop :=
  ranges.any (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi) = true

theorem I1_consumed_characters (grammar : Grammar) (env : Params)
    (fuel : Nat) (ranges : List (Nat × Nat)) (written : String)
    (input rest : List Char)
    (hit : recognizeEnv grammar env fuel (.star (.charClass ranges written)) input = .ok (some rest)) :
    ∃ front, input = front ++ rest ∧ ∀ c ∈ front, Matches ranges c := by
  induction fuel generalizing input with
  | zero => simp [recognizeEnv, Id.run, pure, Except.pure] at hit
  | succ fuel ih =>
    cases fuel with
    | zero => simp [recognizeEnv, Id.run, pure, Except.pure] at hit
    | succ fuel =>
      cases input with
      | nil =>
        have same : rest = [] := by simpa [recognizeEnv, Id.run, pure, Except.pure] using hit.symm
        subst rest
        exact ⟨[],rfl,by simp⟩
      | cons c tail =>
        cases allowed : ranges.any (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi) with
        | false =>
          have same : rest = c::tail := by simpa [recognizeEnv,allowed,Id.run,pure,Except.pure] using hit.symm
          subst rest
          exact ⟨[],rfl,by simp⟩
        | true =>
          have later : recognizeEnv grammar env (fuel+1) (.star (.charClass ranges written)) tail = .ok (some rest) := by
            simpa [recognizeEnv,allowed,Id.run,pure,Except.pure] using hit
          obtain ⟨front,eq,valid⟩ := ih tail later
          refine ⟨c::front,by simp [eq],?_⟩
          intro x member
          cases member with
          | head => exact allowed
          | tail _ member => exact valid x member
end CharacterClassStar
#print axioms CharacterClassStar.I1_consumed_characters
