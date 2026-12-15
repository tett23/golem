{-# LANGUAGE OverloadedStrings #-}

import Control.Monad (forM_, unless)
import qualified Data.Text as T
import qualified Data.Text.IO as T
import Golem.Layout.Hyphenation (hyphenate, parsePatterns)
import System.Environment (getArgs)
import System.FilePath ((</>))

main :: IO ()
main = do
  [directory] <- getArgs
  lexique <- parsePatterns 2 2 <$> T.readFile (directory </> "Lexique.pat.txt")
  lexik <- parsePatterns 2 2 <$> T.readFile (directory </> "LeXiK.pat.txt")
  rows <- T.lines <$> T.getContents
  forM_ rows $ \row -> case T.splitOn "\t" row of
    [word, expected] -> do
      let breaks model = drop 1 (scanl (+) 0 (map T.length (hyphenate model word)))
          internal model = filter (< T.length word) (breaks model)
          common = filter (`elem` internal lexik) (internal lexique)
          actual = T.intercalate "," (map (T.pack . show) common)
      unless (actual == expected) (fail (show (word, expected, actual)))
    _ -> fail (show row)
  print (length rows)
