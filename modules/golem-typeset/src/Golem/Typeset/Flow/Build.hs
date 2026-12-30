{-# OPTIONS_GHC -Wwarn #-}
-- | The entry of the flow: the units of the book, the numbering of their lines, pagination and the parts of the book (golem-driver ADR 0002, root ADR 0497).
module Golem.Typeset.Flow.Build
  ( layoutPdf,
    layoutPdfCached,
    layoutPrintPdfCached,
    Settled (..),
    settlePages,
    numberPages,
    fixpointWith,
    flowEnv,
    flowUnits,
    fitCharacterWarnings,
    buildFlowCached,
    paraStartAndKeep,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent.Async (mapConcurrently)
import Control.DeepSeq (rnf)
import Control.Exception (IOException, evaluate, try)
import Control.Monad (forM_, join, unless, void, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrd, nubOrdOn)
import Data.Either (fromRight)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.IntMap.Strict qualified as IntMap
import Data.List (intercalate, mapAccumL, mapAccumR, sortOn, unsnoc, zip4)
import Data.Map.Lazy qualified as LM
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble
import Golem.Assemble.ListMarkers (listNumberDiagnostics)
import Golem.Assemble.Plain (inlineText)
import Golem.Bibliography (EntryPart (..))
import Golem.Doc.Citation (citationCount)
import Golem.Doc.IR
import Golem.Doc.Made (pictureKey)
import Golem.Doc.Paragraph (ParagraphPart (..), paragraphParts)
import Golem.Doc.Validate (inlineSpan)
import Golem.Layout.Align qualified as A
import Golem.Layout.FreeGeometry (boxExtras, faceOffset, intersects, rowExtent)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.PageLabel
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Cache (paginatePhysicalOptCached)
import Golem.Layout.Paginate.Physical (PhysicalFailure (..), PhysicalPart (..), PhysicalSettings (..), PhysicalWrap (..), beginPhysicalWrapAfter, endPhysicalWrap, finishPhysicalCursor, finishPhysicalUnit, fitsPhysicalFollowing, keepPhysicalNext, movePhysicalCursor, paginatePhysicalOpt, physicalCursorIsEmpty, physicalCursorPosition, physicalFollowingRows, physicalKeepAhead, physicalParagraphOrigin, recordPhysicalUnmet, retainPhysicalPart, startPhysicalCursor, stepPhysicalCursor, stepPhysicalPrefix, trialParagraphPart, trialParagraphPartLimit)
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Layout.Table (SetCell (..), SetTable (..), TableError (..))
import Golem.Layout.Wrap (Exclusion (..), lineTake)
import Golem.LayoutSpec (PageGeometry (..), Rect (..))
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Math.Layout (bW)
import Golem.Numerals.ListMarkers
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Pdf qualified as P
import Golem.Project
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (normalizeRelative)
import Golem.Project.Style.Resolve (paraRules, paraSizeSource)
import Golem.Project.Style.Types (FontRole (..), UnicodeFontRule (..), CaptionPosition (..), Composition (..), Dim (..), Grid (..), GridAlignment (..), HeadingBlockAlign (..), HeadingStyle (..), KeepParts (..), LineBreaks (..), ListStyle (..), NotesPlacement (..), Page (..), PageLayout (..), ParaAlign (..), ParaStart (..), ParaStyleDef (..), ParagraphPitch (..), RuleSpec (..), RuleStyle (..), Style (..), baselineRatio, borderStyleAt, dimToSp, endnoteStyle, hasBox, headingBoxDef, headingParaName, headingParaStyle, indexSectionHeadings, noteStyleFor, paraStyle, resolvedParagraphPitch, tocStyleName)
import Golem.Syntax
import Golem.Tikz.IR (TikzFigure (..))
import Golem.Typeset.Box (BoxPaint (..), boxLineRange, boxLinesAround, groupBoxes, headingBoxAcross, headingBoxInArea)
import Golem.Typeset.Counts (composeCounts, flowCounts, paginateCounts)
import Golem.Typeset.Flow.Figures
import Golem.Typeset.Flow.Frames
import Golem.Typeset.Flow.Geometry
import Golem.Typeset.Flow.Heads
import Golem.Typeset.Flow.Notes
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.Units
import Golem.Typeset.Fonts
import Golem.Typeset.Flow.Seal (Dep (..), Sealed (..), hash128, newTrace, onlyReading, readTrace, roundInput, sealFlow, sealGrouped, sealUnit, styleRest)
import Golem.Typeset.GalleyCompact (Kept (..), Reads (..), Wanted (..), insideOf, keptBytes, loadAssumed, segments, trimUnits, loadUnits, outsideSpans, saveAssumed, saveUnits, unitKey)
import Golem.Typeset.GalleyCache (loadGalleyPaginateCache, loadGalleyPhysicalCache, saveGalleyPaginateCache, saveGalleyPhysicalCache)
import Golem.Typeset.Math (decodeMathSlot, displayMathBox, inlineMathBoxOf, inlineMathPieces, mathFontOf, mathMetricsEm, mathSlotKey, mathTableDiagnostics, numberMathBox, phantomMathBox)
import Golem.Typeset.Overhang (lineOverhang, reachesBackground)
import Golem.Typeset.Pages (sourceAt)
import Golem.Typeset.RuleShape (pdfSwatch)
import Golem.Typeset.SheetScope (SheetScope (..))
import Golem.Typeset.TextArt (textArtBook, textArtSource)
import Golem.Typeset.Tikz (isTikzSource, tikzBook)
import Golem.Typeset.Timings (StageRunner (..), TimingsPhase (..), stagesFor)
import System.CPUTime (getCPUTime)
import System.Directory (getFileSize, getModificationTime)
import System.Environment (getExecutablePath, lookupEnv)
import System.IO (IOMode (ReadMode), withBinaryFile)
import Data.Foldable (fold)

{- | Composition, line breaking and pagination, with page references
resolved (S2): the pages settled ('settlePages'), then the notes numbered
per page on them and the layout finished ('numberPages').
-}
layoutPdf :: PdfInput -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] PdfLayout)
layoutPdf inp geom fonts = (>>= numberPages) <$> settlePages inp geom fonts

-- | Like 'layoutPdf', reusing chapter-level line breaking and pagination from @cacheDir@ (root ADR 0662).
layoutPdfCached :: StageRunner -> Maybe FilePath -> PdfInput -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] PdfLayout)
layoutPdfCached stages cacheDir inp geom fonts = (>>= numberPages) <$> settlePagesWithCached stages cacheDir False inp geom fonts

-- | 'layoutPdfCached' for the PDF for print, whose layout guards the original screen input before decoding PNG.
layoutPrintPdfCached :: StageRunner -> Maybe FilePath -> PdfInput -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] PdfLayout)
layoutPrintPdfCached stages cacheDir inp geom fonts = (>>= numberPagesWith True) <$> settlePagesWithCached stages cacheDir True inp geom fonts

{- | A layout whose pages are settled, before its notes are numbered per
page (docs/adr/0383): the input of the layout, with the code styles in it
('codeInput'), its page geometry, the composition, whose marks keep the
numbers of the book, and the pages.
-}
data Settled = Settled PdfInput PageGeometry Built [PageOutAt Sp]

{- | The first stage of 'layoutPdf': the units composed and the pages laid
out until the page references settle (S2), the compositions of the units
that did not change reused between the rounds (docs/adr ADR 0251).
-}
settlePages :: PdfInput -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] Settled)
settlePages = settlePagesWithCached (stagesFor Nothing []) Nothing False

settlePagesWithCached :: StageRunner -> Maybe FilePath -> Bool -> PdfInput -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] Settled)
settlePagesWithCached stages cacheDir printed inp1 geom fonts =
  -- the pictures drawn with characters are figures of their drawings (root ADR 0602)
  case textArtBook (\n t -> textArtSource n (taMinScale t)) fonts (piStyle inp1) (pgFontSize geom) (piBook inp1) of
    Left ds -> pure (Left ds)
    Right drawn -> case tikzBook inp1 geom fonts drawn of
      Left ds -> pure (Left ds)
      Right (drawn2, tikzMap) -> settlePagesOf stages cacheDir printed tikzMap inp1 {piBook = drawn2} geom fonts

settlePagesOf :: StageRunner -> Maybe FilePath -> Bool -> Map Text TikzFigure -> PdfInput -> PageGeometry -> LoadedFonts -> IO (Either [Diagnostic] Settled)
settlePagesOf stages cacheDir printed tikzMap inp0 geom fonts =
  let inp = codeInput inp0
      mathErrors
        | not (bookHasMath (piBook inp)) = []
        | ds@(_ : _) <- mathFontDiagnostics (piStyleFile inp) (piStyle inp) (piBook inp) = ds
        | otherwise = mathTableDiagnostics (piStyleFile inp) (piStyle inp) fonts
   in case mathErrors <> sidenoteDiagnostics geom (piBook inp) <> listNumberDiagnostics (lsNumbers (stLists (piStyle inp))) (pgVertical geom) (piBook inp) <> noteNumberDiagnostics True (piStyle inp) (piBook inp) of
        ds@(_ : _) -> pure (Left ds)
        [] -> do
          sources <- loadFigureSources inp
          case [d | printed, d <- halftoneSourceDiagnostics inp sources] of
            ds@(_ : _) -> pure (Left ds)
            [] -> do
              let loadedInput = inp {piBook = (piBook inp) {bookImages = sources}}
              loaded <- loadFigures loadedInput
              -- a figure that cannot be placed stops the PDF (G08010, golem-pdf ADR 0008)
              case figureDiagnostics inp loaded of
                ds@(_ : _) -> pure (Left ds)
                [] -> do
                  -- the resolutions of the images of the frames, which give their sizes at 100% (root ADR 0527)
                  resolutions <- loadResolutions loadedInput
                  let tikzContents = Map.fromList [((s, 1), P.SvgFigure (P.Drawing (toRational (tfWidth tf), toRational (tfHeight tf)) [] [])) | (s, tf) <- Map.toList tikzMap, isTikzSource s]
                  layoutFigures stages cacheDir inp geom fonts resolutions (Map.map P.sha256 sources) tikzMap (Map.union tikzContents (Map.mapMaybe (either (const Nothing) Just) loaded))

-- | 'settlePages' with the figures and the resolutions of the images of the frames read.
layoutFigures :: StageRunner -> Maybe FilePath -> PdfInput -> PageGeometry -> LoadedFonts -> Map Text (Rational, Rational) -> Map Text ByteString -> Map Text TikzFigure -> Map (Text, Int) P.FigureContent -> IO (Either [Diagnostic] Settled)
layoutFigures stages cacheDir inp geom fonts resolutions digests tikzMap figures = do
  -- PoC: the composed units kept between the builds of a PDF, in the directory of GOLEM_POC_FLOW_CACHE
  pocFlowDir <- lookupEnv "GOLEM_POC_FLOW_CACHE"
  -- without the pages of the build before, the rounds start as without a cache
  noCarry <- isJust <$> lookupEnv "GOLEM_POC_NOCARRY"
  -- what is of no value of the flow: what the fonts are made of, and this golem; without the fonts nothing is kept
  identity <- case lfIdentity fonts of
    Just made | isJust (pocFlowDir <|> cacheDir) -> do
      -- its head has the UUID the linker makes of its contents: hashing its 360 MB takes longer than what is kept saves
      -- a golem that cannot be read, as in an isolated process, keeps nothing
      program <- try @IOException $ getExecutablePath >>= \exe -> (,,) <$> getFileSize exe <*> getModificationTime exe <*> withBinaryFile exe ReadMode (`BS.hGet` 65536)
      pure (either (const Nothing) (\p -> Just (hash128 (made <> TE.encodeUtf8 (T.pack (show p))))) program)
    _ -> pure Nothing
  roundCache <-
    if isNothing cacheDir && not (freeAlignment inp || hasAroundFrames inp geom)
      then Just <$> newIORef Nothing
      else pure Nothing
  -- S2: compose with assumed page numbers until they settle
  -- the names of the marks for G07021: the terms of the index, the bodies of the entries of channels (golem-doc ADR 0007)
  let terms =
        Map.fromList
          ( [(sp, T.intercalate " / " (map itText (igTerms g))) | g <- indexGroups (bookDocs (piBook inp)), l <- igLocators g, (_, sp) <- locatorMarks l]
              <> [(sp, T.concat (map inlineText (ceBody e))) | (_, _, es) <- bookChannels (piBook inp), e <- es, (_, sp) <- ceLocations e]
              -- the labels of the notes, whose pages are those of their marks (root ADR 0422)
              <> Map.toList (noteLabelSpans (piBook inp))
          )
  let capacity = length (pgLineGrid geom)
      globalKey = fold identity
      unitsDir = identity *> (pocFlowDir <|> cacheDir)
      -- the round before, whose compositions of the units that did not change are reused (docs/adr ADR 0251)
      -- its stages end with their results whole, so what is left of a round is its errors (root ADR 0801)
      round' prev assumed = runStage stages PhaseLayoutRound (either rnf (const ())) (const []) $ do
        built <- buildFlowCached stages unitsDir globalKey inp geom fonts figures prev assumed
        (pagesResult, _) <- runStage stages PhaseLayoutPaginate (rnf . fst) (\(result, reuse) -> either (const []) (\pages -> paginateCounts built pages reuse) result) $
          case roundCache of
            Just ref -> paginateGridRoundBuilt ref inp geom capacity built
            Nothing -> (,GridReuse False 0 0) <$> paginateBuiltCached cacheDir inp geom capacity built
        pure $
          if not (null (bErrors built))
            then Left (bErrors built <> bCaptionWarnings built)
            else
              let pages = fromRight [] pagesResult
                  errors =
                    [ diagnostic "G07145" Error source ("ドロップキャップの先頭 " <> T.pack (show n) <> " 行を空の段にも配置できません")
                    | p <- pages,
                      UnplaceablePrefix source n <- poUnmet p
                    ]
                      <> [ diagnostic "G07125" Error sp ("脚注の印、区切りの領域と脚注本文の一行が " <> T.pack (show n) <> " 行の段に収まりません")
                         | p <- pages,
                           UnplaceableFootnote (NoteId sp _) n <- poUnmet p
                         ]
                      <> separatorHoldErrors built pages
               in case pagesResult of
                    Left ds -> Left (ds <> bCaptionWarnings built)
                    Right _ -> if null errors then Right (built, pages) else Left (errors <> bCaptionWarnings built)
      labels = labelSpans (piBook inp)
      labelSpan l = Map.findWithDefault (mkSpan (piStyleFile inp) 0 0) l labels
      -- what is set after the rounds, the text of the frames too, reads the pages laid out (root ADR 0867 I2)
      settled built assumed actual = if settledUnits inp geom fonts built assumed actual then Just built {bFlowEnv = flowEnv inp geom fonts actual} else Nothing
      -- a sheet laid out alone starts from the pages of its book, and carries nothing (root ADR 0830)
      carried = if isNothing (piScope inp) && not noCarry then pocFlowDir else Nothing
  start <- maybe (pure (assumedBefore inp)) loadAssumed carried
  result <- fixpointFrom start (forM_ carried . flip saveAssumed) settled (assumedBefore inp) (pageInBook inp) (bookSections inp) labelSpan (\sp -> Map.findWithDefault "" sp terms) (\built pages -> fst (aroundCuts inp geom built pages)) (assumedMasters inp geom) round'
  pure $ case result of
    Left ds -> Left ds
    -- the ranges of the index on the settled pages stop the PDF (docs/adr/0265)
    Right (built, pages)
      | isNothing (piScope inp),
        ds@(_ : _) <- indexRangeDiagnostics (piBook inp) (`Map.lookup` markPages (bookSections inp) pages) ->
          Left (sortDiagnostics ds <> bCaptionWarnings built)
    Right (built, pages) -> Right (Settled inp geom built {bFrameImages = Map.mapWithKey (\(source, _) c -> (c, naturalSize (Map.lookup source resolutions) c)) figures, bFigureDigests = digests, bTikz = tikzMap} pages)

{- | The second stage of 'layoutPdf', on the settled pages: the notes
numbered per page (docs/adr/0383), the sidenotes, the table of contents
and the text frames placed, and the layout finished. The pages, the lines
and their widths are those of the settled layout.
-}
numberPages :: Settled -> Either [Diagnostic] PdfLayout
numberPages = numberPagesWith False

numberPagesWith :: Bool -> Settled -> Either [Diagnostic] PdfLayout
numberPagesWith printed (Settled inp geom built0 pages) =
  -- sidenotes are placed once, on the settled pages (golem-driver ADR 0006)
  -- in the size of the document of each sidenote (docs/adr ADR 0014)
  let -- the lines towards and away from the spine on their pages (docs/adr/0189)
      -- numbered per page, the marks take the numbers of their pages, once the pages are settled (docs/adr/0383)
      built = renumberPageNotes pages (built0 {bLines = alignToSpine geom pages (bLines built0)})
      metricsOf sp = let (_, size, pitch) = sidenoteMetrics (docStyle inp (spanFile sp)) geom in (pitch, size)
      placed = [(poNumber p, placePageSidenotes geom (maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)) metricsOf (bLines built) (bTableCaptions built) (bCodes built) p) | p <- pages]
      -- the pages of the table of contents, once, on the settled pages (golem-driver ADR 0009)
      hPages = headingPages (bHeadingSpans built) pages
      pageLbls = Map.map (pageInBook inp pages) (pageLabels (bookSections inp) pages)
      -- a heading of a sheet that is not laid out is on its page of the whole book (root ADR 0830)
      headingPage hs = case Map.lookup hs hPages of
        Just n -> Just (Map.findWithDefault (plainLabel (fromInteger n)) (fromInteger n) pageLbls)
        Nothing -> Map.findWithDefault unknownPage hs . scHeadings <$> piScope inp
      unitsAt = Map.fromList (bUnits built)
      -- the leader and the page number are at the heading of the entry (golem-cli ADR 0008)
      atHeading hs tp = tp {tpLeader = withBoxSource (SourceGrid, hs) (tpLeader tp), tpNumber = withBoxSource (SourceGrid, hs) (tpNumber tp)}
      -- each entry in the look of its paragraph style, its page number in toc-page-number (docs/adr/0264)
      tocEntries =
        [ (lid, ui, atHeading hs (tocPage (entryGeometry (pgFontSize geom) (bFlowEnv built) (piStyle inp) u) e (pageNumberLine (unitEnv (bFlowEnv built) u) l)))
        | (lid, (hs, e, ui)) <- Map.toList (bTocLines built),
          Just u <- [Map.lookup ui unitsAt],
          Just l <- [headingPage hs]
        ]
      tocPages = Map.fromList [(lid, tp) | (lid, _, tp) <- tocEntries]
      -- the page number of each entry as set, for the text of its link (docs/adr/0267)
      tocNumbers = Map.fromList [(ui, T.concat [bcText c | Box _ c <- lineItems (tpNumber tp)]) | (_, ui, tp) <- tocEntries]
   in case pageNoteNumberDiagnostics (piStyle inp) (piBook inp) (pageNoteNumbers pages built0) <> citationNoteNumberDiagnostics (piStyleFile inp) built <> concat [ds | (_, Left ds) <- placed] of
        [] ->
          let layout0 = PdfLayout pages (bLinePitches built) (bLines built) (bFigures built) (bHeadings built) (Map.fromList [(n, ps) | (n, Right ps@(_ : _)) <- placed]) (bTableLines built) (bTables built) tocPages (bLineFiles built) (bHeadingSpans built) (bCodes built) (bTikz built) (bNotices built <> bCaptionWarnings built <> ruledNotices (bFlow built) (bRules built) pages <> unmetWarnings (pgLinePitch geom) (maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)) (`Set.member` separatorSpans built) (bHeadingNames built) (paraOfLine built) (styleAtSpan built) pages <> heldNeedNotices (bUnits built) <> softHyphenNotices inp <> chapterPageNoteWarnings inp (pageNoteNumbers pages built0)) (bLineSpans built) (bRules built) (bSeparatorLines built) (bUnits built) (bFlowEnv built) (bTableCaptions built) (bBoxes built) (bHeadingBoxes built) (bDestAnchors built) tocNumbers Map.empty (bFigureDigests built0)
              bleed = if printed then maybe 0 pageBleed (stPage (piStyle inp)) else 0
              origin = P.frameOrigin (piMarks inp) bleed (pgPageSize geom)
              -- the text frames, once, on the settled pages (root ADR 0438)
              (frameErrors0, frameWarnings, frames) = layoutFrames origin inp geom (bFrameImages built0) layout0
              frameErrors = snd (aroundCuts inp geom built0 pages) <> unplacedErrors built0 pages <> frameErrors0
           in -- the text of linked frames may go on after the last page (root ADR 0674)
              if null frameErrors then Right layout0 {plFrames = frames, plPages = pages <> continuationPages pages frames, plNotices = plNotices layout0 <> frameWarnings} else Left (frameErrors <> bCaptionWarnings built)
        ds -> Left (ds <> bCaptionWarnings built)

{- | G07142: a table, a code block or a figure that the pagination left out
of an empty column, as no place of it keeps its least part off the frames
of wrap around (root ADR 0456); at its block, once.
-}
unplacedErrors :: Built -> [PageOutAt Sp] -> [Diagnostic]
unplacedErrors built pages =
  nubOrdOn
    diagSpan
    [ diagnostic "G07142" Error sp "回り込むフレームのまわりに、このブロックを置ける空きがありません"
    | p <- pages,
      UnplacedBlock ident <- poUnmet p,
      let sp = maybe (maybe (mkSpan (FileId 0) 0 0) snd (Map.lookupLE ident (bLineSpans built))) pfSpan (Map.lookup ident (bFigures built))
    ]

-- Ordinary paragraph keep options may fall back when no empty column fits.
-- A visible separator instead requires its whole chain and the first display
-- line of the next block in one column (root ADR 0398 I7).
separatorHoldErrors :: Built -> [PageOutAt Sp] -> [Diagnostic]
separatorHoldErrors built pages =
  [ diagnostic "G07134" Error site "区切りと後続ブロックの最初の行を同じ段に配置できません"
  | (site, identifiers) <- groups [] (bUnits built),
    placed : remaining <- [mapMaybe (`Map.lookup` places) identifiers],
    any (/= placed) remaining
  ]
  where
    places = Map.fromListWith (\_ old -> old) [(ident, (poNumber page, poColumn page)) | page <- pages, (_, slot) <- poSlots page, ident <- ids slot]
    ids = \case
      SLine ident -> [ident]
      SFigure ident -> [ident]
      SWrapped ident -> [ident]
      SPageFigure ident -> [ident]
      SHeading ident count -> take count [ident ..]
      SCode ident count _ -> take count [ident ..]
    groups _ [] = []
    groups pending ((index, unit) : rest) = case uKind unit of
      USeparator _ -> case Map.lookup index (bUnitFirsts built) of
        Just ident -> groups ((uSpan unit, ident) : pending) rest
        Nothing -> groups pending rest
      UBreak _ -> groups [] rest
      USection _ _ -> groups [] rest
      UColumns _ -> groups [] rest
      USetColumns {} -> groups [] rest
      UGap _ -> groups pending rest
      UBlank _ -> groups pending rest
      UKeepNext _ -> groups pending rest
      UPageControl _ -> groups pending rest
      UHeldNeedLines {} -> groups pending rest
      UMaster _ -> groups pending rest
      _ -> case (reverse pending, Map.lookup index (bUnitFirsts built)) of
        ((site, _) : _, Just ident) -> (site, reverse (map snd pending) <> [ident]) : groups [] rest
        _ -> groups pending rest

-- | The spans of the visible separators, those of their keeps too (root ADR 0398 I7).
separatorSpans :: Built -> Set.Set SrcSpan
separatorSpans built = Set.fromList [uSpan u | (_, u) <- bUnits built, USeparator _ <- [uKind u]]

paginateBuilt :: PdfInput -> PageGeometry -> Int -> Built -> Either [Diagnostic] [PageOutAt Sp]
paginateBuilt inp geom capacity built
  | free = either (Left . pure . physicalError) Right (fromMaybe (paginatePhysicalOpt optCfg balance settings (bRetainedFlow built)) (bFreePages built))
  | otherwise = Right (map (normalizeGridPage pitch) (paginateHardPrefixesOpt optCfg balance (pageBreaking (piStyle inp)) (hardPrefixes built) (avoidLines inp geom built) (separatorSpans built) (adjustLimit geom) (pgNoteSeparator geom) (pageColumnSet (piStyle inp) geom) capacity (map (fmap gridUnits) (bRetainedFlow built))))
  where
    comp = stComposition (piStyle inp)
    balance = compBalanceColumns comp
    optCfg = pageOptConfig comp
    pitch = pgLinePitch geom
    face = pgFontSize geom
    height = fromIntegral (max 0 (capacity - 1)) * pitch + face
    free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)
    gridUnits n = fromInteger (unSp n `div` unSp pitch)
    settings = physicalSettings inp geom capacity built
    atLine ident = Map.findWithDefault (mkSpan (piStyleFile inp) 0 0) ident (bLineSpans built)
    physicalError failure = case failure of
      PhysicalPrefixTooTall source n -> diagnostic "G07145" Error source ("ドロップキャップの先頭 " <> T.pack (show n) <> " 行を空の段にも配置できません")
      PhysicalLineTooTall ident ->
        let (sp, name) = fromMaybe (atLine ident, "body") (paraOfLine built ident)
         in diagnostic "G07129" Error sp ("段落スタイル " <> name <> " の一行が段に収まりません")
      PhysicalFootnoteTooTall (NoteId sp _) -> diagnostic "G07130" Error sp "脚注の最初の一行を段に配置できません"
      PhysicalHeadingTooTall ident -> diagnostic "G07024" Error (atLine ident) "見出しが版面に入りません"
      PhysicalTableTooTall ident -> diagnostic "G07042" Error (atLine ident) "表の最小部分が段に収まりません"
      PhysicalTableCaptionTooTall ident -> diagnostic "G07116" Error (atLine ident) "表とキャプションの最小部分が段に収まりません"
      PhysicalCodeTooTall ident -> diagnostic "G07162" Error (atLine ident) "コードの最小部分が段に収まりません"
      PhysicalBoxTooTall ident -> diagnostic "G07121" Error (atLine ident) "囲みの一行と padding が段に収まりません"
      PhysicalFigureTooTall ident -> diagnostic (if height < pitch then "G07131" else "G07038") Error (atLine ident) "図版の一行分の領域が段に収まりません"

-- | Reuse the preceding S2 round on grids without wrap-around frames (root ADR 0822).
paginateGridRoundBuilt :: IORef (Maybe GridRoundCache) -> PdfInput -> PageGeometry -> Int -> Built -> IO (Either [Diagnostic] [PageOutAt Sp], GridReuse)
paginateGridRoundBuilt ref inp geom capacity built = do
  previous <- readIORef ref
  let (pages, next) =
        paginateGridRound
          previous
          optCfg
          (compBalanceColumns comp)
          (pageBreaking (piStyle inp))
          (hardPrefixes built)
          (separatorSpans built)
          (adjustLimit geom)
          (pgNoteSeparator geom)
          (pageColumnSet (piStyle inp) geom)
          capacity
          (map (fmap gridUnits) (bRetainedFlow built))
  writeIORef ref (Just next)
  pure (Right (map (normalizeGridPage pitch) pages), gridRoundReuse previous next)
  where
    comp = stComposition (piStyle inp)
    optCfg = pageOptConfig comp
    pitch = pgLinePitch geom
    gridUnits n = fromInteger (unSp n `div` unSp pitch)

normalizeGridPage :: Sp -> PageOut -> PageOutAt Sp
normalizeGridPage pitch page =
  let scaled = fmap (\n -> fromIntegral n * pitch) page
   in scaled {poBoxes = [b {bsLast = bsLast b + pitch} | b <- poBoxes scaled]}

pageOptConfig :: Composition -> PageOptConfig
pageOptConfig comp =
  PageOptConfig (compPageBreaking comp) (compPageShortfall comp) (compFigureDistanceWeight comp) (compBalanceSpreads comp) (compSpreadMismatchWeight comp)

paginateBuiltCached :: Maybe FilePath -> PdfInput -> PageGeometry -> Int -> Built -> IO (Either [Diagnostic] [PageOutAt Sp])
paginateBuiltCached Nothing inp geom capacity built = pure (paginateBuilt inp geom capacity built)
paginateBuiltCached (Just cacheDir) inp geom capacity built
  | free = case bFreePages built of
      Just res -> pure (either (Left . pure . physicalError) Right res)
      Nothing -> do
        prevCps <- loadGalleyPhysicalCache cacheDir
        let comp = stComposition (piStyle inp)
            balance = compBalanceColumns comp
            optCfg = PageOptConfig (compPageBreaking comp) (compPageShortfall comp) (compFigureDistanceWeight comp) (compBalanceSpreads comp) (compSpreadMismatchWeight comp)
        case paginatePhysicalOptCached prevCps optCfg balance settings (bRetainedFlow built) of
          Left err -> pure (Left [physicalError err])
          Right (pages, newCps) -> do
            forM_ newCps (saveGalleyPhysicalCache cacheDir)
            pure (Right pages)
  | otherwise = do
      prevCps <- loadGalleyPaginateCache cacheDir
      let comp = stComposition (piStyle inp)
          balance = compBalanceColumns comp
          optCfg = PageOptConfig (compPageBreaking comp) (compPageShortfall comp) (compFigureDistanceWeight comp) (compBalanceSpreads comp) (compSpreadMismatchWeight comp)
          gridUnits n = fromInteger (unSp n `div` unSp pitch)
          normalize page =
            let scaled = fmap (\n -> fromIntegral n * pitch) page
             in scaled {poBoxes = [b {bsLast = bsLast b + pitch} | b <- poBoxes scaled]}
          (rawPages, newCps) = paginateHardPrefixesOptCached prevCps optCfg balance (pageBreaking (piStyle inp)) (hardPrefixes built) (avoidLines inp geom built) (separatorSpans built) (adjustLimit geom) (pgNoteSeparator geom) (pageColumnSet (piStyle inp) geom) capacity (map (fmap gridUnits) (bRetainedFlow built))
      forM_ newCps (saveGalleyPaginateCache cacheDir)
      pure (Right (map normalize rawPages))
  where
    free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)
    pitch = pgLinePitch geom
    face = pgFontSize geom
    height = fromIntegral (max 0 (capacity - 1)) * pitch + face
    settings = physicalSettings inp geom capacity built
    atLine ident = Map.findWithDefault (mkSpan (piStyleFile inp) 0 0) ident (bLineSpans built)
    physicalError failure = case failure of
      PhysicalPrefixTooTall source n -> diagnostic "G07145" Error source ("ドロップキャップの先頭 " <> T.pack (show n) <> " 行を空の段にも配置できません")
      PhysicalLineTooTall ident ->
        let (sp, name) = fromMaybe (atLine ident, "body") (paraOfLine built ident)
         in diagnostic "G07129" Error sp ("段落スタイル " <> name <> " の一行が段に収まりません")
      PhysicalFootnoteTooTall (NoteId sp _) -> diagnostic "G07130" Error sp "脚注の最初の一行を段に配置できません"
      PhysicalHeadingTooTall ident -> diagnostic "G07024" Error (atLine ident) "見出しが版面に入りません"
      PhysicalTableTooTall ident -> diagnostic "G07042" Error (atLine ident) "表の最小部分が段に収まりません"
      PhysicalTableCaptionTooTall ident -> diagnostic "G07116" Error (atLine ident) "表とキャプションの最小部分が段に収まりません"
      PhysicalCodeTooTall ident -> diagnostic "G07162" Error (atLine ident) "コードの最小部分が段に収まりません"
      PhysicalBoxTooTall ident -> diagnostic "G07121" Error (atLine ident) "囲みの一行と padding が段に収まりません"
      PhysicalFigureTooTall ident -> diagnostic (if height < pitch then "G07131" else "G07038") Error (atLine ident) "図版の一行分の領域が段に収まりません"

-- | Actual composed drop-cap prefixes, updated after causal recomposition.
hardPrefixes :: Built -> Map Int (Int, SrcSpan)
hardPrefixes built =
  Map.fromList
    [ (ident, (n, uSpan (cuUnits composedUnits Map.! index)))
    | (index, ident) <- Map.toList firsts,
      Just composed <- [fmap fst (Map.lookup index (cuBesides (bComposed built))) <|> Map.lookup index (cuSingles (bComposed built))],
      Just (n, _) <- [cDropInset composed]
    ]
  where
    composedUnits = bComposed built
    firsts =
      Map.union
        (bUnitFirsts built)
        ( Map.fromList
            ( concat
                [ snd (mapAccumL (\ident index -> let (c, _) = cuBesides composedUnits Map.! index in (ident + length (cLines c), (index, ident))) (firstId + 1) (besideParagraphs (cuUnits composedUnits) (cuBesides composedUnits) figure))
                | figure <- Map.keys (cuFigures composedUnits),
                  Just firstId <- [Map.lookup figure (bUnitFirsts built)]
                ]
            )
        )

-- | Resolve the same physical geometry for a causal trial and final pagination.
physicalSettings :: PdfInput -> PageGeometry -> Int -> Built -> PhysicalSettings
physicalSettings inp geom capacity built =
  PhysicalSettings pitch face height (fromIntegral (max 0 (adjustLimit geom - 1)) * pitch + face) (fromIntegral (pgNoteSeparator geom) * pitch) (fmap (\n -> fromIntegral n * pitch) (pageColumnSet (piStyle inp) geom)) (bLinePitches built) (Map.map slSize (bLines built)) (bBoxPadding built) (bWrappedBefore built) headingBounds Nothing (separatorSpans built) (avoidAcross inp geom built) (hardPrefixes built) (pageBreaking (piStyle inp))
  where
    pitch = pgLinePitch geom
    face = pgFontSize geom
    height = fromIntegral (max 0 (capacity - 1)) * pitch + face
    headingBounds = Map.fromList (concatMap boundsInFlow (bFlow built))
    boundsInFlow flow = case flow of
      FHeading {fhLines = rows} -> boundsOf rows
      FRuled {frBody = RuledHeading {rhLines = rows}} -> boundsOf rows
      FBoxed {fbBody = body} -> concatMap boundsInFlow body
      _ -> []
    boundsOf rows = case rows of
      firstRow : _
        | Just block <- Map.lookup (lbId firstRow) (bHeadings built),
          Just lastRow <- listToMaybe (reverse rows),
          Just lastSet <- Map.lookup (lbId lastRow) (bLines built) ->
            let firstOffset = faceOffset pitch face + hbOffset block
                lastEnd = firstOffset + fromIntegral (length rows - 1) * hbPitch block + slSize lastSet
             in [(lbId firstRow, (firstOffset, lastEnd))]
      _ -> []

-- | why @page-lines was cut short, at the head of G07161 (docs/adr ADR 0030, root ADR 0547)
adjustReason :: AdjustLimit -> Text
adjustReason = \case
  AdjustNoRoom -> "段に余りがないため、"
  AdjustLinesPlaced -> "段にすでに行を置いているため、"
  AdjustOneLine -> "段には少なくとも 1 行を残すため、"

{- | G07037, G07160 and G07161: the manual controls of page breaks not met
(docs/adr ADR 0030, root ADR 0547); G07047: the blank lines dropped (docs/adr ADR 0046); G07100: the
headings taller than the rest of their columns, named by @names@
(golem-layout ADR 0020).
-}

-- | The block and the paragraph style of the unit of a line (docs/adr/0261).
paraOfLine :: Built -> Int -> Maybe (SrcSpan, Text)
paraOfLine built lid = (\(_, sp) -> (sp, styleAtSpan built sp)) <$> Map.lookupLE lid (bLineSpans built)

-- | The paragraph style of the paragraph of a block, body without one (docs/adr/0261).
styleAtSpan :: Built -> SrcSpan -> Text
styleAtSpan built sp = fromMaybe "body" (listToMaybe [n | (_, u) <- bUnits built, uSpan u == sp, Just n <- [uParaStyle u]])

{- | G07160: a need-lines in a separator hold that no column fits with the
lines of the hold before it (root ADR 0398 I7).
-}
heldNeedNotices :: [(Int, Unit)] -> [Diagnostic]
heldNeedNotices units =
  [ diagnostic "G07160" Warning (uSpan u) ("区切りからの " <> T.pack (show before) <> " 行と合わせると、@need-lines " <> T.pack (show k) <> " は段の行数 " <> T.pack (show columnLines) <> " を超えます")
  | (_, u@Unit {uKind = UHeldNeedLines before k columnLines}) <- units
  ]

-- | How the pages are broken, from style.toml (root ADR 0646).
pageBreaking :: Style -> PageBreaking
pageBreaking style = PageBreaking (stTableKeepFirstRows style) (stTableKeepLastRows style)

unmetWarnings :: Sp -> Bool -> (SrcSpan -> Bool) -> Map Int (SrcSpan, Text) -> (Int -> Maybe (SrcSpan, Text)) -> (SrcSpan -> Text) -> [PageOutAt Sp] -> [Diagnostic]
unmetWarnings pagePitch free held names paraOf styleAt pages =
  [ d
  | p <- pages,
    u <- poUnmet p,
    d <- case u of
      SplitBookPart sp kind unit -> [notice "G07133" sp (kind <> "が空の保持単位にも収まらないため、" <> keepName unit <> " の保持を外して通常の位置で分けました")]
      UnmetNoBreak sp -> [diagnostic "G07037" Warning sp "ここで改ページを止められませんでした"]
      -- the need-lines asked for before a separator hold, at the span of
      -- the separator, is not written by the author: it reports nothing
      -- of its own (root ADR 0398 I7)
      UnmetNeedLines sp _ | held sp -> []
      -- the keep of a separator is not written by the author either: a
      -- hold not met is G07134 (root ADR 0398 I7)
      UnmetKeepNext sp | held sp -> []
      UnmetNeedLines sp k ->
        [ diagnostic
            "G07160"
            Warning
            sp
            ( if free
                then "@need-lines " <> T.pack (show k) <> " の長さ " <> L.ptText (fromIntegral k * pagePitch) <> "pt は段の長さ " <> L.ptText (poLines p) <> "pt を超えます"
                else "@need-lines " <> T.pack (show k) <> " は段の行数 " <> T.pack (show (unSp (poLines p) `div` unSp pagePitch)) <> " を超えます"
            )
        ]
      UnmetAdjust sp k limit -> [diagnostic "G07161" Warning sp (adjustReason limit <> "@page-lines の増減を " <> T.pack (show k) <> " 行に切り詰めました")]
      -- G07047: blank lines dropped at the top of a column (docs/adr ADR 0046), an info (docs/adr 0104)
      DroppedBlank sp -> [infoDiagnostic "G07047" sp "段の先頭に来た @blank-line の空きを捨てました"]
      -- G07142 is an error of the layout (root ADR 0456)
      UnplacedBlock _ -> []
      UnplaceablePrefix {} -> []
      TallHeading i n room ->
        [ notice "G07100" sp ("見出しが段に入りません（" <> name <> "。見出しは " <> T.pack (show n) <> " 行、段の残りは " <> T.pack (show room) <> " 行）")
        | Just (sp, name) <- [Map.lookup i names]
        ]
      TallHeadingExtent i extent remaining ->
        [ notice "G07100" sp ("見出しが段に入りません（" <> name <> "。見出しの長さ " <> L.ptText extent <> "pt、段の残り " <> L.ptText remaining <> "pt）")
        | Just (sp, name) <- [Map.lookup i names]
        ]
      -- G07111, G07112, G07113: the keep options not met (docs/adr/0261)
      UnmetKeepNext sp -> [diagnostic "G07111" Warning sp ("段落スタイル " <> styleAt sp <> " の keep-with-next を守れませんでした")]
      UnplaceableFootnote {} -> []
      -- G07171: no break of the table keeps keep-first-rows and keep-last-rows body rows on its sides (root ADR 0646)
      UnkeptTableRows i -> [notice "G07171" sp "表の分け目の両側に keep-first-rows と keep-last-rows の本体の行を置けないため、通常の位置で分けました" | Just (sp, _) <- [paraOf i]]
      -- once for each code block, below
      ShortCodePart _ -> []
      SplitKept i -> [notice "G07112" sp ("段落スタイル " <> name <> " の段落が段に入らないので、keep-all-lines を外して分けました") | Just (sp, name) <- [paraOf i]]
      ShortPart part i asked placed ->
        [ notice "G07113" sp ("段の行が足りないので、段落の" <> (if part == FirstPart then "最初" else "最後") <> "の部分を " <> T.pack (show placed) <> " 行にしました（keep-" <> (if part == FirstPart then "first" else "last") <> "-lines = " <> T.pack (show asked) <> "）")
        | Just (sp, _) <- [paraOf i]
        ]
  ]
    -- G07113 of the code blocks (root ADR 0811)
    <> [ notice "G07113" sp "段の行が足りないので、コードブロックを 2 行に満たない部分に分けました"
       | i <- nubOrd [i | p <- pages, ShortCodePart i <- poUnmet p],
         Just (sp, _) <- [paraOf i]
       ]

keepName :: KeepParts -> Text
keepName = \case KeepColumn -> "column"; KeepPage -> "page"; KeepSpread -> "spread"

{- | G07046 (golem-driver ADR 0027): a ruled paragraph broken between
columns, or a ruled heading that lost a rule, because an empty column
could not hold its block.
-}
ruledNotices :: [FlowAt Sp] -> Map Int RuledInfo -> [PageOutAt Sp] -> [Diagnostic]
ruledNotices flow infos pages =
  [ if riHeading info
      then notice "G07046" (riSpan info) ("罫線を持つ見出しが版面に入らないため、罫線を省きました（" <> riOwner info <> "）")
      else notice "G07046" (riSpan info) ("罫線を持つ段落が版面に入らないため、罫線を省いて分けて組みました（" <> riOwner info <> "）")
  | f@FRuled {} <- flow,
    let ids = case frBody f of
          RuledLines _ ls -> map lbId ls
          RuledHeading {} -> []
        columns = length [() | p <- pages, any (\case (_, SLine l) -> l `elem` ids; _ -> False) (poSlots p)]
        placed b = any (any (\r -> prId r == frId f && prBefore r == b) . poRules) pages
        lost = (isJust (frBefore f) && not (placed True)) || (isJust (frAfter f) && not (placed False)),
    columns > 1 || lost,
    Just info <- [Map.lookup (frId f) infos]
  ]

{- | What is assumed before the first round: nothing, or for a sheet laid
out alone (root ADR 0830) the pages that the last layout of the whole book
gave, a page without one not known.
-}
assumedBefore :: PdfInput -> Assumed
assumedBefore inp = maybe emptyAssumed (\scope -> Assumed (scLabels scope) (scMarks scope) Map.empty Map.empty unknownPage) (piScope inp)

{- | S2: lays out with assumed page numbers until the pages of the labels
and index marks settle. A round that fails stops it with its errors;
after 'maxIterations' rounds, G07021 names what still moves and is at the
first of them (golem-driver ADR 0016): the block of a label (@labelSpan@)
or an index mark. With the master pages of the pages laid out (root ADR
0456): the pagination of a round places the blocks that cannot be
shortened off the frames of wrap around of the master pages the round
before ended with, and the rounds go on until they settle too. The labels
and marks of @before@ that are on no page laid out keep their pages, and
@inBook@ gives the pages laid out their places in the book (root ADR 0830).
The rounds stop too when @settledWith@, given the value of the round, the
pages assumed and the pages laid out, gives the value to end with: the next
round would change no unit (root ADR 0867).
-}
fixpointWith :: (b -> Assumed -> Assumed -> Maybe b) -> Assumed -> ([PageOutAt position] -> PageLabel -> PageLabel) -> Map Int Section -> (Text -> SrcSpan) -> (SrcSpan -> Text) -> (b -> [PageOutAt position] -> Map Int (Map Int (Sp, Sp))) -> (b -> [PageOutAt position] -> Map Int (Maybe Text)) -> (Maybe b -> Assumed -> IO (Either [Diagnostic] (b, [PageOutAt position]))) -> IO (Either [Diagnostic] (b, [PageOutAt position]))
fixpointWith settledWith before = fixpointFrom before (const (pure ())) settledWith before

{- | PoC: 'fixpointWith' from the pages that a build before ended with; the
pages settled are handed over. The labels on no page laid out keep the pages
of @before@ alone, not those of @start@.
-}
fixpointFrom :: Assumed -> (Assumed -> IO ()) -> (b -> Assumed -> Assumed -> Maybe b) -> Assumed -> ([PageOutAt position] -> PageLabel -> PageLabel) -> Map Int Section -> (Text -> SrcSpan) -> (SrcSpan -> Text) -> (b -> [PageOutAt position] -> Map Int (Map Int (Sp, Sp))) -> (b -> [PageOutAt position] -> Map Int (Maybe Text)) -> (Maybe b -> Assumed -> IO (Either [Diagnostic] (b, [PageOutAt position]))) -> IO (Either [Diagnostic] (b, [PageOutAt position]))
fixpointFrom start keep settledWith before inBook sections labelSpan termOf cutsOf mastersOf layoutWith = go (1 :: Int) Nothing start
  where
    -- each round is given the value of the round just before it, and of no other (docs/adr ADR 0251)
    go i prev assumed = do
      r <- layoutWith prev assumed
      case r of
        Left ds -> pure (Left ds)
        Right (built, pages) ->
          -- the labels of the pages: a first page of a section that moves moves them too (docs/adr/0260)
          let actual = Assumed (settled asLabels (labelPages sections pages)) (settled asMarks (markPages sections pages)) (cutsOf built pages) (mastersOf built pages) (asUnplaced before)
              settled field placed = Map.union (Map.map (inBook pages) placed) (field before)
           in case if actual == assumed then Just built else settledWith built assumed actual of
                Just final -> Right (final, pages) <$ keep actual
                Nothing
                  | i >= maxIterations -> pure (Left [if null (moved actual asLabels) && null (moved actual asMarks) then cutsNotSettled else notSettled (moved actual asLabels) (moved actual asMarks)])
                  | otherwise -> go (i + 1) (Just built) actual
      where
        moved :: (Ord k) => Assumed -> (Assumed -> Map k PageLabel) -> [k]
        moved now field = [k | k <- Map.keys (Map.union (field now) (field assumed)), Map.lookup k (field now) /= Map.lookup k (field assumed)]
    -- the lines under the frames of wrap around move with their cuts (root ADR 0438), the blocks past them with the master pages (root ADR 0456)
    cutsNotSettled = diagnostic "G07141" Error (mkSpan (FileId 0) 0 0) "回り込むフレームで短くする本文の行が定まりません"
    notSettled labels marks =
      let named = [(labelSpan l, l) | l <- labels] <> nubOrdOn snd [(m, termOf m) | m <- marks]
          sites = map fst named
       in (diagnostic "G07021" Error (fromMaybe (mkSpan (FileId 0) 0 0) (listToMaybe sites)) ("ページ番号の参照が収束しません: " <> T.intercalate ", " (map snd named)))
            { diagRelated = [(sp, "ページが定まりません") | sp <- drop 1 sites]
            }

{- | The units of the book. Each document is set in its own style: style.toml
with the styles its file defines (docs/adr ADR 0014). Lists are numbered
in document order; the units inside a list know the lists around them
(golem-driver ADR 0013).
-}

{- | The blocks without their text frames, at any depth: a frame takes no
room in the flow (root ADR 0438).
-}
withoutFrames :: [Block] -> [Block]
withoutFrames = concatMap $ \b -> case blockBody b of
  FrameBlock {} -> []
  -- a path takes no room in the flow (root ADR 0525)
  PathBlock {} -> []
  BulletList items -> [b {blockBody = BulletList [i {itemBlocks = withoutFrames (itemBlocks i)} | i <- items]}]
  OrderedList items -> [b {blockBody = OrderedList [i {itemBlocks = withoutFrames (itemBlocks i)} | i <- items]}]
  DefList gs -> [b {blockBody = DefList [g {dgDefs = map withoutFrames (dgDefs g)} | g <- gs]}]
  _ -> [b]

unitsOf :: Text -> Book -> PageGeometry -> Maybe ColumnSet -> (FileId -> Style) -> (SrcSpan -> Maybe PageLabel) -> Map Text [EntryPart Inline] -> Map Int (Maybe Integer) -> Maybe (FileId -> Maybe Text -> Int) -> [Unit]
unitsOf lang book geom indexSet styleOf pageOf bib sections masterLinesOf = concat (snd (mapAccumL chapter 0 indexedChapters))
  where
    fs = pgFontSize geom
    -- the documents with their places in the book, the places of the chapter files (docs/adr/0260)
    indexedChapters = snd (mapAccumL (\k ds -> (k + length ds, zip [k ..] ds)) 0 (bookChapters book))
    -- a file that starts a section starts with its break (docs/adr/0260)
    doc n (k, Document fid bs0) =
      let style = styleOf fid
          -- a text frame takes no room in the flow: the blocks around it are set as without it (root ADR 0438 I3)
          bs = withoutFrames bs0
          start =
            [Unit (USection k st) Nothing [] (mkSpan fid 0 0) (bodyLook style fs) style [] Nothing Nothing (Nothing, Nothing) Nothing SourceGrid [] 0 Nothing Nothing Nothing 0 Nothing IntMap.empty Nothing | Just st <- [Map.lookup k sections]]
              -- a file starts with the master frame of the manifest; @master of another file does not reach it (root ADR 0530)
              <> [Unit (UMaster (linesOf fid Nothing)) Nothing [] (mkSpan fid 0 0) (bodyLook style fs) style [] Nothing Nothing (Nothing, Nothing) Nothing SourceGrid [] 0 Nothing Nothing Nothing 0 Nothing IntMap.empty Nothing | Just linesOf <- [masterLinesOf]]
       in map (\u -> u {uDocumentIndex = k}) . (start <>) <$> blocks style [] True n bs
    {- the documents of a chapter of the manifest; at the end of the chapter,
    before the breaks that end its last file, its notes when they are set
    there (golem-driver ADR 0026) -}
    chapter n idocs =
      let docs = map snd idocs
          (n', uss) = mapAccumL doc n idocs
          us = concat uss
       in (n',) $ case reverse docs of
            (Document fid _ : _)
              | let notes = [notesList ChannelNote (notesTitle lang) (noteStyleFor PlaceChapterEnd (styleOf fid)) [(k, sp, number, paragraphs) | (k, d) <- idocs, (sp, number, paragraphs) <- documentNotes d] | stNotesPlacement (styleOf fid) == PlaceChapterEnd]
                    -- the endnotes after the notes, always (root ADR 0412)
                    endnotes = notesList ChannelEndnote (endnotesTitle lang) (endnoteStyle (styleOf fid)) [(k, sp, number, paragraphs) | (k, d) <- idocs, (sp, number, paragraphs) <- documentEndnotes d],
                not (all null notes) || not (null endnotes) ->
                  let (breaks, body) = span isBreakUnit (reverse us)
                   in reverse body <> concat notes <> endnotes <> reverse breaks
            _ -> us
    -- blank lines at the end of a file go before the first block of the next (docs/adr ADR 0046)
    isBreakUnit u = case uKind u of
      UBreak _ -> True
      UBlank _ -> True
      -- an empty file that starts a section: its break comes after the notes (docs/adr/0260)
      USection {} -> True
      _ -> False
    -- the title and a paragraph for each note, its mark first, as at the foot of a page
    notesList ch title style notes =
      case notes of
        [] -> []
        ns@((documentIndex, sp, _, _) : _) ->
          let -- the paragraph styles of [notes] heading-style and body-style (docs/adr/0366)
              (titleLook, titleSource) = notesTitleLook lang style geom
              bodyStyle = stNotesBodyStyle style
              look = noteBodyLook style geom
              source = noteBodySource style
           in Unit (UNotesTitle title) Nothing [Text sp title] sp titleLook style [] Nothing (stNotesHeadingStyle style) (Nothing, Nothing) Nothing titleSource [] 0 Nothing Nothing Nothing documentIndex Nothing IntMap.empty Nothing
                -- the first paragraph after the mark, the others without one and without space between (docs/adr/0263)
                : concat
                  [ Unit (UPara noIndent) Nothing (withNoteMark style (pgVertical geom) nsp n para0) nsp look style [] Nothing bodyStyle (Nothing, Nothing) Nothing source [frame 0 (FEndNote ch nsp (noteMarkCount style (pgVertical geom) nsp n) n)] 0 Nothing Nothing (noteContext k nsp n 0) k Nothing IntMap.empty Nothing
                      : [Unit (UPara noIndent) Nothing more nsp look style [] Nothing bodyStyle (Nothing, Nothing) Nothing source [frame 0 (FEndNoteMore nsp)] 0 Nothing Nothing (noteContext k nsp n offset) k Nothing IntMap.empty Nothing | (offset, more) <- zip (drop 1 (scanl (\count paragraph -> count + citationCount paragraph) 0 (para0 : rest))) rest]
                  | (k, nsp, n, para0 : rest) <- ns
                  ]
          where
            noteContext k targetSpan n offset
              | Map.null (bookNoteCitationPieces book) = Nothing
              | otherwise = Just (NoteCitationContextInDocument targetSpan (case ch of ChannelNote -> FootnoteChannel; ChannelSidenote -> SidenoteChannel; ChannelEndnote -> EndnoteChannel) n offset k)
    {- a list of blocks inside the lists @ctx@, from the list number @n@,
    with the spaces before and after of paragraphs when @spaced@ (not in a
    definition list): in a list item, paragraphs are not indented by their
    style (docs/adr ADR 0006) but by the lists (golem-driver ADR 0013) -}
    blocks style ctx spaced n bs =
      let (n', uss) = mapAccumL (\k (prev, b) -> (gapBefore style ctx spaced prev b <>) <$> block style ctx spaced k b) n (zip (scanl before Nothing bs) bs)
       in (n', holdSeparatorNeeds (spaceSeparators (concat uss)))
    {- A need-lines inside a separator hold is asked for before the first
    separator too, with the lines of the hold before it and the blank lines
    before the hold, at most a column: the keep of a separator looks past
    a need-lines, so without it the hold stays where the need-lines then
    sends the next block on (root ADR 0398 I7). The need-lines written stays
    where it is, unless no column fits it with the lines of the hold before
    it: it is not part of the hold, so it does not send the next block away
    from the separator, and it is reported unmet ('heldNeedNotices'). The
    one asked for has the span of the separator, so that it reports nothing
    of its own ('unmetWarnings'). -}
    holdSeparatorNeeds units = case break isSeparator units of
      (leading, []) -> leading
      (leading, opening : rest) ->
        let (chain, after) = span inHold rest
            hold = opening : chain
            columnLines = length (pgLineGrid geom)
            blanks = sum [fromIntegral k | Unit {uKind = UBlank k} <- takeWhile isBlank (reverse leading)]
            inner = scanl (+) 0 (map holdLines hold)
            wanted = [blanks + at + k | (at, Unit {uKind = UPageControl (NeedLines k)}) <- zip inner hold]
            hoisted = case wanted of
              [] -> []
              _ -> [opening {uKind = UPageControl (NeedLines (min columnLines (maximum wanted))), uInlines = []}]
            settle at u = case uKind u of
              UPageControl (NeedLines k) | at + k > columnLines -> u {uKind = UHeldNeedLines at k columnLines}
              _ -> u
         in leading <> hoisted <> zipWith settle inner hold <> holdSeparatorNeeds after
      where
        isSeparator u = case uKind u of
          USeparator _ -> True
          _ -> False
        isBlank u = case uKind u of
          UBlank _ -> True
          _ -> False
        inHold u = case uKind u of
          USeparator _ -> True
          UGap _ -> True
          UBlank _ -> True
          UKeepNext _ -> True
          UPageControl _ -> True
          UHeldNeedLines {} -> True
          UMaster _ -> True
          _ -> False
        holdLines u = case uKind u of
          USeparator _ -> 1
          UBlank k -> fromIntegral k
          UGap g -> fromInteger ((unSp g + unSp (pgLinePitch geom) - 1) `div` unSp (pgLinePitch geom))
          _ -> 0 :: Int
    -- A visible separator owns its boundary spacing. Explicit blank lines
    -- at that boundary and the two separator requests take the maximum.
    spaceSeparators = go Nothing []
      where
        beforeOf = \case
          USeparator (SeparatorTextAppearance n _ _ _ _) -> n
          USeparator (SeparatorRuleAppearance n _ _ _ _ _ _) -> n
          _ -> 0
        afterOf = \case
          USeparator (SeparatorTextAppearance _ n _ _ _) -> Just n
          USeparator (SeparatorRuleAppearance _ n _ _ _ _ _) -> Just n
          _ -> Nothing
        go previous pending [] = case previous of
          Just _ -> []
          Nothing -> pending
        go previous pending (u : rest) = case uKind u of
          UBlank _ -> go previous (pending <> [u]) rest
          -- the master frame of the pages after it places nothing (root ADR 0530)
          UMaster _ -> u : go previous pending rest
          UBreak _ -> pending <> (u : go Nothing [] rest)
          kind ->
            let explicit = sum [k | Unit {uKind = UBlank k} <- pending]
                requested = max explicit (fromIntegral (beforeOf kind))
                spacing = max requested (fromIntegral (maybe 0 snd previous))
                visibleBoundary = isJust previous || beforeOf kind > 0
                source = case pending of
                  initial : _ -> initial
                  [] -> u
                gap
                  | visibleBoundary && spacing > 0 =
                      [source {uKind = if isJust previous then UGap (L.linesSp spacing (pgLinePitch geom)) else UBlank spacing, uInlines = []}]
                  | visibleBoundary = []
                  | otherwise = pending
                -- the keep has the span of the separator, so that the
                -- paginator knows it holds a separator (root ADR 0398 I7)
                keep = case previous of
                  Just (sp, _) -> [u {uKind = UKeepNext 1, uInlines = [], uSpan = sp}]
                  Nothing -> []
             in keep <> gap <> [u] <> go ((uSpan u,) <$> afterOf kind) [] rest
    gapBefore style ctx spaced prev (Block sp _ _ b) = case prev of
      Just (Block _ _ _ a)
        | g <- gapLines style ctx spaced a b,
          g > 0 ->
            [Unit (UGap g) Nothing [] sp (bodyLook style fs) style ctx Nothing Nothing (Nothing, Nothing) Nothing SourceGrid [] 0 Nothing Nothing Nothing 0 Nothing IntMap.empty Nothing]
      _ -> []
    {- the grid lines between two blocks (docs/adr/0189): only the blank
    lines across them; none before a forced break or a control of page
    breaks; between paragraphs of the same style its space-between (docs/adr
    ADR 0005); otherwise the greater of the space after of the block before
    and the space before of the block, which only paragraphs outside lists
    and definition lists have. Nothing before the breaks, and nothing
    across the boundary of two files, whose blocks are not siblings
    (docs/adr/0211) -}
    gapLines style ctx spaced a b = case (a, b) of
      (Separator _, _) -> 0
      (_, Separator _) -> 0
      (BlankLines _, _) -> 0
      (_, BlankLines _) -> 0
      (_, ForcedBreak _) -> 0
      (_, PageControl _) -> 0
      (_, MasterBlock _) -> 0
      (_, HidePage {}) -> 0
      -- the styles without a name are named by now ('anonymousInput', root ADR 0467)
      (Paragraph s1 _, Paragraph s2 _) | s1 == s2 -> paragraphSpace style (styleRefNameOf s2) psSpaceBetween psSpaceBetweenDim
      (TheoremBlock s1 _ _, TheoremBlock s2 _ _) | s1 == s2 -> paragraphSpace style (Just (styleRefName s2)) psSpaceBetween psSpaceBetweenDim
      -- display formulas are paragraphs of the style display-math (root ADR 0640)
      (MathBlock _, MathBlock _) -> paragraphSpace style (Just "display-math") psSpaceBetween psSpaceBetweenDim
      _ -> max (spaceOf True a) (spaceOf False b)
      where
        spaceOf isAfter = \case
          Paragraph st _
            | spaced,
              null ctx ->
                if isAfter
                  then paragraphSpace style (styleRefNameOf st) psSpaceAfter psSpaceAfterDim
                  else paragraphSpace style (styleRefNameOf st) psSpaceBefore psSpaceBeforeDim
          TheoremBlock st _ _
            | spaced,
              null ctx ->
                if isAfter
                  then paragraphSpace style (Just (styleRefName st)) psSpaceAfter psSpaceAfterDim
                  else paragraphSpace style (Just (styleRefName st)) psSpaceBefore psSpaceBeforeDim
          MathBlock _
            | spaced,
              null ctx ->
                if isAfter
                  then paragraphSpace style (Just "display-math") psSpaceAfter psSpaceAfterDim
                  else paragraphSpace style (Just "display-math") psSpaceBefore psSpaceBeforeDim
          FigureBlock fig
            | spaced,
              null ctx ->
                if isAfter
                  then figureSpace style (fpSpaceAfter (figPlacement fig)) stFigureSpaceAfter stFigureSpaceAfterDim
                  else figureSpace style (fpSpaceBefore (figPlacement fig)) stFigureSpaceBefore stFigureSpaceBeforeDim
          _ -> 0
    -- the block before, past the controls of page breaks (docs/adr ADR 0030)
    before prev b = case blockBody b of
      PageControl _ -> prev
      MasterBlock _ -> prev
      HidePage {} -> prev
      _ -> Just b
    -- a block with a language: the language of its characters and the /Lang of its element (docs/adr ADR 0187)
    block style ctx spaced n b = withBlockLang (blockLang b) <$> blockUnits style ctx spaced n b
    blockUnits style ctx spaced n (Block sp lbl blang body) =
      let unit kind l is face src = Unit kind l is sp face style ctx Nothing Nothing (Nothing, Nothing) Nothing src [] 0 Nothing Nothing Nothing 0 Nothing IntMap.empty Nothing
          -- the body role at the size of the grid (golem-cli ADR 0008)
          plainUnit kind l is = unit kind l is (bodyLook style fs) SourceGrid
          setParagraph st is = case paragraphParts is of
            [TextPart text] -> case textUnits st (0 :: Int) lbl text of
              -- the lines of the paragraph are one P (docs/adr ADR 0183)
              us@(_ : _ : _) -> (n + 1, inFrame (frame n FPara) (ruled st us))
              us -> (n, ruled st us)
            {- the text and the rows of the formulas in order, in one P (root
            ADR 0783): the label is at the first line, and only the first
            text has the first-line indent, none when a formula is first -}
            parts ->
              let unitsOfPart i part = case part of
                    TextPart text -> textUnits st i (if i == 0 then lbl else Nothing) text
                    MathPart msp mlbl m -> mathUnits msp (joinLabels (if i == 0 then lbl else Nothing) mlbl) m
                  placed = [gapOf a b <> [keepPart | keepsAll || headAlone a b] | (a, b) <- zip parts (drop 1 parts)]
                  keepsAll = (paraStyle style st >>= psKeepAllLines) == Just True
                  -- the word of a theorem on a line of its own stays with the formula after it
                  headAlone a b = case (a, b, body) of
                    (TextPart [CharStyle {}], MathPart {}, TheoremBlock {}) -> True
                    _ -> False
                  us = concat (zipWith (<>) ([] : map reverse placed) (zipWith unitsOfPart [0 :: Int ..] parts))
                  texts = [k | (k, Unit {uKind = UPara _, uInlines = _ : _}) <- zip [0 :: Int ..] us]
                  (firstUnit, lastUnit) = (minimum texts, maximum texts)
                  placeOf k u = case uKind u of
                    UPara _ -> u {uPart = Just (ParagraphPlace st (k == firstUnit) (k == lastUnit)), uRules = edgeRules st (k == firstUnit) (k == lastUnit)}
                    _ -> u
               in (n + 1, inFrame (frame n FPara) (zipWith placeOf [0 ..] us))
          keepPart = plainUnit (UKeepNext 1) Nothing []
          -- the space between a formula and what is beside it in the paragraph, that of display-math alone
          gapOf a b =
            let space = paragraphSpace style (Just "display-math")
                g = case (a, b) of
                  (MathPart {}, MathPart {}) -> space psSpaceBetween psSpaceBetweenDim
                  (MathPart {}, _) | spacedPart -> space psSpaceAfter psSpaceAfterDim
                  (_, MathPart {}) | spacedPart -> space psSpaceBefore psSpaceBeforeDim
                  _ -> 0
             in [plainUnit (UGap g) Nothing [] | g > 0]
          spacedPart = spaced && null ctx
          -- a paragraph in a list has no rules (golem-driver ADR 0027)
          edgeRules st isFirst isLast =
            let (rb, ra) = if null ctx then paraRules style st else (Nothing, Nothing)
             in (if isFirst then rb else Nothing, if isLast then ra else Nothing)
          ruled st us = [u {uRules = edgeRules st (i == 0) (i == length us - 1)} | (i, u) <- zip [0 :: Int ..] us]
          -- the units of the i-th part of a paragraph, a text: one, or one for each line of a style that keeps its lines
          textUnits st i l text =
            let (face, ind0) = paraLook style geom st
                keeps = (paraStyle style st >>= psLineBreaks) == Just KeepLines
                parts = if keeps then splitBreaks text else [text]
                -- the verse lines of a paragraph without rules are one stanza (docs/adr/0180)
                stanzaOf k = if keeps && edgeRules st True True == (Nothing, Nothing) then Just k else Nothing
                -- each part starts as a paragraph, with the indent of an opening bracket (docs/adr/0374)
                indentOf
                  | i == 0 = openingIndent (paraStyle style st >>= psOpeningIndent) (akiSetOf style st) face blang ind0
                  | otherwise = const ind0 {inFirst = 0}
             in [(unit (UPara (if null ctx then indentOf part else noIndent)) (if k == 0 then l else Nothing) part face (paraSizeSource style st)) {uParaStyle = st, uStanza = stanzaOf k} | (k, part) <- zip [0 :: Int ..] parts]
          joinLabels a b = case (a, b) of
            (Just x, Just y) -> Just (x <> "\x1f" <> y)
            _ -> a <|> b
          -- the rows of a displayed formula, a line each, kept together (root ADR 0640)
          mathUnits msp l (MathBlockBody _ env rows) =
            let rowTagText r = case mathRowTag r of
                  Nothing -> ""
                  Just t -> if "\x1d" `T.isPrefixOf` t then T.drop 1 t else "(" <> t <> ")"
                numbers = map rowTagText rows
                widest = case [x | x <- numbers, not (T.null x)] of
                  [] -> ""
                  xs -> snd (maximum [(T.length x, x) | x <- xs])
                (face, _) = paraLook style geom (Just "display-math")
                align = psAlign =<< paraStyle style (Just "display-math")
                rowUnit i r =
                  let number = rowTagText r
                      allocBoxes :: [MathBox] -> ([Inline], IntMap.IntMap MathBox)
                      allocBoxes mbs =
                        ( [MathInline msp (mathSlotKey slot) (MathAtom "") | slot <- [0 .. length mbs - 1]],
                          IntMap.fromList (zip [0 ..] mbs)
                        )
                      dispBox = displayMathBox i env rows
                      numBoxes = [numberMathBox widest number | not (T.null widest)]
                      phBoxes = [phantomMathBox widest | not (T.null widest)]
                      (inlines, mathBoxes) = case align of
                        Just ParaLeft ->
                          let (bs, mp) = allocBoxes (dispBox : numBoxes)
                           in (take 1 bs <> [Fill sp] <> drop 1 bs, mp)
                        Just ParaRight ->
                          let (bs, mp) = allocBoxes (dispBox : numBoxes)
                           in ([Fill sp] <> bs, mp)
                        _ ->
                          let (bs, mp) = allocBoxes (phBoxes <> [dispBox] <> numBoxes)
                              (phInl, rest) = splitAt (length phBoxes) bs
                           in (phInl <> [Fill sp] <> take 1 rest <> [Fill sp] <> drop 1 rest, mp)
                      rowLbl = joinLabels (if i == 0 then l else Nothing) (mathRowLabel r)
                   in (unit (UPara noIndent) rowLbl inlines face (paraSizeSource style (Just "display-math"))) {uParaStyle = Just "display-math", uMathBoxes = mathBoxes, uSpan = msp}
                keep = plainUnit (UKeepNext 1) Nothing []
             in intercalate [keep] [[rowUnit i r] | (i, r) <- zip [0 :: Int ..] rows]
       in case body of
            -- a style that keeps its lines: a unit for each line, each indented as a
            -- paragraph (docs/adr ADR 0005, 0006); otherwise the line breaks are
            -- hard breaks inside one unit, and only its first line has the
            -- first-line indent (docs/adr ADR 0016)
            Paragraph ref is -> setParagraph (styleRefNameOf ref) is
            TheoremBlock ref (TheoremHead title qed) is ->
              let nameStyle = Map.findWithDefault "theorem-name" (styleRefName ref) (bookTheoremNameStyles book)
                  headText t = ttName t <> maybe "" (" " <>) (ttNumber t)
                  -- no head for a paragraph that goes on with a theorem, and no space after the head before a formula (root ADR 0783)
                  headInlines = concat [CharStyle sp nameStyle [Text sp (headText t)] : [Text sp "\x3000" | not (startsWithMath is)] | Just t <- [title]]
                  qedInlines = if qed then [Fill sp, CharStyle sp "no-break" [Text sp "\x3000\x25A1"]] else []
               in setParagraph (Just (styleRefName ref)) (headInlines <> is <> qedInlines)
            Heading l attrs is ->
              let num = Map.lookup sp (bookHeadings book) >>= hiNumberText
                  -- the number is at the heading (golem-cli ADR 0008)
                  title = bookNumberedTitle book (Just l) lang sp (if haNoNumber attrs then Nothing else num) is
                  recto = maybe False hsRectoBreak (Map.lookup l (stHeadings style))
                  rules = maybe (Nothing, Nothing) (\h -> (hsRuleBefore h, hsRuleAfter h)) (Map.lookup l (stHeadings style))
               in (n, [(unit (UHeading l (T.concat (map inlineText is)) recto) lbl title ((\(role, size) -> withFeatures (headingParaStyle style l) (styleLook style Nothing role size)) (headingFace lang style geom l)) (SourceHeading l)) {uRules = rules, uParaStyle = headingParaName style l}])
            BulletList items -> list style ctx n (map (Nothing,) items)
            OrderedList items -> list style ctx n (zip (map Just (itemNumbers items)) items)
            DefList gs ->
              let group k (j, g) = (\us -> inFrame (frame j FDefItem) ([plainUnit (UTerm noIndent) Nothing t | t <- dgTerms g] <> inFrame (frame 0 FDefBody) us)) <$> blocksOf k (dgDefs g)
                  blocksOf k ds = let (k', dss) = mapAccumL (blocks style ctx False) k ds in (k', concat dss)
                  (n', uss) = mapAccumL group (n + 1) (zip [0 ..] gs)
               in (n', inFrame (frame n FDefList) (concat uss))
            TableBlock t -> (n, [plainUnit (UTable t) lbl []])
            -- always in the paragraph style code (golem-driver ADR 0017)
            CodeBlock code -> (n, [unit (UCode 0 code) lbl [] (codeLook style geom) (paraSizeSource style (Just "code"))])
            FigureBlock fig -> (n, [plainUnit (UFigure fig) lbl []])
            HideBlock w h -> (n, [plainUnit (UHide w h) Nothing []])
            HidePage {} -> (n, [])
            -- a picture drawn with characters is a figure before the units are made (root ADR 0602)
            TextArtBlock _ -> (n, [])
            -- S1 has dropped the index marks and channel items of the title (docs/adr/0145)
            -- each entry a paragraph of the style toc-<l> of its level (docs/adr/0264); its reserve is filled by flowUnits
            ChannelOutput (TocOutput depth) ->
              let entries = [e | e <- bookToc book, teLevel e <= depth]
                  styleOf' e = Just (tocStyleName (teLevel e))
                  -- an entry a link to its heading, its lines from the first box to the page number (docs/adr/0267)
                  entryUnit e =
                    let st = styleOf' e
                        (face, ind) = paraLook style geom st
                     in (unit (UTocEntry (teLevel e) (teSpan e) ind 0) Nothing (bookNumberedTitle book (Just (teLevel e)) lang (teSpan e) (teNumber e) (teTitle e)) face {lkLink = Just (LinkTo (DestHeading (teSpan e)))} SourceGrid) {uParaStyle = st, uRules = paraRules style st}
                  spaceOf key dimKey st = paragraphSpace style st key dimKey
                  gapUnit g = [Unit (UGap g) Nothing [] sp (bodyLook style fs) style ctx Nothing Nothing (Nothing, Nothing) Nothing SourceGrid [] 0 Nothing Nothing Nothing 0 Nothing IntMap.empty Nothing | g > 0]
                  -- the spaces before the first entry, between the entries and after the last (docs/adr/0264)
                  between a b
                    | styleOf' a == styleOf' b = spaceOf psSpaceBetween psSpaceBetweenDim (styleOf' b)
                    | otherwise = max (spaceOf psSpaceAfter psSpaceAfterDim (styleOf' a)) (spaceOf psSpaceBefore psSpaceBeforeDim (styleOf' b))
                  tocUnits = \case
                    [] -> []
                    es@(e0 : _) ->
                      gapUnit (spaceOf psSpaceBefore psSpaceBeforeDim (styleOf' e0))
                        <> [entryUnit e0]
                        <> concat [gapUnit (between a b) <> [entryUnit b] | (a, b) <- zip es (drop 1 es)]
                        <> concat [gapUnit (spaceOf psSpaceAfter psSpaceAfterDim (styleOf' l)) | l : _ <- [reverse es]]
               in (n + 1, inFrame (frame n FToc) (tocUnits entries))
            {- a heading a paragraph of the kind of the entries kept with the first of them,
            a grid line before every heading but the first (docs/adr/0265) -}
            ChannelOutput IndexOutput ->
              let lineUnits kind seen = \case
                    IndexHeadingLine is -> (seen + 1, [plainUnit (UGap (pgLinePitch geom)) Nothing [] | seen > (0 :: Int)] <> [plainUnit kind Nothing is, plainUnit (UKeepNext 1) Nothing []])
                    IndexEntryLine is -> (seen, [plainUnit kind Nothing is])
                  ls = indexLines (pgVertical geom) (indexSectionHeadings style) pageOf (indexAt book sp)
                  entries kind = inFrame (frame n FIndex) (concat (snd (mapAccumL (lineUnits kind) 0 ls)))
               in case indexSet of
                    Nothing -> (n + 1, entries (UPara noIndent))
                    -- the index in its own columns (docs/adr ADR 0025)
                    Just set -> (n + 1, [plainUnit (UColumns (Just set)) Nothing []] <> entries (UIndexEntry (csMeasure set)) <> [plainUnit (UColumns Nothing) Nothing []])
            -- each entry of a channel of a plugin a paragraph of its style (golem-doc ADR 0007)
            ChannelOutput (CustomOutput name st) ->
              let (face, ind) = paraLook style geom st
                  locators = maybe False channelLocators (Map.lookup name (bookChannelDecls book))
               in (n + 1, inFrame (frame n FChannel) [(unit (UPara (if null ctx then ind else noIndent)) Nothing is face (paraSizeSource style st)) {uParaStyle = st} | is <- channelLines (pgVertical geom) pageOf locators (channelAt book sp)])
            ChannelOutput BibliographyOutput ->
              let at = Just (spanFile sp, sp)
                  hanging = case bookBibliographyHangingIndent book of
                    Nothing -> 0
                    Just (BibliographyIndentSp amount) -> Sp amount
                    Just (BibliographyIndentZw ratio) -> L.zwToSp (pgFontSize geom) ratio
                  indent = noIndent {inStart = hanging, inFirst = -hanging}
               in (n + 1, inFrame (frame n FBibliography) [plainUnit (UPara indent) Nothing is | is <- bibliographyLinesWithLabels (bibliographyLabelFor book at) (bibliographyEntriesFor book at bib) (bibliographyAt book sp)])
            ForcedBreak k -> (n, [plainUnit (UBreak k) Nothing []])
            PageControl (NoBreakLines 0) -> (n, [])
            PageControl c -> (n, [plainUnit (UPageControl c) Nothing []])
            BlankLines k -> (n, [plainUnit (UBlank k) Nothing []])
            Separator name ->
              case Map.lookup (sp, name) (bookSeparators book) of
                Just appearance ->
                  let content = case appearance of
                        SeparatorTextAppearance _ _ _ t Nothing -> [CharStyle sp "no-break" [Text sp t]]
                        SeparatorTextAppearance _ _ _ t (Just characterName) -> [CharStyle sp "no-break" [CharStyle sp characterName [Text sp t]]]
                        SeparatorRuleAppearance {} -> [Text sp "\x200B"]
                   in (n, [plainUnit (USeparator appearance) Nothing content])
                Nothing -> (n, [])
            -- left out by withoutFrames; set in their frames (root ADR 0438)
            FrameBlock {} -> (n, [])
            {- the paragraphs of a quote set as paragraphs, in the paragraph
            style quote when the style defines it (root ADR 0696) -}
            QuoteBlock bs ->
              let quoteStyle b' = case blockBody b' of
                    Paragraph Nothing is | isJust (paraStyle style (Just "quote")) -> b' {blockBody = Paragraph (Just "quote") is}
                    _ -> b'
                  (n', us) = blocks style ctx True (n + 1) (map quoteStyle bs)
               in (n', inFrame (frame n FQuote) us)
            PathBlock {} -> (n, [])
            -- the lines of the master frame of the pages after it, when a page of the book may have one (root ADR 0530)
            MasterBlock name -> (n, [plainUnit (UMaster k) Nothing [] | Just linesOf <- [masterLinesOf], let k = linesOf (spanFile sp) (Just name)])
            MathBlock m -> (n, mathUnits sp lbl m)
    {- the items of the list numbered n: their units are inside it, the first
    unit of an item that starts with a paragraph carries the marker -}
    list style ctx n items =
      let ctx' = ctx <> [n]
          marker = listMarker style (pgVertical geom) (length ctx')
          item k (j, (num, it)) =
            let (k', us) = blocks style ctx' True k (itemBlocks it)
             in (k', inFrame (frame j FItem) (if startsWithParagraph it then markFirst (lsMarkerStyle (stLists style)) (marker num) us else us))
          (n', uss) = mapAccumL item (n + 1) (zip [0 ..] items)
          numbered = any (isJust . fst) items
       in (n', inFrame (frame n (FList numbered)) (concat uss))
    startsWithMath = \case
      DisplayMath {} : _ -> True
      _ -> False
    startsWithParagraph it = case itemBlocks it of
      (Block _ _ _ (Paragraph {}) : _) -> True
      _ -> False
    -- the marker is at the block of its paragraph (golem-cli ADR 0008)
    markFirst name m = \case
      (u : rest) ->
        let sp = uSpan u
            xs = map (atSpan sp) m
         in u {uMarker = Just (maybe xs (\n -> [CharStyle sp n xs]) name)} : rest
      [] -> []
    atSpan s = \case
      Text _ t -> Text s t
      Number _ k st -> Number s k st
      Tcy _ t -> Tcy s t
      Warichu _ t -> Warichu s t
      Upright _ t -> Upright s t
      x -> x
    splitBreaks is = case break isBreak is of
      (l, []) -> [l]
      (l, _ : rest) -> l : splitBreaks rest
    isBreak = \case
      LineBreak _ -> True
      _ -> False

{- | The units of a block with a language (docs/adr ADR 0187): the
characters of each unit in it, unless the unit is of a block inside of a
language of its own; the /Lang on the element of the block, the frame it
makes (a list, a paragraph that keeps its lines, a list of a channel) or
else its unit.
-}
withBlockLang :: Maybe Text -> [Unit] -> [Unit]
withBlockLang lang us = case lang of
  Nothing -> us
  Just l ->
    let looked = [u {uLook = (uLook u) {lkLang = lkLang (uLook u) <|> Just l}} | u <- us]
        made = case [f | u <- us, f@(Frame _ k _) : _ <- [uFrames u], outer k] of
          f : _ -> Just f
          [] -> Nothing
        outer = \case
          FList _ -> True
          FDefList -> True
          FToc -> True
          FIndex -> True
          FChannel -> True
          FBibliography -> True
          FPara -> True
          FQuote -> True
          _ -> False
     in case made of
          Just f@(Frame j k _) -> [case uFrames u of g : rest | g == f -> u {uFrames = Frame j k (Just l) : rest}; _ -> u | u <- looked]
          Nothing -> [u {uLang = Just l} | u <- looked]

{- | The marker width M of each list, by its number (golem-driver ADR 0013):
the widest marker w of the list and the gap G, rounded up to whole
characters of the type area's size @fs@. G is @gap@ (zw of the
paragraph's size), or 0 after punctuation with its own space and fs / 2
otherwise. A list without a marker has no width.
-}
listWidths :: (Unit -> ComposeEnv) -> Sp -> Maybe Dim -> [Unit] -> Map Int Sp
listWidths envOf fs gap units =
  Map.fromListWith
    max
    [ (lid, roundUp (markerWidth (envOf u) m + g))
    | u <- units,
      Just m <- [uMarker u],
      let g = case gap of
            Just d -> dimToSp (lkSize (uLook u)) d
            Nothing
              | endsWithSpacedPunctuation (T.concat (map inlineText m)) -> 0
              | otherwise -> Sp (unSp fs `div` 2),
      lid <- take 1 (reverse (uLists u))
    ]
  where
    roundUp x = Sp (unSp (x + fs - 1) `div` unSp fs) * fs

-- | w: the width of the boxes of a marker.
markerWidth :: ComposeEnv -> [Inline] -> Sp
markerWidth env m = sum [w | Box w _ <- fst (composeInlines env m)]

flowEnv :: PdfInput -> PageGeometry -> LoadedFonts -> Assumed -> FlowEnv
flowEnv inp geom fonts assumed = fe
  where
    style = piStyle inp
    fs = pgFontSize geom
    body = lookEnv fe (bodyLook style fs)
    fe =
      FlowEnv
        { feInput = inp,
          feGeom = geom,
          feFonts = fonts,
          feAssumed = assumed,
          feParams = kpParams style geom,
          feMeasure = columnMeasure geom,
          feNotesAtEnd = stNotesPlacement style == PlaceChapterEnd,
          feBodyEnv = body,
          feTocReserve = fst (tocMetrics body) + 2 * fs,
          feSourceAt = sourceAt (Map.map (TE.encodeUtf8 . sfText) (projectSources (piProject inp))),
          feMarkReserve = if stNotesNumbering style == NumberPerPage then Just (noteCounts (piBook inp)) else Nothing,
          feDocumentIndex = 0
        }

{- | The units of the body in order, numbered from 0, and the marker width
M of each list; a unit in lists is indented by them (golem-driver ADR 0013).
-}
flowUnits :: FlowEnv -> ([(Int, Unit)], Map Int Sp)
flowUnits fe = ([(i, (withFit (withBox (withReserve (withDrop (withListIndent u))))) {uIndex = i}) | (i, u) <- zip [0 :: Int ..] (withColumnSets style geom rawUnits)], widths)
  where
    -- Split off the initial grapheme without losing its inline wrappers.
    withDrop u = case (uKind u, unitDropLines u, splitInitialText (uInlines u)) of
      (UPara ind, Just _, Just (capText, rest)) -> u {uKind = UPara ind {inFirst = 0, inHoldsOpening = False}, uInlines = capText <> rest}
      _ -> u
    {- a paragraph fitted to its fit-characters is one line, ragged, put by
    its align (root ADR 0466); one that is not fitted keeps its align -}
    withFit u = case uKind u of
      UPara ind | isJust (unitFitted fe u) -> u {uKind = UPara ind {inAlign = fitAlign (inAlign ind)}}
      _ -> u
    {- the box of a paragraph at the top of the document (docs/adr/0271): its
    lines the padding inside the box, which is from the indent to the end indent -}
    withBox u = case (uKind u, paraStyle (uStyle u) owner) of
      (UPara ind, Just d)
        | topParagraph u,
          owner /= Just "code",
          hasBox d ->
            let -- a formula is inside the box of its paragraph, from the indent to the end indent of the text (root ADR 0783)
                (s, e, size) = case uPart u of
                  Just _ | (face, whole) <- paraLook (uStyle u) geom owner -> (inStart whole, inEnd whole, lkSize face)
                  Nothing -> (inStart ind, inEnd ind, lkSize (uLook u))
                ub = unitBoxOf size d s e
                (s', e') = boxLineRange s e (ubPadding ub)
             in u {uKind = UPara ind {inStart = s', inEnd = e'}, uBox = Just ub}
      _ -> u
      where
        owner = ownerStyle u
    -- R = W + 2fs of the entries of the table of contents, of the depth of @toc, in the style of its document (docs/adr/0264)
    tocDepth = fromMaybe 6 (bookTocDepth (piBook inp))
    reserves = Map.fromList [(spanFile (uSpan u), tocReserveWidth fe (uStyle u) tocDepth + 2 * pgFontSize geom) | u <- rawUnits, UTocEntry {} <- [uKind u]]
    withReserve u = case uKind u of
      UTocEntry l hs ind _ -> u {uKind = UTocEntry l hs ind (Map.findWithDefault 0 (spanFile (uSpan u)) reserves)}
      _ -> u
    inp = feInput fe
    geom = feGeom fe
    style = piStyle inp
    -- a mark without an assumed page yet stands at page 1 in the first round
    markPage sp = Map.lookup sp (asMarks (feAssumed fe)) <|> (if Map.null (asMarks (feAssumed fe)) || isJust (piScope inp) then Just (asUnplaced (feAssumed fe)) else Nothing)
    -- the lines of the master frames, when a page of the book may have one (root ADR 0530)
    masterLines = if usesMasterFrames inp then Just (\fid selected -> masterFrameLines inp geom (bodyFrameOf inp (fid, selected))) else Nothing
    rawUnits = unitsOf (bookLanguage inp) (piBook inp) geom (indexColumnSetAny style geom) (docStyle inp) markPage (piBibliography inp) (Map.union firstInScope (Map.map secStart (bookSections inp))) masterLines
    -- a sheet laid out alone opens on a page of the side it has in the book, whatever its number (root ADR 0830)
    firstInScope = Map.fromList [(i, Just (toInteger (plIndex (scFirstPage scope)))) | Just scope <- [piScope inp], Just (i, _) <- [Set.minView (scDocuments scope)]]
    widths = listWidths (unitEnv fe) (pgFontSize geom) (lsGap (stLists style)) rawUnits
    withListIndent u
      | null (uLists u) = u
      | otherwise = case uKind u of
          UPara _ -> u {uKind = UPara (Indent (listsOuter widths u) (if isJust (uMarker u) then negate (listInner widths u) else 0) 0 ParaLeftJustified False)}
          UTerm _ -> u {uKind = UTerm (Indent (listsOuter widths u) 0 0 ParaLeftJustified False)}
          UCode _ code -> u {uKind = UCode (listsOuter widths u) code}
          _ -> u

{- | The units in the sets of columns of @@columns (root ADR 0717). A
@@columns to a set equal to the one the units before it are in, or to a
set [column-sets] does not have, is dropped; another one starts its set,
on the same page when the set before it has one column. The index of
[index] columns as many as those of its set is set in that set, its
entries paragraphs of its measure; otherwise in its own columns, after
which the set before it goes on. A unit of a set other than that of the
page carries it. The spaces between the block before a switch from a set of
one column and the block after it go before the switch (root ADR 0819).
-}
withColumnSets :: Style -> PageGeometry -> [Unit] -> [Unit]
withColumnSets style geom = go page
  where
    page = pageColumnSet style geom
    tagged cur u = u {uColumnSet = if cur == page then Nothing else Just cur}
    same a b = (csColumns a, csMeasure a, csGap a) == (csColumns b, csMeasure b, csGap b)
    endOfIndex u = case uKind u of
      UColumns Nothing -> True
      _ -> False
    go _ [] = []
    go cur (u : us) = case uKind u of
      UPageControl (ColumnSwitch name) -> case namedColumnSet style geom name of
        Just set
          | not (same cur set) ->
              let (spaces, rest) = if csColumns cur == 1 then beforeSwitch set us else ([], us)
               in map (tagged cur) spaces <> (u {uKind = USetColumns (csColumns cur == 1) set} : go set rest)
        _ -> go cur us
      UColumns (Just set)
        | csColumns set == csColumns cur ->
            let (entries, rest) = break endOfIndex us
                asParagraph e = case uKind e of
                  UIndexEntry _ -> tagged cur e {uKind = UPara noIndent}
                  _ -> tagged cur e
             in map asParagraph entries <> go cur (drop 1 rest)
        | otherwise ->
            let (entries, rest) = break endOfIndex us
             in u : entries <> take 1 rest <> go cur (drop 1 rest)
      _ -> tagged cur u : go cur us
    {- the spaces between a switch from a set of one column and the block
    after it, which go before the switch, and the other units (root ADR
    0819); none past a break of the page, nor without a block -}
    beforeSwitch set us = fromMaybe ([], us) (spacesUpTo set [] [] us)
    spacesUpTo _ _ _ [] = Nothing
    spacesUpTo set spaces others allUnits@(u : us) = case uKind u of
      UGap _ -> spacesUpTo set (u : spaces) others us
      UBlank _ -> spacesUpTo set (u : spaces) others us
      UPageControl (ColumnSwitch name) -> spacesUpTo (fromMaybe set (namedColumnSet style geom name)) spaces (u : others) us
      UPageControl _ -> spacesUpTo set spaces (u : others) us
      UHeldNeedLines {} -> spacesUpTo set spaces (u : others) us
      UMaster _ -> spacesUpTo set spaces (u : others) us
      -- a break of the column is one of the page in a set of one column
      UBreak BreakColumn | csColumns set > 1 -> spacesUpTo set spaces (u : others) us
      _ -> Just (reverse spaces, reverse others <> allUnits)

{- | The box of the keys of a box of a paragraph style (docs/adr/0271)
or a heading (root ADR 0720) at a size, from the indent to the end indent:
the padding 0.5zw and the width of the border 0.25pt unless written, zw
at the size.
-}
unitBoxOf :: Sp -> ParaStyleDef -> Sp -> Sp -> UnitBox
unitBoxOf size d s e =
  let pad = dimToSp size (fromMaybe (Zw (1 % 2)) (psPadding d))
      w = dimToSp size (fromMaybe (Abs 16384) (psBorderWidth d))
      sides = [x | x <- [minBound .. maxBound], x `elem` fromMaybe [minBound .. maxBound] (psBorderSides d)]
   in UnitBox (join (psBackground d)) pad (join (psBorder d)) w (borderStyleAt w (fromMaybe RuleSolid (psBorderStyle d))) sides (maybe 0 (dimToSp size) (psBorderRadius d)) s e

{- | G07144 of a book as its layout gives it (root ADR 0466), without the
pages: for golem check, which does not lay out the book. The input is
that of the layout, the code styles in it ('codeInput'). With G07147 and
G07146 (root ADR 0491).
-}
fitCharacterWarnings :: PdfInput -> PageGeometry -> LoadedFonts -> [Diagnostic]
fitCharacterWarnings inp geom fonts =
  let -- the pictures in the lines, for their widths (root ADR 0786)
      drawn = either (const Map.empty) (bookLinePictures . fst) (tikzBook inp geom fonts (piBook inp))
      fe = flowEnv inp {piBook = (piBook inp) {bookLinePictures = drawn}} geom fonts emptyAssumed
      units = fst (flowUnits fe)
   in fitWarnings fe units <> fillDistributeWarnings fe units <> mathLayoutDiagnostics fe units

{- | The grid lines a set line takes, and how far its baseline moves from
that of its first one: more than one when a formula or a picture of TikZ
in it is taller than the line pitch (root ADR 0640, root ADR 0786). It, with the text beside it, is
in the middle of the lines it takes.
-}
mathLineRoom :: FlowEnv -> Unit -> Line -> (Int, Sp)
mathLineRoom fe u l
  | all ((<= pitch) . uncurry (+)) formulas || count == 1 = (1, 0)
  | otherwise = (count, room + above - baseline)
  where
    geom = feGeom fe
    pitch = pgLinePitch geom
    -- the reach of each formula over and under the baseline
    formulas =
      [ (L.zwToSp size h, L.zwToSp size d)
      | Box _ c <- lineItems l,
        let size = lkSize (bcLook c),
        Just mb <- [bcMath c],
        (h, d) <- case mb of
          MathBoxPicture _ _ h d -> [(h, d)]
          _ -> [(h, d) | Just mf <- [mathFontOf (feFonts fe) (lkFace (bcLook c))], let (_, h, d) = mathMetricsEm (inlineMathBoxOf mf mb)]
      ]
    texts = or [not (T.null (bcText c)) | Box _ c <- lineItems l, isNothing (bcMath c)]
    free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle (feInput fe)) >>= pageGrid)
    -- the em box of the line, whose middle is that of its pitch
    face = if free then lkSize (uLook u) else pgFontSize geom
    -- the baseline of math from the start of the pitch ('inlineMathAt' sets it 0.3 em past the middle of a vertical line)
    baseline
      | pgVertical geom = L.Sp (L.unSp pitch `div` 2) + L.zwToSp (lkSize (uLook u)) (3 / 10)
      | otherwise = faceStart + L.zwToSp face baselineRatio
    faceStart = L.Sp ((L.unSp pitch - L.unSp face) `div` 2)
    above = maximum ([baseline - faceStart | texts] <> map fst formulas)
    below = maximum ([faceStart + face - baseline | texts] <> map snd formulas)
    extent = above + below
    count = max 1 (fromInteger ((L.unSp extent + L.unSp pitch - 1) `div` L.unSp pitch)) :: Int
    room = L.Sp ((fromIntegral count * L.unSp pitch - L.unSp extent) `div` 2)

{- | Diagnostics for math overflow (G08802) and math taller than the line
pitch (G08803) (root ADR 0640), and for pictures of TikZ in the lines that
are wider than the line (G08802, root ADR 0786).
-}
mathLayoutDiagnostics :: FlowEnv -> [(Int, Unit)] -> [Diagnostic]
mathLayoutDiagnostics fe = concatMap perUnit
  where
    pitch = pgLinePitch (feGeom fe)
    perUnit (i, u) = formulas (i, u) <> concatMap (wide (feMeasure (forUnit fe u)) (lkSize (uLook u))) (uInlines u)
    wide :: Sp -> Sp -> Inline -> [Diagnostic]
    wide measure size = \case
      TikzInline sp _ body opts
        | (w, _, _) <- linePictureSize (piBook (feInput fe)) (pictureKey body opts),
          L.zwToSp size w > measure ->
            [diagnostic "G08802" Warning sp "図が版面の幅または段落の行幅を超えています"]
      Kenten _ _ xs -> inside xs
      Color _ _ xs -> inside xs
      CharStyle _ _ xs -> inside xs
      OpenTypeFeatures _ _ _ xs -> inside xs
      FontAxes _ _ _ xs -> inside xs
      FontFallback _ _ xs -> inside xs
      Outlined _ xs -> inside xs
      Link _ _ xs -> inside xs
      Lang _ _ xs -> inside xs
      Resolved _ _ _ xs -> inside xs
      Distribute _ _ xs -> inside xs
      Boxed _ _ xs -> inside xs
      _ -> []
      where
        inside = concatMap (wide measure size)
    formulas (_, u) = case mathFontOf (feFonts fe) (lkFace (uLook u)) of
      Nothing -> []
      Just mf ->
        let measure = feMeasure (forUnit fe u)
            size = lkSize (uLook u)
            boxes = uMathBoxes u
         in concatMap (perInline mf measure size boxes) (uInlines u)
    perInline mf measure size boxes = \case
      MathInline sp src expr -> case decodeMathSlot src >>= (`IntMap.lookup` boxes) of
        Just mb@MathBoxDisplay {} ->
          [ diagnostic "G08802" Warning sp "数式が版面の幅または段落の行幅を超えています"
          | L.zwToSp size (bW (inlineMathBoxOf mf mb)) > measure
          ]
            <> [tallMath sp | tooTall mf size mb]
        -- the phantom and the number of a row of a display formula
        Just _ -> []
        Nothing ->
          let pieces = inlineMathPieces mf expr
              over =
                [ diagnostic "G08802" Warning sp "数式が版面の幅または段落の行幅を超えています"
                | any (\(_, w, _, _) -> L.zwToSp size w > measure) pieces
                ]
              tall =
                [ tallMath sp
                | any (\(mb, _, _, _) -> tooTall mf size mb) pieces
                ]
           in over <> tall
      _ -> []
    tooTall mf size mb = let (_, h, d) = mathMetricsEm (inlineMathBoxOf mf mb) in L.zwToSp size (h + d) > pitch
    tallMath sp = notice "G08803" sp "数式の高さまたは深さが行送りを超えています"

-- | The label of a unit, on its first line.
unitLabel :: Unit -> [Text]
unitLabel u = maybe [] (T.splitOn "\x1f") (uLabel u)

-- | How far the ruby and kenten of a line reach toward the line before (golem-driver ADR 0033).
lineReach :: FlowEnv -> Line -> Sp
lineReach fe = lineOverhang (pgVertical (feGeom fe)) (pgFontSize (feGeom fe)) (emBoxCentralOf (feFonts fe))

{- | The lines of a paragraph-like unit numbered from an id, with the notes,
sidenotes and index marks of each line; indentOf k is the indent of line k.
-}
numberedLines :: FlowEnv -> Int -> Unit -> Composed -> (Int -> Sp) -> ([LineBox], Map Int SetLine)
numberedLines fe nextId u c indentOf =
  let ls = cLines c
      ids = [nextId .. nextId + length ls - 1]
      size = lkSize (uLook u)
      -- notes belong to the line containing their anchor
      lineOfItem index
        | cReflowed c = min (max 0 (length ls - 1)) (length (takeWhile (< index) (cBreakPositions c)))
        | otherwise = lineIndexOfItems (cItems c) ls index
      noteLines = Map.fromListWith (flip (<>)) [(lineOfItem (i + cShift c), [(k, nls)]) | ((i, _, _, _), (k, nls)) <- zip (noteAnchors (cAnchors c)) (cNotes c), not (cReflowed c) || i + cShift c >= cItemStart c]
      sidenoteLinesOf = Map.fromListWith (flip (<>)) [(lineOfItem i, [(sp, sls)]) | (i, sp, sls) <- cSidenotes c, not (cReflowed c) || i >= cItemStart c]
      marksOf = Map.fromListWith (flip (<>)) [(lineOfItem i, [sp]) | (i, sp) <- cMarks c, not (cReflowed c) || i >= cItemStart c]
      boxes = [LineBox lid [NoteBody key (length nls) | (key, nls) <- Map.findWithDefault [] k noteLines] (if k == 0 && cItemStart c == 0 then unitLabel u else []) (Map.findWithDefault [] k marksOf) (lineReach fe l) | (k, (lid, l)) <- zip [0 ..] (zip ids ls)]
      -- a line not justified moves by its alignment (docs/adr/0189)
      shiftOf k = A.lineShift (unitAlign u) (k == length ls - 1)
      -- The initial stays at the paragraph edge even when its body is aligned.
      capAtEdge k l
        | k == 0,
          cItemStart c == 0,
          cDropPrefix c > 0 =
            let (cap, rest) = splitAt (cDropPrefix c) (lineItems l)
             in l {lineItems = [case item of { Box w box -> Box w box {bcPadStart = bcPadStart box - shiftOf k l}; _ -> item } | item <- cap] <> rest}
        | otherwise = l
      set = Map.fromList [(lid, SetLine (capAtEdge k l) size (maybe (indentOf k + dropInsetAt (cDropInset c) k + dropCorrectionAt (cDropCorrections c) k) (!! k) (cActualIndents c) + shiftOf k l) (Map.findWithDefault [] k noteLines) (Map.findWithDefault [] k sidenoteLinesOf) (unitSpine u) 0) | (k, (lid, l)) <- zip [0 ..] (zip ids ls)]
   in (boxes, set)

{- | A rule of a paragraph or heading for pagination (golem-driver ADR
0027): the spaces at the size of the grid, the inner space next to the
paragraph, and the room out of the column when it may go out.
-}
ruleSide :: PageGeometry -> Bool -> RuleSpec -> RuleSide
ruleSide geom before spec =
  let sp = maybe 0 (dimToSp (pgFontSize geom))
      (inner, outer)
        | before = (sp (rsSpaceAfter spec), sp (rsSpaceBefore spec))
        | otherwise = (sp (rsSpaceBefore spec), sp (rsSpaceAfter spec))
   in RuleSide inner outer (rsWeight spec) (isJust (rsSpaceBefore spec) || isJust (rsSpaceAfter spec)) (if rsKeepInColumn spec then Nothing else Just (marginAcross geom before))

{- | A grid line of space after a code block with a background, a band or a
border whose next line reaches it with ruby or kenten (golem-driver ADR
0033); the code blocks of the flow are those of the units, in order.
-}
spaceAfterCode :: Sp -> Sp -> [CodeInfo] -> [FlowAt Sp] -> [FlowAt Sp]
spaceAfterCode pitch fs infos = \case
  f@FCode {} : remaining -> case infos of
    ci : more -> f : [FSpace pitch | painted ci, reaches ci remaining] <> spaceAfterCode pitch fs more remaining
    [] -> f : spaceAfterCode pitch fs [] remaining
  f : remaining -> f : spaceAfterCode pitch fs infos remaining
  [] -> []
  where
    painted ci = isJust (ciBackground ci) || not (null (ciBands ci)) || isJust (ciBorder ci)
    reaches ci remaining = case remaining of
      next : _ | Just l <- firstLineOf next -> reachesBackground pitch fs (maybe 0 snd (ciBorder ci)) (lbOverhang l)
      _ -> False
    firstLineOf = \case
      FBoxed {fbBody = f : _} -> firstLineOf f
      FRuled {frBody = RuledLines _ (l : _)} -> Just l
      FRuled {frBody = RuledHeading _ _ (l : _)} -> Just l
      FParagraph _ (l : _) -> Just l
      FStanza _ vs | l : _ <- concat vs -> Just l
      FHeading {fhLines = l : _} -> Just l
      FDefTerm (l : _) -> Just l
      FTable {ftSpaceBefore = 0, ftHeader = l : _} -> Just l
      _ -> Nothing

-- | Numbers the lines of the next unit in document order.
numberUnit :: FlowEnv -> ComposedUnits -> Numbered -> (Int, Unit) -> Numbered
numberUnit fe cu nb (i, u) = case uKind u of
  UTable t -> maybe nb (\r -> numberTable fe u t r nb) (Map.lookup i (cuTables cu))
  _ -> headingAndTocLines (pgFontSize (feGeom fe)) cu (nuNext nb) i u (numberOther fe cu nb (i, u))

-- | Numbers the lines of a table, or adds its errors (G07108, G07041, G07042, G07114, G07115, G07116, G07163).
numberTable :: FlowEnv -> Unit -> Table -> Either TableRefusal (SetTable, [[[([(NoteId, [Line])], [(SrcSpan, [PartLine])], [SrcSpan])]]]) -> Numbered -> Numbered
numberTable fe u tbl r nb = case r of
  Left (TooManyCells n) ->
    nb {nuErrors = nuErrors nb <> [diagnostic "G07108" Error (uSpan u) ("表のセルが多すぎて PDF に組めません（" <> T.pack (show n) <> " 個、上限は " <> T.pack (show maxTableCells) <> " 個）")]}
  Left (LayoutRefused errs) -> nb {nuErrors = nuErrors nb <> map layoutError errs}
  Right (t, atts)
    | not (null tall && null captionTall) ->
        nb
          { nuErrors =
              nuErrors nb
                <> [diagnostic "G07042" Error (uSpan u) ("表の " <> T.pack (show (row + rowsBefore)) <> " 行目が見出しの行とともに一ページに収まりません") | row <- tall]
                <> captionTall
          }
    | otherwise ->
        let cap = tableCaptionOf fe u tbl
            capIds = if below then [rowsEnd .. rowsEnd + capN - 1] else [nextId .. nextId + capN - 1]
            rowsStart = if below then nextId else nextId + capN
            rowsEnd = rowsStart + sum heights
            starts = scanl (+) rowsStart heights
            {- the lines of every cell on the grid lines of the table, from the
            first line of its row; a region over rows runs into the rows below
            (root ADR 0636): the row and the cell, the line, its shift and what
            is attached to it -}
            placed =
              Map.fromListWith
                (flip (<>))
                [ (start + gridOf j, [(ri, ci, j, l, sh, a)])
                | (ri, start, cells, catts) <- zip4 [0 :: Int ..] starts (stHeader t : stRows t) atts,
                  (ci, c, cellAtts) <- zip3 [0 :: Int ..] cells (catts <> repeat []),
                  (j, (l, sh), a) <- zip3 [0 :: Int ..] (zip (scLines c) (scShifts c)) (cellAtts <> repeat ([], [], []))
                ]
            -- the cells' lines in the order of the cells, what is attached in the order of the lines
            cellOrder lid = sortOn (\(ri, ci, j, _, _, _) -> (ri, ci, j)) (Map.findWithDefault [] lid placed)
            lineOrder lid = sortOn (\(ri, ci, j, _, _, _) -> (j, ri, ci)) (Map.findWithDefault [] lid placed)
            rowsOut =
              [ ( [ LineBox lid [NoteBody key (length nls) | (key, nls) <- ns] (if lid == nextId then unitLabel u else []) ms (maximum (0 : [lineReach fe l | (_, _, _, l, _, _) <- cellOrder lid]))
                  | lid <- ids,
                    let ns = concat [x | (_, _, _, _, _, (x, _, _)) <- lineOrder lid]
                        ms = concat [x | (_, _, _, _, _, (_, _, x)) <- lineOrder lid]
                  ],
                  Map.fromList [(lid, SetLine emptyLine fs 0 (concat [x | (_, _, _, _, _, (x, _, _)) <- lineOrder lid]) (concat [x | (_, _, _, _, _, (_, x, _)) <- lineOrder lid]) Nothing 0) | lid <- ids],
                  Map.fromList [(lid, [(if sized then 0 else fromIntegral j * cellPitch - fromIntegral (gridOf j) * pitch, SetLine l ts (scOffset c + sh) [] [] Nothing 0) | (ri, ci, j, l, sh, _) <- cellOrder lid, Just c <- [cellAt ri ci]]) | lid <- ids]
                )
              | (start, h) <- zip starts heights,
                let ids = [start .. start + h - 1]
              ]
            cellAt ri ci = case drop ri (stHeader t : stRows t) of
              (cs : _) -> listToMaybe (drop ci cs)
              [] -> Nothing
            -- the rows of a region over rows stay together (root ADR 0636)
            (headerBoxes, rowBoxes) = case [bs | (bs, _, _) <- rowsOut] of
              (hb : rbs) -> (hb, map concat (groupInto groups rbs))
              [] -> ([], [])
            -- the grid lines of the caption, with its index marks on the first; the label on the first line of the table
            captionBoxes = [LineBox lid [NoteBody key (length body) | k == (0 :: Int), (key, body) <- captionFootnotes cap] (if lid == nextId then unitLabel u else []) (if k == (0 :: Int) then ccMarks cap else []) 0 | (k, lid) <- zip [0 ..] capIds]
            {- a grid line of space before and after a table; none
            after a heading, one between two tables (golem-driver ADR 0031) -}
            spaceBefore :: Int
            spaceBefore = case reverse (nuFlow nb) of
              (FHeading {} : _) -> 0
              (FRuled {frBody = RuledHeading {}} : _) -> 0
              (FSpace _ : FTable {} : _) -> 0
              _ -> 1
         in nb
              { nuNext = nextId + capN + sum heights,
                nuFlow = nuFlow nb <> [FTable rowsStart (fromIntegral spaceBefore * pitch) headerBoxes rowBoxes captionBoxes below, FSpace pitch],
                nuLines = Map.unions (nuLines nb : Map.fromList [(lid, SetLine emptyLine fs 0 (if lid == nextId then captionFootnotes cap else []) [] Nothing 0) | lid <- capIds] : [m | (_, m, _) <- rowsOut]),
                nuTableLines = Map.unions (nuTableLines nb : [m | (_, _, m) <- rowsOut]),
                nuTables = Map.insert rowsStart (TableGeometry (stWidth t) 0 0 (sum heights) rules (zip (map (+ shift) (scanl (\p w -> p + w + ts) 0 (stWidths t))) (stWidths t)) ts rowEnds hiddenDowns hiddenAcross) (nuTables nb),
                nuTableCaptions = Map.union (Map.fromList [(c0, cap) | c0 <- take 1 capIds]) (nuTableCaptions nb)
              }
    where
      -- the grid lines of a row of m lines: the least that hold them, as a caption (docs/adr/0262)
      gridLines m = if sized then max 1 m else hbSpan (headingBlock fs pitch ts m 1)
      -- the grid line of the j-th line of a cell: its own at the size of the grid, else where it starts
      gridOf j = if sized then j else min (gridLines j - 1) (unSp (fromIntegral j * cellPitch) `div'` unSp pitch)
      -- a table without a header row takes no grid line for it (golem-driver ADR 0031)
      headerLines = if null (stHeader t) then 0 else gridLines (stHeaderLines t)
      {- the spans of the rows of the header row and the body (root ADR 0636);
      a region over rows whose lines its rows do not hold makes its last row
      taller -}
      rowSpans = case stSpans t of
        [] -> []
        ss -> if null (stHeader t) then [] : ss else ss
      downRegions = [(ri, ci, cs, rs) | (ri, row) <- zip [0 :: Int ..] rowSpans, (ci, CellOrigin cs rs) <- zip [0 :: Int ..] row, rs >= 2]
      heights = foldl extend (headerLines : map gridLines (stRowLines t)) downRegions
      extend hs (ri, ci, _, rs) =
        let need = gridLines (maybe 0 (length . scLines) (listToMaybe (drop ci (concat (take 1 (drop ri (stHeader t : stRows t)))))))
            have = sum (take rs (drop ri hs))
         in [if k == ri + rs - 1 then h + max 0 (need - have) else h | (k, h) <- zip [0 ..] hs]
      rowLines = drop 1 heights
      -- the body rows that a region over rows holds together, by their numbers of rows (root ADR 0636)
      groups = rowGroups (length rowLines) [(ri - 1, rs) | (ri, _, _, rs) <- downRegions]
      groupLines = map sum (groupInto groups rowLines)
      groupFirsts = scanl (+) 1 groups
      -- the last grid line of each body row from the first line of the table (root ADR 0526)
      rowStarts = scanl (+) headerLines rowLines
      rowEnds = [o + h - 1 | (o, h) <- zip rowStarts rowLines]
      -- the rules inside the regions are left out (root ADR 0636)
      hiddenDowns =
        if null downRegions && all (all (== CellOrigin 1 1)) rowSpans
          then []
          else
            [ [b | (ri, ci, cs, rs) <- regions, k `elem` [ri .. ri + rs - 1], b <- [ci .. ci + cs - 2]]
            | line <- [0 .. sum heights - 1],
              let k = length (takeWhile (<= line) (drop 1 (scanl (+) 0 heights)))
            ]
      hiddenAcross = if null downRegions then [] else [[(ci, ci + cs - 1) | (ri, ci, cs, rs) <- downRegions, i + 1 >= ri, i + 1 < ri + rs - 1] | i <- [0 .. length rowLines - 1]]
      regions = [(ri, ci, cs, rs) | (ri, row) <- zip [0 :: Int ..] rowSpans, (ci, CellOrigin cs rs) <- zip [0 :: Int ..] row]
      tall = [row | (row, h) <- zip groupFirsts groupLines, h > capacity || headerLines > capacity || toInteger headerLines + toInteger h > retentionCapacity]
      capN = ccSpan (tableCaptionOf fe u tbl)
      -- the row the caption is kept with: the first above, the last below; none when it is too tall itself
      touching = if below then lastOf groupLines else take 1 groupLines
      lastOf xs = [last xs | not (null xs)]
      captionTall =
        [ diagnostic "G07116" Error (uSpan u) ("表のキャプションが、" <> (if below then "見出しの行と本体の最後の行" else "見出しの行と本体の最初の行") <> "とともに一つの段に収まりません")
        | capN > 0,
          all (\h -> h <= capacity && headerLines <= capacity && toInteger headerLines + toInteger h <= retentionCapacity) touching,
          capN > capacity || (compKeepParts (stComposition (piStyle (feInput fe))) == KeepColumn && toInteger headerLines + sum (map toInteger touching) + toInteger capN > retentionCapacity)
        ]
  where
    -- the rows written before the first body row: the header row, if any, and the rule row of a | table (root ADR 0637)
    rowsBefore = (if null (tableHeader tbl) then 0 else 1) + (if tableRuleRow tbl then 1 else 0)
    nextId = nuNext nb
    fs = pgFontSize (feGeom fe)
    pitch = pgLinePitch (feGeom fe)
    ts = tableCellSize fe (uStyle u) tbl
    (rules, shift, _) = tableFrame fe (uStyle u) tbl
    sized = ts == fs
    cellPitch = Sp (round (toRational (unSp pitch) * toRational (unSp ts) / toRational (unSp fs)))
    div' a b = fromInteger (a `div` b)
    below = stTableCaption (piStyle (feInput fe)) == CaptionBelow
    capacity = length (pgLineGrid (feGeom fe))
    -- In one column the header repeats on every continuation page, so the header
    -- and each row must fit one column even within page or spread retention.
    retentionCapacity = toInteger capacity * toInteger columns
    columns = case compKeepParts (stComposition (piStyle (feInput fe))) of
      KeepColumn -> 1
      _ -> max 1 (length (pgColumns (feGeom fe)))
    emptyLine = Line [] 0 0 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
    layoutError = \case
      ColumnsTooWide mn avail -> diagnostic "G07041" Error (uSpan u) ("表の列の最小の幅の合計（" <> L.mmText mn <> "）が使える幅（" <> L.mmText avail <> "）に収まりません")
      WidthsTooWide total avail -> diagnostic "G07114" Error (uSpan u) ("表の列に指定した幅の合計（" <> L.mmText total <> "）が、列の間隔を除いた行長（" <> L.mmText avail <> "）を超えます")
      -- the rows counted as written, the header row the first (root ADR 0637)
      RegionTooNarrow row c -> diagnostic "G07163" Error (uSpan u) ("表の結合したセルが、またがる列の幅に収まりません（" <> T.pack (show (maybe 1 (\k -> k + 1 + rowsBefore) row)) <> " 行目の " <> T.pack (show (c + 1)) <> " 列目から）")
      ColumnTooNarrow c w mn -> diagnostic "G07115" Error (uSpan u) ("表の " <> T.pack (show (c + 1)) <> " 列目に指定した幅（" <> L.mmText w <> "）が、列のセルの最小の幅（" <> L.mmText mn <> "）より狭くなっています")

{- | The numbers of the body rows held together, in order (root ADR 0636):
from the number of rows and each region over rows, its first row from 0
and its number of rows; a group runs on while a region in it reaches
further.
-}
rowGroups :: Int -> [(Int, Int)] -> [Int]
rowGroups n regions = go 0
  where
    go b
      | b >= n = []
      | otherwise = let e = reach b b in (e - b + 1) : go (e + 1)
    reach s e =
      let e' = maximum (e : [r + k - 1 | (r, k) <- regions, r >= s, r <= e])
       in if e' == e then e else reach s e'

-- | A list cut into parts of the lengths given.
groupInto :: [Int] -> [a] -> [[a]]
groupInto ns xs = case ns of
  [] -> []
  n : rest -> let (a, b) = splitAt n xs in a : groupInto rest b

-- | Headings and table of contents entries by their lines (golem-driver ADR 0009); @fs@ is the font size of the grid.
headingAndTocLines :: Sp -> ComposedUnits -> Int -> Int -> Unit -> Numbered -> Numbered
headingAndTocLines fs cu nextId i u nb = case uKind u of
  UHeading {} -> nb {nuHeadingSpans = Map.insert nextId (uSpan u) (nuHeadingSpans nb)}
  UTocEntry _ hs _ _
    | Just c <- Map.lookup i (cuSingles cu),
      ls@(_ : _) <- cLines c ->
        let end = case [off + w | (Box w _, off) <- placeLine (last ls)] of
              [] -> 0
              ends -> last ends
         in nb {nuTocLines = Map.insert (nextId + length ls - 1) (hs, unitLineIndent fs (uKind u) (length ls - 1) + end, i) (nuTocLines nb)}
  _ -> nb

-- | Numbers the lines of a unit that is not a table: figures, code blocks, the controls of the flow and the units of text.
numberOther :: FlowEnv -> ComposedUnits -> Numbered -> (Int, Unit) -> Numbered
numberOther fe cu nb (i, u)
  | Set.member i (cuBesideControls cu) = nb
  | Map.member i (cuBesides cu) = nb -- set beside its figure
  | Just Unit {uKind = UGap _} <- Map.lookup i (cuUnits cu),
    Map.member (i - 1) (cuBesides cu) || Map.member (i - 1) (cuFigures cu),
    Map.member (i + 1) (cuBesides cu) =
      nb -- included in the figure's side job
  | otherwise = case uKind u of
      UHide width height -> numberHide fe u width height nb
      UFigure _ -> maybe nb (\placed -> numberFigure fe cu i u placed nb) (Map.lookup i (cuFigures cu))
      UGap n -> nb {nuFlow = nuFlow nb <> [FSpace n]}
      UCode {} -> maybe nb (\cb -> numberCode (pgLinePitch (feGeom fe)) u cb nb) (Map.lookup i (cuCodeBlocks cu))
      UBreak k -> nb {nuFlow = nuFlow nb <> [FBreak k]}
      -- Facing pages align start parity; single pages start normally (root ADR 0400).
      USection k start -> nb {nuFlow = nuFlow nb <> [FSection (OfSection k) (if pgLayout (feGeom fe) == SinglePage && (piScope (feInput fe) >>= Set.lookupMin . scDocuments) /= Just k then BreakPage else maybe BreakPage (\s -> if odd s then BreakRecto else BreakVerso) start)]}
      UPageControl c ->
        let control = case c of
              NoBreak -> [FNoBreak (uSpan u)]
              NoBreakLines k -> [FNoBreakLines (uSpan u) (fromInteger (min (toInteger k) (toInteger (maxBound :: Int))))]
              NeedLines k -> [FNeedLines (uSpan u) k]
              AdjustLines k -> [FAdjustLines (uSpan u) k]
              -- made USetColumns by flowUnits, or nothing (root ADR 0717)
              ColumnSwitch _ -> []
         in nb {nuFlow = nuFlow nb <> control}
      UColumns set -> nb {nuFlow = nuFlow nb <> [maybe FRestoreColumns (FSwitchColumns . fmap (\n -> fromIntegral n * pgLinePitch (feGeom fe))) set]}
      USetColumns same set -> nb {nuFlow = nuFlow nb <> [FSetColumns same (fmap (\n -> fromIntegral n * pgLinePitch (feGeom fe)) set)]}
      UBlank k -> nb {nuFlow = nuFlow nb <> [FBlank (uSpan u) (fromIntegral k)]}
      UKeepNext k -> nb {nuFlow = nuFlow nb <> [FKeepNext (uSpan u) k]}
      UHeldNeedLines {} -> nb
      UMaster k -> nb {nuFlow = nuFlow nb <> [FMaster k]}
      _ -> numberText fe (partsAround cu i u) u (cuSingles cu Map.! i) nb

numberHide :: FlowEnv -> Unit -> Maybe AkiAmount -> AkiAmount -> Numbered -> Numbered
numberHide fe u width height nb =
  let geom = feGeom fe
      measure = feMeasure fe
      amount (AkiZw r) = L.zwToSp (lkSize (uLook u)) r
      amount (AkiAbs x) = x
      w = maybe measure amount width
      h = amount height
      ident = nuNext nb
      pitch = pgLinePitch geom
      rows = fromInteger ((unSp h + unSp pitch - 1) `div` unSp pitch)
      -- The rectangle is painted directly. The empty content carries no image resource.
      content = P.SvgFigure (P.Drawing (1, 1) [] [])
      placed = PlacedFigure content w h Nothing rows [] 0 0 0 Nothing 0 "" 1 (uSpan u) measure Nothing (uIndex u) FigCaptionBelow 0 0 0 rows 0 1 Nothing Nothing Nothing
   in nb
        { nuNext = ident + 1,
          nuFlow = nuFlow nb <> [FFigure ident h [] []],
          nuFigures = Map.insert ident placed (nuFigures nb),
          nuErrors = nuErrors nb <> [diagnostic "G07165" Error (uSpan u) "黒塗りの幅は段の幅以内の正の寸法で指定します" | w <= 0 || w > measure || h <= 0]
        }

{- | Numbers a figure; a wrapped figure with the lines beside it, and the
rest of a paragraph cut short continues after it.
-}
numberFigure :: FlowEnv -> ComposedUnits -> Int -> Unit -> (PlacedFigure, [Diagnostic], [Diagnostic], [SrcSpan]) -> Numbered -> Numbered
numberFigure fe cu i u (pf, ferrs, _, fmarks) nb = case pfExclusion pf of
  -- a figure of no rows does not reach the pagination; it has its error (root ADR 0440 I1)
  _
    | keepsOffPages ferrs || (not (null ferrs) && isNothing (pfTurn pf) && pfLines pf == 0) ->
        nb {nuErrors = nuErrors nb <> ferrs}
  Just ex
    | null ferrs ->
        let besides = cuBesides cu
            unitAt = cuUnits cu
            fs = pgFontSize (feGeom fe)
            pagePitch = pgLinePitch (feGeom fe)
            free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle (feInput fe)) >>= pageGrid)
            excluded = (0, pfExclusionLength pf)
            unitPitch j = fromMaybe pagePitch (unitParaStyle (unitAt Map.! j) >>= resolvedParagraphPitch (uStyle (unitAt Map.! j)))
            paras = [(j, c, off) | j <- besideParagraphs unitAt besides i, let (c, off) = besides Map.! j]
            parasAt = besideRows fe cu i
            -- what line k of the paragraph j loses to the exclusion (root ADR 0464)
            takes j = besideTake fe ex (unitAt Map.! j)
            narrowed j off distance k
              | free = intersects (rowExtent (distance + fromIntegral k * unitPitch j) (unitPitch j) (lkSize (uLook (unitAt Map.! j)))) excluded
              | otherwise = off + k < exLines ex
            -- the frames of wrap around at the start of the line too, the larger (root ADR 0456)
            indentOf j off distance k = max (if pfWrap pf == Just WrapStart && narrowed j off distance k then takes j off distance k else 0) (fst (besideCut fe i j off k))
            -- beside the figure the paragraph indent adds to the exclusion (docs/adr ADR 0006)
            go (nid, boxAcc, setAcc, gapAcc) (j, c, off, distance, gap) =
              let (bs, set) = numberedLines fe nid (unitAt Map.! j) c (\k -> indentOf j off distance k + unitLineIndent fs (uKind (unitAt Map.! j)) k)
                  before = if gap > 0 && not (null bs) then Map.singleton nid gap else Map.empty
               in (nid + length (cLines c), boxAcc <> bs, Map.union setAcc set, Map.union gapAcc before)
            -- a list item as any paragraph: G07028 (root ADR 0547)
            tooNarrow =
              [ diagnostic "G07028" Error (uSpan (unitAt Map.! j)) "回り込む図版の脇で、字下げを引くと行が残りません"
              | (j, c, off, distance, _) <- parasAt,
                any (\k -> if free && isJust (cActualIndents c) then lineTarget (cLines c !! k) <= 0 else feMeasure (forUnit fe (unitAt Map.! j)) - (if narrowed j off distance k then takes j off distance k else 0) - unitLineIndent fs (uKind (unitAt Map.! j)) k - unitEndIndent (uKind (unitAt Map.! j)) <= 0) [0 .. length (cLines c) - 1]
              ]
            (nextId', allBoxes, sets, wrappedBefore) = foldl go (nextId + 1, [], Map.empty, Map.empty) parasAt
            naturalCount = if free then length (takeWhile id [narrowed j off distance k | (j, c, off, distance, _) <- parasAt, k <- [0 .. length (cLines c) - 1]]) else exLines ex
            starts = scanl (+) 0 [length (cLines c) | (_, c, _, _, _) <- parasAt]
            initialEnd = maximum (naturalCount : [at + n | ((_, c, _, _, _), at) <- zip parasAt starts, at < naturalCount, Just (n, _) <- [cDropInset c]])
            narrowCount = if free then naturalCount else initialEnd
            (beside, continued) = splitAt narrowCount allBoxes
            extent = if free then pfExclusionLength pf else fromIntegral (exLines ex) * pagePitch
         in nb
              { nuNext = nextId',
                nuFlow = nuFlow nb <> [FWrapped nextId extent (unitLabel u) fmarks beside] <> [FContinued (maybe defaultKeep (\(j, _, _) -> keepOf (unitAt Map.! j)) (listToMaybe (reverse paras))) continued | not (null continued)],
                nuLines = Map.union (nuLines nb) sets,
                nuFigures = Map.insert nextId pf (nuFigures nb),
                nuErrors = nuErrors nb <> tooNarrow,
                nuWrappedBefore = Map.union (nuWrappedBefore nb) wrappedBefore
              }
  -- a figure across a spread: its halves on the even page and the page after it, the caption above on the first and below on the second (root ADR 0509)
  _
    | Just pgf <- pfPageFigure pf,
      pgfSpread pgf ->
        let half k = pf {pfPageFigure = Just pgf {pgfHalf = k}, pfCaption = if (k == 0) == (pfCaptionAt pf == FigCaptionAbove) then pfCaption pf else []}
         in nb {nuNext = nextId + 2, nuFlow = nuFlow nb <> [FSpreadFigure nextId (unitLabel u) fmarks], nuFigures = Map.insert (nextId + 1) (half 1) (Map.insert nextId (half 0) (nuFigures nb)), nuErrors = nuErrors nb <> ferrs}
  -- a figure that covers a page takes a page of its own, as a turned figure (root ADR 0509)
  _ | isJust (pfPageFigure pf) -> placed (FPageFigure nextId (unitLabel u) fmarks)
  -- a turned figure takes a page of its own (golem-driver ADR 0034)
  _ | isJust (pfTurn pf) -> placed (FPageFigure nextId (unitLabel u) fmarks)
  {- a split figure: its parts in order, each a figure of a column, the
  labels with the first, the marks of the caption with the part that has
  it (root ADR 0509) -}
  _
    | pfSplit pf > 1 ->
        let parts = zip [nextId ..] [p {pfPart = (\fp -> fp {fprBase = nextId}) <$> pfPart p} | p <- figureParts (pgLinePitch (feGeom fe)) pf]
            flows = [FFigure j (fromIntegral (pfLines p) * pgLinePitch (feGeom fe)) (if j == nextId then unitLabel u else []) (if null (pfCaption p) then [] else fmarks) | (j, p) <- parts]
         in nb {nuNext = nextId + length parts, nuFlow = nuFlow nb <> [FSplitFigure flows], nuFigures = foldr (uncurry Map.insert) (nuFigures nb) parts, nuErrors = nuErrors nb <> ferrs}
  _ -> placed (FFigure nextId (fromIntegral (pfLines pf) * pgLinePitch (feGeom fe)) (unitLabel u) fmarks)
  where
    nextId = nuNext nb
    placed f = nb {nuNext = nextId + 1, nuFlow = nuFlow nb <> [f], nuFigures = Map.insert nextId pf (nuFigures nb), nuErrors = nuErrors nb <> ferrs}

{- | The rows of the parts of a code block (root ADR 0811): two rows of code
on each side of a break, the first part with the rows of the file name too.
@firstRows@ are those rows and one row of code.
-}
codeKeep :: Int -> Keep
codeKeep firstRows = Keep (firstRows + 1) 2 False

-- | Numbers the rows of a code block; the label and the index marks of the caption on the first row (golem-driver ADR 0023).
numberCode :: Sp -> Unit -> SetCode -> Numbered -> Numbered
numberCode pitch u cb nb =
  let nextId = nuNext nb
      ids = [nextId .. nextId + length (cbRows cb) - 1]
      boxes = [LineBox lid [NoteBody key (length body) | k == 0, (key, body) <- cbNotes cb] (if k == 0 then unitLabel u else []) (if k == 0 then cbMarks cb else []) 0 | (k, lid) <- zip [0 :: Int ..] ids]
      set = Map.fromList [(lid, SetLine l (cbSize cb) (cbIndent cb) (if lid == nextId then cbNotes cb else []) [] Nothing 0) | (lid, l) <- zip ids (cbRows cb)]
      info = cbInfo cb
   in nb {nuNext = nextId + length ids, nuFlow = nuFlow nb <> [FCode (ciGeometry info) (fromIntegral (ciCaptionSpan info) * pitch) (cbFirstRows cb) (codeKeep (cbFirstRows cb)) (isJust (ciContinued info)) boxes], nuLines = Map.union (nuLines nb) set}

{- | Numbers the lines of a unit of text: a paragraph, a heading, the title
of the notes, a term, an entry; a heading too large for the type area is
G07024.
-}

{- | Whether a unit is the first and the last unit of its block: the units
of a paragraph of a style that keeps its lines share the span of the
paragraph (docs/adr/0261).
-}
partsAround :: ComposedUnits -> Int -> Unit -> (Bool, Bool)
partsAround cu i u
  | Just place <- uPart u = (ppFirst place, ppLast place)
  | otherwise =
      let same j = maybe False (\v -> uSpan v == uSpan u && isParaKind (uKind v)) (Map.lookup j (cuUnits cu))
       in (not (same (i - 1)), not (same (i + 1)))
  where
    isParaKind = \case
      UPara _ -> True
      _ -> False

{- | The keep of a paragraph of a style (docs/adr/0261): keep-first-lines,
keep-last-lines and keep-all-lines, those of body when not written.
-}
keepOf :: Unit -> Keep
keepOf u = case unitParaStyle u of
  Just d -> Keep (max (if isNothing (uStanza u) then fromMaybe 0 (unitDropLines u) else 0) (fromMaybe 2 (psKeepFirstLines d))) (fromMaybe 2 (psKeepLastLines d)) (fromMaybe False (psKeepAllLines d))
  Nothing -> defaultKeep

{- | The start of a paragraph of a style with page-break, and its
keep-with-next (docs/adr/0261), for a paragraph at the top of the document.
-}
paraStartAndKeep :: Unit -> (Maybe BreakKind, Int)
paraStartAndKeep u
  | not (topParagraph u) = (Nothing, 0)
  | otherwise = case paraStyle (uStyle u) (ownerStyle u) of
      Just d ->
        ( case psPageBreak d of
            Just StartColumn -> Just BreakColumn
            Just StartPage -> Just BreakPage
            Just StartRecto -> Just BreakRecto
            Just StartVerso -> Just BreakVerso
            _ -> Nothing,
          fromMaybe 0 (psKeepWithNext d)
        )
      Nothing -> (Nothing, 0)

numberText :: FlowEnv -> (Bool, Bool) -> Unit -> Composed -> Numbered -> Numbered
numberText fe (firstOfBlock, lastOfBlock) u c nb =
  let inp = feInput fe
      geom = feGeom fe
      fs = pgFontSize geom
      pitch = pgLinePitch geom
      capacity = length (pgLineGrid geom)
      nextId = nuNext nb
      ls = cLines c
      -- a line under a frame of wrap around at the start of its column starts after it (root ADR 0438)
      startCut k = maybe 0 fst (Map.lookup (uIndex u) (asCuts (feAssumed fe)) >>= Map.lookup k)
      (textBoxes, textSet) = numberedLines fe nextId u c (\k -> unitLineIndent fs (uKind u) k + startCut k)
      -- a line with a formula taller than the pitch takes more grid lines: empty ones after its own, not broken from it (root ADR 0640)
      -- a heading is placed whole over the lines of its own span
      rooms = map (if isJust headingLevel then const (1, 0) else mathLineRoom fe u) ls
      tall = any ((> 1) . fst) rooms
      -- the numbers of the lines of the text go on one by one; those of the empty lines come after them
      groups = snd (mapAccumL (\next (box, (count, _)) -> (next + count - 1, box : [LineBox lid [] [] [] 0 | lid <- [next .. next + count - 2]])) (nextId + length ls) (zip textBoxes rooms))
      boxes = concat groups
      set = Map.union (Map.fromList [(lbId box, sl {slAcross = across}) | (box, (_, across)) <- zip textBoxes rooms, across /= 0, Just sl <- [Map.lookup (lbId box) textSet]]) textSet
      size = lkSize (uLook u)
      headingLevel = case uKind u of
        UHeading l _ _ -> Just l
        UNotesTitle _ -> Just 2
        _ -> Nothing
      least = maybe 1 (headingLines (bookLanguage inp) (uStyle u) capacity) headingLevel
      alignment = maybe HeadingCenter hsBlockAlign (headingLevel >>= flip Map.lookup (stHeadings (uStyle u)))
      hb = case uKind u of
        UHeading level _ _
          | Just d <- headingParaStyle (uStyle u) level,
            Just (PitchDim amount) <- psLinePitch d ->
              let hp = dimToSp size amount
                  extent = fromIntegral (max 0 (length ls - 1)) * hp + size
                  count = max least (fromInteger ((L.unSp extent + L.unSp pitch - L.unSp fs + L.unSp pitch - 1) `div` L.unSp pitch))
                  room = max 0 (fromIntegral (count - 1) * pitch + fs - extent)
                  offset = case alignment of HeadingStart -> 0; HeadingCenter -> L.Sp (L.unSp room `div` 2); HeadingEnd -> room
               in HeadingBlock hp count offset
        _ -> headingBlockAligned alignment fs pitch size (length ls) least
      ruledOf = FRuled nextId (ruleSide geom True <$> fst (uRules u)) (ruleSide geom False <$> snd (uRules u)) False (RuleGrid pitch fs) 0
      kp = keepOf u
      flowOf = case uKind u of
        UHeading _ _ recto | uRules u /= (Nothing, Nothing) -> [ruledOf (RuledHeading recto (fromIntegral (hbSpan hb) * pitch) boxes)]
        UPara _ | uRules u /= (Nothing, Nothing) -> [ruledOf (RuledLines kp boxes)]
        -- an entry of the table of contents with the rules of its style (docs/adr/0264)
        UTocEntry {} | uRules u /= (Nothing, Nothing) -> [ruledOf (RuledLines kp boxes)]
        UHeading l _ recto -> [FHeading l recto (fromIntegral (hbSpan hb) * pitch) boxes]
        UNotesTitle _ -> [FHeading 2 False (fromIntegral (hbSpan hb) * pitch) boxes]
        UTerm _ -> [FDefTerm boxes]
        -- the lines of the keep are those of the text
        _ | tall -> [FStanza kp groups]
        _ -> [FParagraph kp boxes]
      -- the start before the first part of a paragraph and the keep-with-next after its last (docs/adr/0261)
      (start, keepNext) = case uKind u of
        UPara _ -> paraStartAndKeep u
        _ -> (Nothing, 0)
      before = [FSection (OfParagraph (uSpan u)) k | firstOfBlock, Just k <- [start]]
      after = [FKeepNext (uSpan u) keepNext | lastOfBlock, keepNext > 0]
      -- a paragraph with a box is a box of its own; joinBoxes joins those one after the other (docs/adr/0271)
      around = maybe 0 (boxLinesAround pitch fs . ubPadding) (uBox u)
      boxed fs' = case uBox u of
        Just _ -> [FBoxed nextId (fromIntegral around * pitch) (fromIntegral around * pitch) fs']
        Nothing -> fs'
      lastLine = maybe nextId (lbId . snd) (unsnoc boxes)
      -- a verse line after the first joins the stanza of the lines before it (docs/adr/0180)
      flow' = case (uStanza u, unsnoc (nuFlow nb)) of
        (Just i, Just (earlier, FStanza k' vs)) | i > 0 -> earlier <> [FStanza k' (vs <> [boxes])] <> after
        -- in a box (docs/adr/0271)
        (Just i, Just (earlier, FBoxed bid kb ka [FStanza k' vs])) | i > 0 -> earlier <> [FBoxed bid kb ka [FStanza k' (vs <> [boxes])]] <> after
        (Just _, _) -> nuFlow nb <> before <> boxed [FStanza kp [boxes]] <> after
        _ -> nuFlow nb <> before <> boxed flowOf <> after
      boxes' = case (uBox u, uStanza u, unsnoc (nuFlow nb)) of
        (Just _, Just i, Just (_, FBoxed {fbId = bid})) | i > 0 -> Map.adjust (\(bi, ub) -> (bi {bxLast = lastLine}, ub)) bid (nuBoxes nb)
        (Just ub, _, _) -> Map.insert nextId (boxInfoOf (uStyle u) (fromMaybe "body" (ownerStyle u)) ub nextId lastLine, ub) (nuBoxes nb)
        _ -> nuBoxes nb
      (headAcc', errs') = case uKind u of
        -- the title of the notes is in neither the headings nor the running heads (golem-driver ADR 0026)
        k
          | Just name <- headingName k ->
              ( Map.insert nextId hb (nuHeadings nb),
                nuErrors nb <> [diagnostic "G07024" Error (uSpan u) ("見出しが版面に入りません（" <> name <> "）") | hbSpan hb > capacity]
              )
        _ -> (nuHeadings nb, nuErrors nb)
   in nb {nuNext = nextId + length boxes, nuFlow = flow', nuLines = Map.union (nuLines nb) set, nuHeadings = headAcc', nuErrors = errs', nuBoxes = boxes'}

{- | What a box paints and where it is (docs/adr/0271), of a paragraph
style of a style, from its first line to its last.
-}
boxInfoOf :: Style -> Text -> UnitBox -> Int -> Int -> BoxInfo
boxInfoOf st name ub firstLine lastLine =
  let swatchOf n = do
        pdfSwatch st n
      border = do
        sw <- ubBorder ub >>= swatchOf
        pure (sw, ubBorderWidth ub, ubBorderStyle ub)
   in BoxInfo (BoxPaint (ubBackground ub >>= swatchOf) border (ubSides ub) (ubRadius ub)) (ubStart ub) (ubEnd ub) firstLine lastLine name

{- | The boxes of the paragraphs one after the other joined (docs/adr/0271,
B4): a box and the next of equal settings, with nothing but the spaces
around paragraphs and keep-with-next between them, are one box, those
between them in it. The box joined keeps the id of the first and the
last line of the last.
-}
joinBoxes :: Map Int (BoxInfo, UnitBox) -> [FlowAt Sp] -> ([FlowAt Sp], Map Int BoxInfo)
joinBoxes boxes flow =
  let keyOf = \case
        FBoxed {fbId = i} -> snd <$> Map.lookup i boxes
        _ -> Nothing
      passable = \case
        FSpace _ -> True
        FKeepNext {} -> True
        _ -> False
      bodyOf = \case
        FBoxed {fbBody = b} -> b
        f -> [f]
      groups = groupBoxes keyOf passable flow
      joined = \case
        Left f -> ([f], [])
        Right (_, fs@(FBoxed i kb ka _ : _)) ->
          let ids = [j | FBoxed {fbId = j} <- fs]
           in ([FBoxed i kb ka (concatMap bodyOf fs)], [(i, last ids)])
        Right (_, fs) -> (fs, [])
      (flows, spans) = unzip (map joined groups)
      infos = Map.map fst boxes
      lastOf j = maybe 0 bxLast (Map.lookup j infos)
   in (concat flows, foldl' (\m (i, j) -> Map.adjust (\bi -> bi {bxLast = lastOf j}) i m) infos (concat spans))

{- | G07121 (docs/adr/0271): a box whose grid lines before and after and
one line do not fit an empty column, at the first paragraph of its
paragraph style, once for each paragraph style.
-}
boxErrors :: FlowEnv -> [(Int, Unit)] -> [Diagnostic]
boxErrors fe units =
  let geom = feGeom fe
      capacity = length (pgLineGrid geom)
      pagePitch = pgLinePitch geom
      height = fromIntegral (max 0 (capacity - 1)) * pagePitch + pgFontSize geom
      free u = maybe False ((== AlignFree) . gridAlignment) (stPage (uStyle u) >>= pageGrid)
      exceeds u ub
        | free u =
            let pitch = fromMaybe pagePitch (unitParaStyle u >>= resolvedParagraphPitch (uStyle u))
                (before, after) = boxExtras pitch (lkSize (uLook u)) pitch (lkSize (uLook u)) (ubPadding ub)
             in before + pitch + after > height
        | otherwise = 2 * boxLinesAround pagePitch (pgFontSize geom) (ubPadding ub) + 1 > capacity
      tooTall =
        [ (fromMaybe "body" (ownerStyle u), uSpan u)
        | (_, u) <- units,
          Just ub <- [uBox u],
          exceeds u ub
        ]
   in [diagnostic "G07121" Error sp ("段落スタイル " <> name <> " の囲みの一行と上下の padding が段に収まりません") | (name, sp) <- nubOrdOn fst tooTall]

-- | The rules of a ruled unit, for the diagnostics of the layout (golem-driver ADR 0027).
ruledInfoOf :: Unit -> RuledInfo
ruledInfoOf u = case uKind u of
  UHeading l _ _ -> uncurry (RuledInfo "見出しの罫線" ("見出し " <> T.pack (show l)) True (lkSize (uLook u))) (uRules u) (uSpan u)
  _ -> uncurry (RuledInfo "段落の罫線" ("段落スタイル " <> fromMaybe "body" (ownerStyle u)) False (lkSize (uLook u))) (uRules u) (uSpan u)

{- | Composes the units of the body with the pages assumed, and numbers
their lines. With the round before (docs/adr ADR 0251), a unit equal to the
unit at its place in that round and with no reference to a page is not
composed again: its composition is that of the round before, which the
same unit gives again, since only the references to pages and the units
made from the pages of the index read the pages assumed.

The lines are numbered in the stage of the flow, and so are the lines set
beside wrapped figures on a page of free alignment, which is laid out while
its lines are numbered ('causalFreeFlow', root ADR 0801).
-}
buildFlowCached :: StageRunner -> Maybe FilePath -> ByteString -> PdfInput -> PageGeometry -> LoadedFonts -> Map (Text, Int) P.FigureContent -> Maybe Built -> Assumed -> IO Built
buildFlowCached stages cacheDir globalKey inp geom fonts images prev assumed = do
  let fe = flowEnv inp geom fonts assumed
  (units, widths, jobs, composed, _) <- runStage stages PhaseLayoutCompose forceUnits (\(units, _, _, composed, reused) -> composeCounts (piBook inp) units composed reused) (composeUnits cacheDir globalKey fe images prev)
  let built = numberComposedFlow inp geom fe units widths composed
  runStage stages PhaseLayoutFlow (forceNumbered (null jobs)) flowCounts . pure $
    if freeAlignment inp && not (null jobs)
      then case causalFreeFlow inp geom fe units widths jobs built of
        Left err -> built {bFreePages = Just (Left err)}
        Right final -> final
      else built
  where
    -- the styles once for each document, as the units leave them out
    forceUnits (units, widths, jobs, composed, _) = rnf (units, widths, jobs, composed) `seq` rnf (Map.fromList [(uDocumentIndex u, uStyle u) | (_, u) <- units])

-- | Whether the pages are not on a grid.
freeAlignment :: PdfInput -> Bool
freeAlignment inp = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)

{- | Evaluates the flow of a round (root ADR 0801), but for the environment,
which holds functions, the fonts and the input, and for the units, their
widths and their composition, which the stage before it evaluated. The
composition is evaluated here when paragraphs beside a figure were composed
again while the pages of free alignment were laid out.
-}
forceNumbered :: Bool -> Built -> ()
forceNumbered composedBefore built =
  rnf (bFlow built, bLines built, bFigures built, bHeadings built, bErrors built)
    `seq` rnf (bTableLines built, bTables built, bHeadingSpans built, bTocLines built, bLineFiles built)
    `seq` rnf (bCodes built, bNotices built, bLineSpans built, bRules built, bSeparatorLines built)
    `seq` rnf (bHeadingNames built, bTableCaptions built, bBoxes built, bHeadingBoxes built, bDestAnchors built)
    `seq` rnf (bCaptionWarnings built, bLinePitches built, bBoxPadding built, bWrappedBefore built, bFreePages built)
    `seq` rnf (bUnitFirsts built, bRetainedFlow built)
    `seq` (if composedBefore then () else rnf (bComposed built))

{- | The units of a round with the widths of their list markers, the figures
wrapped, and the units composed: a unit at a time, in parallel. The last are
the units whose composition is that of the round before or of the cache,
which only the counts of the detailed timings ask for (root ADR 0831).
-}
composeUnits :: Maybe FilePath -> ByteString -> FlowEnv -> Map (Text, Int) P.FigureContent -> Maybe Built -> IO ([(Int, Unit)], Map Int Sp, [Int], ComposedUnits, Set.Set Int)
composeUnits cacheDir globalKey fe images prev = do
  let inp = feInput fe
      assumed = feAssumed fe
      (units, widths) = flowUnits fe
      unitAt = Map.fromList units
      -- the units the round before composed the same way: none if the number of the units or the widths of the list markers differ (docs/adr ADR 0256)
      unchanged = case prev of
        Just p
          | length (bUnits p) == length units && bWidths p == widths ->
              Set.fromList [i | ((i, u), (_, u')) <- zip units (bUnits p), u == u', not (refersToPage u), Map.lookup i (asCuts assumed) == Map.lookup i (asCuts (feAssumed (bFlowEnv p)))]
        _ -> Set.empty
      docGroups = Map.toList (Map.fromListWith (<>) [(uDocumentIndex u, [(i, u)]) | (i, u) <- units])
      isGap u = case uKind u of
        UGap _ -> True
        UBreak _ -> True
        USection {} -> True
        UPageControl _ -> True
        UBlank _ -> True
        UKeepNext _ -> True
        UHeldNeedLines {} -> True
        UMaster _ -> True
        -- code blocks are set by codeBlocks (golem-driver ADR 0017)
        UCode {} -> True
        UColumns _ -> True
        USetColumns {} -> True
        _ -> False
      isFigure u = case uKind u of
        UFigure _ -> True
        UHide {} -> True
        _ -> False
      isTable u = case uKind u of
        UTable {} -> True
        _ -> False
      -- PoC: each unit is kept by a key of its own, and composed from sealed values ('Golem.Typeset.Flow.Seal')
      free = freeAlignment inp
      sources = Map.map (TE.encodeUtf8 . sfText) (projectSources (piProject inp))
      sourceOf sp = maybe BS.empty (BS.take (spanEnd sp - spanStart sp) . BS.drop (spanStart sp)) (Map.lookup (spanFile sp) sources)
      roundKey = hash128 (globalKey <> roundInput fe)
      -- what is kept of a document is named by its path, which a chapter put before it does not change
      documentFiles = Map.fromList (zip [0 ..] (map docFile (concat (bookChapters (piBook inp)))))
      documentName k = hash128 (TE.encodeUtf8 (maybe (T.pack (show k)) (T.pack . sfPath) ((`Map.lookup` projectSources (piProject inp)) =<< Map.lookup k documentFiles)))
      docStyles = Map.fromList [(uDocumentIndex u, uStyle u) | (_, u) <- units]
      docKeys = Map.fromList [(k, hash128 (roundKey <> styleRest st)) | (k, st) <- Map.toList docStyles]
      definitions st = (LM.map (hash128 . TE.encodeUtf8 . T.pack . show) (stCharStyles st), LM.map (hash128 . TE.encodeUtf8 . T.pack . show) (stParaStyles st))
      bookDefinitions = definitions (piStyle inp)
      docDefinitions = LM.map definitions docStyles
      definitionOf doc (Dep ofDocument paragraph name) =
        let (chars, paras) = if ofDocument then docDefinitions Map.! doc else bookDefinitions
         in Map.lookup name (if paragraph then paras else chars)
      keyOf grouped cuts widths' u = unitKey (docKeys Map.! uDocumentIndex u) sourceOf grouped cuts widths' u
      sealed trace u = let Sealed u' widths' = sealUnit trace widths u in (u', widths')
      kept u = not (refersToPage u) && not (isFigure u) && not (isGap u)
      flowOf trace cuts u =
        let others = Set.fromList (outsideSpans u)
         in sealFlow trace (\sp -> sp `insideOf` uSpan u || Set.member sp others) cuts (forUnit fe u)
      -- as 'sealUnit' gives them, without a trace
      wanted = Map.fromList [(i, keyOf False (Map.lookup i (asCuts assumed)) (Map.fromList [(0, listInner widths u) | not (null (uLists u))]) u) | (i, u) <- units, kept u]
      -- the paragraphs beside a figure, one key for all of them: the exclusion, which has the size of the image, its cuts, and every paragraph that can be beside it
      figures = Map.fromList [(i, f) | (i, u@Unit {uKind = UFigure fig}) <- units, Just f <- [placeFigure (forUnit fe u) u fig <$> Map.lookup (figureKey fig) images]]
      -- 1. a job per wrapped figure: the paragraphs right after it, in order, beside the exclusion
      jobs = [(i, pf) | (i, (pf, [], _, _)) <- Map.toList figures, isJust (pfExclusion pf)]
      runAfter i pf = [(j, u) | j <- takeWhile (\k -> maybe False (\v -> not (isFigure v) && not (isTable v) && not (isGap v)) (Map.lookup k unitAt)) [i + 1 .. i + maybe 0 exLines (pfExclusion pf)], Just u <- [Map.lookup j unitAt]]
      groupKeys =
        Map.fromList
          [ (i, [(j, w {wtKey = hash128 (BS.concat [given, wtKey w, TE.encodeUtf8 (T.pack (show n))])}) | (n, (j, w)) <- zip [0 :: Int ..] keys])
          | not free,
            (i, pf) <- jobs,
            let run = runAfter i pf,
            not (any (refersToPage . snd) run),
            let keys = [(j, keyOf True Nothing (Map.fromList [(0, listInner widths u) | not (null (uLists u))]) u) | (j, u) <- run]
                given = BS.concat (TE.encodeUtf8 (T.pack (show (besideFigure unitAt i pf, Map.lookup i (asCuts assumed)))) : map (wtKey . snd) keys)
          ]
  -- PoC: the CPU time of each part, in the file of GOLEM_POC_STAT
  stat <- lookupEnv "GOLEM_POC_STAT"
  -- PoC: every unit composed once more with what its trace does not have out of reach
  verify <- isJust <$> lookupEnv "GOLEM_POC_VERIFY"
  let clock = if isJust stat then getCPUTime else pure 0
      force parts = if isJust stat then void (mapConcurrently (evaluate . rnf) parts) else pure ()
  c0 <- clock
  force [map snd us | (_, us) <- docGroups]
  c1 <- clock
  force [[BS.length (wtKey w) | (i, _) <- us, Just w <- [Map.lookup i wanted]] | isJust cacheDir, (_, us) <- docGroups]
  c2 <- clock
  disk <- case cacheDir of
    Nothing -> pure Map.empty
    Just dir ->
      fmap (Map.fromList . concat) $ flip (if piParallel inp then mapConcurrently else mapM) docGroups $ \(docIdx, docUnits) -> do
        -- nothing to read when the round before gives every unit that the cache could
        let own = [(2 * i, w) | (i, _) <- docUnits, not (Set.member i unchanged), Just w <- [Map.lookup i wanted]]
            beside = [(2 * j + 1, w) | (i, _) <- docUnits, not (Set.member i unchanged), Just ws <- [Map.lookup i groupKeys], (j, w) <- ws]
            looked = own <> beside
        files <- if null looked then pure [] else segments dir (documentName docIdx)
        found <- loadUnits files (definitionOf docIdx) looked
        pure [(k, (x, deps, docIdx)) | (k, (x, deps)) <- found]
  let diskSingles = Map.fromList [(k `div` 2, c) | (k, (KeptSingle c, _, _)) <- Map.toList disk]
      -- the line of the exclusion, and whether the paragraph is the last beside it
      diskBesides = Map.fromList [(k `div` 2, (c, n `div` 2, odd n)) | (k, (KeptBeside (c, n), _, _)) <- Map.toList disk]
      diskTables = Map.fromList [(k `div` 2, c) | (k, (KeptTable c, _, _)) <- Map.toList disk]
  c3 <- clock
  let reused :: (ComposedUnits -> Map Int a) -> Int -> Maybe a
      reused field i = if Set.member i unchanged then Map.lookup i . field . bComposed =<< prev else Nothing
      -- the paragraphs beside a wrapped figure, when the figure, they and the unit after them are unchanged
      reusedBeside i = do
        p <- prev
        let before = cuBesides (bComposed p)
            js = besideParagraphs unitAt before i
            -- the figure, the paragraphs beside it, and the unit after them, if there is one
            around = [k | k <- [i .. maybe (i + 1) (+ 1) (listToMaybe (reverse js))], k < length units]
        if all (`Set.member` unchanged) around then Just [(j, before Map.! j) | j <- js] else Nothing
      reusedBesideDisk i = do
        run <- Map.lookup i groupKeys
        let found = takeWhile (isJust . snd) [(j, Map.lookup j diskBesides) | (j, _) <- run]
            (before, rest') = break (\(_, (_, _, final)) -> final) [(j, x) | (j, Just x) <- found]
        final <- listToMaybe rest'
        Just [(j, (c, n)) | (j, (c, n, _)) <- before <> [final]]
      mapper :: (a -> IO b) -> [a] -> IO [b]
      mapper = if piParallel inp then mapConcurrently else mapM
      composeGroup i pf = case (cacheDir, Map.lookup i groupKeys) of
        (Just _, Just keys@(_ : _)) -> do
          trace <- newTrace
          let run = [(j, Map.findWithDefault u j unitAt) | (j, u) <- runAfter i pf]
              others = Set.fromList (concatMap (outsideSpans . snd) run)
              inFlow t = sealFlow t (\sp -> any ((sp `insideOf`) . uSpan . snd) run || Set.member sp others) (Map.filterWithKey (\k _ -> k == i) (asCuts assumed)) fe
              beside t = composeBeside (inFlow t) widths (Map.fromList [(j, sealGrouped t u) | (j, u) <- run]) i (besideFigure unitAt i pf)
              keptOf found = [(w, KeptBeside (c, 2 * n + fromEnum (k == length found))) | (k, (j, (c, n))) <- zip [1 ..] found, Just w <- [lookup j keys]]
          found <- beside trace
          when verify $ do
            let bytes = BS.concat (map (uncurry keptBytes) (keptOf found))
            (deps, out) <- BS.length bytes `seq` readTrace trace
            when (isNothing out) $ do
              again <- beside (onlyReading deps)
              when (BS.concat (map (uncurry keptBytes) (keptOf again)) /= bytes) (error ("PoC: not the same composition beside a figure: unit " <> show i))
          pure (found, [(w, trace, x) | (w, x) <- keptOf found])
        _ -> (,[]) <$> composeBeside fe widths unitAt i (besideFigure unitAt i pf)
      -- a unit composed from sealed values, and how it is kept
      composeOwn i u plain inSeal = case (cacheDir, Map.lookup i wanted) of
        (Just _, Just w) -> do
          trace <- newTrace
          let (u', widths') = sealed trace u
          c <- inSeal (flowOf trace Map.empty u) widths' u'
          when verify $ do
            let !bytes = keptBytes w c
            (deps, out) <- readTrace trace
            when (isNothing out) $ do
              let only = onlyReading deps
                  (again, widths2) = sealed only u
              c2 <- inSeal (flowOf only Map.empty u) widths2 again
              when (keptBytes w c2 /= bytes) (error ("PoC: not the same composition: unit " <> show i))
          pure (c, [(w, trace, c)])
        _ -> (,[]) <$> plain
  besideParts <- mapper (\(i, pf) -> maybe (maybe (composeGroup i pf) (pure . (,[])) (reusedBesideDisk i)) (pure . (,[])) (reusedBeside i)) jobs
  let besides = Map.fromList (concatMap fst besideParts)
  -- 2. every other unit on its own
  let rest = [(i, u) | (i, u) <- units, Map.notMember i besides, not (isFigure u), not (isTable u), not (isGap u)]
      tableUnits = [(i, u, spanFile (uSpan u), uStyle u, lkLang (uLook u), t) | (i, u@Unit {uKind = UTable t}) <- units]
  _ <- mapper (\(_, (pf, _, _, _)) -> evaluate (length (show (map (lineRatio . ptLine) (pfCaption pf))))) (Map.toList figures)
  -- the lines under the frames of wrap around are shorter by their cuts (root ADR 0438)
  let cutWidth i k = maybe 0 (uncurry (+)) (Map.lookup i (asCuts assumed) >>= Map.lookup k)
      startCut i k = maybe 0 fst (Map.lookup i (asCuts assumed) >>= Map.lookup k)
      single i flow widths' u = forceComposed (composeUnit flow widths' (\k -> unitLineWidth flow (uKind u) k - cutWidth i k) (startCut i) u)
  singleParts <- mapper (\(i, u) -> maybe (maybe (composeOwn i u (KeptSingle <$> single i (forUnit fe u) widths u) (\flow widths' u' -> KeptSingle <$> single i flow widths' u')) (pure . (,[]) . KeptSingle) (Map.lookup i diskSingles)) (pure . (,[]) . KeptSingle) (reused cuSingles i)) rest
  let singles = Map.fromList [(i, c) | ((i, _), (KeptSingle c, _)) <- zip rest singleParts]
      table i flow u t = let r = composeTable flow {feDocumentIndex = uDocumentIndex u} i (spanFile (uSpan u)) (uStyle u) (lkLang (uLook u)) t in KeptTable r <$ forceTable r
      sealedTable i flow _ u' = case uKind u' of
        UTable t -> table i flow u' t
        _ -> error "composeUnits: a table that is no table"
  tableParts <- mapper (\(i, u, _, _, _, t) -> maybe (maybe (composeOwn i u (table i (forUnit fe u) u t) (sealedTable i)) (pure . (,[]) . KeptTable) (Map.lookup i diskTables)) (pure . (,[]) . KeptTable) (reused cuTables i)) tableUnits
  let tables = Map.fromList [(i, c) | ((i, _, _, _, _, _), (KeptTable c, _)) <- zip tableUnits tableParts]
  -- Numbering is pure and can be repeated for an uncommitted physical
  -- paragraph trial without reshaping its source or changing a snapshot.
  let ownedControls =
        if not free
          then Set.empty
          else
            Set.fromList
              [k | (i, _) <- jobs, let paras = besideParagraphs unitAt besides i, lastPara <- maybe [] pure (listToMaybe (reverse paras)), k <- [i + 1 .. lastPara - 1], Just u <- [Map.lookup k unitAt], isJust (besideControlFlow u)]
      composed = ComposedUnits unitAt besides figures singles tables (codeBlocksOf fe units) ownedControls
  c4 <- clock
  -- what was composed in this round, by document
  let made = Map.fromListWith (flip (<>)) [(wtDocument i, [x]) | (i, xs) <- zip (map fst jobs) (map snd besideParts) <> zip (map fst rest) (map snd singleParts) <> zip [i' | (i', _, _, _, _, _) <- tableUnits] (map snd tableParts), x <- xs]
      besideWanted = Map.fromList (concat (Map.elems groupKeys))
      wtDocument i = maybe 0 uDocumentIndex (Map.lookup i unitAt)
  forM_ cacheDir $ \dir -> do
    (if piParallel inp then void . mapConcurrently id else sequence_)
      [ do
          files <- segments dir (documentName doc)
          -- in the first round, where every unit was looked for, many files of a document are made one, with what is of use now
          let old = [(w, Reads deps, x) | (k, (x, deps, d)) <- Map.toList disk, d == doc, Just w <- [if even k then Map.lookup (k `div` 2) wanted else Map.lookup (k `div` 2) besideWanted]]
              (replaced, others) = if isNothing prev && length files >= 12 then (files, old) else ([], [])
          saveUnits dir (documentName doc) replaced (fromMaybe BS.empty . definitionOf doc) (others <> [(w, Reading trace, x) | (w, trace, x) <- xs])
      | (doc, xs) <- Map.toList made
      ]
    unless (Map.null made) (trimUnits dir 64_000_000)
  c5 <- clock
  forM_ stat $ \file -> do
    outs <- mapM (\(w, trace, _) -> (\(_, o) -> (wtIndex w, o)) <$> readTrace trace) (concat (Map.elems made))
    let ms a b = show ((b - a) `div` 1000000000)
        why = Map.toList (Map.fromListWith (+) [(o, 1 :: Int) | (_, Just o) <- outs])
    appendFile file (unwords ["units=" <> show (length units), "unchanged=" <> show (Set.size unchanged), "wanted=" <> show (Map.size wanted), "read=" <> show (Map.size disk), "sealed=" <> show (length outs), "notkept=" <> show why, "sealedUnits=" <> show (take 40 (map fst outs)), "cpu ms: units " <> ms c0 c1, "keys " <> ms c1 c2, "load " <> ms c2 c3, "compose " <> ms c3 c4, "save " <> ms c4 c5] <> "\n")
  let takenOver =
        Set.fromList
          ( [i | (i, _) <- rest, isJust (reused cuSingles i) || Map.member i diskSingles]
              <> [i | (i, _, _, _, _, _) <- tableUnits, isJust (reused cuTables i) || Map.member i diskTables]
              <> [j | (i, _) <- jobs, Just paras <- [reusedBeside i <|> reusedBesideDisk i], (j, _) <- paras]
          )
  pure (units, widths, map fst jobs, composed, takenOver)

numberComposedFlow :: PdfInput -> PageGeometry -> FlowEnv -> [(Int, Unit)] -> Map Int Sp -> ComposedUnits -> Built
numberComposedFlow inp geom fe units widths composed =
  let unitAt = cuUnits composed
      besides = cuBesides composed
      figures = cuFigures composed
      singles = cuSingles composed
      codeBlocks = cuCodeBlocks composed
      figureNotices = concat [ns | (_, _, ns, _) <- Map.elems figures]
      codeErrors = concatMap cbErrors (Map.elems codeBlocks)
      dimensionalBetween st name = maybe False (isJust . psSpaceBetweenDim) (paraStyle st (Just name))
      internalSpacingErrors =
        -- a dimension the caption and the sidenote styles cannot take inside (G03144, root ADR 0547)
        [ diagnostic "G03144" Error (uSpan u) "キャプション内部の space-between には整数行を指定してください"
        | (_, u) <- units,
          dimensionalBetween (uStyle u) "caption",
          case uKind u of
            UFigure fig -> not (null (figCaption fig))
            UTable tbl -> isJust (tableCaption tbl)
            UCode _ code -> isJust (codeCaption code)
            _ -> False
        ]
          <> [ diagnostic "G03144" Error sp "傍注内部の space-between には整数行を指定してください"
             | (i, c) <- Map.toList singles <> [(i, c) | (i, (c, _)) <- Map.toList besides],
               Just u <- [Map.lookup i unitAt],
               dimensionalBetween (uStyle u) "sidenote",
               (_, sp, _) <- cSidenotes c
             ]
      {- the block (and so the file) of each unit that has an id, by its first
      id (golem-driver ADR 0014), and the first id of each such unit (docs/adr/0267) -}
      stepFiles (nb, spans, firsts) iu@(i, u) =
        let nb' = numberUnit fe composed nb iu
         in if nuNext nb' > nuNext nb then (nb', Map.insert (nuNext nb) (uSpan u) spans, Map.insert i (nuNext nb) firsts) else (nb', spans, firsts)
      lineFiles = Map.map spanFile lineSpans
      separatorErrors =
        concat
          [ case appearance of
              SeparatorTextAppearance {} ->
                [diagnostic "G07134" Error (uSpan u) "区切りの約物が一行に収まりません" | length ls /= 1 || any ((> 0) . lineOverflow) ls]
                  <> [diagnostic "G07134" Error (uSpan u) "区切りの文字サイズが行送りを超えます" | maximum (lkSize (uLook u) : [lkSize (bcLook c) | l <- ls, Box _ c <- lineItems l]) > pgLinePitch geom]
              SeparatorRuleAppearance _ _ _ len weight _ _ ->
                [diagnostic "G07134" Error (uSpan u) "区切りの罫線が行長または行送りを超えます" | maybe False (> unSp (feMeasure (forUnit fe u))) len || weight > unSp (pgLinePitch geom)]
          | (i, u) <- units,
            let ls = maybe [] cLines (Map.lookup i (cuSingles composed)),
            USeparator appearance <- [uKind u]
          ]
      start = Numbered 0 [] Map.empty Map.empty Map.empty (deepListErrors fe widths units <> codeErrors <> internalSpacingErrors <> tocLineErrors fe units <> boxErrors fe units <> separatorErrors) Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
      (numbered, baseSpans, baseFirsts) = foldl stepFiles (start, Map.empty, Map.empty) units
      free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)
      besideFirsts =
        if not free
          then []
          else
            concat
              [ snd (mapAccumL (\ident j -> let (c, _) = cuBesides composed Map.! j in (ident + length (cLines c), (j, ident))) (firstId + 1) (besideParagraphs unitAt besides i))
              | (i, firstId) <- Map.toList baseFirsts,
                Map.member i figures
              ]
      unitFirsts = Map.union (Map.fromList besideFirsts) baseFirsts
      lineSpans = Map.union (Map.fromList [(ident, uSpan (unitAt Map.! i)) | (i, ident) <- besideFirsts]) baseSpans
      flow = nuFlow numbered
      -- the code blocks of the flow are those of the units, in order
      codeInfos = Map.fromList [(lbId b, (cbInfo cb) {ciFirst = lbId b0}) | (bs@(b0 : _), cb) <- zip [fcRows f | f@FCode {} <- flow] (Map.elems codeBlocks), b <- bs]
      codeNotices = concatMap cbNotices (Map.elems codeBlocks)
      -- G07127: each caption over its inner width, in the order of the units (docs/adr/0389); G07144 after them (root ADR 0466)
      captionWarnings =
        (<> (fitWarnings fe units <> fillDistributeWarnings fe units <> mathLayoutDiagnostics fe units)) $
          concat
            [ case uKind u of
                UFigure _ | Just (pf, _, _, _) <- Map.lookup i figures -> captionIndentWarnings fe u (pfFullAlong pf) (pfCaption pf)
                UTable t -> captionIndentWarnings fe u (feMeasure (forUnit fe u)) (ccLines (tableCaptionOf fe u t))
                UCode lead _ | Just cb <- Map.lookup i codeBlocks -> captionIndentWarnings fe u (feMeasure (forUnit fe u) - lead) (ciCaption (cbInfo cb))
                _ -> []
            | (i, u) <- units
            ]
      -- the paragraphs one after the other in one box (docs/adr/0271)
      (boxedFlow, boxes) = joinBoxes (nuBoxes numbered) flow
      flow' = ruledLinks (spaceAfterCode (pgLinePitch geom) (pgFontSize geom) (map cbInfo (Map.elems codeBlocks)) boxedFlow)
      -- the rules of each ruled block by its first line, from the unit of its block (golem-driver ADR 0027)
      rulesBySpan = Map.fromListWith bothRules [(uSpan u, ruledInfoOf u) | (_, u) <- units, uRules u /= (Nothing, Nothing)]
      -- the first and the last part of a paragraph have a rule each (root ADR 0783)
      bothRules later earlier = earlier {riBefore = riBefore earlier <|> riBefore later, riAfter = riAfter later <|> riAfter earlier}
      ruledInfos = Map.fromList [(frId f, info) | f@FRuled {} <- flow', Just sp <- [Map.lookup (frId f) lineSpans], Just info <- [Map.lookup sp rulesBySpan]]
      separatorLines = Map.fromList [(lid, appearance) | (i, u) <- units, USeparator appearance@(SeparatorRuleAppearance {}) <- [uKind u], Just lid <- [Map.lookup i unitFirsts]]
      -- the span and the name of each heading by its first line, for G07100 (golem-layout ADR 0020)
      namesBySpan = Map.fromList [(uSpan u, (uSpan u, name)) | (_, u) <- units, Just name <- [headingName (uKind u)]]
      headingNames = Map.mapMaybe (`Map.lookup` namesBySpan) lineSpans
      normalPitch u = case uKind u of
        UPara _
          | not (madeByGolem u),
            all (\(Frame _ k _) -> case k of FEndNote {} -> False; FEndNoteMore {} -> False; _ -> True) (uFrames u) ->
              unitParaStyle u >>= resolvedParagraphPitch (uStyle u)
        _ -> Nothing
      ordinaryPitches =
        [ (lid, pitch)
        | (i, u) <- units,
          Just pitch <- [normalPitch u],
          Just firstId <- [Map.lookup i unitFirsts],
          Just c <- [Map.lookup i (cuSingles composed)],
          lid <- take (length (cLines c)) [firstId ..]
        ]
      wrappedPitches =
        concat
          [ snd
              ( mapAccumL
                  ( \lid j ->
                      let (c, _) = cuBesides composed Map.! j
                          count = length (cLines c)
                          u' = cuUnits composed Map.! j
                          p = fromMaybe (pgLinePitch geom) (normalPitch u')
                       in (lid + count, [(n, p) | n <- take count [lid ..]])
                  )
                  (firstId + 1)
                  paras
              )
          | (i, u) <- units,
            UFigure _ <- [uKind u],
            Just firstId <- [Map.lookup i unitFirsts],
            Just (pf, ferrs, _, _) <- [Map.lookup i figures],
            isJust (pfExclusion pf),
            null ferrs,
            let paras = besideParagraphs (cuUnits composed) (cuBesides composed) i
          ]
      pitches = Map.fromList (ordinaryPitches <> concat wrappedPitches)
      padding = Map.map (ubPadding . snd) (nuBoxes numbered)
      {- the box of each heading of [headings.<l>] that has one, by its first
      line: what it paints and its padding, zw at the size of the heading
      (root ADR 0720) -}
      headingBoxes =
        Map.fromList
          [ (firstId, (bxPaint (boxInfoOf (uStyle u) "" ub firstId firstId), ubPadding ub))
          | (i, u) <- units,
            UHeading l _ _ <- [uKind u],
            Just h <- [Map.lookup l (stHeadings (uStyle u))],
            let d = headingBoxDef h,
            hasBox d,
            let ub = unitBoxOf (lkSize (uLook u)) d 0 0,
            Just firstId <- [Map.lookup i unitFirsts]
          ]
      {- G07170: the box of a heading past the area of the grid lines the
      heading takes, from the start of the line box of the first to the end
      of that of the last; the box is drawn as it is (root ADR 0720) -}
      gridLead = if free then faceOffset (pgLinePitch geom) (pgFontSize geom) else Sp (unSp (pgLinePitch geom - pgFontSize geom) `div` 2)
      headingBoxNotices =
        [ notice "G07170" (uSpan u) ("見出しの囲みが行取りの領域からはみ出します（" <> name <> "）")
        | (i, u) <- units,
          Just name <- [headingName (uKind u)],
          Just firstId <- [Map.lookup i unitFirsts],
          Just (_, pad) <- [Map.lookup firstId headingBoxes],
          Just hb <- [Map.lookup firstId (nuHeadings numbered)],
          Just c <- [Map.lookup i singles],
          let m = length (cLines c),
          Just sl <- [Map.lookup (firstId + max 0 (m - 1)) (nuLines numbered)],
          not (headingBoxInArea (negate gridLead, fromIntegral (hbSpan hb) * pgLinePitch geom) (headingBoxAcross (hbOffset hb) (hbPitch hb) m (slSize sl) pad))
        ]
   in Built flow' (nuLines numbered) (nuFigures numbered) (nuHeadings numbered) (nuErrors numbered) (nuTableLines numbered) (nuTables numbered) (nuHeadingSpans numbered) (nuTocLines numbered) lineFiles codeInfos (codeNotices <> figureNotices <> headingBoxNotices) lineSpans ruledInfos separatorLines headingNames units fe composed widths (nuTableCaptions numbered) boxes headingBoxes (destAnchors (piBook inp) units unitFirsts (nuFigures numbered) (nuHeadingSpans numbered) flow') captionWarnings pitches padding (nuWrappedBefore numbered) Nothing unitFirsts (markBookParts (compKeepParts (stComposition (piStyle inp))) units unitFirsts flow') Map.empty Map.empty Map.empty

{- | Rebreak only unconsumed original items. The positions returned by the
breaker stay in the original item coordinate system, so discarded glue,
discretionary hyphens and forced breaks are consumed exactly once.
-}
rebreakComposed :: FlowEnv -> Unit -> (Int -> Sp) -> Int -> Composed -> Composed
rebreakComposed fe u width start source =
  let boxed = isJust (uBox u)
      params = if boxed then (feParams fe) {pProtrusion = compProtrusion (stComposition (piStyle (feInput fe)))} else feParams fe
      result = breakUnit (unitTextEnv fe u) u (adjustedParams (uStyle u) (case uKind u of UHeading {} -> Nothing; _ -> uParaStyle u) params) width (drop start (cItems source))
   in source {cLines = brLines result, cBreakPositions = map (+ start) (brPositions result), cItemStart = start, cReflowed = True, cActualIndents = Nothing, cDropInset = Nothing, cDropCorrections = []}

itemAfterBreak :: Composed -> Int -> Int
itemAfterBreak source index = skip (index + 1) (drop (index + 1) (cItems source))
  where
    skip n [] = n
    skip n (Box {} : _) = n
    skip n (Penalty _ penalty _ : _) | penalty <= negate infPenalty = n
    skip n (_ : rest) = skip (n + 1) rest

{- | Commit physical paragraph parts in document order. Each width is read
from the current placement snapshot; moving to another column rebreaks
only the original source suffix that has not been committed.
-}
causalFreeFlow :: PdfInput -> PageGeometry -> FlowEnv -> [(Int, Unit)] -> Map Int Sp -> [Int] -> Built -> Either PhysicalFailure Built
causalFreeFlow inp geom fe units widths jobs initialBuilt = jobsFrom Nothing Nothing initialBuilt (startPhysicalCursor (settings initialBuilt)) jobs
  where
    settings = physicalSettings inp geom (length (pgLineGrid geom))
    rebuild = numberComposedFlow inp geom fe units widths
    keepUnit = compKeepParts (stComposition (piStyle inp))
    retaining = keepUnit /= KeepColumn
    -- the retention groups of page and spread (root ADR 0401); column keeps the flow as it was
    retain built = if retaining then markBookParts keepUnit units (bUnitFirsts built) else id
    remaining prior built = map (\(_, _, f) -> f) (remainingKeyed prior Nothing built)
    -- each flow with its outermost list item; after a finished item, what follows it
    remainingKeyed prior done built =
      let keyed = [(u >>= listToMaybe . itemPaths, u, f) | (u, f) <- itemOwners units (bUnitFirsts built) (bFlow built)]
          afterPrior = case prior >>= (`Map.lookup` bUnitFirsts built) of
            Nothing -> keyed
            Just ident -> case dropWhile (\(_, _, f) -> not (isWrapped ident f)) keyed of
              [] -> []
              _ : (_, _, FContinued {}) : rest -> rest
              _ : rest -> rest
       in maybe afterPrior (\key -> dropWhile (\(k, _, _) -> k == Just key) afterPrior) done
    flowOf (_, _, f) = f
    isWrapped ident = \case FWrapped {fwId = candidate} -> ident == candidate; _ -> False
    jobsFrom prior done built cursor [] = do
      finalCursor <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf (remainingKeyed prior done built)))
      Right built {bFreePages = Just (Right (finishPhysicalCursor (settings built) finalCursor))}
    jobsFrom prior done built cursor (job : rest) = do
      let ident = bUnitFirsts built Map.! job
          (before, atJob) = break (isWrapped ident . flowOf) (remainingKeyed prior done built)
      case [key | retaining, (Just key, _, _) <- take 1 atJob] of
        key : _ -> do
          -- the figure is in a list item: the whole item is composed again at each trial cursor
          let inside = reverse (takeWhile (\(k, _, _) -> k == Just key) (reverse before))
              outside = take (length before - length inside) before
              source = case [uSpan u | (_, Just u, _) <- inside <> atJob] of
                sp : _ -> sp
                [] -> mkSpan (fst key) 0 0
          ready <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf outside))
          ((placedBuilt, lastJob, later), placedCursor) <-
            retainPhysicalPart (settings built) keepUnit source "リスト項目" ready $ \at -> do
              (firstBuilt, firstCursor) <- runJob (map flowOf inside) job built at
              itemJobs key job firstBuilt firstCursor rest
          jobsFrom (Just lastJob) (Just key) placedBuilt placedCursor later
        [] -> do
          (placedBuilt, placedCursor) <- runJob (retain built (map flowOf before)) job built cursor
          jobsFrom (Just job) Nothing placedBuilt placedCursor rest
    -- the later figures of the same item, then the rest of the item
    itemJobs key prior built cursor later = case later of
      next : more
        | (before, (Just k, _, _) : _) <- break (isWrapped (bUnitFirsts built Map.! next) . flowOf) (remainingKeyed (Just prior) Nothing built),
          k == key -> do
            (nextBuilt, nextCursor) <- runJob (map flowOf before) next built cursor
            itemJobs key next nextBuilt nextCursor more
      _ -> do
        let rest = takeWhile (\(k, _, _) -> k == Just key) (remainingKeyed (Just prior) Nothing built)
            ids = concat [flowSlotIds f | (Just k, _, f) <- remainingKeyed Nothing Nothing built, k == key]
        final <- stepPhysicalCursor (settings built) cursor (map flowOf rest)
        Right ((built, prior, later), ids, final)
    runJob prefix job built cursor = do
      let composed = bComposed built
          (pf, _, _, marks) = cuFigures composed Map.! job
          unit = cuUnits composed Map.! job
          ident = bUnitFirsts built Map.! job
          cfg = settings built
      (anchored, region) <- beginPhysicalWrapAfter cfg cursor prefix ident (pfExclusionLength pf) (unitLabel unit) marks
      let (_, _, origin) = physicalCursorPosition anchored
          paras = besideParagraphs (cuUnits composed) (cuBesides composed) job
      (placedBuilt, placedCursor) <- paragraphs job pf origin region job built anchored paras
      Right (placedBuilt, endPhysicalWrap (Just region) placedCursor)
    controlsBetween composed prior index = concat [flows | i <- [prior + 1 .. index - 1], Just u <- [Map.lookup i (cuUnits composed)], Just flows <- [besideControlFlow u]]
    bindingAfter index composed styleWanted =
      let later = takeWhile (isJust . besideControlFlow . snd) (Map.toAscList (Map.filterWithKey (\i _ -> i > index) (cuUnits composed)))
          controls = concat [flows | (_, u) <- later, Just flows <- [besideControlFlow u]]
       in case physicalKeepAhead controls of
            Nothing -> (0, styleWanted)
            Just (lastCount, firstCount, _) -> (lastCount, max firstCount styleWanted)
    paragraphs _ _ _ _ _ built cursor [] = Right (built, cursor)
    paragraphs job pf origin region prior built cursor (index : later) = do
      let composed = bComposed built
          unit = cuUnits composed Map.! index
          controls = controlsBetween composed prior index
          (startBreak, _) = paraStartAndKeep unit
          prefix = controls <> [FSection (OfParagraph (uSpan unit)) kind | kind <- maybe [] pure startBreak]
      preliminary <- stepPhysicalCursor (settings built) cursor prefix
      case uStanza unit of
        Nothing -> do
          let source = fst (cuBesides composed Map.! index)
              (trial, indents) = composeAt pf origin region unit preliminary 0 0 source
              updated = rebuild (composed {cuBesides = Map.adjust (\(_, offset) -> (trial {cActualIndents = Just indents}, offset)) index (cuBesides composed)})
              (rows, _) = numberedLines fe (bUnitFirsts updated Map.! index) unit trial (indents !!)
              (lastWanted, wanted) = bindingAfter index composed (snd (paraStartAndKeep unit))
          ready <- stepPhysicalPrefix (settings updated) cursor prefix [FParagraph (keepOf unit) rows]
          (nextBuilt, nextCursor) <- paragraph job pf origin region index later unit (keepOf unit) lastWanted wanted built ready
          paragraphs job pf origin region index nextBuilt nextCursor later
        Just _ -> do
          let sameVerse i = let v = cuUnits composed Map.! i in isJust (uStanza v) && uSpan v == uSpan unit
              (verseIndices, afterVerses) = span sameVerse (index : later)
          trials <- tryVerses job pf origin region built preliminary verseIndices
          let trialBuilt = maybe built fst (listToMaybe (reverse trials))
              rowsAt i = let c = fst (cuBesides (bComposed trialBuilt) Map.! i); u = cuUnits composed Map.! i in fst (numberedLines fe (bUnitFirsts trialBuilt Map.! i) u c (maybe (unitLineIndent (pgFontSize geom) (uKind u)) (!!) (cActualIndents c)))
          ready <- stepPhysicalPrefix (settings trialBuilt) cursor prefix [FStanza (keepOf unit) (map rowsAt verseIndices)]
          (nextBuilt, nextCursor) <- stanza job pf origin region verseIndices afterVerses (keepOf unit) True built ready
          paragraphs job pf origin region (last verseIndices) nextBuilt nextCursor afterVerses
    composeAt pf origin region unit at countBefore start source =
      let PhysicalWrap page column end = region
          (actualPage, actualColumn, _) = physicalCursorPosition at
          pitch = fromMaybe (pgLinePitch geom) (unitParaStyle unit >>= resolvedParagraphPitch (uStyle unit))
          face = lkSize (uLook unit)
          -- what line k loses to the exclusion, its band the em box of the line from the top of the exclusion (root ADR 0464)
          exclusionWidth = (exclusionWidths !!)
          -- each line's once: the line breaking asks for it again and again
          exclusionWidths = [maybe 0 (\ex -> lineTake ex (physicalParagraphOrigin at + fromIntegral k * pitch - origin + faceOffset pitch face) face) (pfExclusion pf) | k <- [0 :: Int ..]]
          narrowed k = (page, column) == (actualPage, actualColumn) && intersects (rowExtent (physicalParagraphOrigin at + fromIntegral k * pitch) pitch face) (origin, end)
          indent k = unitLineIndent (pgFontSize geom) (uKind unit) (countBefore + k)
          dropCut k = dropInsetAt (cDropInset source) (countBefore + k)
          initialRows = maybe 0 (subtract countBefore . fst) (cDropInset source)
          startTake k = if pfWrap pf == Just WrapStart && narrowed k then exclusionWidth k else 0
          corrections = dropStartCorrections initialRows startTake
          width k = feMeasure (forUnit fe unit) - (if narrowed k then exclusionWidth k else 0) - indent k - unitEndIndent (uKind unit) - dropCut k - dropCorrectionAt corrections k
          rebroken = rebreakComposed fe unit width start source
          tailComposed = rebroken {cLines = padDropLines initialRows width (cLines rebroken)}
          tailIndents = [indent k + dropCut k + startTake k + dropCorrectionAt corrections k | k <- [0 .. length (cLines tailComposed) - 1]]
       in (tailComposed, tailIndents)
    probeNext job pf origin region index later built cursor wanted = case later of
      [] ->
        let following = remaining (Just job) built
            closed = endPhysicalWrap (Just region) cursor
            (required, linesOnly) = physicalFollowingRows wanted following
         in Right (required, linesOnly, fitsPhysicalFollowing (settings built) closed wanted following)
      nextIndex : more -> do
        let composed = bComposed built
            unit = cuUnits composed Map.! nextIndex
            controls = controlsBetween composed index nextIndex
            (startBreak, _) = paraStartAndKeep unit
            sameColumn a b = let (p, c, _) = physicalCursorPosition a; (p', c', _) = physicalCursorPosition b in (p, c) == (p', c')
        ready <- stepPhysicalCursor (settings built) cursor (controls <> [FSection (OfParagraph (uSpan unit)) kind | kind <- maybe [] pure startBreak])
        case uStanza unit of
          Just _ -> do
            let sameVerse i = let v = cuUnits composed Map.! i in isJust (uStanza v) && uSpan v == uSpan unit
                (verses, afterVerses) = span sameVerse (nextIndex : more)
                wantedVerses = max (firstPart (keepOf unit) True (length verses)) (min wanted (length verses))
            trials <- tryVerses job pf origin region built ready verses
            let actual = maybe built fst (listToMaybe (reverse (take wantedVerses trials)))
                required = sum [length (cLines c) | i <- take wantedVerses verses, let (c, _) = cuBesides (bComposed actual) Map.! i]
                prefixFits = sameColumn cursor ready && length trials >= wantedVerses
            chainFits <-
              if prefixFits && wantedVerses == length verses
                then case listToMaybe (reverse trials) of
                  Just (updated, placed) -> probeChain job pf origin region (last verses) afterVerses updated placed
                  Nothing -> Right True
                else Right True
            Right (required, True, prefixFits && chainFits)
          Nothing -> do
            let source = fst (cuBesides composed Map.! nextIndex)
                (trial, indents) = composeAt pf origin region unit ready 0 0 source
                updated = rebuild (composed {cuBesides = Map.adjust (\(_, offset) -> (trial {cActualIndents = Just indents}, offset)) nextIndex (cuBesides composed)})
                keep = keepOf unit
                required = fst (physicalFollowingRows wanted [FParagraph keep rows])
                (rows, _) = numberedLines fe (bUnitFirsts updated Map.! nextIndex) unit trial (indents !!)
            result <- trialParagraphPart (settings updated) (Just region) keep {kFirst = max (kFirst keep) required} True ready rows
            case result of
              PhysicalMoved {} -> Right (required, True, False)
              PhysicalPlaced count placed _ -> do
                let prefixFits = sameColumn cursor ready && sameColumn ready placed && count >= required
                chainFits <- if prefixFits && count == length rows then probeChain job pf origin region nextIndex more updated placed else Right True
                Right (required, True, prefixFits && chainFits)
    probeChain job pf origin region index later built cursor =
      let unit = cuUnits (bComposed built) Map.! index
          (lastWanted, wanted) = bindingAfter index (bComposed built) (snd (paraStartAndKeep unit))
       in if wanted > 0 || lastWanted > 0
            then (\(_, _, fits) -> fits) <$> probeNext job pf origin region index later built cursor wanted
            else Right True
    -- Whole verse lines are the counting units of a stanza. Each trial is
    -- composed at its own actual cursor, and its snapshot is committed only
    -- after the original-verse keep has selected a legal prefix.
    tryVerses _ _ _ _ _ _ [] = Right []
    tryVerses job pf origin region built cursor (index : later) = do
      let composed = bComposed built
          unit = cuUnits composed Map.! index
          source = fst (cuBesides composed Map.! index)
          (trial, indents) = composeAt pf origin region unit cursor 0 0 source
          updated = rebuild (composed {cuBesides = Map.adjust (\(_, offset) -> (trial {cActualIndents = Just indents}, offset)) index (cuBesides composed)})
          (rows, _) = numberedLines fe (bUnitFirsts updated Map.! index) unit trial (indents !!)
          sameColumn a b = let (p, c, _) = physicalCursorPosition a; (p', c', _) = physicalCursorPosition b in (p, c) == (p', c')
      result <- trialParagraphPart (settings updated) (Just region) (Keep 1 1 False) True cursor rows
      case result of
        PhysicalPlaced count placed _ | count == length rows && sameColumn cursor placed -> ((updated, placed) :) <$> tryVerses job pf origin region updated placed later
        _ -> Right []
    stanza _ _ _ _ [] _ _ _ built cursor = Right (built, finishPhysicalUnit cursor)
    stanza job pf origin region indices@(firstIndex : _) later keep isStart built cursor = do
      trials <- tryVerses job pf origin region built cursor indices
      let whole = length trials
          total = length indices
          selected = splitAtBreak keep isStart total whole
          firstId = bUnitFirsts built Map.! firstIndex
          firstUnit = cuUnits (bComposed built) Map.! firstIndex
          move = stanza job pf origin region indices later keep isStart built (movePhysicalCursor (settings built) (Just region) cursor)
          accept count problems =
            let (chosenBuilt, placed) = trials !! (count - 1)
                warned = recordPhysicalUnmet problems placed
                remainingVerses = drop count indices
             in if null remainingVerses
                  then do
                    let settled = finishPhysicalUnit warned
                        lastIndex = last indices
                        lastUnit = cuUnits (bComposed chosenBuilt) Map.! lastIndex
                        (lastWanted, wanted) = bindingAfter lastIndex (bComposed chosenBuilt) (snd (paraStartAndKeep lastUnit))
                    (required, linesOnly, fits) <- if wanted > 0 || lastWanted > 0 then probeNext job pf origin region lastIndex later chosenBuilt settled wanted else Right (0, True, True)
                    let held = if snd (paraStartAndKeep lastUnit) > 0 then keepPhysicalNext (uSpan lastUnit) required linesOnly settled else settled
                        front = count - max lastWanted (max 1 (kLast keep))
                    if fits
                      then Right (chosenBuilt, held)
                      else
                        if front >= (if isStart then max 1 (kFirst keep) else 1) && not (kAll keep)
                          then accept front []
                          else if not (physicalCursorIsEmpty cursor) then move else Right (chosenBuilt, held)
                  else stanza job pf origin region remainingVerses later keep False chosenBuilt (movePhysicalCursor (settings chosenBuilt) (Just region) warned)
      if kAll keep && isStart && whole < total
        then
          if physicalCursorIsEmpty cursor
            then stanza job pf origin region indices later keep {kAll = False} isStart built (recordPhysicalUnmet [SplitKept firstId] cursor)
            else move
        else
          if selected > 0
            then accept selected []
            else
              if not (physicalCursorIsEmpty cursor)
                then move
                else
                  if whole > 0
                    then accept whole ([ShortPart FirstPart firstId (kFirst keep) whole | isStart, whole < kFirst keep] <> [ShortPart LastPart firstId (kLast keep) (total - whole) | total - whole < kLast keep])
                    else do
                      -- One original verse itself exceeds an empty column; use the
                      -- existing display-row fallback, then consume that verse.
                      (nextBuilt, nextCursor) <- paragraph job pf origin region firstIndex (drop 1 indices <> later) firstUnit defaultKeep 0 0 built cursor
                      stanza job pf origin region (drop 1 indices) later keep False nextBuilt nextCursor
    paragraph job pf origin region index later unit initialKeep lastWanted wanted built cursor = parts Nothing initialKeep True 0 [] [] [] built cursor
      where
        source = fst (cuBesides (bComposed built) Map.! index)
        -- Every retry reduces the uncommitted prefix bound, consumes source
        -- items, or moves the current holding group to its next column.
        parts prefixLimit keep isStart start committed breaks indents current at = do
          let countBefore = length committed
              (tailComposed, tailIndents) = composeAt pf origin region unit at countBefore start source
              combined = source {cLines = committed <> cLines tailComposed, cBreakPositions = breaks <> cBreakPositions tailComposed, cItemStart = 0, cReflowed = True, cActualIndents = Just (indents <> tailIndents)}
              updated = rebuild ((bComposed current) {cuBesides = Map.adjust (\(_, offset) -> (combined, offset)) index (cuBesides (bComposed current))})
              cfg = settings updated
              firstId = bUnitFirsts updated Map.! index + countBefore
              (rows, _) = numberedLines fe firstId unit tailComposed (tailIndents !!)
              retry limit = parts limit keep isStart start committed breaks indents current at
              movePart = parts Nothing keep isStart start committed breaks indents current (movePhysicalCursor cfg (Just region) at)
              minimumFront = if isStart then max (if lastWanted > 0 then 2 else 1) (kFirst keep) else 1
          result <- trialParagraphPartLimit cfg (Just region) prefixLimit keep isStart at rows
          case result of
            PhysicalMoved moved relaxed -> parts Nothing relaxed isStart start committed breaks indents current moved
            PhysicalPlaced count placed relaxed
              | count >= length rows -> do
                  let settled = finishPhysicalUnit placed
                  (required, linesOnly, followingFits) <- if wanted > 0 || lastWanted > 0 then probeNext job pf origin region index later updated settled wanted else Right (0, True, True)
                  let held = if snd (paraStartAndKeep unit) > 0 then keepPhysicalNext (uSpan unit) required linesOnly settled else settled
                      front = count - max lastWanted (max 1 (kLast relaxed))
                  if followingFits || null rows || forcedPrefix
                    then Right (updated, held)
                    else
                      if front >= minimumFront && not (kAll relaxed)
                        then retry (Just front)
                        else
                          if not (physicalCursorIsEmpty at)
                            then movePart
                            else Right (updated, held)
              | otherwise ->
                  let consumedBreaks = take count (cBreakPositions tailComposed)
                      nextStart = itemAfterBreak source (last consumedBreaks)
                      next = movePhysicalCursor cfg (Just region) placed
                      (remainder, _) = composeAt pf origin region unit next (countBefore + count) nextStart source
                   in if not forcedPrefix && length (cLines remainder) < kLast relaxed
                        then
                          if count > minimumFront
                            then retry (Just (count - 1))
                            else
                              if not (physicalCursorIsEmpty at)
                                then movePart
                                else continue consumedBreaks nextStart next
                        else continue consumedBreaks nextStart next
              where
                -- An empty-column forced placement may exceed the requested
                -- prefix. Accept it instead of repeating the same retry.
                forcedPrefix = maybe False (\limit -> limit > 0 && count > limit) prefixLimit
                continue consumedBreaks nextStart = parts Nothing relaxed False nextStart (committed <> take count (cLines tailComposed)) (breaks <> consumedBreaks) (indents <> take count tailIndents) updated

-- | The list items a unit is in, from the outermost (root ADR 0401).
itemPaths :: Unit -> [(FileId, [Frame])]
itemPaths u = [(spanFile (uSpan u), take (n + 1) (uFrames u)) | (n, Frame _ FItem _) <- zip [0 ..] (uFrames u)]

{- | The unit each flow belongs to. A control between two flows of the same
outermost list item belongs to that item.
-}
itemOwners :: [(Int, Unit)] -> Map Int Int -> [FlowAt position] -> [(Maybe Unit, FlowAt position)]
itemOwners units firsts flows = annotated
  where
    owners = Map.fromList [(leading, u) | (i, u) <- units, Just leading <- [Map.lookup i firsts]]
    owner f = listToMaybe (flowSlotIds f) >>= \ident -> snd <$> Map.lookupLE ident owners
    raw = [(owner f, f) | f <- flows]
    (_, future) = mapAccumR (\next (u, f) -> (u <|> next, (u, next, f))) Nothing raw
    (_, annotated) = mapAccumL fill Nothing future
    fill previous (u, next, f) =
      let inherited = do
            before <- previous
            after <- next
            leading <- listToMaybe (itemPaths before)
            following <- listToMaybe (itemPaths after)
            if leading == following then Just before else Nothing
       in (u <|> previous, (u <|> inherited, f))

-- | Build retention groups without changing the original flow used by painting and links.
markBookParts :: KeepParts -> [(Int, Unit)] -> Map Int Int -> [FlowAt position] -> [FlowAt position]
markBookParts unit units firsts flows = special (wrapLists 0 annotated)
  where
    owners = Map.fromList [(leading, u) | (i, u) <- units, Just leading <- [Map.lookup i firsts]]
    owner f = listToMaybe (flowSlotIds f) >>= \ident -> snd <$> Map.lookupLE ident owners
    paths = itemPaths
    key depth (u, _) = u >>= (listToMaybe . drop depth . paths)
    annotated = itemOwners units firsts flows
    wrapLists _ [] = []
    wrapLists depth allFlows@(leading : _) = case key depth leading of
      Just wanted ->
        let (inside, rest) = span ((== Just wanted) . key depth) allFlows
            body = special (wrapLists (depth + 1) inside)
            source = maybe (mkSpan (fst wanted) 0 0) uSpan (fst leading)
         in retained source "リスト項目" (concatMap flowSlotIds body) body : wrapLists depth rest
      Nothing ->
        let (plain, rest) = span (isNothing . key depth) allFlows
         in map snd plain <> wrapLists depth rest
    retained = FBookPart unit
    sourceOf f = case owner f of
      Just u -> case uKind u of
        UTerm _ -> maybe (uSpan u) inlineSpan (listToMaybe (uInlines u))
        _ -> uSpan u
      Nothing -> mkSpan (FileId 0) 0 0
    defKey f = do
      u <- owner f
      n <- listToMaybe [i | (i, Frame _ FDefItem _) <- zip [0 ..] (uFrames u)]
      pure (spanFile (uSpan u), take (n + 1) (uFrames u))
    isTerm FDefTerm {} = True
    isTerm _ = False
    special [] = []
    special allFlows@(leading@FDefTerm {} : _) =
      let (terms, following) = span (\f -> isTerm f && defKey f == defKey leading) allFlows
          (controls, material) = span (null . flowSlotIds) following
          (description0, rest) = case material of
            next : more | not (isTerm next) && defKey next == defKey leading -> ([next], more)
            _ -> ([], material)
          description = special description0
          body = terms <> controls <> description
          firstIds = case description of
            [FBookPart _ _ _ keptIds _] -> keptIds
            _ -> take 1 (concatMap flowSlotIds description)
          ids = concatMap flowSlotIds terms <> firstIds
       in retained (sourceOf leading) "定義用語と説明" ids body : special rest
    special (f@FTable {ftHeader = header, ftRows = rows, ftCaption = caption, ftCaptionBelow = below} : rest) =
      let ids = map lbId ((if below then [] else caption) <> header <> concat (take 1 rows))
       in retained (sourceOf f) "表の見出しと最初の行" ids [f] : special rest
    special (FBoxed i before after body : rest) = FBoxed i before after (special body) : special rest
    special (f : rest) = f : special rest

{- | Where the destinations of links inside the document are drawn first
(docs/adr/0267): a label at the line or the figure that carries it, an
index mark at the line or the figure it is placed with, a heading at its
first line, an entry of a @bibliography at the first line of its unit,
each the first in the order of the flow.
-}
destAnchors :: Book -> [(Int, Unit)] -> Map Int Int -> Map Int PlacedFigure -> Map Int SrcSpan -> [FlowAt Sp] -> Map LinkDest DestAnchor
destAnchors book units firsts figs headingSpans flow =
  Map.fromListWith (\_ old -> old) (concatMap ofFlow flow <> headings <> entries)
  where
    headings = [(DestHeading sp, AnchorLine lid) | (lid, sp) <- Map.toAscList headingSpans]
    -- the units of each @bibliography in order, one for each of its entries
    entries =
      concat
        [ [(DestBibEntry sp k, AnchorLine lid) | ((k, _), Just lid) <- zip (bibliographyAt book sp) (map (`Map.lookup` firsts) is)]
        | (sp, is) <- Map.toList (Map.fromListWith (flip (<>)) [(uSpan u, [i]) | (i, u) <- units, any (\(Frame _ k _) -> k == FBibliography) (uFrames u)])
        ]
    -- a label of a note is at the mark of the note (root ADR 0422)
    noteLabels = noteLabelSpans book
    marked m = [DestIndexMark m] <> [DestLabel l | Just l <- [Map.lookup m noteLabels]]
    ofBox lb = [(DestLabel l, AnchorLine (lbId lb)) | l <- lbLabels lb] <> [(d, AnchorLine (lbId lb)) | m <- lbMarks lb, d <- marked m]
    ofFigure fid labels marks = case Map.lookup fid figs of
      Just pf -> [(DestLabel l, AnchorFigure (pfUnit pf)) | l <- labels] <> [(d, AnchorFigure (pfUnit pf)) | m <- marks, d <- marked m]
      Nothing -> []
    ofFlow = \case
      FParagraph _ lbs -> concatMap ofBox lbs
      FStanza _ lbss -> concatMap ofBox (concat lbss)
      FHeading {fhLines = lbs} -> concatMap ofBox lbs
      FDefTerm lbs -> concatMap ofBox lbs
      FFigure {ffId = fid, ffLabels = ls, ffMarks = ms} -> ofFigure fid ls ms
      FSplitFigure parts -> concatMap ofFlow parts
      FWrapped {fwId = fid, fwLabels = ls, fwMarks = ms, fwBeside = lbs} -> ofFigure fid ls ms <> concatMap ofBox lbs
      FPageFigure {fpId = fid, fpLabels = ls, fpMarks = ms} -> ofFigure fid ls ms
      FContinued _ lbs -> concatMap ofBox lbs
      FTable {ftHeader = h, ftRows = rs, ftCaption = c, ftCaptionBelow = below} -> concatMap ofBox (if below then h <> concat rs <> c else c <> h <> concat rs)
      FCode {fcRows = lbs} -> concatMap ofBox lbs
      FRuled {frBody = RuledLines _ lbs} -> concatMap ofBox lbs
      FRuled {frBody = RuledHeading {rhLines = lbs}} -> concatMap ofBox lbs
      FBoxed {fbBody = fs} -> concatMap ofFlow fs
      _ -> []

{- | Whether a round with the pages laid out would compose the same units
(root ADR 0867): the cuts and the master pages are those assumed, every
page a unit refers to is the one assumed, and the marks that moved, if
any, change no unit and no width of the markers of a list. They are asked
in this order, as the last makes the units again.
-}
settledUnits :: PdfInput -> PageGeometry -> LoadedFonts -> Built -> Assumed -> Assumed -> Bool
settledUnits inp geom fonts built assumed actual =
  asCuts actual == asCuts assumed
    && asMasters actual == asMasters assumed
    && all (all (\l -> pageIn actual l == pageIn assumed l) . unitPageRefs . snd) (bUnits built)
    && (asMarks actual == asMarks assumed || flowUnits (flowEnv inp geom fonts actual) == (bUnits built, bWidths built))
  where
    -- as the composition reads it ('lookEnv'): of a note, the page of its mark
    pageIn = labelPageOf (piBook inp)

{- | Whether a unit refers to a page (docs/adr ADR 0251). Its composition
reads the pages assumed, so it is composed in every round.
-}
refersToPage :: Unit -> Bool
refersToPage = not . null . unitPageRefs

{- | The labels whose pages a unit refers to: of a [ref-page] anywhere in
its inlines, its list marker, the cells and the caption of its table or
the caption of its figure or its code, in notes, sidenotes, ruby and spans
too.
-}
unitPageRefs :: Unit -> [Text]
unitPageRefs u =
  pageRefs (uInlines u) <> maybe [] pageRefs (uMarker u) <> case uKind u of
    UTable t -> concatMap pageRefs (fromMaybe [] (tableCaption t) : tableHeader t <> concat (tableRows t))
    UFigure fig -> concatMap (concatMap pageRefs . blockNoteInlineLists) (figCaption fig)
    UCode _ code -> maybe [] pageRefs (codeCaption code)
    _ -> []

{- | The labels of the [ref-page] in inlines, at any depth. A page number of
a line of the index (a 'Resolved' to its mark) holds the page already: the
line changes when the page does, and is composed again by that (I3).
-}
pageRefs :: [InlineF r] -> [Text]
pageRefs = concatMap $ \case
  Ref _ RefPage l -> [l]
  Resolved _ _ _ is -> pageRefs is
  Distribute _ _ is -> pageRefs is
  Boxed _ _ is -> pageRefs is
  Ruby _ _ a -> pageRefs (raBase a)
  Kenten _ _ is -> pageRefs is
  Color _ _ is -> pageRefs is
  CharStyle _ _ is -> pageRefs is
  OpenTypeFeatures _ _ _ is -> pageRefs is
  FontAxes _ _ _ is -> pageRefs is
  FontFallback _ _ is -> pageRefs is
  Outlined _ is -> pageRefs is
  Note _ _ _ nb -> pageRefs (concat (noteParagraphs nb))
  Sidenote _ _ _ nb -> pageRefs (concat (noteParagraphs nb))
  Endnote _ _ _ nb -> pageRefs (concat (noteParagraphs nb))
  Link _ _ is -> pageRefs is
  Lang _ _ is -> pageRefs is
  ChannelItem _ ci -> pageRefs (ciBody ci)
  _ -> []

{- | The links between ruled blocks (golem-driver ADR 0027): a block whose
rule before follows right after a block with a rule after shares its
area; each block knows the overhang of the first line after it.
-}
ruledLinks :: [FlowAt Sp] -> [FlowAt Sp]
ruledLinks = go Nothing
  where
    go prev = \case
      f@FRuled {} : rest ->
        let joined = case prev of
              Just FRuled {frAfter = Just _} -> isJust (frBefore f)
              _ -> False
            f' = f {frJoined = joined, frNextOverhang = maybe 0 lbOverhang (listToMaybe rest >>= firstLine)}
         in f' : go (Just f') rest
      f : rest -> f : go (Just f) rest
      [] -> []
    firstLine = \case
      FBoxed {fbBody = f : _} -> firstLine f
      FRuled {frBody = RuledLines _ (l : _)} -> Just l
      FRuled {frBody = RuledHeading _ _ (l : _)} -> Just l
      FParagraph _ (l : _) -> Just l
      FStanza _ vs | l : _ <- concat vs -> Just l
      FContinued _ (l : _) -> Just l
      FHeading {fhLines = l : _} -> Just l
      FDefTerm (l : _) -> Just l
      _ -> Nothing

{- | The room out of the type area across the lines on the side of a rule
(golem-driver ADR 0027): before the lines (the head, the right in
vertical text) or after them; the narrower of odd and even pages.
-}
marginAcross :: PageGeometry -> Bool -> Sp
marginAcross geom before =
  let (pw, ph) = pgPageSize geom
      side (Rect x y w h)
        | pgVertical geom = if before then pw - x - w else x
        | otherwise = if before then ph - y - h else y
   in min (side (pgTypeArea geom)) (side (pgTypeAreaEven geom))
