import KeywordTraceModel
import ArgumentMetadata
variable [PegModel.ParseEnv]
namespace ArgumentTrace
open PegModel CstWrapper

def readEnv (grammar : Grammar) (env : Params) (fuel : Nat) (args : List String)
    (input : List Char) : KeywordTrace.Result :=
  if fuel < 2 then .error "fuel"
  else KeywordTrace.bodyEnv grammar env "Argument" args
    (fun scope name childArgs source =>
      if name == "ArgValue" then KeywordTrace.valueEnv grammar scope (fuel-2) childArgs source
      else KeywordTrace.leaf grammar scope (fuel-2) name childArgs source) input

def read (grammar : Grammar) (ind fuel : Nat) (input : List Char) : KeywordTrace.Result :=
  readEnv grammar [("ind", ind)] fuel ["False","ind"] input

/-- The trace reads the values of its arguments, whatever the scope spells. -/
theorem readEnv_values (grammar : Grammar) (env other : Params) (fuel : Nat) (args : List String)
    (input : List Char) (same : args.mapM (integer env) = args.mapM (integer other)) :
    readEnv grammar env fuel args input = readEnv grammar other fuel args input := by
  simp only [readEnv,KeywordTrace.bodyEnv,same]

end ArgumentTrace
