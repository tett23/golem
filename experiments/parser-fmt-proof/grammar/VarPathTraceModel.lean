import KeywordTrace
import ExprIdentTrace
import ExpressionTriviaTraceModel
variable [PegModel.ParseEnv]
namespace VarPathTrace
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

def readExpr : Nat → Expr → List Char → Result
  | 0, _, _ => .error "fuel exhausted"
  | fuel+1, expr, input =>
    match expr with
    | .ref name [] =>
      if name == "ES" then ExpressionTriviaTrace.capture (fuel+1) input
      else if name == "Dot" || name == "ExprIdent" then
        CstWrapper.project Generated.pegGrammar name (fuel+1) input []
      else .error "unsupported path reference"
    | .notPred child =>
      (recognizeEnv Generated.pegGrammar [] (fuel+1) (.notPred child) input).map
        (Option.map fun rest => (rest,[]))
    | .choice alts => foldChoice (fun items => sequence (readExpr fuel) items input) alts
    | .star child =>
      match readExpr fuel child input with
      | .error reason => .error reason
      | .ok none => .ok (some (input,[]))
      | .ok (some (rest,fields)) =>
        if rest.length < input.length then appendFields fields (readExpr fuel (.star child) rest)
        else .error "zero-width repetition"
    | _ => .error "unsupported path expression"

inductive Supported : Expr → Prop
  | reference (name : String) (allowed : name == "ES" || name == "Dot" || name == "ExprIdent") :
      Supported (.ref name [])
  | negative (child : Expr) : Supported (.notPred child)
  | choices (alts : List (List Expr))
      (children : ∀ items ∈ alts, ∀ item ∈ items, Supported item) : Supported (.choice alts)
  | repetition (child : Expr) (supported : Supported child) : Supported (.star child)

-- Capture retains expression trivia tokens; names selects identifier tokens only.
def rule : Rule :=
  (Generated.pegGrammar.rules.find? (fun rule => rule.name == "VarExpr")).getD default

def capture : Nat → List Char → Result
  | 0, _ => .error "fuel exhausted"
  | fuel+1, input =>
    finish Generated.pegGrammar "VarExpr" input
      (readExpr fuel (.choice (rule.alts.map Alt.items)) input)

def names (fields : List Element) : List (List Char) :=
  (fields.map fun field => match field with
    | .node "VarExpr" children => ExprIdentTrace.lower children
    | _ => []).join

def read (fuel : Nat) (input : List Char) : Except String (Option (List Char × List (List Char))) :=
  (capture fuel input).map (Option.map fun (rest,fields) => (rest,names fields))

end VarPathTrace
