-- | GLSL, by The OpenGL Shading Language, version 4.60.
module GlslSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Glsl"
    [ gives Glsl "3.3: a directive and its comment" "#version 450 core // c\n# define A 1" [(Preprocessor, "#version 450 core "), (Comment, "// c"), (Preprocessor, "# define A 1")],
      gives Glsl "3.3: a backslash joins the next line" "#define A \\\n 1\nint x;" [(Preprocessor, "#define A \\"), (Preprocessor, " 1"), (DataType, "int")],
      gives Glsl "3.4: comments" "/* a\nb */ x // c" [(Comment, "/* a"), (Comment, "b */"), (Comment, "// c")],
      gives Glsl "3.4: an open comment goes to the end" "int x; /* a\nb" [(DataType, "int"), (Comment, "/* a"), (Comment, "b")],
      gives Glsl "3.6: keywords" "if (a) discard; else return;" [(Keyword, "if"), (Keyword, "discard"), (Keyword, "else"), (Keyword, "return")],
      gives Glsl "3.6: qualifiers and types" "uniform highp isampler2DArray t; in dmat4x3 m; inout uvec2 v;" [(Keyword, "uniform"), (DataType, "highp"), (DataType, "isampler2DArray"), (DataType, "in"), (DataType, "dmat4x3"), (DataType, "inout"), (DataType, "uvec2")],
      gives Glsl "4.4: a layout qualifier" "layout(location = 0) out vec4 c;" [(Keyword, "layout"), (DecVal, "0"), (DataType, "out"), (DataType, "vec4")],
      gives Glsl "4.1.3: integers" "42 0xFFu 017 3u" [(DecVal, "42"), (BaseN, "0xFFu"), (BaseN, "017"), (DecVal, "3u")],
      gives Glsl "4.1.4: floating-point numbers" "1.5 .5e-3 2. 1e3f 1.0lf" [(Float', "1.5"), (Float', ".5e-3"), (Float', "2."), (Float', "1e3f"), (Float', "1.0lf")],
      gives Glsl "3.6: true and false" "bool b = true;" [(DataType, "bool"), (Constant, "true")],
      gives Glsl "7 and 8: built-in names" "gl_Position = max(texture2D(s, p), allInvocations(q));" [(BuiltIn, "gl_Position"), (BuiltIn, "max"), (BuiltIn, "texture2D"), (BuiltIn, "allInvocations")],
      gives Glsl "6.1: the name of a function" "void main() { shade (n); }" [(DataType, "void"), (Function, "main"), (Function, "shade")],
      plain Glsl "3.7: identifiers that hold a reserved word" "int into = max + ifx.length;" ["into", "max", "ifx", "length"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "{", "[", "/*", "#"]
