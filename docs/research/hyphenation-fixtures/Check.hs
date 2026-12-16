{-# LANGUAGE GHC2021, OverloadedStrings #-}

import Control.Monad (unless)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as T
import Golem.Layout.Hyphenation
import System.Exit (die)

main :: IO ()
main = do
  rows <- T.lines <$> T.getContents
  mapM_ (check . T.splitOn "\t") rows
  print (length rows)

check :: [Text] -> IO ()
check [family, word, expected, left, right, patterns, bundled, book, file] = do
  let base = withExceptions bundled (parsePatterns (read (T.unpack left)) (read (T.unpack right)) patterns)
      layered = overExceptions (T.words file) (overExceptions (T.words book) base)
      parts = T.splitOn "-" expected
      actual = hyphenate layered word
  unless (actual == parts) (die (show (family, word, parts, actual)))
check row = die (show row)
