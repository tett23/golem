{- | The values of the data types of .emet in the expressions of .gm (root
ADR 0583): built with the public constructors, passed to the functions and
given back by them.
-}
module PublicTypesSpec (publicTypesTests) where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (Inline, InlineF (..))
import Golem.Emet.Gm
import Golem.Emet.Host (SourceProblem (..), noHandlers)
import Golem.Eval.Analysis (analyse)
import Golem.Eval.Expr (Env (..), evalExpr, plainEnv)
import Golem.Eval.Functions (FunctionNamespace (..), FunctionRef (..), InlineFunction (..))
import Golem.Eval.Value (ArgType (..), Value (..))
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

publicTypesTests :: TestTree
publicTypesTests =
  testGroup
    "the public data types of .emet in .gm (root ADR 0583)"
    [ testCase "root ADR 0583 I1, A1: .gm distinguishes public constructors with the same spelling" $ do
        let lib = "pub data Wrapped = Wrap String\npub unwrap :: Wrapped -> String\nunwrap (Wrap text) = text\npub duplicate :: Wrapped -> Wrapped\nduplicate value = value\npub make :: String -> Wrapped\nmake value = Wrap value\n"
        env <- importing [("a", "a.emet"), ("b", "b.emet")] [("a.emet", lib), ("b.emet", lib)]
        run env "a.unwrap(a.Wrap(\"one\"))" @?= Right (VString "one")
        run env "a.unwrap(a.duplicate(a.Wrap(\"round trip\")))" @?= Right (VString "round trip")
        run env "a.make(\"made in Emet\")" @?= Right (VPublicAdt "a.emet#Wrapped" [] "a.emet#Wrapped\tWrap" [VString "made in Emet"])
        run env "a.Wrap(\"one\") == b.Wrap(\"one\")" @?= Right (VBool False)
        code (run env "a.unwrap(b.Wrap(\"one\"))") @?= Just "G02121"
        code (run (plainEnv Map.empty Map.empty) "a.Wrap(\"one\")") @?= Just "G02002",
      testCase "root ADR 0583 A1: constructors with no field, with fields and with named fields are written, passed and returned" $ do
        env <-
          only $
            T.unlines
              [ "pub data Shape = Dotless | Box Nat Rat | Named { pub title :: String, pub sides :: List Int }",
                "pub describe :: Shape -> String",
                "describe s = case s of {",
                "  Dotless -> \"none\"",
                "  Box n _ -> \"box \" ++ String.fromNat n",
                "  Named { title = t } -> t",
                "}",
                "pub same :: Shape -> Shape",
                "same s = s",
                "pub all :: Nat -> List Shape",
                "all n = [Dotless, Box n 0.5, Named { sides = [1, -2], title = \"t\" }]"
              ]
        let shape name = VPublicAdt "f.emet#Shape" [] ("f.emet#Shape\t" <> name)
        run env "f.Dotless()" @?= Right (shape "Dotless" [])
        run env "f.describe(f.Dotless())" @?= Right (VString "none")
        run env "f.describe(f.Box(3, 1))" @?= Right (VString "box 3")
        run env "f.describe(f.Named(\"square\", [1, 2]))" @?= Right (VString "square")
        run env "f.same(f.Box(3, 1))" @?= Right (shape "Box" [VNat 3, VRat 1])
        run env "f.same(f.Named(\"a\", [1, -2]))" @?= Right (shape "Named" [VString "a", VArray [VInt 1, VInt (-2)]])
        run env "f.all(2)" @?= Right (VArray [shape "Dotless" [], shape "Box" [VNat 2, VRat 0.5], shape "Named" [VString "t", VArray [VInt 1, VInt (-2)]]])
        code (run env "f.Box(-1, 1)") @?= Just "G02121"
        code (run env "f.Box(1)") @?= Just "G02120",
      testCase "root ADR 0583 I1: a constructor with the name of a constructor of the library of Golem is of its own type" $ do
        env <- only "import golem::file\npub data Mine = Paragraph Nat | Just2 Nat\npub count :: Mine -> Nat\ncount (Paragraph n) = n\ncount (Just2 n) = n + 1\npub back :: Mine -> Mine\nback m = m\n"
        run env "f.count(f.Paragraph(4))" @?= Right (VNat 4)
        run env "f.back(f.Paragraph(4))" @?= Right (VPublicAdt "f.emet#Mine" [] "f.emet#Mine\tParagraph" [VNat 4]),
      testCase "root ADR 0583 A1: a type of an .emet that another .emet imports is one type in both" $ do
        let sources =
              [ ("types.emet", "pub data Grade = Plainly | Rated Nat\npub top :: Grade\ntop = Rated 5\n"),
                ("use.emet", "import \"types.emet\"\npub points :: Grade -> Nat\npoints g = case g of {\n  Plainly -> 0\n  Rated n -> n\n}\npub raise :: Grade -> Grade\nraise g = Rated (points g + 1)\n")
              ]
        env <- importing [("types", "types.emet"), ("use", "use.emet")] sources
        run env "use.points(types.Rated(3))" @?= Right (VNat 3)
        run env "use.points(types.top())" @?= Right (VNat 5)
        run env "use.points(types.Plainly())" @?= Right (VNat 0)
        run env "use.raise(types.Rated(3)) == types.Rated(4)" @?= Right (VBool True)
        -- a constructor is of the .emet that declares it
        code (run env "use.Rated(3)") @?= Just "G02002",
      testCase "root ADR 0583 A1: a constructor in a list of @import is called without a namespace, by its other name too" $ do
        env <- only "pub data Grade = Plainly | Rated Nat\npub points :: Grade -> Nat\npoints g = case g of {\n  Plainly -> 0\n  Rated n -> n\n}\n"
        let f = envFunctions env Map.! "f"
            alias from to = case f of
              Loaded fns -> Loaded fns {fnExpr = maybe Map.empty (Map.singleton to) (Map.lookup from (fnExpr fns))}
              other -> other
            listed = env {envFunctions = Map.empty, envListed = Map.fromList [("Rated", f), ("points", f), ("Flat", alias "Plainly" "Flat")]}
        run listed "points(Rated(3))" @?= Right (VNat 3)
        run listed "points(Flat())" @?= Right (VNat 0),
      testCase "root ADR 0583 A1: a constructor is passed to a command" $ do
        prog <- program [("f.emet", "pub data Grade = Plainly | Rated Nat\n@inline\npub show :: Grade -> Inlines\nshow g = case g of {\n  Plainly -> inline::text \"plain\"\n  Rated n -> inline::text (String.fromNat n)\n}\n")]
        let grade name fields = VPublicAdt "f.emet#Grade" [] ("f.emet#Grade\t" <> name) fields
            shown v = plain <$> ifCall (fnInline (namespaces prog Map.! "f.emet") Map.! "show") [v] [] (mkSpan (FileId 3) 0 1)
        shown (grade "Rated" [VNat 7]) @?= Right ["7"]
        shown (grade "Plainly" []) @?= Right ["plain"],
      testCase "root ADR 0583: a private type and a type with a field that does not cross have no constructor in .gm" $ do
        env <-
          only $
            T.unlines
              [ "data Hidden = Secret",
                "pub data Partly = Known Nat | Unknown (Maybe Nat)",
                "pub data Calls = Call (Nat -> Nat)",
                "pub data Around = Around Partly",
                "pub data Good = Good Nat",
                "pub hide :: Nat -> Partly",
                "hide n = Known n"
              ]
        [name | name <- ["Secret", "Known", "Unknown", "Call", "Around"], code (run env ("f." <> name <> "(1)")) /= Just "G02002"] @?= []
        run env "f.Good(1)" @?= Right (VPublicAdt "f.emet#Good" [] "f.emet#Good\tGood" [VNat 1])
        -- and a function that gives one is E06101 at its call (root ADR 0609)
        code (run env "f.hide(1)") @?= Just "E06101",
      testCase "root ADR 0583 I1, A1: a public constructor takes concrete type arguments from the caller" $ do
        env <-
          only $
            T.unlines
              [ "pub data Box a = Box a",
                "pub data Phantom a = Phantom",
                "pub readInt :: Box Int -> Int",
                "readInt (Box value) = value",
                "pub readText :: Box String -> String",
                "readText (Box value) = value",
                "pub makeText :: String -> Box String",
                "makeText value = Box value"
              ]
        run env "f.readInt(f.Box(7))" @?= Right (VInt 7)
        run env "f.readText(f.Box(\"seven\"))" @?= Right (VString "seven")
        code (run env "f.readInt(f.Box(\"seven\"))") @?= Just "G02121"
        code (run env "f.readInt(f.makeText(\"seven\"))") @?= Just "G02121"
        run env "f.Box(7)" @?= Right (boxed ArgNat (VNat 7))
        run env "f.Box(\"seven\")" @?= Right (boxed ArgString (VString "seven"))
        run env "f.Box([1, 2])" @?= Right (boxed (ArgList ArgNat) (VArray [VNat 1, VNat 2]))
        code (run env "f.Box([])") @?= Just "G02121"
        code (run env "f.Phantom()") @?= Just "G02121",
      testCase "root ADR 0583 I1, A1: a function with type variables keeps its inferred result type" $ do
        env <-
          only $
            T.unlines
              [ "pub data Box a = Box a",
                "pub id :: a -> a",
                "id value = value",
                "pub wrap :: a -> Box a",
                "wrap value = Box value",
                "pub readInt :: Box Int -> Int",
                "readInt (Box value) = value",
                "pub empty :: Box (List a)",
                "empty = Box []",
                "pub useEmpty :: Box (List Int) -> Nat",
                "useEmpty _ = 7",
                "pub data Pair a = Pair a a",
                "pub first :: a -> a -> a",
                "first value _ = value",
                "pub firstBox :: Box a -> Box a -> Box a",
                "firstBox value _ = value",
                "@varargs",
                "pub collect :: List a -> List a",
                "collect values = values",
                "pub independent :: a -> b -> Nat",
                "independent _ _ = 9",
                "pub natBox :: Box Nat",
                "natBox = Box 2"
              ]
        run env "f.id(\"text\")" @?= Right (VString "text")
        run env "f.id(2)...3" @?= Right (VRange 2 3)
        run env "f.id(f.Box(2))" @?= Right (boxed ArgNat (VNat 2))
        run env "f.wrap(2)" @?= Right (boxed ArgNat (VNat 2))
        run env "f.readInt(f.wrap(2))" @?= Right (VInt 2)
        run env "f.useEmpty(f.empty())" @?= Right (VNat 7)
        code (run env "f.empty()") @?= Just "G02121"
        code (run env "f.readInt(f.wrap(\"text\"))") @?= Just "G02121"
        let emptyNat = boxed (ArgList ArgNat) (VArray [])
            fullNat = boxed (ArgList ArgNat) (VArray [VNat 2])
        run env "f.first(f.empty(), f.Box([2]))" @?= Right emptyNat
        run env "f.first(f.Box([2]), f.empty())" @?= Right fullNat
        run env "f.firstBox(f.id(f.empty()), f.wrap([2]))" @?= Right emptyNat
        run env "f.Pair(f.empty(), f.Box([2]))"
          @?= Right (VPublicAdt "f.emet#Pair" [ArgAdt "f.emet#Box" [ArgList ArgNat]] "f.emet#Pair\tPair" [emptyNat, fullNat])
        run env "f.collect(f.empty(), f.wrap([2]))" @?= Right (VArray [emptyNat, fullNat])
        run env "f.firstBox(f.Box(2), f.Box(-1))" @?= Right (boxed ArgInt (VInt 2))
        run env "f.independent(f.id(2), f.id(\"text\"))" @?= Right (VNat 9)
        code (run env "f.firstBox(f.natBox(), f.Box(-1))") @?= Just "G02121"
        code (run env "f.firstBox(f.Box(2), f.Box(\"text\"))") @?= Just "G02121"
        code (run env "f.firstBox(f.empty())") @?= Just "G02120",
      testCase "root ADR 0583 I1: a function with a type variable hands on a value of a type it does not know" $ do
        env <- importing [("a", "a.emet"), ("b", "b.emet")] [("a.emet", "pub id :: a -> a\nid value = value\n"), ("b.emet", "pub data Box a = Box a\n")]
        run env "a.id(b.Box(\"x\"))" @?= Right (VPublicAdt "b.emet#Box" [ArgString] "b.emet#Box\tBox" [VString "x"])
        run env "a.id(b.Box(b.Box(1)))" @?= Right (VPublicAdt "b.emet#Box" [ArgAdt "b.emet#Box" [ArgNat]] "b.emet#Box\tBox" [VPublicAdt "b.emet#Box" [ArgNat] "b.emet#Box\tBox" [VNat 1]]),
      testCase "root ADR 0583 A1: a recursive type and a newtype cross" $ do
        env <-
          only $
            T.unlines
              [ "pub data Tree = Leaf | Node Tree Nat Tree",
                "pub newtype Name = Name String",
                "pub total :: Tree -> Nat",
                "total t = case t of {",
                "  Leaf -> 0",
                "  Node l n r -> total l + n + total r",
                "}",
                "pub greet :: Name -> Name",
                "greet (Name s) = Name (s ++ \"!\")"
              ]
        run env "f.total(f.Node(f.Node(f.Leaf(), 1, f.Leaf()), 2, f.Leaf()))" @?= Right (VNat 3)
        run env "f.greet(f.Name(\"a\"))" @?= Right (VPublicAdt "f.emet#Name" [] "f.emet#Name\tName" [VString "a!"])
    ]
  where
    boxed t v = VPublicAdt "f.emet#Box" [t] "f.emet#Box\tBox" [v]
    code = either (Just . codeText . diagCode) (const Nothing)
    codeText (DiagnosticCode c) = c
    only src = importing [("f", "f.emet")] [("f.emet", src)]

-- | The texts of the inlines.
plain :: [Inline] -> [Text]
plain is = [t | Text _ t <- is]

program :: [(FilePath, Text)] -> IO EmbedProgram
program sources =
  loadEmbedProgram source (map fst sources) >>= \case
    (_, Just prog) -> pure prog
    (ds, Nothing) -> assertFailure (show [(diagCode d, diagMessage d) | d <- ds])
  where
    files = Map.fromList [(path, (FileId i, TE.encodeUtf8 src)) | (i, (path, src)) <- zip [1 ..] sources]
    source path = pure (maybe (Left MissingFile) Right (Map.lookup path files))

namespaces :: EmbedProgram -> Map FilePath FunctionNamespace
namespaces = embedFunctionNamespaces noHandlers

-- | The expressions of a .gm that imports the files with these names.
importing :: [(Text, FilePath)] -> [(FilePath, Text)] -> IO Env
importing names sources = do
  prog <- program sources
  pure (plainEnv Map.empty Map.empty) {envFunctions = Map.fromList [(name, Loaded (namespaces prog Map.! path)) | (name, path) <- names]}

-- | An expression, checked before it is evaluated as in a manuscript.
run :: Env -> Text -> Either Diagnostic Value
run env source = case parseAst (FileId 9) ("[= " <> source <> "]\n") of
  (A.File _ [A.Located _ (A.Paragraph [A.Located _ (A.Expr expr)])], _, []) -> maybe (evalExpr env expr) Left (analyse env expr)
  other -> error (show other)
