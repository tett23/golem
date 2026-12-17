{- | The functions .gm uses (docs/adr/0162): the kinds of pub, the names of
commands, the arguments, the keyword and the variable arguments, and the
errors of their declarations (E06100 to E06111).
-}
module ExportSpec (exportTests) where

import Data.Functor.Identity (runIdentity)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet
import Golem.Emet.Gm (functionNamespaces)
import Golem.Eval.Analysis (analyse)
import Golem.Eval.Expr (Env (..), evalExpr, plainEnv)
import Golem.Eval.Functions (FunctionRef (..))
import Golem.Eval.Value (ArgType (..), Value (..))
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

exportTests :: TestTree
exportTests =
  testGroup
    "the functions .gm uses (docs/adr/0162)"
    [ nameTests,
      resultTests,
      argumentTests,
      keywordTests,
      varargsTests,
      fnTests,
      monomorphicConstructorTest,
      expectedConstructorTest,
      polymorphicExportTest,
      kindTests
    ]

monomorphicConstructorTest :: TestTree
monomorphicConstructorTest =
  testCase "root ADR 0583 I1, A1: .gm distinguishes public constructors with the same spelling" $ do
    let lib = "pub data Wrapped = Wrap String\npub fn unwrap :: Wrapped -> String\nunwrap (Wrap text) = text\npub fn duplicate :: Wrapped -> Wrapped\nduplicate value = value\npub fn make :: String -> Wrapped\nmake value = Wrap value\n"
        paths = Map.fromList [("a.emet", FileId 1), ("b.emet", FileId 2)]
        loadSource path = pure (maybe (Left MissingFile) (\fid -> Right (fid, TE.encodeUtf8 lib)) (Map.lookup path paths))
    program <- case runIdentity (loadProgram loadSource (Map.keys paths)) of
      (ds, Just p) | not (any isError ds) -> pure p
      (ds, _) -> assertFailure (show ds) >> fail "the source did not load"
    let namespaces = functionNamespaces noHandlers program
        empty = plainEnv Map.empty Map.empty
        imported = empty {envFunctions = Map.fromList [("a", Loaded (namespaces Map.! "a.emet")), ("b", Loaded (namespaces Map.! "b.emet"))]}
        run env source = case parseAst (FileId 3) ("[= " <> source <> "]\n") of
          (A.File _ [A.Located _ (A.Paragraph [A.Located _ (A.Expr expr)])], _, []) -> evalExpr env expr
          other -> error (show other)
    run imported "a.unwrap(a.Wrap(\"one\"))" @?= Right (VString "one")
    run imported "a.unwrap(a.duplicate(a.Wrap(\"round trip\")))" @?= Right (VString "round trip")
    run imported "a.make(\"made in Emet\")" @?= Right (VPublicAdt "a.emet#Wrapped" [] "a.emet#Wrapped\tWrap" [VString "made in Emet"])
    run imported "a.Wrap(\"one\") == b.Wrap(\"one\")" @?= Right (VBool False)
    either (Just . diagCode) (const Nothing) (run imported "a.unwrap(b.Wrap(\"one\"))") @?= Just (DiagnosticCode "G02121")
    either (Just . diagCode) (const Nothing) (run empty "a.Wrap(\"one\")") @?= Just (DiagnosticCode "G02002")

expectedConstructorTest :: TestTree
expectedConstructorTest =
  testCase "root ADR 0583 I1, A1: a public constructor takes concrete type arguments from the caller" $ do
    let lib =
          T.unlines
            [ "pub data Box a = Box a",
              "pub data Phantom a = Phantom",
              "pub fn readInt :: Box Int -> Int",
              "readInt (Box value) = value",
              "pub fn readText :: Box String -> String",
              "readText (Box value) = value",
              "pub fn makeText :: String -> Box String",
              "makeText value = Box value"
            ]
    program <- case load lib of
      (ds, Just p) | not (any isError ds) -> pure p
      (ds, _) -> assertFailure (show ds) >> fail "the source did not load"
    let empty = plainEnv Map.empty Map.empty
        imported = empty {envFunctions = Map.singleton "lib" (Loaded (functionNamespaces noHandlers program Map.! "main.emet"))}
        run source = case parseAst (FileId 3) ("[= " <> source <> "]\n") of
          (A.File _ [A.Located _ (A.Paragraph [A.Located _ (A.Expr expr)])], _, []) -> evalExpr imported expr
          other -> error (show other)
        code = either (Just . diagCode) (const Nothing)
    run "lib.readInt(lib.Box(7))" @?= Right (VInt 7)
    run "lib.readText(lib.Box(\"seven\"))" @?= Right (VString "seven")
    code (run "lib.readInt(lib.Box(\"seven\"))") @?= Just (DiagnosticCode "G02121")
    code (run "lib.readInt(lib.makeText(\"seven\"))") @?= Just (DiagnosticCode "G02121")
    run "lib.Box(7)" @?= Right (boxed ArgNat (VNat 7))
    run "lib.Box(\"seven\")" @?= Right (boxed ArgString (VString "seven"))
    run "lib.Box([1, 2])" @?= Right (boxed (ArgList ArgNat) (VArray [VNat 1, VNat 2]))
    code (run "lib.Box([])") @?= Just (DiagnosticCode "G02121")
    code (run "lib.Phantom()") @?= Just (DiagnosticCode "G02121")
  where
    boxed t v = VPublicAdt "main.emet#Box" [t] "main.emet#Box\tBox" [v]

polymorphicExportTest :: TestTree
polymorphicExportTest =
  testCase "root ADR 0583 I1, A1: a rank-1 public function keeps its inferred result type" $ do
    let lib =
          T.unlines
            [ "pub data Box a = Box a",
              "pub fn id :: a -> a",
              "id value = value",
              "pub fn wrap :: a -> Box a",
              "wrap value = Box value",
              "pub fn readInt :: Box Int -> Int",
              "readInt (Box value) = value",
              "pub fn empty :: Box (List a)",
              "empty = Box []",
              "pub fn useEmpty :: Box (List Int) -> Nat",
              "useEmpty _ = 7",
              "pub data Pair a = Pair a a",
              "pub fn first :: a -> a -> a",
              "first value _ = value",
              "pub fn firstBox :: Box a -> Box a -> Box a",
              "firstBox value _ = value",
              "pub fn collect :: Varargs a -> List a",
              "collect values = values",
              "pub fn independent :: a -> b -> Nat",
              "independent _ _ = 9",
              "pub fn natBox :: Box Nat",
              "natBox = Box 2"
            ]
    program <- case load lib of
      (ds, Just p) | not (any isError ds) -> pure p
      (ds, _) -> assertFailure (show ds) >> fail "the source did not load"
    let imported = (plainEnv Map.empty Map.empty) {envFunctions = Map.singleton "lib" (Loaded (functionNamespaces noHandlers program Map.! "main.emet"))}
        run source = case parseAst (FileId 3) ("[= " <> source <> "]\n") of
          (A.File _ [A.Located _ (A.Paragraph [A.Located _ (A.Expr expr)])], _, []) -> maybe (evalExpr imported expr) Left (analyse imported expr)
          other -> error (show other)
        boxed t v = VPublicAdt "main.emet#Box" [t] "main.emet#Box\tBox" [v]
        code = either (Just . diagCode) (const Nothing)
    run "lib.id(\"text\")" @?= Right (VString "text")
    run "lib.id(2)...3" @?= Right (VRange 2 3)
    run "lib.id(lib.Box(2))" @?= Right (boxed ArgNat (VNat 2))
    run "lib.wrap(2)" @?= Right (boxed ArgNat (VNat 2))
    run "lib.readInt(lib.wrap(2))" @?= Right (VInt 2)
    run "lib.useEmpty(lib.empty())" @?= Right (VNat 7)
    code (run "lib.empty()") @?= Just (DiagnosticCode "G02121")
    code (run "lib.readInt(lib.wrap(\"text\"))") @?= Just (DiagnosticCode "G02121")
    let emptyNat = boxed (ArgList ArgNat) (VArray [])
        fullNat = boxed (ArgList ArgNat) (VArray [VNat 2])
    run "lib.first(lib.empty(), lib.Box([2]))" @?= Right emptyNat
    run "lib.first(lib.Box([2]), lib.empty())" @?= Right fullNat
    run "lib.firstBox(lib.id(lib.empty()), lib.wrap([2]))" @?= Right emptyNat
    run "lib.firstBox(lib.wrap([2]), lib.id(lib.empty()))" @?= Right fullNat
    run "lib.first(lib.first(lib.empty(), lib.empty()), lib.Box([2]))" @?= Right emptyNat
    run "lib.Pair(lib.empty(), lib.Box([2]))"
      @?= Right (VPublicAdt "main.emet#Pair" [ArgAdt "main.emet#Box" [ArgList ArgNat]] "main.emet#Pair\tPair" [emptyNat, fullNat])
    run "lib.collect(lib.empty(), lib.wrap([2]))" @?= Right (VArray [emptyNat, fullNat])
    run "lib.collect(lib.wrap([2]), lib.empty())" @?= Right (VArray [fullNat, emptyNat])
    run "lib.first([lib.empty(), lib.Box([2])], [])" @?= Right (VArray [emptyNat, fullNat])
    run "lib.firstBox(lib.Box(2), lib.Box(-1))" @?= Right (boxed ArgInt (VInt 2))
    run "lib.independent(lib.id(2), lib.id(\"text\"))" @?= Right (VNat 9)
    code (run "lib.firstBox(lib.natBox(), lib.Box(-1))") @?= Just (DiagnosticCode "G02121")
    code (run "lib.firstBox(lib.Box(2), lib.Box(\"text\"))") @?= Just (DiagnosticCode "G02121")
    code (run "lib.firstBox(lib.Box(\"text\"), lib.Box(2))") @?= Just (DiagnosticCode "G02121")
    code (run "lib.firstBox(lib.id(lib.empty()), lib.empty())") @?= Just (DiagnosticCode "G02121")
    code (run "lib.firstBox(lib.empty())") @?= Just (DiagnosticCode "G02120")

-- | The kinds and the names of commands main.emet exports.
exported :: Text -> IO [(Kind, Text, Text)]
exported src = case load src of
  (ds, Just p) | not (any isError ds) -> pure [(exKind e, exName e, exFunction e) | e <- Map.findWithDefault [] "main.emet" (programExports p)]
  (ds, _) -> assertFailure (show ds) >> fail "unreachable"

nameTests :: TestTree
nameTests =
  testGroup
    "the names of commands"
    [ testCase "a string names the command; .emet calls the function by its own name" $ do
        let src =
              T.unlines
                [ "import Golem.Inline",
                  "pub inline \"tax-included\" taxIncluded :: Nat -> Inlines",
                  "taxIncluded n = Inline.text (String.fromNat n)",
                  "",
                  "twice :: Nat -> Inlines",
                  "twice n = taxIncluded n ++ taxIncluded n",
                  "",
                  "pub inline price :: Nat -> Inlines",
                  "price n = twice n"
                ]
        exported src >>= (@?= [(KindInline, "tax-included", "taxIncluded"), (KindInline, "price", "price")]),
      testCase "a name against the rule of .gm is E06100" $ do
        codes "import Golem.Inline\npub inline \"Tax\" tax :: Nat -> Inlines\ntax n = []\n" @?= ["E06100"]
        codes "import Golem.Inline\npub inline \"tax_included\" tax :: Nat -> Inlines\ntax n = []\n" @?= ["E06100"]
        codes "import Golem.Inline\npub inline taxIncluded :: Nat -> Inlines\ntaxIncluded n = []\n" @?= ["E06100"],
      testCase "the message of a function name against the rule shows the string" $
        assertBool "a hint" (any ("pub inline \"" `T.isInfixOf`) (messages "import Golem.Inline\npub inline taxIncluded :: Nat -> Inlines\ntaxIncluded n = []\n")),
      testCase "two commands of one name are E06106; an inline and a block one are not" $ do
        codes "import Golem.Inline\npub inline \"a\" f :: Inlines\nf = []\n\npub inline \"a\" g :: Inlines\ng = []\n" @?= ["E06106"]
        codes "import Golem.Inline\nimport Golem.Block\npub inline \"a\" f :: Inlines\nf = []\n\npub block \"a\" g :: Blocks\ng = []\n" @?= []
    ]

-- | A result without the hidden fields of the positions of its nodes (root ADR 0609).
unplaced :: Result -> Result
unplaced = \case
  RCon c xs -> RCon c [unplaced x | x <- xs, not (hidden x)]
  RList xs -> RList (map unplaced xs)
  RTuple xs -> RTuple (map unplaced xs)
  r -> r
  where
    hidden (RCon c _) = "$" `T.isPrefixOf` c
    hidden _ = False

resultTests :: TestTree
resultTests =
  testGroup
    "the types of the results"
    [ testCase "pub inline that returns String is E06101" $
        codes "pub inline f :: String\nf = \"x\"\n" @?= ["E06101"],
      testCase "pub filter that is Blocks -> Inlines is E06101" $
        codes "import Golem.Inline\nimport Golem.Block\npub filter f :: Blocks -> Inlines\nf _ = []\n" @?= ["E06101"],
      testCase "pub filter of Blocks -> Blocks, with requirements or not" $ do
        codes "import Golem.Block\npub filter f :: Blocks -> Blocks\nf bs = bs\n" @?= []
        codes "import Golem.Inline\nimport Golem.Block\nimport Golem.File\npub filter f :: Blocks -> <file \"a.tsv\"> Blocks\nf bs = bs ++ Block.paragraph (Inline.text (File.read \"a.tsv\"))\n" @?= [],
      testCase "pub block returns Blocks" $
        codes "import Golem.Inline\npub block f :: Inlines\nf = []\n" @?= ["E06101"],
      testCase "root ADR 0398 I6: Block.separator constructs a named block" $ do
        call "import Golem.Block\npub block f :: Blocks\nf = Block.separator \"scene\"\n" "f" []
          >>= (@?= Right (RList [RCon "Separator" [RPrim (VSymbol "scene")]])),
      testCase "root ADR 0583 I2, I3: style-bearing Emet blocks use Symbols at the typed boundary" $ do
        let literal = "import Golem.Inline\nimport Golem.Block\npub block f :: Blocks\nf = Block.styled (:memo) (Inline.color (:ink) (Inline.style (:em) (Inline.text \"Text\")))\n"
            legacy = "import Golem.Inline\nimport Golem.Block\npub block f :: Blocks\nf = [Block.Paragraph (Just \"memo\") (Inline.color \"ink\" (Inline.style \"em\" (Inline.text \"Text\")))]\n"
            expected = RList [RCon "Paragraph" [RCon "Just" [RPrim (VSymbol "memo")], RList [RCon "Color" [RPrim (VSymbol "ink"), RList [RCon "CharStyle" [RPrim (VSymbol "em"), RList [RCon "Text" [str "Text"]]]]]]]]
        call literal "f" [] >>= (@?= Right expected) . fmap unplaced
        call legacy "f" [] >>= (@?= Right expected) . fmap unplaced,
      testCase "root ADR 0583 I1, I3: Emet kenten has a closed shape type" $ do
        let typed = "import Golem.Inline\npub inline f :: Inlines\nf = [Inline.Kenten (Just Inline.OpenSesame) (Inline.text \"Text\")]\n"
            legacy = "import Golem.Inline\npub inline f :: Inlines\nf = [Inline.Kenten (Just \"open-sesame\") (Inline.text \"Text\")]\n"
            expected = RList [RCon "Kenten" [RCon "Just" [RCon "OpenSesame" []], RList [RCon "Text" [str "Text"]]]]
        call typed "f" [] >>= (@?= Right expected) . fmap unplaced
        call legacy "f" [] >>= (@?= Right expected) . fmap unplaced
    ]

argumentTests :: TestTree
argumentTests =
  testGroup
    "the arguments"
    [ testCase "Inlines before Nat is E06108" $
        codes "import Golem.Inline\npub inline f :: Inlines -> Nat -> Inlines\nf xs _ = xs\n" @?= ["E06108"],
      testCase "an argument of a type .gm cannot pass is E06102" $
        codes "import Golem.Inline\npub inline f :: Maybe Nat -> Inlines\nf _ = []\n" @?= ["E06102"],
      testCase "a block command takes the body as its last Blocks" $ do
        codes "import Golem.Block\npub block f :: String -> Blocks -> Blocks\nf _ bs = bs\n" @?= []
        codes "import Golem.Block\npub block f :: Blocks -> String -> Blocks\nf bs _ = bs\n" @?= ["E06108"],
      testCase "root ADR 0693: pub block accepts one Inlines before Blocks, and rejects invalid order or two Inlines with E06108" $ do
        codes "import Golem.Inline\nimport Golem.Block\npub block f :: Inlines -> Blocks\nf _ = []\n" @?= []
        codes "import Golem.Inline\nimport Golem.Block\npub block f :: (title :: String = \"x\") -> Inlines -> Blocks -> Blocks\nf _ _ bs = bs\n" @?= []
        codes "import Golem.Inline\nimport Golem.Block\npub block f :: Inlines -> Inlines -> Blocks\nf _ _ = []\n" @?= ["E06108"]
        codes "import Golem.Inline\nimport Golem.Block\npub block f :: Blocks -> Inlines -> Blocks\nf bs _ = bs\n" @?= ["E06108"]
        codes "import Golem.Inline\nimport Golem.Block\npub block f :: Inlines -> String -> Blocks\nf _ _ = []\n" @?= ["E06108"],
      testCase "prose slots of an inline command" $
        codes "import Golem.Inline\npub inline f :: Nat -> Inlines -> Inlines -> Inlines\nf _ a b = a ++ b\n" @?= []
    ]

priceSrc :: Text
priceSrc =
  T.unlines
    [ "import Golem.Inline",
      "pub inline price :: Nat -> (tax :: Bool = True) -> (\"unit-name\" :: String = \"円\") -> Inlines",
      "price n tax unit = Inline.text (String.fromNat n ++ unit ++ (tax ? \"（税込）\" : \"\"))",
      "",
      "pub fromInside :: Inlines",
      "fromInside = price 1000 True \"円\""
    ]

keywordTests :: TestTree
keywordTests =
  testGroup
    "keyword arguments"
    [ testCase "root ADR 0583 I2, I3: a Symbol keyword default stays typed" $ do
        codes "import Golem.Inline\npub inline f :: (name :: Symbol = :accent) -> Inlines\nf _ = []\n" @?= []
        codes "import Golem.Inline\npub inline f :: (name :: String = :accent) -> Inlines\nf _ = []\n" @?= ["E06110"]
        codes "import Golem.Inline\npub inline f :: (name :: Symbol = \"accent\") -> Inlines\nf _ = []\n" @?= ["E06110"],
      testCase "root ADR 0583 I1: a concrete ADT keyword default retains its fields and type arguments" $ do
        let def value = "import Golem.Inline\npub data Box a = Box a\npub inline stamp :: (box :: Box Int = " <> value <> ") -> Inlines\nstamp _ = []\n"
        case load (def "Box 3") of
          ([], Just p) -> do
            let args = concatMap exArgs (Map.findWithDefault [] "main.emet" (programExports p))
            case args of
              [ArgKeyword "box" (ArgAdt "main.emet#Box" [ArgInt]) v] ->
                v @?= VPublicAdt "main.emet#Box" [ArgInt] "main.emet#Box\tBox" [VInt 3]
              _ -> assertFailure "the ADT keyword default was not exported"
          (ds, _) -> assertFailure (show ds)
        codes (def "Box \"three\"") @?= ["E06110"],
      testCase "keyword arguments with defaults; .emet passes them by place" $ do
        codes priceSrc @?= []
        r <- call priceSrc "fromInside" [] >>= ok
        case r of
          RList [RCon "Text" (RPrim _ : _)] -> pure ()
          other -> assertFailure (show other),
      testCase "a keyword argument without a default is E06110" $
        codes "import Golem.Inline\npub inline f :: (tax :: Bool) -> Inlines\nf _ = []\n" @?= ["E06110"],
      testCase "a keyword argument after a prose slot is E06108" $
        codes "import Golem.Inline\npub inline f :: Inlines -> (tax :: Bool = True) -> Inlines\nf xs _ = xs\n" @?= ["E06108"],
      testCase "root ADR 0613 I11: a keyword argument of pub fn after the positional ones, with a name of [a-z][a-z0-9]*, a type .gm passes and a literal default, is no error" $ do
        codes "pub fn f :: Nat -> (tax :: Bool = True) -> Nat\nf n _ = n\n" @?= []
        codes "pub fn f :: Nat -> (t2 :: Nat = 0) -> Nat\nf n _ = n\n" @?= []
        codes "pub fn f :: (tax :: Bool = True) -> Nat\nf _ = 1\n" @?= []
        codes "pub fn f :: Varargs Nat -> (scale :: Nat = 1) -> (unit :: String = \"円\") -> Nat\nf _ k _ = k\n" @?= [],
      testCase "root ADR 0613 I11, root ADR 0547 I2: a keyword argument of pub fn before a positional one is E06108, and one without a literal default E06110" $ do
        codes "pub fn f :: (tax :: Bool = True) -> Nat -> Nat\nf _ n = n\n" @?= ["E06108"]
        codes "pub fn f :: Nat -> (tax :: Bool) -> Nat\nf n _ = n\n" @?= ["E06110"]
        codes "pub fn f :: Nat -> (tax :: Bool = 1) -> Nat\nf n _ = n\n" @?= ["E06110"],
      testCase "root ADR 0613 I11: a type of a keyword argument of pub fn that .gm does not pass is E06102" $
        codes "import Golem.Inline\npub fn f :: Nat -> (k :: Inlines = []) -> Nat\nf n _ = n\n" @?= ["E06102"],
      testCase "root ADR 0613 I11, root ADR 0547 I2: a name of a keyword argument of pub fn against [a-z][a-z0-9]* is E06100, and a string E06107" $ do
        let messagesOf src = [(c, diagMessage d) | d <- fst (load src), let DiagnosticCode c = diagCode d]
        messagesOf "pub fn f :: Nat -> (taxRate :: Bool = True) -> Nat\nf n _ = n\n" @?= [("E06100", "pub fn のキーワード引数の名前は、英小文字で始まり、英小文字と数字だけで書きます: taxRate")]
        codes "pub fn f :: Nat -> (tax_rate :: Bool = True) -> Nat\nf n _ = n\n" @?= ["E06100"]
        messagesOf "pub fn f :: Nat -> (\"tax\" :: Bool = True) -> Nat\nf n _ = n\n" @?= [("E06107", "pub fn のキーワード引数の名前は、文字列で書けません: tax")]
        codes "pub fn f :: Nat -> (\"font-size\" :: Rat = 10) -> Nat\nf n _ = n\n" @?= ["E06107"],
      testCase "root ADR 0613 I12: a keyword argument of pub filter and of a function of no kind is E06103" $ do
        let messagesOf src = [(c, diagMessage d) | d <- fst (load src), let DiagnosticCode c = diagCode d]
        messagesOf "import Golem.Block\npub filter f :: (k :: Bool = True) -> Blocks -> Blocks\nf _ bs = bs\n" @?= [("E06103", "フィルタはキーワード引数を持てません: f")]
        messagesOf "pub f :: (tax :: Bool = True) -> Nat\nf _ = 1\n" @?= [("E06103", "キーワード引数は、.gm から呼ぶインラインのコマンド、ブロックコマンド、pub fn の関数の引数にだけ書けます: f")],
      testCase "root ADR 0613 I12: a keyword argument of a function .gm does not call is E06103" $
        codes "pub f :: (tax :: Bool = True) -> Nat\nf _ = 1\n" @?= ["E06103"],
      testCase "a default of another type is E06110" $
        codes "import Golem.Inline\npub inline f :: (tax :: Bool = 1) -> Inlines\nf _ = []\n" @?= ["E06110"],
      testCase "a name of a keyword argument against the rule is E06100" $
        codes "import Golem.Inline\npub inline f :: (\"Tax\" :: Bool = True) -> Inlines\nf _ = []\n" @?= ["E06100"]
    ]

varargsTests :: TestTree
varargsTests =
  testGroup
    "variable arguments"
    [ testCase "Varargs twice is E06111" $
        codes "import Golem.Inline\npub inline f :: Varargs Nat -> Varargs Nat -> Inlines\nf _ _ = []\n" @?= ["E06111"],
      testCase "a positional argument after Varargs is E06108" $
        codes "import Golem.Inline\npub inline f :: Varargs Nat -> Nat -> Inlines\nf _ _ = []\n" @?= ["E06108"],
      testCase "Varargs of a bare pub is E06105" $
        codes "pub f :: Varargs Nat -> Nat\nf _ = 1\n" @?= ["E06105"],
      testCase "Varargs in a field of a data type is E06105" $
        codes "data T = T (Varargs Nat)\n" @?= ["E06105"],
      testCase "Varargs a is List a" $ do
        let src =
              T.unlines
                [ "pub fn sum :: Varargs Nat -> Nat",
                  "sum [] = 0",
                  "sum (x : xs) = x + sum xs",
                  "",
                  "total :: List Nat -> Nat",
                  "total xs = sum xs",
                  "",
                  "pub six :: Nat",
                  "six = total [1, 2, 3]"
                ]
        codes src @?= []
        call src "six" [] >>= ok >>= (@?= nat 6),
      testCase "Varargs before keyword arguments and prose slots" $
        codes "import Golem.Inline\npub inline tags :: String -> Varargs String -> (sep :: String = \"、\") -> Inlines -> Inlines\ntags _ _ _ xs = xs\n" @?= []
    ]

fnTests :: TestTree
fnTests =
  testGroup
    "pub fn"
    [ testCase "an argument of Maybe Nat is E06102" $
        codes "pub fn f :: Maybe Nat -> Nat\nf _ = 1\n" @?= ["E06102"],
      testCase "a result of Inlines is E06101" $
        codes "import Golem.Inline\npub fn f :: Nat -> Inlines\nf _ = []\n" @?= ["E06101"],
      testCase "a result of a list of numbers" $
        codes "pub fn f :: Nat -> List Nat\nf n = [n]\n" @?= []
    ]

kindTests :: TestTree
kindTests =
  testGroup
    "the kinds"
    [ testCase "two kinds are a syntax error" $
        codes "import Golem.Inline\npub inline fn f :: Inlines\nf = []\n" @?= ["E01100"],
      testCase "a bare pub function is not exported" $
        exported "import Golem.Inline\npub f :: Inlines\nf = []\n" >>= (@?= []),
      testCase "every kind" $ do
        let src =
              T.unlines
                [ "import Golem.Inline",
                  "import Golem.Block",
                  "pub inline i :: Inlines",
                  "i = []",
                  "",
                  "pub block b :: Blocks",
                  "b = []",
                  "",
                  "pub filter \"keep\" k :: Blocks -> Blocks",
                  "k bs = bs",
                  "",
                  "pub fn total :: List Nat -> Nat",
                  "total xs = List.foldl add 0 xs",
                  "  where {",
                  "    add a b = a + b",
                  "  }"
                ]
        exported src >>= (@?= [(KindInline, "i", "i"), (KindBlock, "b", "b"), (KindFilter, "keep", "k"), (KindFn, "total", "total")])
    ]
