{- | Loading a project: manifest, source files reachable from it, and the
import graph (golem-project ADR 0001).
-}
module Golem.Project
  ( Project (..),
    SourceFile (..),
    ProjectFailure (..),
    loadProject,
    loadProjectWith,
    loadProjectWithImportDeclaration,
    loadProjectSources,
    styleFileId,
    sourceInfoOf,
    projectBodyFrames,
    projectChapterSites,
    pathDiagnostic,
    module Golem.Project.Manifest,
    module Golem.Project.Imports,
  )
where

import Control.DeepSeq (NFData, rnf)
import Control.Exception (evaluate)
import Control.Monad (foldM)
import Data.Bifunctor (bimap, first)
import Data.Char (toLower)
import Data.Either (fromRight, lefts, rights)
import Data.IORef (IORef, modifyIORef', readIORef)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Parser (ParserOptions, noDelimiters, parseAstWith, parseWith)
import Golem.Parser.AST (File (..))
import Golem.Parser.CST (Node)
import Golem.Parser.Conflict (isTextConflict)
import Golem.Parser.Lower (concealedSource)
import Golem.Parser.Read (ReadFailure (..), checkText, readSourceFile, readTomlFile)
import Golem.Parser.SourceSettings (SourceSettings)
import Golem.Project.Files
import Golem.Project.Imports
import Golem.Project.Manifest
import Golem.Project.Paths
import Golem.Syntax
import Golem.Resident qualified as R

data SourceFile = SourceFile
  { sfPath :: !FilePath,
    sfText :: !Text,
    sfCst :: !Node,
    sfAst :: !File,
    sfImports :: ![ImportSite],
    sfSyntaxDiagnostics :: ![Diagnostic]
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

data Project = Project
  { projectRoot :: !FilePath,
    projectFiles :: !FileTable,
    projectManifestFile :: !FileId,
    projectManifestText :: !Text,
    projectManifest :: !Manifest,
    projectChapters :: ![(FileId, Maybe Text)], -- manifest order
    projectSources :: !(Map FileId SourceFile),
    projectImports :: !ImportGraph,
    -- | evaluation order
    projectOrder :: ![FileId],
    -- | how each source file is read (docs/adr ADR 0013)
    projectSourceSettings :: !(Map FileId SourceSettings),
    -- | the syntax of every source file (root ADR 0785)
    projectSyntax :: !ParserOptions
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | The body-frame of each chapter file that names one in the manifest
(root ADR 0530), by its file; of the last entry of a file written twice,
as its master page.
-}
projectBodyFrames :: Project -> Map FileId Text
projectBodyFrames p = Map.fromList [(fid, f) | ((fid, _), Just f) <- zip (projectChapters p) (chapterBodyFrames (manifestChapters (projectManifest p)))]

{- | The chapters of the manifest that write a body-frame (root ADR 0530):
the path of each as written, its master page and its body-frame, in the
order of the manifest.
-}
projectChapterSites :: Project -> [(Text, Maybe Text, Text)]
projectChapterSites p = [(T.pack path, master, f) | ((path, master, _), Just f) <- zip (chapterFiles chapters) (chapterBodyFrames chapters)]
  where
    chapters = manifestChapters (projectManifest p)

-- | The FileId of style.toml: the one after the files of the project.
styleFileId :: Project -> FileId
styleFileId p = FileId (length (fileTableEntries (projectFiles p)))

{- | Why a project could not be loaded (golem-project ADR 0006): the
diagnostics, and the files registered so far, where they point:
manifest.toml when it exists and the sources read.
-}
data ProjectFailure = ProjectFailure
  { pfDiagnostics :: ![Diagnostic],
    pfSources :: !(Map FileId SourceInfo)
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | A failure of the reading stage as a failure of the project: its
diagnostics, and the file that failed where they point (golem-parser ADR
0009).
-}
readFailure :: ReadFailure -> ProjectFailure
readFailure rf = ProjectFailure (rfDiagnostics rf) (rfSources rf)

loadProject :: FilePath -> IO (Either ProjectFailure Project)
loadProject root = loadProjectWith noDelimiters (diskFiles root) Map.empty root

{- | @opts@ is the syntax of the sources (root ADR 0785); @files@ reads the files of the project (docs/adr/0199); @overlay@
replaces file contents (used by the LSP for unsaved edits); @root@ is the
root of the project.
-}
loadProjectWith :: ParserOptions -> Files -> Map FilePath Text -> FilePath -> IO (Either ProjectFailure Project)
loadProjectWith opts files overlay root = fmap fst <$> loadProjectWithImportDeclaration (\_ _ _ -> pure (opts, ())) Right files overlay root

{- | Collect a positioned declaration through the bundled import entry point
before resolving it and adding its edge to the project graph. The syntax of
the sources is made from manifest.toml, its FileId and its text before any
source is read (root ADR 0785), with what else the caller read for it.
-}
loadProjectWithImportDeclaration :: (FileId -> Text -> Manifest -> IO (ParserOptions, a)) -> (ImportSite -> Either Diagnostic ImportSite) -> Files -> Map FilePath Text -> FilePath -> IO (Either ProjectFailure (Project, a))
loadProjectWithImportDeclaration syntaxOf declareImport files overlay root = do
  let (mfid, ft0) = registerFile "manifest.toml" emptyFileTable
  -- a manifest.toml outside the root through a link is read, as before
  exists <- (/= Left Missing) <$> filesResolve files "manifest.toml"
  if not exists
    then pure (Left (ProjectFailure [diagnostic "G03016" Error (mkSpan mfid 0 0) "manifest.toml がありません"] Map.empty))
    else do
      mbytes <- filesRead files "manifest.toml"
      let mtext = TE.decodeUtf8Lenient mbytes
          manifestInfo = Map.singleton mfid (SourceInfo "manifest.toml" (mkLineIndex mtext))
          failure ds infos = Left (ProjectFailure ds (Map.union manifestInfo infos))
      case first readFailure (readTomlFile mfid "manifest.toml" mbytes) >>= first (`ProjectFailure` Map.empty) . parseManifest mfid of
        Left f -> pure (failure (pfDiagnostics f) (pfSources f))
        Right manifest -> do
          (opts, read') <- syntaxOf mfid mtext manifest
          bimap (\f -> ProjectFailure (pfDiagnostics f) (Map.union manifestInfo (pfSources f))) (,read')
            <$> loadProjectSources opts declareImport files overlay root ft0 mfid mtext manifest

{- | Load a prepared set of source roots with the ordinary import checks.
The caller owns the root settings and need not read any manifest.
-}
loadProjectSources :: ParserOptions -> (ImportSite -> Either Diagnostic ImportSite) -> Files -> Map FilePath Text -> FilePath -> FileTable -> FileId -> Text -> Manifest -> IO (Either ProjectFailure Project)
loadProjectSources opts declareImport files overlay root ft0 rootFid settingsText manifest = do
  loaded <- loadSources opts declareImport files overlay rootFid settingsText ft0 manifest
  pure $ case loaded of
    Left (ds, infos) -> Left (ProjectFailure ds infos)
    Right (ft, chapters, sources, graph, settings) ->
      case findCycles graph of
        [] ->
          Right
            Project
              { projectRoot = root,
                projectFiles = ft,
                projectManifestFile = rootFid,
                projectManifestText = settingsText,
                projectManifest = manifest,
                projectChapters = chapters,
                projectSources = sources,
                projectImports = graph,
                projectOrder = topoOrder graph,
                projectSourceSettings = settings,
                projectSyntax = opts
              }
        cycles -> Left (ProjectFailure (map (cycleDiagnostic ft) cycles) (Map.map sourceInfoOf sources))

sourceInfoOf :: SourceFile -> SourceInfo
sourceInfoOf sf = SourceInfo (sfPath sf) (mkLineIndex (concealedSource (FileId 0) (sfCst sf) (sfText sf)))

cycleDiagnostic :: FileTable -> NonEmpty (FileId, ImportSite) -> Diagnostic
cycleDiagnostic ft path@((_, s0) :| _) =
  (diagnostic "G03005" Error (isSpan s0) ("import が循環しています: " <> T.intercalate " → " (map name edges <> take 1 (map name edges))))
    { diagRelated = [(isSpan s, "@import " <> isPath s) | (_, s) <- edges]
    }
  where
    edges = NE.toList path
    name (f, _) = maybe "?" T.pack (lookupPath f ft)

type Loaded = (FileTable, [(FileId, Maybe Text)], Map FileId SourceFile, ImportGraph, Map FileId SourceSettings)

-- | The diagnostics of a failed load and the sources read so far.
type LoadFailure = ([Diagnostic], Map FileId SourceInfo)

{- | The paths registered so far by their lower-case form: as written
(normalised) and as resolved (ADR 0006).
-}
data Seen = Seen !(Map String FilePath) !(Map String FilePath)

{- | A path that differs from a registered one only in case (G03004), as
the later path and the earlier one. The written paths come first, so that
every file system gives the same error; the resolved paths catch links
whose targets differ only in case (ADR 0006).
-}
caseCollision :: Seen -> FilePath -> FilePath -> Maybe (FilePath, FilePath)
caseCollision (Seen written resolved) w rel = case (clash written w, clash resolved rel) of
  (Just other, _) -> Just (w, other)
  (_, Just other) -> Just (rel, other)
  _ -> Nothing
  where
    clash m p = case Map.lookup (map toLower p) m of
      Just other | other /= p -> Just other
      _ -> Nothing

see :: FilePath -> FilePath -> Seen -> Seen
see w rel (Seen written resolved) = Seen (Map.insert (map toLower w) w written) (Map.insert (map toLower rel) rel resolved)

caseDiagnostic :: SrcSpan -> (FilePath, FilePath) -> Diagnostic
caseDiagnostic sp (later, earlier) = diagnostic "G03004" Error sp (T.pack ("大文字と小文字だけが異なるパスです: " <> later <> " と " <> earlier))

-- | A path as written, normalised; resolving it has already succeeded.
writtenPath :: FilePath -> FilePath
writtenPath p = fromRight p (normalizeRelative p)

loadSources :: ParserOptions -> (ImportSite -> Either Diagnostic ImportSite) -> Files -> Map FilePath Text -> FileId -> Text -> FileTable -> Manifest -> IO (Either LoadFailure Loaded)
loadSources opts declareImport files overlay mfid mtext ft0 manifest = do
  -- chapters first, in manifest order, each with where its path is written (root ADR 0609)
  r <- foldM addChapter (Right (ft0, [], Seen Map.empty Map.empty, Map.empty, Map.empty)) (zip3 (chapterFiles (manifestChapters manifest)) (chapterNumberings (manifestChapters manifest)) (chapterSites mfid mtext <> repeat manifestSpan))
  case r of
    Left ds -> pure (Left (ds, Map.empty))
    Right (ft1, chapters, seen, chapterSettings, _) -> do
      let queue = map fst chapters
      r2 <- crawl ft1 seen Map.empty Map.empty queue
      pure $ case r2 of
        Left e -> Left e
        Right (ft2, sources, edges) ->
          -- files reached only by @import take [source] (docs/adr ADR 0013)
          let settings = Map.union chapterSettings (Map.map (const baseSettings) sources)
           in Right (ft2, chapters, sources, ImportGraph edges, settings)
  where
    manifestSpan = mkSpan mfid 0 0
    baseSettings = manifestSource manifest
    addChapter acc ((p, master, edits), numbering, site) = case acc of
      Left ds -> pure (Left ds)
      Right (ft, chs, seen, settings, numberings) -> do
        res <- filesResolve files p
        pure $ case res of
          Left e -> Left [pathDiagnostic site p e]
          Right rel -> case caseCollision seen (writtenPath p) rel of
            Just c -> Left [caseDiagnostic site c]
            Nothing ->
              let (fid, ft') = registerFile rel ft
                  own = applyEdits edits baseSettings
               in case (Map.lookup fid settings, Map.lookup fid numberings) of
                    (Just earlier, _)
                      | earlier /= own ->
                          Left [diagnostic "G03139" Error site (T.pack ("同じファイルを [source] の設定を変えて章に二度並べています: " <> rel))]
                    -- the pages of a file are of one section: the two entries must agree (G03123, docs/adr/0260)
                    (_, Just earlier)
                      | not (sameNumbering earlier numbering) ->
                          let sites = map pnSpan (catMaybes [numbering, earlier])
                           in Left
                                [ (diagnostic "G03123" Error (fromMaybe manifestSpan (listToMaybe sites)) (T.pack ("同じファイルを page-numbering の設定を変えて章に二度並べています: " <> rel)))
                                    { diagRelated = [(sp, "もう一つの項目の page-numbering") | sp <- drop 1 sites]
                                    }
                                ]
                    _ -> Right (ft', chs <> [(fid, master)], see (writtenPath p) rel seen, Map.insert fid own settings, Map.insert fid numbering numberings)
    crawl ft _ sources edges [] = pure (Right (ft, sources, edges))
    crawl ft seen sources edges (fid : rest)
      | Map.member fid sources = crawl ft seen sources edges rest
      | otherwise = do
          let path = fromMaybe "" (lookupPath fid ft)
          -- an unsaved buffer is checked but not stopped (golem-parser ADR 0009)
          content <- case Map.lookup path overlay of
            Just t -> pure (Right (t, checkText fid t))
            Nothing -> do
              bytes <- filesRead files path
              let safeReadSources failure =
                    let text = TE.decodeUtf8Lenient bytes
                        (cst, _) = parseWith opts fid text
                        info = SourceInfo path (mkLineIndex (concealedSource fid cst text))
                     in failure {rfSources = Map.insert fid info (rfSources failure)}
              pure (fmap (,[]) (first safeReadSources (readSourceFile fid path bytes)))
          -- the sources read so far and this one, where the errors point (ADR 0006)
          let known = Map.map sourceInfoOf sources
          case content of
            Left rf -> pure (Left (rfDiagnostics rf, Map.union (rfSources rf) known))
            Right (txt, readDiags) -> do
              parsed <- parseKept opts fid txt
              -- the imports among the marks of a conflict are not chosen yet (root ADR 0853)
              let failed ds = pure (Left (if any isTextConflict synDiags0 then synDiags else ds, Map.insert fid (SourceInfo path (mkLineIndex (concealedSource fid cst txt))) known))
                  (ast, cst, synDiags0) = parsed
                  synDiags = readDiags <> synDiags0
                  sites = map (>>= declareImport) (importsOf ast)
                  bad = lefts sites
                  goods = rights sites
              if not (null bad)
                then failed bad
                else do
                  resolved <- traverse (\s -> fmap (s,) (filesResolve files (T.unpack (isPath s)))) goods
                  case [pathDiagnostic (isSpan s) (T.unpack (isPath s)) e | (s, Left e) <- resolved] of
                    errs@(_ : _) -> failed errs
                    [] -> do
                      -- a .emet is no source: its path is checked, and golem-emet reads it (docs/adr/0162)
                      let step acc (s, _) | isEmet s = acc
                          step (ftA, sn, es, acc) (s, Right rel) =
                            let w = writtenPath (T.unpack (isPath s))
                             in case caseCollision sn w rel of
                                  Just c -> (ftA, sn, es, acc <> [caseDiagnostic (isSpan s) c])
                                  Nothing ->
                                    let (tfid, ftB) = registerFile rel ftA
                                     in (ftB, see w rel sn, es <> [(tfid, s)], acc)
                          step acc (_, Left _) = acc
                          isEmet s = ".emet" `T.isSuffixOf` isPath s
                          (ft', seen', out, collisions) = foldl step (ft, seen, [], []) resolved
                      if not (null collisions)
                        then failed collisions
                        else
                          crawl
                            ft'
                            seen'
                            (Map.insert fid (SourceFile path txt cst ast goods synDiags) sources)
                            (Map.insert fid out edges)
                            (rest <> map fst out)

-- | The sources parsed by the build before, in a resident process (proof of concept).
parsedMemory :: IORef (Map FileId (ParserOptions, Text, (File, Node, [Diagnostic])))
parsedMemory = R.newMemory Map.empty
{-# NOINLINE parsedMemory #-}

-- | 'parseAstWith', taking what the build before made of the same text in the same place.
parseKept :: ParserOptions -> FileId -> Text -> IO (File, Node, [Diagnostic])
parseKept opts fid txt = do
  on <- R.keeps R.PartSheets
  if not on
    then pure (parseAstWith opts fid txt)
    else do
      before <- Map.lookup fid <$> readIORef parsedMemory
      case before of
        Just (opts', txt', made) | opts == opts', txt == txt' -> pure made
        _ -> do
          let made = parseAstWith opts fid txt
          evaluate (rnf made)
          modifyIORef' parsedMemory (Map.insert fid (opts, txt, made))
          pure made

-- | G03002 of a file that is not there, or G03003 of a path that cannot be used.
pathDiagnostic :: SrcSpan -> FilePath -> PathError -> Diagnostic
pathDiagnostic sp p e =
  diagnostic code Error sp (T.pack (pathErrorMessage e <> ": " <> p))
  where
    code = case e of
      Missing -> "G03002"
      _ -> "G03003"
