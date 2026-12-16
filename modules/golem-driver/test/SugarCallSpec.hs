{- | The sample sugar filters fixed to root ADR 0603 (root ADR 0608): the
hidden fields the filters keep (I4), the character styles they enter
(I6), the calls of inline commands with Inline.call (I7, I9, I15), the
number filter that calls number-text (I8, I11), and the positions of the
warnings (I10, I12).
-}
module SugarCallSpec (sugarCallTests) where

import Control.Monad (forM, forM_)
import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..), Usage (..))
import Golem.Evaluate.Lint (lintEvaluated)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The library of the repository, from the directory of golem-driver.
extensionsDir :: FilePath
extensionsDir = "../../extensions"

libraryFiles :: IO [(FilePath, BS.ByteString)]
libraryFiles = forM ["number-sugar.emet", "ruby-sugar.emet", "emoji-sugar.emet", "emoji.emet", "emoji-names.emet"] $ \f -> ("functions" </> f,) <$> BS.readFile (extensionsDir </> f)

-- | An item of [[filters]] over a.gm: the .emet under functions/ and the name of the filter.
filterToml :: Text -> Text -> Text
filterToml file name = "\n[[filters]]\nfunction = \"functions/" <> file <> "\"\nfilter = \"" <> name <> "\"\nfiles = [\"a.gm\"]\n"

numberSugar, rubySugar, emojiSugar :: Text
numberSugar = filterToml "number-sugar.emet" "number-sugar"
rubySugar = filterToml "ruby-sugar.emet" "ruby-sugar"
emojiSugar = filterToml "emoji-sugar.emet" "emoji-sugar"

-- | What the evaluation of a.gm gives.
data Run = Run
  { runBlocks :: [Block],
    runDiagnostics :: [Diagnostic],
    runFile :: FileId,
    runUsage :: Maybe Usage,
    runLint :: [Diagnostic]
  }

{- | Evaluates a project of a.gm with the items of [[filters]], the style
and the files given besides the library.
-}
runWith :: Text -> BS.ByteString -> [(FilePath, BS.ByteString)] -> Text -> IO Run
runWith filters style extra source = withSystemTempDirectory "golem-0608" $ \tmp -> do
  files <- libraryFiles
  writeProject tmp (miniManifest <> TE.encodeUtf8 filters) style source (files <> extra)
  e <- evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure
  let found = [(fid, r) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm", Just r <- [Map.lookup fid (evResults e)]]
  case found of
    [(fid, r)] -> pure (Run (docBlocks (erDocument r)) (evDiagnostics e <> evS1Diagnostics e) fid (Just (erUsage r)) (lintEvaluated e))
    _ -> assertFailure "no a.gm" >> fail "unreachable"

run :: Text -> Text -> IO Run
run filters = runWith filters "" []

-- | The blocks without their positions, as root ADR 0603 compares them.
positionless :: [Block] -> Text
positionless = clearNotes "Endnote (" . clearNotes "Sidenote (" . clearNotes "Note (" . blankAfter "spanEnd = " . blankAfter "spanStart = " . T.pack . show
  where
    blankAfter key t = case T.splitOn key t of
      first : rest -> T.intercalate key (first : map (T.dropWhile isDigit) rest)
      [] -> t
    clearNotes key t = case T.splitOn key t of
      first : rest -> T.intercalate key (first : map afterSpan rest)
      [] -> t
    afterSpan c = case T.breakOn "}) " c of
      (a, b) | not (T.null b) -> a <> "}) " <> T.dropWhile isDigit (T.drop 3 b)
      _ -> c

-- | The diagnostics but for the notice of no style.toml.
own :: [Diagnostic] -> [Diagnostic]
own = filter ((/= DiagnosticCode "G03023") . diagCode)

-- | The codes and the severities, as a multiset.
kinds :: [Diagnostic] -> [(DiagnosticCode, Severity)]
kinds ds = sort [(diagCode d, diagSeverity d) | d <- own ds]

withCode :: Text -> [Diagnostic] -> [Diagnostic]
withCode c = filter ((== DiagnosticCode c) . diagCode)

-- | The range in bytes of the n-th (from 0) occurrence of a text in the source, in a.gm.
rangeOf :: Run -> Text -> Int -> Text -> SrcSpan
rangeOf r source n needle =
  let pieces = T.splitOn needle source
      before = T.intercalate needle (take (n + 1) pieces)
      start = BS.length (TE.encodeUtf8 before)
   in mkSpan (runFile r) start (start + BS.length (TE.encodeUtf8 needle))

-- | The labels of the blocks and the notes, with the ranges of their nodes.
labelsOf :: [Block] -> [(Text, SrcSpan)]
labelsOf = concatMap block
  where
    block (Block sp lbl _ body) = [(l, sp) | Just l <- [lbl]] <> inner body
    inner = \case
      Paragraph _ is -> concatMap inline is
      Heading _ _ is -> concatMap inline is
      BulletList items -> concatMap (labelsOf . itemBlocks) items
      OrderedList items -> concatMap (labelsOf . itemBlocks) items
      _ -> []
    inline = \case
      Note sp _ lbl bs -> [(l, sp) | Just l <- [lbl]] <> labelsOf bs
      Endnote sp _ lbl bs -> [(l, sp) | Just l <- [lbl]] <> labelsOf bs
      CharStyle _ _ is -> concatMap inline is
      _ -> []

-- | The same blocks but for the positions, and the same codes and severities.
sameRun :: Run -> Run -> Assertion
sameRun a b = do
  positionless (runBlocks a) @?= positionless (runBlocks b)
  kinds (runDiagnostics a) @?= kinds (runDiagnostics b)

-- | A filter of functions/calls.emet that adds, after each block, a paragraph of the call of a command at the range of the block.
callsFilter :: Text -> Text -> (FilePath, BS.ByteString)
callsFilter command args =
  ( "functions/calls.emet",
    TE.encodeUtf8 $
      T.unlines
        [ "import Golem.Inline",
          "import Golem.Block",
          "pub filter \"calls\" calls :: Blocks -> <command> Blocks",
          "calls bs = List.concatMap callAfter bs",
          "callAfter :: Block.Block -> <command> Blocks",
          "callAfter b = [b, Block.Paragraph Nothing (Inline.call (Block.spanOf b) \"" <> command <> "\" " <> args <> ")]"
        ]
  )

callsToml :: Text
callsToml = filterToml "calls.emet" "calls"

-- | The inlines of the paragraphs.
inlinesIn :: [Block] -> [[Inline]]
inlinesIn bs = [is | Block _ _ _ (Paragraph _ is) <- bs]

-- | The numbers of the notes of the paragraphs.
noteNumbers :: [Block] -> [Int]
noteNumbers bs = [n | is <- inlinesIn bs, Note _ n _ _ <- is]

overEmet :: (FilePath, BS.ByteString)
overEmet = ("functions/over.emet", "import Golem.Inline\npub inline \"number-text\" over :: Int -> Inlines\nover n = Inline.text (\"N\" ++ String.fromInt n)\n")

sugarCallTests :: TestTree
sugarCallTests =
  testGroup
    "the sample sugar filters fixed to root ADR 0603 (root ADR 0608)"
    [ testCase "root ADR 0608 I1, I4: a labelled heading with a number sugar keeps its label and range, and its reference resolves" $ do
        let source = "@label sec\n# 第##1##章\n\n[ref-title sec]\n"
        a <- run numberSugar source
        b <- run "" source
        withCode "G04003" (runDiagnostics a) @?= []
        labelsOf (runBlocks a) @?= labelsOf (runBlocks b)
        map fst (labelsOf (runBlocks a)) @?= ["sec"],
      testCase "root ADR 0608 I1, I4: a labelled paragraph with a ruby sugar keeps its label and range" $ do
        let source = "@label p1\n東京((とうきょう))へ。\n\n[ref-page p1]\n"
        a <- run rubySugar source
        b <- run "" source
        withCode "G04003" (runDiagnostics a) @?= []
        labelsOf (runBlocks a) @?= labelsOf (runBlocks b)
        map fst (labelsOf (runBlocks a)) @?= ["p1"],
      testCase "root ADR 0608 I1, I4: a labelled list with an emoji sugar keeps its label and range" $ do
        let source = "@label l1\n- 完成 :tada:\n- 二つ目\n\n[ref-page l1]\n"
        a <- run emojiSugar source
        b <- run "" source
        withCode "G04003" (runDiagnostics a) @?= []
        labelsOf (runBlocks a) @?= labelsOf (runBlocks b)
        map fst (labelsOf (runBlocks a)) @?= ["l1"],
      testCase "root ADR 0608 I1, I4: a labelled note with a number sugar keeps its label, range and number" $ do
        let source = "本文[note label=n1: 注##6##]。\n\n[ref-number n1]\n"
        a <- run numberSugar source
        b <- run "" source
        withCode "G04003" (runDiagnostics a) @?= []
        labelsOf (runBlocks a) @?= labelsOf (runBlocks b)
        noteNumbers (runBlocks a) @?= noteNumbers (runBlocks b)
        map fst (labelsOf (runBlocks a)) @?= ["n1"],
      testCase "root ADR 0608 I1: a table with a table style keeps the name of the style" $ do
        let source = "@style plain\n| ##6## | a |\n|---|---|\n| b | c |\n"
            styleOf bs = [tableStyleName t | Block _ _ _ (TableBlock t) <- bs]
        a <- runWith numberSugar "\n[table-styles.plain]\n" [] source
        b <- runWith "" "\n[table-styles.plain]\n" [] source
        styleOf (runBlocks a) @?= styleOf (runBlocks b)
        styleOf (runBlocks a) @?= [Just "plain"],
      testCase "root ADR 0608 I6: [code: ...] and [style code: ...] keep the sugar of the three filters" $ do
        let source = "[code: ##6## 東京((とうきょう)) :tada:]\n\n[style code: ##6## 東京((とうきょう)) :tada:]\n"
        a <- run (numberSugar <> rubySugar <> emojiSugar) source
        b <- run "" source
        sameRun a b,
      testCase "root ADR 0608 I6, I8: [strong: ##6##] is as [strong: [number-text 6]]" $ do
        a <- run numberSugar "[strong: ##6##]\n"
        b <- run "" "[strong: [number-text 6]]\n"
        sameRun a b,
      testCase "root ADR 0608 I6: a ruby sugar in [style italic: ...] is a ruby in the character style" $ do
        a <- run rubySugar "[style italic: 東京((とうきょう))]\n"
        b <- run "" "[style italic: [ruby とうきょう: 東京]]\n"
        sameRun a b,
      testCase "root ADR 0608 I6: an emoji sugar in [bold: ...] is replaced" $ do
        a <- run emojiSugar "[bold: 完成 :tada:]\n"
        b <- run "" "@import functions/emoji.emet { emoji }\n\n[bold: [emoji: 完成 :tada:]]\n"
        positionless (runBlocks a) @?= positionless (runBlocks b),
      testCase "root ADR 0608 I7: a call of a command that makes a note is one G02354, nothing, and the numbers of the notes stay" $ do
        let source = "本文[note: 注]。\n"
        a <- runWith callsToml "" [callsFilter "note" "[Inline.Word \"n1\"]"] source
        b <- run "" source
        map (\d -> (diagCode d, diagSeverity d)) (withCode "G02354" (runDiagnostics a)) @?= [(DiagnosticCode "G02354", Error)]
        map diagSpan (withCode "G02354" (runDiagnostics a)) @?= [rangeOf a source 0 source]
        drop 1 (inlinesIn (runBlocks a)) @?= [[]]
        noteNumbers (runBlocks a) @?= noteNumbers (runBlocks b),
      testCase "root ADR 0608 I7: a call of a command that keeps the state is no G02354" $ do
        a <- runWith callsToml "" [callsFilter "number-text" "[Inline.Word \"6\"]"] "x\n"
        withCode "G02354" (runDiagnostics a) @?= [],
      testCase "root ADR 0608 I8: ##N## and ##N:S## of the three styles are as [number-text]" $
        forM_ [("##17:tcy##", "[number-text 17 style=tcy]"), ("##6:kanji##", "[number-text 6 style=kanji]"), ("##6:kanji-digits##", "[number-text 6 style=kanji-digits]"), ("##6##", "[number-text 6]")] $ \(sugar, explicit) -> do
          a <- run numberSugar ("前" <> sugar <> "後\n")
          b <- run "" ("前" <> explicit <> "後\n")
          sameRun a b,
      testCase "root ADR 0608 I8: the ends of int64 are as [number-text], diagnostics included, at the sugar" $
        forM_ ["9223372036854775807", "9223372036854775808", "99999999999999999999", "0.0000000000000000001"] $ \n -> do
          let source = "a##" <> n <> "##b\n"
          a <- run numberSugar source
          b <- run "" ("a[number-text " <> n <> "]b\n")
          sameRun a b
          forM_ (own (runDiagnostics a)) $ \d ->
            (n, diagSpan d) @?= (n, rangeOf a source 0 ("##" <> n <> "##")),
      testCase "root ADR 0608 I8: ##5:roman## at the fifth column of the third line is one G02162 from there (root ADR 0547)" $ do
        let source = "一\n\nabcd##5:roman##\n"
        a <- run numberSugar source
        b <- run "" "一\n\nabcd[number-text 5 style=roman]\n"
        sameRun a b
        map (\d -> (diagCode d, diagSeverity d, diagSpan d)) (own (runDiagnostics a)) @?= [(DiagnosticCode "G02162", Error, rangeOf a source 0 "##5:roman##")]
        fmap (spanStart . diagSpan) (take 1 (own (runDiagnostics a))) @?= [BS.length (TE.encodeUtf8 "一\n\nabcd")],
      testCase "root ADR 0608 I8: two ##5:roman## on a line are two G02162, each at its sugar (root ADR 0547)" $ do
        let source = "x##5:roman##y##5:roman##z\n"
        a <- run numberSugar source
        b <- run "" "x[number-text 5 style=roman]y[number-text 5 style=roman]z\n"
        sameRun a b
        sort (map diagSpan (withCode "G02162" (runDiagnostics a))) @?= [rangeOf a source 0 "##5:roman##", rangeOf a source 1 "##5:roman##"],
      testCase "root ADR 0608 I7, I8, I15: number-text overridden by a function of @import is called, without G02354, and the import is used" $ do
        let header = "@import functions/over.emet { number-text }\n\n"
        a <- runWith numberSugar "" [overEmet] (header <> "令和##6##年\n")
        b <- runWith "" "" [overEmet] (header <> "令和[number-text 6]年\n")
        sameRun a b
        withCode "G02354" (runDiagnostics a) @?= []
        [T.concat [t | Text _ t <- is] | is <- inlinesIn (runBlocks a)] @?= ["令和N6年"]
        withCode "G05003" (runLint a) @?= []
        fmap (Set.member "number-text" . usageListedRefs) (runUsage a) @?= Just True,
      testCase "root ADR 0608 I15: without the filter the import listed and not used is G05003" $ do
        a <- runWith numberSugar "" [overEmet] "@import functions/over.emet { number-text }\n\n令和六年\n"
        map diagCode (withCode "G05003" (runLint a)) @?= [DiagnosticCode "G05003"],
      testCase "root ADR 0608 I9: Inline.call of number-text is the number [number-text 6] makes" $ do
        a <- runWith callsToml "" [callsFilter "number-text" "[Inline.Word \"6\"]"] "x\n"
        b <- run "" "x\n\n[number-text 6]\n"
        positionless (runBlocks a) @?= positionless (runBlocks b)
        kinds (runDiagnostics a) @?= kinds (runDiagnostics b)
        case drop 1 (inlinesIn (runBlocks a)) of
          [[Number {}]] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0608 I9: Inline.call of number-text with a style is as the keyword written" $ do
        a <- runWith callsToml "" [callsFilter "number-text" "[Inline.Word \"6\", Inline.Keyword \"style\" \"kanji\"]"] "x\n"
        b <- run "" "x\n\n[number-text 6 style=kanji]\n"
        positionless (runBlocks a) @?= positionless (runBlocks b)
        kinds (runDiagnostics a) @?= kinds (runDiagnostics b),
      testCase "root ADR 0608 I9: Inline.call of an unknown name is the code of the source, once, at the range given" $ do
        a <- runWith callsToml "" [callsFilter "nosuchcommand" "[]"] "x\n"
        b <- run "" "x\n\n[nosuchcommand]\n"
        kinds (runDiagnostics a) @?= kinds (runDiagnostics b)
        map diagSpan (own (runDiagnostics a)) @?= [rangeOf a "x\n" 0 "x\n"]
        drop 1 (inlinesIn (runBlocks a)) @?= [[]],
      testCase "root ADR 0608 I9: Inline.call with a wrong number of arguments is the code of the source, at the range given" $ do
        a <- runWith callsToml "" [callsFilter "number-text" "[Inline.Word \"6\", Inline.Word \"7\"]"] "x\n"
        b <- run "" "x\n\n[number-text 6 7]\n"
        kinds (runDiagnostics a) @?= kinds (runDiagnostics b)
        map diagSpan (own (runDiagnostics a)) @?= [rangeOf a "x\n" 0 "x\n" | _ <- own (runDiagnostics a)],
      testCase "root ADR 0608 I9: Inline.call of number-text with an unknown style is G02162 at the range given" $ do
        a <- runWith callsToml "" [callsFilter "number-text" "[Inline.Word \"6\", Inline.Keyword \"style\" \"roman\"]"] "x\n"
        b <- run "" "x\n\n[number-text 6 style=roman]\n"
        positionless (runBlocks a) @?= positionless (runBlocks b)
        kinds (runDiagnostics a) @?= kinds (runDiagnostics b)
        map diagSpan (own (runDiagnostics a)) @?= [rangeOf a "x\n" 0 "x\n"],
      testCase "root ADR 0608 I10: a ruby sugar without a kanji base on the second line is one G02351 at its range" $ do
        let source = "一行め\nかな((よみ))です\n"
        a <- run rubySugar source
        map (\d -> (diagCode d, diagSpan d)) (own (runDiagnostics a)) @?= [(DiagnosticCode "G02351", rangeOf a source 0 "((よみ))")],
      testCase "root ADR 0608 I10: an unknown shortcode on the fourth line is one G02348 at its range" $ do
        let source = "一\n二\n三\n四 :nosuchname: 五\n"
        a <- run emojiSugar source
        map (\d -> (diagCode d, diagSpan d)) (own (runDiagnostics a)) @?= [(DiagnosticCode "G02348", rangeOf a source 0 ":nosuchname:")],
      testCase "root ADR 0608 I10, I11: ##012## and ##5:Roman## stay, with one G02350 each at its range" $ do
        let source = "a##012##b##5:Roman##c\n"
        a <- run numberSugar source
        [T.concat [t | Text _ t <- is] | is <- inlinesIn (runBlocks a)] @?= ["a##012##b##5:Roman##c"]
        sort (map (\d -> (diagCode d, diagSeverity d, diagSpan d)) (own (runDiagnostics a)))
          @?= sort [(DiagnosticCode "G02350", Warning, rangeOf a source 0 "##012##"), (DiagnosticCode "G02350", Warning, rangeOf a source 0 "##5:Roman##")],
      testCase "root ADR 0608 I11: a sugar of the right form is no G02350, whatever number-text says of it" $
        forM_ ["##5:roman##", "##99999999999999999999##", "##6:no-such-style##", "##0.10##"] $ \sugar -> do
          a <- run numberSugar ("前" <> sugar <> "後\n")
          (sugar, withCode "G02350" (runDiagnostics a)) @?= (sugar, []),
      testCase "root ADR 0608 I11: each sugar of a wrong form is one G02350" $
        forM_ ["##012##", "##1.2.3##", "##1.##", "##12年", "##17:##", "##17:Tcy##", "##17: tcy##", "##17:1a##"] $ \bad -> do
          a <- run numberSugar ("前" <> bad <> "後\n")
          (bad, length (withCode "G02350" (runDiagnostics a)), length (own (runDiagnostics a))) @?= (bad, 1, 1),
      testCase "root ADR 0608 I12: [emoji: :nosuchname:] is one G02348 at the command" $ do
        let source = "@import functions/emoji.emet { emoji }\n\n[emoji: :nosuchname:]\n"
        a <- run "" source
        map (\d -> (diagCode d, diagSpan d)) (own (runDiagnostics a)) @?= [(DiagnosticCode "G02348", rangeOf a source 0 "[emoji: :nosuchname:]")]
    ]
