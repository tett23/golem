{-# LANGUAGE GADTs #-}

-- | The language server and the functions of .emet (docs/adr/0162, docs/adr/0170).
module FunctionsLspSpec (functionsLspTests) where

import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (liftIO)
import Data.ByteString qualified as BS
import Data.Either (isRight)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Lsp.Features
import Golem.Lsp.Server (runGolemLspWithHandles)
import Golem.Lsp.Workspace
import Golem.TestSupport.Gen (genText)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (codesOf, renameAt)
import System.Directory (canonicalizePath, createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

bookEmet :: Text
bookEmet =
  T.unlines
    [ "import Golem.Inline",
      "import Golem.Block",
      "import Golem.File",
      "import \"fn/lib.emet\"",
      "",
      "pub inline \"tax-included\" taxIncluded :: Nat -> Inlines",
      "taxIncluded n = Inline.text (String.fromNat (twice n))",
      "",
      "pub block rule :: Blocks",
      "rule = Block.paragraph (Inline.text \"――\")",
      "",
      "pub fn total :: List Nat -> <file \"w.tsv\"> Nat",
      "total xs = List.length xs + String.length (File.read \"w.tsv\")",
      "",
      "pub filter tidy :: Blocks -> Blocks",
      "tidy bs = bs",
      "",
      "pub book pages :: List Blocks -> List Blocks",
      "pages bs = bs"
    ]

libEmet :: Text
libEmet = "pub twice :: Nat -> Nat\ntwice n = n * 2\n"

chapter :: Text
chapter = "@import fn/book.emet * as book\n\n[book.tax-included 1000]\n\n@book.rule\n\n[= book.total([1])]\n"

manifestText :: Text
manifestText = manifestToml testManifest {tmChapters = ["a.gm"]} <> "\n[functions.requires]\nfile = [\"w.tsv\"]\n\n[[filters]]\nfunction = \"fn/book.emet\"\nfilter = \"tidy\"\nfiles = [\"a.gm\"]\n\n[[book-filters]]\nfunction = \"fn/book.emet\"\nfilter = \"pages\"\n"

-- | A project of a.gm and the two .emet, the workspace opened on it.
withFunctions :: (FilePath -> Workspace -> IO a) -> IO a
withFunctions = withFunctionsOf chapter

-- | The chapter of names listed by @import (root ADR 0451), with the variables of v.gm.
listedChapter :: Text
listedChapter = "@import fn/book.emet { tax-included, rule, total }\n@import v.gm { price }\n\n[tax-included 1000]\n\n@rule\n\n[= total([1]) + price]\n"

-- | The same project with a chapter of its own.
withFunctionsOf :: Text -> (FilePath -> Workspace -> IO a) -> IO a
withFunctionsOf chapterText act = withSystemTempDirectory "golem-lsp-functions" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  let files =
        [ ("manifest.toml", TE.encodeUtf8 manifestText),
          ("a.gm", TE.encodeUtf8 chapterText),
          ("v.gm", "@set price = 1\n"),
          ("fn/book.emet", TE.encodeUtf8 bookEmet),
          ("fn/lib.emet", TE.encodeUtf8 libEmet),
          ("fn/over.emet", TE.encodeUtf8 overEmet),
          ("fn/all.emet", TE.encodeUtf8 allEmet),
          ("w.tsv", "w\n")
        ]
  forM_ files $ \(p, bytes) -> createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) bytes
  ws <- openWorkspace tmp
  act tmp ws

-- | The offset of a needle in a text, and a number of bytes further.
offsetIn :: Text -> Text -> Int -> Int
offsetIn text needle k = BS.length (TE.encodeUtf8 (fst (T.breakOn needle text))) + k

functionsLspTests :: TestTree
functionsLspTests =
  testGroup
    "the functions of .emet (docs/adr/0162)"
    [ testCase "the project with functions has no diagnostics" $
        withFunctions $ \_ ws -> do
          codesOf ws "a.gm" @?= []
          codesOf ws "fn/book.emet" @?= [],
      testCase "completion in a .emet: the variables of the patterns, the names of a built-in module, the requirements" $
        withFunctions $ \_ ws -> do
          let names o = map cmpLabel (completions ws "fn/book.emet" o)
          assertBool "n and twice" (all (`elem` names (offsetIn bookEmet "(twice n)" 7)) ["n", "twice", "taxIncluded", "List"])
          assertBool "List.length" ("length" `elem` names (offsetIn bookEmet "List.length" 5))
          names (offsetIn bookEmet "<file" 1) @?= ["file", "setting"],
      testCase "completion in a .gm after a namespace of a .emet" $
        withFunctions $ \_ ws -> do
          let text = chapter <> "\n[book."
          ws' <- updateFile ws "a.gm" text
          map cmpLabel (completions ws' "a.gm" (BS.length (TE.encodeUtf8 text))) @?= ["tax-included"]
          let block = chapter <> "\n@book."
          ws'' <- updateFile ws "a.gm" block
          map cmpLabel (completions ws'' "a.gm" (BS.length (TE.encodeUtf8 block))) @?= ["rule"]
          let expr = chapter <> "\n[= book."
          ws3 <- updateFile ws "a.gm" expr
          map cmpLabel (completions ws3 "a.gm" (BS.length (TE.encodeUtf8 expr))) @?= ["total"],
      testCase "definition: from a command of .gm to the .emet, and in a .emet to an import" $
        withFunctions $ \_ ws -> do
          map locPath (definition ws "a.gm" (offsetIn chapter "book.tax-included" 6)) @?= ["fn/book.emet"]
          map locStart (definition ws "a.gm" (offsetIn chapter "book.tax-included" 6)) @?= [offsetIn bookEmet "taxIncluded ::" 0]
          map locPath (definition ws "a.gm" (offsetIn chapter "book.total" 6)) @?= ["fn/book.emet"]
          map locPath (definition ws "fn/book.emet" (offsetIn bookEmet "twice n" 1)) @?= ["fn/lib.emet"],
      testCase "references: the calls in .gm of a function of a .emet" $
        withFunctions $ \_ ws -> do
          map locPath (references ws "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 1)) @?= ["a.gm"]
          map locPath (references ws "a.gm" (offsetIn chapter "book.rule" 2)) @?= ["a.gm"],
      testCase "hover: the signature with its requirements in .gm, and the type in a .emet" $
        withFunctions $ \_ ws -> do
          hover ws "a.gm" (offsetIn chapter "book.total" 3) @?= Just "pub fn total :: List Nat -> <file \"w.tsv\"> Nat"
          hover ws "fn/book.emet" (offsetIn bookEmet "List.length" 6) @?= Just "length :: List a -> Nat"
          hover ws "fn/book.emet" (offsetIn bookEmet "twice n)" 1) @?= Just "twice :: Nat -> Nat",
      testCase "an edit of a .emet evaluates the .gm again, and its diagnostics are published" $
        withFunctions $ \_ ws -> do
          ws' <- updateFile ws "fn/book.emet" (T.replace "pub block rule" "pub block line" (T.replace "\nrule =" "\nline =" bookEmet))
          codesOf ws' "a.gm" @?= ["G02009"]
          ws'' <- updateFile ws "fn/book.emet" (bookEmet <> "\nbroken :: Nat\nbroken = \"x\"\n")
          -- each call in a.gm of the .emet that could not be loaded is G02279 (root ADR 0461)
          codesOf ws'' "a.gm" @?= ["G02279", "G02279", "G02279"]
          assertBool "an error in the .emet" (not (null (codesOf ws'' "fn/book.emet"))),
      testCase "formatting of a .emet" $
        withFunctions $ \_ ws -> do
          ws' <- updateFile ws "fn/lib.emet" (libEmet <> "\n\n\n")
          formatting ws' "fn/lib.emet" @?= Just libEmet,
      publicConstructorTests,
      renameTests,
      listedTests,
      overrideTests,
      testCase "hover: the type of a local name in a .emet (docs/adr/0170)" $
        withFunctions $ \_ ws -> do
          hover ws "fn/book.emet" (offsetIn bookEmet "twice n" 6) @?= Just "n :: Nat"
          hover ws "fn/book.emet" (offsetIn bookEmet "xs +" 0) @?= Just "xs :: List Nat"
          ws' <- updateFile ws "fn/book.emet" (bookEmet <> "\nbroken :: Nat\nbroken = \"x\"\n")
          hover ws' "fn/book.emet" (offsetIn bookEmet "xs +" 0) @?= Nothing,
      testCase "hover: falls back to local .emet syntax signatures when project evaluation fails" $
        withFunctions $ \_ ws -> do
          ws' <- updateFile ws "a.gm" "[nope: x]\n"
          hover ws' "fn/book.emet" (offsetIn bookEmet "twice n" 0) @?= Just "twice :: Nat -> Nat",
      tokenTests,
      typeDefinitionTests,
      sessionTests,
      prepareRenameTests,
      quickFixTests
    ]

publicConstructorTests :: TestTree
publicConstructorTests =
  testGroup
    "public Emet constructors in a manuscript (root ADR 0583)"
    [ testCase "definition follows the exact Emet module and distinguishes a function with the same alias" $
        withConstructors $ \ws -> do
          codesOf ws "a.gm" @?= []
          let target path = declarationName path "Shared String" adtSource
              at needle start = definition ws "a.gm" (offsetIn constructorChapter needle start)
          at "one.Shared(\"binding\")" 4 @?= [target "one.emet"]
          at "one.Shared(\"binding\")" 12 @?= []
          at "one.Shared(\"one\")" 4 @?= [target "one.emet"]
          at "two.Shared(" 4 @?= [target "two.emet"]
          at "Shared as build" 1 @?= [target "two.emet"]
          at "build(" 1 @?= [target "two.emet"]
          at "[= Shared(" 4 @?= [declarationName "function.emet" "same ::" ordinarySource],
      testCase "completion is specific to the import and hides private or polymorphic constructors" $
        withConstructors $ \ws -> do
          let names needle n = sortOn id (map cmpLabel (completions ws "a.gm" (offsetIn constructorChapter needle n)))
          names "one.Shared(\"one\")" 4 @?= ["Shared", "read"]
          names "two.Shared(" 4 @?= ["Shared", "TwoOnly", "read"]
          names "{ Shared as build" 2 @?= ["Shared", "TwoOnly", "present", "read"]
          assertBool "the listed constructor is available by its alias" ("build" `elem` names "two.read(build(" 9)
          let incomplete = constructorChapter <> "\n[= two."
          edited <- updateFile ws "a.gm" incomplete
          let offered = completions edited "a.gm" (BS.length (TE.encodeUtf8 incomplete))
          sortOn id (map cmpLabel offered) @?= ["Shared", "TwoOnly", "read"],
      testCase "root ADR 0583 A2: constructor completion follows a command's expected ADT" $
        withConstructors $ \ws -> do
          let command = "\n[two.present [= two.Poly(7)]: caption]\n"
              complete = constructorChapter <> command
              incomplete = constructorChapter <> "\n[two.present [= two."
              polyAt = offsetIn complete "two.Poly" 5
          edited <- updateFile ws "a.gm" complete
          map locPath (definition edited "a.gm" polyAt) @?= ["two.emet"]
          partial <- updateFile edited "a.gm" incomplete
          map cmpLabel (completions partial "a.gm" (BS.length (TE.encodeUtf8 incomplete))) @?= ["Poly"],
      testCase "root ADR 0613: constructor completion follows the expected ADT of a keyword argument of a pub fn" $
        withConstructors $ \ws -> do
          let imports = "@import kw.emet * as kw\n\n"
              complete = imports <> "[= kw.pick(1, w=kw.Shared(\"a\"))]\n"
              incomplete = imports <> "[= kw.pick(1, w=kw."
              nested = imports <> "[kw.wrap [= kw.pick(1, w=kw."
          edited <- updateFile ws "a.gm" complete
          map cmpLabel (completions edited "a.gm" (offsetIn complete "kw.Shared" 5)) @?= ["Shared"]
          partial <- updateFile edited "a.gm" incomplete
          map cmpLabel (completions partial "a.gm" (BS.length (TE.encodeUtf8 incomplete))) @?= ["Shared"]
          inCommand <- updateFile edited "a.gm" nested
          map cmpLabel (completions inCommand "a.gm" (BS.length (TE.encodeUtf8 nested))) @?= ["Shared"]
    ]
  where
    declarationName path needle source =
      Location path (offsetIn source needle 0) (offsetIn source needle (T.length (T.takeWhile (/= ' ') needle)))
    withConstructors act = withSystemTempDirectory "golem-lsp-constructors" $ \tmp0 -> do
      tmp <- canonicalizePath tmp0
      let files =
            [ ("manifest.toml", manifestToml testManifest {tmChapters = ["a.gm"]}),
              ("a.gm", constructorChapter),
              ("one.emet", adtSource),
              ("two.emet", adtSource <> "pub data Extra = TwoOnly\n"),
              ("function.emet", ordinarySource),
              ("kw.emet", keywordSource)
            ]
      forM_ files $ \(path, source) -> BS.writeFile (tmp </> path) (TE.encodeUtf8 source)
      openWorkspace tmp >>= act
    adtSource =
      T.unlines
        [ "import Golem.Inline",
          "pub data Wrapper = Shared String",
          "pub data Generic a = Poly a",
          "data Hidden = Secret",
          "pub fn read :: Wrapper -> String",
          "read _ = \"read\"",
          "pub inline present :: Generic Nat -> Inlines -> Inlines",
          "present _ body = body"
        ]
    keywordSource =
      T.unlines
        [ "import Golem.Inline",
          "pub data Wrapper = Shared String",
          "pub data Other = Elsewhere",
          "pub fn pick :: Nat -> (w :: Wrapper = Shared \"x\") -> String",
          "pick _ _ = \"p\"",
          "pub inline wrap :: Inlines -> Inlines",
          "wrap body = body"
        ]
    ordinarySource = "pub fn same :: String -> String\nsame value = value\n"
    constructorChapter =
      T.unlines
        [ "@import one.emet * as one",
          "@import two.emet * as two",
          "@import two.emet { Shared as build }",
          "@import function.emet { same as Shared }",
          "",
          "@set chosen = one.Shared(\"binding\")",
          "",
          "[= one.read(chosen)]",
          "[= one.read(one.Shared(\"one\"))]",
          "[= two.read(two.Shared(\"two\"))]",
          "[= Shared(\"function\")]",
          "[= two.read(build(\"listed\"))]"
        ]

-- | The texts of the files after the edits of a renaming.
applyAll :: [(Location, Text)] -> [(FilePath, Text)] -> [(FilePath, Text)]
applyAll edits files = [(p, apply t [(locStart l, locEnd l, n) | (l, n) <- edits, locPath l == p]) | (p, t) <- files]
  where
    apply t es =
      let bytes = TE.encodeUtf8 t
          go from = \case
            [] -> [BS.drop from bytes]
            (s, e, n) : rest -> BS.take (s - from) (BS.drop from bytes) : TE.encodeUtf8 n : go e rest
       in TE.decodeUtf8 (BS.concat (go 0 (sortOn (\(s, _, _) -> s) es)))

renameTests :: TestTree
renameTests =
  testGroup
    "renaming a name of a .emet (docs/adr/0170)"
    [ testCase "root ADR 0552 I1, A1: the Emet namespace declaration, expression and both command forms" $
        withFunctions $ \_ ws -> do
          let expected = T.replace "@book." "@numbers." $ T.replace "[book." "[numbers." $ T.replace "[= book." "[= numbers." (T.replace " * as book" " * as numbers" chapter)
          forM_ ["as book", "book.tax-included", "book.rule", "book.total"] $ \needle -> do
            let off = offsetIn chapter needle (if needle == "as book" then 4 else 1)
            edits <- either (assertFailure . show) pure (renameAt ws Nothing Nothing "a.gm" off "numbers")
            applyAll edits [("a.gm", chapter)] @?= [("a.gm", expected)]
            map (locPath . fst) edits @?= replicate 4 "a.gm",
      testCase "root ADR 0552 I2: a reserved or invalid Emet namespace cannot be written" $
        withFunctions $ \_ ws ->
          forM_ ["doc", "numbers.total", "Numbers", "bad name"] $ \name ->
            renameAt ws Nothing Nothing "a.gm" (offsetIn chapter "as book" 4) name
              @?= Left (InvalidNamespace name),
      testCase "a pub fn: its declaration and the calls of the expressions of .gm" $
        withFunctions $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "total ::" 0) "amount")
          let rewritten = applyAll edits [("a.gm", chapter), ("fn/book.emet", bookEmet), ("manifest.toml", manifestText)]
          lookup "a.gm" rewritten @?= Just (T.replace "book.total(" "book.amount(" chapter)
          lookup "fn/book.emet" rewritten @?= Just (T.replace "total" "amount" bookEmet)
          lookup "manifest.toml" rewritten @?= Just manifestText,
      testCase "a pub inline with a string name: .gm keeps its name" $
        withFunctions $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 0) "withTax")
          map (locPath . fst) edits @?= ["fn/book.emet", "fn/book.emet"],
      testCase "a pub block without a string name: the commands of .gm" $
        withFunctions $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "rule ::" 0) "line")
          lookup "a.gm" (applyAll edits [("a.gm", chapter)]) @?= Just (T.replace "@book.rule" "@book.line" chapter),
      testCase "a pub filter without a string name: the filter of [[filters]]" $
        withFunctions $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "tidy ::" 0) "clean")
          lookup "manifest.toml" (applyAll edits [("manifest.toml", manifestText)]) @?= Just (T.replace "filter = \"tidy\"" "filter = \"clean\"" manifestText),
      testCase "a pub book without a string name: the filter of [[book-filters]]" $
        withFunctions $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "pages ::" 0) "leaves")
          lookup "manifest.toml" (applyAll edits [("manifest.toml", manifestText)]) @?= Just (T.replace "filter = \"pages\"" "filter = \"leaves\"" manifestText),
      testCase "a function imported: the file that declares it and the file that imports it" $
        withFunctions $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "twice n" 0) "double")
          applyAll edits [("fn/book.emet", bookEmet), ("fn/lib.emet", libEmet)] @?= [("fn/book.emet", T.replace "twice" "double" bookEmet), ("fn/lib.emet", T.replace "twice" "double" libEmet)],
      testCase "a name not of the rules of .gm for a command, a reserved word: an error" $
        withFunctions $ \_ ws -> do
          either renameMessage (const "") (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "rule ::" 0) "ruleTwo") @?= ".gm のコマンドの名前は、英小文字で始まり、英小文字と数字だけで書きます: ruleTwo"
          either renameMessage (const "") (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "xs =" 0) "case") @?= "予約語です: case",
      testCase "a file that does not check: the names of the program last checked" $
        withFunctions $ \_ ws -> do
          let broken = bookEmet <> "\nbroken :: Nat\nbroken = \"x\"\n"
          ws' <- updateFile ws "fn/book.emet" broken
          edits <- either (assertFailure . show) pure (renameAt ws' (Just manifestText) Nothing "fn/book.emet" (offsetIn broken "total ::" 0) "amount")
          lookup "a.gm" (applyAll edits [("a.gm", chapter)]) @?= Just (T.replace "book.total(" "book.amount(" chapter)
    ]

-- | fn/over.emet: a block command toc and an inline command strong, names of built-in commands (root ADR 0453).
overEmet :: Text
overEmet = "import Golem.Inline\nimport Golem.Block\npub block toc :: Blocks\ntoc = Block.paragraph (Inline.text \"T\")\n\npub inline strong :: Inlines -> Inlines\nstrong xs = xs\n"

{- | fn/all.emet: a block note, an inline ref-number, a block style and an
inline style, names of built-in commands overridable since root ADR 0471.
-}
allEmet :: Text
allEmet =
  "import Golem.Inline\nimport Golem.Block\npub block note :: Blocks -> Blocks\nnote bs = bs\n\npub inline \"ref-number\" refNumber :: String -> Inlines\nrefNumber _ = Inline.text \"R\"\n\npub block style :: String -> Blocks -> Blocks\nstyle _ bs = bs\n\npub inline \"style\" charStyle :: String -> Inlines -> Inlines\ncharStyle _ xs = xs\n"

-- | The chapter that overrides @toc and [strong] by the names it lists.
overChapter :: Text
overChapter = "@import fn/over.emet { toc, strong }\n\n@toc\n\n[strong: a]\n"

-- | The names listed by @import over built-in commands (root ADR 0453): definition and completion.
overrideTests :: TestTree
overrideTests =
  testGroup
    "the names listed by @import over built-in commands (root ADR 0453)"
    [ testCase "root ADR 0453 I1: the chapter that overrides built-in commands has no diagnostics" $
        withFunctionsOf overChapter $
          \_ ws -> codesOf ws "a.gm" @?= [],
      testCase "root ADR 0453 I1: definition from an overridden name goes to the listed function" $
        withFunctionsOf overChapter $ \_ ws -> do
          map (\l -> (locPath l, locStart l)) (definition ws "a.gm" (offsetIn overChapter "@toc" 2)) @?= [("fn/over.emet", offsetIn overEmet "toc ::" 0)]
          map (\l -> (locPath l, locStart l)) (definition ws "a.gm" (offsetIn overChapter "[strong" 2)) @?= [("fn/over.emet", offsetIn overEmet "strong ::" 0)],
      testCase "root ADR 0453 I1: completion gives an overridden name once" $
        withFunctionsOf overChapter $ \_ ws -> do
          let at text = do
                ws' <- updateFile ws "a.gm" text
                pure (map cmpLabel (completions ws' "a.gm" (BS.length (TE.encodeUtf8 text))))
          block <- at (overChapter <> "\n@")
          length (filter (== "toc") block) @?= 1
          inline <- at (overChapter <> "\n[")
          length (filter (== "strong") inline) @?= 1,
      testCase "root ADR 0471 I2: renaming a label leaves the argument of [ref-number] after { ref-number }" $ do
        let text = "@label sec\n# 見出し\n\n[ref-number sec]\n\n@import fn/all.emet { ref-number }\n\n[ref-number sec]\n"
        withFunctionsOf text $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws Nothing Nothing "a.gm" (offsetIn text "sec" 0) "part")
          lookup "a.gm" (applyAll edits [("a.gm", text)]) @?= Just "@label part\n# 見出し\n\n[ref-number part]\n\n@import fn/all.emet { ref-number }\n\n[ref-number sec]\n",
      testCase "root ADR 0471 I2, I3: definition from @note goes to the function after { note }, and to nothing before it" $ do
        let text = "@note\n本文\n\n@import fn/all.emet { note }\n\n@note\n本文\n"
        withFunctionsOf text $ \_ ws -> do
          map (\l -> (locPath l, locStart l)) (definition ws "a.gm" (offsetIn text "@import" 0 + offsetIn (snd (T.breakOn "@import" text)) "@note" 2)) @?= [("fn/all.emet", offsetIn allEmet "note ::" 0)]
          definition ws "a.gm" 2 @?= [],
      testCase "root ADR 0471: style names are completed after the built-in @style and [style] alone" $ do
        let chapterAfter = "@import fn/all.emet { style }\n\n本文\n"
            at base text = withFunctionsOf base $ \_ ws -> do
              ws' <- updateFile ws "a.gm" text
              pure (map cmpKind (completions ws' "a.gm" (BS.length (TE.encodeUtf8 text))))
        builtinPara <- at "本文\n" "本文\n\n@style "
        overriddenPara <- at chapterAfter (chapterAfter <> "\n@style ")
        assertBool "paragraph styles after the built-in @style" (CkParaStyle `elem` builtinPara)
        filter (== CkParaStyle) overriddenPara @?= []
        overriddenChar <- at chapterAfter (chapterAfter <> "\n[style ")
        filter (== CkCharStyle) overriddenChar @?= []
    ]

-- | The names listed by @import (root ADR 0451): completion, definition, references and renaming.
listedTests :: TestTree
listedTests =
  testGroup
    "the names listed by @import (root ADR 0451)"
    [ testCase "root ADR 0451 I2: the project of listed names has no diagnostics" $
        withFunctionsOf listedChapter $
          \_ ws -> codesOf ws "a.gm" @?= [],
      testCase "root ADR 0451 I2: completion in the list: the names the file gives" $
        withFunctionsOf listedChapter $ \_ ws -> do
          let at text = do
                ws' <- updateFile ws "a.gm" text
                pure (sortOn id (map cmpLabel (completions ws' "a.gm" (BS.length (TE.encodeUtf8 text)))))
          at (listedChapter <> "\n@import fn/book.emet { ") >>= (@?= ["rule", "tax-included", "total"])
          at (listedChapter <> "\n@import fn/book.emet { rule, t") >>= (@?= ["rule", "tax-included", "total"])
          at (listedChapter <> "\n@import v.gm {") >>= (@?= ["price"]),
      testCase "root ADR 0451 I2: completion of the listed names without a namespace" $
        withFunctionsOf listedChapter $ \_ ws -> do
          let at text = do
                ws' <- updateFile ws "a.gm" text
                pure (map cmpLabel (completions ws' "a.gm" (BS.length (TE.encodeUtf8 text))))
          inline <- at (listedChapter <> "\n[")
          assertBool "tax-included after [" ("tax-included" `elem` inline && "rule" `notElem` inline)
          block <- at (listedChapter <> "\n@")
          assertBool "rule after @" ("rule" `elem` block && "tax-included" `notElem` block)
          expr <- at (listedChapter <> "\n[= ")
          assertBool "total and price in an expression" ("total" `elem` expr && "price" `elem` expr),
      testCase "root ADR 0451 I2: definition from a listed name and its uses" $
        withFunctionsOf listedChapter $ \_ ws -> do
          map locStart (definition ws "a.gm" (offsetIn listedChapter "tax-included 1000" 2)) @?= [offsetIn bookEmet "taxIncluded ::" 0]
          map locPath (definition ws "a.gm" (offsetIn listedChapter "rule, total" 1)) @?= ["fn/book.emet"]
          map locPath (definition ws "a.gm" (offsetIn listedChapter "@rule" 2)) @?= ["fn/book.emet"]
          map locStart (definition ws "a.gm" (offsetIn listedChapter "total([1])" 1)) @?= [offsetIn bookEmet "total ::" 0]
          map locPath (definition ws "a.gm" (offsetIn listedChapter "price]" 1)) @?= ["v.gm"],
      testCase "root ADR 0451 I2: references of a function: its name in the list and its calls" $
        withFunctionsOf listedChapter $ \_ ws ->
          map locStart (references ws "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 1)) @?= [offsetIn listedChapter "tax-included" 0, offsetIn listedChapter "tax-included 1000" 0],
      testCase "root ADR 0451 I2: renaming a pub fn rewrites the list and the calls" $
        withFunctionsOf listedChapter $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "total ::" 0) "amount")
          lookup "a.gm" (applyAll edits [("a.gm", listedChapter)]) @?= Just (T.replace "total" "amount" listedChapter),
      testCase "root ADR 0451 I2: renaming a pub block without a string name rewrites the list and @name" $
        withFunctionsOf listedChapter $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "rule ::" 0) "line")
          lookup "a.gm" (applyAll edits [("a.gm", listedChapter)]) @?= Just (T.replace "rule" "line" listedChapter),
      testCase "root ADR 0451 I2: renaming a pub inline with a string name keeps .gm" $
        withFunctionsOf listedChapter $ \_ ws -> do
          edits <- either (assertFailure . show) pure (renameAt ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 0) "withTax")
          map (locPath . fst) edits @?= ["fn/book.emet", "fn/book.emet"]
    ]

tokenTests :: TestTree
tokenTests =
  testGroup
    "semantic tokens of a .emet (docs/adr/0170)"
    [ testCase "columns after Japanese text in the negotiated unit" $ do
        let src = "f :: String\nf = \"あ😀\" ++ g\n"
            toks enc = [(l, c, n, t) | L.SemanticTokenAbsolute l c n t _ <- emetSemanticTokens enc src, l == 1]
        toks Utf8 @?= [(1, 0, 1, L.SemanticTokenTypes_Function), (1, 2, 1, L.SemanticTokenTypes_Operator), (1, 4, 9, L.SemanticTokenTypes_String), (1, 14, 2, L.SemanticTokenTypes_Operator), (1, 17, 1, L.SemanticTokenTypes_Variable)]
        toks Utf16 @?= [(1, 0, 1, L.SemanticTokenTypes_Function), (1, 2, 1, L.SemanticTokenTypes_Operator), (1, 4, 5, L.SemanticTokenTypes_String), (1, 10, 2, L.SemanticTokenTypes_Operator), (1, 13, 1, L.SemanticTokenTypes_Variable)],
      testCase "the names of declarations have the modifier declaration" $ do
        [m | L.SemanticTokenAbsolute 0 0 _ _ m <- emetSemanticTokens Utf8 "f :: Nat\nf = 1\n"] @?= [[L.SemanticTokenModifiers_Declaration]],
      testProperty "tokens are in document order, do not overlap, and encode with the default legend" . property $ do
        src <- forAll (Gen.choice [genText, genEmet])
        let ts = [(l, c, n, t, m) | L.SemanticTokenAbsolute l c n t m <- emetSemanticTokens Utf16 src]
            ordered = and (zipWith before ts (drop 1 ts))
            before (l1, c1, n1, _, _) (l2, c2, _, _, _) = l1 < l2 || (l1 == l2 && c1 + n1 <= c2)
        (ordered, all (\(_, _, n, _, _) -> n > 0) ts) === (True, True)
        isRight (L.makeSemanticTokens L.defaultSemanticTokensLegend [L.SemanticTokenAbsolute l c n t m | (l, c, n, t, m) <- ts]) === True
    ]
  where
    genEmet = T.unlines <$> Gen.list (Range.linear 0 20) (Gen.element (T.lines bookEmet <> T.lines libEmet <> ["  where {", "    g y = case y of {", "      Just z -> z -- コメント😀", "    }", "  }", "data T a = A | B { b :: Nat }", "f x = (x", "\"閉じない"]))

typeDefinitionTests :: TestTree
typeDefinitionTests =
  testGroup
    "type definitions"
    [ testCase "root ADR 0554 I1, I2, A1: Emet and the manuscript find the same written aliases in order" $
        withTypes $ \_ ws -> do
          let at path body target = typeDefinition ws path (offsetIn body target 1)
              aliases = map costDecl [("Price", "pub type Price"), ("Count", "pub type Count")]
              costDecl (name, declaration) = Location "fn/cost.emet" start (start + T.length name)
                where
                  start = offsetIn costTypes declaration 9
          at "fn/prices.emet" priceFunctions "total ::" @?= aliases
          at "fn/prices.emet" priceFunctions "total 1 2" @?= aliases
          at "a.gm" typeChapter "book.total" @?= aliases
          at "fn/prices.emet" priceFunctions "Price ->" @?= take 1 aliases
          at "a.gm" typeChapter "other.total" @?= [Location "fn/other.emet" 5 10]
          at "fn/prices.emet" priceFunctions "plain ::" @?= [],
      testCase "root ADR 0554 I1: constructor field types and checked local values" $
        withTypes $ \_ ws -> do
          let at needle offset = typeDefinition ws "fn/prices.emet" (offsetIn priceFunctions needle offset)
              box = offsetIn priceFunctions "data Box" 5
              price = offsetIn costTypes "pub type Price" 9
          at "Pack Price" 1 @?= [Location "fn/cost.emet" price (price + 5), Location "fn/prices.emet" box (box + 3)]
          at "total n c" 6 @?= [Location "fn/cost.emet" price (price + 5)]
          at "readBox item" 9 @?= [Location "fn/prices.emet" box (box + 3)],
      testCase "root ADR 0554 I3: a broken edit cannot reuse the previous name's type" $
        withTypes $ \_ ws -> do
          let broken = T.replace "pub fn total" "pub fn bogus" priceFunctions
          updated <- updateFile ws "fn/prices.emet" broken
          typeDefinition updated "fn/prices.emet" (offsetIn broken "bogus" 1) @?= [],
      testCase "root ADR 0554 A1: the server handles typeDefinition on manuscript calls" $
        withTypes $ \dir _ -> do
          (serverIn, clientOut) <- createPipe
          (clientIn, serverOut) <- createPipe
          void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) serverIn serverOut)))
          (initialized, reply) <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir $ do
            initialized <- LT.initializeResponse
            doc <- LT.openDoc "a.gm" "golem"
            reply <- LT.request M.SMethod_TextDocumentTypeDefinition (L.TypeDefinitionParams doc (L.Position 3 9) Nothing Nothing)
            pure (initialized, reply)
          hClose clientOut
          case initialized of
            M.TResponseMessage _ _ (Right (L.InitializeResult L.ServerCapabilities {L._typeDefinitionProvider = Just (L.InR _)} _)) -> pure ()
            _ -> assertFailure (show initialized)
          case reply of
            M.TResponseMessage _ _ (Right (L.InL (L.Definition (L.InR locations)))) ->
              locations @?= [L.Location (L.filePathToUri (dir </> "fn/cost.emet")) (L.Range (L.Position line 9) (L.Position line 14)) | line <- [0, 1]]
            _ -> assertFailure (show reply)
    ]

costTypes, priceFunctions, typeChapter :: Text
costTypes = "pub type Price = Nat\npub type Count = Nat\n"
priceFunctions =
  T.unlines
    [ "import \"fn/cost.emet\"",
      "data Box = Pack Price",
      "pub fn total :: Price -> Count -> Price",
      "total n c = n + c",
      "pub readTotal :: Price",
      "readTotal = total 1 2",
      "pub plain :: Nat -> Nat",
      "plain n = n",
      "pub readBox :: Box -> Box",
      "readBox item = item"
    ]
typeChapter = "@import fn/prices.emet * as book\n@import fn/other.emet * as other\n\n[= book.total(1, 2)] [= other.total(3)]\n"

withTypes :: (FilePath -> Workspace -> IO a) -> IO a
withTypes act = withSystemTempDirectory "golem-type-definition" $ \tmp -> do
  dir <- canonicalizePath tmp
  createDirectoryIfMissing True (dir </> "fn")
  forM_
    [ ("manifest.toml", manifestToml testManifest {tmChapters = ["a.gm"]}),
      ("a.gm", typeChapter),
      ("fn/cost.emet", costTypes),
      ("fn/prices.emet", priceFunctions),
      ("fn/other.emet", "type Price = Nat\npub fn total :: Price -> Price\ntotal n = n\n")
    ]
    $ \(p, txt) -> BS.writeFile (dir </> p) (TE.encodeUtf8 txt)
  ws <- openWorkspace dir
  codesOf ws "a.gm" @?= []
  codesOf ws "fn/prices.emet" @?= []
  act dir ws

-- | A client session against the server over pipes, in the project of the functions.
sessionTests :: TestTree
sessionTests =
  testCase "a session: semantic tokens, symbols, hover and renaming of a .emet" $
    withFunctions $ \dir _ -> do
      (serverIn, clientOut) <- createPipe
      (clientIn, serverOut) <- createPipe
      void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) serverIn serverOut)))
      (tokens, names, hovered, renamedFiles, details) <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir $ do
        doc <- LT.openDoc "fn/book.emet" "emet"
        rsp <- LT.request M.SMethod_TextDocumentSemanticTokensFull (L.SemanticTokensParams Nothing Nothing doc)
        let tokens = case rsp of
              M.TResponseMessage _ _ (Right (L.InL (L.SemanticTokens _ ds))) -> length ds `div` 5
              _ -> 0
        syms <- LT.getDocumentSymbols doc
        let names = case syms of
              Right ds -> [n | L.DocumentSymbol n _ _ _ _ _ _ _ <- ds]
              Left _ -> []
        h <- LT.getHover doc (L.Position 6 12)
        let hovered = case h of
              Just (L.Hover (L.InL (L.MarkupContent _ t)) _) -> Just t
              _ -> Nothing
        edit <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing doc (L.Position 11 7) "amount")
        let renamedFiles = case edit of
              M.TResponseMessage _ _ (Right (L.InL (L.WorkspaceEdit (Just changes) _ _))) -> [drop (length dir + 1) p | u <- Map.keys changes, Just p <- [L.uriToFilePath u]]
              _ -> []
        gm <- LT.openDoc "a.gm" "golem"
        items <- LT.getCompletions gm (L.Position 6 8)
        let details = [(n, d) | L.CompletionItem n _ _ _ _ d _ _ _ _ _ _ _ _ _ _ _ _ _ <- items]
        liftIO (pure ())
        pure (tokens, names, hovered, sortOn id renamedFiles, details)
      hClose clientOut
      assertBool "tokens" (tokens > 10)
      names @?= ["Golem.Inline", "Golem.Block", "Golem.File", "fn/lib.emet", "taxIncluded", "rule", "total", "tidy", "pages"]
      details @?= [("total", Just (L.InL "pub fn total :: List Nat -> <file \"w.tsv\"> Nat"))]
      hovered @?= Just "n :: Nat"
      renamedFiles @?= ["a.gm", "fn/book.emet"]

prepareRenameTests :: TestTree
prepareRenameTests =
  testGroup
    "root ADR 0553"
    [ testCase "I1, I2, I3, A1: UTF-16 ranges, unresolved names, collisions and unsaved changes" $
        withFunctionsOf manuscript $ \dir _ ->
          inSession dir LT.fullLatestClientCaps $ do
            provider <- prepareProvider
            gm <- LT.openDoc "a.gm" "golem"
            vars <- LT.openDoc "v.gm" "golem"
            emet <- LT.openDoc "fn/book.emet" "emet"
            targets <-
              traverse
                (uncurry prepare)
                [ (gm, L.Position 0 19),
                  (gm, L.Position 3 6),
                  (gm, L.Position 3 11),
                  (vars, L.Position 0 6),
                  (gm, L.Position 3 4),
                  (gm, L.Position 3 32),
                  (emet, L.Position 6 51),
                  (emet, L.Position 6 4),
                  (emet, L.Position 12 18)
                ]
            collision <- rename gm (L.Position 0 19) "other"
            LT.changeDoc gm [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "# 章\n"))]
            changed <- rename gm (L.Position 0 19) "costs"
            liftIO $ do
              provider @?= Just True
              targets
                @?= [ prepared 0 18 20 "ns",
                      prepared 3 5 7 "ns",
                      prepared 3 8 13 "price",
                      prepared 0 5 10 "price",
                      pure (L.InR L.Null),
                      pure (L.InR L.Null),
                      prepared 6 51 52 "n",
                      prepared 6 0 11 "taxIncluded",
                      pure (L.InR L.Null)
                    ]
              assertBool "the other namespace remains occupied" (either (const True) (const False) collision)
              assertBool "the removed namespace no longer resolves" (either (const True) (const False) changed),
      testCase "a client without prepareSupport keeps regular rename" $
        withFunctionsOf manuscript $ \dir _ ->
          inSession dir (L.ClientCapabilities Nothing Nothing Nothing Nothing Nothing Nothing) $ do
            provider <- prepareProvider
            gm <- LT.openDoc "a.gm" "golem"
            renamed <- rename gm (L.Position 0 19) "costs"
            liftIO $ do
              provider @?= Just False
              case renamed of
                Right (L.InL (L.WorkspaceEdit (Just changes) _ _)) -> sum (map length (Map.elems changes)) @?= 2
                _ -> assertFailure (show renamed)
    ]
  where
    manuscript = "@import v.gm * as ns\n@import v.gm * as other\n\n😀[= ns.price + other.price + missing]\n"
    inSession :: FilePath -> L.ClientCapabilities -> LT.Session () -> IO ()
    inSession dir caps act = do
      (serverIn, clientOut) <- createPipe
      (clientIn, serverOut) <- createPipe
      void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) serverIn serverOut)))
      LT.runSessionWithHandles clientOut clientIn LT.defaultConfig caps dir act
      hClose clientOut
    prepareProvider = do
      M.TResponseMessage _ _ result <- LT.initializeResponse
      pure $ case result of
        Right (L.InitializeResult L.ServerCapabilities {L._renameProvider = Just (L.InR (L.RenameOptions _ supported))} _) -> supported
        _ -> Nothing
    prepare doc pos = do
      M.TResponseMessage _ _ result <- LT.request M.SMethod_TextDocumentPrepareRename (L.PrepareRenameParams doc pos Nothing)
      pure result
    rename doc pos name = do
      M.TResponseMessage _ _ result <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing doc pos name)
      pure result
    prepared line start end name = Right (L.InL (L.PrepareRenameResult (L.InR (L.InL (L.PrepareRenamePlaceholder (L.Range (L.Position line start) (L.Position line end)) name)))))

quickFixTests :: TestTree
quickFixTests =
  testCase "root ADR 0555 I1, I2, I3: quick fixes use the current checked binding, range, kind and document version" $
    withFunctions $ \dir _ -> do
      (serverIn, clientOut) <- createPipe
      (clientIn, serverOut) <- createPipe
      void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) serverIn serverOut)))
      let uri = L.filePathToUri (dir </> "fn/lib.emet")
          doc = L.TextDocumentIdentifier uri
          unused = "pub twice :: Nat -> Nat -> Nat\ntwice n x = n * 2\n"
          collision = "pub twice :: Nat -> Nat -> Nat\ntwice _x x = _x * 2\n"
          capture = "pub twice :: Nat -> Nat -> Nat\ntwice n x = n * _x\n\n_x :: Nat\n_x = 2\n"
          unusedRange = L.Range (L.Position 1 8) (L.Position 1 9)
          caret = L.Range (L.Position 1 8) (L.Position 1 8)
          outside = L.Range (L.Position 1 6) (L.Position 1 7)
          diag = L.Diagnostic unusedRange (Just L.DiagnosticSeverity_Error) (Just (L.InR "E07102")) Nothing (Just "golem") "unused binding" Nothing Nothing Nothing
          edit = L.WorkspaceEdit Nothing (Just [L.InL (L.TextDocumentEdit (L.OptionalVersionedTextDocumentIdentifier uri (L.InL 41)) [L.InL (L.TextEdit unusedRange "_x")])]) Nothing
          fix ds = [(L.CodeActionKind_QuickFix, ds, edit)]
      outcomes <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir $ do
        LT.sendNotification M.SMethod_TextDocumentDidOpen (L.DidOpenTextDocumentParams (L.TextDocumentItem uri "emet" 41 unused))
        let actions selection ds only = do
              M.TResponseMessage _ _ response <- LT.request M.SMethod_TextDocumentCodeAction (L.CodeActionParams Nothing Nothing doc selection (L.CodeActionContext ds only Nothing))
              pure $ case response of
                Right (L.InL xs) -> [(kind, diagnostics, e) | L.InR (L.CodeAction _ (Just kind) diagnostics _ _ (Just e) _ _) <- xs]
                _ -> []
            change version source =
              LT.sendNotification M.SMethod_TextDocumentDidChange (L.DidChangeTextDocumentParams (L.VersionedTextDocumentIdentifier uri version) [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument source))])
        selected <- actions caret [] Nothing
        diagnosed <- actions unusedRange [diag] (Just [L.CodeActionKind_QuickFix])
        wrongKind <- actions caret [] (Just [L.CodeActionKind_Refactor])
        outOfRange <- actions outside [diag] Nothing
        change 42 (T.replace "n * 2" "n * x" unused)
        stale <- actions caret [diag] Nothing
        change 43 collision
        overlaps <- actions (L.Range (L.Position 1 9) (L.Position 1 9)) [] Nothing
        change 44 capture
        captured <- actions caret [] Nothing
        change 45 (T.replace "n * 2" "n *" unused)
        malformed <- actions caret [diag] Nothing
        pure [selected, diagnosed, wrongKind, outOfRange, stale, overlaps, captured, malformed]
      hClose clientOut
      outcomes @?= [fix Nothing, fix (Just [diag]), [], [], [], [], [], []]
