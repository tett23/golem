import Generated
variable [PegModel.ParseEnv]
namespace QuotedArgumentRules
open PegModel

def keywordItems : List Expr := [.ref "Word" [],.ref "Eq" [],.ref "ArgValue" ["True"]]
def valueItems : List (List Expr) := [[.semanticPred true " allowSymbol ",.ref "SymbolLit" []],
  [.ref "StringLit" []],[.ref "ExprCtx" []],[.ref "ReservedBracket" []],
  [.ref "InlineCommand" ["0"]],[.ref "Word" []]]
def stringItems : List Expr := [.lit "\"" "'\"'",.star (.choice [
  [.lit "\\" "'\\\\'",.choice [[.lit "\r\n" "'\\r\\n'"],[.any]]],
  [.notPred (.charClass [(34,34),(10,10)] "[\"\\n]"),.notPred (.lit "\r\n" "'\\r\\n'"),.any]]),.lit "\"" "'\"'"]

def sourceRule (name : String) : Rule :=
  (Generated.pegGrammar.rules.find? (fun rule => rule.name == name)).getD default
private def alt (source : Rule) (index : Nat) (items : List Expr) : Alt :=
  {line := (source.alts[index]?.map (·.line)).getD 0,items := items,
    action := source.alts[index]?.bind (·.action),constructor := none}
def keywordLayout (source : Rule) : Rule :=
  {name := "KeywordArgument",line := source.line,params := [],templateParams := [],resultType := "()",
    alts := [alt source 0 keywordItems]}
def valueLayout (source : Rule) : Rule :=
  {name := "ArgValue",line := source.line,params := ["allowSymbol"],templateParams := [],resultType := "()",
    alts := [alt source 0 valueItems[0]!,alt source 1 valueItems[1]!,alt source 2 valueItems[2]!,
      alt source 3 valueItems[3]!,alt source 4 valueItems[4]!,alt source 5 valueItems[5]!]}
def stringLayout (source : Rule) : Rule :=
  {name := "StringLit",line := source.line,params := [],templateParams := [],resultType := "()",
    alts := [alt source 0 stringItems]}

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

theorem keyword_ref (grammar : Grammar) (fuel : Nat) (input : List Char) (source : Rule)
    (found : grammar.rules.find? (fun rule => rule.name == "KeywordArgument") = some (keywordLayout source)) :
    recognizeEnv grammar [] (fuel+1) (.ref "KeywordArgument" []) input =
      recognizeEnv grammar [] fuel (.choice [keywordItems]) input := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [found]
theorem value_ref (grammar : Grammar) (env : List (String × Nat)) (arg : String) (val : Nat)
    (bound : integer env arg = some val) (fuel : Nat) (input : List Char) (source : Rule)
    (found : grammar.rules.find? (fun rule => rule.name == "ArgValue") = some (valueLayout source)) :
    recognizeEnv grammar env (fuel+1) (.ref "ArgValue" [arg]) input =
      recognizeEnv grammar [("allowSymbol", val)] fuel (.choice valueItems) input := by
  have hmap : List.mapM (integer env) [arg] = some [val] := by
    simp [List.mapM, List.mapM.loop, bound]
  conv => lhs; unfold recognizeEnv; dsimp only; rw [found]
  dsimp only [valueLayout]
  rw [hmap]
  simp only [QuotedArgumentRules.alt, valueItems, directSuffix]
  rfl
#print axioms keyword_ref
#print axioms value_ref
end QuotedArgumentRules
