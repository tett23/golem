module Main (main) where

import AnchorSpec qualified
import AstShapeSpec qualified
import CSTSpec qualified
import DivSpec qualified
import ExprKeywordSpec qualified
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import JoinTextSpec qualified
import LabelSafetySpec qualified
import LowerSpec qualified
import ParserSpec qualified
import SourceSettingsSpec qualified
import SplatEscapeSpec qualified
import Test.Tasty

main :: IO ()
main = enterPackageDirectory >> defaultMain (testGroup "golem-parser" [AnchorSpec.tests, CSTSpec.tests, ParserSpec.tests, AstShapeSpec.tests, LowerSpec.tests, LabelSafetySpec.tests, SourceSettingsSpec.tests, SplatEscapeSpec.tests, DivSpec.tests, JoinTextSpec.tests, ExprKeywordSpec.tests])
