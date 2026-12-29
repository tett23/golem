{- | PDF math layout tests (root ADR 0640): inline and display math with a
real OpenType MATH font, vertical text rotation, and G08800/G08801/I8 target gating.
-}
module MathPdfSpec (mathPdfTests, withCustomMathBook) where

import Codec.Archive.Zip qualified as Zip
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (intercalate, sort)
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Support
import System.Directory (copyFile, createDirectoryIfMissing, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

mathPdfTests :: TestTree
mathPdfTests =
  testGroup
    "math layout in PDF (root ADR 0640)"
    [ testCase "root ADR 0828 I1: pdftotext reads an inline formula once between its text" $
        withCustomMathBook ["[math.macros]", "R = \"\\\\frac{1}{2}\""] [("ch01.gm", "# 第一章\n\n前[math: \\R]後。\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetPdfScreen], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          tool <- pdftotextTool
          forM_ tool $ \pdftotext -> forM_ [p | p <- brWritten r, ".pdf" `T.isSuffixOf` T.pack p] $ \path -> do
            (exit, out, err) <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", path, dir </> "extracted.txt"] ""
            assertEqual (out <> err) ExitSuccess exit
            extracted <- TE.decodeUtf8 <$> BS.readFile (dir </> "extracted.txt")
            let (_, afterBefore) = T.breakOn "前" extracted
                (_, afterFormula) = T.breakOn "\\frac{1}{2}" afterBefore
            assertBool (T.unpack extracted) ("後" `T.isInfixOf` afterFormula)
            T.count "\\frac{1}{2}" extracted @?= 1,
      testCase "root ADR 0640 I2: PDF build with [fonts.math] lays out inline and display math with Formula structure elements" $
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
        let captionOnly dir = BS.writeFile (dir </> "ch01.gm") (TE.encodeUtf8 "# 図\n\n@math\n```tikz caption=\"共通部分 [math: A \\cap B] と差 [math: A \\setminus B]\" alt=\"線\"\n\\draw (0,0) -- (1,0);\n```\n")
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
        withCustomMathBook ["[math.macros]", "R = \"\\\\frac{1}{2}\""] [("ch01.gm", "# 見出し [math: x]\n\n本文\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetPdfScreen], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfRaw <- BS.readFile =<< findWritten "build/pdf/" (brWritten r)
          screenRaw <- BS.readFile =<< findWritten "build/pdf-screen/" (brWritten r)
          length (occurrences "/S /Formula" pdfRaw) @?= 1
          length (occurrences "/S /Formula" screenRaw) @?= 1
        withCustomMathBook [] [("ch01.gm", "# 第一章\n\n@math\n```math\n\\begin{align}\na &= b \\\\\nc &= d \\\\\ne &= f\n\\end{align}\n```\n")] $ \dir -> do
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
        withCustomMathBook ["[math.macros]", "R = \"\\\\frac{1}{2}\""] [("ch01.gm", "# 見出し [math: \\R]\n\n本文 [math: \\R]\n\n@math\n```math\nx = 1\n```\n")] $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetText], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfPath <- case [p | p <- brWritten r, "build/pdf/" `T.isInfixOf` T.pack p, ".pdf" `T.isSuffixOf` T.pack p] of
            (p : _) -> pure p
            [] -> assertFailure ("missing pdf in " <> show (brWritten r)) >> pure ""
          pdfRaw <- BS.readFile pdfPath
          streams <- pageContents pdfRaw
          let joined = BS.concat streams
          assertBool ("ActualText has expanded \\frac{1}{2} in " <> show joined) ("/ActualText (\\frac{1}{2})" `BS.isInfixOf` joined || "/ActualText (\\\\frac{1}{2})" `BS.isInfixOf` joined)
          assertBool "Formula ActualText has expanded \\frac{1}{2}" ("/ActualText (\\frac{1}{2})" `BS.isInfixOf` pdfRaw || "/ActualText (\\\\frac{1}{2})" `BS.isInfixOf` pdfRaw)
          assertBool "Formula Alt would read expanded \\frac{1}{2}" (not ("/Alt (\\frac{1}{2})" `BS.isInfixOf` pdfRaw || "/Alt (\\\\frac{1}{2})" `BS.isInfixOf` pdfRaw))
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
            ("ch02.gm", "# 第二章 [math: \\R]\n\n本文 [math: \\R] です。\n\n@math\n```math\n\\begin{align}\na &= b \\\\\nc &= d \\\\\ne &= f\n\\end{align}\n```\n")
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
          assertBool "ch01 lacks properties=mathml" (not ("href=\"ch01.xhtml\" media-type=\"application/xhtml+xml\" properties=\"mathml\"" `T.isInfixOf` opf)),
      testCase "root ADR 0640 I2: a display formula has the spaces of display-math around it, and space-between between two" $ do
        [around] <- roomsAround [] ["前の文。", "", "@math", "```math", "a = b \\notag", "```", "", "後の文。"]
        around @?= (2, 2)
        [(tight, _)] <- roomsAround ["[paragraph-styles.display-math]", "space-before = 0"] ["前の文。", "", "@math", "```math", "a = b \\notag", "```", "", "後の文。"]
        tight @?= 1
        pages <- mathBaselines [] ["前の文。", "", "@math", "```math", "a = b \\notag", "```", "", "@math", "```math", "a = b \\notag", "```", "", "後の文。"]
        [linesBetween (maximum ys) (minimum ys) | (_, ys) <- pages, not (null ys)] @?= [2],
      testCase "root ADR 0640 I2, I3: a display formula taller than the line pitch keeps clear of the text around it, which stays on the grid" $
        forM_ [["a &= b \\\\", "&= c"], ["a &= b \\\\", "&= c \\\\", "&= d"], ["a &= b \\\\", "&= c \\\\", "&= d \\\\", "&= e \\\\", "&= f"]] $ \rows -> do
          let body = ["前の文。", "", "@math", "```math", "\\begin{aligned}"] <> rows <> ["\\end{aligned} \\notag", "```", "", "後の文。"]
          pages <- mathBaselines [] body
          case pages of
            [(texts, maths)] -> do
              let above = minimum [y | y <- texts, y > maximum maths]
                  below = maximum [y | y <- texts, y < minimum maths]
              -- the em boxes of the text and of the formula do not meet, with the empty line of the style between them
              assertBool ("above: " <> show (above, maths)) (above - maximum maths >= linePitchPt)
              assertBool ("below: " <> show (below, maths)) (minimum maths - below >= linePitchPt)
              onGrid (above - below)
            _ -> assertFailure ("expected one page: " <> show pages),
      testCase "root ADR 0640 I3: tall rows of align do not meet each other" $ do
        pages <- mathBaselines [] ["前の文。", "", "@math", "```math", "\\begin{align}", "a &= \\dfrac{b}{c} \\notag \\\\", "d &= \\dfrac{e}{f} \\notag", "\\end{align}", "```", "", "後の文。"]
        case pages of
          [(texts, maths)] -> do
            -- the baselines of a row from the top: numerator, the row, denominator
            let ys = reverse (nubSort maths)
            assertEqual (show pages) 6 (length ys)
            assertBool (show ys) (and [a - b >= 0.5 * fontSizePt | (a, b) <- zip ys (drop 1 ys)])
            onGrid (minimum [y | y <- texts, y > maximum maths] - maximum [y | y <- texts, y < minimum maths])
          _ -> assertFailure ("expected one page: " <> show pages),
      testCase "root ADR 0640 I7: a tall display formula that does not fit at the end of a page goes whole to the next page" $
        forM_ [8 .. 14] $ \n -> do
          let rows = ["a &= b \\\\", "&= c \\\\", "&= d"]
              body = intercalate [""] (replicate n ["前の文。"]) <> ["", "@math", "```math", "\\begin{aligned}"] <> rows <> ["\\end{aligned} \\notag", "```", "", "後の文。"]
          pages <- mathBaselines [] body
          let held = [ys | (_, ys) <- pages, not (null ys)]
          length held @?= 1
          forM_ held $ \ys -> do
            length (nubSort ys) @?= 3
            -- inside the type area: 15 lines from 18 mm under the top of an A5 page
            assertBool (show (n, ys)) (maximum ys < typeAreaTopPt && minimum ys > typeAreaTopPt - 15 * linePitchPt),
      testCase "root ADR 0640 I3: a line with an inline formula taller than the line pitch keeps clear of the lines around it, which stay on the grid" $
        forM_ [["b", "c"], ["b", "c", "d"], ["b", "c", "d", "e", "f"]] $ \rows -> do
          pages <- mathBaselines [] [T.replicate 60 "あ" <> tallInline rows <> T.replicate 60 "い"]
          case pages of
            [(texts, maths)] -> do
              let above = minimum [y | y <- texts, y > maximum maths + 0.5 * fontSizePt]
                  below = maximum [y | y <- texts, y < minimum maths - 0.5 * fontSizePt]
              assertBool ("above: " <> show (above, maths)) (above - maximum maths >= 0.9 * fontSizePt)
              assertBool ("below: " <> show (below, maths)) (minimum maths - below >= 0.9 * fontSizePt)
              onGrid (above - below)
            _ -> assertFailure ("expected one page: " <> show pages),
      testCase "root ADR 0640 I3: an inline formula within the line pitch does not widen its line" $ do
        pages <- mathBaselines [] [T.replicate 60 "あ" <> "[math: a = b]" <> T.replicate 60 "い"]
        forM_ pages $ \(texts, _) ->
          let ys = reverse (nubSort texts) in assertBool (show ys) (and [linesBetween a b == 1 | (a, b) <- zip ys (drop 1 ys)]),
      testCase "root ADR 0640 I3: a line widened by an inline formula goes whole to the next page" $
        forM_ [8 .. 14] $ \n -> do
          pages <- mathBaselines [] (intercalate [""] (replicate n ["前の文。"]) <> ["", "式" <> tallInline ["b", "c", "d"] <> "の後。", "", "後の文。"])
          let held = [ys | (_, ys) <- pages, not (null ys)]
          length held @?= 1
          forM_ held $ \ys -> assertBool (show (n, ys)) (maximum ys < typeAreaTopPt && minimum ys > typeAreaTopPt - 15 * linePitchPt)
    ]

-- | An inline column of letters, as tall as its rows.
tallInline :: [T.Text] -> T.Text
tallInline rows = "[math: \\begin{pmatrix} " <> T.intercalate " \\\\ " rows <> " \\end{pmatrix}]"

-- | The line pitch (22H), the font size (13Q) and the top of the type area (A5, 18 mm) of 'withCustomMathBook', in points.
linePitchPt, fontSizePt, typeAreaTopPt :: Double
linePitchPt = 22 * 0.25 * 72 / 25.4
fontSizePt = 13 * 0.25 * 72 / 25.4
typeAreaTopPt = (210 - 18) * 72 / 25.4

-- | A distance across the lines, in lines of the grid.
linesBetween :: Double -> Double -> Int
linesBetween a b = round ((a - b) / linePitchPt)

onGrid :: Double -> Assertion
onGrid distance = assertBool (show distance <> " is not a number of lines") (abs (distance - fromIntegral (linesBetween distance 0) * linePitchPt) < 0.05)

nubSort :: [Double] -> [Double]
nubSort = foldr (\y ys -> if any ((< 0.05) . abs . subtract y) (take 1 ys) then ys else y : ys) [] . sort

{- | The baselines of the glyphs of each page that has any: those of the
font of the text and those of the other fonts, of the formulas.
-}
mathBaselines :: [T.Text] -> [T.Text] -> IO [([Double], [Double])]
mathBaselines extraStyle body =
  withCustomMathBook extraStyle [("ch01.gm", T.unlines body)] $ \dir -> do
    r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
    [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
    pdf <- case [p | p <- brWritten r, "build/pdf/" `T.isInfixOf` T.pack p, ".pdf" `T.isSuffixOf` T.pack p] of
      p : _ -> BS.readFile p
      [] -> assertFailure "no PDF" >> pure ""
    -- without the folio, at the foot of the page far below the type area
    pages <- map (filter ((> 100) . y) . drawnGlyphs) <$> pageContents pdf
    -- each book of these tests starts with text
    let textFont = listToMaybe [dFont g | gs <- pages, g <- gs]
    pure [([y g | g <- gs, Just (dFont g) == textFont], [y g | g <- gs, Just (dFont g) /= textFont]) | gs <- pages, not (null gs)]
  where
    y g = fromRational (ptToRational (dY g)) :: Double

-- | The lines from the text before a formula to it and from it to the text after it, on each page with one.
roomsAround :: [T.Text] -> [T.Text] -> IO [(Int, Int)]
roomsAround extraStyle body = do
  pages <- mathBaselines extraStyle body
  pure
    [ (linesBetween (minimum [y | y <- texts, y > maximum maths]) (maximum maths), linesBetween (minimum maths) (maximum [y | y <- texts, y < minimum maths]))
    | (texts, maths) <- pages,
      not (null maths)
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
              <> "\n[targets.html]\n[targets.epub]\n[targets.text]\n"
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
                "本文中の [math: a + b = \\frac{x}{y}] と [math: x^2 + y_1] です。",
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
              <> "\n[targets.html]\n[targets.epub]\n[targets.text]\n[targets.pdf-screen]\n"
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
