module Main (main) where

import CSharpSpec qualified
import CSpec qualified
import CppSpec qualified
import CssSpec qualified
import DiffSpec qualified
import GoSpec qualified
import Golem.Highlight
import HaskellSpec qualified
import HtmlSpec qualified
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
import Test.Tasty (defaultMain, testGroup)
import TexSpec qualified
import TomlSpec qualified
import TypeScriptSpec qualified
import XmlSpec qualified
import YamlSpec qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "golem-highlight"
      [ InvariantsSpec.tests $ \case
          Haskell -> HaskellSpec.opens
          Toml -> TomlSpec.opens
          Shell -> ShellSpec.opens
          Rust -> RustSpec.opens
          TypeScript -> TypeScriptSpec.opens
          Json -> JsonSpec.opens
          Lua -> LuaSpec.opens
          Tex -> TexSpec.opens
          Markdown -> MarkdownSpec.opens
          Yaml -> YamlSpec.opens
          Diff -> DiffSpec.opens
          JavaScript -> JavaScriptSpec.opens
          Html -> HtmlSpec.opens
          Css -> CssSpec.opens
          Sql -> SqlSpec.opens
          Python -> PythonSpec.opens
          Java -> JavaSpec.opens
          CSharp -> CSharpSpec.opens
          Cpp -> CppSpec.opens
          PowerShell -> PowerShellSpec.opens
          C -> CSpec.opens
          Php -> PhpSpec.opens
          Go -> GoSpec.opens
          Kotlin -> KotlinSpec.opens
          Xml -> XmlSpec.opens
          Ruby -> RubySpec.opens,
        HaskellSpec.tests,
        TomlSpec.tests,
        ShellSpec.tests,
        RustSpec.tests,
        TypeScriptSpec.tests,
        JsonSpec.tests,
        LuaSpec.tests,
        TexSpec.tests,
        MarkdownSpec.tests,
        YamlSpec.tests,
        DiffSpec.tests,
        JavaScriptSpec.tests,
        HtmlSpec.tests,
        CssSpec.tests,
        SqlSpec.tests,
        PythonSpec.tests,
        JavaSpec.tests,
        CSharpSpec.tests,
        CppSpec.tests,
        PowerShellSpec.tests,
        CSpec.tests,
        PhpSpec.tests,
        GoSpec.tests,
        KotlinSpec.tests,
        XmlSpec.tests,
        RubySpec.tests
      ]
