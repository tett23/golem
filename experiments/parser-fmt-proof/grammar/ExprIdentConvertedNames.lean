import ExprIdentLoweringShape
variable [PegModel.ParseEnv]
namespace ExprIdentConvertedNames
open CstWrapper
set_option autoImplicit false

-- Convert.kindForToken maps these three tags to KIdent; Lower.expr selects
-- direct KIdent token children. This projection does not model Haskell execution.
def names (fields : List Element) : List (List Char) :=
  fields.filterMap (fun field => match field with
    | .token name chars =>
      if name == "ExprIdent" || name == "Ident" || name == "SetIdent" then some chars else none
    | _ => none)

theorem I1_capture_names (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    names fields = [consumed input rest] := by
  rw [ExprIdentLoweringShape.I1_capture_shape fuel input rest fields hit]
  rfl

theorem I1_capture_lower (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ExprIdentTrace.capture fuel input = .ok (some (rest,fields))) :
    names fields = ExprIdentTrace.lower fields := by
  rw [ExprIdentLoweringShape.I1_capture_shape fuel input rest fields hit]
  rfl
end ExprIdentConvertedNames
#print axioms ExprIdentConvertedNames.I1_capture_names
#print axioms ExprIdentConvertedNames.I1_capture_lower
