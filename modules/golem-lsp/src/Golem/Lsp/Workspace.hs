{- | The workspace of the language server (golem-lsp ADR 0001): the
project evaluated to S1 with unsaved edits taking precedence, files
outside the project parsed and evaluated to S0 only, and selective
re-evaluation.
-}
module Golem.Lsp.Workspace
  ( Workspace (..),
    Source (..),
    openWorkspace,
    openWorkspaceWith,
    reparsed,
    updateFile,
    closeFile,
    reloadWorkspace,
    selectPublication,
    rootWorkspace,
    chosenPath,
    sheetTexts,
    renameWorkspace,
    tablesToWatch,
    watchGlob,
    tableFilesChanged,
    sourceOf,
    sourceSyntax,
    emetText,
    emetSourceFiles,
    isEmet,
    lineIndexOf,
    settingsText,
    diagnosticsFor,
    diagnosticPath,
    publishable,
    Summary,
  )
where

import Control.Applicative ((<|>))
import Control.Exception (IOException, try)
import Data.ByteString qualified as BS
import Data.Either (fromRight)
import Data.Map.Lazy qualified as LazyMap
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Embed (EmbedDiagnostic (..), EmbedError (..), ideLint, isUserVirtualFile, relocateDiagnostic)
import Golem.Emet.Gm (EmbedProgram (..), embedDiagToGolem, lintProgram)
import Golem.Eval.File.Context (EvalResult (..), Usage (..), noOverrides)
import Golem.Eval.Settings (isSettingCommand)
import Golem.Eval.Value (Value)
import Golem.Evaluate (Evaluated (..), SheetRunner, assetRefs, builtinKeepStyles, evRecheckPdfSourceFor, evReevaluate, evaluateLooseWith, evaluateProjectBy, evaluateProjectWith, keepStyles, manifestSyntax, pdfStaticDiagnostics)
import Golem.Evaluate.Lint (lintEvaluated)
import Golem.Evaluate.Publication (LockUse (..), PublicationFailure (..), PublicationInputs (..), loadPublication, ownInputs)
import Golem.Lint
import Golem.Lsp.FileRename qualified as Rename
import Golem.Parser (ParserOptions, noDelimiters, parseAstWith)
import Golem.Parser.AST qualified as A
import Golem.Parser.CST (Node)
import Golem.Parser.Read (checkText)
import Golem.Parser.SourceSettings
import Golem.Project
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Style.Fonts (fontLicenseKeyDiagnostics)
import Golem.Project.Style.Local (withLocalStyles)
import Golem.Project.Style.Types (defaultStyle)
import Golem.Syntax
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (makeRelative, takeExtension, (</>))

-- | One source file as the features see it.
data Source = Source
  { srcPath :: !FilePath,
    srcFile :: !FileId,
    srcText :: !Text,
    srcCst :: !Node,
    srcAst :: !A.File,
    srcResult :: !(Maybe EvalResult),
    srcInProject :: !Bool
  }

-- The index is shared after its first use. Asset indexes come from evaluation.
data FileLines = SourceLines !Text LineIndex | AssetLines !LineIndex

data Workspace = Workspace
  { wsRoot :: !FilePath,
    wsOverlay :: !(Map FilePath Text),
    wsSettings :: !(Map FilePath Text),
    wsEvaluated :: !(Maybe Evaluated),
    {- | the syntax that the plugins of the project declare, also when the
    project does not load; Nothing when the plugins cannot be read, and then
    the sources are read without a delimiter (root ADR 0785)
    -} wsDeclaredSyntax :: !(Maybe ParserOptions),
    -- | errors that stop the project from loading (bad manifest, import cycle…)
    wsProjectErrors :: ![Diagnostic],
    -- | the files those errors point at (golem-project ADR 0006)
    wsProjectSources :: !(Map FileId SourceInfo),
    -- | open files the manifest does not reach
    wsLoose :: !(Map FilePath Source),
    -- | how many times the whole project was evaluated
    wsFullEvaluations :: !Int,
    -- | every .gm file under the root, for @import completion
    wsSourceFiles :: ![FilePath],
    -- | position conversion (ADR 0002) for the files the client asks about
    wsLines :: !(Map FilePath FileLines),
    -- | the table files the client has been asked to watch (golem-eval ADR 0004)
    wsWatchedTables :: !(Set.Set FilePath),
    -- | the functions of .emet as the last evaluation that checked them had them (docs/adr/0170)
    wsLastFunctions :: !(Maybe EmbedProgram),
    -- | diagnostics of standalone .emet files outside the project (root ADR 0754)
    wsLooseEmetDiags :: !(Map FilePath [Diagnostic]),
    {- | the findings of the lint in the .emet of the project (docs/adr/0162),
    with the files and the texts that they are of
    -} wsEmetLint :: !(Maybe ((Map FilePath FileId, Map FilePath Text), [Diagnostic])),
    -- | the publication file that golem/setPublication chose, from the root (root ADR 0848)
    wsPublication :: !(Maybe FilePath),
    -- | the files that the publication reads as manifest.toml and as style.toml, by those names and the other way
    wsChosen :: !(Map FilePath FilePath),
    -- | the files that the last evaluation read, without the unsaved texts: with a publication its manifest.toml and style.toml
    wsFiles :: !Files,
    -- | the places of the diagnostics in the files that the publication chose
    wsSites :: (Map FileId SourceInfo, [Diagnostic]) -> (Map FileId SourceInfo, [Diagnostic]),
    -- | what runs S0 of the whole project: asked when an evaluation starts to read it, and then given the project as it is read (root ADR 0872)
    wsRunner :: !(Maybe (IO (Workspace -> SheetRunner)))
  }

{- | What other files depend on: imports, exported variables, headings and
labels.
-}
type Summary = ([Text], Map Text Value, Text)

summaryOf :: A.File -> Maybe EvalResult -> Summary
summaryOf ast res =
  ( [p | Right s <- importsOf ast, let p = isPath s],
    maybe Map.empty erExports res,
    eraseSpans (T.pack (show (structure ast)))
  )
  where
    structure (A.File _ bs) = concatMap blk bs
    blk (A.Located _ b) = case b of
      A.Heading l is -> [show (l, is)]
      -- the file settings change that file alone (docs/adr ADR 0014)
      A.Attributed cs t -> [show c | x@(A.Located _ c) <- cs, not (isSettingCommand x)] <> maybe [] blk t
      A.Fenced _ fbs -> concatMap blk fbs
      A.Quoted fbs -> concatMap blk fbs
      A.ProseFence fbs -> concatMap blk fbs
      A.BlockCommand _ _ _ body -> concatMap blk body
      A.BulletList items -> concatMap (concatMap blk) items
      A.OrderedList items -> concatMap (concatMap blk) items
      A.DefList gs -> concatMap (concatMap (concatMap blk) . A.dgDefs) gs
      _ -> []
    eraseSpans t = case T.breakOn "SrcSpan {" t of
      (pre, rest)
        | T.null rest -> pre
        | otherwise -> pre <> eraseSpans (T.drop 1 (T.dropWhile (/= '}') rest))

openWorkspace :: FilePath -> IO Workspace
openWorkspace = opened Nothing

-- | The same, with every evaluation of the whole project run by the function given (root ADR 0872).
openWorkspaceWith :: IO (Workspace -> SheetRunner) -> FilePath -> IO Workspace
openWorkspaceWith = opened . Just

opened :: Maybe (IO (Workspace -> SheetRunner)) -> FilePath -> IO Workspace
opened runner root = do
  files <- listSources root
  fullEvaluate (Workspace root Map.empty Map.empty Nothing (Just noDelimiters) [] Map.empty Map.empty 0 files Map.empty Set.empty Nothing Map.empty Nothing Nothing Map.empty (diskFiles root) id runner)

listSources :: FilePath -> IO [FilePath]
listSources root = map (makeRelative root) <$> go root
  where
    go dir = do
      entries <- listDirectory dir
      concat
        <$> mapM
          ( \e -> do
              let p = dir </> e
              isDir <- doesDirectoryExist p
              if isDir
                then if e `elem` ["build", "dist-newstyle", ".git"] then pure [] else go p
                else pure [p | any (`T.isSuffixOf` T.pack e) [".gm", ".emet"]]
          )
          entries

fullEvaluate :: Workspace -> IO Workspace
fullEvaluate ws0 = do
  let disk = diskFiles (wsRoot ws0)
      publicationPath p = wsRoot ws0 </> p
  begun <- sequence (wsRunner ws0)
  selected <- traverse (loadPublication WithoutLock disk (wsRoot ws0) . publicationPath) (wsPublication ws0)
  let inputs = maybe ownInputs (fromRight ownInputs) selected
      files = publicationFiles inputs disk
      ws = (placedAs (publicationChosen inputs) ws0) {wsFiles = files, wsSites = publicationSites inputs}
      readSetting path = do
        resolved <- filesResolve disk (chosenPath ws path)
        case resolved of
          Left _ -> pure Nothing
          Right p -> do
            readResult <- try (filesRead disk p) :: IO (Either IOException BS.ByteString)
            pure (fmap (path,) (either (const Nothing) (either (const Nothing) Just . TE.decodeUtf8') readResult))
  settings <- Map.fromList . catMaybes <$> mapM readSetting ["style.toml", "manifest.toml"]
  r <- case selected of
    Just (Left failed) -> pure (Left (ProjectFailure (failureDiagnostics failed) (Map.map (\si -> si {siPath = makeRelative (wsRoot ws) (siPath si)}) (failureSources failed))))
    _ -> maybe evaluateProjectWith (evaluateProjectBy . ($ ws)) begun files (wsOverlay ws) Dev (wsRoot ws)
  declared <- case r of
    Right e -> pure (evDeclaredSyntax e)
    Left _ -> either (const Nothing) Just <$> manifestSyntax files (wsRoot ws)
  let ws' = ws {wsFullEvaluations = wsFullEvaluations ws + 1, wsSettings = settings, wsDeclaredSyntax = declared}
      ws'' = rememberFunctions . rebuildLines $ case r of
        Left f -> refreshLoose ws' {wsEvaluated = Nothing, wsProjectErrors = snd (wsSites ws (pfSources f, pfDiagnostics f)), wsProjectSources = pfSources f}
        Right e -> refreshLoose ws' {wsEvaluated = Just e, wsProjectErrors = [], wsProjectSources = Map.empty}
  refreshLooseEmet =<< refreshEmetLint ws''

{- | Run the lint of the .emet of the project (docs/adr/0162), unless they are
as they were.
-}
refreshEmetLint :: Workspace -> IO Workspace
refreshEmetLint ws = case wsEvaluated ws >>= evFunctions of
  Nothing -> pure ws {wsEmetLint = Nothing}
  Just prog
    | (fst <$> wsEmetLint ws) == Just key -> pure ws
    | otherwise -> do
        ds <- lintProgram prog
        pure ws {wsEmetLint = Just (key, ds)}
    where
      key = (Map.map fst (epFileIds prog), epSources prog)

{- | The project read by a publication file, from the root, or by its own
manifest.toml and style.toml again (root ADR 0848).
-}
selectPublication :: Maybe FilePath -> Workspace -> IO Workspace
selectPublication publication ws = fullEvaluate ws {wsPublication = publication}

{- | The project by its own manifest.toml and style.toml, with the unsaved
texts, when a publication reads others: the other book that a new name has to
reach (root ADR 0848).
-}
rootWorkspace :: Workspace -> IO (Maybe Workspace)
rootWorkspace ws
  | Map.null (wsChosen ws) = pure Nothing
  | otherwise = Just <$> selectPublication Nothing ws {wsRunner = Nothing}

{- | The file of a path of the workspace and the path of a file: a file read
as manifest.toml or style.toml changes places with it, and every other path
is itself. A workspace names its settings manifest.toml and style.toml
whichever files they are (root ADR 0848).
-}
chosenPath :: Workspace -> FilePath -> FilePath
chosenPath ws path = Map.findWithDefault path path (wsChosen ws)

-- | The unsaved texts for a sheet: the settings that a publication resolved are not the texts of its files (root ADR 0848).
sheetTexts :: Workspace -> Map FilePath Text
sheetTexts ws
  | isJust (wsPublication ws) = Map.withoutKeys (wsOverlay ws) (Set.fromList ["manifest.toml", "style.toml"])
  | otherwise = wsOverlay ws

-- | The workspace with other files read as its settings; the unsaved texts stay with their files.
placedAs :: Map FilePath FilePath -> Workspace -> Workspace
placedAs chosen ws = placed {wsOverlay = Map.mapKeys (chosenPath placed . chosenPath ws) (wsOverlay ws)}
  where
    placed = ws {wsChosen = Map.union chosen (Map.fromList [(file, name) | (name, file) <- Map.toList chosen])}

{- | The project evaluated again, after a table file it reads changed on
disk (golem-eval ADR 0004).
-}
reloadWorkspace :: Workspace -> IO Workspace
reloadWorkspace = fullEvaluate

{- | Rebuild after a client has renamed files on disk. The old VFS paths are
discarded; the client opens the moved documents at their new URIs.
-}
renameWorkspace :: Workspace -> [(FilePath, FilePath)] -> IO Workspace
renameWorkspace ws operations = do
  files <- listSources (wsRoot ws)
  let moved path = either (const False) (/= path) (Rename.renamePath operations path)
      overlay = Map.filterWithKey (\path _ -> not (moved path)) (wsOverlay ws)
  fullEvaluate ws {wsOverlay = overlay, wsSourceFiles = files}

{- | Keeps the functions of .emet of the last evaluation that checked them
(docs/adr/0170): renaming finds the names with them while a file does not
check.
-}
rememberFunctions :: Workspace -> Workspace
rememberFunctions ws = ws {wsLastFunctions = (wsEvaluated ws >>= evFunctions) <|> wsLastFunctions ws}

-- | Line indexes of the project's sources, of every edited file, and of the files read for @table and @listing.
rebuildLines :: Workspace -> Workspace
rebuildLines ws =
  let projectTexts = case wsEvaluated ws of
        Just e -> Map.fromList [(sfPath sf, sfText sf) | sf <- Map.elems (projectSources (evProject e))]
        Nothing -> Map.empty
      sourceLines = Map.mapWithKey (sourceLinesOf ws) (Map.unions [wsOverlay ws, projectTexts, wsSettings ws])
      assetLines = Map.fromList [(siPath si, AssetLines (siLines si)) | si <- Map.elems (assetSources ws)]
   in ws {wsLines = Map.union sourceLines assetLines}

sourceLinesOf :: Workspace -> FilePath -> Text -> FileLines
sourceLinesOf ws path txt = case Map.lookup path (wsLines ws) of
  Just entry@(SourceLines previous _) | previous == txt -> entry
  _ -> SourceLines txt (mkLineIndex txt)

-- | The files the last evaluation read for @table and @listing (golem-eval ADR 0004).
assetSources :: Workspace -> Map FileId SourceInfo
assetSources = maybe Map.empty evAssetSources . wsEvaluated

assetPaths :: Workspace -> Set.Set FilePath
assetPaths = Set.fromList . map siPath . Map.elems . assetSources

-- | The files that the project reads from the disk even if they are open.
settingsFiles :: [FilePath]
settingsFiles = ["manifest.toml", "plugins.lock", "style.toml"]

{- | The client watches the table files from the last evaluation (golem-eval
ADR 0004) and the settings of the project even if loading failed. The sources
read manifest variables (root ADR 0185) and PDF checks also depend on the style
(root ADR 0516), and plugins.lock names the plugins that declare the syntax
(root ADR 0785). A publication and the files it chose are watched too (root
ADR 0848).
-}
tablesToWatch :: Workspace -> Set.Set FilePath
tablesToWatch ws =
  Set.map (chosenPath ws) (Set.fromList settingsFiles <> maybe Set.empty evTableFiles (wsEvaluated ws))
    <> maybe Set.empty Set.singleton (wsPublication ws)

{- | The glob that watches one table file (docs/adr ADR 0042): each
metacharacter of the glob of LSP ('*', '?', '[', ']', '{', '}') in the
path becomes a bracket expression of that one character, so that the glob
matches the file of that name and no other.
-}
watchGlob :: FilePath -> Text
watchGlob = T.pack . concatMap escape
  where
    escape c
      | c `elem` ("*?[]{}" :: String) = ['[', c, ']']
      | otherwise = [c]

{- | Whether a notification of changed files asks for evaluating the project
again: one of them is a watched table file that the editor does not have
open, since the editor's text of an open file comes first (golem-eval ADR
0004). The project reads its settings from the disk even if they are open
(root ADRs 0185 and 0516).
-}
tableFilesChanged :: Workspace -> [FilePath] -> Bool
tableFilesChanged ws = any (\p -> Set.member p (wsWatchedTables ws) && (chosenPath ws p `elem` settingsFiles || Just p == wsPublication ws || Map.notMember (chosenPath ws p) (wsOverlay ws)))

-- | The line index of a file; an unknown file has the index of empty text.
lineIndexOf :: Workspace -> FilePath -> LineIndex
lineIndexOf ws path
  | path == "style.toml" || path == "manifest.toml",
    Just text <- settingsText ws path =
      indexOf (sourceLinesOf ws path text)
  | otherwise = maybe (mkLineIndex "") indexOf (Map.lookup path (wsLines ws))
  where
    indexOf (SourceLines _ index) = index
    indexOf (AssetLines index) = index

-- | The editor's text takes precedence over the file read from disk.
settingsText :: Workspace -> FilePath -> Maybe Text
settingsText ws path = Map.lookup path (wsOverlay ws) <|> Map.lookup path (wsSettings ws)

projectPaths :: Workspace -> Set.Set FilePath
projectPaths ws = case wsEvaluated ws of
  Just e -> Set.fromList (map sfPath (Map.elems (projectSources (evProject e))))
  Nothing -> Set.empty

{- | Open .gm files outside the project: syntax and S0 only. An open file of
another extension (style.toml, manifest.toml and so on) is not a source:
it keeps its text and its line index, and nothing else (docs/adr ADR 0169).
-}
refreshLoose :: Workspace -> Workspace
refreshLoose ws =
  ws {wsLoose = Map.fromList [(p, loose (sourceSyntax ws) p t) | (p, t) <- Map.toList (wsOverlay ws), takeExtension p == ".gm", not (p `Set.member` projectPaths ws), not (p `Set.member` assetPaths ws)]}

{- | Open .emet files that the project did not load (root ADR 0754). The
project loaded a file even if the functions do not check: an error in one of
them takes none of them out of the project.
-}
standaloneEmetPaths :: Workspace -> Map FilePath Text
standaloneEmetPaths ws =
  let inProject = Set.fromList (maybe [] (map siPath . Map.elems . evFunctionSources) (wsEvaluated ws))
   in Map.filterWithKey (\p _ -> isEmet p && not (p `Set.member` inProject)) (wsOverlay ws)

{- | Suppress the missing-manifest error when only standalone .emet files are
open and G03016 is the only project error (root ADR 0754).
-}
suppressMissingManifest :: Workspace -> Bool
suppressMissingManifest ws =
  let codes = [c | d <- wsProjectErrors ws, let DiagnosticCode c = diagCode d]
   in not (null codes)
        && all (== "G03016") codes
        && not (Map.null (wsOverlay ws))
        && all isEmet (Map.keys (wsOverlay ws))

-- | Run ideLint independently on each standalone .emet file (root ADR 0754).
refreshLooseEmet :: Workspace -> IO Workspace
refreshLooseEmet ws = do
  entries <- traverse (uncurry lintOne) (Map.toList (standaloneEmetPaths ws))
  pure ws {wsLooseEmetDiags = Map.fromList entries}
  where
    lintOne p t = do
      let fileIdx = Map.singleton p (FileId 0, mkLineIndex t)
          toDiags = sortDiagnostics . map (embedDiagToGolem fileIdx p)
      res <- ideLint (Map.singleton p t)
      pure . (p,) $ case res of
        Right eds -> toDiags eds
        Left (EmbedCallFailed _ eds)
          | not (null eds) ->
              toDiags [relocateDiagnostic t d | d <- eds, isUserVirtualFile (T.unpack (edFile d))]
        Left _ -> []

-- | The syntax of the sources under the root (root ADR 0785).
sourceSyntax :: Workspace -> ParserOptions
sourceSyntax = fromMaybe noDelimiters . wsDeclaredSyntax

loose :: ParserOptions -> FilePath -> Text -> Source
loose opts path text =
  let fid = FileId 0
      (ast, cst, _) = parseAstWith opts fid text
   in Source path fid text cst ast (Just (evaluateLooseWith opts path text)) False

{- | An edit. The edited file alone is evaluated again; the project is
evaluated again only when its summary changed.
-}
updateFile :: Workspace -> FilePath -> Text -> IO Workspace
updateFile ws0 path text = do
  let ws =
        ws0
          { wsOverlay = Map.insert path text (wsOverlay ws0),
            wsLines = Map.insert path (sourceLinesOf ws0 path text) (wsLines ws0)
          }
  case wsEvaluated ws of
    Just e
      | Just (fid, old) <- findSource e path ->
          let sf = reparsed (evProject e) fid old text
              (ast, synDiags) = (sfAst sf, sfSyntaxDiagnostics sf)
              res = evReevaluate e fid sf
              oldRes = Map.lookup fid (evResults e)
              unchanged =
                not (hasErrors synDiags)
                  && not (hasErrors (sfSyntaxDiagnostics old))
                  && summaryOf ast (Just res) == summaryOf (sfAst old) oldRes
                  -- the files it reads are read again (golem-eval ADR 0004)
                  && assetRefs ast == assetRefs (sfAst old)
           in if unchanged
                then pure (rememberFunctions ws {wsEvaluated = Just (replaceFile e fid sf res)})
                else fullEvaluate ws
    -- a file read for @table or @listing, open in the editor (golem-eval ADR 0004)
    Just _ | path `Set.member` assetPaths ws -> fullEvaluate ws
    -- a standalone .emet outside the project (root ADR 0754)
    Just _ | path `Map.member` standaloneEmetPaths ws -> refreshLooseEmet ws
    Just _ -> pure (refreshLoose ws)
    Nothing -> fullEvaluate ws

-- | A source of a project with another text, whose imports are the same.
reparsed :: Project -> FileId -> SourceFile -> Text -> SourceFile
reparsed project fid sf text =
  let (ast, cst, diags) = parseAstWith (projectSyntax project) fid text
   in sf {sfText = text, sfCst = cst, sfAst = ast, sfSyntaxDiagnostics = checkText fid text <> diags}

closeFile :: Workspace -> FilePath -> IO Workspace
closeFile ws path = fullEvaluate ws {wsOverlay = Map.delete path (wsOverlay ws)}

findSource :: Evaluated -> FilePath -> Maybe (FileId, SourceFile)
findSource e path = case [(fid, sf) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path] of
  (x : _) -> Just x
  [] -> Nothing

{- | Replaces one file's parse and S0 result, and assembles S1 again from
the S0 results of every file (golem-lsp ADR 0004). The S0 and syntax
diagnostics of that file and every S1 diagnostic are replaced.
-}
replaceFile :: Evaluated -> FileId -> SourceFile -> EvalResult -> Evaluated
replaceFile e fid sf res =
  let p = evProject e
      oldS0 = maybe [] erDiagnostics (Map.lookup fid (evResults e))
      oldSyn = maybe [] sfSyntaxDiagnostics (Map.lookup fid (projectSources p))
      results = Map.insert fid res (evResults e)
      updated = p {projectSources = Map.insert fid sf (projectSources p)}
      !checkPdf = evRecheckPdfSourceFor e fid
      (book, s1) = evAssembleWith e updated results
      kept =
        [ d
        | d <- evDiagnostics e,
          not (spanFile (diagSpan d) == fid && (d `elem` oldS0 || d `elem` oldSyn)),
          d `notElem` evS1Diagnostics e
        ]
   in e
        { evProject = updated,
          evResults = results,
          evBook = book,
          evS1Diagnostics = s1,
          evPdfStaticByFile = LazyMap.insert fid (checkPdf sf) (evPdfStaticByFile e),
          evDiagnostics = sortDiagnostics (kept <> sfSyntaxDiagnostics sf <> erDiagnostics res <> s1)
        }

-- | Whether a path is of a .emet (docs/adr/0162).
isEmet :: FilePath -> Bool
isEmet = (== ".emet") . takeExtension

{- | The text of a .emet the project uses (docs/adr/0162): the editor's,
or the one the last evaluation read.
-}
emetText :: Workspace -> FilePath -> Maybe Text
emetText ws path
  | not (isEmet path) = Nothing
  | otherwise = Map.lookup path (wsOverlay ws) <|> (wsEvaluated ws >>= evFunctions >>= Map.lookup path . epSources)

-- | Emet modules reached by the project, including their imports.
emetSourceFiles :: Workspace -> [FilePath]
emetSourceFiles ws =
  maybe [] (Map.keys . epFileIds) (wsEvaluated ws >>= evFunctions)

sourceOf :: Workspace -> FilePath -> Maybe Source
sourceOf ws path = case wsEvaluated ws >>= \e -> fmap (e,) (findSource e path) of
  Just (e, (fid, sf)) -> Just (Source path fid (sfText sf) (sfCst sf) (sfAst sf) (Map.lookup fid (evResults e)) True)
  Nothing -> Map.lookup path (wsLoose ws)

{- | The diagnostics published: none of the notices of silence-notices
(golem-syntax ADR 0002) and none of the infos of silence-info (docs/adr
0104). The other infos are published, as Hint.
-}
publishable :: Set.Set DiagnosticCode -> Set.Set DiagnosticCode -> [Diagnostic] -> [Diagnostic]
publishable notices infos = silenceInfo infos . silenceNotices (Just notices)

{- | The path of the file of a FileId the diagnostics point at, as
'diagnosticsFor' files them: a source, a file of @table or @listing, a
.emet, style.toml; Nothing for one it does not know.
-}
diagnosticPath :: Workspace -> FileId -> Maybe FilePath
diagnosticPath ws fid = case wsEvaluated ws of
  Nothing -> siPath <$> Map.lookup fid (wsProjectSources ws)
  Just e -> lookupPath fid (projectFiles (evProject e)) <|> (siPath <$> Map.lookup fid (evAssetSources e)) <|> (if fid == evStyleFile e then Just "style.toml" else Nothing)

-- | Diagnostics of every known file, with lint in the dev profile.
diagnosticsFor :: Workspace -> Map FilePath [Diagnostic]
diagnosticsFor ws =
  Map.unionWith (<>) (Map.unionWith (<>) projectDiags looseDiags) (wsLooseEmetDiags ws)
  where
    -- the styles a loose file defines count for its G05001 (docs/adr ADR 0014)
    looseKeep s = maybe builtinKeepStyles (keepStyles . withLocalStyles defaultStyle . erStyles) (srcResult s)
    -- and its @manifest (docs/adr ADR 0013, 0014)
    looseDiags = Map.map (\s -> sortDiagnostics (maybe [] erDiagnostics (srcResult s) <> latinJoinedByNewline (maybe defaultSourceSettings erSource (srcResult s)) (looseKeep s) (maybe noOverrides (usageOverrides . erUsage) (srcResult s)) (srcFile s) (srcCst s))) (wsLoose ws)
    projectDiags = case wsEvaluated ws of
      -- on the file each error points at; manifest.toml when it points at none (golem-project ADR 0006)
      -- suppressed when only standalone .emet files are open and only G03016 was raised (root ADR 0754)
      Nothing
        | suppressMissingManifest ws -> Map.empty
        | otherwise ->
            let sources = wsProjectSources ws
                pathOf d = maybe "manifest.toml" siPath (Map.lookup (spanFile (diagSpan d)) sources)
                byFile = Map.fromListWith (flip (<>)) [(pathOf d, [d]) | d <- wsProjectErrors ws]
                empties = Map.fromList (("manifest.toml", []) : [(siPath si, []) | si <- Map.elems sources])
             in Map.union byFile empties
      Just e ->
        let p = evProject e
            ft = projectFiles p
            lintDiags = lintEvaluated e
            m = projectManifest p
            -- G03282 on style.toml, without looking at the font files (root ADR 0433)
            -- whether the manifest declares an HTML or EPUB that embeds the fonts (root ADR 0448)
            declared = manifestTargets m
            licenseDiags = if embedsFonts declared (tgHtml declared) (isJust (tgEpub declared)) then fontLicenseKeyDiagnostics (evStyleFile e) (evStyle e) (const True) else []
            pdfDiags =
              [d | isJust (tgPdf declared) || isJust (tgPdfScreen declared), d <- pdfStaticDiagnostics e]
                <> [d | isJust (tgPdf declared), d <- evPdfaIntentDiagnostics e]
            all' = publishable (manifestSilencedNotices m) (manifestSilencedInfo m) (map (plainRanges . adjustForProfile Dev) (sited (evDiagnostics e <> lintDiags <> maybe [] snd (wsEmetLint ws) <> licenseDiags <> pdfDiags)))
            sited ds = snd (wsSites ws (Map.singleton (evStyleFile e) (SourceInfo "style.toml" (mkLineIndex "")), ds))
            -- a file read for @table or @listing is where its diagnostics point too (golem-eval ADR 0004)
            pathOf fid = lookupPath fid ft <|> (siPath <$> Map.lookup fid (evAssetSources e)) <|> (if fid == evStyleFile e then Just "style.toml" else Nothing)
            byFile = Map.fromListWith (flip (<>)) [(fromMaybe "manifest.toml" (pathOf (spanFile (diagSpan d))), [d]) | d <- all']
            empties = Map.fromList ([(sfPath sf, []) | sf <- Map.elems (projectSources p)] <> [(t, []) | t <- Set.toList (evTableFiles e)])
         in Map.map sortDiagnostics (Map.union byFile empties)
