{-# LANGUAGE OverloadedStrings #-}
-- | Compare the grammars with skylighting, character by character.
-- compare DIR LANG...   prints the counts; dump LANG FILE prints tokens.
module Main (main) where

import Control.Monad
import Data.Char (isSpace)
import qualified Data.Map.Strict as M
import Data.List (sortOn)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as T
import Hl.All
import Hl.Token
import qualified Skylighting as S
import System.Directory
import System.Environment
import Text.Printf

old :: Text -> Text -> Maybe [(S.TokenType, Text)]
old l s = do
  syn <- S.lookupSyntax l S.defaultSyntaxMap
  ls <- either (const Nothing) Just (S.tokenize (S.TokenizerConfig S.defaultSyntaxMap False) syn s)
  pure (concat ls)

-- The four kinds that the books colour (the measure of the draft of ADR 0856).
g4o :: S.TokenType -> Text
g4o t = case t of
  S.KeywordTok -> "keyword"; S.ControlFlowTok -> "keyword"; S.ImportTok -> "keyword"
  S.DataTypeTok -> "data-type"
  S.StringTok -> "string"; S.CharTok -> "string"; S.VerbatimStringTok -> "string"; S.SpecialStringTok -> "string"; S.SpecialCharTok -> "string"
  S.CommentTok -> "comment"; S.DocumentationTok -> "comment"; S.AnnotationTok -> "comment"; S.CommentVarTok -> "comment"
  _ -> "-"

g4n :: Kind -> Text
g4n k = case k of
  Keyword -> "keyword"; ControlFlow -> "keyword"; Import -> "keyword"
  DataType -> "data-type"
  String' -> "string"; Char' -> "string"; VerbatimString -> "string"; SpecialChar -> "string"
  Comment -> "comment"; Documentation -> "comment"; Annotation -> "comment"
  _ -> "-"

main :: IO ()
main = getArgs >>= \args -> case args of
  ("dump" : l : f : _) -> T.readFile f >>= mapM_ print . highlight (T.pack l)
  ("time" : which : l : f : ks) -> do
    s <- T.readFile f
    let k = maybe 1 id (case ks of (x : _) -> Just (read x); _ -> Nothing) :: Int
        t = T.concat (replicate k s)
    print (T.length t, if which == "old" then maybe 0 (sum . map (T.length . snd)) (old (T.pack l) t) else sum (map (T.length . snd) (highlight (T.pack l) t)))
  ("raw" : dir : l : _) -> do
    fs <- listDirectory (dir <> "/" <> l)
    ms <- forM fs $ \f -> do
      s <- T.readFile (dir <> "/" <> l <> "/" <> f)
      let chars ts = [k | (k, t) <- ts, c <- T.unpack t, not (isSpace c)]
          m = M.fromListWith (+) (zip (zip (maybe [] (chars . map (\(k, t) -> (show k, t))) (old (T.pack l) s)) (chars [(show k, t) | (k, t) <- highlight (T.pack l) s])) (repeat (1 :: Int)))
      pure $! m
    forM_ (take 25 (sortOn (negate . snd) (M.toList (M.unionsWith (+) ms)))) $ \((a, b), c) -> putStrLn (a <> " > " <> b <> " " <> show c)
  (dir : langs) -> forM_ langs $ \l -> do
    fs <- listDirectory (dir <> "/" <> l)
    rs <- forM fs $ \f -> do
      s <- T.readFile (dir <> "/" <> l <> "/" <> f)
      let n = highlight (T.pack l) s
      when (T.concat (map snd n) /= s) (putStrLn ("LOST TEXT " <> l <> "/" <> f))
      let chars g ts = [(c, g k) | (k, t) <- ts, c <- T.unpack t, not (isSpace c)]
      case old (T.pack l) s of
        Nothing -> putStrLn ("no old " <> f) >> pure (0, 0, M.empty)
        Just o -> do
          let a = chars g4o o; b = chars g4n n
          when (map fst a /= map fst b) (putStrLn ("text differs " <> f))
          let same = length (filter id (zipWith (==) a b))
          pure (length a, same, M.fromListWith (+) [((x, y), 1 :: Int) | ((_, x), (_, y)) <- zip a b, x /= y])
    let tot = sum [x | (x, _, _) <- rs]; sm = sum [x | (_, x, _) <- rs]
    printf "%-10s blocks %4d chars %8d same %5.1f%%  " l (length rs) tot (100 * fromIntegral sm / fromIntegral (max 1 tot) :: Double)
    putStrLn (unwords [T.unpack (x <> ">" <> y) <> "=" <> show c | ((x, y), c) <- take 7 (sortOn (negate . snd) (M.toList (M.unionsWith (+) [m | (_, _, m) <- rs])))])
  _ -> pure ()
