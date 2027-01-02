{- | Tagged PDF, and PDF/A-2a and PDF/UA-1 for the books that declare them
(docs/adr ADR 0183): the checks of a declared book, and the catalog and
XMP of the PDF.
-}
module TaggedPdfSpec (taggedPdfTests, fixtureBooks, prepareFixtureBook) where

import Control.Monad (filterM, forM_, replicateM, unless, when)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isSpace)
import Data.List (isInfixOf, isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe, maybeToList)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Pdf (LeafId (..), StructElem (..), StructKid (..), StructType (..), orphanLeaves, structElem)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (orphanErrors)
import Support
import System.Directory (copyFile, createDirectoryIfMissing, doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty hiding (after)
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit

-- | A manifest with [targets.pdf] of the keys given, and HTML and plain text.
declaredManifest :: T.Text -> T.Text -> T.Text
declaredManifest language keys = manifestToml testManifest {tmLanguage = language, tmTargets = ["html", "text"]} <> "\n[targets.pdf]\n" <> keys

-- | The style with an output intent, and its profile.
intentStyle :: BS.ByteString
intentStyle = horizontalStyle <> "\n[color]\nintent = \"x.icc\"\n"

intentFiles :: [(FilePath, BS.ByteString)]
intentFiles = [("x.icc", "fake profile")]

-- | What a build of a one-chapter project wrote, and its diagnostics.
data Declared = Declared
  { dDiagnostics :: [Diagnostic],
    dWritten :: [FilePath],
    dManifest :: T.Text
  }

buildDeclared :: Profile -> T.Text -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO Declared
buildDeclared profile manifest style source files = withSystemTempDirectory "golem-tagged" $ \tmp -> do
  writeProject tmp (TE.encodeUtf8 manifest) style source files
  r <- build (defaultOptions tmp) {optFonts = fakeProvider, optProfile = profile}
  pure (Declared (brDiagnostics r) [drop (length tmp + 1) p | p <- brWritten r] manifest)

errorsOf :: Declared -> [T.Text]
errorsOf = codesOf . filter isError . dDiagnostics

hasPdf :: Declared -> Bool
hasPdf = any (".pdf" `isSuffixOf`) . dWritten

-- | The byte offset of the first occurrence of a text in another.
offsetOf :: T.Text -> T.Text -> Int
offsetOf needle hay = BS.length (TE.encodeUtf8 (fst (T.breakOn needle hay)))

{- | The structure tree of the PDF of a copy of a fixture, read from its
bytes ('builtStructure'), with the fonts
of the other fixtures as fonts/ja.otf and fonts/latin.otf where it has
none, and its style and manifest replaced by the files given.
-}
fixtureStructure :: FilePath -> Maybe FilePath -> Maybe FilePath -> IO T.Text
fixtureStructure name style manifest = withSystemTempDirectory "golem-structure" $ \tmp -> do
  copyTree (bookDir name) tmp
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "fonts/ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
  -- a style of the fixture, or the page of the PDF of the sample (OutputGoldenSpec) with the fonts for code
  case style of
    Just "pdf-style" -> do
      st <- BS.readFile "../../scripts/determinism/pdf-style.toml"
      BS.writeFile (tmp </> "style.toml") (st <> "\n[fonts.code]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n")
    Just f -> copyFile (tmp </> f) (tmp </> "style.toml")
    Nothing -> pure ()
  mapM_ (\f -> copyFile (tmp </> f) (tmp </> "manifest.toml")) manifest
  r <- builtStructure (defaultOptions tmp)
  either (\ds -> assertFailure (show (map diagCode ds)) >> pure "") pure r

{- | The golden of the structure tree of a fixture (docs/adr ADR 0183), the
tree read from the bytes of its PDF (root ADR 0495 I4).
-}
structureGolden :: String -> FilePath -> Maybe FilePath -> Maybe FilePath -> TestTree
structureGolden goldenName name style manifest = goldenVsString ("root ADR 0183, root ADR 0495 I4: " <> goldenName) ("test/golden/" <> goldenName) (BL.fromStrict . TE.encodeUtf8 <$> fixtureStructure name style manifest)

-- | The structure tree of the PDF of a one-chapter project, read from its bytes ('builtStructure').
miniStructure :: BS.ByteString -> T.Text -> IO T.Text
miniStructure style source = miniStructureWith style source []

-- | 'miniStructure' with the files given.
miniStructureWith :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO T.Text
miniStructureWith style source files = withSystemTempDirectory "golem-structure" $ \tmp -> do
  writeProject tmp miniManifest style source files
  r <- builtStructure (defaultOptions tmp) {optFonts = fakeProvider}
  either (\ds -> assertFailure (show (map diagCode ds)) >> pure "") pure r

{- | The text of each leaf of the PDF of a copy of a fixture, as
'fixtureStructure' makes it, read from its bytes in the order of the
structure tree ('pdfLeafRuns'), and the text of each leaf in the order of
the text of its boxes, from test/golden/leaf-texts-NAME.txt: a line for
each leaf, empty for a leaf of no glyph (an image) (docs/adr ADR 0227, R1;
root ADR 0495). The goldens were made from the texts that golem-typeset
gave for the leaves before root ADR 0495; a changed or new fixture has its
golden checked and written by hand. The readings of ruby, artifacts since
root ADR 0888, were taken out of them.
-}
fixtureLeafTexts :: FilePath -> IO ([T.Text], [T.Text])
fixtureLeafTexts name = withSystemTempDirectory "golem-structure" $ \tmp -> do
  copyTree (bookDir name) tmp
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "fonts/ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
  pdf <- builtPdf (defaultOptions tmp) >>= either (\ds -> assertFailure (show (map diagCode ds)) >> pure "") pure
  expected <- T.lines . TE.decodeUtf8 <$> BS.readFile ("test/golden/leaf-texts-" <> name <> ".txt")
  pure (pdfLeafRuns pdf, expected)

-- | The style of the tests of the order of the glyphs of a box: a Latin face of its own, and synthetic bold on the Japanese side only.
orderStyle :: BS.ByteString
orderStyle = horizontal30 (fakeBody <> "\n[fonts.wide]\nlatin = \"fonts/w.otf\"\n\n[character-styles.lat]\nfont = \"wide\"\n\n[character-styles.lb]\nfont = \"wide\"\nsynthetic-bold = true\n")

-- | The lines of a structure tree without their indentation.
treeLines :: T.Text -> [T.Text]
treeLines = map T.strip . T.lines

{- | The lines inside the first RB of a structure tree, without their
indentation (docs/adr/0360), and the reading of the RT after it: its
ActualText, or the lines inside it.
-}
rubyParts :: T.Text -> ([T.Text], [T.Text])
rubyParts t =
  let indented = [(T.length (T.takeWhile (== ' ') l), T.strip l) | l <- T.lines t]
      inside name ls = case dropWhile ((/= name) . T.takeWhile (/= ' ') . snd) ls of
        (d, own) : xs -> let (kids, after) = span ((> d) . fst) xs in (maybeToList (T.stripPrefix (name <> " ActualText=") own) <> map snd kids, after)
        [] -> ([], [])
      (base, rest) = inside "RB" indented
   in (base, fst (inside "RT" rest))

-- | The text of a text line of a structure tree.
quoted :: T.Text -> Maybe T.Text
quoted l = T.stripPrefix "\"" l >>= T.stripSuffix "\""

-- | The parts of a ruby base in the tests of docs/adr/0360: what is written, and the text it draws.
baseParts :: [(T.Text, T.Text)]
baseParts = [("字", "字"), ("[ref-number a]", "1"), ("[ref-title b]", "二章")]

{- | The lines inside the last P of a structure tree, each with its depth
below the P, for the tests of docs/adr/0393.
-}
lastParagraph :: T.Text -> [(Int, T.Text)]
lastParagraph t =
  let indented = [(T.length (T.takeWhile (== ' ') l) `div` 2, T.strip l) | l <- T.lines t]
      starts = [i | (i, (_, l)) <- zip [0 :: Int ..] indented, l == "P"]
   in case reverse starts of
        i : _ ->
          let d = fst (indented !! i)
           in [(d' - d - 1, l) | (d', l) <- takeWhile ((> d) . fst) (drop (i + 1) indented)]
        [] -> []

-- | A one-chapter source of the tests of docs/adr/0393: two labelled headings, then a paragraph of the ruby given.
labelledRuby :: T.Text -> T.Text
labelledRuby ruby = "@label a\n# 一章\n\n@label b\n# 二章\n\n" <> ruby <> "。\n"

{- | The tables of contents set by hand (root ADR 0850): a book of two
chapters and a section, and its table with the body given.
-}
tocBook :: T.Text -> T.Text
tocBook body =
  "@toc\n:::\n"
    <> body
    <> ":::\n\n@label a\n# 一章\n本文。\n\n@label b\n## 二節\n本文。\n\n@label c\n# 三章\n本文。\n"

tocByHandTests :: [TestTree]
tocByHandTests =
  [ testCase "root ADR 0850 I6: every paragraph at the top of the body with [ref-title] or [ref-page] is a TOCI holding a P, those next to each other in one TOC" $
      forM_ bodies $ \(name, body, tocs, entries) -> do
        t <- treeLines <$> miniStructure horizontalStyle (tocBook body)
        (name, count "TOC" t, count "TOCI" t) @?= (name, tocs, entries)
        -- each TOCI holds one P and nothing else before it
        assertBool name (and [next == "P" | (l, next) <- zip t (drop 1 t), l == "TOCI"]),
    testCase "root ADR 0850 I6: the references of an entry stay a Reference with a Link in its P" $ do
      t <- treeLines <$> miniStructure horizontalStyle (tocBook "[ref-title a][fill][ref-page a]\n")
      take 4 (dropWhile (/= "TOC") t) @?= ["TOC", "TOCI", "P", "Reference"]
      count "Reference" t @?= 2,
    testCase "root ADR 0850: a page break in the body turns the page" $ do
      let lineOf b = treeLines <$> miniStructure horizontalStyle (tocBook b)
      t <- lineOf "[ref-title a][ref-title b]\n\n@page-break\n\n[ref-title c]\n"
      (count "TOC" t, count "TOCI" t) @?= (1, 2)
  ]
  where
    count name = length . filter (== name)
    -- the body, and how many TOC and TOCI it gives
    bodies =
      [ ("no reference", "一章。\n", 0, 0),
        ("three entries", "[ref-title a]\n\n[ref-page b]\n\n[ref-title c][ref-page c]\n", 1, 3),
        ("three headings in one paragraph", "[ref-title a]／[ref-title b]／[ref-title c]\n", 1, 1),
        ("a paragraph between two entries", "[ref-title a][ref-title b]\n\n後半。\n\n[ref-title c]\n", 2, 2),
        ("a number alone", "[ref-number a]\n", 0, 0),
        ("a list", "- [ref-title a]\n- [ref-title b]\n", 0, 0)
      ]

structureTests :: [TestTree]
structureTests =
  [ structureGolden "structure-sample.txt" "sample" (Just "pdf-style") Nothing,
    structureGolden "structure-kanikosen.txt" "kanikosen" Nothing Nothing,
    structureGolden "structure-conformance-horizontal.txt" "conformance" Nothing Nothing,
    structureGolden "structure-conformance-vertical.txt" "conformance" (Just "style-vertical.toml") (Just "manifest-vertical.toml"),
    -- docs/adr ADR 0187
    structureGolden "structure-languages.txt" "languages" Nothing Nothing,
    -- docs/adr ADR 0227
    testCase "R1, root ADR 0495 I4: the glyphs of a box of two faces and of synthetic bold are drawn in the order of its text" $ do
      t <- miniStructureWith orderStyle "前[style lat: “a—b”]と[lang ja: [style lat: “Hello”]]と[style lb: “Hello”]、[style lb: x“y”z]。\n" fakeFontFiles
      assertBool (T.unpack t) ("“a—b”" `T.isInfixOf` t)
      length (T.breakOnAll "“Hello”" t) @?= 2
      assertBool (T.unpack t) ("x“y”z" `T.isInfixOf` t),
    testCase "R1, root ADR 0495 I3: each leaf of the fixtures languages, complex-horizontal and complex-vertical draws in the PDF the glyphs of its golden, in the order of its text" $
      forM_ ["languages", "complex-horizontal", "complex-vertical"] $ \name -> do
        (drawn, expected) <- fixtureLeafTexts name
        let bare = T.filter (not . isSpace)
        assertEqual name (length expected) (length drawn)
        assertEqual name [] [(d, e) | (d, e) <- zip drawn expected, not (T.null e), bare d /= bare e],
    testCase "root ADR 0495 I4: a language span is a Span of its /Lang; a block with @lang has it on its own element" $ do
      t <- treeLines <$> miniStructure horizontalStyle "本文[lang fr: x]。\n\n@lang en\nText.\n\n@lang en\n- a\n- b\n\n@lang en\n:::\nOne.\n\nTwo.\n:::\n"
      assertBool (show t) ("Span Lang=fr" `elem` t)
      [l | l <- t, "P Lang=" `T.isPrefixOf` l] @?= ["P Lang=en", "P Lang=en", "P Lang=en"]
      [l | l <- t, "L " `T.isPrefixOf` l] @?= ["L Lang=en /List /ListNumbering /Disc"]
      -- the items of the list take its language from it
      length [l | l <- t, "LI" `T.isPrefixOf` l, "Lang" `T.isInfixOf` l] @?= 0,
    testCase "root ADR 0495 I4: a book without [lang] and @lang has no /Lang in its tree" $ do
      t <- fixtureStructure "conformance" Nothing Nothing
      assertBool "no Lang" (not ("Lang=" `T.isInfixOf` t)),
    testCase "root ADR 0495 I4: the elements of each kind of block and inline of the conformance fixture" $ do
      h <- treeLines <$> fixtureStructure "conformance" Nothing Nothing
      let has t = assertBool (T.unpack t) (t `elem` h)
          hasPrefix t = assertBool (T.unpack t) (any (t `T.isPrefixOf`) h)
      mapM_ has ["Document", "TOC", "TOCI", "H1", "H2", "H3", "P", "Ruby", "RB", "Reference", "Code", "LI", "Lbl", "LBody", "Table", "TR", "TD", "Div", "Caption", "Index", "BibEntry"]
      mapM_ hasPrefix ["RT ActualText=", "L /List /ListNumbering /Disc", "L /List /ListNumbering /Decimal", "L /List /ListNumbering /None", "TH /Table /Scope /Column", "Note ID=note-1", "Note ID=note-2"],
    testCase "root ADR 0495 I4: a vertical book's Document has WritingMode TbRl; a horizontal one's has none" $ do
      v <- fixtureStructure "conformance" (Just "style-vertical.toml") (Just "manifest-vertical.toml")
      take 1 (T.lines v) @?= ["Document /Layout /WritingMode /TbRl"]
      h <- miniStructure horizontalStyle "本文。\n"
      take 1 (T.lines h) @?= ["Document"],
    testCase "root ADR 0888 I1, root ADR 0495 I4: a ruby is RB then RT, the RT the reading" $ do
      t <- treeLines <$> miniStructure horizontalStyle "前[ruby かんじ: 漢字]後。\n"
      let after = drop 1 (dropWhile (/= "Ruby") t)
      take 3 after @?= ["RB", "\"漢字\"", "RT ActualText=\"かんじ\""],
    -- docs/adr/0360: the references in a ruby base are References under its RB
    testCase "ADR 0360 I1, root ADR 0495 I4: inv1_ruby_base_references_property: the RB holds one Reference per valid reference of the base, in source order" $
      forM_ (concatMap (`replicateM` baseParts) [0 .. 3]) $ \parts -> do
        let source = "@label a\n# 一章\n\n@label b\n# 二章\n\n[ruby よみ: 前" <> T.concat (map fst parts) <> "後]。\n"
        (base, reading) <- rubyParts <$> miniStructure horizontalStyle source
        assertEqual (T.unpack source) (length (filter (/= "字") (map fst parts))) (length (filter (== "Reference") base))
        -- each character of the base is drawn once, in the order of the base; the reading is not in the RB
        assertEqual (T.unpack source) ("前" <> T.concat (map snd parts) <> "後") (T.concat (mapMaybe quoted base))
        assertEqual (T.unpack source) ["\"よみ\""] reading,
    testCase "ADR 0360 I1, root ADR 0495 I4: inv1_ruby_base_references_case_1: a base without references has no Reference" $ do
      (base, reading) <- rubyParts <$> miniStructure horizontalStyle "[ruby かんじ: 漢字]。\n"
      base @?= ["\"漢字\""]
      reading @?= ["\"かんじ\""],
    testCase "ADR 0360 I1, root ADR 0495 I4: inv1_ruby_base_references_case_2: two adjacent references in a base are two References in source order" $ do
      let source = "@label a\n# 一章\n\n@label b\n# 二章\n\n[ruby よみ: 前[ref-title a][ref-title b]後]。\n"
      (base, reading) <- rubyParts <$> miniStructure horizontalStyle source
      filter (\l -> l == "Reference" || "\"" `T.isPrefixOf` l) base @?= ["\"前\"", "Reference", "\"一章\"", "Reference", "\"二章\"", "\"後\""]
      reading @?= ["\"よみ\""],
    -- docs/adr/0393: a reference in a segment without a reading is a Reference outside the Ruby
    testCase "ADR 0393 I1, root ADR 0495 I4: inv1_ruby_references_case_1: a title in a segment without a reading after one with a reading is a Reference after the Ruby" $ do
      p <- lastParagraph <$> miniStructure horizontalStyle (labelledRuby "[ruby まえ: 前][ref-title a]後")
      p @?= [(0, "Ruby"), (1, "RB"), (2, "\"前\""), (1, "RT ActualText=\"まえ\""), (0, "Reference"), (1, "Link"), (2, "\"一章\""), (2, "OBJR 1"), (0, "\"後。\"")],
    testCase "root ADR 0379 I1, root ADR 0393 I2, root ADR 0495 I4: partial readings keep unread references outside Ruby even beside a long reading" $ do
      p <- lastParagraph <$> miniStructure horizontalStyle (labelledRuby "[ruby まえまえまえまえまえ: 前][ref-title a]後")
      p @?= [(0, "Ruby"), (1, "RB"), (2, "\"前\""), (1, "RT ActualText=\"まえまえまえまえまえ\""), (0, "Reference"), (1, "Link"), (2, "\"一章\""), (2, "OBJR 1"), (0, "\"後。\"")],
    testCase "ADR 0393 I2, root ADR 0495 I4: inv2_ruby_references_case_2: a number in the first segment without a reading is a Reference before the Ruby" $ do
      p <- lastParagraph <$> miniStructure horizontalStyle (labelledRuby "[ref-number a][ruby あと: 後]")
      p @?= [(0, "Reference"), (1, "Link"), (2, "\"1\""), (2, "OBJR 1"), (0, "Ruby"), (1, "RB"), (2, "\"後\""), (1, "RT ActualText=\"あと\""), (0, "\"。\"")],
    testCase "ADR 0393 I3, root ADR 0495 I4: inv3_ruby_references_case_3: a title in a segment with a reading stays a Reference under its RB" $ do
      p <- lastParagraph <$> miniStructure horizontalStyle (labelledRuby "[ruby まえ: 前][ruby えー: [ref-title a]]")
      p @?= [(0, "Ruby"), (1, "RB"), (2, "\"前\""), (1, "RT ActualText=\"まえ\""), (0, "Ruby"), (1, "RB"), (2, "Reference"), (3, "Link"), (4, "\"一章\""), (4, "OBJR 1"), (1, "RT ActualText=\"えー\""), (0, "\"。\"")],
    testCase "ADR 0393 I1, root ADR 0495 I4: inv1_ruby_references_case_4: two references in a segment without a reading are two References in source order" $ do
      p <- lastParagraph <$> miniStructure horizontalStyle (labelledRuby "[ruby まえ: 前][ref-title a][ref-title b]")
      p @?= [(0, "Ruby"), (1, "RB"), (2, "\"前\""), (1, "RT ActualText=\"まえ\""), (0, "Reference"), (1, "Link"), (2, "\"一章\""), (2, "OBJR 1"), (0, "Reference"), (1, "Link"), (2, "\"二章\""), (2, "OBJR 1"), (0, "\"。\"")],
    testCase "ADR 0393 I1, root ADR 0495 I4: inv1_ruby_references_case_5: a ruby without references has no Reference" $ do
      p <- lastParagraph <$> miniStructure horizontalStyle (labelledRuby "[ruby まえ: 前]後")
      p @?= [(0, "Ruby"), (1, "RB"), (2, "\"前\""), (1, "RT ActualText=\"まえ\""), (0, "\"後。\"")],
    testCase "ADR 0393 I2, root ADR 0495 I4: inv2_ruby_references_case_6: under PDF/X-4 a reference in a segment without a reading is a Reference of a Span, without an annotation" $ do
      p <- lastParagraph <$> miniStructureWith intentStyle (labelledRuby "[ruby まえ: 前][ref-title a]後") intentFiles
      p @?= [(0, "Ruby"), (1, "RB"), (2, "\"前\""), (1, "RT ActualText=\"まえ\""), (0, "Reference"), (1, "Span"), (2, "\"一章\""), (0, "\"後。\"")],
    testCase "root ADR 0495 I4: a Note follows the lbl Reference of its mark; their IDs are one each" $ do
      t <- treeLines <$> miniStructure horizontalStyle "前[note: 一。]中[note: 二。]後。\n"
      let refs = [i | (i, l) <- zip [0 :: Int ..] t, l == "Reference"]
          notes = [i | (i, l) <- zip [0 :: Int ..] t, "Note" `T.isPrefixOf` l]
      length refs @?= 2
      [n > r | (r, n) <- zip refs notes] @?= [True, True]
      [l | l <- t, "Note" `T.isPrefixOf` l] @?= ["Note ID=note-1", "Note ID=note-2"],
    testCase "root ADR 0875 I5: the Note of a note in a note is after its mark in the P of the outer one, with its text in its Lbl and its P" $ do
      let fromNote = dropWhile (/= "    Note ID=note-1") . T.lines
      foot <- fromNote <$> miniStructure horizontalStyle "前[note: 外[note: 中]側]後。\n"
      foot
        @?= ["    Note ID=note-1", "      Lbl", "        Link", "          \"*1\"", "          OBJR 1", "      P", "        \"外\"", "        Reference", "          Link", "            \"*2\"", "            OBJR 1", "        Note ID=note-2", "          Lbl", "            Link", "              \"*2\"", "              OBJR 1", "          P", "            \"中\"", "        \"側\"", "    \"後。\""]
      side <- fromNote <$> miniStructure sidenoteStyle "前[sidenote: 外[sidenote: 中]側]後。\n"
      side
        @?= ["    Note ID=note-1", "      Lbl", "        \"1\"", "      P", "        \"外\"", "        Reference", "          \"2\"", "        Note ID=note-2", "          Lbl", "            \"2\"", "          P", "            \"中\"", "        \"側\"", "    \"後。\""],
    testCase "root ADR 0495 I4: running heads, folios, rules and the marks of kenten are not leaves" $ do
      -- the running head of the conformance fixture is the short title of its chapter, a heading once in the tree
      t <- T.lines <$> fixtureStructure "conformance" Nothing Nothing
      length [l | l <- t, "見出しと段落" `T.isInfixOf` l] @?= 2
      -- the folios: no leaf of a number alone but the cells of the table
      k <- miniStructure horizontalStyle "[kenten: 強調]の字。\n"
      assertBool (T.unpack k) ("\"強調の字。\"" `T.isInfixOf` k)
      assertBool (T.unpack k) (not (T.any (`elem` ("\xFE45\x2022" :: String)) k)),
    testCase "root ADR 0495 I4: the header row of a table on its second page is an artifact: the header text is a leaf once" $ do
      let rows = T.concat ["| " <> T.pack (show k) <> " | 行 |\n" | k <- [1 .. 40 :: Int]]
      t <- miniStructure horizontalStyle ("| 見出しの列 | 二 |\n|---|---|\n" <> rows)
      length (filter ("見出しの列" `isInfixOf`) (map T.unpack (T.lines t))) @?= 1
  ]

taggedPdfTests :: TestTree
taggedPdfTests =
  testGroup
    "tagged PDF, PDF/A-2a and PDF/UA-1 (docs/adr ADR 0183)"
    $ structureTests
      <> tocByHandTests
      <> orphanTests
      <> [ testCase "pdfa = \"2a\" without [color] intent is G03113 at the value, with no PDF but HTML and plain text, in dev and prod" $
             mapM_
               ( \profile -> do
                   d <- buildDeclared profile (declaredManifest "ja" "pdfa = \"2a\"\n") horizontalStyle "本文。\n" []
                   errorsOf d @?= ["G03113"]
                   [(diagMessage x, spanStart (diagSpan x)) | x <- dDiagnostics d, diagCode x == DiagnosticCode "G03113"]
                     @?= [("PDF/A には [color] の intent が要ります", offsetOf "\"2a\"" (dManifest d))]
                   hasPdf d @?= False
                   assertBool (show (dWritten d)) (any (".html" `isSuffixOf`) (dWritten d))
                   assertBool (show (dWritten d)) (any (".txt" `isSuffixOf`) (dWritten d))
               )
               [Dev, Prod],
           testCase "pdfua = \"1\" alone needs no output intent" $ do
             d <- buildDeclared Dev (declaredManifest "ja" "pdfua = \"1\"\n") horizontalStyle "本文。\n" []
             errorsOf d @?= []
             hasPdf d @?= True,
           testCase "L2: G03119 has the same position for every target and profile (Golem ADR 0324)" $
             forM_ [Dev, Prod] $ \profile ->
               forM_ [("pdf", ""), ("pdf", "pdfa = \"2a\""), ("pdf", "pdfua = \"1\""), ("html", ""), ("epub", ""), ("text", "")] $ \(target, keys) ->
                 withSystemTempDirectory "golem-language" $ \tmp -> do
                   let manifest = manifestToml testManifest {tmLanguage = "ja_JP", tmTargets = [target]} <> keys
                   writeProject tmp (TE.encodeUtf8 manifest) horizontalStyle "本文。\n" []
                   forM_ [False, True] $ \checkOnly -> do
                     r <- build (defaultOptions tmp) {optFonts = fakeProvider, optProfile = profile, optCheckOnly = checkOnly}
                     [(diagCode d, diagMessage d, spanStart (diagSpan d)) | d <- brDiagnostics r, isError d]
                       @?= [(DiagnosticCode "G03119", "language を言語のタグの形で書きます: ja_JP", offsetOf "\"ja_JP\"" manifest)]
                     brWritten r @?= [],
           testCase "with pdfua a heading two levels deeper, and a first heading not of level 1, are G07103 at the heading" $ do
             let source = "# 一\n\n本文。\n\n### 三\n"
             d <- buildDeclared Dev (declaredManifest "ja" "pdfua = \"1\"\n") horizontalStyle source []
             errorsOf d @?= ["G07103"]
             [(diagMessage x, spanStart (diagSpan x)) | x <- dDiagnostics d, diagCode x == DiagnosticCode "G07103"]
               @?= [("PDF/UA では見出しの段を飛ばせません: 1 から 3", offsetOf "### 三" source)]
             hasPdf d @?= False
             e <- buildDeclared Dev (declaredManifest "ja" "pdfua = \"1\"\n") horizontalStyle "## 二\n" []
             [(diagMessage x, spanStart (diagSpan x)) | x <- dDiagnostics e, diagCode x == DiagnosticCode "G07103"]
               @?= [("PDF/UA では見出しの段を飛ばせません: 0 から 2", 0)],
           testCase "with pdfua a heading may go back any number of levels" $ do
             d <- buildDeclared Dev (declaredManifest "ja" "pdfua = \"1\"\n") horizontalStyle "# 一\n\n## 二\n\n### 三\n\n# 四\n" []
             errorsOf d @?= [],
           testCase "with pdfa a character of the private use area is G07104 at its text" $ do
             let source = "本文\xE000。\n"
             d <- buildDeclared Dev (declaredManifest "ja" "pdfa = \"2a\"\n") intentStyle source intentFiles
             errorsOf d @?= ["G07104"]
             [(diagMessage x, spanFile (diagSpan x) /= FileId 0) | x <- dDiagnostics d, diagCode x == DiagnosticCode "G07104"]
               @?= [("PDF/A-2a の PDF に私用領域の字は書けません: U+E000", True)]
             hasPdf d @?= False
             e <- buildDeclared Dev (declaredManifest "ja" "pdfua = \"1\"\n") horizontalStyle source []
             errorsOf e @?= [],
           testCase "golem-pdf ADR 0016 A3: preflight reports the clause and object for an invalid output intent" $
             withSystemTempDirectory "golem-tagged" $ \tmp -> do
               writeProject tmp (TE.encodeUtf8 (declaredManifest "ja" "pdfa = \"2a\"\npdfua = \"1\"\n")) intentStyle "# 一\n\n本文。\n" intentFiles
               p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
               let problems = [diagFacts d | d <- prDiagnostics p, diagCode d == DiagnosticCode "G09014"]
               assertBool (show problems) $
                 any (\facts -> lookup "iso-clause" facts == Just (FactText "6.4.2.1") && isJust (lookup "pdf-object" facts)) problems
         ]

{- | The G07107 of a structure tree broken by a function and the leaves
drawn, through the two functions of the check (docs/adr ADR 0216, root
ADR 0495): 'orphanLeaves' finds the leaves the tree lost and
'orphanErrors' places them, with the spans of the units and the start of
manifest.toml as the fallback.
-}
orphansOf :: (StructElem -> StructElem) -> StructElem -> [LeafId] -> Map.Map [Int] SrcSpan -> [Diagnostic]
orphansOf broken tree drawn units = orphanErrors (mkSpan (FileId 0) 0 0) units (orphanLeaves (broken tree) drawn)

-- | The tree without its last element under the Document.
withoutLast :: StructElem -> StructElem
withoutLast root = root {seKids = take (length (seKids root) - 1) (seKids root)}

-- | The tree without its Note elements, at every depth.
withoutNotes :: StructElem -> StructElem
withoutNotes e = e {seKids = [k' | k <- seKids e, Just k' <- [keep k]]}
  where
    keep = \case
      KidElem c | seType c == SNote -> Nothing
      KidElem c -> Just (KidElem (withoutNotes c))
      k -> Just k

-- | The message of G07107 for n orphans.
orphanMessage :: Int -> T.Text
orphanMessage n = "構造の木にない内容を描きました（" <> T.pack (show n) <> " か所）。Golem の誤りです。この入力を添えて報告してください"

{- | The fixtures of ../../examples/driver that are books, but the public-domain
books (BuildSpec builds them) and epub-forms, whose sample plugin is
loaded from a cache that only golem-driver-global-test can point
XDG_CACHE_HOME at (docs/adr ADR 0232); that suite builds it. The books of
samples/ that the tests build by name ('sampleBooks', root ADR 0716) are
fixture books too.
-}
fixtureBooks :: IO [FilePath]
fixtureBooks = do
  names <- listDirectory "../../examples/driver"
  examples <- filterM (\n -> doesFileExist ("../../examples/driver" </> n </> "manifest.toml")) (filter (`notElem` ["pd", "epub-forms"]) names)
  pure (examples <> sampleBooks)

orphanTests :: [TestTree]
orphanTests =
  [ testCase "G07107 S1 S2 S3 S4 (root ADR 0216, root ADR 0495 I3): a unit drawn but missing from the tree is one G07107 at the unit; the whole tree none, and a PDF in dev and prod, with and without pdfa and pdfua" $ do
      let source = "一つめ。\n\n二つめの段落。\n"
          cases =
            [ (declaredManifest "ja" "", horizontalStyle, []),
              (declaredManifest "ja" "pdfa = \"2a\"\n", intentStyle, intentFiles),
              (declaredManifest "ja" "pdfua = \"1\"\n", horizontalStyle, [])
            ]
      -- S1 and S4: the source as it is gives a PDF with no G07107, whatever the profile and the declarations
      forM_ [(p, c) | p <- [Dev, Prod], c <- cases] $ \(profile, (manifest, style, files)) -> do
        d <- buildDeclared profile manifest style source files
        errorsOf d @?= []
        hasPdf d @?= True
      -- S2 and S3: the tree of the two paragraphs without the second; the check takes no profile nor declaration (S4)
      let spanOf t = mkSpan (FileId 1) (offsetOf t source) (offsetOf t source + BS.length (TE.encodeUtf8 t))
          units = Map.fromList [([0, 0], spanOf "一つめ。"), ([0, 1], spanOf "二つめの段落。")]
          tree = structElem SDocument [KidElem (structElem SP [KidLeaf (LeafId [0, 0, 0, 0])]), KidElem (structElem SP [KidLeaf (LeafId [0, 1, 0, 0])])]
          drawn = [LeafId [0, 0, 0, 0], LeafId [0, 1, 0, 0]]
      orphansOf id tree drawn units @?= []
      [(diagCode d, diagSeverity d, diagSpan d, diagMessage d) | d <- orphansOf withoutLast tree drawn units]
        @?= [(DiagnosticCode "G07107", Error, spanOf "二つめの段落。", orphanMessage 1)],
    testCase "G07107 S2 S3 (root ADR 0216, root ADR 0495 I3): the body of a footnote missing from the tree is one G07107 at the note" $ do
      let source = "本文[note: 注の本文。]の後。\n"
          start = offsetOf "[note:" source
          end = offsetOf "の後" source
          note = LeafId [-8, 1, start, end, 0, 0]
          tree = structElem SDocument [KidElem (structElem SP [KidLeaf (LeafId [0, 0, 0, 0]), KidElem (structElem SNote [KidLeaf note])])]
      [(diagCode d, diagSpan d) | d <- orphansOf withoutNotes tree [LeafId [0, 0, 0, 0], note] Map.empty] @?= [(DiagnosticCode "G07107", mkSpan (FileId 1) start end)],
    testCase "G07107 S2 S3: the count is of the different leaves; a leaf of no place found is at the start of manifest.toml" $ do
      let manifestSpan = mkSpan (FileId 0) 0 0
          unitSpan = mkSpan (FileId 3) 10 20
          noteSpan = mkSpan (FileId 4) 5 9
          at = map (\d -> (diagCode d, diagSpan d, diagMessage d))
      at (orphanErrors manifestSpan (Map.fromList [([0, 2], unitSpan)]) []) @?= []
      at (orphanErrors manifestSpan (Map.fromList [([0, 2], unitSpan)]) [LeafId [0, 2, 0, 1], LeafId [0, 7, 0, 0]]) @?= [(DiagnosticCode "G07107", unitSpan, orphanMessage 2)]
      at (orphanErrors manifestSpan Map.empty [LeafId [-8, 4, 5, 9, 0, 1]]) @?= [(DiagnosticCode "G07107", noteSpan, orphanMessage 1)]
      at (orphanErrors manifestSpan Map.empty [LeafId [-9, 4, 5, 9, 1, 0]]) @?= [(DiagnosticCode "G07107", noteSpan, orphanMessage 1)]
      at (orphanErrors manifestSpan Map.empty [LeafId [0, 7, 0, 0]]) @?= [(DiagnosticCode "G07107", manifestSpan, orphanMessage 1)]
      at (orphanErrors manifestSpan Map.empty [LeafId []]) @?= [(DiagnosticCode "G07107", manifestSpan, orphanMessage 1)],
    testCase "G07107 S5: no fixture book draws content missing from its tree" $ do
      books <- fixtureBooks
      assertBool (show books) (length books >= 10)
      failures <- concat <$> mapM fixtureOrphans books
      failures @?= []
  ]

{- | Copies a fixture book into a directory as a book that builds to PDF:
with the fonts of the other fixtures as fonts/ja.otf and fonts/latin.otf,
the sample with the page of its PDF golden (OutputGoldenSpec) and a book
of no page with the page of 'horizontalStyle'. PlatesSpec builds the same
books (docs/adr ADR 0232, I9).
-}
prepareFixtureBook :: FilePath -> FilePath -> IO ()
prepareFixtureBook name tmp = do
  copyTree (bookDir name) tmp
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "fonts/ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
  when (name == "complex-vertical-multicol") $
    copyFile "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf" (tmp </> "fonts/var-latin.ttf")
  if name == "sample"
    then do
      st <- BS.readFile "../../scripts/determinism/pdf-style.toml"
      BS.writeFile (tmp </> "style.toml") (st <> "\n[fonts.code]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n")
    else do
      -- a book of no page (the fixtures of HTML and of functions) takes one with the fonts
      st <- BS.readFile (tmp </> "style.toml")
      unless ("[page]" `BS.isInfixOf` st) $
        BS.writeFile (tmp </> "style.toml") (st <> "\n" <> horizontalStyle <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n\n[fonts.code]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n")

-- | Builds a fixture book to PDF: what went wrong, if it gave G07107 or no PDF.
fixtureOrphans :: FilePath -> IO [String]
fixtureOrphans name = withSystemTempDirectory "golem-orphans" $ \tmp -> do
  prepareFixtureBook name tmp
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf]}
  let codes = map diagCode (brDiagnostics r)
  pure ([name <> ": " <> show codes | DiagnosticCode "G07107" `elem` codes || not (any (".pdf" `isSuffixOf`) (brWritten r))])
