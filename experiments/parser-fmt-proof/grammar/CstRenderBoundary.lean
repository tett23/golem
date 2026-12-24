import CstRender
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
set_option autoImplicit false
example (name : String) (chars : List Char) :
    CstRender.renderElement (.token name chars) = chars := CstRender.token name chars
example (name : String) (children : List Element) :
    CstRender.renderElement (.node name children) = CstRender.render children := CstRender.node name children
example (left right : List Element) :
    CstRender.render (left ++ right) = CstRender.render left ++ CstRender.render right := CstRender.render_append left right
example (grammar : PegModel.Grammar) (name : String) (input rest : List Char) (children : List Element) :
    CstRender.render (wrap grammar name input rest children) =
      if grammar.inline.contains name then CstRender.render children
      else if grammar.tokens.contains name then consumed input rest else CstRender.render children :=
  CstRender.render_wrap grammar name input rest children
example : CstRender.render [] = [] := by rfl
example : CstRender.render [.token "ExprIdent" "星".toList] = "星".toList := by simp [CstRender.render,CstRender.renderElement] <;> rfl
example : CstRender.render [.node "outer" [.token "X" ['a'],.node "inner" [.token "Y" "bc".toList]],.token "Z" ['d']] = "abcd".toList := by
  simp [CstRender.render,CstRender.renderElement] <;> rfl
example : CstRender.renderElement (.node "name1" [.token "X" ['a']]) =
    CstRender.renderElement (.node "name2" [.token "Y" ['a']]) := by simp [CstRender.renderElement,CstRender.render]
example : CstRender.render [.token "empty" []] = [] := by simp [CstRender.render,CstRender.renderElement] <;> rfl
example : CstRender.render (wrap Generated.pegGrammar "Ws" " \t]".toList [']'] []) = " \t".toList := by
  rw [CstRender.render_wrap]
  rfl
