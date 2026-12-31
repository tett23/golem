-- | Clojure: the reference of clojure.org, "The Reader", "Special Forms" and "Macros".
module ClojureSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Clojure"
    [ gives Clojure "Special Forms" "(let [a 1] (if a (do b) (recur c)))" [(Keyword, "let"), (DecVal, "1"), (Keyword, "if"), (Keyword, "do"), (Keyword, "recur")],
      gives Clojure "Macros" "(when-not x (->> y (doseq [z y])))" [(Keyword, "when-not"), (Keyword, "->>"), (Keyword, "doseq")],
      gives Clojure "Macros: definitions and their names" "(defn- low? [n])\n(def ^:dynamic *limit* 10)\n(defrecord Item [id])" [(Keyword, "defn-"), (Function, "low?"), (Keyword, "def"), (Operator, "^"), (Attribute, ":dynamic"), (Variable, "*limit*"), (DecVal, "10"), (Keyword, "defrecord"), (DataType, "Item")],
      gives Clojure "functions of clojure.core" "(map inc (sort-by :n xs))" [(BuiltIn, "map"), (BuiltIn, "inc"), (BuiltIn, "sort-by"), (Attribute, ":n")],
      plain Clojure "Symbols: a known word inside a symbol" "(let-go if? str/map my.count do' x-if)" ["let", "if", "map", "count", "do"],
      gives Clojure "Literals: numbers" "42 -7 3N 22/7 1.5 6.02e23 1.0M 2M" [(DecVal, "42"), (DecVal, "-7"), (DecVal, "3N"), (DecVal, "22/7"), (Float', "1.5"), (Float', "6.02e23"), (Float', "1.0M"), (Float', "2M")],
      gives Clojure "Literals: octal, hexadecimal and radix" "052 0x2A 2r101 36rZZ 0" [(BaseN, "052"), (BaseN, "0x2A"), (BaseN, "2r101"), (BaseN, "36rZZ"), (DecVal, "0")],
      gives Clojure "Literals: strings" "\"a\\tb\nc\\u00e9\" nil" [(String', "\"a"), (SpecialChar, "\\t"), (String', "b"), (String', "c"), (SpecialChar, "\\u00e9"), (String', "\""), (Constant, "nil")],
      gives Clojure "Literals: characters" "[\\a \\newline \\u03A9 \\o101 \\( \\\" true]" [(Char', "\\a"), (Char', "\\newline"), (Char', "\\u03A9"), (Char', "\\o101"), (Char', "\\("), (Char', "\\\""), (Constant, "true")],
      gives Clojure "Literals: keywords" "{:a 1 ::b/c 2 :x.y/z nil}" [(Attribute, ":a"), (Attribute, "::b/c"), (Attribute, ":x.y/z"), (Constant, "nil")],
      gives Clojure "Literals: symbolic values" "##Inf ##-Inf ##NaN" [(Constant, "##Inf"), (Constant, "##-Inf"), (Constant, "##NaN")],
      gives Clojure "Macro characters" "`(a ~b ~@c '(d) @e) ; f" [(Operator, "`"), (Operator, "~"), (Operator, "~@"), (Operator, "'"), (Operator, "@"), (Comment, "; f")],
      gives Clojure "Dispatch: patterns" "#\"\\d+\\\"x\" y" [(SpecialString, "#\"\\d+\\\"x\"")],
      gives Clojure "Dispatch: arguments of an anonymous function" "#(+ % %2 %&)" [(BuiltIn, "+"), (Variable, "%"), (Variable, "%2"), (Variable, "%&")],
      gives Clojure "Dispatch: ignore the next form" "#_(a \")\" [b]) 1 #_ c 2" [(Comment, "#_(a \")\" [b])"), (DecVal, "1"), (Comment, "#_ c"), (DecVal, "2")],
      gives Clojure "Tagged literals and maps with a namespace" "#inst \"2027\" #:p{:a 1}" [(Attribute, "#inst"), (String', "\"2027\""), (Attribute, "#:p"), (Attribute, ":a")],
      gives Clojure "Reader conditionals" "#?(:clj 1) #?@(:cljs 2)" [(Preprocessor, "#?"), (Attribute, ":clj"), (Preprocessor, "#?@"), (Attribute, ":cljs")],
      gives Clojure "an open string goes on to the end" "(def s \"a\nif" [(Keyword, "def"), (Variable, "s"), (String', "\"a"), (String', "if")],
      gives Clojure "omitted code" "(defn f [x]\n  ...\n  (if x 1" [(Keyword, "defn"), (Function, "f"), (Keyword, "if"), (DecVal, "1")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "#_(", "#_", "\"", "[{"]
