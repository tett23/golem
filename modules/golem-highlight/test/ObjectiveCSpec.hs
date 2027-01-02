-- | Objective-C, by the documents of Apple, Clang and GCC.
module ObjectiveCSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "ObjectiveC"
    [ gives ObjectiveC "Defining Classes: an interface" "@interface P : NSObject\n- (void)run;\n@end" [(Keyword, "@interface"), (DataType, "void"), (Keyword, "@end")],
      gives ObjectiveC "Encapsulating Data: the attributes of a property" "@property (nonatomic, copy, getter=isX) NSString *copy;" [(Keyword, "@property"), (Attribute, "nonatomic"), (Attribute, "copy"), (Attribute, "getter"), (Operator, ")"), (Operator, "*")],
      plain ObjectiveC "Encapsulating Data: outside the list the attributes are names" "id x = [name copy]; weak = 1;" ["copy", "weak"],
      gives ObjectiveC "Working with Objects: self, super and nil" "if ((self = [super init]) != nil) return NO;" [(Keyword, "if"), (Keyword, "self"), (Keyword, "super"), (Constant, "nil"), (Keyword, "return"), (Constant, "NO")],
      gives ObjectiveC "Objective-C Literals" "@\"a\" @42 @3.14F @'Z' @YES @[x] @{k: v} @(1)" [(String', "@\"a\""), (Operator, "@"), (DecVal, "42"), (Float', "3.14F"), (Char', "'Z'"), (Constant, "@YES"), (Operator, "@["), (Operator, "@{"), (Operator, "@("), (DecVal, "1")],
      gives ObjectiveC "Exceptions and ARC" "@try { } @catch (id e) { @throw; } @finally { }\n__weak id w;" [(Keyword, "@try"), (Keyword, "@catch"), (DataType, "id"), (Keyword, "@throw"), (Keyword, "@finally"), (Keyword, "__weak"), (DataType, "id")],
      gives ObjectiveC "Working with Protocols: a selector" "SEL s = @selector(setX:y:);" [(DataType, "SEL"), (Keyword, "@selector")],
      gives ObjectiveC "Modules: @import" "@import Foundation;" [(Import, "@import")],
      gives ObjectiveC "the preprocessor" "#import <A/A.h>\n#include \"b.h\"\n#define M(a) \\\n  (a) // c" [(Preprocessor, "#import"), (Import, "<A/A.h>"), (Preprocessor, "#include"), (Import, "\"b.h\""), (Preprocessor, "#define M(a) \\"), (Preprocessor, "  (a) "), (Comment, "// c")],
      gives ObjectiveC "Working with Blocks" "void (^b)(int) = ^(int i) { };" [(DataType, "void"), (Operator, "(^"), (DataType, "int"), (Operator, "^("), (DataType, "int")],
      gives ObjectiveC "C Integer Constants and C Floating-Point Constants" "42UL 0x1F 017 1.5f .5 2e3" [(DecVal, "42UL"), (BaseN, "0x1F"), (BaseN, "017"), (Float', "1.5f"), (Float', ".5"), (Float', "2e3")],
      gives ObjectiveC "Escape Sequences" "\"a\\n\\u00e9\\x41z\" '\\t'" [(String', "\"a"), (SpecialChar, "\\n\\u00e9\\x41"), (String', "z\""), (Char', "'\\t'")],
      gives ObjectiveC "an open string ends with its line, an open comment does not" "@\"abc\nint /* a\nb" [(String', "@\"abc"), (DataType, "int"), (Comment, "/* a"), (Comment, "b")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "{", "@[", "/*", "@property ("]
