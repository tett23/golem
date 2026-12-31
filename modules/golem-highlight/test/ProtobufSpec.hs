-- | Protocol Buffers: the language specifications of proto2, proto3 and the editions.
module ProtobufSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Protobuf"
    [ gives Protobuf "Syntax" "syntax = \"proto3\";" [(Keyword, "syntax"), (Operator, "="), (String', "\"proto3\"")],
      gives Protobuf "Edition" "edition = '2023';" [(Keyword, "edition"), (Operator, "="), (String', "'2023'")],
      gives Protobuf "Import Statement and Package" "import public \"a.proto\";\npackage b.c;" [(Keyword, "import"), (Keyword, "public"), (String', "\"a.proto\""), (Keyword, "package")],
      gives Protobuf "Fields" "message A { repeated int32 b = 1; }" [(Keyword, "message"), (Keyword, "repeated"), (DataType, "int32"), (Operator, "="), (DecVal, "1")],
      plain Protobuf "Fields: a keyword as a name" "string message = 1; Foo option = 2;" ["message", "option", "Foo"],
      plain Protobuf "Identifiers: a keyword in a name with dots" "my.package.rpc a" ["package", "rpc"],
      gives Protobuf "Oneof and Map Field" "oneof a { map<string, bytes> b = 2; }" [(Keyword, "oneof"), (Keyword, "map"), (DataType, "string"), (DataType, "bytes"), (DecVal, "2")],
      gives Protobuf "Reserved" "reserved 2, 9 to max;" [(Keyword, "reserved"), (DecVal, "2"), (DecVal, "9"), (Keyword, "to"), (Keyword, "max")],
      gives Protobuf "Extensions and Extend" "extensions 100 to 199;\nextend A { optional B c = 1; }" [(Keyword, "extensions"), (DecVal, "100"), (Keyword, "extend"), (Keyword, "optional")],
      gives Protobuf "Service Definition" "rpc A(stream B) returns (C);" [(Keyword, "rpc"), (Keyword, "stream"), (Keyword, "returns")],
      gives Protobuf "Symbol Visibility" "export message A {}\nlocal enum B {}" [(Keyword, "export"), (Keyword, "message"), (Keyword, "local"), (Keyword, "enum")],
      gives Protobuf "Integer Literals" "[a = 10, b = 017, c = 0x1F]" [(DecVal, "10"), (BaseN, "017"), (BaseN, "0x1F")],
      gives Protobuf "Floating-point Literals" "[a = 1.5e-3, b = -.5, c = inf]" [(Float', "1.5e-3"), (Operator, "-"), (Float', ".5"), (Float', "inf")],
      gives Protobuf "Boolean" "option a = true;" [(Keyword, "option"), (Operator, "="), (Constant, "true")],
      gives Protobuf "String Literals" "\"a\\x41\\n\" 'b'" [(String', "\"a"), (SpecialChar, "\\x41\\n"), (String', "\""), (String', "'b'")],
      gives Protobuf "String Literals: not closed" "\"a\nenum B" [(String', "\"a"), (Keyword, "enum")],
      gives Protobuf "Comments" "// a\n/* b\nc */ enum D" [(Comment, "// a"), (Comment, "/* b"), (Comment, "c */"), (Keyword, "enum")],
      gives Protobuf "Comments: not closed" "/* a\nb" [(Comment, "/* a"), (Comment, "b")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["{", "(", "[", "<", "/*"]
