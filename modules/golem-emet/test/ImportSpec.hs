-- | The Golem library of Emet, imported by name (root ADR 0616).
module ImportSpec (importTests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Highlight (Highlight (..), HlType (..), emetHighlights)
import Golem.Emet.Ide (IdeKind (..), emetCompletions)
import Golem.Emet.Lint (lintProgram)
import Golem.Emet.Outline (Symbol (..), emetOutline)
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The codes of the diagnostics of main.emet, each with its range.
located :: Text -> [(Text, Int, Int)]
located src = [(code d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- fst (load src)]
  where
    code d = case diagCode d of DiagnosticCode c -> c

-- | The range of the first occurrence of a text in a source, in UTF-8 bytes.
rangeOf :: Text -> Text -> (Int, Int)
rangeOf needle src =
  let (before, _) = T.breakOn needle src
      start = BS.length (TE.encodeUtf8 before)
   in (start, start + BS.length (TE.encodeUtf8 needle))

-- | The range of the n-th occurrence (from 0) of a text in a source.
rangeAt :: Int -> Text -> Text -> (Int, Int)
rangeAt n needle src =
  let pieces = T.splitOn needle src
      start = BS.length (TE.encodeUtf8 (T.intercalate needle (take (n + 1) pieces)))
   in (start, start + BS.length (TE.encodeUtf8 needle))

e02110At :: Text -> [(Int, Int)] -> Assertion
e02110At src ranges = located src @?= [("E02110", s, e) | (s, e) <- ranges]

importTests :: TestTree
importTests =
  testGroup
    "the Golem library of Emet (root ADR 0616)"
    [ testCase "root ADR 0616 I1, I3: a file that neither imports nor uses the Golem library has no error" $
        noDiagnostics "f :: Nat\nf = 1\n",
      testCase "root ADR 0616 I1: Inline.text without the import is one E02110 at the name" $ do
        let src = "f :: Nat\nf = List.length (Inline.text \"a\")\n"
        e02110At src [rangeOf "Inline.text" src],
      testCase "root ADR 0616 I1: Inline.text written twice without the import is E02110 twice" $ do
        let src = "f :: Nat\nf = List.length (Inline.text \"a\" ++ Inline.text \"b\")\n"
        e02110At src [rangeAt 0 "Inline.text" src, rangeAt 1 "Inline.text" src],
      testCase "root ADR 0616 I1: the alias Inlines in an annotation without the import is one E02110" $ do
        let src = "f :: Inlines\nf = []\n"
        e02110At src [rangeOf "Inlines" src],
      testCase "root ADR 0616 I1: Inline.Inline in an annotation without the import is one E02110" $ do
        let src = "f :: List Inline.Inline\nf = []\n"
        e02110At src [rangeOf "Inline.Inline" src],
      testCase "root ADR 0616 I1: Inline.Text in a pattern without the import is one E02110 at the constructor" $ do
        let src = "f :: List Nat -> Nat\nf xs = case xs of {\n  (Inline.Text s) -> 1\n  _ -> 2\n}\n"
        e02110At src [rangeOf "Inline.Text" src],
      testCase "root ADR 0616 I1: File.read without the import is E02110 alone, without E05107 or E05101" $ do
        let src = "f :: String -> String\nf x = File.read x\n"
        e02110At src [rangeOf "File.read" src],
      testCase "root ADR 0616 I1: Blocks in the signature of a pub filter without the import is one E02110, without E06101" $ do
        let src = "pub filter f :: List Nat -> Blocks\nf _ = []\n"
        e02110At src [rangeOf "Blocks" src]
        -- with the import, the same signature is E06101
        codes ("import Golem.Block\n" <> src) @?= ["E06101"],
      testCase "root ADR 0616 I2: with import Golem.Inline, Inline.text gives the value it gave before" $ do
        let src = "import Golem.Inline\n\nt :: Inlines\nt = Inline.text \"a\"\n"
        r <- call src "t" [] >>= ok
        show r @?= expectedText,
      testCase "root ADR 0616 I9: import Golem.Inline twice is one E02108 at the second line" $ do
        let src = "import Golem.Inline\nimport Golem.Inline\n\nt :: Inlines\nt = Inline.text \"a\"\n"
            second = rangeAt 1 "Golem.Inline" src
        located src @?= [("E02108", fst second, snd second)],
      testCase "root ADR 0616 I2: a name the imported module does not have is E02100" $
        codes "import Golem.Inline\n\nt :: Inlines\nt = Inline.cal \"a\"\n" @?= ["E02100"],
      testCase "root ADR 0616 I1: Block.paragraph with only Golem.Inline imported is E02110" $ do
        let src = "import Golem.Inline\n\nt :: Nat\nt = List.length (Block.paragraph (Inline.text \"a\"))\n"
        e02110At src [rangeOf "Block.paragraph" src],
      testCase "root ADR 0616 I2: an import after the declarations is the same" $
        noDiagnostics "t :: Inlines\nt = Inline.text \"a\"\n\nimport Golem.Inline\n",
      testCase "root ADR 0616 I5: import Golem.Foo is one E02100" $ unknownModule "Golem.Foo",
      testCase "root ADR 0616 I5: import Golem is one E02100" $ unknownModule "Golem",
      testCase "root ADR 0616 I5: import Golem.Inline.Text is one E02100" $ unknownModule "Golem.Inline.Text",
      testCase "root ADR 0616 I5: import Inline is one E02100" $ unknownModule "Inline",
      testCase "root ADR 0616 I5: import List is one E02100" $ unknownModule "List",
      testCase "root ADR 0616 I5: import golem.inline is a syntax error" $
        codes "import golem.inline\n" @?= ["E01100"],
      testCase "root ADR 0616 I3: List.map and String.length need no import" $
        noDiagnostics "f :: List Nat\nf = List.map String.length [\"a\", \"bc\"]\n",
      testCase "root ADR 0616 I4: an import is not transitive" $ do
        let lib = "import Golem.Inline\n\npub hello :: Inlines\nhello = Inline.text \"hello\"\n"
            main = "import \"lib.emet\"\n\nf :: Nat\nf = List.length hello + List.length (Inline.text \"a\")\n"
        codesOf (loadMany [("main.emet", main), ("lib.emet", lib)]) @?= ["E02110"],
      testCase "root ADR 0616 I4: a value of an imported function passes without the import" $ do
        let lib = "import Golem.Inline\n\npub hello :: Inlines\nhello = Inline.text \"hello\"\n"
            main = "import \"lib.emet\"\n\nf :: Nat\nf = List.length hello\n"
        codesOf (loadMany [("main.emet", main), ("lib.emet", lib)]) @?= [],
      testCase "root ADR 0616 I7: data Inline is E02104 without the import" $
        codes "data Inline = A\n" @?= ["E02104"],
      testCase "root ADR 0616 I7: data Inline is E02104 with the import" $
        codes "import Golem.Inline\n\ndata Inline = A\n" @?= ["E02104"],
      testCase "root ADR 0616 I7: Setting, File and Layout are E02104 as types and constructors" $ do
        codes "data Setting = A\n" @?= ["E02104"]
        codes "data T = Setting\n" @?= ["E02104"]
        codes "data Layout = A\n" @?= ["E02104"]
        codes "data T = File\n" @?= ["E02104"],
      testCase "root ADR 0616: an unused import Golem.Inline is E07101 of lint" $ do
        lintFor "import Golem.Inline\n\npub fn f :: Nat\nf = 1\n" >>= (@?= ["E07101"])
        lintFor "import Golem.Inline\n\npub inline \"t\" t :: Inlines\nt = []\n" >>= (@?= [])
        lintFor "import Golem.Inline\n\npub inline \"t\" t :: List Inline.Inline\nt = []\n" >>= (@?= []),
      testCase "root ADR 0616: the name after import is one namespace token" $
        [(hlStart h, hlEnd h, hlType h) | h <- emetHighlights "import Golem.Inline\n"] @?= [(0, 6, HlKeyword), (7, 19, HlNamespace)],
      testCase "root ADR 0616: the outline has import Golem.Inline as a module" $
        map symName (emetOutline "import Golem.Inline\nimport \"lib.emet\"\n") @?= ["Golem.Inline", "lib.emet"],
      testCase "root ADR 0616: completion after import Golem. gives the modules of the Golem library" $ do
        let src = "import Golem.\n"
        [n | (n, IdeModule) <- emetCompletions Nothing "main.emet" src (BS.length "import Golem.")] @?= ["Inline", "Block", "Layout", "Pdf", "File", "Setting"],
      testCase "root ADR 0616: completion gives the modules and aliases of the Golem library the file imports" $ do
        let src = "import Golem.Inline\n\nf :: \n"
            off = BS.length (TE.encodeUtf8 "import Golem.Inline\n\nf :: ")
            names = map fst (emetCompletions Nothing "main.emet" src off)
        assertBool (show names) (all (`elem` names) ["List", "String", "Symbol", "Inline", "Inlines", "Varargs"])
        assertBool (show names) (not (any (`elem` names) ["Block", "Blocks", "Layout", "File"]))
    ]
  where
    unknownModule name = do
      let src = "import " <> name <> "\n"
          r = rangeOf name src
      located src @?= [("E02100", fst r, snd r)]
      messages src @?= ["取り込めるモジュール " <> name <> " はありません"]
    lintFor src = case load src of
      (ds, Just p) | not (any isError ds) -> pure [c | DiagnosticCode c <- map diagCode (lintProgram p)]
      (ds, _) -> assertFailure (show ds) >> fail "unreachable"

-- | The value of @Inline.text "a"@, as the implementation before root ADR 0616 gave it.
expectedText :: String
expectedText = "RList [RCon \"Text\" [RPrim (VString \"a\")]]"
