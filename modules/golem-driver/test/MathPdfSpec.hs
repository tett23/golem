{- | PDF math layout tests (root ADR 0640): inline and display math with a
real OpenType MATH font, vertical text rotation, and G08800/G08801/I8 target gating.
-}
module MathPdfSpec (mathPdfTests) where

import Data.ByteString qualified as BS
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Support
import System.Directory (copyFile, createDirectoryIfMissing)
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
          assertBool ("unexpected G08801 in " <> show codes) (DiagnosticCode "G08801" `notElem` codes)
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
