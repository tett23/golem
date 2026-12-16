{- | The tables of an input font for G09112 (root ADR 0676): the table
directory of the face (tags, ranges, overlaps, checksums), the tables that
other tables count (head, maxp, cmap, hhea, hmtx, vhea, vmtx) and the
outlines of TrueType (loca, glyf and the references of composite glyphs).
A pure reading of the bytes: it finds no system font and runs no command.
-}
module Golem.Preflight.FontTables
  ( TableProblem (..),
    Verification (..),
    tableProblems,
    embeddedSfntProblems,
    fontTables,
    u8,
    u16,
    i16,
    u32,
  )
where

import Data.Bits (shiftL, testBit, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.List (nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import Golem.Pdf (sha256)
import Golem.Preflight.Rules (Level (..), Rules (..))
import Golem.Syntax
import Golem.Syntax.Text (tshow)

-- | A finding broke a rule, or the rule could not be judged (root ADR 0676).
data Verification = Violation | Unchecked
  deriving stock (Eq, Ord, Show)

-- | One problem of a table: which table, why, and the values expected and found when there are.
data TableProblem = TableProblem
  { tpVerification :: !Verification,
    tpTable :: !Text,
    tpReason :: !Text,
    tpExpected :: !(Maybe Text),
    tpActual :: !(Maybe Text)
  }
  deriving stock (Eq, Ord, Show)

-- | A table record of the directory: the tag, the checksum, the offset and the length.
data Record = Record {rTag :: !Text, rSum :: !Word32, rOffset :: !Int, rLength :: !Int}

u8 :: ByteString -> Int -> Maybe Int
u8 b o = if o >= 0 && o < BS.length b then Just (fromIntegral (BS.index b o)) else Nothing

u16 :: ByteString -> Int -> Maybe Int
u16 b o = (\h l -> h `shiftL` 8 .|. l) <$> u8 b o <*> u8 b (o + 1)

i16 :: ByteString -> Int -> Maybe Int
i16 b o = (\v -> if v >= 0x8000 then v - 0x10000 else v) <$> u16 b o

u32 :: ByteString -> Int -> Maybe Int
u32 b o = (\h l -> h `shiftL` 16 .|. l) <$> u16 b o <*> u16 b (o + 2)

violation :: Text -> Text -> TableProblem
violation table reason = TableProblem Violation table reason Nothing Nothing

mismatch :: Text -> Text -> Text -> Text -> TableProblem
mismatch table reason expected actual = TableProblem Violation table reason (Just expected) (Just actual)

{- | The problems of the tables of the first face of a font, in the order of
the tables and their reasons; a collection is read at its first face, and
the tables its faces share are not duplicates.
-}
tableProblems :: ByteString -> [TableProblem]
tableProblems = sfntProblems ["head", "maxp", "cmap", "hhea", "hmtx"]

-- | Table problems for an embedded FontFile2 TrueType subset (G09113, root ADR 0676): requires head, hhea, hmtx, maxp, loca, glyf without cmap.
embeddedSfntProblems :: ByteString -> [TableProblem]
embeddedSfntProblems = sfntProblems ["head", "maxp", "hhea", "hmtx", "loca", "glyf"]

sfntProblems :: [Text] -> ByteString -> [TableProblem]
sfntProblems requiredTables font = nub (sortOn (\p -> (tpTable p, tpReason p)) (maybe [violation "directory" "表の一覧を読めません"] fromDirectory directory))
  where
    directory = do
      start <- if BS.take 4 font == "ttcf" then u32 font 12 else Just 0
      version <- u32 font start
      n <- u16 font (start + 4)
      if version `notElem` [0x00010000, 0x4F54544F, 0x74727565] || BS.length font < start + 12 + 16 * n
        then Nothing
        else mapM (record start) [0 .. n - 1]
    record start k = do
      let o = start + 12 + 16 * k
      Record (TE.decodeLatin1 (BS.take 4 (BS.drop o font))) . fromIntegral <$> u32 font (o + 4) <*> u32 font (o + 8) <*> u32 font (o + 12)
    fromDirectory rs = directoryProblems font rs <> contentProblemsWith requiredTables font (Map.fromList [(rTag r, r) | r <- rs, inside r])
    inside r = rOffset r + rLength r <= BS.length font

-- | Duplicate tags, tables outside the file, tables that overlap, and checksums.
directoryProblems :: ByteString -> [Record] -> [TableProblem]
directoryProblems font rs =
  [violation t "同じタグの表が二つ以上あります" | t <- Map.keys (Map.filter (> (1 :: Int)) (Map.fromListWith (+) [(rTag r, 1) | r <- rs]))]
    <> [mismatch (rTag r) "表がファイルの外にあります" (tshow (BS.length font)) (tshow (rOffset r + rLength r)) | r <- rs, rOffset r + rLength r > BS.length font]
    <> [ violation (rTag a) ("表が " <> rTag b <> " と重なります")
       | (a, b) <- zip sorted (drop 1 sorted),
         rLength a > 0,
         rLength b > 0,
         rOffset a + rLength a > rOffset b
       ]
    <> [ mismatch (rTag r) "チェックサムが合いません" (hex (rSum r)) (hex actual)
       | r <- rs,
         rOffset r + rLength r <= BS.length font,
         let actual = checksum (rTag r) (BS.take (rLength r) (BS.drop (rOffset r) font)),
         actual /= rSum r
       ]
  where
    sorted = sortOn rOffset [r | r <- rs, rOffset r + rLength r <= BS.length font]
    hex w = TE.decodeLatin1 (BL.toStrict (B.toLazyByteString (B.word32HexFixed w)))

-- | The checksum of a table: the sum of its words, with checkSumAdjustment of head as zero.
checksum :: Text -> ByteString -> Word32
checksum tag bytes = sum [fromIntegral (fromMaybe 0 (u32 padded o)) | o <- [0, 4 .. BS.length padded - 4]]
  where
    zeroed = if tag == "head" && BS.length bytes >= 12 then BS.take 8 bytes <> BS.replicate 4 0 <> BS.drop 12 bytes else bytes
    padded = zeroed <> BS.replicate ((4 - BS.length zeroed `mod` 4) `mod` 4) 0

-- | The tables that count one another.
contentProblemsWith :: [Text] -> ByteString -> Map.Map Text Record -> [TableProblem]
contentProblemsWith requiredTables font tables =
  [violation t "表がありません" | t <- requiredTables, not (Map.member t tables)]
    <> maybe [] headProblems (table "head")
    <> metricsProblems "hhea" "hmtx" 34
    <> verticalProblems
    <> maybe [] cmapProblems ((,) <$> table "cmap" <*> numGlyphs)
    <> outlineProblems
  where
    table t = (\r -> BS.take (rLength r) (BS.drop (rOffset r) font)) <$> Map.lookup t tables
    numGlyphs = table "maxp" >>= \m -> u16 m 4
    headProblems h =
      [mismatch "head" "unitsPerEm が 16 から 16384 の外です" "16..16384" (tshow upem) | Just upem <- [u16 h 18], upem < 16 || upem > 16384]
        <> [mismatch "head" "indexToLocFormat が 0 でも 1 でもありません" "0 or 1" (tshow f) | Just f <- [i16 h 50], f /= 0 && f /= 1]
    -- hhea and hmtx, or vhea and vmtx: the long metrics and the side bearings left
    metricsProblems header body at = case (table header, table body, numGlyphs) of
      (Just hd, Just bd, Just n) -> case u16 hd at of
        Nothing -> [violation header "表が短すぎます"]
        Just longs
          | longs < 1 || longs > n -> [mismatch header "長いメトリクスの個数がグリフの数と合いません" ("1.." <> tshow n) (tshow longs)]
          | BS.length bd < 4 * longs + 2 * (n - longs) -> [mismatch body "表が短すぎます" (tshow (4 * longs + 2 * (n - longs))) (tshow (BS.length bd))]
          | otherwise -> []
      _ -> []
    verticalProblems = case (Map.member "vhea" tables, Map.member "vmtx" tables) of
      (True, False) -> [violation "vmtx" "vhea があるのに vmtx がありません"]
      (False, True) -> [violation "vhea" "vmtx があるのに vhea がありません"]
      (True, True) -> metricsProblems "vhea" "vmtx" 34
      (False, False) -> []
    outlineProblems = case (table "glyf", table "loca", table "head", numGlyphs) of
      (Nothing, Nothing, _, _) -> []
      (Just _, Nothing, _, _) -> [violation "loca" "glyf があるのに loca がありません"]
      (Nothing, Just _, _, _) -> [violation "glyf" "loca があるのに glyf がありません"]
      (Just glyf, Just loca, Just h, Just n) -> glyfProblems glyf loca (i16 h 50 == Just 1) n
      _ -> []

-- | The glyph ids that cmap maps to, in the subtables of formats 4 and 12, against the number of glyphs.
cmapProblems :: (ByteString, Int) -> [TableProblem]
cmapProblems (cmap, n) = case u16 cmap 2 of
  Nothing -> [violation "cmap" "表が短すぎます"]
  Just count ->
    take
      1
      [ mismatch "cmap" "対応先のグリフがありません" ("<" <> tshow n) (tshow g)
      | o <- nub (mapMaybe (\k -> u32 cmap (4 + 8 * k + 4)) [0 .. count - 1]),
        g <- targets (BS.drop o cmap),
        g >= n
      ]
  where
    targets sub = case u16 sub 0 of
      Just 4 -> format4 sub
      Just 12 -> format12 sub
      _ -> []
    format4 sub = fromMaybe [] $ do
      segs <- (`div` 2) <$> u16 sub 6
      pure
        [ g
        | s <- [0 .. segs - 1],
          let rangeAt = 16 + 6 * segs + 2 * s,
          Just end <- [u16 sub (14 + 2 * s)],
          Just start <- [u16 sub (16 + 2 * segs + 2 * s)],
          Just delta <- [u16 sub (16 + 4 * segs + 2 * s)],
          Just range <- [u16 sub rangeAt],
          c <- [start .. end],
          c /= 0xFFFF,
          Just g <-
            [ if range == 0
                then Just ((c + delta) .&. 0xFFFF)
                else u16 sub (rangeAt + range + 2 * (c - start)) >>= \raw -> Just (if raw == 0 then 0 else (raw + delta) .&. 0xFFFF)
            ]
        ]
    format12 sub = fromMaybe [] $ do
      groups <- u32 sub 12
      pure [g | k <- [0 .. min groups 1000000 - 1], Just s <- [u32 sub (16 + 12 * k)], Just e <- [u32 sub (20 + 12 * k)], Just g0 <- [u32 sub (24 + 12 * k)], let g = g0 + (e - s), e >= s]

{- | loca and glyf: the number of offsets, their order, the end of glyf, and
the components of composite glyphs, which must exist and form no cycle.
-}
glyfProblems :: ByteString -> ByteString -> Bool -> Int -> [TableProblem]
glyfProblems glyf loca long n
  | BS.length loca < (n + 1) * width = [mismatch "loca" "項目の数がグリフの数と合いません" (tshow ((n + 1) * width)) (tshow (BS.length loca))]
  | or (zipWith (>) offsets (drop 1 offsets)) = [violation "loca" "位置が減っています"]
  | last offsets > BS.length glyf = [mismatch "glyf" "loca の最後の位置が glyf の外です" (tshow (BS.length glyf)) (tshow (last offsets))]
  | otherwise =
      [mismatch "glyf" "複合グリフの部品がありません" ("<" <> tshow n) (tshow c) | c <- take 1 [c | cs <- Map.elems components, c <- cs, c >= n]]
        <> [violation "glyf" ("複合グリフの部品が循環しています: グリフ " <> tshow g) | g <- take 1 cyclic]
  where
    width = if long then 4 else 2
    offsets = [fromMaybe 0 (if long then u32 loca (4 * k) else (* 2) <$> u16 loca (2 * k)) | k <- [0 .. n]]
    glyph k = BS.take (offsets !! (k + 1) - offsets !! k) (BS.drop (offsets !! k) glyf)
    components = Map.fromList [(k, cs) | k <- [0 .. n - 1], let cs = componentsOf (glyph k), not (null cs)]
    cyclic = [g | g <- Map.keys components, reaches g Set.empty (Map.findWithDefault [] g components)]
    reaches target seen = \case
      [] -> False
      c : rest
        | c == target -> True
        | c `Set.member` seen -> reaches target seen rest
        | otherwise -> reaches target (Set.insert c seen) (Map.findWithDefault [] c components <> rest)

-- | The glyph ids of the components of a composite glyph; none for a simple glyph.
componentsOf :: ByteString -> [Int]
componentsOf g = case i16 g 0 of
  Just contours | contours < 0 -> go 10
  _ -> []
  where
    go o = case (u16 g o, u16 g (o + 2)) of
      (Just flags, Just c) ->
        let args = if testBit flags 0 then 4 else 2
            scale
              | testBit flags 3 = 2
              | testBit flags 6 = 4
              | testBit flags 7 = 8
              | otherwise = 0
         in c : (if testBit flags 5 then go (o + 4 + args + scale) else [])
      _ -> []

{- | G09112: the problems of the tables of each font embedded, once per
content (its SHA-256) in the order of the fonts, at style.toml. A font
that cannot be read is unchecked.
-}
fontTables :: Rules -> SrcSpan -> [(Text, Maybe ByteString)] -> [Diagnostic]
fontTables r sp fonts =
  concat
    [ [(diagnostic "G09112" sev sp (message path p)) {diagFacts = facts path digest p} | p <- problems]
    | Just sev <- [severity (ruFontTables r)],
      (path, digest, problems) <- unique
    ]
  where
    -- one entry per content, at the first font of it
    unique = map snd (sortOn fst (Map.elems (Map.fromListWith (\_ earlier -> earlier) [(if T.null digest then "path:" <> path else digest, (i, (path, digest, ps))) | (i, (path, input)) <- zip [0 :: Int ..] fonts, let (digest, ps) = judge input])))
    judge = \case
      Nothing -> ("", [TableProblem Unchecked "directory" "フォントのファイルを読めません" Nothing Nothing])
      Just bytes -> (hexDigest bytes, tableProblems bytes)
    hexDigest = TE.decodeLatin1 . BL.toStrict . B.toLazyByteString . B.byteStringHex . sha256
    severity = \case
      LevelError -> Just Error
      LevelWarning -> Just Warning
      LevelOff -> Nothing
    message path p =
      (if tpVerification p == Unchecked then "フォントの表を確かめられません: " else "フォントの表が壊れています: ")
        <> path
        <> " の "
        <> tpTable p
        <> "（"
        <> tpReason p
        <> maybe "" (\(e, a) -> "、期待 " <> e <> "、実際 " <> a) ((,) <$> tpExpected p <*> tpActual p)
        <> "）"
    facts path digest p =
      [ ("verification", FactText (if tpVerification p == Unchecked then "unchecked" else "violation")),
        ("stage", FactText "input"),
        ("font", FactText path),
        ("table", FactText (tpTable p)),
        ("reason", FactText (tpReason p))
      ]
        <> [("font-sha256", FactText digest) | not (T.null digest)]
        <> [("face-index", FactInt 0)]
        <> [("expected", FactText e) | Just e <- [tpExpected p]]
        <> [("actual", FactText a) | Just a <- [tpActual p]]
