{-# LANGUAGE CPP #-}

module BuildSpec (buildTests, allTargetsTests, unwrittenTargetTests, versionTests, producerTests, publicDomainTests, numberSeparatorTests, bulletTests, styleFileTests) where

import Control.Monad (forM_, unless, when)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
#ifdef GOLEM_PLUGINS
import Data.Either (isRight)
#endif
import Data.IORef (newIORef, readIORef)
import Data.List (isPrefixOf, isSuffixOf, sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing, listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (Book (..), HeadingInfo (..))
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.IR (InlineF (..))
import Golem.Driver
#ifdef GOLEM_PLUGINS
import Golem.Driver.New
#endif
import Golem.Driver.Version (golemVersion)
import Golem.Epub (EpubConfig (..), navDocument)
import Golem.Evaluate.Version.Embedded (versionText)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Project (Project (..), ProjectFailure (..))
import Golem.Project.Manifest (Manifest (..), Metadata (..))
import Golem.Project.Style.Types (HeadForm (..), HeadPick (..), RunningContent (..), RunningPart (..), RunningRef (..))
import Golem.Syntax
import Golem.TestSupport.Env (envFlag)
import Golem.TestSupport.Skipped (Skips, countSkipped)
import Golem.Typeset (CodeInfo (..), PartLine (..), PdfLayout (..), instanceIdInputs, producer)
import Golem.Typeset.Flow.Heads (numberedTitleWith, runningHeadLinesWith)
import Support
import System.Directory (copyFile, createDirectoryIfMissing, createFileLink, doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | Replaces the [targets.*] tables of the copied fixture's manifest.
setTargets :: FilePath -> T.Text -> IO ()
setTargets root targets = do
  m <- TIO.readFile (root </> "manifest.toml")
  TIO.writeFile (root </> "manifest.toml") (fst (T.breakOn "[targets." m) <> targets)

versionTests :: TestTree
versionTests =
  testGroup
    "version (docs/adr/0004)"
    [ testCase "the version Golem reports is the content of VERSION" $ do
        v <- T.strip <$> TIO.readFile "../../VERSION"
        golemVersion @?= v,
      testCase "versionText is VERSION byte for byte, and golemVersion is it without the spaces around (docs/adr/0203)" $ do
        -- modules/golem-driver/VERSION links to VERSION at the root
        file <- BS.readFile "VERSION"
        assertBool
          "Golem.Evaluate.Version.Embedded differs from VERSION; run sh scripts/gen-embedded.sh"
          (TE.encodeUtf8 versionText == file)
        golemVersion @?= T.strip (TE.decodeUtf8 file),
      testCase "the PDF instance ID is computed from golem- and the version, last" $ do
        let inputs = instanceIdInputs golemVersion ["input"] ["font program"]
        inputs @?= ["input", "font program", TE.encodeUtf8 ("golem-" <> golemVersion)]
        last inputs @?= TE.encodeUtf8 ("golem-" <> golemVersion)
    ]

producerTests :: TestTree
producerTests =
  testGroup
    "Producer (golem-pdf ADR 0005)"
    [ testCase "the Producer is Golem and the version" $
        producer golemVersion @?= "Golem " <> golemVersion,
      testCase "the version has the form check-version.sh accepts" $ do
        let (core, pre) = T.breakOn "-" golemVersion
            numbers = T.splitOn "." core
            preOk = T.null pre || (T.length pre > 1 && T.all (\c -> isAsciiAlnum c || c == '.' || c == '-') (T.drop 1 pre))
            isAsciiAlnum c = isDigit c || isAsciiLower c || isAsciiUpper c
        assertBool (T.unpack golemVersion) (length numbers == 3 && all (\n -> not (T.null n) && T.all isDigit n) numbers && preOk),
      testCase "the PDF has the Producer in the information dictionary, and in XMP with an output intent" $ do
        plain <- miniPdf fakeProvider True horizontalStyle "x\n" []
        assertBool "Info" (TE.encodeUtf8 ("/Producer (" <> producer golemVersion <> ")") `BS.isInfixOf` plain)
        assertBool "no XMP" (not ("<pdf:Producer>" `BS.isInfixOf` plain))
        x4 <- miniPdf fakeProvider True (horizontalStyle <> "\n[color]\nintent = \"x.icc\"\n") "x\n" [("x.icc", "fake profile")]
        assertBool "Info with an intent" (TE.encodeUtf8 ("/Producer (" <> producer golemVersion <> ")") `BS.isInfixOf` x4)
        assertBool "XMP" (TE.encodeUtf8 ("<pdf:Producer>" <> producer golemVersion <> "</pdf:Producer>") `BS.isInfixOf` x4)
    ]

{- | G05101, a line that starts with a number and a period (root ADR
0647): golem check reports it, golem build does not, and it changes no
output.
-}
numberPeriodTests :: [TestTree]
numberPeriodTests =
  [ testCase "root ADR 0647 I1: golem check reports one G05101 a line that starts with a number and a period, golem build none" $ do
      (checked, _) <- numbered "" (\o -> o {optCheckOnly = True})
      map (\d -> (spanStart (diagSpan d), diagSeverity d)) (g05101 checked) @?= [(0, Notice), (13, Notice)]
      (built, _) <- numbered "" id
      g05101 built @?= [],
    testCase "root ADR 0647 I1: silence-notices and --no-notices hide G05101 from golem check" $ do
      (silenced, _) <- numbered "\n[diagnostics]\nsilence-notices = [\"G05101\"]\n" (\o -> o {optCheckOnly = True})
      g05101 silenced @?= []
      (quiet, _) <- numbered "" (\o -> o {optCheckOnly = True, optNoNotices = True})
      g05101 quiet @?= [],
    testCase "root ADR 0647 I2: the outputs of a source with G05101 are those with the notices off" $ do
      (_, loud) <- numbered "" id
      (_, silenced) <- numbered "" (\o -> o {optNoNotices = True})
      assertBool "outputs written" (length loud >= 2)
      loud @?= silenced
  ]
  where
    g05101 r = [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G05101"]
    -- a chapter of two lines that start with a number and a period, built to PDF and HTML: the result and the outputs
    numbered manifestExtra f = withSystemTempDirectory "golem-0647" $ \tmp -> do
      writeProject tmp (miniManifest <> "\n[targets.html]\n" <> manifestExtra) horizontalStyle "1. 一つめ\n2. 二つめ\n" []
      r <- build (f (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml], optFonts = fakeProvider})
      assertEqual "no errors" [] (filter isError (brDiagnostics r))
      outputs <- mapM (\p -> (drop (length tmp) p,) <$> BS.readFile p) (sort (brWritten r))
      pure (r, outputs)

buildTests :: [TestTree]
buildTests =
  numberPeriodTests
    <> [ golden "text-horizontal-01.txt" "build/text/horizontal/chapters/01.txt",
         golden "text-vertical-01.txt" "build/text/vertical/chapters/01.txt",
         golden "html-01.html" "build/html/chapters/01.html",
         golden "html-front.html" "build/html/front.html",
         golden "html-02.html" "build/html/chapters/02.html",
         golden "html-style.css" "build/html/style.css",
         -- prod drops the proofreading comment of chapters/01.gm (docs/adr/0064)
         goldenIn Prod "prod-text-horizontal-01.txt" "build/text/horizontal/chapters/01.txt",
         goldenIn Prod "prod-text-vertical-01.txt" "build/text/vertical/chapters/01.txt",
         goldenIn Prod "prod-html-01.html" "build/html/chapters/01.html",
         differsInProd "build/text/horizontal/chapters/01.txt",
         differsInProd "build/text/vertical/chapters/01.txt",
         differsInProd "build/html/chapters/01.html",
         sameInProd "build/html/front.html",
         sameInProd "build/html/chapters/02.html",
         testCase "two builds produce identical bytes" $ do
           a <- buildAndRead Dev "build/html/chapters/01.html"
           b <- buildAndRead Dev "build/html/chapters/01.html"
           a @?= b
           c <- buildAndRead Dev "build/text/vertical/chapters/01.txt"
           d <- buildAndRead Dev "build/text/vertical/chapters/01.txt"
           c @?= d,
         testCase "S1 again from the results gives the same book and diagnostics (golem-lsp ADR 0004)" $ do
           e <- evaluateProject Dev fixture >>= either (assertFailure . show . pfDiagnostics) pure
           let (book, s1) = evReassemble e (evResults e)
           s1 @?= evS1Diagnostics e
           fmap bookDocs book @?= fmap bookDocs (evBook e)
           assertBool "a book" (isJust book),
         testCase "prod drops proofreading comments and warns" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
           copyTree fixture tmp
           r <- build (defaultOptions tmp) {optProfile = Prod}
           map diagCode (brDiagnostics r) @?= [DiagnosticCode "G02005"]
           t <- BS.readFile (tmp </> "build/text/horizontal/chapters/01.txt")
           assertBool "no proof comment" (not (BS.isInfixOf "校正" t)),
         testCase "check does not write output" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
           copyTree fixture tmp
           _ <- build (defaultOptions tmp) {optCheckOnly = True}
           exists <- doesDirectoryExist (tmp </> "build")
           exists @?= False,
         testCase "errors stop the pipeline and are sorted" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
           copyTree fixture tmp
           BS.writeFile (tmp </> "chapters/02.gm") "[nope: x] [strong: y\n"
           r <- build (defaultOptions tmp)
           map diagCode (brDiagnostics r) @?= [DiagnosticCode "G01017"]
           exists <- doesDirectoryExist (tmp </> "build")
           exists @?= False
           T.length (T.pack "") @?= 0
       ]

{- | A build that writes no output of a requested target ends with G08136
(root ADR 0620).
-}
unwrittenTargetTests :: TestTree
unwrittenTargetTests =
  testGroup
    "a requested target left unwritten (root ADR 0620)"
    ( [ testCase ("root ADR 0620 I1: --target " <> T.unpack (targetName t) <> " alone writes a file under its folder without G08136") $
          withSystemTempDirectory "golem-0620" $ \tmp -> do
            copyTree fixture tmp
            r <- build (defaultOptions tmp) {optTargets = Just [t]}
            map diagCode (filter isError (brDiagnostics r)) @?= []
            assertBool (show (brWritten r)) (any (isUnder (tmp </> dir)) (brWritten r))
      | (t, dir) <- [(TargetHtml, "build/html"), (TargetEpub, "build/epub"), (TargetText, "build/text"), (TargetMarkdown, "build/markdown")]
      ]
        <> [ testCase "root ADR 0620 I2, I3: one requested target, nothing written and no error give one G08136 at the manifest" $
               map codeAndMessage (unwrittenTargetDiagnostics (targetOutputDir Nothing) at "/p" [TargetPdfScreen] [] [])
                 @?= [(DiagnosticCode "G08136", Error, "頼んだ形式 pdf-screen の出力を書きませんでした")],
             testCase "root ADR 0620 I2, I3: two requested targets with one written give one G08136 for the other" $
               map codeAndMessage (unwrittenTargetDiagnostics (targetOutputDir Nothing) at "/p" [TargetHtml, TargetPdf] ["/p/build/html/a.html"] [warning])
                 @?= [(DiagnosticCode "G08136", Error, "頼んだ形式 pdf の出力を書きませんでした")],
             testCase "root ADR 0620 I2: a file under a subfolder of the folder of the target is written; one under another folder is not" $ do
               unwrittenTargetDiagnostics (targetOutputDir Nothing) at "/p" [TargetText] ["/p/build/text/vertical/a.txt"] [] @?= []
               map diagCode (unwrittenTargetDiagnostics (targetOutputDir Nothing) at "/p" [TargetPdf] ["/p/build/pdf-screen/a.pdf"] []) @?= [DiagnosticCode "G08136"],
             testCase "root ADR 0620 I3: with an error already reported, nothing written gives no G08136" $
               unwrittenTargetDiagnostics (targetOutputDir Nothing) at "/p" [TargetPdf, TargetHtml] [] [diagnostic "G01017" Error at "x"] @?= [],
             testCase "root ADR 0620 I1: all requested targets written give no G08136" $
               unwrittenTargetDiagnostics (targetOutputDir Nothing) at "/p" [TargetPdf, TargetPdfScreen] ["/p/build/pdf/a.pdf", "/p/build/pdf/pages.json", "/p/build/pdf-screen/a.pdf"] [] @?= [],
             testCase "root ADR 0620 I2, I3: a source with an error writes nothing and reports its error without G08136" $
               withSystemTempDirectory "golem-0620" $ \tmp -> do
                 copyTree fixture tmp
                 BS.writeFile (tmp </> "chapters/02.gm") "[nope: x] [strong: y\n"
                 r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
                 map diagCode (brDiagnostics r) @?= [DiagnosticCode "G01017"]
                 brWritten r @?= [],
             testCase "root ADR 0620: --check writes nothing and gives no G08136" $
               withSystemTempDirectory "golem-0620" $ \tmp -> do
                 copyTree fixture tmp
                 r <- build (defaultOptions tmp) {optCheckOnly = True, optTargets = Just [TargetHtml, TargetText]}
                 filter ((== DiagnosticCode "G08136") . diagCode) (brDiagnostics r) @?= []
                 brWritten r @?= []
           ]
    )
  where
    at = mkSpan (FileId 0) 0 0
    warning = diagnostic "G02005" Warning at "x"
    codeAndMessage d = (diagCode d, diagSeverity d, diagMessage d)
    isUnder dir p = (dir <> "/") `isPrefixOf` p

allTargetsTests :: TestTree
allTargetsTests =
  testGroup
    "all targets when none is given (golem-cli ADR 0002)"
    [ testCase "all targets are HTML, EPUB, plain text and PDF, in that order" $
        allTargets @?= [TargetHtml, TargetEpub, TargetText, TargetPdf],
      testCase "all targets are built whatever the manifest declares" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        copyTree fixture tmp
        setTargets tmp "[targets.html]\n"
        r <- build (defaultOptions tmp) {optTargets = Just allTargets}
        -- the fixture has no [page] or fonts, so the PDF fails
        assertBool "PDF error" (any isError (brDiagnostics r))
        doesDirectoryExist (tmp </> "build/pdf") >>= assertBool "no PDF" . not
        mapM_
          (\d -> doesDirectoryExist (tmp </> d) >>= assertBool d)
          ["build/html", "build/epub", "build/text/vertical", "build/text/horizontal"],
      testCase "plain text without [targets.text] makes both variants" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        copyTree fixture tmp
        setTargets tmp "[targets.html]\n"
        _ <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        listDirectory (tmp </> "build/text") >>= (@?= ["horizontal", "vertical"]) . sort,
      testCase "declared variants are kept" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        copyTree fixture tmp
        setTargets tmp "[targets.text]\nvariants = [\"vertical\"]\n"
        _ <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        listDirectory (tmp </> "build/text") >>= (@?= ["vertical"])
    ]

-- | The tests of the fixtures; the books checked only are counted in the skips of the run (docs/adr ADR 0074).
publicDomainTests :: Skips -> TestTree
publicDomainTests skips =
  testGroup
    "public-domain books"
    [ testCase "The Tempest builds horizontally to every target" $ do
        (written, pdf, texts) <- buildBook "tempest"
        assertBool (show written) (all (\ext -> any (ext `isSuffixOf`) written) [".pdf", ".epub", ".html", ".txt"])
        let horizontal = [t | (p, t) <- texts, "horizontal/tempest.txt" `isSuffixOf` p]
        assertBool "verse lines" (any ("Full fathom five thy father lies;\nOf his bones are coral made;" `T.isInfixOf`) horizontal)
        assertBool "horizontal" (not ("/Identity-V" `BS.isInfixOf` pdf))
        qpdfCheck pdf,
      testCase "蟹工船 builds vertically to every target" $ do
        (written, pdf, _) <- buildBook "kanikosen"
        assertBool (show written) (all (\ext -> any (ext `isSuffixOf`) written) [".pdf", ".epub", ".html", ".txt"])
        assertBool "vertical" ("/Identity-V" `BS.isInfixOf` pdf)
        -- 「——漁夫は」: the dashes (CID 722) turned (golem-driver ADR 0015) and scaled along the line (docs/adr ADR 0172)
        content <- BS.concat <$> inflateAll pdf
        assertBool "turned dashes" (any (\d -> dGlyph d == 722 && take 1 (dMatrix d) == ["0"] && drop 2 (dMatrix d) == ["1", "0"]) (drawnGlyphs content))
        qpdfCheck pdf,
      testGroup "ten public-domain books (docs/adr/0026)" (map (pdBookTest skips) pdBooks)
    ]

-- | The books of ../../examples/driver/pd (docs/adr/0026) and whether each is set vertically.
pdBooks :: [(FilePath, Bool)]
pdBooks =
  [ ("merry-wives", False),
    ("frogs", False),
    ("snark", False),
    ("elements-of-style", False),
    ("nightmare-abbey", False),
    ("koya-hijiri", True),
    ("ichiaku-no-suna", True),
    ("haru-to-shura", True),
    ("taira-no-masakado", True),
    ("ushiyama-hotel", True)
  ]

{- | A book of ../../examples/driver/pd is checked without errors. With GOLEM_PD_BOOKS=1
(docs/adr ADR 0074: 1 only), it is built to every target too, which takes most of a minute for the
ten (docs/adr/0026). The books do not commit their fonts; the fonts of
蟹工船 and The Tempest are copied in, as scripts/fixtures/copy-fonts.sh does.
-}
pdBookTest :: Skips -> (FilePath, Bool) -> TestTree
pdBookTest skips (name, vertical) = testCase name $ withSystemTempDirectory "golem-pd" $ \tmp -> do
  let src = "../../examples/driver/pd" </> name
  entries <- listDirectory src
  forM_ entries $ \e -> do
    isDir <- doesDirectoryExist (src </> e)
    unless isDir (copyFile (src </> e) (tmp </> e))
  let (fonts, font) =
        if vertical
          then ("../../samples/kanikosen/fonts", "NotoSerifJP-Regular.otf")
          else ("../../samples/tempest/fonts", "SourceSerifVariable-Roman.ttf")
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile (fonts </> font) (tmp </> "fonts" </> font)
  full <- envFlag "GOLEM_PD_BOOKS"
  unless full (countSkipped skips "books checked only: GOLEM_PD_BOOKS is not 1 (GOLEM_PD_BOOKS=1 builds them to every target)")
  r <- build (defaultOptions tmp) {optCheckOnly = not full}
  assertEqual "no errors" [] [(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d]
  when full $ do
    let written = brWritten r
    assertBool (show written) (all (\ext -> any (ext `isSuffixOf`) written) [".pdf", ".epub", ".html", ".txt"])
    pdf <- case filter (".pdf" `isSuffixOf`) written of
      [p] -> BS.readFile p
      other -> assertFailure (show other)
    assertBool "the writing mode" (vertical == ("/Identity-V" `BS.isInfixOf` pdf))
    qpdfCheck pdf

-- | The fixture with style.toml replaced and extra files written (golem-project ADR 0004).
withStyleProject :: BS.ByteString -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withStyleProject style files act = withSystemTempDirectory "golem-files" $ \tmp -> do
  copyTree fixture tmp
  -- HTML and EPUB embed the fonts, so that they look for the files (golem-project ADR 0004, docs/adr/0423)
  embedFonts tmp
  BS.writeFile (tmp </> "style.toml") style
  writeFiles tmp files
  act tmp

-- | The fixture whose body font is missing.
missingStyle :: BS.ByteString
missingStyle = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/missing.otf\"\n"

codeSeverities :: BuildResult -> [(DiagnosticCode, Severity)]
codeSeverities r = [(diagCode d, diagSeverity d) | d <- brDiagnostics r]

styleFileTests :: [TestTree]
styleFileTests =
  [ testCase "a missing font does not stop the evaluation: the book is assembled with no diagnostics" $ withStyleProject missingStyle [] $ \tmp -> do
      e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
      (isJust (evBook e), map diagCode (evDiagnostics e)) @?= (True, []),
    testCase "HTML, EPUB and plain text are written without the missing font, with one G03010 warning" $ withStyleProject missingStyle [] $ \tmp -> do
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub, TargetText]}
      codeSeverities r @?= [(DiagnosticCode "G03010", Warning)]
      assertBool "message" (any (T.isInfixOf "fonts/missing.otf" . diagMessage) (brDiagnostics r))
      mapM_ (\d -> doesDirectoryExist (tmp </> d) >>= assertBool d) ["build/html", "build/text/horizontal"]
      css <- TIO.readFile (tmp </> "build/html/style.css")
      assertBool "no @font-face" (not ("@font-face" `T.isInfixOf` css))
      doesDirectoryExist (tmp </> "build/html/fonts") >>= assertBool "no fonts directory" . not
      epub <- BS.readFile (tmp </> "build/epub/book.epub")
      assertBool "no fonts in the EPUB" (not ("OEBPS/fonts/" `BS.isInfixOf` epub)),
    testCase "the PDF stops with G08002 on style.toml before the fonts are loaded" $ withStyleProject missingStyle [] $ \tmp -> do
      calls <- newIORef (0 :: Int)
      r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = countingFonts calls}
      codeSeverities r @?= [(DiagnosticCode "G08002", Error), (DiagnosticCode "G08008", Notice)]
      e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
      map (spanFile . diagSpan) (brDiagnostics r) @?= replicate 2 (evStyleFile e)
      doesDirectoryExist (tmp </> "build/pdf") >>= assertBool "no PDF" . not
      readIORef calls >>= (@?= 0),
    testCase "plain text does not look at the files" $ withStyleProject missingStyle [] $ \tmp -> do
      r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
      codeSeverities r @?= [],
    testCase "prod makes G03010 an error and writes no HTML" $ withStyleProject missingStyle [] $ \tmp -> do
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optProfile = Prod}
      [s | (DiagnosticCode "G03010", s) <- codeSeverities r] @?= [Error]
      doesDirectoryExist (tmp </> "build/html") >>= assertBool "no HTML" . not,
    testCase "the PDF does not report roles it does not use; HTML leaves only the missing face out" $ do
      -- with the license document of the body font, which HTML copies with it (root ADR 0433)
      let style = horizontalStyle <> fakeBody <> "ja-license = \"fonts/OFL.txt\"\n\n[fonts.mono]\nlatin = \"fonts/missing.otf\"\n"
      withStyleProject style (("fonts/OFL.txt", "OFL") : fakeFontFiles) $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        -- the fixture has code and no [fonts.code]: G08008 (golem-driver ADR 0017)
        filter ((/= DiagnosticCode "G08008") . fst) (codeSeverities r) @?= []
        h <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        codeSeverities h @?= [(DiagnosticCode "G03010", Warning)]
        css <- TIO.readFile (tmp </> "build/html/style.css")
        assertBool "body face" ("font-family: \"golem-body-ja\"; src" `T.isInfixOf` css)
        assertBool "no mono face" (not ("font-family: \"golem-mono-latin\"; src" `T.isInfixOf` css)),
    testCase "a missing ICC profile is G08006 for the PDF and nothing for HTML" $ do
      let style = horizontalStyle <> fakeBody <> "ja-license = \"fonts/OFL.txt\"\n\n[color]\nintent = \"icc/none.icc\"\n"
      withStyleProject style (("fonts/OFL.txt", "OFL") : fakeFontFiles) $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        codeSeverities r @?= [(DiagnosticCode "G08006", Error), (DiagnosticCode "G08008", Notice)]
        doesDirectoryExist (tmp </> "build/pdf") >>= assertBool "no PDF" . not
        h <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        codeSeverities h @?= [],
    testCase "check reports the files of every target and writes nothing" $ withStyleProject missingStyle [] $ \tmp -> do
      r <- build (defaultOptions tmp) {optTargets = Just allTargets, optCheckOnly = True}
      codeSeverities r @?= [(DiagnosticCode "G03010", Warning), (DiagnosticCode "G08002", Error), (DiagnosticCode "G08008", Notice)]
      doesDirectoryExist (tmp </> "build") >>= assertBool "no build" . not,
    testCase "one path named by two roles is reported once per role and script, and once across HTML and EPUB (root ADR 0718)" $ do
      let style = missingStyle <> "\n[fonts.mono]\nlatin = \"fonts/missing.otf\"\n"
      withStyleProject style [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        codeSeverities r @?= [(DiagnosticCode "G03010", Warning), (DiagnosticCode "G03010", Warning)],
    testCase "root_adr0718_i1_facts: missing fonts report G08002 or G03010 per font with path, role, script, and the value position" $ do
      let styleJa = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/missing-ja.otf\"\n"
      withStyleProject styleJa [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08002"] of
          [d] -> do
            lookup "path" (diagFacts d) @?= Just (FactText "fonts/missing-ja.otf")
            lookup "role" (diagFacts d) @?= Just (FactText "body")
            lookup "script" (diagFacts d) @?= Just (FactText "ja")
            lookup "instance" (diagFacts d) @?= Nothing
            lookup "version" (diagFacts d) @?= Nothing
            lookup "sha256" (diagFacts d) @?= Nothing
            let styleText = TE.decodeUtf8 styleJa
                off = T.length (fst (T.breakOn "\"fonts/missing-ja.otf\"" styleText))
            spanStart (diagSpan d) @?= off
          ds -> assertFailure ("expected 1 G08002, got " <> show ds)
      let styleBoth = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/a.otf\"\nlatin = \"fonts/b.otf\"\n"
      withStyleProject styleBoth [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        let g8 = [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08002"]
        length g8 @?= 2
        map (lookup "script" . diagFacts) g8 @?= [Just (FactText "ja"), Just (FactText "latin")]
      let styleLatin = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/missing-latin.otf\"\n"
      withStyleProject styleLatin [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G03010"] of
          [d] -> do
            lookup "script" (diagFacts d) @?= Just (FactText "latin")
            lookup "role" (diagFacts d) @?= Just (FactText "body")
            lookup "path" (diagFacts d) @?= Just (FactText "fonts/missing-latin.otf")
          ds -> assertFailure ("expected 1 G03010, got " <> show ds),
    testCase "root_adr0718_i2_pin: pinned version, sha256, and instance appear in missing-font facts, and wrong bytes fail with G08021" $ do
      let fakeSha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
          pinStyle =
            horizontalStyle
              <> "\n[fonts.body]\n"
              <> "ja = \"fonts/pin.otf\"\n"
              <> "ja-license = \"fonts/LICENSE\"\n"
              <> "instance = \"Regular\"\n"
              <> "ja-version = \"v2.001\"\n"
              <> "ja-sha256 = \""
              <> TE.encodeUtf8 fakeSha
              <> "\"\n"
      withStyleProject pinStyle [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08002"] of
          [d] -> do
            let fs = diagFacts d
            lookup "instance" fs @?= Just (FactText "Regular")
            lookup "version" fs @?= Just (FactText "v2.001")
            lookup "sha256" fs @?= Just (FactText fakeSha)
          ds -> assertFailure ("expected 1 G08002, got " <> show ds)
      withStyleProject pinStyle [("fonts/pin.otf", "wrong"), ("fonts/LICENSE", "license")] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        assertBool "G08021 on mismatch" (DiagnosticCode "G08021" `elem` map diagCode (filter isError (brDiagnostics r)))
      withStyleProject pinStyle [("fonts/pin.otf", "abc"), ("fonts/LICENSE", "license")] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        filter (\d -> isError d && diagCode d /= DiagnosticCode "G08003") (brDiagnostics r) @?= [],
    testCase "root_adr0718_i3_pdf: a pinned font of other bytes stops the PDF with one G08021, and the pinned bytes do not" $ do
      font <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      let pinned digest = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/pin.otf\"\nja-sha256 = \"" <> digest <> "\"\n"
          right = pinned "cd978d919f1c6015f2b61530ece710215762bc39ba54e0b977005582c9b86a1d"
          wrong = pinned (BS.replicate 64 48)
          files = [("fonts/pin.otf", font)]
      (errs, pdf) <- buildMini fakeProvider False right "text\n" files
      errs @?= []
      assertBool "the PDF of the pinned bytes" (isJust pdf)
      (wrongErrs, wrongPdf) <- buildMini fakeProvider False wrong "text\n" files
      wrongErrs @?= [DiagnosticCode "G08021"]
      assertBool "no PDF of other bytes" (isNothing wrongPdf)
      -- the PDF for the screen and the check report it too, once
      forM_ [(Just [TargetPdfScreen], False), (Just [TargetPdf, TargetPdfScreen], False), (Just [TargetPdf], True)] $ \(targets, checkOnly) ->
        withStyleProject wrong files $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = targets, optCheckOnly = checkOnly, optFonts = fakeProvider}
          assertEqual (show targets) 1 (length [d | d <- brDiagnostics r, isError d, diagCode d == DiagnosticCode "G08021"])
          assertEqual (show targets) [] (filter (".pdf" `isSuffixOf`) (brWritten r)),
    testCase "root_adr0718_i4_strings: every fact on G03010 and G08002 is a string" $ do
      let style =
            horizontalStyle
              <> "\n[fonts.body]\n"
              <> "ja = \"fonts/missing.otf\"\n"
              <> "instance = \"Medium\"\n"
              <> "ja-version = \"1.0\"\n"
              <> "ja-sha256 = \"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\"\n"
          isStringFact (_, FactText _) = True
          isStringFact _ = False
      withStyleProject style [] $ \tmp -> do
        rPdf <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        let g8 = [d | d <- brDiagnostics rPdf, diagCode d == DiagnosticCode "G08002"]
        assertBool "non-empty G08002" (not (null g8))
        forM_ g8 $ \d -> assertBool (show (diagFacts d)) (all isStringFact (diagFacts d))
        rHtml <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        let g3 = [d | d <- brDiagnostics rHtml, diagCode d == DiagnosticCode "G03010"]
        assertBool "non-empty G03010" (not (null g3))
        forM_ g3 $ \d -> assertBool (show (diagFacts d)) (all isStringFact (diagFacts d))
  ]
    <> outsideFileTests
    <> unicodeFontFileTests
    <> newTemplateTests

unicodeFontFileTests :: [TestTree]
unicodeFontFileTests =
  [ testCase "root ADR 0549 A3: missing alternate fonts only stop PDF targets and their checks" $
      withStyleProject (styleWith "fonts/missing.otf") files $ \tmp -> do
        forM_ [(t, check) | t <- [TargetPdf, TargetPdfScreen], check <- [False, True]] $ \(t, check) -> do
          r <- build (defaultOptions tmp) {optTargets = Just [t], optCheckOnly = check, optFonts = fakeProvider}
          codeSeverities r @?= [(DiagnosticCode "G08002", Error), (DiagnosticCode "G08008", Notice)]
          brWritten r @?= []
        web <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub, TargetText], optFonts = fakeProvider}
        codeSeverities web @?= []
        writeFiles tmp [("fonts/missing.otf", "unused web font")]
        present <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
        codeSeverities present @?= []
        doesFileExist (tmp </> "build/html/fonts/missing.otf") >>= assertBool "the alternate font is not copied" . not,
    testCase "root ADR 0549 A3: alternate fonts outside the project are rejected for every target" $ do
      withStyleProject (styleWith "../outside.otf") files $ \tmp -> do
        forM_ (TargetPdfScreen : allTargets) $ \t ->
          build (defaultOptions tmp) {optTargets = Just [t], optFonts = fakeProvider} >>= assertOutside "../outside.otf"
        build (defaultOptions tmp) {optTargets = Just allTargets, optCheckOnly = True, optFonts = fakeProvider} >>= assertOutside "../outside.otf"
      withSystemTempDirectory "golem-unicode-outside" $ \outside -> do
        BS.writeFile (outside </> "outside.otf") "fake font"
        withStyleProject (styleWith "fonts/link.otf") files $ \tmp -> do
          createFileLink (outside </> "outside.otf") (tmp </> "fonts/link.otf")
          forM_ (TargetPdfScreen : allTargets) $ \t ->
            build (defaultOptions tmp) {optTargets = Just [t], optFonts = fakeProvider} >>= assertOutside "fonts/link.otf",
    testCase "root ADR 0549 A3: the unused role's missing alternate is not required by PDF" $
      withStyleProject (horizontalStyle <> fakeBody <> "\n[fonts.unused]\nunicode-fonts = [{match = ['emoji'], font = 'fonts/missing.otf'}]\n") fakeFontFiles $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        filter isError (brDiagnostics r) @?= []
  ]
  where
    styleWith path =
      horizontalStyle
        <> fakeBody
        <> "ja-license = 'fonts/OFL.txt'\n"
        <> "unicode-fonts = [{match = ['emoji'], font = '"
        <> path
        <> "'}]\n"
    files = ("fonts/OFL.txt", "OFL") : fakeFontFiles

{- | A path of style.toml outside the project is one G03279 error for that
path, for every target and profile, with neither G03010 nor G08002 (root ADR 0421 I2).
-}
assertOutside :: FilePath -> BuildResult -> Assertion
assertOutside path r = do
  let codes = map diagCode (brDiagnostics r)
      hits = [diagSeverity d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G03279", T.pack path `T.isInfixOf` diagMessage d]
  assertEqual (show (brDiagnostics r)) [Error] hits
  assertBool (show codes) (all (`notElem` codes) [DiagnosticCode "G03010", DiagnosticCode "G08002", DiagnosticCode "G08006"])
  assertEqual "nothing written" [] (brWritten r)

-- | style.toml with its body font at that path.
outsideFontStyle :: T.Text -> BS.ByteString
outsideFontStyle path = horizontalStyle <> TE.encodeUtf8 ("\n[fonts.body]\nja = \"" <> path <> "\"\n")

outsideFileTests :: [TestTree]
outsideFileTests =
  [ testCase ("root ADR 0421 I2: a font at ../fonts/a.otf is one G03279 error for " <> show t <> " in " <> show p) $
      withStyleProject (outsideFontStyle "../fonts/a.otf") [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [t], optProfile = p, optFonts = fakeProvider}
        assertOutside "../fonts/a.otf" r
  | t <- allTargets,
    p <- [Dev, Prod]
  ]
    <> [ testCase "root ADR 0421 I2: a font outside the project is reported once when every target is built" $
           withStyleProject (outsideFontStyle "../fonts/a.otf") [] $ \tmp -> do
             r <- build (defaultOptions tmp) {optTargets = Just allTargets, optFonts = fakeProvider}
             assertOutside "../fonts/a.otf" r,
         testCase "root ADR 0421 I2: golem check reports a font outside the project once, as G03279" $
           withStyleProject (outsideFontStyle "../fonts/a.otf") [] $ \tmp -> do
             r <- build (defaultOptions tmp) {optTargets = Just allTargets, optCheckOnly = True, optFonts = fakeProvider}
             assertOutside "../fonts/a.otf" r,
         testCase "root ADR 0421 I2: a symbolic link to a font outside the project is G03279 for every target" $
           withSystemTempDirectory "golem-outside" $ \outside -> do
             BS.writeFile (outside </> "a.otf") "fake"
             withStyleProject (outsideFontStyle "fonts/link.otf") [] $ \tmp -> do
               createDirectoryIfMissing True (tmp </> "fonts")
               createFileLink (outside </> "a.otf") (tmp </> "fonts/link.otf")
               forM_ [(t, p) | t <- allTargets, p <- [Dev, Prod]] $ \(t, p) -> do
                 r <- build (defaultOptions tmp) {optTargets = Just [t], optProfile = p, optFonts = fakeProvider}
                 assertOutside "fonts/link.otf" r,
         testCase "root ADR 0421 I2: an absolute font path is G03279 for every target" $
           withSystemTempDirectory "golem-outside" $ \outside -> do
             BS.writeFile (outside </> "a.otf") "fake"
             withStyleProject (outsideFontStyle (T.pack (outside </> "a.otf"))) [] $ \tmp ->
               forM_ [(t, p) | t <- allTargets, p <- [Dev, Prod]] $ \(t, p) -> do
                 r <- build (defaultOptions tmp) {optTargets = Just [t], optProfile = p, optFonts = fakeProvider}
                 assertOutside (outside </> "a.otf") r,
         testCase "root ADR 0421 I2: an output intent outside the project is G03279 for every target" $
           withStyleProject (horizontalStyle <> fakeBody <> "\n[color]\nintent = \"../icc/a.icc\"\n") fakeFontFiles $ \tmp ->
             forM_ [(t, p) | t <- allTargets, p <- [Dev, Prod]] $ \(t, p) -> do
               r <- build (defaultOptions tmp) {optTargets = Just [t], optProfile = p, optFonts = fakeProvider}
               assertOutside "../icc/a.icc" r
       ]

-- | The manifest of the one-chapter project in another language.
langManifest :: T.Text -> BS.ByteString
langManifest lang = replaceIn "language = \"ja\"" ("language = \"" <> lang <> "\"") miniManifest

-- | A style with the number format of chapters and of figures.
numberStyle :: T.Text -> BS.ByteString
numberStyle format = horizontalStyle <> TE.encodeUtf8 ("\n[headings.1]\nnumber = \"" <> format <> "\"\n\n[figures]\nnumber = \"図{chapter}-{n}\"\n")

{- | Builds the one-chapter project of the language to HTML; the chapter
page and the table of contents page.
-}
sepHtml :: T.Text -> T.Text -> T.Text -> IO (T.Text, T.Text)
sepHtml lang format = sepHtmlStyle lang (numberStyle format)

-- | 'sepHtml' with a style.toml.
sepHtmlStyle :: T.Text -> BS.ByteString -> T.Text -> IO (T.Text, T.Text)
sepHtmlStyle lang style source = withSystemTempDirectory "golem-sep" $ \tmp -> do
  img <- tinyImage
  BS.writeFile (tmp </> "manifest.toml") (langManifest lang <> "\n[targets.html]\n")
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  writeFiles tmp img
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  (,) <$> TIO.readFile (tmp </> "build/html/a.html") <*> TIO.readFile (tmp </> "build/html/index.html")

-- | The EPUB navigation document of the one-chapter project of the language.
sepNav :: T.Text -> T.Text -> T.Text -> IO T.Text
sepNav lang format source = withSystemTempDirectory "golem-sep" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (langManifest lang <> "\n[targets.epub]\n")
  BS.writeFile (tmp </> "style.toml") (numberStyle format)
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
  book <- maybe (assertFailure "no book") pure (evBook e)
  let md = manifestMetadata (projectManifest (evProject e))
      cfg = EpubConfig (mdId md) (mdTitle md) Nothing (mdLanguage md) (mdDate md) Nothing [] [] False []
  pure (navDocument cfg (projectFiles (evProject e)) book)

-- | Builds the one-chapter project of the language with a style.toml to a target; the file it writes.
bulletOutput :: T.Text -> BS.ByteString -> Target -> FilePath -> IO T.Text
bulletOutput lang style target file = withSystemTempDirectory "golem-bullet" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (langManifest lang <> "\n[targets.html]\n\n[targets.text]\n")
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "a.gm") "- one\n- two\n"
  r <- build (defaultOptions tmp) {optTargets = Just [target]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  TIO.readFile (tmp </> file)

-- | The default bullet by the output (golem-driver ADR 0044).
bulletTests :: [TestTree]
bulletTests =
  [ testCase "plain text: the bullet is ・ without bullets, in a Japanese and an English book" $
      forM_ ["ja", "en"] $ \lang -> do
        t <- bulletOutput lang horizontalStyle TargetText "build/text/horizontal/a.txt"
        assertBool (T.unpack t) ("・one" `T.isPrefixOf` t)
        t' <- bulletOutput lang (horizontalStyle <> "\n[lists]\nbullets = [\"-\"]\n") TargetText "build/text/horizontal/a.txt"
        assertBool (T.unpack t') ("- one" `T.isPrefixOf` t'),
    testCase "HTML: [lists] without bullets writes •, in a Japanese and an English book" $
      forM_ ["ja", "en"] $ \lang -> do
        css <- bulletOutput lang (horizontalStyle <> "\n[lists]\nnumbers = [\"{n}.\"]\n") TargetHtml "build/html/style.css"
        assertBool (T.unpack css) ("@counter-style golem-ul-1 { system: cyclic; symbols: \"•\"; " `T.isInfixOf` css),
    testCase "HTML: bullets = [\"・\"] alone is written" $ do
      css <- bulletOutput "ja" (horizontalStyle <> TE.encodeUtf8 "\n[lists]\nbullets = [\"・\"]\n") TargetHtml "build/html/style.css"
      assertBool (T.unpack css) ("@counter-style golem-ul-1 { system: cyclic; symbols: \"・\"; " `T.isInfixOf` css),
    testCase "HTML: no [lists], no @counter-style" $ do
      css <- bulletOutput "en" horizontalStyle TargetHtml "build/html/style.css"
      assertBool (T.unpack css) (not ("@counter-style" `T.isInfixOf` css))
  ]

numberSeparatorTests :: [TestTree]
numberSeparatorTests =
  [ testCase "HTML: an ideographic space after the number of a heading and of a caption in a Japanese book" $ do
      (page, _) <- sepHtml "ja" "第{n:kanji}章" "# 原稿の記法\n\n@figure images/tiny.jpg alt=\"t\"\n  キャプション。\n"
      assertBool (T.unpack page) ("<span class=\"number\">第一章</span>\x3000原稿の記法</h1>" `T.isInfixOf` page)
      assertBool (T.unpack page) ("<figcaption style=\"text-align: center\"><span class=\"para\"><span class=\"number\">図1-1</span>\x3000キャプション。</span></figcaption>" `T.isInfixOf` page),
    testCase "HTML: a space in an English book" $ do
      (page, _) <- sepHtml "en" "{n}" "# Introduction\n"
      assertBool (T.unpack page) ("<span class=\"number\">1</span> Introduction</h1>" `T.isInfixOf` page),
    testCase "HTML: @toc and the table of contents page" $ do
      (ja, jaIndex) <- sepHtml "ja" "第{n:kanji}章" "@toc\n\n# 原稿\n"
      assertBool (T.unpack ja) (">第一章\x3000原稿</a>" `T.isInfixOf` ja)
      assertBool (T.unpack jaIndex) (">第一章\x3000原稿</a>" `T.isInfixOf` jaIndex)
      (en, enIndex) <- sepHtml "en" "{n}" "@toc\n\n# Introduction\n"
      assertBool (T.unpack en) (">1 Introduction</a>" `T.isInfixOf` en)
      assertBool (T.unpack enIndex) (">1 Introduction</a>" `T.isInfixOf` enIndex),
    testCase "EPUB: the navigation document" $ do
      ja <- sepNav "ja" "第{n:kanji}章" "# 原稿\n"
      assertBool (T.unpack ja) (">第一章\x3000原稿</a>" `T.isInfixOf` ja)
      en <- sepNav "en" "{n}" "# Introduction\n"
      assertBool (T.unpack en) (">1 Introduction</a>" `T.isInfixOf` en),
    testCase "HTML: no separator on @nonumber" $ do
      (page, _) <- sepHtml "ja" "第{n:kanji}章" "@nonumber\n# まえがき\n"
      assertBool (T.unpack page) ("\">まえがき</h1>" `T.isInfixOf` page),
    testCase "HTML and PDF: nothing more after a number format that ends with a space (root ADR 0495 I3)" $ do
      (page, _) <- sepHtml "en" "Chapter {n}: " "# Introduction\n"
      assertBool (T.unpack page) ("<span class=\"number\">Chapter 1: </span>Introduction</h1>" `T.isInfixOf` page)
      rendered (numberedTitleWith Nothing "en" sp0 (Just "Chapter 1: ") [Text sp0 "Introduction"] [Text sp0 "Introduction"]) @?= "Chapter 1: Introduction",
    testCase "PDF: the title of a heading unit (root ADR 0495 I3)" $ do
      rendered (numberedTitleWith Nothing "en" sp0 (Just "1") [Text sp0 "Introduction"] [Text sp0 "Introduction"]) @?= "1 Introduction"
      rendered (numberedTitleWith Nothing "ja" sp0 (Just "第一章") [Text sp0 "海"] [Text sp0 "海"]) @?= "第一章\x3000海"
      rendered (numberedTitleWith Nothing "en" sp0 Nothing [Text sp0 "Preface"] [Text sp0 "Preface"]) @?= "Preface",
    testCase "PDF: the running head heading.1.numbered (root ADR 0495 I3)" $ do
      headText (runningHeadLinesWith False (const (Nothing, Nothing)) (Map.fromList [("title", "T"), ("language", "en")]) Map.empty Map.empty (RunningLines ([PartRef (RefHeading 1 HeadNumbered PickFirst) False] :| [])) Map.empty [HeadingInfo 1 (Just [Just 1]) (Just "1") [Text sp0 "Introduction"] "Introduction" (FileId 0)]) @?= Just "1 Introduction"
      headText (runningHeadLinesWith False (const (Nothing, Nothing)) (Map.fromList [("title", "T"), ("language", "en")]) Map.empty Map.empty (RunningLines ([PartRef (RefHeading 1 HeadNumbered PickFirst) False] :| [])) Map.empty [HeadingInfo 1 (Just [Just 1]) (Just "Chapter 1: ") [Text sp0 "Introduction"] "Introduction" (FileId 0)]) @?= Just "Chapter 1: Introduction",
    testCase "PDF: an English book has no ideographic space after the number" $ do
      let style =
            BS.concat
              [ replaceIn "lines = 30\n" "lines = 6\n" horizontalStyle,
                "\n[headings.1]\nnumber = \"{n}\"\n\n",
                "[masters.body]\nrunning-head = { position = \"top-outside\", content = \"heading.1.numbered\" }\n"
              ]
      (heads, pl) <- layoutHeads (langManifest "en") style [("a.gm", "# Introduction\n\n" <> T.replicate (12 * 11) "あ" <> "\n")]
      Map.lookup 2 heads @?= Just ["1 Introduction"]
      assertBool (show (lineTexts pl)) (not (any (T.isInfixOf "\x3000") (lineTexts pl))),
    testCase "HTML: the listing number and the caption of a code block by the language (golem-driver ADR 0042)" $ do
      let source = "@caption Settings\n```\nx\n```\n"
      (en, _) <- sepHtmlStyle "en" (horizontalStyle <> "\n[code]\nnumber = \"L{n}\"\n") source
      assertBool (T.unpack en) ("<figcaption><span class=\"para\">L1 Settings</span></figcaption>" `T.isInfixOf` en)
      assertBool (T.unpack en) (not ("\x3000" `T.isInfixOf` en))
      (ja, _) <- sepHtmlStyle "ja" (horizontalStyle <> "\n[code]\nnumber = \"L{n}\"\n") source
      assertBool (T.unpack ja) ("<figcaption><span class=\"para\">L1\x3000Settings</span></figcaption>" `T.isInfixOf` ja)
      (spaced, _) <- sepHtmlStyle "en" (horizontalStyle <> "\n[code]\nnumber = \"Listing {n}: \"\n") source
      assertBool (T.unpack spaced) ("<figcaption><span class=\"para\">Listing 1: Settings</span></figcaption>" `T.isInfixOf` spaced),
    testCase "PDF: the listing number and the caption of a code block by the language (golem-driver ADR 0042)" $ do
      let caption lang number = do
            (_, pl) <- layoutHeads (langManifest lang) (horizontal30 ("\n[code]\nnumber = \"" <> number <> "\"\n")) [("a.gm", "@caption Settings\n```\na\n```\n")]
            case Map.elems (plCodes pl) of
              -- the boxes, and the glues as spaces: the space of a separator is a glue
              (ci : _) -> pure (T.strip (T.concat [item it | l <- take 1 (ciCaption ci), it <- lineItems (ptLine l)]), T.concat [bcText c | l <- ciCaption ci, Box _ c <- lineItems (ptLine l)])
              [] -> assertFailure "no code"
          item = \case
            Box _ c -> bcText c
            Glue {} -> " "
            Penalty {} -> ""
      (en, enBoxes) <- caption "en" "L{n}"
      en @?= "L1 Settings"
      assertBool (show enBoxes) (not ("\x3000" `T.isInfixOf` enBoxes))
      (_, jaBoxes) <- caption "ja" "L{n}"
      jaBoxes @?= "L1\x3000Settings"
      (spaced, _) <- caption "en" "Listing {n}: "
      spaced @?= "Listing 1: Settings"
  ]
  where
    sp0 = mkSpan (FileId 0) 0 0
    headText = fmap (foldMap inlineText) . listToMaybe

-- | The template of golem new, only with the plugins, as the library (docs/adr ADR 0300).
newTemplateTests :: [TestTree]
#ifdef GOLEM_PLUGINS
newTemplateTests =
  [ testCase ("a project made without fonts builds every target but the PDF, root ADR 0495 I3 (" <> tag <> ")") $ withSystemTempDirectory "golem-new" $ \tmp -> do
           let dir = tmp </> "book"
           createProject dir (templateFilesFor False lang uuid0) Nothing >>= assertBool "written" . isRight
           r <- build (defaultOptions dir) {optTargets = Just allTargets}
           -- HTML and EPUB name generic families and do not look for the fonts (docs/adr/0423)
           codeSeverities r @?= [(DiagnosticCode "G08002", Error)]
           mapM_ (\d -> doesDirectoryExist (dir </> d) >>= assertBool d) ["build/html", "build/epub", "build/text"]
           doesDirectoryExist (dir </> "build/pdf") >>= assertBool "no PDF" . not
       | (lang, tag) <- [(Japanese, "ja"), (English, "en")]
       ]
#else
newTemplateTests = []
#endif
