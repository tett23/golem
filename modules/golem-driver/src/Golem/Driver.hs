{-# LANGUAGE CPP #-}
{-# LANGUAGE ForeignFunctionInterface #-}
{-# LANGUAGE RankNTypes #-}

{- | The build pipeline (golem-driver ADR 0001): project → parse → S0 → S1
→ outputs. PDF (S2 and later) is added by golem-driver ADR 0002.
-}
module Golem.Driver
  ( Target (..),
    TargetDefault (..),
    targetCatalog,
    allTargets,
    CropMarks (..),
    KeptPdfs (..),
    BuildOptions (..),
    defaultOptions,
    BuildResult (..),
    build,
    buildWithoutOutput,
    buildWithFontApproval,
    buildWithFontApprovalAndPublish,
    PlannedFont (..),
    PlannedDocument (..),
    FontBom (..),
    encodeFontBomInput,
    encodePlannedFont,
    htmlFontBomDir,
    targetName,
    targetOutputDir,
    outputParents,
    ForceCode,
    forceCodes,
    forceCodeText,
    forcedCode,
    isForced,
    discardForcedPrint,
    unwrittenTargetDiagnostics,
    tellOfKeptPdfs,
    standaloneSvg,
    projectFigureSvg,
    projectFigureSvgWith,
    projectFigureSvgs,
    projectFigureSvgsWith,
    cleanFinderInfo,
    PreflightOptions (..),
    defaultPreflightOptions,
    PreflightResult (..),
    preflight,
    evaluateProject,
    BuildInMemory (..),
    buildPdfInMemory,
    hostContext,
    evaluateProjectWith,
    evaluateLoose,
    functionPaths,
    manuscriptLines,
    metadataValues,
    epubConfig,
    Evaluated (..),
    evReassemble,
    evReevaluate,
    localStylesOf,
    manuscriptPaths,
    docStyles,
    runningVars,
    projectVarTexts,
    sourceInfos,
    withEvaluatedSources,
    assetRefs,
    AssetUse (..),
    FontProvider (..),
    LoadedFonts (..),
    keepStyles,
    sourceSettingsOf,
    builtinKeepStyles,
    cssFontSize,
    targetsOf,
    printInput,
    pdfVersionFor,
    unapprovedFonts,
    layoutInputs,
    layoutMapFrom,
    buildForCaller,
    platformRetryDelays,
    renameWithRetry,
    module Golem.Typeset.Timings,
    retryDelays,
    renameDirectoryWithRetry,
    publishPlateSet,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent (threadDelay)
import Control.Exception (IOException, SomeException, mask_, onException, try)
import Control.Exception qualified as Exception
import Control.Monad (forM, forM_, guard, join, mfilter, unless, void, when, zipWithM, (<=<))
import Data.Aeson qualified as Aeson
import Data.Aeson.Encoding qualified as Json
import Data.Bifunctor (bimap, first)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Either (fromLeft, fromRight, isLeft, partitionEithers, rights)
import Data.Foldable (toList)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.IntMap.Strict qualified as IntMap
import Data.List (find, groupBy, inits, intercalate, isPrefixOf, nub, partition, sort)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe, maybeToList)
import Data.Ratio (denominator, numerator)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
#if defined(mingw32_HOST_OS)
import Control.Concurrent (rtsSupportsBoundThreads, runInBoundThread)
import Foreign.C.String (CWString, peekCWStringLen, withCWString)
import Foreign.C.Types (CInt (..))
import Foreign.Marshal.Array (allocaArray)
import Foreign.Ptr (Ptr)
import Golem.Syntax.Sha256 (sha256)
import System.Directory (removeFile)
import System.IO.Error (isDoesNotExistError)
import System.Win32.Types (failIfNull, failIfZero)
#elif !defined(wasm32_HOST_ARCH)
import Foreign.C.Error (throwErrnoIfMinus1Retry_)
import Foreign.C.String (CString)
import Foreign.C.Types (CInt (..))
#endif
import Golem.Assemble
import Golem.Assemble.ListMarkers (listNumberDiagnostics)
import Golem.Bibliography (EntryPart)
import Golem.Doc.Count (IrCount (..))
import Golem.Doc.Drawing qualified as Drawing
import Golem.Doc.FigureWidth (FigureWidth (..))
import Golem.Doc.IR
import Golem.Driver.BookState (BookOutput (..), BookState (..))
import Golem.Driver.FontApproval
import Golem.Driver.FontBom
import Golem.Driver.FontEmbedding (fontEmbeddingPlans)
import Golem.Driver.Galley (GalleyRequest (..), galleyBook, galleyDir, galleyOverlay, galleyStyle, parseSnapshot, redlineLabel, snapshotTickets)
import Golem.Driver.Html
import Golem.Driver.KeptPdf (BuildNow (..), GolemBuild (..), KeptPdfs (..), KeptSource (..), bookPdfOf, keepPdf, keptFacts, keptMessage, readShownKept)
import Golem.Driver.LayoutMap (MapKept, layoutMapJsonReusing)
import Golem.Driver.PageMap (PageMapError (..), decodePageMap, resolvePageMapWithAst)
import Golem.Driver.PageValues (pageValuesJson)
import Golem.Driver.Svg (activeDiagnostic)
import Golem.Driver.Unconverted (draftName, isUnconverted, remainingFile, remainingText, unconvertedStops)
import Golem.Driver.Version (golemVersion)
import Golem.Epub
import Golem.Eval.File.Block (collapseBlankLines)
import Golem.Eval.File.Context (EvalResult (..), Overrides, Space (..), callsBuiltin, noOverrides, usageOverrides)
import Golem.Eval.Settings (fileHeader)
import Golem.Evaluate
import Golem.Evaluate.Edition (Edition (..), adjustmentCode, buildDirOf, chapterPaths, decodeEdition, editionFile, editionNotices, encodeEdition)
import Golem.Evaluate.Lint (checkNotices)
import Golem.Evaluate.Stages (EvaluateStage (..), StageObserver (..))
import Golem.Html
import Golem.Length (Sp (..))
import Golem.Length qualified as GL
import Golem.Length.Decimal (showRationalDigits)
import Golem.Markdown (MarkdownConfig (..), renderMarkdown)
import Golem.Numerals.Format (MarkFormat (..))
import Golem.Numerals.ListMarkers (defaultNumberFormat)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Parser.AST qualified as A
import Golem.Parser.Lower (concealedSpans, numberWord)
import Golem.Parser.Read (ReadFailure (..), readInfo, readTomlFile)
import Golem.Pdf qualified as P
import Golem.Pdf.Object (ObjOf (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Replace (pageTrimSizes)
import Golem.Preflight (MissingGlyph (..), characterText, check, checkBleed, colouredEdges, missingGlyphs, missingInPictures, pageChecks, pagesFact)
import Golem.Preflight.FontTables (fontTables)
import Golem.Preflight.PageRuns (runCount)
import Golem.Preflight.Redlines (Entry (..), Finding (..), OpenTicket (..), changedDuring, findings, openTickets, redlineDiagnostics, redlinesDir, ticketTargets)
import Golem.Preflight.Rules (Level (LevelOff), Rules (..), finishingRoles, parseRules, printRules)
import Golem.Preflight.View (FontView (..), PageFrame (..), View (..), unpaintedPlates)
import Golem.Project
import Golem.Project.Die (dieInstructions)
import Golem.Project.Feature (Feature (ftTag, ftValue))
import Golem.Project.Files (Files (..), diskFiles, memoryFiles)
import Golem.Project.Galley (bundledGalleyText, galleyArea, resolveGalley, withoutGalley)
import Golem.Project.Manifest qualified as PM
import Golem.Project.Paths (PathError (..), normalizeRelative, pathErrorMessage)
import Golem.Project.Production (Binding (..), BoundInsert (..), EdgeSide (..), Edges (..), Insert (..), InsertPosition (..), Instructions (..), Production (..), boundOrder, instructionsJson, instructionsOf, instructionsText)
import Golem.Project.Publication (EditionName)
import Golem.Project.Style.Checks (parseStyle, styleSpanAt, styleWithoutPlateOrder)
import Golem.Project.Style.Die (diePlate, styleDie)
import Golem.Project.Style.Fonts (FontFile (..), FontPin (..), fontFiles, fontFilesWithLicenses, fontHashDiagnostics, fontLicenseKeyDiagnostics, fontPinFacts, loadStyle, roleFontPins)
import Golem.Project.Style.Local (LocalStyles (..), paraStyleWith)
import Golem.Project.Style.Resolve (tableRulesOf, tableStyleOf)
import Golem.Project.Style.Types (CaptionPosition (..), CodeStyle (..), Composition (..), Dim (..), FontEmbeddingSelection (..), FontRole (..), Grid (..), GridAlignment (..), HeadingStyle (..), LineBreaks (..), ListStyle (..), NotesPlacement (..), Page (..), PageLayout (..), ParaStyleDef (..), PrintPlate (..), RubyStyleDef (..), SeparatorDef (..), Style (..), Swatch (..), UnicodeFontRule (ufFont), defaultListStyle, dimToSp, endnoteStyle, fontSideInstance, genericFamilyName, headingBoxDef, indexSectionHeadings, listBullets, paraStyle, parseDim, textBullets)
import Golem.Svg qualified as Svg
import Golem.Svg.Active (activeContent)
import Golem.Syntax
import Golem.Syntax.Reuse (Reuse (..))
import Golem.Text qualified as GT
import Golem.Typeset
import Golem.Typeset.BookPages (BookPages)
import Golem.Typeset.Draw (SourceMapUse (..), prepareGalleyPdfWithCache, preparePdfOutputsWithSourceMapTimed, renderNamedPdfOutputsWithSourceMap)
import Golem.Typeset.DrawingLabel (drawingParts, missingInLabels, outlinedDrawing, unoutlined)
import Golem.Typeset.FigureColor (safeRecolorRasterBytes)
import Golem.Typeset.FoldMarks (foldMarkDiagnostics)
import Golem.Typeset.FontProvider (golemFontProvider, pdfFontDiagnostics, webInlineFontAxes, webInlineGlyphs)
import Golem.Typeset.Fonts (bookFontControls, bookFontFallbacks, bookHasUnscopedFontText, loadPdfFonts, tikzHasMath)
import Golem.Typeset.ForcePrint (ForceCode, forceCodeText, forceCodes, forcedCode, isForced)
import Golem.Typeset.Galley (GalleyTicket (..))
import Golem.Typeset.Math (mathTableDiagnostics)
import Golem.Typeset.Svg (drawingSvg, figureColor, layoutDrawing, recolorFigure, standaloneDrawingSvg, standalonePath, svgDrawing, svgProblemMessages)
import Golem.Typeset.TextArt (textArtWebBook)
import Golem.Typeset.Tikz (tikzWebBook)
import Golem.Typeset.Timings
import Numeric (showHex)
import System.Directory (canonicalizePath, createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, doesPathExist, listDirectory, pathIsSymbolicLink, removeDirectory, removeDirectoryRecursive, renameDirectory)
import System.FilePath (addTrailingPathSeparator, dropExtension, isRelative, makeRelative, splitDirectories, takeDirectory, takeExtension, takeFileName, (</>))
import System.FilePath qualified as FilePath
import System.FilePath.Windows qualified as Windows
import System.IO.Error (isAlreadyInUseError, isPermissionError)
import System.IO.Temp (withTempDirectory)
import Text.Printf (printf)
#if !defined(wasm32_HOST_ARCH) && !defined(mingw32_HOST_OS)
import System.Posix.IO (OpenMode (ReadOnly), closeFd, defaultFileFlags, openFd)
import System.Posix.Types (Fd (..))
#endif

{- | Write a canvas from a manuscript's paths or a single Emet drawing,
without loading the project's manifest, fonts or other outputs.
-}
standaloneSvg :: FilePath -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe FilePath -> IO (Either ProjectFailure Text)
standaloneSvg file width height entry styleFile = do
  loaded <- styles
  case loaded of
    Left styleFailure -> pure (Left styleFailure)
    Right style -> dispatch style
  where
    root = takeDirectory file
    name = takeFileName file
    at = mkSpan (FileId 0) 0 0
    initial = Map.singleton (FileId 0) (SourceInfo file (mkLineIndex ""))
    failure infos span' why = ProjectFailure [diagnostic "G08122" Error span' why] infos
    bad = pure . Left . failure initial at
    dim value = do
      text <- T.strip <$> value
      guard (any (`T.isSuffixOf` text) ["pt", "mm", "in"])
      Abs n <- parseDim text
      guard (n > 0)
      pure n
    dispatch style = case (takeExtension file, entry, width, height) of
      (".gm", Nothing, _, _)
        | Just w <- dim width,
          Just h <- dim height -> do
            evaluated <- evaluateDrawingManuscript root name style
            pure $ do
              (infos, result) <- evaluated
              let local = style {stGradients = Map.union (lsGradients (erStyles result)) (stGradients style)}
                  size = (w, h)
                  block (Block span' _ _ body) = case body of
                    BlankLines _ -> Right []
                    HidePage {} -> Left (failure infos span' "ページ座標の黒塗りは PDF にだけ指定できます。SVG は更新されません")
                    PathBlock (PathNumber index)
                      | Just def <- Map.lookup index (erPaths result) ->
                          first (failure infos span') ((\drawing -> [(Nothing, drawing)]) <$> standalonePath local size def)
                    FigureBlock fig
                      | Just src <- figureFileSource (figSource fig),
                        Just Drawing.PdfProgram {} <- Map.lookup src (erDrawings result) ->
                          Left (failure infos span' programSvgMessage)
                      | Just src <- figureFileSource (figSource fig),
                        Just native <- Map.lookup src (erDrawings result),
                        not (null (Drawing.drawingLabels native)) ->
                          Left (failure infos span' labelSvgMessage)
                      | Just src <- figureFileSource (figSource fig),
                        Just native <- Map.lookup src (erDrawings result) ->
                          Right [(Just (figAlt fig), layoutDrawing native)]
                    _ -> Left (failure infos span' "単体 SVG の原稿にはパスと Emet のレイアウト図版を書きます")
              drawings <- concat <$> traverse block (docBlocks (erDocument result))
              pure (standaloneDrawingSvg (GL.fromSp GL.Pt w, GL.fromSp GL.Pt h) drawings)
      (".gm", Nothing, _, _) -> bad ".gm の SVG に正の絶対長さの --width と --height が必要です"
      (".gm", Just _, _, _) -> bad "--entry は .emet の SVG で使います"
      (".emet", Just public, Nothing, Nothing) ->
        (>>= entrySvg) <$> evaluateDrawingEntry root name style public
      (".emet", _, _, _) -> bad ".emet の SVG には --entry だけを指定します。幅と高さは描画の値で決まります"
      _ -> bad "入力ファイルには .gm または .emet を指定します"
    entrySvg = \case
      Drawing.PdfProgram {} -> Left (failure initial at programSvgMessage)
      native | not (null (Drawing.drawingLabels native)) -> Left (failure initial at labelSvgMessage)
      native -> Right (standaloneDrawingSvg (Drawing.drawingSize native) [(Just (Drawing.drawingAlt native), layoutDrawing native)])
    styles = case styleFile of
      Nothing -> pure (first (`ProjectFailure` initial) (loadStyle (FileId 0) Nothing))
      Just path -> do
        input <- (try (BS.readFile path) :: IO (Either IOException BS.ByteString))
        let fid = FileId (-1)
            loc = mkSpan fid 0 0
            infos bytes = Map.singleton fid (readInfo path bytes)
        pure $ case input of
          Left _ -> Left (failure (infos BS.empty) loc "指定した体裁ファイルを読み込めません")
          Right bytes ->
            first
              (\ds -> ProjectFailure ds (infos bytes))
              (first rfDiagnostics (readTomlFile fid path bytes) >>= loadStyle fid . Just)

-- | Write the drawing of one labeled @figure with its intrinsic canvas (root ADR 0586).
projectFigureSvg :: FilePath -> Text -> IO (Either ProjectFailure Text)
projectFigureSvg = projectFigureSvgWith golemFontProvider

projectFigureSvgWith :: FontProvider -> FilePath -> Text -> IO (Either ProjectFailure Text)
projectFigureSvgWith provider manifest label =
  fmap (T.concat . map snd) <$> withProjectDrawings provider manifest choose
  where
    choose failure figures = case filter ((== Just label) . pdLabel) figures of
      [figure] -> Right [((), figure)]
      _ -> Left (failure [] ("ラベルの付いたレイアウト図版がありません: " <> label))

-- | Determine all filenames and report every collision before returning any output.
projectFigureSvgs :: FilePath -> IO (Either ProjectFailure [(FilePath, Text)])
projectFigureSvgs = projectFigureSvgsWith golemFontProvider

projectFigureSvgsWith :: FontProvider -> FilePath -> IO (Either ProjectFailure [(FilePath, Text)])
projectFigureSvgsWith provider manifest =
  withProjectDrawings provider manifest $ \failure figures ->
    let exports = zipWith named [1 :: Int ..] figures
        counts = Map.fromListWith (+) [(name, 1 :: Int) | (name, _) <- exports]
        conflicts =
          [ (pdSpan figure, "図版の SVG の出力名が重なります: " <> T.pack name)
          | (name, figure) <- exports,
            Map.findWithDefault 0 name counts > 1
          ]
     in if null conflicts then Right exports else Left (failure conflicts "")
  where
    named n figure = (maybe (printf "figure-%04d.svg" n) ((<> ".svg") . T.unpack) (pdLabel figure), figure)

-- | A @figure of the project drawn by Emet: its place, its label, its reading and its drawing.
data ProjectDrawing = ProjectDrawing
  { pdSpan :: !SrcSpan,
    pdLabel :: !(Maybe Text),
    pdAlt :: !Text,
    pdDrawing :: !Drawing.ResolvedDrawing
  }

-- | The SVGs of the drawings of a project that the function chooses.
withProjectDrawings ::
  FontProvider ->
  FilePath ->
  ( ([(SrcSpan, Text)] -> Text -> ProjectFailure) ->
    [ProjectDrawing] ->
    Either ProjectFailure [(name, ProjectDrawing)]
  ) ->
  IO (Either ProjectFailure [(name, Text)])
withProjectDrawings provider manifest choose
  | takeFileName manifest /= "manifest.toml" =
      pure (Left (failure (FileId 0) (Map.singleton (FileId 0) (SourceInfo manifest (mkLineIndex ""))) [] "図版の SVG を出力するには manifest.toml を指定します"))
  | otherwise = do
      evaluated <- evaluateProject Dev root
      case evaluated of
        Left failed -> pure (Left failed)
        Right e -> do
          let project = evProject e
              sources = withEvaluatedSources e (sourceInfos project)
              diagnostics = evDiagnostics e
              failed = failure (projectManifestFile project) sources
          case evBook e of
            Just book | not (null (pageHides book)) -> pure (Left (ProjectFailure (map (unsupportedHide "SVG" . fst) (pageHides book)) sources))
            Just book
              | all ((/= Error) . diagSeverity) diagnostics,
                programs@(_ : _) <- programFigures book ->
                  pure (Left (failed [(sp, programSvgMessage) | sp <- programs] ""))
            Just book
              | all ((/= Error) . diagSeverity) diagnostics ->
                  case choose failed (projectDrawings book) of
                    Left why -> pure (Left why)
                    Right chosen -> do
                      hasStyle <- isPresent (diskFiles root) "style.toml"
                      let fid = if hasStyle then evStyleFile e else projectManifestFile project
                      first (`ProjectFailure` diagnosticSources hasStyle e) <$> projectSvgs provider (defaultOptions root) e fid book chosen
            _ -> pure (Left (ProjectFailure diagnostics sources))
  where
    root = takeDirectory manifest
    failure fid sources sites message =
      let causes = if null sites then [(mkSpan fid 0 0, message)] else sites
       in ProjectFailure [diagnostic "G08122" Error sp why | (sp, why) <- causes] sources

{- | The SVGs of drawings, the type of their labels as outlines (root ADR
0808). The fonts are read when one of them has a label.
-}
projectSvgs :: FontProvider -> BuildOptions -> Evaluated -> FileId -> Book -> [(name, ProjectDrawing)] -> IO (Either [Diagnostic] [(name, Text)])
projectSvgs provider opts e fid book chosen
  | null labels = pure (Right (map (svgOf id) chosen))
  | ds@(_ : _) <- mathFontDiagnosticsWhen fid style hasMath = pure (Left ds)
  | otherwise = do
      loaded <- loadPdfFonts provider (pdfInputOf opts e fid book (evBibliography e))
      pure (loaded >>= outlined)
  where
    style = evStyle e
    labels = concatMap (Drawing.drawingLabels . pdDrawing . snd) chosen
    hasMath = not (null [() | (_, parts) <- labels, Drawing.LabelMath {} <- parts])
    svgOf change (name, figure) = (name, standaloneDrawingSvg (Drawing.drawingSize (pdDrawing figure)) [(Just (pdAlt figure), layoutDrawing (change (pdDrawing figure)))])
    outlined fonts
      | not (null problems) = Left problems
      | otherwise = Right (map (svgOf (outlinedDrawing fonts style)) chosen)
      where
        problems =
          [d | hasMath, d <- mathTableDiagnostics fid style fonts]
            <> concat
              [ [diagnostic "G08127" Error (pdSpan figure) why | why <- unoutlined fonts parts]
                  <> [diagnostic "G08122" Error (pdSpan figure) ("図版のラベルに、フォントにグリフのない文字があります: " <> characterText t <> "（" <> T.pack font <> "）") | (t, font) <- missingInLabels fonts parts]
              | (_, figure) <- chosen,
                let parts = drawingParts fonts style (pdDrawing figure)
              ]

-- | The PDF drawing operators of Emet have no SVG form (root ADR 0580).
programSvgMessage :: Text
programSvgMessage = "PDF の描画命令の図版は SVG に書き出せません"

-- | One manuscript or one .emet reads no font, which the labels of a drawing need (root ADR 0808).
labelSvgMessage :: Text
labelSvgMessage = "ラベルを持つ図版は、フォントを読むために manifest.toml を指定して SVG に書き出します"

-- | The places of the figures of the project drawn by PDF drawing operators.
programFigures :: Book -> [SrcSpan]
programFigures book =
  [ sp
  | Document _ blocks <- bookDocs book,
    Block sp _ _ (FigureBlock fig) <- allFigures blocks,
    Just src <- [figureFileSource (figSource fig)],
    Drawing.isFigureDrawingSource src,
    Just Drawing.PdfProgram {} <- [Map.lookup src (bookDrawings book)]
  ]

projectDrawings :: Book -> [ProjectDrawing]
projectDrawings book =
  [ ProjectDrawing sp label (figAlt fig) native
  | Document _ blocks <- bookDocs book,
    Block sp label _ (FigureBlock fig) <- allFigures blocks,
    Just src <- [figureFileSource (figSource fig)],
    Drawing.isFigureDrawingSource src,
    Just native@Drawing.Drawing {} <- [Map.lookup src (bookDrawings book)]
  ]

{- | The targets: the PDF for print, and the PDF for the screen (root ADR
0431), which is built only when it is chosen.
-}
data Target = TargetHtml | TargetEpub | TargetText | TargetMarkdown | TargetPdf | TargetPdfScreen | TargetNamedPdf !PdfOutputName
  deriving stock (Eq, Ord, Show)

-- | Whether a build without --target makes the target (root ADR 0774).
data TargetDefault
  = -- | always
    DefaultAlways
  | -- | when the manifest has @[targets.\<name>]@
    DefaultDeclared
  | -- | only when it is chosen
    DefaultNever
  deriving stock (Eq, Show)

{- | The targets of a fixed name, in the order they are listed (root ADR
0774): the values of --target but the named PDFs, which the manifest names.
-}
targetCatalog :: [(Target, TargetDefault)]
targetCatalog =
  [ (TargetHtml, DefaultAlways),
    (TargetEpub, DefaultAlways),
    (TargetText, DefaultAlways),
    (TargetMarkdown, DefaultDeclared),
    (TargetPdf, DefaultAlways),
    (TargetPdfScreen, DefaultNever)
  ]

-- | Every target built without --target, in the order they are written (golem-cli ADR 0002); not the PDF for the screen (root ADR 0431).
allTargets :: [Target]
allTargets = [t | (t, DefaultAlways) <- targetCatalog]

-- | The PDF for print and the PDF for the screen, which share their layout (root ADR 0431).
isPdfTarget :: Target -> Bool
isPdfTarget = \case
  TargetPdf -> True
  TargetPdfScreen -> True
  TargetNamedPdf _ -> True
  _ -> False

{- | The crop marks of the PDF (golem-pdf ADR 0004), chosen by golem build
--marks. golem-cli does not depend on golem-pdf, so this is not its type.
-}
data CropMarks = NoMarks | JapaneseMarks | WesternMarks
  deriving stock (Eq, Show)

data BuildOptions = BuildOptions
  { optRoot :: !FilePath,
    -- | how the files of the project are read (docs/adr/0199); writing goes to optRoot
    optFiles :: !Files,
    optTargets :: !(Maybe [Target]),
    optProfile :: !Profile,
    optCheckOnly :: !Bool,
    -- | where fonts come from (golem-font; see Golem.Typeset)
    optFonts :: !FontProvider,
    optParallel :: !Bool,
    -- | the crop marks of the PDF (golem-pdf ADR 0004)
    optMarks :: !CropMarks,
    -- | --no-notices: no notice is reported (golem-syntax ADR 0002)
    optNoNotices :: !Bool,
    -- | --verbose: the infos are reported too (docs/adr 0104)
    optVerbose :: !Bool,
    -- | --source-map: layout-map.json next to the PDF for print (root ADR 0663)
    optSourceMap :: !Bool,
    -- | --galley: the galley alone, to build/galley (root ADR 0662)
    optGalley :: !(Maybe GalleyRequest),
    -- | --timings FILE: optional phase timings observer (root ADR 0683)
    optTimings :: !(Maybe TimingsObserver),
    -- | --force-print CODE: the errors passed; the PDF for print goes to build/pdf-forced (root ADR 0798)
    optForcePrint :: !(Set.Set ForceCode),
    -- | what is done with .golem/kept-pdf (root ADR 0800); golem build keeps the PDFs it writes
    optKeptPdfs :: !KeptPdfs,
    -- | the commit of the source of this golem, for kept.json (root ADR 0800)
    optGolemCommit :: !(Maybe Text),
    -- | the edition of --publication, whose outputs have folders of their own (root ADR 0848)
    optEdition :: !(Maybe Edition),
    -- | the file of --publication from the root, for page-values.json (root ADR 0872)
    optPublication :: !(Maybe FilePath)
  }

defaultOptions :: FilePath -> BuildOptions
defaultOptions root = BuildOptions root (diskFiles root) Nothing Dev False golemFontProvider True NoMarks False False False Nothing Nothing Set.empty NoKeptPdfs Nothing Nothing Nothing

data BuildResult = BuildResult
  { brDiagnostics :: ![Diagnostic],
    brSources :: !(Map FileId SourceInfo),
    brWritten :: ![FilePath]
  }

{- | The configuration of the EPUB: creators as dc:creator, contributors as
dc:contributor, both without the printer and the binder, the roles as
MARC relator codes (docs/adr ADR 0033).
-}
epubConfig :: Metadata -> Maybe Text -> Bool -> EpubConfig
epubConfig md isbn vertical =
  EpubConfig
    { epIdentifier = maybe (mdId md) ("urn:isbn:" <>) isbn,
      epTitle = mdTitle md,
      epTitleReading = mdTitleReading md,
      epLanguage = mdLanguage md,
      epDate = mdDate md,
      epPublisher = mdPublisher md,
      epCreators = people (mdCreators md),
      epContributors = people (mdContributors md),
      epVertical = vertical,
      epPageList = []
    }
  where
    people cs = [EpubCreator (crName c) (crReading c) (marcRelator (crRole c)) | c <- cs, inMetadata (crRole c)]

targetsOf :: Manifest -> [Target]
targetsOf m =
  let t = manifestTargets m
   in [TargetHtml | tgHtml t] <> [TargetEpub | isJust (tgEpub t)] <> [TargetText | not (null (tgText t))] <> [TargetMarkdown | tgMarkdown t] <> [TargetPdf | isJust (tgPdf t)]

#if defined(mingw32_HOST_OS)
-- the lock and the cleaning on Windows (root ADR 0668): a named mutex
-- of the project (cbits/output_lock_windows.c)
foreign import ccall safe "golem_project_key" projectKey :: CWString -> CWString -> CInt -> IO CInt
foreign import ccall safe "golem_lock_project" lockProject :: CWString -> IO (Ptr ())
foreign import ccall safe "golem_unlock_project" unlockProject :: Ptr () -> IO ()

-- | Remove only a regular Finder file in real project directories: no
-- directory on the way may be a link or have a name that starts with a dot.
cleanFinderInfo :: FilePath -> [FilePath] -> IO ()
cleanFinderInfo root paths = do
  exists <- doesDirectoryExist root
  when exists $ do
    forM_ (nub paths) $ \path -> do
      let relative = FilePath.makeRelative root (FilePath.normalise path)
          parts = filter (/= ".") (FilePath.splitDirectories relative)
          real dir = do
            directory <- doesDirectoryExist dir
            if directory then not <$> pathIsSymbolicLink dir else pure False
          walk dir = \case
            [] -> pure (Just dir)
            part : rest
              | "." `isPrefixOf` part -> pure Nothing
              | otherwise -> do
                  ok <- real (dir </> part)
                  if ok then walk (dir </> part) rest else pure Nothing
      found <- if FilePath.isAbsolute relative then pure Nothing else walk root parts
      forM_ found $ \dir -> do
        let file = dir </> ".DS_Store"
        regular <- doesFileExist file
        link <- if regular then pathIsSymbolicLink file else pure True
        unless link $ do
          removed <- try (removeFile file)
          case removed of
            Left e | not (isDoesNotExistError e) -> ioError e
            _ -> pure ()

withOutputLock :: FilePath -> IO a -> IO a
withOutputLock root action = do
  exists <- doesDirectoryExist root
  if exists
    then (if rtsSupportsBoundThreads then runInBoundThread else id) $ do
      -- Local\golem-project-<SHA-256 of the UTF-8 of the key>
      key <- withCWString root $ \path -> allocaArray 32768 $ \buffer -> do
        n <- failIfZero "lock project directory" (projectKey path buffer 32768)
        peekCWStringLen (buffer, fromIntegral n)
      let keyDigest = BL.toStrict (B.toLazyByteString (B.byteStringHex (sha256 (TE.encodeUtf8 (T.pack key)))))
          name = "Local\\golem-project-" <> T.unpack (TE.decodeUtf8 keyDigest)
      Exception.bracket (withCWString name (failIfNull "lock project directory" . lockProject)) unlockProject (const action)
    else action
#elif !defined(wasm32_HOST_ARCH)
foreign import ccall safe "golem_lock_directory" lockDirectory :: CInt -> IO CInt
foreign import ccall safe "golem_clean_finder_info" cleanFinderInfoAt :: CString -> CString -> IO CInt

-- | Remove only a regular Finder file in real project directories.
cleanFinderInfo :: FilePath -> [FilePath] -> IO ()
cleanFinderInfo root paths = do
  exists <- doesDirectoryExist root
  when exists $ do
    forM_ (nub paths) $ \path -> do
      let relative = FilePath.normalise path
      BS.useAsCString (TE.encodeUtf8 (T.pack root)) $ \rootString ->
        BS.useAsCString (TE.encodeUtf8 (T.pack relative)) $ \relativeString ->
          throwErrnoIfMinus1Retry_ ("remove " <> root </> relative </> ".DS_Store")
            (cleanFinderInfoAt rootString relativeString)

-- | Hold an exclusive lock on the project directory while writing targets or
-- removing an earlier PDF. The directory itself is the lock, so a build
-- leaves no lock file in the project.
withOutputLock :: FilePath -> IO a -> IO a
withOutputLock root action = do
  exists <- doesDirectoryExist root
  if exists
    then Exception.bracket (openFd root ReadOnly defaultFileFlags) closeFd $ \(Fd fd) -> do
      throwErrnoIfMinus1Retry_ "lock project directory" (lockDirectory fd)
      action
    else action
#else
withOutputLock :: FilePath -> IO a -> IO a
withOutputLock _ action = action

cleanFinderInfo :: FilePath -> [FilePath] -> IO ()
cleanFinderInfo _ _ = pure ()
#endif

build :: BuildOptions -> IO BuildResult
build opts | Just request <- optGalley opts = withOutputLock (optRoot opts) (claimed opts (buildGalley request opts))
build opts = withOutputLock (optRoot opts) . claimed opts . observeSpan (optTimings opts) PhaseBuild [] $ do
  -- the files are remembered as they are read, for kept.json (root ADR 0800)
  (files, readFiles) <-
    if optKeptPdfs opts == KeepPdfs && not (optCheckOnly opts)
      then (\(files, _, contents) -> (files, contents)) <$> frozenFiles (optFiles opts)
      else pure (optFiles opts, pure [])
  (result, selectedTargets) <- buildLocked opts {optFiles = files}
  settleKeptPdfs opts readFiles selectedTargets result

{- | A build of an edition, whose folder takes the name of its publication
file first: a folder that another publication file has written is refused
before anything is set (root ADR 0848).
-}
claimed :: BuildOptions -> IO BuildResult -> IO BuildResult
claimed opts run = case optEdition opts of
  Just edition
    | not (optCheckOnly opts) ->
        editionConflict (optRoot opts) edition >>= \case
          Just refused -> pure refused
          Nothing -> do
            unsafe <- unsafeFolders (optRoot opts) [buildDirOf (Just (edName edition)) </> "pdf"]
            -- the build reports a folder it cannot write to
            when (null unsafe) (recordEdition (optRoot opts) edition)
            run
  _ -> run

-- | The result of a build of an edition whose folder has the outputs of another publication file.
editionConflict :: FilePath -> Edition -> IO (Maybe BuildResult)
editionConflict root edition = do
  let file = editionFile (edName edition)
      folder = T.pack (buildDirOf (Just (edName edition)))
      ours = edPublication edition
      refused why =
        Just (BuildResult [diagnostic "G03443" Error (mkSpan (FileId 0) 0 0) (why <> "。output を別の名前にするか、出版プロファイルの名前を変えたのなら " <> folder <> " を消します")] (Map.singleton (FileId 0) (SourceInfo ours (mkLineIndex ""))) [])
  exists <- doesFileExist (root </> file)
  if not exists
    then pure Nothing
    else do
      bytes <- try (BS.readFile (root </> file)) :: IO (Either IOException BS.ByteString)
      pure $ case either (const Nothing) decodeEdition bytes of
        Just theirs
          | theirs == ours -> Nothing
          | otherwise -> refused ("二つの出版プロファイルが同じ output " <> pdfOutputNameText (edName edition) <> " を持ちます: " <> T.pack theirs <> "、" <> T.pack ours)
        Nothing -> refused (T.pack file <> " を読めないので、どの出版プロファイルの出力か分かりません: " <> T.pack ours)

-- | Write edition.json, unless it is there already.
recordEdition :: FilePath -> Edition -> IO ()
recordEdition root edition = do
  let file = root </> editionFile (edName edition)
  exists <- doesFileExist file
  unless exists $ do
    createDirectoryIfMissing True (takeDirectory file)
    BL.writeFile file (encodeEdition (edPublication edition))

-- | 'build' under the lock, with the targets it selected.
buildLocked :: BuildOptions -> IO (BuildResult, Maybe [Target])
buildLocked opts = do
  let forced = not (Set.null (optForcePrint opts) || optCheckOnly opts)
  when forced (cleanForced (optRoot opts) (editionNameOf opts))
  (result, _, _, selectedTargets) <- buildCoreIn Nothing PlacedInBuild opts
  let failedNamed name = any (\d -> isError d && lookup "target" (diagFacts d) == Just (FactText (namedPdfLabel name))) (brDiagnostics result)
      cleaned target = case target of
        TargetNamedPdf name -> not (failedNamed name)
        _ -> True
      selectedDirs = maybe [] (map (outputDirOf opts) . filter cleaned) selectedTargets
  unless (optCheckOnly opts || selectedTargets == Just []) $
    cleanFinderInfo (optRoot opts) ("." : nub ["build", buildDirOf (editionNameOf opts)] <> selectedDirs)
  -- the PDF for print and the PDF for the screen of an earlier build (docs/adr/0326, root ADR 0431)
  let staleCandidates = fromMaybe allTargets selectedTargets
      staleEmbedding = any embeddingFailure (brDiagnostics result)
      buildFindings = brDiagnostics result
      hideFailure d = diagCode d `elem` map DiagnosticCode ["G02346", "G02347", "G07165", "G07166", "G08130"]
      keepPrevious = any hideFailure buildFindings || (hasErrors buildFindings && any isConcealedSource (Map.elems (brSources result)))
  forM_ staleCandidates $ \t -> do
    let dir = optRoot opts </> outputDirOf opts t
        wasWritten = any ((== dir) . takeDirectory) (brWritten result)
        selectedPdf = isPdfTarget t && t `elem` fromMaybe [TargetPdf] selectedTargets
        cleanPdf = selectedPdf && optProfile opts == Prod && hasErrors (brDiagnostics result)
        cleanEmbedding = t `notElem` [TargetText, TargetMarkdown] && staleEmbedding
    when (not keepPrevious && not (optCheckOnly opts) && not wasWritten && (cleanPdf || cleanEmbedding)) $ do
      unsafe <- unsafeOutputDirs opts (optRoot opts) [t]
      when (null unsafe) $ case t of
        TargetNamedPdf name -> do
          let publishFailed =
                any
                  ( \d ->
                      diagCode d == DiagnosticCode "G08143"
                        && lookup "target" (diagFacts d) == Just (FactText (namedPdfLabel name))
                  )
                  (brDiagnostics result)
          -- Failed publication keeps the previous output (root ADR 0715).
          unless publishFailed $ do
            _ <- try (cleanDir dir) :: IO (Either IOException ())
            pure ()
        TargetHtml -> cleanDir dir >> cleanHtmlFontBom opts
        _ -> cleanDir dir
  -- a PDF of --force-print is there only when every error left is passed (root ADR 0798)
  (,selectedTargets)
    <$> if forced && hasErrors buildFindings
      then cleanForced (optRoot opts) (editionNameOf opts) >> pure result {brWritten = []}
      else pure result

{- | Keep the PDFs for print and the named PDFs that a build wrote, and tell
of the kept ones of those it did not write (root ADR 0800), for a caller
that holds the lock. Neither is an error of the build.
-}
settleKeptPdfs :: BuildOptions -> IO [(FilePath, BS.ByteString)] -> Maybe [Target] -> BuildResult -> IO BuildResult
settleKeptPdfs opts readFiles selectedTargets result
  | optKeptPdfs opts == NoKeptPdfs || optCheckOnly opts || isJust (optGalley opts) = pure result
  -- a PDF with marks of what an import could not convert is not kept, and those kept before stay (root ADR 0834)
  | any isUnconverted (brDiagnostics result), not (null (brWritten result)) = pure result
  | otherwise = do
      reports <- forM [(t, output) | t <- nub requested, Just output <- [keptOutput t]] $ \(t, output) ->
        case writtenOf t of
          [] -> told t <$> readShownKept (optRoot opts) (optFiles opts) output
          names
            | optKeptPdfs opts == KeepPdfs && targetOutputDir (editionNameOf opts) t == outputDirOf opts t ->
                observeSpan (optTimings opts) PhasePdfKeep [TTargetPdf | t == TargetPdf] $ do
                  inputs <- readFiles
                  maybe [] (\why -> [forOutput t (diagnostic "G08158" Warning at ("PDF の控えを残せません: " <> why))])
                    <$> keepPdf (optRoot opts) (KeptSource output (targetName t) now [optRoot opts </> outputDirOf opts t </> name | name <- names] inputs)
            | otherwise -> pure []
      pure $ case concat reports of
        [] -> result
        ds -> result {brDiagnostics = brDiagnostics result <> ds, brSources = Map.insertWith (\_ known -> known) manifestFile (SourceInfo "manifest.toml" (mkLineIndex "")) (brSources result)}
  where
    requested = fromMaybe (fromMaybe allTargets selectedTargets) (optTargets opts)
    keptOutput = \case
      TargetPdf -> Just (ofEdition "pdf")
      TargetNamedPdf name -> Just (ofEdition ("pdf-outputs/" <> T.unpack (pdfOutputNameText name)))
      _ -> Nothing
    -- each edition has its own (root ADR 0848)
    ofEdition output = maybe output (\name -> "editions/" <> T.unpack (pdfOutputNameText name) <> "/" <> output) (editionNameOf opts)
    -- written under the root, or named from the stage of a build with font approval
    writtenOf t =
      let dirs = map FilePath.normalise [outputDirOf opts t, optRoot opts </> outputDirOf opts t]
       in [takeFileName path | path <- brWritten result, FilePath.normalise (takeDirectory path) `elem` dirs]
    told _ [] = []
    told t kept = [forOutput t (diagnostic "G08157" Warning at (keptMessage now kept)) {diagFacts = [("target", FactText "pdf") | t == TargetPdf] <> keptFacts now kept}]
    forOutput t d = case t of
      TargetNamedPdf name -> forNamedPdf name d
      _ -> d
    now = BuildNow (GolemBuild golemVersion (optGolemCommit opts)) (optProfile opts) (marksName (optMarks opts))
    at = mkSpan manifestFile 0 0
    -- the manifest, or a file of its own when the manifest is not among the sources
    manifestFile = case [fid | (fid, info) <- Map.toList (brSources result), siPath info == "manifest.toml"] of
      fid : _ -> fid
      [] -> let used = Map.keys (brSources result) <> map (spanFile . diagSpan) (brDiagnostics result) in FileId (maximum (-1 : [n | FileId n <- used]) + 1)

{- | 'build' of a request that ended before the build, as a publication does
not resolve: the kept PDFs are told of all the same (root ADR 0800).
-}
tellOfKeptPdfs :: BuildOptions -> BuildResult -> IO BuildResult
tellOfKeptPdfs opts result = withOutputLock (optRoot opts) (settleKeptPdfs opts (pure []) Nothing result {brWritten = []})

{- | Remove build/pdf-forced, so that the PDF of an earlier --force-print is
not left by a build that fails (root ADR 0798). A symbolic link on the way
is not followed; the build reports it.
-}
cleanForced :: FilePath -> Maybe EditionName -> IO ()
cleanForced root edition = do
  unsafe <- unsafeFolders root [forcedDir edition]
  when (null unsafe) (cleanDir (root </> forcedDir edition))

-- | The output folder of the PDF for print with --force-print (root ADR 0798).
forcedDir :: Maybe EditionName -> FilePath
forcedDir edition = buildDirOf edition </> "pdf-forced"

{- | 'cleanForced' for a build with --force-print that does not start, as a
publication does not resolve (root ADR 0798).
-}
discardForcedPrint :: FilePath -> Maybe Edition -> IO ()
discardForcedPrint root edition = withOutputLock root $ do
  -- the outputs of another publication file stay
  conflict <- maybe (pure Nothing) (editionConflict root) edition
  when (isNothing conflict) (cleanForced root (edName <$> edition))

{- | The diagnostics of the build of the PDF for print, set and kept in
memory: nothing under the root is written or removed, and the output
folders are not looked at (root ADR 0776).
-}
buildWithoutOutput :: BuildOptions -> IO BuildResult
buildWithoutOutput opts = (\(result, _, _, _) -> result) <$> buildCore Nothing True opts {optTargets = Just [TargetPdf]}

data FontApproval = FontApproval
  { approvalStage :: !FilePath,
    approvalReply :: [Target] -> [PlannedFont] -> IO Bool,
    changedInputs :: IO [FilePath],
    prepareApprovalStage :: IO (),
    -- | the outputs of an approved plan that get a list of their fonts (root ADR 0895)
    listedOutputs :: [ListedOutput] -> IO ()
  }

-- | An output with a list of its fonts: the fonts of the plan and those inside its PDF figures.
data ListedOutput = ListedOutput !Target ![PlannedFont] ![FigureFonts]

{- | Stage an explicitly approved build without using or cleaning the project's
ordinary output directories (root ADR 0591). The lists of fonts are for the
caller to have ktav write (root ADR 0895).
-}
buildWithFontApproval :: FilePath -> ([Target] -> [PlannedFont] -> IO Bool) -> BuildOptions -> IO (BuildResult, [FontBom])
buildWithFontApproval stage reply opts = do
  listed <- newIORef []
  result <- buildWithFontApprovalAndPublish stage reply (\boms _ -> Right ([], pure ()) <$ writeIORef listed boms) opts
  (result,) <$> readIORef listed

{- | Prepare publication while output is staged, with the lists of fonts of
the outputs (root ADR 0895): the files that it adds to those of the build,
and the action that publishes them all. The driver checks frozen inputs
after preparation, then calls the prepared publication action.
-}
buildWithFontApprovalAndPublish :: FilePath -> ([Target] -> [PlannedFont] -> IO Bool) -> ([FontBom] -> BuildResult -> IO (Either Text ([FilePath], IO ()))) -> BuildOptions -> IO BuildResult
buildWithFontApprovalAndPublish stage reply preparePublish opts = do
  readFiles <- newIORef (pure [])
  conflict <- maybe (pure Nothing) (editionConflict (optRoot opts)) (optEdition opts)
  let run = maybe (approvedBuild readFiles stage reply preparePublish opts) pure conflict
  if isJust (optGalley opts)
    then run
    else observeSpan (optTimings opts) PhaseBuild [] $ do
      result <- run
      settleKeptPdfs opts (join (readIORef readFiles)) Nothing result

-- | 'buildWithFontApprovalAndPublish' that leaves how to get the files it read in the reference.
approvedBuild :: IORef (IO [(FilePath, BS.ByteString)]) -> FilePath -> ([Target] -> [PlannedFont] -> IO Bool) -> ([FontBom] -> BuildResult -> IO (Either Text ([FilePath], IO ()))) -> BuildOptions -> IO BuildResult
approvedBuild readFiles stage reply preparePublish opts = do
  let at = mkSpan (FileId 0) 0 0
      failed why = BuildResult [fontApprovalError at why] Map.empty []
  prepared <- try $ do
    unless (FilePath.isAbsolute stage) (ioError (userError "作業先は絶対パスで指定してください"))
    canonical <- canonicalizePath stage
    root <- canonicalizePath (optRoot opts)
    entries <- listDirectory stage
    symlink <- pathIsSymbolicLink stage
    let related a b = addTrailingPathSeparator a `isPrefixOf` addTrailingPathSeparator b
    pure (canonical, null entries && not symlink && not (related canonical root || related (root </> "build") canonical))
  case prepared :: Either IOException (FilePath, Bool) of
    Left e -> pure (failed ("作業先を確認できません: " <> T.pack (show e)))
    Right (_, False) -> pure (failed "プロジェクトの出力先と重ならない空の作業用フォルダを選んでください")
    Right (canonical, True) -> do
      (files, stale, contents) <- frozenFiles (optFiles opts)
      writeIORef readFiles contents
      owned <- newIORef False
      listed <- newIORef []
      let outputDirectory = canonical </> "build"
          prepare = do
            entries <- listDirectory canonical
            symlink <- pathIsSymbolicLink canonical
            unless (null entries && not symlink) (ioError (userError "作業先が変更されました"))
            createDirectory outputDirectory
            writeIORef owned True
            forM_ (optEdition opts) (recordEdition canonical)
          discard = do
            created <- readIORef owned
            when created (cleanDir outputDirectory)
          approval = FontApproval canonical reply stale prepare (writeIORef listed)
          run = do
            result <- case optGalley opts of
              Just req -> buildGalleyWithApproval (Just approval) req opts {optFiles = files}
              Nothing -> (\(r, _, _, _) -> r) <$> buildCoreIn (Just approval) PlacedInBuild opts {optFiles = files}
            let slashes = map (\c -> if c == '\\' then '/' else c)
                -- edition.json goes with the outputs of an edition (root ADR 0848)
                record = [editionFile (edName edition) | not (null (brWritten result)), Just edition <- [optEdition opts]]
                staged = result {brWritten = record <> map (slashes . makeRelative canonical) (brWritten result)}
                stop ds = do
                  discard
                  pure result {brDiagnostics = nub (brDiagnostics result <> ds), brWritten = []}
            if hasErrors (brDiagnostics result)
              then stop []
              else do
                boms <- mapM (fontBomOf canonical (edName <$> optEdition opts) (brWritten staged)) =<< readIORef listed
                preparePublish boms staged >>= \case
                  Left why -> stop [fontApprovalError at why]
                  Right (added, publish) -> do
                    ds <- changeDiagnostics at <$> stale
                    if null ds then publish >> pure staged {brWritten = brWritten staged <> added} else stop ds
      run `Exception.catch` \(e :: IOException) -> do
        discard
        pure (failed ("作業先に出力できません: " <> T.pack (show e)))

{- | The list of fonts of an output in the stage (root ADR 0895), with the
SHA-256 of its PDF or its EPUB among the files written there.
-}
fontBomOf :: FilePath -> Maybe EditionName -> [FilePath] -> ListedOutput -> IO FontBom
fontBomOf stage edition written (ListedOutput target fonts figures) = do
  let dir = targetOutputDir edition target
      names = [takeFileName path | path <- written, FilePath.normalise (takeDirectory path) == FilePath.normalise dir]
      place = if target == TargetHtml then htmlFontBomDir edition else dir
  artifact <- forM (if target == TargetHtml then Nothing else Just (if target == TargetEpub then find ((== ".epub") . takeExtension) names else bookPdfOf names)) $ \case
    Just name -> (T.pack name,) . digest <$> BS.readFile (stage </> dir </> name)
    Nothing -> ioError (userError ("フォントの一覧に書く成果物がありません: " <> dir))
  pure (FontBom (targetName target) (map (\c -> if c == '\\' then '/' else c) (place </> "fonts.cdx.json")) artifact fonts figures)

fontApprovalError :: SrcSpan -> Text -> Diagnostic
fontApprovalError = diagnostic "G08126" Error

changeDiagnostics :: SrcSpan -> [FilePath] -> [Diagnostic]
changeDiagnostics at paths =
  [fontApprovalError at ("出力の検査中に入力が変更されました: " <> T.pack path) | path <- paths]

targetName :: Target -> Text
targetName = \case
  TargetHtml -> "html"
  TargetEpub -> "epub"
  TargetText -> "text"
  TargetMarkdown -> "markdown"
  TargetPdf -> "pdf"
  TargetPdfScreen -> "pdf-screen"
  TargetNamedPdf name -> "pdf:" <> pdfOutputNameText name

{- | G08136 at @at@ for each requested target with no written file under its
output folder in @root@, when the reported diagnostics have no error (root
ADR 0620). The PDF for the screen requested with the PDF for print is
written by the writing of the PDF for print, under its own folder. The
first argument is the output folder of a target ('outputDirOf').
-}
unwrittenTargetDiagnostics :: (Target -> FilePath) -> SrcSpan -> FilePath -> [Target] -> [FilePath] -> [Diagnostic] -> [Diagnostic]
unwrittenTargetDiagnostics dirOf at root targets written reported
  | hasErrors reported = []
  | otherwise =
      [ diagnostic "G08136" Error at ("頼んだ形式 " <> targetName t <> " の出力を書きませんでした")
      | t <- nub targets,
        not (any (isUnder (root </> dirOf t)) written)
      ]
  where
    isUnder dir path = addTrailingPathSeparator (FilePath.normalise dir) `isPrefixOf` FilePath.normalise path

targetOutputDir :: Maybe EditionName -> Target -> FilePath
targetOutputDir edition target =
  buildDirOf edition </> case target of
    TargetHtml -> "html"
    TargetEpub -> "epub"
    TargetText -> "text"
    TargetMarkdown -> "markdown"
    TargetPdf -> "pdf"
    TargetPdfScreen -> "pdf-screen"
    TargetNamedPdf name -> "pdf-outputs" </> T.unpack (pdfOutputNameText name)

{- | The folder of the list of the fonts of the HTML (root ADR 0895): not that
of the HTML, which is served as it is.
-}
htmlFontBomDir :: Maybe EditionName -> FilePath
htmlFontBomDir edition = buildDirOf edition <> "/font-bom/html"

{- | Remove the list of the fonts of an earlier HTML, so that it does not stay
next to an HTML whose fonts nothing checked (root ADR 0895). The list of a
PDF or of an EPUB goes with the folder of the output.
-}
cleanHtmlFontBom :: BuildOptions -> IO ()
cleanHtmlFontBom opts = do
  let dir = optRoot opts </> htmlFontBomDir (editionNameOf opts)
      parent = takeDirectory dir
  cleanDir dir
  there <- doesDirectoryExist parent
  when there $ do
    others <- listDirectory parent
    when (null others) (removeDirectory parent)

editionNameOf :: BuildOptions -> Maybe EditionName
editionNameOf = fmap edName . optEdition

-- | The output folder of a target in a build: --force-print leaves build/pdf as it is (root ADR 0798).
outputDirOf :: BuildOptions -> Target -> FilePath
outputDirOf opts = \case
  TargetPdf | not (Set.null (optForcePrint opts)) -> forcedDir (editionNameOf opts)
  t -> targetOutputDir (editionNameOf opts) t

-- | The selected PDF and the view used to check it, with a verified named format.
type InMemoryPdf = (BS.ByteString, View, Maybe Text)

-- | Where the PDF of a build goes.
data Placement
  = -- | to its place in build/
    PlacedInBuild
  | -- | to the caller, for golem preflight (golem-cli ADR 0006)
    PlacedInMemory
  | -- | with the files beside it to the caller, for a process that may stay (root ADR 0896)
    PlacedForCaller !(Reuse BookState)

-- | Whether nothing is written in build/.
heldPlacement :: Placement -> Bool
heldPlacement = \case
  PlacedInBuild -> False
  _ -> True

-- | The PDF that a build gives to its caller.
data HeldPdf = HeldPdf !InMemoryPdf | HeldBook !BookOutput !(Maybe BookState)

isNamedPdf :: Target -> Bool
isNamedPdf (TargetNamedPdf _) = True
isNamedPdf _ = False

baseTarget :: PdfBase -> Target
baseTarget PdfBasePrint = TargetPdf
baseTarget PdfBaseScreen = TargetPdfScreen

namedPdfLabel :: PdfOutputName -> Text
namedPdfLabel name = "pdf:" <> pdfOutputNameText name

forNamedPdf :: PdfOutputName -> Diagnostic -> Diagnostic
forNamedPdf name d
  | lookup "target" (diagFacts d) == Just (FactText label) = d
  | otherwise = d {diagMessage = label <> ": " <> diagMessage d, diagFacts = ("target", FactText label) : filter ((/= "target") . fst) (diagFacts d)}
  where
    label = namedPdfLabel name

namedPdfSite :: Project -> PdfOutputName -> Text -> SrcSpan
namedPdfSite project name key =
  fromMaybe (mkSpan fid 0 0) (manifestValueSpan fid (projectManifestText project) ["pdf-outputs", pdfOutputNameText name, key])
  where
    fid = projectManifestFile project

resolvedOutput :: Evaluated -> PdfOutputName -> Maybe (Either Text ResolvedPdfOutput)
resolvedOutput e name =
  resolvePdfOutput (manifestTargets manifest) (stIntent (evStyle e)) <$> Map.lookup name (manifestPdfOutputs manifest)
  where
    manifest = projectManifest (evProject e)

namedDeclarationDiagnostics :: Project -> PdfOutputName -> ResolvedPdfOutput -> [Diagnostic]
namedDeclarationDiagnostics project name setting =
  [ diagnostic "G03113" Error (namedPdfSite project name "pdfa") "PDF/A には [color] の intent が要ります"
  | isJust (resolvedPdfA setting),
    isNothing (resolvedPdfIntent setting)
  ]
    -- at the value written, its own or that of its target (root ADR 0888)
    <> [ rubySpeechError (fromMaybe (namedPdfSite project name "ruby-speech") (listToMaybe (mapMaybe (manifestValueSpan (projectManifestFile project) (projectManifestText project)) [["pdf-outputs", pdfOutputNameText name, "ruby-speech"], ["targets", table, "ruby-speech"]])))
       | resolvedPdfRubySpeech setting == SpeakRubyBase,
         isJust (resolvedPdfA setting) || isJust (resolvedPdfUa setting)
       ]
  where
    table = if resolvedPdfBase setting == PdfBaseScreen then "pdf-screen" else "pdf"

-- | The PDF of a project built from its files in memory (docs/adr/0199).
data BuildInMemory = BuildInMemory
  { -- | Nothing after an error
    bimPdf :: !(Maybe BS.ByteString),
    -- | after finishDiagnostics
    bimDiagnostics :: ![Diagnostic],
    -- | for renderJson
    bimSources :: !(Map FileId SourceInfo)
  }

{- | The PDF of a project from a table of its files, by their paths from
the root, normalised (docs/adr/0199): the build of golem build --target pdf
with the defaults, in one thread, reading the table only and writing
nothing. The PDF and the diagnostics are those of golem build --target pdf
--format json on the same files.
-}
buildPdfInMemory :: Map FilePath BS.ByteString -> IO BuildInMemory
buildPdfInMemory table = do
  let opts = (defaultOptions ".") {optFiles = memoryFiles table, optTargets = Just [TargetPdf], optParallel = False}
  (r, pdf, _, _) <- buildCore Nothing True opts
  pure (BuildInMemory ((\(bytes, _, _) -> bytes) <$> pdf) (brDiagnostics r) (brSources r))

{- | The build; with @inMemory@, the PDF is not written but returned with
its view (golem preflight, golem-cli ADR 0006).
-}
buildCore :: Maybe FontApproval -> Bool -> BuildOptions -> IO (BuildResult, Maybe InMemoryPdf, Maybe (SrcSpan, Sp), Maybe [Target])
buildCore approval inMemory opts = observeSpan (optTimings opts) PhaseBuild [] $ do
  (result, held, bleed, targets) <- buildCoreIn approval (if inMemory then PlacedInMemory else PlacedInBuild) opts
  pure (result, held >>= \case HeldPdf pdf -> Just pdf; HeldBook _ _ -> Nothing, bleed, targets)

-- | The stages of the evaluation in the phases of the report (root ADR 0801).
stageObserver :: Maybe TimingsObserver -> Maybe StageObserver
stageObserver obs
  | measuresStages obs = Just (StageObserver (\stage -> observeForced obs (phaseOf stage) []))
  | otherwise = Nothing
  where
    phaseOf = \case
      StageLoad -> PhaseEvaluateLoad
      StageExtensions -> PhaseEvaluateExtensions
      StageAssets -> PhaseEvaluateAssets
      StageStatic -> PhaseEvaluateStatic
      StageS0 -> PhaseEvaluateS0
      StageS1 -> PhaseEvaluateS1

{- | What the PDF for print of an evaluated book is set from (root ADR
0830), or the errors that stop it: those of the evaluation and those of the
layout that golem build finds before it lays the book out. What a
submission alone needs is not checked.
-}
printInput :: BuildOptions -> Evaluated -> IO (Either [Diagnostic] PdfInput)
printInput opts e = do
  hasStyle <- isPresent (optFiles opts) "style.toml"
  let project = evProject e
      diagFid = if hasStyle then evStyleFile e else projectManifestFile project
      locals = Map.elems (localStylesOf e)
      errorsOf = filter isError . map (adjustForProfile (optProfile opts))
      evaluated =
        errorsOf $
          evDiagnostics e
            <> maybeToList (rubySpeechConflict e TargetPdf)
            <> snd (runningVars e)
            <> maybe [] (chapterNoteDiagnostics (evStyle e) [TargetPdf] (diagnosticSources hasStyle e)) (evBook e)
            <> maybe [] (pageNumberingDiagnostics (evStyle e) [TargetPdf]) (evBook e)
  case evBook e of
    Just book | null evaluated -> do
      let textBook = withFrameMarkup book
          fileStyle = codeStyles (bookHasCode (docStyles e) textBook) (stFonts (evStyle e)) (evStyle e)
          requiredRoles = usedRoles fileStyle locals <> (\(_, roles, _) -> roles) (bookFontControls textBook)
      plans <- fontEmbeddingPlans (optFiles opts) diagFid (evStyle e) requiredRoles (bookFontFallbacks textBook) (`bookHasUnscopedFontText` textBook) ["pdf"]
      let (style, denied) = fromMaybe (evStyle e, []) (Map.lookup "pdf" plans)
          stops =
            errorsOf $
              denied
                <> styleLayoutDiagnostics diagFid (isJust (markStyle (optMarks opts))) (evStyle e) locals
                <> listNumberDiagnostics (lsNumbers (stLists (evStyle e))) (maybe False pageVertical (stPage (evStyle e))) book
                <> noteNumberDiagnostics True (evStyle e) book
      pure (if null stops then Right (pdfInputOf opts e {evStyle = style} diagFid book (evBibliography e)) else Left stops)
    _ -> pure (Left evaluated)

-- | 'buildCore' in the span of the build that the caller measures.
buildCoreIn :: Maybe FontApproval -> Placement -> BuildOptions -> IO (BuildResult, Maybe HeldPdf, Maybe (SrcSpan, Sp), Maybe [Target])
buildCoreIn approval placement opts0 = do
  let obs = optTimings opts0
  -- no force passes a mark of what an import could not convert, in dev either (root ADR 0834)
  let withForced r
        | Set.null (optForcePrint opts0) = r
        | otherwise = first (\e -> e {evDiagnostics = map unconvertedStops (evDiagnostics e)}) <$> r
  ev <- fmap withForced . observeSpan obs PhaseEvaluate [] $ evaluateProjectWithBookChecks (stageObserver obs) (Just (staticBookDiagnostics (optTargets opts0))) (optFiles opts0) Map.empty (optProfile opts0) (optRoot opts0)
  case ev of
    Left f -> do
      let report = finishWithOptions opts0 Set.empty Set.empty
      pure (BuildResult (settleUnwritten approval placement opts0 (mkSpan (FileId 0) 0 0) report (fromMaybe [] (optTargets opts0)) [] (pfDiagnostics f)) (pfSources f) [], Nothing, Nothing, fmap (filter (not . isNamedPdf)) (optTargets opts0))
    Right (e, static) -> buildEvaluated approval placement opts0 e static

{- | 'buildCoreIn' from the evaluation on: the outputs of an evaluated book,
with the findings of 'staticBookDiagnostics' of it.
-}
buildEvaluated :: Maybe FontApproval -> Placement -> BuildOptions -> Evaluated -> [Diagnostic] -> IO (BuildResult, Maybe HeldPdf, Maybe (SrcSpan, Sp), Maybe [Target])
buildEvaluated approval placement opts0 e static = do
  let project = evProject e
      finish = finishWithOptions opts0 (manifestSilencedNotices (projectManifest project)) (manifestSilencedInfo (projectManifest project))
      reportWithStatic diagnostics = finish (static <> withoutBookDuplicates early diagnostics)
      -- G08136 at the manifest for a requested target left unwritten (root ADR 0620)
      reportWritten = settleUnwritten approval placement opts0 (mkSpan (projectManifestFile project) 0 0) reportWithStatic targets
      early = Map.fromListWith (+) [(bookFindingKey d, 1 :: Int) | d <- static]
      requested = fromMaybe (targetsOf (projectManifest project)) (optTargets opts0)
      -- without --target, the Markdown too when the manifest declares it (root ADR 0606)
      targets = nub (if requested == allTargets then allTargets <> [TargetMarkdown | tgMarkdown (manifestTargets (projectManifest project))] else requested)
      named = [(name, resolvedOutput e name) | TargetNamedPdf name <- targets]
      unknown = [name | (name, Nothing) <- named]
      settings = Map.fromList [(name, setting) | (name, Just (Right setting)) <- named]
      outputFailures =
        [ forNamedPdf name (diagnostic "G03001" Error (namedPdfSite project name "pdf-version") message)
        | (name, Just (Left message)) <- named
        ]
      unknownFailures =
        [ forNamedPdf name (diagnostic "G03001" Error (mkSpan (projectManifestFile project) 0 0) "manifest.toml に名前付き PDF の定義がありません")
        | name <- unknown
        ]
      baseFor t = case t of
        TargetNamedPdf name -> maybe t (baseTarget . resolvedPdfBase) (Map.lookup name settings)
        _ -> t
      bases = map baseFor targets
      declared = manifestTargets (projectManifest project)
      -- The ordinary CLI check also validates a configured screen version.
      checkAll = optCheckOnly opts0 && maybe True (== allTargets) (optTargets opts0)
      versionTargets = targets <> [TargetPdfScreen | checkAll, isJust (tgPdfScreen declared), TargetPdfScreen `notElem` targets]
      versionConflicts = [(t, d) | t <- versionTargets, Just d <- [pdfVersionConflict e t]]
      speechConflicts = [(t, d) | t <- versionTargets, Just d <- [rubySpeechConflict e t]]
      -- the crop marks are those of the PDF for print; the PDF for the screen has none (root ADR 0431)
      opts = if TargetPdf `elem` bases then opts0 else opts0 {optMarks = NoMarks}
      pdfAny = any isPdfTarget targets
      staticPdf =
        [d | pdfAny, d <- pdfStaticDiagnostics e]
          <> [d | TargetPdf `elem` targets, isNothing (lookup TargetPdf versionConflicts), d <- evPdfaIntentDiagnostics e]
      staticKey d = (diagCode d, diagSpan d)
      staticSites = Set.fromList (map staticKey staticPdf)
      mergePdf ds = staticPdf <> filter (\d -> isJust (lookup "target" (diagFacts d)) || Set.notMember (staticKey d) staticSites) ds
  hasStyle <- isPresent (optFiles opts) "style.toml"
  let styleFid = evStyleFile e
      infos = diagnosticSources hasStyle e
      -- where diagnostics about style.toml point (golem-driver ADR 0016)
      diagFid = if hasStyle then styleFid else projectManifestFile project
      bleed = Just (mkSpan diagFid 0 0, maybe 0 pageBleed (stPage (evStyle e)))
      -- G07002, and what style.toml decides of the layout (G07001, G07155 to G07159, G07025; golem-driver ADR 0016, root ADR 0547)
      marksDiags =
        cropMarkDiagnostics opts e diagFid bases
          <> (if pdfAny then styleLayoutDiagnostics diagFid (isJust (markStyle (optMarks opts))) (evStyle e) (Map.elems (localStylesOf e)) else [])
      -- what stops the PDF for the screen: the layout without the crop marks of the PDF for print (root ADR 0431)
      screenStops = if isJust (markStyle (optMarks opts)) then styleLayoutDiagnostics diagFid False (evStyle e) (Map.elems (localStylesOf e)) else marksDiags
      -- no PDF with --force-print of a book whose fonts ktav checks: this build checks none (root ADR 0798)
      forcedUnchecked =
        [ diagnostic "G08126" Error (mkSpan (projectManifestFile project) 0 0) "フォントの使用を ktav で確かめる本では、--force-print で PDF を書けません"
        | not (Set.null (optForcePrint opts0)),
          not (heldPlacement placement),
          manifestCheckFontLicenses (projectManifest project)
        ]
      -- G07128: reported, but it holds back neither the layout nor, in dev, the PDF (docs/adr/0389)
      sidenoteDiags = if pdfAny then pdfSidenoteIndents opts e diagFid else []
  -- the files of style.toml, for the targets that use them (golem-project ADR 0004)
  missing <- missingStyleFiles (optFiles opts) (evStyle e)
  -- without code in the book, the role code is not used (golem-driver ADR 0017)
  let -- what the fonts are looked for in: with a PDF, the markup of the frames too (root ADR 0809)
      textBook = (if pdfAny then withFrameMarkup else id) <$> evBook e
      fileStyle = maybe id (\b -> codeStyles (bookHasCode (docStyles e) b) (stFonts (evStyle e))) textBook (evStyle e)
      locals = Map.elems (localStylesOf e)
      present = (`Map.notMember` missing)
      presentFonts fr =
        fr
          { frJa = mfilter present (frJa fr),
            frLatin = mfilter present (frLatin fr),
            frIpa = mfilter present (frIpa fr),
            frUnicodeFonts = filter (present . ufFont) (frUnicodeFonts fr)
          }
  let requiredRoles = usedRoles fileStyle locals <> maybe [] ((\(_, roles, _) -> roles) . bookFontControls) textBook
  plans <-
    fontEmbeddingPlans
      (optFiles opts)
      diagFid
      (evStyle e)
      requiredRoles
      (maybe [] bookFontFallbacks textBook)
      (\target -> maybe True (bookHasUnscopedFontText target) textBook)
      (nub (mapMaybe (targetEmbedding declared . baseFor) targets))
  let styleFor = fst . planFor
      fontErrorsFor = snd . planFor
      planFor t = fromMaybe (evStyle e, []) (targetEmbedding declared (baseFor t) >>= (`Map.lookup` plans))
      layoutStops t = case baseFor t of
        TargetPdf -> marksDiags
        TargetPdfScreen -> screenStops
        _ -> []
      readPresentFont p = do
        resolved <- filesResolve (optFiles opts) p
        case resolved of
          Left _ -> pure Nothing
          Right rel -> either (\(_ :: IOException) -> Nothing) Just <$> try (filesRead (optFiles opts) rel)
  perTarget <- forM targets $ \t -> do
    let selected = fileStyle {stFonts = stFonts (styleFor t)}
        denied = fontErrorsFor t
    fontDiags <- case targetEmbedding declared (baseFor t) of
      Just "pdf" | null denied -> pdfFontDiagnostics (optFiles opts) diagFid [(r, presentFonts fr) | (r, fr) <- pdfFontRoles selected locals]
      Just mode | mode `elem` ["html", "epub"], null denied -> fontClashDiagnostics (optFiles opts) diagFid selected missing
      _ -> pure []
    -- G08021: pinned SHA-256 mismatch on font files (root ADR 0718)
    hashDiags <- case targetEmbedding declared (baseFor t) of
      Just "pdf" | null denied -> fontHashDiagnostics diagFid (evStyleText e) True (pdfFontRoles selected locals) readPresentFont
      Just mode | mode `elem` ["html", "epub"], null denied -> fontHashDiagnostics diagFid (evStyleText e) False (Map.toAscList (stFonts selected)) readPresentFont
      _ -> pure []
    let outside = outsideStyleFileDiagnostics diagFid (evStyle e) missing
        fileDiagnostics style = outside <> if null denied then targetFileDiagnostics diagFid (evStyleText e) declared style locals missing (fontDiags <> hashDiags) (baseFor t) else denied
        -- a named PDF reports its own declarations, intent and layout stops under its name (root ADR 0689)
        files = case t of
          TargetNamedPdf name ->
            [ forNamedPdf name d
            | Just setting <- [Map.lookup name settings],
              d <- namedDeclarationDiagnostics project name setting <> fileDiagnostics selected {stIntent = resolvedPdfIntent setting} <> layoutStops t
            ]
          _ -> fileDiagnostics selected
        hideErrors =
          [ unsupportedHide (T.pack (show t)) sp
          | not (isPdfTarget t),
            -- The CLI check inspects all targets without requesting output.
            not (optCheckOnly opts && requested == allTargets) || t `elem` targetsOf (projectManifest project),
            book <- maybe [] pure (evBook e),
            (sp, _) <- pageHides (automaticToc book)
          ]
        ds = files <> [d | isPdfTarget t, d <- fontDiags <> hashDiags] <> hideErrors
    pure (t, map (adjustForProfile (optProfile opts)) ds)
  let fileDiags = nub (forcedUnchecked <> outputFailures <> map snd (versionConflicts <> speechConflicts) <> concatMap snd perTarget)
      checkHide = optCheckOnly opts && pdfAny && maybe False (not . null . pageHides) (evBook e)
      -- G07001, G07155 to G07159, G07002 and G07025 stop the PDF before it is laid out; the other targets are written
      canWrite t = case t of
        TargetNamedPdf name -> Map.member name settings
        _ -> isNothing (lookup t (versionConflicts <> speechConflicts)) && null (layoutStops t)
      writable = [t | null forcedUnchecked, (t, ds) <- perTarget, canWrite t, not (hasErrors ds)]
      -- the variables of the running heads, after S0, only for the PDF (golem-driver ADR 0022)
      evDiags =
        evDiagnostics e
          <> (if pdfAny then snd (runningVars e) else [])
          <> maybe [] (chapterNoteDiagnostics (evStyle e) targets infos) (evBook e)
          <> maybe [] (pageNumberingDiagnostics (evStyle e) targets) (evBook e)
          <> maybe [] (unnamedPageDiagnostics targets) (evBook e)
          <> editionDiagnostics opts0 e
  unless (optCheckOnly opts || heldPlacement placement || isJust approval) $
    forM_ [t | (t, ds) <- perTarget, any embeddingFailure ds] $ \t ->
      unless (any isConcealedSource (Map.elems infos)) $ do
        unsafe <- unsafeOutputDirs opts (optRoot opts) [t]
        when (null unsafe) (cleanDir (optRoot opts </> outputDirOf opts t))
  case evBook e of
    _
      | not (null unknownFailures) ->
          pure (BuildResult (reportWithStatic (evDiags <> unknownFailures <> fileDiags)) infos [], Nothing, bleed, Just [])
    Just book
      | not (hasErrors (finish evDiags)) && not (optCheckOnly opts) -> do
          -- G08014 stops HTML and EPUB, which copy SVG figures as they are (docs/adr ADR 0039)
          -- and G08102, a figure of the source where they put the images of plugins (docs/adr/0123)
          activeDiags <-
            if any (`elem` writable) [TargetHtml, TargetEpub]
              then do
                let webBook = automaticToc book
                svgDiags <- if isJust (figureColor (evStyle e)) then pure [] else activeContentDiagnostics (optFiles opts) webBook
                pure (pluginImagePathDiagnostics webBook <> drawingWebDiagnostics webBook <> svgDiags)
              else pure []
          let webWritable = [t | t <- writable, null activeDiags || t `notElem` [TargetHtml, TargetEpub]]
              -- a list number its format cannot write stops every target (golem-driver ADR 0013)
              listDiags = listNumberDiagnostics (lsNumbers (stLists (evStyle e))) (maybe False pageVertical (stPage (evStyle e))) book <> noteNumberDiagnostics (all isPdfTarget targets) (evStyle e) book
          (written, outDiags, pdf) <-
            if isJust approval && webWritable /= targets
              then pure ([], listDiags, Nothing)
              else
                if null listDiags || null webWritable
                  then writeTargets approval placement opts e diagFid book missing styleFor settings webWritable
                  else pure ([], listDiags, Nothing)
          -- what stopped the PDF for the screen alone is reported too (root ADR 0620)
          let screenDiags = [d | TargetPdfScreen `elem` targets, d <- screenStops, d `notElem` marksDiags]
          pure (BuildResult (reportWritten written (evDiags <> fileDiags <> marksDiags <> screenDiags <> sidenoteDiags <> activeDiags <> mergePdf outDiags)) infos written, pdf, bleed, Just targets)
    _ -> do
      {- G07144 of golem check, which does not lay out the book: its paragraphs of fit-characters composed (root ADR 0466);
      G07147 and G07146 with them, of a book with a [distribute] too (root ADR 0491) -}
      checkPdfDiags <- case evBook e of
        Just book
          | optCheckOnly opts,
            pdfAny,
            any (\t -> isPdfTarget t && null (fontErrorsFor t)) targets,
            not (hasErrors (finish evDiags)),
            null marksDiags,
            let checkFit = any (any (isJust . psFitCharacters) . Map.elems) (stParaStyles (evStyle e) : map lsParaStyles locals) || bookHasInline isDistribute (withFrameMarkup book)
                -- the nested kagi brackets of "short" too: G08138 (root ADR 0632)
                checkFonts = bookHasInline isInlineFontControl (withFrameMarkup book) || compNestedKagiShort (stComposition (styleFor TargetPdf)),
            checkHide || checkFit || checkFonts -> do
              let input = pdfInputOf opts e {evStyle = styleFor TargetPdf} diagFid book (evBibliography e)
              fitDiags <- if checkFit then fitCharacterDiagnostics (optFonts opts) input else pure []
              inlineDiags <- if checkFonts then inlineFontDiagnostics (optFonts opts) input else pure []
              hideDiags <-
                if checkHide
                  then do
                    let printPdf = TargetPdf `elem` targets
                        screenUa = if TargetPdfScreen `elem` targets then Just (join (tgPdfScreen declared)) else Nothing
                    result <- renderPdfOutputsWithDiagnostics printPdf screenUa [] golemVersion (optFonts opts) input
                    pure (fromLeft [] result)
                  else pure []
              pure (fitDiags <> inlineDiags <> hideDiags)
        _ -> pure []
      checkWebDiags <- case automaticToc <$> evBook e of
        Just book
          | optCheckOnly opts,
            any (`elem` targets) [TargetHtml, TargetEpub],
            not (hasErrors (finish evDiags)),
            bookHasInline isWebFontControl book || any (hasWebAxisDefaults . styleFor) targets -> do
              reports <- forM [t | t <- writable, t `elem` [TargetHtml, TargetEpub]] $ \t -> do
                let embed = isJust (targetEmbedding declared t)
                    current = e {evStyle = styleFor t}
                    render = if t == TargetHtml then renderHtml else renderXhtml
                config <- webConfig opts current diagFid missing book Map.empty embed
                pure (siteDiagnostics (render config (projectFiles project) book))
              pure (nub (concat reports))
        _ -> pure []
      -- the notices of the lint rules that golem check reports too (root ADR 0647)
      let lintNotices = if optCheckOnly opts then checkNotices e else []
      pure (BuildResult (reportWritten [] (evDiags <> lintNotices <> fileDiags <> marksDiags <> sidenoteDiags <> mergePdf (checkPdfDiags <> filter (`notElem` checkPdfDiags) checkWebDiags))) infos [], Nothing, bleed, Just targets)

{- | The PDF for print of an evaluated book with the files beside it, not
written, with the diagnostics of a build that writes it; the files are
missing after an error of the layout (root ADR 0896).
-}
buildForCaller :: Reuse BookState -> BuildOptions -> Evaluated -> IO (BuildResult, Maybe (BookOutput, Maybe BookState))
buildForCaller reuse opts0 e = do
  hasStyle <- isPresent (optFiles opts) "style.toml"
  let project = evProject e
      source = if hasStyle then evStyleFile e else projectManifestFile project
      static = staticBookDiagnostics (optTargets opts) project (evStyle e) source (Map.map (usageOverrides . erUsage) (evResults e))
  (result, held, _, _) <- buildEvaluated Nothing (PlacedForCaller reuse) opts e static
  pure (result, held >>= \case HeldBook made after -> Just (made, after); HeldPdf _ -> Nothing)
  where
    opts = opts0 {optTargets = Just [TargetPdf], optSourceMap = True, optCheckOnly = False}

-- | The reported diagnostics, with G08136 when a build that writes left a requested target unwritten (root ADR 0620).
settleUnwritten :: Maybe FontApproval -> Placement -> BuildOptions -> SrcSpan -> ([Diagnostic] -> [Diagnostic]) -> [Target] -> [FilePath] -> [Diagnostic] -> [Diagnostic]
settleUnwritten approval placement opts at report targets written ds
  | optCheckOnly opts || heldPlacement placement = report ds
  | otherwise = case unwrittenTargetDiagnostics (outputDirOf opts) at outputRoot targets written (report ds) of
      [] -> report ds
      unwritten -> report (ds <> unwritten)
  where
    -- the root where the outputs are written: the stage of a build with font approval (root ADR 0591)
    outputRoot = maybe (optRoot opts) approvalStage approval

{- | The profile, then the notices silenced by the manifest or by --no-notices
(golem-syntax ADR 0002), then the infos of silence-info, and every info
without --verbose (docs/adr 0104).
-}
finishWithOptions :: BuildOptions -> Set.Set DiagnosticCode -> Set.Set DiagnosticCode -> [Diagnostic] -> [Diagnostic]
finishWithOptions opts silenced silencedInfo =
  finishDiagnostics (optProfile opts) (if optNoNotices opts then Nothing else Just silenced) silencedInfo (optVerbose opts)

-- | What the book of an edition and that of manifest.toml have apart (root ADR 0848).
editionDiagnostics :: BuildOptions -> Evaluated -> [Diagnostic]
editionDiagnostics opts e = foldMap (\edition -> editionNotices (Map.map (usageOverrides . erUsage) (evResults e)) edition (evProject e)) (optEdition opts)

-- | The sources of the diagnostics; style.toml is one when it exists (golem-project ADR 0004, G07002).
diagnosticSources :: Bool -> Evaluated -> Map FileId SourceInfo
diagnosticSources hasStyle e =
  (if hasStyle then Map.insert (evStyleFile e) (SourceInfo "style.toml" (mkLineIndex (evStyleText e))) else id)
    (withEvaluatedSources e (sourceInfos (evProject e)))

-- | Reject PDF 2.0 with a conformance declaration of the selected output.
pdfVersionConflict :: Evaluated -> Target -> Maybe Diagnostic
pdfVersionConflict e target
  | target `elem` [TargetPdf, TargetPdfScreen],
    pdfVersionFor declared screen == Pdf20,
    not (null blockers),
    Just site <- manifestValueSpan (projectManifestFile project) (projectManifestText project) ["targets", table, "pdf-version"] =
      Just (diagnostic "G03001" Error site ("PDF 2.0 の pdf-version は " <> T.intercalate "、" blockers <> " と一緒に指定できません"))
  | otherwise = Nothing
  where
    project = evProject e
    declared = manifestTargets (projectManifest project)
    screen = target == TargetPdfScreen
    table = if screen then "pdf-screen" else "pdf"
    ua = if screen then join (tgPdfScreen declared) else tgPdfUa declared
    blockers =
      ["pdfa" | not screen && isJust (tgPdfA declared)]
        <> ["pdfua" | isJust ua]
        <> ["style.toml の intent" | not screen && isJust (stIntent (evStyle e))]

-- | Reject ruby-speech = "base" with a conformance declaration of the selected output (root ADR 0888).
rubySpeechConflict :: Evaluated -> Target -> Maybe Diagnostic
rubySpeechConflict e target
  | target `elem` [TargetPdf, TargetPdfScreen],
    rubySpeechFor declared screen == SpeakRubyBase,
    declares =
      Just (rubySpeechError (fromMaybe (mkSpan fid 0 0) (manifestValueSpan fid (projectManifestText project) ["targets", if screen then "pdf-screen" else "pdf", "ruby-speech"])))
  | otherwise = Nothing
  where
    project = evProject e
    fid = projectManifestFile project
    declared = manifestTargets (projectManifest project)
    screen = target == TargetPdfScreen
    declares
      | screen = isJust (join (tgPdfScreen declared))
      | otherwise = isJust (tgPdfA declared) || isJust (tgPdfUa declared)

rubySpeechError :: SrcSpan -> Diagnostic
rubySpeechError site = diagnostic "G03449" Error site "pdfa か pdfua を宣言した PDF では、ruby-speech に \"base\" を書けません"

{- | The same condition may recur at the same source site when a chapter is
reused. Remove only as many later reports as the source pass supplied.
-}
withoutBookDuplicates :: Map (DiagnosticCode, SrcSpan, Text) Int -> [Diagnostic] -> [Diagnostic]
withoutBookDuplicates early ds | Map.null early = ds
withoutBookDuplicates _ [] = []
withoutBookDuplicates early (d : ds) =
  let key = bookFindingKey d
   in case Map.lookup key early of
        Just 1 -> withoutBookDuplicates (Map.delete key early) ds
        Just n -> withoutBookDuplicates (Map.insert key (n - 1) early) ds
        Nothing -> d : withoutBookDuplicates early ds

bookFindingKey :: Diagnostic -> (DiagnosticCode, SrcSpan, Text)
bookFindingKey d = (diagCode d, diagSpan d, diagMessage d)

isDistribute :: InlineF r -> Bool
isDistribute Distribute {} = True
isDistribute _ = False

isInlineFontControl :: InlineF r -> Bool
isInlineFontControl VariationGlyph {} = True
isInlineFontControl DirectCid {} = True
isInlineFontControl value = isFontAxes value

isFontAxes :: InlineF r -> Bool
isFontAxes FontAxes {} = True
isFontAxes _ = False

isWebGlyphControl :: InlineF r -> Bool
isWebGlyphControl VariationGlyph {} = True
isWebGlyphControl OpenTypeFeatures {} = True
isWebGlyphControl _ = False

isWebFontControl :: InlineF r -> Bool
isWebFontControl inline = isWebGlyphControl inline || isFontAxes inline

-- | Find inline commands before running the PDF checks that need layout.
bookHasInline :: (forall r. InlineF r -> Bool) -> Book -> Bool
bookHasInline matches book = any (any block . docBlocks) (bookTexts book)
  where
    block :: Block -> Bool
    block (Block _ _ _ b) = case b of
      Paragraph _ is -> any inline is
      Heading _ a is -> any inline is || maybe False (any inline) (haTocTitle a)
      BulletList items -> any (any block . itemBlocks) items
      OrderedList items -> any (any block . itemBlocks) items
      DefList gs -> any (\g -> any (any inline) (dgTerms g) || any (any block) (dgDefs g)) gs
      TableBlock t -> any (any inline) (fromMaybe [] (tableCaption t) : tableHeader t <> concat (tableRows t))
      CodeBlock c -> maybe False (any inline) (codeCaption c)
      FigureBlock f -> any block (figCaption f)
      FrameBlock _ bs -> any block bs
      QuoteBlock bs -> any block bs
      TocBlock _ bs -> any block bs
      _ -> False
    inline :: InlineF r -> Bool
    inline x =
      matches x || case x of
        Distribute _ _ xs -> any inline xs
        Boxed _ _ xs -> any inline xs
        OpenTypeFeatures _ _ _ xs -> any inline xs
        FontAxes _ _ _ xs -> any inline xs
        FontFallback _ _ xs -> any inline xs
        Outlined _ xs -> any inline xs
        Ruby _ _ a -> any inline (raBase a)
        Kenten _ _ xs -> any inline xs
        Color _ _ xs -> any inline xs
        CharStyle _ _ xs -> any inline xs
        Link _ _ xs -> any inline xs
        Lang _ _ xs -> any inline xs
        Resolved _ _ _ xs -> any inline xs
        Note _ _ _ bs -> any block bs
        Sidenote _ _ _ bs -> any block bs
        Endnote _ _ _ bs -> any block bs
        Cite _ items -> any inline (citeInlines items)
        ChannelItem _ c -> any inline (ciBody c)
        IndexMark _ e -> any (any inline) (ieTerms e)
        _ -> False

{- | G08102 (docs/adr/0123): a figure of the source whose image HTML and
EPUB copy (its web image, or itself) would be written under
images/golem-plugin/, where they put the images plugins make. One for
each figure, at its block.
-}
pluginImagePathDiagnostics :: Book -> [Diagnostic]
pluginImagePathDiagnostics book =
  [ diagnostic "G08102" Error sp ("図版の画像の出力のパスが、プラグインの画像を置くフォルダ images/golem-plugin と重なります: " <> path)
  | Document _ bs <- bookDocs book,
    Block sp _ _ (FigureBlock f) <- allFigures bs,
    Just path <- [figWeb f <|> figureFileSource (figSource f)],
    Right rel <- [normalizeRelative (T.unpack path)],
    "images/golem-plugin/" `isPrefixOf` rel
  ]

-- | Layout drawings are native PDF figures, not files for the web targets.
drawingWebDiagnostics :: Book -> [Diagnostic]
drawingWebDiagnostics book =
  [ diagnostic "G08118" Error sp "レイアウト IR の図版は HTML と EPUB に出力できません"
  | Document _ bs <- bookDocs book,
    Block sp _ _ (FigureBlock f) <- allFigures bs,
    Just src <- [figureFileSource (figSource f)],
    Map.member src (bookDrawings book)
  ]

{- | G08014 (docs/adr ADR 0039): the SVG files that HTML and EPUB copy (a
figure or its @web@ image, also inside lists) with active content, and
G08010 for those that cannot be read (root ADR 0547); each file is read once, and each @figure that uses
it gets its own diagnostic at its block. Files that are missing or
outside the root are left to the diagnostics about paths.
-}
activeContentDiagnostics :: Files -> Book -> IO [Diagnostic]
activeContentDiagnostics files book = do
  let figures = [(sp, webSource f) | Document _ bs <- bookDocs book, Block sp _ _ (FigureBlock f) <- allFigures bs, ".svg" `T.isSuffixOf` T.toLower (webSource f)]
  checked <- forM (nub (map snd figures)) $ \path -> case Map.lookup path (bookImages book) of
    -- an image a plugin made (docs/adr/0123)
    Just bytes -> pure (path, activeDiagnostic path (activeContent bytes))
    Nothing -> do
      resolved <- filesResolve files (T.unpack path)
      case resolved of
        Right rel -> (path,) . activeDiagnostic path . activeContent <$> filesRead files rel
        Left _ -> pure (path, Nothing)
  let messages = Map.fromList checked
  pure [diagnostic code Error sp msg | (sp, path) <- figures, Just (Just (code, msg)) <- [Map.lookup path messages]]

{- | G03027 (golem-driver ADR 0026): numbers per file meet in the list of a
chapter of two files or more with notes in two of them, when a target
gathers the notes at the end of the chapter: HTML, EPUB and plain text
always, the PDF with placement = "chapter-end". It points at the first
note of the second file with notes and names the first file of the
chapter.
-}
chapterNoteDiagnostics :: Style -> [Target] -> Map FileId SourceInfo -> Book -> [Diagnostic]
chapterNoteDiagnostics style targets infos book =
  [ diagnostic "G03027" Warning sp ("章末の注の番号が章の中で重なります（" <> pathOf f0 <> "）。[notes] の numbering を \"chapter\" にしてください")
  | stNotesNumbering style == NumberPerFile && gathered,
    ch@(Document f0 _ : _ : _) <- bookChapters book,
    (_ : ((sp, _, _) : _) : _) <- [filter (not . null) (map documentNotes ch)]
  ]
    -- the endnotes, gathered in every target, by the same rule (root ADR 0412)
    <> [ diagnostic "G03027" Warning sp ("章末の注の番号が章の中で重なります（" <> pathOf f0 <> "）。[endnotes] の numbering を \"chapter\" にしてください")
       | stNotesNumbering (endnoteStyle style) == NumberPerFile,
         ch@(Document f0 _ : _ : _) <- bookChapters book,
         (_ : ((sp, _, _) : _) : _) <- [filter (not . null) (map documentEndnotes ch)]
       ]
  where
    gathered = any (`elem` targets) [TargetHtml, TargetEpub, TargetText, TargetMarkdown] || (any isPdfTarget targets && stNotesPlacement style == PlaceChapterEnd)
    pathOf f = maybe "" (T.pack . siPath) (Map.lookup f infos)

{- | G03259 (docs/adr/0383): notes numbered per page, and a target without
fixed pages (HTML, EPUB, plain text), which numbers them in the order of
the book. Once, at the first note or sidenote of the book; none for a
book without them.
-}
pageNumberingDiagnostics :: Style -> [Target] -> Book -> [Diagnostic]
pageNumberingDiagnostics style targets book
  | stNotesNumbering style /= NumberPerPage || not (any (`elem` targets) [TargetHtml, TargetEpub, TargetText, TargetMarkdown]) = []
  | otherwise =
      take 1 [pageNumberingAt sp | (_, _, sp) <- bookNoteSites book]

pageNumberingAt :: SrcSpan -> Diagnostic
pageNumberingAt sp = diagnostic "G03259" Warning sp "[notes] の numbering = \"page\" は、ページを持たない出力（HTML、EPUB、プレーンテキスト）では使えないので、注に本の通し番号を振ります"

{- | G04108 (root ADR 0858): a [ref-page] that writes nothing in a target
without pages (HTML, EPUB, plain text), once for each reference.
-}
unnamedPageDiagnostics :: [Target] -> Book -> [Diagnostic]
unnamedPageDiagnostics targets book =
  [ diagnostic "G04108" Warning sp ("ページを持たない出力（HTML、EPUB、プレーンテキスト）で、ページの参照に書く題も番号もありません: " <> label)
  | any (`elem` targets) [TargetHtml, TargetEpub, TargetText],
    (sp, label) <- bookUnnamedPages book
  ]

{- | Checks that can be proved from the manuscript and the selected targets.
Filters can change these observations, so a book with a filter or a book
filter (root ADR 0610) uses the IR checks.
-}
staticBookDiagnostics :: Maybe [Target] -> Project -> Style -> FileId -> Map FileId Overrides -> [Diagnostic]
staticBookDiagnostics selected project style styleSource overrides
  | not (null (manifestFilters manifest)) || not (null (manifestBookFilters manifest)) = []
  | otherwise = numbers <> blanks <> headingJumps <> codeFontNoticeWhen styleSource style (pdf && any hasCode blocks) <> mathFontDiagnosticsWhen styleSource style (pdf && any hasMath blocks)
  where
    manifest = projectManifest project
    targets = fromMaybe (targetsOf manifest) selected
    declared = manifestTargets manifest
    pdf = any isPdfTarget targets
    pdfua = (TargetPdf `elem` targets && isJust (tgPdfUa declared)) || (TargetPdfScreen `elem` targets && isJust (join (tgPdfScreen declared)))
    web = any (`elem` targets) [TargetHtml, TargetEpub, TargetText, TargetMarkdown]
    source fid = case Map.lookup fid (projectSources project) of
      Just sf | not (hasErrors (sfSyntaxDiagnostics sf)) -> Just (snd (fileHeader (A.fileBlocks (sfAst sf))))
      _ -> Nothing
    chapters = zip [0 :: Int ..] (projectChapters project)
    blocks = concatMap fileBlocks chapters
    fileBlocks (index, (fid, _)) = [((index, fid), b) | b <- maybe [Nothing] (map Just) (source fid)]
    builtin space name sp = callsBuiltin (Map.findWithDefault noOverrides (spanFile sp) overrides) space name (spanStart sp)
    plain (A.Located _ i) = case i of
      A.Text _ -> True
      A.Escaped _ -> True
      A.SoftBreak -> True
      A.HardBreak -> True
      _ -> False
    hasCode (_, b) = maybe False writtenCode b
    writtenCode (A.Located _ node) = case node of
      A.CodeBlock _ [] _ -> True
      A.Paragraph xs -> any isCode xs
      A.Heading _ xs -> any isCode xs
      A.BulletList items -> any (any writtenCode) items
      A.OrderedList items -> any (any writtenCode) items
      A.DefList groups -> any (\(A.DefGroup terms defs) -> any (any isCode) terms || any (any writtenCode) defs) groups
      A.Table _ headers rows -> any (any isCode) (headers <> concat rows)
      _ -> False
    isCode (A.Located sp (A.Command (A.Located _ "code") [] [body])) = all plain body && builtin InlineSpace "code" sp
    isCode _ = False
    hasMath (_, b) = maybe False writtenMath b
    writtenMath (A.Located sp node) = case node of
      A.BlockCommand (A.Located _ name) _ _ _
        | name `elem` ["equation", "equation*", "align", "align*", "gather", "gather*"],
          builtin BlockSpace name sp ->
            True
      A.Paragraph xs -> any isMathInline xs
      A.Heading _ xs -> any isMathInline xs
      A.BulletList items -> any (any writtenMath) items
      A.OrderedList items -> any (any writtenMath) items
      A.DefList groups -> any (\(A.DefGroup terms defs) -> any (any isMathInline) terms || any (any writtenMath) defs) groups
      A.Table _ headers rows -> any (any isMathInline) (headers <> concat rows)
      A.Attributed attributes target -> any captionMath attributes || any writtenMath target || any (mathFence attributes) target
      _ -> False
    -- the fence after @math (root ADR 0784)
    mathFence attributes (A.Located _ node) = case node of
      A.CodeBlock lang args _
        | or [True | A.Located _ (A.BlockCommand (A.Located _ "math") _ _ _) <- attributes] -> case A.locValue <$> lang of
            Just "tikz" -> or [any isMathInline is | A.Located _ (A.Keyword _ (A.CaptionArg is)) <- args]
            _ -> maybe True ((`elem` ["tex", "math"]) . A.locValue) lang
      _ -> False
    captionMath (A.Located _ node) = case node of
      A.BlockCommand (A.Located _ name) args _ _
        -- a caption, and the short title of a heading (root ADR 0791)
        | name `elem` ["caption", "toc-title"] -> or [isMathInline i | A.Located _ (A.Positional (A.CommandArg i)) <- args]
      _ -> False
    isMathInline (A.Located _ (A.MathInline _)) = True
    isMathInline (A.Located _ (A.TikzInline _ body _)) = tikzHasMath (map A.locValue body)
    isMathInline _ = False
    numbers
      | web && stNotesNumbering style == NumberPerPage = maybe [] ((: []) . pageNumberingAt) (firstNote blocks)
      | otherwise = []
    firstNote [] = Nothing
    firstNote ((_, Just (A.Located _ (A.Paragraph xs))) : rest) = findNote xs (firstNote rest)
    firstNote ((_, Just b) : rest)
      | knownContent b = firstNote rest
    firstNote _ = Nothing
    findNote [] later = later
    findNote (i@(A.Located sp node) : xs) later = case node of
      A.Command (A.Located _ name) [] [body]
        | name `elem` ["note", "sidenote"], all plain body, builtin InlineSpace name sp -> Just sp
      _ | plain i -> findNote xs later
      _ -> Nothing
    headingJumps
      | pdfua = headings (Just 0) blocks
      | otherwise = []
    headings _ [] = []
    headings previous ((_, Just b@(A.Located sp node)) : rest) = case node of
      A.Heading level xs
        | all plain xs ->
            maybe [] (\before -> headingLevelJump before level sp) previous <> headings (Just level) rest
      _ | knownContent b || isPlainParagraph b -> headings previous rest
      _ -> headings Nothing rest
    headings _ (_ : rest) = headings Nothing rest
    knownContent (A.Located sp node) = case node of
      A.CodeBlock _ [] _ -> True
      A.Separator name -> isFixedSeparator name
      A.SetVar {} -> builtin BlockSpace "set" sp
      A.Heading _ xs -> all plain xs
      A.BlockCommand (A.Located _ "import") _ _ [] -> True
      _ -> False
    isFixedSeparator name = case separatorDef name of
      Just SeparatorFunction {} -> False
      _ -> True
    separatorDef name
      | name == "default" = Just (Map.findWithDefault (SeparatorBlank 1) name (stSeparators style))
      | otherwise = Map.lookup name (stSeparators style)
    isPlainParagraph (A.Located _ (A.Paragraph xs)) = all plain xs
    isPlainParagraph _ = False
    -- Use the S0 and S1 blank-line rules on the subset whose emitted
    -- blocks and run separators are known, including chapter boundaries.
    blanks = case stPage style >>= pageGrid of
      Just grid ->
        [ d
        | section <- blankSections True (concatMap projectBlank blocks),
          let docs = mapMaybe blankDocument (groupBy (\left right -> fst left == fst right) section),
          d <- snd (droppedBlankLines (fromIntegral (gridLines grid)) docs),
          diagCode d == DiagnosticCode "G04011"
        ]
      Nothing -> []
    projectBlank (fid, Just b) = case blankBlock b of
      Nothing -> [Nothing]
      Just bs -> map (Just . (fid,)) bs
    projectBlank (_, Nothing) = [Nothing]
    -- An unknown block can change the count or reporting unit of a run
    -- touching it. Other runs in the same manuscript are still definite.
    blankSections _ [] = []
    blankSections leftKnown input =
      let (section, rest) = span isJust input
          ls = catMaybes section
          trim = dropWhile (not . hardBoundary . snd)
          boundedLeft = if leftKnown then ls else trim ls
          bounded = if null rest then boundedLeft else reverse (trim (reverse boundedLeft))
       in bounded : case rest of
            [] -> []
            _ : more -> blankSections False more
    hardBoundary b = case blockBody b of
      BlankLines _ -> False
      PageControl _ -> False
      Separator name | Just SeparatorBlank {} <- separatorDef name -> False
      _ -> True
    blankDocument members = case members of
      ((_, fid), _) : _ -> Just (Document fid (map separatorBlock (fst (collapseBlankLines Map.empty (map snd members)))))
      [] -> Nothing
    separatorBlock b = case blockBody b of
      Separator name | Just (SeparatorBlank n) <- separatorDef name -> b {blockBody = BlankLines (fromIntegral n)}
      _ -> b
    blankBlock (A.Located sp (A.BlockCommand (A.Located nsp name) args _ []))
      | builtin BlockSpace name nsp =
          case name of
            "blank-line" -> (\count -> [Block sp Nothing Nothing (BlankLines count)]) <$> blankCount args
            "no-page-break" -> Just []
            "need-lines" -> Just []
            "page-lines" -> Just []
            "columns" -> Just []
            "column-break" | null args -> Just [Block sp Nothing Nothing (ForcedBreak BreakColumn)]
            "page-break" | null args -> Just [Block sp Nothing Nothing (ForcedBreak BreakPage)]
            "import" -> Just []
            _ -> Nothing
    blankBlock (A.Located _ (A.Attributed commands target))
      | all writtenPageCommand commands = do
          projected <- concat <$> traverse blankBlock commands
          following <- maybe (Just []) blankBlock target
          pure (projected <> following)
    blankBlock b@(A.Located sp node)
      | A.Separator name <- node, isFixedSeparator name = Just [Block sp Nothing Nothing (Separator name)]
      | A.SetVar {} <- node, builtin BlockSpace "set" sp = Just []
      | A.BlockCommand (A.Located _ "import") _ _ [] <- node = Just []
      | knownContent b || isPlainParagraph b = Just [Block sp Nothing Nothing (Paragraph Nothing [])]
      | otherwise = Nothing
    writtenPageCommand (A.Located _ (A.BlockCommand (A.Located _ name) _ _ [])) =
      name `elem` ["blank-line", "no-page-break", "need-lines", "page-lines", "columns", "column-break", "page-break"]
    writtenPageCommand _ = False
    blankCount [] = Just 1
    blankCount [A.Located _ (A.Positional (A.Word value))]
      | Just q <- numberWord value,
        denominator q == 1,
        let count = numerator q,
        count >= 0,
        inInt64 count =
          Just (fromInteger count)
    blankCount _ = Nothing

data PreflightOptions = PreflightOptions
  { poRoot :: !FilePath,
    -- | --rules: from the working directory, or absolute; preflight.toml of the root without it
    poRules :: !(Maybe FilePath),
    poMarks :: !CropMarks,
    poFonts :: !FontProvider,
    poParallel :: !Bool,
    poTarget :: !(Maybe PdfOutputName),
    -- | --publication: the files of the project with the resolved style.toml (root ADR 0664)
    poFiles :: Files -> Files,
    -- | --force-print: as optForcePrint (root ADR 0798)
    poForcePrint :: !(Set.Set ForceCode),
    -- | --publication: as optEdition (root ADR 0848)
    poEdition :: !(Maybe Edition)
  }

defaultPreflightOptions :: FilePath -> PreflightOptions
defaultPreflightOptions root = PreflightOptions root Nothing NoMarks golemFontProvider True Nothing id Set.empty Nothing

data PreflightResult = PreflightResult
  { prDiagnostics :: ![Diagnostic],
    prSources :: !(Map FileId SourceInfo),
    -- | the PDF checked, when one was made
    prPdf :: !(Maybe BS.ByteString),
    prView :: !(Maybe View),
    -- | the rules as the summary names them: their name, their file, or the built-in print
    prRulesLabel :: !Text,
    prSkipped :: ![(Text, Text)],
    prBasedOn :: !Text,
    prOutputFormat :: !(Maybe Text)
  }

{- | golem preflight (golem-cli ADR 0006): the rules first (G09001 stops
here), then the PDF as golem build --target pdf --profile prod makes it,
kept in memory, then the checks of the rules on its view.
-}
preflight :: PreflightOptions -> IO PreflightResult
preflight po = do
  let path = fromMaybe (poRoot po </> "preflight.toml") (poRules po)
      rulesFid = FileId 0
  exists <- doesFileExist path
  rulesE <-
    if not exists
      then
        pure $
          if isJust (poRules po)
            then Left ([diagnostic "G09100" Error (mkSpan rulesFid 0 0) ("プリフライトの設定のファイルがありません: " <> T.pack path)], "")
            else Right (printRules, "組み込みの print")
      else do
        bytes <- BS.readFile path
        pure $ case TE.decodeUtf8' bytes of
          Left _ -> Left ([diagnostic "G09101" Error (mkSpan rulesFid 0 0) ("プリフライトの設定のファイルが UTF-8 として読めません: " <> T.pack path)], "")
          Right src -> case parseRules rulesFid src of
            Left ds -> Left (ds, src)
            Right r -> Right (r, fromMaybe (T.pack (takeFileName path)) (ruName r))
  case rulesE of
    Left (ds, src) -> pure (PreflightResult (sortDiagnostics ds) (Map.singleton rulesFid (SourceInfo path (mkLineIndex src))) Nothing Nothing "" [] "" Nothing)
    Right (rules, label) -> do
      -- the redlines before the build, and again after the checks (root ADR 0678)
      let redlinesOn = ruRedlines rules /= LevelOff
      redlinesBefore <- if redlinesOn then readRedlines (poRoot po) else pure []
      manuscripts <- readTargets (poRoot po) (ticketTargets redlinesBefore)
      let opts = (defaultOptions (poRoot po)) {optFiles = poFiles po (diskFiles (poRoot po)), optTargets = Just [maybe TargetPdf TargetNamedPdf (poTarget po)], optProfile = Prod, optMarks = poMarks po, optFonts = poFonts po, optParallel = poParallel po, optForcePrint = poForcePrint po, optEdition = poEdition po}
      (r, pdf, pageBleedInput, _) <- buildCore Nothing True opts
      -- the files of the fonts embedded, for G09112 (root ADR 0676)
      embeddedFonts <- case pdf of
        Just (_, view, _) | ruFontTables rules /= LevelOff -> traverse (readFontFile (poRoot po)) (nub (map fvPath (vwFonts view)))
        _ -> pure []
      (sources, bleed) <- case (pdf, pageBleedInput) of
        (Nothing, Nothing) -> independentBleed (optFiles opts) (brSources r)
        _ -> pure (brSources r, pageBleedInput)
      let (diagnostics, skipped) = case pdf of
            Just (_, view, _) -> (filter ((`notElem` [DiagnosticCode "G08100", DiagnosticCode "G07151"]) . diagCode) (brDiagnostics r) <> check rules view <> fontTables rules (vwStyleSpan view) embeddedFonts, [])
            Nothing ->
              ( brDiagnostics r <> maybe [] (uncurry (checkBleed rules)) bleed,
                [(name, "ページ情報を作れませんでした") | name <- pageChecks rules]
                  <> [("bleed-size", "版面設定を読み取れませんでした") | isNothing bleed, ruBleedSize rules /= LevelOff]
              )
      redlinesAfter <- if redlinesOn then readRedlines (poRoot po) else pure []
      counted <- countedRedlines (optFiles opts) (poEdition po) sources
      let (redlineDs, redlineSources) = redlineChecks (ruRedlines rules) sources (filter counted (findings redlinesBefore manuscripts <> changedDuring redlinesBefore redlinesAfter))
          reported = filter ((/= DiagnosticCode adjustmentCode) . diagCode) diagnostics <> redlineDs
          tagged = maybe reported (\name -> map (forNamedPdf name) reported) (poTarget po)
      pure (PreflightResult (sortDiagnostics (map plainRanges tagged)) (sources <> redlineSources) ((\(bytes, _, _) -> bytes) <$> pdf) ((\(_, view, _) -> view) <$> pdf) label skipped (ruBasedOn rules) (pdf >>= \(_, _, format) -> format))

{- | Whether a redline is one of the book: with a manifest of its own, an
edition has those of the sheets of that manifest and of the files they read,
and those that name no manuscript (root ADR 0848).
-}
countedRedlines :: Files -> Maybe Edition -> Map FileId SourceInfo -> IO (Finding -> Bool)
countedRedlines files edition sources
  | isNothing (edManifest =<< edition) = pure (const True)
  | otherwise = do
      read' <- try (filesRead files "manifest.toml") :: IO (Either IOException BS.ByteString)
      let manifest = either (const Nothing) (either (const Nothing) Just . PM.parseManifest (FileId 0) . TE.decodeUtf8Lenient) read'
          book = Set.fromList (map siPath (Map.elems sources) <> maybe [] chapterPaths manifest)
      pure (\f -> fiPath f == T.pack (fiTicket f) || Set.member (T.unpack (fiPath f)) book)

-- | A font of style.toml with its bytes, or nothing when it cannot be read (root ADR 0676).
readFontFile :: FilePath -> T.Text -> IO (T.Text, Maybe BS.ByteString)
readFontFile root path = (path,) . either (\(_ :: IOException) -> Nothing) Just <$> try (BS.readFile (root </> T.unpack path))

{- | The paths of .golem/redlines/ (root ADR 0678), each with its bytes or
why it is not a ticket: a link, a directory, a file other than JSON, or
one that cannot be read. A book without the directory has no redlines;
a listing that cannot be read is not empty.
-}
readRedlines :: FilePath -> IO [(FilePath, Entry)]
readRedlines root = do
  let dir = root </> redlinesDir
  exists <- doesPathExist dir
  if not exists
    then pure []
    else do
      link <- pathIsSymbolicLink dir
      isDir <- doesDirectoryExist dir
      if link || not isDir
        then pure [(redlinesDir, EntryUnreadable (if link then "リンクです" else "ディレクトリではありません"))]
        else
          try (listDirectory dir) >>= \case
            Left (_ :: IOException) -> pure [(redlinesDir, EntryUnreadable "一覧を読めません")]
            Right names -> mapM (entry dir) names
  where
    entry dir name = do
      let path = dir </> name
      link <- pathIsSymbolicLink path
      isDir <- doesDirectoryExist path
      (redlinesDir <> "/" <> name,) <$> ticketEntry link isDir name path
    ticketEntry link isDir name path
      | link = pure (EntryUnreadable "リンクです")
      | isDir = pure (EntryUnreadable "想定外のディレクトリです")
      | takeExtension name /= ".json" = pure (EntryUnreadable "想定外のファイル")
      | otherwise = either (\(_ :: IOException) -> EntryUnreadable "読めません") EntryBytes <$> try (BS.readFile path)

-- | The manuscripts the tickets name, the ones that can be read.
readTargets :: FilePath -> [FilePath] -> IO (Map FilePath BS.ByteString)
readTargets root targets =
  Map.fromList . catMaybes
    <$> mapM (\t -> either (\(_ :: IOException) -> Nothing) (Just . (t,)) <$> try (BS.readFile (root </> t))) targets

{- | G09115 and G09116 at the level of the rules, each at the start of its
ticket, the tickets numbered after the sources in the order of their paths.
-}
redlineChecks :: Level -> Map FileId SourceInfo -> [Finding] -> ([Diagnostic], Map FileId SourceInfo)
redlineChecks level sources fs = (redlineDiagnostics level fileOf fs, Map.fromList [(fid, SourceInfo p (mkLineIndex "")) | (p, fid) <- Map.toList fids])
  where
    next = maybe 0 (\(FileId n, _) -> n + 1) (Map.lookupMax sources)
    fids = Map.fromList (zip (Set.toAscList (Set.fromList (map fiTicket fs))) (map FileId [next ..]))
    fileOf p = Map.findWithDefault (FileId next) p fids

-- | A manifest or source failure can precede the build's first read of the style.
independentBleed :: Files -> Map FileId SourceInfo -> IO (Map FileId SourceInfo, Maybe (SrcSpan, Sp))
independentBleed files infos
  | any ((== "style.toml") . siPath) (Map.elems infos) = pure (infos, Nothing)
  | otherwise =
      filesResolve files "style.toml" >>= \case
        Left _ -> pure (infos, Nothing)
        Right rel -> do
          bytes <- filesRead files rel
          let fid = case Map.lookupMax infos of Nothing -> FileId 0; Just (FileId n, _) -> FileId (n + 1)
          pure $ case readTomlFile fid "style.toml" bytes of
            Right src
              | Right style <- parseStyle fid src ->
                  (Map.insert fid (readInfo "style.toml" bytes) infos, Just (mkSpan fid 0 0, maybe 0 pageBleed (stPage style)))
            _ -> (infos, Nothing)

-- | Files of style.toml that cannot be used: path -> why (resolveInRoot).
missingStyleFiles :: Files -> Style -> IO (Map FilePath PathError)
missingStyleFiles files style = do
  resolved <- forM (styleFilePaths style) $ \p -> (p,) <$> filesResolve files p
  pure (Map.fromList [(p, err) | (p, Left err) <- resolved])

-- | The files style.toml names: the fonts of every role, their license documents (root ADR 0433), then the output intent.
styleFilePaths :: Style -> [FilePath]
styleFilePaths style = nub (map snd (fontFiles style) <> unicodeFonts <> licenses <> maybe [] pure (stIntent style))
  where
    unicodeFonts = [ufFont rule | fr <- Map.elems (stFonts style), rule <- frUnicodeFonts fr]
    licenses = [l | fr <- Map.elems (stFonts style), Just l <- [frJaLicense fr, frLatinLicense fr, frIpaLicense fr]]

{- | The files HTML and EPUB copy to fonts/ when they embed the fonts (root
ADR 0433): each font that is not @missing@, then the license document of
each such font that is not missing, as (output path, source path).
-}
copiedFontFiles :: Style -> Map FilePath PathError -> [(FilePath, FilePath)]
copiedFontFiles style missing =
  [(fontOutput p, p) | p <- present]
    <> [(fontOutput l, l) | f <- fontFilesWithLicenses style, Map.notMember (ffPath f) missing, Just l <- [ffLicense f], Map.notMember l missing]
  where
    present = [p | (_, p) <- fontFiles style, Map.notMember p missing]
    fontOutput p = "fonts" </> takeFileName p

{- | G03284 (root ADR 0433): files that HTML and EPUB would copy to the
same name under fonts/ with other bytes; one error for each name, with its
files in order. Files of the same bytes are copied once and are no error.
-}
fontClashDiagnostics :: Files -> FileId -> Style -> Map FilePath PathError -> IO [Diagnostic]
fontClashDiagnostics files fid style missing = do
  let byName = Map.fromListWith (flip (<>)) [(o, [src]) | (o, src) <- copiedFontFiles style missing]
  clashes <- forM [(o, srcs) | (o, srcs0) <- Map.toAscList byName, let { srcs = sort (nub srcs0) }, length srcs > 1] $ \(o, srcs) -> do
    contents <- forM srcs $ \src -> do
      resolved <- filesResolve files src
      case resolved of
        Left _ -> pure Nothing
        Right rel -> either (const Nothing) Just <$> (try (filesRead files rel) :: IO (Either IOException BS.ByteString))
    pure [(o, srcs) | length (nub contents) > 1]
  pure
    [ diagnostic "G03284" Error (mkSpan fid 0 0) ("fonts に写す同じ名前のファイルの中身が違います: " <> T.pack o <> "（" <> T.intercalate "、" (map T.pack srcs) <> "）")
    | (o, srcs) <- concat clashes
    ]

{- | Diagnostics of the files of style.toml for one target. A path outside
the project (absolute, a URL, out of the root, or a symbolic link out of
it) is G03279, an error for every target and profile (docs/adr/0421); it
is the same diagnostic for every target, so a build reports it once.
Missing files (golem-project ADR 0004): the fonts the PDF uses and its
output intent (errors), every font for HTML and EPUB that embed them
(warnings, errors in prod), nothing for HTML and EPUB that name generic
families (docs/adr/0423) and for plain text. The PDF also needs a body font
with a file (G08007, golem-driver ADR 0016).
-}
targetFileDiagnostics :: FileId -> Text -> Targets -> Style -> [LocalStyles] -> Map FilePath PathError -> [Diagnostic] -> Target -> [Diagnostic]
targetFileDiagnostics fid styleText declared style locals missing clashes target =
  case target of
    TargetPdf ->
      bodyFontDiagnostics fid style
        <> reportFontPins "G08002" Error "フォントのファイルがありません" (pdfFontPins True (pdfFontRoles style locals))
        <> report "G08006" Error "出力インテントの ICC プロファイルがありません" (maybe [] pure (stIntent style))
    -- the PDF for the screen has no output intent (root ADR 0431)
    TargetPdfScreen ->
      bodyFontDiagnostics fid style
        <> reportFontPins "G08002" Error "フォントのファイルがありません" (pdfFontPins True (pdfFontRoles style locals))
    TargetHtml -> siteFonts (tgHtmlFonts declared)
    TargetEpub -> siteFonts (tgEpubFonts declared)
    TargetText -> []
    TargetMarkdown -> []
    TargetNamedPdf _ -> []
  where
    siteFonts = \case
      WebFontsEmbed ->
        reportFontPins "G03010" Warning "フォントのファイルがないので、HTML と EPUB に同梱しません" (pdfFontPins False (Map.toAscList (stFonts style)))
          -- the license documents of the fonts that are copied (root ADR 0433)
          <> map (\d -> d {diagSeverity = Error}) (fontLicenseKeyDiagnostics fid style (`Map.notMember` missing))
          <> report "G03283" Error "フォントのライセンスの文書のファイルがありません" [l | f <- fontFilesWithLicenses style, Map.notMember (ffPath f) missing, Just l <- [ffLicense f]]
          <> clashes
      WebFontsGeneric -> []
    pdfFontPins includeUnicode roles = [pin | (role, fr) <- roles, pin <- roleFontPins role fr includeUnicode]
    reportFontPins code sev msg pins =
      [ (diagnostic code sev (styleSpanAt fid styleText (fpScope pin)) (T.pack (msg <> ": " <> fpPath pin)))
          { diagFacts = fontPinFacts pin
          }
      | pin <- pins,
        Map.lookup (fpPath pin) missing == Just Missing
      ]
    report code sev msg paths =
      [ diagnostic code sev (mkSpan fid 0 0) (T.pack (msg <> ": " <> p))
      | p <- nub paths,
        Map.lookup p missing == Just Missing
      ]

outsideStyleFileDiagnostics :: FileId -> Style -> Map FilePath PathError -> [Diagnostic]
outsideStyleFileDiagnostics fid style missing =
  [ diagnostic "G03279" Error (mkSpan fid 0 0) (T.pack (pathErrorMessage err <> ": " <> p))
  | p <- styleFilePaths style,
    Just err <- [Map.lookup p missing],
    err /= Missing
  ]

-- | The roles that the PDF uses, with their files (Golem ADR 0358).
pdfFontRoles :: Style -> [LocalStyles] -> [(Text, FontRole)]
pdfFontRoles style locals = [(r, fr) | r <- usedRoles style locals, Just fr <- [Map.lookup r (stFonts style)]]

{- | G07002 (golem-pdf ADR 0004): Japanese crop marks need bleed, because the
trim line and the bleed line would be drawn on top of each other. Only when
the PDF is a target; at the top of style.toml (or of the manifest without
one), as Style keeps no positions.
-}
cropMarkDiagnostics :: BuildOptions -> Evaluated -> FileId -> [Target] -> [Diagnostic]
cropMarkDiagnostics opts e fid targets =
  [ diagnostic "G07002" Error (mkSpan fid 0 0) "日本式のトンボには塗り足しが要ります。style.toml の [page] の bleed に 0 より大きい長さを書いてください"
  | optMarks opts == JapaneseMarks,
    TargetPdf `elem` targets,
    maybe 0 pageBleed (stPage (evStyle e)) == 0
  ]

{- | G07173 (root ADR 0797) of a PDF for print written with crop marks: the
folds that may spoil the print. They never hold back the PDF.
-}
foldWarnings :: BuildOptions -> Evaluated -> FileId -> View -> [Diagnostic]
foldWarnings opts e fid view =
  [ d
  | Just style <- [markStyle (optMarks opts)],
    Just page <- [stPage (evStyle e)],
    d <- foldMarkDiagnostics fid (evStyleText e) style page (length (vwFrames view))
  ]

{- | G08162 (root ADR 0837) of a PDF for print: a plate that no page paints,
which golem preflight reports as G09117.
-}
plateWarnings :: FileId -> View -> [Diagnostic]
plateWarnings fid view = [diagnostic "G08162" Warning (mkSpan fid 0 0) ("どのページも塗らない版があります: " <> name) | name <- unpaintedPlates view]

-- | The crop marks of golem-pdf.
markStyle :: CropMarks -> Maybe P.MarkStyle
markStyle = \case
  NoMarks -> Nothing
  JapaneseMarks -> Just P.Japanese
  WesternMarks -> Just P.Western

{- | The options that change the output, as one input of the instance ID
(golem-pdf ADR 0004), spelt as on the command line. --target and --format
do not change the bytes of the PDF and are left out.
-}
optionsInput :: BuildOptions -> Text
optionsInput opts =
  "options marks="
    <> marksName (optMarks opts)
    <> " profile="
    <> (case optProfile opts of Dev -> "dev"; Prod -> "prod")

-- | The crop marks as on the command line.
marksName :: CropMarks -> Text
marksName = \case
  NoMarks -> "none"
  JapaneseMarks -> "japanese"
  WesternMarks -> "western"

{- | Check that @build@ and the output directories are real directories
or absent (root ADR 0035). A named PDF has an independent output check.
-}
writeTargets :: Maybe FontApproval -> Placement -> BuildOptions -> Evaluated -> FileId -> Book -> Map FilePath PathError -> (Target -> Style) -> Map PdfOutputName ResolvedPdfOutput -> [Target] -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writeTargets approval placement opts e diagFid book missing styleFor settings targets = do
  let (named, legacy) = partition isNamedPdf targets
      written = [t | t <- legacy, not (heldPlacement placement && t == TargetPdf)]
      namedTargets = [(name, setting) | TargetNamedPdf name <- named, Just setting <- [Map.lookup name settings]]
      root = maybe (optRoot opts) approvalStage approval
      asDiagnostic (path, code, reason) = diagnostic code Error (mkSpan diagFid 0 0) (reason <> ": " <> T.pack path)
  unsafe <- if null written then pure [] else unsafeOutputDirs opts root written
  checked <- forM namedTargets $ \request@(name, _) -> do
    problems <- if heldPlacement placement then pure [] else unsafeOutputDirs opts root [TargetNamedPdf name]
    pure $ case problems of
      [] -> Right request
      ps -> Left (map (forNamedPdf name . asDiagnostic) ps)
  let (failures, safeNamed) = partitionEithers checked
  (paths, ds, pdf) <-
    writeTargetsChecked approval placement opts e diagFid book missing styleFor [t | null unsafe, t <- legacy] safeNamed
  pure (paths, map asDiagnostic unsafe <> concat failures <> ds, pdf)

{- | The output folders, relative to the root, that are symbolic links (to
anywhere, or nowhere) or files that are not folders: @build@ and the folder
of each target, and of the list of the fonts of the HTML.
-}
unsafeOutputDirs :: BuildOptions -> FilePath -> [Target] -> IO [(FilePath, Text, Text)]
unsafeOutputDirs opts root targets = unsafeFolders root (map (outputDirOf opts) targets <> [htmlFontBomDir (editionNameOf opts) | TargetHtml `elem` targets])

{- | The folders on the way to an output folder, from @build@, whichever
separators its path has: on Windows the name of a named PDF follows a
backslash (root ADR 0689).
-}
outputParents :: FilePath -> [FilePath]
outputParents = map (intercalate "/") . drop 1 . inits . init . Windows.splitDirectories

-- | 'unsafeOutputDirs' of folders under @build@.
unsafeFolders :: FilePath -> [FilePath] -> IO [(FilePath, Text, Text)]
unsafeFolders root folders = onTheWay (nub (concatMap outputParents folders))
  where
    -- the first folder on the way that is unsafe hides what is in it
    onTheWay = \case
      [] -> catMaybes <$> mapM unsafe (nub folders)
      parent : rest -> unsafe parent >>= maybe (onTheWay rest) (\problem -> pure [problem])
    unsafe rel = do
      let p = root </> rel
      link <- fromRight False <$> (try (pathIsSymbolicLink p) :: IO (Either SomeException Bool))
      if link
        then pure (Just (rel, "G08013", "出力先がシンボリックリンクです"))
        else do
          file <- doesFileExist p
          pure (if file then Just (rel, "G08104", "出力先に通常のファイルがあります") else Nothing)

{- | Writes each target in turn: the written files, the diagnostics of the
targets and the PDF kept in memory with its view. The HTML configuration
is made once, for the site that HTML and EPUB share (docs/adr/0173).
-}
writeTargetsChecked :: Maybe FontApproval -> Placement -> BuildOptions -> Evaluated -> FileId -> Book -> Map FilePath PathError -> (Target -> Style) -> [Target] -> [(PdfOutputName, ResolvedPdfOutput)] -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writeTargetsChecked approval placement opts e diagFid book missing styleFor targets named = do
  let root = maybe (optRoot opts) approvalStage approval
      obs = optTimings opts
      ft = projectFiles (evProject e)
      -- the marks left are listed beside the pages that link to each other by their names (root ADR 0834)
      listRemaining t act = do
        r@(written, ds, pdf) <- act
        if any isUnconverted (evDiagnostics e) && not (null written)
          then do
            let path = root </> outputDirOf opts t </> remainingFile
            hasStyle <- isPresent (optFiles opts) "style.toml"
            writeUtf8File path (remainingText (diagnosticSources hasStyle e) (evDiagnostics e))
            pure (written <> [path], ds, pdf)
          else pure r
  bib <- observeSpan obs PhaseBibliography [] (pure $! evBibliography e)
  let declared = manifestTargets (projectManifest (evProject e))
      webTargets = filter (`elem` [TargetHtml, TargetEpub]) targets
      -- the Markdown has the figures and the images of HTML (root ADR 0606)
      markdown = TargetMarkdown `elem` targets
      eFor t = e {evStyle = styleFor t}
      -- the body of a table of contents set by hand is for the PDFs alone (root ADR 0850)
      webBase = automaticToc book
      -- one composition for the unnamed PDFs and the named PDFs of the same marks (root ADR 0689)
      printRequested = TargetPdf `elem` targets || any ((== PdfBasePrint) . resolvedPdfBase . snd) named
      independentScreen = (TargetPdfScreen `elem` targets && TargetPdf `notElem` targets) || any ((== PdfBaseScreen) . resolvedPdfBase . snd) named
      plainOpts = opts {optMarks = NoMarks}
      prepare hasPrint hasScreen o = preparePdfComposition obs hasPrint hasScreen (optFonts opts) (pdfInputOf o (eFor TargetPdf) diagFid book bib)
  plain <- prepare (optMarks opts == NoMarks && printRequested) independentScreen plainOpts
  marked <- if optMarks opts == NoMarks then pure plain else prepare printRequested False opts
  let composition marks = if marks == NoMarks then plain else marked
      sharedWithNamed marks = if null named then Nothing else Just (composition marks)
  -- the pictures drawn with characters are figures of SVG images in HTML and EPUB (root ADR 0602)
  drawnBook <- if null webTargets && not markdown then pure (Right webBase) else textArtWebBook (optFonts opts) (pdfInputOf opts e diagFid webBase bib)
  let (artBook0, artDiags0) = either (webBase,) (,[]) drawnBook
  tikzBookRes <-
    if (null webTargets && not markdown) || not (null artDiags0)
      then pure (Right (artBook0, []))
      else tikzWebBook (optFonts opts) (pdfInputOf opts e diagFid artBook0 bib)
  let (artBook, artDiags, missingDrawn) = case tikzBookRes of
        Left ds -> (artBook0, artDiags0 <> ds, [])
        Right (b, found) -> (b, artDiags0, found)
      -- the SVG images have the outlines of the characters, so that no reading system draws what a font has not (root ADR 0804)
      pictureGlyphs = [(diagnostic "G08100" Warning (mgSpan m) (mgMessage m)) {diagFacts = mgFacts m} | m <- missingInPictures missingDrawn]
      picturesStop = hasErrors (map (adjustForProfile (optProfile opts)) pictureGlyphs)
      -- the SVG images of the pictures Golem draws, TikZ and characters
      drawnImages = Map.keysSet (Map.difference (bookImages artBook) (bookImages book))
  configs <- forM webTargets $ \t -> do
    let embed = isJust (targetEmbedding declared t)
    (t,) <$> webConfig opts (eFor t) diagFid missing artBook bib embed
  (webBook, webDiags) <- case configs of
    [] | markdown, not (null artDiags) -> pure (artBook, artDiags)
    [] | markdown -> do
      (colored, ds) <- recolorWebFigures opts (evStyle e) drawnImages artBook (XhtmlSite {sitePages = [], siteCss = "", siteAssets = webImages artBook, siteLicenses = [], siteDiagnostics = []})
      if null ds then (,ds) <$> readWebImages opts colored else pure (colored, ds)
    [] -> pure (webBase, [])
    _ | not (null artDiags) -> pure (artBook, artDiags)
    (_, config) : _ -> do
      let originalSite = renderXhtml config ft artBook
      (colored, ds) <- recolorWebFigures opts (evStyle e) drawnImages artBook originalSite
      if null ds then (,ds) <$> readWebImages opts colored else pure (colored, ds)
  let siteFor t hcfg = (if t == TargetHtml then renderHtml else renderXhtml) hcfg ft (booked hcfg)
      -- the pictures in the lines turned with the pages (root ADR 0786)
      booked hcfg = withPictureDirection (hcVertical hcfg) webBook
      sites = [(t, (cfg, siteFor t cfg)) | (t, cfg) <- configs]
      web t writeSite =
        case lookup t sites of
          Nothing -> pure ([], [], Nothing)
          Just (hcfg, site) -> do
            let ds = siteDiagnostics site
            if not (any isError ds) && null webDiags && not picturesStop
              then do
                (written, writeDiags, pdf) <- writeSite hcfg ft (booked hcfg) site
                pure (written, ds <> writeDiags, pdf)
              else cleanDir (root </> outputDirOf opts t) >> pure ([], ds, Nothing)
      write pdfApproval = \case
        TargetHtml -> observeSpan obs PhaseTarget [TTargetHtml] $ do
          when (isNothing approval) (cleanHtmlFontBom opts)
          listRemaining TargetHtml (web TargetHtml (writeHtmlTarget root opts))
        TargetEpub -> observeSpan obs PhaseTarget [TTargetEpub] (web TargetEpub (writeEpubTarget root opts (eFor TargetEpub)))
        TargetText -> observeSpan obs PhaseTarget [TTargetText] (writeTextTarget root opts e bib ft webBase)
        TargetMarkdown
          | null webDiags && not picturesStop -> listRemaining TargetMarkdown (writeMarkdownTarget root opts e bib ft (withPictureDirection False webBook))
          | otherwise -> cleanDir (root </> outputDirOf opts TargetMarkdown) >> pure ([], [], Nothing)
        -- one layout for the PDF for print and the PDF for the screen (root ADR 0431)
        TargetPdf -> observeSpan obs PhaseTarget (if TargetPdfScreen `elem` targets then [TTargetPdf, TTargetPdfScreen] else [TTargetPdf]) (writePdfTarget root pdfApproval (sharedWithNamed (optMarks opts)) placement True (TargetPdfScreen `elem` targets) opts (eFor TargetPdf) diagFid book bib)
        TargetPdfScreen
          | TargetPdf `elem` targets -> pure ([], [], Nothing)
          | otherwise -> observeSpan obs PhaseTarget [TTargetPdfScreen] (writePdfTarget root pdfApproval (sharedWithNamed NoMarks) placement False True plainOpts (eFor TargetPdfScreen) diagFid book bib)
        TargetNamedPdf _ -> pure ([], [], Nothing)
  (results, namedResults) <- case approval of
    Nothing -> (,) <$> mapM (write Nothing) targets <*> writeNamedPdfTargets root composition (heldPlacement placement) opts e diagFid book bib named
    Just handshake -> do
      let blockers = filter isError (concatMap (siteDiagnostics . snd . snd) sites <> webDiags) <> [d | picturesStop, d <- pictureGlyphs]
      if not (null blockers)
        then pure ([([], blockers, Nothing)], [])
        else do
          -- every PDF is set before the one plan of all the targets, and none is written before its approval (root ADR 0775)
          prepared <- concat <$> traverse (prepareNamedPdfs composition (heldPlacement placement) opts e diagFid book bib) (namedPdfGroups opts named)
          let withheld = map withheldNamedPdf prepared
              namedFonts = [(TargetNamedPdf (npName p), f) | p <- prepared, Right (_, fonts) <- [npOutput p], f <- fonts]
              selected = targets <> map (TargetNamedPdf . fst) named
              at = mkSpan diagFid 0 0
              -- the PDFs, and the HTML and the EPUB that bundle fonts (root ADR 0895)
              listed = [t | t <- selected, isPdfTarget t || isJust (targetEmbedding declared t)]
              namedViews = [(TargetNamedPdf (npName p), view) | p <- prepared, Right ((_, _, view, _), _) <- [npOutput p]]
              confirm views pdfFonts
                -- a named PDF that cannot be made stops them all, and reports why itself
                | any namedPdfStopped prepared = pure (Left [])
                | otherwise = do
                    figures <- forM (views <> namedViews) $ \(t, view) -> figureFontsOf (optFiles opts) (bookImages book) (targetName t) view
                    case sequence figures of
                      Left why -> pure (Left [fontApprovalError at why])
                      Right found -> confirmFontPlan handshake (optFiles opts) styleFor declared sites at selected listed (concat found) (map unnamedFontUse pdfFonts <> namedFonts)
              other =
                (,)
                  <$> mapM (write Nothing) (filter (not . isPdfTarget) targets)
                  <*> mapM (publishNamedPdf root (heldPlacement placement)) prepared
          case filter isPdfTarget targets of
            [] -> confirm [] [] >>= either (\ds -> pure ([([], ds, Nothing)], withheld)) (const other)
            pdf : pdfs -> do
              r@(written, ds, _) <- write (Just (\view -> confirm [(t, view) | t <- targets, isPdfTarget t])) (if TargetPdf `elem` pdfs then TargetPdf else pdf)
              if null written || hasErrors ds then pure ([r], withheld) else first (r :) <$> other
  let rawDiags = concat [d | (_, d, _) <- results]
      otherDiags = if null webTargets then rawDiags else nub rawDiags
      namedDiags = concat [d | (_, d, _) <- namedResults]
      allResults = results <> namedResults
  pure (concat [w | (w, _, _) <- allResults], filter (`notElem` otherDiags) (webDiags <> pictureGlyphs) <> otherDiags <> namedDiags, listToMaybe [x | (_, _, Just x) <- allResults])

{- | Sends the one plan of a build with font approval and waits for the reply
(root ADR 0591): Right when the outputs may be written, in the stage made
ready for them, and otherwise the diagnostics of the refusal. The targets
after those of the plan get a list of their fonts, with the fonts inside
their PDF figures (root ADR 0895).
-}
confirmFontPlan :: FontApproval -> Files -> (Target -> Style) -> Targets -> [(Target, (HtmlConfig, XhtmlSite))] -> SrcSpan -> [Target] -> [Target] -> [FigureFonts] -> [(Target, PdfFontUse)] -> IO (Either [Diagnostic] ())
confirmFontPlan handshake files styleFor declared sites at targets listed figures pdfFonts
  -- the plan has no use for a font drawn as images of colour glyphs: G08132 (root ADR 0596)
  | (target, f) : _ <- filter (pfuColourImages . snd) pdfFonts =
      let refusal = diagnostic "G08132" Error at (colourImageRefusal f)
       in pure . Left $ case target of
            TargetNamedPdf name -> [forNamedPdf name refusal]
            _ -> [refusal]
  | otherwise =
      fontPlan files styleFor declared sites pdfFonts >>= \case
        Left why -> pure (Left [fontApprovalError at why])
        Right fonts -> do
          accepted <- approvalReply handshake targets fonts
          if accepted
            then do
              listedOutputs handshake [ListedOutput t [f | f <- fonts, pfTarget f == targetName t] [f | f <- figures, ffTarget f == targetName t] | t <- listed]
              ds <- changeDiagnostics at <$> changedInputs handshake
              if null ds then Right <$> prepareApprovalStage handshake else pure (Left ds)
            else pure (Left [fontApprovalError at "フォントの出力計画が許可されませんでした"])

{- | The fonts of a PDF for print that are not among those approved, by
their SHA-256 and their faces, for the caller to ask for (root ADR 0830).
-}
unapprovedFonts :: Files -> Style -> Targets -> Set.Set (Text, Int) -> [PdfFontUse] -> IO (Either Text [PlannedFont])
unapprovedFonts files style declared approved uses
  | f : _ <- filter pfuColourImages uses = pure (Left (colourImageRefusal f))
  | otherwise = fmap (filter (\f -> Set.notMember (pfSha256 f, pfFace f) approved)) <$> fontPlan files (const style) declared [] (map unnamedFontUse uses)

colourImageRefusal :: PdfFontUse -> Text
colourImageRefusal f = "フォント検査付きビルドの計画は、カラーグリフを画像として描くフォントを表せません: " <> T.pack (pfuPath f)

-- | A font of the PDF for print or of the PDF for the screen, with its target.
unnamedFontUse :: PdfFontUse -> (Target, PdfFontUse)
unnamedFontUse f = (if pfuScreen f then TargetPdfScreen else TargetPdf, f)

fontPlan :: Files -> (Target -> Style) -> Targets -> [(Target, (HtmlConfig, XhtmlSite))] -> [(Target, PdfFontUse)] -> IO (Either Text [PlannedFont])
fontPlan files styleFor declared sites pdfFonts = do
  web <- forM sites $ \(target, (_, site)) ->
    if isNothing (targetEmbedding declared target)
      then pure []
      else
        forM
          [f | f <- fontFilesWithLicenses (styleFor target), asset (ffPath f) `elem` siteAssets site]
          (\f -> planned target (ffRole f) (ffPath f) (targetName target <> "-bundle") True [d | Just d <- [ffLicense f], asset d `elem` siteAssets site])
  pdf <- forM pdfFonts $ \(target, f) ->
    planned target (pfuRole f) (pfuPath f) (if pfuWhole f then "pdf-whole" else "pdf-subset") (pfuWhole f) []
  pure (fmap (sort . nub . concat) (sequence (concat web <> pdf)))
  where
    asset p = ("fonts" </> takeFileName p, p)
    planned target role source usage allFaces documents = do
      font <- readPlannedFile files source
      docs <- mapM (readPlannedFile files) documents
      pure $ do
        (path, bytes) <- font
        faces <- if allFaces then collectionFaces bytes else Right [0]
        ds <- map (uncurry PlannedDocument . fmap digest) <$> sequence docs
        pure [PlannedFont (targetName target) role path face (digest bytes) usage ds | face <- faces]

targetEmbedding :: Targets -> Target -> Maybe Text
targetEmbedding declared = \case
  TargetPdf -> Just "pdf"
  TargetPdfScreen -> Just "pdf"
  TargetHtml | tgHtmlFonts declared == WebFontsEmbed -> Just "html"
  TargetEpub | tgEpubFonts declared == WebFontsEmbed -> Just "epub"
  _ -> Nothing

embeddingFailure :: Diagnostic -> Bool
embeddingFailure d =
  isError d && diagCode d `elem` map DiagnosticCode ["G08124", "G03282", "G03283", "G08004"]

webConfig :: BuildOptions -> Evaluated -> FileId -> Map FilePath PathError -> Book -> Map Text [EntryPart Inline] -> Bool -> IO HtmlConfig
webConfig opts e fid missing book bib embed = do
  axes <- webAxisResolver opts fid roles book embed
  glyphs <-
    if embed && bookHasInline isWebGlyphControl book
      then Just <$> webInlineGlyphs (optFiles opts) fid roles scopes
      else pure Nothing
  pure $ (htmlConfig (optProfile opts == Dev) embed e book missing bib (axes embed)) {hcInlineGlyphSupport = glyphs}
  where
    present = mfilter (`Map.notMember` missing)
    roles = [(name, fr {frJa = present (frJa fr), frLatin = present (frLatin fr), frIpa = present (frIpa fr)}) | (name, fr) <- Map.toAscList (stFonts (evStyle e))]
    (scopes, _, _) = bookFontControls book

webAxisResolver :: BuildOptions -> FileId -> [(Text, FontRole)] -> Book -> Bool -> IO (Bool -> Maybe HtmlAxisResolver)
webAxisResolver opts fid roles book needsEmbed
  | not (bookHasInline isFontAxes book || needsEmbed && any (hasAxisDefaults . snd) roles) = pure (const Nothing)
  | otherwise = do
      embedded <- if needsEmbed then Just <$> webInlineFontAxes (optFiles opts) fid roles else pure Nothing
      pure (Just . select embedded)
  where
    select embedded embed role latin scope
      | null scope && not (embed && roleHasDefaults role latin) = Nothing
      | otherwise =
          (if embed then (\resolve -> resolve role latin scope) =<< embedded else Nothing)
            <|> generic role latin scope
    roleHasDefaults role latin = fromMaybe False $ do
      (side, face) <- available role latin <|> available role (not latin) <|> available "body" latin <|> available "body" (not latin)
      pure (sideHasAxisDefaults side face)
    available role latin = do
      face <- lookup role roles
      _ <- if latin then frLatin face else frJa face
      pure (latin, face)
    generic _ _ scope =
      Just
        ( "",
          case [(at, name) | (Just (at, name), _) <- scope] of
            [] -> Right (Map.toAscList (Map.fromList [(tag, fromRational v) | (_, axes) <- scope, (_, tag, v) <- axes]))
            (at, name) : _ -> Left [diagnostic "G08110" Error at ("閲覧環境で選ばれるフォントの名前付きインスタンスを解決できません: " <> name)]
        )

hasWebAxisDefaults :: Style -> Bool
hasWebAxisDefaults = any hasAxisDefaults . Map.elems . stFonts

hasAxisDefaults :: FontRole -> Bool
hasAxisDefaults fr = sideHasAxisDefaults False fr || sideHasAxisDefaults True fr

sideHasAxisDefaults :: Bool -> FontRole -> Bool
sideHasAxisDefaults latin fr =
  let (name, axes) = fontSideInstance latin fr
   in isJust name || not (null axes)

{- | The configuration of the HTML of a book from its style.toml and the
styles of its files: @dev@ for the profile dev, @embed@ for fonts =
"embed" (docs/adr/0423), the fonts that are @missing@ left out, the
entries of the bibliography.
-}
htmlConfig :: Bool -> Bool -> Evaluated -> Book -> Map FilePath PathError -> Map Text [EntryPart Inline] -> Maybe HtmlAxisResolver -> HtmlConfig
htmlConfig dev embed e book missing bib resolver =
  HtmlConfig
    { hcTitle = mdTitle md,
      hcLanguage = mdLanguage md,
      hcVertical = vertical,
      hcSeparatorPitch = do
        grid <- stPage style >>= pageGrid
        if gridAlignment grid == AlignFree
          then Just (dimToSp (dimToSp 0 (gridFontSize grid)) (gridLinePitch grid))
          else Nothing,
      hcNumberDefault = stNumbersVertical style,
      hcSwatches = Map.map (\(Swatch c) -> c) (stSwatches style),
      -- missing fonts are left out of the site (golem-project ADR 0004)
      hcFonts = Map.map (\fr -> (present (frJa fr), present (frLatin fr))) (stFonts style),
      hcIpaFonts = Map.mapMaybe (present . frIpa) (stFonts style),
      hcFontRoleFeatures = Map.map (map (\f -> (ftTag f, ftValue f)) . frFeatures) (stFonts style),
      hcInlineFontAxes = resolver,
      hcInlineGlyphSupport = Nothing,
      hcApplyFontDefaults = embed && hasWebAxisDefaults style,
      hcFontFallbacks = (\selection -> (fesTarget selection, fesScopeRoles selection)) <$> stFontEmbeddingSelection style,
      -- the resolved styles (docs/adr ADR 0005)
      hcCharStyles = htmlCharStyles style,
      -- table is the style of the cells of tables: its rules for paragraphs only when a paragraph has it (docs/adr/0262)
      hcParaStyles = forParagraphs (htmlParaStyles style),
      -- the styles of each file that differ from those of style.toml (docs/adr ADR 0014)
      hcLocalStyles =
        Map.fromList
          [ ( fid,
              HtmlLocalStyles
                { hlCharStyles = Map.differenceWith changed (htmlCharStyles st) (htmlCharStyles style),
                  hlParaStyles = forParagraphs (Map.differenceWith changed (htmlParaStyles st) (htmlParaStyles style)),
                  hlCaptionFace = mfilter (/= captionFace style) (Just (captionFace st)),
                  hlSidenoteFace = mfilter (/= sidenoteFace style) (Just (sidenoteFace st)),
                  hlTableFaces = Map.differenceWith changed (tableFaces st) (tableFaces style)
                }
            )
          | fid <- Map.keys (localStylesOf e),
            let st = docStyles e fid
          ],
      hcBibliography = bib,
      hcDev = dev,
      hcCaptionFace = captionFace style,
      hcSidenoteFace = sidenoteFace style,
      -- the faces of the cells of tables: table, and the styles given to tables (docs/adr/0262)
      hcTableFaces = tableFaces style,
      -- the paragraph styles without a name (root ADR 0467)
      hcAnonymousStyles = Map.fromList [(r, ps) | r <- anonymous, Just ps <- [htmlAnonymousStyle style r]],
      hcLocalAnonymousStyles =
        Map.fromList
          [ (fid, Map.fromList [(r, ps) | r <- keyedStyleRefs bs, Just ps <- [htmlAnonymousStyle (docStyles e fid) r]])
          | Document fid bs <- bookDocs book,
            Map.member fid (localStylesOf e)
          ],
      hcAnonymousTableFaces = Map.fromList [(r, anonymousFace r) | r <- anonymous],
      hcTableCaptionBelow = stTableCaption style == CaptionBelow,
      -- the table style of the tables without one, and the rules of the table styles (root ADR 0526)
      hcTableStyle = tableStyleOf style Nothing,
      hcTableRules = Map.fromList [(n, htmlTableRules style (tableRulesOf style (Just n))) | n <- Map.keys (stTableStyles style)],
      -- [figures] for the figures that do not write their own (root ADR 0509)
      hcFigureCaptionPosition = fromMaybe FigCaptionBelow (lookup (stFigureCaptionPosition style) figureCaptionPositionNames),
      hcFigureCaptionAlign = stFigureCaptionAlign style >>= (`lookup` figureCaptionAlignNames),
      hcFigureCaptionGap = case stFigureCaptionGap style of
        Abs x -> WidthLength x
        Zw r -> WidthZw r,
      -- [figures] align for the figures that do not write their own (root ADR 0641)
      hcFigureAlign = fromMaybe FigCaptionStart (lookup (stFigureAlign style) figureCaptionAlignNames),
      hcFigureNumberStyle = stFigureNumberStyle style,
      hcFigureTitleStyle = stFigureTitleStyle style,
      hcIndexSectionHeadings = indexSectionHeadings style,
      hcRubyMonoAlign = rubyAlignCss (rdMonoAlign ruby),
      hcRubyGroupAlign = rubyAlignCss (rdGroupAlign ruby),
      hcRubyBaseSpacing = rubyAlignCss (rdBaseSpacing ruby),
      hcRubyReadingStyle = rdReadingStyle ruby,
      hcRubyAdjacent = fromMaybe RubyAdjacentJukugo (lookup (rdAdjacent ruby) rubyAdjacentNames),
      hcRubyBaseTracking = rdBaseTracking ruby,
      hcTcyTracking = compTcyTracking (stComposition style),
      hcBreakKinds = Set.fromList [k | Document _ bs <- bookDocs book, Block _ _ _ (ForcedBreak k) <- bs],
      hcNoBreak = or [keepsPageBreak c | Document _ bs <- bookDocs book, Block _ _ _ (PageControl c) <- bs],
      -- only a book with [lists] changes the markers (golem-driver ADR 0013)
      -- the paragraph style code for pre (golem-driver ADR 0017)
      hcCode =
        let d = paraStyle style (Just "code")
         in HtmlCode
              { hcoFont = d >>= psFont,
                hcoSize = cssFontSize style <$> (d >>= psSize),
                hcoBackground = join (d >>= psBackground),
                hcoPadding = cssLength (fromMaybe (Zw 0.5) (d >>= psPadding)),
                -- the border and [code] (golem-driver ADR 0023)
                hcoBorder = join (d >>= psBorder),
                hcoBorderWidth = cssLength (fromMaybe (Abs 16384) (d >>= psBorderWidth)),
                hcoLineNumbers = cdLineNumbers (stCode style),
                hcoLineNumberColor = cdLineNumberColor (stCode style),
                hcoHighlight = cdHighlight (stCode style),
                hcoAdded = cdAdded (stCode style),
                hcoRemoved = cdRemoved (stCode style),
                hcoColors = cdColors (stCode style)
              },
      hcLists =
        if stLists style == defaultListStyle
          then Nothing
          else Just (HtmlLists (listBullets (stLists style)) (fromMaybe (pure (defaultNumberFormat vertical)) (lsNumbers (stLists style))) (GT.tlGap (textLists style)) (lsMarkerStyle (stLists style))),
      -- the rules of headings (golem-driver ADR 0027)
      hcHeadingStyles = htmlHeadingStyles style,
      hcLocalHeadingStyles = Map.fromList [(fid, htmlHeadingStyles (docStyles e fid)) | fid <- Map.keys (localStylesOf e)],
      hcHeadingRules =
        Map.fromList
          [ (l, (htmlRule style <$> hsRuleBefore h, htmlRule style <$> hsRuleAfter h))
          | (l, h) <- Map.toList (stHeadings style),
            isJust (hsRuleBefore h) || isJust (hsRuleAfter h)
          ],
      -- the boxes of headings, as those of paragraph styles (root ADR 0720)
      hcHeadingBoxes = Map.fromList [(l, hbDecls b) | (l, h) <- Map.toList (stHeadings style), Just b <- [htmlBox style "" (headingBoxDef h)]],
      -- the links of notes in the notation of [notes] mark-format (docs/adr/0177)
      hcNoteNotation = mfNotation (stNotesMarkFormat style),
      hcEndnoteNotation = mfNotation (stNotesMarkFormat (endnoteStyle style)),
      -- the fonts embedded, or generic families alone (docs/adr/0423)
      hcEmbedFonts = embed,
      -- the license documents of the fonts that are copied, when they are there (root ADR 0433)
      hcFontLicenses = [l | f <- fontFilesWithLicenses style, Map.notMember (ffPath f) missing, Just l <- [ffLicense f], Map.notMember l missing],
      hcGenericFamilies = Map.mapMaybe (fmap genericFamilyName . frGenericFamily) (stFonts style),
      hcCharacterAdvance = do
        grid <- stPage style >>= pageGrid
        advance <- gridCharacterAdvance grid
        let fs = dimToSp 1 (gridFontSize grid)
        if fs <= 0 then Nothing else Just (GL.emText (toRational (GL.unSp (dimToSp fs advance)) / toRational (GL.unSp fs)) <> "em")
    }
  where
    style = evStyle e
    md = manifestMetadata (projectManifest (evProject e))
    vertical = maybe False pageVertical (stPage style)
    present = mfilter (`Map.notMember` missing)
    changed a b = if a == b then Nothing else Just a
    captionFace st = let c = paraStyle st (Just "caption") in Face (c >>= psFont) (cssFontSize st <$> (c >>= psSize))
    sidenoteFace st = let d = paraStyle st (Just "sidenote") in Face (d >>= psFont) (cssFontSize st <$> (d >>= psSize))
    tableFace st n = let d = paraStyle st (Just n) in Face (d >>= psFont) (cssFontSize st <$> (d >>= psSize))
    forParagraphs = if "table" `elem` paragraphStyles then id else Map.delete "table"
    paragraphStyles = [styleRefName n | Document _ bs <- bookDocs book, Block _ _ _ (Paragraph (Just n) _) <- universeOf bs]
    anonymous = keyedStyleRefs (concatMap docBlocks (bookDocs book))
    anonymousFace r = let d = paraStyleWith style (Just (styleRefName r)) (anonymousValues r) in Face (d >>= psFont) (cssFontSize style <$> (d >>= psSize))
    tableFaces st = Map.fromList [(n, tableFace st n) | n <- "table" : tableStyles]
    tableStyles = Set.toList (Set.fromList [n | Document _ bs <- bookDocs book, Block _ _ _ (TableBlock Table {tableStyle = Just (StyleRef n _)}) <- universeOf bs])
    universeOf = concatMap (\b -> b : universeOf (innerOf (blockBody b)))
    innerOf = \case
      BulletList items -> concatMap itemBlocks items
      OrderedList items -> concatMap itemBlocks items
      DefList gs -> concat (concatMap dgDefs gs)
      FigureBlock f -> figCaption f
      FrameBlock _ bs -> bs
      QuoteBlock bs -> bs
      TocBlock _ bs -> NE.toList bs
      _ -> []
    ruby = compRuby (stComposition style)

-- | Read files once so that HTML and EPUB can share assets by their bytes.
readWebImages :: BuildOptions -> Book -> IO Book
readWebImages opts book = do
  let existing = bookImages book
      sources = Set.fromList [s | Document _ bs <- bookDocs book, Block _ _ _ (FigureBlock f) <- allFigures bs, let s = webSource f, not (T.null s)]
  images <- forM (Set.toList (Set.difference sources (Map.keysSet existing))) $ \source -> do
    loaded <- try (filesRead (optFiles opts) (T.unpack source)) :: IO (Either IOException BS.ByteString)
    pure [(source, bytes) | Right bytes <- [loaded]]
  pure book {bookImages = Map.union existing (Map.fromList (concat images))}

-- | Writes the HTML site to build/html: its pages, its CSS, its index and its images, in the HTML syntax (root ADR 0432).
writeHtmlTarget :: FilePath -> BuildOptions -> HtmlConfig -> FileTable -> Book -> XhtmlSite -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writeHtmlTarget root opts hcfg ft book site = do
  let dir = root </> outputDirOf opts TargetHtml
      files = optFiles opts
  cleanDir dir
  forM_ (sitePages site) $ \(p, t) -> writeUtf8File (dir </> p) t
  writeUtf8File (dir </> "style.css") (siteCss site)
  writeUtf8File (dir </> "index.html") (indexPage hcfg ft book)
  -- the images plugins made are written from the book (docs/adr/0123)
  copied <- forM (siteAssets site) $ \(o, src) -> do
    bytes <- maybe (readOutputAsset files src) pure (Map.lookup (T.pack src) (bookImages book))
    createDirectoryIfMissing True (takeDirectory (dir </> o))
    BS.writeFile (dir </> o) bytes
    pure (dir </> o)
  pure (map ((dir </>) . fst) (sitePages site) <> [dir </> "style.css", dir </> "index.html"] <> copied, [], Nothing)

{- | Convert only monochrome assets; generated PNG paths cannot shadow an existing asset.
The images of drawn have the colours of their source, as in the PDF: the colour is
for the figures of files (root ADR 0403), and TikZ names its swatches (root ADR 0642).
-}
recolorWebFigures :: BuildOptions -> Style -> Set.Set Text -> Book -> XhtmlSite -> IO (Book, [Diagnostic])
recolorWebFigures opts style drawn book site = case figureColor style of
  Nothing -> pure (book, [])
  Just swatch -> do
    checked <- forM (filter ((`Set.notMember` drawn) . T.pack) (nub (map snd (siteAssets site)))) $ \path -> do
      let lower = T.toLower (T.pack path)
          svg = ".svg" `T.isSuffixOf` lower
          raster = any (`T.isSuffixOf` lower) [".png", ".jpg", ".jpeg"]
      result <-
        if not (svg || raster)
          then pure (Right Nothing)
          else do
            readResult <- try (maybe (filesRead (optFiles opts) path) pure (Map.lookup (T.pack path) (bookImages book))) :: IO (Either IOException BS.ByteString)
            let source = T.pack path
                unreadable code why = Left [(code, "図版を読めません: " <> source <> "（" <> why <> "）")]
                conversion why = [("G08113", "図版の色を変換できません: " <> source <> "（" <> why <> "）")]
            -- a figure Golem cannot read has the code of its cause, as in the PDF (G08010, G08137,
            -- G08011, root ADR 0547); G08113 is for one it reads and cannot recolour; each of them
            -- stops HTML and EPUB and removes their stale outputs (root ADR 0407)
            case readResult of
              Left problem -> pure (unreadable "G08010" (T.pack (show problem)))
              Right bytes
                | svg -> pure $ case Svg.readSvg bytes of
                    Left (Svg.SvgMalformed why) -> unreadable "G08010" why
                    Left (Svg.SvgBadSize why) -> unreadable "G08137" why
                    Left (Svg.SvgUnsupported problems) -> Left (svgProblemMessages source problems)
                    Right parsed
                      -- the active content HTML and EPUB refuse (G08014, docs/adr ADR 0039)
                      | Just found <- activeDiagnostic source (activeContent bytes) -> Left [found]
                      | otherwise ->
                          let original = P.SvgFigure (svgDrawing parsed)
                           in case recolorFigure swatch original of
                                P.SvgFigure drawing | P.SvgFigure drawing /= original -> Right (Just (False, TE.encodeUtf8 (drawingSvg drawing)))
                                _ -> Right Nothing
                | Left why <- P.readImage bytes -> pure (unreadable "G08010" (T.pack why))
                | otherwise -> either (Left . conversion) (Right . fmap (\(_, png) -> (True, png))) <$> safeRecolorRasterBytes swatch bytes
      pure (T.pack path, result)
    let failures = Map.fromList [(path, why) | (path, Left why) <- checked]
        diagnostics = [diagnostic code Error sp message | Document _ bs <- bookDocs book, Block sp _ _ (FigureBlock f) <- allFigures bs, Just found <- [Map.lookup (webSource f) failures], (code, message) <- found]
        taken = Set.fromList (Map.keys (bookImages book) <> [T.pack path | (out, src) <- siteAssets site, path <- [out, src]])
        (paths, images, _) = foldl' allocate (Map.empty, Map.empty, taken) [(path, png, bytes) | (path, Right (Just (png, bytes))) <- checked]
        allocate (pathMap, imageMap, used) (path, png, bytes) =
          let jpeg = any (`T.isSuffixOf` T.toLower path) [".jpg", ".jpeg"]
              base = "images/golem-color/" <> hex (P.sha256 bytes)
              candidate n = base <> (if n == (0 :: Int) then "" else "-" <> T.pack (show n)) <> ".png"
              unused n = if Set.member (candidate n) used then unused (n + 1) else candidate n
              target = if png && jpeg then unused 0 else path
           in (Map.insert path target pathMap, Map.insert target bytes imageMap, Set.insert target used)
        rewrite block' =
          block'
            { blockBody = case blockBody block' of
                FigureBlock f -> let old = webSource f; target = Map.findWithDefault old old paths in FigureBlock f {figWeb = if target == old then figWeb f else Just target, figCaption = map rewrite (figCaption f)}
                BulletList items -> BulletList [item {itemBlocks = map rewrite (itemBlocks item)} | item <- items]
                OrderedList items -> OrderedList [item {itemBlocks = map rewrite (itemBlocks item)} | item <- items]
                DefList groups -> DefList [group {dgDefs = map (map rewrite) (dgDefs group)} | group <- groups]
                FrameBlock name bs -> FrameBlock name (map rewrite bs)
                QuoteBlock bs -> QuoteBlock (map rewrite bs)
                TocBlock depth bs -> TocBlock depth (fmap rewrite bs)
                other -> other
            }
        docs = [Document fid (map rewrite bs) | Document fid bs <- bookDocs book]
    pure (book {bookDocs = docs, bookImages = Map.union images (bookImages book)}, diagnostics)
  where
    hex = T.pack . concatMap (\byte -> let value = showHex byte "" in replicate (2 - length value) '0' <> value) . BS.unpack

-- | Writes the EPUB of the site to build/epub/book.epub, under the name of 'draftName'.
writeEpubTarget :: FilePath -> BuildOptions -> Evaluated -> HtmlConfig -> FileTable -> Book -> XhtmlSite -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writeEpubTarget root opts e hcfg ft book site = do
  let project = evProject e
      manifest = projectManifest project
      style = evStyle e
      dir = root </> outputDirOf opts TargetEpub
      out = dir </> draftName (evDiagnostics e) "book.epub"
      isbn = fromMaybe Nothing (tgEpub (manifestTargets manifest))
      cfg = epubConfig (manifestMetadata manifest) isbn (maybe False pageVertical (stPage style))
      report (code, message) = ([], [diagnostic code Error (mkSpan (projectManifestFile project) 0 0) ("EPUB の page-map を読み込めません: " <> message)], Nothing)
  pageMap <- case tgEpubPageMap (manifestTargets manifest) of
    Nothing -> pure (Right (Map.empty, []))
    Just path -> do
      resolved <- filesResolve (optFiles opts) path
      case resolved of
        Left err -> pure (Left (if err == Missing then "G03272" else "G03273", T.pack path <> ": " <> T.pack (pathErrorMessage err)))
        Right rel -> do
          readResult <- try (filesRead (optFiles opts) rel) :: IO (Either IOException BS.ByteString)
          pure $ do
            bytes <- first (\err -> ("G03273", T.pack path <> ": " <> T.pack (show err))) readResult
            mapping <- first pageMapFailure (decodePageMap (BL.fromStrict bytes))
            first pageMapFailure $ resolvePageMapWithAst (Map.map sfAst (projectSources project)) (Map.map (\source -> (sfPath source, sfText source)) (projectSources project)) ft book mapping
  case pageMap of
    Left problem -> cleanDir dir >> pure (report problem)
    Right (anchors, links) -> do
      let epubSite = if Map.null anchors then site else renderXhtmlWithPageBreaks hcfg ft book anchors
      cleanDir dir
      createDirectoryIfMissing True dir
      writeEpubWith (readOutputAsset (optFiles opts)) out cfg {epPageList = links} ft book epubSite
      pure ([out], [], Nothing)

-- | Distinct causes of an invalid page map (root ADR 0386).
pageMapFailure :: PageMapError -> (Text, Text)
pageMapFailure = \case
  PageMapJson why -> ("G03274", why)
  PageMapSchema why -> ("G03275", why)
  PageMapStale why -> ("G03276", why)
  PageMapPosition why -> ("G03277", why)

-- | The images of the figures that HTML copies: the path under the output and the source (docs/adr/0123).
webImages :: Book -> [(FilePath, FilePath)]
webImages book = Map.toList (Map.fromList [(T.unpack (webOutput source), T.unpack source) | source <- Map.elems (imageAliases book)])

{- | Writes the Markdown of each source file to build/markdown, with the
images of the HTML output at their paths there (root ADR 0606).
-}
writeMarkdownTarget :: FilePath -> BuildOptions -> Evaluated -> Map Text [EntryPart Inline] -> FileTable -> Book -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writeMarkdownTarget root opts e bib ft book = do
  let style = evStyle e
      dir = root </> outputDirOf opts TargetMarkdown
      aliases = imageAliases book
      imagePath source = T.unpack (webOutput (Map.findWithDefault source source aliases))
      cfg = MarkdownConfig (mdLanguage (manifestMetadata (projectManifest (evProject e)))) (optProfile opts == Dev) (stTableCaption style == CaptionBelow) bib imagePath
      pages = renderMarkdown cfg ft book
  cleanDir dir
  forM_ pages $ \(p, t) -> writeUtf8File (dir </> p) t
  copied <- forM (webImages book) $ \(o, src) -> do
    bytes <- maybe (readOutputAsset (optFiles opts) src) pure (Map.lookup (T.pack src) (bookImages book))
    createDirectoryIfMissing True (takeDirectory (dir </> o))
    BS.writeFile (dir </> o) bytes
    pure (dir </> o)
  pure (map ((dir </>) . fst) pages <> copied, [], Nothing)

-- | Writes the plain text of each variant to build/text; @dev@ for the profile dev.
writeTextTarget :: FilePath -> BuildOptions -> Evaluated -> Map Text [EntryPart Inline] -> FileTable -> Book -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writeTextTarget root opts e bib ft book = do
  let manifest = projectManifest (evProject e)
      style = evStyle e
      md = manifestMetadata manifest
      dir = root </> outputDirOf opts TargetText
      -- without [targets.text], both variants, as when variants is omitted (golem-cli ADR 0002)
      variants = case tgText (manifestTargets manifest) of
        [] -> [TextVertical, TextHorizontal]
        vs -> vs
  cleanDir dir
  files <- forM variants $ \v -> do
    let (sub, gv) = case v of
          TextVertical -> ("vertical", GT.Vertical)
          TextHorizontal -> ("horizontal", GT.Horizontal)
    -- each document with the indents of its style (docs/adr ADR 0014)
    let pages = GT.renderText (mdLanguage md) (stNumbersVertical style) (optProfile opts == Dev) (textIndents . docStyles e) (textLists style) (stTableCaption style == CaptionBelow) bib (fromMaybe RubyAdjacentJukugo (lookup (rdAdjacent (compRuby (stComposition style))) rubyAdjacentNames)) gv ft book
    forM pages $ \(p, t) -> do
      let path = dir </> sub </> draftName (evDiagnostics e) p
      writeUtf8File path t
      pure path
  pure (concat files, [], Nothing)

{- | Writes the PDF for print to build/pdf with pages.json, where each of
its pages starts in the source (docs/adr ADR 0195), when @printed@, and the
PDF for the screen of the same layout to build/pdf-screen when @screen@
(root ADR 0431), or keeps the PDF for print in memory with its view for
golem preflight (@inMemory@), with the notices of the PDF.
-}
writePdfTarget :: FilePath -> Maybe (View -> [PdfFontUse] -> IO (Either [Diagnostic] ())) -> Maybe PdfComposition -> Placement -> Bool -> Bool -> BuildOptions -> Evaluated -> FileId -> Book -> Map Text [EntryPart Inline] -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
writePdfTarget root approve shared placement printed screen opts e diagFid book bib = do
  let project = evProject e
      style = evStyle e
      dir = root </> outputDirOf opts TargetPdf
      screenDir = root </> outputDirOf opts TargetPdfScreen
      name = draftName (evDiagnostics e) (pdfFileName (mdId (manifestMetadata (projectManifest project))))
      out = dir </> name
      screenOut = screenDir </> name
      pagesOut = dir </> "pages.json"
      platesOut = dir </> "plates.json"
      plates = Map.elems (stPlates style)
      screenPlateNotice =
        [ notice "G07168" (mkSpan diagFid 0 0) "画面用 PDF では、特色と加工版を代替色で表示します"
        | screen,
          not (null plates)
        ]
      dirs = [dir | printed] <> [screenDir | screen]
      -- the PDF/UA of [targets.pdf-screen] (root ADR 0431)
      declared = manifestTargets (projectManifest project)
      screenUa = if screen then Just (join (tgPdfScreen declared)) else Nothing
      versions = (if printed then pdfVersionFor declared False else Pdf16, if screen then pdfVersionFor declared True else Pdf17)
      declarationErrors = [d | printed, d <- evPdfaIntentDiagnostics e]
      inMemory = heldPlacement placement
      keepPrevious = hasPdfConcealment project book
      -- the plates of finishing are written apart, when there is one (root ADR 0840)
      separate = tgPdfFinishing declared /= FinishingInPdf && not (null (finishingPlatesOf style))
      sourceRuns = sum . map (runCount . pfRuns) . vwFrames
      obs = optTimings opts
      -- with the stages measured, a PDF is made whole in memory before it is written (root ADR 0801)
      serialize pdfTargets prepared = when (measuresStages obs) (observeStage obs PhasePdfSerialize pdfTargets (pdfCounts prepared) (void (Exception.evaluate (pdfBytes prepared))))
      writePrepared prepared path = if measuresStages obs then BS.writeFile path (pdfBytes prepared) else writePdfToFile prepared path
  let input = pdfInputOf opts e diagFid book bib
  typesetting <- case placement of
    PlacedForCaller reuse | printed, not screen -> preparePrintPdfReusing (printKept <$> reuse) obs (fst versions) declarationErrors golemVersion (optFonts opts) input
    _ -> fmap (,Nothing) <$> preparePdfOutputsWithSourceMapTimed (if printed && not inMemory && optSourceMap opts then WithSourceMap else NoSourceMap) (optForcePrint opts) obs shared printed screenUa versions declarationErrors golemVersion (optFonts opts) input
  let r = fst <$> typesetting
  -- G08008: code in the body role without [fonts.code] (golem-driver ADR 0017)
  -- G07045: kenten the PDF does not draw, with ruby (golem-driver ADR 0019)
  let fontNotice = codeFontNotice diagFid style (withFrameMarkup book) <> kentenRubyNotices (withFrameMarkup book)
  (productionReports, sheets) <- case r of
    Right ((_, _, view, _, _), _) | printed -> readProduction opts e name view
    _ -> pure ([], [])
  case r of
    Left ds -> do
      -- with a figure colour, a figure Golem cannot read stops the PDF as a failed conversion did
      -- (G08010, G08011 and G08137 instead of G08113, root ADR 0547), and removes the stale outputs too (root ADR 0406, root ADR 0407)
      let stale = map DiagnosticCode (["G08113", "G08160", "G07145"] <> (if isJust (figureColor style) then ["G08010", "G08011", "G08137"] else []))
      when (isNothing approve && not inMemory && not keepPrevious && any ((`elem` stale) . diagCode) ds) (mapM_ cleanDir dirs)
      pure ([], ds <> fontNotice, Nothing)
    Right ((output, notices, view, starts, screenOutput), fonts)
      -- golem preflight keeps the PDF in memory (golem-cli ADR 0006)
      | PlacedInMemory <- placement -> pure ([], notices <> fontNotice <> glyphs <> productionReports, Just (HeldPdf (pdfBytes output, view, Nothing)))
      -- G08100, G08103, G07127 and G07128 are errors in prod and stop the PDF; the PDF of an earlier build goes too (docs/adr 0081, docs/adr/0268, docs/adr/0389)
      -- G07128 is reported by buildCore, and only stops the PDF here
      | hasErrors (map (adjustForProfile (optProfile opts)) (glyphs <> notices <> productionReports <> pdfSidenoteIndents opts e diagFid)) -> do
          when (isNothing approve && not inMemory && not keepPrevious) (mapM_ cleanDir dirs)
          pure ([], notices <> fontNotice <> glyphs <> productionReports, Nothing)
      | PlacedForCaller reuse <- placement -> do
          inputs <- layoutInputs opts e (map (T.unpack . fvPath) (vwFonts view))
          let bytes = pdfBytes output
              (layoutMap, mapAfter) = layoutMapReusing (bsMap <$> reuse) "final" e bytes view inputs
              made =
                BookOutput
                  { boPdf = bytes,
                    boLayoutMap = layoutMap,
                    boPages = TE.encodeUtf8 (pagesJson (Map.map (\sf -> (sfPath sf, sfText sf)) (projectSources project)) (if keepPrevious then map (const Nothing) starts else starts)),
                    boPageValues = foldMap (pageValuesJson (optPublication opts) inputs (manuscriptNames e) book) (pdfBookPages output),
                    boPageCount = length (vwPages view),
                    boFonts = fonts,
                    boPageHashes = pdfPageHashes output,
                    boDiagnostics = [],
                    boSources = Map.empty
                  }
              after = (\(fontsAfter, layout, pages, streams) -> BookState fontsAfter layout pages streams) <$> either (const Nothing) snd typesetting <*> mapAfter
          pure ([], reports, Just (HeldBook made after))
      | otherwise -> do
          confirmed <- maybe (pure (Right ())) (\confirm -> confirm view fonts) approve
          case confirmed of
            Left refused -> pure ([], notices <> fontNotice <> glyphs <> productionReports <> refused, Nothing)
            Right () -> do
              printedFiles <-
                if printed && separate
                  then observeSpan (optTimings opts) PhasePdfWrite [TTargetPdf] $ publishPlateSet dir $ do
                    serialize [TTargetPdf] output
                    let bytes = pdfBytes output
                        apart = fromRight [] (pdfPlates output)
                        plateFiles = [(plate, plateFileName name plate, ppBytes plate) | plate <- apart]
                        left = [plate | plate <- plates, plateName plate `notElem` map snd (finishingPlatesOf style)]
                        sourceStarts = if keepPrevious then map (const Nothing) starts else starts
                        json = [("plates.json", BL.toStrict (printPlatesJson bytes left)) | not (null left)] <> [("finishing-plates.json", BL.toStrict (finishingPlatesJson bytes plates plateFiles))]
                    sourceMap <- if optSourceMap opts then observeStage obs PhasePdfSourceMap [TTargetPdf] [IrCount "sourceRun" (sourceRuns view) (sourceRuns view) 0] (sourceMapArtifact opts e bytes view (pdfBookPages output)) else pure []
                    pure $
                      [(name, bytes), ("pages.json", TE.encodeUtf8 (pagesJson (Map.map (\sf -> (sfPath sf, sfText sf)) (projectSources project)) sourceStarts))]
                        <> [(file, plate) | (_, file, plate) <- plateFiles]
                        <> json
                        <> productionFiles e sheets name bytes view
                        <> sourceMap
                        <> [("forced-print.json", BL.toStrict (forcedRecord (diagnosticSources (diagFid == evStyleFile e) e) (optForcePrint opts) bytes (filter isForced notices))) | not (Set.null (optForcePrint opts))]
                  else
                    if printed
                      then observeSpan (optTimings opts) PhasePdfWrite [TTargetPdf] $ do
                        cleanDir dir
                        createDirectoryIfMissing True dir
                        -- where each page starts in the source, next to the PDF (docs/adr ADR 0195)
                        let sourceStarts = if keepPrevious then map (const Nothing) starts else starts
                        writeUtf8File pagesOut (pagesJson (Map.map (\sf -> (sfPath sf, sfText sf)) (projectSources project)) sourceStarts)
                        -- the source map of the same layout, before the PDF (root ADR 0663)
                        let bytes = pdfBytes output
                            runs = sourceRuns view
                            mapStage = if optSourceMap opts then observeStage obs PhasePdfSourceMap [TTargetPdf] [IrCount "sourceRun" runs runs 0] else id
                        serialize [TTargetPdf] output
                        sourceMap <- mapStage $ do
                          made <- sourceMapArtifact opts e bytes view (pdfBookPages output)
                          forM_ made $ \(file, json) -> BS.writeFile (dir </> file) json
                          pure made
                        -- what --force-print passed, before the PDF too, so that no PDF is without it (root ADR 0798)
                        let forced = not (Set.null (optForcePrint opts))
                            recordOut = dir </> "forced-print.json"
                        when forced $
                          BL.writeFile recordOut (forcedRecord (diagnosticSources (diagFid == evStyleFile e) e) (optForcePrint opts) bytes (filter isForced notices))
                        let instructions = productionFiles e sheets name bytes view
                        forM_ instructions $ \(file, content) -> BS.writeFile (dir </> file) content
                        unless (null plates) (BL.writeFile platesOut (printPlatesJson bytes plates))
                        -- the bytes made for a file next to the PDF are written as they are: writePrepared would make the PDF again (root ADR 0881)
                        if optSourceMap opts || forced || not (null plates && null instructions)
                          then BS.writeFile out bytes
                          else writePrepared output out
                        pure ([out, pagesOut] <> [dir </> file | (file, _) <- instructions] <> [platesOut | not (null plates)] <> [dir </> file | (file, _) <- sourceMap] <> [recordOut | forced])
                      else pure []
              -- the PDF for the screen alone, without pages.json (root ADR 0431)
              screenFiles <- case screenOutput of
                Just prepared | screen -> observeSpan (optTimings opts) PhasePdfWrite [TTargetPdfScreen] $ do
                  cleanDir screenDir
                  createDirectoryIfMissing True screenDir
                  serialize [TTargetPdfScreen] prepared
                  writePrepared prepared screenOut
                  pure [screenOut]
                _ -> pure []
              pure (printedFiles <> screenFiles, reports, Nothing)
      where
        reports = notices <> fontNotice <> glyphs <> productionReports <> screenPlateNotice <> [d | printed, d <- foldWarnings opts e diagFid view <> plateWarnings diagFid view]
        -- G08100: the characters drawn as glyph 0, from the characters of the view (docs/adr 0081);
        -- an error in every profile when the PDF is a PDF/X-4 (golem-pdf ADR 0019)
        x4 = printed && isJust (stIntent (evStyle e))
        glyphs = [(diagnostic "G08100" (if x4 then Error else Warning) (mgSpan m) (mgMessage m)) {diagFacts = mgFacts m} | m <- missingGlyphs view]
  where
    printKept state = (bsFonts state, bsLayout state, bsPages state, bsStreams state)

-- | An insert as it is bound, with the name and the bytes of the PDF printed on it.
type Sheet = (Insert, Maybe (FilePath, BS.ByteString))

{- | What a PDF for print of the book by its name says of [production], and its
inserts: the faults of 'sameNames' and 'readInserts' and the notices of
'edgeNotices'.
-}
readProduction :: BuildOptions -> Evaluated -> FilePath -> View -> IO ([Diagnostic], [Sheet])
readProduction opts e book view = do
  (faults, sheets) <- readInserts opts e view
  pure (sameNames e book sheets view <> faults <> edgeNotices e view, sheets)

{- | G08169 for the PDF of the book by its name when a file to write beside it
has that name: the lines of the die (root ADR 0843) or the copy of the PDF
of an insert (root ADR 0847). A file system may not tell the cases of the
letters apart. The PDFs of the plates of finishing are longer than the name
of the book and end with a role, and so meet none of these.
-}
sameNames :: Evaluated -> FilePath -> [Sheet] -> View -> [Diagnostic]
sameNames e book sheets view =
  [ diagnostic "G08169" Error (PM.manifestValueAt (projectManifestFile project) (projectManifestText project) (map PM.ValueKey ["metadata", "id"])) ("本の PDF と" <> what <> "が、同じ名前になります: " <> T.pack name)
  | (what, name) <- [("型の線の PDF", dieFileName) | isJust (vwDiePdf view)] <> [("別紙の PDF の写し", copy) | (_, Just (copy, _)) <- sheets],
    T.toLower (T.pack name) == T.toLower (T.pack book)
  ]
  where
    project = evProject e

-- | The PDF of the lines of the die beside that of the book (root ADR 0843).
dieFileName :: FilePath
dieFileName = "die.pdf"

{- | G08168 for each side of [production.edges] whose colour is not its finish
alone: a figure or a fill goes on over its trim line on these pages (root
ADR 0845).
-}
edgeNotices :: Evaluated -> View -> [Diagnostic]
edgeNotices e view =
  [ (diagnostic "G08168" Notice (PM.manifestValueAt (projectManifestFile project) (projectManifestText project) [PM.ValueKey "production", PM.ValueKey "edges", PM.ValueKey "sides", PM.ValueIndex index]) (name side <> "の仕上がりの線を越える図版か塗りがあり、加工する断面にその色が出ます（PDF の " <> runs pages <> " ページ目）"))
      { diagFacts = [pagesFact pages]
      }
  | Just edges <- [manifestProduction (projectManifest project) >>= prodEdges],
    let written = zip (toList (edgeSides edges)) [0 ..],
    (side, pages) <- colouredEdges (sort (map fst written)) view,
    Just index <- [lookup side written]
  ]
  where
    project = evProject e
    name = \case
      Fore -> "小口"
      Head -> "天"
      Tail -> "地"
    -- every page, those in a row from the first to the last
    runs = T.intercalate "、" . map run . foldr step []
    step page = \case
      (from, to) : rest | from == page + 1 -> (page, to) : rest
      rest -> (page, page) : rest
    run (from, to)
      | from == to = T.show from
      | otherwise = T.show from <> "〜" <> T.show to

{- | The inserts of [production] in the order they are bound, with their
PDFs, and what stops the PDF of the book: G08165 for a place
after the last page, G08166 for a PDF that cannot be read and G08167 for
one that does not fit its sheets (root ADR 0847).
-}
readInserts :: BuildOptions -> Evaluated -> View -> IO ([Diagnostic], [Sheet])
readInserts opts e view = first concat . unzip <$> mapM sheet (boundOrder (maybe [] prodInserts (manifestProduction (projectManifest project))))
  where
    project = evProject e
    pageCount = length (vwPages view)
    sheet (index, insert, name) = do
      let fault key code = diagnostic code Error (PM.manifestValueAt (projectManifestFile project) (projectManifestText project) (map PM.ValueKey ["production", "inserts"] <> (PM.ValueIndex index : map PM.ValueKey key)))
          late =
            [ fault ["position", "after-page"] "G08165" ("after-page = " <> T.show n <> " の後ろに、本文のページがありません（全 " <> T.show pageCount <> " ページ）。本文の後に入れるなら position = \"back\" と書きます")
            | AfterPage n <- [insPosition insert],
              n >= pageCount
            ]
          artwork = fault ["artwork"]
      case (,) <$> insArtwork insert <*> name of
        Nothing -> pure (late, (insert, Nothing))
        Just (path, copy) -> do
          bytes <- try (readOutputAsset (optFiles opts) path) :: IO (Either IOException BS.ByteString)
          let wrong = case bytes of
                Left _ -> [artwork "G08166" ("別紙の PDF を読めません: " <> T.pack path)]
                Right pdf -> either (\why -> [artwork "G08166" ("別紙の PDF を読めません: " <> T.pack path <> "（" <> why <> "）")]) (map (artwork "G08167") . unfit insert) (pageTrimSizes pdf)
          pure (late <> wrong, (insert, (copy,) <$> either (const Nothing) Just bytes))
    -- a side of each leaf is a page, of the size of the book to 0.01 mm
    unfit insert sizes =
      [ "別紙の PDF は " <> T.show (length sizes) <> " ページです。leaves = " <> T.show (insLeaves insert) <> " の表と裏に刷る " <> T.show (2 * toInteger (insLeaves insert)) <> " ページにします"
      | toInteger (length sizes) /= 2 * toInteger (insLeaves insert)
      ]
        <> take
          1
          [ "別紙の PDF の " <> T.show n <> " ページめの仕上がりは " <> size (toMm w) (toMm h) <> " で、本文の " <> size width height <> " と違います"
          | Rect _ _ trimW trimH : _ <- [map pfTrimBox (vwFrames view)],
            let (width, height) = (GL.fromSp GL.Mm trimW, GL.fromSp GL.Mm trimH),
            (n, (w, h)) <- zip [1 :: Int ..] sizes,
            abs (toMm w - width) > 1 / 100 || abs (toMm h - height) > 1 / 100
          ]
    toMm pt = pt * 254 / 720
    size w h = "幅 " <> showRationalDigits 3 w <> " mm、高さ " <> showRationalDigits 3 h <> " mm"

{- | production.json and production.txt of a PDF for print, by its name and
its bytes, of a book with [production] (root ADR 0842), and the PDFs of
its inserts (root ADR 0847) and of the lines of its die (root ADR 0843).
-}
productionFiles :: Evaluated -> [Sheet] -> FilePath -> BS.ByteString -> View -> [(FilePath, BS.ByteString)]
productionFiles e sheets name bytes view =
  [ file
  | Just production <- [manifestProduction (projectManifest (evProject e))],
    Rect x y w h : _ <- [map pfTrimBox (vwFrames view)],
    let made = instructionsOf production [BoundInsert insert (bimap T.pack pdfDigestHex <$> printed) | (insert, printed) <- sheets] side (T.pack name) (pdfDigestHex bytes) (toInteger (length (vwPages view))) (x, y, x + w, y + h)
        told = made {inDie = dieInstructions (x, y) (diePlate (evStyle e)) ((\pdf -> (T.pack dieFileName, pdfDigestHex pdf)) <$> vwDiePdf view) <$> die},
    file <- [("production.json", BL.toStrict (instructionsJson told)), ("production.txt", TE.encodeUtf8 (instructionsText told))] <> [(dieFileName, pdf) | Just pdf <- [vwDiePdf view]] <> mapMaybe snd sheets
  ]
  where
    die = styleDie (evStyle e) >>= either (const Nothing) Just
    side =
      stPage (evStyle e) >>= \page -> case pageLayout page of
        SinglePage -> Nothing
        FacingLeft -> Just BoundLeft
        FacingRight -> Just BoundRight

{- | layout-map.json of a PDF for print when --source-map is given (root
ADR 0663), with the inputs of the build: the manuscripts and the settings
by their paths in the project, plugins.lock when there is one, the
extensions of the project by their names, the fonts embedded, and the
version of Golem; and the places in the manuscripts of the clusters
drawn. With the pages of the book, page-values.json of the same inputs too
(root ADR 0830).
-}
sourceMapArtifact :: BuildOptions -> Evaluated -> BS.ByteString -> View -> Maybe BookPages -> IO [(FilePath, BS.ByteString)]
sourceMapArtifact opts e pdf view pages
  | not (optSourceMap opts) = pure []
  | otherwise = do
      inputs <- layoutInputs opts e (map (T.unpack . fvPath) (vwFonts view))
      let paths = manuscriptNames e
      pure $
        ("layout-map.json", layoutMapFrom "final" e pdf view inputs)
          : [("page-values.json", pageValuesJson (optPublication opts) inputs paths book known) | Just known <- [pages], Just book <- [evBook e]]

-- | The bytes of layout-map.json of a mode, with more inputs (root ADR 0662, root ADR 0663).
layoutMapOf :: Text -> [(Text, BS.ByteString)] -> BuildOptions -> Evaluated -> BS.ByteString -> View -> IO BS.ByteString
layoutMapOf mode more opts e pdf view = do
  inputs <- layoutInputs opts e (map (T.unpack . fvPath) (vwFonts view))
  pure (layoutMapFrom mode e pdf view (inputs <> more))

-- | The bytes of layout-map.json of a mode with the inputs given.
layoutMapFrom :: Text -> Evaluated -> BS.ByteString -> View -> [(Text, BS.ByteString)] -> BS.ByteString
layoutMapFrom mode e pdf view = fst . layoutMapReusing FromScratch mode e pdf view

-- | 'layoutMapFrom' of a process that may stay (root ADR 0896).
layoutMapReusing :: Reuse MapKept -> Text -> Evaluated -> BS.ByteString -> View -> [(Text, BS.ByteString)] -> (BS.ByteString, Maybe MapKept)
layoutMapReusing reuse mode e pdf view inputs = layoutMapJsonReusing reuse mode pdf inputs texts (vwFrames view)
  where
    texts = Map.map (\sf -> (slashedPath (sfPath sf), sfText sf)) (projectSources (evProject e))

-- | The names of the manuscripts by their files, as the files beside the PDF have them.
manuscriptNames :: Evaluated -> Map FileId Text
manuscriptNames = Map.map (slashedPath . sfPath) . projectSources . evProject

-- | A path with the separators of a manuscript's name.
slashedPath :: FilePath -> Text
slashedPath = T.intercalate "/" . map T.pack . splitDirectories

-- | The inputs of a layout by their logical names, with the fonts of the paths given (root ADR 0663).
layoutInputs :: BuildOptions -> Evaluated -> [FilePath] -> IO [(Text, BS.ByteString)]
layoutInputs opts e fontPaths = do
  root <- canonicalizePath (optRoot opts)
  let project = evProject e
      orNothing :: IO a -> IO (Maybe a)
      orNothing act = either (\(_ :: IOException) -> Nothing) Just <$> try act
      fontName path = let rel = makeRelative root path in if isRelative rel then rel else takeFileName path
      named name = fmap (name,)
      fontInput f = do
        let given = root </> f
        path <- fromMaybe given <$> orNothing (canonicalizePath given)
        named ("font:" <> slashedPath (fontName path)) <$> orNothing (BS.readFile path)
  manuscripts <- traverse (\sf -> named ("manuscript:" <> slashedPath (sfPath sf)) <$> orNothing (filesRead (optFiles opts) (sfPath sf))) (Map.elems (projectSources project))
  settings <- traverse (\f -> named ("settings:" <> T.pack f) <$> orNothing (filesRead (optFiles opts) f)) ["manifest.toml", "style.toml"]
  fonts <- traverse fontInput fontPaths
  lock <- traverse (\f -> named ("settings:" <> T.pack f) <$> orNothing (filesRead (optFiles opts) f)) ["plugins.lock" | not (Map.null (PM.manifestPlugins (projectManifest project)))]
  extensions <- traverse (\(name, path) -> named ("extension:" <> name) <$> orNothing (filesRead (optFiles opts) path)) [(name, path) | (name, d) <- Map.toList (PM.manifestPlugins (projectManifest project)), PM.PluginPath path <- [PM.pdSource d]]
  pure (catMaybes (manuscripts <> settings <> lock <> extensions <> fonts) <> [("typesetter:golem", TE.encodeUtf8 golemVersion)])

{- | golem build --galley (root ADR 0662): the book set again in the format
of [galley] over the bundled galley/style.toml, apart from the final
layout, written with its layout-map.json of the mode galley to
build/galley; nothing else of build/ changes. With the redlines, those of
the snapshot given, or the open tickets of .golem/redlines/ whose places
are confirmed, go in the right column; a redline that cannot be printed
is G07169 and nothing is written.
-}
buildGalley :: GalleyRequest -> BuildOptions -> IO BuildResult
buildGalley = buildGalleyWithApproval Nothing

buildGalleyWithApproval :: Maybe FontApproval -> GalleyRequest -> BuildOptions -> IO BuildResult
buildGalleyWithApproval approval request opts = do
  hasRoot <- doesDirectoryExist (optRoot opts)
  let galleyCacheDir = if hasRoot then Just (optRoot opts </> ".golem/cache/galley") else Nothing
  ev <- evaluateProjectWithCache (fmap (</> "eval") galleyCacheDir) (optFiles opts) Map.empty (optProfile opts) (optRoot opts)
  case ev of
    Left f -> pure (BuildResult (finish (pfDiagnostics f)) (pfSources f) [])
    Right e -> do
      hasStyle <- isPresent (optFiles opts) "style.toml"
      let project = evProject e
          styleFid = evStyleFile e
          infos = diagnosticSources hasStyle e
          diagFid = if hasStyle then styleFid else projectManifestFile project
          errors = evDiagnostics e <> maybeToList (rubySpeechConflict e TargetPdf)
          found = errors <> editionDiagnostics opts e
          manifestSpan = mkSpan (projectManifestFile project) 0 0
          stop ds = pure (BuildResult (finish ds) infos [])
          sources = [(T.pack (map (\c -> if c == '\\' then '/' else c) (sfPath sf)), fid) | (fid, sf) <- Map.toList (projectSources project)]
          refused (rid, why) = diagnostic "G07169" Error manifestSpan ("赤字 " <> rid <> " をゲラに載せられません: " <> why)
      case (evBook e, resolveGalley diagFid (evStyleText e)) of
        (_, Left ds) -> stop (found <> ds)
        (Just book, Right galley) | not (hasErrors found) -> do
          manuscripts <- Map.fromList . catMaybes <$> mapM (\(path, fid) -> fmap (\b -> (path, (fid, b))) . either (\(_ :: IOException) -> Nothing) Just <$> try (filesRead (optFiles opts) (T.unpack path))) sources
          -- the redlines to print and the inputs they come from
          chosen <- case request of
            GalleyRequest False _ -> pure (Right ([], []))
            GalleyRequest True (Just file) -> do
              bytes <- try (BS.readFile file)
              pure $ case bytes of
                Left (_ :: IOException) -> Left [diagnostic "G07169" Error manifestSpan ("赤字のスナップショットを読めません: " <> T.pack file)]
                Right b -> case parseSnapshot b of
                  Left why -> Left [diagnostic "G07169" Error manifestSpan ("赤字のスナップショットを読めません: " <> T.pack file <> ": " <> why)]
                  Right snap -> either (Left . map refused) (\ts -> Right (ts, [("redlines:snapshot", b)])) (snapshotTickets manuscripts snap)
            GalleyRequest True Nothing -> do
              entries <- readRedlines (optRoot opts)
              targets <- readTargets (optRoot opts) (ticketTargets entries)
              pure $ case openTickets entries targets of
                Left stops -> Left (map refused stops)
                Right ts ->
                  let one t = case (lookup (otFile t) sources, redlineLabel (otAuthor t) (otCreatedAt t)) of
                        (Just fid, Right label) -> Right (GalleyTicket (otId t) fid (otStart t) (otEnd t) label (otText t))
                        (Nothing, _) -> Left (otId t, "プロジェクトにない原稿を指しています")
                        (_, Left why) -> Left (otId t, why)
                   in case [(rid, why) | Left (rid, why) <- map one ts] of
                        [] -> Right (rights (map one ts), [("redlines:" <> T.pack p, b) | (p, EntryBytes b) <- entries])
                        stops -> Left (map refused stops)
          case chosen of
            Left ds -> stop (found <> ds)
            Right (tickets, more) -> do
              let area = galleyArea galley
                  styled = galleyStyle galley area (evStyle e)
                  e' = e {evStyle = styled}
                  -- the inputs of the instance ID: those of the final layout, the resolved format and the redlines printed
                  inputs = piInputs (pdfInputOf opts {optMarks = NoMarks} e diagFid book (evBibliography e)) <> [TE.encodeUtf8 (T.pack (show galley)), TE.encodeUtf8 (T.pack (show tickets))]
                  input = (pdfInputOf opts {optMarks = NoMarks} e' diagFid (galleyBook book) (evBibliography e)) {piMasters = Map.empty, piInputs = inputs}
                  dir = maybe (optRoot opts) approvalStage approval </> galleyDir (editionNameOf opts)
                  out = dir </> draftName (evDiagnostics e) (pdfFileName (mdId (manifestMetadata (projectManifest project))))
                  confirmApproval handshake pdfFonts =
                    confirmFontPlan handshake (optFiles opts) (const styled) (manifestTargets (projectManifest project)) [] (mkSpan diagFid 0 0) [TargetPdf] [] [] (map unnamedFontUse pdfFonts)
              r <- prepareGalleyPdfWithCache galleyCacheDir (galleyOverlay galley area tickets) golemVersion (optFonts opts) input
              case r of
                Left ds -> stop (found <> ds)
                Right ((output, notices, view, _, _), pdfFonts) -> do
                  let baseDiags = found <> notices
                  if hasErrors (finish baseDiags)
                    then stop baseDiags
                    else do
                      confirmed <- maybe (pure (Right ())) (`confirmApproval` pdfFonts) approval
                      case confirmed of
                        Left approvalStops -> stop (baseDiags <> approvalStops)
                        Right () -> do
                          let bytes = pdfBytes output
                          json <- layoutMapOf "galley" (("settings:galley/style.toml", TE.encodeUtf8 bundledGalleyText) : more) opts e bytes view
                          cleanDir dir
                          createDirectoryIfMissing True dir
                          -- the map before the PDF, as the final layout writes them (root ADR 0663)
                          BS.writeFile (dir </> "layout-map.json") json
                          BS.writeFile out bytes
                          pure (BuildResult (finish baseDiags) infos [out, dir </> "layout-map.json"])
        _ -> stop errors
  where
    finish = finishDiagnostics (optProfile opts) (if optNoNotices opts then Nothing else Just Set.empty) Set.empty (optVerbose opts)

{- | plates.json, of the plates in the PDF. It is of version 1 (root ADR 0660)
unless one of them has a material or a role that version 1 does not know,
and then of version 2 (root ADR 0839); a plate that went to a PDF of its own
does not count (root ADR 0840). Encoding pairs preserve key order.
-}
printPlatesJson :: BS.ByteString -> [PrintPlate] -> BL.ByteString
printPlatesJson pdf plates =
  Json.encodingToLazyByteString
    ( Json.pairs
        ( "version" Aeson..= (if second then 2 else 1 :: Int)
            <> "pdfSha256" Aeson..= pdfDigestHex pdf
            <> Json.pair "plates" (Json.list plateEntry plates)
        )
    )
  where
    second = any (\plate -> isJust (plateMaterial plate) || plateRole plate `elem` ["deboss", "cut", "crease", "perforate"]) plates
    plateEntry (PrintPlate name role (c, m, y, k) maxHeight material) =
      Json.pairs
        ( "name" Aeson..= name
            <> "role" Aeson..= role
            <> "cmyk" Aeson..= [c, m, y, k]
            <> "maxUm" Aeson..= maxHeight
            <> (if second then "material" Aeson..= material else mempty)
        )

-- | The name of the PDF of a plate of finishing next to the PDF for print, @novel.01-foil.pdf@ (root ADR 0840).
plateFileName :: FilePath -> PlatePdf -> FilePath
plateFileName pdf plate = dropExtension pdf <> "." <> printf "%02d" (ppNumber plate) <> "-" <> T.unpack (ppRole plate) <> ".pdf"

{- | finishing-plates.json (root ADR 0840): every plate of finishing in the
order of plates.json, with the file of its PDF and the pages of the PDF for
print that the pages of the file are of; without a file when no page paints
it. The material is that of the plate (root ADR 0839).
-}
finishingPlatesJson :: BS.ByteString -> [PrintPlate] -> [(PlatePdf, FilePath, BS.ByteString)] -> BL.ByteString
finishingPlatesJson pdf plates files =
  Json.encodingToLazyByteString . Json.pairs $
    "version" Aeson..= (1 :: Int)
      <> "printPdfSha256" Aeson..= pdfDigestHex pdf
      <> Json.pair "plates" (Json.list plateEntry [plate | plate <- plates, plateRole plate `elem` finishingRoles])
  where
    plateEntry plate =
      let written = listToMaybe [(file, bytes, ppPages apart) | (apart, file, bytes) <- files, ppName apart == plateName plate]
       in Json.pairs $
            "name" Aeson..= plateName plate
              <> "role" Aeson..= plateRole plate
              <> "material" Aeson..= plateMaterial plate
              <> "file" Aeson..= ((\(file, _, _) -> file) <$> written)
              <> "sha256" Aeson..= ((\(_, bytes, _) -> pdfDigestHex bytes) <$> written)
              <> "pages" Aeson..= maybe [] (\(_, _, pages) -> pages) written

-- | The SHA-256 of a PDF in lower-case hexadecimal.
pdfDigestHex :: BS.ByteString -> Text
pdfDigestHex = TE.decodeUtf8 . BL.toStrict . B.toLazyByteString . B.byteStringHex . P.sha256

{- | forced-print.json (root ADR 0798): the codes named and the diagnostics
passed, without a time or an absolute path.
-}
forcedRecord :: Map FileId SourceInfo -> Set.Set ForceCode -> BS.ByteString -> [Diagnostic] -> BL.ByteString
forcedRecord sources codes pdf passed =
  (<> "\n") . Json.encodingToLazyByteString . Json.pairs $
    "version" Aeson..= (1 :: Int)
      <> "golem" Aeson..= golemVersion
      <> "pdfSha256" Aeson..= pdfDigestHex pdf
      <> "codes" Aeson..= map forceCodeText (Set.toAscList codes)
      <> Json.pair "diagnostics" (Json.list entry (sortDiagnostics passed))
  where
    entry d =
      let DiagnosticCode code = diagCode d
       in Json.pairs ("code" Aeson..= code <> "message" Aeson..= diagMessage d <> foldMap (place (diagSpan d)) (Map.lookup (spanFile (diagSpan d)) sources))
    place sp source =
      let LineCol line column = offsetToLineCol (siLines source) (spanStart sp)
       in "file" Aeson..= siPath source <> "line" Aeson..= (line + 1) <> "column" Aeson..= (column + 1)

{- | A named PDF set and ready to write, or the errors that stopped it, with
the fonts that it embeds (root ADR 0775).
-}
data PreparedNamedPdf = PreparedNamedPdf
  { npName :: !PdfOutputName,
    npSetting :: !ResolvedPdfOutput,
    -- | the options of its group, with the crop marks it is set with
    npOptions :: !BuildOptions,
    npEvaluated :: !Evaluated,
    npOutput :: !(Either [Diagnostic] ((BS.ByteString, [Diagnostic], View, [Maybe (FileId, Int)]), [PdfFontUse])),
    -- | the notices of the fonts and the kenten of the book
    npBookNotices :: ![Diagnostic],
    -- | G07128 of its layout, which stops the PDF where it is an error
    npSidenotes :: ![Diagnostic],
    -- | G07173 of its folds (root ADR 0797) and G08162 of its plates (root ADR 0837), reported when it is written
    npFoldWarnings :: [Diagnostic],
    -- | what is wrong with the inserts of [production], which stops the PDF (root ADR 0847)
    npProductionReports :: [Diagnostic],
    npSheets :: [Sheet]
  }

-- | Write the named PDFs, a group of the same crop marks at a time.
writeNamedPdfTargets :: FilePath -> (CropMarks -> PdfComposition) -> Bool -> BuildOptions -> Evaluated -> FileId -> Book -> Map Text [EntryPart Inline] -> [(PdfOutputName, ResolvedPdfOutput)] -> IO [([FilePath], [Diagnostic], Maybe HeldPdf)]
writeNamedPdfTargets root composition inMemory opts e fid book bib requests =
  concat <$> traverse (mapM (publishNamedPdf root inMemory) <=< prepareNamedPdfs composition inMemory opts e fid book bib) (namedPdfGroups opts requests)

-- | The named PDFs grouped by their crop marks: those of the PDF for the screen have none.
namedPdfGroups :: BuildOptions -> [(PdfOutputName, ResolvedPdfOutput)] -> [[(PdfOutputName, ResolvedPdfOutput)]]
namedPdfGroups opts requests
  | optMarks opts == NoMarks = [requests]
  | otherwise = let (printRequests, screenRequests) = partition ((== PdfBasePrint) . resolvedPdfBase . snd) requests in [printRequests, screenRequests]

-- | Adapt the shared composition to the resolved declaration and identity of each PDF of a group.
prepareNamedPdfs :: (CropMarks -> PdfComposition) -> Bool -> BuildOptions -> Evaluated -> FileId -> Book -> Map Text [EntryPart Inline] -> [(PdfOutputName, ResolvedPdfOutput)] -> IO [PreparedNamedPdf]
prepareNamedPdfs _ _ _ _ _ _ _ [] = pure []
prepareNamedPdfs composition inMemory opts e fid book bib group@((_, firstSetting) : _) =
  zipWithM prepared group =<< renderGroup (optTimings opts) (composition (optMarks groupOpts)) golemVersion input (map withSettings group)
  where
    renderGroup
      | not inMemory && optSourceMap opts = renderNamedPdfOutputsWithSourceMap WithSourceMap
      | otherwise = renderNamedPdfOutputs
    project = evProject e
    style = evStyle e
    groupOpts = if resolvedPdfBase firstSetting == PdfBaseScreen then opts {optMarks = NoMarks} else opts
    input = pdfInputOf groupOpts e fid book bib
    manifest = projectManifest project
    declared = manifestTargets manifest
    withSettings (name, setting) =
      let targets = declared {tgPdfA = resolvedPdfA setting, tgPdfUa = resolvedPdfUa setting, tgPdfFinishing = FinishingInPdf, tgPdfRubySpeech = Just (resolvedPdfRubySpeech setting), tgPdfScreenRubySpeech = Just (resolvedPdfRubySpeech setting)}
          namedProject = project {projectManifest = manifest {manifestTargets = targets}}
          effectiveStyle = style {stIntent = resolvedPdfIntent setting}
          identity = TE.encodeUtf8 ("named-pdf " <> pdfOutputNameText name <> " " <> T.pack (show setting))
       in (setting, input {piProject = namedProject, piStyle = effectiveStyle, piInputs = piInputs input <> [identity]})
    prepared (name, setting) output = do
      (faults, sheets) <- case output of
        Right ((_, _, view, _), _) | resolvedPdfBase setting == PdfBasePrint -> readProduction opts e (pdfFileName (mdId (manifestMetadata manifest))) view
        _ -> pure ([], [])
      pure $ PreparedNamedPdf name setting groupOpts e output (codeFontNotice fid style (withFrameMarkup book) <> kentenRubyNotices (withFrameMarkup book)) (pdfSidenoteIndents groupOpts e fid) [d | Right ((_, _, view, _), _) <- [output], d <- foldWarnings groupOpts e fid view <> (if resolvedPdfBase setting == PdfBasePrint then plateWarnings fid view else [])] faults sheets

-- | What the making of a named PDF reports: the errors that stopped it, or its notices and the characters without a glyph.
namedPdfReports :: PreparedNamedPdf -> [Diagnostic]
namedPdfReports p = case npOutput p of
  Left ds -> ds
  Right ((_, notices, view, _), _) -> notices <> [(diagnostic "G08100" Warning (mgSpan m) (mgMessage m)) {diagFacts = mgFacts m} | m <- missingGlyphs view] <> npProductionReports p

-- | 'namedPdfReports' with what else stops the PDF where it is an error in the profile.
namedPdfFindings :: PreparedNamedPdf -> [Diagnostic]
namedPdfFindings p = namedPdfReports p <> either (const []) (const (npSidenotes p)) (npOutput p)

namedPdfStopped :: PreparedNamedPdf -> Bool
namedPdfStopped p = isLeft (npOutput p) || hasErrors (map (adjustForProfile (optProfile (npOptions p))) (namedPdfFindings p))

-- | The result of a named PDF under its name, with the notices of the book.
namedPdfResult :: PreparedNamedPdf -> ([FilePath], [Diagnostic], Maybe HeldPdf) -> ([FilePath], [Diagnostic], Maybe HeldPdf)
namedPdfResult p (paths, ds, pdf) = (paths, map (forNamedPdf (npName p)) (ds <> npBookNotices p), pdf)

-- | A named PDF that is not written, as its build with font approval stopped (root ADR 0775).
withheldNamedPdf :: PreparedNamedPdf -> ([FilePath], [Diagnostic], Maybe HeldPdf)
withheldNamedPdf p = namedPdfResult p ([], if namedPdfStopped p then namedPdfFindings p else namedPdfReports p, Nothing)

-- | Write a prepared named PDF under the root, or keep it in memory.
publishNamedPdf :: FilePath -> Bool -> PreparedNamedPdf -> IO ([FilePath], [Diagnostic], Maybe HeldPdf)
publishNamedPdf root inMemory p = fmap (namedPdfResult p) $ case npOutput p of
  Left _ -> do
    when (not inMemory && optProfile opts == Dev && any ((`elem` [DiagnosticCode "G08113", DiagnosticCode "G07145"]) . diagCode) ds) $ do
      _ <- try (cleanDir dir) :: IO (Either IOException ())
      pure ()
    pure ([], ds, Nothing)
  Right ((bytes, _, view, starts), _)
    | inMemory -> case namedPdfFormat setting bytes of
        Left reason -> pure ([], diagnostic "G09110" Error (namedPdfSite project name "from") reason : ds, Just (HeldPdf (bytes, view, Nothing)))
        Right format -> pure ([], ds, Just (HeldPdf (bytes, view, Just format)))
    | namedPdfStopped p -> pure ([], namedPdfFindings p, Nothing)
    | otherwise -> do
        let pages =
              [ ("pages.json", TE.encodeUtf8 (pagesJson (Map.map (\sf -> (sfPath sf, sfText sf)) (projectSources project)) starts))
              | resolvedPdfBase setting == PdfBasePrint
              ]
                <> concat [productionFiles e (npSheets p) filename bytes view | resolvedPdfBase setting == PdfBasePrint]
        sourceMap <- if resolvedPdfBase setting == PdfBasePrint then sourceMapArtifact opts e bytes view Nothing else pure []
        outcome <- try (publishPdfDirectory dir ((filename, bytes) : pages <> sourceMap)) :: IO (Either IOException [FilePath])
        pure $ case outcome of
          Left err -> ([], diagnostic "G08143" Error (namedPdfSite project name "from") ("PDF を書き出せません: " <> T.pack (show err)) : ds, Nothing)
          Right paths -> (paths, ds <> npFoldWarnings p, Nothing)
  where
    PreparedNamedPdf {npName = name, npSetting = setting, npOptions = opts, npEvaluated = e} = p
    project = evProject e
    ds = namedPdfReports p
    dir = root </> outputDirOf opts (TargetNamedPdf name)
    filename = draftName (evDiagnostics e) (pdfFileName (mdId (manifestMetadata (projectManifest project))))

{- | Delays in milliseconds between retries when replacing a named PDF
directory on Windows (root ADR 0715): at most 4 retries, totalling 1.5s.
-}
retryDelays :: [Int]
retryDelays = [100, 200, 400, 800]

{- | Rename a directory, retrying on permission or sharing errors with the
given millisecond delays.
-}
renameDirectoryWithRetry :: [Int] -> FilePath -> FilePath -> IO ()
renameDirectoryWithRetry delays = renameWithRetry delays renameDirectory

-- | A rename, retried as 'renameDirectoryWithRetry' does.
renameWithRetry :: [Int] -> (FilePath -> FilePath -> IO ()) -> FilePath -> FilePath -> IO ()
renameWithRetry delays rename from to = go delays
  where
    go ds =
      try (rename from to) >>= \case
        Right () -> pure ()
        Left err
          | isPermissionError err || isAlreadyInUseError err,
            d : rest <- ds -> do
              threadDelay (d * 1000)
              go rest
          | otherwise -> ioError err

platformRetryDelays :: [Int]
#if defined(mingw32_HOST_OS)
platformRetryDelays = retryDelays
#else
platformRetryDelays = []
#endif

{- | Stage all artifacts before touching the previous build. Both renames
are within the same filesystem and protected by the build lock.
-}
publishPdfDirectory :: FilePath -> [(FilePath, BS.ByteString)] -> IO [FilePath]
publishPdfDirectory dir artifacts = do
  let parent = takeDirectory dir
  createDirectoryIfMissing True parent
  withTempDirectory parent ".golem-pdf-" $ \temp -> do
    let staging = temp </> "new"
        backup = temp </> "old"
        delays = platformRetryDelays
    createDirectoryIfMissing False staging
    forM_ artifacts $ \(name, bytes) -> BS.writeFile (staging </> name) bytes
    mask_ $ do
      exists <- doesDirectoryExist dir
      when exists (renameDirectoryWithRetry delays dir backup)
      renameDirectory staging dir `onException` when exists (renameDirectoryWithRetry delays backup dir)
    pure [dir </> name | (name, _) <- artifacts]

{- | Put a PDF for print, the PDFs of its plates and their records in a
folder as one set (root ADR 0840). The set of the previous build goes
first, whole, and the new one comes whole from a folder next to it: when
making or writing a file fails, the folder has neither.
-}
publishPlateSet :: FilePath -> IO [(FilePath, BS.ByteString)] -> IO [FilePath]
publishPlateSet dir making = do
  let parent = takeDirectory dir
  createDirectoryIfMissing True parent
  withTempDirectory parent ".golem-pdf-" $ \temp -> do
    exists <- doesDirectoryExist dir
    when exists (renameDirectoryWithRetry platformRetryDelays dir (temp </> "old"))
    artifacts <- making
    let staging = temp </> "new"
    createDirectoryIfMissing False staging
    forM_ artifacts $ \(name, bytes) -> BS.writeFile (staging </> name) bytes
    renameDirectoryWithRetry platformRetryDelays staging dir
    pure [dir </> name | (name, _) <- artifacts]

-- | Read the generated file's catalog, output intent and XMP stream.
namedPdfFormat :: ResolvedPdfOutput -> BS.ByteString -> Either Text Text
namedPdfFormat setting bytes = do
  (objects, trailer) <- first P.importErrorText (P.readInspectionObjects bytes)
  let field key (ODict entries) = lookup key entries
      field _ _ = Nothing
      dereference (ORef ref) = IntMap.lookup ref objects
      dereference object = Just object
      catalog = field "Root" trailer >>= dereference
      metadata = catalog >>= field "Metadata" >>= dereference
      intents = catalog >>= field "OutputIntents" >>= dereference
      intentTypes = case intents of
        Just (OArr entries) -> sort [kind | object <- entries, Just (OName kind) <- [dereference object >>= field "S"]]
        _ -> []
      version = case resolvedPdfVersion setting of
        Pdf16 -> "1.6"
        Pdf17 -> "1.7"
        Pdf20 -> "2.0"
      x = isJust (resolvedPdfIntent setting)
      a = isJust (resolvedPdfA setting)
      ua = isJust (resolvedPdfUa setting)
  packet <- case metadata of
    Just (OStream _ body) -> Right body
    Nothing | isJust catalog && resolvedPdfVersion setting /= Pdf20 && not (x || a || ua) -> Right ""
    _ -> Left "書き出した PDF に文書の XMP メタデータがありません"
  let hasXml fieldName value = ("<" <> fieldName <> ">" <> value <> "</" <> fieldName <> ">") `BS.isInfixOf` packet
      hasTag fieldName = ("<" <> fieldName <> ">") `BS.isInfixOf` packet
      sameIntents = intentTypes == (["GTS_PDFA1" | a] <> ["GTS_PDFX" | x])
      sameX = if x then hasXml "pdfxid:GTS_PDFXVersion" "PDF/X-4" else not (hasTag "pdfxid:GTS_PDFXVersion")
      sameA = if a then hasXml "pdfaid:part" "2" && hasXml "pdfaid:conformance" "A" else not (hasTag "pdfaid:part" || hasTag "pdfaid:conformance")
      sameUa = if ua then hasXml "pdfuaid:part" "1" else not (hasTag "pdfuaid:part")
      format = T.intercalate " / " (["PDF " <> version] <> ["PDF/X-4" | x] <> ["PDF/A-2a" | a] <> ["PDF/UA-1" | ua])
  if BS.take 8 bytes == TE.encodeUtf8 ("%PDF-" <> version) && sameIntents && sameX && sameA && sameUa
    then Right format
    else Left ("書き出した PDF の版または適合宣言が解決した出力形式に一致しません: " <> format)

-- | G07128 of an evaluated project, as the PDF is set (docs/adr/0389).
pdfSidenoteIndents :: BuildOptions -> Evaluated -> FileId -> [Diagnostic]
pdfSidenoteIndents opts e diagFid = sidenoteIndentDiagnostics diagFid (isJust (markStyle (optMarks opts))) (evStyle e) (Map.elems (localStylesOf e))

-- | The input of the PDF of an evaluated project.
pdfInputOf :: BuildOptions -> Evaluated -> FileId -> Book -> Map Text [EntryPart Inline] -> PdfInput
pdfInputOf opts e diagFid book bib =
  let project = evProject e
      -- the manifest, style.toml, the sources and the options that change the output (golem-pdf ADR 0004)
      sources = projectSources project
      concealCoordinates = not (null (pageHides book))
      -- Document IDs must not depend on the private content or its length.
      publicSources =
        [ source
        | not concealCoordinates,
          (fid, sf) <- Map.toList sources,
          let source = sfText sf,
          not (hasConcealmentSyntax source) || null (concealedSpans fid (sfCst sf))
        ]
      -- the instructions for the binder are not in the PDF (root ADR 0842)
      manifestText = (if isJust (manifestProduction (projectManifest project)) then manifestWithoutProduction else id) (projectManifestText project)
      legacyText = if Map.null (manifestPdfOutputs (projectManifest project)) then manifestText else manifestForPdfId manifestText
      -- the die is not in the PDF, unless its lines are on a plate (root ADR 0843)
      printedStyle = if isJust (stPageDie (evStyle e)) && isNothing (diePlate (evStyle e)) then styleWithoutDie else id
      -- style.toml without [galley], which the final layout does not read (root ADR 0662)
      inputs = legacyText : styleWithoutPlateOrder (evStyle e) (printedStyle (withoutGalley (evStyleText e))) : publicSources <> [optionsInput opts]
   in PdfInput (optFiles opts) project (evStyle e) (withFrameMarkup book) (optParallel opts) (map TE.encodeUtf8 inputs) bib (markStyle (optMarks opts)) (localStylesOf e) (Map.fromList [(fid, m) | (fid, Just m) <- projectChapters project]) diagFid (fst (runningVars e)) (projectVarTexts (manifestVars (projectManifest project))) (evStyleText e) (manuscriptPaths e) Nothing

-- | Evaluate and compose the body, without serializing or writing a PDF.
manuscriptLines :: BuildOptions -> IO (Either (Map FileId SourceInfo, [Diagnostic]) ([Text], Integer))
manuscriptLines opts = do
  ev <- evaluateProjectWith (optFiles opts) Map.empty (optProfile opts) (optRoot opts)
  case ev of
    Left failure -> pure (Left (pfSources failure, pfDiagnostics failure))
    Right e -> do
      let sources = withEvaluatedSources e (sourceInfos (evProject e))
          failure ds = Left (sources, ds)
      case evBook e of
        Just book | not (hasErrors (evDiagnostics e)) -> do
          result <- masterFlowText (optFonts opts) (pdfInputOf opts e (evStyleFile e) book (evBibliography e))
          pure (either failure Right result)
        _ -> pure (failure (evDiagnostics e))

-- | Removes a folder and what it holds, if it is there.
cleanDir :: FilePath -> IO ()
cleanDir dir = do
  ex <- doesDirectoryExist dir
  when ex (removeDirectoryRecursive dir)

-- | Writes a text in UTF-8 whatever the locale (docs/adr/0002-determinism.md), with its folders.
writeUtf8File :: FilePath -> Text -> IO ()
writeUtf8File p t = createDirectoryIfMissing True (takeDirectory p) >> BS.writeFile p (TE.encodeUtf8 t)

-- | Copies a file, with the folders of its destination.
readOutputAsset :: Files -> FilePath -> IO BS.ByteString
readOutputAsset files path = do
  location <- filesResolve files path
  either (ioError . userError . (\e -> path <> ": " <> pathErrorMessage e)) (filesRead files) location

{- | The markers of [lists] in plain text (golem-driver ADR 0013): a gap is
written when [lists] gap is not 0, or by the last character without it.
-}
textLists :: Style -> GT.TextLists
textLists style =
  let l = stLists style
      nonZero = \case
        Abs x -> x /= 0
        Zw r -> r /= 0
   in GT.TextLists (textBullets l) (lsNumbers l) (nonZero <$> lsGap l)

{- | The ideographic spaces that start the lines of a paragraph of a style
in plain text, when indent and first-line-indent are both in zw, none
otherwise (docs/adr ADR 0006): the whole part of their sum before the
first line, and before each line after a line break the same in a keep
paragraph, the whole part of indent in a join paragraph (docs/adr ADR
0049); never negative.
-}
textIndents :: Style -> Maybe Text -> (Int, Int)
textIndents style st = case paraStyle style st of
  Just ParaStyleDef {psIndent = Just (Zw a), psFirstLineIndent = Just (Zw b), psLineBreaks = lb} ->
    let firstLine = max 0 (truncate (a + b))
     in (firstLine, if lb == Just KeepLines then firstLine else max 0 (truncate a))
  _ -> (0, 0)

-- | Whether the PDF needs to preserve its existing publication path for concealed source.
hasPdfConcealment :: Project -> Book -> Bool
hasPdfConcealment project book = any (hasConcealmentSyntax . sfText) (projectSources project) || not (null (pageHides book))

pageHides :: Book -> [(SrcSpan, (Int, Sp, Sp, Sp, Sp))]
pageHides = concatMap (pageHideCommands . docBlocks) . bookDocs

unsupportedHide :: Text -> SrcSpan -> Diagnostic
unsupportedHide target at =
  diagnostic "G08130" Error at ("ページ座標の黒塗りは PDF にだけ指定できます。" <> target <> " の成果物は更新されません")

hasConcealmentSyntax :: Text -> Bool
hasConcealmentSyntax text = "[hide" `T.isInfixOf` text || "@hide" `T.isInfixOf` text

isConcealedSource :: SourceInfo -> Bool
isConcealedSource (SourceInfo path lines')
  | takeExtension path == ".gm" = any (hasConcealmentSyntax . lineText lines') [0 .. lineCount lines' - 1]
  | otherwise = False
