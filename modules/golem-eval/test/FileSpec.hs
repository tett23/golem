module FileSpec (tests) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.Either (lefts)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (nub, sort)
import Data.Map.Lazy qualified as ML
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, maybeToList)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Void (absurd)
import Golem.Doc.Cbor (encodeDocument)
import Golem.Doc.IR
import Golem.Doc.Plain (inlineTextWith)
import Golem.Doc.Validate (validateDocument)
import Golem.Eval.Builtin (BuiltinInline (..), builtinBlockCommands, pluginCommandName)
import Golem.Eval.File.Block (evalFile)
import Golem.Eval.File.Context (Asset (..), EvalContext (..), EvalResult (..), PluginBlockCommand (..), PluginCommand (..), PluginHook (..), Usage (..), VarImports (..), kentenShapes, noPlugins)
import Golem.Eval.Number (renderIRNumber)
import Golem.Eval.Value
import Golem.Parser (parse, parseAst)
import Golem.Parser.Anchor (resolveAnchorV1)
import Golem.Parser.Lower (lower)
import Golem.Parser.SourceSettings
import Golem.Project.Imports (importsOf)
import Golem.Project.Paths (PathError (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Resolve (paraLineBreaks)
import Golem.Project.Style.Types (LineBreaks (..), RegexStyleDef (..), Style (..), dimToSp, parseDim)
import Golem.Syntax
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import System.IO.Unsafe (unsafePerformIO)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

ctx :: EvalContext
ctx =
  baseCtx
    { ctxMeta = Map.fromList [("title", VString "本の題")],
      ctxImports = ResolvedImports (Map.fromList [("common/values.gm", Map.fromList [("price", VInt 100)])]),
      ctxSwatches = Set.fromList ["accent"],
      ctxCharStyles = Set.fromList ["term", "strong", "bold", "italic"],
      ctxParaStyles = Map.fromList [("body", JoinLines), ("verse", KeepLines), ("caption", JoinLines), ("sidenote", JoinLines), ("quote", JoinLines)],
      ctxCiteKeys = Set.fromList ["knuth1981"],
      ctxAssets =
        Map.fromList
          [ ("images/a.png", AssetPresent),
            ("images/a.pdf", AssetPresent),
            ("images/a.PDF", AssetPresent),
            ("images/a.gif", AssetPresent),
            ("images/b.pdf", AssetPresent),
            ("images/b.svg", AssetPresent),
            ("images/b.jpg", AssetPresent),
            ("data.csv", AssetText (FileId 21) "a,b\n1,\"x,y\"\n"),
            ("src/Main.hs", AssetText (FileId 22) "l1\nl2\nl3\n"),
            ("x.hs", AssetText (FileId 23) (T.unlines ["line " <> T.pack (show i) | i <- [1 :: Int .. 25]])),
            ("empty.csv", AssetText (FileId 24) ""),
            ("blank.csv", AssetText (FileId 25) "\n\n"),
            ("ragged.csv", AssetText (FileId 26) "a,b\n1\n"),
            ("ctl.csv", AssetText (FileId 27) "a,b\n1,x\STXy\n"),
            ("ctl.hs", AssetText (FileId 28) "l1\nl\ETX2\n"),
            ("tab.hs", AssetText (FileId 29) "a\tb\nc\n"),
            ("/tmp/a.png", AssetInvalid Absolute),
            ("https://example.com/a.png", AssetInvalid Url),
            ("../outside.txt", AssetInvalid EscapesRoot),
            ("gone.txt", AssetInvalid Missing)
          ]
    }

run :: EvalContext -> Text -> ([BlockBody], [Text])
run c src = let (ds, r) = evalSource c src in (resultBodies r, map diagCodeText ds)

body :: Text -> [BlockBody]
body = fst . run ctx

errs :: Text -> [Text]
errs = snd . run ctx

-- | The code, message, start and end of each diagnostic (golem-eval ADR 0003).
diags :: Text -> [(Text, Text, Int, Int)]
diags = diagsWith ctx

diagsWith :: EvalContext -> Text -> [(Text, Text, Int, Int)]
diagsWith c = map diagSite . fst . evalSource c

-- | A PNG figure of images/a.png with the alt text x.
fig0 :: Figure
fig0 = Figure (FigureFile "images/a.png") Nothing "x" Nothing Nothing [] Nothing False False Nothing noPlacement

-- | The diagnostics golem-project's importsOf gives the @import of a source (golem-project ADR 0006).
importSites :: Text -> [(Text, Text, Int, Int)]
importSites src = let (file, _, _) = parseAst (FileId 1) src in map diagSite (lefts (importsOf file))

-- | The start and end of each G02114 (docs/adr ADR 0112, ADR 0143).
g02114At :: Text -> [(Int, Int)]
g02114At src = [(st, e) | (c, _, st, e) <- diags src, c == "G02114"]

-- | The start and end of each G02113 (docs/adr ADR 0111).
g02113At :: Text -> [(Int, Int)]
g02113At src = [(st, e) | (c, _, st, e) <- diags src, c == "G02113"]

-- | The start and end of the first occurrence of @a@ in an ASCII source.
spanOf :: Text -> Text -> (Int, Int)
spanOf src a = let n = T.length (fst (T.breakOn a src)) in (n, n + T.length a)

-- | 'ctx' with the files a.txt and b.txt, made by @f@ from their contents (ADR 0341 I2).
abCtx :: (Asset -> Asset) -> EvalContext
abCtx f = ctx {ctxAssets = ML.insert "a.txt" (f (AssetText (FileId 40) "x\n")) (ML.insert "b.txt" (f (AssetText (FileId 41) "y\n")) (ctxAssets ctx))}

-- | How many of a.txt and b.txt the evaluation of a source asks for (ADR 0341 I2).
listingRequests :: Text -> IO Int
listingRequests src = do
  ref <- newIORef (0 :: Int)
  let counted a = unsafePerformIO (modifyIORef' ref (+ 1) >> pure a)
  _ <- evaluate (length (show (run (abCtx counted) src)))
  readIORef ref

-- | 'ctx' with the tables a.csv and b.csv, made by @f@ from their contents (ADR 0343 I2).
abTableCtx :: (Asset -> Asset) -> EvalContext
abTableCtx f = ctx {ctxAssets = ML.insert "a.csv" (f (AssetText (FileId 42) "h\nx\n")) (ML.insert "b.csv" (f (AssetText (FileId 43) "h\ny\n")) (ctxAssets ctx))}

-- | How many of a.csv and b.csv the evaluation of a source asks for (ADR 0343 I2).
tableRequests :: Text -> IO Int
tableRequests src = do
  ref <- newIORef (0 :: Int)
  let counted a = unsafePerformIO (modifyIORef' ref (+ 1) >> pure a)
  _ <- evaluate (length (show (run (abTableCtx counted) src)))
  readIORef ref

-- | The code and message of each diagnostic.
msgs :: Text -> [(Text, Text)]
msgs src = [(c, m) | (c, m, _, _) <- diags src]

-- | A plugin command that answers PLUGIN at the call.
pluginOutput :: PluginCommand
pluginOutput = PluginCommand (\_ _ sp -> Right ([Text sp "PLUGIN"], []))

{- | A block command that answers a table of its arguments: a row of each
key (or -) and value, and a paragraph of each block of its body.
-}
gridCommand :: PluginBlockCommand
gridCommand = PluginBlockCommand $ \args bodyBlocks sp ->
  Right
    ( Block sp Nothing Nothing (TableBlock (plainTable [AlignDefault, AlignDefault] [[Text sp "k"], [Text sp "v"]] [[[Text sp (argKey a)], [Text sp (T.pack (show (pluginArgValue a)))]] | a <- args])) : bodyBlocks,
      Map.empty,
      [diagnostic "grid-called" Warning sp "grid"]
    )
  where
    argKey = \case
      PluginKeyword k _ -> k
      PluginPositional _ -> "-"

gridHook :: PluginHook
gridHook = noPlugins {phBlocks = Map.fromList [("grid", gridCommand)]}

-- | Block commands of plugins (docs/adr/0122).
pluginBlockTests :: TestTree
pluginBlockTests =
  testGroup
    "block commands of plugins (docs/adr/0122)"
    [ testCase "@name calls the block command of a plugin with its arguments, keys kept" $ do
        let (bs, ds) = run ctx {ctxPlugins = gridHook} "@grid sales align=left\n"
        ds @?= ["grid-called"]
        case bs of
          [TableBlock Table {tableRows = rows}] -> map (map stripSpans) rows @?= [[["-"], ["VString \"sales\""]], [["align"], ["VString \"left\""]]]
          other -> assertFailure (show other),
      testCase "spread arguments reach a block command expanded (docs/adr/0112)" $ do
        let (bs, ds) = run ctx {ctxPlugins = gridHook} "@grid *[[\"sales\"]] **[{align: \"left\"}]\n"
        ds @?= ["grid-called"]
        case bs of
          [TableBlock Table {tableRows = rows}] -> map (map stripSpans) rows @?= [[["-"], ["VString \"sales\""]], [["align"], ["VString \"left\""]]]
          other -> assertFailure (show other),
      testCase "the blocks are at the call" $
        map blockSpan (resultBlocks (evalResult ctx {ctxPlugins = gridHook} "a\n\n@grid\n"))
          @?= [mkSpan (FileId 1) 0 2, mkSpan (FileId 1) 3 9],
      testCase "the body is evaluated and passed" $ do
        let (bs, _) = run ctx {ctxPlugins = gridHook} "@grid\n  本文\n"
        case bs of
          [TableBlock _, Paragraph Nothing is] -> stripSpans is @?= ["本文"]
          other -> assertFailure (show other),
      testCase "a block command in a list item" $ do
        let (bs, ds) = run ctx {ctxPlugins = gridHook} "- 項目\n\n  @grid\n"
        ds @?= ["grid-called"]
        case bs of
          [BulletList [ListItem _ [_, Block _ _ _ (TableBlock _)]]] -> pure ()
          other -> assertFailure (show other),
      testCase "@label gives the label to the first block" $
        map blockLabel (resultBlocks (evalResult ctx {ctxPlugins = gridHook} "@label t\n@grid\n")) @?= [Just "t"],
      testCase "an unknown block command is still G02009, and [grid] is G02022" $ do
        diagsWith ctx {ctxPlugins = gridHook} "@nope\n" @?= [("G02009", "未知のブロックコマンドです: @nope", 1, 5)]
        map (\(c, _, _, _) -> c) (diagsWith ctx {ctxPlugins = gridHook} "[grid]\n") @?= ["G02022"],
      testCase "an argument beyond int64 is G02091 and the command is not called" $
        run ctx {ctxPlugins = gridHook} "@grid [= 2 ** 63]\n" @?= ([], ["G02091"]),
      testCase "the errors of the call are reported and give no blocks" $ do
        let failing = noPlugins {phBlocks = Map.fromList [("grid", PluginBlockCommand (\_ _ sp -> Left [diagnostic "G06009" Error sp "x"]))]}
        run ctx {ctxPlugins = failing} "@grid\n" @?= ([], ["G06009"]),
      -- docs/adr/0123
      testCase "a figure of a plugin keeps its image and goes through the checks of @figure" $ do
        let src = "golem-plugin-image://00.svg"
            drawn f = noPlugins {phBlocks = Map.fromList [("chart", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (FigureBlock (f sp))], Map.fromList [(src, "<svg/>")], [])))]}
            plain sp = Figure (FigureFile src) Nothing "棒グラフ" Nothing Nothing [Block sp Nothing Nothing (Paragraph Nothing [Text sp "図"])] Nothing False False Nothing noPlacement
            r = evalResult ctx {ctxPlugins = drawn plain} "@label c\n@chart\n"
        map blockLabel (resultBlocks r) @?= [Just "c"]
        map blockBody (resultBlocks r) @?= [FigureBlock (plain (mkSpan (FileId 1) 9 16))]
        erImages r @?= Map.fromList [(src, "<svg/>")]
        -- wrapped without a width: G02031 at the call, and no figure, as @figure
        diagsWith ctx {ctxPlugins = drawn (\sp -> (plain sp) {figWrap = Just WrapEnd})} "@chart\n" @?= [("G02031", "回り込む図版には width が必要です", 0, 7)]
        fst (run ctx {ctxPlugins = drawn (\sp -> (plain sp) {figWrap = Just WrapEnd})} "@chart\n") @?= []
        -- turned and wrapped: G02312 (root ADR 0524 I3)
        map (\(c, _, _, _) -> c) (diagsWith ctx {ctxPlugins = drawn (\sp -> (plain sp) {figWrap = Just WrapEnd, figWidth = Just "50%", figRotate = True})} "@chart\n") @?= ["G02312"]
        -- a page of a figure that is not PDF: G02171 (root ADR 0547)
        map (\(c, _, _, _) -> c) (diagsWith ctx {ctxPlugins = drawn (\sp -> (plain sp) {figPage = Just 2})} "@chart\n") @?= ["G02171"],
      testCase "the image of a figure that fails the checks is not kept" $ do
        let src = "golem-plugin-image://00.svg"
            drawn = noPlugins {phBlocks = Map.fromList [("chart", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (FigureBlock (Figure (FigureFile src) Nothing "x" (Just WrapEnd) Nothing [] Nothing False False Nothing noPlacement))], Map.fromList [(src, "<svg/>")], [])))]}
        erImages (evalResult ctx {ctxPlugins = drawn} "@chart\n") @?= Map.empty,
      testCase "a paragraph style in the caption of a figure of a plugin is G02013 and is dropped, as @figure" $ do
        let src = "golem-plugin-image://00.svg"
            styled sp = Figure (FigureFile src) Nothing "x" Nothing Nothing [Block sp Nothing Nothing (Paragraph (Just "quote") [Text sp "図"])] Nothing False False Nothing noPlacement
            hook = noPlugins {phBlocks = Map.fromList [("chart", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (FigureBlock (styled sp))], Map.fromList [(src, "<svg/>")], [])))]}
            (bs, ds) = run ctx {ctxPlugins = hook} "@chart\n"
        ds @?= ["G02013"]
        case bs of
          [FigureBlock f] -> map blockBody (figCaption f) @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 7) "図"]]
          other -> assertFailure (show other),
      testCase "a paragraph style the file does not define is G02047" $ do
        let styled = noPlugins {phBlocks = Map.fromList [("grid", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (Paragraph (Just "nope") [])], Map.empty, [])))]}
        snd (run ctx {ctxPlugins = styled} "@grid\n") @?= ["G02047"],
      -- set is the name of @set name = 式, which the parser reads apart
      testCase "no name of builtinBlockCommands but set is an unknown block command" $
        mapM_ (\n -> assertBool (T.unpack n) ("G02009" `notElem` snd (run ctx {ctxPlugins = gridHook} ("@" <> n <> "\n")))) (filter (/= "set") builtinBlockCommands)
    ]

paraInlines :: BlockBody -> Maybe [Inline]
paraInlines = \case
  Paragraph _ is -> Just is
  _ -> Nothing

stripSpans :: [Inline] -> [Text]
stripSpans = concatMap go
  where
    go = \case
      Text _ t -> [t]
      CharStyle _ n xs -> ("<" <> n <> ">") : stripSpans xs
      LineBreak _ -> ["<br>"]
      Note _ n _ bs -> ("<note " <> tshow n <> ">") : stripSpans (concat (noteParagraphs bs))
      Ruby _ _ a -> ["<ruby " <> T.concat (stripSpans (map (fmap absurd) (raBase a))) <> ">"]
      Tcy _ (TcyLiteral t) -> ["<tcy literal " <> t <> ">"]
      Tcy _ (TcyNumber q) -> ["<tcy number " <> renderIRNumber q <> ">"]
      Number _ n st -> ["<number " <> renderIRNumber n <> " " <> tshow st <> ">"]
      Ref _ k l -> ["<ref " <> tshow k <> " " <> l <> ">"]
      Deferred _ _ -> ["<deferred>"]
      other -> [tshow other]
    tshow :: (Show a) => a -> Text
    tshow = T.pack . show

-- | The paragraphs of a verse: each a list of lines (split at line breaks).
verseOf :: Text -> [[[Text]]]
verseOf src = map stanza (body src)
  where
    stanza = \case
      Paragraph (Just "verse") is -> map stripSpans (splitBreaks is)
      other -> error (show other)
    splitBreaks is = case break isBreak is of
      (l, []) -> [l]
      (l, _ : rest) -> l : splitBreaks rest
    isBreak = \case
      LineBreak _ -> True
      _ -> False

paraOf :: Text -> [Text]
paraOf src = case body src of
  [Paragraph Nothing is] -> stripSpans is
  other -> error (show other)

-- | The texts of each paragraph.
paraTexts :: Text -> [[Text]]
paraTexts src = [stripSpans is | Paragraph _ is <- body src]

-- | The texts of each paragraph of a verse, with their spans.
verseTexts :: Text -> [[(Text, Int, Int)]]
verseTexts src = [[(t, spanStart tsp, spanEnd tsp) | Text tsp t <- is] | Paragraph (Just "verse") is <- body src]

-- | The notices of a source: code, message, start and end.
notices :: Text -> [(Text, Text, Int, Int)]
notices src = [d | d@(c, _, _, _) <- diags src, c `elem` ["G02064", "G02079"]]

fst3 :: (a, b, c) -> a
fst3 (a, _, _) = a

fst4 :: (a, b, c, d) -> a
fst4 (a, _, _, _) = a

-- | The rubies of a paragraph: the base and the reading of each (root ADR 0511).
rubiesOf :: Text -> [([Text], Text)]
rubiesOf src = case body src of
  [Paragraph Nothing is] -> [(baseText (raBase a), raReading a) | Ruby _ _ a <- is]
  other -> error (show other)
  where
    baseText :: [InlineNoRuby] -> [Text]
    baseText = concatMap $ \case
      Text _ t -> [t]
      CharStyle _ n xs -> ("<" <> n <> ">") : baseText xs
      other -> [T.pack (show other)]

-- | The index entries of a paragraph.
indexOf :: Text -> [([Text], [Text], IndexKind)]
indexOf src = case body src of
  [Paragraph Nothing is] -> [(map (foldMap (inlineTextWith renderIRNumber)) ts, rs, k) | IndexMark _ (IndexEntry ts rs k) <- is]
  other -> error (show other)

-- | Escaped characters (golem-parser ADR 0010).
escapeTests :: TestTree
escapeTests =
  testGroup
    "escaped characters (golem-parser ADR 0010)"
    [ testCase "root ADR 0379 I1, root ADR 0511 I1: a reading on each side" $
        errs "[ruby とうきょう other=Tokyo: 東京]\n" @?= [],
      testCase "root ADR 0379 I1, root ADR 0511 I3: side=both and an empty other are rejected" $ do
        errs "[ruby とう side=both: 東]\n" @?= ["G02157"]
        errs "[ruby とう other=\"\": 東]\n" @?= ["G02317"],
      testCase "root ADR 0379 I1: invalid inline options fail at the ruby" $ do
        mapM_ (\arg -> errs ("[ruby とう " <> arg <> ": 東]\n") @?= ["G02157"]) ["side=left", "overhang-side=left", "size=0pt", "size=-1pt", "size=nan", "align=left", "nosuch=x"]
        errs "[ruby とう side=after overhang-side=end size=0.75zw align=start: 東]\n" @?= [],
      testCase "root ADR 0379 I1: dimensions that cannot cross the IR boundary are G02091" $
        mapM_ (\size -> errs ("[ruby かん size=" <> size <> ": 漢]\n") @?= ["G02091"]) ["140737488355328pt", "9223372036854775808zw", "0.00000000000000000001zw"],
      testCase "root ADR 0379 I1: invalid options and missing readings keep the manuscript span" $
        mapM_ (\command -> [(a, b) | (_, _, a, b) <- diags ("head " <> command <> "\n")] @?= [(5, 5 + T.length command)]) ["[ruby b size=0pt: a]", "[ruby b side=both: a]"],
      testCase "root ADR 0379 I1: kenten is accepted independently in both readings" $
        errs "[ruby [kenten: とう] other=[kenten shape=dot: East]: 東]\n" @?= [],
      testCase "\\/ in the base of a ruby is a / of the base" $ do
        rubiesOf "[ruby えー: a\\/b]\n" @?= [(["a/b"], "えー")]
        errs "[ruby えー: a\\/b]\n" @?= [],
      testCase "root ADR 0511 I7: a / of the base and the reading is a /" $ do
        rubiesOf "[ruby \"かん/じ\": 漢字]\n" @?= [(["漢字"], "かん/じ")]
        rubiesOf "[ruby かんじ: [bold: 漢/字]]\n" @?= [(["<bold>", "漢/字"], "かんじ")],
      testCase "a / in the value of an expression is a /" $ do
        rubiesOf "[ruby えー: [= \"a/b\"]]\n" @?= [(["a/b"], "えー")]
        errs "[ruby えー: [= \"a/b\"]]\n" @?= [],
      testCase "\\/ in the term of an index is a /" $ do
        indexOf "[index reading=えー: a\\/b]\n" @?= [(["a/b"], ["えー"], IndexPoint)]
        errs "[index reading=えー: a\\/b]\n" @?= []
        indexOf "[index reading=くみはん sub=和文 sub-reading=わぶん: 組版]\n" @?= [(["組版", "和文"], ["くみはん", "わぶん"], IndexPoint)],
      testCase "the IR of escaped text is as before: one text, one span" $
        case body "a\\[b\\\\c\n" of
          [Paragraph Nothing [Text sp t]] -> (t, spanStart sp, spanEnd sp) @?= ("a[b\\c", 0, 7)
          other -> assertFailure (show other)
    ]

-- | The characters that cannot be written to the output are G02089 (docs/adr ADR 0042).
outputCharTests :: TestTree
outputCharTests =
  testGroup
    "characters that cannot be written to the output (docs/adr ADR 0042)"
    [ testCase "U+0001 in a paragraph is G02089 at the text of the paragraph" $
        [(c, s, e, "U+0001" `T.isInfixOf` m) | (c, m, s, e) <- diags "前\SOH後\n"] @?= [("G02089", 0, 7, True)],
      testCase "one G02089 for each string, with the first character" $
        [(c, "U+0001" `T.isInfixOf` m) | (c, m, _, _) <- diags "a\SOHb\USc\n\n# d\SOe\n"] @?= [("G02089", True), ("G02089", False)],
      testCase "U+0002 in a cell of a table file is G02089" $
        [(c, "U+0002" `T.isInfixOf` m) | (c, m, _, _) <- diags "@table ctl.csv\n"] @?= [("G02089", True)],
      testCase "U+0003 in the file of @listing is G02089" $
        [(c, "U+0003" `T.isInfixOf` m) | (c, m, _, _) <- diags "@listing ctl.hs\n"] @?= [("G02089", True)],
      testCase "a tab and a newline pass" $ do
        errs "@listing tab.hs\n" @?= []
        errs "a\tb\n" @?= [],
      testCase "U+007F and U+0085 pass" $
        errs "a\DELb\x85\&c\n" @?= []
    ]

evalOriginSource :: EvalContext -> Text -> EvalResult
evalOriginSource c source =
  let fid = ctxFile c
   in evalFile c (lower fid (fst (parse fid source)))

ranges :: SrcSpan -> Text -> [Maybe (Int, Int)]
ranges sp = map (fmap (\range -> (spanStart range, spanEnd range))) . sourceCharacters sp

sourced :: [(Int, Int)] -> [Maybe (Int, Int)]
sourced = map Just

tests :: TestTree
tests =
  testGroup
    "file evaluation, S0 (ADR 0002)"
    [ testCase "root ADR 0663 I2, I4: written character ranges survive escaping and the removal of a soft break" $ do
        let source = "か\x3099\\[😀\nか\x3099😀\n"
            result = evalOriginSource ctx source
        encodeDocument (erDocument result) @?= encodeDocument (erDocument (evalResult ctx source))
        case resultBodies result of
          [Paragraph _ [Text sp text]] -> do
            text @?= "か\x3099[😀か\x3099😀"
            ranges sp text @?= sourced [(0, 3), (3, 6), (6, 8), (8, 12), (13, 16), (16, 19), (19, 23)]
            let positions = catMaybes (sourceCharacters sp text)
                index = mkLineIndex source
            map (offsetToUtf16LineCol index . spanStart) positions
              @?= [LineCol 0 0, LineCol 0 1, LineCol 0 2, LineCol 0 4, LineCol 1 0, LineCol 1 1, LineCol 1 2]
            forM_ positions $ \origin -> case spanSourceNode origin of
              Just (SourceNode path nodeRange) -> do
                path @?= [AnchorStep "NParagraph" 0]
                assertBool "the original character is inside the CST node" (spanContains nodeRange origin)
                resolveAnchorV1 (TE.encodeUtf8 source) path @?= Just (spanStart nodeRange, spanEnd nodeRange)
              Nothing -> assertFailure "missing CST node"
          other -> assertFailure (show other),
      testCase "root ADR 0663 I2, I4: an expression has no written character mixed with repeated prose" $
        case resultBodies (evalOriginSource ctx "x[= \"x\"]x\n") of
          [Paragraph _ [Text sp "xxx"]] -> ranges sp "xxx" @?= [Just (0, 1), Nothing, Just (8, 9)]
          other -> assertFailure (show other),
      testCase "root ADR 0663 I2: a ruby preserves the ranges of its base and both readings" $
        case resultBodies (evalOriginSource ctx "[ruby よみ other=別: 字字]\n") of
          [Paragraph _ [Ruby sp () annotation]] -> do
            ranges sp (raReading annotation <> fromMaybe "" (raOtherReading annotation)) @?= sourced [(6, 9), (9, 12), (19, 22)]
            case raBase annotation of
              [Text base "字字"] -> ranges base "字字" @?= sourced [(24, 27), (27, 30)]
              other -> assertFailure (show other)
          other -> assertFailure (show other),
      testCase "root ADR 0663 I2, I4: regex styles and initial graphemes slice the source ranges with the text" $ do
        let source = "@style-def regex body pattern=😀 style=bold\n\nか\x3099😀か\x3099\n"
            prefixBytes = BS.length (TE.encodeUtf8 (T.takeWhile (/= '\n') source)) + 2
            at a b = (prefixBytes + a, prefixBytes + b)
        case resultBodies (evalOriginSource ctx source) of
          [Paragraph _ is@[Text _ _, CharStyle _ "bold" [Text emoji "😀"], Text rest _]] -> do
            ranges emoji "😀" @?= sourced [at 6 10]
            ranges rest "か\x3099" @?= sourced [at 10 13, at 13 16]
            case splitInitialText is of
              Just ([Text initial "か\x3099"], CharStyle {} : _) -> ranges initial "か\x3099" @?= sourced [at 0 3, at 3 6]
              other -> assertFailure (show other)
          other -> assertFailure (show other),
      testCase "root ADR 0380 I1: cutting notes and upright prose retain their source text" $ do
        let (ds, result) = evalSource baseCtx "[warichu: 注記][upright: AB]\n"
        map diagCodeText ds @?= []
        case resultBodies result of
          [Paragraph _ [Warichu _ note, Upright _ latin]] -> (note, latin) @?= ("注記", "AB")
          other -> assertFailure (show other),
      verseTests,
      pluginBlockTests,
      outputCharTests,
      printingsTests,
      diagnosticTests,
      settingsTests,
      noticeTests,
      styleTests,
      separatorTests,
      hardBreakTests,
      breakTests,
      pageControlTests,
      blankLineTests,
      stackedLayoutCommandTests,
      codeTests,
      escapeTests,
      duplicateKeyTests,
      argWordTests,
      spreadTests,
      shorthandTests,
      int64Tests,
      channelCommandTests,
      powDiagnosticTests,
      testCase "variables, expressions and meta" $
        paraOf "@set x = 2\n\n[= x * 3] と [= meta.title]\n" @?= ["6 と 本の題"],
      testCase "ADR 0391 I1, I3: @set keeps the value without a notice" $ do
        paraOf "@set x = 2\n\n[= x * 3]\n" @?= ["6"]
        map diagCode (fst (evalSource ctx "@set x = 2\n\n[= x * 3]\n")) @?= []
        errs "@set doc = 1\n" @?= ["G02023"]
        errs "set doc = 1\n" @?= [],
      testCase "ADR 0391 I1, I3: @set x = \"abc\" then [= x] is abc with no diagnostic" $ do
        paraTexts "@set x = \"abc\"\n\n[= x]\n" @?= [["abc"]]
        errs "@set x = \"abc\"\n\n[= x]\n" @?= [],
      testCase "ADR 0391 I1: @set x = without an expression is G01020" $
        nub (errs "@set x =\n") @?= ["G01020"],
      testCase "ADR 0391 I2: set x = \"abc\" is text and [= x] after it is G02002" $ do
        errs "set x = \"abc\"\n\n[= x]\n" @?= ["G02002"]
        take 1 (paraTexts "set x = \"abc\"\n\n[= x]\n") @?= [["set x = \"abc\""]],
      testCase "ADR 0391 I2: set up is easy is text" $ do
        paraTexts "set up is easy\n" @?= [["set up is easy"]]
        errs "set up is easy\n" @?= [],
      testCase "ADR 0391 I2: set xs = [1, 2] is text and G01021" $
        errs "set xs = [1, 2]\n" @?= ["G01021"],
      testCase "ADR 0391 I2: @set x = 3 in a code block is printed and declares nothing" $ do
        let src = "```\n@set x = 3\n```\n\n[= x]\n"
        [codeText c | CodeBlock c <- body src] @?= ["@set x = 3"]
        errs src @?= ["G02002"],
      testCase "ADR 0391 I5: [= @x] is G01020" $
        nub (errs "@set x = 1\n\n[= @x]\n") @?= ["G01020"],
      testCase "redefinition and use before definition are errors" $ do
        errs "@set x = 1\n\n@set x = 2\n" @?= ["G02024"]
        errs "[= y]\n\n@set y = 1\n" @?= ["G02002"],
      testCase "imports bind a namespace" $
        paraOf "@import common/values.gm * as v\n\n[= v.price + 1]\n" @?= ["101"],
      testCase "an expression as the path of @import is G03009 (golem-project ADR 0006)" $ do
        errs "@import [= 1] as x\n" @?= ["G03009"]
        errs "@import \"common/values.gm\" * as v\n" @?= [],
      testCase "doc becomes a deferred expression; forbidden in headings" $ do
        paraOf "@set n = 1\n\n[= doc.chapters.count + n]\n" @?= ["<deferred>"]
        errs "# 全 [= doc.chapters.count] 章\n" @?= ["G02014"]
        errs "# [ref-title intro]\n" @?= ["G02014"],
      testCase "root ADR 0851 I1: form= of [ref-number] selects the kind of the reference, and form=auto is none" $ do
        paraOf "[ref-number a form=auto]\n" @?= paraOf "[ref-number a]\n"
        paraOf "[ref-number a form=full][ref-number a form=\"bare\"][ref-number a form=[= \"full\"]]\n" @?= ["<ref RefNumberFull a>", "<ref RefNumberBare a>", "<ref RefNumberFull a>"],
      testCase "notes are numbered per file" $
        paraOf "a[note: 一]b[note: 二]\n" @?= ["a", "<note 1>", "一", "b", "<note 2>", "二"],
      testCase "rubies (root ADR 0511)" $ do
        paraOf "[ruby とう: 東][ruby きょう: 京][ruby さみだれ: 五月雨]お[ruby とう: 父]さん\n" @?= ["<ruby 東>", "<ruby 京>", "<ruby 五月雨>", "お", "<ruby 父>", "さん"]
        errs "[ruby c: [ruby b: a]]\n" @?= ["G02016"],
      testCase "number-text" $ do
        paraOf "[number-text 10 style=tcy]\n" @?= ["<tcy number 10>"]
        errs "[number-text 1.5]\n" @?= []
        errs "[number-text 1 style=roman]\n" @?= ["G02162"],
      testCase "root ADR 0583 I1, I3: built-in number choices are typed and preserve legacy output" $ do
        paraOf "[number-text 10 style=NumberStyle.TateChuYoko]\n" @?= paraOf "[number-text 10 style=tcy]\n"
        paraOf "@set digits = NumberStyle.TateChuYoko\n[number-text 10 style=[= digits]]\n" @?= ["<tcy number 10>"]
        errs "[number-text 10 style=BreakKind.BreakRecto]\n" @?= ["G02162"],
      testCase "root ADR 0583 I1, I3: pagination, table and caption choices preserve typed semantics" $ do
        run ctx "@page-break BreakKind.BreakRecto\n" @?= ([ForcedBreak BreakRecto], [])
        run ctx "@set side = BreakKind.BreakVerso\n\n@page-break [= side]\n" @?= ([ForcedBreak BreakVerso], [])
        errs "@page-break TableFormat.Csv\n" @?= ["G02058"]
        let placement r = [figPlacement f | FigureBlock f <- r]
            fixture = "@figure images/a.png alt=x "
            (typed, typedDiagnostics) = run ctx (fixture <> "caption-position=FigureCaptionPosition.Below caption-align=FigureCaptionAlign.End\n")
            (legacy, legacyDiagnostics) = run ctx (fixture <> "caption-position=below caption-align=end\n")
        (typedDiagnostics, legacyDiagnostics) @?= ([], [])
        placement typed @?= placement legacy
        assertBool "a figure was produced" (not (null (placement typed)))
        errs "@table ctl.csv format=TableFormat.Csv\n" @?= errs "@table ctl.csv format=csv\n"
        errs "[index reading=ご range=IndexRange.Begin: 語]\n" @?= [],
      testCase "references and citations" $ do
        paraOf "[ref-number intro][cite knuth1981]\n" @?= ["<ref RefNumber intro>", "Cite (SrcSpan {spanFile = FileId 1, spanStart = 18, spanEnd = 34}) [CiteItem {citKey = \"knuth1981\", citLocator = Nothing, citPrefix = [], citSuffix = []}]"]
        errs "[cite nope]\n" @?= ["G02021"],
      testCase "styles and swatches must exist" $ do
        errs "[color accent: x][style term: y]\n" @?= []
        errs "[color red: x]\n" @?= ["G02017"]
        errs "[style nope: x]\n" @?= ["G02018"],
      testCase "index requires a reading" $ do
        errs "[index reading=くみはん: 組版]\n" @?= []
        errs "[index: 組版]\n" @?= ["G02020"]
        errs "[index reading=あ sub=い: a]\n" @?= ["G02042"],
      testCase "unknown commands" $ do
        errs "[nope: x]\n" @?= ["G02022"]
        errs "@nope\n" @?= ["G02009"],
      testCase "attributes attach to the next block" $
        case body "@label intro\n@nonumber\n@toc-title 短い\n# はじめに\n" of
          [Heading 1 (HeadingAttrs (Just t) Nothing True False) _] -> stripSpans t @?= ["短い"]
          other -> assertFailure (show other),
      testCase "@toc-title: the short title is the rest of the line, =, $, escapes and inlines included" $ do
        let short src = case run ctx ("@toc-title " <> src <> "\n# 長い題\n") of
              ([Heading 1 HeadingAttrs {haTocTitle = Just t} _], []) -> pure (stripSpans t)
              other -> assertFailure (show other) >> pure []
        short "式 a = b の章" >>= (@?= ["式 a = b の章"])
        short "式 a \\= b の章" >>= (@?= ["式 a = b の章"])
        short "C:\\\\dir と $HOME" >>= (@?= ["C:\\dir と $HOME"])
        short "x=1 の章" >>= (@?= ["x=1 の章"])
        short "設定の [code: x] の章" >>= (@?= ["設定の ", "<code>", "x", " の章"])
        short "\"引用 a b\"" >>= (@?= ["引用 a b"]),
      testCase "attribute errors" $ do
        errs "@label a\n@label b\n# x\n" @?= ["G02012"]
        errs "@label a\n" @?= ["G02010"]
        errs "@nonumber\n本文。\n" @?= ["G02013"]
        errs "@label a\n@set x = 1\n# x\n" @?= ["G02011"],
      -- docs/adr/0200
      testCase "@nonumber on a figure: figNoNumber, no diagnostic" $ do
        let src = "@nonumber\n@figure images/a.png alt=x\n  キャプション。\n"
        errs src @?= []
        map (\case FigureBlock f -> Just (figNoNumber f); _ -> Nothing) (body src) @?= [Just True]
        map (\case FigureBlock f -> Just (figNoNumber f); _ -> Nothing) (body "@figure images/a.png alt=x\n") @?= [Just False],
      testCase "@nonumber on a code block with @caption, in either order, and on @listing" $ do
        let noNumber src = map (fmap (\c -> (codeNoNumber c, isJust (codeCaption c))) . codeOf) (body src)
        noNumber "@caption 例\n@nonumber\n```\nx\n```\n" @?= [Just (True, True)]
        noNumber "@nonumber\n@caption 例\n```\nx\n```\n" @?= [Just (True, True)]
        noNumber "@caption 例\n```\nx\n```\n" @?= [Just (False, True)]
        noNumber "@nonumber\n@caption 例\n@listing src/Main.hs\n" @?= [Just (True, True)]
        errs "@caption 例\n@nonumber\n```\nx\n```\n" @?= []
        errs "@nonumber\n@caption 例\n@listing src/Main.hs\n" @?= [],
      testCase "G02134: @nonumber on a code block without a caption, at the @nonumber line" $ do
        let src = "@label c\n@nonumber\n```\nx\n```\n"
        diags src @?= [("G02134", "キャプションのないコードブロックは番号を持たないので、@nonumber は要りません", fst (spanOf src "@nonumber"), fst (spanOf src "@nonumber\n") + 10)]
        errs "@nonumber\n@listing src/Main.hs\n" @?= ["G02134"],
      testCase "@nonumber on a paragraph is G02013 still, on a table without a caption G02134 (docs/adr/0262)" $ do
        errs "@nonumber\n本文。\n" @?= ["G02013"]
        errs "@nonumber\n| a |\n|---|\n| b |\n" @?= ["G02134"],
      testCase "figures" $ do
        errs "@figure images/a.png alt=\"x\"\n  キャプション。\n" @?= []
        errs "@figure images/a.png\n" @?= ["G02028"]
        errs "@figure images/a.pdf alt=x\n" @?= ["G02029"]
        errs "@figure images/none.png alt=x\n" @?= ["G02033"]
        errs "@figure images/a.png alt=x wrap=end\n" @?= ["G02031"],
      testCase "G02118: a block of a caption that is not a paragraph, at the block; the figure stays with its paragraphs (docs/adr/0144)" $ do
        let src = "@figure images/a.png alt=x\n:::\n外\n\n@figure images/a.png alt=y\n  内\n\n- 項目\n\n```\ncode\n```\n\n| a |\n|---|\n| b |\n:::\n"
            -- the byte offset of the first needle
            at needle = BS.length (TE.encodeUtf8 (fst (T.breakOn needle src)))
        [(c, m, st) | (c, m, st, _) <- diags src]
          @?= [ ("G02118", "図版のキャプションには段落だけを書けます: 図版", at "@figure images/a.png alt=y"),
                ("G02118", "図版のキャプションには段落だけを書けます: 箇条書き", at "- 項目"),
                ("G02118", "図版のキャプションには段落だけを書けます: コードブロック", at "```"),
                ("G02118", "図版のキャプションには段落だけを書けます: 表", at "| a |")
              ]
        case body src of
          [FigureBlock f] -> (figAlt f, [blockBody b | b <- figCaption f]) @?= ("x", [Paragraph Nothing [Text (mkSpan (FileId 1) (at "外") (at "外" + 3)) "外"]])
          other -> assertFailure (show other),
      testCase "a caption of paragraphs only is no error; @blank-line in a caption is G02093 only (docs/adr/0144)" $ do
        errs "@figure images/a.png alt=x\n:::\n一つめ。\n\n二つめ。\n:::\n" @?= []
        errs "@figure images/a.png alt=x\n:::\n一つめ。\n\n@blank-line\n\n:::\n" @?= ["G02093"],
      testCase "a figure in a caption is not in the IR, so it takes no number: the next figure is the second (docs/adr/0144)" $
        case body "@figure images/a.png alt=x\n:::\n外\n\n@figure images/a.png alt=y\n  内\n\n:::\n\n@figure images/a.png alt=z\n  二つめ\n" of
          [FigureBlock f, FigureBlock g] -> (figAlt f, length (figCaption f), figAlt g) @?= ("x", 1, "z")
          other -> assertFailure (show other),
      testCase "the formats of a figure and its web image (golem-pdf ADR 0008)" $ do
        msgs "@figure images/a.gif alt=\"x\"\n" @?= [("G02074", "図版の形式は PDF、PNG、JPEG、SVG です: images/a.gif")]
        errs "@figure images/a.PDF web=images/a.png alt=\"x\"\n" @?= []
        msgs "@figure images/a.pdf web=images/b.pdf alt=\"x\"\n" @?= [("G02073", "web の代替画像は PNG、JPEG、SVG です: images/b.pdf")]
        errs "@figure images/a.png web=images/b.jpg alt=\"x\"\n" @?= []
        case body "@figure images/a.png web=images/b.jpg alt=\"x\"\n" of
          [FigureBlock f] -> (figWeb f, figPage f) @?= (Just "images/b.jpg", Nothing)
          other -> assertFailure (show other),
      testCase "SVG figures and web images (golem-pdf ADR 0009)" $ do
        errs "@figure images/b.svg alt=\"x\"\n" @?= []
        errs "@figure images/a.pdf web=images/b.svg alt=\"x\"\n" @?= []
        errs "@figure images/b.svg page=1 alt=\"x\"\n" @?= ["G02171"],
      testCase "the page of a PDF figure (golem-pdf ADR 0008)" $ do
        case body "@figure images/a.pdf page=2 web=images/a.png alt=\"x\"\n" of
          [FigureBlock f] -> figPage f @?= Just 2
          other -> assertFailure (show other)
        msgs "@figure images/a.pdf page=0 web=images/a.png alt=\"x\"\n" @?= [("G02075", "page は PDF の図版のページを 1 から数えた整数で書きます: 0")]
        errs "@figure images/a.pdf page=x web=images/a.png alt=\"x\"\n" @?= ["G02075"]
        errs "@figure images/a.png page=1 alt=\"x\"\n" @?= ["G02171"],
      -- the checks of @figure over the IR, for the figures of plugins (docs/adr/0123-figures-from-plugins).
      -- The figure goes through a block command of a plugin, the images it
      -- carries being the files of the figure that are there; the plugin
      -- finds its images in them and reports no file of its own (G02033, G02060).
      testCase "the checks of a figure of the IR report what @figure reports (docs/adr/0123, root ADR 0495 I3)" $
        mapM_
          ( \(src, fig) -> do
              let present p = case Map.lookup (T.unpack p) (ctxAssets ctx) of
                    Just AssetPresent -> True
                    _ -> False
                  imgs = Map.fromList [(p, "") | p <- maybeToList (figureFileSource (figSource fig)) <> maybe [] pure (figWeb fig), present p]
                  drawn = noPlugins {phBlocks = Map.fromList [("chart", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (FigureBlock fig)], imgs, [])))]}
                  call = "@chart\n"
                  (bs, _) = run ctx {ctxPlugins = drawn} call
              [(st, e) | (_, _, st, e) <- diags src] @?= [(0, T.length src) | _ <- diags src]
              diagsWith ctx {ctxPlugins = drawn} call @?= [(c, m, 0, T.length call) | (c, m, _, _) <- diags src, c `notElem` ["G02033", "G02060"]]
              not (null bs) @?= null (diags src)
          )
          [ ("@figure images/a.png alt=x\n", fig0),
            ("@figure images/a.bmp alt=x\n", fig0 {figSource = FigureFile "images/a.bmp"}),
            ("@figure images/a.png web=images/b.pdf alt=x\n", fig0 {figWeb = Just "images/b.pdf"}),
            ("@figure images/a.pdf alt=x\n", fig0 {figSource = FigureFile "images/a.pdf"}),
            ("@figure images/a.png page=2 alt=x\n", fig0 {figPage = Just 2}),
            ("@figure images/a.pdf web=images/a.png page=0 alt=x\n", fig0 {figSource = FigureFile "images/a.pdf", figWeb = Just "images/a.png", figPage = Just 0}),
            ("@figure images/a.pdf web=images/a.png page=3 alt=x\n", fig0 {figSource = FigureFile "images/a.pdf", figWeb = Just "images/a.png", figPage = Just 3}),
            ("@figure images/a.png alt=x wrap=end\n", fig0 {figWrap = Just WrapEnd}),
            ("@figure gone.png alt=x\n", fig0 {figSource = FigureFile "gone.png"}),
            ("@figure /tmp/a.png alt=x\n", fig0 {figSource = FigureFile "/tmp/a.png"}),
            ("@figure images/a.bmp web=gone.txt alt=x wrap=end\n", fig0 {figSource = FigureFile "images/a.bmp", figWeb = Just "gone.txt", figWrap = Just WrapEnd})
          ],
      -- the files of the three figures above that the plugin path does not
      -- look up: @figure reports them, every diagnostic with its message and
      -- position (docs/adr/0123-figures-from-plugins)
      testCase "root ADR 0123, root ADR 0495 I3, root ADR 0517 I1: a figure reports width and format errors along with missing files" $ do
        diags "@figure gone.png alt=x\n" @?= [("G02033", "ファイルがありません: gone.png", 0, 23)]
        diags "@figure /tmp/a.png alt=x\n" @?= [("G02060", "絶対パスは使えません: /tmp/a.png", 0, 25)]
        diags "@figure images/a.bmp web=gone.txt alt=x wrap=end\n"
          @?= [ ("G02074", "図版の形式は PDF、PNG、JPEG、SVG です: images/a.bmp", 0, 49),
                ("G02073", "web の代替画像は PNG、JPEG、SVG です: gone.txt", 0, 49),
                ("G02031", "回り込む図版には width が必要です", 0, 49),
                ("G02033", "ファイルがありません: images/a.bmp", 0, 49),
                ("G02033", "ファイルがありません: gone.txt", 0, 49)
              ],
      testCase "a figure turned to take a page of its own (golem-driver ADR 0034)" $ do
        let rotateOf src = case body src of
              [FigureBlock f] -> pure (figRotate f)
              other -> assertFailure (show other)
        rotateOf "@figure images/a.png alt=\"x\" rotate=true\n" >>= (@?= True)
        rotateOf "@figure images/a.png alt=\"x\" rotate=false\n" >>= (@?= False)
        rotateOf "@figure images/a.png alt=\"x\"\n" >>= (@?= False)
        msgs "@figure images/a.png alt=\"x\" rotate=yes\n" @?= [("G02087", "rotate は true か false です: yes")],
      testCase "root ADR 0524 I1: spread=true, spread=false or none is no G02314; spread=yes is one" $ do
        let codes src = map fst (msgs src)
        codes "@figure images/a.png alt=\"x\" spread=true\n" @?= []
        codes "@figure images/a.png alt=\"x\" spread=false\n" @?= []
        codes "@figure images/a.png alt=\"x\"\n" @?= []
        msgs "@figure images/a.png alt=\"x\" spread=yes\n" @?= [("G02314", "spread は true か false です: yes")],
      testCase "root ADR 0524 I2: G02087 only for a value of rotate that is neither true nor false" $ do
        map fst (msgs "@figure images/a.png alt=\"x\" rotate=yes\n") @?= ["G02087"]
        map fst (msgs "@figure images/a.png alt=\"x\" rotate=true wrap=end width=4zw\n") @?= ["G02312"],
      testCase "root ADR 0524 I3: rotate=true with wrap is one G02312 naming the two, rotate=false with wrap none" $ do
        msgs "@figure images/a.png alt=\"x\" rotate=true wrap=end width=4zw\n" @?= [("G02312", "rotate と wrap は一緒に書けません")]
        msgs "@figure images/a.png alt=\"x\" rotate=false wrap=end width=4zw\n" @?= [],
      testCase "root ADR 0524 I4, I5: each wrong value of wrap, rotate and spread is one diagnostic, and no G02312 with them" $ do
        let codes src = sort (map fst (msgs src))
        codes "@figure images/a.png alt=\"x\" wrap=up rotate=yes\n" @?= ["G02030", "G02087"]
        codes "@figure images/a.png alt=\"x\" wrap=up rotate=yes spread=no\n" @?= ["G02030", "G02087", "G02314"]
        codes "@figure images/a.png alt=\"x\" rotate=yes wrap=end width=4zw\n" @?= ["G02087"],
      -- docs/adr/0190
      testCase "root ADR 0345 I2, root ADR 0547 I3: G02133: a width that is neither a length nor a percentage of the measure, G02177: 0, at the width, for every kind of figure" $
        mapM_
          ( \(extra, w) -> do
              let src = "@figure images/a.png alt=x" <> extra <> " width=" <> w <> "\n"
                  start = T.length (fst (T.breakOn "width=" src))
                  zero = w `elem` ["0zw", "0%", "0.0mm"]
                  expected
                    | zero = ("G02177", "図版の width は 0 より大きくします: " <> w)
                    | otherwise = ("G02133", "図版の width が読めません。寸法（10zw、50mm など）か行長の割合（50% など）で書きます: " <> w)
              diags src @?= [(fst expected, snd expected, start, start + T.length "width=" + T.length w)]
          )
          [(extra, w) | extra <- ["", " wrap=end", " wrap=start", " rotate=true"], w <- ["abc", "0zw", "0%", "-3zw", "50", "0.0mm", "%", "zw"]],
      testCase "widths in lengths and percentages are not errors, and stay as written (docs/adr/0190)" $
        mapM_
          ( \(extra, w) -> do
              let src = "@figure images/a.png alt=x" <> extra <> " width=" <> w <> "\n"
              errs src @?= []
              map (\case FigureBlock f -> figWidth f; _ -> Nothing) (body src) @?= [Just w]
          )
          [(extra, w) | extra <- ["", " wrap=end", " rotate=true"], w <- ["12zw", "40mm", "50%", "150%", "10.5pt", "0.5in", "20Q", "20H", "12.5%"]],
      testCase "a wrapped figure whose width cannot be read is G02133, not G07022 (docs/adr/0190)" $
        map (\(c, _, _, _) -> c) (diags "@figure images/a.png alt=x wrap=end width=abc\n") @?= ["G02133"],
      testCase "a figure of a plugin with a width that cannot be read is G02133 at the call (docs/adr/0190)" $ do
        let src = "golem-plugin-image://00.svg"
            drawn w = noPlugins {phBlocks = Map.fromList [("chart", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (FigureBlock (Figure (FigureFile src) Nothing "x" Nothing (Just w) [] Nothing False False Nothing noPlacement))], Map.fromList [(src, "<svg/>")], [])))]}
        diagsWith ctx {ctxPlugins = drawn "abc"} "@chart\n" @?= [("G02133", "図版の width が読めません。寸法（10zw、50mm など）か行長の割合（50% など）で書きます: abc", 0, 7)]
        fst (run ctx {ctxPlugins = drawn "abc"} "@chart\n") @?= []
        diagsWith ctx {ctxPlugins = drawn "50%"} "@chart\n" @?= [],
      testCase "csv tables and listings" $ do
        case body "@table data.csv\n" of
          [TableBlock Table {tableHeader = h, tableRows = [r]}] -> (map stripSpans h, map stripSpans r) @?= ([["a"], ["b"]], [["1"], ["x,y"]])
          other -> assertFailure (show other)
        map (fmap codeText . codeOf) (body "@listing src/Main.hs lines=2...3\n") @?= [Just "l2\nl3"]
        errs "@listing src/Main.hs lines=3...9\n" @?= ["G02037"],
      testCase "proofreading comments: kept in dev, warned and dropped in prod" $ do
        errs "本文%%= メモ %%\n" @?= []
        snd (run ctx {ctxProfile = Prod} "本文%%= メモ %%\n") @?= ["G02005"],
      testCase "a plugin may override a built-in command when declared" $ do
        let hook = noPlugins {phOverrides = Map.fromList [(BStrong, pluginOutput)]}
        fst (run ctx {ctxPlugins = hook} "[strong: x]\n") @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 11) "PLUGIN"]],
      testCase "a plugin command with a name of its own (docs/adr ADR 0027)" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let hook = noPlugins {phCommands = Map.fromList [(greet, pluginOutput)]}
        fst (run ctx {ctxPlugins = hook} "[greet: x]\n") @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 10) "PLUGIN"]]
        diagsWith ctx {ctxPlugins = hook} "[nope: x]\n" @?= [("G02022", "未知のコマンドです: nope", 1, 5)]
    ]

verseTests :: TestTree
verseTests =
  testGroup
    "verse and newlines in paragraphs (docs/adr ADR 0003, 0005)"
    [ testCase "newlines in a paragraph produce nothing" $
        body "吾輩は猫である。\n名前はまだ無い。\n" @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 49) "吾輩は猫である。名前はまだ無い。"]],
      testCase "newlines are dropped before the tcy check" $
        -- no G02040; the digits make the notice G02063 (golem-syntax ADR 0002)
        errs "[tcy: 1\n2]\n" @?= ["G02063"],
      testCase "lines and stanzas" $
        verseOf "@style verse\n:::\nA\nB\n\nC\n:::\n" @?= [[["A"], ["B"]], [["C"]]],
      testCase "whitespace at the start of a line is ignored, the ideographic space is not" $ do
        verseOf "@style verse\n  A\n    B\n" @?= [[["A"], ["B"]]]
        verseOf "@style verse\n  A\n  \x3000B\n" @?= [[["A"], ["\x3000B"]]],
      testCase "newlines inside a command produce nothing" $
        verseOf "@style verse\n  [italic: a\n  b] c\n" @?= [[["<italic>", "ab", " c"]]],
      testCase "lines of only comments are dropped" $
        verseOf "@style verse\n  A %% x %%\n  %% y %%\n  B\n" @?= [[["A"], ["B"]]],
      testCase "notes in verse are numbered with the paragraphs around it" $ do
        let notes = [n | b <- body "a[note: 一]\n\n@style verse\n  b[note: 二]\n  c\n\nd[note: 三]\n", n <- noteNumbers b]
        notes @?= [1, 2, 3]
    ]
  where
    noteNumbers = \case
      Paragraph _ is -> [n | Note _ n _ _ <- is]
      _ -> []

-- | Character and paragraph styles (docs/adr ADR 0005).
styleTests :: TestTree
styleTests =
  testGroup
    "character and paragraph styles (docs/adr ADR 0005)"
    [ testCase "emphasis is a built-in character style" $ do
        let strong = [Paragraph Nothing [CharStyle (mkSpan (FileId 1) 0 11) "strong" [Text (mkSpan (FileId 1) 9 10) "a"]]]
        body "[strong: a]\n" @?= strong
        paraOf "[style strong: a]\n" @?= ["<strong>", "a"]
        paraOf "[bold: a]\n" @?= ["<bold>", "a"]
        paraOf "[style bold: a]\n" @?= ["<bold>", "a"]
        paraOf "[italic: a]\n" @?= ["<italic>", "a"]
        paraOf "[style italic: a]\n" @?= ["<italic>", "a"],
      testCase "[code: ...] is [style code: ...] (golem-driver ADR 0017)" $ do
        let c = ctx {ctxCharStyles = Set.insert "code" (ctxCharStyles ctx)}
        fst (run c "[code: manifest.toml]\n") @?= [Paragraph Nothing [CharStyle (mkSpan (FileId 1) 0 21) "code" [Text (mkSpan (FileId 1) 7 20) "manifest.toml"]]]
        map (fmap stripSpans . paraInlines) (fst (run c "[code: manifest.toml]\n")) @?= map (fmap stripSpans . paraInlines) (fst (run c "[style code: manifest.toml]\n")),
      testCase "@style code is G02066 (golem-driver ADR 0017)" $ do
        let c = ctx {ctxParaStyles = Map.insert "code" JoinLines (ctxParaStyles ctx)}
        snd (run c "@style code\nx\n") @?= ["G02066"]
        snd (run c "@style code\n  x\n") @?= ["G02066"]
        [m | (code', m, _, _) <- diagsWith c "@style code\nx\n", code' == "G02066"] @?= ["code はコードブロックの段落スタイルです。コードは ``` か @listing で書きます"],
      testCase "the body form" $
        map stripped (body "@style verse\n:::\nA\nB\n\nC\n:::\n") @?= [(Just "verse", ["A", "<br>", "B"]), (Just "verse", ["C"])],
      testCase "the attribute form" $
        map stripped (body "@style verse\nA\nB\n") @?= [(Just "verse", ["A", "<br>", "B"])],
      testCase "a join style joins the lines" $
        map stripped (body "@style quote\nab\ncd\n") @?= [(Just "quote", ["abcd"])],
      testCase "body is no style" $
        map stripped (body "@style body\nx\n") @?= [(Nothing, ["x"])],
      testCase "a wrong @style block is a diagnostic: an unknown or missing name, an unknown command, a list or comment inside, no body" $ do
        errs "@style nope\nx\n" @?= ["G02047"]
        map stripped (body "@style nope\nx\n") @?= [(Nothing, ["x"])]
        errs "@style\n  x\n" @?= ["G02161"]
        errs "@verse\n  A\n" @?= ["G02009"]
        errs "@style verse\n  - a\n" @?= []
        errs "@style verse\n  %% c %%\n" @?= ["G02046"]
        errs "@style verse\n" @?= ["G02010"],
      testCase "a style on a block that is not a paragraph" $ do
        errs "@style quote\n# 見出し\n" @?= ["G02046"]
        case body "@style quote\n# 見出し\n" of
          [Heading 1 _ _] -> pure ()
          other -> assertFailure (show other),
      testCase "a block command after attributes is their target" $ do
        errs "@label song\n@style verse\n  A\n" @?= []
        labels "@label song\n@style verse\n:::\nA\n\nB\n:::\n" @?= [Just "song", Nothing]
        errs "@label fig\n@figure images/a.png alt=x\n  キャプション。\n" @?= []
        case blocksOf "@label fig\n@figure images/a.png alt=x\n  キャプション。\n" of
          [Block _ (Just "fig") Nothing (FigureBlock _)] -> pure ()
          other -> assertFailure (show other)
        errs "@label a\n@set x = 1\n@figure images/a.png alt=x\n" @?= ["G02011"],
      testCase "a style inside a caption" $
        errs "@figure images/a.png alt=x\n  @style quote\n  キャプション。\n" @?= ["G02013"],
      testCase "a filter must not invent paragraph styles" $ do
        let hook = noPlugins {phApplyFilters = \h _ (Document f bs) -> Right (Document f (bs <> [Block (mkSpan f 0 1) Nothing Nothing (Paragraph (Just "nope") [])]), [], h)}
        snd (run ctx {ctxPlugins = hook} "x\n") @?= ["G02047"]
    ]
  where
    stripped = \case
      Paragraph st is -> (st, stripSpans is)
      other -> error (show other)
    blocksOf = resultBlocks . evalResult ctx
    labels = map blockLabel . blocksOf

-- | The style.toml of the tests of the file settings: a swatch and quote.
settingsStyle :: Style
settingsStyle =
  either (error . show) id (parseStyle (FileId 9) "[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n\n[paragraph-styles.quote]\nindent = \"1zw\"\n")

-- | ##…## is no syntax of the core; it is text (root ADR 0603).
shorthandTests :: TestTree
shorthandTests =
  testGroup
    "##…## is text (root ADR 0603)"
    [ testCase "root ADR 0603 I1: 令和##6##年 is one text of its own spelling without diagnostics" $ do
        body "令和##6##年\n" @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 14) "令和##6##年"]]
        diags "令和##6##年\n" @?= [],
      testCase "root ADR 0603 I1: the forms that were G02078 are text without diagnostics" $
        mapM_
          (\src -> (src, diags src, paraOf src) @?= (src, [], [T.dropEnd 1 src]))
          ["a##007##\n", "a##1..5##\n", "a##1,000##\n", "a##1 2##\n", "a##12年\n", "a##17:Tcy##\n", "a##9223372036854775808##\n"],
      testCase "root ADR 0603 I1: ##1## stays text in [code: ...] and a styled slot" $ do
        let c = ctx {ctxCharStyles = Set.fromList ["code", "strong", "note"]}
        fst (run c "[code: ##1##]\n") @?= [Paragraph Nothing [CharStyle (mkSpan (FileId 1) 0 13) "code" [Text (mkSpan (FileId 1) 7 12) "##1##"]]]
        snd (run c "[code: [strong: ##12年]]\n") @?= []
        map (fmap stripSpans . paraInlines) (fst (run c "[style code: ##1##]\n")) @?= [Just ["<code>", "##1##"]]
        map (fmap stripSpans . paraInlines) (fst (run c "[style note: ##1##]\n")) @?= [Just ["<note>", "##1##"]],
      testCase "root ADR 0603 I1: a plugin over number-text is not called for ##1##" $ do
        let overNumber = noPlugins {phOverrides = Map.fromList [(BNumberText, pluginOutput)]}
        map (fmap stripSpans . paraInlines) (fst (run ctx {ctxPlugins = overNumber} "a##1##\n")) @?= [Just ["a##1##"]],
      testCase "a ruby base takes a number; a reading does not" $ do
        case body "[ruby だいいち: 第[number-text 1]]\n" of
          [Paragraph Nothing [Ruby _ _ a]] -> assertBool (show a) (or [True | Number {} <- raBase a])
          other -> assertFailure (show other)
        assertBool "G02043" ("G02043" `elem` errs "[ruby [number-text 1]: 一]\n")
    ]

-- | @channel, the list of a channel of a plugin (golem-doc ADR 0007).
channelCommandTests :: TestTree
channelCommandTests =
  testGroup
    "@channel (golem-doc ADR 0007)"
    [ testCase "a declared channel is its list, with the style of its entries" $ do
        fst (run withGlossary "@channel glossary\n") @?= [ChannelOutput (CustomOutput "glossary" Nothing)]
        fst (run withGlossary "@channel glossary style=quote\n") @?= [ChannelOutput (CustomOutput "glossary" (Just "quote"))]
        fst (run withGlossary "@channel glossary style=body\n") @?= [ChannelOutput (CustomOutput "glossary" Nothing)]
        snd (run withGlossary "@channel glossary\n") @?= [],
      testCase "G02090: a channel no plugin declares, at the command" $ do
        diagsWith withGlossary "@channel unknown\n" @?= [("G02090", "宣言されていないチャネルです: unknown", 0, 17)]
        msgs "@channel glossary\n" @?= [("G02090", "宣言されていないチャネルです: glossary")],
      testCase "G02174: no name, or two (root ADR 0547)" $ do
        [(c, m) | (c, m, _, _) <- diagsWith withGlossary "@channel\n"] @?= [("G02174", "@channel にはチャネルの名前を一つ書きます")]
        [(c, m) | (c, m, _, _) <- diagsWith withGlossary "@channel a b\n"] @?= [("G02174", "@channel にはチャネルの名前を一つ書きます")]
        fst (run withGlossary "@channel a b\n") @?= [],
      testCase "G02047: a paragraph style not defined" $
        snd (run withGlossary "@channel glossary style=nope\n") @?= ["G02047"]
    ]
  where
    withGlossary = ctx {ctxPlugins = noPlugins {phChannels = Map.fromList [("glossary", ChannelDecl "glossary" OrderReading False)]}}

-- | The integers of the IR are int64; one out of range is G02091 (golem-doc ADR 0006).
int64Tests :: TestTree
int64Tests =
  testGroup
    "G02091: an integer out of the range of the IR (golem-doc ADR 0006)"
    [ testCase "[number-text] at the ends of int64" $ do
        paraOf "[number-text [= 2 ** 63 - 1]]\n" @?= ["<number 9223372036854775807 Nothing>"]
        paraOf "[number-text [= -(2 ** 63)]]\n" @?= ["<number -9223372036854775808 Nothing>"]
        errs "[number-text [= 2 ** 63 - 1]]\n" @?= [],
      testCase "[number-text] beyond int64 is G02091 at the command and puts out nothing" $ do
        diags "[number-text [= 2 ** 63]]\n" @?= [("G02091", msg, 0, 25)]
        msgs "[number-text [= -(2 ** 63) - 1]]\n" @?= [("G02091", msg)]
        paraOf "a[number-text [= 2 ** 63]]b\n" @?= ["ab"]
        msgs "[number-text 9223372036854775808]\n" @?= [("G02091", msg)],
      testCase "@number beyond int64 is G02091 at its line and numbers as without it" $ do
        let src = "@number 9223372036854775808\n# h\n"
        diags src @?= [("G02091", msg, 0, 28)]
        [haNumber a | Heading _ a _ <- body src] @?= [Nothing]
        msgs "@number 9223372036854775807\n# h\n" @?= [],
      testCase "numbers= whose last line is beyond int64 is G02091 and numbers as without it" $ do
        let src = "``` numbers=9223372036854775807\na\nb\n```\n"
            (bs, ds) = run ctx src
        ds @?= ["G02091"]
        noLineSpans bs @?= noLineSpans (fst (run ctx "```\na\nb\n```\n"))
        [c | (c, _, s, _) <- diags src, s == 0] @?= ["G02091"]
        snd (run ctx "``` numbers=9223372036854775806\na\nb\n```\n") @?= [],
      testCase "an aki beyond int64 is G02091 and puts out nothing" $ do
        map fst (msgs "a[aki 99999999999999999999mm]b\n") @?= ["G02091"]
        paraOf "a[aki 99999999999999999999mm]b\n" @?= ["ab"],
      testCase "root ADR 0869 I6: a length of 2^40 - 1 sp is read, one of 2^40 sp is G02091 where an amount is written" $ do
        let below = "16777215.9999847412109375pt"
            why t = "長さが大きすぎます: " <> t <> "（2 の 40 乗 sp（約 5918m）未満、zw は 2 の 23 乗未満にします）"
        forM_ [\t -> "a[aki " <> t <> "]b\n", \t -> "[distribute " <> t <> ": 漢字]\n", \t -> "[ruby かん size=" <> t <> ": 漢]\n"] $ \at -> do
          msgs (at below) @?= []
          msgs (at "16777216pt") @?= [("G02091", why "16777216pt")]
          msgs (at "8388608zw") @?= [("G02091", why "8388608zw")],
      testCase "root ADR 0869 I6: one of 2^40 sp has the code of a value that cannot be read elsewhere" $ do
        map fst (msgs "a[kern 8388608zw]b\n") @?= ["G02340"]
        msgs "a[kern 8388607zw]b\n" @?= []
        assertBool "G02133" ("G02133" `elem` map fst (msgs "@figure images/a.png alt=\"x\" width=16777216pt\n")),
      testCase "a deferred expression with an integer beyond int64 is G02091" $ do
        msgs "@set n = 2 ** 70\n\n[= n + doc.chapters.count]\n" @?= [("G02091", msg)]
        body "@set n = 2 ** 70\n\n[= n + doc.chapters.count]\n" @?= [Paragraph Nothing []]
        errs "@set n = 2 ** 62\n\n[= n + doc.chapters.count]\n" @?= []
        -- a value in prose is text, not an integer of the IR
        paraOf "[= 2 ** 70]\n" @?= ["1180591620717411303424"],
      -- docs/adr ADR 0101; the audit of 2026-10-28, F-05
      testCase "a deferred expression with a literal past the limit of the evaluator is G02086, not G02091" $ do
        let big = "数が大きすぎます（整数と、分数の分子と分母の絶対値は 2 の 4096 乗未満に限ります）"
        diags "[= 1e1301 + doc.chapters.count]\n" @?= [("G02086", big, 0, 31)]
        body "[= 1e1301 + doc.chapters.count]\n" @?= [Paragraph Nothing []]
        msgs "[= doc.chapters.count * 1e-1301]\n" @?= [("G02086", big)],
      -- docs/adr ADR 0101; the audit of 2026-10-28, F-01: one code for a number past the limit
      testCase "a word of digits past the limit of the evaluator is G02086, as the expression is" $ do
        let huge = "1" <> T.replicate 1300 "0"
            big = ("G02086", "数が大きすぎます（整数と、分数の分子と分母の絶対値は 2 の 4096 乗未満に限ります）")
        msgs "[number-text [= 1e1300]]\n" @?= [big]
        msgs ("[number-text " <> huge <> "]\n") @?= [big]
        paraOf ("a[number-text " <> huge <> "]b\n") @?= ["ab"]
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let hook = noPlugins {phCommands = Map.fromList [(greet, pluginOutput)]}
            c = ctx {ctxPlugins = hook}
        run c ("[greet " <> huge <> ": x]\n") @?= ([Paragraph Nothing []], ["G02086"])
        run c ("[greet n=" <> huge <> ": x]\n") @?= ([Paragraph Nothing []], ["G02086"]),
      testCase "a plugin command with an argument beyond int64 is G02091 and is not called" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let hook = noPlugins {phCommands = Map.fromList [(greet, pluginOutput)]}
            c = ctx {ctxPlugins = hook}
        run c "[greet [= 2 ** 63]: x]\n" @?= ([Paragraph Nothing []], ["G02091"])
        run c "[greet [= [1, 2 ** 63]]: x]\n" @?= ([Paragraph Nothing []], ["G02091"])
        -- the ends of a range (docs/adr ADR 0113)
        run c "[greet [= 1...2 ** 63]: x]\n" @?= ([Paragraph Nothing []], ["G02091"])
        run c "[greet [= -(2 ** 63) - 1...0]: x]\n" @?= ([Paragraph Nothing []], ["G02091"])
        snd (run c "[greet [= 1...2 ** 63 - 1]: x]\n") @?= []
        snd (run c "[greet [= 2 ** 63 - 1]: x]\n") @?= []
    ]
  where
    msg = "数が意味論 IR に書ける範囲を超えています（整数と、分数の分子と分母は -2 の 63 乗以上、2 の 63 乗未満に限ります）"

{- | A word of an argument that is a number literal is that number, as the
same literal in an expression is (docs/adr ADR 0111): the value a plugin
gets, and the diagnostics of [number-text ...].
-}
argWordTests :: TestTree
argWordTests =
  testGroup
    "an argument word that is a number literal (docs/adr ADR 0111)"
    [ testCase "a plugin gets the value of the expression with the same literal" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let shown = PluginCommand (\vs _ sp -> Right ([Text sp (T.pack (show (map pluginArgValue vs)))], []))
            c = ctx {ctxPlugins = noPlugins {phCommands = Map.fromList [(greet, shown)]}}
            got src = map (fmap stripSpans . paraInlines) (fst (run c src))
        mapM_
          (\(w, e) -> got ("[greet " <> w <> "]\n") @?= got ("[greet [= " <> e <> "]]\n"))
          [("12", "12"), ("-3", "-3"), ("3.14", "3.14"), ("-0.5", "-0.5"), ("1e3", "1e3"), ("15e-1", "15e-1"), ("-0", "-0"), ("007", "007")]
        got "[greet -3 3.14 1e3]\n" @?= [Just ["[VInt (-3),VRat (157 % 50),VRat (1000 % 1)]"]],
      testCase "a word that is no number literal stays a string" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let shown = PluginCommand (\vs _ sp -> Right ([Text sp (T.pack (show (map pluginArgValue vs)))], []))
            c = ctx {ctxPlugins = noPlugins {phCommands = Map.fromList [(greet, shown)]}}
        map (fmap stripSpans . paraInlines) (fst (run c "[greet +3 --3 3.1.4 1e .5 5. 1-2 a3 1... a...3 1...2...3]\n"))
          @?= [Just ["[VString \"+3\",VString \"--3\",VString \"3.1.4\",VString \"1e\",VString \".5\",VString \"5.\",VString \"1-2\",VString \"a3\",VString \"1...\",VString \"a...3\",VString \"1...2...3\"]"]],
      testCase "[number-text -3] is the number -3, as [number-text [= -3]]" $ do
        map (fmap stripSpans . paraInlines) (fst (run ctx "[number-text -3]\n")) @?= map (fmap stripSpans . paraInlines) (fst (run ctx "[number-text [= -3]]\n"))
        map (fmap stripSpans . paraInlines) (fst (run ctx "[number-text -3]\n")) @?= [Just ["<number -3 Nothing>"]]
        map (fmap stripSpans . paraInlines) (fst (run ctx "[number-text 1e3 style=kanji]\n")) @?= [Just ["<number 1000 Just StyleKanji>"]],
      testCase "root ADR 0478 I1: [number-text 3.14] is the same rational as the expression" $ do
        errs "[number-text 3.14]\n" @?= []
        msgs "[number-text 3.14]\n" @?= msgs "[number-text [= 3.14]]\n",
      testCase "a range where no range is taken is G02113, as a word and as an expression" $ do
        let g02113 w = ("G02113", "範囲を受け取らない引数に範囲を書いています: " <> w)
        msgs "[number-text 1...3]\n" @?= [g02113 "1...3"]
        msgs "@blank-line 1...3\n" @?= [g02113 "1...3"]
        msgs "[number-text [= 1...3]]\n" @?= [g02113 "1...3"]
        msgs "@blank-line [= 1...3]\n" @?= [g02113 "1...3"],
      -- docs/adr ADR 0135: a range word is first the range of the same expression
      testCase "a range word that is no range where no range is taken is the code of the expression" $
        mapM_
          (\(w, e) -> msgs w @?= msgs e)
          [ ("[number-text -1...1.5]\n", "[number-text [= -1...1.5]]\n"),
            ("[number-text 1.5...3]\n", "[number-text [= 1.5...3]]\n"),
            ("[number-text 7...3]\n", "[number-text [= 7...3]]\n"),
            ("[number-text 1e1301...2]\n", "[number-text [= 1e1301...2]]\n"),
            ("@blank-line 1...1.5\n", "@blank-line [= 1...1.5]\n"),
            ("@blank-line 7...3\n", "@blank-line [= 7...3]\n"),
            ("```haskell numbers=7...3\nx\n```\n", "```haskell numbers=[= 7...3]\nx\n```\n")
          ],
      testCase "a range word that is no range is G02104, G02106 or G02086, not G02113" $ do
        errs "[number-text -1...1.5]\n" @?= ["G02104"]
        errs "[number-text 1.5...3]\n" @?= ["G02104"]
        errs "[number-text 7...3]\n" @?= ["G02106"]
        errs "[number-text 1e1301...2]\n" @?= ["G02086"]
        errs "@blank-line 1...1.5\n" @?= ["G02104"]
        errs "@blank-line 7...3\n" @?= ["G02106"]
        errs "```haskell numbers=7...3\nx\n```\n" @?= ["G02106"],
      testCase "a range word that is a range where no range is taken is G02113 with the word" $ do
        let g02113 w = ("G02113", "範囲を受け取らない引数に範囲を書いています: " <> w)
        msgs "[number-text 1...3]\n" @?= [g02113 "1...3"]
        msgs "@blank-line 1...3\n" @?= [g02113 "1...3"]
        msgs "```haskell numbers=5...5\nx\n```\n" @?= [g02113 "5...5"],
      testCase "another word with ... where no range is taken is as before" $ do
        errs "[number-text 1...]\n" @?= ["G02019"]
        errs "[number-text a...3]\n" @?= ["G02019"]
        errs "[number-text 1...2...3]\n" @?= ["G02019"]
        errs "```haskell numbers=1...\nx\n```\n" @?= ["G02166"],
      -- the position of G02113 is the argument (docs/adr ADR 0111; the audit of 2026-11-04, F-16)
      testCase "G02113 is at the argument, not at the command" $
        let cases =
              [ ("[number-text 1...3]\n", "1...3"),
                ("[number-text [= 1...3]]\n", "[= 1...3]"),
                ("x [number-text 1...3 style=kanji]\n", "1...3"),
                ("@blank-line 1...3\n", "1...3"),
                ("@blank-line [= 1...3]\n", "[= 1...3]"),
                ("@need-lines 1...3\n", "1...3"),
                ("@number 1...3\n# h\n", "1...3"),
                ("@toc depth=1...3\n", "depth=1...3"),
                ("@figure images/a.pdf page=[= 1...3] web=images/a.png alt=x\n", "page=[= 1...3]"),
                ("```haskell numbers=5...5\nx\n```\n", "numbers=5...5"),
                ("```haskell file=[= 1...3]\nx\n```\n", "file=[= 1...3]")
              ]
         in [(src, g02113At src) | (src, _) <- cases] @?= [(src, [spanOf src a]) | (src, a) <- cases],
      -- one cause, one code: no G02069 besides (the audit of 2026-11-04, F-14)
      testCase "a range as the expression of a key of a code block is G02113 only" $
        mapM_
          (\k -> msgs ("```haskell " <> k <> "=[= 1...3]\nx\n```\n") @?= [("G02113", "範囲を受け取らない引数に範囲を書いています: 1...3")])
          ["file", "diff", "callouts"],
      testCase "a wrong expression of a key of a code block is its own code only" $
        errs "```haskell file=[= nope]\nx\n```\n" @?= errs "[number-text [= nope]]\n",
      testCase "a plugin gets a word of a range literal as the range of the expression" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let shown = PluginCommand (\vs _ sp -> Right ([Text sp (T.pack (show (map pluginArgValue vs)))], []))
            c = ctx {ctxPlugins = noPlugins {phCommands = Map.fromList [(greet, shown)]}}
            got src = first (map (fmap stripSpans . paraInlines)) (run c src)
        got "[greet 1...3]\n" @?= got "[greet [= 1...3]]\n"
        got "[greet 1...3]\n" @?= ([Just ["[VRange 1 3]"]], [])
        got "[greet -1...1.5]\n" @?= got "[greet [= -1...1.5]]\n"
        got "[greet 5...1]\n" @?= got "[greet [= 5...1]]\n",
      testCase "a word literal past the limit is G02086, as the expression is" $ do
        msgs "[number-text 1e1301]\n" @?= msgs "[number-text [= 1e1301]]\n"
        errs "[number-text -1e1301]\n" @?= ["G02086"]
    ]

{- | *[式] and **[式] spread into the arguments of a built-in command
(docs/adr ADR 0112): each element is the argument written as a literal, a
string as a string literal and another value as [= value].
-}
spreadTests :: TestTree
spreadTests =
  testGroup
    "spreading *[式] and **[式] into a built-in command (docs/adr ADR 0112)"
    [ testCase "inline commands take spread positional and keyword arguments" $ do
        paraOf "[number-text *[[12]]]\n" @?= ["<number 12 Nothing>"]
        paraOf "[number-text 12 **[{style: \"tcy\"}]]\n" @?= ["<tcy number 12>"]
        paraOf "[number-text *[[12]] **[{style: \"kanji\"}]]\n" @?= ["<number 12 Just StyleKanji>"]
        errs "[kenten **[{shape: \"dot\"}]: x]\n" @?= []
        errs "[kenten **[{shape: \"nope\"}]: x]\n" @?= ["G02039"],
      testCase "an empty array and an empty hash spread nothing" $
        paraOf "[number-text 3 *[[]] **[{}]]\n" @?= ["<number 3 Nothing>"],
      testCase "block commands and the opening line of a code block" $ do
        fst (run ctx "@page-break *[[\"recto\"]]\n") @?= [ForcedBreak BreakRecto]
        fst (run ctx "@blank-line *[[2]]\n") @?= fst (run ctx "@blank-line 2\n")
        noLineSpans (fst (run ctx "```haskell **[{numbers: true}]\nx\n```\n")) @?= noLineSpans (fst (run ctx "```haskell numbers=true\nx\n```\n")),
      testCase "an attribute" $ do
        map blockLabel (resultBlocks (evalResult ctx "@label *[[\"p\"]]\na\n")) @?= [Just "p"]
        errs "@label *[[\"p\"]]\na\n" @?= [],
      testCase "a word and a string literal of the same text are the same argument where a name is read" $ do
        fst (run ctx "@page-break \"recto\"\n") @?= [ForcedBreak BreakRecto]
        map blockLabel (resultBlocks (evalResult ctx "@label \"p\"\na\n")) @?= [Just "p"]
        run ctx "@page-lines \"+1\"\n" @?= run ctx "@page-lines +1\n"
        verseOf "@style \"verse\"\n  A\n  B\n" @?= [[["A"], ["B"]]]
        paraOf "[style \"code\": ##1##]\n" @?= paraOf "[style code: ##1##]\n"
        paraOf "[style *[[\"code\"]]: ##1##]\n" @?= paraOf "[style code: ##1##]\n",
      testCase "a plugin's command gets the spread values" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let shown = PluginCommand (\vs _ sp -> Right ([Text sp (T.pack (show (map pluginArgValue vs)))], []))
            c = ctx {ctxPlugins = noPlugins {phCommands = Map.fromList [(greet, shown)]}}
        first (map (fmap stripSpans . paraInlines)) (run c "[greet *[[1, \"a\", 1...3]]]\n") @?= ([Just ["[VNat 1,VString \"a\",VRange 1 3]"]], [])
        snd (run c "[greet *[1]]\n") @?= ["G02111"],
      -- docs/adr/0110
      testCase "a plugin's command gets a keyword argument with its name, in the order of the source" $ do
        greet <- maybe (assertFailure "greet is not built in") pure (pluginCommandName "greet")
        let shown = PluginCommand (\vs _ sp -> Right ([Text sp (T.pack (show vs))], []))
            c = ctx {ctxPlugins = noPlugins {phCommands = Map.fromList [(greet, shown)]}}
            got src = first (map (fmap stripSpans . paraInlines)) (run c src)
        got "[greet a n=1]\n" @?= ([Just [T.pack (show [PluginPositional (VString "a"), PluginKeyword "n" (VNat 1)])]], [])
        got "[greet a **[{n: 1}]]\n" @?= got "[greet a n=1]\n"
        got "[greet n=1 n=2]\n" @?= ([Just [T.pack (show [PluginKeyword "n" (VNat 1)])]], ["G02077"]),
      testCase "G02111 and G02112: a spread of the wrong type, and the command is not run" $ do
        msgs "[number-text *[12]]\n" @?= [("G02111", "*[式] の値は配列でなければなりません: 自然数")]
        msgs "[number-text 12 **[[1]]]\n" @?= [("G02112", "**[式] の値は連想配列でなければなりません: 配列")]
        paraOf "a[number-text *[12]]b\n" @?= ["ab"]
        errs "@blank-line *[2]\n" @?= ["G02111"],
      testCase "G02077: a spread key that a keyword before it has" $ do
        errs "[number-text 12 style=kanji **[{style: \"tcy\"}]]\n" @?= ["G02077"]
        paraOf "[number-text 12 style=kanji **[{style: \"tcy\"}]]\n" @?= ["<number 12 Just StyleKanji>"],
      testCase "an error of the expression of a spread is the error of the expression" $
        errs "[number-text *[nope]]\n" @?= errs "[number-text [= nope]]\n",
      testCase "G02114: @manifest and @style-def read their arguments before the evaluation" $ do
        codesS "@manifest **[{a: \"line\"}]\n" @?= ["G02114"]
        codesS "@style-def character x **[{weight: \"bold\"}]\n" @?= ["G02114"],
      -- docs/adr ADR 0142: @import is read as written, as the project reads it
      testCase "@import *[[\"x.gm\"]] * as n is G03009 and binds no namespace (ADR 0142)" $ do
        errs "@import *[[\"x.gm\"]] * as n\n" @?= ["G03009"]
        usageImports (erUsage (evalResult ctx "@import *[[\"x.gm\"]] * as n\n")) @?= [],
      testCase "@import *[1] is G03009 only (ADR 0142)" $
        errs "@import *[1]\n" @?= ["G03009"],
      testCase "@import *[y] with y undefined is G03009 only (ADR 0142)" $
        errs "@import *[y]\n" @?= ["G03009"],
      testCase "@import **[{a: 1}] stays G03009 (ADR 0142)" $
        errs "@import **[{a: 1}]\n" @?= ["G03009"],
      testCase "a spread in @import has the message and position of the project's importsOf (ADR 0142)" $
        mapM_
          (\src -> diags src @?= importSites src)
          ["@import *[[\"x.gm\"]] * as n\n", "@import *[1]\n", "@import *[y]\n", "@import **[{a: 1}]\n"],
      -- docs/adr ADR 0143: one G02114 for each spread of @style, at the spread, in order
      testCase "@style in the body form gives G02114 at each spread (ADR 0143)" $
        g02114At "@style *[[\"a\"]] **[{b: 1}]\n  a\n" @?= [(7, 15), (16, 26)],
      testCase "@style in the attribute form gives G02114 at each spread (ADR 0143)" $
        g02114At "@style *[[\"a\"]] **[{b: 1}]\na\n" @?= [(7, 15), (16, 26)],
      testCase "@style with one spread gives one G02114 (ADR 0143)" $ do
        g02114At "@style **[{b: 1}]\n  a\n" @?= [(7, 17)]
        g02114At "@style **[{b: 1}]\na\n" @?= [(7, 17)],
      testCase "a paragraph after @style with two spreads is as without @style (ADR 0143)" $ do
        let paras src = [(st, stripSpans is) | Paragraph st is <- body src]
        paras "@style *[[\"a\"]] **[{b: 1}]\na\n" @?= [(Nothing, ["a"])]
        paras "@style *[[\"a\"]] **[{b: 1}]\n  a\n\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])],
      testCase "G02114: @style decides the lines of its body before the evaluation" $ do
        errs "@style *[[\"note\"]]\na\n" @?= ["G02114"]
        errs "@style *[[\"note\"]]\n  a\n" @?= ["G02114"]
    ]

-- | The same key twice among the keyword arguments (golem-parser ADR 0013).
duplicateKeyTests :: TestTree
duplicateKeyTests =
  testGroup
    "the same key twice is G02077 (golem-parser ADR 0013)"
    [ testCase "a built-in command keeps the first" $ do
        -- "[number-text 10 style=kanji style=tcy]": the second style=tcy is bytes 28 to 37
        [d | d@(c, _, _, _) <- diags "[number-text 10 style=kanji style=tcy]\n", c == "G02077"]
          @?= [("G02077", "同じキーを二度書いています: style", 28, 37)]
        paraOf "[number-text 10 style=kanji style=tcy]\n" @?= ["<number 10 Just StyleKanji>"],
      testCase "a block command keeps the first" $ do
        let (bs, ds) = run ctx "@toc depth=1 depth=3\n"
        ds @?= ["G02077"]
        bs @?= [ChannelOutput (TocOutput 1)],
      testCase "the line that opens a code block" $
        do
          -- "``` text" would make text a positional argument (G02069); the language follows the fence
          errs "```text numbers=true numbers=false\na\n```\n" @?= ["G02077"]
          filter (== "G02077") (errs "``` text numbers=true numbers=false\na\n```\n") @?= ["G02077"],
      testCase "a plugin command" $ do
        broken <- maybe (assertFailure "broken is built in") pure (pluginCommandName "broken")
        let hook = noPlugins {phCommands = Map.fromList [(broken, pluginOutput)]}
        snd (run ctx {ctxPlugins = hook} "[broken k=1 k=2]\n") @?= ["G02077"],
      testCase "every key after the first" $
        [(s, e) | (c, _, s, e) <- diags "[f k=1 k=2 k=3]\n", c == "G02077"] @?= [(7, 10), (11, 14)],
      testCase "different keys and an unexpanded **[...] are not" $ do
        filter (== "G02077") (errs "[f k=1 j=1]\n") @?= []
        filter (== "G02077") (errs "[f k=1 **[h]]\n") @?= [],
      testCase "@style-def is G02077 too (docs/adr ADR 0132)" $
        codesS "@style-def character x weight=bold weight=normal\n" @?= ["G02077"]
    ]

-- | A context whose styles are those of 'settingsStyle'.
sctx :: EvalContext
sctx =
  ctx
    { ctxStyle = settingsStyle,
      ctxCharStyles = Map.keysSet (stCharStyles settingsStyle),
      ctxParaStyles = paraLineBreaks settingsStyle
    }

runS :: EvalContext -> Text -> ([BlockBody], [Diagnostic], EvalResult)
runS c src = let (ds, r) = evalSource c src in (resultBodies r, ds, r)

codesS :: Text -> [Text]
codesS src = let (_, ds, _) = runS sctx src in map diagCodeText ds

-- | The notices of the evaluation (golem-syntax ADR 0002).
noticeTests :: TestTree
noticeTests =
  testGroup
    "notices (golem-syntax ADR 0002)"
    [ testCase "G02062: a @style-def over a style of style.toml or a built-in one" $ do
        let at src = [(c, m, s) | (c, m, s, _) <- diagsWith sctx src, c == "G02062"]
        at "@style-def paragraph body indent=1zw\n\nx\n" @?= [("G02062", "ファイルの中の定義が段落スタイルの body を上書きしています", 0)]
        at "@style-def paragraph letter based-on=body\n\nx\n" @?= []
        let headingStyle = either (error . show) id (parseStyle (FileId 9) "[fonts.heading]\nja = \"fonts/h.otf\"\n")
            hctx = ctx {ctxStyle = headingStyle, ctxCharStyles = Map.keysSet (stCharStyles headingStyle), ctxParaStyles = paraLineBreaks headingStyle}
        [c | (c, _, _, _) <- diagsWith hctx "@style-def character bold font=heading\n\n[bold: x]\n"] @?= ["G02062"]
        at "@style-def paragraph letter indent=1zw\n@style-def paragraph quote indent=2zw\n\nx\n" @?= [("G02062", "ファイルの中の定義が段落スタイルの quote を上書きしています", 39)],
      -- golem-driver ADR 0043
      testCase "G03100: a zero indent of table in @style-def, at the keyword; none for caption and sidenote (docs/adr/0367)" $ do
        let at src = [(c, m, st) | (c, m, st, _) <- diagsWith sctx src, c == "G03100"]
        at "@style-def paragraph table indent=0zw\n\nx\n" @?= [("G03100", "表のセルは字下げを掛けないので、table.indent = 0zw は効果がありません", 27)]
        at "@style-def paragraph table first-line-indent=\"0mm\"\n\nx\n" @?= [("G03100", "表のセルは字下げを掛けないので、table.first-line-indent = \"0mm\" は効果がありません", 27)]
        at "@style-def paragraph caption indent=0zw\n\nx\n" @?= []
        at "@style-def paragraph sidenote first-line-indent=\"0mm\"\n\nx\n" @?= []
        at "@style-def paragraph quote indent=0zw\n\nx\n" @?= []
        [c | (c, _, _, _) <- diagsWith sctx "@style-def paragraph caption indent=1zw\n\nx\n", c /= "G02062"] @?= []
        -- root ADR 0547 I2, I3: an indent table cannot take is G03144
        [c | (c, _, _, _) <- diagsWith sctx "@style-def paragraph table indent=1zw\n\nx\n"] @?= ["G03144"]
        let (_, ds, _) = runS sctx "@style-def paragraph table indent=0zw\n\nx\n"
        sort [(diagCode d, diagSeverity d) | d <- ds] @?= [(DiagnosticCode "G02062", Notice), (DiagnosticCode "G03100", Notice)],
      -- docs/adr/0189
      testCase "G03100 for a zero end-indent of table, G03118 for the spine in a vertical book, at the keyword" $ do
        [(c, st) | (c, _, st, _) <- diagsWith sctx "@style-def paragraph table end-indent=0zw\n\nx\n", c == "G03100"] @?= [("G03100", 27)]
        let vertical = either (error . show) id (parseStyle (FileId 0) "[page]\nsize = \"B6\"\nwriting-mode = \"vertical\"\n")
            vctx = ctx {ctxStyle = vertical, ctxCharStyles = Map.keysSet (stCharStyles vertical), ctxParaStyles = paraLineBreaks vertical}
        [(c, m, st) | (c, m, st, _) <- diagsWith vctx "@style-def paragraph quote size=1zw align=towards-spine\n\nx\n"]
          @?= [("G03118", "縦組みの本では、段落スタイル quote の align に towards-spine を書けません。ノドと小口は横組みの本でだけ使えます", 36)]
        [c | (c, _, _, _) <- diagsWith sctx "@style-def paragraph aside align=towards-spine\n\nx\n"] @?= [],
      testCase "G02062 is a notice" $ do
        let (_, ds, _) = runS sctx "@style-def paragraph body indent=1zw\n\nx\n"
        map diagSeverity ds @?= [Notice],
      testCase "G02063: [tcy: ...] of ASCII digits only" $ do
        [(c, m, s, e) | (c, m, s, e) <- diags "a[tcy: 10]b\n", c == "G02063"] @?= [("G02063", "数の縦中横は [number-text 10 style=tcy] でも書けます", 1, 10)]
        errs "[tcy: !?]\n" @?= []
        errs "[tcy: 1a]\n" @?= []
        errs "[number-text 10 style=tcy]\n" @?= [],
      -- golem-parser ADR 0012
      testCase "G02079: an escaped space at the end of a line of a paragraph that keeps its lines" $ do
        -- "@style verse\n" is 13 bytes; "ab\\ " starts at 13
        verseTexts "@style verse\nab\\ \n" @?= [[("ab", 13, 15)]]
        notices "@style verse\nab\\ \n" @?= [("G02079", "行末のエスケープした空白は無視されます", 15, 16)]
        verseTexts "@style verse\ncd\\ \\ \n" @?= [[("cd", 13, 15)]]
        notices "@style verse\ncd\\ \\ \n" @?= [("G02079", "行末のエスケープした空白は無視されます", 15, 16)]
        map (map fst3) (verseTexts "@style verse\nef\\\t\n") @?= [["ef"]]
        map fst4 (notices "@style verse\nef\\\t\n") @?= ["G02079"],
      testCase "G02079: plain spaces after the escape" $ do
        map (map fst3) (verseTexts "@style verse\ngh\\    \n") @?= [["gh"]]
        map fst4 (notices "@style verse\ngh\\    \n") @?= ["G02079"],
      testCase "no G02079 for plain spaces at the end of a line" $ do
        map (map fst3) (verseTexts "@style verse\nij  \n") @?= [["ij"]]
        notices "@style verse\nij  \n" @?= [],
      testCase "an escaped indent: G02064 only, and the text starts at its first letter" $ do
        verseTexts "@style verse\n\\ gh\n" @?= [[("gh", 15, 17)]]
        map fst4 (notices "@style verse\n\\ gh\n") @?= ["G02064"]
        map (map fst3) (verseTexts "@style verse\n\\ \\ gh\n") @?= [["gh"]]
        map fst4 (notices "@style verse\n\\ \\ gh\n") @?= ["G02064"]
        map (map fst3) (verseTexts "@style verse\n\\  \\ gh\n") @?= [["gh"]]
        map fst4 (notices "@style verse\n\\  \\ gh\n") @?= ["G02064"],
      testCase "a line of an escaped space alone is G02064 only, not G02079 too" $ do
        -- "@style verse\na\n" is 15 bytes; the escape of the second line is at 15
        notices "@style verse\na\n\\ \n" @?= [("G02064", "行頭のエスケープした空白は無視されます。字下げには全角の空白を使います", 15, 16)],
      testCase "an escape at each end of one line is G02064 and G02079" $
        -- "@style verse\n" is 13 bytes; "\\ gh\\ ": the escapes at 13 and 17
        [(c, s) | (c, _, s, _) <- notices "@style verse\n\\ gh\\ \n"] @?= [("G02064", 13), ("G02079", 17)],
      testCase "G02079 once for each line that ends in an escape" $
        -- "@style verse\n" is 13 bytes; "ab\\ \n" is 5, so "cd\\ " starts at 18
        [(c, s) | (c, _, s, _) <- notices "@style verse\nab\\ \ncd\\ \n"] @?= [("G02079", 15), ("G02079", 20)],
      testCase "an escaped space inside a line stays" $ do
        map (map fst3) (verseTexts "@style verse\na\\ b\n") @?= [["a b"]]
        notices "@style verse\na\\ b\n" @?= [],
      testCase "a paragraph that joins its lines keeps the escaped space" $ do
        paraOf "ij\\ \nkl\n" @?= ["ij kl"]
        errs "ij\\ \nkl\n" @?= [],
      testCase "G02064: an escaped space at the start of a line of a paragraph that keeps its lines" $ do
        [(c, m, s) | (c, m, s, _) <- diags "@style verse\n  a\n  \\ x\n", c == "G02064"]
          @?= [("G02064", "行頭のエスケープした空白は無視されます。字下げには全角の空白を使います", 19)]
        errs "@style verse\n  \\ x\n" @?= ["G02064"]
        errs "@style quote\n  \\ x\n" @?= []
        errs "\\ x\n" @?= []
        errs "@style verse\n  a\\ b\n" @?= []
        -- the escaped space is dropped as before (golem-parser ADR 0010)
        verseOf "@style verse\n  a\n  \\ x\n" @?= [[["a"], ["x"]]],
      testCase "ADR 0341 I1: positional @listing keeps its content" $ do
        [(c, m, s, e) | (c, m, s, e) <- diags "@listing src=src/Main.hs\n", c == "G02250"]
          @?= [("G02250", "@listing の src= は使えません。パスを最初の引数に移します", 9, 24)]
        errs "@listing src/Main.hs\n" @?= []
        listingRequests "@listing a.txt lines=1...1\n" >>= (@?= 1),
      testCase "ADR 0341 I1: a range in lines= is no error on the path" $ do
        let src = "@listing src/Main.hs lines=1-2\n"
            ds = diags src
        [c | (c, _, _, _) <- ds, c `elem` ["G02250", "G02253"]] @?= []
        -- the range gives its own code at lines=, apart from the path (G02251 after ADR 0342)
        [(s, e) | (c, _, s, e) <- ds, c == "G02251"] @?= [spanOf src "lines=1-2"],
      testCase "the span of each @number by the span of its block" $ do
        let r = evalResult ctx "+ a\n@number 3\n+ b\n\n@number 2\n# h\n"
        Map.toList (erNumberSites r) @?= [(mkSpan (FileId 1) 14 18, mkSpan (FileId 1) 4 14), (mkSpan (FileId 1) 29 33, mkSpan (FileId 1) 19 29)]
    ]

-- | The file settings: @manifest and @style-def (docs/adr ADR 0014).
settingsTests :: TestTree
settingsTests =
  testGroup
    "file settings (docs/adr ADR 0014)"
    [ testCase "@style-def paragraph defines a style for the file" $ do
        let (bs, ds, r) = runS sctx "@style-def paragraph letter line-breaks=keep\n\n@style letter\na\nb\n"
        map stripped bs @?= [(Just "letter", ["a", "<br>", "b"])]
        ds @?= []
        assertBool "erStyles" (Map.member "letter" (lsParaStyles (erStyles r))),
      testCase "a local style inherits through based-on" $ do
        let (bs, ds, _) = runS sctx "@style-def paragraph letter based-on=verse\n\n@style letter\na\nb\n"
        map stripped bs @?= [(Just "letter", ["a", "<br>", "b"])]
        ds @?= [],
      testCase "@style-def character defines a character style for the file" $ do
        let (bs, ds, _) = runS sctx "@style-def character term color=accent\n\n[style term: x]\n"
        map stripped bs @?= [(Nothing, ["<term>", "x"])]
        ds @?= []
        let (_, ds', _) = runS sctx "[style term: x]\n"
        map (\d -> let DiagnosticCode c = diagCode d in c) ds' @?= ["G02018"]
        assertBool "message" (all (T.isInfixOf "定義されていない" . diagMessage) ds'),
      testCase "the file settings may run into the next block without a blank line" $ do
        let (bs, ds, _) = runS sctx "@style-def paragraph letter\n@style letter\na\n"
        map stripped bs @?= [(Just "letter", ["a"])]
        ds @?= []
        let (bs', ds', _) = runS sctx "%% 設定 %%\n@style-def paragraph letter\n@label p\na\n"
        map stripped bs' @?= [(Nothing, ["a"])]
        ds' @?= [],
      testCase "character and paragraph styles are separate name spaces" $
        codesS "@style-def character note\n@style-def paragraph note\n\nx\n" @?= [],
      testCase "a name defined twice in a file is G02053" $ do
        codesS "@style-def paragraph a\n@style-def paragraph a\n" @?= ["G02053"]
        -- the first overrides quote of style.toml (golem-syntax ADR 0002)
        codesS "@style-def paragraph quote\n@style-def paragraph quote indent=1zw\n" @?= ["G02053", "G02062"],
      testCase "a style of style.toml or a built-in style may be overridden" $ do
        let ok src name = do
              let (_, ds, r) = runS sctx src
              -- G02062 tells the override (golem-syntax ADR 0002)
              map diagCode ds @?= [DiagnosticCode "G02062"]
              assertBool (T.unpack name) (Map.member name (lsParaStyles (erStyles r)) || Map.member name (lsCharStyles (erStyles r)))
        ok "@style-def paragraph body indent=1zw\n\nx\n" "body"
        ok "@style-def character strong synthetic-italic=true\n\n[strong: x]\n" "strong"
        ok "@style-def paragraph quote indent=1zw\n\n@style quote\nx\n" "quote",
      testCase "an override of verse changes how its newlines are read" $ do
        let (bs, _, _) = runS sctx "@style-def paragraph verse line-breaks=join\n\n@style verse\na\nb\n"
        map stripped bs @?= [(Just "verse", ["ab"])]
        let (bs', _, _) = runS sctx "@style verse\na\nb\n"
        map stripped bs' @?= [(Just "verse", ["a", "<br>", "b"])],
      testCase "the arguments of @style-def and @manifest, a code for each cause (docs/adr ADR 0132)" $ do
        mapM_
          (\(src, cs) -> (src, codesS src) @?= (src, cs))
          [ ("@style-def\n", ["G02052"]),
            ("@style-def paragraph\n", ["G02052"]),
            ("@style-def paragraph a b\n", ["G02052"]),
            ("@manifest line\n", ["G02052"]),
            ("@style-def table a\n", ["G02117"]),
            ("@style-def paragraph a font=[= \"x\"]\n", ["G02116"]),
            ("@style-def [= \"paragraph\"] a\n", ["G02116"]),
            ("@manifest title=[= \"x\"]\n", ["G02116"]),
            ("@manifest paragraph-separator=[= \"line\"]\n", ["G02116"]),
            ("@style-def paragraph a indent=1zw indent=2zw\n", ["G02077"]),
            ("@style-def character x weight=bold weight=normal\n", ["G02077"]),
            ("@manifest title=x title=x\n", ["G02077"]),
            ("@manifest paragraph-separator=line paragraph-separator=line\n", ["G02077"]),
            ("@style-def paragraph a\n  x\n", ["G02097"]),
            ("@manifest title=x\n  a\n", ["G02097"]),
            ("@manifest paragraph-separator=line\n  a\n", ["G02097"]),
            ("@manifest\n", ["G02115"]),
            ("@style-def table a b\n", ["G02117", "G02052"])
          ],
      -- a body does not hide the errors of the arguments: a code for each cause (the audit of 2026-11-04, F-44)
      testCase "a @manifest with a body reports the errors of its arguments too (docs/adr ADR 0132)" $ do
        mapM_
          (\(src, cs) -> (src, codesS src) @?= (src, cs))
          [ ("@manifest title=x title=x\n  a\n", ["G02077", "G02097"]),
            ("@manifest line\n  a\n", ["G02052", "G02097"]),
            ("@manifest title=[= \"x\"]\n  a\n", ["G02116", "G02097"]),
            ("@manifest *[[1]] paragraph-separator=line\n  a\n", ["G02114", "G02097"]),
            ("@style-def paragraph a indent=1zw indent=2zw\n  x\n", ["G02077", "G02097"])
          ]
        -- the @manifest is left out as before: no override applies, and the keys are not checked against [source]
        let (_, ds, r) = runS sctx "@manifest paragraph-separator=line paragraph-separator=line\n  a\n"
        map diagCodeText ds @?= ["G02077", "G02097"]
        erSource r @?= ctxSource sctx
        codesS "@manifest title=x\n  a\n" @?= ["G02097"],
      testCase "the positions and messages of the codes of @style-def and @manifest (docs/adr ADR 0132)" $ do
        let at src = let (_, ds, _) = runS sctx src in [(diagCodeText d, spanStart (diagSpan d), diagMessage d) | d <- ds]
        at "@style-def table a\n" @?= [("G02117", 11, "未知のスタイルの種類です: table。character、paragraph、regex、gradient のどれかを書きます")]
        at "@style-def paragraph a b\n" @?= [("G02052", 23, "@style-def には種類（character、paragraph、regex、gradient）と名前を書きます")]
        at "@style-def paragraph\n" @?= [("G02052", 0, "@style-def には種類（character、paragraph、regex、gradient）と名前を書きます")]
        at "@manifest\n" @?= [("G02115", 0, "@manifest には key=value を一つ以上書きます")]
        at "@manifest title=[= \"x\"]\n" @?= [("G02116", 10, "値は語か文字列で書きます")]
        at "@manifest title=x title=x\n" @?= [("G02077", 18, "同じキーを二度書いています: title")]
        at "@style-def paragraph a\n  x\n" @?= [("G02097", 23, "@style-def は本体を持てません")],
      testCase "the rest of a wrong @manifest applies; a wrong @style-def is dropped (docs/adr ADR 0132)" $ do
        let (bs, ds, r) = runS sctx "@manifest line paragraph-separator=line\n\na\nb\n"
        map diagCodeText ds @?= ["G02052"]
        erSource r @?= SourceSettings LineSeparated
        map stripped bs @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        codesS "@style-def table a\n\n@style a\nx\n" @?= ["G02117", "G02047"],
      testCase "the kind and the name of @style-def as string literals (docs/adr ADR 0132)" $ do
        let (bs, ds, _) = runS sctx "@style-def \"paragraph\" \"note\"\n\n@style note\na\n"
        ds @?= []
        map stripped bs @?= [(Just "note", ["a"])],
      testCase "@manifest overrides only the keys of [source] (G02050, G02164)" $ do
        codesS "@manifest title=x\n" @?= ["G02164"]
        codesS "@manifest paragraph-separater=line\n" @?= ["G02050"]
        let (bs, ds, _) = runS sctx "@manifest title=x\n@label p\na\n"
        map (\d -> let DiagnosticCode c = diagCode d in c) ds @?= ["G02164"]
        map stripped bs @?= [(Nothing, ["a"])],
      testCase "@style-def regex adds a regex style for the file (docs/adr ADR 0015)" $ do
        let (bs, ds, _) = runS sctx "@style-def regex body pattern=\"\\\\d+\" style=bold\n\na1\n"
        map stripped bs @?= [(Nothing, ["a", "<bold>", "1"])]
        ds @?= []
        let (bs', _, _) = runS sctx "a1\n"
        map stripped bs' @?= [(Nothing, ["a1"])],
      testCase "a value of the wrong type in @style-def is in Japanese (golem-project ADR 0007)" $ do
        let (_, ds, _) = runS sctx "@style-def character term font=1\n\nx\n"
        [(x, diagMessage d) | d <- ds, let { DiagnosticCode x = diagCode d }] @?= [("G03142", "@style-def の値が不正です: font には文字列を書きます（整数が書かれています）")],
      testCase "the errors of @style-def regex (docs/adr ADR 0015); root ADR 0547 I2, I3: a missing key G03166, an unknown key G03136" $ do
        codesS "@style-def regex nope pattern=x style=bold\n" @?= ["G03013"]
        codesS "@style-def regex body style=bold\n" @?= ["G03166"]
        codesS "@style-def regex body pattern=\"\\\\1\" style=bold\n" @?= ["G03015"]
        codesS "@style-def regex body\n" @?= ["G03166"]
        codesS "@style-def regex body pattern=x style=nope\n" @?= ["G03013"]
        codesS "@style-def regex body pattern=x style=bold colour=x\n" @?= ["G03136"]
        codesS "@style-def regex body pattern=x pattern=y style=bold\n" @?= ["G02077"],
      testCase "root ADR 0547 I2, I3: regex-styles in @style-def paragraph is an unknown key (G03136), a rule of a wrong type G03142" $ do
        codesS "@style-def paragraph p regex-styles=x\n" @?= ["G03136"]
        codesS "@style-def paragraph p rule-before=solid\n" @?= ["G03142"]
        codesS "@style-def paragraph p rule-before=true\n" @?= ["G03006"],
      testCase "a wrong regex style is reported at its line and dropped, the others stay" $ do
        let src = "@style-def regex body pattern=a style=bold\n@style-def regex body pattern=\"\\\\1\" style=bold\n@style-def regex body pattern=b style=nope\n\nab\n"
            (bs, ds, r) = runS sctx src
        [(x, spanStart (diagSpan d)) | d <- ds, let { DiagnosticCode x = diagCode d }] @?= [("G03015", 43), ("G03013", 90)]
        Map.lookup "body" (lsRegexStyles (erStyles r)) @?= Just [RegexStyleDef "a" "bold" Nothing Nothing]
        map stripped bs @?= [(Nothing, ["<bold>", "a", "b"])],
      testCase "the regex styles of a file are added in the order written, not G02053" $ do
        let (bs, ds, r) = runS sctx "@style-def regex body pattern=\"[0-9]+\" style=bold\n@style-def regex body pattern=2 style=italic\n\n12\n"
        ds @?= []
        Map.lookup "body" (lsRegexStyles (erStyles r)) @?= Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing, RegexStyleDef "2" "italic" Nothing Nothing]
        map stripped bs @?= [(Nothing, ["<bold>", "1", "<bold>", "<italic>", "2"])],
      testCase "a regex style may use a character style and a paragraph style of the file" $ do
        let (bs, ds, _) = runS sctx "@style-def character n synthetic-bold=true\n@style-def paragraph letter\n@style-def regex letter pattern=x style=n\n\n@style letter\naxb\n"
        ds @?= []
        map stripped bs @?= [(Just "letter", ["a", "<n>", "x", "b"])],
      testCase "a word of digits is read as the pattern" $ do
        let (bs, ds, _) = runS sctx "@style-def regex body pattern=12 style=bold\n\na12\n"
        ds @?= []
        map stripped bs @?= [(Nothing, ["a", "<bold>", "12"])],
      testCase "a regex style of style.toml applies" $ do
        let st = either (error . show) id (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = '[0-9]+', style = \"bold\" }]\n")
            c = sctx {ctxStyle = st}
            (bs, ds, _) = runS c "第12章\n"
        ds @?= []
        map stripped bs @?= [(Nothing, ["第", "<bold>", "12", "章"])],
      testCase "the text a filter gives is matched too" $ do
        let hook = noPlugins {phApplyFilters = \h _ (Document f bs0) -> Right (Document f (bs0 <> [Block (mkSpan f 0 1) Nothing Nothing (Paragraph Nothing [Text (mkSpan f 0 1) "x9"])]), [], h)}
            (bs, ds, _) = runS sctx {ctxPlugins = hook} "@style-def regex body pattern=\"[0-9]\" style=bold\n\na\n"
        ds @?= []
        map stripped bs @?= [(Nothing, ["a"]), (Nothing, ["x", "<bold>", "9"])],
      testCase "an invalid definition is reported at its @style-def and dropped" $ do
        let at src = let (_, ds, _) = runS sctx src in [(x, spanStart (diagSpan d)) | d <- ds, let DiagnosticCode x = diagCode d]
        at "@style-def paragraph Letter\n" @?= [("G03146", 0)]
        at "@style-def paragraph a line-breaks=x\n" @?= [("G03006", 0)]
        at "@style-def paragraph a based-on=nope\n" @?= [("G03013", 0)]
        -- the paths of style.toml are not used for a file (golem-project ADR 0008)
        let grid = either (error . show) id (parseStyle (FileId 0) "[page]\nsize = \"A5\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 40\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"14mm\", gutter = \"14mm\" }\n")
            (_, gds, _) = runS sctx {ctxStyle = grid} "@style-def paragraph big size=30Q\n\na\n"
        [(x, spanStart (diagSpan d)) | d <- gds, let { DiagnosticCode x = diagCode d }, x == "G03011"] @?= [("G03011", 0)]
        codesS "@style-def paragraph a based-on=nope\n\n@style a\nx\n" @?= ["G03013", "G02047"]
        -- root ADR 0547 I2: a cause split off G03013 drops the definition as G03013 did
        codesS "@style-def paragraph a based-on=a\n\n@style a\nx\n" @?= ["G03147", "G02047"],
      testCase "@manifest and @style-def elsewhere are G02049" $ do
        codesS "a\n\n@style-def paragraph letter\n" @?= ["G02049"]
        codesS "@label x\n@style-def paragraph letter\na\n" @?= ["G02049"]
        codesS "a\n\n@manifest paragraph-separator=line\n" @?= ["G02049"],
      testCase "@manifest overrides how the file is read" $ do
        let paras c src = let (bs, _, _) = runS c src in map stripped bs
            lineS = sctx {ctxSource = SourceSettings LineSeparated}
            (_, ds, r) = runS sctx "@manifest paragraph-separator=line\n\na\nb\n"
        paras sctx "@manifest paragraph-separator=line\n\na\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        ds @?= []
        erSource r @?= SourceSettings LineSeparated
        paras sctx "@manifest paragraph-separator=\"line\"\na\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        codesS "@manifest paragraph-separator=\"line\"\na\nb\n" @?= []
        paras sctx "%% 設定 %%\n@manifest paragraph-separator=line\n\na\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        map blockLabel (resultBlocks (evalResult sctx "@manifest paragraph-separator=line\n@label p\na\nb\n")) @?= [Just "p", Nothing]
        paras lineS "@manifest paragraph-separator=blank-line\n\na\nb\n" @?= [(Nothing, ["ab"])],
      testCase "@manifest elsewhere does not apply" $ do
        let (_, ds, r) = runS sctx "a\n\n@manifest paragraph-separator=line\n"
        map (\d -> let DiagnosticCode c = diagCode d in c) ds @?= ["G02049"]
        erSource r @?= ctxSource sctx,
      testCase "the keys and values of @manifest (G02050, G02051, G02077, G02097, G02116, G02164)" $ do
        codesS "@manifest title=x\n" @?= ["G02164"]
        codesS "@manifest paragraph-separater=line\n" @?= ["G02050"]
        codesS "@manifest paragraph-separator=lines\n" @?= ["G02051"]
        mapM_
          (\(src, c) -> (src, codesS src) @?= (src, [c]))
          [ ("@manifest paragraph-separator=line paragraph-separator=line\n", "G02077"),
            ("@manifest paragraph-separator=[= \"line\"]\n", "G02116"),
            ("@manifest paragraph-separator=line\n  a\n", "G02097")
          ]
        let (bs, ds, _) = runS sctx "@manifest title=x paragraph-separator=line\n\na\nb\n"
        map (\d -> let DiagnosticCode c = diagCode d in c) ds @?= ["G02164"]
        map stripped bs @?= [(Nothing, ["a"]), (Nothing, ["b"])],
      testCase "@manifest and @style-def together, without a blank line" $ do
        let (bs, ds, _) = runS sctx "@manifest paragraph-separator=line\n@style-def paragraph letter\n@style letter\n:::\na\nb\n:::\n"
        map stripped bs @?= [(Just "letter", ["a"]), (Just "letter", ["b"])]
        ds @?= [],
      testCase "a filter may give the paragraph styles of the file" $ do
        let hook = noPlugins {phApplyFilters = \h _ (Document f bs) -> Right (Document f (bs <> [Block (mkSpan f 0 1) Nothing Nothing (Paragraph (Just "letter") [])]), [], h)}
        codesS "x\n" @?= []
        let (_, ds, _) = runS sctx {ctxPlugins = hook} "@style-def paragraph letter\n\nx\n"
        ds @?= []
        let (_, ds', _) = runS sctx {ctxPlugins = hook} "x\n"
        map (\d -> let DiagnosticCode c = diagCode d in c) ds' @?= ["G02047"]
    ]
  where
    stripped = \case
      Paragraph st is -> (st, stripSpans is)
      other -> error (show other)

-- ------------------------------------------------------------------ paragraph separator

-- | The context of the line style (docs/adr ADR 0013).
lineCtx :: EvalContext
lineCtx = ctx {ctxSource = SourceSettings LineSeparated}

-- | The blocks of a source in 'ctx' and the codes of its diagnostics.
blocksAndCodes :: Text -> ([Block], [Text])
blocksAndCodes src = let (ds, r) = evalSource ctx src in (resultBlocks r, map diagCodeText ds)

-- | The blocks of a source in a context.
blocksIn :: EvalContext -> Text -> [Block]
blocksIn c = resultBlocks . evalResult c

-- | Each block as its paragraph style and text, or its constructor.
shapes :: EvalContext -> Text -> [(Maybe StyleRef, [Text])]
shapes c = map (shapeOf . blockBody) . blocksIn c

shapeOf :: BlockBody -> (Maybe StyleRef, [Text])
shapeOf = \case
  Paragraph st is -> (st, stripSpans is)
  Heading _ _ is -> (Just "#", stripSpans is)
  other -> (Just "?", [T.pack (show other)])

separatorTests :: TestTree
separatorTests =
  testGroup
    "paragraph separator (docs/adr ADR 0013)"
    [ testCase "root ADR 0398 I1: manuscript separator and named command have the same IR" $ do
        map shapeOf (body "前\n---\n後\n") @?= map shapeOf (body "前\n@separator default\n後\n")
        body "---\n" @?= [Separator "default"],
      testCase "root ADR 0398 A5: a separator line inside a list is rejected" $
        assertBool "nested separator diagnostic" ("G02159" `elem` errs "- item\n\n  ---\n"),
      testCase "root ADR 0398 I2: escaped hyphens remain text" $ case body "\\---\n" of
        [Paragraph Nothing [Text _ "---"]] -> pure ()
        other -> assertFailure (show other),
      testCase "one newline separates paragraphs in the line style only" $ do
        shapes lineCtx "a\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        shapes ctx "a\nb\n" @?= [(Nothing, ["ab"])],
      testCase "blank lines separate paragraphs in both styles" $ do
        shapes lineCtx "a\n\n\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        shapes ctx "a\n\n\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])],
      testCase "spaces and tabs at the start of a line go; the ideographic space stays" $ do
        shapes lineCtx "a\n  b\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        shapes lineCtx "a\n\tb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        shapes lineCtx "a\n\x3000b\n" @?= [(Nothing, ["a"]), (Nothing, ["\x3000b"])],
      testCase "a line of comments makes no paragraph; a comment across lines does not separate" $ do
        shapes lineCtx "a\n%% c %%\nb\n" @?= [(Nothing, ["a"]), (Nothing, ["b"])]
        length (shapes lineCtx "a %% x\ny %% b\n") @?= 1,
      testCase "a proofreading comment alone on a line stays a paragraph" $
        length (shapes lineCtx "a\n%%= c %%\nb\n") @?= 3,
      testCase "newlines in a prose slot neither separate nor make characters" $
        shapes lineCtx "[note: x\ny] z\nw\n" @?= [(Nothing, ["<note 1>", "xy", " z"]), (Nothing, ["w"])],
      testCase "an attribute goes to the first line only" $ do
        let bs = blocksIn lineCtx "@label p\na\nb\n"
        map blockLabel bs @?= [Just "p", Nothing]
        map (shapeOf . blockBody) bs @?= [(Nothing, ["a"]), (Nothing, ["b"])],
      testCase "a keep style keeps its lines; its stanzas are separated by blank lines" $ do
        shapes lineCtx "@style verse\na\\\nb\n" @?= [(Just "verse", ["a", "<br>", "b"])]
        shapes lineCtx "@style verse\n:::\na\\\nb\n\nc\n:::\n" @?= [(Just "verse", ["a", "<br>", "b"]), (Just "verse", ["c"])],
      testCase "the body of a join style is split" $
        shapes lineCtx "@style quote\n:::\na\nb\n:::\n" @?= [(Just "quote", ["a"]), (Just "quote", ["b"])],
      testCase "the continuation line of a list item is the next paragraph of the item" $
        case map blockBody (blocksIn lineCtx "- a\n  b\n") of
          [BulletList [ListItem Nothing bs]] -> map (shapeOf . blockBody) bs @?= [(Nothing, ["a"]), (Nothing, ["b"])]
          other -> assertFailure (show other),
      testCase "a block starts at the start of a line in both styles" $ do
        shapes lineCtx "a\n# h\nb\n" @?= [(Nothing, ["a"]), (Just "#", ["h"]), (Nothing, ["b"])]
        shapes ctx "a\n# h\nb\n" @?= [(Nothing, ["a"]), (Just "#", ["h"]), (Nothing, ["b"])],
      testCase "a caption of a figure is split" $
        case map blockBody (blocksIn lineCtx "@figure images/a.png alt=a\n:::\nc1\nc2\n:::\n") of
          [FigureBlock f] -> map (shapeOf . blockBody) (figCaption f) @?= [(Nothing, ["c1"]), (Nothing, ["c2"])]
          other -> assertFailure (show other),
      testCase "an evaluated file records the paragraph separator of its context" $ do
        erSource (evalResult lineCtx "a\n") @?= SourceSettings LineSeparated
        erSource (evalResult ctx "a\n") @?= SourceSettings BlankLineSeparated
    ]

-- ------------------------------------------------------------------ hard breaks

-- | Hard line breaks (docs/adr ADR 0016), in both paragraph separators.
hardBreakTests :: TestTree
hardBreakTests =
  testGroup
    "hard line breaks (docs/adr ADR 0016)"
    [ testCase "a backslash at the end of a line breaks the line" $
        mapM_ (\c -> shapes c "a\\\nb\n" @?= [(Nothing, ["a", "<br>", "b"])]) [ctx, lineCtx],
      testCase "the line style makes the two lines one paragraph" $
        shapes lineCtx "a\\\nb\nc\n" @?= [(Nothing, ["a", "<br>", "b"]), (Nothing, ["c"])],
      testCase "the blank-line style joins the next newline" $
        shapes ctx "a\\\nb\nc\n" @?= [(Nothing, ["a", "<br>", "bc"])],
      testCase "a keep style has one break per line" $
        mapM_ (\c -> shapes c "@style verse\n  a\\\n  b\n" @?= [(Just "verse", ["a", "<br>", "b"])]) [ctx, lineCtx],
      testCase "a join style breaks the line" $
        mapM_ (\c -> shapes c "@style quote\na\\\nb\n" @?= [(Just "quote", ["a", "<br>", "b"])]) [ctx, lineCtx],
      testCase "an item of a list" $
        mapM_
          ( \c -> case map blockBody (blocksIn c "- a\\\n  b\n") of
              [BulletList [ListItem Nothing bs]] -> map (shapeOf . blockBody) bs @?= [(Nothing, ["a", "<br>", "b"])]
              other -> assertFailure (show other)
          )
          [ctx, lineCtx],
      testCase "a caption of a figure" $
        mapM_
          ( \c -> case map blockBody (blocksIn c "@figure images/a.png alt=a\n  c1\\\n  c2\n") of
              [FigureBlock f] -> map (shapeOf . blockBody) (figCaption f) @?= [(Nothing, ["c1", "<br>", "c2"])]
              other -> assertFailure (show other)
          )
          [ctx, lineCtx],
      testCase "a hard break in a prose slot is G02056" $ do
        errs "[note: a\\\nb] c\n" @?= ["G02056"]
        paraOf "[note: a\\\nb] c\n" @?= ["<note 1>", "ab", " c"],
      testCase "an empty line is G02057 and the paragraph is valid" $
        mapM_
          ( \c ->
              mapM_
                ( \src -> do
                    let (bs, es) = run c src
                    assertEqual (show src) ["G02057"] es
                    map snd (validateDocument (const (Just 1000)) [] (Document (FileId 1) [Block (mkSpan (FileId 1) 0 1) Nothing Nothing b | b <- bs])) @?= []
                )
                ["\\\na\n", "a\\\n\\\nb\n", "a\\\n%% c %%\nb\n"]
          )
          [ctx, lineCtx],
      testCase "a file with a hard break still records the line-separated paragraphs" $ do
        erSource (evalResult lineCtx "a\\\nb\n") @?= SourceSettings LineSeparated
    ]

-- | Forced page breaks (docs/adr ADR 0017).
breakTests :: TestTree
breakTests =
  testGroup
    "forced breaks (docs/adr ADR 0017)"
    [ testCase "each kind of break is a block" $ do
        run ctx "@page-break\n\na\n" @?= ([ForcedBreak BreakPage, Paragraph Nothing [Text (mkSpan (FileId 1) 13 14) "a"]], [])
        run ctx "@page-break recto\n" @?= ([ForcedBreak BreakRecto], [])
        run ctx "@page-break verso\n" @?= ([ForcedBreak BreakVerso], [])
        run ctx "@column-break\n" @?= ([ForcedBreak BreakColumn], []),
      testCase "a break right before a block goes before it, without G02011" $ do
        let (bs, es) = run ctx "@page-break recto\n# h\n"
        es @?= []
        map shape bs @?= ["break BreakRecto", "heading"],
      testCase "a label skips the break and goes to the block, wherever the break stands" $ do
        let check src = do
              let (bs, es) = blocksAndCodes src
              es @?= []
              [(blockLabel b, shape (blockBody b)) | b <- bs] @?= [(Nothing, "break BreakPage"), (Just "x", "heading")]
        check "@page-break\n@label x\n# h\n"
        check "@label x\n@page-break\n# h\n",
      testCase "a label with only a break after it has no target" $
        errs "@label x\n@page-break\n\na\n" @?= ["G02010"],
      testCase "a wrong argument of @page-break is G02058, a wrong number of them G02165 (docs/adr ADR 0060, root ADR 0547)" $ do
        assertEqual "@page-break page" [("G02058", "@page-break の引数は recto か verso です")] (msgs "@page-break page\n")
        mapM_
          (\src -> assertEqual (T.unpack src) [("G02165", "@page-break に書く引数の数が違います。recto か verso を一つまで書きます")] (msgs src))
          [ "@page-break recto verso\n",
            "@page-break x=1\n"
          ],
      testCase "an argument of @column-break is G02096 (docs/adr ADR 0060)" $
        msgs "@column-break recto\n" @?= [("G02096", "@column-break は引数を取りません")],
      testCase "a body under a break is G02097 at its first block (docs/adr ADR 0060)" $ do
        diags "@page-break\n  a\n" @?= [("G02097", "@page-break は本体を持てません", 12, 16)]
        msgs "@column-break\n  a\n" @?= [("G02097", "@column-break は本体を持てません")],
      testCase "an argument and a body are G02096 then G02097 (docs/adr ADR 0060)" $
        map fst (msgs "@column-break recto\n  a\n") @?= ["G02096", "G02097"],
      testCase "a break not at the top of the document is G02059 and dropped" $ do
        mapM_
          ( \src -> do
              let (bs, es) = blocksAndCodes src
              assertEqual (T.unpack src) ["G02059"] es
              assertBool (T.unpack src) (not (any hasBreak bs))
          )
          [ "- a\n\n  @page-break\n",
            "= t\n  @page-break\n",
            "@figure images/a.png alt=a\n  @page-break\n"
          ]
        errs "@style quote\n  @page-break\n" @?= ["G02046"]
    ]
  where
    shape :: BlockBody -> Text
    shape = \case
      ForcedBreak k -> "break " <> T.pack (show k)
      Heading {} -> "heading"
      Paragraph {} -> "paragraph"
      other -> T.pack (show other)
    hasBreak (Block _ _ _ b) = case b of
      ForcedBreak _ -> True
      BulletList items -> any (any hasBreak . itemBlocks) items
      OrderedList items -> any (any hasBreak . itemBlocks) items
      DefList gs -> any (any (any hasBreak) . dgDefs) gs
      FigureBlock f -> any hasBreak (figCaption f)
      _ -> False

-- | Manual control of page breaks (docs/adr ADR 0030).
pageControlTests :: TestTree
pageControlTests =
  testGroup
    "manual control of page breaks (docs/adr ADR 0030)"
    [ testCase "each control is a block" $ do
        run ctx "a\n\n@no-page-break\n\nb\n" @?= ([Paragraph Nothing [Text (mkSpan (FileId 1) 0 1) "a"], PageControl NoBreak, Paragraph Nothing [Text (mkSpan (FileId 1) 19 20) "b"]], [])
        run ctx "@need-lines 5\n" @?= ([PageControl (NeedLines 5)], [])
        run ctx "@page-lines +1\n" @?= ([PageControl (AdjustLines 1)], [])
        run ctx "@page-lines -2\n" @?= ([PageControl (AdjustLines (-2))], []),
      testCase "a label skips the control and goes to the block" $ do
        let (ds, r) = evalSource ctx "@need-lines 3\n@label x\n# h\n"
        map diagCode ds @?= []
        [(blockLabel b, isControl (blockBody b)) | b <- resultBlocks r] @?= [(Nothing, True), (Just "x", False)],
      testCase "a wrong argument of @need-lines is G02070, a wrong number of them G02165 (docs/adr ADR 0060, root ADR 0547)" $ do
        mapM_
          (\src -> assertEqual (T.unpack src) [("G02070", "@need-lines の引数は 1 以上の整数です")] (msgs src))
          ["@need-lines 0\n", "@need-lines x\n"]
        mapM_
          (\src -> assertEqual (T.unpack src) [("G02165", "@need-lines に書く引数の数が違います。行数を一つだけ書きます")] (msgs src))
          ["@need-lines\n", "@need-lines 3 4\n", "@need-lines n=3\n"],
      testCase "a wrong argument of @page-lines is G02099, a wrong number of them G02165 (docs/adr ADR 0060, root ADR 0547)" $ do
        mapM_
          (\src -> assertEqual (T.unpack src) [("G02099", "@page-lines の引数は +1 や -1 のように符号を付けた 0 でない整数です")] (msgs src))
          ["@page-lines 1\n", "@page-lines +0\n"]
        mapM_
          (\src -> assertEqual (T.unpack src) [("G02165", "@page-lines に書く引数の数が違います。+1 や -1 のような行数を一つだけ書きます")] (msgs src))
          ["@page-lines\n", "@page-lines +1 +2\n", "@page-lines n=+1\n"],
      testCase "ADR 0376 I1: inv1_no_page_break_lines_case_3: a count is optional and natural" $ do
        errs "@no-page-break 3\n" @?= []
        errs "@no-page-break 0\n" @?= []
        errs "@no-page-break 1 2\n" @?= ["G02096"]
        errs "@no-page-break lines=3\n" @?= ["G02096"]
        errs "@no-page-break 9223372036854775808\n" @?= ["G02091"]
        errs "@no-page-break -1\n" @?= ["G02103"]
        errs "@no-page-break 1.5\n" @?= ["G02104"],
      testCase "a nonnumeric argument of @no-page-break is G02156 (docs/adr ADR 0060)" $
        msgs "@no-page-break x\n" @?= [("G02156", "@no-page-break の行数には 0 以上の整数を書きます")],
      testCase "a body under a control is G02097 (docs/adr ADR 0060)" $
        mapM_
          (\(src, name) -> assertEqual (T.unpack src) [("G02097", "@" <> name <> " は本体を持てません")] (msgs src))
          [("@no-page-break\n  a\n", "no-page-break"), ("@need-lines 3\n  a\n", "need-lines"), ("@page-lines +1\n  a\n", "page-lines")],
      testCase "a wrong argument and a body are both reported (docs/adr ADR 0060)" $ do
        map fst (msgs "@no-page-break x\n  a\n") @?= ["G02156", "G02097"]
        map fst (msgs "@page-lines 1\n  a\n") @?= ["G02099", "G02097"],
      testCase "a control not at the top of the document is G02071 and dropped" $ do
        let (bs, es) = run ctx "- a\n\n  @no-page-break\n"
        es @?= ["G02071"]
        assertBool "no control" (not (any hasControl bs)),
      testCase "a control and a forced break at the same place are G02072" $ do
        mapM_
          (\src -> assertEqual (T.unpack src) ["G02072"] (errs src))
          [ "@no-page-break\n@page-break\n",
            "@column-break\n\n@no-page-break\n",
            "@no-page-break\n@need-lines 2\n@page-break\n"
          ]
        errs "@no-page-break\n\na\n\n@page-break\n" @?= []
    ]
  where
    isControl = \case
      PageControl _ -> True
      _ -> False
    hasControl = \case
      PageControl _ -> True
      BulletList items -> any (any (hasControl . blockBody) . itemBlocks) items
      _ -> False

-- | Blank lines between blocks (docs/adr ADR 0046).
blankLineTests :: TestTree
blankLineTests =
  testGroup
    "blank lines (docs/adr ADR 0046)"
    [ testCase "@blank-line is a block, in both styles of the paragraph separator" $
        mapM_
          ( \c -> do
              outline c "あ\n@blank-line\nい\n" @?= (["p あ", "blank 1", "p い"], [])
              outline c "あ\n\n@blank-line 2\n\nい\n" @?= (["p あ", "blank 2", "p い"], [])
              outline c "あ\n@blank-line 9223372036854775807\n" @?= (["p あ", "blank 9223372036854775807"], [])
          )
          [ctx, lineCtx],
      testCase "a wrong argument (G02092), a wrong number of them (G02165) and a body (G02097) give no block (root ADR 0547)" $
        mapM_
          (\(src, code) -> assertEqual (T.unpack src) ([], [code]) (outline ctx src))
          [ ("@blank-line x\n", "G02092"),
            ("@blank-line 1 2\n", "G02165"),
            ("@blank-line lines=2\n", "G02165"),
            ("@blank-line +1\n", "G02092"),
            ("@blank-line\n  あ\n", "G02097")
          ],
      testCase "an integer out of int64 is G02091" $
        outline ctx "@blank-line 9223372036854775808\n" @?= ([], ["G02091"]),
      testCase "the messages of G02092 and G02097" $ do
        msgs "@blank-line x\n" @?= [("G02092", "@blank-line の引数は 0 以上の整数を一つだけ書きます")]
        msgs "@blank-line\n  あ\n" @?= [("G02097", "@blank-line は本体を持てません")],
      testCase "ADR 0345 I3, I4: zero blank-line has no IR and one info per run" $ do
        outline lineCtx "あ\n@blank-line 0\nい\n" @?= (["p あ", "p い"], ["G02254"])
        outline ctx "@blank-line 0\n@blank-line 0\nあ\n" @?= (["p あ"], ["G02254"])
        outline ctx "@blank-line 0\nあ\n@blank-line 0\nい\n" @?= (["p あ", "p い"], ["G02254", "G02254"])
        let (_, ds, _) = runS ctx "@blank-line 0\n"
        [(diagCode d, diagSeverity d, spanStart (diagSpan d)) | d <- ds] @?= [(DiagnosticCode "G02254", Info, 0)]
        assertBool "an info code" (DiagnosticCode "G02254" `elem` infoCodes),
      testCase "ADR 0345 I3, I4: consecutive blank-line counts form one IR block" $ do
        outline ctx "@blank-line\n@blank-line 2\nあ\n" @?= (["blank 3", "p あ"], ["G02094"])
        outline ctx "@blank-line 0\n@blank-line 2\n@blank-line 0\nあ\n" @?= (["blank 2", "p あ"], [])
        outline ctx "@blank-line 1\n@blank-line 0\n@blank-line 2\nあ\n" @?= (["blank 3", "p あ"], ["G02094"])
        outline ctx "@blank-line 9223372036854775807\n@blank-line 1\nあ\n" @?= (["p あ"], ["G02094", "G02091"])
        outline ctx "@blank-line 2\n@blank-line 9223372036854775808\nあ\n" @?= (["p あ"], ["G02094", "G02091"]),
      testCase "ADR 0345 I3: page controls keep their order in an added run" $ do
        let src = "@blank-line 0\n@need-lines 3\n@blank-line 2\n@no-page-break\n@blank-line 1\nあ\n"
        case fst (blocksAndCodes src) of
          [Block _ _ _ (PageControl (NeedLines 3)), Block _ _ _ (BlankLines 3), Block _ _ _ (PageControl NoBreak), Block _ _ _ (Paragraph _ _)] -> pure ()
          other -> assertFailure (show other)
        snd (blocksAndCodes src) @?= ["G02094"],
      testCase "ADR 0345 I3: sum overflow points at the second argument" $ do
        let src = "@blank-line 9223372036854775807\n@blank-line 1\n"
            (_, ds, _) = runS ctx src
            expected = T.length "@blank-line 9223372036854775807\n@blank-line "
        [spanStart (diagSpan d) | d <- ds, diagCode d == DiagnosticCode "G02091"] @?= [expected],
      testCase "@blank-line not at the top of the document is G02093 and dropped" $ do
        mapM_
          ( \src -> do
              let (bs, es) = blocksAndCodes src
              assertEqual (T.unpack src) ["G02093"] es
              assertBool (T.unpack src) (not (any hasBlank bs))
          )
          [ "- あ\n\n  @blank-line\n  い\n",
            "@figure images/a.png alt=a\n:::\nc\n\n@blank-line\n\n:::\n",
            "= t\n  @blank-line\n"
          ]
        msgs "- あ\n\n  @blank-line\n  い\n" @?= [("G02093", "@blank-line は文書の最上位にだけ置けます")],
      testCase "@blank-line in the body of @style is put out as it is (root ADR 0460)" $
        errs "@style verse\n:::\nあ\n\n@blank-line\n\n:::\n" @?= [],
      testCase "in an attribute group, the blank lines go before the target and the attributes skip them" $ do
        labelled "@blank-line\n@label x\n# 見出し\n" @?= ([(Nothing, "blank 1"), (Just "x", "heading")], [])
        labelled "@label x\n@blank-line\n# 見出し\n" @?= ([(Nothing, "blank 1"), (Just "x", "heading")], [])
        snd (labelled "@label x\n@blank-line\n") @?= ["G02010"],
      testCase "blank lines written in a row are the notice G02094 at the later ones" $ do
        outline ctx "@blank-line\n@blank-line 2\nあ\n" @?= (["blank 3", "p あ"], ["G02094"])
        [(c, m, s) | (c, m, s, _) <- diags "@blank-line\n@blank-line 2\nあ\n"] @?= [("G02094", "続けて書いた @blank-line は @blank-line <N> にまとめて書けます", 12)]
        snd (outline ctx "@blank-line\n@need-lines 3\n@blank-line\nあ\n") @?= ["G02094"]
        snd (outline ctx "@blank-line\n@no-page-break\n@page-lines +1\n@blank-line\nあ\n") @?= ["G02094"]
        snd (outline ctx "@blank-line\n@blank-line\n@blank-line\nあ\n") @?= ["G02094", "G02094"]
        snd (outline ctx "@blank-line\nあ\n@blank-line\nい\n") @?= []
        snd (outline ctx "@blank-line\n@page-break\n@blank-line\nい\n") @?= [],
      testCase "G02094 is a notice" $ do
        let (_, ds, _) = runS ctx "@blank-line\n@blank-line\n"
        [diagSeverity d | d <- ds] @?= [Notice]
        assertBool "a notice code" (DiagnosticCode "G02094" `elem` noticeCodes),
      testCase "an inline [blank-line] is an unknown command" $
        assertBool "an error" (not (null (errs "あ[blank-line]い\n")))
    ]
  where
    outline c src = let (bs, es) = run c src in (map shape bs, es)
    shape = \case
      Paragraph _ is -> "p " <> T.concat (stripSpans is)
      BlankLines n -> "blank " <> T.pack (show n)
      Heading {} -> "heading"
      other -> T.pack (show other)
    labelled src = let (ds, r) = evalSource ctx src in ([(blockLabel b, shape (blockBody b)) | b <- resultBlocks r], map diagCodeText ds)
    hasBlank (Block _ _ _ b) = case b of
      BlankLines _ -> True
      BulletList items -> any (any hasBlank . itemBlocks) items
      OrderedList items -> any (any hasBlank . itemBlocks) items
      DefList gs -> any (any (any hasBlank) . dgDefs) gs
      FigureBlock f -> any hasBlank (figCaption f)
      _ -> False

-- | Stacked layout control commands (root ADR 0740).
stackedLayoutCommandTests :: TestTree
stackedLayoutCommandTests =
  testGroup
    "stacked layout commands (root ADR 0740)"
    [ testCase "root ADR 0740 I1, I6: stacked control commands keep order and convert totally" $ do
        let atoms :: [(Text, BlockBody)]
            atoms =
              [ ("@page-break", ForcedBreak BreakPage),
                ("@column-break", ForcedBreak BreakColumn),
                ("@no-page-break", PageControl NoBreak),
                ("@no-page-break 2", PageControl (NoBreakLines 2)),
                ("@need-lines 3", PageControl (NeedLines 3)),
                ("@page-lines +1", PageControl (AdjustLines 1)),
                ("@columns two", PageControl (ColumnSwitch (Just "two"))),
                ("@blank-line 2", BlankLines 2),
                ("@separator default", Separator "default")
              ]
            expectedBodies seqAtoms = collapse (map snd seqAtoms)
              where
                isSoft = \case
                  PageControl _ -> True
                  BlankLines _ -> True
                  _ -> False
                collapse [] = []
                collapse bs = case span isSoft bs of
                  ([], b : rest) -> b : collapse rest
                  (runSoft, rest) ->
                    let total = sum [n | BlankLines n <- runSoft]
                        go _ [] = []
                        go emitted (b : more) = case b of
                          BlankLines _
                            | not emitted && total > 0 -> BlankLines total : go True more
                            | otherwise -> go emitted more
                          other -> other : go emitted more
                     in go False runSoft <> collapse rest
            expectedG02072Count bs =
              length
                [ ()
                | (i, PageControl ctrl) <- zip [0 :: Int ..] bs,
                  keepsPageBreak ctrl,
                  side <- [reverse (take i bs), drop (i + 1) bs],
                  ForcedBreak _ : _ <- [dropWhile isSoft side]
                ]
              where
                isSoft = \case
                  PageControl _ -> True
                  BlankLines _ -> True
                  _ -> False
            expectedG02094Count = go (0 :: Int)
              where
                go _ [] = 0
                go pos (b : rest) = case b of
                  BlankLines _ -> (if pos > 0 then 1 else 0) + go (pos + 1) rest
                  PageControl _ -> go pos rest
                  _ -> go 0 rest
            allSeqs =
              [[a] | a <- atoms]
                <> [[a, b] | a <- atoms, b <- atoms]
                <> [[a, b, c] | a <- atoms, b <- atoms, c <- atoms]
        forM_ allSeqs $ \seqAtoms -> do
          let src = T.unlines (map fst seqAtoms) <> "本文\n"
              (ds, r) = evalSource stackedCtx src
              actualBodies = filter (not . isPara) (resultBodies r)
              codes = map diagCodeText ds
          assertEqual (T.unpack src) (expectedBodies seqAtoms) actualBodies
          assertEqual ("G02072 for " <> T.unpack src) (expectedG02072Count (map snd seqAtoms)) (length (filter (== "G02072") codes))
          assertEqual ("G02094 for " <> T.unpack src) (expectedG02094Count (map snd seqAtoms)) (length (filter (== "G02094") codes)),
      testCase "root ADR 0740 I2: keepsPageBreak and ForcedBreak on one boundary emit G02072" $ do
        mapM_
          (\src -> assertEqual (T.unpack src) ["G02072"] (filter (== "G02072") (snd (run stackedCtx src))))
          [ "@no-page-break\n@columns two\n@page-break\n",
            "@no-page-break\n@blank-line\n@page-break\n",
            "@no-page-break 2\n@blank-line\n@column-break\n",
            "@no-page-break\n@need-lines 3\n@page-lines +1\n@columns two\n@blank-line\n@page-break\n",
            "@column-break\n@blank-line\n@columns two\n@no-page-break 2\n",
            "@no-page-break\n@no-page-break 0\n@page-break\n"
          ]
        snd (run stackedCtx "@no-page-break 0\n@columns two\n@page-break\n") @?= []
        snd (run stackedCtx "@no-page-break\n@no-page-break\n@page-break\n") @?= ["G02072", "G02072"],
      testCase "root ADR 0740 I3: repeated BlankLines on one boundary emit G02094" $ do
        let src = "@blank-line\n@page-lines +1\n@blank-line 2\nあ\n"
            (ds, r) = evalSource stackedCtx src
        map diagCodeText ds @?= ["G02094"]
        [spanStart (diagSpan d) | d <- ds] @?= [T.length "@blank-line\n@page-lines +1\n"]
        case resultBodies r of
          [BlankLines 3, PageControl (AdjustLines 1), Paragraph _ _] -> pure ()
          other -> assertFailure (show other)
        let srcCols = "@blank-line\n@columns two\n@blank-line\nあ\n"
        map diagCodeText (fst (evalSource stackedCtx srcCols)) @?= ["G02094"],
      testCase "root ADR 0740 I4: Separator breaks a stacked control boundary" $ do
        snd (run stackedCtx "@blank-line\n@separator default\n@page-break\n") @?= []
        snd (run stackedCtx "@no-page-break\n@separator default\n@page-break\n") @?= []
        snd (run stackedCtx "@blank-line\n@separator default\n@blank-line\n") @?= [],
      testCase "root ADR 0740 I1: attribute group preserves order of stacked commands" $ do
        let src = "@columns two\n@need-lines 3\n@label x\n@blank-line\n# 見出し\n"
            (ds, r) = evalSource stackedCtx src
        map diagCodeText ds @?= []
        [(blockLabel b, tag (blockBody b)) | b <- resultBlocks r]
          @?= [ (Nothing, "columns"),
                (Nothing, "need"),
                (Nothing, "blank"),
                (Just "x", "heading")
              ]
    ]
  where
    stackedCtx =
      ctx
        { ctxStyle = either (error . show) id (parseStyle (FileId 9) "[column-sets.two]\ncolumns = 2\n")
        }
    isPara = \case
      Paragraph {} -> True
      _ -> False
    tag = \case
      PageControl (ColumnSwitch (Just "two")) -> "columns" :: Text
      PageControl (NeedLines 3) -> "need"
      BlankLines 1 -> "blank"
      Heading {} -> "heading"
      other -> T.pack (show other)

-- | The code of a code block.
codeOf :: BlockBody -> Maybe Code
codeOf = \case
  CodeBlock c -> Just c
  _ -> Nothing

-- | The code of the only code block of a source.
oneCode :: Text -> IO Code
oneCode src = case run ctx src of
  ([CodeBlock c], []) -> pure c
  other -> assertFailure (show other) >> error "unreachable"

{- | The lines of code: text, number, diff mark, highlight and callouts
(golem-driver ADR 0023).
-}
linesOf :: Code -> [(Text, Maybe Integer, Maybe DiffMark, Bool, [Int])]
linesOf c = [(clText l, toInteger <$> clNumber l, clDiff l, clHighlight l, clCallouts l) | l <- codeLines c]

-- | Code blocks for technical books (golem-driver ADR 0023).
codeTests :: TestTree
codeTests =
  testGroup
    "code blocks for technical books (golem-driver ADR 0023)"
    [ testCase "numbers=10: the lines are 10, 11, 12" $ do
        c <- oneCode "```haskell numbers=10\na\nb\nc\n```\n"
        map clNumber (codeLines c) @?= [Just 10, Just 11, Just 12]
        codeNumbers c @?= Just True
        codeLang c @?= Just "haskell",
      testCase "numbers=true: 1, 2, 3; numbers=false: Just False; nothing written: Nothing" $ do
        c <- oneCode "``` numbers=true\na\nb\nc\n```\n"
        map clNumber (codeLines c) @?= [Just 1, Just 2, Just 3]
        codeNumbers c @?= Just True
        codeLang c @?= Nothing
        f <- oneCode "``` numbers=false\na\n```\n"
        codeNumbers f @?= Just False
        n <- oneCode "```\na\nb\n```\n"
        codeNumbers n @?= Nothing
        map clNumber (codeLines n) @?= [Just 1, Just 2],
      testCase "@listing lines=20...22 numbers the lines 20, 21, 22; numbers=5 makes them 5, 6, 7" $ do
        c <- oneCode "@listing x.hs lines=20...22\n"
        linesOf c @?= [("line 20", Just 20, Nothing, False, []), ("line 21", Just 21, Nothing, False, []), ("line 22", Just 22, Nothing, False, [])]
        d <- oneCode "@listing x.hs lines=20...22 numbers=5\n"
        map clNumber (codeLines d) @?= [Just 5, Just 6, Just 7],
      testCase "ADR 0342 I1: boolean numbers preserves noncontiguous listing source lines" $ do
        c <- oneCode "@listing x.hs lines=1,3 numbers=true highlight=3\n"
        map clNumber (codeLines c) @?= [Just 1, Just 3]
        map clHighlight (codeLines c) @?= [False, True]
        d <- oneCode "@listing x.hs lines=1,3 numbers=false\n"
        map clNumber (codeLines d) @?= [Just 1, Just 3]
        codeNumbers d @?= Just False
        e <- oneCode "@listing x.hs lines=1,3 numbers=5\n"
        map clNumber (codeLines e) @?= [Just 5, Just 6],
      testCase "highlight=2,4...5: lines 2, 4 and 5; highlight=9 in three lines is G02167 (root ADR 0547)" $ do
        c <- oneCode "``` highlight=2,4...5\na\nb\nc\nd\ne\n```\n"
        map clHighlight (codeLines c) @?= [False, True, False, True, True]
        msgs "``` highlight=9\na\nb\nc\n```\n" @?= [("G02167", "highlight の行 9 はこのコードにありません")]
        l <- oneCode "@listing x.hs lines=20...22 highlight=21\n"
        map clHighlight (codeLines l) @?= [False, True, False],
      localOption (mkTimeout 30000000) $ testCase "a highlight range far beyond the code ends at once (docs/adr ADR 0035)" $ do
        msgs "``` highlight=2...1000000000000\na\nb\nc\n```\n" @?= [("G02167", "highlight の行 4 はこのコードにありません")]
        -- the blocks too, highlight and all, as the LSP keeps them
        size <- evaluate (length (show (run ctx "``` highlight=2...1000000000000\na\nb\nc\n```\n")))
        assertBool "evaluated" (size > 0)
        c <- oneCode "``` highlight=2...3\na\nb\nc\n```\n"
        map clHighlight (codeLines c) @?= [False, True, True],
      -- docs/adr ADR 0076: the lines highlighted by the range far beyond the code (ADR 0035)
      testCase "highlight=1...1000000000000 highlights the three lines, and G02167 is for line 4 (docs/adr ADR 0076, root ADR 0547)" $ do
        let src = "``` highlight=1...1000000000000\na\nb\nc\n```\n"
        msgs src @?= [("G02167", "highlight の行 4 はこのコードにありません")]
        case run ctx src of
          ([CodeBlock c], _) -> map clHighlight (codeLines c) @?= [True, True, True]
          other -> assertFailure (show other),
      testCase "diff=true: +, -, space and an empty line" $ do
        c <- oneCode "``` diff=true\n+a\n-b\n c\n\n```\n"
        codeDiff c @?= True
        linesOf c
          @?= [ ("a", Just 1, Just DiffAdded, False, []),
                ("b", Nothing, Just DiffRemoved, False, []),
                ("c", Just 2, Just DiffContext, False, []),
                ("", Just 3, Just DiffContext, False, [])
              ],
      testCase "diff=true: a line that starts with another character is G02168 at the line (root ADR 0547)" $
        diags "``` diff=true\n+a\nxa\n```\n" @?= [("G02168", "diff=true のコードの行は +、-、空白のどれかで始めます", 17, 19)],
      testCase "a removed line cannot be highlighted" $
        msgs "``` diff=true highlight=2\n+a\n-b\n```\n" @?= [("G02167", "highlight の行 2 はこのコードにありません")],
      testCase "callouts=true: <1> at the line end, several, the spaces before them" $ do
        c <- oneCode "``` callouts=true\nfoo  <1>\nbar <2> <3>\nbaz\n```\n"
        linesOf c @?= [("foo", Just 1, Nothing, False, [1]), ("bar", Just 2, Nothing, False, [2, 3]), ("baz", Just 3, Nothing, False, [])]
        diags "``` callouts=true\nfoo <51>\n```\n" @?= [("G02169", "注釈の印の番号は 1 から 50 までです: 51", 18, 26)],
      testCase "without callouts, <1> stays in the text" $ do
        c <- oneCode "```\nList<1>\nfoo <1>\n```\n"
        map clText (codeLines c) @?= ["List<1>", "foo <1>"]
        map clCallouts (codeLines c) @?= [[], []],
      testCase "@caption: inlines, code style included" $ do
        c <- oneCode "@caption 設定の [code: x] の読み込み\n```\na\n```\n"
        fmap stripSpans (codeCaption c) @?= Just ["設定の ", "<code>", "x", " の読み込み"],
      testCase "@caption: the text is the rest of the line, = and escapes included; the quoted form stays" $ do
        let caption src = fmap stripSpans . codeCaption <$> oneCode ("@caption " <> src <> "\n```\na\n```\n")
        caption "式 a = b の表" >>= (@?= Just ["式 a = b の表"])
        caption "式 a \\= b の表" >>= (@?= Just ["式 a = b の表"])
        caption "C:\\\\dir" >>= (@?= Just ["C:\\dir"])
        caption "パス C:\\\\dir の表" >>= (@?= Just ["パス C:\\dir の表"])
        caption "x=1 の表" >>= (@?= Just ["x=1 の表"])
        caption "a: b | c ]" >>= (@?= Just ["a: b | c ]"])
        caption "\"式 a = b の表\"" >>= (@?= Just ["式 a = b の表"])
        caption "x[code: y]z" >>= (@?= Just ["x", "<code>", "y", "z"])
        caption "式 %% 注 %% の表" >>= (@?= Just ["式 の表"])
        errs "@caption a \\[ b\n```\na\n```\n" @?= [],
      testCase "@caption on a paragraph is G02013; with no text G02170 (root ADR 0547)" $ do
        errs "@caption 説明\n段落。\n" @?= ["G02013"]
        msgs "@caption\n```\na\n```\n" @?= [("G02170", "@caption には本文を書きます")],
      testCase "@caption and @label before @listing" $ do
        case body "@label cfg\n@caption 設定\n@listing x.hs lines=1...2\n" of
          [CodeBlock c] -> fmap stripSpans (codeCaption c) @?= Just ["設定"]
          other -> assertFailure (show other)
        case run ctx "@label cfg\n@caption 設定\n@listing x.hs lines=1...2\n" of
          (_, ds) -> ds @?= [],
      testCase "the wrong arguments are G02069, a wrong value G02166 (root ADR 0547)" $ do
        msgs "```haskell foo\na\n```\n" @?= [("G02069", "コードブロックの開始の行には、言語の名前とキーワード引数だけを書けます")]
        msgs "``` unknown=1\na\n```\n" @?= [("G02069", "コードブロックに書けないキーです: unknown。numbers、file、highlight、diff、callouts、conflict-example（@listing では lang も）を書けます")]
        -- a negative number is G02103 (docs/adr ADR 0102), a range is no first line
        msgs "``` numbers=1-2\na\n```\n" @?= [("G02166", "numbers の値が正しくありません: 1-2")]
        msgs "``` numbers=abc\na\n```\n" @?= [("G02166", "numbers の値が正しくありません: abc")]
        msgs "``` diff=yes\na\n```\n" @?= [("G02166", "diff の値が正しくありません: yes")]
        msgs "@listing x.hs unknown=1\n" @?= [("G02069", "コードブロックに書けないキーです: unknown。numbers、file、highlight、diff、callouts、conflict-example（@listing では lang も）を書けます")],
      testCase "lang= of @listing is the language; on the fence it is G02069" $ do
        c <- oneCode "@listing x.hs lines=1...1 lang=haskell\n"
        codeLang c @?= Just "haskell"
        errs "``` lang=haskell\na\n```\n" @?= ["G02069"],
      testCase "file= is the file name" $ do
        c <- oneCode "```haskell file=\"src/Main.hs\"\na\n```\n"
        codeFile c @?= Just "src/Main.hs"
        l <- oneCode "@listing x.hs lines=1...1 file=x.hs\n"
        codeFile l @?= Just "x.hs",
      testCase "a code block without arguments is as before" $ do
        c <- oneCode "```hs\na\n  b\n```\n"
        c {codeLangSpan = Nothing, codeLines = [l {clSpan = Nothing} | l <- codeLines c]} @?= Code (Just "hs") Nothing Nothing Nothing Nothing False [CodeLine "a" (Just 1) Nothing False [] Nothing, CodeLine "  b" (Just 2) Nothing False [] Nothing] False,
      testCase "the span of a line of code is its text in the source, after the diff mark (docs/adr/0218)" $ do
        let spansOf src = do
              c <- oneCode src
              pure [(clText l, sliceOf src <$> clSpan l) | l <- codeLines c]
        spansOf "```hs\na\n  b\n\n```\n" >>= (@?= [("a", Just "a"), ("  b", Just "  b"), ("", Just "")])
        -- the diff mark is not in the span; a text that starts with + is
        spansOf "``` diff=true\n++x\n-y\n z\n\n```\n" >>= (@?= [("+x", Just "+x"), ("y", Just "y"), ("z", Just "z"), ("", Just "")])
        -- the callouts are taken off the text, not off the span
        spansOf "``` callouts=true\nab <1>\n```\n" >>= (@?= [("ab", Just "ab <1>")])
        -- characters outside the BMP and tabs
        spansOf "```\n\t\x20BB7x\n```\n" >>= (@?= [("\t\x20BB7x", Just "\t\x20BB7x")]),
      testCase "the span of a line of code in a list item starts after the indent of the block (docs/adr/0218)" $ do
        let src = "- x\n\n  ```hs\n  a\n    b\n  ```\n"
        case run ctx src of
          ([BulletList [ListItem _ [_, Block _ _ _ (CodeBlock c)]]], []) ->
            [(clText l, sliceOf src <$> clSpan l) | l <- codeLines c] @?= [("a", Just "a"), ("  b", Just "  b")]
          other -> assertFailure (show other),
      testCase "the lines of @listing have no span (docs/adr/0218)" $ do
        c <- oneCode "@listing x.hs lines=1...1\n"
        map clSpan (codeLines c) @?= [Nothing]
    ]

-- | Code blocks without the spans of their lines, which differ with the opening line (docs/adr/0218).
noLineSpans :: [BlockBody] -> [BlockBody]
noLineSpans = map $ \case
  CodeBlock c -> CodeBlock c {codeLines = [l {clSpan = Nothing} | l <- codeLines c]}
  b -> b

-- | The text of a span of a source.
sliceOf :: Text -> SrcSpan -> Text
sliceOf src sp = TE.decodeUtf8 (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 src)))

-- | The codes, messages and positions of golem-eval ADR 0003.
diagnosticTests :: TestTree
diagnosticTests =
  testGroup
    "diagnostic codes (golem-eval ADR 0003)"
    [ testCase "G02023: a reserved word as a name" $ do
        diags "@set doc = 1\n" @?= [("G02023", "予約語は変数の名前に使えません: doc", 5, 8)]
        diags "@import common/values.gm * as meta\n" @?= [("G02023", "予約語は名前空間に使えません: meta", 30, 34)],
      testCase "G02025: the depth of @toc" $ do
        mapM_ (\src -> (src, errs src) @?= (src, ["G02025"])) ["@toc depth=0\n", "@toc depth=7\n", "@toc depth=x\n"]
        msgs "@toc depth=0\n" @?= [("G02025", "@toc の depth は 1 から 6 の整数です")]
        errs "@toc\n" @?= []
        errs "@toc depth=3\n" @?= []
        -- docs/adr/0188
        errs "@toc depth=4\n" @?= []
        errs "@toc depth=6\n" @?= [],
      testCase "G02026: the names of labels" $ do
        let labelMsg = "@label にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます"
            refMsg = "参照にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます"
        msgs "@label Intro\n# x\n" @?= [("G02026", labelMsg)]
        msgs "@label a b\n# x\n" @?= [("G02026", labelMsg)]
        msgs "[ref-number Intro]\n" @?= [("G02026", refMsg)]
        msgs "[ref-number]\n" @?= [("G02026", refMsg)],
      testCase "G02027: @number" $ do
        errs "@number x\n# x\n" @?= ["G02027"]
        errs "@number 1 2\n# x\n" @?= ["G02027"]
        msgs "@number x\n# x\n" @?= [("G02027", "@number には整数を一つ書きます")]
        errs "@number 3\n+ a\n" @?= [],
      testCase "G02030, G02032, G02034" $ do
        msgs "@figure images/a.png alt=x wrap=left width=10mm\n" @?= [("G02030", "wrap は start か end です: left")]
        msgs "@figure alt=x\n" @?= [("G02032", "@figure には画像のパスを一つ書きます")]
        errs "@figure images/a.png images/b.png alt=x\n" @?= ["G02032"]
        msgs "@table\n" @?= [("G02034", "@table にはファイルのパスが必要です")],
      testCase "G02085: CSV that is not a table, in the file (golem-eval ADR 0004)" $ do
        msgs "@table empty.csv\n" @?= [("G02085", "CSV が空です")]
        msgs "@table blank.csv\n" @?= [("G02085", "CSV が空です")]
        diags "@table ragged.csv\n" @?= [("G02154", "CSV の行のセルの数が見出しの行と違います（見出しの行は 2、この行は 1）", 4, 5)],
      testCase "G02036: @listing without a path" $ do
        msgs "@listing\n" @?= [("G02036", "@listing にはファイルのパスが必要です")],
      testCase "ADR 0341 I2: the code, the site and the asset requests of each path form" $ do
        let row src = ([(c, s, e) | (c, _, s, e) <- diagsWith (abCtx id) src],) <$> listingRequests src
            expect src codes n = row src >>= (@?= (codes, n))
        expect "@listing\n" [("G02036", 0, 9)] 0
        expect "@listing a.txt\n" [] 1
        let legacy = "@listing src=a.txt\n"
        expect legacy [("G02250", fst (spanOf legacy "src=a.txt"), snd (spanOf legacy "src=a.txt"))] 0
        let two = "@listing a.txt b.txt\n"
        expect two [("G02253", fst (spanOf two "b.txt"), snd (spanOf two "b.txt"))] 0
        let twice = "@listing src=a.txt src=b.txt\n"
        expect twice [("G02077", fst (spanOf twice "src=b.txt"), snd (spanOf twice "src=b.txt"))] 0
        let thrice = "@listing src=a.txt src=b.txt src=a.txt\n"
        expect thrice [("G02077", 19, 28), ("G02077", 29, 38)] 0
        let same = "@listing a.txt src=a.txt\n"
        expect same [("G02253", fst (spanOf same "src=a.txt"), snd (spanOf same "src=a.txt"))] 0
        let other = "@listing a.txt src=b.txt\n"
        expect other [("G02253", fst (spanOf other "src=b.txt"), snd (spanOf other "src=b.txt"))] 0
        [(c, m) | (c, m, _, _) <- diagsWith (abCtx id) other] @?= [("G02253", "@listing のパスを二つ書いています: a.txt、b.txt。採用する一方だけを位置引数に残します")],
      testCase "ADR 0341 I2: reject legacy and ambiguous listing paths" $ do
        errs "@listing src=src/Main.hs\n" @?= ["G02250"]
        errs "@listing src/Main.hs src=src/Main.hs\n" @?= ["G02253"]
        errs "@listing src/Main.hs src=other.hs\n" @?= ["G02253"]
        errs "@listing src/Main.hs other.hs\n" @?= ["G02253"]
        errs "@listing src=src/Main.hs src=other.hs\n" @?= ["G02077"]
        errs "@listing src/Main.hs src=src/Main.hs src=other.hs\n" @?= ["G02077"],
      testCase "ADR 0343 I1, I2: the code, the site and the table requests of each path form" $ do
        let row src = ([(c, s, e) | (c, _, s, e) <- diagsWith (abTableCtx id) src],) <$> tableRequests src
            expect src codes n = row src >>= (@?= (codes, n))
            whole src = [("G02130", 0, T.length src)]
        expect "@table\n" [("G02034", 0, 7)] 0
        expect "@table a.csv\n" [] 1
        let legacy = "@table src=a.csv\n"
        expect legacy [("G02252", fst (spanOf legacy "src=a.csv"), snd (spanOf legacy "src=a.csv"))] 0
        [(c, m) | (c, m, _, _) <- diagsWith (abTableCtx id) legacy] @?= [("G02252", "@table の src= は使えません。パスを最初の引数に移します")]
        forM_ ["@table a.csv src=b.csv\n", "@table a.csv src=a.csv\n", "@table a.csv a.csv\n", "@table a.csv b.csv\n", "@table a.csv b.csv src=a.csv\n"] $ \src ->
          expect src (whole src) 0,
      testCase "G02038: the number of prose slots" $ do
        msgs "[strong]\n" @?= [("G02038", "strong には散文スロットが一つ必要です")]
        msgs "[strong: a|b]\n" @?= [("G02038", "strong には散文スロットが一つ必要です")]
        msgs "[index reading=a]\n" @?= [("G02038", "index には散文スロットが一つ必要です")]
        msgs "[ruby a]\n" @?= [("G02038", "ruby には散文スロットが一つ必要です")],
      testCase "[aki] puts a fixed space (docs/adr ADR 0019)" $ do
        let akiOf src = case body src of
              [Paragraph Nothing is] -> [(spanStart s, spanEnd s, a) | Aki s a <- is]
              other -> error (show other)
        akiOf "a[aki 五分]b\n" @?= [(1, 13, AkiZw (1 / 5))]
        akiOf "[aki 0.25zw][aki 12.5%][aki 全角]\n" @?= [(0, 12, AkiZw (1 / 4)), (12, 23, AkiZw (1 / 8)), (23, 35, AkiZw 1)]
        akiOf "3[aki 1mm]kg\n" @?= [(1, 10, AkiAbs (maybe 0 (dimToSp 0) (parseDim "1mm")))]
        akiOf "[aki \"2pt\"]\n" @?= [(0, 11, AkiAbs (2 * 65536))]
        errs "a[aki 五分]b\n" @?= [],
      testCase "G02055: [aki] needs one amount it reads; G02165 the number of them, G02038 no prose slot (root ADR 0547)" $ do
        let wrong code src = do
              let ms = msgs src
              assertBool (show ms) (not (null ms) && all ((== code) . fst) ms && (code /= "G02055" || all (("ベタ、全角、二分" `T.isInfixOf`) . snd) ms))
              body src @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 1) "a"]]
        wrong "G02165" "a[aki]\n"
        wrong "G02055" "a[aki 十分]\n"
        wrong "G02038" "a[aki 四分: 語]\n"
        wrong "G02165" "a[aki 四分 二分]\n"
        wrong "G02055" "a[aki -1zw]\n"
        wrong "G02165" "a[aki x=四分]\n"
        wrong "G02055" "a[aki [= 1]]\n",
      testCase "root ADR 0583 I2, I3: Symbol keeps the style, swatch and font-role namespaces" $ do
        let style = either (error . show) id (parseStyle (FileId 9) "[character-styles.body]\n[color.swatches]\nbody = { cmyk = [0,0,0,100] }\n[fonts.body]\nja = \"font.otf\"\n")
            source = "@set chosen = :\"body\"\n\n[style :body : Main] [color [= chosen]: Tint] [cid 1234 font=:body collection=\"Adobe-Japan1\": 葛]\n"
            (result, diagnostics) = run (ctx {ctxStyle = style, ctxSwatches = Set.singleton "body", ctxCharStyles = Set.singleton "body"}) source
        diagnostics @?= []
        case result of
          [Paragraph Nothing xs] -> do
            [name | CharStyle _ name [Text _ "Main"] <- xs] @?= ["body"]
            [name | Color _ name [Text _ "Tint"] <- xs] @?= ["body"]
            [(cid, role, collection, slot) | DirectCid _ (_, cid) (_, role) (_, collection) slot <- xs] @?= [(1234, "body", "Adobe-Japan1", "葛")]
          _ -> assertFailure (show result),
      testCase "root ADR 0587 I2: literal Symbol arguments survive font-fallback evaluation" $ do
        let (result, diagnostics) = run ctx "[font-fallback html=:web-special epub=:ebook pdf=:print : Body]\n"
        diagnostics @?= []
        case result of
          [Paragraph Nothing [FontFallback _ roles [Text _ "Body"]]] ->
            [(target, name) | (target, _, name) <- roles]
              @?= [("html", "web-special"), ("epub", "ebook"), ("pdf", "print")]
          _ -> assertFailure (show result),
      testCase "root ADR 0583 I3: attached prose and hash separators retain their existing parse" $ do
        errs "[strong:word] [strong : word]\n" @?= []
        errs "@set value = { key: 2 }\n\nBody.\n" @?= [],
      testCase "root ADR 0582 A3, I5: written glyph and font options share the inline argument checks" $ do
        let style = either (error . show) id (parseStyle (FileId 9) "[fonts.body]\nja = \"font.otf\"\n")
            errors = snd . run (ctx {ctxStyle = style})
        mapM_
          (\src -> errors src @?= [])
          [ "[ivs \"U+E0100\": 葛]\n",
            "[cid 1234 font=\"body\" collection=\"Adobe-Japan1\": 葛]\n",
            "[ot-features \"smcp,-liga\": office]\n",
            "[font-axes instance=\"Semibold\" axes=\"wght=650,opsz=12\": Example]\n"
          ]
        mapM_
          (\src -> errs src @?= ["G02342"])
          [ "[ivs \"U+E01F0\": 葛]\n",
            "[cid 0 font=\"body\" collection=\"Adobe-Japan1\": 葛]\n",
            "[ot-features \"smcp,\": office]\n",
            "[font-axes axes=\"wght=650,wght=700\": Example]\n"
          ],
      testCase "root ADR 0587 I5: both explicit glyph controls accept a literal or evaluated fallback" $ do
        errs "[ivs \"U+E0100\" fallback=\"木\": 葛]\n" @?= []
        errs "[ot-features \"salt=2\" fallback=[= \"A\"]: a]\n" @?= []
        errs "[ivs \"U+E0100\" fallback=[= 123]: 葛]\n" @?= ["G02342"],
      testCase "root ADR 0582 A3, I5: scopes reject split graphemes and stay literal in code" $ do
        errs "e[ot-features \"smcp\": \x0301]\n" @?= ["G02343"]
        errs "[font-axes axes=\"wght=600\": e]\x0301\n" @?= ["G02343"]
        let unknownKey = "[ot-features \"smcp\" wrong=1: text]\n"
        errs unknownKey @?= ["G02339"]
        [() | Paragraph _ xs <- body unknownKey, OpenTypeFeatures {} <- xs] @?= []
        let invalidTag = "[ot-features \"smcp, liga=not-a-number\": text]\n"
            (ast, _, _) = parseAst (FileId 1) invalidTag
            featureAt ds = [(start, end) | ("G02342", _, start, end) <- ds]
        featureAt (map diagSite (staticCommandDiagnostics ctx ast)) @?= [spanOf invalidTag "liga=not-a-number"]
        featureAt (diags invalidTag) @?= [spanOf invalidTag "liga=not-a-number"]
        let src = "[code: [ivs \"U+E0100\": 葛]]\n"
        errs src @?= []
        [t | Paragraph _ [CharStyle _ "code" [Text _ t]] <- body src] @?= ["[ivs \"U+E0100\": 葛]"],
      testCase "root_adr0673_i2_mark: the result of dakuten has one voiced sound mark after decomposition" $ do
        let texts input = [t | Paragraph _ xs <- body ("[dakuten: " <> input <> "]\n"), Text _ t <- xs]
            -- the canonical decomposition of the voiced kana below, the halfwidth marks read as U+3099 and U+309A
            decomposed = T.concatMap $ \case
              'が' -> "か\x3099"
              '\xFF9E' -> "\x3099"
              '\xFF9F' -> "\x309A"
              c -> T.singleton c
            voicedMarks = T.count "\x3099" . decomposed
        forM_
          [ ("あ", "あ\x3099"),
            ("ン", "ン\x3099"),
            ("ャ", "ャ\x3099"),
            ("ゝ", "ゝ\x3099"),
            ("\x1B001", "\x1B001\x3099"),
            ("ｱ", "ｱ\x3099"),
            ("か", "か\x3099"),
            ("が", "が"),
            ("か\x3099", "か\x3099"),
            ("ぱ", "は\x3099"),
            ("ひ\x309A", "ひ\x3099"),
            ("ﾊﾟ", "ﾊ\x3099"),
            ("ﾊﾞ", "ﾊﾞ")
          ]
          $ \(input, expected) -> do
            errs ("[dakuten: " <> input <> "]\n") @?= []
            texts input @?= [expected]
            (input, voicedMarks expected, T.count "\x309A" (decomposed expected)) @?= (input, 1, 0)
        forM_ ["", "あい", "\x3099", "\xFF9E", "漢", "a", "ー", "が\x3099", "か\x309A\x3099", "あ\xFF9E", "[strong: あ]"] $ \input ->
          (input, errs ("[dakuten: " <> input <> "]\n")) @?= (input, ["G02820"]),
      testCase "root ADR 0551 I5, A2: invalid amounts, keywords and slots report at their source" $ do
        let sites src = [(code, start, end) | (code, _, start, end) <- diags src]
        forM_ ["[kern]", "[kern 1]", "[kern -1mm]", "[kern 1e-1zw]", "[kern 0 0]", "[kern 0: V]"] $ \command ->
          sites ("A" <> command <> "V\n") @?= [("G02340", 1, 1 + T.length command)]
        sites "A[kern 0 size=1 color=red]V\n" @?= [("G02339", 9, 13), ("G02339", 16, 21)]
        sites "A[kern 0 wrong=1 wrong=2]V\n" @?= [("G02339", 9, 14), ("G02339", 17, 22)]
        errs "A[kern 0 wrong=1 **[0]]V\n" @?= ["G02339", "G02112"],
      testCase "root ADR 0551 I2, I5, A2: grapheme boundaries and composition objects" $ do
        let bad before suffix =
              let start = BS.length (TE.encodeUtf8 before)
                  diagnostics = fst (evalSource ctx (before <> "[kern 0]" <> suffix <> "\n"))
               in [(code, a, b) | d <- diagnostics, diagSeverity d == Error, let { (code, _, a, b) = diagSite d }] @?= [("G02341", start, start + 8)]
        mapM_
          (uncurry bad)
          [ ("", "字"),
            ("字", ""),
            ("字 ", "字"),
            ("字", " 字"),
            ("か", "\x3099"),
            ("葛", "\xE0100"),
            ("👩", "\x200D\&💻"),
            ("字[aki 1zw]", "字"),
            ("字", "[ruby じ: 字]"),
            ("字[tcy: 42]", "字"),
            ("字", "[note: 注]"),
            ("字\\\n", "字"),
            ("[ruby よみ: 字", "字]")
          ]
        errs "A[kern 0][kern 0]V\n" @?= ["G02341"]
        errs "[strong: A[kern 0]]V\n" @?= []
        errs "[color accent: A][kern 0][strong: V]\n" @?= [],
      testCase "root ADR 0551 I4: inline code keeps the written command literal" $
        case body "[code: A[kern  -0.05zw]V]\n" of
          [Paragraph Nothing [CharStyle _ "code" [Text _ t]]] -> t @?= "A[kern  -0.05zw]V"
          other -> assertFailure (show other),
      testCase "G02038: commands that take no prose slot" $ do
        msgs "[number-text 1: x]\n" @?= [("G02038", "number-text は散文スロットを取りません")]
        msgs "[ref-number intro: x]\n" @?= [("G02038", "ref-number は散文スロットを取りません")]
        msgs "[ref-title intro: x]\n" @?= [("G02038", "ref-title は散文スロットを取りません")]
        msgs "[ref-page intro: x]\n" @?= [("G02038", "ref-page は散文スロットを取りません")]
        diags "[cite knuth1981: x]\n" @?= [("G02038", "cite は散文スロットを取りません", 0, 19)]
        body "[cite knuth1981: x]\n" @?= [Paragraph Nothing []]
        errs "# [ref-number intro: x]\n" @?= ["G02014"],
      testCase "kenten without a shape takes the default of style.toml (golem-driver ADR 0019)" $ do
        let kentenOf c src = case fst (run c src) of
              [Paragraph Nothing [Kenten _ sh _]] -> sh
              other -> error (show other)
        kentenOf ctx {ctxDefaultKenten = "circle"} "[kenten: 語]\n" @?= Just "circle"
        kentenOf ctx "[kenten: 語]\n" @?= Just "sesame"
        kentenOf ctx {ctxDefaultKenten = "circle"} "[kenten shape=dot: 語]\n" @?= Just "dot",
      testCase "the four added kenten shapes (golem-driver ADR 0019)" $ do
        mapM_ (\sh -> errs ("[kenten shape=" <> sh <> ": a]\n") @?= []) ["double-circle", "open-double-circle", "triangle", "open-triangle"]
        kentenShapes @?= ["sesame", "open-sesame", "dot", "open-dot", "circle", "open-circle", "double-circle", "open-double-circle", "triangle", "open-triangle"],
      testCase "root ADR 0583 I1, I3: Kenten constructors cross expressions and share the legacy IR" $ do
        let kentenOf source = [shape | Paragraph _ xs <- body source, Kenten _ shape _ <- xs]
            asLegacy shape = kentenOf ("[kenten shape=" <> shape <> ": text]\n")
        kentenOf "[kenten shape=Kenten.OpenSesame: text]\n" @?= asLegacy "open-sesame"
        kentenOf "@set shape = Kenten.OpenSesame\n\n[kenten shape=[= shape]: text]\n" @?= asLegacy "open-sesame"
        let (_, exported) = evalSource ctx "@set shape = Kenten.OpenSesame\n"
        Map.lookup "shape" (erExports exported) @?= Just (VChoice (KentenChoice OpenSesame))
        kentenOf "[kenten shape=[= \"open-sesame\"]: text]\n" @?= asLegacy "open-sesame"
        errs "[kenten shape=[= FontTag.Tag(\"salt\")]: text]\n" @?= ["G02039"]
        errs "[kenten shape=Kenten.Unknown: text]\n" @?= ["G02039"],
      testCase "root ADR 0583 I1, I3: Feature values and legacy lists produce the same OpenType controls" $ do
        let feature expr = "[ot-features [= " <> expr <> "]: text]\n"
            inlines source = [map snd features | Paragraph _ xs <- body source, OpenTypeFeatures _ features _ _ <- xs]
            legacy = "[ot-features \"smcp,-liga,salt=2\": text]\n"
            typed = "[Feature.Enable(FontTag.Tag(\"smcp\")), Feature.Disable(FontTag.Tag(\"liga\")), Feature.Select(FontTag.Tag(\"salt\"), 2)]"
        inlines legacy @?= [["smcp", "-liga", "salt=2"]]
        inlines (feature typed) @?= inlines legacy
        inlines ("@set chosen = " <> typed <> "\n\n" <> feature "chosen") @?= inlines legacy
        errs (feature "[Kenten.OpenSesame]") @?= ["G02342"]
        errs (feature "Feature.Enable(FontTag.Tag(\"smcp\"))") @?= ["G02342"]
        errs (feature "[]") @?= ["G02342"]
        errs (feature "[Feature.Enable(Kenten.OpenSesame)]") @?= ["G02001"]
        errs (feature "[Feature.Select(FontTag.Tag(\"salt\"), 65536)]") @?= ["G02001"],
      testCase "root ADR 0583 I1, I3: typed axis coordinates match the legacy IR" $ do
        let axes expr = "[font-axes instance=\"Semibold\" axes=[= " <> expr <> "]: text]\n"
            coordinates source = [(fmap snd name, [(tag, n) | (_, tag, n) <- values]) | Paragraph _ xs <- body source, FontAxes _ name values _ <- xs]
            legacy = "[font-axes instance=\"Semibold\" axes=\"wght=650,opsz=12.5\": text]\n"
            typed = "[[FontTag.Tag(\"wght\"), 650], [FontTag.Tag(\"opsz\"), 12.5]]"
        coordinates legacy @?= [(Just "Semibold", [("wght", 650), ("opsz", 25 / 2)])]
        coordinates (axes typed) @?= coordinates legacy
        coordinates ("@set sizes = " <> typed <> "\n\n" <> axes "sizes") @?= coordinates legacy
        errs (axes "[[\"wght\", 650]]") @?= ["G02342"]
        errs (axes "[[Feature.Enable(FontTag.Tag(\"wght\")), 650]]") @?= ["G02342"]
        errs (axes "[[FontTag.Tag(\"wght\"), \"650\"]]") @?= ["G02342"]
        errs (axes "[[FontTag.Tag(\"wght\"), 1 / 3]]") @?= ["G02342"]
        errs (axes "[[FontTag.Tag(\"wght\"), 650], [FontTag.Tag(\"wght\"), 700]]") @?= ["G02342"],
      testCase "G02039, G02040, G02041, G02043" $ do
        msgs "[kenten shape=star: a]\n" @?= [("G02039", "未知の圏点の形です: star")]
        msgs "[tcy: [strong: 12]]\n" @?= [("G02040", "縦中横の中身は地の文に限ります")]
        errs "a[tcy: %% c %%]b\n" @?= []
        paraOf "a[tcy: %% c %%]b\n" @?= ["ab"]
        msgs "[index reading=あ: [note: 語]]\n" @?= [("G02041", "索引の語には、注、索引の印、引用、相互参照、改行を書けません")]
        msgs "[ruby [strong: じ]: 字]\n" @?= [("G02043", "ルビの読みは地の文に限ります")],
      testCase "G02005: kept in dev, a warning over the comment in prod" $ do
        errs "本文%%= メモ %%\n" @?= []
        case body "本文%%= メモ %%\n" of
          [Paragraph Nothing [Text _ "本文", ProofComment _ _]] -> pure ()
          other -> assertFailure (show other)
        [(diagCode d, diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- erDiagnostics (evalResult ctx {ctxProfile = Prod} "本文%%= メモ %%\n")]
          @?= [(DiagnosticCode "G02005", Warning, 6, 19)],
      testCase "G02009: the position is the name" $
        diags "@nope\n" @?= [("G02009", "未知のブロックコマンドです: @nope", 1, 5)],
      testCase "G02010: no block after attributes" $ do
        diags "@label a\n" @?= [("G02010", "@label の後にブロックがありません", 0, 9)]
        diags "@label a\n@notoc\n" @?= [("G02010", "属性の後にブロックがありません", 0, 16)]
        diags "@style verse\n" @?= [("G02010", "@style の後にブロックがありません", 0, 13)],
      testCase "G02011: the other commands of the group are evaluated" $ do
        msgs "@label a\n@set x = 1\n# [= x]\n" @?= [("G02011", "属性のまとまりに属性でないコマンドがあります")]
        case body "@label a\n@set x = 1\n# [= x]\n" of
          [Heading 1 _ is] -> stripSpans is @?= ["1"]
          other -> assertFailure (show other),
      testCase "G02012: each repeated attribute line" $ do
        diags "@label a\n@notoc\n@label b\n# x\n" @?= [("G02012", "同じ属性を二度書いています", 16, 25)]
        map (\(c, _, s, e) -> (c, s, e)) (diags "@label a\n@label b\n@label c\n# x\n") @?= [("G02012", 9, 18), ("G02012", 18, 27)],
      testCase "G02013: attributes on the wrong block" $ do
        diags "@notoc\n本文。\n" @?= [("G02013", "@notoc はこのブロックには付けられません", 0, 7)]
        diags "@figure images/a.png alt=x\n  @style quote\n  キャプション。\n" @?= [("G02013", "@style は図版のキャプションには付けられません", 27, 42)],
      testCase "G02304: a ruby of another number of readings (root ADR 0511)" $ do
        map fst (msgs "[ruby: 東京|とうきょう]\n") @?= ["G02304", "G02038"]
        errs "[ruby さみだれ: 五月雨]\n" @?= []
        errs "お[ruby とう: 父]さん\n" @?= [],
      testCase "G02161, G02150: an argument that is not a name (root ADR 0547)" $ do
        msgs "[color [= \"x\"]: a]\n" @?= [("G02161", "color にはスウォッチの名前を一つ書きます")]
        msgs "[style [= \"x\"]: a]\n" @?= [("G02161", "style には文字スタイルの名前を一つ書きます")]
        msgs "[cite [= 1]]\n" @?= [("G02150", "cite のキーは名前か文字列で書きます")]
        msgs "[color red: x]\n" @?= [("G02017", "style.toml にないスウォッチです: red")]
        msgs "[cite nope]\n" @?= [("G02021", "書誌データにないキーです: nope")],
      testCase "G02019: number-text" $ do
        msgs "[number-text]\n" @?= [("G02019", "number-text には数値を一つ書きます")]
        msgs "[number-text \"1.5\"]\n" @?= [("G02019", "number-text に渡せるのは数値だけです")]
        errs "[number-text [= 1 / 0]]\n" @?= ["G02003"],
      testCase "G02022: the position is the name" $ do
        diags "[nope: x]\n" @?= [("G02022", "未知のコマンドです: nope", 1, 5)],
      testCase "G02033: missing files" $ do
        msgs "@listing images/none.txt\n" @?= [("G02033", "ファイルがありません: images/none.txt")]
        msgs "@table none.csv\n" @?= [("G02033", "ファイルがありません: none.csv")]
        msgs "@listing gone.txt\n" @?= [("G02033", "ファイルがありません: gone.txt")],
      testCase "G02060: paths that cannot be used" $ do
        msgs "@figure /tmp/a.png alt=x\n" @?= [("G02060", "絶対パスは使えません: /tmp/a.png")]
        msgs "@figure images/a.png web=\"https://example.com/a.png\" alt=x\n" @?= [("G02060", "URL は使えません: https://example.com/a.png")]
        diags "@listing ../outside.txt\n" @?= [("G02060", "プロジェクトルートの外を指しています: ../outside.txt", 0, 24)]
    ]

-- | A printing as meta.printings has it (docs/adr ADR 0033).
printingValue :: Integer -> Integer -> (Integer, Integer, Integer) -> Value
printingValue e n (y, m, d) =
  VHash (Map.fromList [("edition", VInt e), ("number", VInt n), ("year", VInt y), ("month", VInt m), ("day", VInt d), ("date", VString (T.pack (show y) <> "-" <> pad m <> "-" <> pad d))])
  where
    pad = T.justifyRight 2 '0' . T.pack . show

-- | The context of a book of a language with three printings.
printingsCtx :: Text -> EvalContext
printingsCtx lang =
  ctx
    { ctxMeta =
        Map.fromList
          [ ("language", VString lang),
            ("printings", VArray [printingValue 1 1 (2026, 10, 16), printingValue 1 2 (2027, 4, 1), printingValue 2 1 (2028, 1, 10)])
          ]
    }

-- | The text of a paragraph with its numbers in digits.
plainOf :: [Inline] -> Text
plainOf = T.concat . map (\case Text _ t -> t; Number _ n _ -> renderIRNumber n; _ -> "")

printingsTests :: TestTree
printingsTests =
  testGroup
    "@printings (docs/adr ADR 0033)"
    [ testCase "root ADR 0570 I5: bundled printings can select typed formatting output" $ do
        let c = (printingsCtx "ja") {ctxStyle = printingsStyle "{edition}"}
            choose sp defaults alternative = pure [Block sp Nothing Nothing (Paragraph Nothing [Text sp (T.pack (show (length defaults, fmap length alternative)))])]
            bundled = c {ctxBuiltinPrintings = Just choose}
        case run bundled "@printings\n" of
          ([Paragraph _ [Text _ summary]], []) -> summary @?= "(3,Just 3)"
          other -> assertFailure (show other),
      testCase "J1: G02076 follows the primary language subtag at every boundary" $ do
        let cases = [("", False), ("j", False), ("ja", True), ("JA", True), ("ja-JP", True), ("ja-", True), ("jam", False), ("ja_JP", False), ("en", False), ("en-ja", False)]
            ok lang = "G02076" `notElem` snd (run (printingsCtx lang) "@printings\n")
        mapM_ (\(lang, expected) -> ok lang @?= expected) cases,
      testCase "J2: case changes leave G02076 unchanged" $ do
        let cases = [("", False), ("j", False), ("ja", True), ("JA", True), ("ja-JP", True), ("ja-", True), ("jam", False), ("ja_JP", False), ("en", False), ("en-ja", False)]
            codes lang = snd (run (printingsCtx lang) "@printings\n")
        mapM_ (\(lang, _) -> codes lang @?= codes (T.toUpper lang)) cases,
      testCase "J1: missing or non-string language remains G02076" $ do
        let withLanguage value = (printingsCtx "ja") {ctxMeta = Map.insert "language" value (ctxMeta (printingsCtx "ja"))}
            withoutLanguage = (printingsCtx "ja") {ctxMeta = Map.delete "language" (ctxMeta (printingsCtx "ja"))}
        snd (run withoutLanguage "@printings\n") @?= ["G02076"]
        snd (run (withLanguage (VInt 1)) "@printings\n") @?= ["G02076"],
      testCase "ADR 0375 I1: inv1_printings_format_case_1: without a format the first edition is 初版" $ do
        let (bs, es) = run (printingsCtx "ja") "@printings\n"
        es @?= []
        [plainOf is | Paragraph Nothing is <- bs] @?= ["2026年10月16日\x3000初版第1刷発行", "2027年4月1日\x3000初版第2刷発行", "2028年1月10日\x3000第2版第1刷発行"],
      testCase "ADR 0375 I1: inv1_printings_format_case_2: 第{edition}版 is 第1版 for the first edition" $ do
        let (bs, es) = run ((printingsCtx "ja") {ctxStyle = printingsStyle "第{edition}版"}) "@printings\n"
        es @?= []
        [plainOf is | Paragraph Nothing is <- bs] @?= ["第1版", "第1版", "第2版"],
      testCase "ADR 0375 I1: inv1_printings_format_case_3: an unknown field is an error (root ADR 0413: G03265, G03266)" $ do
        let codes fmt = either (map (\d -> let DiagnosticCode c = diagCode d in c)) (const []) (parseStyle (FileId 9) ("[printings]\nformat = '" <> fmt <> "'\n"))
        codes "{unknown}" @?= ["G03265"]
        codes "第{edition}版{edition:kanji}" @?= ["G03266"]
        codes "{edition}{Year}" @?= ["G03265"],
      testCase "ADR 0375 I1: inv1_printings_format_property: an explicit format sets one line for each printing, whatever the language" $ do
        let formats = ["{edition}", "", " ", "第{edition}版", "{date}  第{edition}版 第{printing}刷", "{{{year}}}/{month}/{day}", "\t{printing}\x3000"]
            languages = [Just "ja", Just "ja-JP", Just "en", Just "fr-CA", Just "", Nothing]
            rowsOf count = [printingValue (toInteger (1 + i `div` 2)) (toInteger (1 + i `mod` 2)) (2026, 2, 3) | i <- [0 .. count - 1]]
            render fmt lang count =
              let c = printingsCtx "ja"
                  meta = maybe (Map.delete "language") (Map.insert "language" . VString) lang (Map.insert "printings" (VArray (rowsOf count)) (ctxMeta c))
               in run (c {ctxStyle = printingsStyle fmt, ctxMeta = meta}) "@printings\n"
            cases = [(fmt, lang, count) | fmt <- formats, lang <- languages, count <- [1 .. 4 :: Int]]
        -- every case sets something: the property is not vacuous
        assertBool "cases" (length cases == 168)
        forM_ cases $ \(fmt, lang, count) ->
          let (bs, es) = render fmt lang count
           in assertEqual (show (fmt, lang, count)) (count, []) (length [() | Paragraph {} <- bs], es),
      testCase "ADR 0375 I1: the fields keep the order, the spaces and the literal braces of the format" $ do
        let (bs, es) = run ((printingsCtx "en") {ctxStyle = printingsStyle "  第{edition}版  {{刷}}{printing} {year}/{month}/{day} {date}  "}) "@printings\n"
        es @?= []
        [plainOf is | Paragraph Nothing is <- bs] @?= ["  第1版  {刷}1 2026/10/16 2026-10-16  ", "  第1版  {刷}2 2027/4/1 2027-04-01  ", "  第2版  {刷}1 2028/1/10 2028-01-10  "],
      testCase "ADR 0375: the fields of an explicit format are decimal digits, not numbers of the writing mode" $
        [[t | Text _ t <- is] | Paragraph _ is <- fst (run ((printingsCtx "ja") {ctxStyle = printingsStyle "{year}年{edition}"}) "@printings\n")]
          @?= [["2026年1"], ["2027年1"], ["2028年2"]],
      testCase "ADR 0375 I1: braces that do not pair are errors (root ADR 0413: G03267 to G03271)" $ do
        let codes fmt = either (map (\d -> let DiagnosticCode c = diagCode d in c)) (const []) (parseStyle (FileId 9) ("[printings]\nformat = '" <> fmt <> "'\n"))
        mapM_ (\(fmt, code) -> codes fmt @?= [code]) [("{", "G03267"), ("}", "G03268"), ("{}", "G03269"), ("{edition", "G03267"), ("edition}", "G03268"), ("{{edition}", "G03268"), ("\\{edition}", "G03268")]
        mapM_ (\fmt -> codes fmt @?= []) ["{{", "}}", "{{}}", "\\{edition\\}", "\\\\", ""]
        mapM_ (\(fmt, code) -> codes fmt @?= [code]) [("\\a", "G03270"), ("a\\", "G03271")],
      testCase "ADR 0375: the escapes of the other formats are read too, and {{ is current: no notice" $ do
        let (bs, es) = run ((printingsCtx "ja") {ctxStyle = printingsStyle "\\{{edition}\\} \\\\ {{{printing}}}"}) "@printings\n"
        es @?= []
        take 1 [plainOf is | Paragraph Nothing is <- bs] @?= ["{1} \\ {1}"]
        either (const (assertFailure "an error")) (const (pure ())) (parseStyle (FileId 9) "[printings]\nformat = '{{{edition}}}'\n"),
      testCase "ADR 0375: an error of the format names [printings] and the format" $ do
        let formatMsgs fmt = either (map diagMessage) (const []) (parseStyle (FileId 9) ("[printings]\nformat = '" <> fmt <> "'\n"))
        formatMsgs "{unknown}" @?= ["[printings] の format が正しくありません（表にない欄です: {unknown}）: {unknown} (printings.format)"]
        formatMsgs "{edition" @?= ["[printings] の format が正しくありません（閉じていない { があります。文字の { は {{ と書きます）: {edition (printings.format)"]
        either (map diagMessage) (const []) (parseStyle (FileId 9) "[printings]\nformat = \"a\\nb\"\n") @?= ["[printings] の format が正しくありません（改行は書けません） (printings.format)"],
      testCase "ADR 0375: without a format a book not in Japanese is still G02076" $
        run ((printingsCtx "en") {ctxStyle = either (error . show) id (parseStyle (FileId 9) "[printings]\n")}) "@printings\n" @?= ([], ["G02076"]),
      testCase "the year is kanji-digits, the other numbers follow the default" $
        case run (printingsCtx "ja") "@printings\n" of
          (Paragraph _ is : _, _) -> [(n, st) | Number _ n st <- is] @?= [(2026, Just StyleKanjiDigits), (10, Nothing), (16, Nothing), (1, Nothing)]
          other -> assertFailure (show other),
      testCase "@style applies to every paragraph" $
        [st | Paragraph st _ <- fst (run (printingsCtx "ja") "@style quote\n:::\n@printings\n:::\n")] @?= [Just "quote", Just "quote", Just "quote"],
      testCase "a book not in Japanese is G02076 alone and sets nothing" $ do
        run (printingsCtx "en") "@printings\n" @?= ([], ["G02076"])
        [m | (_, m, _, _) <- diagsWith (printingsCtx "en") "@printings\n"] @?= ["@printings は日本語の本（language の主の副タグが ja）でだけ使えます"],
      testCase "a Japanese book without printings is G02098 alone and sets nothing" $ do
        let noPrintings = (printingsCtx "ja") {ctxMeta = Map.fromList [("language", VString "ja")]}
        run noPrintings "@printings\n" @?= ([], ["G02098"])
        [m | (_, m, _, _) <- diagsWith noPrintings "@printings\n"] @?= ["マニフェストに [[metadata.printings]] がありません"],
      testCase "an argument is G02096 and sets nothing" $ do
        run (printingsCtx "ja") "@printings 1\n" @?= ([], ["G02096"])
        [(c, m, s) | (c, m, s, _) <- diagsWith (printingsCtx "ja") "@printings 1\n"] @?= [("G02096", "@printings は引数を取りません", 0)]
        run (printingsCtx "ja") "@printings key=1\n" @?= ([], ["G02096"]),
      testCase "a body is G02097 at its first block and sets nothing" $ do
        run (printingsCtx "ja") "@printings\n  本文\n" @?= ([], ["G02097"])
        [(c, m, s) | (c, m, s, _) <- diagsWith (printingsCtx "ja") "@printings\n  本文\n"] @?= [("G02097", "@printings は本体を持てません", 11)],
      testCase "an argument and a body are G02096 then G02097" $
        run (printingsCtx "ja") "@printings 1\n  本文\n" @?= ([], ["G02096", "G02097"]),
      testCase "every cause is reported, in the order of the table" $
        run (printingsCtx "en") {ctxMeta = Map.fromList [("language", VString "en")]} "@printings 1\n" @?= ([], ["G02096", "G02076", "G02098"])
    ]

{- | The diagnostics of a power depend on the input alone: alone, after
other expressions, and twice in one file (golem-eval ADR 0006).
-}
powDiagnosticTests :: TestTree
powDiagnosticTests =
  testProperty "the diagnostics of a power depend on the input alone (golem-eval ADR 0006)" $ property $ do
    base <- forAll (Gen.element ["1.5", "1.50", "0.75", "3", "1.0000001", "1.000000417232513427734375", "0.99999998509883880615234375", "2.0", "(-3.0)"])
    k <- forAll (Gen.choice [Gen.integral (Range.linearFrom 0 (-1100) 1100), Gen.integral (Range.exponentialFrom 0 (negate (2 ^ (40 :: Int))) (2 ^ (40 :: Int)))])
    let e = "[= " <> base <> " ** " <> T.pack (show (k :: Integer)) <> "]"
        cm = map (\(c, m, _, _) -> (c, m))
        alone = cm (diags (e <> "\n"))
    cm (diags ("[= 1 + 1] [= 2.0 ** 3]\n\n" <> e <> "\n")) === alone
    cm (diags (e <> "\n\n" <> e <> "\n")) === alone <> alone

-- | A style with the printing format of [printings] (root ADR 0375).
printingsStyle :: Text -> Style
printingsStyle fmt = either (error . show) id (parseStyle (FileId 9) ("[printings]\nformat = '" <> fmt <> "'\n"))
