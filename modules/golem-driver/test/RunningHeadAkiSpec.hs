{- | The running heads and the folios set with the aki set of the paragraph
style body (root ADR 0651).

I1 compares the glyphs of a running head with those of a paragraph of
the body that holds the same characters: the distance from each glyph
to the next is the same in both. I2 keeps the glyphs of a running head
that has no Japanese next to Latin text and no punctuation: their
places were recorded from the implementation before the ADR.
-}
module RunningHeadAkiSpec (runningHeadAkiTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (sortOn)
import Data.Ord (Down (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Support
import Test.Tasty
import Test.Tasty.HUnit

runningHeadAkiTests :: TestTree
runningHeadAkiTests =
  testGroup
    "running heads and folios set with the aki set of body (root ADR 0651)"
    [ testCase "root ADR 0651 I1: the distances between the glyphs of the running head are those of the same characters in a line of body" $
        mapM_
          ( \t -> do
              (heads, body) <- headAndBody "" t
              assertEqual (T.unpack t) (steps body) (steps heads)
          )
          ["第1章集合", "第2節「集合」の定義", "A集合B", "集合（記号）", "記号、集合。", "上・下"],
      testCase "root ADR 0651 I1: 第1章 集合 has a quarter em between 第 and 1, and 1 and 章 as in body" $ do
        (heads, body) <- headAndBody "" "第1章 集合"
        (plain, _) <- headAndBody "" "第章"
        let x ds c = sum (take 1 [ptToRational (dX d) | d <- ds, dGlyph d == fromEnum c])
            em = x plain '章' - x plain '第'
        -- a quarter of the 10pt grid after the advance of 第
        x heads '1' - x heads '第' @?= em + 5 / 2
        x heads '章' - x heads '1' @?= x body '章' - x body '1',
      testCase "root ADR 0651 I1: with an aki set of no space between Japanese and Latin text for body, the running head has none either" $ do
        (heads, body) <- headAndBody zeroSet "第1章集合"
        steps heads @?= steps body
        (wide, _) <- headAndBody "" "第1章集合"
        assertBool "the default set adds space" (steps heads /= steps wide),
      testCase "root ADR 0651 I2: a running head without Japanese next to Latin text nor punctuation is drawn where it was before the ADR" $ do
        got <- mapM (\(t, _) -> (t,) . map (BC.unpack . dX) . fst <$> headAndBody "" t) recorded
        got @?= recorded
    ]
  where
    -- the distance from each glyph to the next
    steps ds = zipWith (\a b -> ptToRational (dX b) - ptToRational (dX a)) ds (drop 1 ds)
    zeroSet = "\n[aki-sets.no-waou]\nrules = [\n  { before = \"japanese\", after = \"western\", optimum = \"0\" },\n  { before = \"western\", after = \"japanese\", optimum = \"0\" },\n]\n\n[paragraph-styles.body]\naki-set = \"no-waou\"\n"

{- | The glyphs of the running head of a one-page book whose running head
is the text given, and those of the first line of its body, which is the
same text; with the style given added. The running head is the line of
glyphs drawn highest on the page.
-}
headAndBody :: BS.ByteString -> Text -> IO ([Drawn], [Drawn])
headAndBody extra t = do
  let style =
        horizontalStyle
          <> fakeBody
          <> extra
          <> "\n[masters.body]\nrunning-head = {position = \"top-center\", content = [\""
          <> TE.encodeUtf8 t
          <> "\"]}\n"
  content <- miniPdf fakeProvider True style (t <> "\n") fakeFontFiles >>= fmap BS.concat . inflateAll
  let glyphs = drawnGlyphs content
      byLine = sortOn (Down . ptToRational . fst) [(y, [d | d <- glyphs, dY d == y]) | y <- uniq (map dY glyphs)]
      uniq = foldr (\y acc -> if y `elem` acc then acc else y : acc) []
  case map snd byLine of
    h : b : _ -> pure (sortOn (ptToRational . dX) h, sortOn (ptToRational . dX) b)
    _ -> assertFailure "no running head and body"

{- | The x of each glyph of running heads, recorded from the implementation
before the ADR.
-}
recorded :: [(Text, [String])]
recorded =
  [ ("はじめに", ["96.6929", "106.6929", "116.6929", "126.6929"]),
    ("集合と写像", ["91.6929", "101.6929", "111.6929", "121.6929", "131.6929"]),
    ("Chapter", ["99.1929", "104.1929", "109.1929", "114.1929", "119.1929", "124.1929", "129.1929"])
  ]
