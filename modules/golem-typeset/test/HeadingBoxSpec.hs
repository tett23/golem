{- | The box of a heading across its lines (root ADR 0720): I2, I4 and I5,
on the heading blocks of the layout.
-}
module HeadingBoxSpec (headingBoxTests) where

import Golem.Layout.Paginate (HeadingBlock (..), headingBlockAligned)
import Golem.LayoutSpec (Rect (..))
import Golem.Length (Sp (..), Unit (..), toSp, zwToSp)
import Golem.Project.Style.Types (HeadingBlockAlign (..))
import Golem.Typeset.Box (cornerRadius, headingBoxAcross, headingBoxInArea)
import Test.Tasty
import Test.Tasty.HUnit

-- | The grid of the table of the ADR: 13Q on a pitch of 22H, and a heading of 20Q.
body, pitch, size :: Sp
body = toSp Q 13
pitch = toSp H 22
size = toSp Q 20

-- | The area of the grid lines of a heading block: from the start of the line box of its first grid line, from the start of its face.
areaOf :: HeadingBlock -> (Sp, Sp)
areaOf hb = (negate (Sp (unSp (pitch - body) `div` 2)), fromIntegral (hbSpan hb) * pitch)

-- | Whether two lengths are within an sp of each other: a length in mm is rounded to sp once.
near :: Sp -> Sp -> Bool
near a b = abs (a - b) <= 1

headingBoxTests :: TestTree
headingBoxTests =
  testGroup
    "the box of a heading (root ADR 0720)"
    [ testCase "root ADR 0720 I2: a heading of one line of 20Q with the padding of 0.5zw is from t - 2.5 mm to b + 2.5 mm" $ do
        let hb = headingBlockAligned HeadingCenter body pitch size 1 1
            d = zwToSp size 0.5
            (start, across) = headingBoxAcross (hbOffset hb) (hbPitch hb) 1 size d
        assertBool "the padding is 2.5 mm" (near d (toSp Mm 2.5))
        start @?= hbOffset hb - d
        across @?= size + 2 * d
        assertBool (show across) (near across (toSp Mm 10)),
      testCase "root ADR 0720 I2: a heading of two lines is from the face of its first line to that of its second, a heading pitch apart" $ do
        let hb = headingBlockAligned HeadingCenter body pitch size 2 1
            d = toSp Mm 1
            (start, across) = headingBoxAcross (hbOffset hb) (hbPitch hb) 2 size d
        start @?= hbOffset hb - d
        across @?= hbPitch hb + size + 2 * d,
      testCase "root ADR 0720 I4: a radius of 10 mm on a box 6 mm high is 3 mm" $ do
        let hb = headingBlockAligned HeadingCenter body pitch size 1 1
            (_, across) = headingBoxAcross (hbOffset hb) (hbPitch hb) 1 size (toSp Mm 0.5)
            rect = Rect 0 0 (toSp Mm 100) across
        assertBool (show across) (near across (toSp Mm 6))
        cornerRadius (toSp Mm 10) rect @?= toRational (unSp across) / 2,
      testCase "root ADR 0720 I5: a heading of one line in three grid lines of 22H, 16.5 mm: a padding of 3.25 mm is in the area" $ do
        let hb = headingBlockAligned HeadingCenter body pitch size 1 3
            box@(_, across) = headingBoxAcross (hbOffset hb) (hbPitch hb) 1 size (toSp Mm 3.25)
        hbSpan hb @?= 3
        assertBool (show across) (near across (toSp Mm 11.5))
        assertBool "in the area" (headingBoxInArea (areaOf hb) box),
      testCase "root ADR 0720 I5: the padding of 5.75 mm that meets the end of the area is in it, and one sp more is not" $ do
        let hb = headingBlockAligned HeadingCenter body pitch size 1 3
            (areaStart, areaAcross) = areaOf hb
            -- the padding that puts the start of the box on that of the area
            d = hbOffset hb - areaStart
            boxOf x = headingBoxAcross (hbOffset hb) (hbPitch hb) 1 size x
        assertBool (show d) (near d (toSp Mm 5.75))
        assertBool (show areaAcross) (near areaAcross (toSp Mm 16.5))
        fst (boxOf d) @?= areaStart
        assertBool "a box on the ends of the area is in it" (headingBoxInArea (areaOf hb) (boxOf d))
        assertBool "a box an sp past them is not" (not (headingBoxInArea (areaOf hb) (boxOf (d + 1))))
        -- the area does not change with the padding: the heading takes the same grid lines
        hbSpan (headingBlockAligned HeadingCenter body pitch size 1 3) @?= 3
    ]
