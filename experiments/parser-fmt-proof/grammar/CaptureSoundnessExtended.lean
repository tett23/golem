import CaptureSoundness
import KwArgTraceModel
import PosArgTrace
import UnboundSequenceTotal
variable [PegModel.ParseEnv]
namespace CaptureSoundnessExtended
open PegModel CstWrapper KeywordTrace CaptureSoundness
set_option autoImplicit false

private theorem finish_compatible (grammar : Grammar) (name : String) (input : List Char)
    (result : Result) (raw : ParseResult) (good : Compatible result raw) :
    Compatible (finish grammar name input result) raw := by
  cases result with
  | error _ => trivial
  | ok answer => cases answer <;> exact good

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

private theorem sequenceEnv_compatible (env : Params) (read : ReaderEnv) (raw : Expr → List Char → ParseResult)
    (contract : ∀ name args input, Compatible (read env name args input) (raw (.ref name args) input))
    (items : List Expr) (unguarded : ∀ expected cond, .semanticPred expected cond ∉ items) (input : List Char) :
    Compatible (KeywordTrace.sequenceEnv env read items input) (UnboundSequenceTotal.follow raw items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    cases item <;> try trivial
    case semanticPred expected cond => exact False.elim (unguarded expected cond (by simp))
    case ref name args =>
      have first := contract name args input
      simp only [KeywordTrace.sequenceEnv,UnboundSequenceTotal.follow]
      cases hit : read env name args input with
      | error _ => trivial
      | ok answer =>
        rw [hit] at first
        change raw (.ref name args) input = .ok (answer.map Prod.fst) at first
        rw [first]
        cases answer with
        | none => rfl
        | some pair =>
          rcases pair with ⟨after,fields⟩
          have later := ih (fun expected cond member => unguarded expected cond (by simp [member])) after
          simp only
          cases tailHit : KeywordTrace.sequenceEnv env read items after with
          | error _ => trivial
          | ok tailAnswer =>
            rw [tailHit] at later
            cases tailAnswer <;> exact later

private theorem choice_follow_compatible (env : Params) (read : ReaderEnv) (raw : Expr → List Char → ParseResult)
    (contract : ∀ name args input, Compatible (read env name args input) (raw (.ref name args) input))
    (alts : List (List Expr))
    (unguarded : ∀ items ∈ alts, ∀ expected cond, .semanticPred expected cond ∉ items) (input : List Char) :
    Compatible (choicesEnv env read alts input)
      (runChoices (fun items => UnboundSequenceTotal.follow raw items input) alts) := by
  apply choicesEnv_compatible
  intro items member
  exact sequenceEnv_compatible env read raw contract items (unguarded items member) input

private theorem choices_unbound_env (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (alts : List (List Expr)) (input : List Char)
    (unbound : ∀ items ∈ alts, ∀ item ∈ items, ∀ name child, item ≠ .bind (some name) child) :
    runChoices (fun items => runSequence parse bound env items input) alts =
      runChoices (fun items => UnboundSequenceTotal.follow (parse env) items input) alts := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    rw [choice_cons,choice_cons,UnboundSequenceTotal.sequence _ _ _ _ _ (unbound items (by simp))]
    cases UnboundSequenceTotal.follow (parse env) items input with
    | error _ => rfl
    | ok answer => cases answer with
      | some _ => rfl
      | none => exact ih (fun items member => unbound items (by simp [member]))

theorem keyword_compatible (ind fuel : Nat) (input : List Char) :
    Compatible (keyword Generated.pegGrammar ind fuel input)
      (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "KeywordArgument" ["ind"]) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold keyword
      rw [if_neg (by omega)]
      unfold bodyEnv
      rw [QuotedArgumentRules.keyword_found]
      change Compatible (finish Generated.pegGrammar "KeywordArgument" input
        (choicesEnv [("ind", ind)]
          (fun scope name args source =>
            if name == "ArgValue" then valueEnv Generated.pegGrammar scope fuel args source
            else leaf Generated.pegGrammar scope fuel name args source)
          [QuotedArgumentRules.keywordItems] input)) _
      apply finish_compatible
      rw [QuotedArgumentRules.keyword_ref _ ind (fuel+1) _ _ QuotedArgumentRules.keyword_found]
      unfold recognizeEnv
      change Compatible _
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [("ind", ind)] items input) [QuotedArgumentRules.keywordItems])
      rw [choices_unbound_env _ _ _ _ _ (by
        intro items member item memberItem name child
        have eq : items = QuotedArgumentRules.keywordItems := by simpa using member
        subst items
        simp only [QuotedArgumentRules.keywordItems,List.mem_cons,List.not_mem_nil,or_false] at memberItem
        rcases memberItem with rfl | rfl | rfl <;> intro h <;> cases h)]
      apply choice_follow_compatible
      · intro name args source
        dsimp only
        split
        · rename_i selected
          have named : name = "ArgValue" := by simpa using selected
          subst name
          exact valueEnv_compatible _ fuel args source
        · exact leaf_compatible _ _ _ _ _ _
      · intro items member expected cond guarded
        have eq : items = QuotedArgumentRules.keywordItems := by simpa using member
        subst items
        simp [QuotedArgumentRules.keywordItems] at guarded

private def kwargItems : List (List Expr) :=
  [[.ref "KeywordArgument" ["ind"]],[.andPred (.lit "**[" "'**['"),.ref "SplatArgument" []]]
private theorem kwarg_ref (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+1) (.ref "KwArg" ["ind"]) input =
      recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.choice kwargItems) input := by rfl

theorem kwarg_compatible (ind fuel : Nat) (input : List Char) :
    Compatible (KwArgTrace.read Generated.pegGrammar ind fuel input)
      (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "KwArg" ["ind"]) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold KwArgTrace.read
      rw [if_neg (by omega)]
      unfold bodyEnv
      change Compatible (finish Generated.pegGrammar "KwArg" input
        (choicesEnv [("ind", ind)]
          (fun scope name args source =>
            if name == "KeywordArgument" then
              match args.mapM (integer scope) with
              | some [inner] => keyword Generated.pegGrammar inner fuel source
              | _ => .error "opaque trace argument"
            else leaf Generated.pegGrammar scope fuel name args source)
          kwargItems input)) _
      apply finish_compatible
      rw [kwarg_ref ind (fuel+1) input]
      unfold recognizeEnv
      change Compatible _
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [("ind", ind)] items input) kwargItems)
      rw [choices_unbound_env _ _ _ _ _ (by
        intro items member item memberItem name child
        simp only [kwargItems,List.mem_cons,List.not_mem_nil,or_false] at member
        rcases member with rfl | rfl <;>
          simp only [List.mem_cons,List.not_mem_nil,or_false] at memberItem
        · subst item; intro h; cases h
        · rcases memberItem with rfl | rfl <;> intro h <;> cases h)]
      apply choice_follow_compatible
      · intro name args source
        dsimp only
        split
        · rename_i selected
          have named : name = "KeywordArgument" := by simpa using selected
          subst name
          cases bound : args.mapM (integer [("ind", ind)]) with
          | none => trivial
          | some values =>
            match values, bound with
            | [],_ => trivial
            | _::_::_,_ => trivial
            | [inner],bound =>
              rw [ref_values _ _ [("ind", inner)] args ["ind"] [inner] bound (by rfl)]
              exact keyword_compatible inner fuel source
        · exact leaf_compatible _ _ _ _ _ _
      · intro items member expected cond guarded
        simp only [kwargItems,List.mem_cons,List.not_mem_nil,or_false] at member
        rcases member with rfl | rfl <;> simp at guarded

private theorem expressionEnv_compatible (env : Params) (fuel : Nat) (pos : 0 < fuel) (read : ReaderEnv)
    (expr : Expr)
    (contract : ∀ name args, expr = .ref name args → ∀ input, Compatible (read env name args input)
      (recognizeEnv Generated.pegGrammar env fuel (.ref name args) input))
    (input : List Char) :
    Compatible (PosArgTrace.expressionEnv Generated.pegGrammar env fuel read expr input)
      (recognizeEnv Generated.pegGrammar env fuel expr input) := by
  cases expr <;> try trivial
  case ref name args => exact contract name args rfl input
  case andPred child =>
    simp only [PosArgTrace.expressionEnv]
    cases recognizeEnv Generated.pegGrammar env fuel (.andPred child) input with
    | error _ => trivial
    | ok answer => cases answer <;> rfl
  case notPred child =>
    simp only [PosArgTrace.expressionEnv]
    cases recognizeEnv Generated.pegGrammar env fuel (.notPred child) input with
    | error _ => trivial
    | ok answer => cases answer <;> rfl
  case semanticPred expected cond =>
    cases fuel with
    | zero => exact False.elim (Nat.lt_irrefl 0 pos)
    | succ f =>
      simp only [PosArgTrace.expressionEnv]
      cases hp : predicate env cond with
      | none => simp [hp]; trivial
      | some actual =>
        have hsem : recognizeEnv Generated.pegGrammar env (f + 1) (.semanticPred expected cond) input =
            if actual == expected then .ok (some input) else .ok none := by
          unfold recognizeEnv; dsimp only; rw [hp]; cases actual <;> cases expected <;> rfl
        simp [hp, hsem]
        cases actual <;> cases expected <;> rfl

private theorem pos_sequenceEnv (env : Params) (fuel : Nat) (pos : 0 < fuel) (read : ReaderEnv)
    (items : List Expr)
    (contract : ∀ name args input, .ref name args ∈ items → Compatible (read env name args input)
      (recognizeEnv Generated.pegGrammar env fuel (.ref name args) input))
    (input : List Char) :
    Compatible (PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read items input)
      (UnboundSequenceTotal.follow (recognizeEnv Generated.pegGrammar env fuel) items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have first := expressionEnv_compatible env fuel pos read item
      (fun name args heq s => contract name args s (by simp [heq])) input
    simp only [PosArgTrace.sequenceEnv,UnboundSequenceTotal.follow]
    cases hit : PosArgTrace.expressionEnv Generated.pegGrammar env fuel read item input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change recognizeEnv Generated.pegGrammar env fuel item input = .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => rfl
      | some pair =>
        rcases pair with ⟨after,fields⟩
        have later := ih (fun name args s hmem => contract name args s (by simp [hmem])) after
        simp only
        cases tailHit : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read items after with
        | error _ => trivial
        | ok tailAnswer => rw [tailHit] at later; cases tailAnswer <;> exact later

private theorem pos_choicesEnv (env : Params) (fuel : Nat) (pos : 0 < fuel) (read : ReaderEnv)
    (alts : List (List Expr))
    (contract : ∀ items ∈ alts, ∀ name args input, .ref name args ∈ items → Compatible (read env name args input)
      (recognizeEnv Generated.pegGrammar env fuel (.ref name args) input))
    (input : List Char) :
    Compatible (PosArgTrace.choicesEnv Generated.pegGrammar env fuel read alts input)
      (runChoices (fun items => UnboundSequenceTotal.follow
        (recognizeEnv Generated.pegGrammar env fuel) items input) alts) := by
  induction alts with
  | nil => rfl
  | cons items alts ih =>
    have first := pos_sequenceEnv env fuel pos read items (contract items (by simp)) input
    simp only [PosArgTrace.choicesEnv,choice_cons]
    cases hit : PosArgTrace.sequenceEnv Generated.pegGrammar env fuel read items input with
    | error _ => trivial
    | ok answer =>
      rw [hit] at first
      change UnboundSequenceTotal.follow (recognizeEnv Generated.pegGrammar env fuel) items input =
        .ok (answer.map Prod.fst) at first
      rw [first]
      cases answer with
      | none => exact ih (fun items member => contract items (by simp [member]))
      | some pair => rfl

private theorem posarg_ref (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+1) (.ref "PosArg" ["False","ind"]) input =
      recognizeEnv Generated.pegGrammar [("allowSymbol", 0),("ind", ind)] fuel (.choice PosArgTrace.branches) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [PosArgTrace.posarg_found]

theorem posarg_compatible (ind fuel : Nat) (input : List Char) :
    Compatible (PosArgTrace.read Generated.pegGrammar ind fuel input)
      (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "PosArg" ["False","ind"]) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold PosArgTrace.read
      rw [if_neg (by omega),PosArgTrace.posarg_found]
      have htpl : (PosArgTrace.layout PosArgTrace.sourceRule).templateParams = [] := by rfl
      have hpar : (PosArgTrace.layout PosArgTrace.sourceRule).params = ["allowSymbol","ind"] := by rfl
      have halts : (PosArgTrace.layout PosArgTrace.sourceRule).alts.map (·.items) = PosArgTrace.branches := by rfl
      have hmap : List.mapM (integer [("ind", ind)]) ["False","ind"] = some [0,ind] := by rfl
      dsimp only
      rw [htpl, hpar, halts, hmap]
      dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
      rw [posarg_ref ind (fuel+1) input]
      cases fuel with
      | zero =>
        have refused : predicate [("allowSymbol", 0),("ind", ind)] " allowSymbol " = some false := by rfl
        simp only [PosArgTrace.branches, PosArgTrace.choicesEnv, PosArgTrace.sequenceEnv,
          PosArgTrace.expressionEnv, refused, finish]
        change Compatible (Except.error "fuel exhausted") _
        trivial
      | succ fuel =>
        unfold recognizeEnv
        dsimp only [Nat.add, Id.run, pure, Except.pure]
        apply finish_compatible
        rw [choices_unbound_env _ _ _ _ _ (by
          intro items member item memberItem name child
          simp only [PosArgTrace.branches,List.mem_cons,List.not_mem_nil,or_false] at member
          rcases member with rfl | rfl | rfl <;>
            simp only [List.mem_cons,List.not_mem_nil,or_false] at memberItem <;>
            rcases memberItem with rfl | rfl | rfl | rfl | rfl <;>
            intro h <;> cases h)]
        apply pos_choicesEnv [("allowSymbol", 0),("ind", ind)] (fuel+1) (Nat.succ_pos _) _ PosArgTrace.branches
        intro items member name args source hmem
        have spaces :
            Compatible
              (match recognizeEnv Generated.pegGrammar [("allowSymbol", 0),("ind", ind)] (fuel + 1) (.ref "Sp" []) source with
                | .error reason => .error reason
                | .ok none => .ok none
                | .ok (some rest) => if rest == source then .ok (some (rest, [])) else .error "unmodeled non-token capture")
              (recognizeEnv Generated.pegGrammar [("allowSymbol", 0),("ind", ind)] (fuel + 1) (.ref "Sp" []) source) := by
          cases hsp : recognizeEnv Generated.pegGrammar [("allowSymbol", 0),("ind", ind)] (fuel + 1) (.ref "Sp" []) source with
          | error _ => simp [Compatible]
          | ok v => cases v with
            | none => simp [Compatible]
            | some rest => by_cases heq : rest = source <;> simp [heq, Compatible]
        simp only [PosArgTrace.branches, List.mem_cons, List.not_mem_nil, or_false] at member
        rcases member with rfl | rfl | rfl <;>
          simp [PosArgTrace.noComment, PosArgTrace.noKeyword, PosArgTrace.noDoubleSplat, PosArgTrace.noSplat] at hmem
        · rcases hmem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
          · exact leaf_compatible _ _ (fuel+1) "Ws" [] source
          · exact argumentEnv_compatible _ (fuel+1) _ source
        · rcases hmem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
          · exact spaces
          · exact leaf_compatible _ _ (fuel+1) "SplatArgument" [] source
        · rcases hmem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
          · exact spaces
          · exact argumentEnv_compatible _ (fuel+1) _ source

theorem I1_keyword (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : keyword Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "KeywordArgument" ["ind"]) input = .ok (some rest) := by
  have all := keyword_compatible ind fuel input
  rw [hit] at all
  exact all

theorem I1_kwarg (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : KwArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "KwArg" ["ind"]) input = .ok (some rest) := by
  have all := kwarg_compatible ind fuel input
  rw [hit] at all
  exact all

theorem I1_posarg (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] fuel (.ref "PosArg" ["False","ind"]) input = .ok (some rest) := by
  have all := posarg_compatible ind fuel input
  rw [hit] at all
  exact all
#print axioms I1_keyword
#print axioms I1_kwarg
#print axioms I1_posarg
end CaptureSoundnessExtended
