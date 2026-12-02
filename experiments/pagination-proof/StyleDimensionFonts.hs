{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (unless)
import Data.Char (isDigit, ord)
import Data.Ratio ((%))
import Data.Text qualified as T
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (Dim (..), dimToSp, parseDim, parseSignedDim)

-- | `StyleDimension.isSpace`: the ASCII controls 9 to 13, the space, and the Unicode spaces.
isSpaceModel :: Char -> Bool
isSpaceModel c =
  let n = ord c
   in n == 32 || (9 <= n && n <= 13) || n == 0xa0 || n == 0x1680 || (0x2000 <= n && n <= 0x200a) || n == 0x202f || n == 0x205f || n == 0x3000

isDigitModel :: Char -> Bool
isDigitModel = isDigit

strip :: String -> String
strip = reverse . dropWhile isSpaceModel . reverse . dropWhile isSpaceModel

splitDot :: String -> [String]
splitDot = \case
  [] -> [[]]
  '.' : cs -> [] : splitDot cs
  c : cs -> case splitDot cs of
    g : gs -> (c : g) : gs
    [] -> [[c]]

value :: String -> Integer
value = foldl (\acc d -> acc * 10 + toInteger (ord d - 48)) 0

decimal :: String -> Maybe (Integer, Integer)
decimal num = case splitDot num of
  [i] | not (null i) -> Just (value i, 1)
  [i, f] | not (null i), not (null f) -> Just (value (i <> f), 10 ^ length f)
  _ -> Nothing

roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven a b
  | 2 * r < b = q
  | b < 2 * r = q + 1
  | even q = q
  | otherwise = q + 1
  where
    (q, r) = a `divMod` b

spPer :: String -> Maybe (Integer, Integer)
spPer = \case
  "pt" -> Just (65536, 1)
  "in" -> Just (4718592, 1)
  "mm" -> Just (47185920, 254)
  "Q" -> Just (47185920, 1016)
  "H" -> Just (47185920, 1016)
  _ -> Nothing

-- | `StyleDimension.Dim`: an absolute length in sp, or `n / d` zw.
data ModelDim = MAbs Integer | MZw Integer Integer
  deriving stock (Eq, Show)

core :: String -> Maybe ModelDim
core s
  | s == "0" || s == "-0" = Just (MAbs 0)
  | otherwise = do
      let (num, unit) = span (\c -> isDigitModel c || c == '.') s
      (n, d) <- decimal num
      case (unit, spPer unit) of
        (_, Just (a, b)) -> Just (MAbs (roundHalfEven (n * a) (d * b)))
        ("zw", _) -> Just (MZw n d)
        _ -> Nothing

modelDim :: String -> Maybe ModelDim
modelDim = core . strip

neg :: ModelDim -> ModelDim
neg = \case
  MAbs x -> MAbs (negate x)
  MZw n d -> MZw (negate n) d

modelSigned :: String -> Maybe ModelDim
modelSigned s = case strip s of
  '-' : rest
    | take 1 rest == "-" || any isSpaceModel (take 1 rest) -> Nothing
    | otherwise -> neg <$> modelDim rest
  _ -> modelDim s

-- | `StyleDimension.zwSp`, symmetric about zero.
zwSp :: Integer -> Integer -> Integer -> Integer
zwSp fs n d
  | 0 <= n = roundHalfEven (n * fs) d
  | otherwise = negate (roundHalfEven (negate n * fs) d)

modelSp :: Integer -> ModelDim -> Integer
modelSp fs = \case
  MAbs s -> s
  MZw n d -> zwSp fs n d

same :: Maybe ModelDim -> Maybe Dim -> Bool
same m e = case (m, e) of
  (Nothing, Nothing) -> True
  (Just (MAbs s), Just (Abs (Sp s'))) -> s == s'
  (Just (MZw n d), Just (Zw r)) -> n % d == r
  _ -> False

main :: IO ()
main = do
  let nums = ["", "0", "00", "1", "007", "13", "10.5", "10.50", "0.125", "2.0", ".5", "5.", "1.2.3", "\xff11\&3", "1\x0663", "0.0"]
      units = ["pt", "in", "mm", "Q", "H", "zw", "cm", "%", "", "q", " Q"]
      pads = ["", " ", "\x3000", "\t", "\x2003", "\x200b"]
      signs = ["", "-", "--", "- ", "+", "-\x3000"]
      sizes = [0, 655360, 851968, 1000001]
      texts = [p <> s <> n <> u <> p | n <- nums, u <- units, p <- pads, s <- signs]
      plain = [t | t <- texts, not (same (modelDim t) (parseDim (T.pack t)))]
      signed = [t | t <- texts, not (same (modelSigned t) (parseSignedDim (T.pack t)))]
      inSp = [(t, fs) | t <- texts, fs <- sizes, Just m <- [modelSigned t], Just e <- [parseSignedDim (T.pack t)], modelSp fs m /= unSp (dimToSp (Sp fs) e)]
      negated = [(t, fs) | t <- texts, take 1 (strip t) /= "-", fs <- sizes, Just m <- [modelSigned ('-' : t)], Just p <- [modelDim t], modelSp fs m /= negate (modelSp fs p)]
      accepted = length [() | t <- texts, Just _ <- [parseDim (T.pack t)]]
      acceptedSigned = length [() | t <- texts, Just _ <- [parseSignedDim (T.pack t)]]
  unless (null plain) (error ("parseDim differs: " <> show (take 3 plain)))
  unless (null signed) (error ("parseSignedDim differs: " <> show (take 3 signed)))
  unless (null inSp) (error ("dimToSp differs: " <> show (take 3 inSp)))
  unless (null negated) (error ("a minus did not negate the length: " <> show (take 3 negated)))
  unless (accepted > 0 && accepted < length texts) (error "the texts do not cover both dimensions and others")
  putStrLn ("root ADR 0352 I5: parseDim and parseSignedDim " <> show (length texts) <> " texts (" <> show accepted <> " and " <> show acceptedSigned <> " dimensions) follow StyleDimension; dimToSp at " <> show (length sizes) <> " sizes")
