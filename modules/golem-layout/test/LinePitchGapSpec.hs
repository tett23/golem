-- | The distance between the faces of two lines in free placement (root ADR 0489).
module LinePitchGapSpec (linePitchGapTests) where

import Control.Monad (forM_, unless)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Layout.FreeGeometry (faceOffset)
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp (..))
import PaginateFixtures (breakingBefore, noAvoid)
import Test.Tasty
import Test.Tasty.HUnit

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

-- | A column tall enough for two of the tallest lines and the widest space.
settings :: PhysicalSettings
settings = PhysicalSettings 16 10 100 100 0 (ColumnSet 1 0 0 0) Map.empty Map.empty Map.empty Map.empty Map.empty Nothing Set.empty noAvoid Map.empty breakingBefore

-- | Every pitch and face of 1 to 24 sp whose face is not larger than the pitch.
pitches :: [(Sp, Sp)]
pitches = [(Sp p, Sp f) | p <- [1 .. 24], f <- [1 .. p]]

{- | The distance from the end of the face of line 0 to the start of the
face of line 1, as paginatePhysical places their line boxes.
-}
gap :: PhysicalSettings -> (Sp, Sp) -> (Sp, Sp) -> [FlowAt Sp] -> Either String Sp
gap cfg (p1, f1) (p2, f2) flows =
  case paginatePhysical cfg {physicalPitches = Map.fromList [(0, p1), (1, p2)], physicalFaces = Map.fromList [(0, f1), (1, f2)]} flows of
    Left failure -> Left (show failure)
    Right [page] | [(a0, SLine 0), (a1, SLine 1)] <- poSlots page -> Right ((a1 + faceOffset p2 f2) - (a0 + faceOffset p1 f1 + f1))
    Right pages -> Left ("not one page of two lines: " <> show (map poSlots pages))

linePitchGapTests :: TestTree
linePitchGapTests =
  testGroup
    "faces of free placement (root ADR 0489)"
    [ testCase "root ADR 0489 I2: the lines of one paragraph are p - f apart" $
        forM_ pitches $ \(p, f) ->
          gap settings (p, f) (p, f) [FParagraph defaultKeep [line 0, line 1]] @?= Right (p - f),
      testCase "root ADR 0489 I2: at a paragraph boundary, faces not larger than their pitches never overlap" $
        forM_ [(a, b, Sp s) | a <- pitches, b <- pitches, s <- [0 .. 4]] $ \(a, b, s) ->
          case gap settings a b [FParagraph defaultKeep [line 0], FSpace s, FParagraph defaultKeep [line 1]] of
            Left failure -> assertFailure (show (a, b, s) <> ": " <> failure)
            Right g -> unless (g >= 0) (assertFailure (show (a, b, s) <> ": the faces overlap by " <> show (negate g)))
    ]
