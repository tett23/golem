{- | golem build and golem preflight with --publication (root ADR 0664):
the publication file is resolved over the project, its inputs are compared
with publication.lock.json next to it, and the build reads the resolved
style.toml and preflight.toml. Nothing is typeset when a reference, a lock
or a file does not agree.
-}
module Golem.Driver.Publication
  ( PublicationInputs (..),
    loadPublication,
    lockFileName,
  )
where

import Control.Exception (IOException, try)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Either (lefts)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver.Version (golemVersion)
import Golem.Project.Files (Files (..))
import Golem.Project.Manifest (positionSpan, readTomlTable)
import Golem.Project.Paths (normalizeRelative, pathErrorMessage, resolveInRoot)
import Golem.Project.Publication
import Golem.Project.SuiteLock (parseSuiteLock, suiteVerificationSha256)
import Golem.Syntax
import System.Directory (doesFileExist)
import System.FilePath (takeDirectory, (</>))

-- | What the build reads instead of the project's own files.
data PublicationInputs = PublicationInputs
  { -- | style.toml of the resolved style over the files of the project, when a layer gives one
    publicationFiles :: Files -> Files,
    -- | the preflight.toml a layer chose, from the working directory
    publicationPreflight :: !(Maybe FilePath)
  }

-- | The name of the fixed inputs, next to the publication file.
lockFileName :: FilePath
lockFileName = "publication.lock.json"

-- | The name of the suite lock, next to the publication file or at the root.
suiteLockFileName :: FilePath
suiteLockFileName = "suite.lock.toml"

type Failure = ([Diagnostic], Map FileId SourceInfo)

{- | Resolves the publication file @file@ (from the working directory) over
the project at @root@. Without publication.lock.json the inputs are fixed
in it; with one, a difference is reported and the lock is kept until it is
removed, which asks for fixing the inputs again.
-}
loadPublication :: FilePath -> FilePath -> IO (Either Failure PublicationInputs)
loadPublication root file = do
  let fid = FileId 0
      lockFid = FileId 1
      lockPath = takeDirectory file </> lockFileName
      info src = Map.singleton fid (SourceInfo file (mkLineIndex src))
      at = positionSpan fid
      fail1 src code msg = Left ([diagnostic code Error (mkSpan fid 0 0) msg], info src)
  input <- try (BS.readFile file) :: IO (Either IOException ByteString)
  case TE.decodeUtf8' <$> input of
    Left _ -> pure (fail1 "" "G03420" ("出版プロファイルのファイルを読めません: " <> T.pack file))
    Right (Left _) -> pure (fail1 "" "G03420" ("出版プロファイルのファイルが UTF-8 として読めません: " <> T.pack file))
    Right (Right src) -> case parsePublication src of
      Left es -> pure (Left ([diagnostic (pubErrorCode e) Error (at src (pubErrorPosition e)) (pubErrorMessage e) | e <- es], info src))
      Right pub -> do
        let named = nub (styleFilesOf pub <> concat [filesOfProfile p | (_, p) <- selectedProfiles pub])
        checked <- traverse (\p -> first (p,) <$> resolveInRoot root p) named
        case lefts checked of
          bad@(_ : _) -> pure (Left ([diagnostic "G03422" Error (mkSpan fid 0 0) ("出版プロファイルの資源を読めません: " <> T.pack p <> "（" <> T.pack (pathErrorMessage e) <> "）") | (p, e) <- bad], info src))
          [] -> do
            hasStyle <- doesFileExist (root </> "style.toml")
            hasPreflight <- doesFileExist (root </> "preflight.toml")
            styleBytes <- traverse (\p -> (,) p <$> BS.readFile (root </> p)) (styleFilesOf pub <> ["style.toml" | hasStyle])
            let parsed = [(p, either (const Nothing) (fmap (() <$) . readTomlTable) (TE.decodeUtf8' b)) | (p, b) <- styleBytes]
            case [p | (p, Nothing) <- parsed] of
              bad@(_ : _) -> pure (Left ([diagnostic "G03422" Error (mkSpan fid 0 0) ("体裁のファイルを TOML として読めません: " <> T.pack p) | p <- bad], info src))
              [] -> do
                let tables = Map.fromList [(p, t) | (p, Just t) <- parsed]
                case resolvePublication tables (Map.lookup "style.toml" tables) pub of
                  Left es -> pure (Left ([diagnostic (pubErrorCode e) Error (at src (pubErrorPosition e)) (pubErrorMessage e) | e <- es], info src))
                  Right r -> do
                    let res = resolvedResources r
                        initial =
                          ["style.toml" | hasStyle, isNothing (Map.lookup KeyStyle res)]
                            <> ["preflight.toml" | hasPreflight, isNothing (Map.lookup KeyPreflight res)]
                    files <- Map.fromList <$> traverse (\p -> (,) p <$> BS.readFile (root </> p)) (nub (initial <> resolvedFilesOf r))
                    suiteRes <- loadSuiteDigest (takeDirectory file) root
                    case suiteRes of
                      Left msg -> pure (Left ([diagnostic "G03422" Error (mkSpan fid 0 0) msg], info src))
                      Right suiteSha -> do
                        let lock = renderLock pub r (LockInput files (Map.fromList [("golem", golemVersion)]) suiteSha)
                        old <- try (BS.readFile lockPath) :: IO (Either IOException ByteString)
                        case old of
                          Right bytes
                            | bytes /= TE.encodeUtf8 lock -> do
                                let before = T.lines (TE.decodeUtf8Lenient bytes)
                                    after = T.lines lock
                                    changes = ["固定: " <> T.strip l | l <- before, l `notElem` after] <> ["今: " <> T.strip l | l <- after, l `notElem` before]
                                    lockText = TE.decodeUtf8Lenient bytes
                                pure
                                  ( Left
                                      ( [ diagnostic "G03423" Error (mkSpan lockFid 0 0) $
                                            "固定した入力と今の入力が違います（"
                                              <> T.intercalate "、" changes
                                              <> "）。違いを確かめてから "
                                              <> T.pack lockFileName
                                              <> " を消して実行し直すと、今の入力で固定し直します"
                                        ],
                                        Map.insert lockFid (SourceInfo lockPath (mkLineIndex lockText)) (info src)
                                      )
                                  )
                          Right _ -> pure (Right (inputs r))
                          Left _ -> BS.writeFile lockPath (TE.encodeUtf8 lock) >> pure (Right (inputs r))
  where
    filesOfProfile p = resolvedFilesOf (Resolved (profileResources p) Nothing Map.empty)
    inputs r =
      PublicationInputs
        { publicationFiles = maybe id (overlayStyle . TE.encodeUtf8 . renderStyle) (resolvedStyle r),
          publicationPreflight = case Map.lookup KeyPreflight (resolvedResources r) of
            Just (File p) -> Just (root </> p)
            _ -> Nothing
        }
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

-- | The files of the project with style.toml replaced by @bytes@.
overlayStyle :: ByteString -> Files -> Files
overlayStyle bytes disk =
  Files
    { filesResolve = \p -> if normalizeRelative p == Right "style.toml" then pure (Right "style.toml") else filesResolve disk p,
      filesRead = \rel -> if rel == "style.toml" then pure bytes else filesRead disk rel,
      filesSize = \rel -> if rel == "style.toml" then pure (toInteger (BS.length bytes)) else filesSize disk rel
    }
