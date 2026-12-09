module BibliographyStyleSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Bibliography.Style qualified as Bib
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Dim (..), Style (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup "bibliography style declarations" $
    [ testCase "root ADR 0470 I1: no bibliography settings retains the defaults" $ readable "",
      testCase "root ADR 0470 I2: a named custom declaration is read" $
        readable "[bibliography]\nstyle = 'mine'\n[bibliography.styles.mine]\ncitation-mode = 'author-year'\ncitation = ['({author}, {year})']\ncitation-year = ['({year})']\ncitation-delimiter = '; '\ncitation-sort = 'year'\nsubsequent = ['{author} ({first-note})']\nnote-channel = 'endnote'\nsort = ['language', 'author', 'year', 'title', 'citation']\nlanguage-order = ['ja', 'en', '*']\nlabel = '[{number}]'\nhanging-indent = '1zw'\nyear-suffix = true\npage-range = 'minimal'\nrange-delimiter = '–'\nmonths = ['Jan.', 'Feb.', 'Mar.', 'Apr.', 'May', 'Jun.', 'Jul.', 'Aug.', 'Sep.', 'Oct.', 'Nov.', 'Dec.']\n[bibliography.styles.mine.types.default]\npieces = ['{author}', '. {title}', '. {year}']\nchar-styles = { title = 'emphasis' }\n[bibliography.styles.mine.locator-labels]\npage = ['p.', 'pp.']\n[bibliography.styles.mine.names.author]\norder = 'first-family-given'\npart-delimiter = ', '\ninitials = true\ninitial-format = '{i}.'\ninitial-delimiter = ' '\ndelimiter = ', '\nlast-delimiter = ' & '\nmax = 6\nuse-first = 3\net-al = ' et al.'\n[bibliography.styles.mine.names.editor]\nlabel = ['ed.', 'eds.']\n[bibliography.styles.mine.names.short]\ndelimiter = ', '\nlast-delimiter = ' and '\nmax = 3\nuse-first = 1\net-al = ' et al.'\n[bibliography.styles.mine.languages.ja]\ncitation-delimiter = '、'\n[bibliography.styles.mine.languages.ja.types.book]\npieces = ['{author}', '『{title}』', '、{year:kanji}年']\n",
      testCase "root ADR 0470 I2: declarations retain their typed values" $ do
        value <- declaration "[bibliography]\nstyle = 'mine'\n[bibliography.styles.mine]\ncitation-mode = 'note'\nnote-channel = 'endnote'\ncitation = ['{author}']\nsort = ['author', 'year']\nhanging-indent = '1zw'\nyear-suffix = false\ncitation-delimiter = ', '\ncitation-sort = 'written'\npage-range = 'full'\nrange-delimiter = '–'\n[bibliography.styles.mine.names.author]\norder = 'given-family'\npart-delimiter = ' '\ndelimiter = ', '\nlast-delimiter = ' and '\nmax = 0\nuse-first = 0\ninitials = false\net-al = ''\n[bibliography.styles.mine.types.book]\npieces = ['{title}']\nchar-styles = { title = 'emphasis' }\n"
        Bib.bsCitationMode value @?= Just "note"
        Bib.bsNoteChannel value @?= Just "endnote"
        Bib.bsCitation value @?= Just ["{author}"]
        Bib.bsSort value @?= Just ["author", "year"]
        Bib.bsHangingIndent value @?= Just (Zw 1)
        Bib.bsYearSuffix value @?= Just False
        fmap Bib.bnMax (Map.lookup "author" (Bib.bsNames value)) @?= Just (Just 0)
        fmap Bib.bnInitials (Map.lookup "author" (Bib.bsNames value)) @?= Just (Just False)
        Map.lookup "book" (Bib.bsTypes value) @?= Just (Bib.BibliographyType (Just ["{title}"]) (Map.singleton "title" "emphasis")),
      testCase "root ADR 0470 I2: language overrides preserve absence and explicit empty values" $ do
        value <- declaration "[bibliography.styles.mine]\ncitation-delimiter = '; '\ncitation-mode = 'numeric'\ncitation = []\ncitation-sort = 'written'\nsort = []\nhanging-indent = '0pt'\nyear-suffix = false\npage-range = 'full'\nrange-delimiter = '–'\n[bibliography.styles.mine.languages.ja]\ncitation-delimiter = ''\nsort = []\n"
        Bib.bsCitationDelimiter value @?= Just "; "
        case Map.lookup "ja" (Bib.bsLanguages value) of
          Just override -> do
            Bib.bsCitationDelimiter override @?= Just ""
            Bib.bsSort override @?= Just []
            Bib.bsCitationMode override @?= Nothing
          Nothing -> assertFailure "missing language override",
      testCase "root ADR 0470 I7: a missing selected style reports G03303" $
        codes "[bibliography]\nstyle = 'missing'\n" @?= ["G03303"],
      testCase "root ADR 0470 I7: each malformed format value reports G03304" $
        codes "[bibliography.styles.mine]\ncitation = ['{typo}', '{typo}']\nsubsequent = ['{year:unknown}']\ncitation-mode = 'numeric'\ncitation-delimiter = ', '\ncitation-sort = 'written'\nsort = []\nhanging-indent = '0pt'\nyear-suffix = false\npage-range = 'full'\nrange-delimiter = '–'\n[bibliography.styles.mine.types.default]\npieces = ['{title']\n" @?= replicate 4 "G03304",
      testCase "root ADR 0470 I7: a malformed initial format reports G03304" $
        codes "[bibliography.styles.mine]\ncitation-mode = 'numeric'\ncitation = []\ncitation-delimiter = ', '\ncitation-sort = 'written'\nsort = []\nhanging-indent = '0pt'\nyear-suffix = false\npage-range = 'full'\nrange-delimiter = '–'\n[bibliography.styles.mine.names.author]\ninitial-format = '{unknown}'\n" @?= ["G03304"],
      testCase "root ADR 0470 I7: built-in style declarations cannot be overwritten" $
        codes "[bibliography.styles.ieee]\ncitation = ['{number}']\ncitation-mode = 'numeric'\ncitation-delimiter = ', '\ncitation-sort = 'written'\nsort = []\nhanging-indent = '0pt'\nyear-suffix = false\npage-range = 'full'\nrange-delimiter = '–'\n" @?= ["G03305"]
    ]
      <> [ testCase ("root ADR 0470 I2: built-in name " <> show name) $
             readable ("[bibliography]\nstyle = '" <> name <> "'\n")
         | name <- ["golem", "ieee", "vancouver", "sist02", "unified-linguistics", "chicago-notes-bibliography", "chicago-author-date", "apa"]
         ]
      <> [ testCase ("root ADR 0480 I2: explicit locator position " <> show (label, position)) $
             mapM_
               (\delimiter -> readable (locatorDeclaration <> "locator-positions={" <> label <> "='" <> position <> "'}\nlocator-delimiters={" <> label <> "='" <> delimiter <> "'}\n"))
               ["", " ", " | "]
         | label <- Bib.bibliographyLocatorNames,
           position <- ["before", "after"]
         ]
      <> [ testCase "root ADR 0480 I2: locator overrides use the same explicit keys" $
             readable (locatorDeclaration <> "locator-positions={page='before'}\nlocator-delimiters={page=' '}\n[bibliography.styles.mine.languages.ja]\nlocator-positions={page='after'}\nlocator-delimiters={page=''}\n"),
           testCase "root ADR 0480 I2, root ADR 0547 I2: invalid locator settings report G03006, unknown keys G03136, wrong types G03142" $
             mapM_
               (\(setting, c) -> codes (locatorDeclaration <> setting <> "\n") @?= [c])
               [("locator-positions={unknown='before'}", "G03136"), ("locator-positions={page='middle'}", "G03006"), ("locator-positions={page=true}", "G03142"), ("locator-delimiters={unknown=''}", "G03136"), ("locator-delimiters={page=false}", "G03142")]
         ]
      <> [ testCase "root ADR 0480 I3: type tables accept every citation template and explicit empty arrays" $
             mapM_ (\template -> readable (locatorDeclaration <> "[bibliography.styles.mine.types.book]\npieces=[]\ncitation=" <> template <> "\ncitation-year=" <> template <> "\nsubsequent=" <> template <> "\n")) ["[]", "['{title}']"],
           testCase "root ADR 0480 I3: a partial language type inherits its mandatory pieces" $
             readable (locatorDeclaration <> "[bibliography.styles.mine.types.book]\npieces=[]\ncitation=['base']\n[bibliography.styles.mine.languages.ja.types.book]\ncitation=['Japanese']\ncitation-year=[]\nsubsequent=[]\n"),
           testCase "root ADR 0480 I3: type templates retain explicit empty arrays including subsequent" $ do
             value <- declaration (locatorDeclaration <> "[bibliography.styles.mine.types.book]\npieces=[]\ncitation=['book']\ncitation-year=[]\nsubsequent=['short']\n")
             Map.lookup "book" (Bib.bsTypeCitations value) @?= Just (Bib.BibliographyTypeCitations (Just ["book"]) (Just []) (Just ["short"]))
             Map.lookup "book" (Bib.bsTypes value) @?= Just (Bib.BibliographyType (Just []) Map.empty),
           testCase "root ADR 0480 I3, root ADR 0547 I2, I3: typed templates do not replace mandatory global templates (G03166)" $ do
             codes (T.replace "citation=[]\n" "" locatorDeclaration <> "[bibliography.styles.mine.types.book]\npieces=[]\ncitation=[]\n") @?= ["G03166"]
             codes (T.replace "citation-mode='numeric'" "citation-mode='author-year'" locatorDeclaration <> "[bibliography.styles.mine.types.book]\npieces=[]\ncitation-year=[]\n") @?= ["G03166"],
           testCase "root ADR 0480 I3, root ADR 0547 I2, I3: citation-only type declarations still require pieces (G03166)" $
             codes (locatorDeclaration <> "[bibliography.styles.mine.types.book]\ncitation=[]\n") @?= ["G03166"],
           testCase "root ADR 0480 I3: every unused type citation template is syntax checked" $
             mapM_ (\key -> codes (locatorDeclaration <> "[bibliography.styles.mine.types.unused]\npieces=[]\n" <> key <> "=['{typo}']\n") @?= ["G03304"]) ["citation", "citation-year", "subsequent"],
           testCase "root ADR 0480 I3: unused type citation templates require their short names" $
             mapM_
               ( \key -> case parseStyle (FileId 0) (locatorDeclaration <> "[bibliography.styles.mine.types.unused]\npieces=[]\n" <> key <> "=['{author}']\n") of
                   Right _ -> assertFailure "missing short-name declarations were accepted"
                   Left diagnostics -> assertBool (show diagnostics) (any (\d -> "names.short.delimiter" `T.isInfixOf` diagMessage d) diagnostics)
               )
               ["citation", "citation-year", "subsequent"]
         ]
      <> [ testCase "root ADR 0480 I4: author-year citation order accepts an explicit empty author separator" $
             readable (T.replace "citation-sort='written'" "citation-sort='author-year'" locatorDeclaration <> "[bibliography.styles.mine.names.author]\npart-delimiter=''\n")
         ]
      <> [ testCase ("root ADR 0470 I7, root ADR 0547 I2: invalid declaration value " <> show value) $
             codes ("[bibliography.styles.mine]\n" <> value <> "\n") @?= [code]
         | (value, code) <- [("citation-mode = 'unknown'", "G03006"), ("citation = 'wrong'", "G03142"), ("citation-sort = 'author'", "G03006"), ("note-channel = 'sidenote'", "G03006"), ("sort = ['unknown']", "G03006"), ("hanging-indent = '-1pt'", "G03143"), ("months = ['Jan.']", "G03006"), ("unknown = true", "G03136")]
         ]
      <> [ testCase ("root ADR 0470 I7, root ADR 0547 I2: invalid name option " <> show value) $
             codes ("[bibliography.styles.mine.names.author]\n" <> value <> "\n") @?= [code]
         | (value, code) <- [("order = 'unknown'", "G03006"), ("max = -1", "G03143"), ("max = 2147483648", "G03143"), ("max = 1.5", "G03142"), ("initials = 'yes'", "G03142"), ("label = ['ed.', 'eds.']", "G03136")]
         ]

readable :: Text -> Assertion
readable input = case parseStyle (FileId 0) input of
  Right _ -> pure ()
  Left ds -> assertFailure (show ds)

codes :: Text -> [Text]
codes input = case parseStyle (FileId 0) input of
  Right _ -> []
  Left ds -> [code | d <- ds, let DiagnosticCode code = diagCode d]

declaration :: Text -> IO (Bib.BibliographyStyle Dim)
declaration input = case parseStyle (FileId 0) input of
  Right style -> maybe (assertFailure "missing declaration" >> fail "missing declaration") pure (Map.lookup "mine" (Bib.bibStyles (stBibliography style)))
  Left diagnostics -> assertFailure (show diagnostics) >> fail "declaration did not read"

locatorDeclaration :: Text
locatorDeclaration = "[bibliography.styles.mine]\ncitation-mode='numeric'\ncitation=[]\ncitation-delimiter=''\ncitation-sort='written'\nsort=[]\nhanging-indent='0pt'\nyear-suffix=false\npage-range='full'\nrange-delimiter='–'\n"
