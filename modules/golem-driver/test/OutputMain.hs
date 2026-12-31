module Main (main) where

import Bibliography0626Spec qualified
import BibliographyExamplesSpec qualified
import BibliographyMarkupSpec (bibliographyMarkupTests)
import BookLanguageSpec (bookLanguageTests)
import BuildSpec
import BundledGoldenSpec (bundledGoldenTests)
import BundledSpec (bundledTests)
import CaptionParagraphsHtmlSpec (captionParagraphsHtmlTests)
import ColophonSpec
import ColumnSetsSpec (columnSetsTests)
import ComplexFixtureSpec (complexFixtureTests)
import DieSpec (dieTests)
import EdgesSpec (edgesTests)
import EmetSamplesSpec (emetSamplesTests)
import ExtendedJapaneseOutputsSpec (extendedJapaneseOutputTests)
import FigurePlatesSpec (figurePlatesTests)
import FontLicensesSpec (fontLicensesTests)
import ForceTableSpec (forceTableTests)
import GenericFontsSpec (genericFontsTests)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Skipped (Skips, defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)
import HtmlSyntaxBuildSpec (htmlSyntaxBuildTests)
import InMemorySpec (inMemoryTests)
import IndexColumnsSpec (indexColumnsTests)
import IndexMarkupOutputsSpec (indexMarkupOutputTests)
import IndexRangeSpec (indexRangeTests)
import InsertsSpec (insertsTests)
import InsideLinksSpec (insideLinksTests)
import ManualEmetSpec (manualEmetTests)
import MarkdownTargetSpec (markdownTargetTests)
import OutputFormatsSpec (outputFormatsTests)
import OutputGoldenSpec
import PlateMaterialSpec (plateMaterialTests)
import ProductionSpec (productionTests)
import ReferenceTablesSpec (referenceTablesTests)
import ReferencesSpec
import RubyAdjacentSpec (rubyAdjacentTests)
import SeparatePlatesSpec (separatePlatesTests)
import StyleTablesSpec
import TableCaptionsSpec (tableCaptionsTests)
import TableFilesSpec
import TableJoinPdfSpec (tableJoinPdfTests)
import TableRowNumbersSpec (tableRowNumbersTests)
import TableRulesSpec (tableRulesTests)
import TargetCatalogSpec (targetCatalogTests)
import Test.Tasty
import TocStylesSpec (tocStylesTests)

-- under the watchdog of golem-test-support: a test that runs for more than
-- 300 seconds of wall-clock time aborts the suite with its name (root ADR
-- 0500)
main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (watchTests 300 . tests)

{- | The tests of the outputs: HTML, EPUB and plain text, the goldens of
the four targets, bibliographies, indexes and cross references.
golem-driver-test was split into four suites, each with this first group,
so that the names of the tests did not change (root ADR 0416). The suite
is -threaded and tasty runs them at the same time: none of them changes
the state of the process (environment variables, the locale encoding, the
current directory). Those that do are in golem-driver-global-test
(GlobalMain.hs, docs/adr/0146).
-}
tests :: Skips -> TestTree
tests skips =
  testGroup
    "golem-driver (ADR 0001)"
    ( [ testGroup "extended Japanese composition (root ADR 0380)" extendedJapaneseOutputTests,
        testGroup "the markup in the terms of the index (root ADR 0789)" indexMarkupOutputTests,
        testGroup "the markup of the bibliography and the citations (root ADR 0790)" bibliographyMarkupTests,
        htmlSyntaxBuildTests,
        indexRangeTests,
        indexColumnsTests,
        columnSetsTests,
        tocStylesTests,
        emetSamplesTests,
        bundledGoldenTests,
        bundledTests,
        manualEmetTests,
        referenceTablesTests,
        markdownTargetTests,
        testGroup "the separator after a number (golem-html ADR 0002)" numberSeparatorTests,
        testGroup "the default bullet by the output (golem-driver ADR 0044)" bulletTests,
        versionTests,
        producerTests,
        tableFileTests,
        styleTablesTests,
        inMemoryTests,
        testGroup "colophon (docs/adr ADR 0033)" colophonTests
      ]
        <> buildTests
        <> [ outputGoldenTests,
             figurePlatesTests,
             separatePlatesTests,
             plateMaterialTests,
             productionTests,
             edgesTests,
             dieTests,
             insertsTests,
             outputFormatsTests,
             targetCatalogTests,
             complexFixtureTests,
             insideLinksTests,
             bookLanguageTests,
             rubyAdjacentTests
           ]
        <> [ allTargetsTests,
             unwrittenTargetTests,
             testGroup "files of style.toml per target (golem-project ADR 0004)" styleFileTests,
             testGroup "generic font families of HTML and EPUB (root ADR 0423)" genericFontsTests,
             testGroup "license documents of the fonts of HTML and EPUB (root ADR 0433)" fontLicensesTests,
             testGroup "PDF index and bibliography (ADR 0007)" indexTests,
             testGroup "bibliography entries and G03026 (golem-doc ADR 0004)" bibliographyFormatTests,
             testGroup "PDF tables (ADR 0008)" tableTests,
             testGroup "table numbers, captions, column widths and cell styles (docs/adr/0262)" tableCaptionsTests,
             testGroup "the rules of tables by their table styles (root ADR 0526)" tableRulesTests,
             testGroup "joined cells and line breaks in cells in the PDF (root ADR 0636)" tableJoinPdfTests,
             testGroup "the numbers of the rows of tables in diagnostics (root ADR 0637)" tableRowNumbersTests,
             forceTableTests,
             testGroup "the paragraphs of captions and sidenotes in HTML and EPUB (root ADR 0506)" captionParagraphsHtmlTests,
             testGroup "table column widths (golem-driver ADR 0037)" columnWidthTests,
             testGroup "PDF table of contents (ADR 0009)" tocTests,
             testGroup "line breaks inside a URL and the space after a note mark (golem-layout ADR 0018)" urlBreakTests,
             testGroup "index columns (docs/adr ADR 0025)" indexColumnTests,
             testGroup "the numerals of ref-page in vertical text (docs/adr/0118)" refPageNumeralTests,
             publicDomainTests skips,
             BibliographyExamplesSpec.tests,
             Bibliography0626Spec.tests
           ]
    )
