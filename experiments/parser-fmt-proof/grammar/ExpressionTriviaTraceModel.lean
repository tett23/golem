import KeywordTrace
variable [PegModel.ParseEnv]
namespace ExpressionTriviaTrace
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

def appendFields (front : List Element) (result : Result) : Result :=
  result.map (Option.map fun (rest, fields) => (rest,front ++ fields))

def sequence (read : Expr → List Char → Result) : List Expr → List Char → Result
  | [], input => .ok (some (input,[]))
  | item::items, input =>
    match read item input with
    | .error reason => .error reason
    | .ok none => .ok none
    | .ok (some (rest,fields)) => appendFields fields (sequence read items rest)

def body (name : String) : Expr :=
  .choice (((Generated.pegGrammar.rules.find? (fun rule => rule.name == name)).getD default).alts.map Alt.items)

def readExpr : Nat → Expr → List Char → Result
  | 0, _, _ => .error "fuel exhausted"
  | fuel+1, expr, input =>
    match expr with
    | .ref name [] =>
      if name == "Ws" || name == "Comment" || name == "ProofComment" then
        CstWrapper.project Generated.pegGrammar name (fuel+1) input []
      else if name == "ES" || name == "ExprComment" then
        finish Generated.pegGrammar name input (readExpr fuel (body name) input)
      else .error "unsupported trivia reference"
    | .choice alts => foldChoice (fun items => sequence (readExpr fuel) items input) alts
    | .opt child =>
      match readExpr fuel child input with
      | .error reason => .error reason
      | .ok none => .ok (some (input,[]))
      | .ok hit => .ok hit
    | .star child =>
      match readExpr fuel child input with
      | .error reason => .error reason
      | .ok none => .ok (some (input,[]))
      | .ok (some (rest,fields)) =>
        if rest.length < input.length then appendFields fields (readExpr fuel (.star child) rest)
        else .error "zero-width repetition"
    | _ => .error "unsupported trivia expression"

def capture (fuel : Nat) (input : List Char) : Result := readExpr fuel (.ref "ES" []) input

inductive Supported : Expr → Prop
  | token (name : String) (allowed : name == "Ws" || name == "Comment" || name == "ProofComment") :
      Supported (.ref name [])
  | es : Supported (.ref "ES" [])
  | comment : Supported (.ref "ExprComment" [])
  | choices (alts : List (List Expr))
      (children : ∀ items ∈ alts, ∀ item ∈ items, Supported item) : Supported (.choice alts)
  | optional (child : Expr) (supported : Supported child) : Supported (.opt child)
  | repetition (child : Expr) (supported : Supported child) : Supported (.star child)
end ExpressionTriviaTrace
