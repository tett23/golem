import CstWrapper
variable [PegModel.ParseEnv]
set_option autoImplicit false
namespace EqCaptureShape
open PegModel CstWrapper
private theorem raw_input (fuel : Nat) (input rest : List Char)
    (hit : recognizeEnv Generated.pegGrammar [] fuel (.ref "Eq" []) input = .ok (some rest)) :
    input = '='::rest := by
  cases fuel with
  | zero => simp [recognizeEnv] at hit
  | succ fuel =>
    change recognizeEnv Generated.pegGrammar [] fuel (.choice [[.lit "=" "'='"]]) input = _ at hit
    cases fuel with
    | zero => simp [recognizeEnv] at hit
    | succ fuel =>
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
        _ [] items input) [[.lit "=" "'='"]] = .ok (some rest) at hit
      cases fuel with
      | zero => simp [runChoices,runSequence,foldChoice,List.foldlM,recognizeEnv,Except.map,Bind.bind,Except.bind,pure,Except.pure] at hit
      | succ fuel =>
        have literal := PegModelTest.literal_total Generated.pegGrammar [] fuel "=" "'='" input
        cases input with
        | nil => simp [runChoices,runSequence,foldChoice,List.foldlM,literal,Except.map,Bind.bind,Except.bind,pure,Except.pure,List.isPrefixOf] at hit
        | cons c tail =>
          by_cases same : c = '='
          · subst c
            have tailEq : tail = rest := by
              simpa [runChoices,runSequence,foldChoice,List.foldlM,literal,Except.map,Bind.bind,Except.bind,pure,Except.pure,List.isPrefixOf] using hit
            rw [tailEq]
          · have different : ¬ ('=' = c) := Ne.symm same
            simp [runChoices,runSequence,foldChoice,List.foldlM,literal,Except.map,Bind.bind,Except.bind,pure,Except.pure,List.isPrefixOf,same,different] at hit

theorem I1_capture (fuel : Nat) (input rest : List Char) (children fields : List Element)
    (hit : project Generated.pegGrammar "Eq" fuel input children = .ok (some (rest,fields))) :
    input = '='::rest ∧ fields = [.token "Eq" ['=']] := by
  unfold project at hit
  cases raw : recognizeEnv Generated.pegGrammar [] fuel (.ref "Eq" []) input with
  | error reason => simp [raw] at hit
  | ok answer => cases answer with
    | none => simp [raw] at hit
    | some after =>
      have same : after = rest ∧ wrap Generated.pegGrammar "Eq" input after children = fields := by simpa [raw] using hit
      rcases same with ⟨rfl,rfl⟩
      have source := raw_input fuel input after raw
      refine ⟨source,?_⟩
      rw [wrap_token Generated.pegGrammar "Eq" input after children (by decide) (by decide),source]
      have chars := consumed_append ['='] after
      exact congrArg (fun chars => [Element.token "Eq" chars]) chars
end EqCaptureShape
#print axioms EqCaptureShape.I1_capture
