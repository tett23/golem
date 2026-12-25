import CstRender
import VarPathCanonical
variable [PegModel.ParseEnv]
namespace VarPathRender
open CstWrapper VarPathLexical CstRender
set_option autoImplicit false

theorem render_tail (rest : List Name) : render (VarPathCanonical.fields rest) = tailSpelling rest := by
  induction rest with
  | nil => rfl
  | cons name rest ih =>
    simp [VarPathCanonical.fields,render,renderElement,ih,tailSpelling]

theorem rendered_capture (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    (VarPathTrace.capture ((spelling first rest suffix).length+25+extra) (spelling first rest suffix)).map
      (Option.map fun (after,fields) => (render fields,after)) =
      .ok (some (chars first ++ tailSpelling rest,']'::suffix)) := by
  rw [VarPathCanonical.I1_capture first rest suffix extra safe]
  simp [render,node,render_tail,Except.map,renderElement]

theorem reconstructed_input (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    (VarPathTrace.capture ((spelling first rest suffix).length+25+extra) (spelling first rest suffix)).map
      (Option.map fun (after,fields) => render fields ++ after) =
      .ok (some (spelling first rest suffix)) := by
  rw [VarPathCanonical.I1_capture first rest suffix extra safe]
  simp [render,node,render_tail,Except.map,renderElement,spelling,List.append_assoc]
end VarPathRender
