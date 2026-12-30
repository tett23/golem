-- | The lexical syntax of Haskell: the Haskell 2010 Report and the GHC User's Guide.
module HaskellSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Haskell"
    [ gives Haskell "Report 2.3: line comments and dashes that are operators" "f -- one\ng --> h\n--- two" [(Comment, "-- one"), (Operator, "-->"), (Comment, "--- two")],
      gives Haskell "Report 2.3: nested comments" "{- a {- b -} c -} x = 1" [(Comment, "{- a {- b -} c -}"), (Other, "="), (DecVal, "1")],
      gives Haskell "Report 2.3: an open comment runs to the end" "{- a {- b -}\nlet" [(Comment, "{- a {- b -}"), (Comment, "let")],
      gives Haskell "Report 2.4: reserved words are whole words" "case cases of ofs" [(Keyword, "case"), (Keyword, "of")],
      plain Haskell "Report 2.4: names that hold reserved words" "cases if' _then letter" ["cases", "if", "then", "let"],
      gives Haskell "Report 2.4: constructors, qualified names" "Data.Map.insert k (Data.Map.Map a) Nothing" [(DataType, "Data.Map.Map"), (DataType, "Nothing")],
      plain Haskell "Report 2.4: a qualified variable is one name" "Map.filter xs" ["Map", "filter"],
      gives Haskell "Report 2.4: reserved operators and other operators" "f x = \\y -> x <> y : []" [(Other, "="), (Operator, "\\"), (Other, "->"), (Operator, "<>"), (Operator, ":")],
      gives Haskell "Report 3.2: a name in back quotes is an operator" "a `on` b `M.on` c" [(Operator, "`on`"), (Operator, "`M.on`")],
      gives Haskell "Report 2.5: numbers" "1 0x1F 0o17 2.5e-3 1e10 [1..9]" [(DecVal, "1"), (BaseN, "0x1F"), (BaseN, "0o17"), (Float', "2.5e-3"), (Float', "1e10"), (DecVal, "1"), (Operator, ".."), (DecVal, "9")],
      gives Haskell "Guide 6.9: binary numbers, underscores, hexadecimal floats, magic hashes" "0b1_01 1_000 0x1.8p3 5# 7#Word8" [(BaseN, "0b1_01"), (DecVal, "1_000"), (Float', "0x1.8p3"), (DecVal, "5#"), (DecVal, "7#Word8")],
      gives Haskell "Report 2.6: characters" "f' 'a' '\\'' '\"'" [(Char', "'a'"), (Char', "'"), (SpecialChar, "\\'"), (Char', "'"), (Char', "'\"'")],
      gives Haskell "Report 2.6: strings, escapes and gaps" "\"a\\SOH\\x41\\&b\\\n  \\c\" d" [(String', "\"a"), (SpecialChar, "\\SOH\\x41\\&"), (String', "b"), (SpecialChar, "\\"), (SpecialChar, "  \\"), (String', "c\"")],
      gives Haskell "Report 2.6: an open string ends with its line" "x = \"abc\nimport A" [(String', "\"abc"), (Keyword, "import"), (DataType, "A")],
      gives Haskell "Guide 6.9.9: multiline strings" "s = \"\"\"a \"b\"\nc\"\"\" ++ t" [(String', "\"\"\"a \"b\""), (String', "c\"\"\""), (Operator, "++")],
      gives Haskell "Report 4.4.1: type signatures" "f, g' :: Int -> a" [(Other, "f"), (Other, "g'"), (Other, "::"), (DataType, "Int"), (Other, "->")],
      gives Haskell "Report 4.4.1: names in a list that is no signature" "module M (a, pattern P) where\nf (a, map) = b" [(Keyword, "module"), (Keyword, "pattern"), (DataType, "P"), (Function, "map")],
      gives Haskell "Report 5.3: imports" "import qualified Data.Map as M hiding (as)" [(Keyword, "import"), (Keyword, "qualified"), (DataType, "Data.Map"), (Keyword, "as"), (DataType, "M"), (Keyword, "hiding")],
      plain Haskell "Report 5.3: the words of imports are names elsewhere" "f as hiding = qualified as" ["as", "hiding", "qualified"],
      gives Haskell "Report 8.4: foreign declarations" "foreign import ccall unsafe \"sin\" c_sin :: Double" [(Keyword, "foreign"), (Keyword, "import"), (Keyword, "ccall"), (Keyword, "unsafe"), (String', "\"sin\""), (Other, "c_sin")],
      gives Haskell "Report 9: the functions of the Prelude" "main = mapM_ putStrLn xs" [(Function, "mapM_"), (Function, "putStrLn")],
      gives Haskell "Report 12: pragmas" "{-# LANGUAGE GADTs #-}\nmodule A where" [(Other, "{-# LANGUAGE GADTs #-}"), (Keyword, "module")],
      gives Haskell "Guide 6: words of the extensions" "type family F a\nf :: forall a. a\ndata X deriving stock Eq deriving Num via Y\npattern P x = x" [(Keyword, "type"), (Keyword, "family"), (Keyword, "forall"), (Keyword, "deriving"), (Keyword, "stock"), (Keyword, "deriving"), (Keyword, "via"), (Keyword, "pattern"), (DataType, "P")],
      plain Haskell "Guide 6: words of the extensions as names" "family pattern via stock" ["family", "pattern", "via", "stock"],
      gives Haskell "Guide: LambdaCase" "\\cases 1 -> 2" [(Operator, "\\"), (Keyword, "cases")],
      gives Haskell "Guide: QuasiQuotes" "[sql|select 'a\nfrom|] + x" [(VerbatimString, "[sql|select 'a"), (VerbatimString, "from|]"), (Operator, "+")],
      gives Haskell "Guide: QuasiQuotes, a list comprehension has no |]" "[x|x <- 'a']" [(Operator, "|"), (Other, "<-")],
      gives Haskell "Guide: quoted names of Template Haskell code" "'map ''Int 'Just" [(DataType, "''Int"), (DataType, "'Just")],
      gives Haskell "Guide 5.11.3: the lines of the C preprocessor" "#if defined(X)\nf = 1 # 2\n#endif" [(Preprocessor, "#if defined(X)"), (Operator, "#"), (Preprocessor, "#endif")],
      gives Haskell "omissions" "data X = X\n  ...\nlet y = 2" [(Keyword, "data"), (Operator, "..."), (Keyword, "let"), (DecVal, "2")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["{-", "(", "[x|", "{-#", "\"\"\"", "a,", "A."]
