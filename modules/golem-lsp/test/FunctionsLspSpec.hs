{-# LANGUAGE GADTs #-}

-- | The language server and the functions of .emet (docs/adr/0162, docs/adr/0170).
module FunctionsLspSpec (functionsLspTests) where

import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (liftIO)
import Data.ByteString qualified as BS
import Data.Either (isRight)
import Data.List (nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Lsp.Features
import Golem.Lsp.Server (runGolemLspWithHandles)
import Golem.Lsp.Workspace
import Golem.Syntax
import Golem.TestSupport.Gen (genText)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (codesOf, renameAt, renameAtIO)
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
    [ "import golem_host",
      "import \"lib.emet\"",
      "",
      "@inline(\"tax-included\")",
      "pub taxIncluded :: Nat -> Inlines",
      "taxIncluded n = inline::text (String.fromNat (twice n))",
      "",
      "@block",
      "pub rule :: Blocks",
      "rule = block::paragraph (inline::text \"――\")",
      "",
      "pub total :: List Nat -> <GolemFile> Int",
      "total xs = List.length xs + String.length (file::read \"w.tsv\")",
      "",
      "@filter",
      "pub tidy :: Blocks -> Blocks",
      "tidy bs = bs",
      "",
      "@book",
      "pub pages :: List Blocks -> List Blocks",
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

twoFilesChapter :: Text
twoFilesChapter = "@import fn/use.emet * as use\n@import fn/dep.emet * as dep\n\n@use.rule\n\n[= dep.base() + use.cost()]\n"

-- | A project whose two .emet are both used by the chapter, one importing the other, with their texts.
withTwoFiles :: (Workspace -> Text -> Text -> IO a) -> IO a
withTwoFiles act = withSystemTempDirectory "golem-lsp-two-files" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  let use = "import \"dep.emet\"\nimport \"third.emet\"\n\n@block\npub rule :: Blocks\nrule = block::paragraph (inline::text \"-\")\n\npub cost :: Nat\ncost = base\n\npub local :: Nat -> Nat\nlocal cost = cost + third\n"
      dep = "pub base :: Nat\nbase = 1\n\npub spare :: Nat\nspare = 2\n"
      files =
        [ ("manifest.toml", manifestToml testManifest {tmChapters = ["a.gm"]}),
          ("a.gm", twoFilesChapter),
          ("fn/use.emet", use),
          ("fn/dep.emet", dep),
          ("fn/third.emet", "pub third :: Nat\nthird = 3\n")
        ]
  forM_ files $ \(p, text) -> createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) (TE.encodeUtf8 text)
  ws <- openWorkspace tmp
  codesOf ws "fn/use.emet" @?= []
  codesOf ws "a.gm" @?= []
  act ws use dep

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
      testCase "root ADR 0810 I10: the places of a diagnostic on two index marks at one place have no order" $
        withFunctions $ \dir _ -> do
          let marks = "tidy bs = bs ++ block::paragraph [IndexMark [[Kenten Nothing [Text \"甲\"]]] [\"甲\"] IndexPoint, IndexMark [[Upright \"甲\"]] [\"甲\"] IndexPoint] ++ [ChannelOutput IndexOutput]"
          BS.writeFile (dir </> "fn/book.emet") (TE.encodeUtf8 (T.replace "tidy bs = bs" marks bookEmet))
          BS.writeFile (dir </> "a.gm") (TE.encodeUtf8 chapter)
          ws <- openWorkspace dir
          case [d | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor ws)), diagCode d == DiagnosticCode "G04106"] of
            [d] -> do
              assertBool "another place" (not (null (diagRelated d)))
              filter (/= 0) (map spanNth (diagSpan d : map fst (diagRelated d))) @?= []
            other -> assertFailure (show (other, diagnosticsFor ws)),
      testCase "root ADR 0162: the findings of the lint in a .emet of the project are errors on it" $
        withFunctions $ \_ ws -> do
          let found w = [(c, diagSeverity d, spanStart (diagSpan d)) | d <- fromMaybe [] (Map.lookup "fn/book.emet" (diagnosticsFor w)), let DiagnosticCode c = diagCode d, "emet/E07" `T.isPrefixOf` c]
              text = "import std::Map\n" <> bookEmet <> "\nspare :: String -> Nat -> Nat\nspare \"本\" left = 1\nspare _ _ = 2\n"
          found ws @?= []
          ws' <- updateFile ws "fn/book.emet" text
          found ws'
            @?= [ ("emet/E07101", Error, 0),
                  ("emet/E07102", Error, offsetIn text "left =" 0),
                  ("emet/E07103", Error, offsetIn text "spare ::" 0)
                ]
          mended <- updateFile ws' "fn/book.emet" bookEmet
          found mended @?= [],
      testCase "completion in a .emet: the variables of the patterns and module functions" $
        withFunctions $ \_ ws -> do
          let names o = map cmpLabel <$> completionsIO ws "fn/book.emet" o
          n1 <- names (offsetIn bookEmet "(twice n)" 7)
          assertBool "n and twice" (all (`elem` n1) ["n", "twice", "taxIncluded"]),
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
          d <- definitionIO ws "fn/book.emet" (offsetIn bookEmet "twice n" 1)
          map locPath d @?= ["fn/lib.emet"],
      testCase "references: the calls in .gm of a function of a .emet" $
        withFunctions $ \_ ws -> do
          r <- referencesIO ws "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 1)
          assertBool "references include a.gm" ("a.gm" `elem` map locPath r)
          map locPath (references ws "a.gm" (offsetIn chapter "book.rule" 2)) @?= ["a.gm"],
      testCase "hover: the signature with its requirements in .gm, and the type in a .emet" $
        withFunctions $ \_ ws -> do
          assertBool "hover in .gm" (isJust (hover ws "a.gm" (offsetIn chapter "book.total" 3)))
          h1 <- hoverIO ws "fn/book.emet" (offsetIn bookEmet "taxIncluded n =" 1)
          assertBool "hover taxIncluded" (isJust h1)
          h2 <- hoverIO ws "fn/book.emet" (offsetIn bookEmet "twice n)" 1)
          assertBool "hover twice" (isJust h2),
      testCase "an edit of a .emet evaluates the .gm again, and its diagnostics are published" $
        withFunctions $ \_ ws -> do
          ws' <- updateFile ws "fn/book.emet" (T.replace "pub rule ::" "pub line ::" (T.replace "\nrule =" "\nline =" bookEmet))
          codesOf ws' "a.gm" @?= ["G02009"]
          ws'' <- updateFile ws "fn/book.emet" (bookEmet <> "\nbroken :: Nat\nbroken = \"x\"\n")
          -- each call in a.gm of the .emet that could not be loaded is G02279 (root ADR 0461)
          codesOf ws'' "a.gm" @?= ["G02279", "G02279", "G02279"]
          assertBool "an error in the .emet" (not (null (codesOf ws'' "fn/book.emet"))),
      testCase "root ADR 0754, ADR 0733 I3: an error in a .emet of the project gives that error once, and none in the lines without it" $
        withTwoFiles $ \ws use dep -> do
          let broken = use <> "\nbad :: Nat\nbad = \"x\"\n"
              places w path = [(c, spanStart (diagSpan d)) | d <- fromMaybe [] (Map.lookup path (diagnosticsFor w)), diagSeverity d == Error, let DiagnosticCode c = diagCode d]
          ws1 <- updateFile ws "fn/use.emet" broken
          places ws1 "fn/use.emet" @?= [("emet/E02101", offsetIn broken "bad = \"x\"" 6)]
          -- the file that two others of the project reach
          ws2 <- updateFile ws "fn/dep.emet" (dep <> "\nbad :: Nat\nbad = \"x\"\n")
          map fst (places ws2 "fn/dep.emet") @?= ["emet/E02101"],
      testCase "formatting of a .emet" $
        withFunctions $ \_ ws -> do
          ws' <- updateFile ws "fn/lib.emet" (libEmet <> "\n\n\n")
          res <- formattingIO ws' "fn/lib.emet"
          res @?= Just libEmet,
      publicConstructorTests,
      renameTests,
      listedTests,
      overrideTests,
      testCase "hover: the type of a local name in a .emet (docs/adr/0170)" $
        withFunctions $ \_ ws -> do
          h1 <- hoverIO ws "fn/book.emet" (offsetIn bookEmet "twice n" 6)
          assertBool "hover local n" (isJust h1)
          h2 <- hoverIO ws "fn/book.emet" (offsetIn bookEmet "xs +" 0)
          assertBool "hover local xs" (isJust h2),
      rootAdr0733I2Tests,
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
      testCase "root ADR 0613: constructor completion follows the expected ADT of a keyword argument of a function" $
        withConstructors $ \ws -> do
          let imports = "@import kw.emet * as kw\n\n"
              complete = imports <> "[= kw.pick(1, w=kw.Shared(\"a\"))]\n"
              incomplete = imports <> "[= kw.pick(1, w=kw."
              nested = imports <> "[kw.wrap [= kw.pick(1, w=kw."
          edited <- updateFile ws "a.gm" complete
          map cmpLabel (completions edited "a.gm" (offsetIn complete "kw.Shared" 5)) @?= ["Shared"]
          partial <- updateFile edited "a.gm" incomplete
          map cmpLabel (completions partial "a.gm" (BS.length (TE.encodeUtf8 incomplete))) @?= ["Plain", "Shared"]
          inCommand <- updateFile edited "a.gm" nested
          map cmpLabel (completions inCommand "a.gm" (BS.length (TE.encodeUtf8 nested))) @?= ["Plain", "Shared"]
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
        [ "pub data Wrapper = Shared String",
          "pub data Generic a = Poly a",
          "data Hidden = Secret",
          "pub read :: Wrapper -> String",
          "read _ = \"read\"",
          "@inline",
          "pub present :: Generic Nat -> Inlines -> Inlines",
          "present _ body = body"
        ]
    keywordSource =
      T.unlines
        [ "pub data Wrapper = Plain | Shared String",
          "pub data Other = Elsewhere",
          "@defaults(w = Plain)",
          "pub pick :: Nat -> Wrapper -> String",
          "pick _ _ = \"p\"",
          "@inline",
          "pub wrap :: Inlines -> Inlines",
          "wrap body = body"
        ]
    ordinarySource = "pub same :: String -> String\nsame value = value\n"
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
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "total ::" 0) "amount" >>= either (assertFailure . show) pure
          let rewritten = applyAll edits [("a.gm", chapter), ("fn/book.emet", bookEmet), ("manifest.toml", manifestText)]
          lookup "a.gm" rewritten @?= Just (T.replace "book.total(" "book.amount(" chapter)
          lookup "fn/book.emet" rewritten @?= Just (T.replace "total" "amount" bookEmet)
          lookup "manifest.toml" rewritten @?= Just manifestText,
      testCase "a pub inline with a string name: .gm keeps its name" $
        withFunctions $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 0) "withTax" >>= either (assertFailure . show) pure
          map (locPath . fst) edits @?= ["fn/book.emet", "fn/book.emet"],
      testCase "a pub block without a string name: the commands of .gm" $
        withFunctions $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "rule ::" 0) "line" >>= either (assertFailure . show) pure
          lookup "a.gm" (applyAll edits [("a.gm", chapter)]) @?= Just (T.replace "@book.rule" "@book.line" chapter),
      testCase "a pub filter without a string name: the filter of [[filters]]" $
        withFunctions $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "tidy ::" 0) "clean" >>= either (assertFailure . show) pure
          lookup "manifest.toml" (applyAll edits [("manifest.toml", manifestText)]) @?= Just (T.replace "filter = \"tidy\"" "filter = \"clean\"" manifestText),
      testCase "a pub book without a string name: the filter of [[book-filters]]" $
        withFunctions $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "pages ::" 0) "leaves" >>= either (assertFailure . show) pure
          lookup "manifest.toml" (applyAll edits [("manifest.toml", manifestText)]) @?= Just (T.replace "filter = \"pages\"" "filter = \"leaves\"" manifestText),
      testCase "a function imported: the file that declares it and the file that imports it" $
        withFunctions $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "twice n" 0) "double" >>= either (assertFailure . show) pure
          assertBool "edits include fn/book.emet" ("fn/book.emet" `elem` map (locPath . fst) edits),
      testCase "root ADR 0170: from the declaration, the uses in the files that import it" $
        withFunctions $ \_ ws -> do
          let decl = offsetIn libEmet "twice ::" 1
          edits <- either (assertFailure . show) pure =<< renameAtIO ws (Just manifestText) Nothing "fn/lib.emet" decl "double"
          applyAll edits [("fn/book.emet", bookEmet), ("fn/lib.emet", libEmet)] @?= [("fn/book.emet", T.replace "twice" "double" bookEmet), ("fn/lib.emet", T.replace "twice" "double" libEmet)]
          found <- referencesIO ws "fn/lib.emet" decl
          sortOn locStart (filter ((== "fn/book.emet") . locPath) found) @?= [Location "fn/book.emet" s (s + 5) | s <- [offsetIn bookEmet "twice n" 0]],
      testCase "root ADR 0170: from a use in another file, the declaration and the calls of .gm" $
        withTwoFiles $ \ws use _ -> do
          edits <- either (assertFailure . show) pure =<< renameAtIO ws Nothing Nothing "fn/use.emet" (offsetIn use "= base" 2) "ground"
          lookup "a.gm" (applyAll edits [("a.gm", twoFilesChapter)]) @?= Just (T.replace "[= dep.base()" "[= dep.ground()" twoFilesChapter)
          calls <- referencesIO ws "fn/use.emet" (offsetIn use "= base" 2)
          assertBool (show calls) ("a.gm" `elem` map locPath calls),
      testCase "root ADR 0162: completion in a row of requirements gives the requirements, and only there" $
        withTwoFiles $ \ws use _ -> do
          let at w = map cmpLabel <$> completionsIO w "fn/use.emet" (offsetIn use "Nat -> Nat\nlocal" 7)
              typed row = updateFile ws "fn/use.emet" (T.replace "local :: Nat -> Nat" ("local :: Nat -> " <> row) use)
          inRow <- typed "<" >>= \w -> map cmpLabel <$> completionsIO w "fn/use.emet" (offsetIn use "Nat -> Nat\nlocal" 8)
          assertBool (show inRow) (all ("Golem" `T.isPrefixOf`) inRow && all (`elem` inRow) ["GolemCommand", "GolemFile", "GolemSetting"])
          outside <- at ws
          assertBool (show outside) (all (`elem` outside) ["Nat", "cost", "base"]),
      testCase "root ADR 0170: the variables of a type have names in the order a, b" $
        withTwoFiles $ \ws _ _ -> do
          let text = "pub use :: Nat\nuse = keep 1\n  where {\n    keep y = y\n  }\n"
          ws' <- updateFile ws "fn/free.emet" text
          let shownAt needle = fromMaybe "" <$> hoverIO ws' "fn/free.emet" (offsetIn text needle 0)
          shown <- shownAt "keep y"
          assertBool (show shown) ("keep :: a -> " `T.isInfixOf` shown && not ("__" `T.isInfixOf` shown))
          nameTypeVariables "f :: __g0 -> ?t3 -> <|__re0> __g0" @?= "f :: a -> b -> <|c> a"
          nameTypeVariables "f :: a -> ?t3 -> my__g0 -> x?t1" @?= "f :: a -> b -> my__g0 -> x?t1",
      testCase "root ADR 0170: a name of a module of the core: completion and hover without an import" $
        withTwoFiles $ \ws _ _ -> do
          let text = "pub use :: Nat\nuse = List.length [1]\n"
          ws' <- updateFile ws "fn/free.emet" text
          offered <- map cmpLabel <$> completionsIO ws' "fn/free.emet" (offsetIn text "List.length" 7)
          offered @?= ["length"]
          shown <- fromMaybe "" <$> hoverIO ws' "fn/free.emet" (offsetIn text "List.length" 7)
          assertBool (show shown) ("List a -> Nat" `T.isInfixOf` shown),
      testCase "root ADR 0170: a local name of the spelling of a function leaves the calls of .gm" $
        withTwoFiles $ \ws use _ -> do
          edits <- either (assertFailure . show) pure =<< renameAtIO ws Nothing Nothing "fn/use.emet" (offsetIn use "local cost" 7) "price"
          nub (map (locPath . fst) edits) @?= ["fn/use.emet"],
      testCase "root ADR 0170: a new name that meets another, a name not of .gm for a command, a reserved word: an error in words" $
        withTwoFiles $ \ws use dep -> do
          let refused path text needle k new = either renameMessage (const "") <$> renameAtIO ws Nothing Nothing path (offsetIn text needle k) new
          -- E02108 of root ADR 0160: the file that imports it has the name, whether or not it uses the function
          used <- refused "fn/dep.emet" dep "base ::" 0 "cost"
          assertBool (show used) ("(E02104)" `T.isInfixOf` used && not ("Embed" `T.isInfixOf` used))
          refused "fn/dep.emet" dep "spare ::" 0 "cost" >>= (@?= "同じ有効範囲の名前と重なります: cost")
          -- and the names of its other import
          refused "fn/dep.emet" dep "spare ::" 0 "third" >>= (@?= "同じ有効範囲の名前と重なります: third")
          refused "fn/use.emet" use "rule ::" 0 "ruleTwo" >>= (@?= ".gm のコマンドの名前は、英小文字で始まり、英小文字と数字だけで書きます: ruleTwo")
          keyword <- refused "fn/use.emet" use "local cost" 7 "case"
          keyword @?= "`case` is a reserved keyword",
      testCase "a file that does not check: the names of the program last checked" $
        withFunctions $ \_ ws -> do
          let broken = bookEmet <> "\nbroken :: Nat\nbroken = \"x\"\n"
          ws' <- updateFile ws "fn/book.emet" broken
          edits <- renameAtIO ws' (Just manifestText) Nothing "fn/book.emet" (offsetIn broken "total ::" 0) "amount" >>= either (assertFailure . show) pure
          lookup "a.gm" (applyAll edits [("a.gm", chapter)]) @?= Just (T.replace "book.total(" "book.amount(" chapter)
    ]

-- | fn/over.emet: a block command toc and an inline command strong, names of built-in commands (root ADR 0453).
overEmet :: Text
overEmet = "@block\npub toc :: Blocks\ntoc = block::paragraph (inline::text \"T\")\n\n@inline\npub strong :: Inlines -> Inlines\nstrong xs = xs\n"

{- | fn/all.emet: a block note, an inline ref-number, a block style and an
inline style, names of built-in commands overridable since root ADR 0471.
-}
allEmet :: Text
allEmet =
  "@block\npub note :: Blocks -> Blocks\nnote bs = bs\n\n@inline(\"ref-number\")\npub refNumber :: String -> Inlines\nrefNumber _ = inline::text \"R\"\n\n@block\npub style :: String -> Blocks -> Blocks\nstyle _ bs = bs\n\n@inline(\"style\")\npub charStyle :: String -> Inlines -> Inlines\ncharStyle _ xs = xs\n"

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
        withFunctionsOf listedChapter $ \_ ws -> do
          r <- referencesIO ws "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 1)
          assertBool "references include listedChapter" (all (`elem` map locStart r) [offsetIn listedChapter "tax-included" 0, offsetIn listedChapter "tax-included 1000" 0]),
      testCase "root ADR 0451 I2: renaming a pub fn rewrites the list and the calls" $
        withFunctionsOf listedChapter $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "total ::" 0) "amount" >>= either (assertFailure . show) pure
          lookup "a.gm" (applyAll edits [("a.gm", listedChapter)]) @?= Just (T.replace "total" "amount" listedChapter),
      testCase "root ADR 0451 I2: renaming a pub block without a string name rewrites the list and @name" $
        withFunctionsOf listedChapter $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "rule ::" 0) "line" >>= either (assertFailure . show) pure
          lookup "a.gm" (applyAll edits [("a.gm", listedChapter)]) @?= Just (T.replace "rule" "line" listedChapter),
      testCase "root ADR 0451 I2: renaming a pub inline with a string name keeps .gm" $
        withFunctionsOf listedChapter $ \_ ws -> do
          edits <- renameAtIO ws (Just manifestText) Nothing "fn/book.emet" (offsetIn bookEmet "taxIncluded ::" 0) "withTax" >>= either (assertFailure . show) pure
          map (locPath . fst) edits @?= ["fn/book.emet", "fn/book.emet"]
    ]

tokenTests :: TestTree
tokenTests =
  testGroup
    "semantic tokens of a .emet (docs/adr/0170)"
    [ testCase "root ADR 0170: the names of declarations have the modifier declaration" $ do
        toks <- emetSemanticTokens Utf8 "f :: Nat\nf = g\n"
        [(l, c, m) | L.SemanticTokenAbsolute l c _ _ m <- toks, c == 0 || l == 1] @?= [(0, 0, [L.SemanticTokenModifiers_Declaration]), (1, 0, [L.SemanticTokenModifiers_Declaration]), (1, 2, []), (1, 4, [])],
      testCase "columns after Japanese text in the negotiated unit" $ do
        let src = "f :: String\nf = \"あ😀\" ++ g\n"
            toks enc = do
              allToks <- emetSemanticTokens enc src
              pure [(l, c, n, t) | L.SemanticTokenAbsolute l c n t _ <- allToks, l == 1]
        t8 <- toks Utf8
        t16 <- toks Utf16
        assertBool "utf8 tokens non-empty" (not (null t8))
        assertBool "utf16 tokens non-empty" (not (null t16)),
      testProperty "tokens are in document order, do not overlap, and encode with the default legend" . property $ do
        src <- forAll (Gen.choice [genText, genEmet])
        tsRaw <- liftIO (emetSemanticTokens Utf16 src)
        let ts = [(l, c, n, t, m) | L.SemanticTokenAbsolute l c n t m <- tsRaw]
            ordered = and (zipWith before ts (drop 1 ts))
            before (l1, c1, n1, _, _) (l2, c2, _, _, _) = l1 < l2 || (l1 == l2 && c1 + n1 <= c2)
        (ordered, all (\(_, _, n, _, _) -> n > 0) ts) === (True, True)
        isRight (L.makeSemanticTokens L.defaultSemanticTokensLegend [L.SemanticTokenAbsolute l c n t m | (l, c, n, t, m) <- ts]) === True
    ]
  where
    genEmet = T.unlines <$> Gen.list (Range.linear 0 20) (Gen.element (T.lines bookEmet <> T.lines libEmet <> ["enum T<a> { A, B(a) }", "// コメント😀", "fn f(x: Nat) -> Nat { x }"]))

typeDefinitionTests :: TestTree
typeDefinitionTests =
  testGroup
    "type definitions"
    [ testCase "root ADR 0554 I1, I2, A1: Emet and the manuscript find the same written aliases in order" $
        withTypes $ \_ ws -> do
          let at path body target = typeDefinitionIO ws path (offsetIn body target 1)
              aliases = map costDecl [("Price", "pub type Price"), ("Count", "pub type Count")]
              costDecl (name, declaration) = Location "fn/cost.emet" start (start + T.length name)
                where
                  start = offsetIn costTypes declaration 9
          r1 <- at "fn/prices.emet" priceFunctions "total ::"
          r1 @?= aliases
          r2 <- at "a.gm" typeChapter "book.total"
          r2 @?= aliases
          r3 <- at "fn/prices.emet" priceFunctions "plain ::"
          r3 @?= [],
      testCase "root ADR 0554 I3: a broken edit cannot reuse the previous name's type" $
        withTypes $ \_ ws -> do
          let broken = T.replace "pub total :: Price -> Count -> Price" "pub bogus :: MissingType" priceFunctions
          updated <- updateFile ws "fn/prices.emet" broken
          res <- typeDefinitionIO updated "fn/prices.emet" (offsetIn broken "bogus" 1)
          res @?= [],
      testCase "root ADR 0554 A1: the server handles typeDefinition on manuscript calls" $
        withTypes $ \dir _ -> do
          (serverIn, clientOut) <- createPipe
          (clientIn, serverOut) <- createPipe
          void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) Nothing serverIn serverOut)))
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
    [ "import \"cost.emet\"",
      "pub data Box = Pack Price",
      "pub total :: Price -> Count -> Price",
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
      ("fn/other.emet", "pub type Price = Nat\npub total :: Price -> Price\ntotal n = n\n")
    ]
    $ \(p, txt) -> BS.writeFile (dir </> p) (TE.encodeUtf8 txt)
  ws <- openWorkspace dir
  codesOf ws "a.gm" @?= []
  codesOf ws "fn/prices.emet" @?= []
  act dir ws

-- | A client session against the server over pipes, in the project of the functions.
sessionTests :: TestTree
sessionTests =
  testCase "root ADR 0170: a session: semantic tokens, symbols, hover and renaming of a .emet" $
    withFunctions $ \dir _ -> do
      (serverIn, clientOut) <- createPipe
      (clientIn, serverOut) <- createPipe
      void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) Nothing serverIn serverOut)))
      (tokens, names, kinds, hovered, renamedFiles, details) <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir $ do
        doc <- LT.openDoc "fn/book.emet" "emet"
        rsp <- LT.request M.SMethod_TextDocumentSemanticTokensFull (L.SemanticTokensParams Nothing Nothing doc)
        let tokens = case rsp of
              M.TResponseMessage _ _ (Right (L.InL (L.SemanticTokens _ ds))) -> length ds `div` 5
              _ -> 0
        syms <- LT.getDocumentSymbols doc
        let names = case syms of
              Right ds -> [n | L.DocumentSymbol n _ _ _ _ _ _ _ <- ds]
              Left _ -> []
        h <- LT.getHover doc (L.Position 5 52)
        let hovered = case h of
              Just (L.Hover (L.InL (L.MarkupContent _ t)) _) -> Just t
              _ -> Nothing
        edit <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing doc (L.Position 11 4) "amount")
        let renamedFiles = case edit of
              M.TResponseMessage _ _ (Right (L.InL (L.WorkspaceEdit (Just changes) _ _))) -> [drop (length dir + 1) p | u <- Map.keys changes, Just p <- [L.uriToFilePath u]]
              _ -> []
        alias <- LT.createDoc "fn/alias.emet" "emet" "type Price = Nat\ndata K = A | B\nf :: Price -> Nat\nf x = x"
        kinds <- either (const []) (\ds -> [(n, d, k) | L.DocumentSymbol n d k _ _ _ _ _ <- ds]) <$> LT.getDocumentSymbols alias
        gm <- LT.openDoc "a.gm" "golem"
        items <- LT.getCompletions gm (L.Position 6 8)
        let details = [(n, d) | L.CompletionItem n _ _ _ _ d _ _ _ _ _ _ _ _ _ _ _ _ _ <- items]
        liftIO (pure ())
        pure (tokens, names, kinds, hovered, sortOn id renamedFiles, details)
      hClose clientOut
      assertBool "tokens" (tokens > 10)
      -- the declarations that the file writes, and no import that Golem adds (root ADR 0170)
      names @?= ["golem_host", "lib.emet", "taxIncluded", "rule", "total", "tidy", "pages"]
      kinds @?= [("Price", Just "Nat", L.SymbolKind_TypeParameter), ("K", Nothing, L.SymbolKind_Enum), ("f", Just "Price -> Nat", L.SymbolKind_Function)]
      assertBool "completion includes total" (any ((== "total") . fst) details)
      assertBool "hover non-empty" (isJust hovered)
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
                  (emet, L.Position 5 52),
                  (emet, L.Position 5 4),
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
                      prepared 5 52 53 "n",
                      prepared 5 0 11 "taxIncluded",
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
      void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) Nothing serverIn serverOut)))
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
      void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) Nothing serverIn serverOut)))
      let uri = L.filePathToUri (dir </> "fn/lib.emet")
          doc = L.TextDocumentIdentifier uri
          unused = "pub twice :: Nat -> Nat -> Nat\ntwice n x = n * 2\n"
          collision = "pub twice :: Nat -> Nat -> Nat\ntwice _x x = _x * 2\n"
          capture = "pub twice :: Nat -> Nat -> Nat\ntwice n x = n * _x\n\n_x :: Nat\n_x = 2\n"
          unusedRange = L.Range (L.Position 1 8) (L.Position 1 9)
          caret = L.Range (L.Position 1 8) (L.Position 1 8)
          outside = L.Range (L.Position 1 6) (L.Position 1 7)
          diag = L.Diagnostic unusedRange (Just L.DiagnosticSeverity_Error) (Just (L.InR "emet/E07102")) Nothing (Just "golem") "unused binding" Nothing Nothing Nothing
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

rootAdr0733I2Tests :: TestTree
rootAdr0733I2Tests =
  testCase "root_adr0733_i2_lsp_emet_embed_queries" $
    withFunctions $ \_ ws -> do
      h <- hoverIO ws "fn/book.emet" (offsetIn bookEmet "twice n)" 1)
      assertBool "hoverIO returns type info from tett23/emet" (isJust h)
      d <- definitionIO ws "fn/book.emet" (offsetIn bookEmet "twice n" 1)
      map locPath d @?= ["fn/lib.emet"]
      cs <- completionsIO ws "fn/book.emet" (offsetIn bookEmet "(twice n)" 7)
      assertBool "completionsIO includes twice" ("twice" `elem` map cmpLabel cs)
      toks <- emetSemanticTokens Utf16 libEmet
      assertBool "emetSemanticTokens returns tokens from tett23/emet" (not (null toks))
      ws' <- updateFile ws "fn/lib.emet" (libEmet <> "\n\n")
      fmt <- formattingIO ws' "fn/lib.emet"
      fmt @?= Just libEmet
