-- | The inputs and identity of an externally approved output (root ADR 0591).
module Golem.Driver.FontApproval
  ( PlannedFont (..),
    PlannedDocument (..),
    frozenFiles,
    readPlannedFile,
    digest,
    collectionFaces,
  )
where

import Control.Concurrent.MVar (modifyMVar, newMVar, readMVar)
import Control.Exception (IOException, try)
import Control.Monad (filterM)
import Data.ByteString qualified as BS
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (pathErrorMessage)
import Golem.Syntax.Sha256 (sha256)
import Numeric (showHex)

data PlannedDocument = PlannedDocument
  { pdPath :: !FilePath,
    pdSha256 :: !Text
  }
  deriving stock (Eq, Ord, Show)

data PlannedFont = PlannedFont
  { pfTarget :: !Text,
    pfRole :: !Text,
    pfPath :: !FilePath,
    pfFace :: !Int,
    pfSha256 :: !Text,
    pfUse :: !Text,
    pfDocuments :: ![PlannedDocument]
  }
  deriving stock (Eq, Ord, Show)

{- | Freeze each resolved path and file on its first use. Compare both against
the source again at each handoff so a retargeted symlink also invalidates it.
A file asked for its size alone, as one over its limit is, is not read: its
size is frozen and compared. The last result gives the files read, in the
order of their paths (root ADR 0800).
-}
frozenFiles :: Files -> IO (Files, IO [FilePath], IO [(FilePath, BS.ByteString)])
frozenFiles source = do
  locations <- newMVar Map.empty
  contents <- newMVar Map.empty
  sizes <- newMVar Map.empty
  let firstLookup cache load key =
        modifyMVar cache $ \entries -> case Map.lookup key entries of
          Just value -> pure (entries, value)
          Nothing -> do
            value <- load key
            pure (Map.insert key value entries, value)
      resolve = firstLookup locations (filesResolve source)
      readBytes = firstLookup contents (filesRead source)
      size path = readMVar contents >>= maybe (firstLookup sizes (filesSize source) path) (pure . toInteger . BS.length) . Map.lookup path
      differs load (path, previous) = either (const True :: IOException -> Bool) (/= previous) <$> try (load path)
      stale = do
        paths <- Map.toList <$> readMVar locations
        files <- Map.toList <$> readMVar contents
        measured <- Map.toList <$> readMVar sizes
        moved <- filterM (\(path, previous) -> (/= previous) <$> filesResolve source path) paths
        changed <- filterM (differs (filesRead source)) files
        resized <- filterM (differs (filesSize source)) measured
        pure (nub (map fst moved <> map fst changed <> map fst resized))
  pure (Files resolve readBytes size, stale, Map.toList <$> readMVar contents)

readPlannedFile :: Files -> FilePath -> IO (Either Text (FilePath, BS.ByteString))
readPlannedFile files original = do
  location <- filesResolve files original
  case location of
    Left e -> pure (Left (T.pack (original <> ": " <> pathErrorMessage e)))
    Right path -> do
      readResult <- try (filesRead files path) :: IO (Either IOException BS.ByteString)
      pure (either (Left . T.pack . show) (Right . (path,)) readResult)

digest :: BS.ByteString -> Text
digest = T.pack . concatMap hex . BS.unpack . sha256
  where
    hex byte = let s = showHex byte "" in replicate (2 - length s) '0' <> s

{- | A whole collection copied to the web exposes every face, not just
the first face that Golem currently selects for shaping.
-}
collectionFaces :: BS.ByteString -> Either Text [Int]
collectionFaces bytes
  | BS.take 4 bytes /= "ttcf" = Right [0]
  | BS.length bytes < 12 = Left "フォントコレクションのヘッダーを読み取れません"
  | declared < 1 || declared > toInteger ((BS.length bytes - 12) `div` 4) = Left "フォントコレクションのフェイス一覧を読み取れません"
  | otherwise = Right [0 .. fromInteger declared - 1]
  where
    declared = BS.foldl' (\n byte -> n * 256 + toInteger byte) 0 (BS.take 4 (BS.drop 8 bytes))
