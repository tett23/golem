module Main (main) where

import ConformanceSpec qualified
import CountsSpec qualified
import FontMatchSpec qualified
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import LatinSpec qualified
import ScriptSpec qualified
import SegmentSpec qualified
import Test.Tasty

main :: IO ()
main =
  enterPackageDirectory
    >> defaultMain
      ( testGroup
          "golem-unicode (docs/adr ADR 0411)"
          [ScriptSpec.tests, LatinSpec.tests, ConformanceSpec.tests, SegmentSpec.tests, CountsSpec.tests, FontMatchSpec.tests]
      )
