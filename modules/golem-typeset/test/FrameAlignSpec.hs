{- | The lines of a paragraph of a text frame aligned by the align of its
paragraph style (root ADR 0624): broken as the body breaks them and moved
along their lines by 'frameLineShifts'.
-}
module FrameAlignSpec (frameAlignTests) where

import Control.Monad (forM_, when)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Layout.Japanese (composeInlines, defaultComposeEnv)
import Golem.Layout.KnuthPlass (BoxContent (..), Breaks (..), Item (..), Line (..), defaultParams, lineOverfull, placeLine)
import Golem.LayoutSpec (Side (..), gutterSide)
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (ParaAlign (..))
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.Typeset.Flow.Units (breakAlignedIn, frameLineShifts, paraLayoutAlign)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit (testCase, (@?=))
import Test.Tasty.Hedgehog (testProperty)

-- | The size of the type, 10pt.
size :: Sp
size = 655360

{- | The lines of a text set in a line of a width, as a frame on a page sets
them: each line with the space from the start of its region to its first
character and from its last character to the end of the region.
-}
setIn :: Bool -> Int -> Bool -> ParaAlign -> Sp -> T.Text -> ([Line], [(Sp, Sp, Int)])
setIn bindingRight page vertical a width t =
  let env = defaultComposeEnv size
      items = fst (composeInlines env [Text (mkSpan (FileId 0) 0 0) t])
      ls = brLines (breakAlignedIn env (paraLayoutAlign a) defaultParams (const width) items)
      shifts = frameLineShifts bindingRight page vertical a ls
      gapsOf l shift = case [(off, w) | (Box w c, off) <- placeLine l, not (T.null (bcText c))] of
        [] -> (0, 0, 0)
        cs@((s, _) : _) -> let (e, w) = last cs in (shift + s, width - (shift + e + w), length cs)
   in (ls, zipWith gapsOf ls shifts)

-- | Whether the glue of a line stretches.
stretches :: Line -> Bool
stretches l = any (\case Glue {itemStretch = y} -> y > 0; _ -> False) (lineItems l)

frameAlignTests :: [TestTree]
frameAlignTests =
  [ testCase "root ADR 0624 I1: left-justified and the default move no line of a frame" $
      forM_ [1 .. 40] $ \n -> do
        let (_, gs) = setIn False 1 False ParaLeftJustified (size * 12 + 3) (T.replicate n "字")
        map (\(s, _, _) -> s) gs @?= map (const 0) gs,
    testProperty "root ADR 0624 I2, I3, I4, I5: the spaces of the lines of a frame at the ends of their regions" $ property $ do
      a <- forAll (Gen.enumBounded :: Gen ParaAlign)
      vertical <- forAll Gen.bool
      bindingRight <- forAll Gen.bool
      page <- forAll (Gen.int (Range.linear 1 6))
      width <- forAll (Sp <$> Gen.integral (Range.linear (8 * unSp size) (40 * unSp size)))
      n <- forAll (Gen.int (Range.linear 1 60))
      let (ls, gs) = setIn bindingRight page vertical a width (T.replicate n "字")
          lastIx = length ls - 1
          spineLeft = gutterSide bindingRight page == SideLeft
      assert (not (any lineOverfull ls))
      forM_ (zip3 [0 :: Int ..] ls gs) $ \(k, l, (s, e, count)) -> do
        annotateShow (k, s, e, count)
        let final = k == lastIx
            justified = case a of
              ParaLeftJustified -> not final
              ParaCenterJustified -> not final
              ParaRightJustified -> not final
              ParaFullyJustified -> not final || stretches l
              _ -> False
        -- I5
        assert (s >= 0 && e >= 0)
        -- I2
        when (a == ParaCenter || (a == ParaCenterJustified && final) || (a == ParaDistributed && count == 1)) $
          assert (abs (s - e) <= 1)
        -- I3
        when (a == ParaRight || (a == ParaRightJustified && final)) $ e === 0
        -- I4
        when (justified || (a == ParaDistributed && count >= 2)) $ (s, e) === (0, 0)
        -- the start of the line, and the side of the spine of a horizontal frame
        when (a `elem` [ParaLeft, ParaLeftJustified] && (final || a == ParaLeft)) $ s === 0
        when (a `elem` [ParaTowardsSpine, ParaAwayFromSpine]) $
          if vertical || spineLeft == (a == ParaTowardsSpine) then s === 0 else e === 0,
    testCase "root ADR 0624 I2, I4: two characters of distributed fill the line and one stands in its middle" $ do
      let width = size * 10
          (_, two) = setIn False 1 False ParaDistributed width "字字"
          (_, one) = setIn False 1 False ParaDistributed width "字"
      map (\(s, e, _) -> (s, e)) two @?= [(0, 0)]
      map (\(s, e, _) -> (s, e)) one @?= [(Sp (unSp size * 9 `div` 2), Sp (unSp size * 9 - unSp size * 9 `div` 2))]
  ]
