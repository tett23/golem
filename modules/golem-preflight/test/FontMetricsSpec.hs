-- | Glyph widths and vertical metrics checks, G09114 (root ADR 0676).
module FontMetricsSpec (tests) where

import Data.ByteString (ByteString)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import FontSubsetSpec (buildSimplePdf)
import FontTablesSpec (glyphs, sfnt, tablesOf)
import Golem.Length (Sp (..))
import Golem.Pdf (Font (..), FontProgram (..), FontRef (..), Mark (..))
import Golem.Preflight.FontMetrics (fontMetrics)
import Golem.Preflight.Rules (Level (..), Rules (..), noneRules)
import Golem.Preflight.View (ExpectedGlyph (..), FontExpectation (..), View (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

validTrueType :: ByteString
validTrueType = sfnt (tablesOf (glyphs []))

mkPdf :: Bool -> [(Int, Rational)] -> [(Int, (Rational, Rational, Rational))] -> ByteString
mkPdf vertical widths vms =
  let f =
        Font
          { fontName = "ABCDEF+MetricsFont",
            fontProgram = TrueTypeProgram validTrueType,
            fontVertical = vertical,
            fontWidths = [(fromIntegral c, w) | (c, w) <- widths],
            fontVerticalMetrics = [(fromIntegral c, vm) | (c, vm) <- vms],
            fontDefaultVertical = (880, -1000),
            fontAscent = 800,
            fontDescent = -200,
            fontCapHeight = 700,
            fontStemV = 80,
            fontBBox = (0, -200, 1000, 800),
            fontItalicAngle = 0,
            fontToUnicode = [(1, "あ")],
            fontCidSystemInfo = ("Adobe", "Identity", 0)
          }
   in buildSimplePdf f [[GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]]

baseView :: ByteString -> [FontExpectation] -> View
baseView pdf exps =
  View
    { vwPages = [],
      vwFonts = [],
      vwSwatchesUsed = Map.empty,
      vwFigureSwatches = Map.empty,
      vwBleed = 0,
      vwIntentProfile = Nothing,
      vwX4 = [],
      vwPdf = pdf,
      vwStyleSpan = mkSpan (FileId 0) 0 0,
      vwManifestSpan = mkSpan (FileId 1) 0 0,
      vwPaints = [],
      vwUnembeddedFonts = [],
      vwSpotColorants = [],
      vwPageImages = [],
      vwTransparencies = [],
      vwSpotRoles = Map.empty,
      vwPaintedPlates = Set.empty,
      vwSwatchPlates = Map.empty,
      vwPaintAreas = [],
      vwFrames = [],
      vwFontExpectations = exps,
      vwDiePdf = Nothing
    }

metricsRules :: Rules
metricsRules = noneRules {ruFontMetrics = LevelError}

tests :: TestTree
tests =
  testGroup
    "font metrics, G09114 (root ADR 0676)"
    [ testCase "root_adr0676_i2_metrics: matching horizontal and vertical default metrics produce no diagnostic" $ do
        let pdfH = mkPdf False [(1, 500)] []
            expH = FontExpectation "ABCDEF+MetricsFont" "fonts/m.ttf" "aa" 0 [] False False True (880, -1000) [ExpectedGlyph 1 1 "あ" 500 (-1000) (500, 880) 0 (mkSpan (FileId 0) 0 0)]
        fontMetrics metricsRules (baseView pdfH [expH]) @?= []
        let pdfV = mkPdf True [(1, 1000)] [(1, (-1000, 500, 880))]
            expV = FontExpectation "ABCDEF+MetricsFont" "fonts/m.ttf" "aa" 0 [] True False True (880, -1000) [ExpectedGlyph 1 1 "あ" 1000 (-1000) (500, 880) 0 (mkSpan (FileId 0) 0 0)]
        fontMetrics metricsRules (baseView pdfV [expV]) @?= [],
      testCase "root_adr0676_i2_metrics: changing advance or origin by 1 unit reports G09114" $ do
        let pdfH = mkPdf False [(1, 500)] []
            expW = FontExpectation "ABCDEF+MetricsFont" "fonts/m.ttf" "aa" 0 [] False False True (880, -1000) [ExpectedGlyph 1 1 "あ" 501 (-1000) (500, 880) 0 (mkSpan (FileId 0) 0 0)]
        map diagCode (fontMetrics metricsRules (baseView pdfH [expW])) @?= [DiagnosticCode "G09114"]
        let pdfV = mkPdf True [(1, 1000)] [(1, (-1000, 500, 880))]
            expOrigin = FontExpectation "ABCDEF+MetricsFont" "fonts/m.ttf" "aa" 0 [] True False True (880, -1000) [ExpectedGlyph 1 1 "あ" 1000 (-1000) (501, 880) 0 (mkSpan (FileId 0) 0 0)]
        map diagCode (fontMetrics metricsRules (baseView pdfV [expOrigin])) @?= [DiagnosticCode "G09114"],
      testCase "root_adr0676_a2_cases: composite/gaiji without evidence is reported as unchecked G09114" $ do
        let pdfH = mkPdf False [(1, 500)] []
            expUnchecked = FontExpectation "ABCDEF+MetricsFont" "fonts/m.ttf" "aa" 0 [] False True False (880, -1000) [ExpectedGlyph 1 1 "あ" 500 (-1000) (500, 880) 0 (mkSpan (FileId 0) 0 0)]
            ds = fontMetrics metricsRules (baseView pdfH [expUnchecked])
        map diagCode ds @?= [DiagnosticCode "G09114"]
        case ds of
          [d] -> lookup "verification" (diagFacts d) @?= Just (FactText "unchecked")
          _ -> assertFailure (show ds)
    ]
