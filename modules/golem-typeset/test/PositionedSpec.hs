module PositionedSpec (positionedTests) where

import Data.List.NonEmpty (NonEmpty (..))
import Golem.LayoutSpec (Rect (..))
import Golem.Pdf qualified as P
import Golem.Typeset.Positioned
import Test.Tasty
import Test.Tasty.HUnit

positionedTests :: TestTree
positionedTests =
  testGroup
    "root ADR 0597 I5, I6, A4: positioned groups"
    [ testCase "unequal superscript and subscript and a wide accent preserve group dimensions" $ do
        let metrics = PositionedMetrics 120 140 (-65) (Just (Rect (-20) (-75) 160 230))
            nested = PositionedGroup (glyph 3 23 (0, 0) :| []) [glyph 4 11 (18, -7)] (PositionedMetrics 34 20 (-9) Nothing) (Just (PositionedSource (2, 4) "ij"))
            group =
              PositionedGroup
                (glyph 1 50 (0, 0) :| [])
                [glyph 2 18 (50, 49), Placement (50, -28) (PositionedNested nested), glyph 5 0 (-20, 84)]
                metrics
                (Just (PositionedSource (0, 4) "xaij"))
        positionedMetrics group @?= metrics
        positionedMarks (const id) (100, 200) group
          @?= [P.ActualText "xaij" [drawn 1 (100, 200), drawn 2 (150, 249), drawn 3 (150, 172), drawn 4 (168, 165), drawn 5 (80, 284)]]
    ]
  where
    font = P.FontRef 2
    style = P.RunStyle 1000 False 0 0
    glyph gid advance at = Placement at (PositionedRun font 10 style [PositionedGlyph gid advance (0, 0)])
    drawn gid (x, y) = P.StyledGlyphRun style font 10 [(gid, x, y)]
