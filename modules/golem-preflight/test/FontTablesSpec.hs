{- | The tables of the input fonts, G09112 (root ADR 0676): a TrueType font
made here table by table, then broken one table at a time.
-}
module FontTablesSpec (tests, sfnt, tablesOf, glyphs) where

import Data.Bits (shiftR, (.&.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Word (Word32, Word8)
import Golem.Preflight.FontTables hiding (u16, u32)
import Golem.Preflight.Rules
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

u16 :: Int -> ByteString
u16 v = BS.pack [fromIntegral (v `shiftR` 8 .&. 0xFF), fromIntegral (v .&. 0xFF)]

u32 :: Int -> ByteString
u32 v = u16 (v `shiftR` 16 .&. 0xFFFF) <> u16 (v .&. 0xFFFF)

zeros :: Int -> ByteString
zeros n = BS.replicate n (0 :: Word8)

-- | The sum of the words of a table, padded, with checkSumAdjustment of head as zero.
sumOf :: ByteString -> ByteString -> Int
sumOf tag bytes = fromIntegral (sum [word (BS.drop o padded) | o <- [0, 4 .. BS.length padded - 4]] :: Word32)
  where
    zeroed = if tag == "head" then BS.take 8 bytes <> zeros 4 <> BS.drop 12 bytes else bytes
    padded = zeroed <> zeros ((4 - BS.length zeroed `mod` 4) `mod` 4)
    word b = foldl (\a x -> a * 256 + fromIntegral x) 0 (BS.unpack (BS.take 4 b))

{- | An sfnt of the tables, in the order given, each padded to four bytes,
with the checksum of each record from 'sumOf' unless one is given.
-}
sfnt :: [(ByteString, ByteString, Maybe Int)] -> ByteString
sfnt tables = header <> mconcat records <> mconcat bodies
  where
    n = length tables
    header = u32 0x00010000 <> u16 n <> u16 0 <> u16 0 <> u16 0
    start = 12 + 16 * n
    padded b = b <> zeros ((4 - BS.length b `mod` 4) `mod` 4)
    bodies = [padded b | (_, b, _) <- tables]
    offsets = scanl (+) start (map BS.length bodies)
    records = [tag <> u32 (fromMaybe (sumOf tag b) s) <> u32 o <> u32 (BS.length b) | ((tag, b, s), o) <- zip tables offsets]

-- | The glyphs of the font: empty, a simple glyph without contours, and composites of the components given.
glyphs :: [[Int]] -> [ByteString]
glyphs composites = [BS.empty, u16 0 <> zeros 8] <> map composite composites
  where
    composite cs = u16 0xFFFF <> zeros 8 <> mconcat [u16 (if k < length cs - 1 then 0x21 else 0x01) <> u16 c <> u16 0 <> u16 0 | (k, c) <- zip [0 ..] cs]

-- | The tables of a font of these glyphs, cmap mapping the code points from 0x41 to the glyphs from 1.
tablesOf :: [ByteString] -> [(ByteString, ByteString, Maybe Int)]
tablesOf gs =
  [ ("cmap", cmap, Nothing),
    ("glyf", mconcat padded, Nothing),
    ("head", u32 0x00010000 <> u32 0 <> u32 0 <> u32 0x5F0F3CF5 <> u16 0 <> u16 1000 <> zeros 16 <> zeros 8 <> zeros 6 <> u16 0 <> u16 0, Nothing),
    ("hhea", u32 0x00010000 <> zeros 30 <> u16 n, Nothing),
    ("hmtx", mconcat (replicate n (u16 500 <> u16 0)), Nothing),
    ("loca", mconcat (map (u16 . (`div` 2)) offsets), Nothing),
    ("maxp", u32 0x00005000 <> u16 n, Nothing)
  ]
  where
    n = length gs
    padded = [g <> zeros (BS.length g `mod` 2) | g <- gs]
    offsets = scanl (+) 0 (map BS.length padded)
    cmap = u16 0 <> u16 1 <> u16 3 <> u16 1 <> u32 12 <> sub
    sub = u16 4 <> u16 (16 + 8 * 2) <> u16 0 <> u16 4 <> u16 0 <> u16 0 <> u16 0 <> u16 (0x40 + n - 1) <> u16 0xFFFF <> u16 0 <> u16 0x41 <> u16 0xFFFF <> u16 ((1 - 0x41) .&. 0xFFFF) <> u16 1 <> u16 0 <> u16 0

-- | A table replaced.
with :: ByteString -> ByteString -> [(ByteString, ByteString, Maybe Int)] -> [(ByteString, ByteString, Maybe Int)]
with tag b ts = [(t, if t == tag then b else x, s) | (t, x, s) <- ts]

good :: [(ByteString, ByteString, Maybe Int)]
good = tablesOf (glyphs [[1]])

-- | The table and the reason of each problem.
found :: ByteString -> [(Text, Text)]
found font = [(tpTable p, tpReason p) | p <- tableProblems font]

tableOf :: ByteString -> [(ByteString, ByteString, Maybe Int)] -> ByteString
tableOf tag ts = mconcat [b | (t, b, _) <- ts, t == tag]

tests :: TestTree
tests =
  testGroup
    "font tables, G09112 (root ADR 0676)"
    [ testCase "root_adr0676_a2_cases: a font made right has no problem" $
        found (sfnt good) @?= [],
      testCase "root_adr0676_a1_tables: loca going back" $ do
        let loca = tableOf "loca" good
            reversed = BS.take 2 loca <> BS.take 2 (BS.drop 4 loca) <> BS.take 2 (BS.drop 2 loca) <> BS.drop 6 loca
        found (sfnt (with "loca" reversed good)) @?= [("loca", "位置が減っています")],
      testCase "root_adr0676_a1_tables: hmtx cut short" $
        found (sfnt (with "hmtx" (BS.take 6 (tableOf "hmtx" good)) good)) @?= [("hmtx", "表が短すぎます")],
      testCase "root_adr0676_a1_tables: a wrong checksum" $
        found (sfnt [(t, b, if t == "maxp" then Just 7 else s) | (t, b, s) <- good]) @?= [("maxp", "チェックサムが合いません")],
      testCase "root_adr0676_a1_tables: two tables of one tag" $
        found (sfnt (good <> [("maxp", tableOf "maxp" good, Nothing)])) @?= [("maxp", "同じタグの表が二つ以上あります")],
      testCase "root_adr0676_a1_tables: a table without the others it needs" $
        found (sfnt [x | x@(t, _, _) <- good, t /= "hhea"]) @?= [("hhea", "表がありません")],
      testCase "root_adr0676_a1_tables: a component that is not a glyph of the font" $
        found (sfnt (tablesOf (glyphs [[9]]))) @?= [("glyf", "複合グリフの部品がありません")],
      testCase "root_adr0676_a1_tables: components in a cycle" $
        map fst (found (sfnt (tablesOf (glyphs [[3], [2]])))) @?= ["glyf"],
      testCase "root_adr0676_a1_tables: cmap to a glyph the font does not have" $ do
        let cmap = tableOf "cmap" good
            broken = BS.take (BS.length cmap - 8) cmap <> u16 ((40 - 0x41) .&. 0xFFFF) <> BS.drop (BS.length cmap - 6) cmap
        found (sfnt (with "cmap" broken good)) @?= [("cmap", "対応先のグリフがありません")],
      testCase "root_adr0676_a1_tables: the severity of each rule set, the facts, once per content" $ do
        let font = sfnt (with "hmtx" (BS.take 6 (tableOf "hmtx" good)) good)
            sp = mkSpan (FileId 9) 0 0
            run r = fontTables r sp [("fonts/a.ttf", Just font), ("fonts/b.ttf", Just font)]
        map diagSeverity (run printRules) @?= [Error]
        map diagSeverity (run basicRules) @?= [Warning]
        run noneRules @?= []
        [d] <- pure (run printRules)
        diagCode d @?= DiagnosticCode "G09112"
        sortOn fst [(k, v) | (k, FactText v) <- diagFacts d, k `elem` ["font", "table", "verification", "stage"]]
          @?= [("font", "fonts/a.ttf"), ("stage", "input"), ("table", "hmtx"), ("verification", "violation")],
      testCase "root_adr0676_a2_cases: a font that cannot be read is unchecked, not a violation" $ do
        [d] <- pure (fontTables printRules (mkSpan (FileId 9) 0 0) [("fonts/a.ttf", Nothing)])
        lookup "verification" (diagFacts d) @?= Just (FactText "unchecked"),
      testCase "root_adr0676_a2_cases: the fonts of the tests of golem-driver have no problem" $ do
        font <- BS.readFile "../golem-driver/test/fixtures/unicode-fonts/NotoEmoji-subset.ttf"
        found font @?= []
    ]
