import ArgumentTraceModel
import PosArgMetadata
variable [PegModel.ParseEnv]
namespace PosArgTrace
open PegModel CstWrapper

def expression (grammar : Grammar) (fuel : Nat) (read : KeywordTrace.Reader) :
    Expr → List Char → KeywordTrace.Result
  | .ref name args,input => read name args input
  | .notPred predicate,input =>
    (recognizeEnv grammar [] fuel (.notPred predicate) input).map
      (fun result => result.map fun rest => (rest,[]))
  | _,_ => .error "unmodeled guarded expression"

def sequence (grammar : Grammar) (fuel : Nat) (read : KeywordTrace.Reader) :
    List Expr → List Char → KeywordTrace.Result
  | [],input => .ok (some (input,[]))
  | item::more,input =>
    match expression grammar fuel read item input with
    | .error reason => .error reason
    | .ok none => .ok none
    | .ok (some (after,first)) =>
      match sequence grammar fuel read more after with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest,last)) => .ok (some (rest,first++last))

def choices (grammar : Grammar) (fuel : Nat) (read : KeywordTrace.Reader) :
    List (List Expr) → List Char → KeywordTrace.Result
  | [],_ => .ok none
  | items::more,input =>
    match sequence grammar fuel read items input with
    | .ok none => choices grammar fuel read more input
    | result => result

def expressionEnv (grammar : Grammar) (env : Params) (fuel : Nat) (read : KeywordTrace.ReaderEnv) :
    Expr → List Char → KeywordTrace.Result
  | .semanticPred expected cond,input =>
    match predicate env cond with
    | none => .error "opaque predicate"
    | some actual =>
      if actual == expected then .ok (some (input,[]))
      else .ok none
  | .ref name args,input => read env name args input
  | .andPred predicate,input =>
    (recognizeEnv grammar env fuel (.andPred predicate) input).map
      (fun result => result.map fun rest => (rest,[]))
  | .notPred predicate,input =>
    (recognizeEnv grammar env fuel (.notPred predicate) input).map
      (fun result => result.map fun rest => (rest,[]))
  | _,_ => .error "unmodeled guarded expression"

def sequenceEnv (grammar : Grammar) (env : Params) (fuel : Nat) (read : KeywordTrace.ReaderEnv) :
    List Expr → List Char → KeywordTrace.Result
  | [],input => .ok (some (input,[]))
  | item::more,input =>
    match expressionEnv grammar env fuel read item input with
    | .error reason => .error reason
    | .ok none => .ok none
    | .ok (some (after,first)) =>
      match sequenceEnv grammar env fuel read more after with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest,last)) => .ok (some (rest,first++last))

def choicesEnv (grammar : Grammar) (env : Params) (fuel : Nat) (read : KeywordTrace.ReaderEnv) :
    List (List Expr) → List Char → KeywordTrace.Result
  | [],_ => .ok none
  | items::more,input =>
    match sequenceEnv grammar env fuel read items input with
    | .ok none => choicesEnv grammar env fuel read more input
    | result => result

def read (grammar : Grammar) (fuel : Nat) (input : List Char) (args : List String := ["False"]) : KeywordTrace.Result :=
  if fuel < 2 then .error "fuel"
  else
    match grammar.rules.find? (fun rule => rule.name == "PosArg") with
    | none => .error "missing guarded trace rule"
    | some rule =>
      if rule.templateParams.isEmpty then
        match args.mapM (integer []) with
        | none => .error "opaque guarded trace argument"
        | some values =>
          if values.length == rule.params.length then
            let env := rule.params.zip values
            KeywordTrace.finish grammar "PosArg" input
              (choicesEnv grammar env (fuel-2)
                (fun childEnv name childArgs source =>
                  if name == "Argument" then
                    match childArgs.mapM (integer childEnv) with
                    | none => .error "opaque guarded trace argument"
                    | some childVals =>
                      ArgumentTrace.read grammar (fuel-2) source
                        (childVals.map (fun v => if v == 0 then "False" else "True"))
                  else if name == "Sp" then
                    match recognizeEnv grammar childEnv (fuel-2) (.ref "Sp" childArgs) source with
                    | .error reason => .error reason
                    | .ok none => .ok none
                    | .ok (some rest) =>
                      if rest == source then .ok (some (rest, []))
                      else .error "unmodeled non-token capture"
                  else KeywordTrace.leaf grammar (fuel-2) name childArgs source)
                (rule.alts.map (·.items)) input)
          else .error "guarded trace argument count"
      else .error "unmodeled parameterized guarded trace rule"
end PosArgTrace
