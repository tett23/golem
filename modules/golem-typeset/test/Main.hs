module Main (main) where

import AttachedNotesSpec (attachedNotesTests)
import BibliographySpec (bibliographyTests)
import BoxSpec (boxTests)
import CcittSpec (ccittTests)
import CitationPageRefsSpec (citationPageRefsTests)
import ColourGlyphSpec (colourGlyphTests)
import DakutenSpec (dakutenTests)
import DrawGlyphSpec (drawGlyphTests)
import DrawingLabelSpec (drawingLabelTests)
import DropCapsSpec (dropCapsTests)
import FigureCaptionSpec (figureCaptionTests)
import FigureColorSpec (figureColorTests)
import FitCharactersSpec (fitCharactersTests)
import FitFigureSpec (fitFigureTests)
import FlattenSpec (flattenTests)
import FlowSequenceSpec (flowSequenceTests)
import FontMetricsSpec (fontMetricsTests)
import FrameAlignSpec (frameAlignTests)
import FrameMarkupSpec (frameMarkupTests)
import GalleySpec (galleyTests)
import GlyphRunsSpec (glyphRunsTests)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import HalftoneSpec (halftoneTests)
import HeadingBoxSpec (headingBoxTests)
import LatinWordWidthSpec (latinWordWidthTests)
import LinearizeSpec (linearizeTests)
import MathSpec (mathTests)
import MemoSpec (memoTests)
import NoBreakProductSpec (noBreakProductTests)
import OpeningIndentSpec (openingIndentTests)
import PathMarksSpec (pathMarksTests)
import PdfColorCcittSpec (pdfColorCcittTests)
import PdfColorClassifySpec (pdfColorClassifyTests)
import PdfColorImageSpec (pdfColorImageTests)
import PdfColorMaskSpec (pdfColorMaskTests)
import PdfColorMeshSpec (pdfColorMeshTests)
import PdfColorPatternSpec (pdfColorPatternTests)
import PdfColorPlatesSpec (pdfColorPlatesTests)
import PdfColorRangeSpec (pdfColorRangeTests)
import PdfColorShadingSpec (pdfColorShadingTests)
import PdfColorSpec (pdfColorTests)
import PdfColorType3Spec (pdfColorType3Tests)
import PdfDctSpec (pdfDctTests)
import PlainRunSpec (plainRunTests)
import PositionEnumSpec (positionEnumTests)
import PositionedSpec (positionedTests)
import RuleShapeSpec (ruleShapeTests)
import RunAtSqueezedSpec (runAtSqueezedTests)
import RunningHeadSpec (runningHeadTests)
import SameKeySpec (sameKeyTests)
import SvgColorSpec (svgColorTests)
import TcySpec (tcyTests)
import Test.Tasty
import TextPassSpec (textPassTests)
import UnicodeFontsSpec (unicodeFontTests)
import WrapMarkSpec (wrapMarkTests)

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

-- | The tests of the modules of golem-typeset that need no evaluation (docs/adr/0192).
tests :: TestTree
tests =
  testGroup
    "golem-typeset"
    [ attachedNotesTests,
      bibliographyTests,
      drawingLabelTests,
      pdfDctTests,
      plainRunTests,
      testGroup "the CCITTFaxDecode filter (root ADR 0425)" ccittTests,
      figureColorTests,
      halftoneTests,
      testGroup "the size of a figure fitted to the column (root ADR 0440)" fitFigureTests,
      figureCaptionTests,
      svgColorTests,
      testGroup "PDF figure colors" pdfColorTests,
      testGroup "PDF figure colour range" pdfColorRangeTests,
      testGroup "PDF figure colour classes (root ADR 0425)" pdfColorClassifyTests,
      testGroup "PDF figure images of CIE-based and ICCBased spaces (root ADR 0425)" pdfColorImageTests,
      testGroup "PDF figure image masks (root ADR 0425)" pdfColorMaskTests,
      testGroup "PDF figure CCITT masks and images (root ADR 0425)" pdfColorCcittTests,
      testGroup "PDF figure shadings (root ADR 0425)" pdfColorShadingTests,
      testGroup "PDF figure mesh shadings (root ADR 0425)" pdfColorMeshTests,
      testGroup "PDF figure patterns (root ADR 0425)" pdfColorPatternTests,
      testGroup "PDF figures on plates (root ADR 0837)" pdfColorPlatesTests,
      testGroup "PDF figure Type 3 glyphs (root ADR 0425)" pdfColorType3Tests,
      memoTests,
      testGroup "the shapes of the line styles of a rule (ADR 0028)" ruleShapeTests,
      testGroup "the paths of boxes, rules and wrap marks (root ADR 0437)" pathMarksTests,
      testGroup "the glyph runs of a box in the order of its text (docs/adr ADR 0227)" glyphRunsTests,
      testGroup "the fit of a tate-chu-yoko in its box (golem-driver ADR 0045)" tcyTests,
      testGroup "the shape and the colour of the wrap mark of inline code (golem-layout ADR 0042)" wrapMarkTests,
      testGroup "the boxes of paragraph styles (docs/adr/0271)" boxTests,
      headingBoxTests,
      linearizeTests,
      noBreakProductTests,
      latinWordWidthTests,
      positionEnumTests,
      positionedTests,
      openingIndentTests,
      fitCharactersTests,
      dropCapsTests,
      testGroup "the align of the lines of text frames (root ADR 0624)" frameAlignTests,
      textPassTests,
      unicodeFontTests,
      dakutenTests,
      drawGlyphTests,
      fontMetricsTests,
      colourGlyphTests,
      flattenTests,
      flowSequenceTests,
      citationPageRefsTests,
      galleyTests,
      runAtSqueezedTests,
      testGroup "the inlines of a heading in the running heads (root ADR 0791)" runningHeadTests,
      sameKeyTests,
      testGroup "the markup of the frames of master pages (root ADR 0809)" frameMarkupTests,
      mathTests
    ]
