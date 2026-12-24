import KeywordTraceModel
import KwArgMetadata
variable [PegModel.ParseEnv]
namespace KwArgTrace
open PegModel CstWrapper

def read (grammar : Grammar) (ind fuel : Nat) (input : List Char) : KeywordTrace.Result :=
  if fuel < 2 then .error "fuel"
  else KeywordTrace.bodyEnv grammar [("ind", ind)] "KwArg" ["ind"]
    (fun scope name args source =>
      if name == "KeywordArgument" then
        match args.mapM (integer scope) with
        | some [inner] => KeywordTrace.keyword grammar inner (fuel-2) source
        | _ => .error "opaque trace argument"
      else KeywordTrace.leaf grammar scope (fuel-2) name args source) input

end KwArgTrace
