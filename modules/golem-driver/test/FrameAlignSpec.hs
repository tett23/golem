{- | The lines of text frames aligned by the align of the paragraph style
of the frame (root ADR 0624).
-}
module FrameAlignSpec (frameAlignTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import FramesSpec (frameDef, ptSp)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..), placeLine)
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (Rect (..), Side (..), gutterSide)
import Golem.Length (Sp (..))
import Golem.Typeset (PdfLayout (..), PlacedFrame (..), SetLine (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A paragraph of three lines of 12 characters of the body, with a Latin word whose spaces stretch.
threeLines :: T.Text
threeLines = "組版の道具 Golem は原稿から本を作る。欧文の語の間は伸び縮みする。"

{- | horizontalStyle (12 characters of 10pt a line) with a style of the
body, and a master page that puts a frame of the keys at x = 20pt, y =
20pt, as wide as the body.
-}
alignStyle :: BS.ByteString -> T.Text -> BS.ByteString
alignStyle bodyStyle keys =
  horizontalStyle
    <> bodyStyle
    <> frameDef "f" (frameKeys <> keys)
    <> "\n[masters.body]\nframes = [\"f\"]\n"

-- | The only frame of the first page of a layout.
firstFrame :: PdfLayout -> IO PlacedFrame
firstFrame pl = case Map.lookupMin (plFrames pl) of
  Just (_, [f]) -> pure f
  other -> assertFailure ("frames: " <> show (fmap (length . snd) other))

{- | Where each character of a set line is, from the start of the line:
its text, its start and its width.
-}
placed :: SetLine -> [(T.Text, Sp, Sp)]
placed sl = [(bcText c, slIndent sl + off, w) | (Box w c, off) <- placeLine (slLine sl), not (T.null (bcText c))]

-- | The lines of the body of the first page, set.
firstPageBody :: PdfLayout -> [SetLine]
firstPageBody pl = [sl | p <- take 1 (plPages pl), (_, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)]]

{- | The space of a line of a frame at the start and at the end of the
region of its line: from the edge of the region to the first and from
the last character to the other edge.
-}
gaps :: Bool -> (Rect, SetLine) -> (Sp, Sp)
gaps vertical (r, sl) = case placed sl of
  [] -> (0, 0)
  cs@((_, s, _) : _) ->
    let (_, e, w) = last cs
        len = if vertical then rectH r else rectW r
     in (s, len - (e + w))

frameAlignTests :: [TestTree]
frameAlignTests =
  [ testCase "root ADR 0624 I1: a frame of three lines is set as without align, as left-justified and as the body" $ do
      (_, without) <- layoutOk (alignStyle "" ("text = \"" <> threeLines <> "\"\n")) (threeLines <> "\n") []
      (_, leftJustified) <- layoutOk (alignStyle "\n[paragraph-styles.body]\nalign = \"left-justified\"\n" ("text = \"" <> threeLines <> "\"\n")) (threeLines <> "\n") []
      frameWithout <- firstFrame without
      frameLeft <- firstFrame leftJustified
      let lines' = pfrLines frameWithout
          lastIx = length lines' - 1
      length lines' @?= 3
      map (placed . snd) (pfrLines frameLeft) @?= map (placed . snd) lines'
      map fst (pfrLines frameLeft) @?= map fst lines'
      -- the lines are those of the body of the same length, left-justified
      map placed (take 3 (firstPageBody without)) @?= map (placed . snd) lines'
      forM_ (zip [0 :: Int ..] lines') $ \(k, l) -> do
        let (s, e) = gaps False l
        (k, s) @?= (k, 0)
        if k < lastIx then (k, e) @?= (k, 0) else assertBool ("the last line ends short: " <> show e) (e > 0)
      -- the first two lines are justified: their glue stretches
      assertBool "a line stretches" (any ((> 0) . lineRatio . slLine . snd) (take 2 lines')),
    testCase "root ADR 0624 I2, I5: a line of center stands in the middle of its region" $ do
      f <- ornament "align = \"center\"\n" "" "飾りの文"
      case map (gaps False) (pfrLines f) of
        [(s, e)] -> assertBool (show (s, e)) (s > 0 && e >= 0 && abs (s - e) <= 1)
        other -> assertFailure (show other),
    testCase "root ADR 0624 I3, I5: a line of right as long as its region has no space at either end, a shorter one none at its end" $ do
      full <- ornament "align = \"right\"\n" "" (T.replicate 12 "字")
      map (gaps False) (pfrLines full) @?= [(0, 0)]
      short <- ornament "align = \"right\"\n" "" "飾りの文"
      map (snd . gaps False) (pfrLines short) @?= [0],
    testCase "root ADR 0624 I2, I4: center-justified justifies the first two lines and centres the last" $ do
      f <- ornament "align = \"center-justified\"\n" "" threeLines
      case map (gaps False) (pfrLines f) of
        [a, b, (s, e)] -> do
          (a, b) @?= ((0, 0), (0, 0))
          assertBool (show (s, e)) (s > 0 && abs (s - e) <= 1)
        other -> assertFailure (show other),
    testCase "root ADR 0624 I2, I4, I5: distributed fills a line of two characters and centres one" $ do
      two <- ornament "align = \"distributed\"\n" "" "飾文"
      map (gaps False) (pfrLines two) @?= [(0, 0)]
      one <- ornament "align = \"distributed\"\n" "" "飾"
      map (gaps False) (pfrLines one) @?= [(ptSp 55, ptSp 55)],
    testCase "root ADR 0624 I3: right in a vertical frame ends at the bottom of the region" $ do
      f <- ornament "align = \"right\"\n" "writing-mode = \"vertical\"\n" "飾りの文"
      pfrVertical f @?= True
      case map (gaps True) (pfrLines f) of
        [(s, e)] -> (s > 0, e) @?= (True, 0)
        other -> assertFailure (show other),
    testCase "root ADR 0624 I2, I5: center in a frame of a circle centres each line in its region" $ do
      let circle = "M 150 100 C 150 127.6142 127.6142 150 100 150 C 72.3858 150 50 127.6142 50 100 C 50 72.3858 72.3858 50 100 50 C 127.6142 50 150 72.3858 150 100 Z"
          keys = "path = \"" <> circle <> "\"\nunit = \"pt\"\nparagraph-style = \"orn\"\ntext = \"" <> T.replicate 3 "円の中に組む文" <> "\"\n"
      (_, pl) <- layoutOk (horizontalStyle <> "\n[paragraph-styles.orn]\nalign = \"center\"\n" <> frameDef "round" keys <> "\n[masters.body]\nframes = [\"round\"]\n") "本文。\n" []
      f <- firstFrame pl
      assertBool "lines" (length (pfrLines f) >= 3)
      assertBool "lines of different lengths" (length (nub (map (rectW . fst) (pfrLines f))) > 1)
      assertBool "a line short of its region" (any ((> 0) . fst . gaps False) (pfrLines f))
      forM_ (pfrLines f) $ \l -> let (s, e) = gaps False l in assertBool (show (s, e)) (s >= 0 && e >= 0 && abs (s - e) <= 1),
    testCase "root ADR 0624 I5: towards-spine has no space on the side of the spine on the left and the right pages" $ do
      (_, pl) <- layoutOk (horizontalStyle <> "\n[paragraph-styles.orn]\nalign = \"towards-spine\"\n" <> frameDef "f" (frameKeys <> "paragraph-style = \"orn\"\ntext = \"飾りの文\"\n") <> "\n[masters.body]\nframes = [\"f\"]\n") (longPara 80) []
      let frames = [(n, f) | (n, fs) <- Map.toList (plFrames pl), f <- fs]
      assertBool "both sides" (any (odd . fst) frames && any (even . fst) frames)
      forM_ frames $ \(n, f) -> forM_ (pfrLines f) $ \l -> do
        let (s, e) = gaps False l
            spineLeft = gutterSide False n == SideLeft
        (n, if spineLeft then s else e) @?= (n, 0)
        assertBool (show (n, s, e)) ((if spineLeft then e else s) > 0)
  ]

-- | The keys of the place of the frame of 'alignStyle'.
frameKeys :: T.Text
frameKeys = "x = \"20pt\"\ny = \"20pt\"\nwidth = \"120pt\"\nheight = \"100pt\"\n"

{- | The frame of a master page of horizontalStyle that holds a text in the
paragraph style orn of the keys, and its own keys.
-}
ornament :: BS.ByteString -> T.Text -> T.Text -> IO PlacedFrame
ornament styleKeys keys text = do
  (_, pl) <- layoutOk (horizontalStyle <> "\n[paragraph-styles.orn]\n" <> styleKeys <> frameDef "f" (frameKeys <> keys <> "paragraph-style = \"orn\"\ntext = \"" <> text <> "\"\n") <> "\n[masters.body]\nframes = [\"f\"]\n") "本文。\n" []
  firstFrame pl
