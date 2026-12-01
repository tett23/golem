{- | The PDF pipeline (golem-driver ADR 0002): page geometry, fonts,
composition and line breaking per paragraph (optionally in parallel),
pagination with page references resolved to a fixed point (S2), font
subsetting and the PDF/X-4 writer.

Fonts come from a 'FontProvider'. The real provider is golem-font
(HarfBuzz and FreeType, golem-font ADR 0001 and 0002), which is not
implemented yet; 'noFontProvider' reports that.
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
    noFontProvider,
    bodyRole,
    bodyFontDiagnostics,
    usedRoles,
    bookHasCode,
    codeStyles,
    codeFontNotice,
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
    PartLine (..),
    PdfLayout (..),
    TableGeometry (..),
    styleLayoutDiagnostics,
    sidenoteIndentDiagnostics,
    noteNumberDiagnostics,
    layoutPdf,
    layoutPdfWith,
    layoutPdfUnnumbered,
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
    folioText,
    pdfPageLabels,
    bookSections,
    layoutLabels,
    fitFigure,
    renderPdfAllReusing,
    renderPdfOutputs,
    masterFlowText,
    fitCharacterDiagnostics,
    renderPdfStructure,
    renderPdfLeafTexts,
    LinkDest (..),
    orphanErrors,
    linkDestinationErrors,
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
import Golem.Typeset.Flow
import Golem.Typeset.Fonts
import Golem.Typeset.Pages (pagesJson)
import Golem.Typeset.TextLayer (ClusterPart (..))
