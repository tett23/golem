import UnboundSequenceTotal
import PlusComposition
variable [PegModel.ParseEnv]
namespace FormulaComposition
open PegModel

/-- Ordered alternatives, each read as a sequence of its items. Only an
    ordinary miss tries the next one; an error stops the choice. -/
def branches (read : Expr → List Char → ParseResult) (alts : List (List Expr))
    (input : List Char) : ParseResult :=
  foldChoice (fun items => UnboundSequenceTotal.follow read items input) alts

def free : Expr → Bool
  | .bind (some _) _ => false
  | _ => true

private theorem fold_congr {α β : Type} (f g : α → Except String (Option β)) (alts : List α)
    (same : ∀ item ∈ alts, f item = g item) : foldChoice f alts = foldChoice g alts := by
  unfold foldChoice
  generalize (none : Option β) = start
  induction alts generalizing start with
  | nil => rfl
  | cons head tail ih =>
      have rest := ih (fun item member => same item (by simp [member]))
      cases start with
      | some value => exact rest (some value)
      | none =>
          show (f head >>= _) = (g head >>= _)
          rw [same head (by simp)]
          congr 1
          funext found
          exact rest found

private theorem free_items (items : List Expr) (h : items.all free = true) :
    ∀ item ∈ items, ∀ name child, item ≠ .bind (some name) child := by
  intro item member name child same
  have := List.all_eq_true.mp h item member
  subst same
  simp [free] at this

/-- A choice without named bindings, for every grammar, environment, input
    and fuel. No child result is assumed. -/
theorem choice (grammar : Grammar) (env : Params) (fuel : Nat) (alts : List (List Expr))
    (input : List Char) (plain : alts.all (·.all free) = true) :
    recognizeEnv grammar env (fuel + 1) (.choice alts) input =
      branches (recognizeEnv grammar env fuel) alts input := by
  change runChoices (fun xs => runSequence (fun sc item rest => recognizeEnv grammar sc fuel item rest)
    _ env xs input) alts = _
  unfold runChoices branches
  apply fold_congr
  intro items member
  exact UnboundSequenceTotal.sequence _ _ _ _ _
    (free_items items (List.all_eq_true.mp plain items member))

/-- A reference to a rule without named bindings. -/
theorem reference (grammar : Grammar) (env : Params) (name : String) (args : List String)
    (rule : Rule) (values : List Nat) (fuel : Nat) (input : List Char)
    (found : grammar.rules.find? (fun rule => rule.name == name) = some rule)
    (templates : rule.templateParams = [])
    (arity : args.length = rule.params.length)
    (bound : args.mapM (integer env) = some values)
    (direct : rule.alts.filterMap (directSuffix name) = [])
    (plain : (rule.alts.map Alt.items).all (·.all free) = true) :
    recognizeEnv grammar env (fuel + 2) (.ref name args) input =
      branches (recognizeEnv grammar (List.zip rule.params values) fuel)
        (rule.alts.map Alt.items) input := by
  rw [← choice grammar _ fuel _ input plain]
  conv => lhs; unfold recognizeEnv
  simp only [found, templates, arity, bound, direct]
  simp [Id.run]
  rfl


private def ruleNamed (name : String) : Rule :=
  (Generated.pegGrammar.rules.find? (fun rule => rule.name == name)).getD default

def blockStartItems : List (List Expr) :=
  [[.lit "---" "'---'", .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred (.any)]]],
   [.lit "#" "'#'"],
   [.lit "-" "'-'", .charClass [(32, 32), (9, 9)] "[ \\t]"],
   [.lit "+" "'+'", .charClass [(32, 32), (9, 9)] "[ \\t]"],
   [.lit "=" "'='", .charClass [(32, 32), (9, 9), (58, 58)] "[ \\t:]"],
   [.lit "|" "'|'"],
   [.lit "```" "'```'"],
   [.lit ">" "'>'", .choice [[.charClass [(32, 32), (9, 9)] "[ \\t]"], [.ref "Nl" []], [.notPred (.any)]]],
   [.lit "@" "'@'", .charClass [(97, 122)] "[a-z]"],
   [.lit "@!" "'@!'"],
   [.semanticPred true " displays ind ", .ref "DisplayStart" []]]

theorem blockStart (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "BlockStart" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) blockStartItems input :=
  reference _ _ _ _ (ruleNamed "BlockStart") [ind] fuel input rfl rfl rfl rfl rfl rfl

def inlineCommandItems : List (List Expr) :=
  [[.ref "MathCommand" ["ind"]],
   [.ref "NamedCommand" ["ind"]]]

theorem inlineCommand (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "InlineCommand" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) inlineCommandItems input :=
  reference _ _ _ _ (ruleNamed "InlineCommand") [ind] fuel input rfl rfl rfl rfl rfl rfl

def inlineTextItems : List (List Expr) :=
  [[.semanticPred true " not (dollars ind) ", .ref "Text" []],
   [.semanticPred true " dollars ind ", .choice [[.ref "DollarPart" ["ind"]], [.ref "DollarText" []]]]]

theorem inlineText (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "InlineText" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) inlineTextItems input :=
  reference _ _ _ _ (ruleNamed "InlineText") [ind] fuel input rfl rfl rfl rfl rfl rfl

def dollarTextItems : List (List Expr) :=
  [[.plus (.choice [[.notPred (.charClass [(91, 91), (92, 92), (10, 10), (36, 36)] "[\\[\\\\\\n$]"), .notPred (.lit "\r\n" "'\\r\\n'"), .notPred (.lit "%%" "'%%'"), .any]])]]

theorem dollarText (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DollarText" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) dollarTextItems input :=
  reference _ _ _ _ (ruleNamed "DollarText") [] fuel input rfl rfl rfl rfl rfl rfl

def mathCommandItems : List (List Expr) :=
  [[.ref "LBr" [], .andPred (.ref "MathHead" []), .ref "MathName" [], .opt (.choice [[.ref "Sp" [], .ref "MathAlt" []]]), .ref "Sp" [], .ref "Colon" [], .ref "Sp" [], .ref "MathBody" ["ind"], .label (.choice [[.ref "Sp" [], .ref "RBr" []]]) "math_close"]]

theorem mathCommand (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "MathCommand" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) mathCommandItems input :=
  reference _ _ _ _ (ruleNamed "MathCommand") [ind] fuel input rfl rfl rfl rfl rfl rfl

def mathHeadItems : List (List Expr) :=
  [[.lit "math" "'math'", .opt (.choice [[.plus (.charClass [(32, 32), (9, 9)] "[ \\t]"), .ref "MathAlt" []]]), .ref "Sp" [], .lit ":" "':'"]]

theorem mathHead (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathHead" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathHeadItems input :=
  reference _ _ _ _ (ruleNamed "MathHead") [] fuel input rfl rfl rfl rfl rfl rfl

def mathNameItems : List (List Expr) :=
  [[.lit "math" "'math'"]]

theorem mathName (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathName" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathNameItems input :=
  reference _ _ _ _ (ruleNamed "MathName") [] fuel input rfl rfl rfl rfl rfl rfl

def mathAltItems : List (List Expr) :=
  [[.ref "MathAltKey" [], .ref "Eq" [], .ref "StringLit" []]]

theorem mathAlt (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathAlt" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathAltItems input :=
  reference _ _ _ _ (ruleNamed "MathAlt") [] fuel input rfl rfl rfl rfl rfl rfl

def mathAltKeyItems : List (List Expr) :=
  [[.lit "alt" "'alt'"]]

theorem mathAltKey (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathAltKey" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathAltKeyItems input :=
  reference _ _ _ _ (ruleNamed "MathAltKey") [] fuel input rfl rfl rfl rfl rfl rfl

def mathBodyItems : List (List Expr) :=
  [[.star (.choice [[.ref "MathText" []], [.ref "MathGroup" ["ind"]], [.ref "LineContinuation" ["ind"]]])]]

theorem mathBody (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "MathBody" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) mathBodyItems input :=
  reference _ _ _ _ (ruleNamed "MathBody") [ind] fuel input rfl rfl rfl rfl rfl rfl

def mathGroupItems : List (List Expr) :=
  [[.ref "MathOpen" [], .ref "MathBody" ["ind"], .ref "MathClose" []]]

theorem mathGroup (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "MathGroup" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) mathGroupItems input :=
  reference _ _ _ _ (ruleNamed "MathGroup") [ind] fuel input rfl rfl rfl rfl rfl rfl

def mathTextItems : List (List Expr) :=
  [[.plus (.choice [[.lit "\\" "'\\\\'", .charClass [(32, 32), (9, 9)] "[ \\t]"], [.notPred (.charClass [(32, 32), (9, 9), (91, 91), (93, 93), (10, 10)] "[ \\t\\[\\]\\n]"), .notPred (.lit "\r\n" "'\\r\\n'"), .any], [.plus (.charClass [(32, 32), (9, 9)] "[ \\t]"), .notPred (.lit "]" "']'")]])]]

theorem mathText (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathText" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathTextItems input :=
  reference _ _ _ _ (ruleNamed "MathText") [] fuel input rfl rfl rfl rfl rfl rfl

def mathOpenItems : List (List Expr) :=
  [[.lit "[" "'['"]]

theorem mathOpen (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathOpen" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathOpenItems input :=
  reference _ _ _ _ (ruleNamed "MathOpen") [] fuel input rfl rfl rfl rfl rfl rfl

def mathCloseItems : List (List Expr) :=
  [[.ref "Sp" [], .lit "]" "']'"]]

theorem mathClose (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "MathClose" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) mathCloseItems input :=
  reference _ _ _ _ (ruleNamed "MathClose") [] fuel input rfl rfl rfl rfl rfl rfl

def dollarPartItems : List (List Expr) :=
  [[.ref "DollarMath" ["ind"]],
   [.ref "Dollar" []]]

theorem dollarPart (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "DollarPart" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) dollarPartItems input :=
  reference _ _ _ _ (ruleNamed "DollarPart") [ind] fuel input rfl rfl rfl rfl rfl rfl

def dollarMathItems : List (List Expr) :=
  [[.ref "Dollar" [], .ref "Sp" [], .star (.choice [[.ref "DollarTeX" []], [.ref "LineContinuation" ["ind"]]]), .ref "Sp" [], .ref "Dollar" []]]

theorem dollarMath (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "DollarMath" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) dollarMathItems input :=
  reference _ _ _ _ (ruleNamed "DollarMath") [ind] fuel input rfl rfl rfl rfl rfl rfl

def dollarItems : List (List Expr) :=
  [[.lit "$" "'$'"]]

theorem dollar (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "Dollar" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) dollarItems input :=
  reference _ _ _ _ (ruleNamed "Dollar") [] fuel input rfl rfl rfl rfl rfl rfl

def dollarTeXItems : List (List Expr) :=
  [[.plus (.choice [[.lit "\\" "'\\\\'", .opt (.lit "\\" "'\\\\'"), .charClass [(32, 32), (9, 9)] "[ \\t]"], [.lit "\\" "'\\\\'", .notPred (.ref "Nl" []), .any], [.lit "\\" "'\\\\'", .andPred (.ref "Nl" [])], [.notPred (.charClass [(32, 32), (9, 9), (36, 36), (92, 92), (10, 10)] "[ \\t$\\\\\\n]"), .notPred (.lit "\r\n" "'\\r\\n'"), .any], [.plus (.charClass [(32, 32), (9, 9)] "[ \\t]"), .notPred (.lit "$" "'$'")]])]]

theorem dollarTeX (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DollarTeX" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) dollarTeXItems input :=
  reference _ _ _ _ (ruleNamed "DollarTeX") [] fuel input rfl rfl rfl rfl rfl rfl

def deeperItems : List (List Expr) :=
  [[.notPred (.choice [[.semanticPred true " displays ind ", .ref "DisplayStart" []]]), .charClass [(32, 32), (9, 9)] "[ \\t]"]]

theorem deeper (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "Deeper" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) deeperItems input :=
  reference _ _ _ _ (ruleNamed "Deeper") [ind] fuel input rfl rfl rfl rfl rfl rfl

def displayBodyItems : List (List Expr) :=
  [[.ref "DisplayMark" [], .ref "Sp" [], .ref "Nl" [], .star (.choice [[.notPred (.ref "DisplayClose" ["ind"]), .notPred (.ref "BlankLine" []), .ref "DisplayLine" [], .ref "Nl" []]]), .ref "DisplayClose" ["ind"]],
   [.ref "DisplayMark" [], .opt (.ref "DisplayTeX" []), .ref "DisplayEnd" []]]

theorem displayBody (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "DisplayBody" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) displayBodyItems input :=
  reference _ _ _ _ (ruleNamed "DisplayBody") [ind] fuel input rfl rfl rfl rfl rfl rfl

def displayCloseItems : List (List Expr) :=
  [[.ref "Ind" ["ind"], .ref "DisplayEnd" []]]

theorem displayClose (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "DisplayClose" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) displayCloseItems input :=
  reference _ _ _ _ (ruleNamed "DisplayClose") [ind] fuel input rfl rfl rfl rfl rfl rfl

def displayEndItems : List (List Expr) :=
  [[.ref "DisplayMark" [], .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred (.any)]]]]

theorem displayEnd (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DisplayEnd" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) displayEndItems input :=
  reference _ _ _ _ (ruleNamed "DisplayEnd") [] fuel input rfl rfl rfl rfl rfl rfl

def openDisplayItems : List (List Expr) :=
  [[.semanticPred true " displays ind ", .ref "Ind" ["ind"], .ref "Spaces" [], .ref "DisplayEnd" []]]

theorem openDisplay (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "OpenDisplay" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) openDisplayItems input :=
  reference _ _ _ _ (ruleNamed "OpenDisplay") [ind] fuel input rfl rfl rfl rfl rfl rfl

def displayStartItems : List (List Expr) :=
  [[.star (.lit " " "' '"), .ref "DisplayMark" [], .opt (.choice [[.opt (.ref "DisplayTeX" []), .ref "DisplayMark" []]]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred (.any)]]]]

theorem displayStart (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DisplayStart" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) displayStartItems input :=
  reference _ _ _ _ (ruleNamed "DisplayStart") [] fuel input rfl rfl rfl rfl rfl rfl

def displayMarkItems : List (List Expr) :=
  [[.lit "$$" "'$$'"]]

theorem displayMark (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DisplayMark" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) displayMarkItems input :=
  reference _ _ _ _ (ruleNamed "DisplayMark") [] fuel input rfl rfl rfl rfl rfl rfl

def displayLineItems : List (List Expr) :=
  [[.plus (.choice [[.notPred (.ref "Nl" []), .any]])]]

theorem displayLine (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DisplayLine" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) displayLineItems input :=
  reference _ _ _ _ (ruleNamed "DisplayLine") [] fuel input rfl rfl rfl rfl rfl rfl

def displayTeXItems : List (List Expr) :=
  [[.plus (.choice [[.notPred (.ref "DisplayEnd" []), .notPred (.ref "Nl" []), .choice [[.notPred (.lit "$$" "'$$'"), .any], [.lit "$" "'$'", .andPred (.ref "DisplayEnd" [])]]]])]]

theorem displayTeX (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DisplayTeX" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) displayTeXItems input :=
  reference _ _ _ _ (ruleNamed "DisplayTeX") [] fuel input rfl rfl rfl rfl rfl rfl

def nestedCharItems : List (List Expr) :=
  [[.lit "\\" "'\\\\'", .any],
   [.notPred (.charClass [(34, 34), (92, 92), (10, 10)] "[\"\\\\\\n]"), .notPred (.lit "\r\n" "'\\r\\n'"), .any]]

theorem nestedChar (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "NestedChar" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) nestedCharItems input :=
  reference _ _ _ _ (ruleNamed "NestedChar") [] fuel input rfl rfl rfl rfl rfl rfl

def stringLitItems : List (List Expr) :=
  [[.semanticPred true " not (nested _env) ", .lit "\"" "'\"'", .star (.choice [[.lit "\\" "'\\\\'", .choice [[.lit "\r\n" "'\\r\\n'"], [.any]]], [.notPred (.charClass [(34, 34), (10, 10)] "[\"\\n]"), .notPred (.lit "\r\n" "'\\r\\n'"), .any]]), .lit "\"" "'\"'"],
   [.semanticPred true " nested _env ", .lit "\\\"" "'\\\\\"'", .star (.choice [[.lit "\\\\" "'\\\\\\\\'", .ref "NestedChar" []], [.notPred (.lit "\\\"" "'\\\\\"'"), .ref "NestedChar" []]]), .lit "\\\"" "'\\\\\"'"]]

theorem stringLit (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "StringLit" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) stringLitItems input :=
  reference _ _ _ _ (ruleNamed "StringLit") [] fuel input rfl rfl rfl rfl rfl rfl

def slotInlineItems : List (List Expr) :=
  [[.ref "Escape" []],
   [.ref "HardBreak" ["ind"]],
   [.ref "ProofComment" []],
   [.ref "Comment" []],
   [.ref "ExprCtx" []],
   [.ref "ReservedBracket" []],
   [.ref "InlineCommand" ["ind"]],
   [.ref "BadBracket" []],
   [.ref "BadBreak" []],
   [.semanticPred true " not (dollars ind) ", .ref "SlotText" []],
   [.semanticPred true " dollars ind ", .choice [[.ref "DollarPart" ["ind"]], [.ref "DollarSlotText" []]]],
   [.ref "LineContinuation" ["ind"]]]

theorem slotInline (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "SlotInline" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) slotInlineItems input :=
  reference _ _ _ _ (ruleNamed "SlotInline") [ind] fuel input rfl rfl rfl rfl rfl rfl

def dollarSlotTextItems : List (List Expr) :=
  [[.plus (.choice [[.notPred (.charClass [(91, 91), (92, 92), (10, 10), (124, 124), (93, 93), (36, 36)] "[\\[\\\\\\n|\\]$]"), .notPred (.lit "\r\n" "'\\r\\n'"), .notPred (.lit "%%" "'%%'"), .any]])]]

theorem dollarSlotText (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DollarSlotText" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) dollarSlotTextItems input :=
  reference _ _ _ _ (ruleNamed "DollarSlotText") [] fuel input rfl rfl rfl rfl rfl rfl

def lineTextArgumentItems : List (List Expr) :=
  [[.ref "ExprCtx" []],
   [.ref "ReservedBracket" []],
   [.ref "InlineCommand" ["ind"]],
   [.ref "BadBracket" []],
   [.ref "Escape" []],
   [.semanticPred true " not (dollars ind) ", .ref "LineTextWord" []],
   [.semanticPred true " dollars ind ", .choice [[.ref "DollarPart" ["ind"]], [.ref "DollarWord" []]]]]

theorem lineTextArgument (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "LineTextArgument" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) lineTextArgumentItems input :=
  reference _ _ _ _ (ruleNamed "LineTextArgument") [ind] fuel input rfl rfl rfl rfl rfl rfl

def dollarWordItems : List (List Expr) :=
  [[.plus (.choice [[.notPred (.charClass [(32, 32), (9, 9), (10, 10), (91, 91), (92, 92), (36, 36)] "[ \\t\\n\\[\\\\$]"), .notPred (.lit "%%" "'%%'"), .any]])]]

theorem dollarWord (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DollarWord" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) dollarWordItems input :=
  reference _ _ _ _ (ruleNamed "DollarWord") [] fuel input rfl rfl rfl rfl rfl rfl

def cellInlineItems : List (List Expr) :=
  [[.ref "Escape" []],
   [.ref "Comment" []],
   [.ref "ExprCtx" []],
   [.ref "ReservedBracket" []],
   [.ref "InlineCommand" ["ind"]],
   [.ref "BadBracket" []],
   [.ref "BadBreak" []],
   [.semanticPred true " not (dollars ind) ", .ref "CellText" []],
   [.semanticPred true " dollars ind ", .choice [[.ref "DollarPart" ["ind"]], [.ref "DollarCellText" []]]]]

theorem cellInline (ind : Nat) (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel + 2) (.ref "CellInline" ["ind"]) input =
      branches (recognizeEnv Generated.pegGrammar [("ind", ind)] fuel) cellInlineItems input :=
  reference _ _ _ _ (ruleNamed "CellInline") [ind] fuel input rfl rfl rfl rfl rfl rfl

def dollarCellTextItems : List (List Expr) :=
  [[.plus (.choice [[.notPred (.charClass [(91, 91), (92, 92), (10, 10), (124, 124), (36, 36)] "[\\[\\\\\\n|$]"), .notPred (.lit "\r\n" "'\\r\\n'"), .notPred (.lit "%%" "'%%'"), .any]])]]

theorem dollarCellText (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "DollarCellText" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) dollarCellTextItems input :=
  reference _ _ _ _ (ruleNamed "DollarCellText") [] fuel input rfl rfl rfl rfl rfl rfl

def lineTextQuotedItems : List (List Expr) :=
  [[.semanticPred true " not (nested _env) ", .ref "StringLit" [], .andPred (.choice [[.charClass [(32, 32), (9, 9)] "[ \\t]"], [.ref "Nl" []], [.notPred (.any)]])]]

theorem lineTextQuoted (fuel : Nat) (input : List Char) :
    recognizeEnv Generated.pegGrammar [] (fuel + 2) (.ref "LineTextQuoted" []) input =
      branches (recognizeEnv Generated.pegGrammar [] fuel) lineTextQuotedItems input :=
  reference _ _ _ _ (ruleNamed "LineTextQuoted") [] fuel input rfl rfl rfl rfl rfl rfl

end FormulaComposition
