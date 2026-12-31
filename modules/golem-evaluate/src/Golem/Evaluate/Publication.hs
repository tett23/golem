{- | golem build and golem preflight with --publication (root ADR 0664):
the publication file is resolved over the project, its inputs are compared
with the file that fixes them next to it, and the build reads the resolved
manifest.toml, style.toml and preflight.toml. Nothing is typeset when a
reference, a lock or a file does not agree. golem check, golem lint, the
trial builds and golem lsp resolve it too, without the fixed inputs (root
ADR 0848).
-}
module Golem.Evaluate.Publication
  ( PublicationInputs (..),
    ownInputs,
    PublicationFailure (..),
    LockUse (..),
    loadPublication,
  )
where

import Control.Exception (IOException, try)
import Control.Monad (void)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Either (lefts)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Evaluate.Edition (Edition (..), RootManifest (..))
import Golem.Parser.Read (ReadFailure (..), readTomlFile)
import Golem.Project.Files (Files (..))
import Golem.Project.Manifest (parseManifest, positionSpan, readTomlTable)
import Golem.Project.Paths (normalizeRelative, pathErrorMessage)
import Golem.Project.Publication
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.SuiteLock (parseSuiteLock, suiteVerificationSha256)
import Golem.Syntax
import System.Directory (canonicalizePath, doesFileExist)
import System.FilePath (makeRelative, takeDirectory, (</>))

-- | What a command reads instead of the project's own files.
data PublicationInputs = PublicationInputs
  { -- | manifest.toml and style.toml as resolved over the files of the project, when a layer gives them
    publicationFiles :: Files -> Files,
    -- | the preflight.toml a layer chose, from the working directory
    publicationPreflight :: !(Maybe FilePath),
    -- | the publication file, from the root (root ADR 0872)
    publicationSource :: !(Maybe FilePath),
    -- | the edition, when a layer gives output (root ADR 0848)
    publicationEdition :: !(Maybe Edition),
    -- | the files read as manifest.toml and as style.toml, when others are, by those names (root ADR 0848)
    publicationChosen :: !(Map FilePath FilePath),
    -- | the sources and the diagnostics at the files that the publication chose instead of manifest.toml and style.toml (root ADR 0848)
    publicationSites :: (Map FileId SourceInfo, [Diagnostic]) -> (Map FileId SourceInfo, [Diagnostic])
  }

-- | The project's own files, without a publication.
ownInputs :: PublicationInputs
ownInputs = PublicationInputs id Nothing Nothing Nothing Map.empty id

-- | Why a publication does not resolve.
data PublicationFailure = PublicationFailure
  { failureDiagnostics :: ![Diagnostic],
    failureSources :: !(Map FileId SourceInfo),
    -- | whose outputs it would have written: those of an edition, those of the project itself (@Just Nothing@), or not known
    failureEdition :: !(Maybe (Maybe Edition))
  }

-- | Whether the inputs are compared with the file that fixes them, which is written when it is not there.
data LockUse
  = -- | the version of Golem that the lock names
    FixInputs !Text
  | WithoutLock
  deriving stock (Eq)

-- | The name of the suite lock, next to the publication file or at the root.
suiteLockFileName :: FilePath
suiteLockFileName = "suite.lock.toml"

{- | Resolves the publication file @file@ (from the working directory) over
the project at @root@, whose files, the unsaved ones too, are read through
@files@. Without the file of the fixed inputs they are fixed
in it; with one, a difference is reported and the lock is kept until it is
removed, which asks for fixing the inputs again.
-}
loadPublication :: LockUse -> Files -> FilePath -> FilePath -> IO (Either PublicationFailure PublicationInputs)
loadPublication lockUse files root file = do
  let fid = FileId 0
      lockFid = FileId 1
      at = positionSpan fid
      info src = Map.singleton fid (SourceInfo file (mkLineIndex src))
      problem e src = diagnostic (pubErrorCode e) Error (at src (pubErrorPosition e)) (pubErrorMessage e)
      whole code = diagnostic code Error (mkSpan fid 0 0)
      unresolved src edition ds = pure (Left (PublicationFailure ds (info src) edition))
      unread msg = unresolved "" (Just Nothing) [whole "G03420" (msg <> T.pack file)]
  input <- try (readPublication file) :: IO (Either IOException ByteString)
  case TE.decodeUtf8' <$> input of
    Left _ -> unread "出版プロファイルのファイルを読めません: "
    Right (Left _) -> unread "出版プロファイルのファイルが UTF-8 として読めません: "
    Right (Right src) -> case parsePublication src of
      Left es -> unresolved src (if mentionsEdition src then Nothing else Just Nothing) [problem e src | e <- es]
      Right pub -> do
        let edition = selectedEdition pub
        publication <- publicationPath
        let whose
              | isNothing edition && mentionsEdition src = Nothing
              | otherwise = Just ((\name -> Edition name publication Nothing NoRootManifest) <$> edition)
            refuse = unresolved src whose
            named = nub (styleFilesOf pub <> concat [filesOfProfile p | (_, p) <- selectedProfiles pub])
            -- an edition and the commands without the lock report at the chosen files; the rest is as root ADR 0664 left it
            sited = isJust edition || lockUse == WithoutLock
        checked <- traverse (\p -> first (p,) <$> filesResolve files p) named
        case lefts checked of
          bad@(_ : _) -> refuse [whole "G03422" ("出版プロファイルの資源を読めません: " <> T.pack p <> "（" <> T.pack (pathErrorMessage e) <> "）") | (p, e) <- bad]
          [] -> do
            hasStyle <- isThere "style.toml"
            hasPreflight <- isThere "preflight.toml"
            styleBytes <- traverse (\p -> (,) p <$> readProject p) (nub (styleFilesOf pub <> ["style.toml" | hasStyle]))
            let parsed = [(p, b, either (const Nothing) (fmap (() <$) . readTomlTable) (TE.decodeUtf8' b)) | (p, b) <- styleBytes]
            case [(p, b) | (p, b, Nothing) <- parsed] of
              bad@(_ : _)
                | sited, sources@(_ : _) <- styleErrors bad -> pure (Left (PublicationFailure (concatMap fst sources) (Map.unions (map snd sources)) whose))
                | otherwise -> refuse [whole "G03422" ("体裁のファイルを TOML として読めません: " <> T.pack p) | (p, _) <- bad]
              [] -> do
                let tables = Map.fromList [(p, t) | (p, _, Just t) <- parsed]
                case resolvePublication tables (Map.lookup "style.toml" tables) pub of
                  Left es -> refuse [problem e src | e <- es]
                  Right r -> do
                    ready <- inputsOf r (edition, publication) sited (Map.fromList styleBytes)
                    let res = resolvedResources r
                        initial =
                          ["style.toml" | hasStyle, isNothing (Map.lookup KeyStyle res)]
                            <> ["preflight.toml" | hasPreflight, isNothing (Map.lookup KeyPreflight res)]
                        lockName = lockFileNameOf file edition
                        lockPath = takeDirectory file </> lockName
                    case lockUse of
                      WithoutLock -> pure (Right ready)
                      FixInputs version -> do
                        contents <- Map.fromList <$> traverse (\p -> (,) p <$> readProject p) (nub (initial <> resolvedFilesOf r))
                        suiteRes <- loadSuiteDigest (takeDirectory file) root
                        case suiteRes of
                          Left msg -> refuse [whole "G03422" msg]
                          Right suiteSha -> do
                            let lock = renderLock pub r (LockInput contents (Map.fromList [("golem", version)]) suiteSha)
                            old <- try (BS.readFile lockPath) :: IO (Either IOException ByteString)
                            case old of
                              Right bytes
                                | bytes /= TE.encodeUtf8 lock -> do
                                    let lockText = TE.decodeUtf8Lenient bytes
                                        before = T.lines lockText
                                        after = T.lines lock
                                        changes = ["固定: " <> T.strip l | l <- before, l `notElem` after] <> ["今: " <> T.strip l | l <- after, l `notElem` before]
                                        message =
                                          "固定した入力と今の入力が違います（"
                                            <> T.intercalate "、" changes
                                            <> "）。違いを確かめてから "
                                            <> T.pack lockName
                                            <> " を消して実行し直すと、今の入力で固定し直します"
                                    pure (Left (PublicationFailure [diagnostic "G03423" Error (mkSpan lockFid 0 0) message] (Map.insert lockFid (SourceInfo lockPath (mkLineIndex lockText)) (info src)) whose))
                              Right _ -> pure (Right ready)
                              Left _ -> BS.writeFile lockPath (TE.encodeUtf8 lock) >> pure (Right ready)
  where
    filesOfProfile p = resolvedFilesOf (Resolved (profileResources p) Nothing Map.empty)
    -- a file of the project; one that a link takes out of the root is read as before
    readProject p = filesResolve files p >>= either (const (BS.readFile (root </> p))) (filesRead files)
    -- the unsaved text of the publication file comes first, as for the other files
    readPublication path =
      either (const (pure Nothing)) (fmap (either (const Nothing) Just) . filesResolve files) (normalizeRelative (makeRelative root path))
        >>= maybe (BS.readFile path) (filesRead files)
    isThere p = either (const (doesFileExist (root </> p))) (const (pure True)) =<< filesResolve files p
    -- the errors of the styles that are not TOML, each at its place in its file
    styleErrors bad =
      [ (ds, sources)
      | (n, (p, bytes)) <- zip [0 ..] bad,
        let styleFid = FileId n,
        Left (ds, sources) <-
          [ case readTomlFile styleFid p bytes of
              Left f -> Left (rfDiagnostics f, rfSources f)
              Right text -> first (,Map.singleton styleFid (SourceInfo p (mkLineIndex text))) (void (parseStyle styleFid text))
          ]
      ]
    inputsOf r (edition, publication) sited styleBytes = do
      let chosen = resolvedManifest r
          stylePath = case Map.lookup KeyStyle (resolvedResources r) of
            Just (File p) -> p
            _ -> "style.toml"
          original = TE.decodeUtf8Lenient (Map.findWithDefault "" stylePath styleBytes)
          rewritten = not sited || restyled r
          style = (\table -> if rewritten then renderStyle table else original) <$> resolvedStyle r
      manifest <- traverse readProject chosen
      rootManifest <- case chosen of
        Just p | p /= "manifest.toml" -> either (\(_ :: IOException) -> NoRootManifest) rootOf <$> try (readProject "manifest.toml")
        _ -> pure SameManifest
      pure
        PublicationInputs
          { publicationFiles = overlayFiles (Map.fromList ([("manifest.toml", b) | Just b <- [manifest]] <> [("style.toml", TE.encodeUtf8 t) | Just t <- [style]])),
            publicationPreflight = case Map.lookup KeyPreflight (resolvedResources r) of
              Just (File p) -> Just (root </> p)
              _ -> Nothing,
            publicationSource = Just publication,
            publicationEdition = (\name -> Edition name publication chosen rootManifest) <$> edition,
            publicationChosen = Map.fromList [(name, p) | (name, p) <- [("manifest.toml", fromMaybe "manifest.toml" chosen), ("style.toml", stylePath)], name /= p],
            publicationSites = if sited then atChosenFiles (fromMaybe "manifest.toml" chosen) stylePath (if rewritten then (original,) <$> style else Nothing) else id
          }
    rootOf bytes = either (const NoRootManifest) OtherManifest (parseManifest (FileId 0) (TE.decodeUtf8Lenient bytes))
    publicationPath = map (\c -> if c == '\\' then '/' else c) <$> (makeRelative <$> canonicalizePath root <*> canonicalizePath file)
    loadSuiteDigest dir r = do
      let primary = dir </> suiteLockFileName
          fallback = r </> suiteLockFileName
      hasPrimary <- doesFileExist primary
      target <-
        if hasPrimary
          then pure (Just primary)
          else do
            hasFallback <- doesFileExist fallback
            pure (if hasFallback then Just fallback else Nothing)
      case target of
        Nothing -> pure (Right Nothing)
        Just p -> do
          raw <- try (BS.readFile p) :: IO (Either IOException ByteString)
          case raw of
            Left _ -> pure (Left ("suite.lock.toml を読めません: " <> T.pack p))
            Right bytes -> case TE.decodeUtf8' bytes of
              Left _ -> pure (Left ("suite.lock.toml が UTF-8 として読めません: " <> T.pack p))
              Right txt -> case parseSuiteLock txt of
                Left es -> pure (Left ("suite.lock.toml の検査に失敗しました: " <> T.intercalate "、" es))
                Right sl ->
                  pure (Right (Just (fromMaybe (sha256Hex bytes) (suiteVerificationSha256 sl))))

{- | The sources and the diagnostics of manifest.toml and style.toml at the
files chosen instead (root ADR 0848). A style with keys written over it is
not the text of its file: @rewritten@ has the text of the file and the one
that was read, and each place goes to where it came from.
-}
atChosenFiles :: FilePath -> FilePath -> Maybe (Text, Text) -> (Map FileId SourceInfo, [Diagnostic]) -> (Map FileId SourceInfo, [Diagnostic])
atChosenFiles manifest style rewritten (sources, ds) = (Map.map chosen sources, maybe ds (\texts -> map (moved texts) ds) rewritten)
  where
    chosen si = case siPath si of
      "manifest.toml" -> si {siPath = manifest}
      "style.toml" -> maybe si {siPath = style} (SourceInfo style . mkLineIndex . fst) rewritten
      _ -> si
    styles = Map.keysSet (Map.filter ((== "style.toml") . siPath) sources)
    moved texts d =
      d
        { diagSpan = place texts (diagSpan d),
          diagRelated = [(place texts sp, m) | (sp, m) <- diagRelated d],
          diagFixes = [f {fixEdits = [(place texts sp, t) | (sp, t) <- fixEdits f]} | f <- diagFixes d]
        }
    place (original, read') sp
      | spanFile sp `notElem` styles = sp
      | otherwise =
          let start = styleOrigin original read' (spanStart sp)
              size = spanEnd sp - spanStart sp
              slice text from = BS.take size (BS.drop from (TE.encodeUtf8 text))
              -- a value written in another way keeps its start alone
              end = if slice original start == slice read' (spanStart sp) then start + size else start
           in mkSpan (spanFile sp) start end

-- | The files of the project with some replaced, by their paths from the root.
overlayFiles :: Map FilePath ByteString -> Files -> Files
overlayFiles table disk =
  Files
    { filesResolve = \p -> case normalizeRelative p of
        Right rel | Map.member rel table -> pure (Right rel)
        _ -> filesResolve disk p,
      filesRead = \rel -> maybe (filesRead disk rel) pure (Map.lookup rel table),
      filesSize = \rel -> maybe (filesSize disk rel) (pure . toInteger . BS.length) (Map.lookup rel table)
    }
