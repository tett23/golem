-- | The drawing of the PDF: the pages as drawn and the PDF written (golem-driver ADR 0002).
module Golem.Typeset.Draw
  ( renderPdfOutputsWithDiagnostics,
    PreparedPdf (..),
    PlatePdf (..),
    finishingPlatesOf,
    SourceMapUse (..),
    preparePdfOutputsTimed,
    preparePdfOutputsWithSourceMapTimed,
    PdfFontUse (..),
    RenderedPdf,
    renderPdfOutputsWithVersions,
    renderPdfOutputsWithVersionsTimed,
    renderNamedPdfOutputs,
    renderNamedPdfOutputsWithSourceMap,
    PdfComposition,
    preparePdfComposition,
    prepareGalleyPdfWithCache,
    headingLevelJump,
    masterFlowText,
    fitCharacterDiagnostics,
    inlineFontDiagnostics,
    orphanErrors,
    linkDestinationErrors,
    folioText,
    pdfPageLabels,
    PageDrawn (..),
    GlyphUse (..),
    OutlineStatus (..),
    collectGlyphMaps,
    trackingAfter,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent.MVar (modifyMVar, newMVar)
import Control.DeepSeq (NFData (..))
import Control.Exception (IOException, try)
import Control.Monad (forM, join)
import Data.Bifunctor (bimap, first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isSpace)
import Data.Containers.ListUtils (nubOrd, nubOrdOn)
import Data.Either (fromLeft, lefts)
import Data.Foldable (toList)
import Data.IORef (IORef, readIORef, writeIORef)
import Data.IntSet qualified as IntSet
import Data.List (groupBy, mapAccumL, nub, nubBy, partition, sortOn, zip4)
import Data.List.NonEmpty (NonEmpty ((:|)))
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Ratio (denominator)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time.Calendar (toGregorian)
import GHC.Conc (pseq)
import GHC.Generics (Generic)
import Golem.Assemble (Book (..), SeparatorAppearance (..), SeparatorStroke (..), TocEntry (..), tocWithinDepth)
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.Count (IrCount)
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR
import Golem.Font (GlyphOutline (..), NonOutlineGlyph (..), OutlineSegment (..))
import Golem.Geometry qualified as G
import Golem.Layout.Code
import Golem.Layout.FreeGeometry (faceOffset)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.PageLabel
import Golem.Layout.Paginate
import Golem.Layout.Ruby (RubyKind (..), RubyPlacement (..), baseGaps, placeRubyAtEdges, rubyStyleWith, segmentGap, thousandths, trackInside, unitGaps)
import Golem.LayoutSpec (HiddenFolioGeometry (..), MasterGeometry (..), PageAnchor (..), PageGeometry (..), Rect (..), Side (..), baselineRatio, columnsFor, runningHeadBaselines, sidenoteAreaFor, typeAreaFor)
import Golem.LayoutSpec qualified as LS
import Golem.Length
  ( Sp (..),
    zwToSp,
  )
import Golem.Math.Layout qualified as ML
import Golem.Numerals.Format (Unwritable (..))
import Golem.Numerals.Notation (notationName, writeNumber)
import Golem.Pdf qualified as P
import Golem.Pdf.Split (Repaint (..), onePlate, withoutPlates)
import Golem.Preflight (OverfullLine (..), overfullLine, printImageNotice, splitFaults)
import Golem.Preflight.PageRuns (PageRuns, moveRuns, packRuns)
import Golem.Preflight.Rules (finishingRoles)
import Golem.Preflight.View qualified as V
import Golem.Project
import Golem.Project.Die (dieLineWeight, dieLines, mapPath, mirrorDie)
import Golem.Project.Feature
  ( Feature (..),
    FeatureSite (..),
  )
import Golem.Project.Style.Die (diePlate, styleDie)
import Golem.Project.Style.Folds (foldsOf, writesFolds)
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Resolve (TableRules (..), charSizeSource)
import Golem.Project.Style.Types (CharStyleDef (..), Composition (..), FontRole (..), FrameDef (frYBaseline), FrameXFrom (..), GradientDef, Grid (..), GridAlignment (..), HiddenFolio (..), LineStyleDef (..), MasterDef (..), Page (..), ParaStyleDef (..), PathDef (..), PrintPaint (..), PrintPlate (..), RuleSpec (..), RuleStyle (..), Style (..), Swatch (..), dimToSp, foldMarksOf, gradientStops)
import Golem.Resident qualified as R
import Golem.Syntax
import Golem.Syntax.Span (verbatimOrigins)
import Golem.Syntax.Text (tshow)
import Golem.Tikz.IR (TikzFigure)
import Golem.Typeset.BookPages (BookPages, bookPages, shownPages)
import Golem.Typeset.Box (BoxPaint (..), boxAreaAt, boxMarks, headingBoxAcross)
import Golem.Typeset.ColourGlyph (ColourDrawing (..), ColourIssue (..), ColourKind (..), Placement (..), drawColourGlyph, subpaths)
import Golem.Typeset.Counts (drawCounts, serializeCounts)
import Golem.Typeset.DrawingLabel (DrawingPart (..), LabelGlyph (..), Matrix6, PartText (..), SetLabel (..), drawingParts, labelMarks, labelOverflows, labelPaints, unoutlined)
import Golem.Typeset.Flatten (GroundIssue (..), flattenContents)
import Golem.Typeset.Flow.Build (fitCharacterWarnings, layoutPdf, layoutPdfCached, layoutPrintPdfCached)
import Golem.Typeset.Flow.Figures (figureBlocks, figureRectAt, halftonePlacements, imageRect, loadIntent, loadScreenFigures, pageFigureRects, pageFigureSize, pdfXPeople, turnedFrame)
import Golem.Typeset.Flow.Frames (bodyAreaGeometry, frameShapeOf, layoutPaths, masterFrameRect)
import Golem.Typeset.Flow.Geometry (checkedGeometry, columnSetRects, dashInkNotices, kentenGlyphDiagnostics, kernAdvanceDiagnostics, layoutLines, pageColumnSet, punctuationInkNotices)
import Golem.Typeset.Flow.Heads (MasterLine (..), bookNumberedTitle, coveredByFigure, drawsFolio, folioInlines, hiddenFolios, layoutLabels, masterLine, masterLook, naturalLine, pageBodyFrames, pageMasterNames, pageStarts, pagesOf, pagesWithFolio, runningHeadNotices, runningHeads)
import Golem.Typeset.Flow.Notes (gridLine, sidenoteMetrics)
import Golem.Typeset.Flow.Types (BoxInfo (..), CodeCaption (..), CodeInfo (..), DestAnchor (..), FigurePart (..), FrameImage (..), PageFigure (..), PartLine (..), PdfLayout (..), PlacedFigure (..), PlacedFrame (..), PlacedSidenote (..), RuledInfo (..), SetLine (..), TableGeometry (..), TocPage (..), Unit (..), UnitKind (..), figureSite, rubyStyleOf, unitEnv, unitSite)
import Golem.Typeset.Flow.Units (isLatin)
import Golem.Typeset.FoldMarks (foldShape)
import Golem.Typeset.Fonts
import Golem.Typeset.ForcePrint (ForceCode, splitForced)
import Golem.Typeset.Galley (GalleyDrawn (..), GalleyLine (..), GalleyMark (..), GalleyOverlay (..), GalleyTicket (..), galleyMarks)
import Golem.Typeset.GlyphRuns (glyphRuns)
import Golem.Typeset.GlyphUse
import Golem.Typeset.Label (Placed (..))
import Golem.Typeset.Math (inlineMathBoxOf, mathBoxSourceText, mathFontOf, undecidedGlyphs)
import Golem.Typeset.Overhang (kentenAcross, kentenOverhang, rubyAcross, rubyOverhang)
import Golem.Typeset.PageSummary
import Golem.Typeset.PdfColor (repaintPlates)
import Golem.Typeset.PlainRun (DrawnUse (..), PlainBox, PlainLine (..), glyphUses, phoneticCharacter, plainBox, plainReplacements, plainRows)
import Golem.Typeset.Positioned qualified as Positioned
import Golem.Typeset.RubyExtent (dropsRubyBase)
import Golem.Typeset.RuleShape (BandSide (..), ShapeDrawn (..), bandShape, pathExtent, pathFillMarks, pdfSwatch, ruleMarks, ruleShape, ruleShapes, ruleThinnest, shapeMarks)
import Golem.Typeset.Structure (linksOfLeaves, readingLeaves, structureTree, withRubySpeech)
import Golem.Typeset.Svg (paintSwatch)
import Golem.Typeset.Tcy (TcyFit (..), squeezed, tcyFit, trackedAdvances)
import Golem.Typeset.TextLayer (ClusterPart (..), actualTextForCluster, toUnicodeOf)
import Golem.Typeset.Tikz (mathGlyphs, tikzFigureLabelTexts, tikzFigureMarks, tikzOverfulls)
import Golem.Typeset.Timings (StageRunner (..), TimingsObserver, TimingsPhase (..), TimingsTarget (..), observeSpan, stagesFor)
import Golem.Typeset.WrapMark (wrapMarkFills, wrapMarkPolygons, wrapMarkSwatch)
import Golem.Unicode.FontMatch (isEmojiCluster)
import Golem.Unicode.Grapheme (graphemeClusters)
import Golem.Unicode.Undecided (isUndecided, withQuestionMarks)
import Text.Printf (printf)
import System.IO.Unsafe (unsafePerformIO)

{- | The PDFs of one layout (root ADR 0431): that for print, written when
@printed@, and that for the screen, with the PDF/UA of [targets.pdf-screen],
when it is given; without the PDF for print, its output intent is not read
and its bytes are not written. With them, the notices of the layout
(G07030), the view of the PDF that golem preflight checks (golem-cli ADR
0006) and where each page starts in the source (docs/adr ADR 0195); or the
errors that stopped it. The third argument is the version of Golem, for the
Producer and the instance ID (docs/adr/0192). The view is lazy: golem
build forces only the characters of its pages, for G08100 (docs/adr 0081).
-}
type RenderedPdf = (ByteString, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe ByteString)

data PdfFontUse = PdfFontUse
  { pfuScreen :: !Bool,
    pfuRole :: !Text,
    pfuPath :: !FilePath,
    pfuWhole :: !Bool,
    -- | the font is not embedded but draws colour glyphs as images (root ADR 0596)
    pfuColourImages :: !Bool
  }
  deriving stock (Eq, Ord, Show)

{- | The faces that a PDF embeds, for each role that draws them, and those that
it draws as images of colour glyphs (root ADR 0591, root ADR 0596).
-}
pdfFontUses :: LoadedFonts -> Bool -> Map P.FontRef (Set.Set Text) -> Map P.FontRef (Either e (P.Font, Bool)) -> Map P.FontRef (Set.Set Text) -> [PdfFontUse]
pdfFontUses fonts screen roles embedded colourImages =
  nubOrd $
    [ PdfFontUse screen role (pathOf k) whole False
    | (font@(P.FontRef k), Right (_, whole)) <- Map.toList embedded,
      role <- maybe ["body"] Set.toList (Map.lookup font roles)
    ]
      <> [PdfFontUse screen role (pathOf k) False True | (P.FontRef k, rs) <- Map.toList colourImages, role <- Set.toList rs]
  where
    pathOf k = fst (lfFaceFile fonts (k `div` 2))

-- | The PDFs, with the errors the caller found while reading output settings.
renderPdfOutputsWithDiagnostics :: Bool -> Maybe (Maybe PdfUaPart) -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] RenderedPdf)
renderPdfOutputsWithDiagnostics printed screen = renderPdfOutputsWithVersions printed screen (Pdf16, Pdf17)

-- | The prepared PDFs serialized into memory.
inMemoryPdfs :: IO (Either [Diagnostic] ((PreparedPdf, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe PreparedPdf), [PdfFontUse])) -> IO (Either [Diagnostic] RenderedPdf)
inMemoryPdfs = fmap (fmap (inMemory . fst))
  where
    inMemory (output, notices, view, starts, screenOutput) =
      (pdfBytes output, notices, view, starts, pdfBytes <$> screenOutput)

-- | One PDF, ready to serialize either into memory or directly to a file.
data PreparedPdf = PreparedPdf
  { pdfBytes :: ByteString,
    writePdfToFile :: FilePath -> IO (),
    -- | what making 'pdfBytes' goes through, only for the detailed timings: it writes the PDF once more in memory (root ADR 0831)
    pdfCounts :: [IrCount],
    -- | the pages of what is in the book, of a PDF prepared for a source map (root ADR 0830)
    pdfBookPages :: !(Maybe BookPages),
    -- | the PDFs of the plates of finishing written apart from the PDF for print, or why they cannot be (root ADR 0840)
    pdfPlates :: Either [Diagnostic] [PlatePdf]
  }

-- | The PDF of one plate of finishing, and the pages of the PDF for print that its pages are of (root ADR 0840).
data PlatePdf = PlatePdf
  { ppNumber :: !Int,
    ppName :: !Text,
    ppRole :: !Text,
    ppPages :: ![Int],
    ppBytes :: ByteString
  }

{- | Prepare the PDFs without serializing them before the caller has checked
the diagnostics, with the fonts that each PDF embeds (root ADR 0591). The
errors of @forced@ are passed as warnings with the notices (root ADR 0798).
-}
preparePdfOutputsTimed :: Set.Set ForceCode -> Maybe TimingsObserver -> Maybe PdfComposition -> Bool -> Maybe (Maybe PdfUaPart) -> (PdfVersion, PdfVersion) -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] ((PreparedPdf, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe PreparedPdf), [PdfFontUse]))
preparePdfOutputsTimed = preparePdfOutputsWithSourceMapTimed NoSourceMap

-- | Whether a source map is made of the print PDF (root ADR 0823). It does not change the PDF (root ADR 0868).
data SourceMapUse = NoSourceMap | WithSourceMap
  deriving stock (Eq, Show)

-- | Prepare the PDFs whose print output will include a source map (root ADR 0823).
preparePdfOutputsWithSourceMapTimed :: SourceMapUse -> Set.Set ForceCode -> Maybe TimingsObserver -> Maybe PdfComposition -> Bool -> Maybe (Maybe PdfUaPart) -> (PdfVersion, PdfVersion) -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] ((PreparedPdf, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe PreparedPdf), [PdfFontUse]))
preparePdfOutputsWithSourceMapTimed sourceMap forced obs shared printed screen (printVersion, screenVersion) = renderPdfOutputsTimed obs shared (PdfOutputs printed screen printVersion screenVersion Nothing forced sourceMap)

-- | Write the selected PDFs with the resolved print and screen versions, in that order.
renderPdfOutputsWithVersions :: Bool -> Maybe (Maybe PdfUaPart) -> (PdfVersion, PdfVersion) -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] RenderedPdf)
renderPdfOutputsWithVersions = renderPdfOutputsWithVersionsTimed Nothing

-- | 'renderPdfOutputsWithVersions' with an optional timings observer (root ADR 0683).
renderPdfOutputsWithVersionsTimed :: Maybe TimingsObserver -> Bool -> Maybe (Maybe PdfUaPart) -> (PdfVersion, PdfVersion) -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] RenderedPdf)
renderPdfOutputsWithVersionsTimed obs printed screen versions diagnostics version provider input = inMemoryPdfs (preparePdfOutputsTimed Set.empty obs Nothing printed screen versions diagnostics version provider input)

{- | The galley (root ADR 0662): the PDF of the layout of the input, with
the line numbers and the redlines of the overlay drawn over its pages.
-}

-- | 'prepareGalleyPdfWithCache' prepares a galley PDF with an optional chapter-level cache directory and reports its embedded fonts (root ADR 0662, root ADR 0591).
prepareGalleyPdfWithCache :: Maybe FilePath -> GalleyOverlay -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] ((PreparedPdf, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe PreparedPdf), [PdfFontUse]))
prepareGalleyPdfWithCache cacheDir overlay = renderPdfOutputsTimedCached cacheDir Nothing Nothing (PdfOutputs True Nothing Pdf16 Pdf17 (Just overlay) Set.empty NoSourceMap) []

-- | A composition shared by outputs whose layout inputs, including marks, agree.
data PdfComposition = PdfComposition
  { compositionFonts :: IO (Either [Diagnostic] (LoadedFonts, Maybe InlineFontCheck)),
    compositionLayout :: Bool -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] PdfLayout)
  }

{- | Prepare the shared font and layout actions on first use. A print-only
image check can fail before composition while the screen remains usable.
-}
preparePdfComposition :: Maybe TimingsObserver -> Bool -> Bool -> FontProvider -> PdfInput -> IO PdfComposition
preparePdfComposition obs wantPrint wantScreen provider input = do
  let pdfTargets = [TTargetPdf | wantPrint] <> [TTargetPdfScreen | wantScreen]
  fonts <- memoPdfAction (observeSpan obs PhasePdfFonts pdfTargets (loadPdfFontsWithChecks provider inp))
  layout <- memoPdfActionWith $ \(geom, loaded) -> observeSpan obs PhasePdfLayout pdfTargets $ do
    let stages = stagesFor obs pdfTargets
    laid <- (if wantPrint then layoutPrintPdfCached else layoutPdfCached) stages Nothing inp geom loaded
    case laid of
      Left ds
        | wantPrint && wantScreen && any ((`elem` [DiagnosticCode "G07154", DiagnosticCode "G08160"]) . diagCode) ds ->
            (,ds) <$> layoutPdfCached stages Nothing inp geom loaded
      _ -> pure (laid, [])
  pure $
    PdfComposition fonts $ \printed geom loaded -> do
      (laid, printStops) <- layout (geom, loaded)
      pure (if printed && not (null printStops) then Left printStops else laid)
  where
    inp = codeInput input

memoPdfAction :: IO a -> IO (IO a)
memoPdfAction action = ($ ()) <$> memoPdfActionWith (const action)

memoPdfActionWith :: (a -> IO b) -> IO (a -> IO b)
memoPdfActionWith action = do
  cached <- newMVar Nothing
  pure $ \arg -> modifyMVar cached $ \case
    Just result -> pure (Just result, result)
    Nothing -> do
      result <- action arg
      pure (Just result, result)

{- | Which PDFs are written from one layout (root ADRs 0431, 0686):
that for print, that for the screen with its PDF/UA, their versions, the
overlay of the galley and the errors passed (root ADR 0798).
-}
data PdfOutputs = PdfOutputs !Bool !(Maybe (Maybe PdfUaPart)) !PdfVersion !PdfVersion !(Maybe GalleyOverlay) !(Set.Set ForceCode) !SourceMapUse

{- | G07144 of a book (root ADR 0466) for golem check: its fonts loaded and
its paragraphs composed, without the pages; nothing when the geometry or
the fonts stop the PDF, which the PDF reports itself.
-}
fitCharacterDiagnostics :: FontProvider -> PdfInput -> IO [Diagnostic]
fitCharacterDiagnostics provider input = case checkedGeometry inp of
  Left _ -> pure []
  Right geom -> either (const []) (fitCharacterWarnings inp geom) <$> loadPdfFonts provider inp
  where
    inp = codeInput input

{- | Check the font which composition selects, including Unicode font rules
and local styles. Books without font requests need no extra layout.
-}
inlineFontDiagnostics :: FontProvider -> PdfInput -> IO [Diagnostic]
inlineFontDiagnostics provider input
  | ([], _, False) <- bookFontControls (piBook inp), not (compNestedKagiShort (stComposition (piStyle inp))) = pure []
  | otherwise = case checkedGeometry inp of
      Left _ -> pure []
      Right geom -> do
        loaded <- loadPdfFontsWithChecks provider inp
        case loaded of
          Left ds -> pure ds
          Right (_, Nothing) -> pure []
          Right (fonts, Just validate) -> do
            laid <- layoutPdf inp geom fonts
            pure (either (const []) (inlineErrors (pgVertical geom) fonts validate) laid)
  where
    inp = codeInput input

inlineErrors :: Bool -> LoadedFonts -> InlineFontCheck -> PdfLayout -> [Diagnostic]
inlineErrors vertical fonts validate layout =
  nubOrd (concatMap (inLine vertical) body <> frames)
  where
    body =
      layoutLines layout
        <> [ptLine l | caption <- Map.elems (plTableCaptions layout), l <- ccLines caption]
        <> [ptLine l | code <- Map.elems (plCodes layout), l <- ciCaption code]
    frames = concat [inLine (pfrVertical frame) (slLine line) | fs <- Map.elems (plFrames layout), frame <- fs, (_, line) <- pfrLines frame]
    inLine v line =
      concat
        [ if boxKind c `elem` [KindRuby, KindGroupRuby]
            then concat [at v look t | (t, look) <- rubyBaseUnits (bcLook c) (bcBaseLooks c) (T.takeWhile (/= '|') (bcText c))]
            else at (v && boxKind c /= KindRotated && not (isSidewaysUnit v c)) (bcLook c) (bcText c)
        | Box _ c <- lineItems (flattenLine line)
        ]
    at v look t
      | null (lkAxisSettings look), Nothing <- lkInlineGlyph look = []
      | otherwise =
          concat
            [ validate (chosen {shVertical = v}) text
            | (role, text, _) <- runsOf fonts look t,
              Just (c, _) <- [T.uncons text],
              let shaped = shapingForFonts fonts v look c
                  chosen = case lkInlineGlyph look of
                    Just CidRequest {} -> shaped
                    _ -> shaped {shRole = role}
            ]

-- | The logical lines before wrapping and the line boxes composed in the master flow.
masterFlowText :: FontProvider -> PdfInput -> IO (Either [Diagnostic] ([Text], Integer))
masterFlowText provider input = case checkedGeometry inp of
  Left ds -> pure (Left ds)
  Right geom -> do
    loaded <- loadPdfFonts provider inp
    case loaded of
      Left ds -> pure (Left ds)
      Right fonts -> fmap counts <$> layoutPdf inp geom fonts
  where
    inp = codeInput input
    counts layout =
      let units = map snd (plUnits layout)
          blank = sum [toInteger n | Unit {uKind = UBlank n} <- units]
          boxes =
            Map.size (plLines layout)
              + sum (map length (Map.elems (plTableLines layout)))
              + sum (map (length . pfCaption) (Map.elems (plFigures layout)))
              + sum (map (length . ccLines) (Map.elems (plTableCaptions layout)))
              + sum [length (ciCaption code) | (i, code) <- Map.toList (plCodes layout), i == ciFirst code]
       in (concatMap (logicalLines (plFlowEnv layout)) units, toInteger boxes + blank)
    logicalLines flow unit = case uKind unit of
      UBlank n -> replicate (fromIntegral n) ""
      UFigure fig -> concatMap (concatMap paragraph . blockInlineLists) (figCaption fig)
      UCode _ code -> maybe [] paragraph (codeCaption code) <> map clText (codeLines code)
      UTable table -> concatMap paragraph (maybe [] pure (tableCaption table) <> tableHeader table <> concat (tableRows table))
      UPara {} -> paragraph (uInlines unit)
      UTerm {} -> paragraph (uInlines unit)
      UHeading {} -> paragraph (uInlines unit)
      UNotesTitle {} -> paragraph (uInlines unit)
      UTocEntry {} -> paragraph (uInlines unit)
      UIndexEntry {} -> paragraph (uInlines unit)
      _ -> []
      where
        -- A paragraph with no text of its own in the master flow (only a
        -- sidenote, say) is not an explicit empty line (Golem ADR 0355).
        paragraph inls = case displayedInlines (unitEnv flow unit) inls of
          t
            | T.null t -> []
            | otherwise -> T.splitOn "\n" t

{- | 'renderPdfOutputsWithDiagnostics' for the PDFs of 'PdfOutputs', with the PDF for the
screen last (root ADR 0431).
-}
renderPdfOutputsTimed :: Maybe TimingsObserver -> Maybe PdfComposition -> PdfOutputs -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] ((PreparedPdf, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe PreparedPdf), [PdfFontUse]))
renderPdfOutputsTimed = renderPdfOutputsTimedCached Nothing

renderPdfOutputsTimedCached :: Maybe FilePath -> Maybe TimingsObserver -> Maybe PdfComposition -> PdfOutputs -> [Diagnostic] -> Text -> FontProvider -> PdfInput -> IO (Either [Diagnostic] ((PreparedPdf, [Diagnostic], V.View, [Maybe (FileId, Int)], Maybe PreparedPdf), [PdfFontUse]))
renderPdfOutputsTimedCached cacheDir obs shared (PdfOutputs printed screen printVersion screenVersion galley forced sourceMap) diagnostics version provider inp0 =
  let pdfTargets = [TTargetPdf | printed] <> [TTargetPdfScreen | isJust screen]
   in observeSpan obs PhasePdfPrepare pdfTargets $ case (nub (diagnostics <> declarationErrors printed screen inp), checkedGeometry inp) of
        (ds, Left gs) -> pure (Left (ds <> gs))
        (ds@(_ : _), Right _) -> pure (Left ds)
        ([], Right geom) -> do
          lf <- maybe (observeSpan obs PhasePdfFonts pdfTargets (loadPdfFontsWithChecks provider inp)) compositionFonts shared
          case lf of
            Left ds -> pure (Left ds)
            Right (fonts, validate) -> do
              -- a missing profile is reported before any time is spent on the layout (golem-project ADR 0004);
              -- the PDF for the screen alone has no output intent (root ADR 0431)
              li <- if printed then observeSpan obs PhasePdfIntent [TTargetPdf] (loadIntent inp) else pure (Right Nothing)
              case li of
                Left ds -> pure (Left ds)
                Right intent -> do
                  laid <- maybe (observeSpan obs PhasePdfLayout pdfTargets ((if printed then layoutPrintPdfCached else layoutPdfCached) (stagesFor obs pdfTargets) cacheDir inp geom fonts)) (\c -> compositionLayout c printed geom fonts) shared
                  -- the errors of the glyphs and axes stop the PDF; G08138, a warning, goes with the notices (root ADR 0632)
                  let inlineChecks layout = maybe [] (\checkFonts -> inlineErrors (pgVertical geom) fonts checkFonts layout) validate
                  -- a kenten shape the font has no glyph for stops the PDF (G08009, golem-driver ADR 0019)
                  case laid of
                    Left ds -> pure (Left ds)
                    -- G07110: a page its section cannot number, and G07106: a folio its format cannot write,
                    -- stop the PDF before the folios are drawn (docs/adr/0213, docs/adr/0260)
                    Right layout | ds@(_ : _) <- sectionErrors inp layout <> folioErrors inp geom layout -> pure (Left ds)
                    Right layout | ds@(_ : _) <- filter isError (inlineChecks layout) -> pure (Left ds)
                    Right layout | ds@(_ : _) <- kernAdvanceDiagnostics (pgVertical geom) fonts layout <> kentenGlyphDiagnostics (piStyleFile inp) (pgVertical geom) fonts layout -> pure (Left ds)
                    Right layout -> do
                      screened <- if printed then observeSpan obs PhasePdfHalftone [TTargetPdf] (halftonePlacements geom (piStyle inp) intent layout) else pure (Right (Map.empty, []))
                      case screened of
                        Left ds -> pure (Left ds)
                        Right (halftones, moireNotices) -> do
                          -- the figures of the PDF for the screen in the colours of HTML (root ADR 0445)
                          screenFigures <- maybe (pure Map.empty) (const (loadScreenFigures inp)) screen
                          let primaryTargets = [TTargetPdf | printed] <> [TTargetPdfScreen | not printed && isJust screen]
                          primaryView <- drawView obs primaryTargets layout (writeDocumentViewWith sourceMap galley printed version printVersion (PrintPdf halftones) inp geom fonts layout intent)
                          screenView <- sequenceA [drawView obs [TTargetPdfScreen] layout (writeDocumentView NoSourceMap False version screenVersion (ScreenPdf ua screenFigures) inp geom fonts layout Nothing) | Just ua <- [screen]]
                          let (used, roles, printStops, overfull, missingFeatures, colourImages, finish, firstUses, _) = primaryView
                              (stops, passed) = force (nub ((if printed then printStops else []) <> concat [st | (_, _, st, _, _, _, _, _, _) <- screenView]))
                          {- G07104 stops the PDF/A-2a before its fonts are embedded (docs/adr ADR 0183);
                          G07107, content drawn but not in the structure tree, stops every PDF (docs/adr ADR 0216),
                          and so does G07120, a link or a bookmark whose destination is not drawn (docs/adr/0267) -}
                          if not (null stops)
                            then pure (Left (stops <> passed))
                            else do
                              -- the fonts are subset and embedded here, at the writing edge (docs/adr ADR 0034)
                              let embedWith = Map.traverseWithKey (\(P.FontRef k) gts -> lfEmbed fonts (k `div` 2) (odd k) gts)
                              embedded <- observeSpan obs PhasePdfEmbed primaryTargets (embedWith used)
                              -- the PDF for the screen embeds the glyphs it draws: those of the PDF for print, unless that draws hidden folios (root ADR 0431)
                              screenEmbedded <- forM screenView $ \(u, rs, _, _, _, ci, f, _, _) -> do
                                screenFonts <- if u == used then pure embedded else observeSpan obs PhasePdfEmbed [TTargetPdfScreen] (embedWith u)
                                pure (screenFonts, rs, ci, f)
                              -- G08134: a width or a vertical metric of the PDF/X-4 that is not a terminating decimal (golem-pdf ADR 0019)
                              let inexact = if printed && isJust intent && isNothing (piScope inp) then inexactMetrics fonts firstUses (Map.mapMaybe (either (const Nothing) (Just . fst)) embedded) else []
                              -- a face used horizontally and vertically is reported once
                              case force (nub (concat (lefts (concatMap Map.elems (embedded : [ef | (ef, _, _, _) <- screenEmbedded]))) <> inexact)) of
                                ([], passedMetrics) -> do
                                  let fontsOf = Map.mapMaybe (either (const Nothing) (Just . fst))
                                      screenRendered = [f (fontsOf e) | (e, _, _, f) <- screenEmbedded]
                                      (output, view) = finish (fontsOf embedded)
                                      screenOutput = fst <$> listToMaybe screenRendered
                                      uses = (if printed then pdfFontUses fonts False roles embedded colourImages else []) <> concat [pdfFontUses fonts True rs ef ci | (ef, rs, ci, _) <- screenEmbedded]
                                  -- G07101: dashes without ink (docs/adr ADR 0172)
                                  -- G07105: the lines past their measure, from the lines drawn, not from the view (docs/adr ADR 0210)
                                  -- G07109: the sections with no page (docs/adr/0260); G08103: the features the fonts do not have (docs/adr/0268)
                                  pure (Right ((output, fromLeft [] (pdfPlates output) <> passed <> passedMetrics <> plNotices layout <> sectionNotices inp layout <> runningHeadNotices inp geom fonts layout <> dashInkNotices (pgVertical geom) fonts layout <> punctuationInkNotices (pgVertical geom) fonts layout <> overfullWarnings overfull <> missingFeatures <> moireNotices <> inlineChecks layout, view, pageStarts layout, screenOutput), uses))
                                (ds, passedMetrics) -> pure (Left (ds <> passed <> passedMetrics))
  where
    inp = codeInput inp0
    -- the stops, and the errors that --force-print passes (root ADR 0798)
    force = splitForced (isJust (tgPdfA declared) || isJust (tgPdfUa declared)) forced
    declared = manifestTargets (projectManifest (piProject inp))

{- | G08134 (golem-pdf ADR 0019): the glyphs of the fonts of a PDF/X-4 whose
width in W, or whose vertical displacement or position vector in W2, is
not a terminating decimal in 1/1000 of the em. One for each face and
glyph, at the first character drawn with the glyph; DW2 counts as glyph
0, at the first character drawn with the vertical font. The faces in
order, then the glyphs.
-}
inexactMetrics :: LoadedFonts -> Map (P.FontRef, Int) SrcSpan -> Map P.FontRef P.Font -> [Diagnostic]
inexactMetrics fonts firstUses embedded =
  [ diagnostic "G08134" Error sp ("フォントの寸法をちょうどの値で書けません: " <> T.pack (fst (lfFaceFile fonts face)) <> " のグリフ " <> T.pack (show g))
  | ((face, g), sp) <- Map.toList (Map.fromListWith earlier found)
  ]
  where
    earlier a b = if spanOrder a <= spanOrder b then a else b
    spanOrder sp = (spanFile sp, spanStart sp)
    inexact v = not (terminating (denominator v))
    terminating d
      | even d = terminating (d `div` 2)
      | d `mod` 5 == 0 = terminating (d `div` 5)
      | otherwise = d == 1
    found =
      [ ((k `div` 2, g), sp)
      | (fontRef@(P.FontRef k), f) <- Map.toList embedded,
        let codeOf = Map.fromList [(lfCode fonts (k `div` 2) gid, gid) | ((r, gid), _) <- Map.toList firstUses, r == fontRef],
        (code, vs) <- [(c, [w]) | (c, w) <- P.fontWidths f] <> [(c, [a, b, d]) | P.fontVertical f, (c, (a, b, d)) <- P.fontVerticalMetrics f],
        any inexact vs,
        let g = Map.findWithDefault (fromIntegral code) code codeOf,
        Just sp <- [Map.lookup (fontRef, g) firstUses]
      ]
        <> [ ((k `div` 2, 0), sp)
           | (fontRef@(P.FontRef k), f) <- Map.toList embedded,
             P.fontVertical f,
             let (vy, w1) = P.fontDefaultVertical f,
             inexact vy || inexact w1,
             sp <- take 1 (sortOn spanOrder [s | ((r, _), s) <- Map.toList firstUses, r == fontRef])
           ]

{- | Write independent named PDFs from one composition. The caller groups
requests by the composition inputs (including whether there are crop marks).
The fonts of each PDF come with it (root ADR 0775).
-}
renderNamedPdfOutputs :: Maybe TimingsObserver -> PdfComposition -> Text -> PdfInput -> [(ResolvedPdfOutput, PdfInput)] -> IO [Either [Diagnostic] ((ByteString, [Diagnostic], V.View, [Maybe (FileId, Int)]), [PdfFontUse])]
renderNamedPdfOutputs = renderNamedPdfOutputsWithSourceMap NoSourceMap

-- | Prepare the named PDFs, publishing source maps for print variants when requested (root ADR 0823).
renderNamedPdfOutputsWithSourceMap :: SourceMapUse -> Maybe TimingsObserver -> PdfComposition -> Text -> PdfInput -> [(ResolvedPdfOutput, PdfInput)] -> IO [Either [Diagnostic] ((ByteString, [Diagnostic], V.View, [Maybe (FileId, Int)]), [PdfFontUse])]
renderNamedPdfOutputsWithSourceMap sourceMap obs composition version input = traverse render
  where
    inp = codeInput input
    printed = (== PdfBasePrint) . resolvedPdfBase
    targetOf setting = if printed setting then TTargetPdf else TTargetPdfScreen
    screenUa setting = if printed setting then Nothing else Just (resolvedPdfUa setting)
    render request@(setting, _) = observeSpan obs PhasePdfPrepare [targetOf setting] $ do
      attempt <- try (renderOutput request)
      pure $ case attempt of
        Left (err :: IOException) ->
          Left [diagnostic "G08143" Error (mkSpan (piStyleFile input) 0 0) ("PDF を書き出せません: " <> T.pack (show err))]
        Right rendered -> rendered
    renderOutput (setting, output) = case (declarationErrors (printed setting) (screenUa setting) output, checkedGeometry inp) of
      (ds, Left gs) -> pure (Left (ds <> gs))
      (ds@(_ : _), _) -> pure (Left ds)
      ([], Right geom) -> do
        intentResult <- if printed setting then observeSpan obs PhasePdfIntent [TTargetPdf] (loadIntent output) else pure (Right Nothing)
        case intentResult of
          Left ds -> pure (Left ds)
          Right intent -> do
            lf <- compositionFonts composition
            case lf of
              Left ds -> pure (Left ds)
              Right (fonts, validate) -> do
                laid <- compositionLayout composition (printed setting) geom fonts
                case laid of
                  Left ds -> pure (Left ds)
                  Right layout
                    | ds@(_ : _) <- sectionErrors inp layout <> folioErrors inp geom layout -> pure (Left ds)
                    | ds@(_ : _) <- filter isError (inlineChecks validate geom fonts layout) -> pure (Left ds)
                    | ds@(_ : _) <-
                        kernAdvanceDiagnostics (pgVertical geom) fonts layout
                          <> kentenGlyphDiagnostics (piStyleFile inp) (pgVertical geom) fonts layout ->
                        pure (Left ds)
                    | otherwise -> draw setting output intent geom fonts (inlineChecks validate geom fonts layout) layout
    inlineChecks validate geom fonts layout = maybe [] (\checkFonts -> inlineErrors (pgVertical geom) fonts checkFonts layout) validate
    draw setting output intent geom fonts inlineNotices layout = do
      let outputInput = codeInput output
          t = targetOf setting
      drawn <-
        if printed setting
          then observeSpan obs PhasePdfHalftone [TTargetPdf] (fmap (first PrintPdf) <$> halftonePlacements geom (piStyle outputInput) intent layout)
          else Right . (,[]) . ScreenPdf (resolvedPdfUa setting) <$> loadScreenFigures outputInput
      case drawn of
        Left ds -> pure (Left ds)
        Right (variant, notices) -> do
          view0 <- drawView obs [t] layout (writeDocumentView sourceMap (printed setting) version (resolvedPdfVersion setting) variant outputInput geom fonts layout intent)
          let (used, roles, stops, overfull, missingFeatures, colourImages, finish, firstUses, _) = view0
          if not (null stops)
            then pure (Left stops)
            else do
              embedded <- observeSpan obs PhasePdfEmbed [t] (Map.traverseWithKey (\(P.FontRef k) gts -> lfEmbed fonts (k `div` 2) (odd k) gts) used)
              let fontsOf = Map.mapMaybe (either (const Nothing) (Just . fst))
                  -- G08134 for a PDF/X-4 (golem-pdf ADR 0019), as in the unnamed PDF
                  inexact = if printed setting && isJust intent then inexactMetrics fonts firstUses (fontsOf embedded) else []
              case nub (concat (lefts (Map.elems embedded)) <> inexact) of
                ds@(_ : _) -> pure (Left ds)
                [] ->
                  let (prepared, view) = finish (fontsOf embedded)
                      layoutNotices =
                        plNotices layout
                          <> sectionNotices inp layout
                          <> runningHeadNotices inp geom fonts layout
                          <> dashInkNotices (pgVertical geom) fonts layout
                          <> punctuationInkNotices (pgVertical geom) fonts layout
                      uses = pdfFontUses fonts (not (printed setting)) roles embedded colourImages
                   in pure (Right ((pdfBytes prepared, layoutNotices <> overfullWarnings overfull <> missingFeatures <> notices <> inlineNotices, view, pageStarts layout), uses))

{- | The section of each page (docs/adr/0260), by its number: the last
section whose first page is the page or one before it. The pages before
every section belong to none.
-}
pageOwners :: PdfLayout -> Map Int Int
pageOwners layout = Map.fromList (go Nothing (pagesOf (plPages layout)))
  where
    go _ [] = []
    go owner ((p : _) : rest) =
      let owner' = listToMaybe (reverse (poSections p)) <|> owner
       in [(poNumber p, o) | Just o <- [owner']] <> go owner' rest
    go owner ([] : rest) = go owner rest

-- | The page-numbering of each chapter file that has one, by its place (docs/adr/0260).
sectionNumberings :: PdfInput -> [(Int, PageNumbering)]
sectionNumberings inp = [(i, n) | (i, Just n) <- zip [0 ..] (chapterNumberings (manifestChapters (projectManifest (piProject inp))))]

{- | G07110 (docs/adr/0260): for each section of a notation, the first of
its pages whose number the notation cannot write, at the value of its
style, in the order of the manifest. Pages without a folio are checked
too: their labels are written in the PDF.
-}
sectionErrors :: PdfInput -> PdfLayout -> [Diagnostic]
sectionErrors inp layout =
  [ diagnostic "G07110" Error (pnStyleSpan n) ("page-numbering の style " <> notationName nt <> " では、ノンブル " <> T.pack (show (plNumber l)) <> " を表せません（" <> T.pack (show p) <> " ページ）")
  | (i, n) <- sectionNumberings inp,
    Just nt <- [pnNotation n],
    (p, l) : _ <- [[(p, l) | (p, o) <- Map.toList owners, o == i, Just l <- [Map.lookup p labels], isNothing (writeNumber nt (plNumber l))]]
  ]
  where
    owners = pageOwners layout
    labels = layoutLabels inp layout

{- | G07109 (docs/adr/0260): a warning for each section that has no page,
because a later section starts on the same page or the book ends after
its break, at the value of its page-numbering, in the order of the manifest.
-}
sectionNotices :: PdfInput -> PdfLayout -> [Diagnostic]
sectionNotices inp layout =
  [ diagnostic "G07109" Warning (pnSpan n) "page-numbering のセクションにページがありません。後の項目のセクションが同じページから始まるか、本がこのセクションの改ページの後に終わっています"
  | (i, n) <- sectionNumberings inp,
    i `notElem` owned
  ]
  where
    owned = Map.elems (pageOwners layout)

{- | The ranges of the page labels of the PDF (docs/adr/0260): none when
every page is labelled its place in no notation; otherwise a range from
the first page and from each first page of a section, /D, /R or /r of the
notation, and a range of the prefix alone for each page of another notation.
-}
pdfPageLabels :: PdfInput -> PdfLayout -> [P.PageLabelRange]
pdfPageLabels inp layout
  -- the pages of a sheet drawn alone need not follow each other (root ADR 0830)
  | isJust (piScope inp) = [P.PageLabelRange i st prefix number | (i, l) <- zip [0 ..] (mapMaybe (`Map.lookup` labels) (shownPages inp layout)), let (st, prefix, number) = maybe (Nothing, withQuestionMarks (pageLabelText l), 1) (,"",plNumber l) (styleOf l)]
  | and [isNothing (plNotation l) && plNumber l == toInteger p | (p, l) <- Map.toList labels] = []
  | otherwise = go Nothing (Map.elems labels)
  where
    labels = layoutLabels inp layout
    firsts = [poNumber p | p <- plPages layout, not (null (poSections p))]
    styleOf l = case fmap notationName (plNotation l) of
      Nothing -> Just (Just P.LabelDecimal)
      Just "upper-roman" -> Just (Just P.LabelUpperRoman)
      Just "lower-roman" -> Just (Just P.LabelLowerRoman)
      Just _ -> Nothing
    go _ [] = []
    go prev (l : ls) = case styleOf l of
      Just st
        | prev == Just st && plIndex l `notElem` firsts -> go prev ls
        | otherwise -> P.PageLabelRange (plIndex l - 1) st "" (plNumber l) : go (Just st) ls
      Nothing -> P.PageLabelRange (plIndex l - 1) Nothing (pageLabelText l) 1 : go Nothing ls

-- | The text of the folio of a page ('folioInlines').
folioText :: Map Int PageLabel -> MasterGeometry -> Int -> Either Unwritable Text
folioText labels m n = foldMap inlineText <$> folioInlines False (mkSpan (FileId 0) 0 0) labels m n

{- | G07106 (docs/adr/0213): for each master page, the first page that
draws its folio and whose number the format of the folio cannot write, at
the value of the format in style.toml, in the order of those pages. The
number is the number of the page label, {n} in the notation of its
section; a number the notation of the section cannot write in {n} is
G07110 alone (docs/adr/0260).
-}
folioErrors :: PdfInput -> PageGeometry -> PdfLayout -> [Diagnostic]
folioErrors inp geom layout =
  [ diagnostic "G07106" Error (valueSpan name) ("[masters." <> name <> "] の folio の format " <> fmt <> " の {" <> uwSlot u <> "} では、ノンブル " <> T.pack (show (uwNumber u)) <> " を表せません")
  | (name, fmt, u) <- nubBy (\(a, _, _) (b, _, _) -> a == b) failing
  ]
  where
    failing =
      [ (name, fmt, u)
      | (p : _, Just (name, m)) <- zip (pagesOf (plPages layout)) (pageMasterNames inp geom layout),
        poNumber p `Set.member` numbered,
        Just (fmt, _) <- [mgFolio m],
        Left u <- [folioText labels m (poNumber p)],
        ":" `T.isInfixOf` uwSlot u
      ]
    numbered = pagesWithFolio inp geom layout
    labels = layoutLabels inp layout
    valueSpan name = fromMaybe (mkSpan (piStyleFile inp) 0 0) (manifestValueSpan (piStyleFile inp) (piStyleText inp) ["masters", name, "folio", "format"])

{- | G07107 (docs/adr ADR 0216): one error for the leaves drawn that the
structure tree has not, given in the order first drawn, at the place of
the first: the block of a leaf of a unit (by the units' spans), the note
of a leaf of a footnote or a sidenote, and the fallback (the start of
manifest.toml) for any other. None for no orphan.
-}
orphanErrors :: SrcSpan -> Map Int SrcSpan -> [P.LeafId] -> [Diagnostic]
orphanErrors fallback units = \case
  [] -> []
  ls@(P.LeafId site : _) ->
    [ diagnostic "G07107" Error (fromMaybe fallback (siteSpan site)) ("構造の木にない内容を描きました（" <> T.pack (show (length (nub ls))) <> " か所）。Golem の誤りです。この入力を添えて報告してください")
    ]
  where
    -- the places of 'unitSite', 'noteSite' and 'sidenoteSite' (golem-typeset's Flow)
    siteSpan = \case
      k : f : s : e : _ | k == -8 || k == -9, s >= 0, e >= s -> Just (mkSpan (FileId f) s e)
      i : _ | i >= 0 -> Map.lookup i units
      _ -> Nothing

{- | G07120 (docs/adr/0267): one error for the sources whose destinations
are not among those drawn, the links (their targets and sources, in the
order drawn) and then the entries of the table of contents, at the first of
them, with their number. None when every destination is drawn.
-}
linkDestinationErrors :: [(LinkTarget, SrcSpan)] -> [TocEntry] -> Map LinkDest d -> [Diagnostic]
linkDestinationErrors links entries dests = case unreached of
  [] -> []
  sp : _ -> [diagnostic "G07120" Error sp ("リンクの元かしおりの項目の行先が、描いたページにありません（" <> T.pack (show (length unreached)) <> " か所）。Golem の誤りです。この入力を添えて報告してください")]
  where
    unreached = nub ([sp | (LinkTo d, sp) <- links, Map.notMember d dests] <> [teSpan e | e <- entries, Map.notMember (DestHeading (teSpan e)) dests])

{- | G07105 (docs/adr ADR 0210): a warning for each line drawn past its
measure, with the message and the facts of G09013, on each page it is
drawn; G07122 in its place for a line whose overflow is measured at a box
of a range that does not break (docs/adr ADR 0272), its message naming
the range.
-}
overfullWarnings :: [(OverfullLine, OverflowAt)] -> [Diagnostic]
overfullWarnings os =
  [ (diagnostic code Warning (olSpan o) msg) {diagFacts = olFacts o}
  | (o, cause) <- os,
    let (code, msg) = case cause of
          OverflowNoBreak -> ("G07122", "改行しない範囲が行に収まりません。" <> olMessage o)
          -- a unit longer than the line, set whole past its end (root ADR 0602)
          OverflowUnit -> ("G07167", "一塊のインラインが行の先頭でも収まらないので、行からはみ出させました。" <> olMessage o)
          OverflowText -> ("G07105", olMessage o)
  ]

{- | What the box an overflow of a line is measured at is: of a range that
does not break (docs/adr ADR 0272), a unit (root ADR 0602), or other text.
-}
data OverflowAt = OverflowText | OverflowNoBreak | OverflowUnit
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The order of headings a PDF/UA output requires (root ADR 0183).
The document itself is level 0 before the first heading.
-}
declarationErrors :: Bool -> Maybe (Maybe PdfUaPart) -> PdfInput -> [Diagnostic]
declarationErrors printed screen inp =
  concat
    [ headingLevelJump before l sp
    | (printed && isJust pdfUa) || isJust (join screen),
      let levels = [(l, sp) | Document _ bs <- bookDocs (piBook inp), Block sp _ _ (Heading l _ _) <- blocksWithin bs],
      (before, (l, sp)) <- zip (0 : map fst levels) levels
    ]
  where
    pdfUa = tgPdfUa (manifestTargets (projectManifest (piProject inp)))

-- | One known pair of adjacent heading levels in PDF/UA.
headingLevelJump :: Int -> Int -> SrcSpan -> [Diagnostic]
headingLevelJump before level sp =
  [ diagnostic "G07103" Error sp ("PDF/UA では見出しの段を飛ばせません: " <> T.pack (show before) <> " から " <> T.pack (show level))
  | level > before + 1
  ]

-- | Every block in document order, with the blocks inside lists and figures.
blocksWithin :: [Block] -> [Block]
blocksWithin = concatMap $ \b ->
  b : case blockBody b of
    BulletList items -> blocksWithin (concatMap itemBlocks items)
    OrderedList items -> blocksWithin (concatMap itemBlocks items)
    DefList gs -> blocksWithin (concat (concatMap dgDefs gs))
    FigureBlock f -> blocksWithin (figCaption f)
    TocBlock _ held -> blocksWithin (toList held)
    _ -> []

{- | G07104 (docs/adr ADR 0183): each character of the private use area a
glyph of a PDF/A-2a stands for, once for each place in the source.
-}
privateUseErrors :: [(Text, SrcSpan)] -> [Diagnostic]
privateUseErrors = privateUseDiagnostics . privateUseCharacters

privateUseCharacters :: [(Text, SrcSpan)] -> [(Char, SrcSpan)]
privateUseCharacters uses = [(c, sp) | (t, sp) <- uses, c <- T.unpack t, privateCharacter c]

privateCharacter :: Char -> Bool
privateCharacter c = (c >= '\xE000' && c <= '\xF8FF') || (c >= '\xF0000' && c <= '\xFFFFD') || (c >= '\x100000' && c <= '\x10FFFD')

privateUseDiagnostics :: [(Char, SrcSpan)] -> [Diagnostic]
privateUseDiagnostics chars =
  [ diagnostic "G07104" Error sp (T.pack (printf "PDF/A-2a の PDF に私用領域の字は書けません: U+%04X" (fromEnum c)))
  | (c, sp) <- nubOrdOn id chars
  ]

{- | A line drawn, for the view of golem preflight (golem-cli ADR 0006): what
it is, its block, its face, and how far it sticks out of its measure and
where (docs/adr ADR 0210).
-}
data LineRec = LineRec
  { lrKind :: !Text,
    lrSpan :: !SrcSpan,
    lrRect :: !(Maybe Rect),
    lrOverfull :: !(Maybe (Sp, SrcSpan)),
    -- | the lines too long for their @text width@ in the pictures of TikZ on the line (root ADR 0805)
    lrPictureOverfulls :: ![(Sp, SrcSpan)],
    -- | the swatches of the backgrounds of inline code on the line (golem-driver ADR 0029)
    lrBackgrounds :: ![(P.Swatch, Rect)],
    {- | the rectangles of the links on the line, on the page, in the order of
    the line (docs/adr ADR 0182), each with the leaf of its first box (docs/adr
    ADR 0183) and the place of its first box in the source (docs/adr/0267)
    -} lrLinks :: ![(LinkTarget, Maybe Leaf, SrcSpan, Rect)],
    -- | the pictures of TikZ on the line, on the page, each with its leaf (root ADR 0786)
    lrPictures :: ![(Leaf, Rect)],
    {- | the underlines and strikethroughs of the line (docs/adr/0270): what
    golem preflight sees of them as rules, the kind, the band and the
    thinnest part, and the swatch of each
    -} lrDecorations :: ![(Text, Rect, Sp, Maybe P.Swatch)],
    {- | what the box the overflow of the line is measured at is: G07122 for
    a range that does not break (docs/adr ADR 0272), G07167 for a unit
    (root ADR 0602), G07105 otherwise
    -} lrOverfullNoBreak :: !OverflowAt,
    {- | the id of the line of the flow it is drawn for, where it can be the
    destination of a link (docs/adr/0267): not a line drawn again
    -} lrAnchor :: !(Maybe Int),
    {- | whether it is a line of a text frame across the gutter, on the page
    of its frame or drawn again on the other page of the spread (root ADR 0492)
    -} lrGutter :: !V.RuleGutter,
    -- | a line drawn again, as the header row of a table on a later page (root ADR 0663)
    lrCopy :: !Bool
  }

instance NFData LineRec where
  rnf (LineRec kind at rect overfull pictureOver backgrounds links pictures decorations noBreak anchor gutter copy) =
    maybe () (`seq` ()) rect
      `seq` rnf (kind, at, overfull, pictureOver, [(sw, box `seq` ()) | (sw, box) <- backgrounds])
      `seq` rnf [(target, leaf, sp, box `seq` ()) | (target, leaf, sp, box) <- links]
      `seq` rnf [(leaf, box `seq` ()) | (leaf, box) <- pictures]
      `seq` rnf [(name, box `seq` (), thin, swatch) | (name, box, thin, swatch) <- decorations]
      `seq` rnf (noBreak, anchor, gutter, copy)

-- | The clipped bounds and actual image rectangle of a drawn figure.
data DrawnFigure = DrawnFigure
  { dfClipped :: !Rect,
    dfPlaced :: !Rect,
    dfFigure :: !PlacedFigure
  }

instance NFData DrawnFigure where
  rnf (DrawnFigure clipped placed figure) = clipped `seq` placed `seq` rnf figure

-- | The source and displayed bounds of the original figure placement, and the rectangle it is drawn whole in.
figureView :: (Text -> [P.Swatch]) -> Rect -> Rect -> PlacedFigure -> V.ImageView
figureView paintsOf whole r pf = V.ImageView r (pfContent pf) (pfSpan pf) (pfSource pf) (isJust (pfTurn pf)) whole (paintsOf (pfSource pf)) r

frameImageView :: (Text -> [P.Swatch]) -> (FrameImage, PlacedFrame) -> V.ImageView
frameImageView paintsOf (fi, f) = let source = fst (fiKey fi) in V.ImageView (fiRect fi) (fiContent fi) (pfrSpan f) source False (fiRect fi) (paintsOf source) (maybe (fiRect fi) (cut (fiRect fi)) (pathExtent (fiClip fi)))
  where
    -- the part of the image inside its frame
    cut (Rect x y w h) (Rect u v a b) =
      let (left, bottom) = (max x u, max y v)
       in Rect left bottom (max 0 (min (x + w) (u + a) - left)) (max 0 (min (y + h) (v + b) - bottom))

-- | What one page draws.
data PageDrawn = PageDrawn
  { pdContent :: [P.Content],
    pdUses :: [DrawnUse],
    pdLines :: [(LineRec, [DrawnUse])],
    pdImages :: [DrawnFigure],
    -- | each with what it is to the gutter (root ADR 0492) and its swatch
    pdRules :: [(Text, Rect, Sp, V.RuleGutter, Maybe P.Swatch)],
    pdBlank :: Bool,
    pdNumber :: Int,
    pdBackgrounds :: [P.Swatch],
    -- | the rectangle round each fill (root ADR 0845)
    pdFills :: [Rect],
    -- | the links of the page, in the order drawn (docs/adr ADR 0182)
    pdLinks :: [(LinkTarget, Maybe Leaf, SrcSpan, Rect)],
    -- | the images of the frames of the page, each with its frame (root ADR 0527)
    pdFrameImages :: [(FrameImage, PlacedFrame)],
    -- | the column of each line of 'pdLines', from 1; nothing for a line outside the columns (root ADR 0663)
    pdLineColumns :: [Maybe Int],
    -- | the glyphs of the pictures of TikZ in blocks, also in 'pdUses'
    pdFigureUses :: [GlyphUse]
  }

instance NFData PageDrawn where
  rnf (PageDrawn content uses ls images rules blank number backgrounds fills links frameImages columns figureUses) =
    foldr seq () fills
      `seq` rnf (content, uses, ls, images)
      `seq` rnf [(name, box `seq` (), thin, gutter, swatch) | (name, box, thin, gutter, swatch) <- rules]
      `seq` rnf (blank, number, backgrounds, frameImages)
      `seq` rnf [(target, leaf, sp, box `seq` ()) | (target, leaf, sp, box) <- links]
      `seq` rnf (columns, figureUses)

-- Page-local products with no reference back to a GlyphUse.
data GlyphProducts = GlyphProducts
  { gpFontData :: GlyphMapPage,
    gpRoles :: Map P.FontRef (Set.Set Text),
    gpColourImages :: Map P.FontRef (Set.Set Text),
    gpSwatches :: [Text],
    gpPrivate :: [(Char, SrcSpan)],
    gpOutlines :: Set.Set OutlineStatus,
    gpColourIssues :: Set.Set (SrcSpan, ColourIssue),
    gpPresentation :: [Diagnostic],
    gpFeatures :: MissingFeatures,
    gpRuns :: !PageRuns,
    gpViews :: [V.GlyphView]
  }

forceGlyphProducts :: GlyphProducts -> ()
forceGlyphProducts (GlyphProducts font roles colours swatches private outlines issues presentation features runs views) =
  rnf (font, roles, colours, swatches, private)
    `seq` rnf (outlines, issues, presentation, features)
    `seq` runs
    `seq` foldr (\v z -> maybe () (\(name, c) -> name `seq` c `seq` ()) (V.gvColor v) `seq` z) () views

{- | Proof of concept (branch poc/resident-incremental): what every page is
drawn from, and what one page is. A page whose key is that of the build
before is not drawn again.
-}
data BookKey = BookKey Style PageGeometry LoadedFonts (Maybe P.MarkStyle) (Map FileId LocalStyles) (Set.Set FileId) Bool Bool ReadingsAs (Map Text ByteString) FileId Bool

sameBook :: BookKey -> BookKey -> Bool
sameBook (BookKey a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12) (BookKey b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 b12) =
  R.samePointer a3 b3 && a2 == b2 && a4 == b4 && (a6, a7, a8, a9, a11, a12) == (b6, b7, b8, b9, b11, b12) && a10 == b10 && R.same a5 b5 && R.same a1 b1

data PageKey = PageKey
  { pkPages :: [PageOutAt Sp],
    -- | the master page and the master frame of the page
    pkMaster :: Maybe (Maybe (Text, MasterGeometry), Maybe Text),
    -- | the running head, the label, the hidden folio, the paths, the frames and the sidenotes of the page
    pkHeads :: Maybe [[Inline]],
    pkLabel :: Maybe PageLabel,
    pkHidden :: Maybe [(Char, (Sp, Sp))],
    pkPaths :: Maybe [(LS.Shape, Maybe GradientDef)],
    pkFrames :: [Maybe [PlacedFrame]],
    pkSidenotes :: Maybe [PlacedSidenote],
    -- | of each line of the page: its block, whether it is drawn here first, its pitch
    pkPlaces :: [(Int, SrcSpan, Bool, Maybe Sp)],
    pkLines :: [(Int, SetLine)],
    pkTocPages :: [(Int, TocPage)],
    pkTableLines :: [(Int, [(Sp, SetLine)])],
    pkCaptions :: [(Int, CodeCaption)],
    pkHeadings :: [(Int, HeadingBlock)],
    pkHeadingBoxes :: [(Int, (BoxPaint, Sp))],
    pkCodes :: [(Int, CodeInfo)],
    pkSeparators :: [(Int, SeparatorAppearance)],
    pkNotes :: [(NoteId, [Line], SrcSpan)],
    pkInks :: [(Int, TableGeometry)],
    pkRules :: [(Int, RuledInfo)],
    pkBoxes :: [(Int, BoxInfo)],
    -- | the figures, without their images, whose digests are in the key of the book, and the numbers of their objects
    pkFigures :: [(Int, PlacedFigure)],
    pkObjects :: [(Maybe P.FormRef, Maybe P.ImageRef, Maybe TikzFigure, Maybe ((Rational, Rational), [Either P.FormRef (Matrix6, SetLabel)]))]
  }
  deriving stock (Eq)

pageKey :: DrawEnv -> Map Int (Maybe (Text, MasterGeometry), Maybe Text) -> [PageOutAt Sp] -> PageKey
pageKey env masters ps =
  PageKey
    { pkPages = map (\p -> p {poLabels = [], poMarks = [], poUnmet = [], poSections = []}) ps,
      pkMaster = Map.lookup n masters,
      pkHeads = Map.lookup n (deHeads env),
      pkLabel = Map.lookup n (deLabels env),
      pkHidden = Map.lookup n (deHidden env),
      pkPaths = Map.lookup n (deManuscriptPaths env),
      pkFrames = [Map.lookup m (plFrames layout) | m <- n : maybe [] pure (LS.spreadPartner (pgLayout (deGeom env)) (dePageCount env) n)],
      pkSidenotes = Map.lookup n (plSidenotes layout),
      pkPlaces = [(i, spanOfLine env i, Map.lookup i (deFirstPlace env) `elem` [Nothing, Just (n, c)], Map.lookup i (plLinePitches layout)) | (c, i) <- placed],
      pkLines = picked (plLines layout),
      pkTocPages = picked (plTocPages layout),
      pkTableLines = picked (plTableLines layout),
      pkCaptions = picked (plTableCaptions layout),
      pkHeadings = picked (plHeadings layout),
      pkHeadingBoxes = picked (plHeadingBoxes layout),
      pkCodes = picked (plCodes layout),
      pkSeparators = picked (plSeparatorRules layout),
      pkNotes = [(nid, Map.findWithDefault [] nid (deNoteBodies env), noteSpan env nid) | p <- ps, (nid, _, _) <- poFootnotes p],
      pkInks = [(i, v) | p <- ps, seg <- poTables p, let i = tsTable seg, Just v <- [Map.lookup i (deTableInks env)]],
      pkRules = [(i, v) | p <- ps, r <- poRules p, let i = prId r, Just v <- [Map.lookup i (plRules layout)]],
      pkBoxes = [(i, v) | p <- ps, b <- poBoxes p, let i = bsBox b, Just v <- [Map.lookup i (plBoxes layout)]],
      pkFigures = [(i, f {pfContent = P.SvgFigure (P.Drawing (0, 0) [] [] )}) | (i, f) <- figures],
      pkObjects = [(Map.lookup k (deFormRefs env), Map.lookup k (deFrameImageRefs env), Map.lookup (fst k) (deTikz env), Map.lookup (fst k) (deDrawings env)) | k <- [(pfSource f, pfPage f) | (_, f) <- figures] <> [fiKey i | Just fs <- [Map.lookup n (plFrames layout)], f <- fs, Just i <- [pfrImage f]]]
    }
  where
    layout = deLayout env
    n = maybe 0 poNumber (listToMaybe ps)
    placed =
      [ (poColumn p, i)
      | p <- ps,
        (_, slot) <- poSlots p,
        i <- case slot of
          SLine i -> [i]
          SFigure i -> [i]
          SWrapped i -> [i]
          SPageFigure i -> [i]
          SHeading i k -> take (max 1 k) [i ..]
          SCode i k _ -> take (max 1 k) [i ..]
      ]
    picked :: Map Int a -> [(Int, a)]
    picked m = [(i, v) | (_, i) <- placed, Just v <- [Map.lookup i m]]
    figures = picked (plFigures layout)

data PagesKept = PagesKept BookKey (Map P.FontRef (Map Int Text)) (Map Int (PageKey, (PageDrawn, GlyphProducts)))

pageMemory :: IORef (Maybe PagesKept)
pageMemory = R.newMemory Nothing
{-# NOINLINE pageMemory #-}

{- | The pages with what is read of them, those equal to the build before
taken from it. The content of a page depends on the ToUnicode entries of the
whole book too, which come from every page, so that is decided apart, as the
content is read: when the entries of a glyph of the page changed, its content
is drawn again.
-}
keptProducts :: ([PageOutAt Sp] -> PageKey) -> BookKey -> Map P.FontRef (Map Int Text) -> [([PageOutAt Sp], (PageDrawn, GlyphProducts))] -> [(PageDrawn, GlyphProducts)]
keptProducts keyOf book entries pages = unsafePerformIO $ do
  on <- R.keeps R.PartPages
  if not on
    then pure (P.parPages (map snd pages))
    else do
      before <- readIORef pageMemory
      let old = case before of
            Just (PagesKept book' entries' kept) | sameBook book' book -> Just (entries', kept)
            _ -> Nothing
          take1 (ps, fresh) =
            let key = keyOf ps
                n = maybe 0 poNumber (listToMaybe ps)
             in case old >>= \(entries', kept) -> (entries',) <$> Map.lookup n kept of
                  Just (entries', (key', (pd, products)))
                    | key == key' ->
                        (True, (n, (key', (pd {pdContent = if sameEntries entries' entries products then pdContent pd else pdContent (fst fresh)}, products))))
                  _ -> (False, (n, (key, fresh)))
          made = P.parPages (map ((\r@(_, (_, (key, (_, products)))) -> forceKey key `seq` products `seq` r) . take1) pages)
      R.count "pages" (length made)
      R.count "pagesKept" (length (filter fst made))
      R.noteChanged "pagesChanged" [n | (False, (n, _)) <- made]
      writeIORef pageMemory (Just (PagesKept book entries (Map.fromList (map snd made))))
      pure (map (snd . snd . snd) made)
  where
    -- no key may hold the layout of its build
    forceKey (PageKey a b c d e f g h i j k l m o p q r s u v w x y) =
      foldr seq () a `seq` b `seq` c `seq` d `seq` e `seq` f `seq` foldr seq () g `seq` h `seq` rnf i `seq` spine j `seq` spine k `seq` spine l `seq` spine m `seq` spine o `seq` spine p `seq` spine q `seq` spine r `seq` foldr (\(_, ls, sp) z -> foldr seq () ls `seq` sp `seq` z) () s `seq` spine u `seq` spine v `seq` spine w `seq` spine x `seq` foldr (\(a1, a2, a3, a4) z -> a1 `seq` a2 `seq` a3 `seq` a4 `seq` z) () y
    spine :: [(Int, a)] -> ()
    spine = foldr (\(i, v) z -> i `seq` v `seq` z) ()

-- | Whether the ToUnicode entries of the glyphs of a page are the same.
sameEntries :: Map P.FontRef (Map Int Text) -> Map P.FontRef (Map Int Text) -> GlyphProducts -> Bool
sameEntries before after products =
  and
    [ Map.lookup g was == Map.lookup g now
    | (font, glyphs) <- Map.toList (fst (gpFontData products)),
      let was = Map.findWithDefault Map.empty font before
          now = Map.findWithDefault Map.empty font after,
      g <- IntSet.toList (IntSet.fromList [g | (g, _, _) <- glyphs])
    ]

inkMemory :: IORef (Maybe ((Style, PageGeometry), LoadedFonts, Map Int (TableGeometry, [Maybe [(Sp, SetLine)]], TableGeometry)))
inkMemory = R.newMemory Nothing
{-# NOINLINE inkMemory #-}

-- | The inks of the tables, those of the lines of the build before taken from it.
keptInks :: (Style, PageGeometry) -> LoadedFonts -> Map Int [(Sp, SetLine)] -> (Int -> TableGeometry -> TableGeometry) -> Map Int TableGeometry -> Map Int TableGeometry
keptInks key fonts tableLines ink tables = unsafePerformIO $ do
  on <- R.keeps R.PartPages
  if not on
    then pure (Map.mapWithKey ink tables)
    else do
      before <- readIORef inkMemory
      let old = case before of
            Just (key', fonts', kept) | R.samePointer fonts fonts', key == key' -> kept
            _ -> Map.empty
          one i tg =
            let ls = [Map.lookup l tableLines | l <- [i .. i + tgLines tg - 1]]
             in case Map.lookup i old of
                  Just kept@(tg', ls', _) | tg == tg', ls == ls' -> kept
                  _ -> (tg, ls, ink i tg)
          made = Map.mapWithKey one tables
      writeIORef inkMemory (Just (key, fonts, made))
      pure (Map.map (\(_, _, tg) -> tg) made)

-- | Collects glyph uses, ToUnicode/embedded glyph entries, and first-use spans per page (root ADR 0726).
collectGlyphMaps ::
  [PageDrawn] ->
  ( Map P.FontRef [(Int, Text, ClusterPart)],
    Map P.FontRef [(Int, Text)],
    Map (P.FontRef, Int) SrcSpan
  )
collectGlyphMaps pages = glyphMapsFromPages (P.parPages (map summarize pages))
  where
    summarize pd =
      let kept = filter (not . drawnAsMarks . guOutlineStatus) (glyphUses (pdUses pd))
          !uMap = pageUsesMap kept
          !fMap = pageFirstUsesMap kept
       in uMap `pseq` fMap `pseq` (uMap, fMap)

glyphMapsFromPages ::
  [GlyphMapPage] ->
  (Map P.FontRef [(Int, Text, ClusterPart)], Map P.FontRef [(Int, Text)], Map (P.FontRef, Int) SrcSpan)
glyphMapsFromPages pageSummaries = (uses, used, firstUses)
  where
    uses = foldr (Map.unionWith (<>) . fst) Map.empty pageSummaries
    firstUses = foldl' (Map.unionWith (flip minSpan)) Map.empty (map snd pageSummaries)
    used =
      Map.map
        ( \gs ->
            let entries = toUnicodeOf gs
                entrySet = IntSet.fromList (map fst entries)
                allGlyphs = IntSet.fromList [g | (g, _, _) <- gs, g /= 0]
             in entries <> [(g, "") | g <- IntSet.toAscList (IntSet.difference allGlyphs entrySet)]
        )
        uses

pageUsesMap :: [GlyphUse] -> Map P.FontRef [(Int, Text, ClusterPart)]
pageUsesMap =
  foldl'
    (\m u -> Map.insertWith (<>) (guRef u) [(guGlyph u, guText u, guPart u)] m)
    Map.empty
    . reverse

pageFirstUsesMap :: [GlyphUse] -> Map (P.FontRef, Int) SrcSpan
pageFirstUsesMap =
  foldl'
    (\m u -> Map.insertWith minSpan (guRef u, guGlyph u) (guAt u) m)
    Map.empty

minSpan :: SrcSpan -> SrcSpan -> SrcSpan
minSpan a b = if (spanFile a, spanStart a) <= (spanFile b, spanStart b) then a else b

{- | What the drawing of a document shares: the input, the page geometry,
the fonts and the layout, and the values computed once from them. The
ToUnicode entries come from the glyphs of every page, so they are read
lazily while the pages are drawn.
-}
data DrawEnv = DrawEnv
  { deInput :: PdfInput,
    deGeom :: PageGeometry,
    deFonts :: LoadedFonts,
    deLayout :: PdfLayout,
    -- | the running head of each page (golem-driver ADR 0014)
    deHeads :: Map Int [[Inline]],
    -- | the column set of the page geometry; the pages of an index may set another (docs/adr ADR 0025)
    deBaseSet :: ColumnSetAt Sp,
    -- | the ToUnicode entries the marks are checked against for ActualText (golem-driver ADR 0030)
    deTextEntries :: Map P.FontRef (Map Int Text),
    -- | the lines of each footnote by its key (golem-driver ADR 0018)
    deNoteBodies :: Map NoteId [Line],
    {- | a and d of each table (golem-driver ADR 0031): the ink of the glyphs
    drawn in its cells, or the em box when none has ink
    -} deTableInks :: Map Int TableGeometry,
    -- | each digit of the hidden folio of each page and its point (golem-driver ADR 0021)
    deHidden :: Map Int [(Char, (Sp, Sp))],
    -- | the Form XObject of each file and page of the PDF figures (golem-pdf ADR 0008)
    deFormRefs :: Map (Text, Int) P.FormRef,
    -- | the drawings with labels by their sources: their sizes and their parts, what is between the labels as forms (root ADR 0808)
    deDrawings :: Map Text ((Rational, Rational), [Either P.FormRef (Matrix6, SetLabel)]),
    -- | the page and column where each line of the flow is first drawn (docs/adr ADR 0183)
    deFirstPlace :: Map Int (Int, Int),
    -- | the label of each page (docs/adr/0260)
    deLabels :: Map Int PageLabel,
    -- | the number of the pages of the book (root ADR 0492)
    dePageCount :: Int,
    -- | the paths of the manuscript on each page, in the order of the book (root ADR 0525)
    deManuscriptPaths :: Map Int [(LS.Shape, Maybe GradientDef)],
    -- | the image XObject of each PNG and JPEG image of the frames, by file and page (root ADR 0527)
    deFrameImageRefs :: Map (Text, Int) P.ImageRef,
    deConcealment :: !Bool,
    -- | whether the PDF is for the screen: colour glyph images at 300 dpi, not 600 (root ADR 0596)
    deScreen :: !Bool,
    deTikz :: Map Text TikzFigure,
    -- | whether the boxes that need no more than their glyphs are drawn in arrays
    dePlain :: !Bool,
    {- | whether the colour glyphs of emoji are flattened (color-glyphs =
    "flatten" of the PDF for print, root ADR 0644): each in its glyph box,
    and every glyph run with the box of its ink, so that the ground under
    a box is known
    -} deFlatten :: !Bool,
    deReadings :: !ReadingsAs
  }

-- | How the glyphs of the readings of ruby are drawn (root ADR 0888).
data ReadingsAs
  = -- | as leaves of the structure tree
    ReadingsSpoken
  | -- | as artifacts, but as leaves where PDFKit drops the base (root ADR 0891)
    ReadingsSilent
  | {- | as leaves, those to keep where PDFKit drops the base under their
    'keptReading': for pages that lose some of them before the others
    become artifacts
    -}
    ReadingsTracked
  deriving stock (Eq)

{- | The leaf that a reading to keep has until the pages have lost what they
do not show: no leaf of the tree has a number under 0 in its path.
-}
keptReading :: P.LeafId -> P.LeafId
keptReading (P.LeafId path) = P.LeafId (path <> [-1])

-- | The reading of a 'keptReading'.
readingKept :: P.LeafId -> Maybe P.LeafId
readingKept (P.LeafId path) = case reverse path of
  -1 : rest -> Just (P.LeafId (reverse rest))
  _ -> Nothing

{- | What the drawing of a document gives: the glyphs used in each font and
their text, the roles of each font, the errors that stop the PDF, the lines
past their measure, the notices, the roles of the fonts drawn as images,
the PDF and its view from the fonts embedded, the first use of each glyph,
and the pages drawn.
-}
type DrawnView = (Map P.FontRef [(Int, Text)], Map P.FontRef (Set.Set Text), [Diagnostic], [(OverfullLine, OverflowAt)], [Diagnostic], Map P.FontRef (Set.Set Text), Map P.FontRef P.Font -> (PreparedPdf, V.View), Map (P.FontRef, Int) SrcSpan, [PageDrawn])

{- | Draws a document in a stage of its own (root ADR 0801). Everything drawn
is evaluated but the function that writes the PDF, whose time is that of the
serialization.
-}
drawView :: Maybe TimingsObserver -> [TimingsTarget] -> PdfLayout -> DrawnView -> IO DrawnView
drawView obs targets layout view = runStage (stagesFor obs targets) PhasePdfDraw forceDrawn counts (pure view)
  where
    counts (_, _, _, _, _, _, _, _, pages) = drawCounts layout (map pdContent pages)
    forceDrawn (used, roles, stops, overfull, missingFeatures, colourImages, _, firstUses, pages) = rnf (used, roles, stops, overfull, missingFeatures) `seq` rnf (colourImages, firstUses, pages)

{- | The PDF and its view for golem preflight (golem-cli ADR 0006), from the
values drawn; the view costs nothing until it is used. The fonts are
embedded in IO between the two halves (docs/adr ADR 0034): the glyphs
used in each font and their text, then the PDF and its view from the
embedded fonts.
-}
writeDocumentView :: SourceMapUse -> Bool -> Text -> PdfVersion -> PdfVariant -> PdfInput -> PageGeometry -> LoadedFonts -> PdfLayout -> Maybe P.PdfX -> DrawnView
writeDocumentView sourceMap = writeDocumentViewWith sourceMap Nothing

-- | The plates of finishing of a style with their numbers, from 1 in the order declared (root ADR 0840).
finishingPlatesOf :: Style -> [(Int, Text)]
finishingPlatesOf style = zip [1 ..] [name | name <- stPlateOrder style, Just plate <- [Map.lookup name (stPlates style)], plateRole plate `elem` finishingRoles]

{- | The document without its plates of finishing, and the document of each
one a page paints, with those pages; or why it cannot be parted (root ADR
0840).
-}
splitDocument :: SrcSpan -> [Diagnostic] -> [P.PaintArea] -> [(Int, Text)] -> P.Document -> Either [Diagnostic] (P.Document, [(Int, Text, [Int], P.Document)])
splitDocument at faults areas finishing doc
  | not (null faults) = Left faults
  | otherwise = first unsplit $ do
      left <- withoutPlates (Repaint repaintPlates) (Set.fromList (map snd finishing)) doc
      parts <-
        sequence
          [ (number,name,pages,) . apart number <$> onePlate (Repaint repaintPlates) name pages doc
          | (number, name) <- finishing,
            let pages = Set.toAscList (Set.fromList [P.parPage a | a <- areas, name `elem` P.parInked a]),
            not (null pages)
          ]
      pure (left, parts)
  where
    unsplit why = [diagnostic "G08163" Error at ("加工版を別の PDF に分けられません: " <> why)]
    -- another file of the same book
    apart number part = part {P.docInstanceId = P.instanceId [P.docInstanceId doc, TE.encodeUtf8 ("finishing plate " <> tshow number)]}

-- | 'writeDocumentView' with what the galley draws over the pages (root ADR 0662).
writeDocumentViewWith :: SourceMapUse -> Maybe GalleyOverlay -> Bool -> Text -> PdfVersion -> PdfVariant -> PdfInput -> PageGeometry -> LoadedFonts -> PdfLayout -> Maybe P.PdfX -> DrawnView
writeDocumentViewWith sourceMap galley printed version outputVersion variant inp0 geom fonts layout0 intent =
  let -- the PDF for the screen has no crop marks and its figures are those of 'loadScreenFigures' (root ADR 0431, root ADR 0445)
      (inp, layout, screen) = case variant of
        PrintPdf _ -> (inp0, layout0, False)
        ScreenPdf _ figures ->
          ( inp0 {piMarks = Nothing},
            layout0
              { plFigures = Map.map (\pf -> maybe pf (\c -> pf {pfContent = c}) (Map.lookup (pfSource pf, pfPage pf) figures)) (plFigures layout0),
                -- the images of the frames too (root ADR 0527)
                plFrames = Map.map (map (\f -> f {pfrImage = (\i -> maybe i (\c -> i {fiContent = c}) (Map.lookup (fiKey i) figures)) <$> pfrImage f})) (plFrames layout0)
              },
            True
          )
      -- the PDF/UA of [targets.pdf], or of [targets.pdf-screen] (root ADR 0431)
      declaredUa = case variant of
        PrintPdf _ -> tgPdfUa (manifestTargets (projectManifest (piProject inp)))
        ScreenPdf ua _ -> ua
      md = manifestMetadata (projectManifest (piProject inp))
      (pw, ph) = pgPageSize geom
      -- the master page of each page (golem-driver ADR 0014)
      style = piStyle inp
      styleSpan = mkSpan (piStyleFile inp) 0 0
      env =
        DrawEnv
          { deInput = inp,
            deGeom = geom,
            deFonts = fonts,
            deLayout = layout,
            deHeads = runningHeads inp geom layout,
            deBaseSet = fmap (\n -> fromIntegral n * pgLinePitch geom) (pageColumnSet (piStyle inp) geom),
            deTextEntries = textEntries,
            deNoteBodies = Map.fromList [note | sl <- Map.elems (plLines layout), note <- slNotes sl],
            deTableInks = if compactGlyphs then keptInks (piStyle inp, geom) fonts (plTableLines layout) (tableInk env) (plTables layout) else Map.mapWithKey (tableInk env) (plTables layout),
            deHidden = hiddenFolios inp geom layout,
            deFormRefs = formRefs,
            deDrawings = Map.map (fmap (map snd)) labelForms,
            deFirstPlace = Map.fromListWith (\_ old -> old) [(lid, (poNumber p, poColumn p)) | p <- plPages layout, (_, SLine lid) <- poSlots p],
            deLabels = layoutLabels inp layout,
            dePageCount = length (pagesOf (plPages layout)),
            deManuscriptPaths = layoutPaths inp layout,
            deFrameImageRefs = Map.fromList frameRasters,
            deConcealment = not (null hideSites) || flatten,
            deScreen = screen,
            deTikz = plTikz layout,
            dePlain = compactGlyphs,
            deFlatten = flatten,
            deReadings = case speech of
              SpeakRubyBoth -> ReadingsSpoken
              SpeakRubyBase -> if tracksReadings then ReadingsTracked else ReadingsSilent
          }
      flatten = not screen && tgPdfColorGlyphs (manifestTargets (projectManifest (piProject inp))) == ColorGlyphsFlatten
      -- what of ruby the PDF gives to readers aloud (root ADR 0888)
      speech = rubySpeechFor (manifestTargets (projectManifest (piProject inp))) screen
      {- where part of the book is not drawn, the readings given as text alone
      are drawn as leaves first, so that the tree has the text of those that
      are drawn whole and no other -}
      tracksReadings = speech == SpeakRubyBase && (alone || not (null hideSites))
      -- the leaves of the tree without what the drawing gives it
      readings
        | tracksReadings = Set.fromList (readingLeaves (fst (structureTree (plFlowEnv layout) (plUnits layout) (const []) (const []) (const "") (const []))))
        | otherwise = Set.empty
      drawnReadings = Set.difference (Set.fromList [leaf | tracksReadings, page <- concealed, drawnLeaf <- P.contentLeaves (pdContent page), let leaf = fromMaybe drawnLeaf (readingKept drawnLeaf), Set.member leaf readings]) affectedLeaves
      silenced
        | tracksReadings = [pd {pdContent = map silence (pdContent pd)} | pd <- concealed]
        | otherwise = concealed
      silence = \case
        P.Tagged leaf marks
          | Just reading <- readingKept leaf -> if Set.member reading affectedLeaves then P.Artifact P.Layout marks else P.Tagged reading marks
          | Set.member leaf readings -> P.Artifact P.Layout marks
        P.Moved move contents -> P.Moved move (map silence contents)
        content -> content
      -- the columns of a page come together from 'paginate' (docs/adr ADR 0018)
      hideSites = concatMap (pageHideCommands . docBlocks) (bookDocs (piBook inp))
      beforeHide = zipWith3 (drawPage env clip) (pagesOf (plPages layout)) (pageMasterNames inp geom layout) (pageBodyFrames inp layout)
      (hideErrors, concealed, affectedLeaves) = case concealPages (pw, ph) resourceIdentity hideSites beforeHide of
        Left d -> ([d], [], Set.empty)
        Right (pages, leaves) -> ([], ofShown pages, Set.map (\leaf -> fromMaybe leaf (readingKept leaf)) leaves)
      -- of a sheet laid out alone, only the pages with something of it are drawn (root ADR 0830)
      alone = isJust (piScope inp)
      shownNumbers = if alone then shownPages inp layout else [1 ..]
      ofShown :: [a] -> [a]
      ofShown xs
        | alone = let shown = Set.fromList shownNumbers in [x | (p : _, x) <- zip (pagesOf (plPages layout)) xs, Set.member (poNumber p) shown]
        | otherwise = xs
      {- the colour glyphs of emoji flattened onto their grounds, and the
      glyphs whose ground is not one colour, by page (root ADR 0644) -}
      (flattened, groundIssues)
        | flatten = unzip [let (cs, issues) = flattenContents (pdContent pd) in (pd {pdContent = cs}, issues) | pd <- silenced]
        | otherwise = (silenced, [])
      -- the line numbers and the redlines of the galley over the pages (root ADR 0662)
      (drawnRaw, galleyStops) = maybe (flattened, []) (galleyPages env flattened) galley
      -- with a source map or without one, so that the bytes of the PDF do not depend on it (root ADR 0868)
      compactGlyphs = printed && not screen && null hideSites && not flatten && isNothing galley
      pageProducts
        | compactGlyphs = keptProducts pageKeyOf bookKey textEntries (zip (pagesOf (plPages layout)) (zipWith summarize [1 ..] drawnRaw))
        | otherwise = P.parPages (zipWith summarize [1 ..] drawnRaw)
      bookKey = BookKey (piStyle inp) geom fonts (piMarks inp) (piLocalStyles inp) manuscripts (isJust (P.pxPdfA =<< intent)) (sourceMap == NoSourceMap) (deReadings env) (plFigureDigests layout) (piStyleFile inp) (isJust intent)
      pageKeyOf = pageKey env (Map.fromList (zip [poNumber p | p : _ <- pagesOf (plPages layout)] (zip (pageMasterNames inp geom layout) (pageBodyFrames inp layout))))
      drawn = if compactGlyphs then map fst pageProducts else drawnRaw
      manuscripts = Map.keysSet (projectSources (piProject inp))
      runs = if compactGlyphs then [gpRuns products | (_, products) <- pageProducts] else map (packRuns . lineRuns manuscripts . summaryLines) drawnRaw
      views = if compactGlyphs then [gpViews products | (_, products) <- pageProducts] else map glyphViews drawnRaw
      summarize i pd =
        let us = pdUses pd
            (fontData, pageRoles, swatches, special, regular, missing) = foldGlyphs fonts i us
            products =
              GlyphProducts
                fontData
                pageRoles
                (colourImagesOf special)
                swatches
                (case P.pxPdfA =<< intent of Just _ -> privateUseCharacters (privateCandidates us); Nothing -> [])
                (Set.fromList ([RegularGlyph | regular] <> map guOutlineStatus special))
                (Set.fromList [(guSpan u, issue) | u <- special, ColourFallback issue _ <- [guOutlineStatus u]])
                (presentationNoticesOf special)
                missing
                (packRuns (if sourceMap == NoSourceMap then [] else lineRuns manuscripts (summaryLines pd)))
                (map (uncurry glyphView) (checkedGlyphs (viewedGlyphs pd)))
            page = pd {pdUses = [], pdLines = [(rec, []) | (rec, _) <- pdLines pd], pdFigureUses = []}
         in forceGlyphProducts products `pseq` rnf (page {pdContent = []}) `pseq` (page, products)
      colourImagesOf us = Map.fromListWith Set.union [(guRef u, Set.singleton (roleOf u)) | u <- us, ColouredGlyph ImageColour _ _ <- [guOutlineStatus u]]
      -- the uses with a character of the private use area among them
      privateCandidates us = [(guText u, guSpan u) | d <- us, u <- case d of PlainUses line | not (T.any privateCharacter (P.gbText (pnBuf line))) -> []; _ -> glyphUses [d]]
      viewedGlyphs pd =
        [(lrSpan rec, us) | (rec, us) <- pdLines pd, lrGutter rec /= V.RuleAcrossFromPartner]
          <> [(guSpan u, [OneUse u]) | u <- pdFigureUses pd, guGlyph u == 0 || guSizeSource u == SourceFigure]
      glyphViews pd = [glyphView at u | (at, us) <- viewedGlyphs pd, u <- glyphUses us]
      -- each glyph whose ground is not one colour at the span of its use, in the order drawn (G08140 to G08142)
      groundErrors =
        [ diagnostic code Error sp (why <> ": " <> guText u)
        | (pd, issues) <- zip flattened groundIssues,
          (u, issue) <- matchUses [u | u <- glyphUses (pdUses pd), ColouredGlyph {} <- [guOutlineStatus u]] issues,
          -- at the characters of the emoji, so that each emoji has its own error
          let sp = guAt u
              (code, why) = case issue of
                GroundEdge -> ("G08140", "絵文字のカラーグリフの箱に背景の端がかかるため、平らにできません")
                GroundOverlap -> ("G08141", "絵文字のカラーグリフの箱に図版、グラデーションかほかの字が重なるため、平らにできません")
                GroundSpot -> ("G08142", "絵文字のカラーグリフの下がトンボのレジストレーションの色のため、平らにできません")
        ]
      -- each issue with the first use of its first glyph not yet taken
      matchUses candidates = \case
        [] -> []
        (key : _, issue) : rest -> case break (\u -> (guRef u, guGlyph u, guText u) == key) candidates of
          (before, u : after) -> (u, issue) : matchUses (before <> after) rest
          (_, []) -> matchUses candidates rest
        ([], _) : rest -> matchUses candidates rest
      resourceIdentity =
        Map.fromList $
          [(Left imageRef, digest) | (imageRef, (source, _), _) <- rasterFigures, Just digest <- [Map.lookup source (plFigureDigests layout)]]
            <> [(Right formRef, digest) | (key, formRef) <- Map.toList formRefs, Just digest <- [Map.lookup (fst key) (plFigureDigests layout)]]
      -- the bleed box of a page, which the lines of text frames across the gutter are clipped to (root ADR 0492)
      clip = Rect (negate bleed) (negate bleed) (pw + 2 * bleed) (ph + 2 * bleed)
      -- one Form XObject per source digest and page (root ADR 0531)
      formSources = [((pfSource pf, pfPage pf), fc) | pf <- Map.elems (plFigures layout), not (T.null (pfSource pf)), Map.notMember (pfSource pf) (plTikz layout), Map.notMember (pfSource pf) labelled, Just fc <- [formOf (pfContent pf)]] <> [(fiKey i, fc) | i <- frameImages, Map.notMember (fst (fiKey i)) labelled, Just fc <- [formOf (fiContent i)]]
      formIdentity k@(source, page) = maybe (Left k) (Right . (,page)) (Map.lookup source (plFigureDigests layout))
      formKeys = nubOrdOn (formIdentity . fst) formSources
      -- the images of the frames in the order of the pages (root ADR 0527)
      frameImages = [i | fs <- Map.elems (plFrames layout), f <- fs, Just i <- [pfrImage f]]
      {- one image XObject per file and page of the PNG and JPEG images of the
      frames, numbered after the figures (root ADR 0527) -}
      frameRasterImages = nubOrdOn fst [(fiKey i, img) | i <- frameImages, P.RasterFigure img <- [fiContent i]]
      frameImageBase = 1 + maximum (0 : Map.keys (plFigures layout))
      frameRasters = [(k, P.ImageRef n) | ((k, _), n) <- zip frameRasterImages [frameImageBase ..]]
      {- the drawings with labels, cut at them (root ADR 0808): what is
      between them, forms numbered after the others -}
      labelled =
        Map.fromList
          [ (source, (D.drawingSize drawing, drawingParts fonts (piStyle inp) drawing))
          | source <- nubOrd (map pfSource (Map.elems (plFigures layout)) <> map (fst . fiKey) frameImages),
            Just drawing <- [Map.lookup source (bookDrawings (piBook inp))],
            not (null (D.drawingLabels drawing))
          ]
      labelForms = snd (Map.mapAccum (\n (size, parts) -> (,) size <$> mapAccumL number n parts) (length formKeys + 1) labelled)
      number n = \case
        PartItems drawing -> (n + 1, (Just (if screen then P.screenDrawing drawing else drawing), Left (P.FormRef n)))
        PartLabel m label -> (n, (Nothing, Right (m, label)))
      formOf = \case
        P.VectorFigure ip -> Just (P.ImportedForm ip)
        P.SvgFigure d -> Just (P.DrawnForm d)
        P.RasterFigure _ -> Nothing
      formIds = Map.fromList [(formIdentity k, P.FormRef n) | ((k, _), n) <- zip formKeys [1 ..]]
      formRefs = Map.fromList [(k, formRef) | (k, _) <- formSources, Just formRef <- [Map.lookup (formIdentity k) formIds]]
      rasterFigures =
        [(P.ImageRef i, (pfSource pf, pfPage pf), img) | (i, pf@PlacedFigure {pfContent = P.RasterFigure img}) <- Map.toList (plFigures layout), maybe True ((== 0) . fprIndex) (pfPart pf), maybe True ((== 0) . pgfHalf) (pfPageFigure pf)]
          <> [(imageRef, k, img) | ((k, img), (_, imageRef)) <- zip frameRasterImages frameRasters]
      halftones = case variant of
        PrintPdf images -> images
        ScreenPdf {} -> Map.empty
      imageDigests = Map.fromList [(imageRef, digest) | (imageRef@(P.ImageRef i), k, _) <- rasterFigures, Map.notMember i halftones, Just digest <- [Map.lookup (fst k) (plFigureDigests layout)]]
      -- the bleed and the crop marks around each page (golem-pdf ADR 0004)
      -- the PDF for the screen is the trimmed page alone (root ADR 0431)
      bleed = if screen then 0 else maybe 0 pageBleed (stPage style)
      {- the link annotations, each of the Link of the structure tree that holds
      the first box of its line (docs/adr ADR 0183): to a URL, or to the
      destination of its target (docs/adr/0267) -}
      plates = [P.SpotInk name (plateCmyk plate) | (name, plate) <- Map.toAscList (stPlates style)]
      plateDeclaration = [P.Artifact P.Layout [P.DeclaredPlates plates] | not screen, not (null plates)]
      pdfPages = case diePlate style >>= (`Map.lookup` stPlates style) of
        Just cut | not screen, isNothing galley, page : rest <- framedPages -> page {P.pageContent = P.pageContent page <> dieContent page (cutting cut)} : rest
        _ -> framedPages
      -- all of the plate of cutting lines over what is under it
      cutting cut = P.PrintSwatch (percents (plateCmyk cut)) [(P.SpotInk (plateName cut) (plateCmyk cut), 65535)] (P.Overprint True True 0)
      percents (c, m, y, k) = (percent c, percent m, percent y, percent k)
      percent n = round (toRational n * 100 / 65535)
      -- the die of the first page, and its lines where they are in the PDF (root ADR 0843)
      die = styleDie style >>= either (const Nothing) Just
      dieContent page swatch =
        [ P.Artifact P.Layout [P.Saved [P.SetColor swatch, P.StrokedPath (P.LineStroke (G.solidStroke dieLineWeight) [] 0) (mapPath (\(x, y) -> (x + rectX trimmed, y + rectY trimmed)) (G.Path shapes))]]
        | Just shapes@(_ : _) <- [dieLines <$> die]
        ]
        where
          trimmed = P.pageTrimBox page
      framedPages =
        [ P.framePageWith (piMarks inp) bleed (pw, ph) (stPage style >>= foldShape . foldMarksOf) (pageFoldsOf n) (pdContent pd <> [decl | i == (1 :: Int), decl <- plateDeclaration]) [P.LinkAnnotation r action aid (aid >>= (`Map.lookup` linkContents)) | (t, lf, _, r) <- pdLinks pd, let aid = lf >>= leafOf >>= (`Map.lookup` linkOfLeaf), maybe True safeAnnotation aid, Just action <- [actionOf t]]
        | (i, n, pd) <- zip3 [1 ..] shownNumbers drawn
        ]
      -- the folds of a page by its place in the PDF (root ADR 0797)
      pageFoldsOf n = maybe (P.Folds [] []) (`foldsOf` n) (stPage style)
      actionOf = \case
        LinkUri u -> Just (P.UriAction u)
        LinkTo d -> P.GoTo <$> Map.lookup d dests
      figureLabelsByUnit =
        Map.fromList
          [ (i, labelsOf source)
          | (i, u) <- plUnits layout,
            UFigure fig <- [uKind u],
            Just source <- [figureFileSource (figSource fig)]
          ]
      labelsOf source
        | Just tf <- Map.lookup source (plTikz layout) = tikzFigureLabelTexts inp tf
        | Just (_, parts) <- Map.lookup source labelForms = [T.concat [ltText part | (part, _) <- sbParts label] | (_, Right (_, label)) <- parts]
        | otherwise = []
      (originalStructure, originalLinkContents) = structureTree (plFlowEnv layout) (plUnits layout) figureAttrs pictureAttrs (\i -> Map.findWithDefault "" i (plTocNumbers layout)) (\i -> Map.findWithDefault [] i figureLabelsByUnit)
      linkOfLeaf = linksOfLeaves originalStructure
      affectedAnnotations = Set.fromList [aid | leaf <- Set.toList affectedLeaves, Just aid <- [Map.lookup leaf linkOfLeaf]]
      safeAnnotation aid = Set.notMember aid affectedAnnotations
      linkContents = Map.filterWithKey (\aid _ -> safeAnnotation aid) originalLinkContents
      structure
        | null hideSites && not alone = withRubySpeech speech spokenReadings originalStructure
        | otherwise = withRubySpeech speech spokenReadings (concealStructure survivingLeaves survivingAnnots originalStructure)
      -- the readings drawn as leaves (root ADR 0891)
      spokenReadings =
        let owners = Set.fromList (readingLeaves originalStructure)
         in Set.fromList [leaf | page <- drawn, leaf <- P.contentLeaves (pdContent page), Set.member leaf owners]
      survivingLeaves = Set.union drawnReadings . Set.fromList $ [leaf | page <- drawn, leaf <- P.contentLeaves (pdContent page)]
      survivingAnnots = Set.fromList [aid | page <- pdfPages, ann <- P.pageAnnots page, Just aid <- [P.annotLink ann]]
      dests = destinations origin vertical' drawn layout
      vertical' = pgVertical geom
      -- the outline: the entries of the table of contents, nested by their levels (docs/adr/0267)
      touchedUnit i = any (\(P.LeafId leaf) -> take 2 leaf == unitSite i) (Set.toList affectedLeaves)
      touchedHeadings = Set.fromList [uSpan u | (i, u) <- plUnits layout, touchedUnit i, UHeading {} <- [uKind u]]
      tocEntries = filter (\e -> Set.notMember (teSpan e) touchedHeadings) (tocWithinDepth (piBook inp))
      -- A title may already have been copied into other layout units.
      derivedTitles =
        not (all null (Map.elems (deHeads env)))
          || any (\(_, u) -> case uKind u of UTocEntry {} -> True; _ -> any derivedInline (uInlines u)) (plUnits layout)
      derivedInline = \case
        Resolved _ kind _ _ -> kind /= RefPage
        _ -> False
      titleStops =
        [concealmentError sp "黒塗りの対象の見出しから派生した柱、目次、相互参照の内容を確定できません" | not (Set.null touchedHeadings), derivedTitles, (sp, _) <- take 1 hideSites]
      outline = P.outlineFromLevels [(teLevel e, outlineTitle inp e, d) | e <- tocEntries, Just d <- [Map.lookup (DestHeading (teSpan e)) dests]]
      -- G07120: the sources of links and the entries whose destinations are not drawn (docs/adr/0267)
      -- of a sheet laid out alone, the links to the rest of the book are left out (root ADR 0830)
      destErrors = if alone then [] else linkDestinationErrors [(t, sp) | pd <- drawn, (t, _, sp, _) <- pdLinks pd] tocEntries dests
      {- the BBox of the Figure of each figure where it is first drawn, in the
      space of its page, and its placement (docs/adr ADR 0183) -}
      origin = P.frameOrigin (piMarks inp) bleed (pw, ph)
      figureBoxes = Map.fromListWith (\_ old -> old) [(pfUnit (dfFigure f), dfClipped f) | pd <- drawn, f <- pdImages pd]
      figureAttrs i = [P.Attribute "Layout" [("BBox", boxOnPage r), ("Placement", P.OName "Block")] | Just r <- [Map.lookup i figureBoxes]]
      -- the pictures in the lines, by their leaves (root ADR 0786)
      pictureBoxes = Map.fromListWith (\_ old -> old) [(P.LeafId (site <> [k]), r) | pd <- drawn, (rec, _) <- pdLines pd, (Leaf site k, r) <- lrPictures rec]
      pictureAttrs leaf = [P.Attribute "Layout" [("BBox", boxOnPage r)] | Just r <- [Map.lookup leaf pictureBoxes]]
      boxOnPage r = P.rectObj (r {rectX = rectX r + origin, rectY = rectY r + origin})
      {- each glyph once per font, with the text of its cluster; a whole
      cluster wins, then the first drawn (golem-driver ADR 0030),
      each glyph drawn only after the first of its cluster embedded too (root ADR 0673),
      and the first character of the source drawn with each glyph (golem-pdf ADR 0019),
      collected per page in parallel (root ADR 0726) -}
      (drawnGlyphsByFont, used, firstUses) = if compactGlyphs then glyphMapsFromPages [gpFontData products | (_, products) <- pageProducts] else collectGlyphMaps drawnRaw
      unicodeEntries = Map.map (Map.fromList . toUnicodeOf) drawnGlyphsByFont
      roleOf u =
        let look = guLook u
         in if maybe False (isLatin look . fst) (T.uncons (guText u)) then lkLatinFace look else lkFace look
      roles
        | compactGlyphs = Map.unionsWith Set.union [gpRoles products | (_, products) <- pageProducts]
        | otherwise = Map.fromListWith Set.union [(guRef u, Set.singleton (roleOf u)) | pd <- drawn, u <- glyphUses (pdUses pd), not (drawnAsMarks (guOutlineStatus u))]
      -- the fonts and roles of the colour glyphs drawn as images (root ADR 0596)
      colourImages
        | compactGlyphs = Map.unionsWith Set.union [gpColourImages products | (_, products) <- pageProducts]
        | otherwise = Map.fromListWith Set.union [(guRef u, Set.singleton (roleOf u)) | pd <- drawn, u <- glyphUses (pdUses pd), ColouredGlyph ImageColour _ _ <- [guOutlineStatus u]]
      -- the ToUnicode entries the marks are checked against for ActualText (golem-driver ADR 0030, root ADR 0762)
      textEntries
        | null hideSites = forceTextEntries unicodeEntries `seq` unicodeEntries
        | otherwise = Map.empty
      swatchOfName name = (\(Swatch c) -> (name, c)) <$> Map.lookup name (stSwatches style)
      faceFile = fst . lfFaceFile fonts
      glyphView sp u =
        V.GlyphView
          { V.gvText = guText u,
            V.gvFont = T.pack (faceFile (guFace u)),
            V.gvGlyph = guGlyph u,
            V.gvSize = guSize u,
            V.gvColor = guColor u >>= swatchOfName,
            V.gvSizeSource = guSizeSource u,
            V.gvPart = guGlyphPart u,
            V.gvSpan = guSpan u,
            V.gvLineSpan = sp
          }
      -- the PDF and its view from the fonts embedded (docs/adr ADR 0034)
      finish fontsUsed =
        let programs = [case P.fontProgram f of P.TrueTypeProgram b -> b; P.CffProgram b -> b | f <- Map.elems fontsUsed]
            (y, mo, d) = toGregorian (mdDate md)
            doc =
              P.Document
                { P.docPages = pdfPages,
                  P.docFonts = fontsUsed,
                  P.docImages = Map.fromList [(imageRef, Map.findWithDefault img i halftones) | (imageRef@(P.ImageRef i), _, img) <- rasterFigures],
                  P.docForms = Map.fromList ([(P.FormRef n, ip) | ((_, ip), n) <- zip formKeys [1 ..]] <> [(formRef, P.DrawnForm drawing) | (_, parts) <- Map.elems labelForms, (Just drawing, Left formRef) <- parts]),
                  P.docTitle = mdTitle md,
                  P.docDate = (y, mo, d),
                  P.docId = P.documentId (mdId md),
                  -- the PDF for the screen is another file of the same book (root ADR 0431)
                  P.docInstanceId = P.instanceId (instanceIdInputs version (piInputs inp <> versionedOutputInputs) programs),
                  P.docProducer = producer version,
                  P.docPdfX = intent,
                  P.docLang = mdLanguage md,
                  P.docPdfUa = case declaredUa of
                    Just PdfUa1 -> Just P.PdfUa1
                    Nothing -> Nothing,
                  P.docStructure = structure,
                  P.docPageLabels = pdfPageLabels inp layout,
                  P.docOutline = outline,
                  P.docScreen = screen
                }
            -- the lines of the die alone, on the sheet of the first page (root ADR 0843)
            diePdf = case pdfPages of
              page : _
                | not screen,
                  isNothing galley,
                  isNothing (diePlate style),
                  content@(_ : _) <- dieContent page (P.Swatch 0 0 0 100) ->
                    let sheet = P.framePageWith (piMarks inp) bleed (pw, ph) (stPage style >>= foldShape . foldMarksOf) (maybe (P.Folds [] []) pageFoldsOf (listToMaybe shownNumbers)) [] []
                     in Just . pdfBytesOf' Map.empty $
                          doc
                            { P.docPages = [sheet {P.pageContent = P.pageContent sheet <> content}],
                              P.docFonts = Map.empty,
                              P.docImages = Map.empty,
                              P.docForms = Map.empty,
                              -- another file of the same book
                              P.docInstanceId = P.instanceId [P.docInstanceId doc, TE.encodeUtf8 ("die " <> tshow content)],
                              P.docPdfX = (\px -> px {P.pxPdfA = Nothing}) <$> P.docPdfX doc,
                              P.docPdfUa = Nothing,
                              P.docStructure = (P.docStructure doc) {P.seKids = []},
                              P.docPageLabels = [],
                              P.docOutline = []
                            }
              _ -> Nothing
            versionedOutputInputs =
              ["target pdf-screen" | screen]
                <> ["target pdf" | not screen && outputVersion == Pdf20]
                <> ["pdf-version 2.0" | outputVersion == Pdf20]
            knownPages = if sourceMap == NoSourceMap then Nothing else Just (bookPages inp layout)
            -- the plates of finishing that have a PDF of their own, numbered as declared; the sheet of a preview and the galley keep them (root ADR 0840)
            finishingTints = case tgPdfFinishing (manifestTargets (projectManifest (piProject inp))) of
              FinishingSeparate tints | printed, not screen, isNothing galley, isNothing (piScope inp) -> Just tints
              _ -> Nothing
            plateDocs = case (finishingTints, finishingPlatesOf style) of
              (Just tints, finishing@(_ : _)) -> Just (splitDocument styleSpan (splitFaults (tints == TintsSolid) view) (V.vwPaintAreas view) finishing doc)
              _ -> Nothing
            printDoc = case plateDocs of
              Just (Right (left, _)) -> left
              _ -> doc
            plateParts = case plateDocs of
              Just (Right (_, parts)) -> parts
              _ -> []
            pdfBytesOf = pdfBytesOf' imageDigests
            pdfBytesOf' digests = case outputVersion of
              Pdf20 -> P.writePdfWithVersion P.Pdf20 (pdfXPeople md) digests
              _ -> P.writePdfWithImageDigests digests
            output = case outputVersion of
              Pdf20 -> preparedPdf (pdfBytesOf printDoc) (P.writePdfFileWithVersion P.Pdf20 (pdfXPeople md) imageDigests printDoc)
              _ -> preparedPdf (pdfBytesOf printDoc) (P.writePdfFileWithImageDigests imageDigests printDoc)
            preparedPdf bytes toFile =
              PreparedPdf bytes toFile (serializeCounts (map P.pageContent (P.docPages printDoc)) (P.operatorCount writtenObjects)) knownPages $
                (\(_, parts) -> [PlatePdf order name (maybe "" plateRole (Map.lookup name (stPlates style))) pages (pdfBytesOf part) | (order, name, pages, part) <- parts]) <$> fromMaybe (Right (doc, [])) plateDocs
            -- the objects of the PDFs written: that for print, and the plates with the pages they are of
            writtenObjects = if isNothing plateDocs then objects else P.documentObjects printDoc
            plateObjects = [(pages, P.documentObjects part) | (_, _, pages, part) <- plateParts]
            -- the view of golem preflight (golem-cli ADR 0006)
            layoutMode = pgLayout geom
            -- the colours of the labels of a drawing (root ADR 0808)
            paintsOf source = foldMap (labelPaints . snd) (Map.lookup source labelled)
            pageView i pd glyphs =
              V.PageView
                { V.pvIndex = i,
                  V.pvTrim = Rect 0 0 pw ph,
                  -- the images of the frames are checked as figures, at the rectangles they are drawn in (root ADR 0527)
                  V.pvImages = map (\f -> figureView paintsOf (wholeRect (pgVertical geom) (dfFigure f) (dfPlaced f)) (dfClipped f) (dfFigure f)) (pdImages pd) <> map (frameImageView paintsOf) (pdFrameImages pd),
                  V.pvLines = [V.LineView r (lrKind rec) (lrSpan rec) (lrOverfull rec) | (rec, _) <- pdLines pd, Just r <- [lrRect rec]],
                  -- the lines drawn again on the other page of a spread are measured by G09012 alone (root ADR 0492)
                  -- of a picture of TikZ, only the characters without a glyph (docs/adr/0081): the sizes of its text are those of its drawing; of a drawing of Emet, all of its labels (root ADR 0808)
                  V.pvGlyphs = glyphs,
                  V.pvRules = [V.RuleView k t r g (maybe [] platesIn sw) | (k, r, t, g, sw) <- pdRules pd],
                  V.pvBlank = pdBlank pd,
                  V.pvGutterLeft = (== SideLeft) <$> LS.gutterSideFor layoutMode (pdNumber pd),
                  V.pvSpreadPartner = isJust (LS.spreadPartner layoutMode (length drawn) (pdNumber pd)),
                  V.pvFills = pdFills pd,
                  V.pvDie = if LS.gutterSideFor layoutMode (pdNumber pd) == LS.gutterSideFor layoutMode 1 then die else turnedDie
                }
            turnedDie = mirrorDie <$> die
            platesIn sw = [name | (P.SpotInk name _, tint) <- P.swatchInks sw, tint /= 0]
            -- the ink of a glyph by its font resource and its code (root ADR 0838)
            glyphBox name code = do
              fontRef@(P.FontRef k) <- Map.lookup name fontsByName
              gid <- Map.lookup code =<< Map.lookup fontRef glyphOfCode
              lfInkBox fonts (k `div` 2) gid
            fontsByName = P.fontResourceNames doc
            glyphOfCode = Map.fromListWith Map.union [(fontRef, Map.singleton (lfCode fonts (k `div` 2) gid) gid) | (fontRef@(P.FontRef k), gid) <- Map.keys firstUses]
            swatchName sw = listToMaybe [n | n <- Map.keys (stSwatches style), pdfSwatch style n == Just sw]
            used' = nubOrd (glyphColours <> [n | pd <- drawn, sw <- pdBackgrounds pd, Just n <- [swatchName sw]])
            {- the first swatch of each colour of the drawings of Emet that no
            swatch of the pages has (root ADR 0794); for G09015 alone, so that
            G09021 names the swatches of the pages as before -}
            colorOfName name = P.swatchColor <$> pdfSwatch style name
            namesByColor = Map.fromListWith (\_ first' -> first') [(color, name) | name <- Map.keys (stSwatches style), Just color <- [colorOfName name]]
            usedColors = Set.fromList (mapMaybe colorOfName used')
            figureSwatches =
              [ name
              | color <- nubOrd [P.swatchColor sw | pd <- drawn, P.SvgFigure drawing <- map (pfContent . dfFigure) (pdImages pd) <> map (fiContent . fst) (pdFrameImages pd), sw <- P.duPaints (P.drawingUse drawing)],
                Set.notMember color usedColors,
                Just name <- [Map.lookup color namesByColor]
              ]
            view =
              V.View
                { V.vwPages = zipWith3 pageView [1 ..] drawn views,
                  V.vwFonts = [let (path, form) = lfFaceFile fonts ix in V.FontView (T.pack path) form | ix <- nub [k `div` 2 | P.FontRef k <- Map.keys fontsUsed]],
                  V.vwSwatchesUsed = Map.fromList (mapMaybe swatchOfName used'),
                  V.vwFigureSwatches = Map.fromList (mapMaybe swatchOfName figureSwatches),
                  V.vwBleed = bleed,
                  V.vwIntentProfile = P.pxProfile <$> intent,
                  V.vwX4 = nub (concatMap P.verify (writtenObjects : map snd plateObjects)),
                  -- the fonts are checked with every glyph the pages have, on whatever PDF it is
                  V.vwPdf = if isNothing plateDocs then pdfBytes output else pdfBytesOf doc,
                  V.vwStyleSpan = styleSpan,
                  V.vwManifestSpan = mkSpan (projectManifestFile (piProject inp)) 0 0,
                  -- lazy fields: golem build does not read the content streams (docs/adr ADR 0232)
                  V.vwPaints = P.paintsOf writtenObjects <> [p {P.paPage = page} | (pages, plate) <- plateObjects, p <- P.paintsOf plate, page <- take 1 (drop (P.paPage p - 1) pages)],
                  V.vwUnembeddedFonts = P.unembeddedFonts objects,
                  V.vwSpotColorants = P.spotColorants writtenObjects,
                  -- the images of the pages that are not figures: the colour emoji drawn as images (root ADR 0644)
                  V.vwPageImages = [i | i <- P.pageImagesOf objects, P.pimName i `notElem` figureImageNames],
                  V.vwTransparencies = P.transparenciesOf objects,
                  V.vwSpotRoles = Map.map plateRole (stPlates style),
                  V.vwPaintedPlates = P.paintedPlates objects,
                  V.vwSwatchPlates = Map.mapMaybe (\paint -> if Map.null (paintTints paint) then Nothing else Just (paintTints paint)) (stPrintPaints style),
                  V.vwPaintAreas = P.paintAreas glyphBox (P.exactObjects doc),
                  V.vwFrames = frames,
                  V.vwDiePdf = diePdf,
                  V.vwFontExpectations = fontExpectations
                }
            -- the names of the XObjects of the figures, as the objects name them (root ADR 0644)
            figureImageNames = [n | (P.ImageRef _, n) <- Map.toList (P.imageResourceNames Map.empty doc)]
            -- the objects the PDF is written from, for the checks of golem preflight (golem-cli ADR 0006)
            objects = P.documentObjects doc
            fontExpectations =
              [ V.FontExpectation
                  { V.feFontName = P.fontName pf,
                    V.fePath = T.pack path,
                    V.feSourceSha256 = "",
                    V.feFaceIndex = ix,
                    V.feAxes = [],
                    V.feVertical = P.fontVertical pf,
                    V.feIsComposite = False,
                    V.feHasEvidence = True,
                    V.feDefaultVertical = P.fontDefaultVertical pf,
                    V.feGlyphs =
                      [ V.ExpectedGlyph
                          { V.egOriginalGid = fromIntegral cid,
                            V.egSubsetGid = fromIntegral cid,
                            V.egText = fromMaybe "" (Map.lookup cid toU),
                            V.egAdvance = w,
                            V.egVerticalAdvance = maybe (snd (P.fontDefaultVertical pf)) (\(w1, _, _) -> w1) (Map.lookup cid vm),
                            V.egOrigin = maybe (500, fst (P.fontDefaultVertical pf)) (\(_, vx, vy) -> (vx, vy)) (Map.lookup cid vm),
                            V.egBaseline = 0,
                            V.egSpan = styleSpan
                          }
                      | (cid, w) <- P.fontWidths pf
                      ]
                  }
              | (P.FontRef k, pf) <- Map.toAscList fontsUsed,
                let ix = k `div` 2
                    (path, _) = lfFaceFile fonts ix
                    toU = Map.fromList (P.fontToUnicode pf)
                    vm = Map.fromList (P.fontVerticalMetrics pf)
              ]
            frames =
              [ V.PageFrame (P.pageMediaBox pg) (P.pageTrimBox pg) (pgVertical geom) (map moved (columnsOfPage n ps)) (moveRuns origin pageRuns) (framedFolds n)
              | (n, pg, ps, pageRuns) <- zip4 shownNumbers pdfPages (ofShown (pagesOf (plPages layout))) runs
              ]
                -- the pages of redlines of the galley: the columns of the geometry, with no run of the body (root ADR 0662)
                <> [V.PageFrame (P.pageMediaBox pg) (P.pageTrimBox pg) (pgVertical geom) (map moved (columnsFor geom n)) (packRuns []) (framedFolds n) | (n, pg) <- drop (if compactGlyphs then length drawn else length flattened) (zip [1 ..] pdfPages)]
            -- in the default user space, as the boxes are; only when the style writes panels or folds (root ADR 0797)
            framedFolds n = case stPage style of
              Just page | writesFolds page, P.Folds xs ys <- foldsOf page n -> Just (P.Folds (map (+ origin) xs) (map (+ origin) ys))
              _ -> Nothing
            columnsOfPage n = \case
              p : _ | poColumnSet p /= deBaseSet env -> columnSetRects geom n (poColumnSet p)
              _ -> columnsFor geom n
            moved (Rect rx ry rw rh) = Rect (rx + origin) (ry + origin) rw rh
         in (output, view)
      -- the characters of the private use area in a PDF/A-2a (G07104, docs/adr ADR 0183)
      glyphColours
        | compactGlyphs = concat [gpSwatches products | (_, products) <- pageProducts]
        | otherwise = [c | pd <- drawnRaw, u <- glyphUses (pdUses pd), Just c <- [guColor u]]
      privateUse
        | alone = []
        | compactGlyphs = privateUseDiagnostics (concat [gpPrivate products | (_, products) <- pageProducts])
        | otherwise = case P.pxPdfA =<< intent of
            Just _ -> privateUseErrors [(guText u, guSpan u) | pd <- drawn, u <- glyphUses (pdUses pd)]
            Nothing -> []
      -- the lines past their measure on each page they are drawn on (G07105 and G09013, docs/adr ADR 0210)
      overfull = [(overfullLine i amount sp, lrOverfullNoBreak rec) | (i, pd) <- zip [1 ..] drawn, (rec, _) <- pdLines pd, Just (amount, sp) <- [lrOverfull rec]] <> pictureOverfull
      -- the lines too long for the text width of a node of a picture of TikZ (root ADR 0805)
      pictureOverfull =
        [ (overfullLine i amount sp, OverflowText)
        | (i, pd) <- zip [1 ..] drawn,
          (amount, sp) <-
            concat [lrPictureOverfulls rec | (rec, _) <- pdLines pd]
              <> concat
                [ tikzOverfulls (rectW (dfPlaced f)) tf
                | f <- pdImages pd,
                  maybe True ((== 0) . fprIndex) (pfPart (dfFigure f)),
                  Just tf <- [Map.lookup (pfSource (dfFigure f)) (plTikz layout)]
                ]
        ]
      imageNotices
        | not printed = []
        | otherwise =
            mapMaybe
              printImageNotice
              ( [ figureView (const []) (dfPlaced f) (dfPlaced f) pf
                | pd <- drawn,
                  f <- pdImages pd,
                  let pf = dfFigure f,
                  maybe True ((== 0) . pgfHalf) (pfPageFigure pf)
                ]
                  <> [frameImageView (const []) f | pd <- drawn, f <- pdFrameImages pd]
              )
      -- the leaves drawn that the structure tree has not, after every page is drawn (G07107, docs/adr ADR 0216)
      orphans =
        orphanErrors
          (mkSpan (projectManifestFile (piProject inp)) 0 0)
          (Map.fromList [(i, uSpan u) | (i, u) <- plUnits layout])
          (P.orphanLeaves structure [l | p <- pdfPages, l <- P.contentLeaves (P.pageContent p)])
      outlineProblems
        | compactGlyphs = Set.unions [gpOutlines products | (_, products) <- pageProducts]
        | otherwise = Set.fromList [guOutlineStatus u | pd <- drawn, u <- glyphUses (pdUses pd)]
      -- the labels of the drawings, once for each figure (root ADR 0808): a glyph without an outline, and what is out of its drawing
      drawnLabels = [(sp, size, parts) | (sp, fig) <- figureBlocks (piBook inp), Just source <- [figureFileSource (figSource fig)], Just (size, parts) <- [Map.lookup source labelled]]
      labelErrors = [diagnostic "G08127" Error sp why | (sp, _, parts) <- drawnLabels, why <- unoutlined fonts parts]
      labelWarnings = [diagnostic "G08159" Warning sp ("図版のラベルが図版の外に出ています: 「" <> label <> "」（" <> by <> "）") | (sp, size, parts) <- drawnLabels, (label, by) <- labelOverflows size parts]
      outlineErrors = [diagnostic "G08127" Error sp "グリフの輪郭を読み取れません" | FailedOutline sp <- Set.toAscList outlineProblems]
      outlineWarnings =
        nub
          [ diagnostic "G08128" Warning sp (glyphKind kind <> "の表示を単色の輪郭で再現できないため、通常の文字として描画します")
          | Just (sp, kind) <- map keptInOutline (Set.toAscList outlineProblems)
          ]
      -- the colour glyphs drawn by their outlines (G08129, root ADR 0596) and the images too large to draw (G08133, root ADR 0596)
      colourIssues
        | compactGlyphs = Set.toAscList (Set.unions [gpColourIssues products | (_, products) <- pageProducts])
        | otherwise = Set.toAscList (Set.fromList [(guSpan u, issue) | pd <- drawn, u <- glyphUses (pdUses pd), ColourFallback issue _ <- [guOutlineStatus u]])
      colourWarnings = [diagnostic "G08129" Warning sp ("カラーグリフのペイントを描けないため、通常の文字として描きます（" <> why <> "）") | (sp, PaintIssue why) <- colourIssues]
      colourErrors = [diagnostic "G08133" Error sp "カラーグリフの画像が大きすぎるため、PDF に描けません" | (sp, ImageTooLarge) <- colourIssues]
      -- the bitmaps that cannot be read (G08131, root ADR 0594)
      bitmapWarnings = [diagnostic "G08131" Warning sp ("ビットマップのグリフの画像を読めないため、通常の文字として描きます（" <> why <> "）") | (sp, BitmapIssue why) <- colourIssues]
      -- each cluster with U+FE0E drawn in colour, one by one (G08139, root ADR 0638)
      textPresentationNotices
        | compactGlyphs = concat [gpPresentation products | (_, products) <- pageProducts]
        | otherwise = concatMap (presentationNoticesOf . glyphUses . pdUses) drawnRaw
      presentationNoticesOf us =
        [ notice "G08139" (guAt u) (T.pack (printf "U+FE0E で文字の表示を選んだ字を、フォントに文字の字形が無いため、カラーで描きます: U+%04X「%c」（%s）" (fromEnum c) c (fst (lfFaceFile fonts face))))
        | u <- us,
          ColouredGlyph _ _ (Just (c, face)) <- [guOutlineStatus u]
        ]
      fontFeatureWarnings
        | compactGlyphs = featureWarningsFrom inp (Map.unionsWith Set.union [gpFeatures products | (_, products) <- pageProducts])
        | otherwise = featureWarnings inp fonts (zip [1 ..] (map (glyphUses . pdUses) drawnRaw))
      glyphKind ColorGlyph = "カラーグリフ"
      glyphKind BitmapGlyph = "ビットマップグリフ"
   in (used, roles, hideErrors <> titleStops <> privateUse <> orphans <> destErrors <> outlineErrors <> labelErrors <> colourErrors <> groundErrors <> galleyStops, overfull, outlineWarnings <> labelWarnings <> colourWarnings <> bitmapWarnings <> fontFeatureWarnings <> imageNotices <> textPresentationNotices, colourImages, finish, firstUses, drawn)

{- | What one PDF of a layout is (root ADR 0431): the PDF for print, or the
PDF for the screen with the PDF/UA of [targets.pdf-screen] and the figures
of 'loadScreenFigures' (root ADR 0445).
-}
data PdfVariant = PrintPdf !(Map Int P.ImageData) | ScreenPdf !(Maybe PdfUaPart) !(Map (Text, Int) P.FigureContent)

{- | The destination of each target of a link inside the document drawn
(docs/adr/0267): the page of the first drawing of what it is, from 0, and
the top of its first line or image there, on the page with the crop marks
and the bleed (@origin@). A label, a heading, an index mark and an entry
of a bibliography are at the line or the figure of the layout; the body
of a note at the line of its mark back, its mark in the text at the line
of its link to the body. Of the lines of one page, the first: the top
one, the rightmost in vertical text.
-}
destinations :: Sp -> Bool -> [PageDrawn] -> PdfLayout -> Map LinkDest P.Dest
destinations origin vertical drawn layout =
  Map.map (\(i, r) -> P.DestXyz i (rectY r + rectH r + origin)) (Map.union fromLayout fromNotes)
  where
    placed = zip [0 :: Int ..] drawn
    firstOf new@(i, r) old@(j, q)
      | i /= j = if i < j then new else old
      | vertical = if rectX r + rectW r > rectX q + rectW q then new else old
      | otherwise = if rectY r + rectH r > rectY q + rectH q then new else old
    lineAt = Map.fromListWith firstOf [(lid, (i, r)) | (i, pd) <- placed, (rec, _) <- pdLines pd, Just lid <- [lrAnchor rec], Just r <- [lrRect rec]]
    figureAt = Map.fromListWith firstOf [(pfUnit (dfFigure f), (i, dfClipped f)) | (i, pd) <- placed, f <- pdImages pd]
    fromLayout =
      Map.mapMaybe
        ( \case
            AnchorLine lid -> Map.lookup lid lineAt
            AnchorFigure u -> Map.lookup u figureAt
        )
        (plDestAnchors layout)
    -- the lines of the links between a note and its mark, each the destination of the link back
    fromNotes =
      Map.fromListWith
        firstOf
        [ (back, (i, r))
        | (i, pd) <- placed,
          (rec, _) <- pdLines pd,
          Just r <- [lrRect rec],
          (LinkTo d, _, _, _) <- lrLinks rec,
          back <- case d of
            DestNote nid -> [DestNoteMark nid]
            DestNoteMark nid -> [DestNote nid]
            _ -> []
        ]

{- | The title of an item of the outline (docs/adr/0267): as the entry of
the table of contents, its number, the separator and its short title, as
plain text, ruby its base alone.
-}
outlineTitle :: PdfInput -> TocEntry -> Text
outlineTitle inp e = withQuestionMarks . T.filter (/= '\xAD') $ T.concat (map inlineText (bookNumberedTitle (piBook inp) (Just (teLevel e)) (bookLanguage inp) (teSpan e) (teNumber e) (teTitle e)))

{- | G08103 (docs/adr/0268): an OpenType feature that a run turns on and
that none of the faces of its characters has, once for each font file and
tag, with the pages of such runs. A run is the glyphs of one look in a row
on a page, kenten left out (they take the role's features only). A
character turns on the features of its role (its side's) and of the look
whose last value is not 0; the features Golem adds are not among them. At
the first value of style.toml that turns the tag on, else at the first
@style-def that does, else at the top of style.toml. Warnings; the profile
makes them errors in prod.
-}
featureWarnings :: PdfInput -> LoadedFonts -> [(Int, [GlyphUse])] -> [Diagnostic]
featureWarnings inp fonts pages =
  featureWarningsFrom inp (missingFeaturesAcross fonts pages)

featureWarningsFrom :: PdfInput -> MissingFeatures -> [Diagnostic]
featureWarningsFrom inp missing =
  [ (diagnostic "G08103" Warning (fromMaybe (siteOf tag) source) ("フォント " <> T.pack path <> " に OpenType の機能 " <> tag <> " がありません"))
      { diagFacts = [("font", FactText (T.pack path)), ("feature", FactText tag), ("pdf-pages", FactInts (map toInteger (Set.toAscList ps)))]
      }
  | ((path, tag, source), ps) <- Map.toAscList missing
  ]
  where
    style = piStyle inp
    written = concat (Map.elems (Map.map frFeatures (stFonts style))) <> concatMap csFeatures (Map.elems (stCharStyles style)) <> concatMap psFeatures (Map.elems (stParaStyles style))
    locals = concat [concatMap csFeatures (Map.elems (lsCharStyles ls)) <> concatMap psFeatures (Map.elems (lsParaStyles ls)) | ls <- Map.elems (piLocalStyles inp)]
    siteOf tag =
      let on = [f | f <- written <> locals, ftTag f == tag, ftValue f /= 0]
          tomls = [(l, c) | Feature {ftSite = SiteToml l c} <- on]
          sources = [sp | Feature {ftSite = SiteSource sp} <- on]
          top = mkSpan (piStyleFile inp) 0 0
       in case (tomls, sources) of
            (_ : _, _) ->
              let (l, c) = minimum tomls
               in maybe top (\off -> mkSpan (piStyleFile inp) off off) (lineColToOffset (mkLineIndex (piStyleText inp)) (LineCol (l - 1) (c - 1)))
            ([], _ : _) -> minimum sources
            ([], []) -> top

-- font index × direction: even refs horizontal, odd refs vertical
ref :: Int -> Bool -> P.FontRef
ref ix v = P.FontRef (2 * ix + (if v then 1 else 0))

-- | Marks and glyph uses of an inline math piece or display row (root ADR 0640, root ADR 0643, root ADR 0761).
inlineMathAt :: DrawEnv -> Look -> Bool -> (Sp, Sp) -> Maybe MathBox -> ([P.Mark], [RunGlyph])
inlineMathAt env look vertical (ox, oy) mb = case (mb, mathFontOf fonts (lkFace look)) of
  -- a picture of TikZ, from its drawing (root ADR 0786)
  (Just picture@(MathBoxPicture key _ _ _), _)
    | Just tf <- Map.lookup key (deTikz env) ->
        let r = pictureRect vertical look (ox, oy) picture
            draw at = tikzFigureMarks fonts (deInput env) (deScreen env) (pgFontSize (deGeom env)) at tf
            -- a rectangle of the picture before the turn, on the page
            turned (Rect x y w h) = Rect (rectX r + y) (rectY r + rectH r - x - w) h w
            whole turn (f, g, t, at) = (f, g, t, ClusterWhole, RegularGlyph, turn at)
         in if vertical
              then let (marks, uses) = draw (Rect 0 0 (rectH r) (rectW r)) in ([P.Turned P.TurnedRight r marks], map (whole turned) uses)
              else map (whole id) <$> draw r
    | otherwise -> ([], [])
  (Just mathPayload, Just mf) ->
    let box = inlineMathBoxOf mf mathPayload
        size = lkSize look
        w = toSp size (ML.bW box)
        h = toSp size (ML.bH box)
        d = toSp size (ML.bD box)
        shift = lkBaselineShift look
        baselineX = mathBaselineX look ox
        (marks, uses) = mathMarks fonts size (if vertical then (0, d) else (ox, oy + shift)) (undecidedGlyphs mf mathPayload) box
        missingUses =
          [ (ref (ML.mfFace mf) False, 0, T.singleton c, ClusterWhole, RegularGlyph, Rect ox oy size size)
          | c <- ML.missingChars box
          ]
        placed
          | vertical = [P.Turned P.TurnedRight (Rect (baselineX - d) (oy - w) (h + d) w) marks]
          | otherwise = marks
        alt = mathBoxSourceText mathPayload
        boxRect
          | vertical = Rect (baselineX - d) (oy - w) (h + d) w
          | otherwise = Rect baselineX (oy + shift - d) w (h + d)
        direction = if vertical then P.OutlineVertical else P.OutlineHorizontal
     in (if T.null alt then placed else [P.PdfKitFormula direction boxRect alt placed], uses <> missingUses)
  _ -> ([], [])
  where
    fonts = deFonts env

-- | The items of a box, in the colours of what is not decided those that have an advance (root ADR 0872).
mathMarks :: LoadedFonts -> Sp -> (Sp, Sp) -> [Maybe Rational] -> ML.Box -> ([P.Mark], [RunGlyph])
mathMarks fonts size (ox, oy) undecided box =
  let at = toSp size
      mark = \case
        ML.IGlyph x y s face g -> Just (P.GlyphRun (ref face False) (at s) [(lfCode fonts face g, ox + at x, oy + at y)])
        ML.IRule x y w h -> Just (P.Rule (Rect (ox + at x) (oy + at y) (at w) (at h)))
        ML.INotdef x y s face _ -> Just (P.GlyphRun (ref face False) (at s) [(lfCode fonts face 0, ox + at x, oy + at y)])
        ML.IMissing _ -> Nothing
      uses =
        [ (ref face False, g, t, ClusterWhole, RegularGlyph, Rect (ox + at x) (oy + at y) (at s) (at s))
        | (x, y, s, face, g, t) <- mathGlyphs box
        ]
      -- over the box of its advance by its size, as in the text
      drawn advance item = case (advance, itemX item, mark item) of
        (Just w, Just x, Just m) -> Just (P.Saved [P.SetColor undecidedGround, P.Rule (Rect (ox + at x) (oy - toSp size (1 - baselineRatio)) (at w) size), P.SetColor undecidedInk, m])
        (_, _, m) -> m
      itemX = \case
        ML.IGlyph x _ _ _ _ -> Just x
        ML.INotdef x _ _ _ _ -> Just x
        _ -> Nothing
   in (catMaybes (zipWith drawn (undecided <> repeat Nothing) (ML.bItems box)), uses)

toSp :: Sp -> Rational -> Sp
toSp = zwToSp

-- glyph marks of a text in a look starting at a point, and the glyphs used
runAt :: DrawEnv -> Look -> Bool -> Bool -> Int -> (Sp, Sp) -> Text -> ([P.Mark], [RunGlyph])
runAt env look v rotated scale = runAtSqueezed env look v rotated scale 1000 (lookTracking look)

{- | Whether each glyph of a shaped text ends its cluster: the space after a
cluster goes after its last glyph (docs/adr/0020).
-}
clusterEnds :: Text -> [Shaped] -> [Bool]
clusterEnds r shaped =
  let starts = map shCluster shaped
      nexts = drop 1 starts <> [T.length r]
   in zipWith (/=) starts nexts

{- | Force the font keys, glyph keys, and text values of the ToUnicode
lookup map without depending on @deepseq@ (root ADR 0762).
-}
forceTextEntries :: Map P.FontRef (Map Int Text) -> ()
forceTextEntries =
  Map.foldlWithKey'
    (\acc r m -> acc `seq` r `seq` Map.foldlWithKey' (\a g t -> a `seq` g `seq` t `seq` ()) () m)
    ()

{- | 'runAt' with the glyphs placed along the line at a scale in permille of
their advances (golem-driver ADR 0045), and  n@ after each cluster
of @ characters (root ADR 0507).
-}
runAtSqueezed :: DrawEnv -> Look -> Bool -> Bool -> Int -> Int -> (Int -> Sp) -> (Sp, Sp) -> Text -> ([P.Mark], [RunGlyph])
runAtSqueezed env look v rotated scale squeeze gapOf (bx, by) txt =
  let size = lkSize look
      -- the baseline shift: up in horizontal text, right in vertical text (docs/adr/0020)
      shift = lkBaselineShift look
      (x0, y0) = if v then (bx + shift, by) else (bx, by + shift)
      -- shaped with the features of the look; rotated Latin is shaped horizontally
      vv = v && not rotated
      shapingFor role r =
        let shaped = shapingForFonts fonts vv look (maybe ' ' fst (T.uncons r))
         in case lkInlineGlyph look of
              Just CidRequest {} -> shaped
              _ -> shaped {shRole = role, shVertical = vv}
      -- the stroke of synthetic bold of a side: Latin or Japanese (golem-driver ADR 0012)
      strokeOf latin s
        | synBold s = syntheticStroke (if latin then syntheticStrokeLatin else syntheticStrokeJa) size
        | otherwise = 0
      gs =
        concat
          [ [ (ix, g, along sh, t, (synSlant s, strokeOf latin s), tu, extra, (o, sc), part, start + c, n - c)
            | (sh@(Shaped ix g _ t tu c o part sc), (extra, n)) <- zip shaped (trackingAfter gapOf (T.length r) shaped)
            ]
          | (start, (role, r, latin)) <- zip runStarts runs,
            let s = syntheticOf look latin
                shaped = lfShape fonts (shapingFor role r) r
          ]
      {- a horizontal run in vertical text (upright, or tate-chu-yoko) keeps
      the advances of its colour glyphs, not fitted (root ADR 0644) -}
      along
        | pgVertical (deGeom env) && not v = uprightAdvance fonts
        | otherwise = shAdvance
      runs = runsOf fonts look txt
      runStarts = scanl (+) 0 [T.length r | (_, r, _) <- runs]
      advs = map (Sp . squeezed squeeze . unSp) (scanl (+) 0 [toSp size a + extra | (_, _, a, _, _, _, extra, _, _, _, _) <- gs])
      -- a glyph turned in vertical text: drawn with the horizontal font (golem-driver ADR 0015)
      placed = [(ix, g, t, sb, tu && v && not rotated, off, o, part, offText, chars) | ((ix, g, _, t, sb, tu, _, o, part, offText, chars), off) <- zip gs advs]
      -- the glyphs of a font in a row are one run, in the order of the text (docs/adr ADR 0227), with the scale of each glyph (root ADR 0673)
      marksOf seg = [mark k xs | (k, xs) <- glyphRuns [((ix, sb, tu, sc), (g, t, off, o)) | (ix, g, t, sb, tu, off, (o, sc), _, _, _) <- seg]]
      refOf ix tu = ref ix (v && not rotated && not tu)
      {- the occurrences of the clusters drawn, each with its text when the
      ToUnicode entries of its font do not give it back: such a cluster
      is drawn alone inside ActualText (golem-driver ADR 0030) -}
      occurrences = \case
        [] -> []
        x@(_, _, _, _, _, _, _, ClusterLead, _, _) : rest ->
          let (more, rest') = span (\(_, _, _, _, _, _, _, part, _, _) -> part == ClusterRest) rest
           in (x : more) : occurrences rest'
        x : rest -> [x] : occurrences rest
      {- the characters of a cluster in the text, with the variation
      selectors that the text of its shaped glyphs leaves out (root ADR 0638) -}
      sourceOf occ = case occ of
        (_, _, _, _, _, _, _, _, start, chars) : _ -> T.take (max chars 1) (T.drop start txt)
        [] -> T.empty
      textPresentation = T.any (== '\xFE0E')
      {- a cluster with U+FE0E keeps it in the text layer once, by ActualText,
      as ToUnicode leaves the selector out (I6, root ADR 0638) -}
      replacement occ = case occ of
        _ | let src = sourceOf occ, textPresentation src -> Just src
        (ix, g, t', _, tu, _, _, part, _, _) : rest ->
          let !fontRef = refOf ix tu
              !clusterGlyphs = case rest of
                [] -> g `seq` t' `seq` part `seq` [(g, t', part)]
                _ -> g `seq` t' `seq` part `seq` (g, t', part) : map (\(_, g', t'', _, _, _, _, part', _, _) -> g' `seq` t'' `seq` part' `seq` (g', t'', part')) rest
           in actualTextForCluster (Map.findWithDefault Map.empty fontRef textEntries) clusterGlyphs
        [] -> Nothing
      -- the outline command a cluster is inside, if any (root ADR 0588)
      outlineSpan occ = case occ of
        (_, _, t, _, _, _, _, _, start, chars) : _ ->
          let end = start + max chars (T.length t)
           in lkOutline look <|> listToMaybe [at' | (lo, hi, at') <- lkOutlineRanges look, lo < end, start < hi]
        [] -> Nothing
      {- a cluster with a colour glyph, drawn in colour with its text once
      (root ADR 0596); inside an outline command too, with G08128 (root
      ADR 0598). A glyph that cannot be drawn in colour leaves the whole
      cluster to the drawing of text. A cluster with U+FE0E is drawn so
      too, and marked for G08139 (root ADR 0638). -}
      colour occ = do
        let dpi = if deScreen env then 300 else 600
            foreground = swatchOf env look
            records = [(refOf ix tu, mark (ix, sb, tu, sc) [(g, t, off, o)], ix, g) | (ix, g, t, sb, tu, off, (o, sc), _, _, _) <- occ]
            -- upright in vertical text: an emoji is drawn by a horizontal run in its box (root ADR 0594)
            -- otherwise fitted into the advance of one em and the virtual body (root ADR 0644)
            {- only the emoji colour glyphs are fitted and flattened (root ADR
            0644): an emoji box of unicode-fonts, or a cluster of unicode-fonts
            with U+FE0E drawn in colour all the same (G08139, root ADR 0638) -}
            emojiBox =
              let u = T.concat [txt' | (_, _, txt', _, _, _, _, p', _, _) <- occ, p' /= ClusterRest]
                  source = sourceOf occ
                  matched x = maybe False (\matches -> matches look x) (unicodeFontMatcher fonts)
               in (isEmojiCluster u && matched u) || (textPresentation source && matched source)
            upright placement =
              let standing = pgVertical (deGeom env) && (\(_, b, c, _) -> b == 0 && c == 0) (plMatrix placement)
               in placement {plUpright = standing, plFit = emojiBox && not standing}
            painted = [(r, m, ix, g, lfColour fonts ix >>= \cf -> drawColourGlyph dpi foreground cf g (upright (fst (markPlacement r m)))) | (r, m, ix, g) <- records]
            inside = (,ColorGlyph) <$> outlineSpan occ
        _ <- listToMaybe [() | (_, _, _, _, Just _) <- painted]
        pure $ case [issue | (_, _, _, _, Just (Left issue)) <- painted] of
          issue : _ -> (ColourFallback issue inside, [])
          [] ->
            let part (r, m, ix, g, c) = case c of
                  Just (Right d) -> Just (cdMarks d, cdBounds d, cdKind d)
                  _ -> case lfGlyphOutline fonts ix g of
                    OutlinePath path -> let (ms, b) = drawOutline r m path in Just (ms, b, VectorColour)
                    _ -> Nothing
             in case traverse part painted of
                  Nothing -> (ColourFallback (PaintIssue "同じクラスタのほかのグリフの輪郭を読み取れません") inside, [])
                  Just parts ->
                    let shapedText = T.concat [txt' | (_, _, txt', _, _, _, _, p', _, _) <- occ, p' /= ClusterRest]
                        kind = if any (\(_, _, k) -> k == ImageColour) parts then ImageColour else VectorColour
                        bounds = foldl1 unionRect [b | (_, b, _) <- parts]
                        {- the characters of the cluster in the text: with U+FE0E, which
                        the text of the shaped glyphs leaves out (root ADR 0638) -}
                        source = sourceOf occ
                        -- a cluster with U+FE0E keeps it in the text layer (I6, root ADR 0638)
                        t = if textPresentation source then source else shapedText
                        selected = do
                          (c, _) <- T.uncons source
                          face <- listToMaybe [ix | (_, _, ix, _, Just (Right _)) <- painted]
                          if textPresentation source then Just (c, face) else Nothing
                        drawing = P.OutlineCluster (outlineDirection (pgVertical (deGeom env))) bounds t (concatMap (\(ms, _, _) -> ms) parts)
                        -- the glyph box: the advance by the virtual body, through the matrix of each glyph (root ADR 0644)
                        keys = [(r, g, txt') | ((r, _, _, g), (_, _, txt', _, _, _, _, _, _, _)) <- zip records occ]
                        boxed
                          | deFlatten env && emojiBox =
                              -- the advance in em of each glyph placed, by its place, glyph and character (root ADR 0644, root ADR 0762)
                              let advanceAt = Map.fromList [((off, g, offText), a) | ((_, g, a, _, _, _, _, _, _, offText, _), off) <- zip gs advs]
                                  glyphBox (r, m, _, g) (_, _, _, _, _, off, _, _, offText, _) = emBox (fst (markPlacement r m)) (Map.findWithDefault 1 (off, g, offText) advanceAt)
                               in P.ColourGlyphBox (foldl1 unionRect (zipWith glyphBox records occ)) keys [drawing]
                          | otherwise = drawing
                     in (ColouredGlyph kind inside selected, [boxed])
      outline occ = do
        sp <- outlineSpan occ
        let records = [(ix, g, refOf ix tu, mark (ix, sb, tu, sc) [(g, t, off, o)]) | (ix, g, t, sb, tu, off, (o, sc), _, _, _) <- occ]
            readOne (ix, g, r, m) = (r, m, lfGlyphOutline fonts ix g)
            loaded = map readOne records
        pure $ case () of
          _
            | any (\(_, _, q) -> q == OutlineReadFailure) loaded -> (FailedOutline sp, [])
            | kind : _ <- [k | (_, _, OutlineUnconvertible k) <- loaded] -> (UnsupportedOutline sp kind, [])
            | otherwise ->
                let shapedText = T.concat [txt' | (_, _, txt', _, _, _, _, part, _, _) <- occ, part /= ClusterRest]
                    -- a cluster with U+FE0E keeps it in the text layer (I6, root ADR 0638)
                    t = if textPresentation (sourceOf occ) then sourceOf occ else shapedText
                    paths = [(r, m, path) | (r, m, OutlinePath path) <- loaded]
                    (marks, boxes) = unzip [drawOutline r m path | (r, m, path) <- paths]
                    bounds = foldl1 unionRect boxes
                 in (OutlinedGlyph, [P.OutlineCluster (outlineDirection (pgVertical (deGeom env))) bounds t (concat marks)])
      classified = [(occ, fromMaybe (RegularGlyph, []) (colour occ <|> outline occ)) | occ <- occurrences placed]
      segments = \case
        [] -> []
        (occ, (status, ms)) : rest | drawnAsMarks status -> (if isUndecided (sourceOf occ) then [undecided occ ms] else ms) <> segments rest
        (occ, _) : rest
          | deConcealment env ->
              let visible = if isUndecided (sourceOf occ) then [undecided occ (withText occ)] else withText occ
                  keys = [(refOf ix tu, g, t) | (ix, g, t, _, tu, _, _, _, _, _) <- occ]
                  bounds = foldl1 unionRect <$> traverse glyphBounds occ
               in P.ConcealableGlyphs bounds keys visible : segments rest
          | isUndecided (sourceOf occ) -> undecided occ (withText occ) : segments rest
          | Just t <- replacement occ -> [P.ActualText t (marksOf occ)] <> segments rest
          | otherwise ->
              let (plain, rest') = break (\(xs, (status, _)) -> drawnAsMarks status || isUndecided (sourceOf xs) || isJust (replacement xs)) rest
               in marksOf (concat (occ : map fst plain)) <> segments rest'
      {- what stands for a number that is not decided (root ADR 0872): in a
      colour of its own over a ground, the box of its advance by its size -}
      undecided occ ms =
        P.Saved
          ( [P.SetColor undecidedGround]
              <> [P.Rule (across box) | ((_, _, _, _, _, off, _, _, _, _), box) <- zip placed emBoxes, off `elem` [o | (_, _, _, _, _, o, _, _, _, _) <- occ]]
              <> (P.SetColor undecidedInk : ms)
          )
      withText occ = maybe id (\t ms -> [P.ActualText t ms]) (replacement occ) (marksOf occ)
      -- the baseline of text turned in vertical text is left of the centre of its line
      across box = if v && rotated then box {rectX = rectX box + toSp size (baselineRatio - 1 / 2)} else box
      -- each glyph moved by its GPOS offset, by how it is drawn (golem-driver ADR 0020)
      frameOf turned
        | v && (rotated || turned) = FrameTurned
        | v = FrameUpright
        | otherwise = FrameHorizontal scale
      moved turned = offsetOrigin size (frameOf turned)
      at off = if v then (x0, y0 - off) else (x0 + off, y0)
      -- the baseline of a turned glyph: left of the centre line by the centre of its em box
      turnedAt ix off = (x0 - toSp size (lfEmBoxCentral fonts ix), y0 - off)
      -- a squeeze down the line in vertical text, that of a box of a regex style (root ADR 0661)
      down = if v then toRational squeeze / 1000 else 1
      mark (ix, (sl, stroke), turned, sc) xs
        -- a glyph scaled about its origin by the text matrix (root ADR 0673)
        | sc /= 1 || down /= 1 =
            let slant = if sl then syntheticSlant else 0
                matrix
                  | v && (rotated || turned) = (0, negate (sc * down), sc, negate (sc * slant))
                  | otherwise = (sc * (if v then 1 else toRational (1000 + scale) / 1000), 0, sc * slant * down, sc * down)
                pos off = if turned then turnedAt ix off else at off
             in P.TransformedGlyphRun (ref ix (v && not rotated && not turned)) size stroke [(matrix, code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (pos off)]
        | sl || stroke > 0 =
            let rs = P.RunStyle (if v then 1000 else 1000 + scale) (v && (rotated || turned)) (if sl then syntheticSlant else 0) stroke
                pos off = if turned then turnedAt ix off else at off
             in P.StyledGlyphRun rs (ref ix (v && not rotated && not turned)) size [(code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (pos off)]
        | turned = P.RotatedGlyphRun (ref ix False) size [(code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (turnedAt ix off)]
        | v && rotated = P.RotatedGlyphRun (ref ix False) size [(code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (x0, y0 - off)]
        | v = P.GlyphRun (ref ix True) size [(code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (x0, y0 - off)]
        | scale /= 0 = P.ScaledGlyphRun (ref ix False) size (1000 + scale) [(code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (x0 + off, y0)]
        | otherwise = P.GlyphRun (ref ix False) size [(code ix g, gx, gy) | (g, _, off, o) <- xs, let (gx, gy) = moved turned o (x0 + off, y0)]
      glyphBounds (ix, g, t, sb, turned, off, (o, sc), _, _, _) =
        let p = mark (ix, sb, turned, sc) [(g, t, off, o)]
            point = case p of
              P.GlyphRun _ _ [(_, x, y)] -> Just (x, y)
              P.ScaledGlyphRun _ _ _ [(_, x, y)] -> Just (x, y)
              P.RotatedGlyphRun _ _ [(_, x, y)] -> Just (x, y)
              P.StyledGlyphRun _ _ _ [(_, x, y)] -> Just (x, y)
              P.TransformedGlyphRun _ _ _ [(_, _, x, y)] -> Just (x, y)
              _ -> Nothing
            nominalSpace = (0, negate (1 - baselineRatio), 1 / 3, baselineRatio)
            ink = lfInkBox fonts ix g <|> if T.all isSpace t then Just nominalSpace else Nothing
            horizontal = not (v && not rotated && not turned)
            acrossScale = if v then 1 else fromIntegral (1000 + scale) / 1000
            slant = if fst sb then syntheticSlant else 0
            motion a b
              | v && (rotated || turned) = (b, negate (a + slant * b))
              | horizontal = (acrossScale * a + slant * b, b)
              | otherwise = (a - 1 / 2 + slant * (b - 88 / 100), b - 88 / 100)
         in do
              (x, y) <- point
              (l, b, r, top) <- ink
              let corners = [let (u, z) = motion a d in (x + toSp size u, y + toSp size z) | a <- [l, r], d <- [b, top]]
              pure (padConcealRect (snd sb * 5) (boxAtPoints corners))
      code = lfCode fonts
      {- an IPA run with its marks is one positioned group (root ADR 0597),
      unless a concealment or an outline applies to it: those keep the
      glyph-by-glyph path, so that no glyph escapes them -}
      draws
        | not v, T.any phoneticCharacter txt, not (isUndecided txt), not (deConcealment env), all ((== RegularGlyph) . fst . snd) classified, Just group <- phoneticGroup = Positioned.positionedMarks (\(P.FontRef k) -> code (k `div` 2)) (x0, y0) group
        | otherwise = segments classified
      phoneticGroup = do
        let (bases, ornaments) = partition ((/= 0) . snd) (zip placed [a | (_, _, a, _, _, _, _, _, _, _, _) <- gs])
            (base, attachments) = if null bases then splitAt 1 ornaments else (bases, ornaments)
        b <- NonEmpty.nonEmpty (map glyphPlacement base)
        ((face, _, _, _, _, _, _, _, _, _), _) <- listToMaybe base
        let mid = lfEmBoxCentral fonts face
            adv = sum [unSp (toSp size a + e) | (_, _, a, _, _, _, e, _, _, _, _) <- gs]
            metrics = Positioned.PositionedMetrics (Sp (squeezed squeeze adv)) (toSp size (mid + 1 / 2)) (toSp size (mid - 1 / 2)) (groupInk (mapMaybe glyphInk placed))
        pure (Positioned.PositionedGroup b (map glyphPlacement attachments) metrics (Just (Positioned.PositionedSource (0, T.length txt) txt)))
      glyphPlacement ((ix, g, _, (sl, stroke), _, off, (o, _), _, _, _), adv) =
        let style = P.RunStyle (1000 + scale) False (if sl then syntheticSlant else 0) stroke
         in Positioned.Placement (moved False o (off, 0)) (Positioned.PositionedRun (ref ix False) size style [Positioned.PositionedGlyph g (toSp size adv) (0, 0)])
      glyphInk (ix, g, _, (sl, stroke), _, off, (o, _), _, _, _) = do
        (l, b, r, t) <- lfInkBox fonts ix g
        let (x, y) = moved False o (off, 0)
            slant = if sl then syntheticSlant else 0
            sx u v' = toSp size (u * (1000 + fromIntegral scale) / 1000 + slant * v')
            sy = toSp size
            pad = Sp ((unSp stroke + 1) `div` 2)
        pure (x + min (sx l b) (sx l t) - pad, y + sy b - pad, x + max (sx r b) (sx r t) + pad, y + sy t + pad)
      groupInk [] = Nothing
      groupInk (b : bs) =
        let (x, y, r, t) = foldl' (\(l, d, h, u) (l', d', h', u') -> (min l l', min d d', max h h', max u u')) b bs
         in Just (Rect x y (r - x) (t - y))
      -- G08139 is once for each cluster: on its first glyph (root ADR 0638)
      onFirst status i = case status of
        ColouredGlyph kind inside _ | i > (0 :: Int) -> ColouredGlyph kind inside Nothing
        _ -> status
      -- the em box of each glyph, from its place along the line to the next (root ADR 0663)
      emBoxAt off end
        | v = Rect (x0 - Sp (unSp size `div` 2)) (y0 - end) size (max 0 (end - off))
        | otherwise = Rect (x0 + off) (y0 - toSp size (1 - baselineRatio)) (max 0 (end - off)) size
      emBoxes = [emBoxAt off end | ((_, _, _, _, _, off, _, _, _, _), end) <- zip placed (drop 1 advs)]
      uses = zipWith (\b (r, g, t, part, st) -> (r, g, t, part, st, b)) emBoxes [(refOf ix tu, g, t, part, onFirst status i) | (occ, (status, _)) <- classified, (i, (ix, g, t, _, tu, _, _, part, _, _)) <- zip [0 ..] occ]
   in (draws, uses)
  where
    fonts = deFonts env
    textEntries = deTextEntries env

-- | The colours of a number that is not decided (root ADR 0872), those of Golem whatever the style has.
undecidedInk, undecidedGround :: P.Swatch
undecidedInk = P.Swatch 0 100 100 20
undecidedGround = P.Swatch 0 5 30 0

{- | The glyph matrix is the text matrix of the original mark, followed
by its horizontal scaling. Identity-V shifts that glyph by its W2 origin.
-}
outlineDirection :: Bool -> P.OutlineDirection
outlineDirection vertical = if vertical then P.OutlineVertical else P.OutlineHorizontal

outlineGlyph :: LoadedFonts -> Bool -> Look -> (P.FontRef, Int, Text, ClusterPart, Rect) -> P.Mark -> Maybe ([P.Mark], RunGlyph)
outlineGlyph fonts vertical look (r@(P.FontRef k), g, t, part, rect) original = do
  sp <- lkOutline look
  case lfGlyphOutline fonts (k `div` 2) g of
    OutlinePath contour ->
      let (ms, bounds) = drawOutline r original contour
       in pure ([P.OutlineCluster (outlineDirection vertical) bounds t ms], (r, g, t, part, OutlinedGlyph, rect))
    OutlineUnconvertible kind -> pure ([original], (r, g, t, part, UnsupportedOutline sp kind, rect))
    OutlineReadFailure -> pure ([original], (r, g, t, part, FailedOutline sp, rect))

{- | The box of the advance of a glyph (in em) by the virtual body, from 0.12
em below the baseline to 0.88 em above it, where its placement puts it
(root ADR 0644).
-}
emBox :: Placement -> Rational -> Rect
emBox (Placement size (a, b, c, d) (x, y) (ax, ay) _ _) advance =
  boxAtPoints [(x + toSp size (a * (u - ax) + c * (w - ay)), y + toSp size (b * (u - ax) + d * (w - ay))) | u <- [0, advance], w <- [-(12 / 100), 88 / 100]]

{- | Where the glyph run of one glyph draws it (root ADR 0588, root ADR
0596), and the width of its synthetic bold: Identity-V moves a glyph by
its W2 origin.
-}
markPlacement :: P.FontRef -> P.Mark -> (Placement, Sp)
markPlacement (P.FontRef k) mark =
  let (size, stroke, matrix, x, y) = case mark of
        P.GlyphRun _ s [(_, gx, gy)] -> (s, 0, (1, 0, 0, 1), gx, gy)
        P.ScaledGlyphRun _ s scale [(_, gx, gy)] -> (s, 0, (toRational scale / 1000, 0, 0, 1), gx, gy)
        P.RotatedGlyphRun _ s [(_, gx, gy)] -> (s, 0, (0, -1, 1, 0), gx, gy)
        P.StyledGlyphRun (P.RunStyle scale rotated slant w) _ s [(_, gx, gy)] ->
          let h = toRational scale / 1000
           in (s, w, if rotated then (0, negate h, 1, negate slant) else (h, 0, slant, 1), gx, gy)
        P.TransformedGlyphRun _ s w [(m, _, gx, gy)] -> (s, w, m, gx, gy)
        _ -> error "markPlacement: expected one glyph"
   in (Placement size matrix (x, y) (if odd k then (1 / 2, 88 / 100) else (0, 0)) False False, stroke)

drawOutline :: P.FontRef -> P.Mark -> [OutlineSegment] -> ([P.Mark], Rect)
drawOutline r mark segments =
  let (Placement size (a, b, c, d) (x, y) (vx, vy) _ _, stroke) = markPlacement r mark
      point (px, py) = (x + toSp size (a * (px - vx) + c * (py - vy)), y + toSp size (b * (px - vx) + d * (py - vy)))
      paths = subpaths point segments
      coordinates = [p | G.SubPath start segs _ <- paths, p <- start : concatMap segmentPoints segs]
      bounds = case coordinates of
        [] -> Rect x y (max 1 (size `divSp` 2)) (max 1 size)
        ps ->
          let xs = map fst ps
              ys = map snd ps
              lo = minimum xs
              bottom = minimum ys
           in Rect lo bottom (max 1 (maximum xs - lo)) (max 1 (maximum ys - bottom))
      path = G.Path paths
      marks
        | null paths = []
        | stroke > 0 = [P.Saved [P.FilledPath G.NonZero path, P.StrokedPath (P.LineStroke (G.Stroke stroke G.ButtCap G.MiterJoin) [] 0) path]]
        | otherwise = [P.FilledPath G.NonZero path]
   in (marks, bounds)
  where
    divSp (Sp n) d = Sp (n `div` d)
    segmentPoints (G.LineTo p) = [p]
    segmentPoints (G.CurveTo p q e) = [p, q, e]

{- | A tate-chu-yoko in vertical text (golem-driver ADR 0045), its box of
the size of its look from y0 down the line, centred on x_c across it:
its text shaped horizontally and drawn upright in the horizontal fonts,
side by side, the tracking of [composition.tate-chu-yoko] between two
of its characters (root ADR 0507), squeezed horizontally to the size
when its advances are wider ('tcyFit'), and inside q and Q then, so that the
scale does not stay on the text after it. The centre of the string is
on x_c, moved right by the baseline shift, and the centre of the em box
of the Japanese face at the centre of the box: the baseline
y0 − s/2 − c × s.
-}
tcyAt :: DrawEnv -> Look -> (Sp, Sp) -> Text -> ([P.Mark], [RunGlyph])
tcyAt env look (xc, y0) txt =
  let s = lkSize look
      flat = look {lkTracking = 0, lkBaselineShift = 0}
      shapingFor role r = (shapingForFonts fonts False flat (maybe ' ' fst (T.uncons r))) {shRole = role, shVertical = False}
      -- the tracking inside, between two clusters, not after the last (root ADR 0507); of the box of a regex style, its own (root ADR 0661)
      gap = thousandths (fromMaybe (compTcyTracking (stComposition (piStyle (deInput env)))) (lkBox look >>= snd)) s
      advances = trackedAdvances (unSp gap) [(unSp (toSp s (shAdvance g)), ends) | (role, r, _) <- runsOf fonts flat txt, let shaped = lfShape fonts (shapingFor role r) r, (g, ends) <- zip shaped (clusterEnds r shaped)]
      -- the width of a box of a regex style across the line (root ADR 0661)
      fit = tcyFit (unSp (maybe s fst (lkBox look))) advances
      left = xc + lkBaselineShift look - Sp (tfWidth fit `div` 2)
      base = y0 - Sp (unSp s `div` 2) - toSp s (lfEmBoxCentral fonts (japaneseFace env look))
      (marks, uses) = runAtSqueezed env flat False False (tfScale fit - 1000) (tfScale fit) (const gap) (left, base) txt
   in (if tfScale fit /= 1000 then [P.Saved marks] else marks, uses)
  where
    fonts = deFonts env

{- | The run of a box of a regex style along the line (root ADR 0661),
from the start of its box of width w: its glyphs as wide as the sum of
their advances W and the tracking inside between two of its clusters,
centred in the box when W ≤ w, otherwise squeezed along the line by
⌊1000 × w / W⌋ permille ('tcyFit') to fill it. In vertical text the
glyphs are upright and scaled down the line by the text matrix.
-}
fitAt :: DrawEnv -> Look -> Bool -> (Sp, Sp) -> Text -> ([P.Mark], [RunGlyph])
fitAt env look v (bx, by) txt =
  let s = lkSize look
      flat = look {lkTracking = 0}
      shapingFor role r = (shapingForFonts fonts v flat (maybe ' ' fst (T.uncons r))) {shRole = role, shVertical = v}
      gap = thousandths (fromMaybe 0 (lkBox look >>= snd)) s
      room = maybe s fst (lkBox look)
      advances = trackedAdvances (unSp gap) [(unSp (toSp s (shAdvance g)), ends) | (role, r, _) <- runsOf fonts flat txt, let shaped = lfShape fonts (shapingFor role r) r, (g, ends) <- zip shaped (clusterEnds r shaped)]
      fit = tcyFit (unSp room) advances
      start = Sp ((unSp room - tfWidth fit) `div` 2)
      origin = if v then (bx, by - start) else (bx + start, by)
      (marks, uses) = runAtSqueezed env flat v False (if v then 0 else tfScale fit - 1000) (tfScale fit) (const gap) origin txt
   in (if tfScale fit /= 1000 then [P.Saved marks] else marks, uses)
  where
    fonts = deFonts env

{- | A run of full-width dashes from the start of its box (docs/adr ADR
0172): each dash shaped alone in an em of its own, its glyph scaled along
the line by the text matrix so that its ink fills the em, and so the
lines meet; across the line, as an unscaled glyph. Upright in vertical
text with a vertical form, turned otherwise (golem-driver ADR 0015); a
glyph without ink is drawn unscaled at the start of its em (G07101).
-}
dashesAt :: DrawEnv -> Look -> Bool -> (Sp, Sp) -> Text -> ([P.Mark], [RunGlyph])
dashesAt env look v (bx, by) txt =
  let size = lkSize look
      shift = lkBaselineShift look
      (x0, y0) = if v then (bx + shift, by) else (bx, by + shift)
      syn = lkSynthetic look
      slant = if synSlant syn then syntheticSlant else 0
      stroke = if synBold syn then syntheticStroke syntheticStrokeJa size else 0
      em = toSp size
      cell k ch =
        let start = size * fromInteger k
         in case dashShaped fonts v look ch of
              [g] -> glyph start g
              -- not one glyph: drawn as other text, at the start of its em
              _ -> Left (runAt env look v False 0 (if v then (bx, by - start) else (bx + start, by)) (T.singleton ch))
      glyph start g@Shaped {shFace = ix, shGlyph = gl, shText = t, shPart = part} =
        let turned = v && shTurned g
            r = ref ix (v && not turned)
            ink = dashInk fonts v g
            -- the scale that makes the ink an em long
            s = maybe 1 (\(a, b) -> 1 / (b - a)) ink
            (matrix, origin)
              | not v = ((s, 0, slant, 1), (x0 + start - maybe 0 (\(a, _) -> em (s * a)) ink, y0))
              -- the x of the glyph goes down the line, its baseline left of the centre line (golem-driver ADR 0015)
              | turned = ((0, negate s, 1, negate slant), (x0 - em (lfEmBoxCentral fonts ix), y0 - start + maybe 0 (\(a, _) -> em (s * a)) ink))
              -- Identity-V: the glyph origin is 0.88 em below the top of the em box (golem-pdf W2)
              | otherwise = ((1, 0, slant * s, s), (x0, y0 - start - maybe 0 (\(_, b) -> em (s * (b - 88 / 100))) ink))
            drawnAt = (matrix, lfCode fonts ix gl, fst origin, snd origin)
            replacement = actualTextForCluster (Map.findWithDefault Map.empty r (deTextEntries env)) [(gl, t, part)]
            raw = P.TransformedGlyphRun r size stroke [drawnAt]
            bounds = inkBounds size stroke (v && not turned) matrix origin <$> lfInkBox fonts ix gl
            box = cellBox start
         in case outlineGlyph fonts v look (r, gl, t, part, box) raw of
              Just (ms, u@(_, _, _, _, OutlinedGlyph, _)) -> Left (ms, [u])
              Just (_, u) -> Right (r, replacement, drawnAt, u, bounds)
              Nothing -> Right (r, replacement, drawnAt, (r, gl, t, part, RegularGlyph, box), bounds)
      -- the em of a dash (root ADR 0663)
      cellBox start
        | v = Rect (x0 - Sp (unSp size `div` 2)) (y0 - start - size) size size
        | otherwise = Rect (x0 + start) (y0 - toSp size (1 - baselineRatio)) size size
      cells = zipWith cell [0 :: Integer ..] (T.unpack txt)
      -- the glyphs of a font in a row are one run; a glyph whose text is not its ToUnicode entry is drawn alone in ActualText (golem-driver ADR 0030)
      marksOf = \case
        [] -> []
        Left (ms, _) : rest -> ms <> marksOf rest
        Right (r, replacement, e, (f, g, t, _, _, _), bounds) : rest
          | deConcealment env ->
              let run = P.TransformedGlyphRun r size stroke [e]
                  marks = maybe [run] (\text -> [P.ActualText text [run]]) replacement
               in P.ConcealableGlyphs bounds [(f, g, t)] marks : marksOf rest
        Right (r, Just t', e, _, _) : rest -> P.ActualText t' [P.TransformedGlyphRun r size stroke [e]] : marksOf rest
        Right (r, Nothing, e, _, _) : rest ->
          let (same, rest') = span (\case Right (r', Nothing, _, _, _) -> r' == r; _ -> False) rest
           in P.TransformedGlyphRun r size stroke (e : [e' | Right (_, _, e', _, _) <- same]) : marksOf rest'
      uses = concat [either snd (\(_, _, _, u, _) -> [u]) c | c <- cells]
   in (marksOf cells, uses)
  where
    fonts = deFonts env

{- | A kanji of the number of a note mark set flat in vertical text
(docs/adr/0381), from the top of its half em down the line: its glyph
shaped alone in the look of the mark and scaled to half along the line by
the text matrix, its em box from the top of the half em to its end;
across the line, as an unscaled glyph. Upright with the vertical font, or
turned as other text when the font turns it (golem-driver ADR 0015); not
one glyph, drawn as other text at the top of its half em.
-}
flatAt :: DrawEnv -> Look -> (Sp, Sp) -> Text -> ([P.Mark], [RunGlyph])
flatAt env look (bx, by) txt =
  let size = lkSize look
      x0 = bx + lkBaselineShift look
      syn = lkSynthetic look
      slant = if synSlant syn then syntheticSlant else 0
      stroke = if synBold syn then syntheticStroke syntheticStrokeJa size else 0
      em = toSp size
      s = 1 / 2 :: Rational
      drawn = case T.unpack txt of
        [ch] | [g] <- dashShaped fonts True look ch -> Right (glyph g)
        _ -> Left (runAt env look True False 0 (bx, by) txt)
      glyph g@Shaped {shFace = ix, shGlyph = gl, shText = t, shPart = part} =
        let turned = shTurned g
            r = ref ix (not turned)
            (matrix, origin)
              -- the x of the glyph goes down the line, its baseline left of the centre line (golem-driver ADR 0015)
              | turned = ((0, negate s, 1, negate slant), (x0 - em (lfEmBoxCentral fonts ix), by))
              -- Identity-V: the glyph origin at the top of the em box, which the matrix scales with it (golem-pdf W2)
              | otherwise = ((1, 0, slant * s, s), (x0, by))
            replacement = actualTextForCluster (Map.findWithDefault Map.empty r (deTextEntries env)) [(gl, t, part)]
            run = P.TransformedGlyphRun r size stroke [(matrix, lfCode fonts ix gl, fst origin, snd origin)]
            bounds = inkBounds size stroke (not turned) matrix origin <$> lfInkBox fonts ix gl
            withText ms =
              let visible = maybe ms (\text -> [P.ActualText text ms]) replacement
               in if deConcealment env then [P.ConcealableGlyphs bounds [(r, gl, t)] visible] else visible
            -- its half em (root ADR 0663)
            half = Sp (unSp size `div` 2)
            box = Rect (x0 - half) (by - half) size half
         in case outlineGlyph fonts True look (r, gl, t, part, box) run of
              Just (ms, u@(_, _, _, _, OutlinedGlyph, _)) -> (ms, [u])
              Just (ms, u) -> (withText ms, [u])
              Nothing -> (withText [run], [(r, gl, t, part, RegularGlyph, box)])
   in either id id drawn
  where
    fonts = deFonts env

{- the mark of a kenten shape in a role at a size, the centre of the
ink box of its glyph at a point (golem-driver ADR 0019): horizontal,
in the vertical font (its glyph origin at (1/2, 0.88) em of the
glyph, as golem-pdf writes W2), or turned -}
kentenMark :: DrawEnv -> Text -> KentenShape -> Sp -> (Sp, Sp) -> ([P.Mark], [RunGlyph])
kentenMark env role shape d (cx, cy) =
  let place Shaped {shFace = ix, shGlyph = g, shText = t, shTurned = tu} =
        let (x0, y0, x1, y1) = fromMaybe (0, 0, 0, 0) (lfInkBox fonts ix g)
            (mx, my) = ((x0 + x1) / 2, (y0 + y1) / 2)
            code = lfCode fonts ix g
            -- the mark is a cluster of one glyph; in ActualText when its entry env is another text (golem-driver ADR 0030)
            -- the use does not wait for the entries, which come from the uses of every page
            withText r m =
              let displayed = case actualTextForCluster (Map.findWithDefault Map.empty r (deTextEntries env)) [(g, t, ClusterWhole)] of
                    Just t' -> P.ActualText t' [m]
                    Nothing -> m
                  w = toSp d (if vertical && tu then y1 - y0 else x1 - x0)
                  h = toSp d (if vertical && tu then x1 - x0 else y1 - y0)
                  bounds = Rect (cx - Sp (unSp w `div` 2)) (cy - Sp (unSp h `div` 2)) w h <$ lfInkBox fonts ix g
                  mark = if deConcealment env then P.ConcealableGlyphs bounds [(r, g, t)] [displayed] else displayed
               in (mark, (r, g, t, ClusterWhole, RegularGlyph, Rect (cx - Sp (unSp d `div` 2)) (cy - Sp (unSp d `div` 2)) d d))
         in case (vertical, tu) of
              (False, _) -> withText (ref ix False) (P.GlyphRun (ref ix False) d [(code, cx - toSp d mx, cy - toSp d my)])
              (True, False) -> withText (ref ix True) (P.GlyphRun (ref ix True) d [(code, cx - toSp d (mx - 1 / 2), cy - toSp d (my - 88 / 100))])
              -- turned 90 degrees clockwise: (x, y) of the glyph is (y, -x) on the page
              (True, True) -> withText (ref ix False) (P.RotatedGlyphRun (ref ix False) d [(code, cx - toSp d my, cy + toSp d mx)])
   in unzip (map place (kentenShaped fonts vertical role shape))
  where
    fonts = deFonts env
    vertical = pgVertical (deGeom env)

-- the face that sets the Japanese text of a look: that of an ideograph
japaneseFace :: DrawEnv -> Look -> Int
japaneseFace env look = maybe 0 shFace (listToMaybe (lfShape fonts (Shaping (lkFace look) False [] False) "漢"))
  where
    fonts = deFonts env

-- the swatch of a look, when it names one (golem-driver ADR 0004)
swatchOf :: DrawEnv -> Look -> Maybe P.Swatch
swatchOf env look = lkColor look >>= pdfSwatch (piStyle (deInput env))

-- runAt env with the face, size, swatch and role of each glyph, for the view (golem-cli ADR 0006)
-- who: the size source, the part and the span of the glyphs (golem-cli ADR 0008)
runAtU :: DrawEnv -> (SizeSource, V.GlyphPart, SrcSpan, Maybe SrcSpan) -> Look -> Bool -> Bool -> Int -> (Sp, Sp) -> Text -> ([P.Mark], [GlyphUse])
runAtU env who look v rotated scale pt txt = usesOf who look (runAt env look v rotated scale pt txt)

usesOf :: (SizeSource, V.GlyphPart, SrcSpan, Maybe SrcSpan) -> Look -> ([P.Mark], [RunGlyph]) -> ([P.Mark], [GlyphUse])
usesOf (src, gp, sp, box) look (ms, us) = (ms, [GlyphUse r g t (k `div` 2) (lkSize look) (lkColor look) part src gp sp at look status rect origins False | ((r@(P.FontRef k), g, t, part, status, rect), at, origins) <- zip3 us (clusterSpans sp box us) (glyphOrigins sp us)])

{- | The places in the source of the characters of each glyph of a run
(root ADR 0663), from the table of the origins of its span: a glyph
takes as many characters as its text has. A span without a table whose
range is as long as the text is of the text written as it is, as a line
of code; another span without a table is of characters the source does
not have, as the number of a heading. When the table does not fit the
text of the glyphs, the places are not known.
-}
glyphOrigins :: SrcSpan -> [RunGlyph] -> [Maybe [Maybe SrcSpan]]
glyphOrigins sp us = case (spanOrigins sp, tracedCharacters (verbatimOrigins sp text) text) of
  (_, Just chars) -> map Just (snd (mapAccumL (\rest t -> let (mine, more) = splitAt (T.length t) rest in (more, mine)) chars texts))
  (Nothing, Nothing) -> [Just (replicate (T.length t) Nothing) | t <- texts]
  (Just _, Nothing) -> Nothing <$ us
  where
    texts = [t | (_, _, t, _, _, _) <- us]
    text = T.concat texts

{- | The characters of the cluster of each glyph of a run, within the
characters of its box (golem-pdf ADR 0019): a glyph with text starts a
cluster after the text of the glyphs before it, a glyph without text is in
the cluster of the glyph before it. Where the source has no characters for
the box, or the text runs past them, the glyph has the span of its box, or
the span of the source.
-}
clusterSpans :: SrcSpan -> Maybe SrcSpan -> [RunGlyph] -> [SrcSpan]
clusterSpans sp Nothing us = map (const sp) us
clusterSpans _ (Just box) us = go 0 box us
  where
    go _ _ [] = []
    go off previous ((_, _, t, _, _, _) : rest)
      | T.null t = previous : go off previous rest
      | otherwise =
          let n = BS.length (TE.encodeUtf8 t)
              start = spanStart box + off
              here = if start + n <= spanEnd box then mkSpan (spanFile box) start (start + n) else box
           in here : go (off + n) here rest

-- | The glyphs of a run as one cluster, a tate-chu-yoko (root ADR 0663).
joined :: ([P.Mark], [GlyphUse]) -> ([P.Mark], [GlyphUse])
joined = fmap (zipWith (\i u -> u {guJoined = i > (0 :: Int)}) [0 ..])

-- the glyphs of a box, of a part
-- and the characters of the box where the source has them (golem-pdf ADR 0019)
whoOf :: V.GlyphPart -> BoxContent -> (SizeSource, V.GlyphPart, SrcSpan, Maybe SrcSpan)
whoOf gp c = (fst (bcSource c), gp, snd (bcSource c), at)
  where
    sp = snd (bcSource c)
    at
      | bcAt c >= 0 = Just (mkSpan (spanFile sp) (bcAt c) (bcAt c + BS.length (TE.encodeUtf8 (bcText c))))
      | otherwise = Nothing

-- a line at a distance across the type area: the baseline from its
-- top edge, or the centre line from its right edge
lineStart :: DrawEnv -> Rect -> Sp -> (Sp, Sp)
lineStart env ta cross
  | vertical = (rectX ta + rectW ta - cross, rectY ta + rectH ta)
  | otherwise = (rectX ta, rectY ta + rectH ta - cross)
  where
    vertical = pgVertical (deGeom env)

-- a line drawn with its record for the view (golem-cli ADR 0006)
entry :: DrawEnv -> Text -> SrcSpan -> Rect -> Sp -> SetLine -> (LineRec, ([P.Content], [DrawnUse]))
entry env kind sp ta cross = entryAt env kind sp (lineStart env ta cross)

entryAt :: DrawEnv -> Text -> SrcSpan -> (Sp, Sp) -> SetLine -> (LineRec, ([P.Content], [DrawnUse]))
entryAt env kind sp start sl = (LineRec kind sp (lineFace env start sl) (overfullOf sp sl) (pictureOverfulls env sl) (codeBackgrounds env start sl) (linkRects env start sl) (pictureRects env start sl) (decorationRecords env start sl) (overfullInRange sl) Nothing V.RuleInPage False, drawLineAt env start sl)

{- | The placed items of a line that has a box of the kind asked for, and
none of any other line: most lines have no link, picture, decoration or
background, and are not placed again to find that out.
-}
placedWith :: (BoxContent -> Bool) -> SetLine -> [(Item, Sp)]
placedWith wanted sl
  | any (\case Box _ c -> wanted c; _ -> False) (lineItems l) = placeLine l
  | otherwise = []
  where
    l = slLine sl

-- | The underlines and strikethroughs of a line as golem preflight sees them (docs/adr/0270).
decorationRecords :: DrawEnv -> (Sp, Sp) -> SetLine -> [(Text, Rect, Sp, Maybe P.Swatch)]
decorationRecords env start sl = [(k, band, ruleThinnest w st, decorationSwatch env (decColor d)) | (k, d, band, w, st) <- decorationBands env start sl]

{- | What a line draws besides its characters: the backgrounds of inline
code (golem-driver ADR 0029), the underlines and the strikethroughs,
filled shapes of the line styles (docs/adr/0270). The backgrounds and the
underlines are drawn before the characters, the strikethroughs after
them; a running head and a folio draw them too (docs/adr/0410).
-}
decorationMarks :: DrawEnv -> (Sp, Sp) -> SetLine -> ([P.Mark], [P.Mark], [P.Mark])
decorationMarks env start sl = ([P.Saved [P.SetColor sw, P.Rule rr] | (sw, rr) <- codeBackgrounds env start sl], linesOf True, linesOf False)
  where
    vertical = pgVertical (deGeom env)
    linesOf under = concat [ruleMarks (decorationSwatch env (decColor d)) (ruleShapes vertical band st) | (k, d, band, _, st) <- decorationBands env start sl, (k == "下線") == under]

{- | The underlines and strikethroughs of a line (docs/adr/0270): each run
of boxes of one value, with the glue between them, from the start of its
first box to the end of its last; a run does not cross the line. The band
of the line across it from its basis: in horizontal text an underline has
its top edge the offset below the bottom of the face of the basis (its
height the size, the baseline at 0.88 of it), a strikethrough its centre
the offset above the centre of the face; in vertical text an underline has
its left edge the offset right of the right edge of the face (the width
the size, centred on the line), or of the readings and the kenten of the
run when it has some, a strikethrough its centre the offset right of the
centre line. The face of the basis moves with its baseline shift.
-}
decorationBands :: DrawEnv -> (Sp, Sp) -> SetLine -> [(Text, Decoration, Rect, Sp, RuleStyle)]
decorationBands env (x0, y0) sl =
  [ (kind, d, band, decWeight d, decStyle d)
  | (kind, under, sel) <- [("下線", True, lkUnderline), ("打ち消し線", False, lkStrikethrough)],
    run@((s0, _, c) : _) <- groupWhen (\(_, _, p) (_, _, q) -> sel (bcLook p) == sel (bcLook q)) boxes,
    Just d <- [sel (bcLook c)],
    let e0 = maximum [o + w | (o, w, _) <- run]
        band = bandOf under d run (slIndent sl + s0) (slIndent sl + e0)
  ]
  where
    boxes = [(off, w, c) | (Box w c, off) <- placedWith (\c -> isJust (lkUnderline (bcLook c)) || isJust (lkStrikethrough (bcLook c))) sl, boxKind c /= KindKern]
    vertical = pgVertical (deGeom env)
    half x = Sp (unSp x `div` 2)
    bandOf under d run s0 e0 =
      let w = decWeight d
          s = decSize d
          off = decOffset d
       in if vertical
            then
              let centre = x0 + decShift d
                  -- the right edge of the readings and the kenten of the run, if any
                  readings = concat [overRight c | (_, _, c) <- run]
                  left = (if null readings then centre + half s else x0 + maximum readings) + off
                  x
                    | under && decSideLeft d = centre - half s - off - w
                    | under = left
                    | otherwise = centre + off - half w
               in Rect x (y0 - e0) w (e0 - s0)
            else
              let bottom = y0 + decShift d - (s - zwToSp s baselineRatio)
                  y = if under then bottom - off - w else bottom + half s + off - half w
               in Rect (x0 + s0) y (e0 - s0) w
    -- how far right of the centre line the reading or the kenten of a box reaches in vertical text
    overRight c = case boxKind c of
      kind
        | kind `elem` [KindRuby, KindGroupRuby],
          (base, reading) <- T.breakOn "|" (bcText c),
          T.length reading > 1,
          -- a reading before the base, the reading on the other side of one after it included (root ADR 0511)
          roSide (lkRubyOptions (bcLook c)) /= RubyAfter || isJust (lkRubyOtherReading (bcLook c)) ->
            let look = bcLook c
                looks = map snd (rubyBaseUnits look (bcBaseLooks c) base)
                big = if null looks then lkSize look else maximum (map lkSize looks)
                rsize = lkSize (readingLook look)
                beforeMarks = if roSide (lkRubyOptions look) == RubyAfter then roOtherKenten (lkRubyOptions look) else roReadingKenten (lkRubyOptions look)
                extra = if any isJust beforeMarks then half rsize else 0
             in [rubyOverhang True 0 big rsize (lkBaselineShift look) + extra]
      KindKenten | Just _ <- lkKenten (bcLook c) -> let look = bcLook c in [kentenOverhang True 0 (lkSize look) 0 (lkBaselineShift look)]
      _ -> []

-- | The swatch of a name of [color.swatches].
decorationSwatch :: DrawEnv -> Maybe Text -> Maybe P.Swatch
decorationSwatch env name = name >>= pdfSwatch (piStyle (deInput env))

{- the backgrounds of inline code on a line (golem-driver ADR 0029): each
run of boxes of one swatch, with the spaces between them, from the
start of its first box to the end of its last, across the face of the
line; a run of code ends at a box with padding after it or before
the next one -}
codeBackgrounds :: DrawEnv -> (Sp, Sp) -> SetLine -> [(P.Swatch, Rect)]
codeBackgrounds env (x0, y0) sl =
  let size = slSize sl
      boxes = [(off, w, c) | (Box w c, off) <- placedWith (isJust . lkBackground . bcLook) sl, boxKind c /= KindKern]
      breaksBefore (_, _, p) (_, _, c) = bcPadEnd p > 0 || bcPadStart c > 0 || lkBackground (bcLook p) /= lkBackground (bcLook c)
      runs = groupWhen (\a b -> not (breaksBefore a b)) boxes
      rectOf = faceRect vertical size (x0, y0)
   in [ (sw, rectOf (slIndent sl + s0) (slIndent sl + e0))
      | run@((s0, _, c) : _) <- runs,
        let e0 = maximum [o + w | (o, w, _) <- run],
        Just name <- [lkBackground (bcLook c)],
        Just sw <- [pdfSwatch style name]
      ]
  where
    style = piStyle (deInput env)
    vertical = pgVertical (deGeom env)

{- the rectangle of the face of a line of a size from s0 to e0 along it: in
horizontal text the height of the size, the baseline at the ratio; in
vertical text the width of the size, centred on the line -}
faceRect :: Bool -> Sp -> (Sp, Sp) -> Sp -> Sp -> Rect
faceRect vertical size (x0, y0) s0 e0
  | vertical = Rect (x0 - Sp (unSp size `div` 2)) (y0 - e0) size (e0 - s0)
  | otherwise = Rect (x0 + s0) (y0 - (size - zwToSp size baselineRatio)) (e0 - s0) size

-- | Positions and advances used both for drawing a ruby and for its link rectangles.
rubyPositions :: DrawEnv -> (Bool, Bool) -> Sp -> BoxContent -> (Text, Look, [Look], [Text], [Sp], RubyPlacement)
rubyPositions env edges w c = rubyPositionsFor env edges w c Nothing

rubyReadingUnits :: LoadedFonts -> Look -> Text -> [Text]
rubyReadingUnits fonts look =
  let split = map T.singleton . T.unpack
   in maybe split (\matches -> unicodeFontUnits (matches look) split) (unicodeFontMatcher fonts)

rubyUnitAdvance :: LoadedFonts -> Bool -> Look -> Text -> Sp
rubyUnitAdvance fonts vertical look = toSp (lkSize look) . rubyUnitAdvanceEm fonts vertical look

rubyUnitAdvanceEm :: LoadedFonts -> Bool -> Look -> Text -> Rational
rubyUnitAdvanceEm fonts vertical look u = case T.uncons u of
  Just (c, rest)
    | T.null rest -> lfAdvance fonts (shaping c) c
    | otherwise -> lfWordAdvance fonts (shaping c) u
  Nothing -> 0
  where
    shaping c
      | isEmojiCluster u, Just matches <- unicodeFontMatcher fonts, matches look u = (regular c) {shVertical = vertical}
      | otherwise = regular c
    regular = shapingForFonts fonts vertical look

rubyPositionsFor :: DrawEnv -> (Bool, Bool) -> Sp -> BoxContent -> Maybe Text -> (Text, Look, [Look], [Text], [Sp], RubyPlacement)
rubyPositionsFor env edges w c replacement =
  let look = bcLook c
      fonts = deFonts env
      vertical = pgVertical (deGeom env)
      style = piStyle (deInput env)
      kind = boxKind c
      (base, reading) = T.breakOn "|" (bcText c)
      rt = fromMaybe (T.drop 1 reading) replacement
      rlook = readingLook look
      (baseUnits, baseLooks) = unzip (rubyBaseUnits look (bcBaseLooks c) base)
      readingUnits = rubyReadingUnits fonts rlook rt
      rstyle = rubyStyleWith (lkRubyOptions look) (rubyStyleOf style (lkSize look))
      -- the base-tracking between two base characters, the tracking of the reading between two reading characters (root ADR 0507)
      baseAdv = trackInside (baseGaps rstyle (map lkSize baseLooks)) (zipWith (rubyUnitAdvance fonts vertical) baseLooks baseUnits)
      readAdv = trackInside (unitGaps (thousandths (lkTracking rlook) (lkSize rlook)) rt readingUnits) (map (rubyUnitAdvance fonts vertical rlook) readingUnits)
      {- the tracking after the box is outside the ruby (docs/adr/0370), and so
      is the base-tracking after a segment that another follows (root ADR 0507) -}
      outer = thousandths (lkTracking look) (lkSize look) + segmentGap rstyle (lkRubyFollowed look) (map lkSize baseLooks)
      rp = placeRubyAtEdges edges (w - if snd edges then 0 else outer) rstyle (if kind == KindRuby then MonoRuby else GroupRuby) baseAdv readAdv (bcEdgeStart c, bcEdgeEnd c + outer)
   in (rt, rlook, baseLooks, baseUnits, baseAdv, rp)

-- Recover the outer allowance only for ruby boxes at the physical edges.
-- Shared by PDF glyphs and link rectangles, without moving interior boxes.
rubyEdgeGeometry :: Line -> Int -> Sp -> BoxContent -> (Sp, Sp, (Bool, Bool))
rubyEdgeGeometry line index width c =
  let boxes = [i | (i, Box {}) <- zip [0 :: Int ..] (lineItems line)]
      atStart = case boxes of i : _ -> i == index; [] -> False
      atEnd = case reverse boxes of i : _ -> i == index; [] -> False
      (start, end) = lineEdge line
      before = if atStart then max 0 start else 0
      after = if atEnd then end else 0
   in if boxKind c `elem` [KindRuby, KindGroupRuby] then (negate before, width + before + after, (atStart, atEnd)) else (0, width, (False, False))

rubyBaseLeaf :: Leaf -> Look -> Leaf
rubyBaseLeaf base@(Leaf site _) look = maybe base (Leaf site) (lkRubyBaseLeaf look)

{- the links on a line (docs/adr ADR 0182): each run of boxes of one
target, with the glue between them, from the start of its first box to
the end of its last, across the face of the line, as 'codeBackgrounds';
the reading of a ruby is not in it -}

linkRects :: DrawEnv -> (Sp, Sp) -> SetLine -> [(LinkTarget, Maybe Leaf, SrcSpan, Rect)]
linkRects env start sl =
  [ (t, Just owner, source, faceRect vertical (slSize sl) start (slIndent sl + s0) (slIndent sl + e0))
  | run@((s0, _, Just t, owner, source, _) : _) <- groupWhen sameLink boxes,
    let e0 = maximum [o + w | (o, w, _, _, _, _) <- run]
  ]
  where
    boxes = concat [let (shift, width, edges) = rubyEdgeGeometry (slLine sl) i w c in parts edges (off + shift) width c | (i, (Box w c, off)) <- zip [0 :: Int ..] (placedWith (\c -> any (isJust . lkLink) (bcLook c : bcBaseLooks c)) sl), boxKind c /= KindKern]
    sameLink (_, _, x, _, _, a) (_, _, y, _, _, b) = x == y && a == b
    parts edges off w c
      | boxKind c `elem` [KindRuby, KindGroupRuby],
        any (isJust . lkRubyBaseLeaf) (bcBaseLooks c) =
          let (_, _, looks, _, advances, rp) = rubyPositions env edges w c
           in [(off + pos, width, lkLink lk, rubyBaseLeaf (bcLeaf c) lk, snd (bcSource c), if isJust (lkLink (bcLook c)) then Nothing else Just (rubyBaseLeaf (bcLeaf c) lk)) | (lk, pos, width) <- zip3 looks (rpBase rp) advances]
      | otherwise = [(off, w, lkLink (bcLook c), bcLeaf c, snd (bcSource c), Nothing)]
    vertical = pgVertical (deGeom env)

-- | The boxes of the pictures of TikZ on a line, each with its leaf (root ADR 0786).
pictureRects :: DrawEnv -> (Sp, Sp) -> SetLine -> [(Leaf, Rect)]
pictureRects env (x0, y0) sl =
  [ (bcLeaf c, pictureRect vertical (bcLook c) (if vertical then (x0, y0 - at) else (x0 + at, y0)) mb)
  | (Box _ c, off) <- placedWith (\c -> case bcMath c of Just MathBoxPicture {} -> True; _ -> False) sl,
    let at = off + slIndent sl,
    Just mb@MathBoxPicture {} <- [bcMath c]
  ]
  where
    vertical = pgVertical (deGeom env)

{- | Where a box of math of a look goes from its point on the line: on the
baseline, or turned in a vertical line, its baseline 0.3 em past the
middle (root ADR 0640).
-}
pictureRect :: Bool -> Look -> (Sp, Sp) -> MathBox -> Rect
pictureRect vertical look (ox, oy) = \case
  MathBoxPicture _ w0 h0 d0
    | vertical -> Rect (mathBaselineX look ox - d) (oy - w) (h + d) w
    | otherwise -> Rect ox (oy + lkBaselineShift look - d) w (h + d)
    where
      (w, h, d) = (at w0, at h0, at d0)
      at = toSp (lkSize look)
  _ -> Rect ox oy 0 0

-- | The baseline of math turned in a vertical line, from the middle of the line.
mathBaselineX :: Look -> Sp -> Sp
mathBaselineX look ox = ox + lkBaselineShift look - Sp (unSp (lkSize look * 3) `div` 10)

-- the face of a line: from its first box to the end of its last, the height of its size
lineFace :: DrawEnv -> (Sp, Sp) -> SetLine -> Maybe Rect
lineFace env (x0, y0) sl =
  let boxes = [(off, w) | (Box w c, off) <- placeLine (slLine sl), boxKind c /= KindKern]
      size = slSize sl
      s0 = slIndent sl + minimum (map fst boxes)
      e0 = slIndent sl + maximum [o + w | (o, w) <- boxes]
   in if null boxes
        then Nothing
        else
          Just
            ( if vertical
                then Rect (x0 - Sp (unSp size `div` 2)) (y0 - e0) size (e0 - s0)
                else Rect (x0 + s0) (y0 - (size - zwToSp size baselineRatio)) (e0 - s0) size
            )
  where
    vertical = pgVertical (deGeom env)

-- | The lines too long for the @text width@ of their node in the pictures of TikZ on a line (root ADR 0805).
pictureOverfulls :: DrawEnv -> SetLine -> [(Sp, SrcSpan)]
pictureOverfulls env sl =
  [ over
  | Box w c <- lineItems (slLine sl),
    Just (MathBoxPicture key _ _ _) <- [bcMath c],
    Just tf <- [Map.lookup key (deTikz env)],
    over <- tikzOverfulls w tf
  ]

{- how far a line sticks out of its measure, 'lineOverflow', and where
(docs/adr ADR 0210): the first character of the first box whose end is
past the measure, or the block of the line when that box has no
characters in the source or no box ends past the measure -}
overfullOf :: SrcSpan -> SetLine -> Maybe (Sp, SrcSpan)
overfullOf block sl =
  let l = slLine sl
      at = case [c | (Box w c, o) <- placeLine l, o + w > lineTarget l] of
        c : _ | bcAt c >= 0 -> mkSpan (spanFile (snd (bcSource c))) (bcAt c) (bcAt c)
        _ -> block
   in if lineOverflow l > 0 then Just (lineOverflow l, at) else Nothing

{- whether the box an overflow of a line is measured at, the first whose
end is past the measure, is of a range that does not break (docs/adr ADR
0272) -}
overfullInRange :: SetLine -> OverflowAt
overfullInRange sl =
  let l = slLine sl
   in case [c | lineOverflow l > 0, (Box w c, o) <- placeLine l, o + w > lineTarget l] of
        c : _
          | isUnitKind (boxKind c) -> OverflowUnit
          | lkNoBreak (bcLook c) -> OverflowNoBreak
        _ -> OverflowText

-- the block of a line: the unit whose first line is at or before it
spanOfLine :: DrawEnv -> Int -> SrcSpan
spanOfLine env lid = maybe styleSpan snd (Map.lookupLE lid (plLineSpans layout))
  where
    layout = deLayout env
    styleSpan = mkSpan (piStyleFile (deInput env)) 0 0

noteSpan :: DrawEnv -> NoteId -> SrcSpan
noteSpan env nid = case [lid | (lid, sl) <- Map.toList (plLines layout), (nid', _) <- slNotes sl, nid' == nid] of
  (lid : _) -> spanOfLine env lid
  [] -> styleSpan
  where
    layout = deLayout env
    styleSpan = mkSpan (piStyleFile (deInput env)) 0 0

-- a line from its start point: on the baseline, or on the centre line

{- | A line from its start point: its tagged content and artifacts
(docs/adr ADR 0183). The boxes of one leaf next to each other are one
piece of tagged content; the reading of a ruby is the leaf after its base,
or an artifact ('ReadingsAs'); the mark of kenten and the backgrounds of
inline code are artifacts.
-}
drawLineAt :: DrawEnv -> (Sp, Sp) -> SetLine -> ([P.Content], [DrawnUse])
drawLineAt env (x0, y0) sl =
  let l = slLine sl
      origin off0
        | vertical = (x0, y0 - off)
        | otherwise = (x0 + off, y0)
        where
          off = off0 + slIndent sl
      -- a point beside the line at a distance across it: right of a
      -- vertical line, above a horizontal baseline
      beside (ox, oy) dist
        | vertical = (ox + dist, oy)
        | otherwise = (ox, oy + dist)
      placed = placeLine l
      lastIx = length placed - 1
      -- the look of the last box before an item (a hyphen is drawn in it)
      lookBefore i = case [bcLook c | (Box _ c, _) <- reverse (take i placed)] of
        (lk : _) -> lk
        [] -> plainLook body (slSize sl)
      -- and its source
      whoBefore i = case [c | (Box _ c, _) <- reverse (take i placed)] of
        (c : _) -> whoOf V.PartBase c
        [] -> (SourceGrid, V.PartBase, styleSpan, Nothing)
      -- the box of nothing but its glyphs, in the arrays of its line
      boxRun found@(_, (it, off)) = case it of
        Box _ c
          | dePlain env, plainKind c, Just plain <- plainOf c off -> (lkColor (bcLook c), PlainPart (leafOf (bcLeaf c)) plain)
        _ -> let (colour, (ps, us)) = listedRun found in (colour, ListedPart ps us)
      plainOf c off =
        let look = bcLook c
            (rotated, pt) = boxPlace c off
            (source, _, sp, at) = whoOf V.PartBase c
         in plainBox fonts (source, sp, at) look vertical rotated (if bcExpandable c then lineExpansion l else 0) pt (bcText c)
      -- whether the characters of a box not upright are turned as rotated Latin, and their origin
      boxPlace c off =
        let look = bcLook c
            pre = case T.unpack (bcText c) of
              [ch] | boxKind c == KindPunctuation -> punctuationPre fonts vertical look ch
              _ -> 0
            -- a unit of vertical text not upright is turned as rotated Latin (root ADR 0602)
            rotated = boxKind c == KindRotated || isSidewaysUnit vertical c
            -- the glyphs of inline code after its padding (golem-driver ADR 0029)
            (ox, oy) = origin (off + bcPadStart c - pre)
            -- vertical glyph origins sit on the centre line; rotated Latin sits on a baseline beside it
            pt
              | vertical && rotated = (ox - Sp (unSp (lkSize look * 3) `div` 10), oy)
              | otherwise = (ox, oy) -- Identity-V: the origin is the top centre of the em box
         in (rotated, pt)
      plainKind c = case boxKind c of
        KindUpright -> not vertical
        KindTcy -> not vertical
        k
          | k `elem` [KindRuby, KindGroupRuby, KindKenten, KindNoteMark, KindWarichu, KindFit, KindMath, KindAki, KindKern, KindHide, KindDashes] -> False
          | otherwise -> not (vertical && isUprightUnitKind k)
      listedRun (i, (it, off)) = case it of
        Box w c ->
          let look = bcLook c
              size = lkSize look
              half = look {lkSize = Sp (unSp size `div` 2)}
              leaf = leafOf (bcLeaf c)
              whole r = ([(leaf, fst r)], snd r)
           in (,) (lkColor look) $ case boxKind c of
                kind
                  | kind `elem` [KindRuby, KindGroupRuby] ->
                      -- each base and reading character where placeRuby puts it (golem-layout ADR 0009);
                      -- each base character in its own look (golem-layout ADR 0011)
                      let (shift, rubyWidth, edges) = rubyEdgeGeometry l i w c
                          rubyOff = off + shift
                          (rt, rlook, baseLooks, baseUnits, _, rp) = rubyPositions env edges rubyWidth c
                          rsize = lkSize rlook
                          -- the reading sits beside the largest base character
                          big = if null baseLooks then size else maximum (map lkSize baseLooks)
                          across = rubyAcross vertical big rsize
                          -- a base character of another colour than the box is drawn in its own
                          inColour lk (marks, glyphs)
                            | lkColor lk /= lkColor look, Just sw <- swatchOf env lk = ([P.Saved (P.SetColor sw : marks)], glyphs)
                            | otherwise = (marks, glyphs)
                          -- each base character with the place in the source of its own characters (root ADR 0663)
                          baseWho from u = let (src, gp, sp, box) = whoOf V.PartBase c in (src, gp, sliceOrigins sp (bcText c) from (from + T.length u), box)
                          placed1 = [inColour lk (runAtU env (baseWho from u) lk vertical False 0 (origin (rubyOff + pos)) u) | (u, lk, pos, from) <- zip4 baseUnits baseLooks (rpBase rp) (scanl (+) 0 (map T.length baseUnits))]
                          primarySide = if roSide (lkRubyOptions look) == RubyAfter then RubyAfter else RubyBefore
                          afterAcross = if vertical then negate across else negate (zwToSp (big + rsize) (1 - baselineRatio) + zwToSp rsize baselineRatio)
                          -- the reading on the other side, opposite the reading (root ADR 0511)
                          readingRuns = (primarySide, rt, rp) : [(if primarySide == RubyBefore then RubyAfter else RubyBefore, other, otherPlacement) | Just other <- [lkRubyOtherReading look], let (_, _, _, _, _, otherPlacement) = rubyPositionsFor env edges rubyWidth c (Just other)]
                          readingPlaces = [(side, rubyReadingUnits fonts rlook text, rpReading placement) | (side, text, placement) <- readingRuns]
                          placed2 = [inColour rlook (runAtU env (whoOf V.PartRuby c) rlook vertical False 0 (beside (origin (rubyOff + pos)) (if side == RubyBefore then across else afterAcross)) u) | (side, units, positions) <- readingPlaces, (u, pos) <- zip units positions]
                          readingMarks side = if side == primarySide then roReadingKenten (lkRubyOptions look) else roOtherKenten (lkRubyOptions look)
                          -- Kenten options are indexed by original characters.
                          unitMarks side = snd . mapAccumL (\marks u -> (drop (T.length u) marks, join (listToMaybe marks))) (readingMarks side)
                          markSize = Sp (unSp rsize `div` 2)
                          marked =
                            [ inColour rlook (usesOf (whoOf V.PartKenten c) (rlook {lkSize = markSize}) (kentenMark env (lkFace rlook) shape markSize centre))
                            | (side, units, positions) <- readingPlaces,
                              (u, pos, Just shapeName) <- zip3 units positions (unitMarks side units),
                              Just (ch, _) <- [T.uncons u],
                              takesKenten ch,
                              let advance = rubyUnitAdvanceEm fonts vertical rlook u
                                  along = rubyOff + pos + zwToSp rsize (advance / 2)
                                  distance = if side == RubyBefore then across + kentenAcross vertical rsize (if vertical then 0 else 38 / 100) markSize else afterAcross - (if vertical then Sp (unSp rsize `div` 2) + Sp (unSp markSize `div` 2) else zwToSp rsize (1 - baselineRatio) + Sp (unSp markSize `div` 2))
                                  centre = beside (origin along) distance,
                              Just shape <- [kentenShapeFromName shapeName]
                            ]
                          -- the marks of the items before it, the last first
                          marksBefore = [concatMap snd (fst (snd (listedRun item))) | item <- reverse (take i (zip [0 ..] placed))]
                          dropped = vertical && dropsRubyBase marksBefore (concatMap fst placed1) (concatMap fst placed2)
                          readingLeaf =
                            leafOf (rubyTextLeaf (bcLeaf c)) >>= \owner -> case deReadings env of
                              ReadingsSpoken -> Just owner
                              ReadingsSilent -> if dropped then Just owner else Nothing
                              ReadingsTracked -> Just (if dropped then keptReading owner else owner)
                          bases = zipWith (\lk marks -> (leafOf (rubyBaseLeaf (bcLeaf c) lk), marks)) baseLooks placed1
                       in ([(owner, fst marks) | (owner, marks) <- bases] <> [(readingLeaf, concatMap fst placed2), (Nothing, concatMap fst marked)], concatMap (snd . snd) bases <> concatMap snd placed2 <> concatMap snd marked)
                KindKenten ->
                  {- the character, and the mark of its shape, half its size, the
                  centre of its ink box beside the em box (golem-driver ADR 0019):
                  above the middle of the advance in horizontal text, right of
                  the middle of the box in vertical text -}
                  let (b1, u1) = runAtU env (whoOf V.PartBase c) look vertical False 0 (origin off) (bcText c)
                      d = lkSize half
                      shift = lkBaselineShift look
                      parent = lfShape fonts (shapingForFonts fonts vertical look (T.head (bcText c))) (bcText c)
                      centre
                        | vertical = beside (origin (off + Sp (unSp size `div` 2))) (shift + kentenAcross True size 0 d)
                        | otherwise =
                            let adv = toSp size (sum (map shAdvance parent))
                                central = maybe 0 (lfEmBoxCentral fonts . shFace) (listToMaybe parent)
                             in beside (origin (off + Sp (unSp adv `div` 2))) (shift + kentenAcross False size central d)
                      (b2, u2) = maybe ([], []) (\sh -> usesOf (whoOf V.PartKenten c) (look {lkSize = d}) (kentenMark env (lkFace look) sh d centre)) (lkKenten look)
                   in ([(leaf, b1), (Nothing, b2)], u1 <> u2)
                KindNoteMark ->
                  {- the mark of a note in the look of mark-style (docs/adr/0177),
                  placed by the look of its place, the size s of the text and m of
                  the mark: in horizontal text the top of its em box at the top of
                  that of the text, s × (c_t + 1/2) − m × (c_m + 1/2) above the
                  baseline; in vertical text its parts along the line, their
                  column right-aligned with the em box of the text, (s − m)/2
                  right of the centre line (golem-driver ADR 0018). The baseline
                  shift of the mark moves it further, as other text. -}
                  let place = maybe look mbPlace (bcMark c)
                      s = lkSize place
                      (ox, oy) = origin off
                      emCentre lk = lfEmBoxCentral fonts (japaneseFace env lk)
                      above = Sp (round (toRational (unSp s) * (emCentre place + 1 / 2) - toRational (unSp size) * (emCentre look + 1 / 2)))
                      column = ox + Sp (unSp (s - size) `div` 2)
                      part (tag, t, o)
                        -- a tate-chu-yoko of the size of the mark, centred on its column (golem-driver ADR 0045)
                        | toEnum tag == KindTcy = joined (usesOf (whoOf V.PartBase c) look (tcyAt env look (column, oy - o) t))
                        | toEnum tag == KindRotated = runAtU env (whoOf V.PartBase c) look True True 0 (column - Sp (unSp (size * 3) `div` 10), oy - o) t
                        -- a kanji of the number set flat: half along the line, as wide across it (docs/adr/0381)
                        | toEnum tag == KindFlat = usesOf (whoOf V.PartBase c) look (flatAt env look (column, oy - o) t)
                        | otherwise = runAtU env (whoOf V.PartBase c) look True False 0 (column, oy - o) t
                   in whole $
                        if vertical
                          then mconcat (map part (maybe [(fromEnum KindText, bcText c, bcPadStart c)] mbParts (bcMark c)))
                          else runAtU env (whoOf V.PartBase c) look False False 0 (ox + bcPadStart c, oy + above) (bcText c)
                -- a tate-chu-yoko in vertical text: horizontal in its box of one character (golem-driver ADR 0045)
                KindUpright
                  | vertical ->
                      let (ox, oy) = origin off
                          flat = look {lkTracking = 0, lkBaselineShift = 0}
                          width = lookWidthBy fonts (uprightAdvance fonts) flat (bcText c)
                          baseline = oy - Sp (unSp size `div` 2) - toSp size (lfEmBoxCentral fonts (japaneseFace env look))
                       in whole (runAtU env (whoOf V.PartBase c) flat False False 0 (ox + lkBaselineShift look - Sp (unSp width `div` 2), baseline) (bcText c))
                KindWarichu ->
                  let (a, b) = fromMaybe (bcText c, "") (bcWarichu c)
                      quarter = Sp (unSp size `div` 4)
                      firstRow = if vertical then beside (origin off) quarter else beside (origin off) (toSp size (lfEmBoxCentral fonts (japaneseFace env look) / 2 + 1 / 4))
                      second = beside firstRow (negate (lkSize half))
                      row pt text =
                        let units = graphemeClusters text
                            measure u = case T.uncons u of
                              Nothing -> 0
                              Just (ch, _) -> toSp (lkSize half) (lfWordAdvance fonts (shapingForFonts fonts vertical half ch) u) + toSp (lkSize half) (toRational (lkTracking half) / 1000)
                            placedUnits = zip units (scanl (+) 0 (map measure units))
                            run (u, pos) =
                              let (ox, oy) = pt
                                  rotated = vertical && maybe False (isLatin half . fst) (T.uncons u)
                                  at
                                    | rotated = (ox - Sp (unSp (lkSize half * 3) `div` 10), oy - pos)
                                    | vertical = (ox, oy - pos)
                                    | otherwise = (ox + pos, oy)
                               in runAtU env (whoOf V.PartWarichu c) half vertical rotated 0 at u
                         in mconcat (map run placedUnits)
                   in whole (row firstRow a <> row second b)
                KindTcy | vertical -> whole (joined (usesOf (whoOf V.PartBase c) look (tcyAt env look (origin (off + bcPadStart c)) (bcText c))))
                -- the run of a box of a regex style, fitted to its box along the line (root ADR 0661)
                KindFit -> whole (joined (usesOf (whoOf V.PartBase c) look (fitAt env look vertical (origin off) (bcText c))))
                -- a piece of inline math or a row of a display formula (root ADR 0640)
                KindMath -> whole (usesOf (whoOf V.PartBase c) look (inlineMathAt env look vertical (origin off) (bcMath c)))
                -- the empty box of an [aki] draws nothing (golem-layout ADR 0012)
                KindAki -> ([], [])
                KindKern -> ([], [])
                KindHide ->
                  let (x, y) = origin off
                      centre = Sp (unSp size `div` 2)
                      rect
                        | vertical = Rect (x - centre) (y - w) size w
                        | otherwise = Rect x (y - zwToSp size (1 - baselineRatio)) w size
                   in whole ([hideRule rect], [])
                -- a run of full-width dashes: one line from end to end of its box (docs/adr ADR 0172)
                KindDashes -> whole (usesOf (whoOf V.PartBase c) look (dashesAt env look vertical (origin off) (bcText c)))
                {- a unit upright in vertical text (root ADR 0602): its Latin runs
                turned on a baseline beside the centre line, its other characters
                upright, one after the other by their advances -}
                k
                  | vertical && isUprightUnitKind k ->
                      let (ox, oy) = origin off
                          runs = unitRuns True look (bcText c)
                          widths = [zwToSp size (unitAdvance fonts True look r) | (_, r) <- runs]
                          run (turned, r) pos
                            | turned = runAtU env (whoOf V.PartBase c) look True True 0 (ox - Sp (unSp (size * 3) `div` 10), oy - pos) r
                            | otherwise = runAtU env (whoOf V.PartBase c) look True False 0 (ox, oy - pos) r
                       in whole (mconcat (zipWith run runs (scanl (+) 0 widths)))
                _ ->
                  let (rotated, pt) = boxPlace c off
                   in whole (runAtU env (whoOf V.PartBase c) look vertical rotated (if bcExpandable c then lineExpansion l else 0) pt (bcText c))
        Glue w _ _ kind _
          | Just count <- outlinedSpaceCount kind ->
              let (ox, oy) = origin off
                  size = lkSize (lookBefore i)
                  width = case drop (i + 1) placed of
                    (_, next) : _ -> next - off
                    [] -> w
                  r = if vertical then Rect (ox - Sp (unSp size `div` 2)) (oy - width) size (max 1 width) else Rect ox oy (max 1 width) size
                  lf = listToMaybe [leaf | (Box _ c, _) <- reverse (take i placed) <> drop (i + 1) placed, Just leaf <- [leafOf (bcLeaf c)]]
               in (lkColor (lookBefore i), ([(lf, [P.OutlineCluster (outlineDirection vertical) r (T.replicate count " ") []])], []))
        -- a word broken at the line end by the patterns or at a soft hyphen gets its hyphen (docs/adr ADR 0272)
        Penalty hw _ h
          | endsWithHyphen h && i == lastIx && hw > 0 ->
              let (ox, oy) = origin off
                  look = lookBefore i
                  size = lkSize look
                  -- the hyphen is of the leaf of the box before it
                  leafBefore = case [bcLeaf c | (Box _ c, _) <- reverse (take i placed)] of
                    (lf : _) -> leafOf lf
                    [] -> Nothing
                  r = runAtU env (whoBefore i) look vertical vertical 0 (if vertical then (ox - Sp (unSp (size * 3) `div` 10), oy) else (ox, oy)) "-"
               in (lkColor look, ([(leafBefore, fst r)], snd r))
        {- a line broken inside inline code other than at a space ends with
        the wrap mark, an artifact (golem-layout ADR 0034), small and
        light (golem-layout ADR 0042): the default mark a shape, another
        its glyphs, 3/5 of the size of the code before it, centred on its
        em box across the line, in half of its colour; upright in vertical
        text but Latin text, which is turned -}
        Penalty hw _ (WrapMark m)
          | i == lastIx && hw > 0 ->
              let (ox, oy) = origin off
                  look = lookBefore i
                  size = lkSize look
                  small = look {lkSize = wrapMarkSize size}
                  rotated = vertical && T.all (isLatin look) m
                  -- the em box of the mark centred where that of the code is: raised by (1 − 3/5)(0.88 − 1/2) of the size
                  lift = Sp (floor ((1 - wrapMarkScale) * (baselineRatio - 1 / 2) * toRational (unSp size)))
                  pt
                    | rotated = (ox - Sp (unSp (lkSize small * 3) `div` 10), oy)
                    | vertical = (ox, oy)
                    | otherwise = (ox, oy + lift)
                  colour = P.SetColor (wrapMarkSwatch (swatchOf env look))
                  r
                    | m == shapedWrapMark = (wrapMarkFills (wrapMarkPolygons vertical (ox, oy) size), [])
                    | otherwise = runAtU env (whoBefore i) small vertical rotated 0 pt m
               in (Nothing, ([(Nothing, [P.Saved (colour : fst r)])], snd r))
        _ -> (Nothing, ([], []))
      -- The default wrap shape, the concealment rectangle and a picture of TikZ draw without glyphs.
      hasShapeMark j = \case
        Box _ BoxContent {bcMath = Just MathBoxPicture {}} -> True
        Box _ c -> boxKind c == KindHide
        Penalty hw _ (WrapMark m) -> j == lastIx && hw > 0 && m == shapedWrapMark
        Glue {itemKind = kind} -> isJust (outlinedSpaceCount kind)
        _ -> False
      {- By the glyphs used, not the marks: the marks need the ToUnicode
      entries of every page (golem-driver ADR 0030). -}
      parts = [r | (j, p) <- zip [0 :: Int ..] placed, let r = boxRun (j, p), drawnPart (snd r) || hasShapeMark j (fst p)]
      drawnPart = \case
        PlainPart _ _ -> True
        ListedPart _ us -> not (null us)
      allPlain = all (\case (_, PlainPart _ _) -> True; _ -> False) parts
      -- each piece of a box with its leaf and swatch, in order, and the uses of the glyphs
      rows = plainRows [case part of PlainPart lf box -> Right ((lf, col), box); ListedPart ps us -> Left (col, ps, us) | (col, part) <- parts]
      pieces =
        concat
          [ case row of
              Left (col, ps, _) -> [(lf, col, PieceMarks ms) | (lf, ms) <- ps, not (null ms)]
              Right (boxes, line) -> [(lf, col, PieceSlice (pnBuf line) from to) | let ends = map snd (pnBoxes line), ((lf, col), from, to) <- zip3 boxes (0 : ends) ends]
          | row <- rows
          ]
      uses = concatMap (\case Left (_, _, us) -> map OneUse us; Right (_, line) -> [PlainUses line]) rows
      marksOf = \case
        PieceMarks ms : rest -> ms <> marksOf rest
        PieceSlice buf from to : PieceSlice _ from' to' : rest | to == from' -> marksOf (PieceSlice buf from to' : rest)
        PieceSlice buf from to : rest -> P.GlyphSlice buf from to (plainReplacements (deTextEntries env) buf from to) : marksOf rest
        [] -> []
      pictureCarriers =
        Map.fromList
          [ (lf, carrier)
          | (Box _ c, off) <- placed,
            Just picture@(MathBoxPicture key _ _ _) <- [bcMath c],
            Just lf <- [leafOf (bcLeaf c)],
            Just tf <- [Map.lookup key (deTikz env)],
            Just carrier <- [figureLabelCarrier (pictureRect vertical (bcLook c) (origin off) picture) (tikzFigureLabelTexts (deInput env) tf)]
          ]
      -- boxes of the same swatch in a row share one saved colour, inside the content of their leaf
      coloured grp = case grp of
        ((_, Just name, _) : _)
          | Just sw <- swatchOf env (plainLook body 0) {lkColor = Just name} -> [P.Saved (P.SetColor sw : marksOf [ms | (_, _, ms) <- grp])]
        _ -> marksOf [ms | (_, _, ms) <- grp]
      contentOf grp@((lf, _, _) : _) =
        let ms = concatMap coloured (groupBy (\(_, a, _) (_, b, _) -> a == b) grp)
            tagged = maybe (P.Artifact P.Layout ms) (`P.Tagged` ms) lf
         in maybe [tagged] (\carrier -> [tagged, carrier]) (lf >>= (`Map.lookup` pictureCarriers))
      contentOf [] = [P.Artifact P.Layout []]
      (backMarks, underMarks, strikeMarks) = decorationMarks env (x0, y0) sl
      layer ms = [P.Artifact P.Layout ms | not (null ms)]
      spine = foldr (\m z -> (case m of P.Saved ms -> spine ms; _ -> ()) `seq` z) ()
      content = layer backMarks <> layer underMarks <> concatMap contentOf (groupBy (\(a, _, _) (b, _, _) -> a == b) pieces) <> layer strikeMarks
   in -- a line of plain boxes keeps nothing but its arrays until the PDF is written
      (content, if allPlain then foldr (\c z -> spine (P.contentMarks c) `seq` z) () content `seq` uses else uses)
  where
    fonts = deFonts env
    vertical = pgVertical (deGeom env)
    body = bodyRole (piStyle (deInput env))
    styleSpan = mkSpan (piStyleFile (deInput env)) 0 0

-- | What a box draws: its glyphs alone, for the arrays of its line, or marks by their leaves with the uses of their glyphs.
data LinePart = PlainPart !(Maybe P.LeafId) !PlainBox | ListedPart [(Maybe P.LeafId, [P.Mark])] [GlyphUse]

-- | A piece of the content of a line: marks, or the glyphs of an array from one to before another.
data LinePiece = PieceMarks [P.Mark] | PieceSlice !P.GlyphBuf !Int !Int

-- | The leaf of the structure tree of a box: none for a box of no place, an artifact (docs/adr ADR 0183).
leafOf :: Leaf -> Maybe P.LeafId
leafOf = \case
  Leaf [] _ -> Nothing
  Leaf site k -> Just (P.LeafId (site <> [k]))

-- | The leaf of the reading of a ruby box: the one after its base (golem-layout 'composeInlinesTree').
rubyTextLeaf :: Leaf -> Leaf
rubyTextLeaf (Leaf site k) = Leaf site (k + 1)

{- | A running head or a folio: an artifact of pagination (docs/adr ADR 0183).
The background, the underline and the strikethrough of its character
style are drawn as those of a horizontal line of the body of one box of
its text (docs/adr/0410), in vertical books too: the padding of code
before and after the text, which does not move the characters. A running
head that has more than text is drawn as a horizontal line of the body
(root ADR 0791).
-}
textAt :: DrawEnv -> Text -> LS.PageAnchor -> Maybe Text -> [Inline] -> (LineRec, ([P.Content], [DrawnUse]))
textAt env kind anchor name is =
  let style = piStyle (deInput env)
      look = masterLook style (pgFontSize (deGeom env)) name
      size = lkSize look
      source = maybe SourceGrid SourceCharacterStyle (name >>= charSizeSource style)
      (set, w) = masterLine (deInput env) (deGeom env) fonts look is
      x0 = case anAlign anchor of
        LS.AlignStart -> anX anchor
        LS.AlignCenter -> anX anchor - Sp (unSp w `div` 2)
        LS.AlignEnd -> anX anchor - w
      face = Rect x0 (anY anchor - (size - zwToSp size baselineRatio)) w size
      paint marks = case swatchOf env look of
        Nothing -> marks
        Just sw -> [P.Saved (P.SetColor sw : marks)]
      horizontal = env {deGeom = (deGeom env) {pgVertical = False}}
      -- the line, how far before the text it starts, and what it draws from its start
      (items, before, drawnFrom) = case set of
        -- the runs of the text set with the aki set of body (root ADR 0651)
        MasterText txt runs ->
          let pad = lkPadding look
              box = BoxContent txt False 0 0 (fromEnum KindText) look 0 0 [] pad pad noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing
              textFrom from l =
                let (backs, unders, strikes) = decorationMarks horizontal from l
                 in bimap (\marks -> [P.Artifact P.Pagination (backs <> unders <> paint marks <> strikes)]) (map OneUse) $
                      mconcat [runAtU env (source, V.PartBase, styleSpan, Nothing) look False False 0 (x0 + o, anY anchor) t | (o, t) <- runs]
           in ([Box (w + 2 * pad) box | not (T.null txt)], pad, textFrom)
        MasterItems composed lead -> (map (ofStyle source) composed, lead, \from -> first (map ofPage) . drawLineAt horizontal from)
      line = SetLine (naturalLine items) size 0 [] [] Nothing 0
      start = (x0 - before, anY anchor)
      record = LineRec kind styleSpan (Just face) Nothing [] (codeBackgrounds horizontal start line) [] [] (decorationRecords horizontal start line) OverflowText Nothing V.RuleInPage False
   in (record, drawnFrom start line)
  where
    fonts = deFonts env
    styleSpan = mkSpan (piStyleFile (deInput env)) 0 0
    {- a box of a line is of the running head of style.toml, not of the
    heading it is a copy of, and is in no leaf of the structure tree; its
    size is that of the running head unless a style in it decides it -}
    ofStyle source = \case
      Box w c -> Box w c {bcSource = (case fst (bcSource c) of SourceGrid -> source; own -> own, styleSpan), bcAt = -1, bcLeaf = noLeaf}
      item -> item
    ofPage = \case
      P.Artifact _ marks -> P.Artifact P.Pagination marks
      content -> content

{- one column of a page, against the rectangle of the column (docs/adr
ADR 0018): its text, its images and its rules -}

{- | Grid output was converted to sp at the pagination boundary. Free output
uses line boxes; its text is centered in each box before drawing.
-}
freePlacement :: DrawEnv -> Bool
freePlacement env = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle (deInput env)) >>= pageGrid)

blockStart :: DrawEnv -> Sp -> Sp
blockStart env position = position + if freePlacement env then faceOffset (pgLinePitch (deGeom env)) (pgFontSize (deGeom env)) else 0

-- Wrapped figures use their own origin, independently of the body row box.
figureStart :: DrawEnv -> Sp -> PlacedFigure -> Sp
figureStart env position pf
  | freePlacement env, Just _ <- pfWrap pf = position
  | otherwise = blockStart env position

linePosition :: DrawEnv -> Int -> Sp -> SetLine -> Sp
linePosition env lid position sl
  | freePlacement env =
      let pitch = Map.findWithDefault (pgLinePitch geom) lid (plLinePitches (deLayout env))
          size = slSize sl
          baseline = if pgVertical geom then Sp (unSp size `div` 2) else zwToSp size baselineRatio
       in position + faceOffset pitch size + baseline + slAcross sl
  | otherwise = position + gridLine geom 0 + slAcross sl
  where
    geom = deGeom env

drawColumn :: DrawEnv -> PageOutAt Sp -> ([(LineRec, ([P.Content], [DrawnUse]))], ([P.Content], [DrawnFigure], [GlyphUse]), ([P.Content], [(Text, Rect, Sp, Maybe P.Swatch)]), ([P.Content], [P.Swatch], [Rect]), Maybe [P.Content])
drawColumn env p =
  let n = poNumber p
      -- the columns of the page, or of the index (docs/adr ADR 0025)
      rects = if poColumnSet p == deBaseSet env then columnsFor geom n else columnSetRects geom n (poColumnSet p)
      ta = case drop (poColumn p) rects of
        (c : _) -> c
        [] -> typeAreaFor geom n
      -- a line drawn again on a later page, the header row of a table, is an artifact (docs/adr ADR 0183)
      again lid = maybe False (/= (n, poColumn p)) (Map.lookup lid (deFirstPlace env))
      orAgain lid e = if again lid then first (\rec -> rec {lrCopy = True}) (asArtifact P.Pagination e) else anchoredAt lid e
      -- the leader and the page number of an entry of the table of contents (golem-driver ADR 0009)
      tocTail lid tp =
        let lastLeaf = listToMaybe (reverse [bcLeaf c | Just sl <- [Map.lookup lid (plLines layout)], Box _ c <- lineItems (slLine sl), bcLeaf c /= noLeaf])
         in [(tpLeader tp, tpLeaderStart tp), (maybe id withLeaf lastLeaf (tpNumber tp), tpNumberStart tp)]
      {- the link of an entry of the table of contents on its last line, from
      its first box to the end of its page number, the leader inside it (docs/adr/0267) -}
      withTocLink slot lid e@(rec, x) = case Map.lookup lid (plTocPages layout) of
        Nothing -> e
        Just tp ->
          let tails = concat [linkRects env (lineStart env ta (gridAt slot)) (SetLine l (pgFontSize geom) start [] [] Nothing 0) | (l, start) <- tocTail lid tp]
              tailRects = [r | (_, _, _, r) <- tails]
              links = case (reverse (lrLinks rec), reverse tails) of
                ((t, lf, sp, r) : before, _) -> reverse before <> [(t, lf, sp, foldl' unionRect r tailRects)]
                -- a title without boxes: the link of the page number, in the leaf of the entry
                ([], (t, lf, sp, r) : _) -> [(t, lf, sp, foldl' unionRect r tailRects)]
                ([], []) -> []
           in (rec {lrLinks = links}, x)
      linePartsAt =
        [(slot, withTocLink slot lid (orAgain lid (entry env (if Map.member lid (plTocPages layout) then "目次の行" else "本文の行") (spanOfLine env lid) ta (linePosition env lid slot sl) sl))) | (slot, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines layout)]]
          {- the leader and page number of a table of contents entry (golem-driver
          ADR 0009): the page number in the leaf of the end of the entry, the
          leader an artifact (docs/adr ADR 0183); their link is that of the line (docs/adr/0267) -}
          <> [ (slot, withoutLinks (entry env "目次の行" (spanOfLine env lid) ta (gridAt slot) (SetLine l (pgFontSize geom) start [] [] Nothing 0)))
             | (slot, SLine lid) <- poSlots p,
               Just tp <- [Map.lookup lid (plTocPages layout)],
               (l, start) <- tocTail lid tp
             ]
          <> [(slot, orAgain lid (entry env "表の行" (spanOfLine env lid) ta (tableLineAt env slot from cell) cell)) | (slot, SLine lid) <- poSlots p, (from, cell) <- Map.findWithDefault [] lid (plTableLines layout)]
          -- the caption of a table, from its first grid line (docs/adr/0262)
          <> [ (slot, anchoredAt lid (entry env "キャプションの行" (spanOfLine env lid) ta (codeCaptionTop env slot (ccPitch cc) (ccSize cc) (ptRow pl')) (SetLine (ptLine pl') (ccSize cc) (ptIndent pl') [] [] Nothing 0)))
             | (slot, SLine lid) <- poSlots p,
               Just cc <- [Map.lookup lid (plTableCaptions layout)],
               pl' <- ccLines cc
             ]
          <> [ (slot, anchoredAt (lid + j) (entry env "見出しの行" (spanOfLine env lid) ta (headingLineAt env slot hb j sl) sl))
             | (slot, SHeading lid m) <- poSlots p,
               Just hb <- [Map.lookup lid (plHeadings layout)],
               (j, Just sl) <- [(j, Map.lookup (lid + j) (plLines layout)) | j <- [0 .. m - 1]]
             ]
          <> [ (slot, entry env "キャプションの行" (pfSpan pf) ta (captionLineAt env slot pf (ptRow pl')) (SetLine (ptLine pl') (pfCaptionSize pf) (captionIndent env ta pf + ptIndent pl') [] [] Nothing 0))
             | (slot, fid) <- placedFigures p,
               Just pf <- [Map.lookup fid (plFigures layout)],
               pl' <- pfCaption pf
             ]
          -- the rows of code blocks (golem-driver ADR 0017)
          <> [ (slot, anchoredAt (lid + j) (entry env "コードの行" (spanOfLine env lid) ta (codeRowAt env codeSlot (ciGeometry ci) k' j sl) sl))
             | (slot, SCode lid k _) <- poSlots p,
               Just ci <- [Map.lookup lid (plCodes layout)],
               let (_, codeSlot, k', _) = codePartOf (pgLinePitch geom) slot lid k ci,
               (j, Just sl) <- [(j, Map.lookup (lid + j) (plLines layout)) | j <- [0 .. k - 1]]
             ]
          -- the text at the end of a part that continues (an artifact, docs/adr ADR 0183), and the caption above the first part (golem-driver ADR 0023)
          <> [ (slot, asArtifact P.Pagination (entry env "コードの行" (spanOfLine env lid) ta (codeRowAt env codeSlot (ciGeometry ci) k' k sl) sl))
             | (slot, SCode lid k _) <- poSlots p,
               Just ci <- [Map.lookup lid (plCodes layout)],
               let (_, codeSlot, k', cont) = codePartOf (pgLinePitch geom) slot lid k ci,
               cont,
               Just l <- [ciContinued ci],
               let sl = SetLine l (ciSize ci) (ciIndent ci) [] [] Nothing 0
             ]
          <> [ (slot, anchoredAt lid (entry env "キャプションの行" (spanOfLine env lid) ta (codeCaptionLineAt env slot ci (ptRow pl')) (SetLine (ptLine pl') (ciCaptionSize ci) (ciStart ci + ptIndent pl') [] [] Nothing 0)))
             | (slot, SCode lid _ _) <- poSlots p,
               Just ci <- [Map.lookup lid (plCodes layout)],
               lid == ciFirst ci,
               pl' <- ciCaption ci
             ]
      lineParts = map snd linePartsAt
      -- the backgrounds, the bands and the borders of code blocks, drawn before everything (golem-driver ADR 0017, 0023)
      filledIn box marks = [(sw, m, Just box) | (sw, m) <- marks]
      bare marks = [(sw, m, Nothing) | (sw, m) <- marks]
      backgrounds =
        concat
          [ filledIn rect painted
              <> [ (sw, P.Saved [P.SetColor sw, P.Rule band], Just band)
                 | (r0, m, sw) <- ciBands ci,
                   let from = max r0 here
                       to = min (r0 + m) (here + k),
                   to > from,
                   let band = codeBand env ta codeSlot (ciGeometry ci) k' (from - here) (to - from) (ciStart ci)
                 ]
              <> bare border
          | (slot, SCode lid k spanLines) <- poSlots p,
            Just ci <- [Map.lookup lid (plCodes layout)],
            let (isFirst, codeSlot, k', _) = codePartOf (pgLinePitch geom) slot lid k ci
                here = lid - ciFirst ci
                rect = codeRect env ta codeSlot (spanLines - (if isFirst then ciCaptionSpan ci else 0)) (ciStart ci)
                -- the background and the border as those of a box (docs/adr/0271)
                paint = BoxPaint (ciBackground ci) ((\(sw, w) -> (sw, w, ciBorderStyle ci)) <$> ciBorder ci) (ciBorderSides ci) (ciRadius ci)
                (painted, border) = boxMarks vertical rect paint isFirst (here + k >= ciRows ci)
          ]
          -- the backgrounds and the borders of the parts of boxes (docs/adr/0271)
          <> concat
            [ filledIn rect painted <> bare border
            | seg <- poBoxes p,
              Just bi <- [Map.lookup (bsBox seg) (plBoxes layout)],
              let ids = [lid | (g, SLine lid) <- poSlots p, g >= bsFirst seg, g <= bsLast seg]
                  rect = boxAreaAt vertical ta (bsFirst seg - if freePlacement env then 0 else Sp (unSp (pgLinePitch geom - pgFontSize geom) `div` 2)) (bsLast seg - bsFirst seg) (bxStart bi) (bxEnd bi)
                  (painted, border) = boxMarks vertical rect (bxPaint bi) (bxFirst bi `elem` ids) (bxLast bi `elem` ids)
            ]
          {- the box of a heading under its lines (root ADR 0720): along the
          line the whole measure of the column, across the lines the face of
          the heading widened by the padding -}
          <> concat
            [ filledIn rect painted <> bare border
            | (slot, SHeading lid m) <- poSlots p,
              Just (paint, pad) <- [Map.lookup lid (plHeadingBoxes layout)],
              Just hb <- [Map.lookup lid (plHeadings layout)],
              Just sl <- [Map.lookup (lid + max 0 (m - 1)) (plLines layout)],
              let (start, across) = headingBoxAcross (hbOffset hb) (hbPitch hb) m (slSize sl) pad
                  rect = boxAreaAt vertical ta (blockStart env slot + start) across 0 0
                  (painted, border) = boxMarks vertical rect paint True True
            ]
      figures = [(slot, fid, figureRectAt geom n ta (figureStart env slot pf) pf, pf) | (slot, fid) <- placedFigures p, Just pf <- [Map.lookup fid (plFigures layout)]]
      {- a figure turned onto the page (golem-driver ADR 0034): its image
      and caption in its frame, turned into the type area; the view
      sees them where they land -}
      turnedOut =
        [ let pageTa = typeAreaFor geom n
              (paper, area) = turnedFrame geom t pageTa pf
              imageR = imageRect geom paper area 0 pf
              captions = [entry env "キャプションの行" (pfSpan pf) area (captionLineAt env 0 pf (ptRow pl')) (SetLine (ptLine pl') (pfCaptionSize pf) (pfCaptionStart pf + ptIndent pl') [] [] Nothing 0) | pl' <- pfCaption pf]
              onPage (rec, (_, uses)) = (rec {lrRect = P.turnRect t pageTa <$> lrRect rec, lrBackgrounds = [(sw, P.turnRect t pageTa r) | (sw, r) <- lrBackgrounds rec], lrLinks = [(lt, lf, sp, P.turnRect t pageTa r) | (lt, lf, sp, r) <- lrLinks rec], lrPictures = [(lf, P.turnRect t pageTa r) | (lf, r) <- lrPictures rec]}, ([], uses))
              (figM, figU) = figureMarkWithUses env fid imageR pf
           in (P.Moved (P.MoveTurn t pageTa) (figM : concatMap (fst . snd) captions), DrawnFigure (P.turnRect t pageTa imageR) (P.turnRect t pageTa imageR) pf, map onPage captions, figU)
        | (_, SPageFigure fid) <- poSlots p,
          Just pf <- [Map.lookup fid (plFigures layout)],
          Just t <- [pfTurn pf]
        ]
      {- a figure on a page of its own that covers it (root ADR 0509): its
      image covering the trimmed page or the page with its bleed, across a
      spread cut at the gutter, the caption over it in the type area -}
      pageOut =
        [ let pageTa = typeAreaFor geom n
              (pw, ph) = pgPageSize geom
              bleed = maybe 0 pageBleed (stPage style)
              -- the left page of a spread: the even page when its gutter is on its right
              firstLeft = LS.gutterSide (LS.pgBindingRight geom) (if even n then n else n - 1) == SideRight
              isLeft = (pgfHalf pgf == 0) == firstLeft
              r (x, y, w, h) = Rect (Sp (floor x)) (Sp (floor y)) (Sp (ceiling w)) (Sp (ceiling h))
              q (Sp v) = fromInteger v :: Rational
              (iw, ih) = pageFigureSize (pfContent pf)
              (imageR, clipR) = pageFigureRects (q pw, q ph) (q bleed) (pgfExtent pgf) (pgfSpread pgf) isLeft (iw, ih)
              (image, imageUses) = case (pfContent pf, labelledMarks env (pfSource pf) (pfSpan pf)) of
                (P.RasterFigure raster, _) -> ([rasterMark raster (P.ImageRef (if pgfHalf pgf == 0 then fid else fid - 1)) (r imageR)], [])
                (_, Just draw) -> draw (r imageR)
                _ -> ([P.Form (Map.findWithDefault (P.FormRef 0) (pfSource pf, pfPage pf) (deFormRefs env)) (r imageR)], [])
              leaf = P.LeafId (figureSite (pfUnit pf) <> [0])
              marks = [P.Clipped (r clipR) image]
              mark = if pgfHalf pgf == 0 then P.Tagged leaf marks else P.Artifact P.Pagination marks
              labels = case Map.lookup (pfSource pf) (deDrawings env) of
                Just (_, parts) -> [T.concat [ltText part | (part, _) <- sbParts label] | Right (_, label) <- parts]
                Nothing -> []
              labelledMark = if pgfHalf pgf == 0 then withFigureCarrier mark (figureSpokenLabels (pfUnit pf) (r clipR) labels) else mark
              captions = [entry env "キャプションの行" (pfSpan pf) pageTa (captionLineAt env 0 pf (ptRow pl')) (SetLine (ptLine pl') (pfCaptionSize pf) (ptIndent pl') [] [] Nothing 0) | pl' <- pfCaption pf]
           in -- the caption over the image: drawn after it (root ADR 0509)
              (labelledMark : concat [cs | (_, (cs, _)) <- captions], DrawnFigure (r clipR) (r imageR) pf, [(rec, ([], uses)) | (rec, (_, uses)) <- captions], if pgfHalf pgf == 0 then imageUses else [])
        | (_, SPageFigure fid) <- poSlots p,
          Just pf <- [Map.lookup fid (plFigures layout)],
          Just pgf <- [pfPageFigure pf]
        ]
      figResults = [(slot, figureMarkWithUses env fid r pf) | (slot, fid, r, pf) <- figures]
      figMarks = [mark | (_, (mark, _)) <- figResults]
      figUses = concat [uses | (_, (_, uses)) <- figResults] <> concat [u | (_, _, _, u) <- turnedOut] <> concat [u | (_, _, _, u) <- pageOut]
      hasSpokenLabels (_, (P.Moved _ [_, P.Tagged _ [P.PdfKitCarrier {}]], _)) = True
      hasSpokenLabels _ = False
      hasLabelledFigure = any hasSpokenLabels figResults
      -- Where a block figure has spoken labels, follow the layout slots in the content
      -- stream so a reader that ignores StructTreeRoot reaches the Figure
      -- before its caption and the later body (root ADR 0828).
      lineContent =
        if not hasLabelledFigure
          then concatMap (fst . snd) lineParts
          else
            let linesAt = Map.fromListWith (flip (<>)) [(slot, cs) | (slot, (_, (cs, _))) <- linePartsAt]
                figuresAt = Map.fromListWith (flip (<>)) [(slot, [mark]) | (slot, (mark, _)) <- figResults]
             in concat [Map.findWithDefault [] slot figuresAt <> Map.findWithDefault [] slot linesAt | slot <- nub (map fst (poSlots p))]
      -- one note's lines are in one line of the flow (golem-driver ADR 0018)
      noteLines = concat [[(nid, l) | l <- take cnt (drop from (Map.findWithDefault [] nid (deNoteBodies env)))] | (nid, from, cnt) <- poFootnotes p]
      -- the foot of the column, of its lines with @page-lines (docs/adr ADR 0030)
      bottomSlots = [poLines p - fromIntegral k * pgLinePitch geom | k <- [length noteLines, length noteLines - 1 .. 1]]
      noteParts = [entry env "脚注の行" (noteSpan env nid) ta (gridAt slot) (SetLine l (pgFontSize geom) 0 [] [] Nothing 0) | (slot, (nid, l)) <- zip bottomSlots noteLines]
      {- each rule with its band, the weight of its thinnest part, its
      marks and its swatch (golem-driver ADR 0028) -}
      rules =
        -- the rules of tables by their table styles (root ADR 0526)
        [ ("表の罫線", band, ruleThinnest (lsdWeight ls) (lsdStyle ls), maybe [] sdMarks (shapeMarks (pgPageSize geom) False sw (bandShape (snd (pgPageSize geom)) side band ls)), sw)
        | seg <- poTables p,
          Just tg <- [Map.lookup (tsTable seg) (deTableInks env)],
          let ends = Map.fromList (zip (map (tsTable seg +) (tgRowEnds tg)) [0 :: Int ..])
              -- the grid lines on the page that end a body row, but the last of the part, with the number of the row
              rowEnds = [(slot, row) | (slot, SLine lid) <- poSlots p, slot >= tsFirst seg, slot < tsLast seg, Just row <- [Map.lookup lid ends]]
              -- the grid lines of the table on the page, by their lines from the first of the table (root ADR 0636)
              slots = sortOn fst [(slot, lid - tsTable seg) | (slot, SLine lid) <- poSlots p, slot >= tsFirst seg, slot <= tsLast seg, lid >= tsTable seg, lid < tsTable seg + tgLines tg],
          (side, band, ls) <- tableRules env ta rowEnds slots seg tg,
          let sw = lsdColor ls >>= pdfSwatch style
        ]
          -- the rules of paragraphs and headings (golem-driver ADR 0027, 0028)
          <> [ (riKind info, band, ruleThinnest (rsWeight spec) (rsStyle spec), ruleShapeMarks env band (specLineStyle spec) sw, sw)
             | pr <- poRules p,
               Just info <- [Map.lookup (prId pr) (plRules layout)],
               Just spec <- [if prBefore pr then riBefore info else riAfter info],
               let band = paragraphRule env ta (riSize info) spec (prAt pr)
                   sw = ruleSwatch env spec
             ]
          <> [ ("区切りの罫線", band, ruleThinnest (Sp weight) lineStyle, ruleShapeMarks env band (LineStyleDef (Sp weight) color lineStyle) sw, sw)
             | (slot, SLine lid) <- poSlots p,
               Just (SeparatorRuleAppearance _ _ align len weight color stroke) <- [Map.lookup lid (plSeparatorRules layout)],
               let measure = if vertical then rectH ta else rectW ta
                   length' = maybe measure Sp len
                   along = case align of
                     "start" -> 0
                     "end" -> measure - length'
                     _ -> Sp (unSp (measure - length') `div` 2)
                   across = slot + Sp (unSp (pgLinePitch geom - Sp weight) `div` 2)
                   band =
                     if vertical
                       then Rect (rectX ta + rectW ta - across - Sp weight) (rectY ta + rectH ta - along - length') (Sp weight) length'
                       else Rect (rectX ta + along) (rectY ta + rectH ta - across - Sp weight) length' (Sp weight)
                   lineStyle = case stroke of
                     StrokeSolid -> RuleSolid
                     StrokeMulti ratios -> RuleMulti ratios
                     StrokeDashed dash gap -> RuleDashed (Sp dash) (Sp gap)
                     StrokeDotted gap -> RuleDotted (Sp gap)
                     StrokeJapaneseDots gap -> RuleJapaneseDots (Sp gap)
                     StrokeWavy -> RuleWavy
                   sw = color >>= pdfSwatch style
             ]
          <> [ ("脚注の罫線", r, ruleThinnest t (rsStyle rule), ruleShapeMarks env r (specLineStyle rule) sw, sw)
             | not (null noteLines),
               Just rule <- [stNotesRule style],
               let (r, t) = noteRule env ta rule (poLines p - fromIntegral (length noteLines) * pgLinePitch geom)
                   sw = ruleSwatch env rule
             ]
   in ( lineParts <> noteParts <> concat [cs | (_, _, cs, _) <- turnedOut] <> concat [cs | (_, _, cs, _) <- pageOut],
        (figMarks <> [m | (m, _, _, _) <- turnedOut] <> concat [ms | (ms, _, _, _) <- pageOut], [DrawnFigure r r pf | (_, _, r, pf) <- figures] <> [i | (_, i, _, _) <- turnedOut] <> [i | (_, i, _, _) <- pageOut], figUses),
        -- rules and the backgrounds of code are artifacts of layout (docs/adr ADR 0183)
        ([P.Artifact P.Layout (concat [ms | (_, _, _, ms, _) <- rules]) | not (null rules)], [(k, r, t, sw) | (k, r, t, _, sw) <- rules]),
        ([P.Artifact P.Layout [m | (_, m, _) <- backgrounds] | not (null backgrounds)], [sw | (sw, _, _) <- backgrounds] <> [sw | (_, _, _, _, Just sw) <- rules], [box | (_, _, Just box) <- backgrounds]),
        if not hasLabelledFigure
          then Nothing
          else
            Just
              ( lineContent
                  <> concatMap (fst . snd) noteParts
                  <> [m | (m, _, _, _) <- turnedOut]
                  <> concat [ms | (ms, _, _, _) <- pageOut]
              )
      )
  where
    geom = deGeom env
    layout = deLayout env
    style = piStyle (deInput env)
    vertical = pgVertical (deGeom env)
    gridAt slot = gridLine geom 0 + blockStart env slot

{- | The border of a text frame as drawn on a page (root ADR 0525, root ADR
0533): its kind, its swatch, its marks, the rectangle round them on the
page, the weight of its thinnest part, and how it lies on the gutter.
-}
data BorderDrawn = BorderDrawn
  { bdKind :: !Text,
    bdSwatch :: !(Maybe P.Swatch),
    bdMarks :: ![P.Mark],
    bdBounds :: !Rect,
    bdThinnest :: !Sp,
    bdGutter :: !V.RuleGutter
  }

{- the paths of a page, its text frames with their borders and those of
the other page of its spread that cross the gutter, clipped to @clip@
(root ADR 0492, root ADR 0533), then its columns, its sidenotes, once its
running head and folio -}
drawPage :: DrawEnv -> Rect -> [PageOutAt Sp] -> Maybe (Text, MasterGeometry) -> Maybe Text -> PageDrawn
drawPage env clip ps named bodyFrame = case ps of
  [] -> PageDrawn [] [] [] [] [] True 0 [] [] [] [] [] []
  (p : _) ->
    let n = poNumber p
        -- the body of a page with a master frame is in the frame (root ADR 0530)
        bodyEnv = maybe env (\r -> env {deGeom = bodyAreaGeometry (deGeom env) n r}) (bodyFrame >>= masterFrameRect inp (deGeom env) n)
        columns = map (drawColumn bodyEnv) ps
        -- a page of a figure that covers it has no running head, folio or frames of its master page (root ADR 0509)
        coveredPage = coveredByFigure layout ps
        master = snd <$> named
        masterParts = if coveredPage then [] else masterMarks env n (poBlank p) master (Map.findWithDefault [] n (deHeads env))
        {- the paths of the master page, in the order of its paths (root ADR
        0525), first on the page -}
        style = piStyle inp
        masterPaths =
          [ (shape, pdGradient pd)
          | Just (m, _) <- [named],
            Just md <- [Map.lookup m (stMasters style)],
            name <- mdPaths md,
            Just pd <- [Map.lookup name (stPaths style)],
            Just shape <- [LS.pathShape style pd]
          ]
        -- then those of @path, in the order of the book (root ADR 0525)
        paths = if coveredPage then [] else masterPaths <> Map.findWithDefault [] n (deManuscriptPaths env)
        pathsDrawn =
          [ (shape, fill, outline)
          | (shape, gradient) <- paths,
            let mirror = mirroredOn n (LS.shXFrom shape)
                fill = maybe [] (pathFillMarks (pgPageSize geom) mirror style shape) gradient
                outline = shapeMarks (pgPageSize geom) mirror (shapeSwatch shape) shape
          ]
        -- paths are artifacts of layout, as rules are (docs/adr ADR 0183)
        pathMarks = concat [fill <> maybe [] sdMarks outline | (_, fill, outline) <- pathsDrawn]
        pathContent = [P.Artifact P.Layout pathMarks | not (null pathMarks)]
        pathSwatches =
          [sw | (_, Just gradient) <- paths, (_, name) <- toList (gradientStops gradient), Just sw <- [pdfSwatch style name]]
            <> [sw | (sh, _, Just _) <- pathsDrawn, Just sw <- [shapeSwatch sh]]
        -- the border of a text frame placed on page k, as drawn on k (root ADR 0525)
        borderOf k f =
          listToMaybe
            ( drawnOn
                k
                [ ("フレームの枠", if isJust (pfrImage f) then shape {LS.shContent = LS.ImageContent} else shape)
                | Just fd <- [Map.lookup (pfrName f) (stFrames style)],
                  let frameStyle = if not (pfrMaster f) && isJust (frYBaseline fd) then docStyle inp (spanFile (pfrSpan f)) else style,
                  Just shape <- [frameShapeOf geom frameStyle fd]
                ]
            )
        drawnOn k shapes = [(kind, sh, d) | (kind, sh) <- shapes, Just d <- [shapeMarks (pgPageSize geom) (mirroredOn k (LS.shXFrom sh)) (shapeSwatch sh) sh]]
        -- x-from inside and outside mirror a shape on the pages whose spine is on the right and on the left (root ADR 0525)
        mirroredOn k = \case
          FromInside -> LS.gutterSideFor (pgLayout geom) k == Just SideRight
          FromOutside -> LS.gutterSideFor (pgLayout geom) k == Just SideLeft
          FromLeft -> False
        {- the border of a frame of the page: clipped when its band sticks
        out past the gutter, as the lines of frames are (root ADR 0533) -}
        ownBorder f = do
          (k, sh, d) <- borderOf n f
          let across = rectAcrossGutter n (sdBounds d)
          pure (BorderDrawn k (shapeSwatch sh) (if across then [P.Clipped clip (sdMarks d)] else sdMarks d) (sdBounds d) (sdThinnest d) (if across then V.RuleAcrossGutter else V.RuleInPage))
        {- the border of a frame of the other page m of the spread whose band
        sticks out past the gutter of m, moved by dx and clipped, when it
        meets the clip (root ADR 0533) -}
        partnerBorder m dx f = do
          (k, sh, d) <- borderOf m f
          let b = sdBounds d
              moved = b {rectX = rectX b + dx}
          if rectAcrossGutter m b && rectsMeet clip moved
            then Just (BorderDrawn k (shapeSwatch sh) [P.Clipped clip [P.Translated dx 0 (sdMarks d)]] moved (sdThinnest d) V.RuleAcrossFromPartner)
            else Nothing
        -- the frames of the page, each its image, its border and its lines, in the order they are placed (root ADR 0527, root ADR 0533)
        ownFrames =
          [ (frameImageMarksOf f, ownBorder f, [if acrossGutter n e then onGutter V.RuleAcrossGutter e else e | (r, sl) <- pfrLines f, let e = frameEntry f 0 r sl])
          | not coveredPage,
            f <- Map.findWithDefault [] n (plFrames layout)
          ]
        {- the frames of the other page of the spread, each its border and
        its lines that cross its gutter, moved by the width of the page,
        those that meet the clip, the lines without their links and
        measured by G09012 alone (root ADR 0492, root ADR 0533) -}
        partnerFrames =
          [ ( [],
              partnerBorder m dx f,
              [ (rec {lrOverfull = Nothing, lrPictureOverfulls = [], lrLinks = [], lrOverfullNoBreak = OverflowText, lrAnchor = Nothing}, part)
              | (r, sl) <- pfrLines f,
                acrossGutter m (frameEntry f 0 r sl),
                let moved@(movedRec, _) = frameEntry f dx r sl,
                maybe False (rectsMeet clip) (lrRect movedRec),
                let (rec, part) = onGutter V.RuleAcrossFromPartner moved
              ]
            )
          | not coveredPage,
            Just m <- [LS.spreadPartner (pgLayout geom) (dePageCount env) n],
            Just mSide <- [LS.gutterSideFor (pgLayout geom) m],
            let dx = if mSide == SideRight then negate pw else pw,
            f <- Map.findWithDefault [] m (plFrames layout)
          ]
        frames = ownFrames <> partnerFrames
        borders = [b | (_, Just b, _) <- frames]
        -- a frame drawn: its image (root ADR 0527), its border, an artifact of layout as rules are (docs/adr ADR 0183), then its lines
        frameContent (img, border, ls) = img <> [P.Artifact P.Layout (bdMarks b) | Just b <- [border]] <> concatMap (fst . snd) ls
        shapeSwatch sh = do
          ls <- LS.shLineStyle sh
          lsdColor ls >>= pdfSwatch style
        {- the image of each frame that holds one, clipped to the outline of the
        frame, as an artifact of the pages, before the borders (root ADR 0527) -}
        frameImagesOn = [(i, f) | not coveredPage, f <- Map.findWithDefault [] n (plFrames layout), Just i <- [pfrImage f]]
        frameImageMarksOf f = [P.Artifact P.Pagination [P.ClippedPath (fiClip i) marks] | Just i <- [pfrImage f], Just marks <- [fst <$> frameImageMark f i]]
        frameImageMark f i = case (fiContent i, labelledMarks env (fst (fiKey i)) (pfrSpan f)) of
          (P.RasterFigure raster, _) -> (\image -> ([rasterMark raster image (fiRect i)], [])) <$> Map.lookup (fiKey i) (deFrameImageRefs env)
          (_, Just draw) -> Just (draw (fiRect i))
          _ -> (\form -> ([P.Form form (fiRect i)], [])) <$> Map.lookup (fiKey i) (deFormRefs env)
        -- the labels of the drawings in the frames (root ADR 0808)
        frameUses = concat [uses | (i, f) <- frameImagesOn, Just (_, uses) <- [frameImageMark f i]]
        -- the (deHidden env) folio, after everything else of the page (golem-driver ADR 0021)
        hiddenParts = hiddenMarks env n
        -- sidenotes in the sidenote column of the page (golem-driver ADR 0006)
        sidenoteParts =
          [ entryAt env "傍注の行" (psSpan ps') (rectX area, rectY area + rectH area - (psTop ps' + fromIntegral (ptRow pl') * snPitch + zwToSp snSize' baselineRatio)) (SetLine (ptLine pl') snSize' (ptIndent pl') [] [] Nothing 0)
          | Just area <- [sidenoteAreaFor geom n],
            ps' <- Map.findWithDefault [] n (plSidenotes layout),
            let (_, snSize', snPitch) = sidenoteMetrics (docStyle inp (spanFile (psSpan ps'))) geom,
            pl' <- psLines ps'
          ]
        -- the lines of the text frames, as the running head, artifacts (root ADR 0438)
        frameParts = concat [ls | (_, _, ls) <- frames]
        columnParts = concat [t | (t, _, _, _, _) <- columns]
        allParts = columnParts <> sidenoteParts <> masterParts <> frameParts
        bodyContent
          | all (isNothing . fifth) columns = concatMap (fst . snd) (columnParts <> sidenoteParts <> masterParts) <> concat [fst3 f | (_, f, _, _, _) <- columns]
          | otherwise = concat [fromMaybe (concatMap (fst . snd) lines' <> fst3 figures') ordered | (lines', figures', _, _, ordered) <- columns] <> concatMap (fst . snd) (sidenoteParts <> masterParts)
        fifth (_, _, _, _, item) = item
        images = concat [snd3 f | (_, f, _, _, _) <- columns]
        figUsesAll = concat [thd3 f | (_, f, _, _, _) <- columns] <> frameUses
        fst3 (a, _, _) = a
        snd3 (_, b, _) = b
        thd3 (_, _, c) = c
        rules = concat [snd r | (_, _, r, _, _) <- columns]
        backs = concat [fst3 b | (_, _, _, b, _) <- columns]
     in PageDrawn
          { -- the paths, the frames, the body, the figures and the rules, the hidden folio (root ADR 0533)
            pdContent =
              pathContent
                <> concatMap frameContent frames
                <> backs
                <> bodyContent
                <> concat [fst r | (_, _, r, _, _) <- columns]
                <> concatMap fst hiddenParts,
            pdUses = concatMap (snd . snd) allParts <> concatMap snd hiddenParts <> map OneUse figUsesAll,
            pdFigureUses = figUsesAll,
            pdLines = [(rec, snd part) | (rec, part) <- allParts],
            pdLineColumns = concat [Just (poColumn p' + 1) <$ t | (p', (t, _, _, _, _)) <- zip ps columns] <> (Nothing <$ (sidenoteParts <> masterParts <> frameParts)),
            pdImages = images,
            -- the underlines and strikethroughs as rules for golem preflight (docs/adr/0270)
            pdRules = [(k, r, t, V.RuleInPage, sw) | (k, r, t, sw) <- rules] <> [(k, r, t, lrGutter rec, sw) | (rec, _) <- allParts, (k, r, t, sw) <- lrDecorations rec] <> [("パス", sdBounds d, sdThinnest d, V.RuleInPage, shapeSwatch sh) | (sh, _, Just d) <- pathsDrawn] <> [(bdKind b, bdBounds b, bdThinnest b, bdGutter b, bdSwatch b) | b <- borders],
            -- nothing but the master page (golem-cli ADR 0006)
            pdBlank = null columnParts && null sidenoteParts && null images && null rules && null backs,
            pdNumber = n,
            pdBackgrounds = concat [snd3 b | (_, _, _, b, _) <- columns] <> concat [map fst (lrBackgrounds rec) | (rec, _) <- allParts] <> [sw | (rec, _) <- allParts, (_, _, _, Just sw) <- lrDecorations rec] <> pathSwatches <> [sw | b <- borders, Just sw <- [bdSwatch b]],
            pdFills = concat [thd3 b | (_, _, _, b, _) <- columns] <> [box | (rec, _) <- allParts, (_, box) <- lrBackgrounds rec] <> [box | (_, fill, _) <- pathsDrawn, P.GradientPath _ path _ <- fill, Just box <- [pathExtent path]],
            pdLinks = concat [lrLinks rec | (rec, _) <- allParts],
            pdFrameImages = frameImagesOn
          }
  where
    inp = deInput env
    geom = deGeom env
    layout = deLayout env
    pw = fst (pgPageSize geom)
    -- a line of a frame in its writing mode, moved by dx (root ADR 0438, root ADR 0490)
    frameEntry f dx r sl =
      let envOf = if pfrVertical f == pgVertical geom then env else env {deGeom = geom {pgVertical = pfrVertical f}}
       in asArtifact P.Pagination (entryAt envOf V.frameLineKind (pfrSpan f) (first (+ dx) (frameLineStart f r sl)) sl)
    -- whether the face of a line on page k sticks out past its gutter (root ADR 0492)
    acrossGutter k (rec, _) = maybe False (rectAcrossGutter k) (lrRect rec)
    -- whether a rectangle on page k sticks out past its gutter; one that just touches it does not (root ADR 0492, root ADR 0533)
    rectAcrossGutter k r = case LS.gutterSideFor (pgLayout geom) k of
      Just SideRight -> rectX r + rectW r > pw
      Just SideLeft -> rectX r < 0
      _ -> False
    -- a line across the gutter, clipped (root ADR 0492)
    onGutter g (rec, (cs, us)) = (rec {lrGutter = g}, ([P.Artifact k [P.Clipped clip ms] | P.Artifact k ms <- cs], us))
    rectsMeet (Rect x y w h) (Rect x' y' w' h') = x < x' + w' && x' < x + w && y < y' + h' && y' < y + h

{- the band of a paragraph or heading rule in a column (golem-driver ADR
0027): along the line from the start of the column and start-indent,
its length or the rest of the measure; across from the start of the
em box of the first grid line -}
paragraphRule :: DrawEnv -> Rect -> Sp -> RuleSpec -> Sp -> Rect
paragraphRule env ta size spec at =
  let measure = if vertical then rectH ta else rectW ta
      start = dimToSp size (rsStartIndent spec)
      len = maybe (measure - start - maybe 0 (dimToSp size) (rsEndIndent spec)) (dimToSp size) (rsLength spec)
      w = rsWeight spec
   in if vertical
        then Rect (rectX ta + rectW ta - at - w) (rectY ta + rectH ta - start - len) w len
        else Rect (rectX ta + start) (rectY ta + rectH ta - at - w) len w
  where
    vertical = pgVertical (deGeom env)

{- the marks of a rule in its band (golem-driver ADR 0028): the shape of one
segment with the line style of the rule, drawn as the band again (root
ADR 0525) -}
ruleShapeMarks :: DrawEnv -> Rect -> LineStyleDef -> Maybe P.Swatch -> [P.Mark]
ruleShapeMarks env band ls sw =
  let geom = deGeom env
   in maybe [] sdMarks (shapeMarks (pgPageSize geom) False sw (ruleShape (snd (pgPageSize geom)) (pgVertical geom) band ls))

-- the line style of a rule spec: its weight, its swatch and its style (root ADR 0525)
specLineStyle :: RuleSpec -> LineStyleDef
specLineStyle spec = LineStyleDef (rsWeight spec) (rsColor spec) (rsStyle spec)

-- the swatch of a rule, if it has one (golem-driver ADR 0028)
ruleSwatch :: DrawEnv -> RuleSpec -> Maybe P.Swatch
ruleSwatch env rule = rsColor rule >>= pdfSwatch (piStyle (deInput env))

{- the rule before the footnotes from grid line firstLine (golem-driver ADR
0024): without spaces through the middle of the em box of the line
before; with them space-after above the em box of the first
footnote line. From the start of the line of the column, its near
edge and far edge measured from the top (the right in vertical text). -}
noteRule :: DrawEnv -> Rect -> RuleSpec -> Sp -> (Rect, Sp)
noteRule env ta rule firstLine =
  let p = pgLinePitch geom
      fs = pgFontSize geom
      w = rsWeight rule
      len = maybe 0 (dimToSp fs) (rsLength rule)
      far = case rsSpaceAfter rule of
        Nothing -> (blockStart env firstLine - p) + Sp (unSp fs `div` 2) - Sp (unSp w `div` 2)
        Just a -> blockStart env firstLine - dimToSp fs a - w
   in if vertical
        then (Rect (rectX ta + rectW ta - far - w) (rectY ta + rectH ta - len) w len, w)
        else (Rect (rectX ta) (rectY ta + rectH ta - far - w) len w, w)
  where
    geom = deGeom env
    vertical = pgVertical (deGeom env)

{- the rules of a table on a page by its table style (root ADR 0526,
golem-driver ADR 0008, 0031), each with the side of its band before it
and its line style. The rules across the lines are c outside the ink of
the table, half the space between the ink of two lines; in vertical text
the ink is the em box. Those of the rows are after the grid lines that
end the body rows given. The rules down the lines run from the centre of
the rule before the part to that of the rule after it, at the start, in
the middle of each gap between two columns, and at the end; the rules
across reach the outer edges of those at the start and the end, or the
width of the table. The rules down come first. Inside a region of joined
cells no rule is drawn (root ADR 0636): a rule between the columns runs in
pieces over the grid lines that do not leave it out, each from the centre
of the rule after the row before it, and a rule between the rows leaves
out the columns of a region over both rows, from the centre of the rule
before its first column to that after its last. -}
tableRules :: DrawEnv -> Rect -> [(Sp, Int)] -> [(Sp, Int)] -> TableSegmentAt Sp -> TableGeometry -> [(BandSide, Rect, LineStyleDef)]
tableRules env ta rowEnds slots seg tg =
  let p = pgLinePitch geom
      fs = pgFontSize geom
      (a, d)
        | vertical = (Sp (unSp fs `div` 2), fs - Sp (unSp fs `div` 2))
        | otherwise = (tgAscent tg, tgDescent tg)
      c = max 0 (Sp (unSp (p - a - d) `div` 2))
      base k = blockStart env k + (if vertical then Sp (unSp fs `div` 2) else zwToSp fs baselineRatio)
      before k = base k - a - c
      after k = base k + d + c
      half x = Sp (unSp x `div` 2)
      rs = tgRules tg
      cols = tgColumns tg
      shift = maybe 0 fst (listToMaybe cols)
      tableEnd = shift + tgWidth tg
      endCentre = tableEnd + half (tgColumnGap tg)
      start = maybe 0 (negate . half . lsdWeight) (trFrameStart rs)
      end = maybe tableEnd (\l -> endCentre - half (lsdWeight l) + lsdWeight l) (trFrameEnd rs)
      top = before (tsFirst seg)
      bottom = after (tsLast seg)
      -- a rule across the lines, its centre cy from the start of the column, from s0 to s1 along the line
      across' cy t (s0, s1)
        | vertical = Rect (rectX ta + rectW ta - cy - half t) (rectY ta + rectH ta - s1) t (s1 - s0)
        | otherwise = Rect (rectX ta + s0) (rectY ta + rectH ta - cy - half t) (s1 - s0) t
      -- a rule down the lines, its centre x along the line, from b0 to b1 across the lines
      down' x t (b0, b1)
        | vertical = Rect (rectX ta + rectW ta - b1) (rectY ta + rectH ta - x - half t) (b1 - b0) t
        | otherwise = Rect (rectX ta + x - half t) (rectY ta + rectH ta - b1) t (b1 - b0)
      -- the centre of the rule after column k along the line
      boundary k = case drop k cols of
        ((s, w) : _) -> s + w + half (tgColumnGap tg)
        [] -> end
      hiddenOn line = concat (take 1 (drop line (tgHiddenDowns tg)))
      -- the pieces of the rule after column k: the runs of grid lines that do not leave it out
      downPieces k = case tgHiddenDowns tg of
        [] -> [(top, bottom)]
        _ ->
          let marked = [(slot, k `notElem` hiddenOn line) | (slot, line) <- slots]
              previous = Map.fromList (zip (map fst (drop 1 marked)) (map fst marked))
              -- a piece starts at the top of the part or after the row before it, and ends at the bottom or after its row
              from s = maybe top after (Map.lookup s previous)
              to s = if Just s == fmap fst (listToMaybe (reverse marked)) then bottom else after s
           in [(from s0, to s1) | run@((s0, True) : _) <- groupBy (\x y -> snd x == snd y) marked, (s1, _) <- take 1 (reverse run)]
      -- the pieces of the rule after body row i along the line
      acrossPieces i = foldl cut [(start, end)] [(if c0 == 0 then start else boundary (c0 - 1), if c1 >= length cols - 1 then end else boundary c1) | (c0, c1) <- concat (take 1 (drop i (tgHiddenAcross tg)))]
      cut pieces (g0, g1) = concat [[(p0, min p1 g0) | p0 < g0] <> [(max p0 g1, p1) | p1 > g1] | (p0, p1) <- pieces]
      (sBefore, sAfter, sStart, sEnd)
        | vertical = (BeforeRight, BeforeLeft, BeforeTop, BeforeBottom)
        | otherwise = (BeforeTop, BeforeBottom, BeforeLeft, BeforeRight)
      h side cy ls = (side, across' cy (lsdWeight ls) (start, end), ls)
      v side x ls = (side, down' x (lsdWeight ls) (top, bottom), ls)
      downs =
        [v sStart 0 l | Just l <- [trFrameStart rs]]
          <> [(sStart, down' (s + w + half (tgColumnGap tg)) (lsdWeight l) piece, l) | Just l <- [trColumns rs], (k, (s, w)) <- zip [0 ..] (take (length cols - 1) cols), piece <- downPieces k]
          <> [v sEnd endCentre l | Just l <- [trFrameEnd rs]]
      acrosses =
        [h sBefore top l | Just l <- [trFrameBefore rs]]
          <> [h sBefore (after e) l | Just l <- [trHeader rs], Just e <- [tsHeaderEnd seg]]
          <> [(sBefore, across' (after e) (lsdWeight l) piece, l) | Just l <- [trRows rs], (e, i) <- rowEnds, piece <- acrossPieces i]
          <> [h sAfter bottom l | Just l <- [trFrameAfter rs]]
   in downs <> acrosses
  where
    geom = deGeom env
    vertical = pgVertical (deGeom env)

tableInk :: DrawEnv -> Int -> TableGeometry -> TableGeometry
tableInk env tid tg =
  let fs = pgFontSize geom
      inks =
        [ (toRational (unSp (guSize u)) * y1, toRational (unSp (guSize u)) * negate y0)
        | lid <- [tid .. tid + tgLines tg - 1],
          sl <- Map.findWithDefault [] lid (plTableLines layout),
          (_, cell) <- [sl],
          u <- glyphUses (snd (drawLineAt env (0, 0) cell)),
          Just (_, y0, _, y1) <- [lfInkBox fonts (guFace u) (guGlyph u)]
        ]
      emA = zwToSp fs baselineRatio
   in if null inks
        then tg {tgAscent = emA, tgDescent = fs - emA}
        else tg {tgAscent = Sp (round (maximum (map fst inks))), tgDescent = Sp (round (maximum (map snd inks)))}
  where
    geom = deGeom env
    fonts = deFonts env
    layout = deLayout env

{- row j of the k rows of a code block from grid line slot: the area
starts half the leading above the grid line, and the rows are centred
in it (golem-driver ADR 0017) -}
codeRowAt :: DrawEnv -> Sp -> CodeGeometry -> Int -> Int -> SetLine -> Sp
codeRowAt env slot g k j sl =
  let s = slSize sl
      areaTop = blockStart env slot - Sp (unSp (pgLinePitch geom - pgFontSize geom) `div` 2)
      top = areaTop + codeRowsTop g k + fromIntegral j * cgPitch g
   in top + (if vertical then Sp (unSp s `div` 2) else zwToSp s baselineRatio)
  where
    geom = deGeom env
    vertical = pgVertical (deGeom env)

{- a part of a code block from grid line slot with k rows (golem-driver
ADR 0023): whether it is the first part, the grid line of its rows
(after the caption), the rows it is centred as and whether it ends
with the text that it continues -}
codePartOf :: Sp -> Sp -> Int -> Int -> CodeInfo -> (Bool, Sp, Int, Bool)
codePartOf pitch slot lid k ci =
  let isFirst = lid == ciFirst ci
      cont = isJust (ciContinued ci) && lid + k < ciFirst ci + ciRows ci
   in (isFirst, slot + fromIntegral (if isFirst then ciCaptionSpan ci else 0) * pitch, k + (if cont then 1 else 0), cont)

-- line j of the caption of a code block: from the top of its grid line, j caption pitches on
codeCaptionLineAt :: DrawEnv -> Sp -> CodeInfo -> Int -> Sp
codeCaptionLineAt env slot ci = codeCaptionTop env slot (ciCaptionPitch ci) (ciCaptionSize ci)

-- line j of lines of a size and a pitch from the top of grid line slot (golem-driver ADR 0023, docs/adr/0262)
codeCaptionTop :: DrawEnv -> Sp -> Sp -> Sp -> Int -> Sp
codeCaptionTop env slot pitch cs j =
  let top = blockStart env slot + fromIntegral j * pitch
   in top + (if vertical then Sp (unSp cs `div` 2) else zwToSp cs baselineRatio)
  where
    vertical = pgVertical (deGeom env)

{- a line of a cell of a table on grid line slot (docs/adr/0262): a line at
the size of the grid on its grid line, a line of another size so far from
the top of its grid line, as the lines of a caption -}
tableLineAt :: DrawEnv -> Sp -> Sp -> SetLine -> Sp
tableLineAt env slot from sl
  | slSize sl == fs = gridLine geom 0 + blockStart env slot
  | otherwise = codeCaptionTop env slot from (slSize sl) 1
  where
    geom = deGeom env
    fs = pgFontSize geom

-- the band of m rows from row j of the k rows of a part, a code pitch each, from start to the end of the line
codeBand :: DrawEnv -> Rect -> Sp -> CodeGeometry -> Int -> Int -> Int -> Sp -> Rect
codeBand env ta slot g k j m start =
  let p = pgLinePitch geom
      areaTop = blockStart env slot - Sp (unSp (p - pgFontSize geom) `div` 2)
      top = areaTop + codeRowsTop g k + fromIntegral j * cgPitch g - Sp (unSp (cgPitch g - cgSize g) `div` 2)
      depth = fromIntegral m * cgPitch g
      measure = if vertical then rectH ta else rectW ta
   in if vertical
        then Rect (rectX ta + rectW ta - top - depth) (rectY ta + rectH ta - measure) depth (measure - start)
        else Rect (rectX ta + start) (rectY ta + rectH ta - top - depth) (measure - start) depth
  where
    geom = deGeom env
    vertical = pgVertical (deGeom env)

-- the area of a code block of n grid lines from grid line slot, from start to the end of the line
codeRect :: DrawEnv -> Rect -> Sp -> Int -> Sp -> Rect
codeRect env ta slot n start =
  let p = pgLinePitch geom
      areaTop = blockStart env slot - Sp (unSp (p - pgFontSize geom) `div` 2)
      across = fromIntegral n * p
      measure = if vertical then rectH ta else rectW ta
   in if vertical
        then Rect (rectX ta + rectW ta - areaTop - across) (rectY ta + rectH ta - measure) across (measure - start)
        else Rect (rectX ta + start) (rectY ta + rectH ta - areaTop - across) (measure - start) across
  where
    geom = deGeom env
    vertical = pgVertical (deGeom env)

-- line j of a heading block from grid line k (golem-driver ADR 0003)
headingLineAt :: DrawEnv -> Sp -> HeadingBlock -> Int -> SetLine -> Sp
headingLineAt env k hb j sl =
  let s = slSize sl
      top = blockStart env k + hbOffset hb + fromIntegral j * hbPitch hb
   in top + (if vertical then Sp (unSp s `div` 2) else zwToSp s baselineRatio)
  where
    vertical = pgVertical (deGeom env)

placedFigures :: PageOutAt Sp -> [(Sp, Int)]
placedFigures p = [(slot, fid) | (slot, s) <- poSlots p, fid <- case s of SFigure f -> [f]; SWrapped f -> [f]; _ -> []]

{- line j of a caption: from the top of the grid line of its first line,
after the image or before it (root ADR 0509), j caption pitches on, at the
top of its lines (golem-driver ADR 0010) -}
captionLineAt :: DrawEnv -> Sp -> PlacedFigure -> Int -> Sp
captionLineAt env slot pf j =
  let cs = pfCaptionSize pf
      top = figureStart env slot pf + pfCaptionOffset pf + fromIntegral (j :: Int) * pfCaptionPitch pf
   in top + (if vertical then Sp (unSp cs `div` 2) else zwToSp cs baselineRatio)
  where
    vertical = pgVertical (deGeom env)

-- caption lines start where the image starts (golem-driver ADR 0005), or past it and the gap beside it (root ADR 0509)
captionIndent :: DrawEnv -> Rect -> PlacedFigure -> Sp
captionIndent env ta pf
  | pfWrap pf == Just WrapEnd = (if vertical then rectH ta else rectW ta) - pfAlong pf
  | otherwise = pfCaptionStart pf
  where
    vertical = pgVertical (deGeom env)

-- each digit of a hidden folio, its advance centred on its point (golem-driver ADR 0021)
hiddenMarks :: DrawEnv -> Int -> [([P.Content], [DrawnUse])]
hiddenMarks env n =
  [ bimap (pure . P.Artifact P.Pagination . paint look) (map OneUse) $
      runAtU env (SourceHiddenFolio, V.PartBase, styleSpan, Nothing) look False False 0 (cx - Sp (unSp w `div` 2), cy + Sp (unSp size `div` 2) - zwToSp size baselineRatio) txt
  | Just hg <- [pgHiddenFolio geom],
    let size = hgSize hg
        look = (maybe (plainLook body size) (\name -> restyle style (plainLook body size) (CharStyle styleSpan name [])) (hfCharacterStyle (stHiddenFolio style))) {lkSize = size, lkNominalSize = size},
    (c, (cx, cy)) <- Map.findWithDefault [] n (deHidden env),
    let txt = T.singleton c
        w = sum [toSp size (shAdvance g) | g <- lfShape fonts (shapingOf (lfRoleFeatures fonts) False look c) txt]
  ]
  where
    paint look marks = case swatchOf env look of
      Nothing -> marks
      Just sw -> [P.Saved (P.SetColor sw : marks)]
    geom = deGeom env
    fonts = deFonts env
    style = piStyle (deInput env)
    body = bodyRole style
    styleSpan = mkSpan (piStyleFile (deInput env)) 0 0

{- | The pages of the galley (root ADR 0662): each page with the numbers of
its lines of the body and its redlines drawn after everything else, as
artifacts, and the pages of the redlines that do not fit after the last;
and G07169 for each redline with no glyph of the body to tie it to.
-}
galleyPages :: DrawEnv -> [PageDrawn] -> GalleyOverlay -> ([PageDrawn], [Diagnostic])
galleyPages env pds o =
  ( zipWith (\pd ms -> let (cs, us) = drawMarks ms in pd {pdContent = pdContent pd <> cs, pdUses = pdUses pd <> map OneUse us}) pds (gdPages result)
      <> [ PageDrawn cs (map OneUse us) [] [] [] False n [] [] [] [] [] []
         | (n, ms) <- zip [length pds + 1 ..] (gdMore result),
           let (cs, us) = drawMarks ms
         ],
    [ diagnostic "G07169" Error (mkSpan (gtFile t) (gtStart t) (gtEnd t)) ("赤字 " <> gtId t <> " をゲラに載せられません: " <> why)
    | (rid, why) <- gdStops result,
      t <- take 1 [t | t <- goTickets o, gtId t == rid]
    ]
  )
  where
    result = galleyMarks width (pgVertical (deGeom env)) o (map bodyLines pds)
    -- the lines of the columns, not drawn again, with the places of their glyphs
    bodyLines pd =
      [ GalleyLine r [(sp, guBox u) | u <- glyphUses us, sp <- maybe [guSpan u] catMaybes (guOrigins u)]
      | ((rec, us), Just _) <- zip (pdLines pd) (pdLineColumns pd),
        not (lrCopy rec),
        Just r <- [lrRect rec]
      ]
    fonts = deFonts env
    style = piStyle (deInput env)
    body = bodyRole style
    styleSpan = mkSpan (piStyleFile (deInput env)) 0 0
    look size = (plainLook body size) {lkNominalSize = size}
    width size txt = sum [toSp size (shAdvance g) | c <- T.unpack txt, g <- lfShape fonts (shapingOf (lfRoleFeatures fonts) False (look size) c) (T.singleton c)]
    red = P.Swatch 0 100 100 0
    drawMarks ms = let parts = map drawMark ms in (concatMap fst parts, concatMap snd parts)
    drawMark = \case
      GalleyText size at isRed txt ->
        first (pure . P.Artifact P.Pagination . (\marks -> if isRed then [P.Saved (P.SetColor red : marks)] else marks)) $
          runAtU env (SourceGrid, V.PartBase, styleSpan, Nothing) (look size) False False 0 at txt
      GalleyRule r -> ([P.Artifact P.Layout [P.Saved [P.SetColor red, P.Rule r]]], [])

masterMarks :: DrawEnv -> Int -> Bool -> Maybe MasterGeometry -> [[Inline]] -> [(LineRec, ([P.Content], [DrawnUse]))]
masterMarks env n blank master headLines = case master of
  Nothing -> []
  Just m ->
    let pick a1 a2 = if odd n then a1 else a2
        folio = [textAt env "ノンブル" (pick a1 a2) (mgFolioStyle m) [Text (mkSpan (FileId 0) 0 0) t] | drawsFolio blank master, Just (_, Just (a1, a2)) <- [mgFolio m], Right t <- [folioText (deLabels env) m n]]
        -- the lines of the running head from the type area out (golem-driver ADR 0022)
        runningHead =
          [ textAt env "柱" a {anY = hy} (mgHeadStyle m) h
          | not blank,
            Just (_, _, Just (a1, a2)) <- [mgRunningHead m],
            let a = pick a1 a2,
            (h, hy) <- zip headLines (runningHeadBaselines ph (pgLinePitch geom) a (length headLines))
          ]
     in runningHead <> folio
  where
    geom = deGeom env
    ph = snd (pgPageSize geom)

{- | Where a line of a text frame starts (root ADR 0438): in horizontal
writing on its baseline, which sits baselineRatio down the em box of its
slot; in vertical writing on the centre line of its slot, at its top.
-}
frameLineStart :: PlacedFrame -> Rect -> SetLine -> (Sp, Sp)
frameLineStart f r sl
  | pfrVertical f = (rectX r + Sp (unSp (rectW r) `div` 2), rectY r + rectH r)
  | otherwise = (rectX r, rectY r + rectH r - zwToSp (slSize sl) baselineRatio)

{- | The rectangle of the whole image of a figure, from the one it is placed
in: a part of a split figure is placed in its part of the image (root ADR
0509).
-}
wholeRect :: Bool -> PlacedFigure -> Rect -> Rect
wholeRect vertical pf r@(Rect x y w h) = case pfPart pf of
  Nothing -> r
  Just fp
    | vertical -> Rect (x + w + fprStart fp - fprFull fp) y (fprFull fp) h
    | otherwise -> Rect x (y + h + fprStart fp - fprFull fp) w (fprFull fp)

{- | The image of a figure: the content of its Figure (docs/adr ADR 0183).
A part of a split figure draws the whole image cut to its rectangle, the
image of its first part; a part after the first is an artifact (root ADR
0509).
-}
figureMarkWithUses :: DrawEnv -> Int -> Rect -> PlacedFigure -> (P.Content, [GlyphUse])
figureMarkWithUses env fid r pf
  | Just tf <- Map.lookup (pfSource pf) (deTikz env) =
      let leaf = P.LeafId (figureSite (pfUnit pf) <> [0])
          carrier = figureSpokenLabels (pfUnit pf) r (tikzFigureLabelTexts (deInput env) tf)
          look = masterLook (piStyle (deInput env)) (pgFontSize (deGeom env)) Nothing
          toRun (fref, gid, txt, box) = (fref, gid, txt, ClusterWhole, RegularGlyph, box)
          toUses ms raw = snd (usesOf (SourceGrid, V.PartBase, pfSpan pf, Nothing) look (ms, map toRun raw))
          (marks, rawUses) = tikzFigureMarks (deFonts env) (deInput env) (deScreen env) (pgFontSize (deGeom env)) r tf
       in case pfPart pf of
            Nothing -> (withFigureCarrier (P.Tagged leaf marks) carrier, toUses marks rawUses)
            Just fp ->
              let (fMarks, fRawUses) = tikzFigureMarks (deFonts env) (deInput env) (deScreen env) (pgFontSize (deGeom env)) (wholeRect (pgVertical (deGeom env)) pf r) tf
                  cMarks = [P.Clipped r fMarks]
               in if fprIndex fp == 0 then (withFigureCarrier (P.Tagged leaf cMarks) carrier, toUses fMarks fRawUses) else (P.Artifact P.Pagination cMarks, [])
  | Just draw <- labelledMarks env (pfSource pf) (pfSpan pf) =
      let leaf = P.LeafId (figureSite (pfUnit pf) <> [0])
          (_, parts) = deDrawings env Map.! pfSource pf
          labels = [T.concat [ltText part | (part, _) <- sbParts label] | Right (_, label) <- parts]
          carrier = figureSpokenLabels (pfUnit pf) r labels
       in case pfPart pf of
            Nothing -> let (marks, uses) = draw r in (withFigureCarrier (P.Tagged leaf marks) carrier, uses)
            Just fp ->
              let (marks, uses) = draw (wholeRect (pgVertical (deGeom env)) pf r)
               in if fprIndex fp == 0 then (withFigureCarrier (P.Tagged leaf [P.Clipped r marks]) carrier, uses) else (P.Artifact P.Pagination [P.Clipped r marks], [])
  | otherwise = (figureMark env fid r pf, [])

-- PDFKit skips text within Figure, while Poppler reads its visible labels.
-- The artifact gives PDFKit one copy without adding a second logical reading.
figureLabelCarrier :: Rect -> [Text] -> Maybe P.Content
figureLabelCarrier rect labels = case filter (not . T.null) labels of
  [] -> Nothing
  texts -> Just (P.Artifact P.Layout [P.PdfKitCarrier P.OutlineHorizontal rect (T.intercalate " " texts)])

{- | A sibling Span follows the Figure in the structure tree, so its labels
are read after the Figure Alt and before the caption (root ADR 0828).
-}
figureSpokenLabels :: Int -> Rect -> [Text] -> Maybe P.Content
figureSpokenLabels unit rect labels = case filter (not . T.null) labels of
  [] -> Nothing
  texts -> Just (P.Tagged (P.LeafId (figureSite unit <> [1])) [P.PdfKitCarrier P.OutlineHorizontal rect (T.intercalate " " texts)])

withFigureCarrier :: P.Content -> Maybe P.Content -> P.Content
withFigureCarrier content Nothing = content
withFigureCarrier content (Just carrier) = P.Moved (P.MoveBy 0 0) [content, carrier]

{- | The marks and the glyphs of a drawing with labels on a rectangle (root
ADR 0808): its forms and the type of its labels, in the order of its
items. Nothing for a figure without labels.
-}
labelledMarks :: DrawEnv -> Text -> SrcSpan -> Maybe (Rect -> ([P.Mark], [GlyphUse]))
labelledMarks env source sp = do
  (size, parts) <- Map.lookup source (deDrawings env)
  pure $ \r ->
    let one = \case
          Left formRef -> ([P.Form formRef r], [])
          Right (m, label) ->
            let (marks, glyphs) = labelMarks fonts (`ref` False) readBack size r m label
                look = plainLook (sbRole label) (sizeSp label)
                color = listToMaybe [n | n <- Map.keys (stSwatches style), pdfSwatch style n == Just (paintSwatch (sbPaint label))]
                runs = [(ref (lgFace g) False, lgGlyph g, lgText g, lgCluster g, RegularGlyph, lgBox g) | g <- glyphs]
                (_, uses) = usesOf (SourceFigure, V.PartBase, sp, Nothing) look (marks, runs)
                -- a label is hidden with its figure, and its type covers what is under it, wherever the label is
                covered = foldr (unionRect . lgBox) r glyphs
                keys = [(f, g, t) | (f, g, t, _, _, _) <- runs]
             in ( if deConcealment env then [P.ConcealableGlyphs (Just covered) keys marks] else marks,
                  [u {guSize = lgSize g, guColor = if lgGlyph g == 0 then Nothing else color} | (g, u) <- zip glyphs uses]
                )
     in foldMap one parts
  where
    fonts = deFonts env
    style = piStyle (deInput env)
    sizeSp label = Sp (round (sbSize label * 65536))
    readBack glyphs = T.concat [Map.findWithDefault "" (pgGlyph g) (Map.findWithDefault Map.empty (ref (pgFace g) False) (deTextEntries env)) | g <- glyphs]

figureMark :: DrawEnv -> Int -> Rect -> PlacedFigure -> P.Content
figureMark _ _ r pf | T.null (pfSource pf) = P.Tagged (P.LeafId (figureSite (pfUnit pf) <> [0])) [hideRule r]
figureMark env fid r pf = case pfPart pf of
  Nothing -> P.Tagged leaf [image fid r]
  Just fp ->
    let marks = [P.Clipped r [image (fprBase fp) (wholeRect (pgVertical (deGeom env)) pf r)]]
     in if fprIndex fp == 0 then P.Tagged leaf marks else P.Artifact P.Pagination marks
  where
    leaf = P.LeafId (figureSite (pfUnit pf) <> [0])
    image imageId rect = case pfContent pf of
      P.RasterFigure raster -> rasterMark raster (P.ImageRef imageId) rect
      _ -> P.Form (Map.findWithDefault (P.FormRef 0) (pfSource pf, pfPage pf) (deFormRefs env)) rect

-- | An image; one on plates has the overprint of its swatch, which the colour of the fill sets (root ADR 0837).
rasterMark :: P.ImageData -> P.ImageRef -> Rect -> P.Mark
rasterMark raster ref' rect = case P.imgColor raster of
  P.CsInks inks overprint -> P.Saved [P.SetColor (P.PrintSwatch (0, 0, 0, 0) [(ink, 0) | ink <- inks] overprint), P.Image ref' rect]
  _ -> P.Image ref' rect

-- | The lines of a page as the source map and the checks read them.
summaryLines :: PageDrawn -> [SummaryLine]
summaryLines pd = [SummaryLine column (lrKind rec) (lrCopy rec) (lrSpan rec) (lrGutter rec == V.RuleAcrossFromPartner) us | (column, (rec, us)) <- zip (pdLineColumns pd) (pdLines pd)]

-- | A line drawn for a line of the flow, where it can be the destination of a link (docs/adr/0267).
anchoredAt :: Int -> (LineRec, a) -> (LineRec, a)
anchoredAt lid (rec, x) = (rec {lrAnchor = Just lid}, x)

-- | A line whose links are drawn by another line (docs/adr/0267).
withoutLinks :: (LineRec, a) -> (LineRec, a)
withoutLinks (rec, x) = (rec {lrLinks = []}, x)

-- | The smallest rectangle that holds two.
unionRect :: Rect -> Rect -> Rect
unionRect (Rect x y w h) (Rect x' y' w' h') =
  let x0 = min x x'
      y0 = min y y'
   in Rect x0 y0 (max (x + w) (x' + w') - x0) (max (y + h) (y' + h') - y0)

-- | A line drawn as an artifact of a kind (docs/adr ADR 0183).
asArtifact :: P.ArtifactKind -> (LineRec, ([P.Content], [DrawnUse])) -> (LineRec, ([P.Content], [DrawnUse]))
asArtifact k (rec, (cs, us)) = (rec, ([P.Artifact k (concatMap P.contentMarks cs) | not (null cs)], us))

-- | A line whose boxes are all of one leaf.
withLeaf :: Leaf -> Line -> Line
withLeaf lf l = l {lineItems = [case it of Box w c -> Box w c {bcLeaf = lf}; x -> x | it <- lineItems l]}

-- | Groups of neighbours: a new group starts where the predicate fails between two neighbours.
groupWhen :: (a -> a -> Bool) -> [a] -> [[a]]
groupWhen same = foldr step []
  where
    step x = \case
      (g@(y : _) : gs) | same x y -> (x : g) : gs
      gs -> [x] : gs

hideRule :: Rect -> P.Mark
hideRule rect = P.Saved [P.SetColor (P.Swatch 0 0 0 100), P.Rule rect]

type ConcealResource = Either P.ImageRef P.FormRef

type ConcealGlyph = (P.FontRef, Int, Text)

type Concealment = (Set.Set ConcealResource, Set.Set ConcealGlyph, Set.Set P.LeafId)

-- | Apply the rectangles in trimmed coordinates before framing pages or collecting PDF resources.
concealPages :: (Sp, Sp) -> Map ConcealResource ByteString -> [(SrcSpan, (Int, Sp, Sp, Sp, Sp))] -> [PageDrawn] -> Either Diagnostic ([PageDrawn], Set.Set P.LeafId)
concealPages _ _ [] pages = Right (pages, Set.empty)
concealPages (pw, ph) identities requests pages = do
  rects <- Map.fromListWith (<>) <$> traverse rectangle requests
  results <- traverse (concealPage rects) (zip [1 ..] pages)
  let used = Set.unions [concealResources (pdContent p) | (p, _, _) <- results]
      identity k = maybe (Left k) Right (Map.lookup k identities)
      usedIdentities = Set.map identity used
  case [sp | (_, removed, _) <- results, (sp, resources) <- removed, any ((`Set.member` usedIdentities) . identity) resources] of
    sp : _ -> Left (concealmentError sp "黒塗りの対象と同じ図版データがほかの配置に残ります")
    [] -> Right ([p | (p, _, _) <- results], Set.unions [ls | (_, _, ls) <- results])
  where
    rectangle (sp, (p, x, y, w, h))
      | p <= 0 || p > length pages = Left (concealmentError sp "黒塗りに指定した物理ページがありません")
      | x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > pw || y + h > ph =
          Left (concealmentError sp "黒塗りの矩形が仕上がりページの範囲外です")
      | otherwise = Right (p, [(sp, Rect x (ph - y - h) w h)])
    concealPage rects (n, page) = case Map.lookup n rects of
      Nothing -> Right (page, [], Set.empty)
      Just (firstRect@(at, _) : rest) -> do
        let rs = firstRect :| rest
        (content, (removedResources, removedGlyphs, changedLeaves)) <- concealContent rs id (pdContent page)
        let unchangedKeys = Set.unions (map (snd . markProvenance) (concatMap P.contentMarks content))
            removedOnly = removedGlyphs Set.\\ unchangedKeys
            safeUses = map OneUse . filter safeUse . glyphUses
            safeUse u = Set.notMember (guRef u, guGlyph u, guText u) removedOnly
            links = [l | l@(_, lf, _, r) <- pdLinks page, not (any (overlapsConcealment r . snd) rs), maybe True (`Set.notMember` changedLeaves) (lf >>= leafOf)]
            visible r = not (any (overlapsConcealment r . snd) rs)
            drawn =
              page
                { pdContent = content <> [P.Artifact P.Layout [hideRule r] | (_, r) <- toList rs],
                  pdUses = safeUses (pdUses page),
                  pdFigureUses = filter safeUse (pdFigureUses page),
                  pdLines = [(rec, safeUses uses) | (rec, uses) <- pdLines page],
                  pdFills = filter visible (pdFills page) <> [r | (_, r) <- toList rs],
                  pdLinks = links,
                  pdImages = filter (visible . dfClipped) (pdImages page),
                  pdFrameImages = filter (visible . fiRect . fst) (pdFrameImages page)
                }
        pure (drawn, [(at, removedResources)], changedLeaves)
      Just [] -> Right (page, [], Set.empty)

concealmentError :: SrcSpan -> Text -> Diagnostic
concealmentError sp cause = diagnostic "G07166" Error sp (cause <> "。PDF は更新されません")

concealContent :: NonEmpty (SrcSpan, Rect) -> (Rect -> Rect) -> [P.Content] -> Either Diagnostic ([P.Content], Concealment)
concealContent rs position contents = do
  (kept, removed) <- unzip <$> traverse one contents
  pure (concat kept, mconcat removed)
  where
    one (P.Tagged leaf marks) = do
      (kept, removed, changed) <- concealMarks rs position marks
      pure ([P.Tagged leaf kept | any paintsConcealment kept], addLeaf leaf changed removed)
    one (P.Artifact kind marks) = do
      (kept, removed, _) <- concealMarks rs position marks
      pure ([P.Artifact kind kept | any paintsConcealment kept], removed)
    one (P.Moved move cs) = do
      let moved = case move of
            P.MoveBy x y -> shiftConcealRect x y
            P.MoveTurn turn rect -> P.turnRect turn rect
      (kept, removed) <- concealContent rs (position . moved) cs
      pure ([P.Moved move kept | not (null kept)], removed)
    addLeaf leaf True (resources, glyphs, leaves) = (resources, glyphs, Set.insert leaf leaves)
    addLeaf _ False removed = removed

concealMarks :: NonEmpty (SrcSpan, Rect) -> (Rect -> Rect) -> [P.Mark] -> Either Diagnostic ([P.Mark], Concealment, Bool)
concealMarks rs@((firstRequest, _) :| _) position marks = do
  results <- traverse one marks
  pure (concat [ks | (ks, _, _) <- results], mconcat [r | (_, r, _) <- results], or [changed | (_, _, changed) <- results])
  where
    hit r = any (overlapsConcealment (position r) . snd) rs
    keep m = Right ([m], mempty, False)
    discard m = let (resources, glyphs) = markProvenance m in Right ([], (resources, glyphs, Set.empty), True)
    bounded r m = if hit r then discard m else keep m
    unknown = Left (concealmentError firstRequest "交差判定に必要な描画の範囲を確定できません")
    group transform build ms = do
      (kept, removed, changed) <- concealMarks rs (position . transform) ms
      pure ([build kept | any paintsConcealment kept], removed, changed)
    pathRegion pad path m = maybe (keep m) (\r -> bounded (padConcealRect pad r) m) (pathConcealBounds path)
    one m = case m of
      P.ConcealableGlyphs (Just r) _ _ -> bounded r m
      P.ConcealableGlyphs Nothing _ _ -> unknown
      P.OutlineCluster _ r _ _ -> bounded r m
      P.PdfKitCarrier _ r _ -> bounded r m
      P.PdfKitFormula _ r _ _ -> bounded r m
      -- the glyph box of an emoji to flatten covers its drawing (root ADR 0644)
      P.ColourGlyphBox r _ _ -> bounded r m
      P.Rule r -> bounded r m
      P.Disc x y d -> bounded (Rect (x - d) (y - d) (2 * d) (2 * d)) m
      P.Image _ r -> bounded r m
      P.Form _ r -> bounded r m
      P.FilledPath _ p -> pathRegion 0 p m
      P.GradientPath _ p _ -> pathRegion 0 p m
      P.StrokedPath stroke p -> pathRegion (5 * G.strokeWidth (P.lsStroke stroke)) p m
      P.Saved ms -> group id P.Saved ms
      P.Translated x y ms -> group (shiftConcealRect x y) (P.Translated x y) ms
      P.Turned turn r ms -> group (P.turnRect turn r) (P.Turned turn r) ms
      P.Clipped r _ | not (hit r) -> keep m
      P.Clipped r ms -> group id (P.Clipped r) ms
      P.ClippedPath p _ | maybe True (not . hit) (pathConcealBounds p) -> keep m
      P.ClippedPath p ms -> group id (P.ClippedPath p) ms
      P.ActualText _ ms -> do
        (_, _, changed) <- concealMarks rs position ms
        if changed then discard m else keep m
      P.SetColor {} -> keep m
      P.SetRgbColor {} -> keep m
      _ -> unknown

paintsConcealment :: P.Mark -> Bool
paintsConcealment = \case
  P.SetColor {} -> False
  P.SetRgbColor {} -> False
  _ -> True

concealResources :: [P.Content] -> Set.Set ConcealResource
concealResources = Set.unions . map (fst . markProvenance) . concatMap P.contentMarks

markProvenance :: P.Mark -> (Set.Set ConcealResource, Set.Set ConcealGlyph)
markProvenance = \case
  P.ConcealableGlyphs _ uses _ -> (Set.empty, Set.fromList uses)
  P.Image ref' _ -> (Set.singleton (Left ref'), Set.empty)
  P.Form ref' _ -> (Set.singleton (Right ref'), Set.empty)
  P.Saved ms -> nested ms
  P.Clipped _ ms -> nested ms
  P.ClippedPath _ ms -> nested ms
  P.ActualText _ ms -> nested ms
  P.Translated _ _ ms -> nested ms
  P.Turned _ _ ms -> nested ms
  P.ColourGlyphBox _ _ ms -> nested ms
  _ -> mempty
  where
    nested = mconcat . map markProvenance

overlapsConcealment :: Rect -> Rect -> Bool
overlapsConcealment (Rect x y w h) (Rect u v a b) =
  max x u < min (x + w) (u + a) && max y v < min (y + h) (v + b)

shiftConcealRect :: Sp -> Sp -> Rect -> Rect
shiftConcealRect x y r = r {rectX = rectX r + x, rectY = rectY r + y}

padConcealRect :: Sp -> Rect -> Rect
padConcealRect n (Rect x y w h) = Rect (x - n) (y - n) (w + 2 * n) (h + 2 * n)

inkBounds :: Sp -> Sp -> Bool -> (Rational, Rational, Rational, Rational) -> (Sp, Sp) -> (Rational, Rational, Rational, Rational) -> Rect
inkBounds size stroke vertical (a, b, c, d) (x, y) (l, bottom, right, top) =
  let ox = if vertical then 1 / 2 else 0
      oy = if vertical then 88 / 100 else 0
      points =
        [ (x + toSp size (a * (u - ox) + c * (v - oy)), y + toSp size (b * (u - ox) + d * (v - oy)))
        | u <- [l, right],
          v <- [bottom, top]
        ]
   in padConcealRect (5 * stroke) (boxAtPoints points)

pathConcealBounds :: G.Path -> Maybe Rect
pathConcealBounds (G.Path ps) = case concatMap points ps of
  [] -> Nothing
  qs -> Just (boxAtPoints qs)
  where
    points sub = G.subStart sub : concatMap segment (G.subSegments sub)
    segment (G.LineTo p) = [p]
    segment (G.CurveTo a b c) = [a, b, c]

boxAtPoints :: [(Sp, Sp)] -> Rect
boxAtPoints points =
  let (xs, ys) = unzip points
      x = minimum xs
      y = minimum ys
   in Rect x y (maximum xs - x) (maximum ys - y)

-- | The PDF writer does not allocate empty elements left by a removed placement.
concealStructure :: Set.Set P.LeafId -> Set.Set P.AnnotId -> P.StructElem -> P.StructElem
concealStructure leaves annots = prune
  where
    prune e =
      let kids = concatMap kid (P.seKids e)
          hasAnnotation = any (\case P.KidAnnot {} -> True; _ -> False) kids
          attributes
            | P.seType e == P.SLink && not hasAnnotation = filter ((/= "Golem") . P.atOwner) (P.seAttrs e)
            | otherwise = P.seAttrs e
          tag
            | P.seType e == P.SLink && not hasAnnotation = P.SSpan
            | otherwise = P.seType e
       in e {P.seKids = kids, P.seAttrs = attributes, P.seType = tag}
    kid (P.KidElem e) = [P.KidElem found | let found = prune e, not (null (P.seKids found))]
    kid (P.KidLeaf l) = [P.KidLeaf l | Set.member l leaves]
    kid (P.KidAnnot a) = [P.KidAnnot a | Set.member a annots]
