{-# LANGUAGE MultiWayIf #-}

{- | golem migrate (root ADR 0657): the rules of golem-fmt's
"Golem.Fmt.Migrate" applied to the sources of the project, or to the .gm
files given. Every file is read and checked, and every rule applied and its
result checked, before any file is written; then the files that change are
replaced one by one, each through a temporary file of its folder.
-}
module Golem.Cli.Migrate
  ( Planned (..),
    migrateCommand,
    listRules,
    replaceFiles,
  )
where

import Control.Exception (IOException, try)
import Control.Monad (filterM, void)
import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrdOn)
import Data.Either (fromRight, isLeft, lefts, partitionEithers)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isNothing)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Cli.Migrate.Emet (emetRuleAdr, emetRuleName, emetRuleSummary, migrateEmet)
import Golem.Cli.Syntax (syntaxOfPaths)
import Golem.Fmt.Migrate (Overrides (..), Rule, allRules, migrate, ruleAdr, ruleByDefault, ruleName, ruleSummary)
import Golem.Fmt.Migrate qualified as Rules
import Golem.Parser (ParserOptions, parseAstWith)
import Golem.Parser.Lower (concealedSource)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..), loadProjectWith)
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Imports (ImportSite (..), importsOf)
import Golem.Project.Manifest (BookFilterDecl (..), FilterDecl (..), FilterSource (..), Manifest (..), PluginDecl (..), chapterFiles, chapterSites, parseManifest)
import Golem.Project.Paths (PathError (..), pathErrorMessage)
import Golem.Syntax
import System.Directory (canonicalizePath, copyPermissions, doesFileExist, pathIsSymbolicLink, removeFile, renameFile)
import System.Exit (ExitCode (..))
import System.FilePath (normalise, takeDirectory, takeExtension)
import System.IO (hClose, openBinaryTempFile)
import System.IO.Error (ioeGetFileName)

-- | How the diagnostics of a file are shown: the sources and the diagnostics.
type Report = Map.Map FileId SourceInfo -> [Diagnostic] -> IO ()

-- | A file that the rules change: its path as shown and as read, its bytes as read and as migrated.
data Planned = Planned
  { plShown :: FilePath,
    plPath :: FilePath,
    plOriginal :: BS.ByteString,
    plMigrated :: BS.ByteString
  }

-- | golem migrate --list: each rule, whether it is applied by default, what it does and its ADR.
listRules :: IO ExitCode
listRules = do
  mapM_ (\r -> TIO.putStrLn (T.intercalate "\t" [ruleName r, if ruleByDefault r then "既定で当てる" else "既定で当てない", ruleSummary r, ruleAdr r])) allRules
  TIO.putStrLn (T.intercalate "\t" [emetRuleName, "既定で当てる", emetRuleSummary, emetRuleAdr])
  pure ExitSuccess

{- | golem migrate with the names of --rule, --check and the paths given.
Without a path, the sources of the project in the working folder, in the
byte order of their paths; without --rule, the rules applied by default. When the plugins that declare
the syntax cannot be read, no file is changed (root ADR 0785).
-}
migrateCommand :: Report -> [Text] -> Bool -> [FilePath] -> IO ExitCode
migrateCommand showDiagnostics names check paths = do
  report <- reportOnce showDiagnostics
  let parseNamed n
        | n == emetRuleName = Right Nothing
        | otherwise = maybe (Left n) (Right . Just) (lookup n [(ruleName r, r) | r <- allRules])
      (unknown, parsed) = partitionEithers (map parseNamed names)
      named = catMaybes parsed
      chosen = if null names then filter ruleByDefault allRules else named
      applyEmet = null names || emetRuleName `elem` names
  mapM_ (\n -> pathError report "--rule" "G03327" ("知らない移行の規則です（golem migrate --list で一覧できます）: " <> n)) unknown
  syntaxOfPaths paths >>= \case
    Left f -> report (pfSources f) (pfDiagnostics f) >> pure (ExitFailure 1)
    Right syntaxOf -> do
      targets <- if null paths then projectTargets report (syntaxOf ".") else pure (Right paths)
      overrides <- projectOverrides
      checked <- mapM (\p -> checkFile report (p, p)) (either id id targets)
      let readable = nubOrdOn fst [(real, (shown, bytes, text)) | Just (real, shown, bytes, text) <- checked]
      planned <- mapM (\file@(_, (shown, _, _)) -> planFile report (overrides (syntaxOf shown)) chosen applyEmet file) readable
      let failed = isLeft targets || not (null unknown) || any isNothing checked || any isLeft planned
          changed = [p | Right (Just p) <- planned]
      if
        | failed -> pure (ExitFailure 1)
        | check -> mapM_ (putStrLn . plShown) changed >> pure (if null changed then ExitSuccess else ExitFailure 1)
        | otherwise ->
            replaceFiles (putStrLn . plShown) changed >>= \case
              Nothing -> pure ExitSuccess
              Just (shown, d) -> report (Map.singleton (FileId 0) (SourceInfo shown (mkLineIndex ""))) [d] >> pure (ExitFailure 1)

-- | The loader and the later source checks can report the same failure.
reportOnce :: Report -> IO Report
reportOnce report = do
  seen <- newIORef Set.empty
  pure $ \sources ds -> do
    let key d =
          let sp = diagSpan d
              path = maybe "" (normalise . siPath) (Map.lookup (spanFile sp) sources)
           in case diagCode d of
                DiagnosticCode c | c `elem` ["G01001", "G03330"] -> (path, DiagnosticCode "G01001", 0, 0, "")
                code@(DiagnosticCode "G03329") -> (path, code, 0, 0, "")
                code -> (path, code, spanStart sp, spanEnd sp, diagMessage d)
    prior <- readIORef seen
    let fresh = nubOrdOn key [d | d <- ds, Set.notMember (key d) prior]
    modifyIORef' seen (Set.union (Set.fromList (map key fresh)))
    case fresh of
      [] -> pure ()
      _ -> report sources fresh

{- | The sources of the project, the chapters and the .gm files @import
reads. An @import without @*@
(G03295) stops the loading, so the loading reads the sources again with
import-star-0451 applied, which only finds the sources: the files are
migrated as they are on the disk. A failed load returns the paths still
available for diagnosis in 'Left', which precludes every write.
-}
projectTargets :: Report -> ParserOptions -> IO (Either [FilePath] [FilePath])
projectTargets report opts = go Map.empty
  where
    go overlay =
      try @IOException (loadProjectWith opts (diskFiles ".") overlay ".") >>= \case
        Right (Right p) -> do
          let gmPaths = map sfPath (Map.elems (projectSources p))
              emetImports =
                [ T.unpack (isPath site)
                | sf <- Map.elems (projectSources p),
                  Right site <- importsOf (sfAst sf),
                  takeExtension (T.unpack (isPath site)) == ".emet"
                ]
              m = projectManifest p
              emetFilters =
                [fp | FilterFunction fp <- map fdSource (manifestFilters m), takeExtension fp == ".emet"]
                  <> [bfFunction bf | bf <- manifestBookFilters m, takeExtension (bfFunction bf) == ".emet"]
          existingEmet <- filterM doesFileExist (emetImports <> emetFilters)
          pure (Right (sort (gmPaths <> existingEmet)))
        Right (Left f) -> case starless f of
          Just paths -> do
            fixed <- try @IOException (mapM (\path -> (path,) . withStar opts <$> maybe (TE.decodeUtf8Lenient <$> BS.readFile path) pure (Map.lookup path overlay)) paths)
            case fixed of
              Left err -> readError err
              Right sources ->
                let overlay' = Map.union (Map.fromList sources) overlay
                 in if overlay' /= overlay then go overlay' else failure f
          Nothing -> failure f
        Left err -> readError err
    failure f = report (pfSources f) (pfDiagnostics f) >> Left <$> diagnosticTargets report opts
    readError err = do
      let path = fromMaybe "manifest.toml" (ioeGetFileName err)
      pathError report path "G03329" ("ファイルを読めません: " <> T.pack path)
      Left <$> diagnosticTargets report opts
    starless f =
      let errs = filter ((== Error) . diagSeverity) (pfDiagnostics f)
          pathOf d = siPath <$> Map.lookup (spanFile (diagSpan d)) (pfSources f)
       in if not (null errs) && all ((== DiagnosticCode "G03295") . diagCode) errs then traverse pathOf errs else Nothing

withStar :: ParserOptions -> Text -> Text
withStar opts src = either (const src) fst (migrate (Overrides [] [] opts) [Rules.ImportStar0451] src)

-- | On failure, follow each independently readable chapter and import.
diagnosticTargets :: Report -> ParserOptions -> IO [FilePath]
diagnosticTargets report opts =
  readManifest >>= \case
    Nothing -> pure []
    Just (text, manifest) ->
      let infos = sourceInfo "manifest.toml" text
          paths = [p | (p, _, _) <- chapterFiles (manifestChapters manifest)]
          sites = chapterSites fid text <> repeat (mkSpan fid 0 0)
       in Set.toAscList <$> visit Set.empty [(infos, sp, path) | (sp, path) <- zip sites paths]
  where
    fid = FileId 0
    files = diskFiles "."
    sourceInfo path text = Map.singleton fid (SourceInfo path (mkLineIndex text))
    visit seen [] = pure seen
    visit seen ((infos, sp, path) : rest) =
      filesResolve files path >>= \case
        Left err -> do
          let code = case err of Missing -> "G03002"; _ -> "G03003"
          report infos [diagnostic code Error sp (T.pack (pathErrorMessage err <> ": " <> path))]
          visit seen rest
        Right rel
          | takeExtension rel == ".gm",
            Set.notMember rel seen -> do
              bytes <- try @IOException (filesRead files rel)
              dependencies <- case bytes of
                Right b | Right source <- TE.decodeUtf8' b -> importPaths rel source
                _ -> pure []
              visit (Set.insert rel seen) (dependencies <> rest)
        _ -> visit seen rest
    importPaths path source = do
      let (ast, cst, _) = parseAstWith opts fid source
          original = importsOf ast
          (corrected, _, _) = parseAstWith opts fid (withStar opts source)
          imports = zipWith keepSite original (importsOf corrected)
          infos = sourceInfo path (concealedSource fid cst source)
      report infos (lefts imports)
      pure [(infos, isSpan site, T.unpack (isPath site)) | Right site <- imports]
    keepSite (Left d) (Right site) | diagCode d == DiagnosticCode "G03295" = Right site {isSpan = diagSpan d}
    keepSite original _ = original

-- | The commands the plugins of the project in the working folder override; none when its manifest cannot be read.
projectOverrides :: IO (ParserOptions -> Overrides)
projectOverrides = do
  manifest <- fmap snd <$> readManifest
  pure $ case manifest of
    Just m ->
      let plugins = Map.elems (manifestPlugins m)
       in Overrides (concatMap pdOverrides plugins) (concatMap pdBlockOverrides plugins)
    _ -> Overrides [] []

readManifest :: IO (Maybe (Text, Manifest))
readManifest = do
  bytes <- try @IOException (BS.readFile "manifest.toml")
  pure $ case bytes of
    Right b
      | Right text <- TE.decodeUtf8' b,
        Right manifest <- parseManifest (FileId 0) text ->
          Just (text, manifest)
    _ -> Nothing

{- | A path checked and read: its real path, the path as shown, its bytes
and its text; Nothing, with the diagnostic shown, for a path that is not
.gm, a symbolic link, missing, unreadable, or not UTF-8.
-}
checkFile :: Report -> (FilePath, FilePath) -> IO (Maybe (FilePath, FilePath, BS.ByteString, Text))
checkFile report (shown, path)
  | takeExtension path `notElem` [".gm", ".emet"] = refuse "G03328" ".gm または .emet でないファイルは移行しません: "
  | otherwise = do
      link <- fromRight False <$> try @IOException (pathIsSymbolicLink path)
      exists <- doesFileExist path
      if
        | link -> refuse "G03331" "シンボリックリンクのパスは移行しません: "
        | not exists -> refuse "G03002" "ファイルがありません: "
        | otherwise ->
            try @IOException ((,) <$> canonicalizePath path <*> BS.readFile path) >>= \case
              Left _ -> refuse "G03329" "ファイルを読めません: "
              Right (real, bytes) -> case TE.decodeUtf8' bytes of
                Left _ -> refuse "G03330" "UTF-8 として読めないため移行しません: "
                Right text -> pure (Just (real, shown, bytes, text))
  where
    refuse code message = pathError report shown code (message <> T.pack shown) >> pure Nothing

{- | The rules applied to a file read: the file when it changes, Nothing
when it does not; Left, with the diagnostics shown, when the source or a
rule's result has a syntax error or a legacy form has no known mapping.
-}
planFile :: Report -> Overrides -> [Rule] -> Bool -> (FilePath, (FilePath, BS.ByteString, Text)) -> IO (Either () (Maybe Planned))
planFile report overrides chosen applyEmet (real, (shown, bytes, text))
  | takeExtension shown == ".emet" =
      if not applyEmet
        then pure (Right Nothing)
        else case migrateEmet text of
          Left ds ->
            report (Map.singleton (FileId 0) (SourceInfo shown (mkLineIndex text))) ds >> pure (Left ())
          Right out ->
            let migrated = TE.encodeUtf8 out
             in pure (Right (if migrated == bytes then Nothing else Just (Planned shown real bytes migrated)))
  | otherwise = case migrate overrides chosen text of
      Left ds -> shownIn ds >> pure (Left ())
      Right (out, notices) -> do
        shownIn notices
        let migrated = TE.encodeUtf8 out
        pure (Right (if migrated == bytes then Nothing else Just (Planned shown real bytes migrated)))
  where
    shownIn [] = pure ()
    shownIn ds =
      let fid = FileId 0
          (_, cst, _) = parseAstWith (sourceSyntax overrides) fid text
       in report (Map.singleton fid (SourceInfo shown (mkLineIndex (concealedSource fid cst text)))) ds

{- | The files replaced in their order, each written to a temporary file of
its folder first; the action follows each replacement. A file that is not
as it was read, or that cannot be replaced, stops it: the file and those
after it are left as they are, and the path as shown and the diagnostic
are returned.
-}
replaceFiles :: (Planned -> IO ()) -> [Planned] -> IO (Maybe (FilePath, Diagnostic))
replaceFiles replaced = \case
  [] -> pure Nothing
  p : rest ->
    try @IOException (openBinaryTempFile (takeDirectory (plPath p)) ".golem-migrate") >>= \case
      Left _ -> stop p "G03335" "ファイルを書き換えられませんでした: "
      Right (temporary, handle) -> do
        written <- try @IOException (BS.hPut handle (plMigrated p) >> hClose handle >> copyPermissions (plPath p) temporary)
        current <- try @IOException (BS.readFile (plPath p))
        let discard = void (try @IOException (removeFile temporary))
        case (written, current) of
          (Right (), Right bytes)
            | bytes /= plOriginal p -> discard >> stop p "G03334" "読んだ後にファイルが変わったので、このファイルとこの後のファイルを書き換えません: "
            | otherwise ->
                try @IOException (renameFile temporary (plPath p)) >>= \case
                  Left _ -> discard >> stop p "G03335" "ファイルを書き換えられませんでした: "
                  Right () -> replaced p >> replaceFiles replaced rest
          (_, Left _) -> discard >> stop p "G03334" "読んだ後にファイルが変わったので、このファイルとこの後のファイルを書き換えません: "
          (Left _, _) -> discard >> stop p "G03335" "ファイルを書き換えられませんでした: "
  where
    stop p code message = pure (Just (plShown p, diagnostic code Error (mkSpan (FileId 0) 0 0) (message <> T.pack (plShown p))))

-- | A diagnostic of a path as a whole.
pathError :: Report -> FilePath -> Text -> Text -> IO ()
pathError report path code message =
  report (Map.singleton (FileId 0) (SourceInfo path (mkLineIndex ""))) [diagnostic code Error (mkSpan (FileId 0) 0 0) message]
