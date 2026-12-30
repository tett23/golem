-- | One TJ for the glyphs of a baseline, read back as a reader of PDF places them.
module ShowTextSpec (showTextTests) where

import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy.Char8 qualified as BL
import Data.Char (digitToInt)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text qualified as T
import Golem.Length (Sp (..))
import Golem.Pdf.ShowText
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit (testCase, (@?=))
import Test.Tasty.Hedgehog

decimalOf :: T.Text -> Rational
decimalOf t = case T.uncons t of
  Just ('-', rest) -> negate (decimalOf rest)
  _ ->
    let (whole, part) = T.breakOn "." t
        digits = T.drop 1 part
        number s = if T.null s then 0 else read (T.unpack s) :: Integer
     in fromInteger (number whole) + number digits % (10 ^ T.length digits)

-- | The code and the origin of each glyph, along the text and across it, in pt.
readBack :: Map.Map Int Rational -> Flow -> Rational -> T.Text -> [(Int, Rational, Rational)]
readBack widths flow size = concatMap line . T.lines
  where
    line l = case T.words (T.takeWhile (/= '<') (T.filter (/= '[') l)) of
      [_, _, _, _, x, y, "Tm"] -> items (place (decimalOf x) (decimalOf y)) (T.dropWhile (/= '<') l)
      other -> error (show other)
    place x y = if flow == Along then (x, y) else (negate y, x)
    items (at, across) t = case T.uncons t of
      Just ('<', rest) ->
        let (hex, more) = T.breakOn ">" rest
            codes = [T.foldl' (\n c -> 16 * n + digitToInt c) 0 h | h <- T.chunksOf 4 hex]
            ends = scanl (\p c -> p + Map.findWithDefault 1000 c widths * size / 1000) at codes
         in [(c, p, across) | (c, p) <- zip codes ends] <> items (last ends, across) (T.drop 1 more)
      Just (c, _)
        | c == ']' || c == ' ' -> []
        | otherwise ->
            let (number, more) = T.breakOn "<" t
                -- a number of a vertical font moves down, against the width
                sign = if flow == Down then 1 else -1
             in items (at + sign * decimalOf number * size / 1000, across) more
      Nothing -> []

showTextTests :: TestTree
showTextTests =
  testGroup
    "Golem.Pdf.ShowText"
    [ testCase "glyphs set solid need no number" $
        text (Precision 7 0) Along 655360 [(1, 0, 0), (2, 655360, 0), (3, 1310720, 0)] @?= "1 0 0 1 0 0 Tm <000100020003> Tj\n",
      testCase "a number moves a glyph back" $
        text (Precision 7 0) Along 655360 [(1, 0, 0), (2, 327680, 0)] @?= "1 0 0 1 0 0 Tm [<0001>500<0002>] TJ\n",
      testCase "down a vertical font the sign is the other" $
        text (Precision 7 0) Down 655360 [(1, 0, 0), (2, 0, -327680)] @?= "1 0 0 1 0 0 Tm [<0001>-500<0002>] TJ\n",
      testCase "a glyph on another baseline has its own Tm" $
        text (Precision 7 0) Along 655360 [(1, 0, 0), (2, 655360, 65536)] @?= "1 0 0 1 0 0 Tm <0001> Tj\n1 0 0 1 10 1 Tm <0002> Tj\n",
      testProperty "a reader puts each glyph where its Tm put it" $
        property $ do
          flow <- forAll (Gen.element [Along, Down, TurnedDown])
          precision <- forAll (Precision <$> Gen.int (Range.linear 0 8) <*> Gen.element [0, 500])
          size <- forAll (Gen.int (Range.linear 65536 6553600))
          known <- forAll (Map.toList <$> Gen.map (Range.linear 0 8) ((,) <$> Gen.int (Range.linear 0 12) <*> Gen.element [0, 250, 500, 125 / 256 * 1000, 1000, 1333.5, 333.33333333]))
          glyphs <- forAll (Gen.list (Range.linear 1 30) ((,,) <$> Gen.int (Range.linear 0 15) <*> Gen.int (Range.linear (-65536) 1310720) <*> Gen.element [0, 0, 0, 0, 5000]))
          let along = scanl1 (+) [a | (_, a, _) <- glyphs]
              placed = [if flow == Along then (g, a, b) else (g, b, negate a) | ((g, _, b), a) <- zip glyphs along]
              shown = showWith known precision flow size placed
              size' = toInteger (fixed4 size) % 10000
              back = readBack (Map.fromList known) flow size' shown
              pt v = toInteger (fixed4 v) % 10000
              wanted = [if flow == Along then (g, pt x, pt y) else (g, negate (pt y), pt x) | (g, x, y) <- placed]
              -- the size written is rounded too
              bound = shownExactly precision (Sp (toInteger size + 4))
          annotate (T.unpack shown)
          [g | (g, _, _) <- back] === [g | (g, _, _) <- wanted]
          [c | (_, _, c) <- back] === [c | (_, _, c) <- wanted]
          assert (and [abs (a - b) <= bound | ((_, a, _), (_, b, _)) <- zip back wanted])
    ]
  where
    text = showWith []
    showWith known precision flow size glyphs =
      let at f i = f (glyphs !! i)
       in T.pack (BL.unpack (B.toLazyByteString (showGlyphs precision (advances 1000 known) flow size (at (\(g, _, _) -> g)) (at (\(_, x, _) -> x)) (at (\(_, _, y) -> y)) 0 (length glyphs))))
