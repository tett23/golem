module Golem.Lsp.FileMove (MoveVersion (..), moveVersionNumber, fileMoveRegistration, planFileMove, planFileMoveVersion, planMovedReferences) where

import Control.Applicative ((<|>))
import Control.Exception (IOException, try)
import Control.Monad (foldM, forM, forM_, unless, when)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.Aeson.Types qualified as J
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.Char (isControl, toLower)
import Data.Either (fromRight)
import Data.Int (Int32)
import Data.List (find, findIndex, isPrefixOf, isSuffixOf, nub, sort, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Path (importTarget)
import Golem.Evaluate (manifestSyntax)
import Golem.Lsp.Features qualified as F
import Golem.Lsp.FileMove.Chapters (ByteEdit, ChapterTransfer (..), Placement (..), partitionChapters, partitionOutgoing, partitionTransfers, rebuildChapters)
import Golem.Lsp.FileRename qualified as R
import Golem.Lsp.MarkdownMove (markdownEdits, relativeTarget)
import Golem.Parser (ParserOptions, noDelimiters)
import Golem.Project.Files (diskFiles)
import Golem.Project.Paths (normalizeRelative)
import Golem.Syntax qualified as S
import Language.LSP.Protocol.Types qualified as L
import System.Directory (canonicalizePath, doesDirectoryExist, doesFileExist, listDirectory, pathIsSymbolicLink)
import System.FilePath (isAbsolute, makeRelative, normalise, splitDirectories, takeDirectory, takeExtension, (</>))
import System.IO (IOMode (ReadMode), withBinaryFile)

data Project = Project !FilePath !(Maybe FilePath)
  deriving stock (Eq, Ord)

data Sheet = Sheet !FilePath !(Maybe Text)
  deriving stock (Eq, Ord)

data Document = Document
  { docPath :: !FilePath,
    docText :: !Text,
    docVersion :: !(Maybe Int32)
  }

data MoveVersion = MoveV1 | MoveV2
  deriving stock (Eq)

moveVersionNumber :: MoveVersion -> Int
moveVersionNumber MoveV1 = 1
moveVersionNumber MoveV2 = 2

data Request = Request
  { moveVersion :: !MoveVersion,
    workspace :: !FilePath,
    -- | Independent moves: source and destination of each pair.
    moves :: ![(FilePath, FilePath)],
    projects :: ![Project],
    wikiSheets :: ![Sheet],
    documents :: ![Document]
  }

data EntryKind = File | Directory | Symlink
  deriving stock (Eq)

type DirectoryIndex = Map.Map FilePath [(FilePath, EntryKind)]

data Issue = Issue !FilePath !(Maybe L.Range) !(Maybe FilePath) !String

type Result = Either Issue

fileMoveRegistration :: J.Value -> Maybe (MoveVersion, FilePath)
fileMoveRegistration (J.Object params) = do
  J.Object opts <- KM.lookup "initializationOptions" params
  J.Object golem <- KM.lookup "golem" opts
  J.Object settings <- KM.lookup "fileMove" golem
  version <- case KM.lookup "version" settings of
    Just (J.Number 1) -> Just MoveV1
    Just (J.Number 2) -> Just MoveV2
    _ -> Nothing
  J.String uri <- KM.lookup "workspaceUri" settings
  (version,) <$> either (const Nothing) Just (fileUri uri)
fileMoveRegistration _ = Nothing

fileUri :: Text -> Either String FilePath
fileUri text = case L.uriToFilePath (L.Uri text) of
  Just p | "file:///" `T.isPrefixOf` text, isAbsolute p, '\0' `notElem` p, normalise p == p -> Right p
  _ -> Left "expected a normalized local file URI"

parseUri :: Text -> J.Parser FilePath
parseUri = either fail pure . fileUri

nullable :: (a -> J.Parser b) -> Maybe a -> J.Parser (Maybe b)
nullable = traverse

parseProject :: J.Value -> J.Parser Project
parseProject = J.withObject "project" $ \o ->
  Project <$> (o J..: "uri" >>= parseUri) <*> (o J..: "plotCsv" >>= nullable parseUri)

parseSheet :: J.Value -> J.Parser Sheet
parseSheet = J.withObject "sheet" $ \o -> Sheet <$> (o J..: "uri" >>= parseUri) <*> o J..: "title"

parseDocument :: J.Value -> J.Parser Document
parseDocument = J.withObject "open document" $ \o ->
  Document <$> (o J..: "uri" >>= parseUri) <*> o J..: "text" <*> (Just <$> o J..: "version")

parseRequest :: MoveVersion -> J.Value -> J.Parser Request
parseRequest version = J.withObject "file move" $ \o -> do
  complete <- o J..: "inventoryComplete"
  unless complete (fail "workspace inventory is incomplete")
  Request version
    <$> (o J..: "workspaceUri" >>= parseUri)
    <*> (pure <$> movePair o)
    <*> (o J..: "projects" >>= traverse parseProject)
    <*> (o J..: "wikiSheets" >>= traverse parseSheet)
    <*> (o J..: "documents" >>= traverse parseDocument)

movePair :: J.Object -> J.Parser (FilePath, FilePath)
movePair o = (,) <$> (o J..: "oldUri" >>= parseUri) <*> (o J..: "newUri" >>= parseUri)

planFileMove :: F.Encoding -> [(FilePath, FilePath)] -> Maybe FilePath -> J.Value -> IO (Either J.Value J.Value)
planFileMove = planFileMoveVersion MoveV1

{- | The plan of a move. @chosen@ are the files that the publications in use
read as manifest.toml and as style.toml, each with that name; they are
rewritten as those of the projects are (root ADR 0848).
-}
planFileMoveVersion :: MoveVersion -> F.Encoding -> [(FilePath, FilePath)] -> Maybe FilePath -> J.Value -> IO (Either J.Value J.Value)
planFileMoveVersion version encoding chosen registration params = fmap (first issueJson) $
  case J.parseEither (parseRequest version) params of
    Left e -> pure (Left (problem root e))
    Right r
      | Just (workspace r) /= registration -> pure (Left (problem (workspace r) "workspace was not registered at initialize"))
      | otherwise -> planRegistered encoding chosen r
  where
    root = fromMaybe "/" registration

planRegistered :: F.Encoding -> [(FilePath, FilePath)] -> Request -> IO (Result J.Value)
planRegistered enc chosen req = do
  readRoot <- readWorkspace (excluded req) (workspace req)
  case readRoot of
    Left e -> pure (Left e)
    Right dirs -> planIndexed enc id chosen dirs req dirs

readWorkspace :: (FilePath -> Bool) -> FilePath -> IO (Result DirectoryIndex)
readWorkspace skip root = attempt root $ do
  canonical <- canonicalizePath root
  if canonical /= root then pure (Left (problem root "workspace traverses a symbolic link")) else indexTree skip root

{- | Plan the moves of a request on an index of the workspace before them.
@locate@ maps a path before the moves to where it is now on the disk and
where the response names it; @shown@ is the index of the disk as it is now,
which the snapshot reports.
-}
planIndexed :: F.Encoding -> (FilePath -> FilePath) -> [(FilePath, FilePath)] -> DirectoryIndex -> Request -> DirectoryIndex -> IO (Result J.Value)
planIndexed enc locate used shown req dirs = case checkInventory req dirs of
  Left e -> pure (Left e)
  Right files -> do
    snapshots <- readDocuments locate (map snd chosen) req files
    -- the syntax of the sources of each project; without a delimiter when its plugins cannot be read (root ADR 0785)
    syntaxes <- forM (map projectPath (projects req)) $ \root ->
      (root,) . fromRight noDelimiters <$> manifestSyntax (diskFiles (locate root)) (locate root)
    pure (snapshots >>= buildPlan enc locate chosen shown (Map.fromList syntaxes) req files)
  where
    chosen = [c | c@(_, p) <- used, isJust (owner (map projectPath (projects req)) p)]

-- Index physical directories without following symbolic links, including
-- conventional build directory names that can contain source documents.
indexTree :: (FilePath -> Bool) -> FilePath -> IO (Result DirectoryIndex)
indexTree skip dir = attempt dir $ do
  canonical <- canonicalizePath dir
  if canonical /= dir
    then pure (Left (problem dir "indexed directory now traverses a symbolic link"))
    else scanDirectory skip dir

scanDirectory :: (FilePath -> Bool) -> FilePath -> IO (Result DirectoryIndex)
scanDirectory skip dir = do
  names <- sort <$> listDirectory dir
  entries <- traverse (kindOf dir) names
  case sequence entries of
    Left e -> pure (Left e)
    Right children -> do
      descendants <- traverse (indexTree skip) [p | (p, Directory) <- children, not (skip p)]
      pure (Map.unions . (Map.singleton dir children :) <$> sequence descendants)

kindOf :: FilePath -> FilePath -> IO (Result (FilePath, EntryKind))
kindOf dir name = attempt path $ do
  symlink <- pathIsSymbolicLink path
  if symlink
    then pure (Right (path, Symlink))
    else do
      directory <- doesDirectoryExist path
      regular <- doesFileExist path
      pure $
        if directory
          then Right (path, Directory)
          else
            if regular
              then Right (path, File)
              else Left (problem path "unsupported or missing directory entry")
  where
    path = dir </> name

attempt :: FilePath -> IO (Result a) -> IO (Result a)
attempt path action = do
  result <- try action
  pure (either (Left . problem path . showIOException) id result)
  where
    showIOException :: IOException -> String
    showIOException = show

within :: FilePath -> FilePath -> Bool
within root path = splitDirectories root `isPrefixOf` splitDirectories path

-- A directory called build elsewhere can hold sources (root ADR 0399).
excluded :: Request -> FilePath -> Bool
excluded req path =
  moveVersion req == MoveV2
    && ( elem ".git" (splitDirectories (makeRelative (workspace req) path))
           || any (\p -> within (projectPath p </> "build") path) (projects req)
       )

problem :: FilePath -> String -> Issue
problem uri = Issue uri Nothing Nothing

projectPath :: Project -> FilePath
projectPath (Project path _) = path

checkInventory :: Request -> DirectoryIndex -> Result (Map.Map FilePath EntryKind)
checkInventory req dirs = do
  let files = Map.insert root Directory (Map.fromList (concat (Map.elems dirs)))
      declared = map projectPath (projects req)
      found = [takeDirectory file | (file, k) <- Map.toList files, k /= Directory, let parent = takeDirectory file, file == parent </> "manifest.toml"]
      safe p k = Map.lookup p files == Just k
  unless (sort found == sort declared) $
    Left (problem (fromMaybe root (find (`notElem` declared) found <|> find (`notElem` found) declared)) "project inventory does not match manifest locations")
  unless (unique declared && unique [p | Sheet p _ <- wikiSheets req] && unique (map docPath (documents req))) $
    Left (problem root "duplicate project, sheet or open document URI")
  unless (noNesting declared && noNesting (map (movedPath req) declared)) $
    Left (problem root "nested Golem projects are not supported")
  forM_ (moves req) $ \(old, new) -> do
    when (excluded req old || excluded req new) $
      Left (problem old "move source or destination is a generated entry")
    unless (old /= root && within root old && within root new && not (within old new)) $
      Left (problem old "move is outside the workspace or into its own subtree")
    unless (safe old File || safe old Directory) (Left (problem old "missing or symbolic-link source"))
    when (old `elem` [p </> "manifest.toml" | p <- declared]) $
      Left (problem old "a project manifest can only move with its project")
    unless (not (safe old File) || new /= takeDirectory new </> "manifest.toml") $
      Left (problem new "a file move cannot introduce a project manifest")
    unless (Map.member (takeDirectory new) dirs && Map.notMember new files) $
      Left (problem new "destination already exists or its parent is unavailable")
    case find (\(p, k) -> k == Symlink && within old p) (Map.toList files) of
      Just (link, _) -> Left (problem link "moving a symbolic link is not supported")
      Nothing -> pure ()
  mapM_
    ( \(Project p plot) -> do
        unless (safe (p </> "manifest.toml") File) (Left (problem p "manifest cannot be read"))
        case plot of
          Just csv | not (within p csv && safe csv File) -> Left (problem csv "plot is outside its project or cannot be read")
          _ -> pure ()
    )
    (projects req)
  mapM_ (\(Sheet p _) -> unless (safe p File) (Left (problem p "sheet cannot be read"))) (wikiSheets req)
  mapM_ (\d -> unless (safe (docPath d) File) (Left (problem (docPath d) "open document is missing or a symbolic link"))) (documents req)
  pure files
  where
    root = workspace req
    unique xs = length xs == Set.size (Set.fromList xs)
    noNesting roots = and [p == q || not (within p q) | p <- roots, q <- roots]

movedPath :: Request -> FilePath -> FilePath
movedPath = through . moves

-- | The composite mapping of independent moves.
through :: [(FilePath, FilePath)] -> FilePath -> FilePath
through pairs p = case find (\(old, _) -> within old p) pairs of
  Just (old, new)
    | p == old -> new
    | otherwise -> new </> makeRelative old p
  Nothing -> p

owner :: [FilePath] -> FilePath -> Maybe FilePath
owner roots p = find (`within` p) roots

extension :: FilePath -> String
extension = map toLower . takeExtension

readDocuments :: (FilePath -> FilePath) -> [FilePath] -> Request -> Map.Map FilePath EntryKind -> IO (Result [Document])
readDocuments locate chosen req files = do
  let plots = [p | Project _ (Just p) <- projects req]
      projectFiles = [projectPath p </> name | p <- projects req, name <- ["manifest.toml", "style.toml"], Map.member (projectPath p </> name) files] <> [p | p <- chosen, Map.member p files]
      sheets = [p | Sheet p _ <- wikiSheets req]
      sources = [p | (p, k) <- Map.toList files, k /= Directory, moveVersion req == MoveV1 || k == File, not (excluded req p), extension p `elem` [".gm", ".emet"]]
      markdown
        | moveVersion req == MoveV2 = [p | (p, File) <- Map.toList files, extension p == ".md", not (excluded req p)]
        | otherwise = [p | p <- sheets, extension p == ".md"]
      pathways = Set.toAscList (Set.fromList (plots <> projectFiles <> sources <> markdown <> map docPath (documents req)))
      opening = Map.fromList [(docPath d, d) | d <- documents req]
  checked <- traverse (\p -> attempt p (Right <$> withBinaryFile (locate p) ReadMode (const (pure ())))) (filter (`notElem` pathways) sheets)
  case sequence checked of
    Left e -> pure (Left e)
    Right _ -> sequence <$> traverse (readOne opening) pathways
  where
    readOne opening path
      | Map.lookup path files /= Just File = pure (Left (problem path "reference source is not a regular file"))
      | otherwise = attempt path $ do
          canonical <- canonicalizePath (locate path)
          if canonical /= locate path
            then pure (Left (problem path "reference source now traverses a symbolic link"))
            else case Map.lookup path opening of
              Just doc -> pure (Right doc)
              Nothing -> do
                contents <- BS.readFile (locate path)
                pure (first (problem path . show) (Document path <$> TE.decodeUtf8' contents <*> pure Nothing))

buildPlan :: F.Encoding -> (FilePath -> FilePath) -> [(FilePath, FilePath)] -> DirectoryIndex -> Map.Map FilePath ParserOptions -> Request -> Map.Map FilePath EntryKind -> [Document] -> Result J.Value
buildPlan enc locate chosen shown syntaxes req files docs = do
  (chapterEdits, summary) <- chapterPlan req files docs
  editGroups <- foldM (collect chapterEdits) Map.empty docs
  pure
    $ J.object
    $ [ "complete" J..= True,
        "groups" J..= [J.object ["projectUri" J..= fmap (L.filePathToUri . locate) p, "edits" J..= reverse edits] | (p, edits) <- Map.toList editGroups],
        "snapshot" J..= J.object ["documents" J..= map (documentJson locate) docs, "projects" J..= map (projectJson locate) (projects req), "wikiSheets" J..= map (sheetJson locate) (wikiSheets req), "directories" J..= map directoryJson (Map.toList shown)],
        "chapters" J..= summary
      ]
      <> ["version" J..= moveVersionNumber MoveV2 | moveVersion req == MoveV2]
  where
    roots = map projectPath (projects req)
    postRoots = map (movedPath req) roots
    workspaceRoot = workspace req
    plotFiles = [plot | Project _ (Just plot) <- projects req]
    indexed = [(makeRelative workspaceRoot p, title) | Sheet p title <- wikiSheets req]
    wikiPairs = [(makeRelative workspaceRoot old, makeRelative workspaceRoot new) | (old, new) <- moves req]
    future = Map.fromList [(movedPath req path, kind) | (path, kind) <- Map.toList files]
    collect chapterEdits groups doc = do
      let path = docPath doc
          src = docText doc
          existingOwner = owner roots path
          relativeWiki = makeRelative workspaceRoot path
          isManifest = path `elem` [p </> "manifest.toml" | p <- roots] <> [p | ("manifest.toml", p) <- chosen]
          isStyle = path `elem` [p </> "style.toml" | p <- roots] <> [p | ("style.toml", p) <- chosen]
          structural = Map.findWithDefault [] path chapterEdits
          rewrite = rewriteRef path existingOwner
          planner
            | isManifest = R.planManifestWith (null structural) rewrite src
            | isStyle = R.planStyleWith rewrite src
            | path `elem` plotFiles = R.planPlotWith rewrite src
            | extension path == ".gm" = R.planImportsMove (fromMaybe noDelimiters (existingOwner >>= (`Map.lookup` syntaxes))) rewrite src
            | extension path == ".emet" = R.planEmetMove (rewriteImport path existingOwner) rewrite src
            | extension path == ".md" =
                (<>)
                  <$> (if relativeWiki `elem` map fst indexed then R.planWikiMove wikiPairs relativeWiki indexed src else Right [])
                  <*> (if moveVersion req == MoveV2 then markdownEdits (resolveMarkdown path) src else Right [])
            | otherwise = Right []
      references <- first (siteIssue enc doc (fromMaybe (takeDirectory path) existingOwner)) planner
      edits <- mergeEdits path (structural <> references)
      if null edits
        then pure groups
        else pure (Map.insertWith (<>) existingOwner [documentEdit enc locate doc edits] groups)
    resolveMarkdown from spelling =
      case normalizeRelative (makeRelative workspaceRoot (takeDirectory from) </> spelling) of
        Left _
          | movedPath req from /= from -> Left "Markdown reference target is outside the workspace"
          | otherwise -> Right Nothing
        Right workspacePath -> do
          let original = workspaceRoot </> workspacePath
              target = movedPath req original
              newSource = movedPath req from
              relevant = newSource /= from || target /= original
              covered = Map.lookup original files `elem` [Just File, Just Directory]
              symbolic = throughSymlink original
          if not relevant || symbolic || excluded req original
            then Right Nothing
            else do
              unless covered (Left "Markdown reference target is missing")
              let newPath = relativeTarget (takeDirectory newSource) target
                  suffix = ['/' | "/" `isSuffixOf` spelling]
              pure (if newPath == relativeTarget (takeDirectory from) original then Nothing else Just (newPath <> suffix))
    throughSymlink path =
      Map.lookup path files == Just Symlink
        || (path /= workspaceRoot && within workspaceRoot path && throughSymlink (takeDirectory path))
    rewriteRef from before _ _ spelling
      | "://" `T.isInfixOf` T.pack spelling = Right Nothing
      | otherwise = do
          relative <- first show (normalizeRelative spelling)
          let oldBase = fromMaybe (takeDirectory from) before
              newSource = movedPath req from
              newBase = fromMaybe (takeDirectory newSource) (owner postRoots newSource)
          target <- movedTarget newBase (oldBase </> relative)
          let written = makeRelative newBase target
          checkSpelling from (if written == relative then Nothing else Just written)
    -- The path of an import counts from the file that writes it, and stays
    -- in its project, or in the workspace for a file of none (root ADR 0890).
    rewriteImport from before _ _ spelling
      | "://" `T.isInfixOf` T.pack spelling = Right Nothing
      | otherwise = do
          let oldBase = fromMaybe workspaceRoot before
              newSource = movedPath req from
              newBase = fromMaybe workspaceRoot (owner postRoots newSource)
          original <- first T.unpack (importTarget (makeRelative oldBase from) spelling)
          target <- movedTarget newBase (oldBase </> original)
          checkSpelling from (R.movedImport (makeRelative newBase newSource) (makeRelative newBase target) spelling)
    movedTarget newBase original = do
      let target = movedPath req original
      unless (Map.lookup original files == Just File) $
        Left "reference target is missing or a symbolic link"
      unless (within newBase target && Map.lookup target future == Just File) $
        Left "reference target is outside the destination project"
      pure target
    checkSpelling from written = do
      when (extension from `elem` [".gm", ".emet"] && any (any isControl) written) $
        Left "reference path contains an unsupported control character"
      pure written

{- | Transfer chapter registrations between manifests. Each move whose
source belongs to a project that stays, and whose destination is outside
that project, makes the project a source. Every chapter of a source project
is placed once by the composite mapping, so a manifest gets one edit, and
a destination appends its incoming chapters in the order of the moves.
-}
chapterPlan :: Request -> Map.Map FilePath EntryKind -> [Document] -> Result (Map.Map FilePath [ByteEdit], [J.Value])
chapterPlan req files docs = do
  sourceParts <- traverse (\from -> manifest from >>= \old -> (from,old,) <$> first (problem (docPath old)) (partitionChapters (place True from) (docText old))) sources
  let active = [(from, old, part) | (from, old, part) <- sourceParts, not (null (partitionTransfers part))]
      outgoing = sortOn (\(_, k, _, _) -> k) [(d, k, node, old) | (_, old, part) <- active, (d, k, node) <- partitionOutgoing part]
      receivers = nub [d | (Just d, _, _, _) <- outgoing]
      incoming d = [node | (Just d', _, node, _) <- outgoing, d' == d]
  let sourceEdits = [(docPath old, rebuildChapters part (incoming from)) | (from, old, part) <- active]
  destinationEdits <-
    traverse
      ( \d -> do
          new <- manifest d
          let blame = case [old | (Just d', _, _, old) <- outgoing, d' == d] of
                old : _ -> old
                [] -> new
          part <- first (problem (docPath blame)) (partitionChapters (place False d) (docText new))
          pure (docPath new, rebuildChapters part (incoming d))
      )
      [d | d <- receivers, d `notElem` [from | (from, _, _) <- active]]
  let transfers = sortOn (\(_, _, k, _) -> k) [(from, d, k, t) | (from, _, part) <- active, (d, k, t) <- partitionTransfers part]
  pure (Map.fromList [(path, edit) | (path, edit) <- sourceEdits <> destinationEdits, not (null edit)], map summary transfers)
  where
    roots = map projectPath (projects req)
    sources = nub [from | (old, new) <- moves req, Just from <- [owner roots old], movedPath req from == from, owner roots new /= Just from]
    manifest root =
      let path = root </> "manifest.toml"
       in maybe (Left (problem path "manifest snapshot is missing")) Right (find ((== path) . docPath) docs)
    -- A source project reads every chapter; a destination keeps entries it
    -- cannot read, as the manifest rewrite skips its chapters.
    place strict project entry = case entry of
      Left reason -> if strict then Left reason else Right Keep
      Right path -> case normalizeRelative path of
        Left e -> if strict then Left (show e) else Right Keep
        Right relative -> do
          let original = project </> relative
              moved = movedPath req original
              target = owner roots moved
          when ((strict || original /= moved) && Map.lookup original files /= Just File) (Left ("chapter cannot be read: " <> original))
          if original == moved
            then pure Keep
            else
              if target == Just project
                then pure (Rewrite (makeRelative project moved))
                else do
                  unless strict (Left ("chapter of a destination project moves to another project: " <> original))
                  let order = fromMaybe 0 (findIndex (\(old, _) -> within old original) (moves req))
                  pure (Transfer target order moved (maybe moved (`makeRelative` moved) target))
    summary (from, target, _, transfer) =
      J.object
        [ "oldUri" J..= L.filePathToUri (normalise (from </> chapterOld transfer)),
          "newUri" J..= L.filePathToUri (chapterNew transfer),
          "sourceProjectUri" J..= L.filePathToUri from,
          "destinationProjectUri" J..= fmap L.filePathToUri target,
          "sourceIndices" J..= chapterIndices transfer
        ]

mergeEdits :: FilePath -> [ByteEdit] -> Result [ByteEdit]
mergeEdits uri = fmap reverse . foldM insert [] . sortOn (\(s, e, _) -> (s, e)) . nub
  where
    insert edits edit@(start, _, _) = case edits of
      (_, lastEnd, _) : _ | start < lastEnd -> Left (problem uri "overlapping move edits")
      _ -> Right (edit : edits)

siteIssue :: F.Encoding -> Document -> FilePath -> R.PathIssue -> Issue
siteIssue enc doc root (R.PathIssue start end target reason) =
  Issue (docPath doc) (if start == end then Nothing else Just (positionRange enc (docText doc) start end)) (if null target then Nothing else Just (normalise (root </> target))) reason

positionRange :: F.Encoding -> Text -> Int -> Int -> L.Range
positionRange enc source start end = L.Range (pos start) (pos end)
  where
    index = S.mkLineIndex source
    pos i = case F.toLineCol enc index i of
      S.LineCol line column -> L.Position (fromIntegral line) (fromIntegral column)

documentEdit :: F.Encoding -> (FilePath -> FilePath) -> Document -> [ByteEdit] -> L.TextDocumentEdit
documentEdit enc locate (Document path source version) edits =
  L.TextDocumentEdit
    (L.OptionalVersionedTextDocumentIdentifier (L.filePathToUri (locate path)) (maybe (L.InR L.Null) L.InL version))
    [L.InL (L.TextEdit (positionRange enc source start end) text) | (start, end, text) <- edits]

documentJson :: (FilePath -> FilePath) -> Document -> J.Value
documentJson locate d = J.object ["uri" J..= L.filePathToUri (locate (docPath d)), "text" J..= docText d, "version" J..= docVersion d]

projectJson :: (FilePath -> FilePath) -> Project -> J.Value
projectJson locate (Project path plot) = J.object ["uri" J..= L.filePathToUri (locate path), "plotCsv" J..= fmap (L.filePathToUri . locate) plot]

sheetJson :: (FilePath -> FilePath) -> Sheet -> J.Value
sheetJson locate (Sheet path title) = J.object ["uri" J..= L.filePathToUri (locate path), "title" J..= title]

directoryJson :: (FilePath, [(FilePath, EntryKind)]) -> J.Value
directoryJson (path, children) = J.object ["uri" J..= L.filePathToUri path, "entries" J..= [J.object ["uri" J..= L.filePathToUri entry, "kind" J..= entryKind kind] | (entry, kind) <- children]]
  where
    entryKind :: EntryKind -> Text
    entryKind File = "file"
    entryKind Directory = "directory"
    entryKind Symlink = "symlink"

issueJson :: Issue -> J.Value
issueJson (Issue path range target reason) = J.object ["issues" J..= [J.object ["uri" J..= L.filePathToUri path, "range" J..= range, "targetUri" J..= fmap L.filePathToUri target, "reason" J..= reason]]]

{- | Plan the reference edits for independent moves already made on the
disk (root ADR 0426). The request names the state after the moves; the
disk index and the request are mapped back to the state before them, then
planned as 'planFileMove' plans one move, with the composite mapping.
-}
planMovedReferences :: F.Encoding -> [(FilePath, FilePath)] -> Maybe FilePath -> J.Value -> IO (Either J.Value J.Value)
planMovedReferences encoding chosen registration params = fmap (first issueJson) $
  case J.parseEither parseMovedRequest params of
    Left e -> pure (Left (problem root e))
    Right r
      | Just (workspace r) /= registration -> pure (Left (problem (workspace r) "workspace was not registered at initialize"))
      | otherwise -> planMoved encoding chosen r
  where
    root = fromMaybe "/" registration

parseMovedRequest :: J.Value -> J.Parser Request
parseMovedRequest = J.withObject "moved references" $ \o -> do
  complete <- o J..: "inventoryComplete"
  unless complete (fail "workspace inventory is incomplete")
  Request MoveV1
    <$> (o J..: "workspaceUri" >>= parseUri)
    <*> (o J..: "moves" >>= traverse (J.withObject "move" movePair))
    <*> (o J..: "projects" >>= traverse parseProject)
    <*> (o J..: "wikiSheets" >>= traverse parseSheet)
    <*> (o J..: "documents" >>= traverse parseDocument)

planMoved :: F.Encoding -> [(FilePath, FilePath)] -> Request -> IO (Result J.Value)
planMoved enc chosen after = do
  readRoot <- readWorkspace (const False) root
  case readRoot >>= \dirs -> dirs <$ checkMoved after dirs of
    Left e -> pure (Left e)
    Right dirs -> do
      let pairs = moves after
          back = through [(new, old) | (old, new) <- pairs]
          before =
            after
              { projects = [Project (back p) (back <$> plot) | Project p plot <- projects after],
                wikiSheets = [Sheet (back p) title | Sheet p title <- wikiSheets after],
                documents = [d {docPath = back (docPath d)} | d <- documents after]
              }
          forward = through pairs
      first (relocateIssue forward) <$> planIndexed enc forward chosen dirs before (unmoveIndex root pairs dirs)
  where
    root = workspace after

relocateIssue :: (FilePath -> FilePath) -> Issue -> Issue
relocateIssue f (Issue path range target reason) = Issue (f path) range (f <$> target) reason

{- | The checks on the state after the moves: the moves are given, stay in
the workspace and are independent; each source is gone and each
destination is present, without a symbolic link. Presence is decided by
the names the parent directory lists, so a change of case is a move.
-}
checkMoved :: Request -> DirectoryIndex -> Result ()
checkMoved req dirs = do
  when (null pairs) (Left (problem root "no moves were given"))
  forM_ pairs $ \(old, new) ->
    case find (\p -> p == root || not (within root p)) [old, new] of
      Just outside -> Left (problem outside "move is outside the workspace")
      Nothing -> pure ()
  forM_ (zip [0 :: Int ..] pairs) $ \(i, (old, new)) -> do
    when (related old new) (Left (problem old "move is into its own subtree"))
    forM_ (take i pairs) $ \(old', new') ->
      when (or [related x y | x <- [old', new'], y <- [old, new]]) $
        Left (problem old "moves are not independent: they chain or nest")
  forM_ pairs $ \(old, new) -> do
    when (isJust (entry old)) (Left (problem old "move source still exists"))
    forM_ (ancestors old) $ \parent -> case entry parent of
      Just kind | kind /= Directory -> Left (problem parent "move source parent is not a directory")
      _ -> pure ()
    case entry new of
      Nothing -> Left (problem new "move destination does not exist")
      Just Symlink -> Left (problem new "move destination is a symbolic link")
      Just _ -> pure ()
    case find (\(p, k) -> k == Symlink && within new p) entries of
      Just (link, _) -> Left (problem link "move destination contains a symbolic link")
      Nothing -> pure ()
  where
    root = workspace req
    pairs = moves req
    entries = concat (Map.elems dirs)
    entry p = Map.lookup (takeDirectory p) dirs >>= lookup p
    related x y = within x y || within y x
    ancestors p = takeWhile (\a -> a /= root && within root a) (drop 1 (iterate takeDirectory p))

{- | The index before the moves: each entry under a destination goes back
under its source, and a source parent removed after the move is rebuilt.
-}
unmoveIndex :: FilePath -> [(FilePath, FilePath)] -> DirectoryIndex -> DirectoryIndex
unmoveIndex root pairs dirs = Map.unionWith (<>) (Map.fromList [(d, []) | d <- root : [p | (p, Directory) <- Map.toList complete]]) children
  where
    back = through [(new, old) | (old, new) <- pairs]
    restored = Map.fromList [(back p, k) | listing <- Map.elems dirs, (p, k) <- listing]
    complete = Map.union restored (Map.fromList [(a, Directory) | p <- Map.keys restored, a <- parents p])
    parents p = takeWhile (\a -> a /= root && within root a) (drop 1 (iterate takeDirectory p))
    children = Map.map (sortOn fst) (Map.fromListWith (<>) [(takeDirectory p, [(p, k)]) | (p, k) <- Map.toList complete])
