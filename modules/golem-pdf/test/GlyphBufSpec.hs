-- | The glyphs of a line in unboxed arrays, written as the marks they stand for.
module GlyphBufSpec (glyphBufTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector.Unboxed qualified as U
import Golem.Pdf
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

genRuns :: Gen [(BufRun, [Text])]
genRuns = Gen.list (Range.linear 0 6) $ do
  glyphs <- Gen.list (Range.linear 1 5) $ do
    text <- Gen.text (Range.linear 0 3) Gen.unicode
    glyph <- BufGlyph <$> Gen.enumBounded <*> Gen.enumBounded <*> Gen.enumBounded <*> Gen.enumBounded <*> pure (fromIntegral (BS.length (TE.encodeUtf8 text))) <*> Gen.word8 (Range.linear 0 2)
    pure (glyph, text)
  run <- BufRun <$> Gen.int32 (Range.linear 0 5) <*> Gen.int32 (Range.linear 1 maxBound) <*> Gen.element [turnedRun, 1000, 985, 1015] <*> pure (map fst glyphs)
  pure (run, map snd glyphs)

bufOf :: [(BufRun, [Text])] -> GlyphBuf
bufOf runs = glyphBuf (T.concat (concatMap snd runs)) (map fst runs)

written :: [Mark] -> BS.ByteString
written = BS.toStrict . B.toLazyByteString . foldMap (markWithCarrier Written names Map.empty Map.empty Map.empty Map.empty)
  where
    names = Map.fromList [(FontRef f, f + 1) | f <- [0 .. 5]]

glyphCount :: GlyphBuf -> Int
glyphCount = U.length . gbGlyph

glyphBufTests :: TestTree
glyphBufTests =
  testGroup
    "Golem.Pdf.GlyphBuf"
    [ testCase "root ADR 0865 I5: a number that does not fit is not cut" $
        map toInt32 [2147483647, 2147483648, -2147483648, -2147483649] @?= [Just maxBound, Nothing, Just minBound, Nothing],
      testProperty "root ADR 0865 I3: each glyph keeps its text" $
        property $ do
          runs <- forAll genRuns
          let buf = bufOf runs
          [glyphText buf i | i <- [0 .. glyphCount buf - 1]] === concatMap snd runs,
      testCase "root ADR 0865 I1: a line without a glyph writes nothing" $ do
        let empty = bufOf []
        glyphCount empty @?= 0
        written [GlyphSlice empty 0 0 []] @?= "",
      testProperty "root ADR 0865 I1: a slice is written as the marks of its runs" $
        property $ do
          runs <- forAll genRuns
          let buf = bufOf runs
          from <- forAll (Gen.int (Range.linear 0 (glyphCount buf)))
          to <- forAll (Gen.int (Range.linear from (glyphCount buf)))
          a <- forAll (Gen.int (Range.linear from to))
          b <- forAll (Gen.int (Range.linear a to))
          let replaced = [(a, b, "字") | a < b]
          written [GlyphSlice buf from to replaced] === written (sliceMarks buf from to replaced)
          sum (map glyphsOf (sliceMarks buf from to replaced)) === to - from
    ]
  where
    glyphsOf = \case
      GlyphRun _ _ gs -> length gs
      ScaledGlyphRun _ _ _ gs -> length gs
      RotatedGlyphRun _ _ gs -> length gs
      ActualText _ ms -> sum (map glyphsOf ms)
      _ -> 0
