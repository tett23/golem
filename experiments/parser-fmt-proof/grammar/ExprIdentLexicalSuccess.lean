import ExpressionIdentTotal
import CstWrapper
import CharacterClassStar
variable [PegModel.ParseEnv]
set_option autoImplicit false
namespace ExprIdentLexicalSuccess
open PegModel CstWrapper
private def leading := [(97, 122), (65, 90), (95, 95)]
private def continuing := [(97, 122), (65, 90), (48, 57), (95, 95)]
private def first := Expr.charClass leading "[a-zA-Z_]"
private def next := Expr.charClass continuing "[a-zA-Z0-9_]"

theorem I1_recognition_lexical (fuel : Nat) (input rest : List Char)
    (recognized : recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input = .ok (some rest)) :
    ∃ initial tail, consumed input rest = initial :: tail ∧
      ExpressionIdentTotal.starts initial = true ∧
      ∀ c ∈ tail, ExpressionIdentTotal.continues c = true := by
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
                obtain ⟨front,source,valid⟩ := CharacterClassStar.I1_consumed_characters Generated.pegGrammar [] (fuel+1) continuing "[a-zA-Z0-9_]" tail rest later
                have all : c::tail = (c::front) ++ rest := by rw [source]; rfl
                rw [all,consumed_append]
                exact ⟨c,front,rfl,allowed,valid⟩

end ExprIdentLexicalSuccess
#print axioms ExprIdentLexicalSuccess.I1_recognition_lexical
