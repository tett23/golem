import TokenLowering
namespace KeywordTrace
open PegModel CstWrapper
abbrev Result := Except String (Option (List Char × List Element))
abbrev Reader := String → List String → List Char → Result

def leaf (grammar : Grammar) (fuel : Nat) (name : String) (args : List String)
    (input : List Char) : Result :=
  match recognizeEnv grammar [] fuel (.ref name args) input with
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

def value (grammar : Grammar) (fuel : Nat) (input : List Char) : Result :=
  if fuel < 2 then .error "fuel"
  else body grammar "ArgValue" (leaf grammar (fuel-2)) input

def keyword (grammar : Grammar) (fuel : Nat) (input : List Char) : Result :=
  if fuel < 2 then .error "fuel"
  else body grammar "KeywordArgument"
    (fun name args source =>
      if name == "ArgValue" && args.isEmpty then value grammar (fuel-2) source
      else leaf grammar (fuel-2) name args source) input

end KeywordTrace
