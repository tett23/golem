-- | Colour parsing, xcolor default CMYK swatches, and colour mixing (root ADR 0642).
module Golem.Tikz.Color
  ( defaultSwatches,
    resolveColor,
    mixColor,
  )
where

import Data.Char (isDigit, isSpace)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.IR (CmykColor (..))

-- | Default CMYK swatches for the 19 xcolor base names (0..10000 = 0%..100%).
defaultSwatches :: Map Text CmykColor
defaultSwatches =
  Map.fromList
    [ ("red", CmykColor 0 10000 10000 0),
      ("green", CmykColor 10000 0 10000 0),
      ("blue", CmykColor 10000 10000 0 0),
      ("cyan", CmykColor 10000 0 0 0),
      ("magenta", CmykColor 0 10000 0 0),
      ("yellow", CmykColor 0 0 10000 0),
      ("black", CmykColor 0 0 0 10000),
      ("gray", CmykColor 0 0 0 5000),
      ("white", CmykColor 0 0 0 0),
      ("darkgray", CmykColor 0 0 0 7500),
      ("lightgray", CmykColor 0 0 0 2500),
      ("brown", CmykColor 0 5000 7500 5000),
      ("lime", CmykColor 2500 0 10000 0),
      ("olive", CmykColor 0 0 10000 5000),
      ("orange", CmykColor 0 5000 10000 0),
      ("pink", CmykColor 0 2500 2500 0),
      ("purple", CmykColor 0 7500 2500 2500),
      ("teal", CmykColor 10000 0 5000 5000),
      ("violet", CmykColor 5000 10000 0 0)
    ]

-- | Resolve a TikZ colour expression: swatch name, {cmyk:...}, or name!p[!name2].
-- Returns Left (code, message) on error (G08814 undefined, G08815 unsupported model, G08810 syntax).
resolveColor :: (Text -> Maybe CmykColor) -> Text -> Either (Text, Text) CmykColor
resolveColor lookupSwatch raw = case T.stripPrefix "{" t >>= T.stripSuffix "}" of
  Just inner -> parseBracedColor inner
  Nothing -> case T.splitOn "!" t of
    [name] -> lookupOne name
    [name, pct] -> do
      c <- lookupOne name
      p <- parsePercent pct
      pure (scaleColor c p)
    [name1, pct, name2] -> do
      c1 <- lookupOne name1
      c2 <- lookupOne name2
      p <- parsePercent pct
      pure (mixColor c1 p c2)
    _ -> Left ("G08810", "TikZ の色指定の構文が正しくありません: " <> t)
  where
    t = T.strip raw
    lookupOne name =
      let k = T.strip name
       in case lookupSwatch k of
            Just c -> Right c
            Nothing -> case Map.lookup k defaultSwatches of
              Just c -> Right c
              Nothing -> Left ("G08814", "未定義の色です: " <> k)

parseBracedColor :: Text -> Either (Text, Text) CmykColor
parseBracedColor inner = case T.breakOn ":" (T.strip inner) of
  (model, rest)
    | T.null rest -> Left ("G08810", "色の模型がありません: " <> inner)
    | T.toLower (T.strip model) == "cmyk" -> parseCmykSpec (T.drop 1 rest)
    | otherwise -> Left ("G08815", "TikZ では CMYK 以外の色模型は使えません: " <> T.strip model)

parseCmykSpec :: Text -> Either (Text, Text) CmykColor
parseCmykSpec spec = do
  let parts = filter (not . T.null) (map T.strip (T.splitOn ";" spec))
  pairs <- mapM parseComponent parts
  case pairs of
    [("cyan", c), ("magenta", m), ("yellow", y), ("black", k)] ->
      Right (CmykColor c m y k)
    _ -> Left ("G08810", "cmyk 指定は cyan, magenta, yellow, black の順で 4 成分を書きます: " <> spec)
  where
    parseComponent p = case map T.strip (T.splitOn "," p) of
      [name, valTxt] -> do
        q <- parseUnitRational valTxt
        pure (T.toLower name, round (q * 10000))
      _ -> Left ("G08810", "cmyk 成分の構文が正しくありません: " <> p)

parseUnitRational :: Text -> Either (Text, Text) Rational
parseUnitRational raw =
  let s = T.unpack (T.strip raw)
   in case break (== '.') s of
        (iStr, [])
          | not (null iStr) && all isDigit iStr ->
              let q = (read iStr :: Integer) % 1
               in checkRange q
        (iStr, '.' : fStr)
          | all isDigit iStr && all isDigit fStr && not (null iStr && null fStr) ->
              let iVal = if null iStr then 0 else read iStr :: Integer
                  fVal = if null fStr then 0 else read fStr :: Integer
                  denom = 10 ^ length fStr
                  q = (iVal * denom + fVal) % denom
               in checkRange q
        _ -> Left ("G08810", "CMYK 成分は 0 以上 1 以下の十進数で書きます: " <> raw)
  where
    checkRange q
      | q >= 0 && q <= 1 = Right q
      | otherwise = Left ("G08816", "CMYK 成分が 0..1 の範囲外です: " <> raw)

parsePercent :: Text -> Either (Text, Text) Rational
parsePercent raw =
  let s = T.unpack (T.filter (not . isSpace) raw)
   in case break (== '.') s of
        (iStr, [])
          | not (null iStr) && all isDigit iStr -> check ((read iStr :: Integer) % 100)
        (iStr, '.' : fStr)
          | all isDigit iStr && all isDigit fStr && not (null iStr && null fStr) ->
              let iVal = if null iStr then 0 else read iStr :: Integer
                  fVal = if null fStr then 0 else read fStr :: Integer
                  denom = 10 ^ length fStr
               in check (((iVal * denom + fVal) % denom) / 100)
        _ -> Left ("G08810", "色の混合比が数ではありません: " <> raw)
  where
    check q
      | q >= 0 && q <= 1 = Right q
      | otherwise = Left ("G08816", "色の混合比が 0..100 の範囲外です: " <> raw)

scaleColor :: CmykColor -> Rational -> CmykColor
scaleColor (CmykColor c m y k) p =
  CmykColor
    (round (fromIntegral c * p))
    (round (fromIntegral m * p))
    (round (fromIntegral y * p))
    (round (fromIntegral k * p))

mixColor :: CmykColor -> Rational -> CmykColor -> CmykColor
mixColor (CmykColor c1 m1 y1 k1) p (CmykColor c2 m2 y2 k2) =
  let q = 1 - p
      mix a b = round (fromIntegral a * p + fromIntegral b * q)
   in CmykColor (mix c1 c2) (mix m1 m2) (mix y1 y2) (mix k1 k2)
