module Main (main) where

import CodeFontSpec (codeFontTests)
import ComplexV1Spec (complexV1Tests)
import DecorationsSpec (decorationsTests)
import DisplayMathPdfSpec (displayMathPdfTests)
import DoubleDashSpec (doubleDashTests)
import DrawingLabelsSpec (drawingLabelsTests)
import ExpansionSpec (expansionTests)
import FigureExternalSpec (figureExternalTests)
import FontInstanceSpec qualified
import ForcePrintSpec (forcePrintTests)
import FrameImagesSpec (frameImagesTests)
import FrameWritingModeSpec (frameWritingModeTests)
import GalleySnapshotSpec (galleySnapshotTests)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)
import GutterFramesSpec (framesFirstTests, gutterFramesTests)
import InlineTikzSpec (inlineTikzTests)
import KaomojiAaEmojiSpec (kaomojiAaEmojiTests)
import KeptPdfSpec (keptPdfTests)
import KunojiSpec (kunojiTests)
import LatinWordFontSpec (latinWordFontTests)
import LinkSpec (linkTests)
import MathPdfSpec (mathPdfTests)
import NestedKagiSpec (nestedKagiTests)
import OpenTypeFeaturesSpec (openTypeFeaturesTests)
import PdfScreenSpec (pdfScreenTests)
import PdfSpec
import PdfX4FontsSpec (pdfX4FontsTests)
import PlainGlyphsPdfSpec (joinedRunsPdfTests, plainGlyphsPdfTests)
import PlatesSpec (platesTests)
import PopplerSpec (popplerTests)
import PunctuationWidthSpec (punctuationWidthTests)
import QuoteMarkPdfSpec (quoteMarkPdfTests)
import QuoteSpec (quoteTests)
import RedlinesSpec (redlinesTests)
import RefNumberPdfSpec (refNumberPdfTests)
import RegexBoxSpec (regexBoxTests)
import RubySpeechSpec (rubySpeechTests)
import RunningHeadAkiSpec (runningHeadAkiTests)
import ScriptsSpec (scriptsTests)
import SheetNumbersSpec (sheetNumbersTests)
import SpecimenGeometrySpec (specimenGeometryTests)
import TaggedPdfSpec (taggedPdfTests)
import TateChuYokoSpec (tateChuYokoTests)
import Test.Tasty
import Test.Tasty.Runners (NumThreads (..))
import TikzSpec (tikzTests)
import VisualSubsetSpec (visualSubsetTests)
import WritePdfOnceSpec (writePdfOnceTests)

-- under the watchdog of golem-test-support: a test that runs for more than
-- 300 seconds of wall-clock time aborts the suite with its name (root ADR
-- 0500). The suite still stopped in CI with one test thread that did not
-- return, so the outermost 'localOption' overrides @-j@ and tasty runs one
-- test at a time, as golem-emet-test does (root ADR 0521, root ADR 0207).
-- The restriction works around a GHC bug (#28001), not a property of
-- Golem: an ADR lifts it once a GHC that fixes it is in use or the cause
-- is known.
main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (const (watchTests 300 (localOption (NumThreads 1) tests)))

{- | The tests of the PDF: its structure, its tags, its fonts and the
figures that other tools wrote. golem-driver-test was split into four
suites, each with this first group, so that the names of the tests did
not change (root ADR 0416). The suite is -threaded, though tasty runs
one test at a time (root ADR 0521): none of them changes the state of the process
(environment variables, the locale encoding, the current directory).
Those that do are in golem-driver-global-test (GlobalMain.hs, docs/adr/0146).
-}
tests :: TestTree
tests =
  testGroup
    "golem-driver (ADR 0001)"
    [ qpdfInstalled,
      visualSubsetTests,
      kaomojiAaEmojiTests,
      kunojiTests,
      latinWordFontTests,
      nestedKagiTests,
      plainGlyphsPdfTests,
      joinedRunsPdfTests,
      quoteMarkPdfTests,
      refNumberPdfTests,
      sheetNumbersTests,
      rubySpeechTests,
      runningHeadAkiTests,
      testGroup "code blocks and code (golem-driver ADR 0017)" codeTests,
      testGroup "the background of inline code (golem-driver ADR 0029)" inlineCodeBackgroundTests,
      testGroup "the link annotations of the PDF (docs/adr ADR 0182)" linkTests,
      testGroup "ruby and kenten after a code block (golem-driver ADR 0033)" codeBlockRubyTests,
      testGroup "the text layer of ligatures (golem-driver ADR 0030)" ligatureTests,
      testGroup "combining characters (golem-driver ADR 0036)" combiningTests,
      taggedPdfTests,
      specimenGeometryTests,
      complexV1Tests,
      tateChuYokoTests,
      regexBoxTests,
      frameWritingModeTests,
      frameImagesTests,
      gutterFramesTests,
      framesFirstTests,
      expansionTests,
      codeFontTests,
      openTypeFeaturesTests,
      punctuationWidthTests,
      quoteTests,
      scriptsTests,
      decorationsTests,
      pdfPipelineTests,
      pdfScreenTests,
      pdfX4FontsTests,
      forcePrintTests,
      writePdfOnceTests,
      keptPdfTests,
      testGroup "ruby placement (golem-layout ADR 0009)" rubyTests,
      testGroup "vertical glyphs turned without a vertical form (ADR 0015)" turnedTests,
      testGroup "kenten in the PDF (golem-driver ADR 0019)" kentenTests,
      testGroup "double dashes drawn as one line (docs/adr ADR 0172)" doubleDashTests,
      testGroup "crop marks and bleed (golem-pdf ADR 0004)" marksTests,
      testGroup "hidden folios (ADR 0021)" hiddenFolioTests,
      testGroup "variation selectors and CIDSystemInfo (golem-pdf ADR 0006)" variationTests,
      testGroup "kerning, proportional metrics and baseline shift (docs/adr/0020)" characterFeatureTests,
      testGroup "the plates of the PDF and G09019 to G09021 (docs/adr ADR 0232)" platesTests,
      redlinesTests,
      galleySnapshotTests,
      testGroup "the PDF as Poppler reads it (docs/adr ADR 0232)" popplerTests,
      testGroup "figures written by other tools (docs/adr ADR 0232)" figureExternalTests,
      FontInstanceSpec.tests,
      mathPdfTests,
      displayMathPdfTests,
      drawingLabelsTests,
      inlineTikzTests,
      tikzTests
    ]
