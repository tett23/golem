import CstRender
import VarPathRender
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper VarPathLexical
set_option autoImplicit false
example (rest : List Name) : CstRender.render (VarPathCanonical.fields rest) = tailSpelling rest :=
  VarPathRender.render_tail rest
example (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    (VarPathTrace.capture ((spelling first rest suffix).length+25+extra) (spelling first rest suffix)).map
      (Option.map fun (after,fields) => (CstRender.render fields,after)) =
      .ok (some (chars first ++ tailSpelling rest,']'::suffix)) :=
  VarPathRender.rendered_capture first rest suffix extra safe
example (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    (VarPathTrace.capture ((spelling first rest suffix).length+25+extra) (spelling first rest suffix)).map
      (Option.map fun (after,fields) => CstRender.render fields ++ after) = .ok (some (spelling first rest suffix)) :=
  VarPathRender.reconstructed_input first rest suffix extra safe
private def tiny : Name := ⟨'_',[],by decide,by simp⟩
example : (VarPathTrace.capture 27 "_]".toList).map
    (Option.map fun (after,fields) => CstRender.render fields ++ after) = .ok (some "_]".toList) :=
  VarPathRender.reconstructed_input tiny [] [] 0 (by decide)
example : (VarPathTrace.capture 29 "_._]".toList).map
    (Option.map fun (after,fields) => CstRender.render fields ++ after) = .ok (some "_._]".toList) :=
  VarPathRender.reconstructed_input tiny [tiny] [] 0 (by decide)
example : (VarPathTrace.capture 30 "_._]星".toList).map
    (Option.map fun (after,fields) => CstRender.render fields ++ after) = .ok (some "_._]星".toList) :=
  VarPathRender.reconstructed_input tiny [tiny] ['星'] 0 (by decide)
example : CstRender.render [.node "VarExpr" [.token "ExprIdent" ['_'],.token "Dot" ['.'],.token "ExprIdent" ['_']]] = "_._".toList := by
  simp [CstRender.render,CstRender.renderElement] <;> rfl
