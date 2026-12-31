module Main (main) where

import AnchorSpec qualified
import AstShapeSpec qualified
import CSTSpec qualified
import CaptionQuoteSpec qualified
import ConflictSpec qualified
import CrlfSpec qualified
import DivSpec qualified
import DollarMathSpec qualified
import ExprKeywordSpec qualified
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import GreenConvertSpec qualified
import InlineTikzSpec qualified
import JoinTextSpec qualified
import LabelSafetySpec qualified
import LowerSpec qualified
import MathSpec qualified
import MemoRepeatSpec qualified
import ParserSpec qualified
import ProseArgSpec qualified
import QuoteSpec qualified
import SourceSettingsSpec qualified
import SplatEscapeSpec qualified
import SymbolArgumentSpec qualified
import Test.Tasty

main :: IO ()
main = enterPackageDirectory >> defaultMain (testGroup "golem-parser" [AnchorSpec.tests, ConflictSpec.tests, CrlfSpec.tests, CSTSpec.tests, GreenConvertSpec.tests, ParserSpec.tests, AstShapeSpec.tests, LowerSpec.tests, LabelSafetySpec.tests, MemoRepeatSpec.tests, SourceSettingsSpec.tests, SplatEscapeSpec.tests, DivSpec.tests, QuoteSpec.tests, JoinTextSpec.tests, ExprKeywordSpec.tests, DollarMathSpec.tests, MathSpec.tests, InlineTikzSpec.tests, CaptionQuoteSpec.tests, ProseArgSpec.tests, SymbolArgumentSpec.tests])
