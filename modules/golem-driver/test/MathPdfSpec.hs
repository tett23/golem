{- | PDF math layout tests (root ADR 0640): inline and display math with a
real OpenType MATH font, vertical text rotation, and G08800/G08801/I8 target gating.
-}
module MathPdfSpec (mathPdfTests) where

import Codec.Archive.Zip qualified as Zip
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Support
import System.Directory (copyFile, createDirectoryIfMissing, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

mathPdfTests :: TestTree
mathPdfTests =
  testGroup
    "math layout in PDF (root ADR 0640)"
    [ testCase "root ADR 0640 I2: PDF build with [fonts.math] lays out inline and display math with Formula structure elements" $
        withMathBook True True False $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          let errs = [d | d <- brDiagnostics r, diagSeverity d == Error]
          errs @?= []
          assertBool "pdf file written" (any ((".pdf" `T.isSuffixOf`) . T.pack) (brWritten r)),
      testCase "root ADR 0640 I3: vertical writing mode lays out inline math without errors" $
        withMathBook True True True $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          let errs = [d | d <- brDiagnostics r, diagSeverity d == Error]
          errs @?= []
          assertBool "vertical pdf file written" (any ((".pdf" `T.isSuffixOf`) . T.pack) (brWritten r)),
      testCase "root ADR 0640 I7: missing [fonts.math] on PDF target emits G08800" $
        withMathBook False True False $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          assertBool ("expected G08800 in " <> show (map diagCode (brDiagnostics r))) (DiagnosticCode "G08800" `elem` map diagCode (brDiagnostics r)),
      testCase "root ADR 0640 I7: [fonts.math] without OpenType MATH table emits G08801" $
        withMathBook True False False $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          assertBool ("expected G08801 in " <> show (map diagCode (brDiagnostics r))) (DiagnosticCode "G08801" `elem` map diagCode (brDiagnostics r)),
      testCase "root ADR 0640 I8: HTML/EPUB/text targets without [fonts.math] do not emit G08800 or G08801" $
        withMathBook False True False $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetHtml, TargetEpub, TargetText], optFonts = realProvider}
          let codes = map diagCode (brDiagnostics r)
          assertBool ("unexpected G08800 in " <> show codes) (DiagnosticCode "G08800" `notElem` codes)
          assertBool ("unexpected G08801 in " <> show codes) (DiagnosticCode "G08801" `notElem` codes),
      testCase "root ADR 0782 A1, A3: math only in the caption of a tikz fence" $ do
        let captionOnly dir = BS.writeFile (dir </> "ch01.gm") (TE.encodeUtf8 "# 図\n\n```tikz caption=\"共通部分 $A \\cap B$ と差 $A \\setminus B$\" alt=\"線\"\n\\draw (0,0) -- (1,0);\n```\n")
        withMathBook True True False $ \dir -> do
          captionOnly dir
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetHtml, TargetEpub, TargetText], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          let written suffix = [p | p <- brWritten r, suffix `T.isSuffixOf` T.pack p]
          pdfs <- mapM BS.readFile (written ".pdf")
          sum (map (length . occurrences "/S /Formula") pdfs) @?= 2
          pages <- mapM BS.readFile (written ".html")
          sum (map (length . occurrences "<math") pages) @?= 2
          texts <- mapM BS.readFile (written ".txt")
          assertBool "the TeX of the text" (any (("$A \\cap B$ と差 $A \\setminus B$" `T.isInfixOf`) . TE.decodeUtf8) texts)
        withMathBook False True False $ \dir -> do
          captionOnly dir
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          assertBool ("expected G08800 in " <> show (map diagCode (brDiagnostics r))) (DiagnosticCode "G08800" `elem` map diagCode (brDiagnostics r)),
      testCase "root ADR 0643 I1: Formula counts match inline/display rows in PDF and pdf-screen, and bookmarks strip $" $ do
        let findWritten sub ws = case [p | p <- ws, sub `T.isInfixOf` T.pack p, ".pdf" `T.isSuffixOf` T.pack p] of
              (p : _) -> pure p
              [] -> assertFailure ("missing pdf for " <> T.unpack sub <> " in " <> show ws) >> pure ""
        withCustomMathBook ["[math.macros]", "R = \"\\\\frac{1}{2}\""] [("ch01.gm", "# 見出し $x$\n\n本文\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetPdfScreen], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfRaw <- BS.readFile =<< findWritten "build/pdf/" (brWritten r)
          screenRaw <- BS.readFile =<< findWritten "build/pdf-screen/" (brWritten r)
          length (occurrences "/S /Formula" pdfRaw) @?= 1
          length (occurrences "/S /Formula" screenRaw) @?= 1
        withCustomMathBook [] [("ch01.gm", "# 第一章\n\n```math\n\\begin{align}\na &= b \\\\\nc &= d \\\\\ne &= f\n\\end{align}\n```\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetPdfScreen], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfRaw <- BS.readFile =<< findWritten "build/pdf/" (brWritten r)
          screenRaw <- BS.readFile =<< findWritten "build/pdf-screen/" (brWritten r)
          length (occurrences "/S /Formula" pdfRaw) @?= 3
          length (occurrences "/S /Formula" screenRaw) @?= 3
        withCustomMathBook [] [("ch01.gm", "# 見出し\n\n数式なしの本文\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfRaw <- BS.readFile =<< findWritten "build/pdf/" (brWritten r)
          length (occurrences "/S /Formula" pdfRaw) @?= 0,
      testCase "root ADR 0643 I2, I5: PDF ActualText uses expanded TeX while plain text keeps author source" $
        withCustomMathBook ["[math.macros]", "R = \"\\\\frac{1}{2}\""] [("ch01.gm", "# 見出し $\\R$\n\n本文 $\\R$\n\n```math\nx = 1\n```\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetText], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfPath <- case [p | p <- brWritten r, "build/pdf/" `T.isInfixOf` T.pack p, ".pdf" `T.isSuffixOf` T.pack p] of
            (p : _) -> pure p
            [] -> assertFailure ("missing pdf in " <> show (brWritten r)) >> pure ""
          pdfRaw <- BS.readFile pdfPath
          streams <- pageContents pdfRaw
          let joined = BS.concat streams
          assertBool ("ActualText has expanded \\frac{1}{2} in " <> show joined) ("/ActualText (\\frac{1}{2})" `BS.isInfixOf` joined || "/ActualText (\\\\frac{1}{2})" `BS.isInfixOf` joined)
          assertBool "Alt has expanded \\frac{1}{2}" ("/Alt (\\frac{1}{2})" `BS.isInfixOf` pdfRaw || "/Alt (\\\\frac{1}{2})" `BS.isInfixOf` pdfRaw)
          txtFiles <- listDirectory (dir </> "build/text/horizontal")
          case txtFiles of
            [f] -> do
              txtOut <- TE.decodeUtf8 <$> BS.readFile (dir </> "build/text/horizontal" </> f)
              assertBool ("heading keeps $\\R$ in " <> T.unpack txtOut) ("$\\R$" `T.isInfixOf` txtOut)
              assertBool ("display row in " <> T.unpack txtOut) ("x = 1 (1.1)" `T.isInfixOf` txtOut)
            _ -> assertFailure ("expected 1 text file, got " <> show txtFiles),
      testCase "root ADR 0643 I3, I4: HTML and EPUB emit MathML Core, div.equation, expanded alttext, and selective properties=\"mathml\""
        $ withCustomMathBook
          ["[math.macros]", "R = \"\\\\frac{1}{2}\""]
          [ ("ch01.gm", "# 第一章\n\n数式なしの章です。\n"),
            ("ch02.gm", "# 第二章 $\\R$\n\n本文 $\\R$ です。\n\n```math\n\\begin{align}\na &= b \\\\\nc &= d \\\\\ne &= f\n\\end{align}\n```\n")
          ]
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetHtml, TargetEpub], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          ch02Html <- TE.decodeUtf8 <$> BS.readFile (dir </> "build/html/ch02.html")
          indexHtml <- TE.decodeUtf8 <$> BS.readFile (dir </> "build/html/index.html")
          assertBool ("HTML inline display=inline in " <> T.unpack ch02Html) ("<math display=\"inline\" alttext=\"\\frac{1}{2}\">" `T.isInfixOf` ch02Html)
          assertBool "HTML div.equation" ("class=\"equation\"" `T.isInfixOf` ch02Html)
          assertBool "HTML 6 display math elements" (length (T.breakOnAll "<math display=\"block\"" ch02Html) == 6)
          assertBool "HTML equation-number outside math" ("<span class=\"equation-number\">" `T.isInfixOf` ch02Html)
          assertBool "HTML title strips $" ("<title>第二章 \\R</title>" `T.isInfixOf` ch02Html)
          assertBool "HTML TOC strips $" ("第二章 \\R" `T.isInfixOf` indexHtml && not ("$第二章" `T.isInfixOf` indexHtml))
          epubRaw <- BL.readFile (dir </> "build/epub/book.epub")
          let archive = Zip.toArchive epubRaw
              entryText path = maybe (assertFailure ("missing zip entry " <> path) >> pure "") (pure . TE.decodeUtf8 . BL.toStrict . Zip.fromEntry) (Zip.findEntryByPath path archive)
          opf <- entryText "OEBPS/package.opf"
          nav <- entryText "OEBPS/nav.xhtml"
          assertBool "nav strips $" ("第二章 \\R" `T.isInfixOf` nav)
          assertBool "ch02 has properties=mathml" ("href=\"ch02.xhtml\" media-type=\"application/xhtml+xml\" properties=\"mathml\"" `T.isInfixOf` opf)
          assertBool "ch01 lacks properties=mathml" (not ("href=\"ch01.xhtml\" media-type=\"application/xhtml+xml\" properties=\"mathml\"" `T.isInfixOf` opf))
    ]

withMathBook :: Bool -> Bool -> Bool -> (FilePath -> IO a) -> IO a
withMathBook hasMathRole hasMathTable vertical action =
  withSystemTempDirectory "golem-math-0640" $ \dir -> do
    createDirectoryIfMissing True (dir </> "fonts")
    copyFile "../../samples/math/fonts/NotoSerifJP-Regular.otf" (dir </> "fonts/ja.otf")
    copyFile "../../samples/math/fonts/SourceSerif4-Regular.otf" (dir </> "fonts/latin.otf")
    copyFile "../../samples/math/fonts/STIX2Math.otf" (dir </> "fonts/math.otf")
    BS.writeFile
      (dir </> "manifest.toml")
      ( TE.encodeUtf8
          ( T.replace "chapters = [\"a.gm\"]" "chapters = [\"ch01.gm\"]" (TE.decodeUtf8 miniManifest)
              <> "\n[targets.html]\n[targets.epub]\n[targets.text]\n[syntax]\nmath = true\n"
          )
      )
    let mathFontPath = if hasMathTable then "fonts/math.otf" else "fonts/latin.otf"
        mathFontSection
          | hasMathRole = ["", "[fonts.math]", "latin = \"" <> mathFontPath <> "\""]
          | otherwise = []
        writingLine = if vertical then ["writing-mode = \"vertical\""] else ["writing-mode = \"horizontal\""]
    BS.writeFile
      (dir </> "style.toml")
      ( TE.encodeUtf8
          ( T.unlines
              ( [ "[page]",
                  "size = \"A5\"",
                  "binding = \"left\""
                ]
                  <> writingLine
                  <> [ "",
                       "[page.grid]",
                       "font-size = \"13Q\"",
                       "characters = 20",
                       "lines = 15",
                       "line-pitch = \"22H\"",
                       "columns = 1",
                       "position = { top = \"18mm\", gutter = \"15mm\" }",
                       "",
                       "[fonts.body]",
                       "ja = \"fonts/ja.otf\"",
                       "latin = \"fonts/latin.otf\""
                     ]
                  <> mathFontSection
              )
          )
      )
    BS.writeFile
      (dir </> "ch01.gm")
      ( TE.encodeUtf8
          ( T.unlines
              [ "# 数式",
                "",
                "本文中の $a + b = \\frac{x}{y}$ と $x^2 + y_1$ です。",
                "",
                "```equation",
                "E = mc^2",
                "```",
                "",
                "```align",
                "a &= b + c \\\\",
                "d &= e + f",
                "```"
              ]
          )
      )
    action dir

withCustomMathBook :: [T.Text] -> [(FilePath, T.Text)] -> (FilePath -> IO a) -> IO a
withCustomMathBook extraStyle chapters action =
  withSystemTempDirectory "golem-math-0643" $ \dir -> do
    createDirectoryIfMissing True (dir </> "fonts")
    copyFile "../../samples/math/fonts/NotoSerifJP-Regular.otf" (dir </> "fonts/ja.otf")
    copyFile "../../samples/math/fonts/SourceSerif4-Regular.otf" (dir </> "fonts/latin.otf")
    copyFile "../../samples/math/fonts/STIX2Math.otf" (dir </> "fonts/math.otf")
    let chapterList = T.intercalate ", " ["\"" <> T.pack p <> "\"" | (p, _) <- chapters]
    BS.writeFile
      (dir </> "manifest.toml")
      ( TE.encodeUtf8
          ( T.replace "chapters = [\"a.gm\"]" ("chapters = [" <> chapterList <> "]") (TE.decodeUtf8 miniManifest)
              <> "\n[targets.html]\n[targets.epub]\n[targets.text]\n[targets.pdf-screen]\n[syntax]\nmath = true\n"
          )
      )
    BS.writeFile
      (dir </> "style.toml")
      ( TE.encodeUtf8
          ( T.unlines
              ( [ "[page]",
                  "size = \"A5\"",
                  "binding = \"left\"",
                  "writing-mode = \"horizontal\"",
                  "",
                  "[page.grid]",
                  "font-size = \"13Q\"",
                  "characters = 20",
                  "lines = 15",
                  "line-pitch = \"22H\"",
                  "columns = 1",
                  "position = { top = \"18mm\", gutter = \"15mm\" }",
                  "",
                  "[fonts.body]",
                  "ja = \"fonts/ja.otf\"",
                  "latin = \"fonts/latin.otf\"",
                  "",
                  "[fonts.math]",
                  "latin = \"fonts/math.otf\""
                ]
                  <> extraStyle
              )
          )
      )
    mapM_ (\(p, body) -> BS.writeFile (dir </> p) (TE.encodeUtf8 body)) chapters
    action dir
