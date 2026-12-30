{- | Colour parsing, xcolor default CMYK swatches, and colour mixing (root ADR
0642), of the tints of the plates for a swatch of plates (root ADR 0837).
-}
module Golem.Tikz.Color
  ( defaultSwatches,
    resolveColor,
    mixColor,
    noPlateMessage,
  )
where

import Data.Char (isDigit, isSpace)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.Drawing (PrintInks (..))
import Golem.Tikz.IR (CmykColor (..), TikzColor (..), processColor, tikzPlates)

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

{- | Resolve a TikZ colour expression: swatch name, {cmyk:...}, or name!p[!name2].
Returns Left (code, message) on error (G08814 undefined, G08815 unsupported
model, G08810 syntax, G08160 a mix the plates cannot have).
-}
resolveColor :: (Text -> Maybe TikzColor) -> Text -> Either (Text, Text) TikzColor
resolveColor lookupSwatch raw = case T.stripPrefix "{" t >>= T.stripSuffix "}" of
  Just inner -> processColor <$> parseBracedColor inner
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
      either (\why -> Left ("G08160", noPlateMessage t (nub (tikzPlates c1 <> tikzPlates c2)) why)) Right (mixColor c1 p c2)
    _ -> Left ("G08810", "TikZ の色指定の構文が正しくありません: " <> t)
  where
    t = T.strip raw
    lookupOne name =
      let k = T.strip name
       in case lookupSwatch k of
            Just c -> Right c
            Nothing -> case Map.lookup k defaultSwatches of
              Just c -> Right (processColor c)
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

-- | A percentage of a colour: of each plate of one of plates, with its overprint.
scaleColor :: TikzColor -> Rational -> TikzColor
scaleColor (TikzColor c inks) p =
  TikzColor (mixProcess c p (CmykColor 0 0 0 0)) (onPlates inks >>= \i -> Just i {piPlates = [(name, alternate, scaled p tint) | (name, alternate, tint) <- piPlates i]})
  where
    scaled part tint = round (fromIntegral tint * part)

{- | Two colours mixed. A process colour of no ink is the white of the paper,
which leaves a percentage of the other one. Two colours of plates are on the
plates of both, in the order of their names, each tint rounded once. A
colour of plates does not mix with another process colour, whatever the
percentage is, nor with one of another overprint (root ADR 0837): 'Left'
says why. The mix of two process colours has no overprint.
-}
mixColor :: TikzColor -> Rational -> TikzColor -> Either Text TikzColor
mixColor a@(TikzColor c1 inks1) p b@(TikzColor c2 inks2) = case (onPlates inks1, onPlates inks2) of
  (Nothing, Nothing) -> Right (processColor mixed)
  (Just _, Nothing)
    | paper c2 -> Right (scaleColor a p)
  (Nothing, Just _)
    | paper c1 -> Right (scaleColor b (1 - p))
  (Just i1, Just i2)
    | overprint i1 /= overprint i2 -> Left "オーバープリントの指定が違う色は混ぜられません"
    | otherwise -> Right (TikzColor mixed (Just i1 {piPlates = both (piPlates i1) (piPlates i2)}))
  _ -> Left "版の色とプロセスカラーは混ぜられません"
  where
    mixed = mixProcess c1 p c2
    paper c = c == CmykColor 0 0 0 0
    -- the mode is of no use without overprint
    overprint i = (piOverprintStroke i, piOverprintFill i, if piOverprintStroke i || piOverprintFill i then piOverprintMode i else 0)
    both xs ys =
      [ (name, alternate, round (tint :: Rational))
      | (name, (alternate, tint)) <- Map.toAscList (Map.unionWith (\(alternate, t) (_, t') -> (alternate, t + t')) (parts p xs) (parts (1 - p) ys))
      ]
    parts part plates = Map.fromList [(name, (alternate, fromIntegral tint * part)) | (name, alternate, tint) <- plates]

-- | The inks of a colour of plates; nothing for a process colour, whose overprint a mix does not keep.
onPlates :: Maybe PrintInks -> Maybe PrintInks
onPlates inks = case inks of
  Just i | not (null (piPlates i)) -> Just i
  _ -> Nothing

mixProcess :: CmykColor -> Rational -> CmykColor -> CmykColor
mixProcess (CmykColor c1 m1 y1 k1) p (CmykColor c2 m2 y2 k2) =
  let q = 1 - p
      mix a b = round (fromIntegral a * p + fromIntegral b * q)
   in CmykColor (mix c1 c2) (mix m1 m2) (mix y1 y2) (mix k1 k2)

{- | The message of G08160: what is painted, its plates, why they cannot have
it, and how to write it (root ADR 0837).
-}
noPlateMessage :: Text -> [Text] -> Text -> Text
noPlateMessage what plates why =
  "版で表せない塗りです: " <> what <> "（版 " <> T.intercalate "、" plates <> "、" <> why <> "）。gold!50 のように、スウォッチの濃度で書きます"
