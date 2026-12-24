import ExprIdentCapture
import ExpressionIdentTotal
import CstWrapper
import KeywordTrace
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
set_option autoImplicit false

example (initial : Char) (tail suffix : List Char) (extra : Nat)
    (head : ExpressionIdentTotal.starts initial = true)
    (valid : ∀ c ∈ tail, ExpressionIdentTotal.continues c = true)
    (boundary : ∀ c rest, suffix = c :: rest → ExpressionIdentTotal.continues c = false) :
    let front := initial::tail
    let input := front ++ suffix
    project Generated.pegGrammar "ExprIdent" (input.length+4+extra) input [] =
      .ok (some (suffix,[Element.token "ExprIdent" front])) :=
  ExprIdentCapture.I1_generated_ident_token initial tail suffix extra head valid boundary

example (initial : Char) (tail suffix : List Char) (extra : Nat)
    (head : ExpressionIdentTotal.starts initial = true)
    (valid : ∀ c ∈ tail, ExpressionIdentTotal.continues c = true)
    (boundary : ∀ c rest, suffix = c :: rest → ExpressionIdentTotal.continues c = false) :
    let input := (initial::tail) ++ suffix
    (project Generated.pegGrammar "ExprIdent" (input.length+4+extra) input []).map
      (fun result => result.map (fun (rest,fields) => (rest,fields.filterMap
        (fun field => match field with | .token "ExprIdent" chars => some chars | _ => none)))) =
      .ok (some (suffix,[initial::tail])) :=
  ExprIdentCapture.I1_generated_ident_lowering initial tail suffix extra head valid boundary

example (input : List Char) (fuel : Nat) :
    KeywordTrace.erase (project Generated.pegGrammar "ExprIdent" fuel input []) =
      PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input :=
  ExprIdentCapture.I1_ident_erasure input fuel

example : ExprIdentTrace.read 64 "cinder7]".toList = .ok (some ([']'],["cinder7".toList])) := by rfl
example : ExprIdentTrace.read 4 [] = .ok none := by rfl
example : ExprIdentTrace.read 64 "7cinder".toList = .ok none := by rfl
example : ExprIdentTrace.read 64 "星".toList = .ok none := by rfl
example : ExprIdentTrace.read 64 "_7 星".toList = .ok (some (" 星".toList,["_7".toList])) := by rfl
example : ExprIdentTrace.read 64 "true]".toList = .ok (some ([']'],["true".toList])) := by rfl
example : ExprIdentTrace.read 64 "nilBox]".toList = .ok (some ([']'],["nilBox".toList])) := by rfl
example : ExprIdentTrace.read 64 "cinder7z".toList ≠ .ok (some (['z'],["cinder7".toList])) := by intro impossible; cases impossible
example : ExprIdentTrace.read 0 "cinder".toList = .error "fuel exhausted" := by rfl
