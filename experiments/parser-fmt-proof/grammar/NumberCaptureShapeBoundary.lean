import NumberCaptureShape
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
set_option autoImplicit false
example (fuel : Nat) (input rest : List Char) (children fields : List Element)
    (hit : project Generated.pegGrammar "Number" fuel input children = .ok (some (rest,fields))) :
    fields = [Element.token "Number" (consumed input rest)] ∧ consumed input rest ≠ [] :=
  NumberCaptureShape.I1_capture_nonempty fuel input rest children fields hit
example : [Element.token "Number" "0.10e-2".toList] = [Element.token "Number" (consumed "0.10e-2]".toList [']'])] ∧
    consumed "0.10e-2]".toList [']'] ≠ [] :=
  NumberCaptureShape.I1_capture_nonempty 100 "0.10e-2]".toList [']'] [] _ (by rfl)
example : [Element.token "Number" "12".toList] = [Element.token "Number" (consumed "12e+]".toList "e+]".toList)] ∧
    consumed "12e+]".toList "e+]".toList ≠ [] :=
  NumberCaptureShape.I1_capture_nonempty 100 "12e+]".toList "e+]".toList [] _ (by rfl)
