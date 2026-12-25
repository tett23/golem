import InertCaptureSequenceTotal
variable [PegModel.ParseEnv]
namespace CommandRecognitionTotal
open PegModel
def setItems : List Expr := [.ref "Ind" ["ind"], .ref "At" [], .ref "SetIdent" [], .ref "Ws" [], .ref "SetName" [], .ref "Sp" [], .ref "Eq" [], .ref "ExprBody" [], .choice [[.ref "Nl" []], [.notPred (.any)]]]
def lineTextItems : List Expr := [.ref "Ind" ["ind"], .ref "At" [], .andPred (.ref "LineTextName" []), .ref "Ident" [], .opt (.ref "LineText" ["delimiters ind"]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred (.any)]], .bind (some "b") (.opt (.ref "CommandBody" ["ind"]))]
def callItems : List Expr := [.ref "Ind" ["ind"], .ref "At" [], .bind (some "symbols") (.ref "BlockSymbolCommand" []), .ref "Ident" [], .ref "Arguments" ["symbols", "delimiters ind"], .opt (.choice [[.ref "Sp" [], .ref "Colon" [], .ref "BlockProse" ["ind"]]]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred (.any)]], .bind (some "b") (.opt (.ref "CommandBody" ["ind"]))]
private def sourceRule : Rule :=
  (Generated.pegGrammar.rules.find? (fun rule => rule.name == "BlockCommand")).getD default
private def layout (line firstLine secondLine thirdLine : Nat) : Rule :=
  {name := "BlockCommand", line := line, params := ["ind"], templateParams := [], resultType := "Bool", alts := [
   {line := firstLine, items := setItems, action := some " False ", constructor := none},
   {line := secondLine, items := lineTextItems, action := some " maybe False (const True) b ", constructor := none},
   {line := thirdLine, items := callItems, action := some " maybe False (const True) b ", constructor := none}]}
theorem unit_ref (grammar : Grammar) (ind fuel : Nat) (input : List Char)
    (line firstLine secondLine thirdLine : Nat)
    (found : grammar.rules.find? (fun rule => rule.name == "BlockCommand") = some (layout line firstLine secondLine thirdLine)) :
    recognizeEnv grammar [("ind",ind)] (fuel+1) (.ref "BlockCommand" ["ind"]) input =
      recognizeEnv grammar [("ind",ind)] fuel (.choice [setItems,lineTextItems,callItems]) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [found]

def boundSym (read : Params → Expr → List Char → ParseResult) :
    Params → Expr → List Char → Except String (Option Nat)
  | _, .bind (some "symbols") (.ref "BlockSymbolCommand" []), before =>
    match Generated.pegGrammar.rules.find? (fun rule => rule.name == "BlockSymbolCommand") with
    | none => .ok none
    | some rule =>
      match rule.alts with
      | [alt0, _] =>
        match read [] (.choice [alt0.items]) before with
        | .error reason => .error reason
        | .ok none => .ok (some 0)
        | .ok (some _) => .ok (some 1)
      | _ => .ok none
  | _, _, _ => .ok none

theorem generated (ind fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind",ind)] (fuel+2) (.ref "BlockCommand" ["ind"]) input =
      foldChoice (fun xs => runSequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
        (boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
        [("ind",ind)] xs input) [setItems,lineTextItems,callItems] := by
  rw [unit_ref _ _ _ _ sourceRule.line
    (sourceRule.alts[0]?.map (·.line) |>.getD 0)
    (sourceRule.alts[1]?.map (·.line) |>.getD 0)
    (sourceRule.alts[2]?.map (·.line) |>.getD 0) (by rfl)]
  change runChoices (fun xs => runSequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest)
    _ [("ind",ind)] xs input) [setItems,lineTextItems,callItems] = _
  simp only [runChoices, foldChoice, List.foldlM]
  have h1 : ∀ (b1 b2 : Params → Expr → List Char → Except String (Option Nat)),
      (∀ item ∈ setItems, ∀ scope before, b1 scope item before = .ok none) →
      (∀ item ∈ setItems, ∀ scope before, b2 scope item before = .ok none) →
      runSequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b1 [("ind",ind)] setItems input =
      runSequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b2 [("ind",ind)] setItems input := by
    intro b1 b2 hb1 hb2
    exact (InertCaptureSequenceTotal.sequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b1 [("ind", ind)] setItems input hb1).trans
      (InertCaptureSequenceTotal.sequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b2 [("ind", ind)] setItems input hb2).symm
  have h2 : ∀ (b1 b2 : Params → Expr → List Char → Except String (Option Nat)),
      (∀ item ∈ lineTextItems, ∀ scope before, b1 scope item before = .ok none) →
      (∀ item ∈ lineTextItems, ∀ scope before, b2 scope item before = .ok none) →
      runSequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b1 [("ind",ind)] lineTextItems input =
      runSequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b2 [("ind",ind)] lineTextItems input := by
    intro b1 b2 hb1 hb2
    exact (InertCaptureSequenceTotal.sequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b1 [("ind", ind)] lineTextItems input hb1).trans
      (InertCaptureSequenceTotal.sequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) b2 [("ind", ind)] lineTextItems input hb2).symm
  rw [h1 _ (boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
    (fun item member scope before => by simp [setItems] at member; rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl)
    (fun item member scope before => by simp [setItems] at member; rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl)]
  rw [h2 _ (boundSym (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest))
    (fun item member scope before => by simp [lineTextItems] at member; rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl)
    (fun item member scope before => by simp [lineTextItems] at member; rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl)]
  congr 1

#print axioms generated
end CommandRecognitionTotal
