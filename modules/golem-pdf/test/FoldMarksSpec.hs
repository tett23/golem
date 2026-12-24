-- | The fold marks (root ADR 0797): where the lines are, and what they keep clear of.
module FoldMarksSpec (foldMarksTests) where

import Control.Monad (forM_)
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Test.Tasty
import Test.Tasty.HUnit

-- | Millimetres to sp, rounded once, half to even.
mm :: Rational -> Sp
mm x = Sp (round (x * 72 * 65536 / (254 / 10)))

solid :: FoldShape
solid = FoldShape False (mm 4) 16384

-- | The insides of two rectangles have a point in common.
overlaps :: Rect -> Rect -> Bool
overlaps (Rect x y w h) (Rect x' y' w' h') = x < x' + w' && x' < x + w && y < y' + h' && y' < y + h

within :: Rect -> Rect -> Bool
within (Rect x y w h) (Rect x' y' w' h') = x' <= x && y' <= y && x + w <= x' + w' && y + h <= y' + h'

-- | The marks and the bleeds that a PDF can have together: the Japanese marks need a bleed (G07002).
sheets :: [(MarkStyle, Sp)]
sheets = [(Japanese, mm 3), (Japanese, mm 5), (Western, 0), (Western, mm 3), (Western, mm 5)]

-- | A jacket of flaps of 80 mm and covers of 127 mm, by the width of its spine.
jacket :: Rational -> ((Sp, Sp), Folds)
jacket spine = ((mm (414 + spine), mm 188), Folds (map mm [80, 207, 207 + spine, 334 + spine]) [mm 54])

foldMarksTests :: TestTree
foldMarksTests =
  testGroup
    "fold marks (root ADR 0797)"
    [ testCase "root ADR 0797 I3: the lines stay out of the BleedBox and in the MediaBox" $
        forM_ [(st, bl, sp, len, dashed) | (st, bl) <- sheets, sp <- [1, 5, 10, 19], len <- [4, 13], dashed <- [False, True]] $ \c@(st, bl, sp, len, dashed) -> do
          let (size@(w, h), folds) = jacket sp
              m = shOrigin (sheet (Just st) bl size)
              rules = foldRules st (FoldShape dashed (mm len) 16384) bl size folds
          assertBool (show c) (not (null rules))
          forM_ rules $ \r -> do
            assertBool ("in the bleed: " <> show (c, r)) (not (overlaps r (Rect (-bl) (-bl) (w + 2 * bl) (h + 2 * bl))))
            assertBool ("out of the media: " <> show (c, r)) (within r (Rect (-m) (-m) (w + 2 * m) (h + 2 * m))),
      testCase "root ADR 0797 I4: a line of 4 mm and 0.25pt or less meets no line along the edge of a centre mark, wherever the fold is" $
        forM_ [(st, bl, sp) | (st, bl) <- sheets, sp <- [1, 5, 10, 19]] $ \c@(st, bl, sp) -> do
          let (size@(w, h), folds) = jacket sp
              middle (Sp x) = Sp (x `div` 2)
              near = Folds [middle w + mm d | d <- [-6 .. 6]] [middle h + mm d | d <- [-6 .. 6]]
              marks = markRules st bl size
              -- the last eight lines are those of the centre marks, across the edge and along it by turns
              alongEdges = [r | (i, r) <- zip [0 :: Int ..] (drop (length marks - 8) marks), odd i]
          forM_ (foldRules st solid bl size folds <> foldRules st solid bl size near) $ \r ->
            assertBool (show (c, r)) (not (any (overlaps r) alongEdges)),
      testCase "root ADR 0797 I5: a line at both ends of each fold, centred on it to 1 sp" $
        forM_ [(st, bl, sp, wt) | (st, bl) <- sheets, sp <- [1, 5, 10, 19], wt <- [1, 9291, 16384]] $ \c@(st, bl, sp, wt) -> do
          let (size@(w, h), folds) = jacket sp
              rules = foldRules st (FoldShape False (mm 4) wt) bl size folds
              start = if st == Japanese then bl else max bl (mm 3)
              vertical = [r | r@(Rect _ y _ rh) <- rules, y + rh <= 0 || y >= h]
              horizontal = [r | r@(Rect x _ rw _) <- rules, x + rw <= 0 || x >= w]
              centred at rw p = abs (2 * at + rw - 2 * p) <= 2
          assertEqual (show c) (2 * length (foldX folds)) (length vertical)
          assertEqual (show c) (2 * length (foldY folds)) (length horizontal)
          forM_ (foldX folds) $ \p ->
            [(y, rh) | Rect x y rw rh <- vertical, centred x rw p] @?= [(-(start + mm 4), mm 4), (h + start, mm 4)]
          forM_ (foldY folds) $ \p ->
            [(x, rw) | Rect x y rw rh <- horizontal, centred y rh p] @?= [(-(start + mm 4), mm 4), (w + start, mm 4)],
      testCase "root ADR 0797 A4: a dashed line of 4 mm is three lines of 1 mm, 0.5 mm apart, and one of 1.2 mm is cut at its end" $ do
        let size = (mm 100, mm 100)
            lower len = [(-(y + rh), rh) | Rect _ y _ rh <- foldRules Japanese (FoldShape True (mm len) 16384) (mm 3) size (Folds [mm 40] []), y < 0]
            near' (a, b) (a', b') = abs (a - a') <= 1 && abs (b - b') <= 1
            same want got = assertBool (show got) (length want == length got && and (zipWith near' want got))
        same [(mm 3, mm 1), (mm (9 / 2), mm 1), (mm 6, mm 1)] (lower 4)
        same [(mm 3, mm 1)] (lower (12 / 10))
        same [(mm 3, mm 1), (mm (9 / 2), mm (1 / 5))] (lower (17 / 10)),
      testCase "root ADR 0797 I3: a fold whose lines do not fit in the MediaBox is not drawn, the others are" $ do
        let size = (mm 100, mm 100)
            at x = foldRules Japanese solid (mm 3) size (Folds x [])
        at [mm (-20), mm 80] @?= at [mm 80]
        at [mm 200] @?= []
        -- the margin is 16 mm wide
        length (at [mm (-(159 / 10))]) @?= 2
        at [mm (-16)] @?= [],
      testCase "root ADR 0797 I6: a page without folds is the page of the marks alone" $ do
        let size = (mm 100, mm 100)
            framed shape folds = framePageWith (Just Japanese) (mm 3) size shape folds [] []
        framed (Just solid) (Folds [] []) @?= framed Nothing (Folds [mm 40] [])
    ]
