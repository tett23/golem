import ArgumentLoweringCorrespondence
import PosArgTrace
set_option autoImplicit false
namespace PosArgLoweringCorrespondence
open PegModel CstWrapper KeywordTrace

private theorem guard_shape (fuel : Nat) (read : Reader) (child : Expr)
    (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.expression Generated.pegGrammar fuel read (.notPred child) input = .ok (some (rest,fields))) :
    rest = input ∧ fields = [] := by
  cases fuel with
  | zero => simp [PosArgTrace.expression,recognizeEnv,Except.map] at hit
  | succ fuel =>
    simp only [PosArgTrace.expression,recognizeEnv] at hit
    cases raw : recognizeEnv Generated.pegGrammar [] fuel child input with
    | error reason =>
      cases flag : isLabelFailure reason <;> simp [raw,flag,Id.run,Except.map] at hit
      exact ⟨hit.1.symm,hit.2.symm⟩
    | ok answer => cases answer with
      | none =>
        have same : input = rest ∧ [] = fields := by simpa [raw,Id.run,Except.map] using hit
        exact ⟨same.1.symm,same.2.symm⟩
      | some value => simp [raw,Id.run,Except.map] at hit

private theorem strip_guard (fuel : Nat) (read : Reader) (child : Expr) (more : List Expr)
    (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.sequence Generated.pegGrammar fuel read (.notPred child::more) input = .ok (some (rest,fields))) :
    PosArgTrace.sequence Generated.pegGrammar fuel read more input = .ok (some (rest,fields)) := by
  simp only [PosArgTrace.sequence] at hit
  cases first : PosArgTrace.expression Generated.pegGrammar fuel read (.notPred child) input with
  | error reason => simp [first] at hit
  | ok answer => cases answer with
    | none => simp [first] at hit
    | some pair =>
      rcases pair with ⟨after,front⟩
      obtain ⟨same,empty⟩ := guard_shape fuel read child input after front first
      subst after
      subst front
      cases later : PosArgTrace.sequence Generated.pegGrammar fuel read more input with
      | error reason => simp [first,later] at hit
      | ok answer => cases answer with
        | none => simp [first,later] at hit
        | some pair => cases pair; simpa [first,later] using hit

private theorem single_ref (fuel : Nat) (read : Reader) (name : String) (args : List String)
    (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.sequence Generated.pegGrammar fuel read [.ref name args] input = .ok (some (rest,fields))) :
    read name args input = .ok (some (rest,fields)) := by
  simp only [PosArgTrace.sequence,PosArgTrace.expression] at hit
  cases raw : read name args input with
  | error reason => simp [raw] at hit
  | ok answer => cases answer with
    | none => simp [raw] at hit
    | some pair => cases pair; simpa [raw,PosArgTrace.sequence] using hit

private theorem child_success (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    ArgumentTrace.read Generated.pegGrammar (fuel-2) input = .ok (some (rest,fields)) := by
  unfold PosArgTrace.read at hit
  split at hit
  · simp at hit
  · rw [PosArgTrace.posarg_found] at hit
    let reader : Reader := fun name args source =>
      if name == "Argument" && args.isEmpty then ArgumentTrace.read Generated.pegGrammar (fuel-2) source
      else leaf Generated.pegGrammar (fuel-2) name args source
    change finish Generated.pegGrammar "PosArg" input
      (PosArgTrace.choices Generated.pegGrammar (fuel-2) reader PosArgTrace.branches input) = _ at hit
    simp only [finish,Except.map,Option.map,CstWrapper.wrap,PosArgTrace.posarg_inline,ite_true] at hit
    cases result : PosArgTrace.choices Generated.pegGrammar (fuel-2) reader PosArgTrace.branches input with
    | error reason => simp [result] at hit
    | ok answer => cases answer with
      | none => simp [result] at hit
      | some pair =>
        have parts : pair.fst = rest ∧ pair.snd = fields := by simpa [result] using hit
        have eq : pair = (rest,fields) := Prod.ext parts.1 parts.2
        subst pair
        change (match PosArgTrace.sequence Generated.pegGrammar (fuel-2) reader
          [PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noDoubleSplat,.ref "SplatArgument" []] input with
          | .ok none => PosArgTrace.choices Generated.pegGrammar (fuel-2) reader
            [[PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noSplat,.ref "Argument" []]] input
          | other => other) = _ at result
        cases first : PosArgTrace.sequence Generated.pegGrammar (fuel-2) reader
          [PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noDoubleSplat,.ref "SplatArgument" []] input with
        | error reason => simp [first] at result
        | ok answer => cases answer with
          | none =>
            simp only [first,PosArgTrace.choices] at result
            cases second : PosArgTrace.sequence Generated.pegGrammar (fuel-2) reader
              [PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noSplat,.ref "Argument" []] input with
            | error reason => simp [second] at result
            | ok answer => cases answer with
              | none => simp [second] at result
              | some pair =>
                have eq : pair = (rest,fields) := by simpa [second] using result
                subst pair
                have last := strip_guard _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ second))
                exact single_ref _ _ _ _ _ _ _ last
          | some pair =>
            have last := strip_guard _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ first))
            have leafHit := single_ref _ _ _ _ _ _ _ last
            change leaf Generated.pegGrammar (fuel-2) "SplatArgument" [] input = _ at leafHit
            unfold leaf at leafHit
            cases raw : recognizeEnv Generated.pegGrammar [] (fuel-2) (.ref "SplatArgument" []) input with
            | error reason => simp [raw] at leafHit
            | ok value => cases value <;> simp [raw,show Generated.pegGrammar.tokens.contains "SplatArgument" = false from by decide] at leafHit

theorem I1_capture_lower (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    ArgumentTrace.read Generated.pegGrammar (fuel-2) input = .ok (some (rest,fields)) ∧
    ((∃ chars, fields = [.node "Argument" [.token "Word" chars]] ∧
      ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.word chars)]))) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]] ∧
      ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote chars))])))) := by
  have child := child_success fuel input rest fields hit
  refine ⟨child,?_⟩
  have exactValue := ArgumentLoweringCorrespondence.I1_capture_lower (fuel-2) input rest fields child
  rw [child] at exactValue
  rw [hit]
  exact exactValue
end PosArgLoweringCorrespondence
#print axioms PosArgLoweringCorrespondence.I1_capture_lower
