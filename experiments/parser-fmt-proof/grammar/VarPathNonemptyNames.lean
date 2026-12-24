import VarPathTraceModel
import ExprIdentLoweringShape
variable [PegModel.ParseEnv]
namespace VarPathNonemptyNames
open PegModel CstWrapper KeywordTrace VarPathTrace
set_option autoImplicit false

private theorem one_choice (parse : List Expr → Result) (items : List Expr) :
    foldChoice parse [items] = parse items := by
  simp only [foldChoice,List.foldlM]
  cases parse items <;> rfl

private theorem ident_sequence (fuel : Nat) (items : List Expr) (input rest : List Char)
    (fields : List Element)
    (hit : VarPathTrace.sequence (readExpr fuel) (.ref "ExprIdent" [] :: items) input = .ok (some (rest,fields))) :
    ∃ chars tail, fields = .token "ExprIdent" chars :: tail := by
  cases fuel with
  | zero => simp [VarPathTrace.sequence,readExpr] at hit
  | succ fuel =>
    have ref : readExpr (fuel+1) (.ref "ExprIdent" []) input = ExprIdentTrace.capture (fuel+1) input := rfl
    simp only [VarPathTrace.sequence,ref] at hit
    cases leaf : ExprIdentTrace.capture (fuel+1) input with
    | error reason => simp [leaf] at hit
    | ok answer => cases answer with
      | none => simp [leaf] at hit
      | some pair =>
        rcases pair with ⟨after,front⟩
        have first := ExprIdentLoweringShape.I1_capture_shape (fuel+1) input after front leaf
        simp only [leaf] at hit
        cases later : VarPathTrace.sequence (readExpr (fuel+1)) items after with
        | error reason => simp [appendFields,later,Except.map] at hit
        | ok answer => cases answer with
          | none => simp [appendFields,later,Except.map] at hit
          | some pair =>
            rcases pair with ⟨last,tail⟩
            have same : last = rest ∧ front ++ tail = fields := by
              simpa [appendFields,later,Except.map,Option.map] using hit
            exact ⟨consumed input after,tail,by rw [←same.2,first]; rfl⟩

private theorem body_head (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : readExpr fuel (.choice (rule.alts.map Alt.items)) input = .ok (some (rest,fields))) :
    ∃ chars tail, fields = .token "ExprIdent" chars :: tail := by
  cases fuel with
  | zero => simp [readExpr] at hit
  | succ fuel =>
    change foldChoice (fun items => VarPathTrace.sequence (readExpr fuel) items input)
      [[.notPred (.ref "Keyword" []),.ref "ExprIdent" [],
        .star (.choice [[.ref "ES" [],.ref "Dot" [],.ref "ES" [],.ref "ExprIdent" []]])]] = _ at hit
    rw [one_choice] at hit
    cases fuel with
    | zero => simp [VarPathTrace.sequence,readExpr] at hit
    | succ fuel =>
      have guard : readExpr (fuel+1) (.notPred (.ref "Keyword" [])) input =
          (recognizeEnv Generated.pegGrammar [] (fuel+1) (.notPred (.ref "Keyword" [])) input).map
            (Option.map fun rest => (rest,[])) := rfl
      simp only [VarPathTrace.sequence,guard] at hit
      cases raw : recognizeEnv Generated.pegGrammar [] (fuel+1) (.notPred (.ref "Keyword" [])) input with
      | error reason => simp [raw,Except.map] at hit
      | ok answer => cases answer with
        | none => simp [raw,Except.map] at hit
        | some after =>
          simp only [raw,Except.map,Option.map] at hit
          have dropEmpty (result : Result) : appendFields [] result = result := by
            cases result with
            | error reason => rfl
            | ok answer => cases answer <;> rfl
          rw [dropEmpty] at hit
          exact ident_sequence (fuel+1) [.star (.choice [[.ref "ES" [],.ref "Dot" [],.ref "ES" [],.ref "ExprIdent" []]])] after rest fields hit
theorem I1_capture_head (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    ∃ chars tail, fields = [.node "VarExpr" (.token "ExprIdent" chars :: tail)] := by
  cases fuel with
  | zero => simp [capture] at hit
  | succ fuel =>
    change finish Generated.pegGrammar "VarExpr" input
      (readExpr fuel (.choice (rule.alts.map Alt.items)) input) = _ at hit
    cases raw : readExpr fuel (.choice (rule.alts.map Alt.items)) input with
    | error reason => simp [finish,raw,Except.map] at hit
    | ok answer => cases answer with
      | none => simp [finish,raw,Except.map] at hit
      | some pair =>
        rcases pair with ⟨after,children⟩
        have same : after = rest ∧ wrap Generated.pegGrammar "VarExpr" input after children = fields := by
          simpa [finish,raw,Except.map,Option.map] using hit
        rcases body_head fuel input after children raw with ⟨chars,tail,head⟩
        refine ⟨chars,tail,?_⟩
        rw [←same.2,wrap_node _ _ _ _ _ (by decide) (by decide),head]

theorem I1_names_nonempty (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : capture fuel input = .ok (some (rest,fields))) :
    VarPathTrace.names fields ≠ [] := by
  rcases I1_capture_head fuel input rest fields hit with ⟨chars,tail,head⟩
  simp [head,VarPathTrace.names,ExprIdentTrace.lower,List.filterMap]
#print axioms I1_capture_head
#print axioms I1_names_nonempty

end VarPathNonemptyNames
