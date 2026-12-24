import KeywordTraceModel
import ArgumentMetadata
variable [PegModel.ParseEnv]
namespace ArgumentTrace
open PegModel CstWrapper

def read (grammar : Grammar) (fuel : Nat) (input : List Char) (args : List String := ["False"]) : KeywordTrace.Result :=
  if fuel < 2 then .error "fuel"
  else KeywordTrace.bodyEnv grammar [] "Argument" args
    (fun env name childArgs source =>
      if name == "ArgValue" then
        match childArgs.mapM (integer env) with
        | none => .error "opaque trace argument"
        | some values =>
          KeywordTrace.valueEnv grammar (fuel-2)
            (values.map (fun v => if v == 0 then "False" else "True")) source
      else KeywordTrace.leaf grammar (fuel-2) name childArgs source) input

end ArgumentTrace
