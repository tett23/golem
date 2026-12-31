{- | The languages, shared between the two suites so that each of them takes
half of the time (root ADR 0873). A new language goes to the shorter suite.
-}
module Languages (Half (..), tests) where

import AdaSpec qualified
import CMakeSpec qualified
import CSharpSpec qualified
import CSpec qualified
import ClojureSpec qualified
import CobolSpec qualified
import CommonLispSpec qualified
import CppSpec qualified
import CssSpec qualified
import DartSpec qualified
import Data.Text (Text)
import DiffSpec qualified
import DjangoTemplateSpec qualified
import DockerfileSpec qualified
import DosBatSpec qualified
import ElixirSpec qualified
import ErlangSpec qualified
import FSharpSpec qualified
import FasmSpec qualified
import FortranFixedSpec qualified
import FortranFreeSpec qualified
import GdScriptSpec qualified
import GlslSpec qualified
import GnuAssemblerSpec qualified
import GoSpec qualified
import Golem.Highlight (Bundled (..))
import GraphQlSpec qualified
import GroovySpec qualified
import HaskellSpec qualified
import HtmlSpec qualified
import IniSpec qualified
import InvariantsSpec qualified
import JavaScriptSpec qualified
import JavaSpec qualified
import JinjaSpec qualified
import JsonSpec qualified
import JuliaSpec qualified
import KotlinSpec qualified
import LuaSpec qualified
import MakefileSpec qualified
import MandocSpec qualified
import MarkdownSpec qualified
import MatlabSpec qualified
import MipsSpec qualified
import MonoBasicSpec qualified
import NasmSpec qualified
import NixSpec qualified
import OCamlSpec qualified
import ObjectiveCSpec qualified
import OctaveSpec qualified
import PascalSpec qualified
import PerlSpec qualified
import PhpSpec qualified
import PowerShellSpec qualified
import ProtobufSpec qualified
import PythonSpec qualified
import RSpec qualified
import RoffSpec qualified
import RubySpec qualified
import RustSpec qualified
import ScalaSpec qualified
import ScssSpec qualified
import ShellSpec qualified
import SqlSpec qualified
import SwiftSpec qualified
import TerraformSpec qualified
import Test.Tasty (TestTree)
import TexSpec qualified
import TomlSpec qualified
import TypeScriptSpec qualified
import VueSpec qualified
import XmlSpec qualified
import XsltSpec qualified
import YamlSpec qualified
import ZigSpec qualified

data Half = First | Second
  deriving stock (Eq)

-- | The invariants of the languages of a half, and the examples of each.
tests :: Half -> [TestTree]
tests half = InvariantsSpec.tests [(language, opens) | (language, (_, opens, _)) <- mine] : [examples | (_, (_, _, examples)) <- mine]
  where
    mine = [(language, spec) | language <- [minBound .. maxBound], let spec@(h, _, _) = specOf language, h == half]

-- | The suite of a language, the ways to open what nests in it, and its examples.
specOf :: Bundled -> (Half, [Text], TestTree)
specOf = \case
  Haskell -> (First, HaskellSpec.opens, HaskellSpec.tests)
  Toml -> (First, TomlSpec.opens, TomlSpec.tests)
  Shell -> (Second, ShellSpec.opens, ShellSpec.tests)
  Rust -> (Second, RustSpec.opens, RustSpec.tests)
  TypeScript -> (First, TypeScriptSpec.opens, TypeScriptSpec.tests)
  Json -> (Second, JsonSpec.opens, JsonSpec.tests)
  Lua -> (Second, LuaSpec.opens, LuaSpec.tests)
  Tex -> (Second, TexSpec.opens, TexSpec.tests)
  Markdown -> (First, MarkdownSpec.opens, MarkdownSpec.tests)
  Yaml -> (Second, YamlSpec.opens, YamlSpec.tests)
  Diff -> (Second, DiffSpec.opens, DiffSpec.tests)
  JavaScript -> (First, JavaScriptSpec.opens, JavaScriptSpec.tests)
  Html -> (First, HtmlSpec.opens, HtmlSpec.tests)
  Css -> (Second, CssSpec.opens, CssSpec.tests)
  Sql -> (First, SqlSpec.opens, SqlSpec.tests)
  Python -> (Second, PythonSpec.opens, PythonSpec.tests)
  Java -> (First, JavaSpec.opens, JavaSpec.tests)
  CSharp -> (Second, CSharpSpec.opens, CSharpSpec.tests)
  Cpp -> (First, CppSpec.opens, CppSpec.tests)
  PowerShell -> (Second, PowerShellSpec.opens, PowerShellSpec.tests)
  C -> (Second, CSpec.opens, CSpec.tests)
  Php -> (First, PhpSpec.opens, PhpSpec.tests)
  Go -> (Second, GoSpec.opens, GoSpec.tests)
  Kotlin -> (First, KotlinSpec.opens, KotlinSpec.tests)
  Xml -> (Second, XmlSpec.opens, XmlSpec.tests)
  Ruby -> (Second, RubySpec.opens, RubySpec.tests)
  Ini -> (Second, IniSpec.opens, IniSpec.tests)
  Ada -> (First, AdaSpec.opens, AdaSpec.tests)
  Clojure -> (Second, ClojureSpec.opens, ClojureSpec.tests)
  CMake -> (First, CMakeSpec.opens, CMakeSpec.tests)
  Cobol -> (Second, CobolSpec.opens, CobolSpec.tests)
  CommonLisp -> (First, CommonLispSpec.opens, CommonLispSpec.tests)
  Dart -> (Second, DartSpec.opens, DartSpec.tests)
  DjangoTemplate -> (First, DjangoTemplateSpec.opens, DjangoTemplateSpec.tests)
  Dockerfile -> (Second, DockerfileSpec.opens, DockerfileSpec.tests)
  DosBat -> (First, DosBatSpec.opens, DosBatSpec.tests)
  Elixir -> (Second, ElixirSpec.opens, ElixirSpec.tests)
  Erlang -> (First, ErlangSpec.opens, ErlangSpec.tests)
  Fasm -> (Second, FasmSpec.opens, FasmSpec.tests)
  FortranFixed -> (First, FortranFixedSpec.opens, FortranFixedSpec.tests)
  FortranFree -> (Second, FortranFreeSpec.opens, FortranFreeSpec.tests)
  FSharp -> (First, FSharpSpec.opens, FSharpSpec.tests)
  GdScript -> (Second, GdScriptSpec.opens, GdScriptSpec.tests)
  Glsl -> (First, GlslSpec.opens, GlslSpec.tests)
  GnuAssembler -> (Second, GnuAssemblerSpec.opens, GnuAssemblerSpec.tests)
  GraphQl -> (First, GraphQlSpec.opens, GraphQlSpec.tests)
  Groovy -> (Second, GroovySpec.opens, GroovySpec.tests)
  Jinja -> (First, JinjaSpec.opens, JinjaSpec.tests)
  Julia -> (Second, JuliaSpec.opens, JuliaSpec.tests)
  Makefile -> (First, MakefileSpec.opens, MakefileSpec.tests)
  Mandoc -> (Second, MandocSpec.opens, MandocSpec.tests)
  Matlab -> (First, MatlabSpec.opens, MatlabSpec.tests)
  Mips -> (Second, MipsSpec.opens, MipsSpec.tests)
  MonoBasic -> (First, MonoBasicSpec.opens, MonoBasicSpec.tests)
  Nasm -> (Second, NasmSpec.opens, NasmSpec.tests)
  Nix -> (First, NixSpec.opens, NixSpec.tests)
  ObjectiveC -> (Second, ObjectiveCSpec.opens, ObjectiveCSpec.tests)
  OCaml -> (First, OCamlSpec.opens, OCamlSpec.tests)
  Octave -> (Second, OctaveSpec.opens, OctaveSpec.tests)
  Pascal -> (First, PascalSpec.opens, PascalSpec.tests)
  Perl -> (Second, PerlSpec.opens, PerlSpec.tests)
  Protobuf -> (First, ProtobufSpec.opens, ProtobufSpec.tests)
  R -> (Second, RSpec.opens, RSpec.tests)
  Roff -> (First, RoffSpec.opens, RoffSpec.tests)
  Scala -> (Second, ScalaSpec.opens, ScalaSpec.tests)
  Scss -> (First, ScssSpec.opens, ScssSpec.tests)
  Swift -> (Second, SwiftSpec.opens, SwiftSpec.tests)
  Terraform -> (First, TerraformSpec.opens, TerraformSpec.tests)
  Vue -> (Second, VueSpec.opens, VueSpec.tests)
  Xslt -> (First, XsltSpec.opens, XsltSpec.tests)
  Zig -> (Second, ZigSpec.opens, ZigSpec.tests)
