import CstRender
import SuffixSafety
variable [PegModel.ParseEnv]
namespace CstTokenLossless
open PegModel CstWrapper
set_option autoImplicit false

def Payload (input : List Char) : Option (List Char × List Element) → Prop
  | none => True
  | some (rest,fields) => CstRender.render fields ++ rest = input

def Lossless (input : List Char) (result : Except String (Option (List Char × List Element))) : Prop :=
  SuffixSafety.Lift (Payload input) result

theorem project_lossless (grammar : Grammar) (name : String) (fuel : Nat) (input : List Char)
    (children : List Element) (notInline : grammar.inline.contains name = false)
    (isToken : grammar.tokens.contains name = true) :
    Lossless input (project grammar name fuel input children) := by
  unfold project
  cases hit : recognizeEnv grammar [] fuel (.ref name []) input with
  | error reason => trivial
  | ok value => cases value with
    | none => trivial
    | some rest =>
      change CstRender.render (wrap grammar name input rest children) ++ rest = input
      rw [CstRender.render_wrap,notInline,isToken]
      change consumed input rest ++ rest = input
      obtain ⟨front,source⟩ := SuffixSafety.I1_recognize_suffix grammar [] fuel (.ref name []) input rest hit
      rw [source,consumed_append]

theorem I1_token (grammar : Grammar) (name : String) (fuel : Nat) (input rest : List Char)
    (children fields : List Element) (notInline : grammar.inline.contains name = false)
    (isToken : grammar.tokens.contains name = true)
    (hit : project grammar name fuel input children = .ok (some (rest,fields))) :
    CstRender.render fields ++ rest = input := by
  have lossless := project_lossless grammar name fuel input children notInline isToken
  rw [hit] at lossless
  exact lossless
#print axioms I1_token
end CstTokenLossless
