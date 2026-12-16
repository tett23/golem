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
import Control.Monad (void)
import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrdOn)
import Data.Either (fromRight, isLeft, partitionEithers)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Fmt.Migrate (Overrides (..), Rule, allRules, migrate, ruleAdr, ruleByDefault, ruleName, ruleSummary)
import Golem.Fmt.Migrate qualified as Rules
import Golem.Parser (parseAst)
import Golem.Parser.Lower (concealedSource)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..), loadProjectWith)
import Golem.Project.Files (diskFiles)
import Golem.Project.Manifest (Manifest (..), PluginDecl (..), parseManifest)
import Golem.Syntax
import System.Directory (canonicalizePath, copyPermissions, doesFileExist, pathIsSymbolicLink, removeFile, renameFile)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, takeExtension)
import System.IO (hClose, openBinaryTempFile)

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
  pure ExitSuccess

{- | golem migrate with the names of --rule, --check and the paths given.
Without a path, the sources of the project in the working folder, in the
byte order of their paths; without --rule, the rules applied by default.
-}
migrateCommand :: Report -> [Text] -> Bool -> [FilePath] -> IO ExitCode
migrateCommand report names check paths = do
  let (unknown, named) = partitionEithers [maybe (Left n) Right (lookup n [(ruleName r, r) | r <- allRules]) | n <- names]
      chosen = if null names then filter ruleByDefault allRules else named
  mapM_ (\n -> pathError report "--rule" "G03327" ("知らない移行の規則です（golem migrate --list で一覧できます）: " <> n)) unknown
  targets <- if null paths then projectTargets report else pure (Just [(p, p) | p <- paths])
  case targets of
    Nothing -> pure (ExitFailure 1)
    Just ts -> do
      overrides <- projectOverrides
      checked <- mapM (checkFile report) ts
      let readable = nubOrdOn fst [(real, (shown, bytes, text)) | Just (real, shown, bytes, text) <- checked]
      planned <- mapM (planFile report overrides chosen) readable
      let failed = not (null unknown) || any isNothing checked || any isLeft planned
          changed = [p | Right (Just p) <- planned]
      if
        | failed -> pure (ExitFailure 1)
        | check -> mapM_ (putStrLn . plShown) changed >> pure (if null changed then ExitSuccess else ExitFailure 1)
        | otherwise ->
            replaceFiles (putStrLn . plShown) changed >>= \case
              Nothing -> pure ExitSuccess
              Just (shown, d) -> report (Map.singleton (FileId 0) (SourceInfo shown (mkLineIndex ""))) [d] >> pure (ExitFailure 1)

{- | The sources of the project, the chapters and the .gm files @import
reads, each as its path relative to the root twice. An @import without @*@
(G03295) stops the loading, so the loading reads the sources again with
import-star-0451 applied, which only finds the sources: the files are
migrated as they are on the disk.
-}
projectTargets :: Report -> IO (Maybe [(FilePath, FilePath)])
projectTargets report = go Map.empty
  where
    go overlay =
      loadProjectWith (diskFiles ".") overlay "." >>= \case
        Right p -> pure (Just [(path, path) | path <- sort (map sfPath (Map.elems (projectSources p)))])
        Left f -> case starless f of
          Just paths -> do
            fixed <- mapM (\path -> (path,) . withStar <$> maybe (TE.decodeUtf8Lenient <$> BS.readFile path) pure (Map.lookup path overlay)) paths
            let overlay' = Map.union (Map.fromList fixed) overlay
            if overlay' /= overlay then go overlay' else failure f
          Nothing -> failure f
    failure f = report (pfSources f) (pfDiagnostics f) >> pure Nothing
    starless f =
      let errs = filter ((== Error) . diagSeverity) (pfDiagnostics f)
          pathOf d = siPath <$> Map.lookup (spanFile (diagSpan d)) (pfSources f)
       in if not (null errs) && all ((== DiagnosticCode "G03295") . diagCode) errs then traverse pathOf errs else Nothing
    withStar src = either (const src) fst (migrate (Overrides [] []) [Rules.ImportStar0451] src)

-- | The commands the plugins of the project in the working folder override; none when its manifest cannot be read.
projectOverrides :: IO Overrides
projectOverrides = do
  exists <- doesFileExist "manifest.toml"
  bytes <- if exists then Just <$> BS.readFile "manifest.toml" else pure Nothing
  pure $ case parseManifest (FileId 0) . TE.decodeUtf8Lenient <$> bytes of
    Just (Right m) ->
      let plugins = Map.elems (manifestPlugins m)
       in Overrides (concatMap pdOverrides plugins) (concatMap pdBlockOverrides plugins)
    _ -> Overrides [] []

{- | A path checked and read: its real path, the path as shown, its bytes
and its text; Nothing, with the diagnostic shown, for a path that is not
.gm, a symbolic link, missing, unreadable, or not UTF-8.
-}
checkFile :: Report -> (FilePath, FilePath) -> IO (Maybe (FilePath, FilePath, BS.ByteString, Text))
checkFile report (shown, path)
  | takeExtension path /= ".gm" = refuse "G03328" ".gm でないファイルは移行しません: "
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
rule's result has a syntax error. The notices are shown either way.
-}
planFile :: Report -> Overrides -> [Rule] -> (FilePath, (FilePath, BS.ByteString, Text)) -> IO (Either () (Maybe Planned))
planFile report overrides chosen (real, (shown, bytes, text)) = case migrate overrides chosen text of
  Left ds -> shownIn ds >> pure (Left ())
  Right (out, notices) -> do
    shownIn notices
    let migrated = TE.encodeUtf8 out
    pure (Right (if migrated == bytes then Nothing else Just (Planned shown real bytes migrated)))
  where
    shownIn [] = pure ()
    shownIn ds =
      let fid = FileId 0
          (_, cst, _) = parseAst fid text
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
