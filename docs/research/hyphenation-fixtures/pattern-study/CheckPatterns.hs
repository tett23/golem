{-# LANGUAGE GHC2021, OverloadedStrings #-}

import Control.Monad (foldM, unless)
import Data.List (intercalate)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as T
import Golem.Layout.Hyphenation
import System.Directory (doesFileExist)
import System.Environment (getArgs)
import System.Exit (die)
import System.FilePath ((</>))

main :: IO ()
main = do
  args <- getArgs
  case args of
    [generated, upstream] -> do
      rows <- T.lines <$> T.getContents
      _ <- foldM (check generated upstream) Map.empty rows
      print (length rows)
    _ -> die "usage: check-patterns generated-directory upstream-patterns-txt"

check :: FilePath -> FilePath -> Map.Map [Text] Patterns -> Text -> IO (Map.Map [Text] Patterns)
check generated upstream cache row = case T.splitOn "\t" row of
  [tag, origin, left, right, word, expected] -> do
    let key = [tag, origin, left, right]
    (model, updated) <- case Map.lookup key cache of
      Just model -> pure (model, cache)
      Nothing -> do
        let base = case origin of
              "generated" -> generated </> T.unpack tag
              _ -> upstream </> ("hyph-" <> T.unpack tag)
        rules <- readIfPresent (base <> ".pat.txt")
        exceptions <- readIfPresent (base <> ".hyp.txt")
        let model = withExceptions exceptions (parsePatterns (read (T.unpack left)) (read (T.unpack right)) rules)
        pure (model, Map.insert key model cache)
    let points = init (tail (scanl (+) 0 (map T.length (hyphenate model word))))
        actual = T.pack (intercalate "," (map show points))
    unless (actual == expected) (die (show (origin, tag, word, expected, actual)))
    pure updated
  _ -> die ("invalid check row: " <> show row)

readIfPresent :: FilePath -> IO Text
readIfPresent path = do
  exists <- doesFileExist path
  if exists then T.readFile path else pure ""
