import TokenLowering
variable [PegModel.ParseEnv]
namespace KeywordTrace
open PegModel CstWrapper
abbrev Result := Except String (Option (List Char × List Element))
abbrev Reader := String → List String → List Char → Result

def leaf (grammar : Grammar) (env : Params) (fuel : Nat) (name : String) (args : List String)
    (input : List Char) : Result :=
  match recognizeEnv grammar env fuel (.ref name args) input with
  | .error reason => .error reason
  | .ok none => .ok none
  | .ok (some rest) =>
    if grammar.tokens.contains name && !grammar.inline.contains name then
      .ok (some (rest,wrap grammar name input rest []))
    else .error "unmodeled non-token capture"

def sequence (read : Reader) : List Expr → List Char → Result
  | [],input => .ok (some (input,[]))
  | .ref name args::more,input =>
    match read name args input with
    | .error reason => .error reason
    | .ok none => .ok none
    | .ok (some (after,first)) =>
      match sequence read more after with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest,last)) => .ok (some (rest,first++last))
  | _::_,_ => .error "unmodeled non-reference expression"

def choices (read : Reader) : List (List Expr) → List Char → Result
  | [],_ => .ok none
  | items::more,input =>
    match sequence read items input with
    | .ok none => choices read more input
    | result => result

def finish (grammar : Grammar) (name : String) (input : List Char) (result : Result) : Result :=
  result.map (fun result => result.map fun (rest,children) => (rest,wrap grammar name input rest children))
def body (grammar : Grammar) (name : String) (read : Reader) (input : List Char) : Result :=
  match grammar.rules.find? (fun rule => rule.name == name) with
  | none => .error "missing trace rule"
  | some rule =>
    if rule.params.isEmpty && rule.templateParams.isEmpty then
      finish grammar name input (choices read (rule.alts.map (·.items)) input)
    else .error "unmodeled parameterized trace rule"

abbrev ReaderEnv := Params → String → List String → List Char → Result

def sequenceEnv (env : Params) (read : ReaderEnv) : List Expr → List Char → Result
  | [],input => .ok (some (input,[]))
  | .semanticPred expected cond::more,input =>
    match predicate env cond with
    | none => .error "opaque predicate"
    | some actual =>
      if actual == expected then sequenceEnv env read more input
      else .ok none
  | .ref name args::more,input =>
    match read env name args input with
    | .error reason => .error reason
    | .ok none => .ok none
    | .ok (some (after,first)) =>
      match sequenceEnv env read more after with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest,last)) => .ok (some (rest,first++last))
  | _::_,_ => .error "unmodeled non-reference expression"

def choicesEnv (env : Params) (read : ReaderEnv) : List (List Expr) → List Char → Result
  | [],_ => .ok none
  | items::more,input =>
    match sequenceEnv env read items input with
    | .ok none => choicesEnv env read more input
    | result => result

def bodyEnv (grammar : Grammar) (env : Params) (name : String) (args : List String)
    (read : ReaderEnv) (input : List Char) : Result :=
  match grammar.rules.find? (fun rule => rule.name == name) with
  | none => .error "missing trace rule"
  | some rule =>
    if rule.templateParams.isEmpty then
      match args.mapM (integer env) with
      | none => .error "opaque trace argument"
      | some values =>
        if values.length == rule.params.length then
          finish grammar name input (choicesEnv (rule.params.zip values) read (rule.alts.map (·.items)) input)
        else .error "trace argument count"
    else .error "unmodeled parameterized trace rule"

def valueEnv (grammar : Grammar) (env : Params) (fuel : Nat) (args : List String)
    (input : List Char) : Result :=
  if fuel < 2 then .error "fuel"
  else bodyEnv grammar env "ArgValue" args (fun scope => leaf grammar scope (fuel-2)) input

def value (grammar : Grammar) (ind fuel : Nat) (input : List Char) : Result :=
  valueEnv grammar [("ind", ind)] fuel ["True","ind"] input

def keyword (grammar : Grammar) (ind fuel : Nat) (input : List Char) : Result :=
  if fuel < 2 then .error "fuel"
  else bodyEnv grammar [("ind", ind)] "KeywordArgument" ["ind"]
    (fun scope name args source =>
      if name == "ArgValue" then valueEnv grammar scope (fuel-2) args source
      else leaf grammar scope (fuel-2) name args source) input

end KeywordTrace
