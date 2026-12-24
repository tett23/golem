import Generated
variable [PegModel.ParseEnv]
namespace QuotedArgumentRules
open PegModel

def keywordItems : List Expr := [.ref "Word" [],.ref "Eq" [],.ref "ArgValue" ["True","ind"]]
def valueItems : List (List Expr) := [[.semanticPred true " allowSymbol ",.ref "SymbolLit" []],
  [.ref "StringLit" []],[.ref "ExprCtx" []],[.ref "ReservedBracket" []],
  [.ref "InlineCommand" ["ind"]],[.ref "Word" []]]
def stringItems : List (List Expr) := [
  [.semanticPred true " not (nested _env) ",.lit "\"" "'\"'",.star (.choice [
    [.lit "\\" "'\\\\'",.choice [[.lit "\r\n" "'\\r\\n'"],[.any]]],
    [.notPred (.charClass [(34,34),(10,10)] "[\"\\n]"),.notPred (.lit "\r\n" "'\\r\\n'"),.any]]),.lit "\"" "'\"'"],
  [.semanticPred true " nested _env ",.lit "\\\"" "'\\\\\"'",.star (.choice [
    [.lit "\\\\" "'\\\\\\\\'",.ref "NestedChar" []],
    [.notPred (.lit "\\\"" "'\\\\\"'"),.ref "NestedChar" []]]),.lit "\\\"" "'\\\\\"'"]]

def sourceRule (name : String) : Rule :=
  (Generated.pegGrammar.rules.find? (fun rule => rule.name == name)).getD default
private def alt (source : Rule) (index : Nat) (items : List Expr) : Alt :=
  {line := (source.alts[index]?.map (·.line)).getD 0,items := items,
    action := source.alts[index]?.bind (·.action),constructor := none}
def keywordLayout (source : Rule) : Rule :=
  {name := "KeywordArgument",line := source.line,params := ["ind"],templateParams := [],resultType := "()",
    alts := [alt source 0 keywordItems]}
def valueLayout (source : Rule) : Rule :=
  {name := "ArgValue",line := source.line,params := ["allowSymbol","ind"],templateParams := [],resultType := "()",
    alts := [alt source 0 valueItems[0]!,alt source 1 valueItems[1]!,alt source 2 valueItems[2]!,
      alt source 3 valueItems[3]!,alt source 4 valueItems[4]!,alt source 5 valueItems[5]!]}
def stringLayout (source : Rule) : Rule :=
  {name := "StringLit",line := source.line,params := [],templateParams := [],resultType := "()",
    alts := [alt source 0 stringItems[0]!,alt source 1 stringItems[1]!]}

theorem keyword_found :
  Generated.pegGrammar.rules.find? (fun rule => rule.name == "KeywordArgument") =
    some (keywordLayout (sourceRule "KeywordArgument")) := by rfl
theorem value_found :
  Generated.pegGrammar.rules.find? (fun rule => rule.name == "ArgValue") =
    some (valueLayout (sourceRule "ArgValue")) := by rfl
theorem string_found :
  Generated.pegGrammar.rules.find? (fun rule => rule.name == "StringLit") =
    some (stringLayout (sourceRule "StringLit")) := by rfl
theorem escaped_first : Generated.stringLitEscapeFirst = true := by rfl

theorem keyword_ref (grammar : Grammar) (ind fuel : Nat) (input : List Char) (source : Rule)
    (found : grammar.rules.find? (fun rule => rule.name == "KeywordArgument") = some (keywordLayout source)) :
    recognizeEnv grammar [("ind",ind)] (fuel+1) (.ref "KeywordArgument" ["ind"]) input =
      recognizeEnv grammar [("ind",ind)] fuel (.choice [keywordItems]) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [found]
theorem value_ref (grammar : Grammar) (env : List (String × Nat)) (arg indArg : String) (val ind : Nat)
    (bound : integer env arg = some val) (indBound : integer env indArg = some ind)
    (fuel : Nat) (input : List Char) (source : Rule)
    (found : grammar.rules.find? (fun rule => rule.name == "ArgValue") = some (valueLayout source)) :
    recognizeEnv grammar env (fuel+1) (.ref "ArgValue" [arg,indArg]) input =
      recognizeEnv grammar [("allowSymbol", val),("ind",ind)] fuel (.choice valueItems) input := by
  have hmap : List.mapM (integer env) [arg,indArg] = some [val,ind] := by
    simp [List.mapM, List.mapM.loop, bound, indBound]
  conv => lhs; unfold recognizeEnv; dsimp only; rw [found]
  dsimp only [valueLayout]
  rw [hmap]
  simp only [QuotedArgumentRules.alt, valueItems, directSuffix]
  rfl
#print axioms keyword_ref
#print axioms value_ref
end QuotedArgumentRules
