{- | Tests of the EPUB packaging (golem-epub ADR 0001): the package
document and the navigation document over hand-built values (Small), and
the zip container written to a temporary directory (Medium).
-}
module PackageSpec (packageTests) where

import Codec.Archive.Zip
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (permutations, sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time.Calendar (fromGregorian)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Golem.Assemble (Book (..), SeparatorAppearance (..), SeparatorStroke (..), TocEntry (..))
import Golem.Doc.FigureWidth (FigureWidth (..))
import Golem.Doc.IR
import Golem.Epub
import Golem.Highlight (builtIn)
import Golem.Html
import Golem.Numerals.Notation (arabic)
import Golem.Syntax.Span
import System.Directory (createDirectoryIfMissing, setModificationTime)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | a.gm and b.gm, in that order.
fidA, fidB :: FileId
ft :: FileTable
(fidA, fidB, ft) =
  let (a, t1) = registerFile "a.gm" emptyFileTable
      (b, t2) = registerFile "b.gm" t1
   in (a, b, t2)

-- | A horizontal Japanese book with an ISBN, a title reading and one author.
cfg0 :: EpubConfig
cfg0 =
  EpubConfig
    { epIdentifier = "urn:isbn:9784000000000",
      epTitle = "書名",
      epTitleReading = Just "しょめい",
      epLanguage = "ja",
      epDate = fromGregorian 2026 10 11,
      epPublisher = Just "出版社",
      epCreators = [EpubCreator "著者" (Just "ちょしゃ") "aut"],
      epContributors = [],
      epVertical = False,
      epPageList = []
    }

-- | The lines of a document that start with a prefix.
linesWith :: Text -> Text -> [Text]
linesWith prefix = filter (T.isPrefixOf prefix) . T.lines

opf :: EpubConfig -> Text
opf cfg = packageDocumentWithProperties cfg [] [] ["a.xhtml", "b.xhtml"] ["style.css"]

-- | A book with a heading of each level, and the depth of its @toc (golem-epub ADR 0002).
threeLevels :: Maybe Int -> Book
threeLevels d = emptyBook {bookToc = [entry 1 fidA "c1" "章", entry 2 fidA "s1" "節", entry 3 fidA "t1" "項"], bookTocDepth = d}

emptyBook :: Book
emptyBook =
  Book
    { bookDocs = [Document fidA [], Document fidB []],
      bookHeadings = Map.empty,
      bookAnchors = Map.empty,
      bookFigures = Map.empty,
      bookListings = Map.empty,
      bookTables = Map.empty,
      bookToc = [],
      bookTocDepth = Nothing,
      bookIndexes = [],
      bookBibliographies = [],
      bookBibliographyEntries = Map.empty,
      bookBibliographyMarkup = [],
      bookFrameMarkup = Map.empty,
      bookBibliographyLabels = Map.empty,
      bookBibliographyHangingIndent = Nothing,
      bookCitationPieces = Map.empty,
      bookNoteCitationPieces = Map.empty,
      bookCiteMarks = Map.empty,
      bookLabels = Map.empty,
      bookReferenced = Set.empty,
      bookUnnamedPages = [],
      bookChapterOf = [],
      bookChannels = [],
      bookChannelDecls = Map.empty,
      bookTitleSeparators = Map.empty,
      bookTitleFormats = Map.empty,
      bookTheoremNameStyles = Map.empty,
      bookImages = Map.empty,
      bookDrawings = Map.empty,
      bookLinePictures = Map.empty,
      bookNumbering = Nothing,
      bookSeparators = Map.empty
    }

entry :: Int -> FileId -> Text -> Text -> TocEntry
entry l fid anchor title = TocEntry l Nothing [Text (mkSpan fid 0 1) title] anchor fid (mkSpan fid 0 1)

htmlConfig :: HtmlConfig
htmlConfig =
  HtmlConfig "書名" "ja" False Nothing "kanji" Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty noFace noFace Map.empty False "default" Map.empty FigCaptionBelow (Just FigCaptionStart) (WidthLength 0) FigCaptionStart Nothing Nothing True Map.empty False "center" "space-between" "center" Nothing RubyAdjacentJukugo 0 0 Set.empty False Nothing (HtmlCode Nothing Nothing Nothing "0.5em" Nothing "0.25pt" False Nothing Nothing Nothing Nothing Map.empty builtIn) Map.empty Map.empty arabic arabic True [] Map.empty Nothing Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Nothing Nothing False Nothing

-- | A face that sets neither a font nor a size.
noFace :: Face
noFace = Face Nothing Nothing

-- | The archive writeEpubWith writes for a book of two empty files.
written :: IO Archive
written = withSystemTempDirectory "golem-epub" $ \tmp -> do
  let out = tmp </> "book.epub"
  writeEpubWith (BS.readFile . (tmp </>)) out cfg0 ft emptyBook (renderXhtml htmlConfig ft emptyBook)
  -- read strictly: the directory is removed on return
  toArchive . BL.fromStrict <$> BS.readFile out

{- | Builds the same book in a fresh project root (a new temporary
directory each call), with the given modification time on the assets
and the assets in the given order, as an asset producer may list them.
Returns the root and the bytes of the EPUB (root ADR 0421).
-}
archiveBytes :: Integer -> [FilePath] -> IO (FilePath, BS.ByteString)
archiveBytes epoch names = withSystemTempDirectory "epub-project" $ \root -> do
  let site = (renderXhtml htmlConfig ft emptyBook) {siteAssets = [(name, name) | name <- names]}
      out = root </> "book.epub"
  mapM_
    ( \name -> do
        BS.writeFile (root </> name) (BS.pack (map (fromIntegral . fromEnum) name))
        setModificationTime (root </> name) (posixSecondsToUTCTime (fromInteger epoch))
    )
    names
  writeEpubWith (BS.readFile . (root </>)) out cfg0 ft emptyBook site
  -- read strictly: the directory is removed on return
  bytes <- BS.readFile out
  pure (root, bytes)

-- | The bytes do not contain the project root.
withoutRoot :: (FilePath, BS.ByteString) -> Assertion
withoutRoot (root, bytes) =
  assertBool ("the EPUB records " <> root) (not (BS.isInfixOf (BS.pack (map (fromIntegral . fromEnum) root)) bytes))

determinism :: TestTree
determinism =
  testGroup
    "root ADR 0421 (formerly Golem ADR 0361)"
    [ testCase "root ADR 0421 I1: inv1_epub_byte_determinism_property: the same book in other roots, at other times, with the assets in any order, is the same bytes" $ do
        let names = ["a.png", "b.png", "c.png"]
        expected <- archiveBytes 1000000000 names
        withoutRoot expected
        mapM_
          ( \order -> do
              actual <- archiveBytes 1700000000 order
              withoutRoot actual
              snd actual @?= snd expected
          )
          (permutations names),
      testCase "root ADR 0421 I1: inv1_epub_byte_determinism_case_1: the same book built in another directory is the same bytes" $ do
        expected <- archiveBytes 1000000000 ["a.png"]
        actual <- archiveBytes 1700000000 ["a.png"]
        assertBool "the roots differ" (fst actual /= fst expected)
        snd actual @?= snd expected,
      testCase "root ADR 0421 I1: inv1_epub_byte_determinism_case_2: only the order the assets are listed in differs, and the bytes are the same" $ do
        expected <- archiveBytes 1000000000 ["a.png", "b.png"]
        actual <- archiveBytes 1000000000 ["b.png", "a.png"]
        snd actual @?= snd expected
    ]

{- | A site that names generic families (root ADR 0423 I1): no font file
in the EPUB and none in its manifest, though the role has one; with
fonts = "embed" the font is packaged as before (I5).
-}
genericFonts :: TestTree
genericFonts =
  testGroup
    "root ADR 0423"
    [ testCase "root ADR 0423 I1: a site of generic families puts no font in the EPUB" $ do
        (names, packageDoc, css) <- epubOf False
        (filter (T.isInfixOf "fonts/" . T.pack) names, T.isInfixOf "font/otf" packageDoc, T.isInfixOf "@font-face" css) @?= ([], False, False),
      testCase "root ADR 0423 I5: a site that embeds the fonts packages them in the EPUB" $ do
        (names, packageDoc, css) <- epubOf True
        (filter (T.isInfixOf "fonts/" . T.pack) names, T.isInfixOf "font/otf" packageDoc, T.isInfixOf "@font-face" css) @?= (["OEBPS/fonts/b.otf"], True, True)
    ]
  where
    epubOf embed = withSystemTempDirectory "golem-epub" $ \root -> do
      BS.writeFile (root </> "b.otf") "fake"
      let site = renderXhtml htmlConfig {hcFonts = Map.singleton "body" (Just "b.otf", Nothing), hcEmbedFonts = embed} ft emptyBook
      writeEpubWith (BS.readFile . (root </>)) (root </> "book.epub") cfg0 ft emptyBook site
      archive <- toArchive . BL.fromStrict <$> BS.readFile (root </> "book.epub")
      let textOf path = maybe "" (T.pack . map (toEnum . fromEnum) . BL.unpack . fromEntry) (findEntryByPath path archive)
      pure (map eRelativePath (zEntries archive), textOf "OEBPS/package.opf", textOf "OEBPS/style.css")

-- | The license documents of the fonts in the EPUB (root ADR 0433).
fontLicenses :: TestTree
fontLicenses =
  testGroup
    "root ADR 0433"
    [ testCase "root ADR 0433 I2: the license documents are in OEBPS/fonts/ and in the manifest, .md as text/markdown and the others as text/plain" $ do
        (names, packageDoc) <- epubOf True ["OFL.md", "lic/OFL.txt", "LICENSE"]
        filter (T.isPrefixOf "OEBPS/fonts/" . T.pack) names @?= ["OEBPS/fonts/LICENSE", "OEBPS/fonts/OFL.md", "OEBPS/fonts/OFL.txt", "OEBPS/fonts/b.otf"]
        [snd (T.breakOn "href=" l) | l <- T.lines packageDoc, "href=\"fonts/" `T.isInfixOf` l]
          @?= [ "href=\"fonts/LICENSE\" media-type=\"text/plain\"/>",
                "href=\"fonts/OFL.md\" media-type=\"text/markdown\"/>",
                "href=\"fonts/OFL.txt\" media-type=\"text/plain\"/>",
                "href=\"fonts/b.otf\" media-type=\"font/otf\"/>"
              ],
      testCase "root ADR 0433 I2: the media type of a license document is not that of its extension" $
        filter (T.isInfixOf "<item id=\"item") (T.lines (packageDocumentWithProperties cfg0 ["fonts/LICENSE.css", "fonts/OFL.MD"] [] [] ["fonts/LICENSE.css", "fonts/OFL.MD", "fonts/x.otf", "fonts/y.css"]))
          @?= [ "<item id=\"item1\" href=\"fonts/LICENSE.css\" media-type=\"text/plain\"/>",
                "<item id=\"item2\" href=\"fonts/OFL.MD\" media-type=\"text/markdown\"/>",
                "<item id=\"item3\" href=\"fonts/x.otf\" media-type=\"font/otf\"/>",
                "<item id=\"item4\" href=\"fonts/y.css\" media-type=\"text/css\"/>"
              ],
      testCase "root ADR 0433 I5: a site of generic families puts no license document in the EPUB" $ do
        (names, packageDoc) <- epubOf False ["OFL.md"]
        (filter (T.isInfixOf "fonts/" . T.pack) names, T.isInfixOf "text/markdown" packageDoc) @?= ([], False)
    ]
  where
    epubOf embed licenses = withSystemTempDirectory "golem-epub" $ \root -> do
      BS.writeFile (root </> "b.otf") "fake"
      mapM_ (\l -> createDirectoryIfMissing True (takeDirectory (root </> l)) >> BS.writeFile (root </> l) "license") licenses
      let site = renderXhtml htmlConfig {hcFonts = Map.singleton "body" (Just "b.otf", Nothing), hcEmbedFonts = embed, hcFontLicenses = licenses} ft emptyBook
      writeEpubWith (BS.readFile . (root </>)) (root </> "book.epub") cfg0 ft emptyBook site
      archive <- toArchive . BL.fromStrict <$> BS.readFile (root </> "book.epub")
      let textOf path = maybe "" (T.pack . map (toEnum . fromEnum) . BL.unpack . fromEntry) (findEntryByPath path archive)
      pure (map eRelativePath (zEntries archive), textOf "OEBPS/package.opf")

tests :: [TestTree]
tests =
  [ testCase "root ADR 0850 I4: a table of contents set by hand gives the pages and the navigation of a @toc without a body" $
      forM_ [1 .. 3] $ \depth -> do
        let block = Block (mkSpan fidA 5 6) Nothing Nothing
            book toc = (threeLevels (Just depth)) {bookDocs = [Document fidA [block toc]]}
            byHand = book (TocBlock depth (block (Paragraph Nothing [Text (mkSpan fidA 7 8) "手で組んだ目次"]) :| []))
            made = book (ChannelOutput (TocOutput depth))
            parts site = (sitePages site, siteCss site, siteAssets site, siteLicenses site, siteDiagnostics site)
        parts (renderXhtml htmlConfig ft byHand) @?= parts (renderXhtml htmlConfig ft made)
        navDocument cfg0 ft byHand @?= navDocument cfg0 ft made,
    testCase "root ADR 0531 I4: identical images are packaged once under the first path" $
      withSystemTempDirectory "golem-epub" $ \root -> do
        let figure n path alt = Block (mkSpan fidA n (n + 1)) Nothing Nothing (FigureBlock (Figure (FigureFile path) Nothing alt Nothing Nothing [] Nothing False False Nothing noPlacement))
            book = emptyBook {bookDocs = [Document fidA [figure 0 "z.png" "first", figure 1 "a.png" "second"]], bookImages = Map.fromList [("z.png", "same"), ("a.png", "same")]}
            site = renderXhtml htmlConfig ft book
            out = root </> "book.epub"
        writeEpubWith (BS.readFile . (root </>)) out cfg0 ft book site
        archive <- toArchive . BL.fromStrict <$> BS.readFile out
        filter (\p -> p == "OEBPS/z.png" || p == "OEBPS/a.png") (map eRelativePath (zEntries archive)) @?= ["OEBPS/z.png"],
    determinism,
    genericFonts,
    fontLicenses,
    testGroup
      "package document"
      [ testCase "the identifier is the given ISBN" $
          linesWith "<dc:identifier" (opf cfg0) @?= ["<dc:identifier id=\"bookid\">urn:isbn:9784000000000</dc:identifier>"],
        testCase "the identifier is the manifest id when there is no ISBN" $
          linesWith "<dc:identifier" (opf cfg0 {epIdentifier = "urn:uuid:11111111-2222-4333-8444-555555555555"})
            @?= ["<dc:identifier id=\"bookid\">urn:uuid:11111111-2222-4333-8444-555555555555</dc:identifier>"],
        testCase "the title reading refines the title as file-as" $
          linesWith "<meta refines=\"#title\"" (opf cfg0) @?= ["<meta refines=\"#title\" property=\"file-as\">しょめい</meta>"],
        testCase "a creator has its MARC role and its reading" $
          (linesWith "<dc:creator" (opf cfg0), linesWith "<meta refines=\"#creator1\"" (opf cfg0))
            @?= ( ["<dc:creator id=\"creator1\">著者</dc:creator>"],
                  [ "<meta refines=\"#creator1\" property=\"role\" scheme=\"marc:relators\">aut</meta>",
                    "<meta refines=\"#creator1\" property=\"file-as\">ちょしゃ</meta>"
                  ]
                ),
        -- docs/adr ADR 0033
        testCase "contributors are dc:contributor with their role and reading, numbered from contributor1" $
          let cfg = cfg0 {epContributors = [EpubCreator "編集者" (Just "へんしゅうしゃ") "edt", EpubCreator "装丁者" Nothing "bkd"]}
           in (linesWith "<dc:contributor" (opf cfg), linesWith "<meta refines=\"#contributor" (opf cfg))
                @?= ( ["<dc:contributor id=\"contributor1\">編集者</dc:contributor>", "<dc:contributor id=\"contributor2\">装丁者</dc:contributor>"],
                      [ "<meta refines=\"#contributor1\" property=\"role\" scheme=\"marc:relators\">edt</meta>",
                        "<meta refines=\"#contributor1\" property=\"file-as\">へんしゅうしゃ</meta>",
                        "<meta refines=\"#contributor2\" property=\"role\" scheme=\"marc:relators\">bkd</meta>"
                      ]
                    ),
        testCase "without contributors there is no dc:contributor" $
          linesWith "<dc:contributor" (opf cfg0) @?= [],
        testCase "the publisher and the language are written" $
          (linesWith "<dc:publisher" (opf cfg0), linesWith "<dc:language" (opf cfg0)) @?= (["<dc:publisher>出版社</dc:publisher>"], ["<dc:language>ja</dc:language>"]),
        testCase "dcterms:modified is the date at 00:00:00 UTC" $
          linesWith "<meta property=\"dcterms:modified\"" (opf cfg0) @?= ["<meta property=\"dcterms:modified\">2026-10-11T00:00:00Z</meta>"],
        testCase "a vertical book progresses right to left" $
          linesWith "<spine" (opf cfg0 {epVertical = True}) @?= ["<spine page-progression-direction=\"rtl\">"],
        testCase "a horizontal book has no page-progression-direction" $
          linesWith "<spine" (opf cfg0) @?= ["<spine>"],
        testCase "the spine lists the pages in the order of the book, not the other items (root ADR 0495 I3)" $
          linesWith "<itemref" (packageDocumentWithProperties cfg0 [] [] ["b.xhtml", "a.xhtml"] ["style.css", "images/a.png"])
            @?= ["<itemref idref=\"item1\"/>", "<itemref idref=\"item2\"/>"],
        testCase "an SVG figure is image/svg+xml (golem-pdf ADR 0009, root ADR 0495 I3)" $
          linesWith "<item id=\"item2\"" (packageDocumentWithProperties cfg0 [] [] ["a.xhtml"] ["images/a.svg"])
            @?= ["<item id=\"item2\" href=\"images/a.svg\" media-type=\"image/svg+xml\"/>"],
        testCase "the manifest has the navigation document and each item with its media type (root ADR 0495 I3)" $
          linesWith "<item " (packageDocumentWithProperties cfg0 [] [] ["b.xhtml"] ["style.css", "images/a.png", "images/b.JPG", "fonts/x.otf"])
            @?= [ "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>",
                  "<item id=\"item1\" href=\"b.xhtml\" media-type=\"application/xhtml+xml\"/>",
                  "<item id=\"item2\" href=\"style.css\" media-type=\"text/css\"/>",
                  "<item id=\"item3\" href=\"images/a.png\" media-type=\"image/png\"/>",
                  "<item id=\"item4\" href=\"images/b.JPG\" media-type=\"image/jpeg\"/>",
                  "<item id=\"item5\" href=\"fonts/x.otf\" media-type=\"font/otf\"/>"
                ],
        testCase "every extension has its media type; an unknown one is application/octet-stream (root ADR 0495 I3)" $
          linesWith "<item id=\"item" (packageDocumentWithProperties cfg0 [] [] [] ["a.jpeg", "a.ttf", "a.woff2", "a.TTF", "a.webp", "a"])
            @?= [ "<item id=\"item1\" href=\"a.jpeg\" media-type=\"image/jpeg\"/>",
                  "<item id=\"item2\" href=\"a.ttf\" media-type=\"font/ttf\"/>",
                  "<item id=\"item3\" href=\"a.woff2\" media-type=\"font/woff2\"/>",
                  "<item id=\"item4\" href=\"a.TTF\" media-type=\"font/ttf\"/>",
                  "<item id=\"item5\" href=\"a.webp\" media-type=\"application/octet-stream\"/>",
                  "<item id=\"item6\" href=\"a\" media-type=\"application/octet-stream\"/>"
                ],
        testCase "metadata is escaped for XML" $
          linesWith "<dc:title" (opf cfg0 {epTitle = "A & B <C>"}) @?= ["<dc:title id=\"title\">A &amp; B &lt;C&gt;</dc:title>"],
        testCase "the names and readings of creators and contributors are escaped for XML (docs/adr ADR 0033)" $
          let cfg = cfg0 {epCreators = [EpubCreator "A & B" (Just "<a>") "aut"], epContributors = [EpubCreator "C <D>" (Just "e & f") "edt"]}
           in (linesWith "<dc:creator" (opf cfg) <> linesWith "<dc:contributor" (opf cfg), linesWith "<meta refines=\"#creator1\" property=\"file-as\"" (opf cfg) <> linesWith "<meta refines=\"#contributor1\" property=\"file-as\"" (opf cfg))
                @?= ( ["<dc:creator id=\"creator1\">A &amp; B</dc:creator>", "<dc:contributor id=\"contributor1\">C &lt;D&gt;</dc:contributor>"],
                      ["<meta refines=\"#creator1\" property=\"file-as\">&lt;a&gt;</meta>", "<meta refines=\"#contributor1\" property=\"file-as\">e &amp; f</meta>"]
                    )
      ],
    testGroup
      "navigation document"
      [ testCase "the TOC channel is nested by level and links each page" $
          let book = emptyBook {bookToc = [entry 1 fidA "intro" "はじめに", entry 2 fidA "s1" "節", entry 1 fidB "second" "次の章"]}
           in linesWith "<ol>" (navDocument cfg0 ft book)
                @?= ["<ol><li><a href=\"a.xhtml#intro\">はじめに</a><ol><li><a href=\"a.xhtml#s1\">節</a></li></ol></li><li><a href=\"b.xhtml#second\">次の章</a></li></ol>"],
        testCase "a number and the separator of the language before the title (golem-html ADR 0002)" $ do
          let numbered n = (entry 1 fidA "intro" "はじめに") {teNumber = Just n}
          linesWith "<ol>" (navDocument cfg0 ft emptyBook {bookToc = [numbered "第一章"]})
            @?= ["<ol><li><a href=\"a.xhtml#intro\">第一章\x3000はじめに</a></li></ol>"]
          linesWith "<ol>" (navDocument cfg0 {epLanguage = "en"} ft emptyBook {bookToc = [numbered "1"]})
            @?= ["<ol><li><a href=\"a.xhtml#intro\">1 はじめに</a></li></ol>"],
        -- docs/adr ADR 0187
        testCase "a language span stays in the title, character styles drop out" $ do
          let sp = mkSpan fidA 0 1
              e = (entry 1 fidA "intro" "はじめに") {teTitle = [Text sp "見出し", Lang sp "en" [CharStyle sp "strong" [Text sp "Tokyo"]], Lang sp "x&" [Text sp "y"]]}
          linesWith "<ol>" (navDocument cfg0 ft emptyBook {bookToc = [e]})
            @?= ["<ol><li><a href=\"a.xhtml#intro\">見出し<span lang=\"en\" xml:lang=\"en\">Tokyo</span><span lang=\"x&amp;\" xml:lang=\"x&amp;\">y</span></a></li></ol>"],
        -- docs/adr ADR 0182
        testCase "a link in a title drops out: its text alone, no a element in the a of the entry" $ do
          let sp = mkSpan fidA 0 1
              e = (entry 1 fidA "intro" "はじめに") {teTitle = [Text sp "章", Link sp "https://example.com/" [Text sp "題"]]}
              nav = navDocument cfg0 ft emptyBook {bookToc = [e]}
          linesWith "<ol>" nav @?= ["<ol><li><a href=\"a.xhtml#intro\">章題</a></li></ol>"]
          assertBool "no URL in the navigation document" (not ("example.com" `T.isInfixOf` nav)),
        testCase "the nav element is the toc" $
          linesWith "<nav" (navDocument cfg0 ft emptyBook) @?= ["<nav epub:type=\"toc\" id=\"toc\">"],
        testCase "root ADR 0386 I1: no page map preserves the navigation bytes" $
          assertBool "no extra navigation element or blank line" ("</nav>\n</body>" `T.isInfixOf` navDocument cfg0 ft emptyBook),
        testCase "root ADR 0386 I1: a mapped page is a page-list link" $ do
          let nav = navDocument cfg0 {epPageList = [("xii", "a.xhtml", "page-12")]} ft emptyBook
          assertBool "page-list navigation" ("epub:type=\"page-list\"" `T.isInfixOf` nav)
          assertBool "the actual body anchor" ("href=\"a.xhtml#page-12\">xii</a>" `T.isInfixOf` nav),
        -- golem-epub ADR 0002
        testCase "@toc depth=1: only the headings of level 1, no nested ol" $
          linesWith "<ol>" (navDocument cfg0 ft (threeLevels (Just 1)))
            @?= ["<ol><li><a href=\"a.xhtml#c1\">章</a></li></ol>"],
        testCase "@toc depth=2: no heading of level 3, level 2 nested under level 1" $
          linesWith "<ol>" (navDocument cfg0 ft (threeLevels (Just 2)))
            @?= ["<ol><li><a href=\"a.xhtml#c1\">章</a><ol><li><a href=\"a.xhtml#s1\">節</a></li></ol></li></ol>"],
        testCase "no @toc: every level, nested" $
          linesWith "<ol>" (navDocument cfg0 ft (threeLevels Nothing))
            @?= ["<ol><li><a href=\"a.xhtml#c1\">章</a><ol><li><a href=\"a.xhtml#s1\">節</a><ol><li><a href=\"a.xhtml#t1\">項</a></li></ol></li></ol></li></ol>"],
        testCase "nothing within the depth: one link to the navigation document itself" $
          linesWith "<ol>" (navDocument cfg0 ft emptyBook {bookToc = [entry 2 fidA "s1" "節"], bookTocDepth = Just 1})
            @?= ["<ol><li><a href=\"#toc\">" <> epTitle cfg0 <> "</a></li></ol>"]
      ],
    testGroup
      "container"
      [ testCase "root ADR 0398 A2: EPUB preserves the separator rule SVG" $
          withSystemTempDirectory "golem-epub-separator" $ \root -> do
            let sp = mkSpan fidA 1 2
                sep = Block sp Nothing Nothing (Separator "scene")
                book = emptyBook {bookDocs = [Document fidA [sep], Document fidB []], bookSeparators = Map.singleton (sp, "scene") (SeparatorRuleAppearance 1 1 "center" (Just 655360) 32768 Nothing (StrokeDashed 131072 65536))}
                site = renderXhtml htmlConfig ft book
                out = root </> "book.epub"
            writeEpubWith (BS.readFile . (root </>)) out cfg0 ft book site
            archive <- toArchive . BL.fromStrict <$> BS.readFile out
            case findEntryByPath "OEBPS/a.xhtml" archive of
              Just archiveEntry -> assertBool "dash and gap in EPUB XHTML" ("stroke-dasharray=\"2pt 1pt\"" `BS.isInfixOf` BL.toStrict (fromEntry archiveEntry))
              Nothing -> assertFailure "a.xhtml is missing",
        testCase "root ADR 0582 A2: EPUB packages inline OpenType and variation declarations" $
          withSystemTempDirectory "golem-epub-inline-fonts" $ \root -> do
            let sp = mkSpan fidA 1 2
                axes = FontAxes sp Nothing [(sp, "wght", 650)] [Text sp "office"]
                inline = OpenTypeFeatures sp [(sp, "-liga"), (sp, "smcp")] Nothing [axes]
                book = emptyBook {bookDocs = [Document fidA [Block sp Nothing Nothing (Paragraph Nothing [inline])]]}
                resolve _ _ _ = Just ("", Right [("wght", 650)])
                site = renderXhtml htmlConfig {hcInlineFontAxes = Just resolve} ft book
                out = root </> "book.epub"
            writeEpubWith (BS.readFile . (root </>)) out cfg0 ft book site
            archive <- toArchive . BL.fromStrict <$> BS.readFile out
            case findEntryByPath "OEBPS/a.xhtml" archive of
              Just archiveEntry ->
                assertBool
                  "local feature and axis declarations in EPUB XHTML"
                  ("<span style=\"font-feature-settings: &quot;liga&quot; 0, &quot;smcp&quot; 1; font-variation-settings: &quot;wght&quot; 650\">office</span>" `BS.isInfixOf` BL.toStrict (fromEntry archiveEntry))
              Nothing -> assertFailure "a.xhtml is missing",
        testCase "root ADR 0587 I5, A4: generic EPUB packages the variation fallback" $
          withSystemTempDirectory "golem-epub-glyph-fallback" $ \root -> do
            let sp = mkSpan fidA 1 2
                body = VariationGlyph sp '葛' '\xE0100' (Just "木")
                book = emptyBook {bookDocs = [Document fidA [Block sp Nothing Nothing (Paragraph Nothing [body])]]}
                site = renderXhtml htmlConfig {hcEmbedFonts = False} ft book
                out = root </> "book.epub"
            siteDiagnostics site @?= []
            writeEpubWith (BS.readFile . (root </>)) out cfg0 ft book site
            archive <- toArchive . BL.fromStrict <$> BS.readFile out
            case findEntryByPath "OEBPS/a.xhtml" archive of
              Just archiveEntry -> assertBool "fallback in EPUB page" (TE.encodeUtf8 "<p>木</p>" `BS.isInfixOf` BL.toStrict (fromEntry archiveEntry))
              Nothing -> assertFailure "a.xhtml is missing",
        testCase "the first entry is mimetype, stored without compression" $ do
          archive <- written
          take 1 [(eRelativePath e, eCompressionMethod e, fromEntry e) | e <- zEntries archive] @?= [("mimetype", NoCompression, "application/epub+zip")],
        testCase "the container, the package, the navigation, the CSS and the pages are in the archive" $ do
          archive <- written
          sort (filesInArchive archive)
            @?= ["META-INF/container.xml", "OEBPS/a.xhtml", "OEBPS/b.xhtml", "OEBPS/nav.xhtml", "OEBPS/package.opf", "OEBPS/style.css", "mimetype"],
        testCase "container.xml points at OEBPS/package.opf" $
          linesWith "<rootfiles>" containerXml @?= ["<rootfiles><rootfile full-path=\"OEBPS/package.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>"]
      ]
  ]

packageTests :: TestTree
packageTests = testGroup "EPUB packaging (golem-epub ADR 0001)" tests
