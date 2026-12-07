{- | The positioned groups of root ADR 0597: bases and attachments placed
from one origin, drawn by adding the origins of the children to their
own, each glyph with the text-drawing operators of its font. The groups
are made here as the composer of mathematics would make them.
-}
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
    "root ADR 0597: positioned groups"
    [ testCase "root ADR 0597 I5, I6, A4: x with a superscript and a narrower subscript draws each at its offset from the origin" $ do
        -- xᵢʲ: the superscript is wider than the subscript; both start at the advance of x
        let group = PositionedGroup (glyph 1 50 (0, 0) :| []) [glyph 2 30 (50, 40), glyph 3 12 (50, -20)] (PositionedMetrics 80 90 (-30) Nothing) Nothing
        positionedMarks (const id) (100, 200) group
          @?= [drawn [(1, 100, 200), (2, 150, 240), (3, 150, 180)]],
      testCase "root ADR 0597 I5, I6, A4: a subscript of a subscript adds the origins of the nested groups" $ do
        let inner = PositionedGroup (glyph 4 20 (0, 0) :| []) [glyph 5 10 (20, -8)] (PositionedMetrics 30 15 (-12) Nothing) Nothing
            middle = PositionedGroup (glyph 3 25 (0, 0) :| []) [Placement (25, -10) (PositionedNested inner)] (PositionedMetrics 55 20 (-25) Nothing) Nothing
            group = PositionedGroup (glyph 1 50 (0, 0) :| []) [Placement (50, -20) (PositionedNested middle)] (PositionedMetrics 105 60 (-45) Nothing) Nothing
        positionedMarks (const id) (0, 0) group
          @?= [drawn [(1, 0, 0)], drawn [(3, 50, -20)], drawn [(4, 75, -30), (5, 95, -38)]],
      testCase "root ADR 0597 I5, I6, A4: an accent wider than its base reaches past both sides and is drawn there" $ do
        -- the accent is 90 wide over a base of 50: it starts 20 left of the origin
        let group = PositionedGroup (glyph 1 50 (0, 0) :| []) [glyph 2 90 (-20, 70)] (PositionedMetrics 50 100 0 (Just (Rect (-20) 0 90 100))) Nothing
        positionedMarks (const id) (10, 10) group @?= [drawn [(1, 10, 10), (2, -10, 80)]],
      testCase "root ADR 0597 I5: the advance and the logical dimensions of a group do not move what it draws" $ do
        let group metrics = PositionedGroup (glyph 1 50 (0, 0) :| [glyph 6 40 (50, 0)]) [glyph 2 90 (-20, 70), glyph 3 12 (50, -20)] metrics Nothing
            narrow = PositionedMetrics 60 70 (-10) Nothing
            wide = PositionedMetrics 200 300 (-150) (Just (Rect (-20) (-20) 110 160))
        positionedMetrics (group narrow) @?= narrow
        positionedMetrics (group wide) @?= wide
        positionedMarks (const id) (5, 5) (group narrow) @?= positionedMarks (const id) (5, 5) (group wide),
      testCase "root ADR 0597 I6: each glyph is drawn with the text-drawing operators of its font, with the code of that font" $ do
        let other = P.FontRef 4
            group = PositionedGroup (glyph 1 50 (0, 0) :| []) [Placement (0, 60) (PositionedRun other 7 style [PositionedGlyph 9 20 (0, 0), PositionedGlyph 8 20 (20, 0)])] (PositionedMetrics 50 80 0 Nothing) Nothing
            code (P.FontRef k) g = 1000 * k + g
        positionedMarks code (0, 0) group
          @?= [P.GlyphRun font 10 [(2001, 0, 0)], P.GlyphRun other 7 [(4009, 0, 60), (4008, 20, 60)]],
      testCase "root ADR 0597 I6: a scaled run and a run with a synthetic slant keep their operators, unscaled runs save no graphics state" $ do
        let slanted = P.RunStyle 1000 False (1 / 5) 0
            scaled = P.RunStyle 900 False 0 0
            run st gid at = Placement at (PositionedRun font 10 st [PositionedGlyph gid 20 (0, 0)])
            group = PositionedGroup (run style 1 (0, 0) :| [run scaled 2 (20, 0)]) [run slanted 3 (0, 30)] (PositionedMetrics 40 50 0 Nothing) Nothing
        positionedMarks (const id) (0, 0) group
          @?= [drawn [(1, 0, 0)], P.ScaledGlyphRun font 10 900 [(2, 20, 0)], P.StyledGlyphRun slanted font 10 [(3, 0, 30)]],
      testCase "root ADR 0597 I3, A4: the text of the outermost group with one is given once, around everything it draws" $ do
        let nested = PositionedGroup (glyph 3 23 (0, 0) :| []) [glyph 4 11 (18, -7)] (PositionedMetrics 34 20 (-9) Nothing) (Just (PositionedSource (2, 4) "ij"))
            group =
              PositionedGroup
                (glyph 1 50 (0, 0) :| [])
                [glyph 2 18 (50, 49), Placement (50, -28) (PositionedNested nested), glyph 5 0 (-20, 84)]
                (PositionedMetrics 120 140 (-65) (Just (Rect (-20) (-75) 160 230)))
                (Just (PositionedSource (0, 4) "xaij"))
        positionedMarks (const id) (100, 200) group
          @?= [P.ActualText "xaij" [drawn [(1, 100, 200), (2, 150, 249)], drawn [(3, 150, 172), (4, 168, 165)], drawn [(5, 80, 284)]]]
        -- without text of its own, the text of the nested group is given around it alone
        positionedMarks (const id) (0, 0) group {positionedSource = Nothing}
          @?= [drawn [(1, 0, 0), (2, 50, 49)], P.ActualText "ij" [drawn [(3, 50, -28), (4, 68, -35)]], drawn [(5, -20, 84)]]
    ]
  where
    font = P.FontRef 2
    style = P.RunStyle 1000 False 0 0
    glyph gid advance at = Placement at (PositionedRun font 10 style [PositionedGlyph gid advance (0, 0)])
    drawn = P.GlyphRun font 10
