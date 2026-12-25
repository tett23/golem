export const argumentLosslessCases=['"x"]','cinder]','""]','"星"]𠮷','"a\\"b"]','%%=word]','[=1 + 2]]','[note cinder]]'];
export function argumentLosslessProgram(){return `import Lean
import ArgumentLossless
attribute [local instance] PegModel.undeclaredEnv
open Lean
mutual
  def tokenRow : CstWrapper.Element → List (String × String)
    | .token name chars => [(name,String.mk chars)]
    | .node _ children => tokenRows children
  def tokenRows : List CstWrapper.Element → List (String × String)
    | [] => []
    | first::rest => tokenRow first ++ tokenRows rest
end
private def fixtures : List String := [${argumentLosslessCases.map(JSON.stringify).join(',')}]
#eval show IO Unit from do
  for text in fixtures do
    for rule in ["Argument","ArgValue"] do
      let result := if rule == "Argument" then ArgumentTrace.read Generated.pegGrammar 0 512 text.toList
                    else KeywordTrace.value Generated.pegGrammar 0 512 text.toList
      let data := match result with
        | .error reason => [("error",toJson reason)]
        | .ok none => [("miss",toJson true)]
        | .ok (some (rest,fields)) => [("tokens",toJson (tokenRows fields)),("rest",toJson (String.mk rest)),
            ("rendered",toJson (String.mk (CstRender.render fields ++ rest)))]
      IO.println (Json.mkObj ([("rule",toJson rule),("text",toJson text)] ++ data)).compress
`;}
