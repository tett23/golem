{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (unless)
import Data.Char (digitToInt)
import Data.Ratio ((%))
import Data.Text qualified as T
import Golem.Doc.FigureWidth (FigureWidth (..), parseFigureWidth)
import Golem.Length (Sp (..))

-- | `DecimalWidth.value` and `decimal`: the digits and the fraction as
-- numerator and denominator, or nothing.
value :: String -> Integer
value = foldl (\acc d -> acc * 10 + toInteger (digitToInt d)) 0

decimal :: String -> Maybe String -> Maybe (Integer, Integer)
decimal i f = case (i, f) of
  ([], _) -> Nothing
  (_, Just []) -> Nothing
  (_, Nothing) -> Just (value i, 1)
  (_, Just ds) -> Just (value (i <> ds), 10 ^ length ds)

-- | `UnitsFrame.toSp` with Haskell's `round`.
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

-- | The width the model reads; a width of 0 is not a width.
model :: String -> Maybe String -> String -> Maybe FigureWidth
model i f unit = do
  (n, d) <- decimal i f
  w <- case (unit, spPer unit) of
    (_, Just (a, b)) -> Just (WidthLength (Sp (roundHalfEven (n * a) (d * b))))
    ("zw", _) -> Just (WidthZw (n % d))
    ("%", _) -> Just (WidthPercent (n % d))
    _ -> Nothing
  if positive w then Just w else Nothing
  where
    positive = \case
      WidthLength s -> s > 0
      WidthZw r -> r > 0
      WidthPercent r -> r > 0

main :: IO ()
main = do
  let ints = ["", "0", "1", "7", "12", "007", "250", "1016"]
      fracs = [Nothing, Just "", Just "0", Just "5", Just "50", Just "25", Just "125", Just "0001", Just "99999"]
      units = ["pt", "mm", "in", "Q", "H", "zw", "%", "cm", ""]
      cases = [(i, f, u) | i <- ints, f <- fracs, u <- units]
      text (i, f, u) = T.pack (i <> maybe "" ("." <>) f <> u)
      mismatches = [(text c, parseFigureWidth (text c), model i f u) | c@(i, f, u) <- cases, parseFigureWidth (text c) /= model i f u]
      -- a trailing zero of the fraction never changes a width
      zeros = [c | c@(i, Just f, u) <- cases, not (null i), not (null f), parseFigureWidth (text c) /= parseFigureWidth (text (i, Just (f <> "0"), u))]
      accepted = length [() | c <- cases, Just _ <- [parseFigureWidth (text c)]]
  unless (null mismatches) (error ("parseFigureWidth differs: " <> show (take 3 mismatches)))
  unless (null zeros) (error ("a trailing zero changed a width: " <> show (take 3 zeros)))
  putStrLn ("root ADR 0352 I5: parseFigureWidth " <> show (length cases) <> " texts (" <> show accepted <> " widths) follow DecimalWidth; trailing zeros keep every width")
