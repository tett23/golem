-- | The table [[book-filters]] of manifest.toml (root ADR 0610).
module BookFiltersSpec (tests) where

import Data.Either (fromLeft)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Manifest (BookFilterDecl (..), Manifest (..), parseManifest)
import Golem.Syntax
import Support (offsetOf)
import Test.Tasty
import Test.Tasty.HUnit

manifestOf :: Text -> Text
manifestOf extra =
  T.unlines
    [ "chapters = [\"a.gm\"]",
      "",
      "[metadata]",
      "id = \"urn:uuid:00000000-0000-4000-8000-000000000000\"",
      "title = \"テスト\"",
      "language = \"ja\"",
      "date = 2026-10-11",
      "",
      "[targets.html]",
      "",
      extra
    ]

parsed :: Text -> Either [Text] Manifest
parsed src = case parseManifest (FileId 0) src of
  Right m -> Right m
  Left ds -> Left [c | d <- ds, let DiagnosticCode c = diagCode d]

codesOf :: Text -> [Text]
codesOf = fromLeft [] . parsed

tests :: TestTree
tests =
  testGroup
    "[[book-filters]] (root ADR 0610)"
    [ testCase "root ADR 0610 I15, root ADR 0547 I2: the keys of book-filters, an unknown one G03136 and a missing one G03135" $ do
        let src = manifestOf "[[book-filters]]\nfunction = \"functions/glossary.emet\"\nfilter = \"glossary\"\n\n[[book-filters]]\nfunction = \"functions/ruby.emet\"\nfilter = \"first-ruby\"\n"
        case parsed src of
          Right m -> do
            [(bfFunction b, bfFilter b) | b <- manifestBookFilters m] @?= [("functions/glossary.emet", "glossary"), ("functions/ruby.emet", "first-ruby")]
            [fmap spanStart (bfFunctionSpan b) | b <- manifestBookFilters m] @?= [Just (offsetOf src "\"functions/glossary.emet\""), Just (offsetOf src "\"functions/ruby.emet\"")]
            [fmap spanStart (bfFilterSpan b) | b <- manifestBookFilters m] @?= [Just (offsetOf src "\"glossary\""), Just (offsetOf src "\"first-ruby\"")]
          Left cs -> assertFailure (show cs)
        fmap manifestBookFilters (parsed (manifestOf "")) @?= Right []
        codesOf (manifestOf "[[book-filters]]\nfunction = \"f.emet\"\nfilter = \"g\"\nfiles = [\"a.gm\"]\n") @?= ["G03136"]
        codesOf (manifestOf "[[book-filters]]\nplugin = \"p\"\nfunction = \"f.emet\"\nfilter = \"g\"\n") @?= ["G03136"]
        codesOf (manifestOf "[[book-filters]]\nfunction = \"f.emet\"\nfilter = \"g\"\norder = 1\n") @?= ["G03136"]
        codesOf (manifestOf "[[book-filters]]\nfilter = \"g\"\n") @?= ["G03135"]
        codesOf (manifestOf "[[book-filters]]\nfunction = \"f.emet\"\n") @?= ["G03135"]
    ]
