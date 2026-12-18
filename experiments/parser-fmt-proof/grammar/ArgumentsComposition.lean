import ExpressionComposition
import SyntaxComposition

namespace ArgumentsComposition

open PegModel PegModelTest

private def next (result : ParseResult) (read : List Char → ParseResult) : ParseResult :=
  match result with
  | .ok (some rest) => read rest
  | other => other

private def noComment := Expr.notPred (.lit "%%" "'%%'")
private def noKeyword := Expr.notPred (.choice [[.ref "Word" [], .ref "Eq" []]])
private def positionalBranches : List (List Expr) :=
  [[.semanticPred true " allowSymbol ", .ref "Ws" [], .andPred (.ref "SymbolLit" []), .ref "Argument" ["True"]],
   [.ref "Sp" [], noComment, noKeyword, .notPred (.lit "**[" "'**['"), .ref "SplatArgument" []],
   [.ref "Sp" [], noComment, noKeyword, .notPred (.ref "Splat" []), .ref "Argument" ["False"]]]

/-- All three branches restart at the same suffix. Only ordinary failure allows
    later branches; errors retain priority. -/
theorem I1_I2_generated_positional (allowSymbol : Bool) (fuel : Nat) (input : List Char) :
    let env : Params := [("allowSymbol", if allowSymbol then 1 else 0)]
    recognizeEnv Generated.pegGrammar env (fuel + 3) (.ref "PosArg" ["allowSymbol"]) input =
      ExpressionComposition.choose (positionalBranches.map (fun items =>
        recognizeEnv Generated.pegGrammar env (fuel + 2) (.choice [items]) input)) := by
  dsimp only
  cases allowSymbol <;> simp only [ite_true, ite_false]
  · have step : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 3) (.ref "PosArg" ["allowSymbol"]) input =
        recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 2) (.choice positionalBranches) input := by
      unfold recognizeEnv; rfl
    rw [step, ExpressionComposition.regroup]
    exact ExpressionComposition.choices_eq _ _
  · have step : recognizeEnv Generated.pegGrammar [("allowSymbol", 1)] (fuel + 3) (.ref "PosArg" ["allowSymbol"]) input =
        recognizeEnv Generated.pegGrammar [("allowSymbol", 1)] (fuel + 2) (.choice positionalBranches) input := by
      unfold recognizeEnv; rfl
    rw [step, ExpressionComposition.regroup]
    exact ExpressionComposition.choices_eq _ _

private def comments := Expr.choice [[.ref "Sp" [], .ref "ArgComment" []]]
private def positional (arg : String) := Expr.choice [[.ref "PosArg" [arg], .star comments]]
private def keyword := Expr.choice [[.ref "Sp" [], .ref "KwArg" [], .star comments]]

/-- The canonical Arguments sequence for every suffix and fuel budget.
    Comment loops, keyword ordering and closing labels keep their error result;
    no AST/action/formatter equivalence is assumed. -/
theorem I1_I2_generated_arguments (allowSymbol : Bool) (fuel : Nat) (input : List Char) :
    let env : Params := [("allowSymbol", if allowSymbol then 1 else 0)]
    recognizeEnv Generated.pegGrammar env (fuel + 3) (.ref "Arguments" ["allowSymbol"]) input =
      next (RuleRepetition.scan (fun n => recognizeEnv Generated.pegGrammar env n comments) (fuel + 1) input) (fun rest0 =>
        next (RuleRepetition.scan (fun n => recognizeEnv Generated.pegGrammar env n (positional "allowSymbol")) (fuel + 1) rest0) (fun rest1 =>
        next (RuleRepetition.scan (fun n => recognizeEnv Generated.pegGrammar env n keyword) (fuel + 1) rest1) (fun rest2 =>
        recognizeEnv Generated.pegGrammar env (fuel + 1) (.label (.choice [[.notPred (.ref "PosArg" ["allowSymbol"])]]) "arg_order") rest2))) := by
  dsimp only
  have step : recognizeEnv Generated.pegGrammar [("allowSymbol", if allowSymbol then 1 else 0)] (fuel + 3) (.ref "Arguments" ["allowSymbol"]) input =
      recognizeEnv Generated.pegGrammar [("allowSymbol", if allowSymbol then 1 else 0)] (fuel + 2) (.choice [[.star comments, .star (positional "allowSymbol"), .star keyword, .label (.choice [[.notPred (.ref "PosArg" ["allowSymbol"])]]) "arg_order"]]) input := by
    cases allowSymbol <;> (unfold recognizeEnv; rfl)
  rw [step]
  let env : Params := [("allowSymbol", if allowSymbol then 1 else 0)]
  change runChoices (fun xs => runSequence (fun sc item rest => recognizeEnv Generated.pegGrammar sc
    (fuel + 1) item rest) _ env xs input) [[.star comments, .star (positional "allowSymbol"), .star keyword, .label (.choice [[.notPred (.ref "PosArg" ["allowSymbol"])]]) "arg_order"]] = _
  have repeated0 := RuleRepetition.star Generated.pegGrammar env comments (fuel + 1)
  have repeated1 := RuleRepetition.star Generated.pegGrammar env (positional "allowSymbol") (fuel + 1)
  have repeated2 := RuleRepetition.star Generated.pegGrammar env keyword (fuel + 1)
  cases read0 : RuleRepetition.scan (fun n => recognizeEnv Generated.pegGrammar env n comments) (fuel + 1) input with
  | error reason => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0]; rfl
  | ok value => cases value with
    | none => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0]; rfl
    | some rest0 =>
      cases read1 : RuleRepetition.scan (fun n => recognizeEnv Generated.pegGrammar env n (positional "allowSymbol")) (fuel + 1) rest0 with
      | error reason => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0, read1]; rfl
      | ok value => cases value with
        | none => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0, read1]; rfl
        | some rest1 =>
          cases read2 : RuleRepetition.scan (fun n => recognizeEnv Generated.pegGrammar env n keyword) (fuel + 1) rest1 with
          | error reason => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0, read1, read2]; rfl
          | ok value => cases value with
            | none => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0, read1, read2]; rfl
            | some rest2 =>
              cases read3 : recognizeEnv Generated.pegGrammar env (fuel + 1) (.label (.choice [[.notPred (.ref "PosArg" ["allowSymbol"])]]) "arg_order") rest2 with
              | error reason => simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0, read1, read2, read3]; rfl
              | ok value => cases value <;> simp [runChoices, foldChoice, runSequence, next, repeated0, repeated1, repeated2, read0, read1, read2, read3] <;> rfl

/-- The canonical InlineCommand shape in the generated grammar. -/
theorem I1_I2_generated_inline_shape :
    ((Generated.pegGrammar.rules.find? (fun r => r.name == "InlineCommand")).bind
      (fun r => r.alts.head?.map (fun a => a.items))) =
      some [.ref "LBr" [], .bind (some "symbols") (.ref "SymbolCommand" []), .ref "Ident" [],
        .ref "Arguments" ["symbols"], .opt (.ref "ProseSlots" ["ind"]),
        .label (.choice [[.ref "Sp" [], .ref "RBr" []]]) "close"] := by rfl

end ArgumentsComposition
