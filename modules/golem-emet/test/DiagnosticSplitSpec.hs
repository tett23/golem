{- | The codes of Emet split by cause (root ADR 0547): E01, E02 and E06 of
the table of docs/research/2026-12-08-adr-0547-diagnostic-split-table.md.
Each cause alone has its code, the cause left out has none, and the causes
of two old codes in one input have their codes once each (I2). The
severity and the place do not change (I3).
-}
module DiagnosticSplitSpec (diagnosticSplitTests) where

import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

diagnosticSplitTests :: TestTree
diagnosticSplitTests =
  testGroup
    "the codes split by cause (root ADR 0547)"
    [ syntaxTests,
      nameAndTypeTests,
      declarationTests
    ]

-- | The codes, with the severity and the start of each.
sited :: Text -> [(Text, Severity, Int)]
sited src = [(c, diagSeverity d, spanStart (diagSpan d)) | d <- fst (load src), let DiagnosticCode c = diagCode d]

-- | The offset of the first occurrence of a text.
at :: Text -> Text -> Int
at needle src = T.length (fst (T.breakOn needle src))

sorted :: Text -> [Text]
sorted = sort . codes

syntaxTests :: TestTree
syntaxTests =
  testGroup
    "E01"
    [ testCase "root ADR 0547 I2: a \\u{...} that is no scalar value is E01104 at the escape, and a valid one is none" $ do
        let src = "f :: String\nf = \"\\u{D800}\"\n"
        sited src @?= [("E01104", Error, at "\\u" src)]
        codes "f :: Char\nf = '\\u{110000}'\n" @?= ["E01104"]
        noDiagnostics "f :: String\nf = \"\\u{41}\"\n",
      testCase "root ADR 0547 I2: a syntax error stays E01100" $
        codes "pub f :: Nat;\nf = 1\n" @?= ["E01100"],
      testCase "root ADR 0547 I2: a REPL input that is no one expression is E01105 at its start, and an expression is none" $ do
        let run e = either (Left . map (\d -> let DiagnosticCode c = diagCode d in (c, diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d)))) (const (Right ())) (evaluateExpression Nothing 1000 (TE.encodeUtf8 e))
        run "x where { x = 2 }" @?= Left [("E01105", Error, 0, 0)]
        run "2" @?= Right (),
      testCase "root ADR 0547 I2: a syntax error of the REPL stays E01100" $
        either (map diagCode) (const []) (evaluateExpression Nothing 1000 (TE.encodeUtf8 "1 + )")) @?= [DiagnosticCode "E01100"]
    ]

nameAndTypeTests :: TestTree
nameAndTypeTests =
  testGroup
    "E02"
    [ testCase "root ADR 0547 I2: a signature without equations is E02111 at its name, at the top and in where" $ do
        let top = "pub f :: Nat\n"
        sited top @?= [("E02111", Error, at "f ::" top)]
        noDiagnostics "pub f :: Nat\nf = 1\n"
        let local = "f :: Nat\nf = 1\n  where {\n    g :: Nat\n  }\n"
        sited local @?= [("E02111", Error, at "g ::" local)],
      testCase "root ADR 0547 I2: an undefined name stays E02100, and with a signature without equations each comes once" $ do
        codes "f :: Nat\nf = y\n" @?= ["E02100"]
        sorted "f :: Nat\nf = y\ng :: Nat\n" @?= ["E02100", "E02111"],
      testCase "root ADR 0547 I2: a wrong number of arguments of a type or a constructor pattern is E02112" $ do
        let ty = "f :: List\nf = []\n"
        sited ty @?= [("E02112", Error, at "List" ty)]
        let pat = "data T = A Nat\nf :: T -> Nat\nf (A x y) = x\n"
        sited pat @?= [("E02112", Error, at "A x y" pat)]
        noDiagnostics "data T = A Nat\nf :: T -> Nat\nf (A x) = x\n",
      testCase "root ADR 0547 I2: record syntax on a constructor that is no record, or a missing field, is E02113" $ do
        let built = "data P = P Nat\nf :: P\nf = P { x = 1 }\n"
        sited built @?= [("E02113", Error, at "P {" built)]
        let matched = "data P = P Nat\nf :: P -> Nat\nf P { x = a } = a\n"
        sited matched @?= [("E02113", Error, at "P {" matched)]
        let missing = "data P = P { x :: Nat, y :: Nat }\nf :: P\nf = P { x = 1 }\n"
        sited missing @?= [("E02113", Error, at "P { x = 1" missing)]
        noDiagnostics "data P = P { x :: Nat, y :: Nat }\nf :: P\nf = P { x = 1, y = 2 }\n",
      testCase "root ADR 0547 I2: a wrong form of a row of requirements is E02114" $ do
        codes "f :: Nat -> <file> Nat\nf x = x\n" @?= ["E02114"]
        codes "f :: Nat -> <setting \"writing-mode\" \"x\"> Nat\nf x = x\n" @?= ["E02114"]
        codes "f :: Nat -> <command \"x\"> Nat\nf x = x\n" @?= ["E02114"]
        codes "f :: (a -> a a) -> a -> a\nf g x = g x\n" @?= ["E02114"]
        codes "data T e = T (Nat -> e Nat)\n" @?= ["E02114"]
        -- one path is no wrong form; the row is only unused (E05108)
        codes "f :: Nat -> <file \"a.tsv\"> Nat\nf x = x\n" @?= ["E05108"],
      testCase "root ADR 0547 I2: a type mismatch stays E02101, and with a wrong row each comes once" $ do
        codes "pub f :: Nat\nf = \"a\"\n" @?= ["E02101"]
        sorted "pub f :: Nat\nf = \"a\"\ng :: Nat -> <file> Nat\ng x = x\n" @?= ["E02101", "E02114"],
      testCase "root ADR 0547 I2: an equation with more arguments than the arrows is E02115 at its name" $ do
        let src = "pub f :: Nat\nf x = x\n"
        sited src @?= [("E02115", Error, at "f x" src)]
        noDiagnostics "pub f :: Nat -> Nat\nf x = x\n",
      testCase "root ADR 0547 I2: equations with different numbers of arguments stay E02106, and with too many arguments each comes once" $ do
        codes "f :: Nat -> Nat -> Nat\nf 0 y = y\nf x = g\n  where {\n    g y = y\n  }\n" @?= ["E02106"]
        sorted "f :: Nat -> Nat -> Nat\nf 0 y = y\nf x = x\ng :: Nat\ng x = x\n" @?= ["E02106", "E02115"]
    ]

declarationTests :: TestTree
declarationTests =
  testGroup
    "E06"
    [ testCase "root ADR 0547 I2: a string of a name in pub fn is E06107, even one of the rule" $ do
        let src = "pub fn \"f\" f :: Nat -> Nat\nf n = n\n"
        sited src @?= [("E06107", Error, at "\"f\"" src)]
        let kw = "pub fn f :: Nat -> (\"tax\" :: Bool = True) -> Nat\nf n _ = n\n"
        sited kw @?= [("E06107", Error, at "\"tax\"" kw)]
        noDiagnostics "pub fn f :: Nat -> (tax :: Bool = True) -> Nat\nf n _ = n\n",
      testCase "root ADR 0547 I2: a name against the rule stays E06100, and with a string of pub fn each comes once" $ do
        codes "import Golem.Inline\npub inline \"Tax\" tax :: Nat -> Inlines\ntax n = []\n" @?= ["E06100"]
        codes "pub fn f :: Nat -> (taxRate :: Bool = True) -> Nat\nf n _ = n\n" @?= ["E06100"]
        sorted "import Golem.Inline\npub inline \"Tax\" tax :: Nat -> Inlines\ntax n = []\npub fn \"g\" g :: Nat -> Nat\ng n = n\n" @?= ["E06100", "E06107"],
      testCase "root ADR 0547 I2: the arguments in a wrong order are E06108" $ do
        let inlines = "import Golem.Inline\npub inline f :: Inlines -> Nat -> Inlines\nf xs _ = xs\n"
        sited inlines @?= [("E06108", Error, at "Nat ->" inlines)]
        codes "import Golem.Block\npub block f :: Blocks -> String -> Blocks\nf bs _ = bs\n" @?= ["E06108"]
        codes "import Golem.Inline\npub inline f :: Inlines -> (tax :: Bool = True) -> Inlines\nf xs _ = xs\n" @?= ["E06108"]
        codes "pub fn f :: (tax :: Bool = True) -> Nat -> Nat\nf _ n = n\n" @?= ["E06108"]
        codes "import Golem.Inline\npub inline f :: Varargs Nat -> Nat -> Inlines\nf _ _ = []\n" @?= ["E06108"]
        codes "import Golem.Inline\npub inline f :: (k :: Bool = True) -> Varargs Nat -> Inlines\nf _ _ = []\n" @?= ["E06108"]
        noDiagnostics "import Golem.Inline\npub inline f :: Nat -> Inlines -> Inlines\nf _ xs = xs\n",
      testCase "root ADR 0547 I2: Inlines and Blocks against the kind are E06109" $ do
        let block = "import Golem.Inline\nimport Golem.Block\npub block f :: Inlines -> Blocks\nf _ = []\n"
        sited block @?= [("E06109", Error, at "Inlines ->" block)]
        codes "import Golem.Inline\nimport Golem.Block\npub inline f :: Blocks -> Inlines\nf _ = []\n" @?= ["E06109"],
      testCase "root ADR 0547 I2: a type .gm cannot pass stays E06102, and with a wrong order each comes once" $ do
        codes "import Golem.Inline\npub inline f :: Maybe Nat -> Inlines\nf _ = []\n" @?= ["E06102"]
        sorted "import Golem.Inline\npub inline f :: Maybe Nat -> Inlines\nf _ = []\npub inline g :: Inlines -> Nat -> Inlines\ng xs _ = xs\n" @?= ["E06102", "E06108"],
      testCase "root ADR 0547 I2: a keyword argument without a default or with a default that is no literal of its type is E06110" $ do
        let none = "import Golem.Inline\npub inline f :: (tax :: Bool) -> Inlines\nf _ = []\n"
        sited none @?= [("E06110", Error, at "(tax" none)]
        codes "import Golem.Inline\npub inline f :: (tax :: Bool = 1) -> Inlines\nf _ = []\n" @?= ["E06110"]
        codes "pub fn f :: Nat -> (tax :: Bool) -> Nat\nf n _ = n\n" @?= ["E06110"]
        noDiagnostics "import Golem.Inline\npub inline f :: (tax :: Bool = True) -> Inlines\nf _ = []\n",
      testCase "root ADR 0547 I2: a keyword argument where none can be stays E06103, and with a missing default each comes once" $ do
        codes "import Golem.Block\npub filter f :: (k :: Bool = True) -> Blocks -> Blocks\nf _ bs = bs\n" @?= ["E06103"]
        sorted "import Golem.Inline\nimport Golem.Block\npub filter f :: (k :: Bool = True) -> Blocks -> Blocks\nf _ bs = bs\npub inline g :: (tax :: Bool) -> Inlines\ng _ = []\n" @?= ["E06103", "E06110"],
      testCase "root ADR 0547 I2: Varargs twice is E06111" $ do
        let src = "import Golem.Inline\npub inline f :: Varargs Nat -> Varargs Nat -> Inlines\nf _ _ = []\n"
        sited src @?= [("E06111", Error, at "Varargs Nat -> Inlines" src)]
        noDiagnostics "import Golem.Inline\npub inline f :: Varargs Nat -> Inlines\nf _ = []\n",
      testCase "root ADR 0547 I2: Varargs where none can be stays E06105, and with Varargs twice each comes once" $ do
        codes "pub f :: Varargs Nat -> Nat\nf _ = 1\n" @?= ["E06105"]
        sorted "import Golem.Inline\npub f :: Varargs Nat -> Nat\nf _ = 1\npub inline g :: Varargs Nat -> Varargs Nat -> Inlines\ng _ _ = []\n" @?= ["E06105", "E06111"]
    ]
