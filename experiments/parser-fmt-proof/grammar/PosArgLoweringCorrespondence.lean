import ArgumentLoweringCorrespondence
import PosArgTrace
variable [PegModel.ParseEnv]
set_option autoImplicit false
namespace PosArgLoweringCorrespondence
open PegModel CstWrapper KeywordTrace

private theorem guard_shape (env : Params) (fuel : Nat) (read : ReaderEnv) (child : Expr)
    (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.expressionEnv Generated.pegGrammar env fuel read (.notPred child) input = .ok (some (rest,fields))) :
    rest = input ∧ fields = [] := by
  cases fuel with
  | zero => simp [PosArgTrace.expressionEnv,recognizeEnv,Except.map] at hit
  | succ fuel =>
    simp only [PosArgTrace.expressionEnv,recognizeEnv] at hit
    cases raw : recognizeEnv Generated.pegGrammar env fuel child input with
    | error reason =>
      cases flag : isLabelFailure reason <;> simp [raw,flag,Id.run,Except.map] at hit
      exact ⟨hit.1.symm,hit.2.symm⟩
    | ok answer => cases answer with
      | none =>
        have same : input = rest ∧ [] = fields := by simpa [raw,Id.run,Except.map] using hit
        exact ⟨same.1.symm,same.2.symm⟩
      | some value => simp [raw,Id.run,Except.map] at hit

private theorem strip_guard (env : Params) (fuel : Nat) (read : ReaderEnv) (child : Expr) (more : List Expr)
    (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read (.notPred child::more) input = .ok (some (rest,fields))) :
    PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read more input = .ok (some (rest,fields)) := by
  simp only [PosArgTrace.sequenceEnv] at hit
  cases first : PosArgTrace.expressionEnv Generated.pegGrammar env fuel read (.notPred child) input with
  | error reason => simp [first] at hit
  | ok answer => cases answer with
    | none => simp [first] at hit
    | some pair =>
      rcases pair with ⟨after,front⟩
      obtain ⟨same,empty⟩ := guard_shape env fuel read child input after front first
      subst after
      subst front
      cases later : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read more input with
      | error reason => simp [first,later] at hit
      | ok answer => cases answer with
        | none => simp [first,later] at hit
        | some pair => cases pair; simpa [first,later] using hit

private theorem strip_sp (env : Params) (fuel : Nat) (read : ReaderEnv) (more : List Expr)
    (input rest : List Char) (fields : List Element)
    (hsp : ∀ r f, read env "Sp" [] input = .ok (some (r, f)) → r = input ∧ f = [])
    (hit : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read (.ref "Sp" []::more) input = .ok (some (rest,fields))) :
    PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read more input = .ok (some (rest,fields)) := by
  simp only [PosArgTrace.sequenceEnv, PosArgTrace.expressionEnv] at hit
  cases first : read env "Sp" [] input with
  | error reason => simp [first] at hit
  | ok answer => cases answer with
    | none => simp [first] at hit
    | some pair =>
      rcases pair with ⟨after,front⟩
      obtain ⟨same,empty⟩ := hsp after front first
      subst after
      subst front
      cases later : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read more input with
      | error reason => simp [first,later] at hit
      | ok answer => cases answer with
        | none => simp [first,later] at hit
        | some pair => cases pair; simpa [first,later] using hit

private theorem single_ref (env : Params) (fuel : Nat) (read : ReaderEnv) (name : String) (args : List String)
    (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read [.ref name args] input = .ok (some (rest,fields))) :
    read env name args input = .ok (some (rest,fields)) := by
  simp only [PosArgTrace.sequenceEnv,PosArgTrace.expressionEnv] at hit
  cases raw : read env name args input with
  | error reason => simp [raw] at hit
  | ok answer => cases answer with
    | none => simp [raw] at hit
    | some pair => cases pair; simpa [raw,PosArgTrace.sequenceEnv] using hit

private theorem child_success (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    ArgumentTrace.read Generated.pegGrammar ind (fuel-2) input = .ok (some (rest,fields)) := by
  unfold PosArgTrace.read at hit
  split at hit
  · simp at hit
  · rw [PosArgTrace.posarg_found] at hit
    have htpl : (PosArgTrace.layout PosArgTrace.sourceRule).templateParams = [] := by rfl
    have hpar : (PosArgTrace.layout PosArgTrace.sourceRule).params = ["allowSymbol","ind"] := by rfl
    have halts : (PosArgTrace.layout PosArgTrace.sourceRule).alts.map (·.items) = PosArgTrace.branches := by rfl
    have hmap : List.mapM (integer [("ind", ind)]) ["False","ind"] = some [0, ind] := by rfl
    dsimp only at hit
    rw [htpl, hpar, halts, hmap] at hit
    dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith] at hit
    let reader : ReaderEnv := fun childEnv name childArgs source =>
      if name == "Argument" then
        ArgumentTrace.readEnv Generated.pegGrammar childEnv (fuel-2) childArgs source
      else if name == "Sp" then
        match recognizeEnv Generated.pegGrammar childEnv (fuel-2) (.ref "Sp" childArgs) source with
        | .error reason => .error reason
        | .ok none => .ok none
        | .ok (some r) =>
          if r == source then .ok (some (r, []))
          else .error "unmodeled non-token capture"
      else leaf Generated.pegGrammar childEnv (fuel-2) name childArgs source
    have hsp : ∀ r f, reader [("allowSymbol", 0), ("ind", ind)] "Sp" [] input = .ok (some (r, f)) → r = input ∧ f = [] := by
      intro r f h
      dsimp [reader] at h
      rw [if_neg (by decide), if_pos (by decide)] at h
      cases hrec : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) (.ref "Sp" []) input with
      | error _ => simp [hrec] at h
      | ok v => cases v with
        | none => simp [hrec] at h
        | some r' =>
          simp only [hrec] at h
          by_cases heq : r' = input
          · simp only [heq, beq_self_eq_true, ite_true, Except.ok.injEq, Option.some.injEq, Prod.mk.injEq] at h
            exact ⟨heq ▸ h.1.symm, h.2.symm⟩
          · simp [heq] at h
    change finish Generated.pegGrammar "PosArg" input
      (PosArgTrace.choicesEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader PosArgTrace.branches input) = _ at hit
    simp only [finish,Except.map,Option.map,CstWrapper.wrap,PosArgTrace.posarg_inline,ite_true] at hit
    cases result : PosArgTrace.choicesEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader PosArgTrace.branches input with
    | error reason => simp [result] at hit
    | ok answer => cases answer with
      | none => simp [result] at hit
      | some pair =>
        have parts : pair.fst = rest ∧ pair.snd = fields := by simpa [result] using hit
        have eq : pair = (rest,fields) := Prod.ext parts.1 parts.2
        subst pair
        have hpred : predicate [("allowSymbol", 0), ("ind", ind)] " allowSymbol " = some false := by rfl
        have hbranch0 : PosArgTrace.sequenceEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader
            [.semanticPred true " allowSymbol ", .ref "Ws" [], .andPred (.ref "SymbolLit" []), .ref "Argument" ["True","ind"]] input =
            .ok none := by
          simp [PosArgTrace.sequenceEnv, PosArgTrace.expressionEnv, hpred]
        change (match PosArgTrace.sequenceEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader
            [.semanticPred true " allowSymbol ", .ref "Ws" [], .andPred (.ref "SymbolLit" []), .ref "Argument" ["True","ind"]] input with
          | .ok none => PosArgTrace.choicesEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader
            [[.ref "Sp" [],PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noDoubleSplat,.ref "SplatArgument" []],
             [.ref "Sp" [],PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noSplat,.ref "Argument" ["False","ind"]]] input
          | other => other) = _ at result
        rw [hbranch0] at result
        dsimp only at result
        cases first : PosArgTrace.sequenceEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader
          [.ref "Sp" [],PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noDoubleSplat,.ref "SplatArgument" []] input with
        | error reason => unfold PosArgTrace.choicesEnv at result; simp [first] at result
        | ok answer => cases answer with
          | none =>
            unfold PosArgTrace.choicesEnv at result
            rw [first] at result
            dsimp only at result
            unfold PosArgTrace.choicesEnv at result
            cases second : PosArgTrace.sequenceEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) reader
              [.ref "Sp" [],PosArgTrace.noComment,PosArgTrace.noKeyword,PosArgTrace.noSplat,.ref "Argument" ["False","ind"]] input with
            | error reason => simp [second] at result
            | ok answer => cases answer with
              | none => simp [second, PosArgTrace.choicesEnv] at result
              | some pair =>
                have eq : pair = (rest,fields) := by simpa [second] using result
                subst pair
                have last := strip_guard _ _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ _ (strip_sp _ _ _ _ _ _ _ hsp second)))
                have harg := single_ref _ _ _ _ _ _ _ _ last
                dsimp [reader] at harg
                rw [if_pos (by decide)] at harg
                rw [ArgumentTrace.readEnv_values _ _ [("ind", ind)] _ _ _ (by rfl)] at harg
                exact harg
          | some pair =>
            have last := strip_guard _ _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ _ (strip_guard _ _ _ _ _ _ _ _ (strip_sp _ _ _ _ _ _ _ hsp first)))
            have leafHit := single_ref _ _ _ _ _ _ _ _ last
            change leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) "SplatArgument" [] input = _ at leafHit
            unfold leaf at leafHit
            cases raw : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel-2) (.ref "SplatArgument" []) input with
            | error reason => simp [raw] at leafHit
            | ok value => cases value <;> simp [raw,show Generated.pegGrammar.tokens.contains "SplatArgument" = false from by decide] at leafHit

theorem I1_capture_lower (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    ArgumentTrace.read Generated.pegGrammar ind (fuel-2) input = .ok (some (rest,fields)) ∧
    ((∃ chars, fields = [.node "Argument" [.token "Word" chars]] ∧
      ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar ind fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.word chars)]))) ∨
    (∃ chars, fields = [.node "Argument" [.token "StringLit" chars]] ∧
      ArgumentTrace.lower (PosArgTrace.read Generated.pegGrammar ind fuel input) =
        .ok (some (rest,[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote chars))])))) := by
  have child := child_success ind fuel input rest fields hit
  refine ⟨child,?_⟩
  have exactValue := ArgumentLoweringCorrespondence.I1_capture_lower ind (fuel-2) input rest fields child
  rw [child] at exactValue
  rw [hit]
  exact exactValue
end PosArgLoweringCorrespondence
#print axioms PosArgLoweringCorrespondence.I1_capture_lower
