import KeywordTraceModel
import ArgumentMetadata
namespace ArgumentTrace
open PegModel CstWrapper

def read (grammar : Grammar) (fuel : Nat) (input : List Char) : KeywordTrace.Result :=
  if fuel < 2 then .error "fuel"
  else KeywordTrace.body grammar "Argument"
    (fun name args source =>
      if name == "ArgValue" && args.isEmpty then KeywordTrace.value grammar (fuel-2) source
      else KeywordTrace.leaf grammar (fuel-2) name args source) input

end ArgumentTrace
