import ExprIdentLoweringShape
import SuffixSafety
variable [PegModel.ParseEnv]
namespace ExprIdentPayloadNonempty
open PegModel CstWrapper
set_option autoImplicit false

private def leading := [(97, 122), (65, 90), (95, 95)]
private def continuing := [(97, 122), (65, 90), (48, 57), (95, 95)]
private def first := Expr.charClass leading "[a-zA-Z_]"
private def next := Expr.charClass continuing "[a-zA-Z0-9_]"

theorem I1_recognition_nonempty (fuel : Nat) (input rest : List Char)
    (recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input = .ok (some rest)) :
    consumed input rest ≠ [] := by
  cases fuel with
  | zero => simp [recognizeEnv] at recognized
  | succ fuel =>
    change recognizeEnv Generated.pegGrammar [] fuel (.choice [[first,.star next]]) input = _ at recognized
    cases fuel with
    | zero => simp [recognizeEnv] at recognized
    | succ fuel =>
      change runChoices (fun xs => runSequence (fun sc item source => recognizeEnv Generated.pegGrammar sc fuel item source)
        (fun _ _ _ => .ok none) [] xs input) [[first,.star next]] = _ at recognized
      cases fuel with
      | zero => simp [runChoices,runSequence,foldChoice,List.foldlM,recognizeEnv,first,Bind.bind,Except.bind,pure,Except.pure,Except.map] at recognized
      | succ fuel =>
        have head := PegModelTest.class_total Generated.pegGrammar [] fuel leading "[a-zA-Z_]" input
        change recognizeEnv Generated.pegGrammar [] (fuel+1) first input = _ at head
        cases input with
        | nil =>
          simp [head,runChoices,runSequence,foldChoice,List.foldlM,Bind.bind,Except.bind,pure,Except.pure,Except.map] at recognized
        | cons c tail =>
          unfold first at head recognized
          cases allowed : leading.any (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi) with
          | false =>
            simp [head,allowed,runChoices,runSequence,foldChoice,List.foldlM,Bind.bind,Except.bind,pure,Except.pure,Except.map] at recognized
          | true =>
            cases later : recognizeEnv Generated.pegGrammar [] (fuel+1) (.star next) tail with
            | error reason =>
              simp [head,allowed,later,runChoices,runSequence,foldChoice,List.foldlM,Bind.bind,Except.bind,pure,Except.pure,Except.map] at recognized
            | ok answer => cases answer with
              | none =>
                simp [head,allowed,later,runChoices,runSequence,foldChoice,List.foldlM,Bind.bind,Except.bind,pure,Except.pure,Except.map] at recognized
              | some after =>
                have same : after = rest := by
                  simpa [head,allowed,later,runChoices,runSequence,foldChoice,List.foldlM,Bind.bind,Except.bind,pure,Except.pure,Except.map] using recognized
                subst after
                obtain ⟨front,source⟩ := SuffixSafety.I1_recognize_suffix Generated.pegGrammar [] (fuel+1) (.star next) tail rest later
                have all : c::tail = (c::front) ++ rest := by rw [source]; rfl
                rw [all,consumed_append]
                simp

theorem I1_capture_nonempty (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    ∃ chars, fields = [.token "ExprIdent" chars] ∧ chars ≠ [] := by
  have shape := ExprIdentLoweringShape.I1_capture_shape fuel input rest fields hit
  have recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input = .ok (some rest) := by
    unfold ExprIdentTrace.capture CstWrapper.project at hit
    cases raw : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input with
    | error reason => simp [raw] at hit
    | ok answer => cases answer with
      | none => simp [raw] at hit
      | some after =>
        have same : after = rest ∧ wrap Generated.pegGrammar "ExprIdent" input after [] = fields := by simpa [raw] using hit
        simpa [same.1] using raw
  exact ⟨consumed input rest,shape,I1_recognition_nonempty fuel input rest recognized⟩
end ExprIdentPayloadNonempty
#print axioms ExprIdentPayloadNonempty.I1_recognition_nonempty
#print axioms ExprIdentPayloadNonempty.I1_capture_nonempty
