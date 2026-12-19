{- | The overridden built-in commands do not run the bundled entries (root
ADR 0611 I3): each hook of the bundled commands that 'withBundledCommands'
sets is wrapped to record its name when the evaluation calls it, and a
call of an overridden name records nothing.
-}
module BundledSpec (bundledTests) where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (Block (..), BlockBody (..), InlineF (..), docBlocks)
import Golem.Eval.Builtin (OverridableBlock (..))
import Golem.Eval.File.Block (evalFile)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..), PluginBlockCommand (..), PluginHook (..), VarImports (..), noPlugins, report)
import Golem.Eval.Functions (ArgType (..), BlockFunction (..), FunctionNamespace (..), FunctionTable (..), Params (..), noFunctions)
import Golem.Evaluate.Bundled (withBundledCommands)
import Golem.Parser (parseAst)
import Golem.Parser.SourceSettings (ParagraphSeparator (..), SourceSettings (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Local (noLocalStyles)
import Golem.Project.Style.Resolve (paraLineBreaks)
import Golem.Project.Style.Types (defaultStyle)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | File 1 at ch/01.gm in dev, with no assets, plugins or functions.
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
      ctxSource = SourceSettings BlankLineSeparated,
      ctxStyle = defaultStyle,
      ctxLocalStyles = noLocalStyles,
      ctxFunctions = noFunctions,
      ctxBuiltinImport = Nothing,
      ctxBuiltinTable = Nothing,
      ctxBuiltinSet = Nothing,
      ctxBuiltinBody = Nothing,
      ctxBuiltinFrameValue = Nothing,
      ctxBuiltinPrintings = Nothing,
      ctxBuiltinNote = Nothing,
      ctxBuiltinNoteRef = Nothing,
      ctxBuiltinStyle = Nothing,
      ctxMathEnabled = False
    }

-- | The message of a record: the diagnostic a wrapped hook reports before it runs.
recordMessage :: Text
recordMessage = "bundled entry: "

{- | The bundled commands of the product, each hook wrapped to report a
notice of its name before it runs.
-}
recording :: EvalContext -> EvalContext
recording c =
  let b = withBundledCommands c
      mark sp name = report (diagnostic "G00000" Notice sp (recordMessage <> name))
   in b
        { ctxBuiltinImport = fmap (\f sp l k -> mark sp "import" >> f sp l k) (ctxBuiltinImport b),
          ctxBuiltinTable = fmap (\f sp r -> mark sp "table" >> f sp r) (ctxBuiltinTable b),
          ctxBuiltinSet = fmap (\f sp m -> mark sp "set" >> f sp m) (ctxBuiltinSet b),
          ctxBuiltinBody = fmap (\f sp l k -> mark sp "body" >> f sp l k) (ctxBuiltinBody b),
          ctxBuiltinFrameValue = fmap (\f sp n m -> mark sp "frame" >> f sp n m) (ctxBuiltinFrameValue b),
          ctxBuiltinPrintings = fmap (\f sp x y -> mark sp "printings" >> f sp x y) (ctxBuiltinPrintings b),
          ctxBuiltinNote = fmap (\f sp m -> mark sp "note" >> f sp m) (ctxBuiltinNote b),
          ctxBuiltinNoteRef = fmap (\f sp m -> mark sp "note reference" >> f sp m) (ctxBuiltinNoteRef b),
          ctxBuiltinStyle = fmap (\f sp k run -> mark sp "style" >> f sp k run) (ctxBuiltinStyle b)
        }

-- | The records of an evaluation, in order, and the other diagnostics' codes.
evaluate :: EvalContext -> Text -> ([Text], [Text], EvalResult)
evaluate c src =
  let (file, _, pds) = parseAst (FileId 1) src
      r = evalFile (recording c) file
      ds = pds <> erDiagnostics r
   in ( [m | d <- ds, Just m <- [T.stripPrefix recordMessage (diagMessage d)]],
        [code | d <- ds, not (recordMessage `T.isPrefixOf` diagMessage d), let DiagnosticCode code = diagCode d],
        r
      )

-- | A block command table of functions/t.emet, which puts out a paragraph F:table.
tableNs :: FunctionTable
tableNs = FunctionTable (Map.fromList [("functions/t.emet", ns)]) False Set.empty
  where
    ns = FunctionNamespace Map.empty (Map.fromList [("table", fn)]) Map.empty Map.empty
    fn = BlockFunction (Params [] (Just ArgString) []) False False "" (\_ _ _ sp -> Right [paragraph sp "F:table"])

-- | A plugin that overrides the block table with a paragraph PLUGIN.
tablePlugin :: PluginHook
tablePlugin = noPlugins {phBlockOverrides = Map.fromList [(BlockTable, PluginBlockCommand (\_ body sp -> Right (paragraph sp "PLUGIN" : body, Map.empty, [])))]}

-- | A block command style of functions/s.emet, which puts out a paragraph F:style.
styleNs :: FunctionTable
styleNs = FunctionTable (Map.fromList [("functions/s.emet", ns)]) False Set.empty
  where
    ns = FunctionNamespace Map.empty (Map.fromList [("style", fn), ("emit", emitFn)]) Map.empty Map.empty
    fn = BlockFunction (Params [] (Just ArgString) []) False True "" (\_ _ _ sp -> Right [paragraph sp "F:style"])
    emitFn = BlockFunction (Params [] Nothing []) False False "" (\_ _ _ sp -> Right [paragraph sp "E"])

-- | A plugin that overrides the block style with a paragraph PLUGIN:style.
stylePlugin :: PluginHook
stylePlugin = noPlugins {phBlockOverrides = Map.fromList [(BlockStyle, PluginBlockCommand (\_ body sp -> Right (paragraph sp "PLUGIN:style" : body, Map.empty, [])))]}

-- | A style.toml with a quote style whose next-style is after, and a line style thin.
styleFixture :: EvalContext
styleFixture =
  let st =
        either
          (error . show)
          id
          ( parseStyle
              (FileId 9)
              "[paragraph-styles.quote]\nindent = \"2zw\"\nnext-style = \"after\"\n\n[paragraph-styles.after]\nindent = \"1zw\"\n\n[headings.1]\nsize = \"10pt\"\nparagraph-style = \"quote\"\n\n[line-styles.thin]\nweight = \"1pt\"\n"
          )
   in baseCtx {ctxStyle = st, ctxParaStyles = paraLineBreaks st}

paragraph :: SrcSpan -> Text -> Block
paragraph sp t = Block sp Nothing Nothing (Paragraph Nothing [Text sp t])

texts :: EvalResult -> [Text]
texts r = [T.concat [t | Text _ t <- is] | Block _ _ _ (Paragraph _ is) <- docBlocks (erDocument r)]

bundledTests :: TestTree
bundledTests =
  testGroup
    "the overridden built-in commands and the bundled entries (root ADR 0611)"
    [ testCase "root ADR 0611 I3: without an override, @table runs the bundled entry once" $ do
        let (records, _, _) = evaluate baseCtx "@table a.tsv\n"
        records @?= ["table"],
      testCase "root ADR 0611 I3: @table after { table } listed calls the function and records no bundled entry" $ do
        let listed = "@import functions/t.emet { table }\n\n"
            c = baseCtx {ctxFunctions = tableNs}
            (withCall, codes, r) = evaluate c (listed <> "@table a.tsv\n")
            (withoutCall, _, _) = evaluate c listed
        texts r @?= ["F:table"]
        codes @?= []
        -- the @table call adds no record to those of the @import line
        withCall @?= withoutCall
        assertBool "no table entry" ("table" `notElem` withCall),
      testCase "root ADR 0611 I3: block-overrides = [\"table\"] of a plugin: @table of two files is the plugin's, with no bundled entry" $
        mapM_
          ( \(fid, path) -> do
              let c = baseCtx {ctxPlugins = tablePlugin, ctxFile = FileId fid, ctxPath = path}
                  (records, codes, r) = evaluate c "@table a.tsv\n"
              (path, texts r, codes, records) @?= (path, ["PLUGIN"], [], [])
          )
          [(1, "ch/01.gm"), (2, "ch/02.gm")],
      testCase "root ADR 0739 I4: without an override, @style runs the bundled entry across all 4 paths" $ do
        let c = styleFixture {ctxFunctions = styleNs}
            (rPara, _, _) = evaluate c "@style quote\n本文\n"
            (rTable, _, _) = evaluate c "@style default\n| a |\n|---|\n| 1 |\n"
            (rPath, _, _) = evaluate c "@style thin\n@path \"M 0 0 L 1 1\" width=\"1pt\" height=\"1pt\"\n"
            (rCmd, _, _) = evaluate c "@import functions/s.emet { emit }\n\n@style quote\n@emit\n"
        rPara @?= ["style"]
        rTable @?= ["style"]
        rPath @?= ["style"]
        assertBool ("expected style entry for command output, got: " <> show rCmd) ("style" `elem` rCmd),
      testCase "root ADR 0739 I4: overriding style skips bundled entry and keeps next-style built-in" $ do
        let listed = "@import functions/s.emet { style }\n\n"
            c = styleFixture {ctxFunctions = styleNs}
            (withCall, codes, r) = evaluate c (listed <> "@style quote\n本文\n")
            (withoutCall, _, _) = evaluate c listed
        texts r @?= ["F:style"]
        codes @?= []
        withCall @?= withoutCall
        assertBool "no style entry" ("style" `notElem` withCall)
        let (pluginRecords, pluginCodes, pluginResult) = evaluate (styleFixture {ctxPlugins = stylePlugin}) "@style quote\n本文\n"
        texts pluginResult @?= ["PLUGIN:style", "本文"]
        pluginCodes @?= []
        pluginRecords @?= []
        let (nextRecords, nextCodes, nextResult) = evaluate (styleFixture {ctxFunctions = styleNs}) (listed <> "# 見出し\n\n続き\n")
            nextParas = [st | Block _ _ _ (Paragraph st _) <- docBlocks (erDocument nextResult)]
        nextCodes @?= []
        nextParas @?= [Just "after"]
        assertBool ("expected built-in style entry for next-style, got: " <> show nextRecords) ("style" `elem` nextRecords)
    ]
