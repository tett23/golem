{- | What the tests of golem-eval share: a context to update with record
syntax, and parsing a source as file 1 and evaluating it, with
projections of the result.
-}
module Support
  ( baseCtx,
    evalSource,
    staticCommandDiagnostics,
    evalResult,
    resultBlocks,
    resultBodies,
    diagCodeText,
    diagSite,
    noParams,
    emptyNamespace,
  )
where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Doc.IR (Block, BlockBody, blockBody, docBlocks)
import Golem.Eval.File.Block (evalFile, prepareFileEvaluation)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..), VarImports (..), noPlugins)
import Golem.Eval.Functions (FunctionNamespace (..), Params (..), noFunctions)
import Golem.Parser (parseAst)
import Golem.Parser.AST (File)
import Golem.Parser.SourceSettings (ParagraphSeparator (..), SourceSettings (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Local (noLocalStyles)
import Golem.Project.Style.Types (Style)
import Golem.Syntax

-- | File 1 at ch/01.gm in dev, with the named layout fixtures and no assets or plugins.
baseCtx :: EvalContext
baseCtx =
  EvalContext
    { ctxFile = FileId 1,
      ctxPath = "ch/01.gm",
      ctxProfile = Dev,
      ctxMeta = Map.empty,
      ctxVars = Map.empty,
      ctxImports = ResolvedImports Map.empty,
      ctxSwatches = Set.empty,
      ctxCharStyles = Set.empty,
      ctxParaStyles = Map.empty,
      ctxDefaultKenten = "sesame",
      ctxCiteKeys = Set.empty,
      ctxAssets = Map.empty,
      ctxPlugins = noPlugins,
      -- the tests are written in the blank-line style, the default before docs/adr/0193
      ctxSource = SourceSettings BlankLineSeparated,
      ctxStyle = layoutFixtures,
      ctxLocalStyles = noLocalStyles,
      ctxFunctions = noFunctions,
      ctxMathEnabled = False,
      ctxBuiltinImport = Nothing,
      ctxBuiltinTable = Nothing,
      ctxBuiltinSet = Nothing,
      ctxBuiltinBody = Nothing,
      ctxBuiltinFrameValue = Nothing,
      ctxBuiltinPrintings = Nothing,
      ctxBuiltinNote = Nothing,
      ctxBuiltinNoteRef = Nothing,
      ctxBuiltinStyle = Nothing
    }

-- | The frame and separator names used by tests concerned with other behavior.
layoutFixtures :: Style
layoutFixtures =
  either (error . show) id
    $ parseStyle (FileId 9)
    $ foldMap frame ["box", "f", "first", "photo", "second", "side", "x"]
      <> foldMap separator ["s", "x"]
  where
    frame name = "[frames." <> name <> "]\nx = \"0pt\"\ny = \"0pt\"\nwidth = \"36pt\"\nheight = \"24pt\"\n"
    separator name = "[separators." <> name <> "]\nkind = \"blank\"\nlines = 1\n"

-- | Inspect the source findings before running the evaluation continuation.
staticCommandDiagnostics :: EvalContext -> File -> [Diagnostic]
staticCommandDiagnostics ctx file = fst (prepareFileEvaluation ctx file)

{- | Parses the source as file 1 and evaluates it in the context: the
diagnostics of the parser followed by those of the evaluator, and the
result.
-}
evalSource :: EvalContext -> Text -> ([Diagnostic], EvalResult)
evalSource c src =
  let (file, _, pds) = parseAst (FileId 1) src
      r = evalFile c file
   in (pds <> erDiagnostics r, r)

-- | The result of 'evalSource' alone.
evalResult :: EvalContext -> Text -> EvalResult
evalResult c = snd . evalSource c

resultBlocks :: EvalResult -> [Block]
resultBlocks = docBlocks . erDocument

resultBodies :: EvalResult -> [BlockBody]
resultBodies = map blockBody . resultBlocks

diagCodeText :: Diagnostic -> Text
diagCodeText d = let DiagnosticCode x = diagCode d in x

-- | The code, message, start and end of a diagnostic (golem-eval ADR 0003).
diagSite :: Diagnostic -> (Text, Text, Int, Int)
diagSite d = (diagCodeText d, diagMessage d, spanStart (diagSpan d), spanEnd (diagSpan d))

-- | What a function that takes no arguments takes (moved from src, root ADR 0495 I3).
noParams :: Params
noParams = Params [] Nothing []

-- | A namespace of no functions, to update with record syntax (moved from src, root ADR 0495 I3).
emptyNamespace :: FunctionNamespace
emptyNamespace = FunctionNamespace Map.empty Map.empty Map.empty Map.empty
