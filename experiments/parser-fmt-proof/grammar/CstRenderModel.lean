import CstWrapper
variable [PegModel.ParseEnv]
namespace CstRender
open CstWrapper
set_option autoImplicit false
mutual
  def renderElement : Element → List Char
    | .token _ chars => chars
    | .node _ children => render children
  def render : List Element → List Char
    | [] => []
    | first::rest => renderElement first ++ render rest
end
end CstRender
