{- | The places of the image and the caption of a figure across the lines
(root ADR 0509): the gap between them is at least caption-gap and less
than caption-gap and a pitch more, the caption on the grid.
-}
module FigureCaptionSpec (figureCaptionTests) where

import Control.Monad (forM_)
import Golem.Doc.IR (FigureCaptionPosition (..), FigureExtent (..))
import Golem.Length (Sp (..))
import Golem.Typeset.Flow.Figures (CaptionGeometry (..), captionGeometry, captionRoom, fitAcross, pageFigureRects, splitRanges)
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
          all (\(s, e) -> s <= e && e - s <= room) parts @? show (w, h, n, l, room, parts),
      testCase "root ADR 0509 I1: the halves of a spread split the image at the gutter, once, without overlap" $
        forM_ [(iw, ih, ext) | iw <- [1 .. 4], ih <- [1 .. 4], ext <- [ExtentTrim, ExtentBleed]] $ \(iw, ih, ext) -> do
          let ((lx, ly, lw, lh), (lcx, _, lcw, _)) = pageFigureRects page bleed ext True True (iw, ih)
              ((rx, ry, rw, rh), (rcx, _, _, _)) = pageFigureRects page bleed ext True False (iw, ih)
              -- where the gutter cuts the image, in its pixels from its start, on each page
              leftCut = (lcx + lcw - lx) * iw / lw
              rightCut = (rcx - rx) * iw / rw
              msg = show (iw, ih, ext)
          -- the same image on both pages, the right one moved by the width of a page
          (ly, lw, lh) @?= (ry, rw, rh)
          rx @?= lx - fst page
          -- one cut inside the image: the left half is [0, c], the right [c, iw]
          leftCut @?= rightCut
          assertBool msg (leftCut > 0 && leftCut < iw),
      testCase "root ADR 0509 I7: the image of a figure of extent covers its area and keeps its proportions" $
        forM_ [(iw, ih, ext, spread) | iw <- [1 .. 4], ih <- [1 .. 4], ext <- [ExtentTrim, ExtentBleed], spread <- [False, True]] $ \(iw, ih, ext, spread) -> do
          let ((x, y, w, h), _) = pageFigureRects page bleed ext spread True (iw, ih)
              b = if ext == ExtentBleed then bleed else 0
              areaW = (if spread then 2 * fst page else fst page) + 2 * b
              msg = show (iw, ih, ext, spread)
          assertBool msg (w / h == iw / ih)
          assertBool msg (x <= negate b && y <= negate b && x + w >= negate b + areaW && y + h >= snd page + b)
          -- covering, not more: one side fits the area exactly
          assertBool msg (w == areaW || h == snd page + 2 * b),
      testCase "root ADR 0509 I7: a tall image with extent=bleed covers the bleed and is cut above and below" $ do
        let ((x, y, w, h), clip) = pageFigureRects (3, 4) 1 ExtentBleed False True (1, 4)
        (x, w) @?= (-1, 5)
        assertBool (show (y, h)) (y < -1 && y + h > 5)
        clip @?= (-1, -1, 5, 6)
    ]
  where
    page = (3, 4) :: (Rational, Rational)
    bleed = 1 / 2 :: Rational
    splitCases = [(w, h, n, l) | w <- [1 .. 4 :: Int], h <- [1 .. 4 :: Int], n <- [2 .. 4], l <- [1 .. 4]]
