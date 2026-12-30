{- | The unsaved files an editor passes on standard input (root ADR 0675):
one UTF-8 JSON object with the integer @revision@ of the edit and @files@,
a table from paths relative to the project to the whole texts. A path
that is absolute, that goes out of the project, or that is written twice
(after @.@ and @..@ are taken away) is refused. A file the table does not
have is read from the disk.
-}
module Golem.Cli.Snapshot
  ( Snapshot (..),
    SnapshotProblem (..),
    readSnapshot,
    parseSnapshot,
    snapshotPath,
    readSnapshotFile,
    snapshotFiles,
  )
where

import Control.Monad (foldM, unless, when)
import Data.Aeson.Decoding.ByteString (bsToTokens)
import Data.Aeson.Decoding.Tokens (Number (..), TkArray (..), TkRecord (..), Tokens (..))
import Data.Aeson.Key qualified as Key
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Files (Files (..))
import Numeric.Natural (Natural)
import System.Directory (doesFileExist)
import System.FilePath (makeRelative, normalise)

-- | The revision and the unsaved texts, by their normalized relative paths.
data Snapshot = Snapshot
  { snapRevision :: !Natural,
    snapFiles :: !(Map Text Text)
  }
  deriving stock (Eq, Show)

-- | A JSON value with the keys of an object in order, duplicates kept.
data Json = JObject [(Text, Json)] | JArray [Json] | JString Text | JInteger Integer | JOther

-- | Why a snapshot is refused: a path that is not in the project, or anything else.
data SnapshotProblem = OutsidePath !Text | Malformed !Text
  deriving stock (Eq, Show)

-- | The snapshot of the bytes of standard input, or why it is refused.
parseSnapshot :: BS.ByteString -> Either Text Snapshot
parseSnapshot = first (\case OutsidePath why -> why; Malformed why -> why) . readSnapshot

-- | 'parseSnapshot' that tells the refusals apart (root ADR 0855).
readSnapshot :: BS.ByteString -> Either SnapshotProblem Snapshot
readSnapshot bytes = do
  (top, rest) <- first Malformed (value (bsToTokens bytes))
  unless (BS.all (`BS.elem` " \t\r\n") rest) (malformed "JSON の後に余分な文字があります")
  fields <- case top of
    JObject fs -> Right fs
    _ -> malformed "標準入力には JSON のオブジェクトを書きます"
  revision <- case lookup "revision" fields of
    Just (JInteger n) | n >= 0 -> Right (fromInteger n)
    _ -> malformed "revision には 0 以上の整数を書きます"
  files <- case lookup "files" fields of
    Just (JObject fs) -> foldM addFile Map.empty fs
    _ -> malformed "files にはパスから全文への表を書きます"
  pure (Snapshot revision files)
  where
    malformed = Left . Malformed
    addFile acc (path, text) = do
      key <- maybe (Left (OutsidePath ("プロジェクトの中の相対パスではありません: " <> path))) Right (snapshotPath path)
      when (Map.member key acc) (malformed ("同じパスが二度あります: " <> path))
      case text of
        JString t -> Right (Map.insert key t acc)
        _ -> malformed ("files の値には文字列を書きます: " <> path)

{- | A path of the table relative to the project, with @.@ and @..@ taken
away lexically and @/@ between its parts; Nothing for an empty or
absolute path and for one that goes out of the project.
-}
snapshotPath :: Text -> Maybe Text
snapshotPath path
  | T.null path || T.isPrefixOf "/" path || T.isPrefixOf "\\" path || T.isInfixOf ":" path = Nothing
  | otherwise = foldM step [] (T.split (\c -> c == '/' || c == '\\') path) >>= nonEmpty . T.intercalate "/" . reverse
  where
    step acc = \case
      "" -> Just acc
      "." -> Just acc
      ".." -> case acc of
        [] -> Nothing
        _ : up -> Just up
      part -> Just (part : acc)
    nonEmpty t = if T.null t then Nothing else Just t

{- | The bytes of a file of the project: its text in the snapshot, or else
the file on the disk; Nothing when it is in neither.
-}
readSnapshotFile :: Maybe Snapshot -> FilePath -> FilePath -> IO (Maybe BS.ByteString)
readSnapshotFile snapshot root file =
  case snapshot >>= \s -> snapshotPath (T.pack (makeRelative (normalise root) (normalise file))) >>= (`Map.lookup` snapFiles s) of
    Just text -> pure (Just (TE.encodeUtf8 text))
    Nothing -> do
      exists <- doesFileExist file
      if exists then Just <$> BS.readFile file else pure Nothing

value :: Tokens k String -> Either Text (Json, k)
value = \case
  TkLit _ k -> Right (JOther, k)
  TkText t k -> Right (JString t, k)
  TkNumber n k -> Right (number n, k)
  TkArrayOpen arr -> array [] arr
  TkRecordOpen rec -> record [] rec
  TkErr e -> Left (malformed e)
  where
    number = \case
      NumInteger n -> JInteger n
      _ -> JOther
    array acc = \case
      TkItem toks -> value toks >>= \(v, more) -> array (v : acc) more
      TkArrayEnd k -> Right (JArray (reverse acc), k)
      TkArrayErr e -> Left (malformed e)
    record acc = \case
      TkPair key toks -> value toks >>= \(v, more) -> record ((Key.toText key, v) : acc) more
      TkRecordEnd k -> Right (JObject (reverse acc), k)
      TkRecordErr e -> Left (malformed e)
    malformed e = "標準入力の JSON を読めません: " <> T.pack e

{- | The files of a build with the unsaved texts of a snapshot over those
of the disk (root ADR 0674): a path the table has is read from it as
UTF-8, and any other path as the files given read it.
-}
snapshotFiles :: Snapshot -> Files -> Files
snapshotFiles snap disk =
  Files
    { filesResolve = \p -> case snapshotPath (T.pack p) of
        Just key | Map.member key (snapFiles snap) -> pure (Right (T.unpack key))
        _ -> filesResolve disk p,
      filesRead = \rel -> maybe (filesRead disk rel) (pure . TE.encodeUtf8) (unsaved rel),
      filesSize = \rel -> maybe (filesSize disk rel) (pure . toInteger . BS.length . TE.encodeUtf8) (unsaved rel)
    }
  where
    unsaved rel = snapshotPath (T.pack rel) >>= (`Map.lookup` snapFiles snap)
