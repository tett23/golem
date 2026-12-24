import KeywordTraceModel
import KwArgMetadata
variable [PegModel.ParseEnv]
namespace KwArgTrace
open PegModel CstWrapper

def read (grammar : Grammar) (fuel : Nat) (input : List Char) : KeywordTrace.Result :=
  if fuel < 2 then .error "fuel"
  else KeywordTrace.body grammar "KwArg"
    (fun name args source =>
      if name == "KeywordArgument" && args.isEmpty then KeywordTrace.keyword grammar (fuel-2) source
      else KeywordTrace.leaf grammar (fuel-2) name args source) input

end KwArgTrace
