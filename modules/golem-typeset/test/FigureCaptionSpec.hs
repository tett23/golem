{- | The places of the image and the caption of a figure across the lines
(root ADR 0509): the gap between them is at least caption-gap and less
than caption-gap and a pitch more, the caption on the grid.
-}
module FigureCaptionSpec (figureCaptionTests) where

import Control.Monad (forM_)
import Golem.Doc.IR (FigureCaptionPosition (..))
import Golem.Length (Sp (..))
import Golem.Typeset.Flow.Figures (CaptionGeometry (..), captionGeometry, captionRoom, fitAcross, splitRanges)
import Test.Tasty
import Test.Tasty.HUnit

pitch, fs :: Sp
pitch = 15 * 65536
fs = 10 * 65536

-- the lengths of the image, the gaps and the captions (extent, grid lines) enumerated
cases :: [(Sp, Sp, (Sp, Int))]
cases =
  [ (across, gap, (extent, s))
  | across <- [1, pitch - 1, pitch, pitch + 1, 2 * pitch, 3 * pitch + 7],
    gap <- [0, 1, pitch - 1, pitch, pitch + 1, 2 * pitch + 3],
    (extent, s) <- [(fs, 1), (pitch + fs, 2), (2 * pitch, 3)]
  ]

figureCaptionTests :: TestTree
figureCaptionTests =
  testGroup
    "the places of the image and the caption of a figure (root ADR 0509)"
    [ testCase "root ADR 0509 I4: a caption below starts at least the gap after the image and less than a pitch more, on the grid" $
        forM_ cases $ \(across, gap, c) -> do
          let g = captionGeometry FigCaptionBelow pitch gap across c
              d = cgCaptionOffset g - (cgImageOffset g + across)
          assertBool (show (across, gap, c, g)) (d >= gap && d < gap + pitch && unSp (cgCaptionOffset g) `mod` unSp pitch == 0),
      testCase "root ADR 0509 I4: an image below a caption above starts at least the gap after the caption and less than a pitch more, on the grid" $
        forM_ cases $ \(across, gap, c@(extent, _)) -> do
          let g = captionGeometry FigCaptionAbove pitch gap across c
              d = cgImageOffset g - (cgCaptionOffset g + extent)
          assertBool (show (across, gap, c, g)) (d >= gap && d < gap + pitch && unSp (cgImageOffset g) `mod` unSp pitch == 0),
      testCase "root ADR 0509 I4: the grid lines hold the image and the caption" $
        forM_ [(pos, x) | pos <- [minBound .. maxBound], x <- cases] $ \(pos, (across, gap, c@(extent, s))) -> do
          let g = captionGeometry pos pitch gap across c
              ends = [cgImageOffset g + across, cgCaptionOffset g + extent]
          assertBool (show (pos, across, gap, c, g)) (all (<= fromIntegral (cgLines g) * pitch) ends && cgLines g >= s),
      testCase "root ADR 0509 I4: caption-gap=0 with the image ending on a grid line: the caption touches the image" $
        cgCaptionOffset (captionGeometry FigCaptionBelow pitch 0 (2 * pitch) (fs, 1)) @?= 2 * pitch,
      testCase "root ADR 0509 I4: caption-gap=0 with the image ending between grid lines: the caption from the next" $
        cgCaptionOffset (captionGeometry FigCaptionBelow pitch 0 (2 * pitch - 1) (fs, 1)) @?= 2 * pitch,
      testCase "root ADR 0509 I4: caption-gap of a pitch: a line or more apart" $ do
        cgCaptionOffset (captionGeometry FigCaptionBelow pitch pitch (2 * pitch) (fs, 1)) @?= 3 * pitch
        cgCaptionOffset (captionGeometry FigCaptionBelow pitch pitch (2 * pitch - 1) (fs, 1)) @?= 3 * pitch,
      testCase "root ADR 0509 I3: without a gap, a caption below takes the grid lines it took before" $
        forM_ cases $ \(across, _, c@(_, s)) -> do
          let m = fromInteger ((unSp across + unSp pitch - 1) `div` unSp pitch)
          cgLines (captionGeometry FigCaptionBelow pitch 0 across c) @?= m + s,
      testCase "root ADR 0509 I3: without a gap, the room for an image with a caption below is as before" $
        forM_ [(l, s) | l <- [1 .. 6], s <- [1 .. 6]] $ \(l, s) ->
          captionRoom FigCaptionBelow pitch fs 0 l (fs, s) @?= fromIntegral (l - s) * pitch,
      testCase "root ADR 0509 I4: an image fitted to the room keeps the caption below in the column" $
        forM_ [(l, gap, c) | l <- [1 .. 6], (_, gap, c) <- cases] $ \(l, gap, c) -> do
          let room = captionRoom FigCaptionBelow pitch fs gap l c
          if room <= 0
            then pure ()
            else assertBool (show (l, gap, c)) (cgLines (captionGeometry FigCaptionBelow pitch gap room c) <= l),
      testCase "root ADR 0509 I2: the parts of a split image cover it once, in order, each within a column" $
        forM_ splitCases $ \(w, h, n, l) -> do
          let room = captionRoom FigCaptionBelow pitch fs 0 l (0, 0)
              (_, across) = fitAcross (fromIntegral h / fromIntegral w) (240 * 65536) (fromIntegral n * room)
              parts = splitRanges n across
          length parts @?= n
          -- the union is the whole image and the insides do not overlap: each part starts where the one before ends
          map fst (take 1 parts) @?= [0]
          map snd (drop (n - 1) parts) @?= [across]
          and (zipWith (\(_, e) (s, _) -> e == s) parts (drop 1 parts)) @? show (w, h, n, l, parts)
          all (\(s, e) -> s <= e && e - s <= room) parts @? show (w, h, n, l, room, parts)
    ]
  where
    splitCases = [(w, h, n, l) | w <- [1 .. 4 :: Int], h <- [1 .. 4 :: Int], n <- [2 .. 4], l <- [1 .. 4]]
