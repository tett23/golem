module Main (main) where

import AlongSpec qualified
import FlattenSpec qualified
import OutlineSpec qualified
import PaintedSpec qualified
import PathDataSpec qualified
import ReachSpec qualified
import RegionSpec qualified
import Test.Tasty

main :: IO ()
main =
  defaultMain
    ( testGroup
        "golem-geometry (root ADR 0437)"
        [RegionSpec.tests, FlattenSpec.tests, OutlineSpec.tests, PathDataSpec.tests, ReachSpec.tests, AlongSpec.tests, PaintedSpec.tests]
    )
