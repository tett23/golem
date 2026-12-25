import CstWrapper
import SuffixSafety
import LexicalTotal
variable [PegModel.ParseEnv]
namespace NumberCaptureShape
open PegModel CstWrapper
set_option autoImplicit false

private theorem suffix_length (fuel : Nat) (expr : Expr) (input rest : List Char)
    (hit : recognizeEnv Generated.pegGrammar [] fuel expr input = .ok (some rest)) :
    rest.length ≤ input.length := by
  obtain ⟨front,eq⟩ := SuffixSafety.I1_recognize_suffix Generated.pegGrammar [] fuel expr input rest hit
  rw [eq,List.length_append]
  omega

private theorem plus_shorter (fuel : Nat) (child : Expr) (input rest : List Char)
    (hit : recognizeEnv Generated.pegGrammar [] fuel (.plus child) input = .ok (some rest)) :
    rest.length < input.length := by
  cases fuel with
  | zero => simp [recognizeEnv] at hit
  | succ fuel =>
    change (match recognizeEnv Generated.pegGrammar [] fuel child input with
      | .error reason => Except.error reason
      | .ok none => Except.ok none
      | .ok (some middle) => if middle.length < input.length then
          recognizeEnv Generated.pegGrammar [] fuel (.star child) middle else Except.error "zero-width repetition") = _ at hit
    cases first : recognizeEnv Generated.pegGrammar [] fuel child input with
    | error reason => simp [first] at hit
    | ok answer => cases answer with
      | none => simp [first] at hit
      | some middle =>
        simp only [first] at hit
        split at hit
        · rename_i shorter
          have bounded := suffix_length fuel (.star child) middle rest hit
          omega
        · cases hit

private def digits := Expr.plus (.charClass [(48,57)] "[0-9]")
private def fraction := Expr.choice [[.lit "." "'.'",digits]]
private def exponent := Expr.choice [[.lit "e" "'e'",.opt (.charClass [(43,43),(45,45)] "[+\\-]"),digits]]

private theorem number_shorter (fuel : Nat) (input rest : List Char)
    (hit : recognizeEnv Generated.pegGrammar [] fuel (.ref "Number" []) input = .ok (some rest)) :
    rest.length < input.length := by
  cases fuel with
  | zero => simp [recognizeEnv] at hit
  | succ fuel => cases fuel with
    | zero => change Except.error "fuel exhausted" = Except.ok (some rest) at hit; cases hit
    | succ fuel => cases fuel with
      | zero => change Except.error "fuel exhausted" = Except.ok (some rest) at hit; cases hit
      | succ fuel =>
        rw [LexicalTotal.I1_I2_generated_number [] fuel input] at hit
        change (match recognizeEnv Generated.pegGrammar [] (fuel+1) digits input with
          | .ok (some middle) => match recognizeEnv Generated.pegGrammar [] (fuel+1) (.opt fraction) middle with
            | .ok (some after) => recognizeEnv Generated.pegGrammar [] (fuel+1) (.opt exponent) after
            | other => other
          | other => other) = _ at hit
        cases first : recognizeEnv Generated.pegGrammar [] (fuel+1) digits input with
        | error reason => simp [first] at hit
        | ok answer => cases answer with
          | none => simp [first] at hit
          | some middle =>
            simp only [first] at hit
            have shorter := plus_shorter (fuel+1) _ input middle first
            cases second : recognizeEnv Generated.pegGrammar [] (fuel+1) (.opt fraction) middle with
            | error reason => simp [second] at hit
            | ok answer => cases answer with
              | none => simp [second] at hit
              | some after =>
                simp only [second] at hit
                have middleBound := suffix_length (fuel+1) (.opt fraction) middle after second
                have restBound := suffix_length (fuel+1) (.opt exponent) after rest hit
                omega

theorem I1_capture_shape (fuel : Nat) (input rest : List Char) (children fields : List Element)
    (hit : project Generated.pegGrammar "Number" fuel input children = .ok (some (rest,fields))) :
    fields = [.token "Number" (consumed input rest)] := by
  unfold project at hit
  cases raw : recognizeEnv Generated.pegGrammar [] fuel (.ref "Number" []) input with
  | error reason => simp [raw] at hit
  | ok answer => cases answer with
    | none => simp [raw] at hit
    | some after =>
      have same : after = rest ∧ wrap Generated.pegGrammar "Number" input after children = fields := by simpa [raw] using hit
      rcases same with ⟨rfl,rfl⟩
      exact wrap_token _ _ _ _ _ (by decide) (by decide)

theorem I1_capture_nonempty (fuel : Nat) (input rest : List Char) (children fields : List Element)
    (hit : project Generated.pegGrammar "Number" fuel input children = .ok (some (rest,fields))) :
    fields = [.token "Number" (consumed input rest)] ∧ consumed input rest ≠ [] := by
  refine ⟨I1_capture_shape fuel input rest children fields hit,?_⟩
  have recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "Number" []) input = .ok (some rest) := by
    unfold project at hit
    cases raw : recognizeEnv Generated.pegGrammar [] fuel (.ref "Number" []) input with
    | error reason => simp [raw] at hit
    | ok answer => cases answer with
      | none => simp [raw] at hit
      | some after =>
        have same : after = rest ∧ wrap Generated.pegGrammar "Number" input after children = fields := by simpa [raw] using hit
        simpa [same.1] using raw
  have shorter := number_shorter fuel input rest recognized
  obtain ⟨front,eq⟩ := SuffixSafety.I1_recognize_suffix Generated.pegGrammar [] fuel (.ref "Number" []) input rest recognized
  rw [eq,consumed_append]
  intro empty
  rw [empty,List.nil_append] at eq
  rw [eq] at shorter
  omega
end NumberCaptureShape
#print axioms NumberCaptureShape.I1_capture_shape
#print axioms NumberCaptureShape.I1_capture_nonempty
