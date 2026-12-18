module Main (main) where

import AliasCycleSpec (aliasCycleTests)
import BookSpec (bookTests)
import CompileSpec (compileTests)
import Control.Monad (when)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import DiagnosticSplitSpec (diagnosticSplitTests)
import EmbedSpec (embedTests)
import ExportSpec (exportTests)
import FmtSpec (fmtTests)
import GmFigureSpec (gmFigureTests, gmPathTests)
import Golem.Doc.IR qualified as D
import Golem.Emet (Result (..))
import Golem.Emet.IR qualified as IR
import Golem.Eval.Value (Value (VSymbol))
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Watchdog (watchTests)
import HostSpec (bundledErrorTests, hostTests)
import IdeSpec (ideTests)
import ImportSpec (importTests)
import InheritSpec (inheritTests)
import LanguageSpec (languageTests)
import LintSpec (lintTests)
import RecipesSpec (recipesTests)
import RequirementSpec (requirementTests)
import SettingSpec (settingTests)
import SpanSpec (spanTests)
import SpreadSpec (spreadTests)
import Support qualified as S
import System.Directory (doesFileExist)
import System.Environment (getExecutablePath, lookupEnv, setEnv)
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.Info (os)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Runners (NumThreads (..))

-- | An item of a key alone, a helper of the tests (root ADR 0495).
citeItem :: Text -> D.CiteItem r
citeItem k = D.CiteItem k Nothing [] []

{- | The tests run one at a time, under the watchdog (docs/adr ADR 0207).

On aarch64, GHC's threaded runtime (9.10.3 to 9.14.1, GHC issue #28001)
rarely stops every Haskell thread or applies a null closure when tests
that parse .emet run at the same time in one process. The outermost
'localOption' overrides @-j@, so tasty runs one test at a time. The
binary keeps @-threaded@ and @-N@, so the test that evaluates in
parallel still runs on several cores. A test that runs for more than 300
seconds, or a process that does not end 300 seconds after its last test,
aborts with the name of the test (docs/adr ADR 0117). The restriction
works around a GHC bug and is not a property of Golem: an ADR lifts it
once a GHC that fixes #28001 is in use.
-}
main :: IO ()
main = do
  ensurePegHsEnv
  enterPackageDirectory
  defaultMain
    (watchTests 300 (localOption (NumThreads 1) (testGroup "golem-emet" (platformEmbedTests <> [tests]))))

ensurePegHsEnv :: IO ()
ensurePegHsEnv = do
  existing <- lookupEnv "PEG_HS"
  when (isNothing existing) $ do
    exe <- getExecutablePath
    case findDistDir exe of
      Nothing -> pure ()
      Just distDir -> do
        let planPath = distDir </> "cache" </> "plan.json"
        hasPlan <- doesFileExist planPath
        when hasPlan $ do
          planText <- TIO.readFile planPath
          let exeSuffix = if os == "mingw32" then "peg-hs.exe" else "peg-hs"
          case extractPegHsBin exeSuffix planText of
            Nothing -> pure ()
            Just binPath -> do
              ok <- doesFileExist binPath
              when ok (setEnv "PEG_HS" binPath)
  where
    findDistDir p
      | takeFileName p == "dist-newstyle" = Just p
      | takeDirectory p == p = Nothing
      | otherwise = findDistDir (takeDirectory p)

    extractPegHsBin suffix = go
      where
        needle = "\"bin-file\":\""
        go rest = case T.breakOn needle rest of
          (_, restAfter)
            | T.null restAfter -> Nothing
            | otherwise ->
                let afterKey = T.drop (T.length needle) restAfter
                    (val, tailText) = T.breakOn "\"" afterKey
                 in if suffix `T.isSuffixOf` val
                      then Just (T.unpack val)
                      else go tailText

platformEmbedTests :: [TestTree]
platformEmbedTests = [embedTests, compileTests, recipesTests]

tests :: TestTree
tests =
  testGroup
    "core"
    [ testCase "root ADR 0470: Emet identity retains citation forms, locators and affixes" $ do
        let sp = S.callSpan
            year = D.CiteYearItem "a" (Just (D.Locator D.LocatorChapter (D.LocNumber 3))) [D.Text sp "<see>& "] [D.Text sp "!"]
            input = [D.Cite sp [year, citeItem "b"]]
            (encoded, carried) = IR.runEnc (IR.encodeInlines input)
        result <- S.call "import Golem.Inline\nidentity :: Inlines -> Inlines\nidentity xs = xs\n" "identity" [encoded] >>= S.ok
        IR.decodeInlines carried sp result @?= Right input,
      testCase "root ADR 0470: Emet can construct the explicit year citation form" $ do
        result <- S.call "import Golem.Inline\nmake :: Inlines\nmake = [Inline.Cite [Inline.CiteYearItem \"a\" Nothing [] []]]\n" "make" [] >>= S.ok
        IR.decodeInlines IR.emptyCarried S.callSpan result @?= Right [D.Cite S.callSpan [D.CiteYearItem "a" Nothing [] []]],
      testCase "root ADR 0583 I2, I3: Symbol terms preserve the attached list-cons separator" $ do
        let src = "identity :: Symbol -> Symbol\nidentity s = s\nexample :: (Symbol, Symbol, List Nat, Nat)\nexample = (identity (:accent), identity (:\"accent\"), add 1 [2], True ? 4 : 5)\nadd :: Nat -> List Nat -> List Nat\nadd xs rest = xs :rest\n"
        result <- S.call src "example" [] >>= S.ok
        result @?= RTuple [RPrim (VSymbol "accent"), RPrim (VSymbol "accent"), RList [S.nat 1, S.nat 2], S.nat 4],
      testCase "root ADR 0583 I2, I3: Layout constructors convert only their old String names at the call boundary" $ do
        let src = "import Golem.Layout\nmake :: String -> (Layout.Fill, Layout.Fill, Layout.Stroke)\nmake name = (Layout.SolidFill name, Layout.GradientFill (:accent), Layout.Stroke (:\"線\") 1)\n"
        result <- S.call src "make" [S.str "accent"] >>= S.ok
        result @?= RTuple [RCon "SolidFill" [RPrim (VSymbol "accent")], RCon "GradientFill" [RPrim (VSymbol "accent")], RCon "Stroke" [RPrim (VSymbol "線"), S.nat 1]]
        assertBool "Symbol is not ordinary text" (not (null (S.codes "bad :: String\nbad = :accent\n"))),
      testCase "root ADR 0582 I1, I2, I3, root ADR 0587 I5: Emet identity preserves font controls and their source spans" $ do
        let sp = S.callSpan
            at n = mkSpan (FileId 1) n (n + 1)
            glyph = D.VariationGlyph sp '葛' '\xE0100' (Just "木")
            cid = D.DirectCid sp (at 1, 1234) (at 2, "body") (at 3, "Adobe-Japan1") "葛"
            axes = D.FontAxes sp (Just (at 4, "Semibold")) [(at 5, "wght", 652)] [glyph, cid]
            input = [D.OpenTypeFeatures sp [(at 6, "salt=2"), (at 7, "-liga")] (Just "A") [axes]]
            (encoded, carried) = IR.runEnc (IR.encodeInlines input)
        result <- S.call "import Golem.Inline\nidentity :: Inlines -> Inlines\nidentity xs = xs\n" "identity" [encoded] >>= S.ok
        IR.decodeInlines carried sp result @?= Right input,
      testCase "root ADR 0479 I4: Emet identity preserves both TCY contents" $ do
        let sp = mkSpan (FileId 1) 0 1
            input = [D.Tcy sp (D.TcyLiteral "001"), D.Tcy sp (D.TcyNumber (1 % 3))]
            (encoded, carried) = IR.runEnc (IR.encodeInlines input)
        IR.decodeInlines carried sp encoded @?= Right input,
      testCase "root ADR 0479 I4: an actual Emet identity keeps both TCY contents" $ do
        let sp = S.callSpan
            input = [D.Tcy sp (D.TcyLiteral "001"), D.Tcy sp (D.TcyNumber (1 % 3))]
            (encoded, carried) = IR.runEnc (IR.encodeInlines input)
        result <- S.call "import Golem.Inline\nidentity :: Inlines -> Inlines\nidentity xs = xs\n" "identity" [encoded] >>= S.ok
        IR.decodeInlines carried sp result @?= Right input,
      testCase "root ADR 0479 I3, I4: Emet constructs literal and normalized numeric TCY" $ do
        result <- S.call "import Golem.Inline\nmake :: Inlines\nmake = [Inline.Tcy (Inline.TcyLiteral \"001\"), Inline.Tcy (Inline.TcyNumber (1 / 10))]\n" "make" [] >>= S.ok
        IR.decodeInlines IR.emptyCarried S.callSpan result @?= Right [D.Tcy S.callSpan (D.TcyLiteral "001"), D.Tcy S.callSpan (D.TcyNumber (1 % 10))],
      testCase "root ADR 0479 I3: Emet Number TateChuYoko is rejected" $ do
        result <- S.call "import Golem.Inline\nmake :: Inlines\nmake = [Inline.Number 12 (Just Inline.TateChuYoko)]\n" "make" [] >>= S.ok
        case IR.decodeInlines IR.emptyCarried S.callSpan result of
          Left _ -> pure ()
          Right nodes -> assertFailure (show nodes),
      testCase "root ADR 0700 I2: Emet identity preserves math and theorem nodes" $ do
        let sp = S.callSpan
            rowSp1 = mkSpan (FileId 1) 10 20
            rowSp2 = mkSpan (FileId 1) 21 30
            expr = D.MathScript (D.MathAtom "x") Nothing (Just (D.MathAtom "2"))
            inlineMath = D.MathInline sp "x^2" expr
            mathBlk =
              D.Block
                sp
                (Just "eq:align")
                Nothing
                ( D.MathBlock
                    ( D.MathBlockBody
                        "a &= b \\\\\n  &= c"
                        "align"
                        [ D.MathRow rowSp1 "a &= b" [D.MathAtom "a", D.MathAtom "b"] True (Just "(1)") (Just "eq:first"),
                          D.MathRow rowSp2 "  &= c" [D.MathSeq [], D.MathAtom "c"] False Nothing Nothing
                        ]
                    )
                )
            thmBlk =
              D.Block
                sp
                (Just "thm:1")
                (Just "ja")
                ( D.TheoremBlock
                    (D.StyleRef "theorem" (Map.singleton "indent" (D.StyleWord "0")))
                    (D.TheoremHead "定理" Nothing True)
                    [inlineMath]
                )
            input = [D.Block sp Nothing Nothing (D.Paragraph Nothing [inlineMath]), mathBlk, thmBlk]
            (encoded, carried) = IR.runEnc (IR.encodeBlocks input)
        result <- S.call "import Golem.Block\nidentity :: Blocks -> Blocks\nidentity xs = xs\n" "identity" [encoded] >>= S.ok
        IR.decodeBlocks carried sp result @?= Right input,
      testCase "root ADR 0700 I3: Emet rejects empty math rows and empty math cells" $ do
        emptyRows <- S.call "import Golem.Block\nmake :: Blocks\nmake = [Block.MathBlock \"x\" \"equation\" []]\n" "make" [] >>= S.ok
        case IR.decodeBlocks IR.emptyCarried S.callSpan emptyRows of
          Left _ -> pure ()
          Right bs -> assertFailure (show bs)
        emptyCells <- S.call "import Golem.Block\nmake :: Blocks\nmake = [Block.MathBlock \"x\" \"equation\" [Block.MathRow { source = \"x\", cells = [], numbered = True, tag = Nothing, label = Nothing }]]\n" "make" [] >>= S.ok
        case IR.decodeBlocks IR.emptyCarried S.callSpan emptyCells of
          Left _ -> pure ()
          Right bs -> assertFailure (show bs),
      languageTests,
      diagnosticSplitTests,
      aliasCycleTests,
      requirementTests,
      settingTests,
      spanTests,
      spreadTests,
      bookTests,
      inheritTests,
      hostTests,
      bundledErrorTests,
      exportTests,
      lintTests,
      importTests,
      fmtTests,
      gmFigureTests,
      gmPathTests,
      ideTests,
      testCase "root ADR 0526: an Emet identity keeps the name of the table style of a table, which the type of a table does not have" $ do
        let sp = S.callSpan
            table = (D.plainTable [D.AlignDefault] [[D.Text sp "a"]] [[[D.Text sp "1"]]]) {D.tableStyleName = Just "grid"}
            input = [D.Block sp Nothing Nothing (D.TableBlock table)]
            (encoded, carried) = IR.runEnc (IR.encodeBlocks input)
        result <- S.call "import Golem.Block\nidentity :: Blocks -> Blocks\nidentity xs = xs\n" "identity" [encoded] >>= S.ok
        IR.decodeBlocks carried sp result @?= Right input,
      testCase "root ADR 0695 I1: keep an input table's rule row" $ do
        let sp = S.callSpan
            table = D.plainTable [D.AlignDefault] [[]] [[[]]]
            kept = table {D.tableStyleName = Just "grid", D.tableRuleRow = True}
            input = map (D.Block sp Nothing Nothing . D.TableBlock) [kept, table]
            (encoded, carried) = IR.runEnc (IR.encodeBlocks input)
        result <- S.call "import Golem.Block\nidentity :: Blocks -> Blocks\nidentity xs = xs\n" "identity" [encoded] >>= S.ok
        IR.decodeFilterBlocks carried sp sp result @?= Right input,
      testCase "root ADR 0695 I2: a new Emet table has no source rule row" $ do
        let sp = S.callSpan
            table = D.plainTable [D.AlignDefault] [[]] [[[]]]
            old = D.Block sp Nothing Nothing (D.TableBlock table {D.tableStyleName = Just "grid", D.tableRuleRow = True})
            (encoded, carried) = IR.runEnc (IR.encodeBlocks [old])
            expected = [D.Block sp Nothing Nothing (D.TableBlock table)]
        result <- S.call "import Golem.Block\nmake :: Blocks -> Blocks\nmake _ = [Block.TableBlock (Block.Table [Block.AlignDefault] [] Nothing False Nothing [[]] [[[]]])]\n" "make" [encoded] >>= S.ok
        IR.decodeFilterBlocks carried sp sp result @?= Right expected,
      testCase "root ADR 0379 I1: Emet identity preserves both readings and formatting" $ do
        let sp = mkSpan (FileId 1) 0 1
            opts = D.defaultRubyOptions {D.roSide = D.RubyAfter, D.roSize = Just (D.RubySizeRelative (3 / 4))}
            seg = D.RubyAnnotation [D.Text sp "漢"] "かん" (Just "Kan") opts
            input = [D.Ruby sp () seg, D.Ruby sp () (D.RubyAnnotation [D.Text sp "字"] "じ" Nothing D.defaultRubyOptions)]
            (encoded, carried) = IR.runEnc (IR.encodeInlines input)
        IR.decodeInlines carried sp encoded @?= Right input
    ]
