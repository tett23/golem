{- | Diagnostic sites that a build through 'build' never reaches, because
the driver reports the same problem earlier (golem-driver ADR 0016):
the fonts and the output intent when the PDF is rendered by itself, and
the blocks of the labels where G07021 points.
-}
module DiagnosticSitesSpec (diagnosticSiteTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..))
import Golem.Driver
import Golem.Driver.Version (golemVersion)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..), styleFileId)
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Golem.Typeset (PdfInput (..), labelSpans, renderPdfOutputsWithDiagnostics)
import Golem.Typeset.FontProvider (golemFontProvider)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | Evaluates a one-chapter project with the fake body font and hands over the parts the PDF needs.
withMiniEvaluated :: BS.ByteString -> T.Text -> (FilePath -> Evaluated -> IO a) -> IO a
withMiniEvaluated style source k = withSystemTempDirectory "golem-sites" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") miniManifest
  writeStyleWithFont tmp style
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  ev <- evaluateProject Dev tmp
  either (assertFailure . show . pfDiagnostics) (k tmp) ev

-- | The PDF input the driver passes for an evaluated project.
inputOf :: FilePath -> Evaluated -> IO PdfInput
inputOf tmp e = case evBook e of
  Just book -> pure (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e))
  Nothing -> assertFailure (show (evDiagnostics e))

-- | The text of the source that a span covers.
spanText :: T.Text -> SrcSpan -> T.Text
spanText source sp = TE.decodeUtf8 (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 source)))

diagnosticSiteTests :: TestTree
diagnosticSiteTests =
  testGroup
    "diagnostic sites behind the driver's own checks (golem-driver ADR 0016)"
    [ testCase "G08002: the font provider by itself reports a missing font file once, at the top of the given file" $
        withSystemTempDirectory "golem-sites" $ \tmp -> do
          style <- either (assertFailure . show) pure (parseStyle (FileId 0) "[fonts.body]\nja = \"fonts/none.otf\"\nlatin = \"fonts/none.otf\"\n")
          r <- loadFonts golemFontProvider (diskFiles tmp) (FileId 7) style []
          either (map (\d -> (diagCode d, diagSpan d, diagMessage d))) (const []) r
            @?= [(DiagnosticCode "G08002", mkSpan (FileId 7) 0 0, "フォントのファイルがありません: fonts/none.otf")],
      testCase "root ADR 0421 I2: the font provider by itself reports a font outside the project as G03279, not G08002" $
        withSystemTempDirectory "golem-sites" $ \tmp -> do
          style <- either (assertFailure . show) pure (parseStyle (FileId 0) "[fonts.body]\nja = \"../a.otf\"\n")
          r <- loadFonts golemFontProvider (diskFiles tmp) (FileId 7) style []
          either (map (\d -> (diagCode d, diagSpan d, diagMessage d))) (const []) r
            @?= [(DiagnosticCode "G03279", mkSpan (FileId 7) 0 0, "プロジェクトルートの外を指しています: ../a.otf")],
      testCase "G08019: the font provider by itself rejects a CFF2 font (golem-font ADR 0003)" $
        withSystemTempDirectory "golem-sites" $ \tmp -> do
          BS.readFile "../golem-font/test/fonts/SourceSerif4Variable-Roman.otf" >>= BS.writeFile (tmp </> "v.otf")
          style <- either (assertFailure . show) pure (parseStyle (FileId 0) "[fonts.body]\nlatin = \"v.otf\"\n")
          r <- loadFonts golemFontProvider (diskFiles tmp) (FileId 7) style []
          either (map (\d -> (diagCode d, diagSpan d))) (const []) r @?= [(DiagnosticCode "G08019", mkSpan (FileId 7) 0 0)],
      testCase "G08006, root ADR 0495 I3: rendering a PDF whose output intent is missing stops at the top of style.toml" $
        withMiniEvaluated (horizontalStyle <> "\n[color]\nintent = \"icc/none.icc\"\n") "本文。\n" $ \tmp e -> do
          inp <- inputOf tmp e
          r <- renderPdfOutputsWithDiagnostics True Nothing [] golemVersion fakeProvider inp
          either (map (\d -> (diagCode d, diagSpan d, diagMessage d))) (const []) r
            @?= [(DiagnosticCode "G08006", mkSpan (styleFileId (evProject e)) 0 0, "出力インテントの ICC プロファイルがありません: icc/none.icc")],
      testCase "root ADR 0518 I1, I3: missing frame and separator names are reported once with or without an evaluation error" $
        forM_ [("missing", "missing"), ("\"missing\"", "\"missing\"")] $ \(frame, separator) ->
          forM_ ["\n\nText [= unknown].\n", ""] $ \extra -> do
            let frameLine = "@frame " <> frame
                separatorLine = "@separator " <> separator
                source = frameLine <> "\n  Quote.\n\n" <> separatorLine <> "\n" <> extra
                location written = T.length (fst (T.breakOn written source))
            withMiniEvaluated horizontalStyle source $ \_ evaluated -> do
              let diagnostics = evDiagnostics evaluated
              whenEvaluationError extra diagnostics
              irNameSites diagnostics @?= [(DiagnosticCode "G03289", location frameLine), (DiagnosticCode "G04105", location separatorLine)]
              irNameSites (concatMap erDiagnostics (Map.elems (evResults evaluated)))
                @?= irNameSites diagnostics
              irNameSites (evS1Diagnostics evaluated) @?= [],
      testCase "root ADR 0518 I1: malformed calls do not hide the written frame or separator name"
        $ forM_
          [ ("@frame missing \"not-a-variable\"\n", "G02255", "G03289"),
            ("@separator missing extra\n", "G02158", "G04105")
          ]
        $ \(source, shapeCode, nameCode) ->
          withMiniEvaluated horizontalStyle source $ \_ evaluated -> do
            let diagnostics = evDiagnostics evaluated
            assertBool (show diagnostics) (DiagnosticCode shapeCode `elem` map diagCode diagnostics)
            irNameSites diagnostics @?= [(DiagnosticCode nameCode, 0)],
      testCase "root ADR 0518 I2, I3: reassembly retains missing names at other IR sites and deduplicates by code and site" $
        withMiniEvaluated horizontalStyle "Body.\n" $ \_ evaluated -> do
          let recheck result =
                let Document fid _ = erDocument result
                    frame span' name = Block span' Nothing Nothing (FrameBlock name [])
                    separator span' name = Block span' Nothing Nothing (Separator name)
                    frameSite = mkSpan fid 1 2
                    separatorSite = mkSpan fid 2 3
                    producedFrame = mkSpan fid 3 4
                    producedSeparator = mkSpan fid 4 5
                 in result
                      { erDocument = Document fid [frame frameSite "same-frame", separator separatorSite "same-separator", frame producedFrame "generated-frame", separator producedSeparator "generated-separator", separator frameSite "another-code-at-frame-site"],
                        erDiagnostics =
                          [ diagnostic "G03289" Error frameSite "a different message for the same frame site",
                            diagnostic "G04105" Error separatorSite "a different message for the same separator site"
                          ]
                      }
              (_, diagnostics) = evAssembleWith evaluated (evProject evaluated) (Map.map recheck (evResults evaluated))
          irNameSites diagnostics @?= [(DiagnosticCode "G03289", 3), (DiagnosticCode "G04105", 1), (DiagnosticCode "G04105", 4)],
      testCase "root ADR 0518 I2, I3: a literal failure still allows an Emet-generated separator diagnosis" $
        withSystemTempDirectory "golem-sites" $ \tmp -> do
          let source = "@import names.emet * as names\n\n@separator missing\n\n@names.make\n"
              location written = T.length (fst (T.breakOn written source))
              function = "import Golem.Block\npub block make :: Blocks\nmake = Block.separator \"generated-style\"\n"
          writeProject tmp miniManifest horizontalStyle source [("names.emet", function)]
          evaluated <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
          irNameSites (evDiagnostics evaluated)
            @?= [(DiagnosticCode "G04105", location "@separator"), (DiagnosticCode "G04105", location "@names.make")]
          irNameSites (evS1Diagnostics evaluated) @?= [(DiagnosticCode "G04105", location "@names.make")],
      testCase "root ADR 0518 I2: the built-in default separator still resolves without a style declaration" $
        withMiniEvaluated horizontalStyle "First.\n\n@separator default\n\nSecond.\n" $ \_ evaluated -> do
          irNameSites (evDiagnostics evaluated) @?= []
          case evBook evaluated of
            Just _ -> pure ()
            Nothing -> assertFailure (show (evDiagnostics evaluated)),
      testCase "G07021 points at the block a label is attached to" $ do
        let source = "最初の段落。\n\n@label second\n二番目の段落。\n\n@label third\n三番目の段落。\n"
        withMiniEvaluated horizontalStyle source $ \_ e -> do
          book <- maybe (assertFailure (show (evDiagnostics e))) pure (evBook e)
          Map.map (spanText source) (labelSpans book)
            @?= Map.fromList [("second", "二番目の段落。\n"), ("third", "三番目の段落。\n")]
    ]

irNameSites :: [Diagnostic] -> [(DiagnosticCode, Int)]
irNameSites ds =
  sort [(code, spanStart (diagSpan d)) | d <- ds, let code = diagCode d, code `elem` map DiagnosticCode ["G03289", "G04105"]]

whenEvaluationError :: T.Text -> [Diagnostic] -> Assertion
whenEvaluationError extra diagnostics =
  if T.null extra
    then pure ()
    else assertBool (show diagnostics) (DiagnosticCode "G02002" `elem` map diagCode diagnostics)
