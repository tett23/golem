module Main (main) where

import AdjustOrderSpec (adjustOrderTests)
import AlignSpaceSpec (alignSpaceTests)
import AroundBlocksSpec (aroundBlocksTests)
import AroundGapSpec (aroundGapTests)
import BoxesSpec (boxesTests)
import CaptionSidenoteIndentSpec (captionSidenoteIndentTests)
import CaptionSidenoteParagraphsSpec (captionSidenoteParagraphsTests)
import ChapterNotesSpec
import CompressedNoteMarksSpec (compressedNoteMarksTests)
import CrlfSpec (crlfTests)
import DropCapsSpec (dropCapsTests)
import EndnotesSpec (endnoteTests)
import FigureCaptionPlacementSpec qualified
import FigurePageSpec qualified
import FigureSpec
import FileSpacesSpec (fileSpacesTests)
import FillDistributeSpec (fillDistributeTests)
import FitCharactersSpec (fitCharactersTests)
import FoldMarksSpec (foldMarksTests)
import FrameAlignSpec (frameAlignTests)
import FrameLinksSpec (frameLinkTests)
import FrameMarkupSpec (frameMarkupTests)
import FramesSpec (framesTests)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)
import HeadingBoxesSpec (headingBoxesTests)
import HeadingLevelsSpec (headingLevelsTests)
import KeepBookPartsSpec qualified
import KeepOptionsSpec (keepOptionsTests)
import LayoutMapJsonSpec (layoutMapJsonTests)
import LineAdjustmentSpec (lineAdjustmentTests)
import MasterPagesSpec (masterPagesTests)
import NestedFiguresSpec qualified
import NestedNotesSpec (nestedNotesTests)
import NoteBodyStylesSpec (noteBodyStylesTests)
import NoteRefsSpec (noteRefTests)
import NotesSpec (notesTests)
import NumberTitleSeparatorSpec (numberTitleSeparatorTests)
import OverflowSpec (overflowTests)
import PageElementsSpec
import PageLabelsSpec (pageLabelsTests)
import PageMapSpec (pageMapTests)
import PageNoteNumbersSpec (pageNoteNumbersTests)
import PageReferenceTitlesSpec (pageReferenceTitlesTests)
import PageStartsSpec (pageStartsTests)
import ParagraphPitchSpec (paragraphPitchTests)
import ParagraphRuleSpec
import ParagraphSpec
import ParagraphStyleControlsSpec (paragraphStyleControlsTests)
import ParagraphWrapPitchSpec (paragraphWrapPitchTests)
import ResidentSpec (residentTests)
import ReuseSpec
import RunningHeadMarkupSpec (runningHeadMarkupTests)
import SeparatorSpec (visibleSeparatorTests)
import SettledRoundsSpec (settledRoundsTests)
import ShapePathsSpec (shapePathsTests)
import SinglePageSpec qualified
import SoftHyphenSpec (softHyphenTests)
import SplitFigureVerticalSpec qualified
import StyleArgumentsPdfSpec (styleArgumentsPdfTests)
import StylesSpec
import TableRowsSpec qualified
import Test.Tasty
import TitleFormatSpec (titleFormatTests)
import TitleNotesSpec (titleNotesTests)
import UnconvertedSpec (unconvertedTests)
import UnitNumbersSpec qualified
import VerseLineNumbersSpec (verseLineNumberTests)
import WrapOutlineSpec qualified

-- under the watchdog of golem-test-support: a test that runs for more than
-- 300 seconds of wall-clock time aborts the suite with its name (root ADR
-- 0500)
main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (const (watchTests 300 tests))

{- | The tests of the pages: paragraphs, headings, notes, figures and
their placement, and page breaks. golem-driver-test was split into four
suites, each with this first group, so that the names of the tests did
not change (root ADR 0416). The suite is -threaded and tasty runs them at the same
time: none of them changes the state of the process (environment
variables, the locale encoding, the current directory). Those that do are
in golem-driver-global-test (GlobalMain.hs, docs/adr/0146).
-}
tests :: TestTree
tests =
  testGroup
    "golem-driver (ADR 0001)"
    [ KeepBookPartsSpec.tests,
      TableRowsSpec.tests,
      NestedFiguresSpec.tests,
      SinglePageSpec.tests,
      testGroup "panels, folds and fold marks (root ADR 0797)" foldMarksTests,
      pageLabelsTests,
      testGroup "the markup of frames (root ADR 0809)" frameMarkupTests,
      keepOptionsTests,
      lineAdjustmentTests,
      adjustOrderTests,
      boxesTests,
      headingBoxesTests,
      overflowTests,
      softHyphenTests,
      unconvertedTests,
      testGroup "verse (docs/adr ADR 0003)" verseTests,
      testGroup "paragraph indents (docs/adr ADR 0006)" indentTests,
      testGroup "list indents (golem-driver ADR 0013)" listTests,
      testGroup "styles defined in a file (docs/adr ADR 0014)" inFileTests,
      testGroup "regex styles (docs/adr ADR 0015)" regexStyleTests,
      testGroup "PDF headings (ADR 0003)" headingTests,
      testGroup "headings of six levels (docs/adr/0188)" headingLevelsTests,
      testGroup "PDF emphasis, character styles and colour (ADR 0004)" emphasisTests,
      testGroup "PDF wrapped figures (ADR 0005)" wrapTests,
      testGroup "PDF captions (ADR 0010)" captionTests,
      testGroup "PDF figures (golem-pdf ADR 0008)" pdfFigureTests,
      testGroup "SVG figures (golem-pdf ADR 0009)" svgFigureTests,
      testGroup "SVG active content in HTML and EPUB (docs/adr ADR 0039)" activeContentTests,
      testGroup "figures fitted to the column (golem-driver ADR 0034)" fitFigureTests,
      testGroup "the width of figures (docs/adr/0190)" figureWidthTests,
      testGroup "turned figures (golem-driver ADR 0034)" turnedFigureTests,
      testGroup "figures of zero extent across the lines (root ADR 0440)" zeroExtentFigureTests,
      testGroup "PDF sidenotes (ADR 0006)" sidenoteTests,
      testGroup "text frames (root ADR 0438)" framesTests,
      testGroup "the align of text frames (root ADR 0624)" frameAlignTests,
      frameLinkTests,
      testGroup "master pages from manuscripts (root ADR 0530)" masterPagesTests,
      testGroup "fit-characters (root ADR 0466)" fitCharactersTests,
      testGroup "root ADR 0491: fill and distribute" fillDistributeTests,
      testGroup "drop caps (root ADR 0465)" dropCapsTests,
      testGroup "blocks around the frames of wrap around (root ADR 0456)" aroundBlocksTests,
      testGroup "the gap around the frames of wrap around (root ADR 0625)" aroundGapTests,
      testGroup "notes of more than one paragraph (docs/adr/0263)" notesTests,
      testGroup "notes in titles copied to other places (root ADR 0857)" titleNotesTests,
      testGroup "page references in outputs without pages (root ADR 0858)" pageReferenceTitlesTests,
      pageStartsTests,
      crlfTests,
      pageMapTests,
      testGroup "the bytes of the source map (root ADR 0821)" layoutMapJsonTests,
      testGroup "paragraph separator (docs/adr ADR 0013)" separatorTests,
      testGroup "hard line breaks (docs/adr ADR 0016)" hardBreakTests,
      testGroup "aki sets and [aki] (docs/adr ADR 0019)" akiTests,
      testGroup "inseparable characters at the line edges (golem-layout ADR 0016)" inseparableTests,
      testGroup "spaces inside inline code (golem-layout ADR 0017)" codeSpaceTests,
      testGroup "protrusion at the ends of Latin words (docs/adr/0222)" protrusionTests,
      testGroup "forced breaks (docs/adr ADR 0017)" breakTests,
      testGroup "manual control of page breaks (docs/adr ADR 0030)" pageControlTests,
      testGroup "blank lines (docs/adr ADR 0046)" blankLineTests,
      testGroup "columns (docs/adr ADR 0018)" columnTests,
      testGroup "running heads (ADR 0014)" runningHeadTests,
      testGroup "the decorations of running heads and folios (docs/adr/0410)" runningHeadDecorationTests,
      testGroup "the inlines of a heading in the running heads (root ADR 0791)" runningHeadMarkupTests,
      testGroup "footnote marks and numbers (ADR 0018)" footnoteTests,
      testGroup "the footnote separator (ADR 0024)" noteRuleTests,
      testGroup "notes at the end of the chapter (ADR 0026)" chapterNoteTests,
      testGroup "endnotes (root ADR 0412)" endnoteTests,
      testGroup "references to notes (root ADR 0422)" noteRefTests,
      testGroup "the paragraph styles of notes (docs/adr/0366)" noteBodyStylesTests,
      testGroup "notes numbered per page (docs/adr/0383)" pageNoteNumbersTests,
      testGroup "notes in the bodies of notes (root ADR 0875)" nestedNotesTests,
      testGroup "the kanji numbers of note marks set flat (docs/adr/0381)" compressedNoteMarksTests,
      testGroup "the paragraphs of captions and sidenotes (docs/adr/0367)" captionSidenoteParagraphsTests,
      testGroup "the paragraph style controls (docs/adr/0374)" paragraphStyleControlsTests,
      testGroup "the indents of captions and sidenotes that leave no character (docs/adr/0389)" captionSidenoteIndentTests,
      testGroup "the separator between a number and its title (Golem ADR 0372)" numberTitleSeparatorTests,
      testGroup "the title formats of numbered headings and captions (root ADR 0463)" titleFormatTests,
      testGroup "verse line numbers (root ADR 0384)" verseLineNumberTests,
      testGroup "the rules of paragraph styles and headings (ADR 0027)" paragraphRuleTests,
      testGroup "the paths and the borders of frames (root ADR 0525)" shapePathsTests,
      paragraphPitchTests,
      paragraphWrapPitchTests,
      UnitNumbersSpec.tests,
      WrapOutlineSpec.tests,
      FigureCaptionPlacementSpec.tests,
      FigurePageSpec.tests,
      SplitFigureVerticalSpec.tests,
      testGroup "root ADR 0398: visible separators" visibleSeparatorTests,
      testGroup "the alignment, spaces and end indent of paragraph styles (docs/adr/0189)" alignSpaceTests,
      testGroup "the named arguments of @style in the PDF (root ADR 0467)" styleArgumentsPdfTests,
      testGroup "the spaces of paragraph styles redefined in files (docs/adr/0217)" fileSpacesTests,
      residentTests,
      testGroup "the compositions reused between the rounds of page references (docs/adr ADR 0251)" reuseTests,
      testGroup "the end of the rounds of page references (root ADR 0867)" settledRoundsTests
    ]
