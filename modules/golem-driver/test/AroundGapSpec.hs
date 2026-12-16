{- | The gap around the frames of wrap around (root ADR 0625): the body
keeps wrap-gap (1zw by default) off the bounding rectangle of the frame,
and every judgement of root ADR 0438 and root ADR 0456 is made with the
rectangle widened by it.
-}
module AroundGapSpec (aroundGapTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import FramesSpec (frameDef, layoutCodes, ptSp, spPt)
import Golem.Layout.KnuthPlass (Line (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..), Side (..), columnsFor, gutterSideFor)
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

-- | A vertical book of the fake fonts, 12 characters of 10pt a line, 20 lines.
verticalStyle :: BS.ByteString
verticalStyle =
  "[page]\nsize = \"A5\"\nbinding = \"right\"\nwriting-mode = \"vertical\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n"

-- | horizontalStyle in two columns of 11 characters 2zw apart.
twoColumns :: BS.ByteString
twoColumns = replaceIn "columns = 1" "columns = 2\ncolumn-gap = \"2zw\"" (replaceIn "characters = 12" "characters = 11" horizontalStyle)

-- | Where the x of a frame is measured from.
data From = Inside | Outside
  deriving stock (Show)

{- | A frame of wrap around on the master page: where its x is measured
from, its x, y, width and height in sp from the top of the trimmed page,
and its wrap-gap as written (none for the default).
-}
data Frame = Frame {frFrom :: From, frX :: Sp, frY :: Sp, frW :: Sp, frH :: Sp, frGap :: Maybe T.Text, frWrap :: T.Text}
  deriving stock (Show)

-- | A style with a frame on its master page.
withFrame :: BS.ByteString -> Frame -> BS.ByteString
withFrame base f =
  let from = case frFrom f of Inside -> "inside"; Outside -> "outside"
      keys =
        T.concat
          [ "x = \"" <> T.pack (spPt (frX f)) <> "\"\n",
            "y = \"" <> T.pack (spPt (frY f)) <> "\"\n",
            "width = \"" <> T.pack (spPt (frW f)) <> "\"\n",
            "height = \"" <> T.pack (spPt (frH f)) <> "\"\n",
            "wrap = \"" <> frWrap f <> "\"\nx-from = \"" <> from <> "\"\n",
            maybe "" (\g -> "wrap-gap = \"" <> g <> "\"\n") (frGap f)
          ]
   in base <> frameDef "side" keys <> "\n[masters.body]\nframes = [\"side\"]\n"

-- | The bounding rectangle of a frame on page n, y going up, mirrored as x-from does.
frameRect :: PageGeometry -> Int -> Frame -> Rect
frameRect geom n f =
  let (pw, ph) = pgPageSize geom
      mirrored = case (frFrom f, gutterSideFor (pgLayout geom) n) of
        (Inside, Just SideRight) -> True
        (Outside, Just SideLeft) -> True
        _ -> False
   in Rect (if mirrored then pw - frX f - frW f else frX f) (ph - frY f - frH f) (frW f) (frH f)

{- | A rectangle in the coordinates of a column: across the lines from its
start edge (the top, or the right in vertical writing), and along them from
its start (the left, or the top).
-}
inColumn :: PageGeometry -> Rect -> Rect -> ((Sp, Sp), (Sp, Sp))
inColumn geom (Rect cx cy cw ch) (Rect bx by bw bh)
  | pgVertical geom = ((cx + cw - (bx + bw), cx + cw - bx), (cy + ch - (by + bh), cy + ch - by))
  | otherwise = ((cy + ch - (by + bh), cy + ch - by), (bx - cx, bx + bw - cx))

-- | The em box across the lines of a body line on the grid at a slot, in the size of the line.
emAcross :: PageGeometry -> Sp -> Sp -> (Sp, Sp)
emAcross geom slot size
  | pgVertical geom = (base - Sp (unSp size `div` 2), base + Sp (unSp size `div` 2))
  | otherwise = (base + descent - size, base + descent)
  where
    base = slot + sum (take 1 (pgLineGrid geom))
    descent = Sp (unSp size * 12 `div` 100)

-- | Whether two ranges overlap by more than a sp or two.
overlaps :: (Sp, Sp) -> (Sp, Sp) -> Bool
overlaps (a, b) (f0, f1) = a < f1 - 2 && b > f0 + 2

-- | A range widened by a gap at both ends.
widened :: Sp -> (Sp, Sp) -> (Sp, Sp)
widened g (a, b) = (a - g, b + g)

{- | The body lines of a layout that come nearer the frame than the gap
(root ADR 0625 I1): each line whose em box across the lines and whose
extent along them (from its indent, as long as its target) both overlap
the bounding rectangle widened by the gap. With them, the number of the
lines whose em box crosses the widened rectangle across the lines.
-}
nearFrame :: PageGeometry -> PdfLayout -> Frame -> Sp -> ([String], Int)
nearFrame geom pl f gap =
  let found =
        [ (near, show (poNumber p, slot, slIndent sl, lineTarget (slLine sl), setLineText sl))
        | p <- plPages pl,
          not (poBlank p),
          col <- take 1 (drop (poColumn p) (columnsFor geom (poNumber p))),
          let (frameAcross, frameAlong) = inColumn geom col (frameRect geom (poNumber p) f),
          (slot, SLine lid) <- poSlots p,
          Map.notMember lid (plTableLines pl),
          Just sl <- [Map.lookup lid (plLines pl)],
          let across = emAcross geom slot (slSize sl)
              along = (slIndent sl, slIndent sl + lineTarget (slLine sl)),
          across `overlaps` widened gap frameAcross,
          let near = along `overlaps` widened gap frameAlong
        ]
   in ([s | (True, s) <- found], length found)

-- | The geometry of a style, from its layout without a frame.
geometryOf :: BS.ByteString -> IO PageGeometry
geometryOf style = fst <$> layoutOk style (longPara 2) []

-- | A gap written in pt, or the default (1zw, 10pt).
gapSp :: Maybe Rational -> Sp
gapSp = maybe (ptSp 10) (toSp Pt)

-- | A length in pt written for style.toml.
ptText :: Rational -> T.Text
ptText r = T.pack (spPt (toSp Pt r))

aroundGapTests :: [TestTree]
aroundGapTests =
  [ testProperty "root ADR 0625 I1, I4: the body keeps wrap-gap off a frame of wrap around, or the frame is G07138 alone" $ withTests 40 $ property $ do
      layoutKind <- forAll (Gen.element ["horizontal", "two columns", "vertical" :: String])
      n <- forAll (Gen.integral (Range.linear 1 4))
      gap <- forAll (Gen.maybe (Gen.element [0, 2.5, 5, 7.5, 10, 15, 20 :: Rational]))
      (across0, acrossLen) <- forAll ((,) <$> Gen.integral (Range.linear 0 230) <*> Gen.integral (Range.linear 10 60))
      let base = case layoutKind of
            "horizontal" -> horizontalStyle
            "two columns" -> twoColumns
            _ -> verticalStyle
          vertical = layoutKind == "vertical"
          chars = if layoutKind == "two columns" then 11 else 12 :: Integer
          gapText = fmap (\v -> if v == 0 then "0" else ptText v) gap
          frame
            -- from the fore-edge over the last n characters of the column at the fore-edge
            | not vertical =
                let areaWidth = if layoutKind == "two columns" then 240 else 120
                 in Frame Outside 0 (ptSp (60 + across0)) (toSp Mm 148 - toSp Mm 20 - ptSp (areaWidth - 10 * n)) (ptSp acrossLen) gapText "around"
            -- from the top of the page over the first n characters of the lines
            | otherwise = Frame Inside (toSp Mm 20 + ptSp across0) 0 (ptSp acrossLen) (toSp Mm 18 + ptSp (10 * n)) gapText "around"
          g = gapSp gap
      geom <- evalIO (geometryOf base)
      r <- evalIO (layoutMini (withFrame base frame) (longPara (if vertical then 40 else 60)) [])
      annotateShow frame
      -- I4: the line is shortened by the frame and the gap, and 8 characters are left or it is G07138
      if ptSp (10 * chars - 10 * n) - g < ptSp 80
        then layoutCodes r === ["G07138"]
        else case r of
          Left _ -> annotateShow (layoutCodes r) >> failure
          Right (_, pl) -> do
            let (near, crossing) = nearFrame geom pl frame g
            annotateShow near
            near === []
            assert (crossing > 0),
    testCase "root ADR 0625 I1: without wrap-gap, the lines under a frame over 3 characters keep 1zw off it" $ do
      geom <- geometryOf horizontalStyle
      let frame = Frame Outside 0 (ptSp 150) (toSp Mm 148 - toSp Mm 20 - ptSp 90) (ptSp 60) Nothing "around"
      (_, pl) <- layoutOk (withFrame horizontalStyle frame) (longPara 60) []
      let (near, crossing) = nearFrame geom pl frame (ptSp 10)
      near @?= []
      assertBool "some lines cross" (crossing > 0)
      -- 12 characters less 3 under the frame and 1 of the gap: 8 characters on the shortened lines
      assertBool "lines of 8 characters" (any (\(_, _, _, t) -> T.length t == 8) (bodyText pl)),
    testCase "root ADR 0625 I1: wrap-gap = \"2zw\" keeps the lines 2 characters off the frame" $ do
      geom <- geometryOf horizontalStyle
      let frame = Frame Outside 0 (ptSp 150) (toSp Mm 148 - toSp Mm 20 - ptSp 100) (ptSp 60) (Just "2zw") "around"
      (_, pl) <- layoutOk (withFrame horizontalStyle frame) (longPara 60) []
      fst (nearFrame geom pl frame (ptSp 20)) @?= []
      assertBool "lines of 8 characters" (any (\(_, _, _, t) -> T.length t == 8) (bodyText pl)),
    testCase "root ADR 0625 I1: a line whose em box is within 1zw above or below the frame is shortened too" $ do
      geom <- geometryOf horizontalStyle
      let top = toSp Mm 18
          -- the em box of grid line k from the top of the page
          emOf k = let (a, b) = emAcross geom (fromIntegral k * pgLinePitch geom) (pgFontSize geom) in (top + a, top + b)
          -- the frame from 5pt below the em box of line 9 to 5pt above that of line 14
          y0 = snd (emOf (9 :: Int)) + ptSp 5
          y1 = fst (emOf (14 :: Int)) - ptSp 5
          frameWith gap = Frame Outside 0 y0 (toSp Mm 148 - toSp Mm 20 - ptSp 90) (y1 - y0) gap "around"
          firstPage pl = [(slot, t) | (1, _, slot, t) <- bodyText pl]
          at k pl = [T.length t | (slot, t) <- firstPage pl, slot == fromIntegral k * pgLinePitch geom]
      (_, flush) <- layoutOk (withFrame horizontalStyle (frameWith (Just "0"))) (longPara 60) []
      (_, gapped) <- layoutOk (withFrame horizontalStyle (frameWith Nothing)) (longPara 60) []
      (at (9 :: Int) flush, at (14 :: Int) flush) @?= ([12], [12])
      (at (9 :: Int) gapped, at (14 :: Int) gapped) @?= ([8], [8]),
    testCase "root ADR 0625 I1: a table beside the frame keeps 1zw off it across the lines" $ do
      geom <- geometryOf horizontalStyle
      let frame = Frame Outside 0 (ptSp 150) (toSp Mm 148 - toSp Mm 20 - ptSp 100) (ptSp 60) Nothing "around"
          source = longPara 3 <> "| 列一 | 列二 |\n|---|---|\n" <> T.concat ["| 行 | " <> T.pack (show k) <> " |\n" | k <- [1 .. 20 :: Int]] <> "\n" <> longPara 3
      (_, pl) <- layoutOk (withFrame horizontalStyle frame) source []
      let tableNear =
            [ (poNumber p, slot)
            | p <- plPages pl,
              col <- take 1 (drop (poColumn p) (columnsFor geom (poNumber p))),
              let (frameAcross, _) = inColumn geom col (frameRect geom (poNumber p) frame),
              (slot, SLine lid) <- poSlots p,
              Map.member lid (plTableLines pl),
              Just sl <- [Map.lookup lid (plLines pl)],
              emAcross geom slot (slSize sl) `overlaps` widened (ptSp 10) frameAcross
            ]
      assertBool "the table has lines" (not (Map.null (plTableLines pl)))
      tableNear @?= [],
    testCase "root ADR 0625 I2: with wrap-gap = \"0\", the lines are shortened by the overlap alone, and 4 characters under it leave 8" $ do
      geom <- geometryOf horizontalStyle
      let frame = Frame Outside 0 (ptSp 150) (toSp Mm 148 - toSp Mm 20 - ptSp 80) (ptSp 60) (Just "0") "around"
      (_, pl) <- layoutOk (withFrame horizontalStyle frame) (longPara 60) []
      fst (nearFrame geom pl frame 0) @?= []
      assertBool "lines of 8 characters" (any (\(_, _, _, t) -> T.length t == 8) (bodyText pl))
      -- one sp nearer the frame than the overlap: the lines of 8 characters touch it
      fst (nearFrame geom pl frame 3) /= [] @?= True,
    testCase "root ADR 0625 I3: a frame of wrap = \"none\" puts the body where it is without wrap-gap, and no diagnostic" $ do
      let frame gap = Frame Outside 0 (ptSp 150) (toSp Mm 148 - toSp Mm 20 - ptSp 80) (ptSp 60) gap "none"
      (_, without) <- layoutOk (withFrame horizontalStyle (frame Nothing)) (longPara 60) []
      (_, with) <- layoutOk (withFrame horizontalStyle (frame (Just "2zw"))) (longPara 60) []
      bodyText with @?= bodyText without
      codes <- fst <$> buildMini fakeProvider False (withFrame horizontalStyle (frame (Just "2zw"))) (longPara 60) []
      codes @?= [],
    testCase "root ADR 0625 I4: a frame 0.5zw off the end edge of the column holds it once widened by the default gap" $ do
      let frame gap = Frame Outside (toSp Mm 128 - ptSp 115) (ptSp 150) (ptSp 20) (ptSp 60) gap "around"
      r0 <- layoutMini (withFrame horizontalStyle (frame (Just "0"))) (longPara 60) []
      layoutCodes r0 @?= ["G07136"]
      geom <- geometryOf horizontalStyle
      (_, pl) <- layoutOk (withFrame horizontalStyle (frame Nothing)) (longPara 60) []
      fst (nearFrame geom pl (frame Nothing) (ptSp 10)) @?= [],
    testCase "root ADR 0625 I4: a frame that leaves 8 characters flush leaves 7 with the default gap, and is G07138 alone" $ do
      let frame gap = Frame Outside 0 (ptSp 150) (toSp Mm 148 - toSp Mm 20 - ptSp 80) (ptSp 60) gap "around"
      r0 <- layoutMini (withFrame horizontalStyle (frame (Just "0"))) (longPara 60) []
      layoutCodes r0 @?= []
      r <- layoutMini (withFrame horizontalStyle (frame Nothing)) (longPara 60) []
      layoutCodes r @?= ["G07138"]
  ]
  where
    bodyText pl = [(poNumber p, poColumn p, slot, setLineText sl) | p <- plPages pl, (slot, SLine lid) <- poSlots p, Map.notMember lid (plTableLines pl), Just sl <- [Map.lookup lid (plLines pl)]]
