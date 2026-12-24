import CstWrapper
variable [PegModel.ParseEnv]
namespace ExprIdentTrace
set_option autoImplicit false

def capture (fuel : Nat) (input : List Char) :=
  CstWrapper.project Generated.pegGrammar "ExprIdent" fuel input []

def lower (fields : List CstWrapper.Element) : List (List Char) :=
  fields.filterMap (fun field => match field with
    | .token "ExprIdent" chars => some chars
    | _ => none)

def read (fuel : Nat) (input : List Char) :=
  (capture fuel input).map
    (fun result => result.map (fun (rest,fields) => (rest,lower fields)))
end ExprIdentTrace
