-- | [production] of manifest.toml (root ADR 0842): what is refused. What a build writes is tested in golem-driver.
module ProductionSpec (tests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Manifest
import Golem.Project.Paper (Paper (..), PaperWeight (..))
import Golem.Project.Production (Insert (..), InsertKind (..), InsertPosition (..), Production (..))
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
        map placed (filter ((`notElem` ["ream"]) . snd) cases) @?= [(body, True) | (body, site) <- cases, site /= "ream"],
      testCase "root ADR 0847 I4: the sheets are read in the order written, with one leaf when none is given" $ do
        let source = manifest <> insert "flyleaf" "\"back\"" "leaves = 2\ncolor = \"黒\"\n" <> insert "title" "{ after-page = 16 }" "artwork = \"art/title.pdf\"\n" <> insert "endpaper" "\"front\"" ""
        case parseManifest (FileId 0) source of
          Left ds -> assertFailure (show ds)
          Right m ->
            maybe [] prodInserts (manifestProduction m)
              @?= [ Insert Flyleaf AtBack 2 stock (Just "黒") Nothing,
                    Insert TitleSheet (AfterPage 16) 1 stock Nothing (Just "art/title.pdf"),
                    Insert Endpaper AtFront 1 stock Nothing Nothing
                  ]
        manifestChoiceValues ["production", "inserts", "kind"] False @?= ["flyleaf", "endpaper", "title"],
      testCase "root ADR 0847 I3: a sheet that is not one is refused" $ do
        let front = "\"front\""
        map
          (codesOf . ("[production]\n" <>))
          [ insert "bookmark" front "",
            insert "flyleaf" "\"middle\"" "",
            insert "flyleaf" "3" "",
            insert "flyleaf" front "leaves = \"2\"\n",
            insert "flyleaf" front "size = \"A4\"\n",
            insert "flyleaf" "{ after-page = 2, before = 3 }" "",
            insert "flyleaf" "{}" "",
            "\n[[production.inserts]]\nkind = \"flyleaf\"\npaper = { name = \"a\", grammage-gsm = 80 }\n",
            "\n[[production.inserts]]\nposition = \"front\"\npaper = { name = \"a\", grammage-gsm = 80 }\n",
            "\n[[production.inserts]]\nkind = \"flyleaf\"\nposition = \"front\"\n",
            "\n[[production.inserts]]\nkind = \"flyleaf\"\nposition = \"front\"\npaper = { name = \"a\", grammage-gsm = 0 }\n"
          ]
          @?= [["G03137"], ["G03137"], ["G03137"], ["G03137"], ["G03136"], ["G03136"], ["G03135"], ["G03135"], ["G03135"], ["G03135"], ["G03345"]]
        map
          (\(kind, position, more) -> codesOf (insert kind position more))
          [ ("flyleaf", front, "leaves = 0\n"),
            ("flyleaf", front, "leaves = -1\n"),
            ("flyleaf", front, "color = \" \"\n"),
            ("flyleaf", front, "artwork = \"\"\n"),
            ("flyleaf", front, "artwork = \"../a.pdf\"\n"),
            ("flyleaf", front, "artwork = \"/a.pdf\"\n"),
            ("endpaper", "{ after-page = 16 }", "")
          ]
          @?= replicate 7 ["G03346"],
      testCase "root ADR 0847 I3: a sheet between the sides of a leaf or before the first page is refused at the page" $ do
        map (\n -> codesOf (insert "title" ("{ after-page = " <> n <> " }") "")) ["2", "15", "1", "0", "-2", "3"]
          @?= [[], ["G03347"], ["G03348"], ["G03348"], ["G03348"], ["G03347"]]
        let source = manifest <> insert "flyleaf" "\"front\"" "" <> insert "title" "{ after-page = 15 }" ""
        case parseManifest (FileId 0) source of
          Left [d] -> assertBool (show d) ("15 }" `T.isPrefixOf` at source (spanStart (diagSpan d)))
          other -> assertFailure (show other),
      testCase "root ADR 0847 I6: the sheets at the back of a book bound through the fold are those at the front, turned round" $ do
        let saddle sheets = codesOf ("[production]\nmethod = \"saddle\"\n" <> T.concat sheets)
            a place = insert "flyleaf" place "color = \"A\"\n"
            b place = insert "flyleaf" place "color = \"B\"\n"
            thick place = "\n[[production.inserts]]\nkind = \"flyleaf\"\nposition = " <> place <> "\npaper = { name = \"色上質\", grammage-gsm = 80, thickness-mm = 0.1000000000001 }\n"
            (front, back) = ("\"front\"", "\"back\"")
        map
          saddle
          [ [],
            [a front, a back],
            [a front, b front, b back, a back],
            [b back, a front, a back, b front],
            [insert "flyleaf" front "", insert "flyleaf" back "artwork = \"a.pdf\"\n"]
          ]
          @?= replicate 5 []
        map
          saddle
          [ [a front],
            [a back],
            [a front, b front, a back, b back],
            [a front, b back],
            [a front, a back, a back],
            [insert "flyleaf" front "", insert "endpaper" back ""],
            [insert "flyleaf" front "", insert "flyleaf" back "leaves = 2\n"]
          ]
          @?= replicate 7 ["G03350"]
        saddle [a front, a back, insert "title" "{ after-page = 16 }" ""] @?= ["G03349"]
        -- the paper is compared as it is written, which 0.1000000000001 cannot be
        saddle [a front, thick back] @?= ["G03345"]
        codesOf (a "\"front\"") @?= [],
      testCase "root ADR 0847 I1: the PDF knows nothing of the sheets" $
        manifestWithoutProduction (manifest <> "\n[production]\nmethod = \"case\"\n" <> insert "flyleaf" "\"front\"" "" <> "# 扉\n" <> insert "title" "{ after-page = 2 }" "") @?= manifest
    ]
  where
    stock = Paper "色上質" (GrammageGsm 80) (Just (1 / 10))
    insert kind position more =
      "\n[[production.inserts]]\nkind = \"" <> kind <> "\"\nposition = " <> position <> "\npaper = { name = \"色上質\", grammage-gsm = 80, thickness-mm = 0.1 }\n" <> more
    codesOf added = case parseManifest (FileId 0) (manifestOf added) of
      Left ds -> [c | d <- ds, let DiagnosticCode c = diagCode d]
      Right _ -> []
    manifestOf added
      | "production = " `T.isPrefixOf` added = added <> manifest
      | otherwise = manifest <> added
    at source offset = TE.decodeUtf8 (BS.drop offset (TE.encodeUtf8 source))
