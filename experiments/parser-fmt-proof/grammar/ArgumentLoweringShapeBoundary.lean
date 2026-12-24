import ArgumentLoweringShape
import ArgumentLoweringCorrespondence
attribute [local instance] PegModel.undeclaredEnv
#check ArgumentLoweringShape.I1_capture_shape
#check ArgumentLoweringShape.I1_lower_singleton
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    (∃ chars, fields = [.node "Argument" [.token "Word" chars]]) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]]) :=
  ArgumentLoweringShape.I1_capture_shape fuel input rest fields hit
example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    ∃ value, ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar fuel input) =
      .ok (some (rest,[ArgumentTrace.Argument.positional value])) :=
  ArgumentLoweringShape.I1_lower_singleton fuel input rest fields hit
example : ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "cinder]".toList) =
    .ok (some ([']'],[.positional (.word "cinder".toList)])) := by rfl
example : ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "\"星\"]".toList) =
    .ok (some ([']'],[.positional (.string "星".toList)])) := by rfl
example : ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "\"a\\\"b\"]".toList) =
    .ok (some ([']'],[.positional (.string "a\"b".toList)])) := by rfl
example : ArgumentTrace.read Generated.pegGrammar 100 "[=1 + 2]]".toList =
    .error "unmodeled non-token capture" := by rfl

example (fuel : Nat) (input rest : List Char) (fields : List CstWrapper.Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    (∃ chars, fields = [.node "Argument" [.token "Word" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.word chars)]))) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote chars))]))) :=
  ArgumentLoweringCorrespondence.I1_capture_lower fuel input rest fields hit

example :
    (∃ chars, ([.node "Argument" [.token "Word" "cinder".toList]] : List CstWrapper.Element) =
      [.node "Argument" [.token "Word" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "cinder]".toList) =
        .ok (some ([']'],[ArgumentTrace.Argument.positional (.word chars)]))) ∨
    (∃ chars, ([.node "Argument" [.token "Word" "cinder".toList]] : List CstWrapper.Element) =
      [.node "Argument" [.token "StringLit" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "cinder]".toList) =
        .ok (some ([']'],[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote chars))]))) :=
  ArgumentLoweringCorrespondence.I1_capture_lower 100 _ _ _ (by rfl)

example :
    (∃ chars, ([.node "Argument" [.token "StringLit" "\"星\"".toList]] : List CstWrapper.Element) =
      [.node "Argument" [.token "Word" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "\"星\"]".toList) =
        .ok (some ([']'],[ArgumentTrace.Argument.positional (.word chars)]))) ∨
    (∃ chars, ([.node "Argument" [.token "StringLit" "\"星\"".toList]] : List CstWrapper.Element) =
      [.node "Argument" [.token "StringLit" chars]] ∧
      ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 100 "\"星\"]".toList) =
        .ok (some ([']'],[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote chars))]))) :=
  ArgumentLoweringCorrespondence.I1_capture_lower 100 _ _ _ (by rfl)
