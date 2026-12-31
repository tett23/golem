module Main (main) where

import BlockBodySpec qualified
import BuiltinSpec qualified
import CitationArgumentSpec qualified
import CiteSpec qualified
import ConflictSpec qualified
import DeferredSpec qualified
import DiagnosticSitesSpec qualified
import DiagnosticSplitSpec qualified
import DisplayMathSpec qualified
import ExceptionsSpec qualified
import ExprKeywordSpec qualified
import ExprSpec qualified
import FigureOutlineSpec qualified
import FigurePlacementSpec qualified
import FileSpec qualified
import FillDistributeSpec qualified
import FollowOnSpec qualified
import FrameImageSpec qualified
import FunctionSpec qualified
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import ImportAliasSpec qualified
import ImportListSpec qualified
import IndexKindSpec qualified
import IndexTermSpec qualified
import JoinTextSpec qualified
import LangSpec qualified
import LinkSpec qualified
import MasterSpec qualified
import MathSpec qualified
import NaturalSpec qualified
import NoteSpec qualified
import OperatorSpec qualified
import OriginSpec qualified
import OverrideAllSpec qualified
import OverrideImportSpec qualified
import ParagraphBlocksSpec qualified
import ParagraphStyleControlsSpec qualified
import PathSpec qualified
import QuoteSpec qualified
import RangeSpec qualified
import RationalSpec qualified
import RegexStyleSpec qualified
import RubyNotationSpec qualified
import ShySpec qualified
import StaticLiteralSpec qualified
import StyleArgumentsSpec qualified
import SymbolArgumentSpec qualified
import TableAttributesSpec qualified
import TableJoinSpec qualified
import TableSpec qualified
import TableStyleSpec qualified
import Test.Tasty
import UnconvertedSpec qualified
import VarsSpec qualified

main :: IO ()
main = enterPackageDirectory >> defaultMain (testGroup "golem-eval" [ParagraphBlocksSpec.tests, DisplayMathSpec.tests, UnconvertedSpec.tests, ExprSpec.tests, ExprKeywordSpec.tests, FileSpec.tests, FigureOutlineSpec.tests, MasterSpec.tests, FrameImageSpec.tests, FigurePlacementSpec.tests, RegexStyleSpec.tests, OperatorSpec.tests, DeferredSpec.tests, DiagnosticSitesSpec.tests, BuiltinSpec.tests, StaticLiteralSpec.tests, TableSpec.tests, TableAttributesSpec.tests, TableStyleSpec.tests, NoteSpec.tests, CitationArgumentSpec.tests, CiteSpec.tests, IndexKindSpec.tests, IndexTermSpec.tests, RubyNotationSpec.tests, RationalSpec.tests, NaturalSpec.tests, RangeSpec.tests, FunctionSpec.tests, ImportListSpec.tests, ImportAliasSpec.tests, OverrideImportSpec.tests, OverrideAllSpec.tests, VarsSpec.tests, LinkSpec.tests, LangSpec.tests, ShySpec.tests, FillDistributeSpec.tests, ExceptionsSpec.tests, ParagraphStyleControlsSpec.tests, StyleArgumentsSpec.tests, BlockBodySpec.tests, FollowOnSpec.tests, PathSpec.tests, OriginSpec.tests, JoinTextSpec.tests, DiagnosticSplitSpec.tests, QuoteSpec.tests, TableJoinSpec.tests, MathSpec.tests, ConflictSpec.tests, SymbolArgumentSpec.tests])
