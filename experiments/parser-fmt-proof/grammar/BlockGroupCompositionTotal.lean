import CachedPayloadCoherence
import LastBoolGuardTotal
import UnboundSequenceTotal
variable [PegModel.ParseEnv]
namespace BlockGroupCompositionTotal
open PegModel

private def bodySeen : Expr := .semanticPred true " or (take 1 (reverse cs)) "
private def noFence : Expr := .notPred (.choice [[.ref "Ind" ["ind"], .ref "DivLine" []]])

private def bodyAlternatives : List (List Expr) :=
  [[bodySeen], [.ref "GroupBody" ["ind"]], [noFence]]

def finish (ind fuel : Nat) (rest : List Char) (flag : Bool) : ParseResult :=
  if flag then .ok (some rest)
  else match recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+2) (.ref "GroupBody" ["ind"]) rest with
    | .ok none => recognizeEnv Generated.pegGrammar [("cs",0),("ind",ind)] (fuel+2) noFence rest
    | result => result

private theorem finish_choice (ind fuel : Nat) (rest : List Char) (flag : Bool) :
    recognizeEnv Generated.pegGrammar [("cs",if flag then 1 else 0),("ind",ind)] (fuel+3)
      (.choice bodyAlternatives) rest = finish ind fuel rest flag := by
  let env : Params := [("cs",if flag then 1 else 0),("ind",ind)]
  have seen : recognizeEnv Generated.pegGrammar env (fuel+2) bodySeen rest =
      .ok (if flag then some rest else none) := by cases flag <;> rfl
  have body : recognizeEnv Generated.pegGrammar env (fuel+2) (.ref "GroupBody" ["ind"]) rest =
      recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+2) (.ref "GroupBody" ["ind"]) rest := by rfl
  change runChoices (fun xs => runSequence
    (fun scope item input => recognizeEnv Generated.pegGrammar scope (fuel+2) item input)
    _ env xs rest) bodyAlternatives = _
  simp only [bodyAlternatives, runChoices, foldChoice, List.foldlM, bind_pure]
  rw [UnboundSequenceTotal.sequence _ _ _ [bodySeen] _ (by simp [bodySeen]),
      UnboundSequenceTotal.sequence _ _ _ [.ref "GroupBody" ["ind"]] _ (by simp),
      UnboundSequenceTotal.sequence _ _ _ [noFence] _ (by simp [noFence])]
  simp only [UnboundSequenceTotal.follow, seen, body]
  cases flag
  · cases result : recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+2) (.ref "GroupBody" ["ind"]) rest with
    | error reason => simp [finish, result] <;> rfl
    | ok outcome => cases outcome with
      | some next => simp [finish, result] <;> rfl
      | none =>
        have scope : env = [("cs",0),("ind",ind)] := by rfl
        simp [finish, result, scope]
        cases recognizeEnv Generated.pegGrammar [("cs",0),("ind",ind)] (fuel+2) noFence rest with
        | error reason => rfl
        | ok outcome => cases outcome <;> rfl
  · rfl

def group (ind fuel : Nat) (input : List Char) : ParseResult :=
  match CommandCollectionTotal.captured ind (fuel+3) input with
  | .error reason => .error reason
  | .ok none => .ok none
  | .ok (some (rest,values)) => finish ind fuel rest (LastBoolGuardTotal.last values)

def groupItems : List Expr := [.bind (some "cs") (.plus (.ref "BlockCommand" ["ind"])),
  .choice bodyAlternatives]
private def sourceRule : Rule :=
  (Generated.pegGrammar.rules.find? (fun rule => rule.name == "BlockGroup")).getD default
private def layout (line altLine : Nat) (action : Option String) : Rule :=
  {name := "BlockGroup", line := line, params := ["ind"], templateParams := [], resultType := "()",
    alts := [{line := altLine,items := groupItems,action := action,constructor := none}]}
theorem group_ref (grammar : Grammar) (ind fuel : Nat) (input : List Char)
    (line altLine : Nat) (action : Option String)
    (found : grammar.rules.find? (fun rule => rule.name == "BlockGroup") = some (layout line altLine action)) :
    recognizeEnv grammar [("ind",ind)] (fuel+1) (.ref "BlockGroup" ["ind"]) input =
      recognizeEnv grammar [("ind",ind)] fuel (.choice [groupItems]) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [found]

theorem generated (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+5)
      (.ref "BlockGroup" ["ind"]) input = group ind fuel input := by
  rw [group_ref _ _ _ _ sourceRule.line (sourceRule.alts.head?.map (·.line) |>.getD 0)
    (sourceRule.alts.head?.bind (·.action)) (by rfl)]
  change recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+4)
    (.choice [[.bind (some "cs") (.plus (.ref "BlockCommand" ["ind"])),
      .choice bodyAlternatives]]) input = _
  change runChoices (fun xs => runSequence
    (fun env item rest => recognizeEnv Generated.pegGrammar env (fuel+3) item rest)
    _ [("ind",ind)] xs input) [[.bind (some "cs") (.plus (.ref "BlockCommand" ["ind"])),
      .choice bodyAlternatives]] = _
  have raw := CachedPayloadCoherence.erase (fuel+3) ind (fuel+3) input (Nat.le_refl _)
  have typed := CachedPayloadCoherence.captured (fuel+3) ind (fuel+3) input (Nat.le_refl _)
  cases collected : CommandCollectionTotal.captured ind (fuel+3) input with
  | error reason =>
    simp only [collected,BoolRepetitionTotal.eraseValues] at raw typed
    simp only [runChoices,foldChoice,List.foldlM,bind_pure,runSequence,←raw,group,collected,typed]
    rfl
  | ok value => cases value with
    | none =>
      simp only [collected,BoolRepetitionTotal.eraseValues] at raw typed
      simp only [runChoices,foldChoice,List.foldlM,bind_pure,runSequence,←raw,group,collected,typed]
      rfl
    | some pair =>
      rcases pair with ⟨rest,values⟩
      simp only [collected,BoolRepetitionTotal.eraseValues] at raw typed
      simp only [runChoices,foldChoice,List.foldlM,bind_pure,runSequence,←raw,group,collected,typed]
      have supported : BoolPayload.supported Generated.pegGrammar = true := by rfl
      have args : ["ind"].mapM (integer [("ind",ind)]) = some [ind] := by rfl
      simp only [supported,Bool.not_true,if_false,args]
      have payload : BoolPayload.value (CachedPayloadCoherence.cached Generated.pegGrammar (fuel+3)) ind (fuel+3) input =
          .ok (some (if values.reverse.head?.getD false then 1 else 0)) := by
        simp only [BoolPayload.value,typed]
      unfold CachedPayloadCoherence.cached at payload
      rw [payload]
      simp only [Id.run,bind,pure,Option.map,Except.map]
      simp only [Except.bind,Except.pure]
      rw [finish_choice]
      unfold LastBoolGuardTotal.last
      cases finish ind fuel rest (values.reverse.head?.getD false) with
      | error reason => rfl
      | ok outcome => cases outcome <;> rfl
#print axioms generated
end BlockGroupCompositionTotal

namespace BlockGroupCompositionTotal
open PegModel
-- These cover all fuels outside generated's offset domain, without a
-- successful-child assumption or an implicit minimum-fuel restriction.
theorem low_zero (ind : Nat) (input : List Char) :
  recognizeEnv Generated.pegGrammar [("ind",ind)] 0 (.ref "BlockGroup" ["ind"]) input = .error "fuel exhausted" := by rfl
theorem low_one (ind : Nat) (input : List Char) :
  recognizeEnv Generated.pegGrammar [("ind",ind)] 1 (.ref "BlockGroup" ["ind"]) input = .error "fuel exhausted" := by rfl
theorem low_two (ind : Nat) (input : List Char) :
  recognizeEnv Generated.pegGrammar [("ind",ind)] 2 (.ref "BlockGroup" ["ind"]) input = .error "fuel exhausted" := by rfl
theorem low_three (ind : Nat) (input : List Char) :
  recognizeEnv Generated.pegGrammar [("ind",ind)] 3 (.ref "BlockGroup" ["ind"]) input = .error "fuel exhausted" := by rfl
theorem low_four (ind : Nat) (input : List Char) :
  recognizeEnv Generated.pegGrammar [("ind",ind)] 4 (.ref "BlockGroup" ["ind"]) input = .error "fuel exhausted" := by rfl
end BlockGroupCompositionTotal
