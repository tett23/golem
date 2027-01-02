{- | The PDF pipeline (golem-driver ADR 0002): page geometry, fonts,
composition and line breaking per paragraph (optionally in parallel),
pagination with page references resolved to a fixed point (S2), font
subsetting and the PDF/X-4 writer.

Fonts come from a 'FontProvider'. The provider of the product is
'Golem.Typeset.FontProvider.golemFontProvider', which reads the fonts with
golem-font (sofel, golem-font ADR 0001 and 0002, root ADR 0581).
-}
module Golem.Typeset
  ( FontProvider (..),
    LoadedFonts (..),
    Shaped (..),
    ClusterPart (..),
    GlyphFrame (..),
    offsetOrigin,
    Shaping (..),
    shapingOf,
    shapingForFonts,
    normalTexts,
    bodyRole,
    bodyFontDiagnostics,
    usedRoles,
    bookHasCode,
    bookHasMath,
    codeStyles,
    codeFontNotice,
    codeFontNoticeWhen,
    mathFontDiagnostics,
    mathFontDiagnosticsWhen,
    headingLevelJump,
    kentenRubyNotices,
    syntheticStroke,
    headingDefaults,
    syntheticStrokeJa,
    syntheticStrokeLatin,
    PdfInput (..),
    SetLine (..),
    CodeInfo (..),
    CodeCaption (..),
    PlacedFigure (..),
    PlacedSidenote (..),
    PlacedFrame (..),
    FrameImage (..),
    PartLine (..),
    PdfLayout (..),
    TableGeometry (..),
    styleLayoutDiagnostics,
    sidenoteIndentDiagnostics,
    noteNumberDiagnostics,
    layoutPdf,
    bookNoteSites,
    IndexLine (..),
    indexLines,
    pdfXPeople,
    Assumed (..),
    fixpointWith,
    labelSpans,
    TocGeometry (..),
    TocPage (..),
    tocPage,
    runningHeads,
    hiddenFolios,
    pdfPageLabels,
    bookSections,
    layoutLabels,
    fitFigure,
    renderPdfOutputsWithDiagnostics,
    PreparedPdf (..),
    PlatePdf (..),
    finishingPlatesOf,
    preparePdfOutputsTimed,
    preparePrintPdfReusing,
    FontsKept,
    LayoutKept,
    PagesKept,
    PageHashes (..),
    PdfFontUse (..),
    RenderedPdf,
    renderPdfOutputsWithVersions,
    renderPdfOutputsWithVersionsTimed,
    renderNamedPdfOutputs,
    PdfComposition,
    preparePdfComposition,
    masterFlowText,
    fitCharacterDiagnostics,
    inlineFontDiagnostics,
    LinkDest (..),
    orphanErrors,
    TableRefusal (..),
    forceTable,
    pdfFileName,
    instanceIdInputs,
    producer,
    pagesJson,
  )
where

import Golem.Layout.Look (LinkDest (..))
import Golem.Typeset.Draw
import Golem.Typeset.Flow.Build (LayoutKept, fixpointWith, layoutPdf)
import Golem.Typeset.Flow.Built (PdfLayout (..))
import Golem.Typeset.Flow.Figures (fitFigure, forceTable, pdfXPeople)
import Golem.Typeset.Flow.Geometry (sidenoteIndentDiagnostics, styleLayoutDiagnostics)
import Golem.Typeset.Flow.Heads (IndexLine (..), TocGeometry (..), bookSections, hiddenFolios, indexLines, layoutLabels, runningHeads, tocPage)
import Golem.Typeset.Flow.Input (bookNoteSites)
import Golem.Typeset.Flow.Notes (labelSpans, noteNumberDiagnostics)
import Golem.Typeset.Flow.Types (Assumed (..), CodeCaption (..), CodeInfo (..), FrameImage (..), PartLine (..), PlacedFigure (..), PlacedFrame (..), PlacedSidenote (..), SetLine (..), TableGeometry (..), TableRefusal (..), TocPage (..))
import Golem.Typeset.Fonts
import Golem.Typeset.Pages (pagesJson)
import Golem.Typeset.TextLayer (ClusterPart (..))
