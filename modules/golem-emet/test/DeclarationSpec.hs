{- | The errors of the declarations of the functions .gm uses (docs/adr/0162,
root ADR 0610, root ADR 0613): the names, the types, the order of the
arguments, the defaults and the variable arguments (E06100 to E06110).
-}
module DeclarationSpec (declarationTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Gm
import Golem.Emet.Host (SourceProblem (..), noHandlers)
import Golem.Eval.Functions (ExprFunction (..), FunctionNamespace (..), KeywordParam (..), Params (..))
import Golem.Eval.Value (ArgType (..), Value (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

declarationTests :: TestTree
declarationTests =
  testGroup
    "the declarations of the functions .gm uses (docs/adr/0162)"
    [nameTests, resultTests, argumentTests, keywordTests, varargsTests, bareTests]

-- | The code, the text at the place and the message of each error.
errors :: Text -> IO [(Text, Text, Text)]
errors src = do
  (ds, _) <- loadEmbedProgram source ["f.emet"]
  pure [(code, textAt (diagSpan d), diagMessage d) | d <- ds, isError d, let DiagnosticCode code = diagCode d]
  where
    source path = pure (if path == "f.emet" then Right (FileId 1, TE.encodeUtf8 src) else Left MissingFile)
    textAt sp = TE.decodeUtf8Lenient (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 src)))

codes :: Text -> IO [Text]
codes src = map (\(c, _, _) -> c) <$> errors src

-- | The codes and the texts at their places.
places :: Text -> IO [(Text, Text)]
places src = map (\(c, at, _) -> (c, at)) <$> errors src

(@@?=) :: (Eq a, Show a) => IO a -> a -> Assertion
act @@?= want = act >>= (@?= want)

nameTests :: TestTree
nameTests =
  testGroup
    "the names"
    [ testCase "docs/adr/0162 lines 132 and 133: a name against the rule of .gm is E06100 at the name" $ do
        places "@inline(\"Tax\")\npub tax :: Nat -> Inlines\ntax _ = []\n" @@?= [("E06100", "\"Tax\"")]
        places "@inline(\"tax_included\")\npub tax :: Nat -> Inlines\ntax _ = []\n" @@?= [("E06100", "\"tax_included\"")]
        places "@inline\npub taxIncluded :: Nat -> Inlines\ntaxIncluded _ = []\n" @@?= [("E06100", "taxIncluded")]
        places "-- 前置き\n@block\npub word_table :: Blocks -> Blocks\nword_table bs = bs\n" @@?= [("E06100", "word_table")],
      testCase "docs/adr/0162 line 133: the message of a function name shows the form with a string" $ do
        ms <- errors "@inline\npub taxIncluded :: Nat -> Inlines\ntaxIncluded _ = []\n"
        [m | (_, _, m) <- ms, "@inline(\"tax-included\")" `T.isInfixOf` m] @?= [m | (_, _, m) <- ms]
        length ms @?= 1,
      testCase "docs/adr/0162 line 136, root ADR 0610 line 98: the names of filters and of book filters follow the same rule" $ do
        codes "@filter\npub firstRuby :: Blocks -> Blocks\nfirstRuby bs = bs\n" @@?= ["E06100"]
        codes "@book(\"First\")\npub f :: List Blocks -> List Blocks\nf bs = bs\n" @@?= ["E06100"]
        codes "@filter(\"first-ruby\")\npub firstRuby :: Blocks -> Blocks\nfirstRuby bs = bs\n" @@?= []
    ]

resultTests :: TestTree
resultTests =
  testGroup
    "the types of the kinds"
    [ testCase "docs/adr/0162: an inline command returns Inlines, or E06101 at the result" $ do
        places "@inline\npub f :: Nat -> String\nf _ = \"x\"\n" @@?= [("E06101", "String")]
        codes "@inline\npub f :: Nat -> Inlines\nf _ = []\n" @@?= [],
      testCase "docs/adr/0162: a block command returns Blocks or a drawing, or E06101" $ do
        places "@block\npub f :: Inlines\nf = []\n" @@?= [("E06101", "Inlines")]
        codes "@block\npub f :: Blocks\nf = []\n" @@?= [],
      testCase "docs/adr/0162 line 251: a filter is Blocks -> Blocks, with effects or not, or E06101 at the type" $ do
        places "@filter\npub f :: Blocks -> Inlines\nf _ = []\n" @@?= [("E06101", "Blocks -> Inlines")]
        codes "@filter\npub f :: Nat -> Blocks -> Blocks\nf _ bs = bs\n" @@?= ["E06101"]
        codes "@filter\npub f :: Blocks\nf = []\n" @@?= ["E06101"]
        codes "@filter\npub f :: Blocks -> Blocks\nf bs = bs\n" @@?= []
        codes "import golem_host\n@filter\npub f :: Blocks -> <GolemFile> Blocks\nf bs = bs ++ block::paragraph (inline::text (file::read \"a.tsv\"))\n" @@?= [],
      testCase "root ADR 0610 line 96: a book filter is List Blocks -> List Blocks, or E06101" $ do
        codes "@book\npub f :: Blocks -> Blocks\nf bs = bs\n" @@?= ["E06101"]
        codes "@book\npub f :: List Blocks -> Blocks\nf _ = []\n" @@?= ["E06101"]
        codes "@book\npub f :: List Blocks -> List Blocks\nf bs = bs\n" @@?= [],
      testCase "docs/adr/0162 line 229: a function with @defaults whose result .gm cannot have is E06101" $
        places "@defaults(k = 1)\npub f :: Nat -> Maybe Nat\nf k = Just k\n" @@?= [("E06101", "Maybe Nat")],
      testCase "the first error of a declaration alone is given, and those of two declarations both" $
        codes "@inline(\"A\")\npub f :: Maybe Nat -> String\nf _ = \"\"\n\n@block\npub g :: Inlines\ng = []\n" @@?= ["E06100", "E06101"]
    ]

argumentTests :: TestTree
argumentTests =
  testGroup
    "the arguments"
    [ testCase "docs/adr/0162 line 157: a type that .gm cannot pass is E06102 at the argument" $ do
        places "@inline\npub f :: Nat -> Maybe Nat -> Inlines\nf _ _ = []\n" @@?= [("E06102", "Maybe Nat")]
        places "@inline\npub f :: (Nat -> Nat) -> Inlines\nf _ = []\n" @@?= [("E06102", "(Nat -> Nat)")]
        places "@block\npub f :: (Nat, String) -> Blocks\nf _ = []\n" @@?= [("E06102", "(Nat, String)")]
        codes "@inline\npub f :: Char -> Inlines\nf _ = []\n" @@?= ["E06102"]
        codes "@inline\npub f :: Inline -> Inlines\nf x = [x]\n" @@?= ["E06102"]
        codes "@block\npub f :: Block -> Blocks\nf b = [b]\n" @@?= ["E06102"]
        codes "@inline\npub f :: List (Maybe Nat) -> Inlines\nf _ = []\n" @@?= ["E06102"]
        codes "@inline\npub f :: a -> Inlines\nf _ = []\n" @@?= ["E06102"],
      testCase "docs/adr/0162 line 157: the types that .gm passes are no error" $
        codes "@inline\npub f :: Nat -> Int -> Rat -> String -> Symbol -> Bool -> List (List Nat) -> Inlines\nf _ _ _ _ _ _ _ = []\n" @@?= [],
      testCase "root ADR 0583 A1: a data type whose fields all cross is no error, and one with another field is E06102" $ do
        codes "pub data Grade = Plainly | Rated Nat\n@inline\npub f :: Grade -> Inlines\nf _ = []\n" @@?= []
        codes "pub data Tree a = Leaf | Node (Tree a) a (Tree a)\n@inline\npub f :: Tree Nat -> Inlines\nf _ = []\n" @@?= []
        places "pub data Grade = Plainly | Rated (Maybe Nat)\n@inline\npub f :: Grade -> Inlines\nf _ = []\n" @@?= [("E06102", "Grade")],
      testCase "docs/adr/0162 line 145, root ADR 0547 I2: Inlines and Blocks before another argument are E06108" $ do
        places "@inline\npub f :: Inlines -> Nat -> Inlines\nf xs _ = xs\n" @@?= [("E06108", "Nat")]
        codes "@block\npub f :: Blocks -> String -> Blocks\nf bs _ = bs\n" @@?= ["E06108"]
        codes "@inline\npub f :: Nat -> Inlines -> Inlines -> Inlines\nf _ a b = a ++ b\n" @@?= [],
      testCase "root ADR 0693: a block command takes one Inlines, before Blocks" $ do
        codes "@block\npub f :: Inlines -> Blocks\nf _ = []\n" @@?= []
        codes "@block\n@defaults(title = \"x\")\npub f :: String -> Inlines -> Blocks -> Blocks\nf _ _ bs = bs\n" @@?= []
        codes "@block\npub f :: Inlines -> Inlines -> Blocks\nf _ _ = []\n" @@?= ["E06108"]
        codes "@block\npub f :: Blocks -> Inlines -> Blocks\nf bs _ = bs\n" @@?= ["E06108"]
        codes "@block\npub f :: Inlines -> String -> Blocks\nf _ _ = []\n" @@?= ["E06108"],
      testCase "root ADR 0547 I2: Blocks of an inline command, and Inlines of a function of expressions, are E06109" $ do
        places "@inline\npub f :: Blocks -> Inlines\nf _ = []\n" @@?= [("E06109", "Blocks")]
        codes "@defaults(k = 1)\npub f :: Nat -> Inlines -> Nat\nf k _ = k\n" @@?= ["E06109"]
    ]

keywordTests :: TestTree
keywordTests =
  testGroup
    "the keyword arguments"
    [ testCase "docs/adr/0162 line 183: a default is a literal of the type of its argument, or E06110 at the default" $ do
        places "@inline\n@defaults(tax = 1)\npub f :: Bool -> Inlines\nf _ = []\n" @@?= [("E06110", "1")]
        places "@inline\n@defaults(a = 1, unit = 2)\npub f :: Nat -> String -> Inlines\nf _ _ = []\n" @@?= [("E06110", "2")]
        codes "@inline\n@defaults(n = -1)\npub f :: Nat -> Inlines\nf _ = []\n" @@?= ["E06110"]
        codes "@inline\n@defaults(n = 1.5)\npub f :: Int -> Inlines\nf _ = []\n" @@?= ["E06110"]
        codes "@inline\n@defaults(xs = [1, \"a\"])\npub f :: List Nat -> Inlines\nf _ = []\n" @@?= ["E06110"]
        codes "@inline\n@defaults(a = 1, b = -1, c = 2, d = 0.5, e = \"\", g = :em, h = True, i = [1, 2])\npub f :: Nat -> Int -> Rat -> Rat -> String -> Symbol -> Bool -> List Nat -> Inlines\nf _ _ _ _ _ _ _ _ = []\n" @@?= [],
      testCase "docs/adr/0162 line 184: the default of each type is the value of that type" $ do
        prog <- loaded "@defaults(a = 1, b = -1, c = 2, d = 0.5, g = :em, i = [1, 2])\npub f :: Nat -> Int -> Rat -> Rat -> Symbol -> List Int -> Nat\nf a _ _ _ _ _ = a\n"
        map kpDefault (keywordsOf prog) @?= [VNat 1, VInt (-1), VRat 2, VRat 0.5, VSymbol "em", VArray [VInt 1, VInt 2]],
      testCase "root ADR 0583 I1, I2, I3: a Symbol and a constructor are the defaults of their own types alone" $ do
        codes "@inline\n@defaults(name = :accent)\npub f :: String -> Inlines\nf _ = []\n" @@?= ["E06110"]
        codes "@inline\n@defaults(name = \"accent\")\npub f :: Symbol -> Inlines\nf _ = []\n" @@?= ["E06110"]
        codes "pub data Light = Red | Green\npub data Other = Blue\n@inline\n@defaults(light = Blue)\npub f :: Light -> Inlines\nf _ = []\n" @@?= ["E06110"]
        prog <- loaded "pub data Light = Red | Green\n@defaults(light = Green)\npub f :: Light -> Nat\nf _ = 1\n"
        keywordsOf prog @?= [KeywordParam "light" (ArgAdt "f.emet#Light" []) (VPublicAdt "f.emet#Light" [] "f.emet#Light\tGreen" [])],
      testCase "root ADR 0610 line 97, docs/adr/0162 line 189: the filters have no keyword argument, E06103 at its name" $ do
        places "@filter\n@defaults(k = True)\npub f :: Bool -> Blocks -> Blocks\nf _ bs = bs\n" @@?= [("E06103", "k")]
        codes "@book\n@defaults(k = True)\npub f :: Bool -> List Blocks -> List Blocks\nf _ bs = bs\n" @@?= ["E06103"],
      testCase "docs/adr/0162 line 189: a function without pub has no keyword argument, E06103" $
        places "@defaults(k = 1)\nf :: Nat -> Nat\nf k = k\n\npub g :: Nat\ng = f 2\n" @@?= [("E06103", "k")],
      testCase "docs/adr/0162 line 182, root ADR 0547 I2: a keyword argument after a slot is E06108" $
        codes "@inline\n@defaults(tax = True)\npub f :: Inlines -> Bool -> Inlines\nf xs _ = xs\n" @@?= ["E06108"],
      testCase "docs/adr/0162 line 186: a name of a keyword argument of a command against the rule is E06100" $ do
        places "@inline\n@defaults(\"Tax\" = True)\npub f :: Bool -> Inlines\nf _ = []\n" @@?= [("E06100", "\"Tax\"")]
        codes "@inline\n@defaults(taxRate = 1)\npub f :: Nat -> Inlines\nf _ = []\n" @@?= ["E06100"]
        codes "@inline\n@defaults(\"unit-name\" = \"円\")\npub f :: String -> Inlines\nf _ = []\n" @@?= [],
      testCase "root ADR 0613 I11: a keyword argument of a function of expressions with a name of [a-z][a-z0-9]*, a type .gm passes and a literal default is no error" $ do
        codes "@defaults(tax = True)\npub f :: Nat -> Bool -> Nat\nf n _ = n\n" @@?= []
        codes "@defaults(t2 = 0)\npub f :: Nat -> Nat -> Nat\nf n _ = n\n" @@?= []
        codes "@varargs\n@defaults(scale = 1, unit = \"円\")\npub f :: List Nat -> Nat -> String -> Nat\nf _ k _ = k\n" @@?= [],
      testCase "root ADR 0613 line 131: a type of a keyword argument that .gm does not pass is E06102" $
        codes "@defaults(k = 1)\npub f :: Nat -> Maybe Nat -> Nat\nf n _ = n\n" @@?= ["E06102"],
      testCase "root ADR 0613 lines 132 and 133, root ADR 0547 I2: a name against [a-z][a-z0-9]* is E06100, and a string E06107" $ do
        errors "@defaults(taxRate = True)\npub f :: Nat -> Bool -> Nat\nf n _ = n\n"
          @@?= [("E06100", "taxRate", "式の関数のキーワード引数の名前は、英小文字で始まり、英小文字と数字だけで書きます: taxRate")]
        codes "@defaults(tax_rate = True)\npub f :: Nat -> Bool -> Nat\nf n _ = n\n" @@?= ["E06100"]
        errors "@defaults(\"tax\" = True)\npub f :: Nat -> Bool -> Nat\nf n _ = n\n"
          @@?= [("E06107", "\"tax\"", "式の関数のキーワード引数の名前は、文字列で書けません: tax")]
        codes "@defaults(\"font-size\" = 10)\npub f :: Nat -> Rat -> Nat\nf n _ = n\n" @@?= ["E06107"]
    ]

varargsTests :: TestTree
varargsTests =
  testGroup
    "the variable arguments"
    [ testCase "docs/adr/0162 line 214: the elements are of a type .gm passes, or E06102" $ do
        codes "@inline\n@varargs\npub f :: List (Maybe Nat) -> Inlines\nf _ = []\n" @@?= ["E06102"]
        codes "@varargs\npub f :: List (Maybe Nat) -> Nat\nf _ = 1\n" @@?= ["E06102"]
        codes "@inline\n@varargs\n@defaults(sep = \"、\")\npub tags :: String -> List String -> String -> Inlines -> Inlines\ntags _ _ _ xs = xs\n" @@?= [],
      testCase "docs/adr/0162 line 213, root ADR 0547 I2: a positional argument after the list is E06108" $
        places "@inline\n@varargs\npub f :: List Nat -> Nat -> Inlines\nf _ _ = []\n" @@?= [("E06108", "Nat")],
      testCase "docs/adr/0162 line 216: @varargs where there is no list is E06105 at the annotation" $ do
        places "@inline\n@varargs\npub f :: Nat -> Inlines\nf _ = []\n" @@?= [("E06105", "@varargs")]
        codes "@varargs\npub f :: Nat\nf = 1\n" @@?= ["E06105"],
      testCase "root ADR 0610 line 97: the filters have no variable argument, E06105" $ do
        codes "@filter\n@varargs\npub f :: Blocks -> Blocks\nf bs = bs\n" @@?= ["E06105"]
        codes "@book\n@varargs\npub f :: List Blocks -> List Blocks\nf bs = bs\n" @@?= ["E06105"],
      testCase "docs/adr/0162 line 216: @varargs of a function without pub is E06105" $
        codes "@varargs\nf :: List Nat -> Nat\nf _ = 1\n\npub g :: Nat\ng = f [2]\n" @@?= ["E06105"]
    ]

bareTests :: TestTree
bareTests =
  testGroup
    "the functions without an annotation"
    [ testCase "docs/adr/0162 line 109: a function for other .emet is no error, whatever its types and its name" $
        codes "pub pick :: Maybe Nat -> (Nat -> Nat) -> Maybe Nat\npick x _ = x\n\npub emText :: Maybe String -> Inlines\nemText _ = []\n" @@?= [],
      testCase "docs/adr/0162 line 159: the type of an argument that .gm cannot pass is told as it is, not as String" $ do
        prog <- loaded "pub f :: Maybe Nat -> (Nat -> Nat) -> Nat\nf _ _ = 1\n"
        prPositional (efParams (expression prog "f")) @?= [ArgAdt "Maybe Nat" [], ArgAdt "Nat -> Nat" []]
    ]

loaded :: Text -> IO EmbedProgram
loaded src =
  loadEmbedProgram (\_ -> pure (Right (FileId 1, TE.encodeUtf8 src))) ["f.emet"] >>= \case
    (_, Just prog) -> pure prog
    (ds, Nothing) -> assertFailure (show [(diagCode d, diagMessage d) | d <- ds])

expression :: EmbedProgram -> Text -> ExprFunction
expression prog name = Map.findWithDefault (error "no function") name (fnExpr (Map.findWithDefault (error "no f.emet") "f.emet" (embedFunctionNamespaces noHandlers prog)))

keywordsOf :: EmbedProgram -> [KeywordParam]
keywordsOf prog = prKeywords (efParams (expression prog "f"))
