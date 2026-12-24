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

private theorem sequence_compatible (read : Reader) (raw : Expr → List Char → ParseResult)
    (contract : ∀ name args input, Compatible (read name args input) (raw (.ref name args) input))
    (items : List Expr) (input : List Char) :
    Compatible (KeywordTrace.sequence read items input) (UnboundSequenceTotal.follow raw items input) := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    cases item <;> try trivial
    case ref name args =>
      have first := contract name args input
      simp only [KeywordTrace.sequence,UnboundSequenceTotal.follow]
      cases hit : read name args input with
      | error _ => trivial
      | ok answer =>
        rw [hit] at first
        change raw (.ref name args) input = .ok (answer.map Prod.fst) at first
        rw [first]
        cases answer with
        | none => rfl
        | some pair =>
          rcases pair with ⟨after,fields⟩
          have later := ih after
          simp only
          cases tailHit : KeywordTrace.sequence read items after with
          | error _ => trivial
          | ok tailAnswer =>
            rw [tailHit] at later
            cases tailAnswer <;> exact later

private theorem choice_follow_compatible (read : Reader) (raw : Expr → List Char → ParseResult)
    (contract : ∀ name args input, Compatible (read name args input) (raw (.ref name args) input))
    (alts : List (List Expr)) (input : List Char) :
    Compatible (choices read alts input)
      (runChoices (fun items => UnboundSequenceTotal.follow raw items input) alts) := by
  apply choices_compatible
  intro items _
  exact sequence_compatible read raw contract items input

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

private theorem choices_unbound (parse : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (alts : List (List Expr)) (input : List Char)
    (unbound : ∀ items ∈ alts, ∀ item ∈ items, ∀ name child, item ≠ .bind (some name) child) :
    runChoices (fun items => runSequence parse bound [] items input) alts =
      runChoices (fun items => UnboundSequenceTotal.follow (parse []) items input) alts :=
  choices_unbound_env parse bound [] alts input unbound

theorem keyword_compatible (fuel : Nat) (input : List Char) :
    Compatible (keyword Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "KeywordArgument" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold keyword
      rw [if_neg (by omega)]
      unfold bodyEnv
      rw [QuotedArgumentRules.keyword_found]
      have htpl : (QuotedArgumentRules.keywordLayout (QuotedArgumentRules.sourceRule "KeywordArgument")).templateParams = [] := by rfl
      have hpar : (QuotedArgumentRules.keywordLayout (QuotedArgumentRules.sourceRule "KeywordArgument")).params = [] := by rfl
      have halts : (QuotedArgumentRules.keywordLayout (QuotedArgumentRules.sourceRule "KeywordArgument")).alts.map (·.items) =
          [QuotedArgumentRules.keywordItems] := by rfl
      have hmap : List.mapM (integer []) [] = some ([] : List Nat) := by rfl
      dsimp only
      rw [htpl, hpar, halts, hmap]
      dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
      have hch : choicesEnv [] (fun _ name args source =>
          if name == "ArgValue" && args == ["True"] then value Generated.pegGrammar (Nat.succ (Nat.succ fuel) - 2) source
          else leaf Generated.pegGrammar (Nat.succ (Nat.succ fuel) - 2) name args source)
          [QuotedArgumentRules.keywordItems] input =
          choices (fun name args source =>
            if name == "ArgValue" && args == ["True"] then value Generated.pegGrammar fuel source
            else leaf Generated.pegGrammar fuel name args source)
            [QuotedArgumentRules.keywordItems] input := by rfl
      rw [hch]
      apply finish_compatible
      rw [QuotedArgumentRules.keyword_ref _ (fuel+1) _ _ QuotedArgumentRules.keyword_found]
      unfold recognizeEnv
      change Compatible (choices _ [QuotedArgumentRules.keywordItems] input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) [QuotedArgumentRules.keywordItems])
      rw [choices_unbound _ _ _ _ (by
        intro items member item memberItem name child
        have eq : items = QuotedArgumentRules.keywordItems := by simpa using member
        subst items
        simp only [QuotedArgumentRules.keywordItems,List.mem_cons,List.not_mem_nil,or_false] at memberItem
        rcases memberItem with rfl | rfl | rfl <;> intro h <;> cases h)]
      apply choice_follow_compatible
      intro name args source
      split
      · rename_i selected
        have both : name = "ArgValue" ∧ args = ["True"] := by
          simp only [Bool.and_eq_true, beq_iff_eq] at selected
          exact selected
        rcases both with ⟨rfl,rfl⟩
        exact value_compatible fuel source
      · exact leaf_compatible _ _ _ _ _

private def kwargItems : List (List Expr) :=
  [[.ref "KeywordArgument" []],[.andPred (.lit "**[" "'**['"),.ref "SplatArgument" []]]
private theorem kwarg_ref (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "KwArg" []) input =
      recognizeEnv Generated.pegGrammar [] fuel (.choice kwargItems) input := by rfl

theorem kwarg_compatible (fuel : Nat) (input : List Char) :
    Compatible (KwArgTrace.read Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "KwArg" []) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold KwArgTrace.read
      rw [if_neg (by omega)]
      unfold body
      change Compatible (finish Generated.pegGrammar "KwArg" input
        (choices _ kwargItems input)) _
      apply finish_compatible
      rw [kwarg_ref (fuel+1) input]
      unfold recognizeEnv
      change Compatible (choices _ kwargItems input)
        (runChoices (fun items => runSequence
          (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
          _ [] items input) kwargItems)
      rw [choices_unbound _ _ _ _ (by
        intro items member item memberItem name child
        simp only [kwargItems,List.mem_cons,List.not_mem_nil,or_false] at member
        rcases member with rfl | rfl <;>
          simp only [List.mem_cons,List.not_mem_nil,or_false] at memberItem
        · subst item; intro h; cases h
        · rcases memberItem with rfl | rfl <;> intro h <;> cases h)]
      apply choice_follow_compatible
      intro name args source
      split
      · rename_i selected
        have both : name = "KeywordArgument" ∧ args = [] := by cases args <;> simpa [List.isEmpty] using selected
        rcases both with ⟨rfl,rfl⟩
        exact keyword_compatible fuel source
      · exact leaf_compatible _ _ _ _ _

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

private theorem posarg_ref (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "PosArg" ["False"]) input =
      recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] fuel (.choice PosArgTrace.branches) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [PosArgTrace.posarg_found]

theorem posarg_compatible (fuel : Nat) (input : List Char) :
    Compatible (PosArgTrace.read Generated.pegGrammar fuel input)
      (recognizeEnv Generated.pegGrammar [] fuel (.ref "PosArg" ["False"]) input) := by
  cases fuel with
  | zero => trivial
  | succ fuel => cases fuel with
    | zero => trivial
    | succ fuel =>
      unfold PosArgTrace.read
      rw [if_neg (by omega),PosArgTrace.posarg_found]
      have htpl : (PosArgTrace.layout PosArgTrace.sourceRule).templateParams = [] := by rfl
      have hpar : (PosArgTrace.layout PosArgTrace.sourceRule).params = ["allowSymbol"] := by rfl
      have halts : (PosArgTrace.layout PosArgTrace.sourceRule).alts.map (·.items) = PosArgTrace.branches := by rfl
      have hmap : List.mapM (integer []) ["False"] = some [0] := by rfl
      dsimp only
      rw [htpl, hpar, halts, hmap]
      dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
      rw [posarg_ref (fuel+1) input]
      cases fuel with
      | zero =>
        simp only [PosArgTrace.branches, PosArgTrace.choicesEnv, PosArgTrace.sequenceEnv,
          PosArgTrace.expressionEnv, leaf, predicate, String.trim, boolAtom, finish]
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
        apply pos_choicesEnv [("allowSymbol", 0)] (fuel+1) (Nat.succ_pos _) _ PosArgTrace.branches
        intro items member name args source hmem
        have hArg : ∀ (a : String) (v : Bool),
            integer [("allowSymbol", 0)] a = some (if v then 1 else 0) →
            Compatible (ArgumentTrace.read Generated.pegGrammar (fuel+1) source [if v then "True" else "False"])
              (recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel+1) (.ref "Argument" [a]) source) := by
          intro a v ha
          have hvc := CaptureSoundness.argumentEnv_compatible (fuel+1) (if v then "True" else "False") v (by cases v <;> rfl) source
          have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel+1) (.ref "Argument" [a]) source =
              recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref "Argument" [if v then "True" else "False"]) source := by
            unfold recognizeEnv; dsimp only; rw [ArgumentTrace.argument_found]
            have hm1 : List.mapM (integer [("allowSymbol", 0)]) [a] = some [if v then 1 else 0] := by
              simp [List.mapM, List.mapM.loop, ha]
            have hm2 : List.mapM (integer []) [if v then "True" else "False"] = some [if v then 1 else 0] := by
              cases v <;> rfl
            dsimp only [List.length]; rw [hm1, hm2]
          rw [hEq]; exact hvc
        have hLeaf : ∀ (r : String),
            Compatible (leaf Generated.pegGrammar (fuel+1) r [] source)
              (recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel+1) (.ref r []) source) := by
          intro r
          have hL := leaf_compatible Generated.pegGrammar (fuel+1) r [] source
          have hIndep : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel+1) (.ref r []) source =
              recognizeEnv Generated.pegGrammar [] (fuel+1) (.ref r []) source := by
            unfold recognizeEnv; dsimp only
            cases Generated.pegGrammar.rules.find? (fun rule => rule.name == r) with
            | none => rfl
            | some rule => dsimp only; split <;> first | rfl | (split <;> rfl)
          rw [hIndep]; exact hL
        have hSpCompat :
            Compatible
              (match recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 1) (.ref "Sp" []) source with
                | .error reason => .error reason
                | .ok none => .ok none
                | .ok (some rest) => if rest == source then .ok (some (rest, [])) else .error "unmodeled non-token capture")
              (recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 1) (.ref "Sp" []) source) := by
          cases hsp : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 1) (.ref "Sp" []) source with
          | error _ => simp [Compatible]
          | ok v => cases v with
            | none => simp [Compatible]
            | some rest => by_cases heq : rest = source <;> simp [heq, Compatible]
        simp only [PosArgTrace.branches, List.mem_cons, List.not_mem_nil, or_false] at member
        rcases member with rfl | rfl | rfl <;>
          simp [PosArgTrace.noComment, PosArgTrace.noKeyword, PosArgTrace.noDoubleSplat, PosArgTrace.noSplat] at hmem
        · rcases hmem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
          · simpa using hLeaf "Ws"
          · simpa using hArg "True" true rfl
        · rcases hmem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
          · simpa using hSpCompat
          · simpa using hLeaf "SplatArgument"
        · rcases hmem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
          · simpa using hSpCompat
          · simpa using hArg "False" false rfl

theorem I1_keyword (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : keyword Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "KeywordArgument" []) input = .ok (some rest) := by
  have all := keyword_compatible fuel input
  rw [hit] at all
  exact all

theorem I1_kwarg (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : KwArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "KwArg" []) input = .ok (some rest) := by
  have all := kwarg_compatible fuel input
  rw [hit] at all
  exact all

theorem I1_posarg (fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : PosArgTrace.read Generated.pegGrammar fuel input = .ok (some (rest,fields))) :
    recognizeEnv Generated.pegGrammar [] fuel (.ref "PosArg" ["False"]) input = .ok (some rest) := by
  have all := posarg_compatible fuel input
  rw [hit] at all
  exact all
#print axioms I1_keyword
#print axioms I1_kwarg
#print axioms I1_posarg
end CaptureSoundnessExtended
