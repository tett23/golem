{- | The languages, shared between the two suites so that each of them takes
half of the time (root ADR 0873). A new language goes to the shorter suite.
-}
module Languages (Half (..), tests) where

import CSharpSpec qualified
import CSpec qualified
import CppSpec qualified
import CssSpec qualified
import Data.Text (Text)
import DiffSpec qualified
import GoSpec qualified
import Golem.Highlight (Bundled (..))
import HaskellSpec qualified
import HtmlSpec qualified
import IniSpec qualified
import InvariantsSpec qualified
import JavaScriptSpec qualified
import JavaSpec qualified
import JsonSpec qualified
import KotlinSpec qualified
import LuaSpec qualified
import MarkdownSpec qualified
import PhpSpec qualified
import PowerShellSpec qualified
import PythonSpec qualified
import RubySpec qualified
import RustSpec qualified
import ShellSpec qualified
import SqlSpec qualified
import Test.Tasty (TestTree)
import TexSpec qualified
import TomlSpec qualified
import TypeScriptSpec qualified
import XmlSpec qualified
import YamlSpec qualified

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
