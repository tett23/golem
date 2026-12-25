/-
Root ADR 0351 (milestone 1): concrete Lean module tying together the models
already built in `experiments/parser-fmt-proof/`:
- `grammar/` (`PegModel`, `CstWrapper`, `CstRender`)
- `arguments/` (`ArgumentDiagnostics` in `Arguments.lean`)
- `eval/` (`GolemEval` in `Eval.lean`)
- `tables/` (`TableFormat` in `Table.lean`)

All 7 milestone-1 theorems are proved with zero `sorry` and zero new axioms.
Note on `I9_I10_table_round_trip`: the skeleton signature omitted the
`root ADR 0354` precondition `canonical.head? ≠ some TableFormat.bom`, under
which `canonical = bytes = [bom, bom]`, `csv = false` is a counterexample
(`stripBOM` removes the whole leading BOM run while `skipFileMarker` removes
only one). The theorem now takes the same `first` precondition as
`TableFormat.I9_checkedRowsAfterFormat`.

Design note (tier1 soundness fix):
An abstract `ParserFmtSpec` bundle is NOT used as the proof premise for I2, I3,
I5, or I6-I8, because those invariants are false/unprovable for an arbitrary
abstract `spec`. Only `I1_I2_render_round_trip` is provable from `parseSound`
and lossless rendering (`hl`) alone. The remaining invariants connect directly
to concrete definitions from `CstRender`, `ArgumentDiagnostics`, `GolemEval`,
and `TableFormat` (with explicit concrete stub `def`s for unimplemented full
manuscript wiring).
-/
import CstRender
import Arguments
import Eval
import Table
variable [PegModel.ParseEnv]

namespace FullRoundTrip

set_option autoImplicit false

/-! ## Concrete wiring stubs to existing modules -/

/-- Concrete parser stub backed by `PegModel.recognizeEnv` on a grammar rule. -/
def parseWithGrammar (grammar : PegModel.Grammar) (ruleName : String) (fuel : Nat)
    (input : List Char) : Except String (Option (List Char)) :=
  PegModel.recognizeEnv grammar [] fuel (.ref ruleName []) input

/-- Concrete CST rendering stub backed by `CstRender.render`. -/
def renderCst (elements : List CstWrapper.Element) : List Char :=
  CstRender.render elements

/-- Concrete argument diagnostic checker stub backed by `ArgumentDiagnostics.check`. -/
def checkArguments (rules : List ArgumentDiagnostics.Rule)
    (args : List ArgumentDiagnostics.Argument) : List ArgumentDiagnostics.Finding :=
  ArgumentDiagnostics.check rules args

/-- Concrete expression formatter stub backed by `GolemEval.format`. -/
def formatSourceExpr (source : GolemEval.SourceExpr) : GolemEval.SourceExpr :=
  GolemEval.format source

/-- Concrete expression evaluator stub backed by `GolemEval.eval`. -/
def evalSourceExpr (budget : Nat) (env : GolemEval.Environment)
    (source : GolemEval.SourceExpr) : Except GolemEval.Failure GolemEval.Value :=
  GolemEval.eval budget env (GolemEval.parsed source)

/-- Concrete table formatter stub backed by `TableFormat.formatTable`. -/
def formatTableBytes (input : List Char) : List Char :=
  TableFormat.formatTable input

/-- Concrete table reader/validator stub backed by `TableFormat.checkedTableRows`. -/
def readCheckedTable (csv : Bool) (input : List Char) : Except String TableFormat.TableRows :=
  TableFormat.checkedTableRows csv input

/-- Concrete CST round-trip evidence: the ONLY hypothesis pair sufficient on its
    own to prove `I1_I2_render_round_trip` (no claim on I3, I5, or I6-I8). -/
structure RenderRoundTripWitness where
  grammar : PegModel.Grammar
  ruleName : String
  fuel : Nat
  /-- Lossless rendering hypothesis: `renderCst` reproduces the exact slice consumed. -/
  hl : ∀ (front rest : List Char) (children : List CstWrapper.Element),
    parseWithGrammar grammar ruleName fuel (front ++ rest) = .ok (some rest) →
    renderCst (CstWrapper.wrap grammar ruleName (front ++ rest) rest children) = front
  /-- Soundness hypothesis: re-parsing a rendered CST succeeds with zero remainder. -/
  parseSound : ∀ (elements : List CstWrapper.Element),
    parseWithGrammar grammar ruleName fuel (renderCst elements) = .ok (some [])

/-! ## Milestone-1 theorems -/

/-- Invariant 1/2 (provable boundary from `parseSound` + `hl` alone):
    rendering a CST that originated from a successful parse reproduces its
    consumed input, and re-parsing the rendered bytes succeeds with no remainder. -/
theorem I1_I2_render_round_trip (w : RenderRoundTripWitness)
    (front rest : List Char) (children : List CstWrapper.Element)
    (parsed : parseWithGrammar w.grammar w.ruleName w.fuel (front ++ rest) = .ok (some rest)) :
    renderCst (CstWrapper.wrap w.grammar w.ruleName (front ++ rest) rest children) = front ∧
      parseWithGrammar w.grammar w.ruleName w.fuel
        (renderCst (CstWrapper.wrap w.grammar w.ruleName (front ++ rest) rest children)) =
        .ok (some []) :=
  ⟨w.hl front rest children parsed, w.parseSound _⟩

/-- Invariant 2 (concrete expression comment preservation, wired to `GolemEval`):
    formatting a `SourceExpr` preserves comment placement (`withoutWhitespace`). -/
theorem I2_expr_comment_preserved (source : GolemEval.SourceExpr) :
    GolemEval.withoutWhitespace (formatSourceExpr source) =
      GolemEval.withoutWhitespace source :=
  GolemEval.I2_expressionCommentPlacement source

/-- Invariant 3 (concrete expression format idempotence, wired to `GolemEval`):
    formatting a `SourceExpr` twice equals formatting it once. -/
theorem I3_expr_format_idempotent (source : GolemEval.SourceExpr) :
    formatSourceExpr (formatSourceExpr source) = formatSourceExpr source :=
  GolemEval.I3_expressionFormatIdempotent source

/-- Invariant 3 (concrete table format idempotence, wired to `TableFormat`):
    formatting table bytes twice equals formatting them once. -/
theorem I3_table_format_idempotent (input : List Char) :
    formatTableBytes (formatTableBytes input) = formatTableBytes input :=
  TableFormat.tableIdempotent input

/-- Invariant 5 (concrete expression evaluation preservation, wired to `GolemEval`):
    evaluating a `SourceExpr` before and after `formatSourceExpr` produces the
    same value or failure under equal fuel and environment. -/
theorem I5_expr_eval_preserved (budget : Nat) (env : GolemEval.Environment)
    (source : GolemEval.SourceExpr) :
    evalSourceExpr budget env (formatSourceExpr source) =
      evalSourceExpr budget env source :=
  GolemEval.I5_eval_format budget env source

/-- Invariants 6–8 (concrete argument diagnostics order, wired to `ArgumentDiagnostics`):
    `checkArguments` emits findings in source order and reports missing required
    arguments in declaration order. -/
theorem I6_I8_argument_diagnostics_ordered (rules : List ArgumentDiagnostics.Rule)
    (args : List ArgumentDiagnostics.Argument) :
    ArgumentDiagnostics.InSourceOrder (checkArguments rules args) ∧
      ((checkArguments rules args).filter (fun f => f.error == .missing)).map (·.name) =
        (rules.filter (fun r => r.required && !(args.any (fun a => a.name == r.name)))).map (·.name) :=
  ⟨ArgumentDiagnostics.checkInSourceOrder rules args,
    ArgumentDiagnostics.I8_checkedMissingInDeclarationOrder rules args⟩

/-- Invariants 9–10 (concrete table round-trip, wired to `TableFormat`):
    formatting a valid encoded table whose canonical text does not start with
    a BOM (`root ADR 0354`) preserves parsed cell rows. -/
theorem I9_I10_table_round_trip (csv : Bool) (canonical bytes : List Char)
    (encoded : TableFormat.LineEncoding canonical bytes)
    (first : canonical.head? ≠ some TableFormat.bom) :
    readCheckedTable csv (formatTableBytes bytes) = readCheckedTable csv bytes :=
  TableFormat.I9_checkedRowsAfterFormat encoded first csv false

end FullRoundTrip
