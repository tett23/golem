-- | [production] of manifest.toml (root ADR 0842): what is refused. What a build writes is tested in golem-driver.
module ProductionSpec (tests) where

import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Manifest
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..), SrcSpan (..))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

manifest :: Text
manifest = "chapters = [\"a.gm\"]\n[metadata]\nid = \"b\"\ntitle = \"T\"\nlanguage = \"ja\"\ndate = 2026-10-11\n[targets.pdf]\n"

paper :: Text -> Text
paper body = "[production.body-paper]\n" <> body

tests :: TestTree
tests =
  testGroup
    "[production] (root ADR 0842)"
    [ testCase "root ADR 0842 I4: every condition may be left out" $
        map
          codesOf
          [ "",
            "[production]\n",
            "[production]\nmethod = \"perfect\"\n",
            paper "name = \"上質紙\"\ngrammage-gsm = 81.4\n",
            paper "name = \"上質紙\"\ngrammage-gsm = 90\nthickness-mm = 0.1\n",
            paper "name = \"上質紙\"\nream = { kg = 70.5, width-mm = 788, height-mm = 1091, sheets = 1000 }\n"
          ]
          @?= replicate 6 [],
      testCase "root ADR 0842 I4: a method, a key and a type that are not known" $ do
        map codesOf ["[production]\nmethod = \"codex\"\n", "[production]\nmethod = 1\n", "production = \"perfect\"\n", paper "name = 1\ngrammage-gsm = 80\n", paper "name = \"a\"\ngrammage-gsm = \"80\"\n"]
          @?= replicate 5 ["G03137"]
        map codesOf ["[production]\nthread = \"red\"\n", paper "name = \"a\"\ngrammage-gsm = 80\ncolor = \"white\"\n"] @?= replicate 2 ["G03136"]
        map codesOf [paper "grammage-gsm = 80\n", paper "name = \"a\"\nream = { kg = 70.5, width-mm = 788, height-mm = 1091 }\n"] @?= replicate 2 ["G03135"]
        manifestChoiceValues ["production", "method"] False @?= ["perfect", "saddle", "case"],
      testCase "root ADR 0842 I5: a paper that is not one is refused at the value" $ do
        let cases =
              [ ("name = \"a\"\n", "body-paper]"),
                ("name = \"a\"\ngrammage-gsm = 80\nream = { kg = 70.5, width-mm = 788, height-mm = 1091, sheets = 1000 }\n", "ream"),
                ("name = \" \"\ngrammage-gsm = 80\n", "\" \""),
                ("name = \"a\"\ngrammage-gsm = 0\n", "0\n"),
                ("name = \"a\"\ngrammage-gsm = -80.5\n", "-80.5"),
                ("name = \"a\"\ngrammage-gsm = 80\nthickness-mm = 0.0\n", "0.0"),
                ("name = \"a\"\ngrammage-gsm = 80\nthickness-mm = 0.0000000000001\n", "0.0000000000001"),
                ("name = \"a\"\ngrammage-gsm = 80\nthickness-mm = 123456.1234567890123\n", "123456.1234567890123"),
                ("name = \"a\"\ngrammage-gsm = 1e13\n", "1e13"),
                ("name = \"a\"\ngrammage-gsm = 80\nthickness-mm = nan\n", "nan"),
                ("name = \"a\"\ngrammage-gsm = inf\n", "inf"),
                ("name = \"a\"\nream = { kg = 70.5, width-mm = 788, height-mm = 1091, sheets = 0 }\n", "0 }"),
                ("name = \"a\"\nream = { kg = 70.5, width-mm = 788, height-mm = 1091, sheets = 10.5 }\n", "10.5")
              ]
        mapM_ (\(body, _) -> assertEqual (T.unpack body) ["G03345"] (codesOf (paper body))) cases
        let source body = manifest <> paper body
            -- the ream of the second case is the second of the two weights written
            placed (body, site) = case parseManifest (FileId 0) (source body) of
              Left (d : _) -> (body, T.isPrefixOf site (at (source body) (spanStart (diagSpan d))))
              _ -> (body, False)
        map placed (filter ((`notElem` ["ream"]) . snd) cases) @?= [(body, True) | (body, site) <- cases, site /= "ream"]
    ]
  where
    codesOf added = case parseManifest (FileId 0) (manifestOf added) of
      Left ds -> [c | d <- ds, let DiagnosticCode c = diagCode d]
      Right _ -> []
    manifestOf added
      | "production = " `T.isPrefixOf` added = added <> manifest
      | otherwise = manifest <> added
    -- the sources before the value are ASCII, so an offset in bytes is one in characters
    at source offset = T.drop offset source
