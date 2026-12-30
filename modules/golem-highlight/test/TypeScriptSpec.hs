-- | TypeScript: the TypeScript Handbook and its reference pages, over ECMA-262.
module TypeScriptSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "TypeScript"
    [ is
        "Everyday Types: the primitives, any, and type annotations"
        "let a: string = 'x'; function f(b: number[]): void {}"
        [(Keyword, "let"), (DataType, "string"), (String', "'x'"), (Keyword, "function"), (Function, "f"), (DataType, "number"), (DataType, "void")],
      is
        "Everyday Types: type aliases, interfaces, assertions"
        "type A = B | null;\ninterface C extends D { x: 1 }\ny as const"
        [(Keyword, "type"), (Operator, "|"), (Constant, "null"), (Keyword, "interface"), (Keyword, "extends"), (DecVal, "1"), (Import, "as"), (Keyword, "const")],
      none "Everyday Types: contextual words as names" "let type = 1; type.x; { readonly: 1, is, string: 2 }" ["type", "readonly", "is", "string"],
      is
        "More on Functions: generic functions"
        "function id<T>(x: T): T {}\nid<Array<number>>(1)"
        [(Keyword, "function"), (Function, "id"), (Operator, "<"), (Operator, ">"), (Function, "id"), (BuiltIn, "Array"), (DataType, "number"), (DecVal, "1")],
      is "More on Functions: a generic async function" "f = async <T>(x: T) => x" [(Keyword, "async"), (Operator, "<"), (Operator, ">"), (Operator, "=>")],
      is "Conditional Types: infer" "type R<F> = F extends () => infer X ? X : never" [(Keyword, "type"), (Keyword, "extends"), (Operator, "=>"), (Keyword, "infer"), (DataType, "never")],
      is "Conditional Types: a readonly array in parentheses" "type E<T> = T extends readonly (infer U)[] ? U : never" [(Keyword, "readonly"), (Keyword, "infer")],
      is "Mapped Types: modifiers and keyof" "type M<T> = { -readonly [K in keyof T]-?: T[K] }" [(Operator, "-"), (Keyword, "readonly"), (Keyword, "in"), (Keyword, "keyof")],
      is
        "Template Literal Types"
        "type G = `get${Capitalize<string>}`"
        [(VerbatimString, "`get"), (SpecialChar, "${"), (BuiltIn, "Capitalize"), (DataType, "string"), (SpecialChar, "}"), (VerbatimString, "`")],
      is "Utility Types" "let p: Partial<T>" [(BuiltIn, "Partial")],
      is
        "Classes: member visibility and abstract classes"
        "abstract class A implements I { private readonly x: number; static override f() {} }"
        [(Keyword, "abstract"), (Keyword, "class"), (Keyword, "implements"), (Keyword, "private"), (Keyword, "readonly"), (DataType, "number"), (Keyword, "static"), (Keyword, "override"), (Function, "f")],
      is "Decorators" "@Component({ a: 1 }) export class A {}" [(Function, "Component"), (DecVal, "1"), (Import, "export"), (Keyword, "class")],
      is "Namespaces and Modules" "declare module \"m\" { }\nnamespace N { }" [(Keyword, "declare"), (Keyword, "module"), (String', "\"m\""), (Keyword, "namespace")],
      is "JSX: the as operator" "let x = <any>y; // z" [(Operator, "<"), (DataType, "any"), (Operator, ">"), (Comment, "// z")],
      is
        "JSX: Basic usage"
        "const f = <T,>(x: T) => <Foo a=\"b\">x</Foo>; 1"
        [(Operator, "<"), (Operator, ",>"), (Function, "<Foo"), (Other, "a"), (String', "\"b\""), (Function, ">"), (Function, "</Foo>"), (DecVal, "1")],
      is "ECMA-262 12.4 Comments" "a; // b\n/* c" [(Comment, "// b"), (Comment, "/* c")],
      is "ECMA-262 12.9.3 Numeric Literals" "[1, 0xF, 2.5]" [(DecVal, "1"), (BaseN, "0xF"), (Float', "2.5")],
      is "omitted code, strings not closed" "...\nlet a = \"b\n...\ntype C = D" [(Keyword, "let"), (String', "\"b"), (Keyword, "type")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives TypeScript
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain TypeScript

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["`${", "a<", "{", "<a>", "x<A,"]
