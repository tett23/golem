{- | The evaluation of a project (root ADR 0434): project → parse → S0 →
S1, with the plugins, the functions of the .emet, the assets and the
bibliography. golem-driver writes the outputs from what this evaluates.
-}
module Golem.Evaluate
  ( Evaluated (..),
    evReassemble,
    evReevaluate,
    evRecheckPdfSourceFor,
    evaluateProject,
    evaluateProjectWith,
    evaluateProjectWithCache,
    evaluateProjectWithBookChecks,
    evaluateProjectBy,
    SheetRunner,
    Prepared (..),
    evaluateLoose,
    evaluateLooseWith,
    manifestSyntax,
    evaluateDrawingManuscript,
    evaluateDrawingEntry,
    pdfStaticDiagnostics,
    hostContext,
    functionPaths,
    loadBibliographyRecords,
    metadataValues,
    localStylesOf,
    manuscriptPaths,
    docStyles,
    runningVars,
    projectVarTexts,
    sourceInfos,
    withEvaluatedSources,
    assetRefs,
    AssetUse (..),
    keepStyles,
    sourceSettingsOf,
    builtinKeepStyles,
    isPresent,
    readMaybeBytes,
    readMaybeText,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (rnf)
import Control.Exception (SomeException, evaluate, try)
import Control.Monad (forM, void)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Either (fromRight, lefts, rights)
import Data.Foldable (foldlM, toList)
import Data.IORef (IORef, readIORef, writeIORef)
import Data.List (nub, nubBy, sort)
import Data.List.NonEmpty (nonEmpty)
import Data.Map.Lazy qualified as LazyMap
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Unsafe (lengthWord8)
import Data.Time.Calendar (fromGregorian, showGregorian, toGregorian)
import Golem.Assemble
import Golem.Assemble.BibliographyCitations (BibliographyCitationRecord (..), BibliographyCitationUse (..), bibliographyCitationMarkDoubledPeriods, formatBibliographyCitationMark)
import Golem.Assemble.BibliographyNoteContext (NoteCitationOccurrence (..), bibliographyNoteCitations, formatBibliographyNoteCitations)
import Golem.Assemble.BibliographyNotes (prepareBibliographyNotes)
import Golem.Assemble.BibliographyRecords (bibliographyRecordDoubledPeriodsWithSuffix, formatBibliographyLabelWithSuffix, formatBibliographyRecordWithSuffix)
import Golem.Assemble.BibliographySort (SortFields (..), authorNeedsSortKeyWarning, authorSortKey, bibliographyYearSuffixes, sortBibliographyEntries)
import Golem.Assemble.Numbering (Numbering (..), SheetNumbering (..))
import Golem.Bibliography (CslDate (..), CslEntry (..), CslName (..), EntryPart, formatEntry)
import Golem.Bibliography.Csl (CslJsonError (..), CslPerson (..), CslRecord, decodeCslItems, recordDate, recordEntry, recordMarkup, recordNames, recordText)
import Golem.Bibliography.Names qualified as BibNames
import Golem.Bibliography.Style qualified as Bib
import Golem.Doc.Count (IrCount (..), documentNodeCount)
import Golem.Doc.Drawing (ResolvedDrawing)
import Golem.Doc.IR
import Golem.Emet.Embed (EmbedExport (..), EmbedExportKind (..), ResolvedExport (..))
import Golem.Emet.Gm (EmbedProgram, embedBookFilterOf, embedFilterOf, embedFunctionNamespaces, embedProgramExports, embedProgramRequirements, embedSeparatorFunction)
import Golem.Emet.Host (BookSettings (..), Handlers (..), Req (..), noHandlers)
import Golem.Eval.Builtin (unPluginCommandName)
import Golem.Eval.Expr (embedValue, evalExpr, plainEnv)
import Golem.Eval.File.Block (afterFilters, evalFile, fileOverrides, prepareFileEvaluation, styleMathMacroDiags)
import Golem.Eval.File.Context (Asset (..), EvalContext (..), EvalResult (..), Overrides (..), PluginHook (..), Space (..), VarImports (..), callsBuiltin, noOverrides, noPlugins, withFileStyles)
import Golem.Eval.File.Drawing (resolveDrawing)
import Golem.Eval.File.Functions (unknownFontRole, unknownFontRoles)
import Golem.Eval.File.Table (tableMaxBytes)
import Golem.Eval.Functions (BlockFunction (..), FunctionNamespace (..), FunctionTable (..), noFunctions)
import Golem.Eval.PdfStatic (pdfSourceDiagnostics)
import Golem.Eval.Value
import Golem.Evaluate.BibliographyMarkup (LoadedBibliography (..), joinBibliography, markupDocuments, readBibliographyMarkup)
import Golem.Evaluate.Bundled (declareBundledImport, withBundledCommands)
import Golem.Evaluate.Cache (evalCacheKey, loadEvalCache, saveEvalCache)
import Golem.Evaluate.CodeLanguages (uncolouredLanguages)
import Golem.Evaluate.FrameMarkup (readFrameMarkups)
import Golem.Evaluate.Functions (LoadedFunctions (..), RequiredFiles (..), loadFunctions, loadRequiredFiles, requiredFileSet, requirementHandlers)
import Golem.Evaluate.Plugins (DescribedPlugins (..), FunctionFilter, HostContext (..), LoadedPlugins (..), defaultCacheDir, describePlugins, loadPlugins)
import Golem.Evaluate.ProjectVars (projectVarDiagnostics, projectVarTexts)
import Golem.Evaluate.Stages (EvaluateStage (..), StageObserver, observeStage)
import Golem.Evaluate.TitleFormats (localTitleFormatDiagnostics, resolveTitleFormats, titleFormatSetDiagnostics, titleFormatStyleDiagnostics, titleFormatsOf)
import Golem.Evaluate.Verse (numberVerseDocument)
import Golem.Length (Sp (..))
import Golem.Parser (ParserOptions, noDelimiters, parseAstWith)
import Golem.Parser.AST qualified as A
import Golem.Parser.Read (ReadFailure (..), checkText, readInfo, readTableSource, readTomlFile)
import Golem.Parser.SourceSettings (SourceSettings, defaultSourceSettings)
import Golem.Project
import Golem.Project.Bibliography.Builtin (bundledBibliographyDeclaration)
import Golem.Project.BibliographyRequirements (BibliographyUse (..), bibliographyRequiredChecks)
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Paths (PathError (..), normalizeRelative, pathErrorMessage)
import Golem.Project.Style.Checks (displayMathStyleWarnings, manifestBodyFrameDiagnostics, pageDieDiagnostics, parseStyle, pathStyleWarnings, styleNotices)
import Golem.Project.Style.Fonts (linePitchDiagnostics, loadStyle)
import Golem.Project.Style.Local (LocalStyles (..), noLocalStyles, withLocalStyles)
import Golem.Project.Style.Resolve (paraLineBreaks)
import Golem.Project.Style.Types (CodeStyle (..), Composition (..), Dim (..), FrameDef (..), Grid (..), HeadingStyle (..), LineBreaks (..), MasterDef (..), MathStyle (..), Page (..), ParaStyleDef (..), PathDef, RuleSpec (..), RuleStyle (..), RunningHeadDef (..), RunningRef (..), SeparatorDef (..), Style (..), TheoremStyle (..), defaultStyle, dimToSp, endnoteStyle, paraStyle, runningRefs)
import Golem.Syntax
import Golem.Syntax.Sha256 (sha256)
import Golem.Resident qualified as R

data Evaluated = Evaluated
  { evProject :: !Project,
    evStyle :: !Style,
    -- | the FileId of style.toml, where its diagnostics point
    evStyleFile :: !FileId,
    -- | the text of style.toml, empty when there is none (an input of the instance ID)
    evStyleText :: !Text,
    -- | the text of plugins.lock, when there is one (golem-plugin ADR 0003)
    evLockText :: !(Maybe Text),
    -- | the syntax the plugins declare, or Nothing when they cannot be read: the sources are read without it (root ADR 0785)
    evDeclaredSyntax :: !(Maybe ParserOptions),
    evResults :: !(Map FileId EvalResult),
    evBook :: !(Maybe Book),
    evDiagnostics :: ![Diagnostic],
    -- | the files read as text for @table and @listing, where their diagnostics point (golem-eval ADR 0004)
    evAssetSources :: !(Map FileId SourceInfo),
    -- | the table files the evaluation read, relative to the root, for the LSP to watch (golem-eval ADR 0004)
    evTableFiles :: !(Set.Set FilePath),
    -- | the diagnostics of the project stage: G03007, G03023, G03120, plugins, the bibliography, table files (golem-lsp ADR 0004)
    evProjectDiagnostics :: ![Diagnostic],
    -- | the diagnostics of S1 (golem-lsp ADR 0004)
    evS1Diagnostics :: ![Diagnostic],
    {- | S1 again from the S0 results of every file, in the context of the
    last evaluation; without S1 when there is an error among the
    diagnostics of the project stage and of S0 (golem-lsp ADR 0004),
    except the source name checks repeated against the IR (root ADR 0518).
    -} evAssembleWith :: Project -> Map FileId EvalResult -> (Maybe Book, [Diagnostic]),
    {- | S0 of one file again, in the context of the last evaluation
    (the LSP re-evaluates the edited file alone when nothing that other
    files depend on has changed).
    -} evEvaluateWith :: Project -> Map FileId EvalResult -> FileId -> SourceFile -> EvalResult,
    {- | the names of the commands of the plugins, in order, for completion;
    empty when the plugins failed to load (docs/adr ADR 0031)
    -} evPluginCommands :: ![Text],
    {- | the functions of the .emet the project uses (docs/adr/0162): the
    program, Nothing after an error, and the .emet read
    -} evFunctions :: !(Maybe EmbedProgram),
    evFunctionSources :: !(Map FileId SourceInfo),
    -- | Findings of the PDF source pass, evaluated only for PDF targets.
    evPdfStaticByFile :: !(Map FileId [Diagnostic]),
    -- | The error of a PDF/A declaration without an output intent, when selected.
    evPdfaIntentDiagnostics :: [Diagnostic],
    -- | Rechecks the edited file without repeating the walk of other files.
    evPdfCheckWith :: SourceSettings -> SourceFile -> [Diagnostic],
    -- | the entries of the default style by their keys (golem-doc ADR 0004, 0005), with their markup (root ADR 0790)
    evBibliography :: !(Map Text [EntryPart Inline])
  }

-- | Reassemble with the current project, including its replacement sources.
evReassemble :: Evaluated -> Map FileId EvalResult -> (Maybe Book, [Diagnostic])
evReassemble e = evAssembleWith e (evProject e)

-- | Evaluate one edited file with the current project and its imports.
evReevaluate :: Evaluated -> FileId -> SourceFile -> EvalResult
evReevaluate e = evEvaluateWith e (evProject e) (evResults e)

-- | Select the file's checker without retaining the evaluated workspace.
evRecheckPdfSourceFor :: Evaluated -> FileId -> SourceFile -> [Diagnostic]
evRecheckPdfSourceFor e fid =
  let !settings = sourceSettingsOf (evProject e) fid
      !check = evPdfCheckWith e
   in check settings

-- | The styles each file defines, of the files that define any (docs/adr ADR 0014).
localStylesOf :: Evaluated -> Map FileId LocalStyles
localStylesOf = Map.filter (/= noLocalStyles) . Map.map erStyles . evResults

-- | The table of the shapes of the manuscript of each file (root ADR 0525), which the PDF reads.
manuscriptPaths :: Evaluated -> Map FileId (Map Int PathDef)
manuscriptPaths = Map.map erPaths . evResults

-- | The style of each document: style.toml with the styles its file defines over it.
docStyles :: Evaluated -> FileId -> Style
docStyles e fid = maybe (evStyle e) (withLocalStyles (evStyle e)) (Map.lookup fid (localStylesOf e))

{- | The FileId of plugins.lock, where G06011 points (golem-plugin ADR 0003):
the one after style.toml's.
-}
lockFileId :: Project -> FileId
lockFileId p = let FileId n = styleFileId p in FileId (n + 1)

{- | Adds plugins.lock, when there is one, and the files read for @table
and @listing (golem-eval ADR 0004) to the files of diagnostics.
-}
withEvaluatedSources :: Evaluated -> Map FileId SourceInfo -> Map FileId SourceInfo
withEvaluatedSources e =
  Map.union (evAssetSources e)
    . maybe id (Map.insert (lockFileId (evProject e)) . SourceInfo "plugins.lock" . mkLineIndex) (evLockText e)

-- | Line indexes for rendering diagnostics.
sourceInfos :: Project -> Map FileId SourceInfo
sourceInfos p =
  Map.insert (projectManifestFile p) (SourceInfo "manifest.toml" (mkLineIndex (projectManifestText p))) $
    Map.map sourceInfoOf (projectSources p)

{- | The context of the book a plugin may ask for (docs/adr/0121): the
values the layout uses, horizontal writing without [page] and kanji
without [numbers] vertical.
-}
hostContext :: Style -> HostContext
hostContext style = HostContext (if maybe False pageVertical (stPage style) then "vertical" else "horizontal") (stNumbersVertical style)

{- | The settings of the book the requirement @setting@ of .emet reads
(root ADR 0614): the context of a plugin, from the same style.
-}
bookSettings :: Style -> BookSettings
bookSettings style = let HostContext mode numbers = hostContext style in BookSettings mode numbers

{- | The syntax of the sources of the project (root ADR 0785), for what reads
them without evaluating: the delimiters that the plugins of manifest.toml
declare, or the errors of reading the plugins. A folder without a
manifest.toml that can be read has no plugin.
-}
manifestSyntax :: Files -> FilePath -> IO (Either ProjectFailure ParserOptions)
manifestSyntax files root = do
  let mfid = FileId 0
      lfid = FileId 1
  bytes <- readMaybeBytes files "manifest.toml"
  case bytes >>= \b -> either (const Nothing) Just (first rfDiagnostics (readTomlFile mfid "manifest.toml" b) >>= fmap (TE.decodeUtf8Lenient b,) . parseManifest mfid) of
    Nothing -> pure (Right noDelimiters)
    Just (mtext, manifest) -> do
      cacheDir <- defaultCacheDir
      lockText <- fromMaybe "" <$> readMaybeText files "plugins.lock"
      described <- describePlugins root cacheDir mfid mtext lockText manifest
      let sources = Map.fromList [(mfid, SourceInfo "manifest.toml" (mkLineIndex mtext)), (lfid, SourceInfo "plugins.lock" (mkLineIndex lockText))]
      pure (first (\failed -> ProjectFailure (failed lfid) sources) (dpSyntax described))

-- | Everything up to S1. Stops after a stage that produced errors.
evaluateProject :: Profile -> FilePath -> IO (Either ProjectFailure Evaluated)
evaluateProject profile root = evaluateProjectWith (diskFiles root) Map.empty profile root

{- | @files@ reads the files of the project (docs/adr/0199); @overlay@
replaces file contents (unsaved edits in the LSP).
-}
evaluateProjectWith :: Files -> Map FilePath Text -> Profile -> FilePath -> IO (Either ProjectFailure Evaluated)
evaluateProjectWith files overlay profile root =
  fmap (fmap fst) (evaluateProjectWithBookChecks Nothing Nothing files overlay profile root)

-- | Like 'evaluateProjectWith', with an optional chapter evaluation cache directory.
evaluateProjectWithCache :: Maybe FilePath -> Files -> Map FilePath Text -> Profile -> FilePath -> IO (Either ProjectFailure Evaluated)
evaluateProjectWithCache cacheDir files overlay profile root =
  fmap (fmap fst) (evaluateProjectInternal Nothing (evalAllCached cacheDir) Nothing files overlay profile root)

-- | Like 'evaluateProjectWith', with S0 of the sheets run by the function given (root ADR 0872).
evaluateProjectBy :: SheetRunner -> Files -> Map FilePath Text -> Profile -> FilePath -> IO (Either ProjectFailure Evaluated)
evaluateProjectBy runner files overlay profile root =
  fmap (fmap fst) (evaluateProjectInternal Nothing (const runner) Nothing files overlay profile root)

{- | Runs S0 of every sheet of a project that is prepared, and gives the
result of each. It may give some of the sheets to others before it ends
(root ADR 0872).
-}
type SheetRunner = Prepared -> IO (Map FileId EvalResult)

-- | A project whose settings, plugins, functions and assets are read, before S0 of its sheets (root ADR 0872).
data Prepared = Prepared
  { prProject :: !Project,
    -- | the files under the root it read besides the sheets
    prInputs :: !(Set.Set FilePath),
    -- | whether the setting of a sheet needs every sheet: a book filter, or citations as notes
    prNeedsWhole :: !Bool,
    -- | S0 of a sheet as the project has it, with the results of the sheets it imports
    prSheet :: Map FileId EvalResult -> FileId -> Maybe EvalResult,
    -- | S0 of a sheet with another text
    prEdited :: Map FileId EvalResult -> FileId -> SourceFile -> EvalResult,
    -- | S1 of a part of the book from the results of its sheets, in the project as the part has it
    prPart :: Project -> Map FileId EvalResult -> Part -> Evaluated
  }

{- | Run target-specific book checks before evaluating any of its manuscripts.
The caller owns the disposition of each target and combines the diagnostics.
The observer is told of the stages (root ADR 0801).
-}
evaluateProjectWithBookChecks ::
  Maybe StageObserver ->
  Maybe (Project -> Style -> FileId -> Map FileId Overrides -> [Diagnostic]) ->
  Files ->
  Map FilePath Text ->
  Profile ->
  FilePath ->
  IO (Either ProjectFailure (Evaluated, [Diagnostic]))
evaluateProjectWithBookChecks stages checks files overlay profile root = do
  resident <- R.keeps R.PartSheets
  evaluateProjectInternal stages (if resident then evalAllKept else evalAllCached Nothing) checks files overlay profile root

evaluateProjectInternal ::
  Maybe StageObserver ->
  -- | S0 of every sheet, by the key of what the project gives to all of them
  (BS.ByteString -> SheetRunner) ->
  Maybe (Project -> Style -> FileId -> Map FileId Overrides -> [Diagnostic]) ->
  Files ->
  Map FilePath Text ->
  Profile ->
  FilePath ->
  IO (Either ProjectFailure (Evaluated, [Diagnostic]))
evaluateProjectInternal stages runner bookChecks files overlay profile root = do
  cacheDir <- defaultCacheDir
  lockText <- readMaybeText files "plugins.lock"
  -- the plugins are read before the sources, whose syntax they declare; after an error the sources have none of it (root ADR 0785)
  let syntaxOf mfid mtext manifest = do
        described <- describePlugins root cacheDir mfid mtext (fromMaybe "" lockText) manifest
        pure (fromRight noDelimiters (dpSyntax described), described)
      -- not the plugins as described: they hold the functions of their modules
      forceLoaded = either rnf (\(project, filterFileDiags, _, styleBytes, styleText, styled) -> rnf (project, filterFileDiags, styleBytes, styleText, styled))
  lp <- observeStage stages StageLoad forceLoaded (const []) $ do
    loaded <- loadProjectWithImportDeclaration syntaxOf declareBundledImport files overlay root
    case loaded of
      Left f -> pure (Left f)
      Right (loadedProject, describedPlugins) -> do
        (filterFileDiags, project) <- resolveFilterFiles files loadedProject
        styleBytes <- readMaybeBytes files "style.toml"
        -- style.toml passes the reading stage too (golem-parser ADR 0009)
        let styleRead = traverse (readTomlFile (styleFileId project) "style.toml") styleBytes
        pure (Right (project, filterFileDiags, describedPlugins, styleBytes, fromRight Nothing styleRead, first rfDiagnostics styleRead >>= loadStyle (styleFileId project)))
  case lp of
    Left f -> pure (Left f)
    Right (project, filterFileDiags, describedPlugins, styleBytes, styleText, styled) -> do
      let -- G03023: the default style, when there is no style.toml (golem-syntax ADR 0002)
          defaultStyleNotice = [notice "G03023" (mkSpan (projectManifestFile project) 0 0) "style.toml がないので、既定の体裁で組みます" | isNothing styleBytes]
          -- G03120: no paragraph-separator in [source], read in the line style (docs/adr/0193)
          defaultSeparatorNotice = [notice "G03120" (mkSpan (projectManifestFile project) 0 0) "段落の区切り方を書いていないので、改行の様式（paragraph-separator = \"line\"）で読みます" | not (manifestParagraphSeparatorWritten (projectManifest project))]
          manifest0 = projectManifest project
          styleFid = styleFileId project
          -- G03100: a zero indent of table (golem-driver ADR 0043, docs/adr/0367)
          styleNoticeDiags = maybe [] (styleNotices styleFid) styleText
          synDiags = defaultStyleNotice <> defaultSeparatorNotice <> styleNoticeDiags <> concatMap sfSyntaxDiagnostics (Map.elems (projectSources project))
      case styled of
        -- style.toml is where its errors point (golem-project ADR 0006)
        Left ds -> pure (Left (ProjectFailure ds (Map.insert styleFid (maybe (SourceInfo "style.toml" (mkLineIndex "")) (readInfo "style.toml") styleBytes) (sourceInfos project))))
        Right style -> do
          {- the plugins are loaded with or without a syntax error: loading
          reads the manifest, plugins.lock and the cache, not the sources
          (docs/adr ADR 0031) -}
          let {- the diagnostics, the texts and the sources: not the program, which is held
              by the runtime of Emet, nor the functions, the filter and the hook of the
              plugins, which are functions -}
              forceExtensions (required, (filterRootDiags, emetRoots), _, (fnDiags, fnSources, _, _, _, filterNameDiags, readsSettings), LoadedPlugins hookE checkWarnings pluginSources) =
                rnf (rqDiagnostics required, rqTexts required, filterRootDiags, emetRoots)
                  `seq` rnf (fnDiags, fnSources, filterNameDiags, readsSettings)
                  `seq` rnf (either rnf (`seq` ()) hookE, checkWarnings, pluginSources)
          (required, (filterRootDiags, _), handlers, (fnDiags, fnSources, fnProg, table, _, filterNameDiags, readsSettings), LoadedPlugins hookE checkWarnings pluginSources) <- observeStage stages StageExtensions forceExtensions (const []) $ do
            -- the files functions may read, whether or not a chapter calls a function (docs/adr/0161)
            required <- loadRequiredFiles files overlay (projectManifestFile project) (projectManifestText project) manifest0
            -- the functions of the .emet of @import and [[filters]] (docs/adr/0162)
            roots@(_, emetRoots) <- functionRoots files project style
            let handlers = requirementHandlers (bookSettings style) required
            functions <-
              if null emetRoots
                then pure (LoadedFunctions [] Map.empty Nothing)
                else loadFunctions files overlay (functionsFileBase project) manifest0 emetRoots
            let functionFilter = functionFilterOf handlers project (lfProgram functions)
                ofFunctions =
                  ( lfDiagnostics functions,
                    lfSources functions,
                    lfProgram functions,
                    functionTableOf handlers project emetRoots functions,
                    functionFilter,
                    unknownFilters project (lfProgram functions),
                    or [True | Just p <- [lfProgram functions], (ReqSetting _, _) <- embedProgramRequirements p]
                  )
            plugins <- loadPlugins describedPlugins root overlay (projectManifestFile project) (projectManifestText project) (lockFileId project) (dataFileBase project) (hostContext style) functionFilter manifest0
            pure (required, roots, handlers, ofFunctions, plugins)
          -- after the plugins failed, a name one might have given is G02282 (root ADR 0461)
          let declaredSyntax = either (const Nothing) Just (dpSyntax describedPlugins)
              (pluginErrors, hook) = either (,noPlugins {phFailed = True}) ([],) hookE
              -- the warnings of the checks of the data (docs/adr/0120) do not stop the plugins
              pluginDiags = pluginErrors <> checkWarnings <> rqDiagnostics required <> filterFileDiags <> filterRootDiags <> fnDiags <> filterNameDiags
              functionFiles = Set.fromList [siPath si | si <- Map.elems fnSources]
              pluginCommands = sort (map unPluginCommandName (Map.keys (phCommands hook)))
              -- G03111 and G03112 of {vars.<name>} of the running heads, once for the project (docs/adr/0185)
              -- and G03297 to G03299 of the title formats of style.toml, once for each slot (root ADR 0463)
              runningVarDiags = projectVarDiagnostics styleFid (fromMaybe "" styleText) (manifestVars manifest0) <> titleFormatStyleDiagnostics styleFid (fromMaybe "" styleText) manifest0 <> styleMathMacroDiags styleFid (stMathMacros style)
              -- G03308 of line pitches smaller than their sizes, once for each style and heading level (root ADR 0489)
              -- and G03313 of the paths of master pages without a line style (root ADR 0525)
              pitchDiags = linePitchDiagnostics styleFid (fromMaybe "" styleText) style <> pathStyleWarnings styleFid (fromMaybe "" styleText) style <> displayMathStyleWarnings styleFid (fromMaybe "" styleText)
              -- style.toml, which the context comes from, when a plugin asks for it (docs/adr/0121)
              -- or a signature of .emet asks for setting (root ADR 0614): the LSP watches it
              contextFiles = Set.fromList ["style.toml" | not (null (phContextNames hook)) || readsSettings]
              pdfCheck settings source
                | hasErrors (sfSyntaxDiagnostics source) = []
                | otherwise =
                    let ast = sfAst source
                     in pdfSourceDiagnostics style settings (fileOverrides table hook ast) ast
              !sourceSettings = projectSourceSettings project
              !defaultSource = manifestSource (projectManifest project)
              pdfByFile =
                LazyMap.mapWithKey
                  (\fid -> pdfCheck (Map.findWithDefault defaultSource fid sourceSettings))
                  (projectSources project)
              !intentFile = projectManifestFile project
              !intentText = projectManifestText project
              intentDiags = pdfaIntentDiagnostics intentFile intentText manifest0 style
          let styleSource = if isJust styleBytes then styleFid else projectManifestFile project
              overrides = Map.map (fileOverrides table hook . sfAst) (projectSources project)
              -- the markup of the bibliography is read as that of an empty source, which is not a file of the project (root ADR 0790)
              bibliographyContext assets citeKeys =
                projectEvalContext profile project style assets citeKeys hook table (projectManifestFile project) "manifest.toml"
              -- the markup of the frames of master pages, read as that of an empty source too (root ADR 0809)
              (markupDiags, frameMarkups) =
                readFrameMarkups (projectSyntax project) (projectEvalContext profile project style Map.empty Set.empty hook table styleFid "style.toml") (fromMaybe "" styleText)
              checksFor assets citeKeys =
                Map.mapMaybeWithKey
                  ( \fid sf ->
                      if hasErrors (sfSyntaxDiagnostics sf)
                        then Nothing
                        else Just (prepareFileEvaluation (projectEvalContext profile project style assets citeKeys hook table fid (sfPath sf)) (sfAst sf))
                  )
                  (projectSources project)
              bookDiagnostics checks = case bookChecks of
                Nothing -> []
                Just verifyBook -> length (concatMap fst (Map.elems checks)) `seq` verifyBook project style styleSource overrides
              readAssets = observeStage stages StageAssets (\(frameImageDiags, LoadedAssets assets sources diags tables, bibliography) -> rnf (frameImageDiags, (assets, sources, diags, tables), bibliography)) (const []) $ do
                -- G02033, G02060 and G02074 of the images of the frames of style.toml (root ADR 0527)
                frameImageDiags <- frameImageDiagnostics files styleFid (fromMaybe "" styleText) style
                loaded <- loadAssets files overlay table hook project
                -- G03026 and G03003 of the bibliography, for every target (golem-doc ADR 0004)
                bibliography <- loadBibliographyRecords files project (bibliographyContext (laAssets loaded))
                pure (frameImageDiags, loaded, bibliography)
              {- the findings of the checks, and not what they prepare: the evaluation of
              each file, which is a function (root ADR 0801) -}
              checkStatically assets citeKeys =
                observeStage stages StageStatic (\(checks, staticBook) -> rnf (map fst (Map.elems checks), staticBook, runningVarDiags, pitchDiags)) (const []) $
                  let checks = checksFor assets citeKeys
                   in pure (checks, bookDiagnostics checks)
          if hasErrors synDiags
            then do
              (frameImageDiags, loaded, (bibDiags, citeKeys, records)) <- readAssets
              let assets = laAssets loaded
              (checks, staticBook) <- checkStatically assets citeKeys
              let staticDiags = concatMap fst (Map.elems checks)
                  projectDiags = pluginDiags <> laDiagnostics loaded <> bibDiags <> runningVarDiags <> pitchDiags <> frameImageDiags <> markupDiags <> staticDiags
              length staticBook `seq` pure (Right (Evaluated project style styleFid (fromMaybe "" styleText) lockText declaredSyntax Map.empty Nothing (synDiags <> projectDiags) (laSources loaded <> pluginSources <> fnSources) (laTableFiles loaded <> pluginDataFiles manifest0 <> requiredFileSet manifest0 <> contextFiles <> functionFiles) projectDiags [] (\_ _ -> (Nothing, [])) (\current -> reeval profile current style assets citeKeys hook table) pluginCommands fnProg fnSources pdfByFile intentDiags pdfCheck (defaultEntries records), staticBook))
            else do
              let manifest = manifest0
                  -- one G03007 for each name, in the order of the chapters (golem-project ADR 0006)
                  masterDiags =
                    [ diagnostic "G03007" Error (mkSpan (projectManifestFile project) 0 0) ("style.toml にないマスターページです: " <> m)
                    | m <- nub [m | (_, Just m) <- projectChapters project],
                      not (Map.member m (stMasters style))
                    ]
                      -- G03319 to G03323 of the body-frame of the chapters, once for each chapter (root ADR 0530)
                      <> manifestBodyFrameDiagnostics (projectManifestFile project) style (projectChapterSites project)
                      -- the die of a book without [production] (root ADR 0843)
                      <> (if isJust (manifestProduction manifest) then [] else pageDieDiagnostics styleFid (fromMaybe "" styleText) style)
              (frameImageDiags, loaded, (bibDiags, citeKeys, records)) <- readAssets
              let assets = laAssets loaded
              emetBytes <- forM (Map.elems fnSources) (\si -> (siPath si,) <$> readMaybeBytes files (siPath si))
              (checks, staticBook) <- checkStatically assets citeKeys
              let projectKey =
                    sha256 . TE.encodeUtf8 . T.pack . show $
                      ( show profile,
                        projectManifestText project,
                        -- the chapters each filter is applied to, which links change without the text of the manifest (root ADR 0877)
                        map fdFiles (manifestFilters manifest),
                        styleText,
                        lockText,
                        projectSyntax project,
                        emetBytes,
                        Map.toAscList assets,
                        Set.toAscList citeKeys,
                        Map.toAscList records
                      )
              let -- the syntax diagnostics short of errors: the info G01031 (root ADR 0459)
                  syntaxInfosOf = concatMap sfSyntaxDiagnostics
                  projectDiagsWith infos = defaultStyleNotice <> defaultSeparatorNotice <> styleNoticeDiags <> infos <> masterDiags <> runningVarDiags <> pitchDiags <> frameImageDiags <> markupDiags <> pluginDiags <> laDiagnostics loaded <> bibDiags
                  -- the context of each file, in which the outputs of the book filters are checked (root ADR 0610)
                  contextOf current values fid = do
                    sf <- Map.lookup fid (projectSources current)
                    r <- Map.lookup fid values
                    let bookTable = table {ftFilterFiles = Set.insert (sfPath sf) (ftFilterFiles table)}
                    pure (withFileStyles (erStyles r) (projectEvalContext profile current style assets citeKeys hook bookTable fid (sfPath sf)))
                  assembled part projectDiags current values =
                    let (made, diagnostics) = assembleResults (phChannels hook) handlers fnProg (contextOf current values) style styleFid (fromMaybe "" styleText) manifest current projectDiags part values
                     in case made of
                          Nothing -> (Nothing, diagnostics)
                          Just b ->
                            let resolve = resolveBibliographyRecords style styleFid manifest records
                                (resolved, extra) = if isJust part then resolvePart resolve records b else resolve b
                             in (Just resolved {bookFrameMarkup = frameMarkups}, diagnostics <> extra)
                  again current = reeval profile current style assets citeKeys hook table
                  tableFiles = laTableFiles loaded <> pluginDataFiles manifest0 <> requiredFileSet manifest0 <> contextFiles <> functionFiles
                  -- what is evaluated of some of the sheets, or of all
                  evaluatedOf current results part =
                    let infos = syntaxInfosOf (maybe id (const (`Map.restrictKeys` Map.keysSet results)) part (projectSources current))
                        projectDiags = projectDiagsWith infos
                        reassemble = assembled Nothing projectDiags
                        (book, s1Diags) = assembled part projectDiags current results
                        s0Diags = concatMap erDiagnostics (Map.elems results)
                        -- the findings of the walk of a source that is another than the project's are found again
                        pdfFindings = case part of
                          Nothing -> pdfByFile
                          Just _ -> LazyMap.mapWithKey (\fid -> pdfCheck (Map.findWithDefault defaultSource fid sourceSettings)) (LazyMap.restrictKeys (projectSources current) (Map.keysSet results))
                     in Evaluated current style styleFid (fromMaybe "" styleText) lockText declaredSyntax results book (projectDiags <> s0Diags <> s1Diags) (laSources loaded <> pluginSources <> fnSources) tableFiles projectDiags s1Diags reassemble again pluginCommands fnProg fnSources pdfFindings intentDiags pdfCheck (defaultEntries records)
                  prepared =
                    Prepared
                      { prProject = project,
                        prInputs = Set.fromList ["manifest.toml", "style.toml", "plugins.lock"] <> tableFiles <> Map.keysSet assets <> Set.fromList (map siPath (Map.elems (laSources loaded))),
                        prNeedsWhole = not (null (manifestBookFilters manifest)) || citesInNotes manifest style styleFid,
                        prSheet = \values fid -> (\(_, evaluateFile) -> evaluateFile (importExports project values fid)) <$> Map.lookup fid checks,
                        prEdited = again project,
                        prPart = \current values part -> evaluatedOf current values (Just part {ptNumbering = withMastersOf style <$> ptNumbering part})
                      }
              results <- observeStage stages StageS0 rnf (\made -> [IrCount "document.node" 0 (nodesOf made) 0]) (length staticBook `seq` runner projectKey prepared)
              let whole = evaluatedOf project results Nothing
              _ <- observeStage stages StageS1 rnf (\(made, _) -> [IrCount "document.node" (nodesOf results) (maybe 0 (documentNodeCount . bookDocs) made) 0]) (pure (evBook whole, evS1Diagnostics whole))
              length staticBook `seq` pure (Right (whole, staticBook))
  where
    nodesOf = documentNodeCount . map erDocument . Map.elems
    defaultEntries = Map.map (\record -> formatEntry (recordMarkup record) (recordEntry record))

{- | PDF-only findings of the source walk (root ADR 0516). Target selection
remains with the caller, so these diagnostics never prevent web output.
-}
pdfStaticDiagnostics :: Evaluated -> [Diagnostic]
pdfStaticDiagnostics = concat . Map.elems . evPdfStaticByFile

-- | PDF/A requires an intent in style.toml, regardless of evaluation.
pdfaIntentDiagnostics :: FileId -> Text -> Manifest -> Style -> [Diagnostic]
pdfaIntentDiagnostics fid text manifest style =
  [ diagnostic "G03113" Error sp "PDF/A には [color] の intent が要ります"
  | isJust (tgPdfA (manifestTargets manifest)),
    isNothing (stIntent style),
    let sp = fromMaybe (mkSpan fid 0 0) (manifestValueSpan fid text ["targets", "pdf", "pdfa"])
  ]

{- | The list entries of a part of the book (root ADR 0872). The works that
the record of the numbers alone has are of other sheets: without those that
the project no longer has, and when one of them has an error, without them.
-}
resolvePart :: (Book -> (Book, [Diagnostic])) -> Map Text (CslRecord Inline) -> Book -> (Book, [Diagnostic])
resolvePart resolve records book
  | hasErrors (snd resolved) = resolve (onlyOf cited)
  | otherwise = resolved
  where
    resolved = resolve (onlyOf (Map.keysSet records))
    cited = Set.fromList [citKey item | (_, items) <- bookCitationItems book, item <- items]
    onlyOf keys = book {bookBibliographies = [(at, filter ((`Set.member` keys) . fst) entries) | (at, entries) <- bookBibliographies book]}

-- | The record of the numbers without the master pages that the style no longer has (root ADR 0872).
withMastersOf :: Style -> Numbering sheet -> Numbering sheet
withMastersOf style n = n {nmSheets = [s {snMaster = snMaster s >>= \m -> if Map.member m (stMasters style) then Just m else Nothing} | s <- nmSheets n]}

-- | Whether the style of the bibliography turns the citations into notes (root ADR 0470).
citesInNotes :: Manifest -> Style -> FileId -> Bool
citesInNotes manifest style styleFid = case bibliographyOfBook manifest style styleFid of
  Just declaration -> Bib.bsCitationMode declaration == Just "note"
  Nothing -> False

-- | The selected declaration of the bibliography in the language of the book.
bibliographyOfBook :: Manifest -> Style -> FileId -> Maybe (Bib.BibliographyStyle Dim)
bibliographyOfBook manifest style styleFid = case selectedBibliographyDeclaration style styleFid of
  Right (Just declaration) -> either (const Nothing) Just (Bib.bibliographyForLanguage (mdLanguage (manifestMetadata manifest)) declaration)
  _ -> Nothing

-- | Resolve list entries once, before any output (root ADR 0470).
resolveBibliographyRecords :: Style -> FileId -> Manifest -> Map Text (CslRecord Inline) -> Book -> (Book, [Diagnostic])
resolveBibliographyRecords style fid manifest records unmarked = case selected of
  Left problems -> (book, problems)
  Right Nothing ->
    let missing = Map.fromListWith (\_ earlier -> earlier) [(locatorLabelName label, sp) | (sp, items) <- bookCitationItems book, item <- items, Just (Locator label _) <- [citLocator item], label /= LocatorPage]
     in (book, [diagnostic "G03166" Error sp ("引用の位置 " <> label <> " のラベルがありません。参考文献のスタイルを宣言して指定します") | (label, sp) <- Map.toList missing])
  Right (Just declaration) ->
    let language = mdLanguage (manifestMetadata manifest)
        -- language tags that differ only in case, as the declaration checks them (G03165, root ADR 0547)
        sameTags = Left . ("G03165",) . T.intercalate ", "
        -- a key not in the data is G02021 at its citation, which then cites nothing, so these keys are found
        unknownKey = Left ("G02021", "文献キーがありません")
        effectiveFor record = either sameTags Right (Bib.bibliographyForLanguages language (fromMaybe language (ceLanguage (recordEntry record))) declaration)
        requiredProblems =
          nub
            [ (code, message)
            | key <- Set.toList usedKeys,
              Just record <- [Map.lookup key records],
              Right effective <- [effectiveFor record],
              (code, _, _, message) <- bibliographyRequiredChecks (Bib.bibSelected (stBibliography style)) (BibliographyUse Nothing []) effective
            ]
        suffixes = Map.fromList [((at, key), suffix) | (at, entries) <- bookBibliographies book, let groups = [(key, number, identity) | (key, number) <- entries, Just record <- [Map.lookup key records], Just identity <- [recordIdentity record]], (key, suffix) <- Map.toList (bibliographyYearSuffixes groups)]
        recordIdentity record = do
          DateParts year _ _ <- ceIssued (recordEntry record)
          let authors = ceAuthors (recordEntry record)
              name = \case
                PersonalName family given -> (False, family, given)
                LiteralName text -> (True, Just text, Nothing)
          if null authors then Nothing else Just (map name authors, year)
        suffixFor at key effective
          | Bib.bsYearSuffix effective == Just True = Map.findWithDefault "" (at, key) suffixes
          | otherwise = ""
        entry at (key, number) = do
          record <- maybe unknownKey Right (Map.lookup key records)
          effective <- effectiveFor record
          parts <- formatBibliographyRecordWithSuffix (suffixFor at key effective) effective number record
          pure ((at, key), parts)
        label at (key, number) = do
          record <- maybe unknownKey Right (Map.lookup key records)
          effective <- effectiveFor record
          text <- formatBibliographyLabelWithSuffix (suffixFor at key effective) effective number record
          pure ((at, key), text)
        listControls = either sameTags Right (Bib.bibliographyForLanguage language declaration)
        bibName = \case
          PersonalName family given -> BibNames.PersonalName family given
          LiteralName literal -> BibNames.LiteralName literal
        firstAuthor record = case recordNames "author" record of
          CslPerson person reading : _ -> (Just (bibName person), reading)
          [] -> (Nothing, Nothing)
        fields (key, number) = do
          record <- maybe unknownKey Right (Map.lookup key records)
          effective <- effectiveFor record
          let separator = fromMaybe "" (Map.lookup "author" (Bib.bsNames effective) >>= Bib.bnPartDelimiter)
              year = case recordDate "issued" record of Just (DateParts value _ _) -> Just value; _ -> Nothing
          pure (SortFields [authorSortKey separator reading (Just (bibName person)) | CslPerson person reading <- recordNames "author" record] year (fromMaybe "" (recordText "title" record)) (fromMaybe language (ceLanguage (recordEntry record))) number)
        sortList pair@(Nothing, _) = Right pair
        sortList (at, entries) = do
          controls <- listControls
          resolved <- traverse fields entries
          pure (at, map snd (sortBibliographyEntries (fromMaybe [] (Bib.bsSort controls)) (Bib.bsLanguageOrder controls) fst (zip resolved entries)))
        sortedLists = traverse sortList (bookBibliographies book)
        labels = [label at pair | (at@(Just _), entries) <- bookBibliographies book, pair <- entries]
        indent = do
          controls <- listControls
          pure ((\case Abs amount -> BibliographyIndentSp (unSp amount); Zw ratio -> BibliographyIndentZw ratio) <$> Bib.bsHangingIndent controls)
        warnings =
          [ diagnostic "G03306" Warning (mkSpan fid 0 0) ("著者名 " <> name <> " に並べ替えのキー（golem-sort-key）がありません。符号位置の順で並べます")
          | (_, name) <-
              nubBy
                (\(left, _) (right, _) -> left == right)
                [ (person, case person of Just (BibNames.PersonalName family given) -> T.intercalate separator (catMaybes [family, given]); Just (BibNames.LiteralName text) -> text; Nothing -> "")
                | (Just _, entries) <- bookBibliographies book,
                  (key, _) <- entries,
                  Just record <- [Map.lookup key records],
                  let (person, reading) = firstAuthor record,
                  Right effective <- [effectiveFor record],
                  let separator = fromMaybe "" (Map.lookup "author" (Bib.bsNames effective) >>= Bib.bnPartDelimiter),
                  authorNeedsSortKeyWarning True (fromMaybe [] (Bib.bsSort effective)) reading person
                ]
          ]
        mark (sp, items) = do
          global <- either sameTags Right (Bib.bibliographyForLanguage language declaration)
          values <- traverse (citation sp) items
          pieces <- formatBibliographyCitationMark global values
          pure (sp, [(items, pieces)])
        citation sp item = do
          record <- maybe unknownKey Right (Map.lookup (citKey item) records)
          -- numberCitations numbers each mark it collects, as the note citations below read it
          let number = fromMaybe 0 (citeNumber book sp (citKey item))
          effective <- effectiveFor record
          let at = fst =<< Map.lookup (spanFile sp, sp) (bookCiteMarks book)
          pure (item, BibliographyCitationRecord record effective number (suffixFor at (citKey item) effective) BibliographyInitialCitation)
        marks = map mark (bookCitationItems book)
        -- note mode: the first citation of a work in document order is the initial one, and a later
        -- citation in another note cites that first note (root ADR 0470 I5); the channels share one order
        noteOccurrences = [(ncoContext occurrence, index, citKey item) | occurrence <- bibliographyNoteCitations (bookDocs book), (index, item) <- zip [0 :: Int ..] (ncoItems occurrence)]
        noteUses = snd (foldl noteUse (Map.empty, Map.empty) noteOccurrences)
        noteUse (firsts, uses) (context, index, key) = case Map.lookup key firsts of
          Nothing -> (Map.insert key context firsts, uses)
          Just earlier
            | sameNote earlier context -> (firsts, uses)
            | otherwise -> (firsts, Map.insert (context, index) (BibliographyDeferredSubsequentCitation (nccNoteSpan earlier) (nccNumber earlier)) uses)
        sameNote left right = left {nccOccurrence = 0} == right {nccOccurrence = 0}
        noteCitation occurrence index item = do
          record <- maybe unknownKey Right (Map.lookup (citKey item) records)
          effective <- effectiveFor record
          let sp = ncoSpan occurrence
              at = fst =<< Map.lookup (spanFile sp, sp) (bookCiteMarks book)
              number = fromMaybe 0 (citeNumber book sp (citKey item))
              use = Map.findWithDefault BibliographyInitialCitation (ncoContext occurrence, index) noteUses
          pure (BibliographyCitationRecord record effective number (suffixFor at (citKey item) effective) use)
        noteTable = case listControls of
          Right global
            | Bib.bsCitationMode global == Just "note" ->
                -- each formatting error has the code of its cause (root ADR 0547)
                first (\(occurrence, (code, message)) -> diagnostic code Error (ncoSpan occurrence) message) (formatBibliographyNoteCitations global noteCitation (bookDocs book))
          _ -> Right Map.empty
        results = [entry at pair | (at@(Just _), entries) <- bookBibliographies book, pair <- entries]
        -- G03307: a field's period before a literal's, per list entry and per note citation (root ADR 0487)
        doubledPeriods =
          [ doubledPeriod key field
          | (at@(Just _), entries) <- bookBibliographies book,
            (key, number) <- entries,
            Just record <- [Map.lookup key records],
            Right effective <- [effectiveFor record],
            Right doubledFields <- [bibliographyRecordDoubledPeriodsWithSuffix (suffixFor at key effective) effective number record],
            field <- doubledFields
          ]
            <> case listControls of
              Right global
                | Bib.bsCitationMode global == Just "note" ->
                    [ doubledPeriod key field
                    | occurrence <- bibliographyNoteCitations (bookDocs book),
                      Right values <- [traverse (\(index, item) -> (item,) <$> noteCitation occurrence index item) (zip [0 ..] (ncoItems occurrence))],
                      Right pairs <- [bibliographyCitationMarkDoubledPeriods values],
                      (key, field) <- pairs
                    ]
              _ -> []
        doubledPeriod key field = diagnostic "G03307" Warning (mkSpan fid 0 0) ("文献 " <> key <> " の " <> field <> " が「.」で終わり、続く書式の文字列が「.」で始まるので、「..」と出力します")
        -- the code of the required checks of each item, and of the cause of each formatting error (root ADR 0547)
        problems messages = [diagnostic code Error (mkSpan fid 0 0) message | (code, message) <- messages]
     in if null requiredProblems
          then (book {bookBibliographies = fromRight (bookBibliographies book) sortedLists, bookBibliographyEntries = Map.fromList (rights results), bookBibliographyLabels = Map.fromList (rights labels), bookBibliographyHangingIndent = fromRight Nothing indent, bookCitationPieces = Map.fromListWith (<>) (rights marks), bookNoteCitationPieces = fromRight Map.empty noteTable}, problems (lefts results <> lefts labels <> lefts marks <> lefts [void sortedLists, void indent]) <> lefts [noteTable] <> warnings <> doubledPeriods)
          else (book, problems requiredProblems)
  where
    selected = selectedBibliographyDeclaration style fid
    usedKeys = Set.fromList ([citKey item | (_, items) <- bookCitationItems unmarked, item <- items] <> [key | (_, entries) <- bookBibliographies unmarked, (key, _) <- entries])
    book = unmarked {bookBibliographyMarkup = markupDocuments fid (Set.toList usedKeys) records}

-- | The selected declaration: the writer's, or a bundled one by its name (root ADR 0470).
selectedBibliographyDeclaration :: Style -> FileId -> Either [Diagnostic] (Maybe (Bib.BibliographyStyle Dim))
selectedBibliographyDeclaration style fid = case Map.lookup (Bib.bibSelected declarations) (Bib.bibStyles declarations) of
  Just declaration -> Right (Just declaration)
  Nothing -> bundledBibliographyDeclaration fid (Bib.bibSelected declarations)
  where
    declarations = stBibliography style

{- | The files the plugins take as data (docs/adr/0105) and the .wasm of
the plugins of the project (docs/adr/0109), which the LSP watches with
the files of @table: a change of one evaluates the project again. Paths
of the wrong shape are left out; G03003 reports them.
-}
pluginDataFiles :: Manifest -> Set.Set FilePath
pluginDataFiles m = Set.fromList [rel | d <- Map.elems (manifestPlugins m), Right rel <- map normalizeRelative (ownPath d <> Map.elems (pdData d))]
  where
    ownPath d = case pdSource d of
      PluginPath p -> [p]
      PluginUrl _ -> []

{- | S1 from the S0 results of the files (golem-lsp ADR 0004): the book
and the diagnostics of S1, or those of a part of the book (root ADR 0872);
nothing when the diagnostics of the project
stage or of S0 have an error that prevents assembly. The book filters
rewrite the chapters first, their outputs checked in the context of each
file that @contextOf@ gives (root ADR 0610).
-}
assembleResults :: Map Text ChannelDecl -> Handlers -> Maybe EmbedProgram -> (FileId -> Maybe EvalContext) -> Style -> FileId -> Text -> Manifest -> Project -> [Diagnostic] -> Maybe Part -> Map FileId EvalResult -> (Maybe Book, [Diagnostic])
assembleResults channels handlers program contextOf style styleFid styleText manifest project projectDiags part results
  | hasErrors (projectDiags <> filter (not . repeatedNameCheck) sourceDiags <> localFormatDiags) = (Nothing, localFormatDiags)
  | otherwise =
      let -- the chapter of the manifest of each file: a top-level entry, a nested array as one (golem-driver ADR 0018)
          chapterOfFile = [i | (i, e) <- zip [0 :: Int ..] (manifestChapters manifest), _ <- chapterFiles [e]] <> [length (manifestChapters manifest) ..]
          chapterRuns = [(doc, ch) | ((fid, _), ch) <- zip (projectChapters project) chapterOfFile, Just doc <- [documentOf fid]]
          -- the book filters over the chapters, before the names are resolved (root ADR 0610)
          (filteredDocs, bookFilterDiags) = applyBookFilters handlers program project contextOf (map fst chapterRuns)
          (resolvedDocs, resolvedSeparators, separatorDiags) = resolveSeparators handlers program style styleFid styleText filteredDocs
          -- G02334 of a MasterBlock a plugin or Emet made of a name [masters] does not have, dropped (root ADR 0530)
          (masteredDocs, masterDiags) = unzip [(Document fid bs', ds) | Document fid bs <- resolvedDocs, let (bs', ds) = knownMasters style bs]
          -- where G04007 points (golem-syntax ADR 0002)
          numberSites = Map.unions (map erNumberSites (Map.elems results))
          theoremSpecs = Map.map (\ts -> TheoremSpec (tsCounter ts) (tsNumbered ts) (tsNumber ts) (tsNameStyle ts) (tsQed ts)) (stTheorems style)
          cfg = AssembleConfig (Map.mapMaybe hsNumber (stHeadings style)) (stFigureNumber style) numberSites (stNotesNumbering style) (map snd chapterRuns) (cdNumber (stCode style)) (stTableNumber style) channels pageLines (stNotesNumbering (endnoteStyle style)) theoremSpecs (msNumber (stMath style))
          -- the lines of a page; without [page.grid], no limit (docs/adr ADR 0047)
          pageLines = maybe maxBound (fromIntegral . gridLines) (stPage style >>= pageGrid)
          -- a note-mode style turns each citation outside a writer's note into a note before S1 numbers the notes (root ADR 0470 I5)
          noteStyle = bibliographyOfBook manifest style styleFid
          (book, assembleDiags) = maybe (assemble cfg evalDeferred) (assemblePart cfg evalDeferred) part (tellApart (maybe id prepareBibliographyNotes noteStyle masteredDocs))
          -- G04109 of the code blocks, once for the book whatever is made of it (root ADR 0856)
          s1Diags = assembleDiags <> uncolouredLanguages (stCode style) masteredDocs
          -- the separators between numbers and titles, by file: a heading's from
          -- its [headings.<l>], a caption's from the paragraph style caption (Golem ADR 0372)
          separators =
            Map.fromList
              ( [ ((fid, Nothing), separator)
                | (fid, r) <- Map.toList results,
                  Just separator <- [paraStyle (withLocalStyles style (erStyles r)) (Just "caption") >>= psNumberTitleSeparator]
                ]
                  <> [ ((fid, Just l), separator)
                     | fid <- Map.keys results,
                       (l, h) <- Map.toList (stHeadings style),
                       Just separator <- [hsNumberTitleSeparator h]
                     ]
              )
          -- the title formats of the numbered headings and captions, their variables in place (root ADR 0463)
          formats = titleFormatsOf style results
          fileVar = fileVariable project results
          formatDiags = titleFormatSetDiagnostics fileVar formats book
          numberedDocs =
            [ numberVerseDocument (maybe style (withLocalStyles style . erStyles) (Map.lookup fid results)) doc
            | doc@(Document fid _) <- bookDocs book
            ]
          -- G03289: a @frame of a name [frames] does not have (root ADR 0438)
          frameDiags =
            [ diagnostic "G03289" Error sp ("[frames] にないフレームの名前です: " <> name)
            | Document _ bs <- resolvedDocs,
              Block sp _ _ (FrameBlock name _) <- framesIn bs,
              Map.notMember name (stFrames style)
            ]
              <> [ diagnostic "G03340" Error sp ("図版を置くフレームには y-baseline を使えません: " <> name)
                 | Document _ bs <- resolvedDocs,
                   Block sp _ _ (FrameBlock name [Block _ _ _ (FigureBlock _)]) <- framesIn bs,
                   Just f <- [Map.lookup name (stFrames style)],
                   isJust (frYBaseline f)
                 ]
       in (Just book {bookDocs = numberedDocs, bookTitleSeparators = separators, bookTitleFormats = resolveTitleFormats fileVar manifest formats, bookImages = Map.unions (map erImages (Map.elems results)), bookDrawings = Map.unions (map erDrawings (Map.elems results)), bookSeparators = resolvedSeparators}, localFormatDiags <> bookFilterDiags <> filter newNameSite separatorDiags <> concat masterDiags <> filter newNameSite frameDiags <> formatDiags <> s1Diags)
  where
    -- These source errors used to be reported in S1. Still run the IR
    -- checks so names produced by functions or plugins are checked too.
    sourceDiags = concatMap erDiagnostics (Map.elems results)
    -- the sheets outside a part are there without their blocks (root ADR 0872)
    documentOf fid = case Map.lookup fid results of
      Just r | maybe True (const (Set.member fid inPart)) part -> Just (erDocument r)
      _ -> Document fid [] <$ part
    inPart = Set.fromList [fid | (i, (fid, _)) <- zip [0 ..] (projectChapters project), maybe False (Set.member i . ptPlaces) part]
    repeatedNameCheck d = diagCode d `elem` map DiagnosticCode ["G03289", "G04105"]
    key d = (diagCode d, diagSpan d)
    sourceNameSites = Set.fromList [key d | d <- sourceDiags, repeatedNameCheck d]
    newNameSite d = Set.notMember (key d) sourceNameSites

    -- G03297 to G03299 of the title formats of @style-def, at the definitions (root ADR 0463)
    localFormatDiags = localTitleFormatDiagnostics manifest project results

{- | The book filters of [[book-filters]] over the documents of the
chapters (root ADR 0610): each once, in the order of the items, the
output of one the input of the next, under a limit of steps from the bytes
of all the chapters. A failure drops the outputs before it too and keeps
the documents of S0; after the chain, each element takes the checks and
rewrites after the filters in the context of its file ('afterFilters'),
whose diagnostics are no failure. Without a program, the .emet has an
error already reported, and nothing is applied.
-}
applyBookFilters :: Handlers -> Maybe EmbedProgram -> Project -> (FileId -> Maybe EvalContext) -> [Document] -> ([Document], [Diagnostic])
applyBookFilters handlers program project contextOf docs0 = case (manifestBookFilters (projectManifest project), program) of
  ([], _) -> (docs0, [])
  (_, Nothing) -> (docs0, [])
  (decls, Just p) -> chain p decls docs0 []
  where
    bytes = sum [lengthWord8 (sfText sf) | Document fid _ <- docs0, Just sf <- [Map.lookup fid (projectSources project)]]
    chain _ [] docs warnings = let (checked, ds) = unzip (map after docs) in (checked, warnings <> concat ds)
    chain p (BookFilterDecl emet name _ site : rest) docs warnings =
      case either (const Nothing) Just (normalizeRelative emet) >>= \rel -> embedBookFilterOf handlers p rel name of
        -- G03141 of the project stage, which stops assembly before this
        Nothing -> (docs0, warnings)
        Just f -> case f site bytes docs of
          Left ds -> (docs0, ds)
          Right (docs', ws) -> chain p rest docs' (warnings <> ws)
    after d = maybe (d, []) (`afterFilters` d) (contextOf (docFile d))

{- | The blocks without the MasterBlocks of a name [masters] does not have,
at any depth, and G02334 at each, in order (root ADR 0530). The @master of
the manuscript is checked as it is evaluated; these are those of plugins
and of Emet.
-}
knownMasters :: Style -> [Block] -> ([Block], [Diagnostic])
knownMasters style bs = (keep bs, [diagnostic "G02334" Error sp ("[masters] にないマスターページです: " <> name) | Block sp _ _ (MasterBlock name) <- mastersIn bs, unknown name])
  where
    unknown name = Map.notMember name (stMasters style)
    keep = concatMap $ \b -> case blockBody b of
      MasterBlock name | unknown name -> []
      BulletList items -> [b {blockBody = BulletList [i {itemBlocks = keep (itemBlocks i)} | i <- items]}]
      OrderedList items -> [b {blockBody = OrderedList [i {itemBlocks = keep (itemBlocks i)} | i <- items]}]
      DefList gs -> [b {blockBody = DefList [g {dgDefs = map keep (dgDefs g)} | g <- gs]}]
      TocBlock depth held -> [b {blockBody = TocBlock depth left} | Just left <- [nonEmpty (keep (toList held))]]
      _ -> [b]

-- | The MasterBlocks of blocks, at any depth, in order (root ADR 0530).
mastersIn :: [Block] -> [Block]
mastersIn = concatMap $ \b -> case blockBody b of
  MasterBlock {} -> [b]
  BulletList items -> mastersIn (concatMap itemBlocks items)
  OrderedList items -> mastersIn (concatMap itemBlocks items)
  DefList gs -> mastersIn (concat (concatMap dgDefs gs))
  TocBlock _ held -> mastersIn (toList held)
  _ -> []

-- | The text frames of blocks, at any depth, in order (root ADR 0438).
framesIn :: [Block] -> [Block]
framesIn = concatMap $ \b -> case blockBody b of
  FrameBlock {} -> [b]
  BulletList items -> framesIn (concatMap itemBlocks items)
  OrderedList items -> framesIn (concatMap itemBlocks items)
  DefList gs -> framesIn (concat (concatMap dgDefs gs))
  TocBlock _ held -> framesIn (toList held)
  _ -> []

-- | Resolve names only after plugin and Emet filters have run (root ADR 0398).
resolveSeparators :: Handlers -> Maybe EmbedProgram -> Style -> FileId -> Text -> [Document] -> ([Document], Map (SrcSpan, Text) SeparatorAppearance, [Diagnostic])
resolveSeparators handlers program style styleFid styleText docs =
  let (docs', pairs) = unzip [let (bss, entries) = unzip (map resolveBlock bs) in (Document fid (concat bss), concat entries) | Document fid bs <- docs]
      appearances = Map.fromList [(key, appearance) | Right (key, appearance) <- concat pairs]
      diagnostics = lefts (concat pairs)
   in (docs', appearances, diagnostics)
  where
    fontSize = maybe 0 (dimToSp 0 . gridFontSize) (stPage style >>= pageGrid)
    dimension = unSp . dimToSp fontSize
    stroke = \case
      RuleSolid -> StrokeSolid
      RuleMulti ratios -> StrokeMulti ratios
      RuleDashed dash gap -> StrokeDashed (unSp dash) (unSp gap)
      RuleDotted gap -> StrokeDotted (unSp gap)
      RuleJapaneseDots gap -> StrokeJapaneseDots (unSp gap)
      RuleWavy -> StrokeWavy
    resolveBlock b@(Block sp lbl lang (Separator name)) =
      let definition = if name == "default" then Just (fromMaybe (SeparatorBlank 1) (Map.lookup name (stSeparators style))) else Map.lookup name (stSeparators style)
       in case definition of
            Nothing -> ([b], [Left (diagnostic "G04105" Error sp ("区切りスタイルがありません: " <> name))])
            Just (SeparatorBlank n) -> ([Block sp lbl lang (BlankLines (fromIntegral n))], [])
            Just (SeparatorText before after align content characterName) -> ([b], [Right ((sp, name), SeparatorTextAppearance before after align content characterName)])
            Just (SeparatorRule before after align rule) ->
              ([b], [Right ((sp, name), SeparatorRuleAppearance before after align (dimension <$> rsLength rule) (unSp (rsWeight rule)) (rsColor rule) (stroke (rsStyle rule)))])
            Just (SeparatorFunction path command) ->
              let named = [e | p <- maybe [] pure program, e <- Map.findWithDefault [] path (embedProgramExports p), reKind e == ExportBlock, rePublicName e == command]
                  site = separatorSettingSite styleFid styleText name "command"
               in case filter (null . exParams . reExport) named of
                    e : _ | Just p <- program ->
                      case bfCall (embedSeparatorFunction handlers p site path e) [] Nothing [] sp of
                        -- G03008 once for each font role that is not there (root ADR 0877)
                        Right blocks'
                          | roles@(_ : _) <- Set.toList (Set.fromList (map snd (unknownFontRoles style (Document (spanFile sp) blocks')))) -> ([], map (Left . unknownFontRole sp) roles)
                          | otherwise -> (blocks', [])
                        Left ds -> ([], map Left ds)
                    -- a function the .emet does not have G03141, one with arguments G03170 (root ADR 0547)
                    _
                      | null named -> ([], [Left (diagnostic "G03141" Error site ("区切りの Emet 関数が .emet にありません: " <> command))])
                      | otherwise -> ([], [Left (diagnostic "G03170" Error site ("区切りの Emet 関数には引数を書けません: " <> command))])
    -- in the body of a table of contents, which is set at the top (root ADR 0850)
    resolveBlock b
      | TocBlock depth held <- blockBody b =
          let (bss, entries) = unzip (map resolveBlock (toList held))
           in ([b {blockBody = TocBlock depth left} | Just left <- [nonEmpty (concat bss)]], concat entries)
      | otherwise = ([b], [])

separatorSettingSite :: FileId -> Text -> Text -> Text -> SrcSpan
separatorSettingSite fid src name key =
  let section = "[separators." <> name <> "]"
      (before, rest) = T.breakOn section src
      (through, found) = T.breakOn key rest
      prefix = if T.null found then before else before <> through
      off = BS.length (TE.encodeUtf8 prefix)
   in mkSpan fid off off

readMaybeText :: Files -> FilePath -> IO (Maybe Text)
readMaybeText files p = fmap TE.decodeUtf8Lenient <$> readMaybeBytes files p

{- | A file of the root by its name, when it is there; one that is a link
out of the root is read, as before (docs/adr/0199).
-}
readMaybeBytes :: Files -> FilePath -> IO (Maybe BS.ByteString)
readMaybeBytes files p = do
  e <- isPresent files p
  if e then Just <$> filesRead files p else pure Nothing

{- | The checks of the image of each frame of style.toml (root ADR 0527),
as those of the file of a figure, at the value of its image: a format
that is not PDF, PNG, JPEG or SVG is G02074; a file that is not there
G02033, and a path that cannot be used G02060.
-}
frameImageDiagnostics :: Files -> FileId -> Text -> Style -> IO [Diagnostic]
frameImageDiagnostics files styleFid styleText style =
  concat
    <$> sequence
      [ do
          resolved <- filesResolve files (T.unpack path)
          let sp = fromMaybe (mkSpan styleFid 0 0) (manifestValueSpan styleFid styleText ["frames", name, "image"])
              format = [diagnostic "G02074" Error sp ("図版の形式は PDF、PNG、JPEG、SVG です: " <> path) | not (any (`T.isSuffixOf` T.toLower path) [".pdf", ".png", ".jpg", ".jpeg", ".svg"])]
          pure $
            format <> case resolved of
              Left Missing -> [diagnostic "G02033" Error sp ("ファイルがありません: " <> path)]
              Left e -> [diagnostic "G02060" Error sp (T.pack (pathErrorMessage e) <> ": " <> path)]
              Right _ -> []
      | (name, f) <- Map.toList (stFrames style),
        Just path <- [frImage f]
      ]

-- | Whether a file of the root by its name is there: anything but Missing.
isPresent :: Files -> FilePath -> IO Bool
isPresent files p = (/= Left Missing) <$> filesResolve files p

-- | A deferred expression; G02008 is at the inline @sp@ (golem-eval ADR 0003).
evalDeferred :: DocValues -> SrcSpan -> DeferredExpr -> Either Diagnostic Text
evalDeferred dv sp (DeferredExpr e) =
  let docNs = Map.fromList [("chapters", VHash (Map.fromList [("count", VNat (fromInteger (dvChapterCount dv)))]))]
      en = plainEnv Map.empty (Map.singleton "doc" docNs)
   in evalExpr en e >>= embedValue sp

-- | Evaluates files in import order so that imports see their exports.
evalAll :: Prepared -> Map FileId EvalResult
evalAll prepared = foldl' step Map.empty (projectOrder (prProject prepared))
  where
    step acc fid = maybe acc (\evaluated -> Map.insert fid evaluated acc) (prSheet prepared acc fid)

-- | The sheets evaluated by the build before, in a resident process (proof of concept).
sheetMemory :: IORef (Map FileId (BS.ByteString, EvalResult))
sheetMemory = R.newMemory Map.empty
{-# NOINLINE sheetMemory #-}

-- | 'evalAll' that takes the sheets whose every input is that of the build before.
evalAllKept :: BS.ByteString -> SheetRunner
evalAllKept projectKey prepared = do
  before <- readIORef sheetMemory
  let project = prProject prepared
      step (keys, acc, kept) fid = case (prSheet prepared acc fid, Map.lookup fid (projectSources project)) of
        (Just evaluated, Just sf) ->
          let key = evalCacheKey projectKey fid (sfPath sf) (sfText sf) (sourceSettingsOf project fid) (importExports project acc fid)
           in case Map.lookup fid before of
                Just (key', r) | key == key' -> pure (Map.insert fid key keys, Map.insert fid r acc, kept + 1)
                _ -> evaluate (rnf evaluated) >> pure (Map.insert fid key keys, Map.insert fid evaluated acc, kept)
        _ -> pure (keys, acc, kept)
  (keys, made, kept) <- foldlM step (Map.empty, Map.empty, 0 :: Int) (projectOrder project)
  writeIORef sheetMemory (Map.intersectionWith (,) keys made)
  R.count "sheetsKept" kept
  R.count "sheets" (Map.size made)
  pure made

evalAllCached ::
  Maybe FilePath ->
  BS.ByteString ->
  SheetRunner
evalAllCached Nothing _ prepared = pure (evalAll prepared)
evalAllCached (Just cacheDir) projectKey prepared = foldlM step Map.empty (projectOrder project)
  where
    project = prProject prepared
    step acc fid = case (prSheet prepared acc fid, Map.lookup fid (projectSources project)) of
      (Just evaluated, Just sf) -> do
        let key = evalCacheKey projectKey fid (sfPath sf) (sfText sf) (sourceSettingsOf project fid) (importExports project acc fid)
        cached <- loadEvalCache cacheDir key
        er <- case cached of
          Just hit -> pure hit
          Nothing -> do
            let !fresh = evaluated
            saveEvalCache cacheDir key fresh
            pure fresh
        pure (Map.insert fid er acc)
      (Just evaluated, Nothing) -> pure (Map.insert fid evaluated acc)
      (Nothing, _) -> pure acc

-- | S0 of one file, with the exports of its imports taken from @acc@.
reeval :: Profile -> Project -> Style -> Map FilePath Asset -> Set.Set Text -> PluginHook -> FunctionTable -> Map FileId EvalResult -> FileId -> SourceFile -> EvalResult
reeval profile project style assets citeKeys hook table acc fid sf =
  let ctx = projectEvalContext profile project style assets citeKeys hook table fid (sfPath sf)
   in evalFile ctx {ctxImports = importExports project acc fid} (sfAst sf)

importExports :: Project -> Map FileId EvalResult -> FileId -> VarImports
importExports project results fid =
  let ImportGraph graph = projectImports project
   in ResolvedImports $
        Map.fromList
          [ (isPath site, erExports result)
          | (imported, site) <- Map.findWithDefault [] fid graph,
            Just result <- [Map.lookup imported results]
          ]

projectEvalContext :: Profile -> Project -> Style -> Map FilePath Asset -> Set.Set Text -> PluginHook -> FunctionTable -> FileId -> FilePath -> EvalContext
projectEvalContext profile project style assets citeKeys hook table fid path =
  withBundledCommands $
    EvalContext
      { ctxFile = fid,
        ctxPath = path,
        ctxProfile = profile,
        ctxMeta = metadataValues (manifestMetadata (projectManifest project)),
        ctxVars = projectVarValues (manifestVars (projectManifest project)),
        ctxImports = UnresolvedImports,
        ctxSwatches = Map.keysSet (stSwatches style),
        ctxCharStyles = Map.keysSet (stCharStyles style),
        ctxParaStyles = paraLineBreaks style,
        ctxDefaultKenten = compKenten (stComposition style),
        ctxCiteKeys = citeKeys,
        ctxAssets = assets,
        ctxPlugins = hook,
        ctxSource = sourceSettingsOf project fid,
        ctxStyle = style,
        ctxLocalStyles = noLocalStyles,
        ctxFunctions = table,
        ctxBuiltinImport = Nothing,
        ctxBuiltinTable = Nothing,
        ctxBuiltinSet = Nothing,
        ctxBuiltinBody = Nothing,
        ctxBuiltinFrameValue = Nothing,
        ctxBuiltinPrintings = Nothing,
        ctxBuiltinNote = Nothing,
        ctxBuiltinNoteRef = Nothing,
        ctxBuiltinStyle = Nothing
      }

{- | S0 of a file outside any project, FileId 0, with the built-in styles
and no plugins (golem-cli ADR 0007): what the LSP shows of an open file
the manifest does not reach, and what golem inspect --as ir shows without
manifest.toml. The diagnostics are a BOM or CR of the text and the syntax;
the evaluation of a file with syntax errors is not reported (golem-parser
ADR 0009).
-}
evaluateLoose :: FilePath -> Text -> EvalResult
evaluateLoose = evaluateLooseWith noDelimiters

-- | The same in a syntax, that of the project the file is by (root ADR 0785).
evaluateLooseWith :: ParserOptions -> FilePath -> Text -> EvalResult
evaluateLooseWith opts path text =
  let fid = FileId 0
      (ast, _, synDiags) = parseAstWith opts fid text
      -- a file outside the project knows the built-in styles only (docs/adr ADR 0005)
      -- the imports of variable files are not resolved, as those of the .emet (root ADR 0455)
      res = evalFile (looseContext path fid) ast
      syntax = checkText fid text <> synDiags
   in res {erDiagnostics = if hasErrors syntax then syntax else syntax <> erDiagnostics res}

{- | Evaluate the source and its local imports without any project inputs that
are read by golem build (root ADR 0584).
-}
evaluateDrawingManuscript :: FilePath -> FilePath -> Style -> IO (Either ProjectFailure (Map FileId SourceInfo, EvalResult))
evaluateDrawingManuscript root path style = do
  let files = diskFiles root
      (sourceId, ft) = registerFile path emptyFileTable
      manifest = drawingManifest [ChapterFile path Nothing [] Nothing Nothing]
      source = SourceInfo path (mkLineIndex "")
  loaded <- loadProjectSources noDelimiters declareBundledImport files Map.empty root ft sourceId "" manifest
  case loaded of
    Left failure -> pure (Left failure {pfSources = Map.union (pfSources failure) (Map.singleton sourceId source)})
    Right project -> do
      let roots = nub [p | sf <- Map.elems (projectSources project), site <- sfImports sf, ".emet" `T.isSuffixOf` isPath site, Right p <- [normalizeRelative (T.unpack (isPath site))]]
      functions <- loadFunctions files Map.empty (functionsFileBase project) manifest roots
      let table = functionTableOf (drawingHandlers style) project roots functions
          results = foldl' (evaluateOne project table) Map.empty (projectOrder project)
          infos = Map.map sourceInfoOf (projectSources project) <> lfSources functions
          ds = lfDiagnostics functions <> concatMap sfSyntaxDiagnostics (Map.elems (projectSources project)) <> concatMap erDiagnostics (Map.elems results)
      pure $ case projectChapters project of
        [(fid, _)] | not (hasErrors ds), Just result <- Map.lookup fid results -> Right (infos, result)
        _ | hasErrors ds -> Left (ProjectFailure ds infos)
        _ -> Left (ProjectFailure [diagnostic "G08122" Error (mkSpan sourceId 0 0) "SVG の原稿を評価できません"] infos)
  where
    evaluateOne project table results fid =
      case Map.lookup fid (projectSources project) of
        Nothing -> results
        Just sf -> Map.insert fid (reeval Dev project style Map.empty Set.empty noPlugins table results fid sf) results

-- | Invoke one nullary public block returning Layout.Drawing.
evaluateDrawingEntry :: FilePath -> FilePath -> Style -> Text -> IO (Either ProjectFailure ResolvedDrawing)
evaluateDrawingEntry root path style entry = do
  loaded <- loadFunctions (diskFiles root) Map.empty (FileId 0) (drawingManifest []) [path]
  let infos = lfSources loaded
      fid = maybe (FileId 0) fst (Map.lookupMin infos)
      at = mkSpan fid 0 0
      fallback = Map.singleton fid (SourceInfo path (mkLineIndex ""))
      bad reason = Left (ProjectFailure [diagnostic "G08122" Error at reason] (infos <> fallback))
  pure $ case lfProgram loaded of
    Nothing
      | not (null (lfDiagnostics loaded)) -> Left (ProjectFailure (lfDiagnostics loaded) (infos <> fallback))
      | otherwise -> bad ".emet を読み込めません"
    Just program ->
      case [sig | sig <- Map.findWithDefault [] path (embedProgramExports program), reKind sig == ExportBlock, rePublicName sig == entry] of
        [] -> bad ("公開ブロック関数がありません: " <> entry)
        (sig : _)
          | not (null (exParams (reExport sig))) -> bad ("引数なしの公開ブロック関数が必要です: " <> entry)
          | Just DrawingBlockFunction {bfCallDrawing = call} <- Map.lookup path (embedFunctionNamespaces (drawingHandlers style) program) >>= Map.lookup entry . fnBlock ->
              case fst (call Nothing [] Nothing [] at) of
                Left ds -> Left (ProjectFailure ds infos)
                Right declared -> case resolveDrawing style at declared of
                  -- a value the drawing cannot have is of the SVG here, as before; a formula has its own code (root ADR 0808)
                  Left ds -> Left (ProjectFailure [if diagCode d == DiagnosticCode "E06104" then diagnostic "G08122" Error at (diagMessage d) else d | d <- ds] (infos <> fallback))
                  Right drawing -> Right drawing
          | otherwise -> bad ("公開ブロック関数は Layout.Drawing を返す必要があります: " <> entry)

{- | The handlers of golem svg: no file, and the settings of the style it
reads, that of --style or the built-in one (root ADR 0614).
-}
drawingHandlers :: Style -> Handlers
drawingHandlers style = noHandlers {handleSettings = bookSettings style}

drawingManifest :: [ChapterEntry] -> Manifest
drawingManifest chapters =
  Manifest
    { manifestMetadata = Metadata "" "" Nothing "ja" (fromGregorian 1970 1 1) Nothing Nothing [] Nothing [] [],
      manifestChapters = chapters,
      manifestTargets = Targets Nothing Nothing False [] False Nothing Nothing ColorGlyphsKeep FinishingInPdf Nothing Nothing Nothing Default Default Nothing WebFontsGeneric WebFontsGeneric,
      manifestCheckFontLicenses = False,
      manifestPdfOutputs = Map.empty,
      manifestProduction = Nothing,
      manifestPlugins = Map.empty,
      manifestFilters = [],
      manifestBookFilters = [],
      manifestBibliography = [],
      manifestSource = defaultSourceSettings,
      manifestParagraphSeparatorWritten = True,
      manifestSilencedNotices = Set.empty,
      manifestSilencedInfo = Set.empty,
      manifestRequiredFiles = Nothing,
      manifestVars = Map.empty
    }

looseContext :: FilePath -> FileId -> EvalContext
looseContext path fid =
  withBundledCommands $ EvalContext fid path Dev Map.empty Map.empty UnresolvedImports Set.empty (Map.keysSet (stCharStyles defaultStyle)) (paraLineBreaks defaultStyle) "sesame" Set.empty Map.empty noPlugins defaultSourceSettings defaultStyle noLocalStyles noFunctions Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing

-- | How a file of the project is read (docs/adr ADR 0013).
sourceSettingsOf :: Project -> FileId -> SourceSettings
sourceSettingsOf project fid = Map.findWithDefault (manifestSource (projectManifest project)) fid (projectSourceSettings project)

-- | The paragraph styles that keep their lines (lint G05001, docs/adr ADR 0005).
keepStyles :: Style -> Set.Set Text
keepStyles = Map.keysSet . Map.filter (== KeepLines) . paraLineBreaks

-- | The built-in paragraph styles that keep their lines: verse.
builtinKeepStyles :: Set.Set Text
builtinKeepStyles = keepStyles defaultStyle

-- | @meta@: the text of the metadata a running head shows too, and the creators.
metadataValues :: Metadata -> Map Text Value
metadataValues md =
  Map.fromList
    ( [("creators", VArray [VString (crName c) | c <- mdCreators md])]
        <> [("publisher_person", VString p) | Just p <- [mdPublisherPerson md]]
        <> [("roles", VHash roles) | not (Map.null roles)]
        <> [("printing", printingValue p) | Just p <- [lastMaybe (mdPrintings md)]]
        <> [("printings", VArray (map printingValue (mdPrintings md))) | not (null (mdPrintings md))]
    )
    <> (VString <$> runningMetadata md)
  where
    -- the names by role, creators first, each in the order of the manifest (docs/adr ADR 0033)
    roles =
      Map.fromListWith
        (flip (<>))
        [(T.replace "-" "_" (roleWord (crRole c)), [c]) | c <- mdCreators md <> mdContributors md]
        & Map.map (\cs -> VArray [VString (crName c) | c <- cs])
    printingValue p =
      let (y, m, d) = toGregorian (prDate p)
       in VHash
            ( Map.fromList
                [ ("edition", VInt (toInteger (prEdition p))),
                  ("number", VInt (toInteger (prNumber p))),
                  ("year", VInt y),
                  ("month", VInt (toInteger m)),
                  ("day", VInt (toInteger d)),
                  ("date", VString (T.pack (showGregorian (prDate p))))
                ]
            )
    lastMaybe xs = if null xs then Nothing else Just (last xs)
    x & f = f x

{- | The variables the running heads show, as text, for each chapter file
by its master page (golem-driver ADR 0022): its own (@{set.<name>}@) and
those of its imports (@{set.<namespace>.<name>}@). G02067 for a variable
without @?@ that the file does not have, G02068 for a value that is not a
string or a number; at the top of the file, once for each file and name.
-}
runningVars :: Evaluated -> (Map FileId (Map [Text] Text), [Diagnostic])
runningVars e =
  let project = evProject e
      style = evStyle e
      masters = stMasters style
      masterOf name = (name >>= \n -> (n,) <$> Map.lookup n masters) <|> (("body",) <$> Map.lookup "body" masters) <|> Map.lookupMin masters
      -- the master page of the manifest and those its @master select (root ADR 0530)
      mastersOf fid name = nubBy (\a b -> fst a == fst b) (maybe [] pure (masterOf name) <> [(m, d) | Just r <- [Map.lookup fid (evResults e)], Block _ _ _ (MasterBlock m) <- mastersIn (docBlocks (erDocument r)), Just d <- [Map.lookup m masters]])
      perFile (fid, name) = foldMap (perMaster fid) (mastersOf fid name)
      perMaster fid master = case (master, Map.lookup fid (evResults e)) of
        ((mname, MasterDef {mdRunningHead = Just rh}), Just _) ->
          let refs = Map.fromListWith (&&) [(n, q) | c <- [rhOdd rh, rhEven rh], (RefVar n, q) <- runningRefs c]
              lookupVar = fileVariable project (evResults e) fid
              at = mkSpan fid 0 0
              related = [(mkSpan (evStyleFile e) 0 0, "マスターページ " <> mname <> " の柱の書式")]
              one (n, optional) = case lookupVar n of
                Nothing
                  | optional -> ([], [])
                  | otherwise -> ([], [(diagnostic "G02067" Error at ("柱が参照する変数 " <> T.intercalate "." n <> " が、このファイルにありません（マスターページ " <> mname <> "）")) {diagRelated = related}])
                -- strings and numbers as they are embedded in prose
                Just v -> case embedValue at v of
                  Right t -> ([(n, t)], [])
                  Left _ -> ([], [(diagnostic "G02068" Error at ("柱に出せるのは文字列と数です: " <> T.intercalate "." n <> " は " <> typeName v)) {diagRelated = related}])
              (vals, ds) = foldMap one (Map.toList refs)
           in ([(fid, Map.fromList vals)], ds)
        _ -> ([], [])
      (perFiles, diags) = foldMap perFile (nub [(fid, name) | (fid, name) <- projectChapters project])
   in (Map.fromListWith (flip Map.union) perFiles, diags)

{- | A variable of a file by its path in @{set.<name>}@ or
@{set.<namespace>.<name>}@ (golem-driver ADR 0022): its own or one an
@import lists, by its alias (root ADR 0451, root ADR 0458), or one of a
file it imports with the namespace.
-}
fileVariable :: Project -> Map FileId EvalResult -> FileId -> [Text] -> Maybe Value
fileVariable project results fid = \case
  [v] -> (Map.lookup fid results >>= Map.lookup v . erExports) <|> imported (\site -> [lnName l | l <- importNames site, lnAlias l == v])
  [ns, v] -> imported (\site -> [v | importNamespace site == Just ns])
  _ -> Nothing
  where
    ImportGraph graph = projectImports project
    imported origs = listToMaybe [x | (tfid, site) <- Map.findWithDefault [] fid graph, o <- origs site, Just tr <- [Map.lookup tfid results], Just x <- [Map.lookup o (erExports tr)]]

-- | How a file is referred to: by @figure, @table or @listing (golem-eval ADR 0004).
data AssetUse = UseImage | UseTable | UseListing
  deriving stock (Eq, Ord, Show)

-- | What 'loadAssets' read (golem-eval ADR 0004).
data LoadedAssets = LoadedAssets
  { laAssets :: !(Map FilePath Asset),
    -- | the files read as text, where their diagnostics point
    laSources :: !(Map FileId SourceInfo),
    -- | the reading stage of the table files: G01001 and G02082
    laDiagnostics :: ![Diagnostic],
    -- | the table files the last evaluation read, for the LSP to watch (golem-eval ADR 0004)
    laTableFiles :: !(Set.Set FilePath)
  }

-- | The paths the sources refer to as assets, with their uses.
assetUses :: Project -> Map FilePath (Set.Set AssetUse)
assetUses = assetUsesWith (const noOverrides)

-- | 'assetUses' of the commands that call the built-in ones alone, by the overrides of each file (root ADR 0471).
assetUsesWith :: (A.File -> Overrides) -> Project -> Map FilePath (Set.Set AssetUse)
assetUsesWith overridesOf project = Map.fromListWith Set.union [(p, Set.singleton u) | sf <- Map.elems (projectSources project), (p, u) <- assetRefsWith (overridesOf (sfAst sf)) (sfAst sf)]

-- | The paths of the assets read as text, which have a FileId each ('loadAssets').
assetTextPaths :: Project -> [FilePath]
assetTextPaths project = [p | (p, us) <- Map.toList (assetUses project), any (`Set.member` us) [UseTable, UseListing]]

{- | The project with the paths of files of [[filters]] as the chapters they
are (root ADR 0877): each is resolved as the path of a chapter is, and
compared with the chapters of the manifest. One that is no chapter is left
out, with G03002, G03003 or G03444 at its element of files.
-}
resolveFilterFiles :: Files -> Project -> IO ([Diagnostic], Project)
resolveFilterFiles files project = do
  resolved <- forM (zip [0 ..] (manifestFilters manifest)) $ \(i, f) -> do
    checked <- forM (zip [0 ..] (fdFiles f)) $ \(j, p) -> chapterOf (elementAt i j) p <$> filesResolve files p
    pure (lefts checked, f {fdFiles = rights checked})
  pure (concatMap fst resolved, project {projectManifest = manifest {manifestFilters = map snd resolved}})
  where
    manifest = projectManifest project
    chapters = Set.fromList [path | (fid, _) <- projectChapters project, Just path <- [lookupPath fid (projectFiles project)]]
    elementAt i j = manifestValueAt (projectManifestFile project) (projectManifestText project) [ValueKey "filters", ValueIndex i, ValueKey "files", ValueIndex j]
    chapterOf at p = \case
      Left e -> Left (pathDiagnostic at p e)
      Right rel
        | Set.member rel chapters -> Right rel
        | otherwise -> Left (diagnostic "G03444" Error at ("[[filters]] の files のファイルが、本の章にありません: " <> T.pack p))

{- | The .emet the project uses (docs/adr/0162), in the order they are met:
those of @import of the sources, in the order of the files, then those of
[[filters]], [[book-filters]] (root ADR 0610) and the separators of
style.toml. A .emet of those items that is missing is G03002, one outside
the root G03003, at its value function (root ADR 0609, root ADR 0547); the
project checks those of @import as it checks the .gm.
-}
functionRoots :: Files -> Project -> Style -> IO ([Diagnostic], [FilePath])
functionRoots files project style = do
  let imported = [p | sf <- Map.elems (projectSources project), site <- sfImports sf, ".emet" `T.isSuffixOf` isPath site, Right p <- [normalizeRelative (T.unpack (isPath site))]]
      filtered = [(p, Left ("[[filters]]", site)) | FilterDecl (FilterFunction p) _ _ _ _ site <- manifestFilters (projectManifest project)] <> [(p, Left ("[[book-filters]]", site)) | BookFilterDecl p _ site _ <- manifestBookFilters (projectManifest project)] <> [(p, Right name) | (name, SeparatorFunction p _) <- Map.toList (stSeparators style)]
      -- at the value function of the item of [[filters]] or [[book-filters]] (root ADR 0609)
      at = fromMaybe (mkSpan (projectManifestFile project) 0 0)
  styleText <- maybe "" TE.decodeUtf8Lenient <$> readMaybeBytes files "style.toml"
  checked <- forM filtered $ \(p, separatorName) ->
    filesResolve files p >>= \case
      Left Missing ->
        pure
          ( Left
              ( case separatorName of
                  Right name -> diagnostic "G03002" Error (separatorSettingSite (styleFileId project) styleText name "function") ("区切りの function のファイルがありません: " <> T.pack p)
                  Left (items, site) -> diagnostic "G03002" Error (at site) (items <> " の function のファイルがありません: " <> T.pack p)
              )
          )
      Left e ->
        pure
          ( Left
              ( case separatorName of
                  Right name -> diagnostic "G03003" Error (separatorSettingSite (styleFileId project) styleText name "function") (T.pack (pathErrorMessage e <> ": " <> p))
                  Left (_, site) -> diagnostic "G03003" Error (at site) (T.pack (pathErrorMessage e <> ": " <> p))
              )
          )
      Right rel -> pure (Right rel)
  pure (lefts checked, nub (imported <> rights checked))

{- | The .emet a project uses (docs/adr/0162), those of @import and
[[filters]] and those they import, as far as they can be read; for golem
fmt without arguments.
-}
functionPaths :: FilePath -> Project -> IO [FilePath]
functionPaths root project = do
  let files = diskFiles root
  style <- maybe defaultStyle (fromRight defaultStyle . parseStyle (styleFileId project) . TE.decodeUtf8Lenient) <$> readMaybeBytes files "style.toml"
  (_, roots) <- functionRoots files project style
  if null roots
    then pure []
    else do
      lf <- loadFunctions files Map.empty (functionsFileBase project) (projectManifest project) roots
      pure (sort [siPath si | si <- Map.elems (lfSources lf)])

{- | The table of the functions for golem-eval (docs/adr/0162): the
namespaces of the program, or, after an error of the .emet, none, whose
calls are G02279 (root ADR 0461).
-}
functionTableOf :: Handlers -> Project -> [FilePath] -> LoadedFunctions -> FunctionTable
functionTableOf hs project roots lf =
  let filterFiles = Set.fromList (concat [fs | FilterDecl (FilterFunction _) _ fs _ _ _ <- manifestFilters (projectManifest project)])
   in case lfProgram lf of
        Just p -> FunctionTable (embedFunctionNamespaces hs p) False filterFiles
        Nothing
          | null roots -> noFunctions
          | otherwise -> FunctionTable Map.empty True filterFiles

{- | The filters of the .emet (docs/adr/0162), with the size of each .gm in
bytes for their limit of steps. None after an error of the .emet.
-}
functionFilterOf :: Handlers -> Project -> Maybe EmbedProgram -> FunctionFilter
functionFilterOf hs project program emet name site _path commands doc = do
  p <- program
  rel <- either (const Nothing) Just (normalizeRelative emet)
  f <- embedFilterOf hs p rel name
  let bytes = maybe 0 (lengthWord8 . sfText) (Map.lookup (docFile doc) (projectSources project))
  pure (f site bytes commands doc)

{- | G03141 (root ADR 0547) for a filter of [[filters]] its .emet does not have
(docs/adr/0162), and for a book filter of [[book-filters]] its .emet does
not have (root ADR 0610), at the value filter of the item (root ADR 0609).
A name of a filter of the other kind says where to write it.
-}
unknownFilters :: Project -> Maybe EmbedProgram -> [Diagnostic]
unknownFilters project = \case
  Nothing -> []
  Just p ->
    [ diagnostic "G03141" Error (at site) ("function の .emet にないフィルタです: " <> T.pack emet <> " の " <> name <> hint "。本のフィルタなので、[[book-filters]] に書きます" (embedBookFilterOf noHandlers p rel name))
    | FilterDecl (FilterFunction emet) name _ _ site _ <- manifestFilters (projectManifest project),
      Right rel <- [normalizeRelative emet],
      Nothing <- [embedFilterOf noHandlers p rel name]
    ]
      <> [ diagnostic "G03141" Error (at site) ("function の .emet にない本のフィルタです: " <> T.pack emet <> " の " <> name <> hint "。ファイルのフィルタなので、[[filters]] に書きます" (embedFilterOf noHandlers p rel name))
         | BookFilterDecl emet name _ site <- manifestBookFilters (projectManifest project),
           Right rel <- [normalizeRelative emet],
           Nothing <- [embedBookFilterOf noHandlers p rel name]
         ]
  where
    at = fromMaybe (mkSpan (projectManifestFile project) 0 0)
    hint text = maybe "" (const text)

{- | The first FileId of the .emet (docs/adr/0162): after the files of data
of the plugins, as many as their declarations name at most.
-}
functionsFileBase :: Project -> FileId
functionsFileBase project =
  let FileId base = dataFileBase project
   in FileId (base + sum [Map.size (pdData d) | d <- Map.elems (manifestPlugins (projectManifest project))])

{- | The first FileId of the files of data that the checks of the data of
the plugins point at (docs/adr/0120): the one after the assets read as
text.
-}
dataFileBase :: Project -> FileId
dataFileBase project = let FileId lock = lockFileId project in FileId (lock + 1 + length (assetTextPaths project))

{- | Files referenced by @figure, @table and @listing: text content for
tables and listings, presence for images, and why a path cannot be used
(golem-eval ADR 0003). A path any reference reads as text is read as
text, from @overlay@ when the editor has it open. Each file read as text
has a FileId, from the one after plugins.lock's, in the order of the paths
(golem-eval ADR 0004). A table file passes the reading stage of table
files ('readTableSource'); a listing is read as before. A table file
over 'tableMaxBytes' is not read for the table (docs/adr ADR 0043).
A file a command reads whose name a file overrides is not read (root ADR
0471); the FileId of each text file is that of every reference, so that
the overrides change no other FileId.
-}
loadAssets :: Files -> Map FilePath Text -> FunctionTable -> PluginHook -> Project -> IO LoadedAssets
loadAssets files overlay table hook project = do
  let refs = assetUsesWith (fileOverrides table hook) project
      FileId lock = lockFileId project
      fids = Map.fromList (zip (assetTextPaths project) (map FileId [lock + 1 ..]))
  loaded <- Map.traverseWithKey (load fids) refs
  pure
    LoadedAssets
      { laAssets = Map.map (\(a, _, _, _) -> a) loaded,
        laSources = Map.fromList [s | (_, Just s, _, _) <- Map.elems loaded],
        laDiagnostics = concat [ds | (_, _, ds, _) <- Map.elems loaded],
        laTableFiles = Set.fromList [rel | (_, _, _, Just rel) <- Map.elems loaded]
      }
  where
    load fids path uses = do
      r <- filesResolve files path
      case (r, Map.lookup path fids) of
        (Left e, _) -> pure (AssetInvalid e, Nothing, [], Nothing)
        (Right rel, Just fid) -> do
          let open = Map.lookup rel overlay <|> Map.lookup path overlay
              readBytes = maybe (filesRead files rel) (pure . TE.encodeUtf8) open
          -- the size of a table file is known before it is read (G02088, docs/adr ADR 0043)
          size <- maybe (filesSize files rel) (pure . toInteger . lengthWord8) open
          if Set.member UseTable uses && size > toInteger tableMaxBytes
            then do
              -- a listing of the same file still reads it, as before
              listed <- if Set.member UseListing uses then Just . TE.decodeUtf8Lenient <$> readBytes else pure Nothing
              pure (AssetTableTooLarge size listed, Nothing, [], Just rel)
            else do
              bytes <- readBytes
              let source = Just (fid, readInfo rel bytes)
                  lenient = TE.decodeUtf8Lenient bytes
              pure $
                if Set.member UseTable uses
                  then case readTableSource fid bytes of
                    Right t -> (AssetText fid t, source, [], Just rel)
                    Left ds -> (AssetTableUnreadable fid lenient, source, ds, Just rel)
                  else (AssetText fid lenient, source, [], Nothing)
        (Right _, Nothing) -> pure (AssetPresent, Nothing, [], Nothing)

-- | The paths a file refers to by @figure, @table and @listing, as written.
assetRefs :: A.File -> [(FilePath, AssetUse)]
assetRefs = assetRefsWith noOverrides

{- | 'assetRefs' of the commands that call the built-in @figure, @table
and @listing where they are written (root ADR 0471).
-}
assetRefsWith :: Overrides -> A.File -> [(FilePath, AssetUse)]
assetRefsWith overrides (A.File _ bs) = concatMap blk bs
  where
    blk (A.Located sp b) = case b of
      A.BlockCommand (A.Located _ name) args _ body -> [r | callsBuiltin overrides BlockSpace name (spanStart sp), r <- cmd name args] <> concatMap blk body
      A.Attributed cs t -> concatMap blk cs <> maybe [] blk t
      A.Fenced _ inner -> concatMap blk inner
      A.Quoted inner -> concatMap blk inner
      A.ProseFence inner -> concatMap blk inner
      A.BulletList items -> concatMap (concatMap blk) items
      A.OrderedList items -> concatMap (concatMap blk) items
      A.DefList gs -> concatMap (concatMap (concatMap blk) . A.dgDefs) gs
      _ -> []
    cmd name args =
      let pos = [t | A.Located _ (A.Positional v) <- args, Just t <- [txt v]]
          kw k = [t | A.Located _ (A.Keyword (A.Located _ k') v) <- args, k' == k, Just t <- [txt v]]
       in case name of
            "figure" -> [(T.unpack p, UseImage) | p <- take 1 pos <> kw "web"]
            "table" ->
              [ (T.unpack p, UseTable)
              | not (any isSrc args),
                [A.Located _ (A.Positional v)] <- [filter isPositional args],
                Just p <- [txt v]
              ]
            "listing" ->
              [ (T.unpack p, UseListing)
              | not (any isSrc args),
                [A.Located _ (A.Positional v)] <- [filter isPositional args],
                Just p <- [txt v]
              ]
            _ -> []
    isSrc (A.Located _ (A.Keyword (A.Located _ "src") _)) = True
    isSrc _ = False
    isPositional (A.Located _ (A.Positional _)) = True
    isPositional _ = False
    txt = \case
      A.Word t -> Just t
      A.StringLit t -> Just t
      _ -> Nothing

{- | CSL-JSON: G03026 and G03003 for the files of the bibliography that
cannot be read, G03108 for those with a character that cannot be written to
the output (docs/adr/0159), G03431 to G03434 of the markup (root ADR 0790),
the keys, and the records with all eligible CSL fields and their markup
(root ADR 0470). The diagnostics point at the path of the file in the value
bibliography of manifest.toml (root ADR 0609). A later item takes the place
of an earlier one of its id. The context is that of a source of the project
in which the keys can be cited.
-}
loadBibliographyRecords :: Files -> Project -> (Set.Set Text -> EvalContext) -> IO ([Diagnostic], Set.Set Text, Map Text (CslRecord Inline))
loadBibliographyRecords files project contextOf = do
  loaded <- forM (zip [0 ..] (manifestBibliography (projectManifest project))) $ \(i, p) -> do
    let site = bibliographySite i
        unreadable = diagnostic "G03026" Error site
    res <- filesResolve files p
    LoadedBibliography site p <$> case res of
      Left Missing -> pure (Left (unreadable ("参考文献のファイルがありません: " <> T.pack p)))
      Left e -> pure (Left (diagnostic "G03003" Error site (T.pack (pathErrorMessage e <> ": " <> p))))
      Right rel -> do
        r <- try (BL.fromStrict <$> filesRead files rel) :: IO (Either SomeException BL.ByteString)
        pure $ case decodeCslItems <$> r of
          Left _ -> Left (unreadable ("参考文献のファイルがありません: " <> T.pack p))
          Right (Left (CslNotJson err)) -> Left (diagnostic "G03160" Error site ("参考文献のファイルを JSON として読めません: " <> T.pack p <> "（" <> T.pack err <> "）"))
          Right (Left CslNotArray) -> Left (diagnostic "G03161" Error site ("参考文献のファイルは CSL-JSON の配列で書きます: " <> T.pack p))
          Right (Left (CslUnwritable c ptr more)) ->
            Left
              ( diagnostic "G03108" Error site $
                  "参考文献のファイルに出力に書けない文字（"
                    <> codePointText c
                    <> "）があります: "
                    <> T.pack p
                    <> "（"
                    <> ptr
                    <> "）"
                    <> (if more == 0 then "" else "、ほか " <> T.pack (show more) <> " 件")
              )
          Right (Right items) -> Right items
  let written = Set.fromList [ceId (recordEntry record) | file <- loaded, Right items <- [lbItems file], (_, record) <- items]
      context = contextOf written
      -- the place of the inlines is a point, which holds none of the text of manifest.toml
      point sp = mkSpan (spanFile sp) (spanStart sp) (spanStart sp)
      (diagnostics, records) = joinBibliography (readBibliographyMarkup (projectSyntax project) context . point) loaded
  pure (diagnostics, Map.keysSet records, records)
  where
    -- the element of the array bibliography, or its string (root ADR 0609)
    bibliographySite i =
      let at = manifestPathSpan (projectManifestFile project) (projectManifestText project)
       in fromMaybe (mkSpan (projectManifestFile project) 0 0) (at [ValueKey "bibliography", ValueIndex i] <|> at [ValueKey "bibliography"])
