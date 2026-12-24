import ArgumentTrace
variable [PegModel.ParseEnv]
namespace CaptureSoundness
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

def Compatible : Result → ParseResult → Prop
  | .error _,_ => True
  | .ok value,raw => raw = .ok (value.map Prod.fst)

theorem leaf_compatible (grammar : Grammar) (fuel : Nat) (name : String)
    (args : List String) (input : List Char) :
    Compatible (leaf grammar fuel name args input) (recognizeEnv grammar [] fuel (.ref name args) input) := by
  unfold leaf
  cases recognizeEnv grammar [] fuel (.ref name args) input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rfl
    | some rest =>
      simp only
      split <;> first | rfl | trivial

private theorem finish_compatible (grammar : Grammar) (name : String) (input : List Char)
    (result : Result) (raw : ParseResult) (good : Compatible result raw) :
    Compatible (finish grammar name input result) raw := by
  cases result with
  | error _ => trivial
  | ok answer => cases answer <;> exact good

private theorem single_compatible (read : Reader) (name : String) (args : List String)
    (input : List Char) (raw : ParseResult) (good : Compatible (read name args input) raw) :
    Compatible (KeywordTrace.sequence read [.ref name args] input) raw := by
  simp only [KeywordTrace.sequence]
  cases hit : read name args input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rw [hit] at good; exact good
    | some pair => rw [hit] at good; exact good

private theorem keep (step : Option (List Char) → List Expr → ParseResult)
    (alts : List (List Expr)) (rest : List Char)
    (fixed : ∀ item, step (some rest) item = .ok (some rest)) :
    alts.foldlM step (some rest) = .ok (some rest) := by
  induction alts with
  | nil => rfl
  | cons item alts ih => simpa [List.foldlM,fixed,bind,Except.bind] using ih

private theorem choice_cons (raw : List Expr → ParseResult) (items : List Expr) (alts : List (List Expr)) :
    runChoices raw (items::alts) = match raw items with
      | .ok none => runChoices raw alts
      | result => result := by
  unfold runChoices foldChoice
  simp only [List.foldlM]
  cases hit : raw items with
  | error reason => rfl
  | ok answer => cases answer with
    | none => rfl
    | some rest =>
      simp only [bind,Except.bind]
      apply keep
      intro item
      rfl

private theorem choices_compatible (read : Reader) (raw : List Expr → ParseResult)
    (alts : List (List Expr)) (input : List Char)
    (good : ∀ items ∈ alts, Compatible (KeywordTrace.sequence read items input) (raw items)) :
    Compatible (choices read alts input) (runChoices raw alts) := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    have first := good items (by simp)
    simp only [choices,choice_cons]
    cases hit : KeywordTrace.sequence read items input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change raw items = .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => exact ih (fun items member => good items (by simp [member]))
      | some pair => rfl

private theorem singleEnv_compatible (env : Params) (read : ReaderEnv) (name : String) (args : List String)
    (input : List Char) (raw : ParseResult) (good : Compatible (read env name args input) raw) :
    Compatible (KeywordTrace.sequenceEnv env read [.ref name args] input) raw := by
  simp only [KeywordTrace.sequenceEnv]
  cases hit : read env name args input with
  | error _ => trivial
  | ok answer => cases answer with
    | none => rw [hit] at good; exact good
    | some pair => rw [hit] at good; exact good

private theorem choicesEnv_compatible (env : Params) (read : ReaderEnv) (raw : List Expr → ParseResult)
    (alts : List (List Expr)) (input : List Char)
    (good : ∀ items ∈ alts, Compatible (KeywordTrace.sequenceEnv env read items input) (raw items)) :
    Compatible (choicesEnv env read alts input) (runChoices raw alts) := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    have first := good items (by simp)
    simp only [choicesEnv,choice_cons]
    cases hit : KeywordTrace.sequenceEnv env read items input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change raw items = .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => exact ih (fun items member => good items (by simp [member]))
      | some pair => rfl

private theorem raw_single (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (name : String) (args : List String) (input : List Char) :
    runSequence parse bound env [.ref name args] input = parse env (.ref name args) input := by
  unfold runSequence
  simp only [List.foldlM]
  cases parse env (.ref name args) input with
  | error _ => rfl
  | ok answer => cases answer <;> rfl

private theorem recognizeEnv_ref_args_indep (env : Params) (fuel : Nat)
    (name : String) (args : List String) (input : List Char)
    (indep : args.mapM (integer env) = args.mapM (integer [])) :
    recognizeEnv Generated.pegGrammar env fuel (.ref name args) input =
      recognizeEnv Generated.pegGrammar [] fuel (.ref name args) input := by
  cases fuel with
  | zero => rfl
  | succ f =>
    unfold recognizeEnv
    dsimp only
    cases Generated.pegGrammar.rules.find? (fun r => r.name == name) with
    | none => rfl
    | some rule =>
      dsimp only
      split
      · rfl
      · split
        · rfl
        · rw [indep]

theorem valueEnv_compatible (fuel : Nat) (allowSymbol : String) (val : Nat)
    (bound : integer [] allowSymbol = some val) (input : List Char) :
    Compatible (valueEnv Generated.pegGrammar fuel [allowSymbol] input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "ArgValue" [allowSymbol]) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold valueEnv
      rw [if_neg (by omega)]
      unfold bodyEnv
      rw [QuotedArgumentRules.value_found]
      have hmap : List.mapM (integer []) [allowSymbol] = some [val] := by
        simp [List.mapM, List.mapM.loop, bound]
      have htpl : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).templateParams = [] := by rfl
      have hpar : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).params = ["allowSymbol"] := by rfl
      have halts : (QuotedArgumentRules.valueLayout (QuotedArgumentRules.sourceRule "ArgValue")).alts.map (·.items) =
          QuotedArgumentRules.valueItems := by rfl
      rw [hmap]
      dsimp only
      rw [htpl, hpar, halts]
      dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
      rw [QuotedArgumentRules.value_ref _ [] allowSymbol val bound (fuel+1) _
        (QuotedArgumentRules.sourceRule "ArgValue") QuotedArgumentRules.value_found]
      cases fuel with
      | zero =>
        unfold recognizeEnv
        simp only [QuotedArgumentRules.valueItems, KeywordTrace.choicesEnv, KeywordTrace.sequenceEnv,
          leaf, recognizeEnv, runChoices, foldChoice, runSequence, List.foldlM, Except.map]
        cases hp : predicate [("allowSymbol", val)] " allowSymbol " with
        | none => simp [hp]; trivial
        | some actual =>
          cases actual <;> simp [hp, KeywordTrace.finish, Except.map] <;> trivial
      | succ fuel =>
        unfold recognizeEnv
        change Compatible (finish Generated.pegGrammar "ArgValue" input
            (choicesEnv [("allowSymbol", val)] (fun _ => leaf Generated.pegGrammar (fuel+1))
              QuotedArgumentRules.valueItems input))
          (runChoices (fun items => runSequence
            (fun scope item source => recognizeEnv Generated.pegGrammar scope (fuel+1) item source)
            _ [("allowSymbol", val)] items input) QuotedArgumentRules.valueItems)
        apply finish_compatible
        apply choicesEnv_compatible
        intro items member
        simp only [QuotedArgumentRules.valueItems,List.mem_cons,List.not_mem_nil,or_false] at member
        rcases member with rfl | rfl | rfl | rfl | rfl | rfl
        · simp only [KeywordTrace.sequenceEnv, runSequence, List.foldlM]
          cases hp : predicate [("allowSymbol", val)] " allowSymbol " with
          | none => simp [hp]; trivial
          | some actual =>
            have hsem : recognizeEnv Generated.pegGrammar [("allowSymbol", val)] (fuel+1)
                (.semanticPred true " allowSymbol ") input =
                if actual == true then .ok (some input) else .ok none := by
              unfold recognizeEnv
              dsimp only
              rw [hp]
              cases actual <;> rfl
            cases actual with
            | false => simp [hp, hsem]; rfl
            | true =>
              simp only [hp, ite_true, hsem, beq_self_eq_true]
              dsimp only [bind, Pure.pure, Except.pure, Except.bind, Except.map]
              have hSym := leaf_compatible Generated.pegGrammar (fuel+1) "SymbolLit" [] input
              rw [← recognizeEnv_ref_args_indep [("allowSymbol", val)] (fuel+1) "SymbolLit" [] input rfl] at hSym
              cases hSym0 : recognizeEnv Generated.pegGrammar [("allowSymbol", val)] (fuel+1) (.ref "SymbolLit" []) input with
              | error _ =>
                simp only [hSym0] at hSym ⊢
                cases hL : leaf Generated.pegGrammar (fuel+1) "SymbolLit" [] input with
                | error _ => simp only [KeywordTrace.sequenceEnv, hL]; trivial
                | ok opt => rw [hL] at hSym; cases opt <;> contradiction
              | ok opt =>
                cases opt with
                | none =>
                  simp only [hSym0, KeywordTrace.sequenceEnv] at hSym ⊢
                  cases hL : leaf Generated.pegGrammar (fuel+1) "SymbolLit" [] input with
                  | error _ => simp only [hL]; trivial
                  | ok optL => rw [hL] at hSym; cases optL <;> simp_all
                | some rest =>
                  simp only [hSym0, KeywordTrace.sequenceEnv] at hSym ⊢
                  cases hL : leaf Generated.pegGrammar (fuel+1) "SymbolLit" [] input with
                  | error _ => simp only [hL]; trivial
                  | ok optL =>
                    rw [hL] at hSym
                    cases optL with
                    | none => unfold Compatible at hSym; simp at hSym
                    | some pair => simp_all
        · rw [raw_single, recognizeEnv_ref_args_indep [("allowSymbol", val)] _ "StringLit" [] _ rfl]
          exact singleEnv_compatible _ (fun _ => leaf Generated.pegGrammar (fuel+1)) _ _ _ _ (leaf_compatible _ _ _ _ _)
        · rw [raw_single, recognizeEnv_ref_args_indep [("allowSymbol", val)] _ "ExprCtx" [] _ rfl]
          exact singleEnv_compatible _ (fun _ => leaf Generated.pegGrammar (fuel+1)) _ _ _ _ (leaf_compatible _ _ _ _ _)
        · rw [raw_single, recognizeEnv_ref_args_indep [("allowSymbol", val)] _ "ReservedBracket" [] _ rfl]
          exact singleEnv_compatible _ (fun _ => leaf Generated.pegGrammar (fuel+1)) _ _ _ _ (leaf_compatible _ _ _ _ _)
        · rw [raw_single, recognizeEnv_ref_args_indep [("allowSymbol", val)] _ "InlineCommand" ["0"] _ rfl]
          exact singleEnv_compatible _ (fun _ => leaf Generated.pegGrammar (fuel+1)) _ _ _ _ (leaf_compatible _ _ _ _ _)
        · rw [raw_single, recognizeEnv_ref_args_indep [("allowSymbol", val)] _ "Word" [] _ rfl]
          exact singleEnv_compatible _ (fun _ => leaf Generated.pegGrammar (fuel+1)) _ _ _ _ (leaf_compatible _ _ _ _ _)

theorem value_compatible (fuel : Nat) (input : List Char) :
    Compatible (value Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "ArgValue" ["True"]) input) :=
  valueEnv_compatible fuel "True" 1 rfl input

private theorem argument_ref (fuel : Nat) (allowSymbol : String) (val : Nat)
    (bound : integer [] allowSymbol = some val) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "Argument" [allowSymbol]) input =
      recognizeEnv Generated.pegGrammar [("allowSymbol", val)] fuel
        (.choice [[.ref "ArgValue" ["allowSymbol"]]]) input := by
  have hmap : List.mapM (integer []) [allowSymbol] = some [val] := by
    simp [List.mapM, List.mapM.loop, bound]
  conv => lhs; unfold recognizeEnv; dsimp only; rw [ArgumentTrace.argument_found]
  simp only [hmap]; rfl

theorem argumentEnv_compatible (fuel : Nat) (allowSymbol : String) (b : Bool)
    (bound : integer [] allowSymbol = some (if b then 1 else 0)) (input : List Char) :
    Compatible (ArgumentTrace.read Generated.pegGrammar fuel input [allowSymbol])
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "Argument" [allowSymbol]) input) := by
  let val := if b then 1 else 0
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold ArgumentTrace.read
      rw [if_neg (by omega)]
      unfold bodyEnv
      obtain ⟨argRule, hfound, htpl, hpar, halts⟩ :
          ∃ r, Generated.pegGrammar.rules.find? (fun r => r.name == "Argument") = some r ∧
            r.templateParams = [] ∧ r.params = ["allowSymbol"] ∧
            r.alts.map (·.items) = [[.ref "ArgValue" ["allowSymbol"]]] := ⟨_, rfl, rfl, rfl, rfl⟩
      have hmap : List.mapM (integer []) [allowSymbol] = some [val] := by
        simp [List.mapM, List.mapM.loop, bound]
      rw [hfound]
      dsimp only
      rw [htpl, hpar, halts, hmap]
      dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
      have hInt : integer [("allowSymbol", val)] "allowSymbol" = some val := rfl
      have hmap2 : List.mapM (integer [("allowSymbol", val)]) ["allowSymbol"] = some [val] := rfl
      rw [argument_ref (fuel+1) allowSymbol val bound input]
      unfold recognizeEnv
      dsimp only [Nat.add, Id.run, pure, Except.pure]
      apply finish_compatible
      apply choicesEnv_compatible
      intro items member
      have eq : items = [.ref "ArgValue" ["allowSymbol"]] := by simpa using member
      rw [eq, raw_single]
      simp only [KeywordTrace.sequenceEnv, hmap2, List.map]
      have hb2 : integer [] (if val = 0 then "False" else "True") = some val := by
        dsimp only [val]; cases b <;> rfl
      have hvc := valueEnv_compatible fuel (if val = 0 then "False" else "True") val hb2 input
      have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", val)] fuel (.ref "ArgValue" ["allowSymbol"]) input =
          recognizeEnv Generated.pegGrammar [] fuel (.ref "ArgValue" [if val = 0 then "False" else "True"]) input := by
        cases fuel with
        | zero => rfl
        | succ f =>
          rw [QuotedArgumentRules.value_ref _ [("allowSymbol", val)] "allowSymbol" val hInt f input
            (QuotedArgumentRules.sourceRule "ArgValue") QuotedArgumentRules.value_found]
          rw [QuotedArgumentRules.value_ref _ [] (if val = 0 then "False" else "True") val hb2 f input
            (QuotedArgumentRules.sourceRule "ArgValue") QuotedArgumentRules.value_found]
      rw [hEq]
      simp only [show Nat.succ (Nat.succ fuel) - 2 = fuel by omega, beq_self_eq_true, ite_true, beq_iff_eq]
      cases hV : valueEnv Generated.pegGrammar fuel [if val = 0 then "False" else "True"] input with
      | error _ => simp only [hV]; trivial
      | ok ans =>
        rw [hV] at hvc
        cases ans with
        | none => exact hvc
        | some pair => simpa using hvc

theorem argument_compatible (fuel : Nat) (input : List Char) :
    Compatible (ArgumentTrace.read Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "Argument" ["False"]) input) :=
  argumentEnv_compatible fuel "False" false rfl input

theorem I1_argument (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : ArgumentTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "Argument" ["False"]) input = .ok (some rest) := by
  have all := argument_compatible fuel input
  rw [hit] at all
  exact all
#print axioms I1_argument
end CaptureSoundness
