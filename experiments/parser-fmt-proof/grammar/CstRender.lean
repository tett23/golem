import CstRenderModel
variable [PegModel.ParseEnv]
namespace CstRender
open CstWrapper
set_option autoImplicit false

theorem token (name : String) (chars : List Char) : renderElement (.token name chars) = chars := by
  simp [renderElement]
theorem node (name : String) (children : List Element) : renderElement (.node name children) = render children := by
  simp [renderElement]
theorem render_append (left right : List Element) : render (left ++ right) = render left ++ render right := by
  induction left with
  | nil => simp [render]
  | cons first later ih => simp [render,ih,List.append_assoc]
theorem render_wrap (grammar : PegModel.Grammar) (name : String) (input rest : List Char)
    (children : List Element) :
    render (wrap grammar name input rest children) =
      if grammar.inline.contains name then render children
      else if grammar.tokens.contains name then consumed input rest else render children := by
  cases inlineFlag : grammar.inline.contains name <;>
    cases tokenFlag : grammar.tokens.contains name <;>
    simp [wrap,inlineFlag,tokenFlag,render,renderElement]
end CstRender
