{-# LANGUAGE CPP #-}
{-# LANGUAGE MultiWayIf #-}

{- | style.toml of a book with the settings of the theorems of an import put
after its text (root ADR 0855). The file is read, and replaced as golem
migrate replaces a source, only when it is a regular file of the book that
can be written, and no link.
-}
module Golem.Cli.TheoremStyle
  ( bookAbove,
    planIn,
    planWithout,
    saveStyle,
    isRegular,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Either (fromRight)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Cli.Migrate (Planned (..), replaceFiles)
import Golem.Cli.NewFile (writeNew)
import Golem.Project.Paths (findProjectRoot)
import Golem.Project.Style.Theorems (DeclaredTheorem, TheoremPlan (..), planTheorems)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..))
import System.Directory (canonicalizePath, doesFileExist, getPermissions, pathIsSymbolicLink, writable)
import System.FilePath (takeDirectory, (</>))
import System.IO.Error (isDoesNotExistError, tryIOError)
#if !defined(mingw32_HOST_OS)
import System.Posix.Files (getFileStatus, isRegularFile)
#endif

-- | The book that a file is in: the nearest folder with manifest.toml from the folder of the file, its links resolved.
bookAbove :: FilePath -> IO (Maybe FilePath)
bookAbove file = canonicalizePath (takeDirectory file) >>= findProjectRoot

{- | What to add to style.toml of a book, and the bytes of the file, none for
one that is not there. The first argument is its text when it is not saved
yet.
-}
planIn :: Maybe ByteString -> [DeclaredTheorem] -> FilePath -> IO (TheoremPlan, Maybe ByteString)
planIn unsaved declared book = do
  refused <- refusal
  bytes <- maybe (tryIOError onDisk) (pure . Right . Just) unsaved
  let plan = planTheorems declared (fromMaybe "" (fromRight Nothing bytes))
      why = either (const (Just "style.toml を読めません")) (const refused) bytes
  pure (maybe plan (`blocked` plan) why, fromRight Nothing bytes)
  where
    path = book </> "style.toml"
    onDisk = isRegular path >>= \there -> if there then Just <$> BS.readFile path else pure Nothing
    refusal =
      tryIOError (pathIsSymbolicLink path) >>= \case
        Left e
          | isDoesNotExistError e -> pure Nothing
          | otherwise -> pure (Just "style.toml を調べられません")
        Right True -> pure (Just "style.toml がシンボリックリンクです")
        Right False -> do
          regular <- isRegular path
          canWrite <- either (const False) writable <$> tryIOError (getPermissions path)
          pure $
            if
              | not regular -> Just "style.toml が通常のファイルではありません"
              | not canWrite -> Just "style.toml に書き込めません"
              | otherwise -> Nothing

-- | What to add where there is no style.toml to look at, for the reason given.
planWithout :: Text -> [DeclaredTheorem] -> TheoremPlan
planWithout why declared = blocked why (planTheorems declared "")

-- | A plan that adds nothing, unless it had nothing to add.
blocked :: Text -> TheoremPlan -> TheoremPlan
blocked why plan
  | T.null (tpToml plan) = plan
  | otherwise = plan {tpAppend = Left why}

{- | Put the settings of a plan after the bytes that style.toml of the book
had, none for a new file; why it was not done, if it was not.
-}
saveStyle :: FilePath -> TheoremPlan -> Maybe ByteString -> IO (Maybe Text)
saveStyle book plan bytes = case tpAppend plan of
  Left why -> pure (Just why)
  Right added
    | T.null added -> pure Nothing
    | otherwise -> case bytes of
        Nothing -> either (const (Just "style.toml を作れませんでした")) (const Nothing) <$> tryIOError (writeNew path (encoded added))
        Just before -> fmap (failure . diagCode . snd) <$> replaceFiles (const (pure ())) [Planned "style.toml" path before (before <> encoded added)]
  where
    path = book </> "style.toml"
    encoded = TE.encodeUtf8
    failure code
      | code == DiagnosticCode "G03334" = "読んだ後に style.toml が変わりました"
      | otherwise = "style.toml を書き換えられませんでした"

-- | Whether a path is a file that can be read to its end, through a link too.
isRegular :: FilePath -> IO Bool
#if defined(mingw32_HOST_OS)
isRegular = doesFileExist
#else
isRegular path = do
  exists <- doesFileExist path
  if exists then isRegularFile <$> getFileStatus path else pure False
#endif
