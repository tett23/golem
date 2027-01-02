{- | Small tests of the XHTML and CSS output over hand-built books
(golem-html ADR 0001): colours, notes, ruby, headings, cross references,
the index and citations.
-}
module XhtmlSpec (xhtmlTests) where

import Control.Monad (forM_)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble (AssembleConfig (..), Book (..), HeadingInfo (..), IndexGroup (..), IndexLocator (..), IndexSection (..), IndexTerm (..), LabelTarget (..), NoteChannelKind (..), NoteCitationContext (..), PageReference (..), SeparatorAppearance (..), SeparatorStroke (..), TocEntry (..), assemble, automaticToc, tellApart)
import Golem.Bibliography (EntryPart (..))
import Golem.Doc.Citation (CitePiece (..))
import Golem.Doc.FigureWidth (FigureWidth (..))
import Golem.Doc.IR
import Golem.Html
import Golem.Numerals.ListMarkers (defaultNumberFormat)
import Golem.Numerals.Notation (arabic, kanjiNotation)
import Golem.Numerals.Numbering (NoteNumbering (..), TitlePiece (..))
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Severity (Error, Warning), diagnostic)
import Golem.Syntax.Span
import Golem.TestSupport.CssCascade (Elem (..), Page (..), Winner (..), winningMarginStarts)
import Golem.Unicode.FontMatch (isEmojiCluster)
import Golem.Unicode.Grapheme (graphemeClusters)
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

-- | An item of a key alone, a helper of the tests (root ADR 0495).
citeItem :: Text -> CiteItem r
citeItem k = CiteItem k Nothing [] []

-- | a.gm and b.gm, in that order.
fidA, fidB :: FileId
ft :: FileTable
(fidA, fidB, ft) =
  let (a, t1) = registerFile "a.gm" emptyFileTable
      (b, t2) = registerFile "b.gm" t1
   in (a, b, t2)

-- | A span in a.gm; distinct starts keep the blocks apart.
at :: Int -> SrcSpan
at n = mkSpan fidA n (n + 1)

-- | A horizontal Japanese book with no styles.
cfg0 :: HtmlConfig
cfg0 =
  HtmlConfig
    { hcTitle = "本",
      hcLanguage = "ja",
      hcVertical = False,
      hcSeparatorPitch = Nothing,
      hcNumberDefault = "kanji",
      hcSwatches = Map.empty,
      hcFonts = Map.empty,
      hcIpaFonts = Map.empty,
      hcCharStyles = Map.empty,
      hcParaStyles = Map.empty,
      hcLocalStyles = Map.empty,
      hcCaptionFace = noFace,
      hcSidenoteFace = noFace,
      hcTableFaces = Map.empty,
      hcTableCaptionBelow = False,
      hcTableStyle = "default",
      hcTableRules = Map.empty,
      hcFigureCaptionPosition = FigCaptionBelow,
      hcFigureCaptionAlign = Just FigCaptionStart,
      hcFigureCaptionGap = WidthLength 0,
      hcFigureAlign = FigCaptionStart,
      hcFigureSpaces = const (Nothing, Nothing),
      hcFigureNumberStyle = Nothing,
      hcFigureTitleStyle = Nothing,
      hcIndexSectionHeadings = True,
      hcBibliography = Map.empty,
      hcDev = False,
      hcRubyMonoAlign = "center",
      hcRubyGroupAlign = "space-between",
      hcRubyBaseSpacing = "center",
      hcRubyReadingStyle = Nothing,
      hcRubyAdjacent = RubyAdjacentJukugo,
      hcRubyBaseTracking = 0,
      hcTcyTracking = 0,
      hcBreakKinds = Set.empty,
      hcNoBreak = False,
      hcLists = Nothing,
      hcCode = HtmlCode Nothing Nothing Nothing "0.5em" Nothing "0.25pt" False Nothing Nothing Nothing Nothing Map.empty,
      hcHeadingRules = Map.empty,
      hcHeadingBoxes = Map.empty,
      hcHeadingStyles = Map.empty,
      hcLocalHeadingStyles = Map.empty,
      hcFontRoleFeatures = Map.empty,
      hcInlineFontAxes = Nothing,
      hcInlineGlyphSupport = Nothing,
      hcApplyFontDefaults = False,
      hcFontFallbacks = Nothing,
      hcNoteNotation = arabic,
      hcEndnoteNotation = arabic,
      hcEmbedFonts = True,
      hcFontLicenses = [],
      hcGenericFamilies = Map.empty,
      hcCharacterAdvance = Nothing,
      hcAnonymousStyles = Map.empty,
      hcLocalAnonymousStyles = Map.empty,
      hcAnonymousTableFaces = Map.empty
    }

-- | A book of one document, a.gm, with nothing assembled.
bookOf :: [Block] -> Book
bookOf bs =
  Book
    { bookDocs = [Document fidA bs],
      bookHeadings = Map.empty,
      bookAnchors = bookAnchors (assembled [bs]),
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

para :: Int -> [Inline] -> Block
para n = Block (at n) Nothing Nothing . Paragraph Nothing

txt :: Text -> Inline
txt = Text (at 0)

-- | A ruby at a position of a base and a reading (root ADR 0511).
ruby :: Int -> Text -> Text -> Inline
ruby n base reading = Ruby (at n) () (RubyAnnotation [Text (at n) base] reading Nothing defaultRubyOptions)

-- | What is inside the body of a page.
bodyOf :: Text -> Text
bodyOf page =
  let afterOpen = T.drop 2 (snd (T.breakOn ">\n" (snd (T.breakOn "<body" page))))
   in fst (T.breakOn "</body>" afterOpen)

-- | The body of the page of a.gm.
bodyA :: HtmlConfig -> Book -> Text
bodyA cfg book = maybe "" bodyOf (lookup "a.xhtml" (sitePages (renderXhtml cfg ft book)))

-- | The body of a horizontal book with a literal tate-chu-yoko is that of the text without the command (root ADR 0859).
plainTcyTests :: [TestTree]
plainTcyTests =
  [ testCase "root ADR 0859 I4: the rows of the table: 1, 12 with 月, !?, ABCDEFGH and an empty text" $
      forM_ [("あ", "1", "い"), ("1", "2", "月"), ("か", "!?", "と"), ("あ", "ABCDEFGH", "い"), ("あ", "", "い")] $ \(before, t, next) -> do
        let body = "<p>" <> before <> t <> next <> "</p>\n"
        bodyA cfg0 (bookOf [para 0 [txt before, tcy t, txt next]]) @?= body
        bodyA cfg0 (bookOf [para 0 [txt (before <> t <> next)]]) @?= body,
    testCase "root ADR 0859 I4: the same where the text is cut into spans, inside every inline around it" $
      forM_ [cfg0, cfg0 {hcCharacterAdvance = Just "75%"}] $ \cfg ->
        forM_ arounds $ \around ->
          forM_ ["", "2", "漢", "\x3099", "ab"] $ \t ->
            bodyA cfg (bookOf [para 0 (around [txt "1か", tcy t, txt "月x"])]) @?= bodyA cfg (bookOf [para 0 (around [txt ("1か" <> t <> "月x")])]),
    testCase "root ADR 0859 I4: neighbouring tate-chu-yoko are one text" $
      bodyA cfg0 {hcCharacterAdvance = Just "75%"} (bookOf [para 0 [tcy "1", tcy "2", txt "月"]]) @?= bodyA cfg0 {hcCharacterAdvance = Just "75%"} (bookOf [para 0 [txt "12月"]]),
    testCase "root ADR 0859 I4: a page break in the texts and at the tate-chu-yoko stays at its place" $ do
      let page n = "<span epub:type=\"pagebreak\" role=\"doc-pagebreak\" id=\"p" <> n <> "\" aria-label=\"" <> n <> "\"></span>"
          breaks = Map.fromList [(at 1, [(1, "p1", "1")]), (at 2, [(0, "p2", "2")]), (at 3, [(1, "p3", "3")])]
          site = renderXhtmlWithPageBreaks cfg0 ft (bookOf [para 0 [Text (at 1) "あい", Tcy (at 2) (TcyLiteral "12"), Text (at 3) "月日"]]) breaks
      fmap bodyOf (lookup "a.xhtml" (sitePages site)) @?= Just ("<p>あ" <> page "1" <> "い" <> page "2" <> "12月" <> page "3" <> "日</p>\n"),
    testCase "root ADR 0859 I3: a vertical book keeps the span" $
      bodyA cfg0 {hcVertical = True} (bookOf [para 0 [txt "1", tcy "2", txt "月"]]) @?= "<p>1<span class=\"tcy\">2</span>月</p>\n"
  ]
  where
    tcy = Tcy (at 0) . TcyLiteral
    arounds =
      [ id,
        \xs -> [Kenten (at 1) Nothing xs],
        \xs -> [CharStyle (at 1) "strong" xs],
        \xs -> [Link (at 1) "https://example.com/" xs],
        -- kenten over a ruby is written for each inline
        \xs -> [Kenten (at 1) Nothing (xs <> [ruby 1 "漢" "かん"])]
      ]

-- | The lines of the style sheet that start with a prefix.
cssLines :: Text -> HtmlConfig -> [Text]
cssLines prefix cfg = filter (T.isPrefixOf prefix) (T.lines (siteCss (renderXhtml cfg ft (bookOf []))))

-- | Several @bibliography in a book (golem-doc ADR 0008), over assembled books of a.gm and b.gm.
multipleBibliographyTests :: TestTree
multipleBibliographyTests =
  testGroup
    "the ids of the entries of several @bibliography (golem-doc ADR 0008)"
    [ testCase "a bibliography per chapter: the second B is cite-B-2 and its mark links to it" $ do
        let book =
              assembled
                [ [citing fidA 0 ["A", "B"], bib fidA 5],
                  [citing fidB 0 ["B", "C"], bib fidB 5]
                ]
            pages = sitePages (renderXhtml cfg0 ft book)
            bodyB = maybe "" bodyOf (lookup "b.xhtml" pages)
        ids (bodyA cfg0 book) @?= ["cite-A", "cite-B"]
        ids bodyB @?= ["cite-B-2", "cite-C"]
        assertBool (T.unpack bodyB) ("<span class=\"cite\">[<a href=\"#cite-B-2\">1</a>]</span>" `T.isInfixOf` bodyB),
      testCase "two bibliographies in one file have no id twice" $ do
        let book = assembled [[citing fidA 0 ["x"], bib fidA 5, citing fidA 6 ["x"], bib fidA 10]]
            body = bodyA cfg0 book
        ids body @?= ["cite-x", "cite-x-2"]
        assertBool (T.unpack body) ("href=\"#cite-x-2\"" `T.isInfixOf` body),
      testCase "a candidate taken by another key is skipped: knuth in the second list is cite-knuth-3" $ do
        let book = assembled [[citing fidA 0 ["knuth-2", "knuth"], bib fidA 5, citing fidA 6 ["knuth"], bib fidA 10]]
        ids (bodyA cfg0 book) @?= ["cite-knuth-2", "cite-knuth", "cite-knuth-3"]
    ]
  where
    ids body = [T.takeWhile (/= '"') rest | piece <- drop 1 (T.splitOn "<li id=\"" body), let rest = piece]

-- | A book of a.gm and b.gm with these blocks, assembled (golem-doc ADR 0002).
assembled :: [[Block]] -> Book
assembled bss = fst (assemble acfg (\_ _ _ -> Right "") [Document f bs | (f, bs) <- zip [fidA, fidB] bss])
  where
    acfg = AssembleConfig Map.empty "" Map.empty NumberPerFile [] "" "" Map.empty 40 NumberPerChapter Map.empty "({chapter}.{n})"

-- | A paragraph at offset s that cites the keys, one byte apart.
citing :: FileId -> Int -> [Text] -> Block
citing f s ks = Block (mkSpan f s (s + 1)) Nothing Nothing (Paragraph Nothing [Cite (mkSpan f (s + i) (s + i + 1)) [citeItem k] | (i, k) <- zip [0 ..] ks])

-- | A @bibliography at offset s.
bib :: FileId -> Int -> Block
bib f s = Block (mkSpan f s (s + 1)) Nothing Nothing (ChannelOutput BibliographyOutput)

-- | The lists of the channels of plugins (golem-doc ADR 0007).
channelTests :: TestTree
channelTests =
  testGroup
    "the channels of plugins (golem-doc ADR 0007)"
    [ testCase "a channel with locators: an id at each item, links from the list to another file" $ do
        let book = withChannels [[para 0 [txt "人", item fidA 1 "people" "甲"], para 5 [item fidA 6 "people" "甲"]], [list fidB 0 "people"]]
            pages = sitePages (renderXhtml cfg0 ft book)
            bodyB = maybe "" bodyOf (lookup "b.xhtml" pages)
        bodyA cfg0 book @?= "<p>人<span id=\"c-people-0-1\"></span></p>\n<p><span id=\"c-people-0-6\"></span></p>\n"
        bodyB @?= "<section class=\"channel\" data-channel=\"people\">\n<ul>\n<li>甲 <a href=\"a.xhtml#c-people-0-1\">1</a>, <a href=\"a.xhtml#c-people-0-6\">2</a></li>\n</ul>\n</section>\n",
      testCase "a channel without locators: nothing at the item, the bodies in the list" $ do
        let book = withChannels [[para 0 [item fidA 1 "glossary" "語"], list fidA 5 "glossary"]]
        bodyA cfg0 book @?= "<p></p>\n<section class=\"channel\" data-channel=\"glossary\">\n<ul>\n<li>語</li>\n</ul>\n</section>\n",
      testCase "a list without entries is an empty ul" $
        bodyA cfg0 (withChannels [[list fidA 0 "people"]]) @?= "<section class=\"channel\" data-channel=\"people\">\n<ul>\n</ul>\n</section>\n",
      testCase "channels a-1 and a: no id twice" $ do
        let body = bodyA cfg0 (withChannels [[para 0 [item fidA 1 "a-1" "x", item fidA 2 "a" "y"]]])
            ids = [T.takeWhile (/= '"') p | p <- drop 1 (T.splitOn "id=\"" body)]
        ids @?= ["c-a-1-0-1", "c-a-0-2"]
    ]
  where
    decls = [ChannelDecl "people" OrderDocument True, ChannelDecl "glossary" OrderReading False, ChannelDecl "a-1" OrderDocument True, ChannelDecl "a" OrderDocument True]
    withChannels bss = fst (assemble (AssembleConfig Map.empty "" Map.empty NumberPerFile [] "" "" (Map.fromList [(channelName d, d) | d <- decls]) 40 NumberPerChapter Map.empty "({chapter}.{n})") (\_ _ _ -> Right "") [Document f bs | (f, bs) <- zip [fidA, fidB] bss])
    item f s c t = ChannelItem (mkSpan f s (s + 1)) (ChannelItemData c (Just t) (Just t) [Text (mkSpan f s (s + 1)) t])
    list f s c = Block (mkSpan f s (s + 1)) Nothing Nothing (ChannelOutput (CustomOutput c Nothing))

{- | Headings, index marks and channel items at one place (root ADR 0810): each
page with its ids once, and the entries of the contents, of the index and of a
channel with links to their own.
-}
samePlaceTests :: TestTree
samePlaceTests =
  testGroup
    "root ADR 0810 I9: nodes at one place have ids of their own, and the links go to them"
    [ testCase "two of each in a file, and the contents in another" $ do
        let page = crowded "甲" "乙" <> [listed IndexOutput 3, listed (CustomOutput "people" Nothing) 4]
            book = assembledFrom [page, [listed (TocOutput 2) 0]]
            pages = [(f, maybe "" bodyOf (lookup f (sitePages (renderXhtml cfg0 ft book)))) | f <- ["a.xhtml", "b.xhtml"]]
        forM_ pages $ \(f, body) -> assertBool ("ids once in " <> f) (length (idsIn body) == Set.size (Set.fromList (idsIn body)))
        let bodyOfA = fromMaybe "" (lookup "a.xhtml" pages)
            bodyOfB = fromMaybe "" (lookup "b.xhtml" pages)
        -- where each node is
        [(t, i) | (i, t) <- nodesOf bodyOfA] @?= [("見甲", "h-0-1"), ("見乙", "h-0-1-2"), ("語甲", "i-0-2"), ("語乙", "i-0-2-2"), ("人甲", "c-people-0-2"), ("人乙", "c-people-0-2-2")]
        -- where each link goes; a list has the items before it
        forM_ ["甲", "乙"] $ \s -> do
          let idOf n = "a.xhtml#" <> fromMaybe "" (lookup n [(t, i) | (i, t) <- nodesOf bodyOfA])
          linkOf ("見" <> s) bodyOfB @?= idOf ("見" <> s)
          "a.xhtml" <> linkOf ("語" <> s) bodyOfA @?= idOf ("語" <> s)
          "a.xhtml" <> linkOf ("人" <> s) bodyOfA @?= idOf ("人" <> s),
      testCase "a heading in a frame, which the contents have not, has an id of its own too" $ do
        let framed = Block (at 9) Nothing Nothing (FrameBlock "f" [heading 1 "甲", heading 1 "乙"])
        idsIn (bodyA cfg0 (assembledFrom [[framed]])) @?= ["h-0-1", "h-0-1-2"]
    ]
  where
    assembledFrom bss = fst (assemble (AssembleConfig Map.empty "" Map.empty NumberPerFile [] "" "" (Map.singleton "people" (ChannelDecl "people" OrderDocument True)) 40 NumberPerChapter Map.empty "({chapter}.{n})") (\_ _ _ -> Right "") (tellApart [Document f bs | (f, bs) <- zip [fidA, fidB] bss]))
    heading n t = Block (at n) Nothing Nothing (Heading 1 noHeadingAttrs {haNoNumber = True} [txt t])
    listed what n = Block (at n) Nothing Nothing (ChannelOutput what)
    crowded x y =
      map (heading 1 . ("見" <>)) [x, y]
        <> [para 5 [IndexMark (at 2) (IndexEntry [[txt ("語" <> t)]] [t] IndexPoint), txt ("語" <> t)] | t <- [x, y]]
        <> [para 6 [ChannelItem (at 2) (ChannelItemData "people" (Just t) (Just t) [txt ("人" <> t)]), txt ("人" <> t)] | t <- [x, y]]
    idsIn body = [T.takeWhile (/= '"') i | i <- drop 1 (T.splitOn " id=\"" body)]
    -- each id with the first text after it
    nodesOf body = [(T.takeWhile (/= '"') i, firstText i) | i <- drop 1 (T.splitOn " id=\"" body)]
    firstText i = case T.breakOn ">" i of
      (_, rest) | T.null rest -> ""
      (_, rest) -> let t = T.takeWhile (/= '<') (T.drop 1 rest) in if T.null t then firstText (T.dropWhile (/= '<') (T.drop 1 rest)) else t
    -- the target of the link of the entry of a list with a text: around the text, or after it
    linkOf t body = case [l | l <- T.splitOn "<li" body, t `T.isInfixOf` l, "<a href=" `T.isInfixOf` l] of
      [l] -> T.takeWhile (/= '"') (T.drop 9 (snd (T.breakOn "<a href=\"" l)))
      _ -> "none"

-- | Links from a cite mark to the file of its bibliography (golem-html ADR 0003).
citeLinkTests :: TestTree
citeLinkTests =
  testGroup
    "a cite mark links to the file of its bibliography (golem-html ADR 0003)"
    [ testCase "a bibliography in another file: a relative link to it" $
        bodyA cfg0 (assembled [[citing fidA 0 ["k"]], [bib fidB 0]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-k\">1</a>]</span></p>\n",
      testCase "without any bibliography: a span, no link" $ do
        let body = bodyA cfg0 (assembled [[citing fidA 0 ["k"]], []])
        body @?= "<p><span class=\"cite\">[1]</span></p>\n"
        assertBool (T.unpack body) (not ("href" `T.isInfixOf` body)),
      testCase "two bibliographies: each mark links to the file of the list it belongs to" $ do
        let book = assembled [[citing fidA 0 ["k"]], [bib fidB 0, citing fidB 5 ["k"], bib fidB 10]]
            bodyB = maybe "" bodyOf (lookup "b.xhtml" (sitePages (renderXhtml cfg0 ft book)))
        bodyA cfg0 book @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-k\">1</a>]</span></p>\n"
        assertBool (T.unpack bodyB) ("<span class=\"cite\">[<a href=\"#cite-k-2\">1</a>]</span>" `T.isInfixOf` bodyB),
      testCase "a mark of several keys: a link for each number shown, none for the middle of a range (docs/adr/0266)" $ do
        let mark ks = Block (mkSpan fidA 0 1) Nothing Nothing (Paragraph Nothing [Cite (mkSpan fidA 0 1) (map citeItem ks)])
        bodyA cfg0 (assembled [[mark ["c", "a", "b"]], [bib fidB 0]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-c\">1</a>\x2013<a href=\"b.xhtml#cite-b\">3</a>]</span></p>\n"
        bodyA cfg0 (assembled [[mark ["b", "a"]], [bib fidB 0]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-b\">1</a>, <a href=\"b.xhtml#cite-a\">2</a>]</span></p>\n"
        bodyA cfg0 (assembled [[mark ["b", "a"]], []])
          @?= "<p><span class=\"cite\">[1, 2]</span></p>\n",
      testCase "a mark with a page: the page after the link (docs/adr/0266)" $ do
        let mark = Block (mkSpan fidA 0 1) Nothing Nothing (Paragraph Nothing [Cite (mkSpan fidA 0 1) [CiteItem "k" (Just (Locator LocatorPage (LocRange 5 7))) [] []]])
        bodyA cfg0 (assembled [[mark], [bib fidB 0]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-k\">1</a>, pp.\xA0\&5\x2013\&7]</span></p>\n",
      testCase "root ADR 0470 I5: HTML and XHTML keep document occurrence for repeated reset note sources" $
        forM_ [(channel, site, prefixCount, sameChapter) | channel <- [FootnoteChannel, SidenoteChannel, EndnoteChannel], site <- [0 :: Int .. 4], prefixCount <- [0, 1], sameChapter <- [False, True]] $ \(channel, site, prefixCount, sameChapter) -> do
          let items = [citeItem "a"]
              call :: InlineF r
              call = (case channel of FootnoteChannel -> Note; SidenoteChannel -> Sidenote; EndnoteChannel -> Endnote) (at 1) 1 Nothing (noteBody (at 1) [Cite (at 3) items])
              body = case site of
                1 -> TableBlock (plainTable [AlignLeft] [] [[[call]]])
                2 -> TableBlock ((plainTable [AlignLeft] [] [[[Text (at 0) "cell"]]]) {tableCaption = Just [call], tableNoNumber = True})
                3 -> CodeBlock (Code Nothing Nothing Nothing Nothing (Just [call]) True [] False)
                4 -> Paragraph Nothing [Ruby (at 0) () (RubyAnnotation [call] "じ" Nothing defaultRubyOptions)]
                _ -> Paragraph Nothing [call]
              one = assembled [[Block (at 0) Nothing Nothing body]]
              chapterOf = if sameChapter then replicate (prefixCount + 2) 0 else [0 .. prefixCount + 1]
              base = one {bookDocs = replicate prefixCount (Document fidA []) <> bookDocs one <> bookDocs one, bookChapterOf = chapterOf}
              scoped = Map.fromList [(NoteCitationContextInDocument (at 1) channel 1 0 docIndex, (at 3, items, [CiteText text])) | (docIndex, text) <- [(prefixCount, "DOC0"), (prefixCount + 1, "DOC1")]]
          forM_ [renderHtml, renderXhtml] $ \renderer -> do
            let output = [bodyOf page | (name, page) <- sitePages (renderer cfg0 ft base {bookNoteCitationPieces = scoped}), name == "a.html" || name == "a.xhtml"]
                counts = map (\text -> (T.count "DOC0" text, T.count "DOC1" text)) output
            if sameChapter && channel /= SidenoteChannel
              then drop (prefixCount + 1) counts @?= [(1, 1)]
              else counts @?= replicate prefixCount (0, 0) <> [(1, 0), (0, 1)],
      testCase "root ADR 0470 I5: first-note pieces keep preformatted text and ordinary escaping" $ do
        let mark = para 0 [Cite (at 1) [citeItem "k"]]
            body given = bodyA cfg0 (assembled [[mark], [bib fidB 0]]) {bookCitationPieces = Map.singleton (at 1) [([citeItem "k"], [CiteNoteNumber (at 5) 12 (Just "kanji") given])]}
        body (Just "十二") @?= "<p><span class=\"cite\">十二</span></p>\n"
        body (Just "<n>&") @?= "<p><span class=\"cite\">&lt;n&gt;&amp;</span></p>\n"
        body Nothing @?= "<p><span class=\"cite\">12</span></p>\n",
      testCase "root ADR 0480 I2: literal gaps hold only their joining graphemes" $ do
        let mark = para 0 [Cite (at 1) [citeItem "k"]]
            body label gap val labelAfter = bodyA cfg0 (assembled [[mark], [bib fidB 0]]) {bookCitationPieces = Map.singleton (at 1) [([citeItem "k"], [CiteLocatorFormatted label gap val labelAfter])]}
        body "p." "  " "alpha beta-gamma" False
          @?= "<p><span class=\"cite\">p<span style=\"white-space: nowrap\">.<span style=\"white-space: pre\">  </span>a</span>lpha beta-gamma</span></p>\n"
        body "頁" " | " "alpha beta-gamma" True
          @?= "<p><span class=\"cite\">alpha beta-gamm<span style=\"white-space: nowrap\">a<span style=\"white-space: pre\"> | </span>頁</span></span></p>\n"
        body "" "  " "alpha beta" False
          @?= "<p><span class=\"cite\"><span style=\"white-space: pre\">  </span>alpha beta</span></p>\n",
      testCase "C5 (docs/adr/0277): the label of a page and its value are apart by U+00A0, the rest as before" $ do
        let mark v = Block (mkSpan fidA 0 1) Nothing Nothing (Paragraph Nothing [Cite (mkSpan fidA 0 1) [CiteItem "k" (Just (Locator LocatorPage v)) [] []]])
            html v = bodyA cfg0 (assembled [[mark v], [bib fidB 0]])
            before v = "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-k\">1</a>, " <> v <> "]</span></p>\n"
        html (LocNumber 5) @?= before "p.\xA0\&5"
        html (LocRange 5 7) @?= before "pp.\xA0\&5\x2013\&7"
        html (LocText "xii") @?= before "p.\xA0xii"
        -- a space in the value stays
        html (LocText "5 f.") @?= before "p.\xA0\&5 f."
        -- the U+00A0 is the only change: with U+0020 in its place, the HTML before the ADR
        T.replace "\xA0" " " (html (LocRange 5 7)) @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-k\">1</a>, pp. 5\x2013\&7]</span></p>\n",
      testCase "C5 (docs/adr/0277): a mark without a locator is the HTML before the ADR, byte for byte" $ do
        let mark ks = Block (mkSpan fidA 0 1) Nothing Nothing (Paragraph Nothing [Cite (mkSpan fidA 0 1) (map citeItem ks)])
        bodyA cfg0 (assembled [[mark ["c", "a", "b"]], [bib fidB 0]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-c\">1</a>\x2013<a href=\"b.xhtml#cite-b\">3</a>]</span></p>\n"
        bodyA cfg0 (assembled [[mark ["b", "a"]], [bib fidB 0]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-b\">1</a>, <a href=\"b.xhtml#cite-a\">2</a>]</span></p>\n"
        assertBool "no U+00A0" (not (T.any (== '\xA0') (bodyA cfg0 (assembled [[mark ["b", "a"]], [bib fidB 0]])))),
      testCase "a bibliography inside a list item of another file" $ do
        let inList = Block (mkSpan fidB 0 1) Nothing Nothing (BulletList [ListItem Nothing [bib fidB 2]])
        bodyA cfg0 (assembled [[citing fidA 0 ["k"]], [inList]])
          @?= "<p><span class=\"cite\">[<a href=\"b.xhtml#cite-k\">1</a>]</span></p>\n"
    ]

-- | A span in b.gm.
atB :: Int -> SrcSpan
atB n = mkSpan fidB n (n + 1)

-- | a.gm and b.gm with one note each, in the chapters given.
twoFileBook :: Int -> Int -> [Int] -> Book
twoFileBook na nb chapters =
  (bookOf [])
    { bookDocs =
        [ Document fidA [para 0 [txt "甲", Note (at 1) na Nothing (noteBody (at 1) [txt "注甲。"])]],
          Document fidB [Block (atB 0) Nothing Nothing (Paragraph Nothing [txt "乙", Note (atB 1) nb Nothing (noteBody (atB 1) [txt "注乙。"])])]
        ],
      bookChapterOf = chapters
    }

pageOf :: FilePath -> HtmlConfig -> Book -> Text
pageOf p cfg book = maybe "" bodyOf (lookup p (sitePages (renderXhtml cfg ft book)))

chapterNoteTests :: [TestTree]
chapterNoteTests =
  [ testCase "the links of notes in the notation of mark-format, without the text around it (docs/adr/0177)" $ do
      let book = twoFileBook 3 3 [0, 1]
          kanjiCfg = cfg0 {hcNoteNotation = kanjiNotation}
      assertBool "noteref" ("id=\"noteref-3\">三</a>" `T.isInfixOf` pageOf "a.xhtml" kanjiCfg book)
      assertBool "the way back" ("<a href=\"#noteref-3\">三</a> 注甲。" `T.isInfixOf` pageOf "a.xhtml" kanjiCfg book),
    testCase "the links of notes of the default format are Arabic, as before (docs/adr/0177)" $ do
      let book = twoFileBook 3 3 [0, 1]
      assertBool "noteref" ("id=\"noteref-3\">3</a>" `T.isInfixOf` pageOf "a.xhtml" cfg0 book)
      assertBool "the way back" ("<a href=\"#noteref-3\">3</a> 注甲。" `T.isInfixOf` pageOf "a.xhtml" cfg0 book),
    testCase "a chapter of two files: the notes of both at the end of the second, linked across" $ do
      let book = twoFileBook 1 2 [0, 0]
      pageOf "a.xhtml" cfg0 book @?= "<p>甲<a epub:type=\"noteref\" class=\"noteref\" href=\"b.xhtml#note-1\" id=\"noteref-1\">1</a></p>\n"
      pageOf "b.xhtml" cfg0 book
        @?= T.concat
          [ "<p>乙<a epub:type=\"noteref\" class=\"noteref\" href=\"#note-2\" id=\"noteref-2\">2</a></p>\n",
            "<section class=\"notes\">\n<h2>注</h2>\n",
            "<aside epub:type=\"footnote\" id=\"note-1\"><p><a href=\"a.xhtml#noteref-1\">1</a> 注甲。</p></aside>\n",
            "<aside epub:type=\"footnote\" id=\"note-2\"><p><a href=\"#noteref-2\">2</a> 注乙。</p></aside>\n",
            "</section>\n"
          ],
    testCase "two chapters of a file each keep their notes" $ do
      let book = twoFileBook 1 1 [0, 1]
      assertBool "a has its notes" ("id=\"note-1\"><p><a href=\"#noteref-1\">" `T.isInfixOf` pageOf "a.xhtml" cfg0 book)
      assertBool "b has its notes" ("id=\"note-1\"><p><a href=\"#noteref-1\">" `T.isInfixOf` pageOf "b.xhtml" cfg0 book),
    testCase "numbers that meet in a chapter take the place of the file in their ids" $ do
      let book = twoFileBook 1 1 [0, 0]
      assertBool "a" ("href=\"b.xhtml#note-1-1\" id=\"noteref-1-1\"" `T.isInfixOf` pageOf "a.xhtml" cfg0 book)
      let b = pageOf "b.xhtml" cfg0 book
      assertBool "b ref" ("href=\"#note-2-1\" id=\"noteref-2-1\"" `T.isInfixOf` b)
      assertBool "b note 1" ("id=\"note-1-1\"><p><a href=\"a.xhtml#noteref-1-1\">1</a>" `T.isInfixOf` b)
      assertBool "b note 2" ("id=\"note-2-1\"><p><a href=\"#noteref-2-1\">1</a>" `T.isInfixOf` b),
    testCase "the title of the notes is Notes in an English book" $
      assertBool "Notes" ("<h2>Notes</h2>" `T.isInfixOf` pageOf "b.xhtml" cfg0 {hcLanguage = "en"} (twoFileBook 1 2 [0, 0])),
    testCase "the title is not in the navigation of the page" $
      assertBool "no nav" (not ("注" `T.isInfixOf` T.concat [t | (_, t) <- sitePages (renderXhtml cfg0 ft (twoFileBook 1 2 [0, 0])), "<nav" `T.isInfixOf` t]))
  ]

-- | A paragraph style that sets nothing but its rules.
ruled :: Maybe HtmlRule -> Maybe HtmlRule -> HtmlParaStyle
ruled b a = HtmlParaStyle Nothing False 0 "0" "0" noFeatures b a defaultAlignDecls 0 0 "0em" [] Nothing Nothing HtmlOpeningNormal Nothing Nothing

-- | A paragraph style of the defaults of body (docs/adr/0189).
plainPara :: HtmlParaStyle
plainPara = HtmlParaStyle Nothing False 0 "0em" "0em" noFeatures Nothing Nothing defaultAlignDecls 0 0 "0em" [] Nothing Nothing HtmlOpeningNormal Nothing Nothing

-- | Features that set none of the keys of the spacing of characters.
noFeatures :: HtmlFeatures
noFeatures = HtmlFeatures Nothing Nothing Nothing Nothing []

-- | A face that sets neither a font nor a size.
noFace :: Face
noFace = Face Nothing Nothing

-- | The rules of the CSS that have a declaration of the keys of docs/adr/0189, but those of the cells of tables.
alignSpaceLines :: HtmlConfig -> [Text]
alignSpaceLines cfg = [l | l <- cssLines "" cfg, not (".align-" `T.isPrefixOf` l), any (`T.isInfixOf` l) ["text-align: justify", "text-align: start", "text-align: end", "text-align: center", "text-align: left", "text-align: right", "padding-inline-end", "margin-block-start"]]

alignSpaceTests :: [TestTree]
alignSpaceTests =
  [ testCase "root ADR 0397 A3: physical pitch and spacing are emitted independently" $ do
      let ps = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1179648 65536 262144 393216)}
          rendered = cssLines "" cfg0 {hcParaStyles = Map.singleton "dialogue" ps}
      assertBool (show rendered) ("p.ps-dialogue { line-height: 18pt; margin-block: 0; }" `elem` rendered)
      assertBool (show rendered) ("p.ps-dialogue + p.ps-dialogue { margin-block-start: 6pt; }" `elem` rendered),
    testCase "root ADR 0397 A3: unequal styles use the larger absolute gap" $ do
      let a = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1179648 0 393216 0)}
          b = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1048576 262144 0 0)}
          rendered = cssLines "" cfg0 {hcParaStyles = Map.fromList [("a", a), ("b", b)]}
      assertBool (show rendered) ("p.ps-a + p.ps-b:not(.ps-a) { margin-block-start: 6pt; }" `elem` rendered),
    testCase "root ADR 0397 A3: zero physical gap overrides browser paragraph margins" $ do
      let ps = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1179648 0 0 0)}
          rendered = cssLines "" cfg0 {hcParaStyles = Map.singleton "dialogue" ps}
      assertBool (show rendered) ("p.ps-dialogue { line-height: 18pt; margin-block: 0; }" `elem` rendered)
      assertBool (show rendered) ("p.ps-dialogue + p.ps-dialogue { margin-block-start: 0; }" `elem` rendered),
    testCase "root ADR 0397 A3: body spacing does not select other paragraph styles" $ do
      let body = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1179648 0 0 393216)}
          rendered = cssLines "" cfg0 {hcParaStyles = Map.singleton "body" body}
      assertBool (show rendered) ("p:where(:not([class])) + p:where(:not([class])) { margin-block-start: 6pt; }" `elem` rendered)
      assertBool (show rendered) ("p + p { margin-block-start: 6pt; }" `notElem` rendered),
    testCase "root ADR 0397 A3: note interiors retain browser line height" $ do
      let body = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1179648 0 0 393216)}
          rendered = cssLines "" cfg0 {hcParaStyles = Map.singleton "body" body}
      assertBool (show rendered) ("section.notes aside p { line-height: normal; }" `elem` rendered),
    testCase "root ADR 0397 A3: file-local body pitch resets margins without matching styled paragraphs" $ do
      let body = plainPara {hpsPhysical = Just (HtmlPhysicalParagraph 1179648 0 0 393216)}
          local = HtmlLocalStyles Map.empty (Map.singleton "body" body) Nothing Nothing Map.empty
          rendered = cssLines "" cfg0 {hcLocalStyles = Map.singleton fidA local}
      assertBool (show rendered) (any (T.isInfixOf "margin-block: 0; line-height: 18pt;") rendered)
      assertBool (show rendered) ("body.file-1 p:where(:not([class])) + p:where(:not([class])) { margin-block-start: 6pt; }" `elem` rendered),
    testCase "the defaults write no rule" $
      alignSpaceLines cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("quote", plainPara)]} @?= [],
    testCase "the alignment of body when it is not the default, of another style when it is not that of body" $ do
      let centre = plainPara {hpsAlign = ["text-align: center"]}
      alignSpaceLines cfg0 {hcParaStyles = Map.fromList [("body", centre), ("quote", centre), ("letter", plainPara)]}
        @?= ["p { text-align: center; }", "p.ps-letter { text-align: justify; text-align-last: start; }"]
      alignSpaceLines cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("quote", centre)]}
        @?= ["p.ps-quote { text-align: center; }"],
    testCase "end-indent is padding-inline-end" $
      alignSpaceLines cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("quote", plainPara {hpsEndIndent = "2em"})]}
        @?= ["p.ps-quote { padding-inline-end: 2em; }"],
    testCase "the space before and after, the pairs after them, the same style and after a blank line" $
      alignSpaceLines cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("a", plainPara {hpsSpaceAfter = 2}), ("b", plainPara {hpsSpaceBefore = 1, hpsSpaceBetween = 1})]}
        @?= [ "p.ps-a + p.ps-a { margin-block-start: 0; }",
              "p.ps-b + p.ps-b { margin-block-start: 1em; }",
              "p.ps-b { margin-block-start: 1em; }",
              "p.ps-a + :not(.ps-a):not(.blank-line) { margin-block-start: 2em; }",
              "p.ps-a + p.ps-b:not(.ps-a) { margin-block-start: 2em; }",
              "div.blank-line + p.ps-b { margin-block-start: 0; }"
            ],
    testCase "the space after body: the next element without the class of body, not a blank line" $
      alignSpaceLines cfg0 {hcParaStyles = Map.fromList [("body", plainPara {hpsSpaceAfter = 1}), ("quote", plainPara {hpsSpaceBefore = 2})]}
        @?= [ "p + p { margin-block-start: 0; }",
              "p.ps-quote + p.ps-quote { margin-block-start: 0; }",
              "p.ps-quote { margin-block-start: 2em; }",
              "p:not([class]) + :not(p):not(.blank-line), p:not([class]) + p[class] { margin-block-start: 1em; }",
              "p:not([class]) + p.ps-quote { margin-block-start: 2em; }",
              "div.blank-line + p.ps-quote { margin-block-start: 0; }"
            ],
    testCase "a file's styles write the alignment, the end indent and the spaces again" $ do
      let local = HtmlLocalStyles Map.empty (Map.fromList [("quote", plainPara {hpsAlign = ["text-align: end"], hpsEndIndent = "1em", hpsSpaceBefore = 1})]) Nothing Nothing Map.empty
          cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("quote", plainPara)], hcLocalStyles = Map.fromList [(fidA, local)]}
      cssLines "body.file-1 p.ps-quote {" cfg
        @?= ["body.file-1 p.ps-quote { font-family: inherit; margin-block: 1em; margin-block-start: 1em; padding-inline-start: 0em; text-indent: 0em; padding-inline-end: 1em; text-align: end; }"]
      cssLines "body.file-1 p.ps-quote + p.ps-quote" cfg @?= ["body.file-1 p.ps-quote + p.ps-quote { margin-block-start: 0; }"]
      cssLines "body.file-1 div.blank-line" cfg @?= ["body.file-1 div.blank-line + p.ps-quote { margin-block-start: 0; }"]
      let reset = HtmlLocalStyles Map.empty (Map.fromList [("quote", plainPara {hpsEndIndent = "1em"})]) Nothing Nothing Map.empty
      cssLines "body.file-1 p.ps-quote {" cfg {hcLocalStyles = Map.fromList [(fidA, reset)]}
        @?= ["body.file-1 p.ps-quote { font-family: inherit; margin-block: 1em; padding-inline-start: 0em; text-indent: 0em; padding-inline-end: 1em; text-align: start; text-align-last: auto; }"]
  ]

-- | The winning margin-block-start of each element of a page of the site's CSS (docs/adr/0217).
winners :: HtmlConfig -> Page -> [Maybe Text]
winners cfg page = either error (map (fmap wValue)) (winningMarginStarts (siteCss (renderXhtml cfg ft (bookOf []))) page)

fileSpaceTests :: [TestTree]
fileSpaceTests =
  [ testCase "H2: a space after put back to 0 in the file leaves no rule of style.toml on its pages" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("note", plainPara {hpsSpaceAfter = 2})], hcLocalStyles = Map.fromList [(fidA, local [("note", plainPara)])]}
      winners cfg (Page ["file-1"] [Elem "p" ["ps-note"], Elem "p" []]) @?= [Just "1em", Nothing]
      -- the pages of the other files keep the rule of style.toml
      winners cfg (Page [] [Elem "p" ["ps-note"], Elem "p" []]) @?= [Nothing, Just "2em"],
    testCase "H1: a pair whose space before is put back to 0 in the file is the space after" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("a", plainPara {hpsSpaceAfter = 1}), ("b", plainPara {hpsSpaceBefore = 3})], hcLocalStyles = Map.fromList [(fidA, local [("b", plainPara)])]}
      winners cfg (Page ["file-1"] [Elem "p" ["ps-a"], Elem "p" ["ps-b"]]) @?= [Nothing, Just "1em"]
      winners cfg (Page [] [Elem "p" ["ps-a"], Elem "p" ["ps-b"]]) @?= [Nothing, Just "3em"],
    testCase "H1: body put back to 0 in the file, the space before of another style is kept on the other pages" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara {hpsSpaceBefore = 1}), ("b", plainPara {hpsSpaceBefore = 3})], hcLocalStyles = Map.fromList [(fidA, local [("body", plainPara)])]}
      winners cfg (Page [] [Elem "h2" [], Elem "p" ["ps-b"]]) @?= [Nothing, Just "3em"]
      winners cfg (Page ["file-1"] [Elem "h2" [], Elem "p" ["ps-b"]]) @?= [Nothing, Just "3em"],
    testCase "H4: no file defines a paragraph style, no :not() of the files" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara {hpsSpaceAfter = 1}), ("b", plainPara {hpsSpaceBefore = 3})]}
      filter (".file-" `T.isInfixOf`) (cssLines "" cfg) @?= []
  ]
  where
    local ps = HtmlLocalStyles Map.empty (Map.fromList ps) Nothing Nothing Map.empty

-- | A paragraph style of a box of a key with its declarations (docs/adr/0271).
boxed :: Text -> HtmlParaStyle
boxed key = plainPara {hpsBox = Just (HtmlBox key ["background-color: rgb(230, 230, 230)", "padding: 0.5em"])}

-- | A paragraph of a style.
styled :: Int -> Text -> Block
styled n st = Block (at n) Nothing Nothing (Paragraph (Just (styleNamed st)) [txt "x"])

boxTests :: [TestTree]
boxTests =
  [ testCase "paragraphs of equal boxes in a row are one div of the class of the first; another box or none is not in it" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("col", boxed "a"), ("title", boxed "a"), ("note", boxed "b")]}
          body = bodyA cfg (bookOf [styled 0 "title", styled 1 "col", para 2 [txt "y"], styled 3 "col", styled 4 "note"])
      body
        @?= T.concat
          [ "<div class=\"box box-title\">\n<p class=\"ps-title\">x</p>\n<p class=\"ps-col\">x</p>\n</div>\n",
            "<p>y</p>\n",
            "<div class=\"box box-col\">\n<p class=\"ps-col\">x</p>\n</div>\n",
            "<div class=\"box box-note\">\n<p class=\"ps-note\">x</p>\n</div>\n"
          ],
    testCase "a break before goes on the div; a paragraph that starts a page starts another box; a blank line ends one" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("col", boxed "a"), ("top", (boxed "a") {hpsBreaks = ["break-before: page"]})]}
          body = bodyA cfg (bookOf [Block (at 0) Nothing Nothing (ForcedBreak BreakPage), styled 1 "col", styled 2 "top", Block (at 3) Nothing Nothing (BlankLines 1), styled 4 "col"])
      body
        @?= T.concat
          [ "<div class=\"box box-col\" data-break-before=\"page\">\n<p class=\"ps-col\">x</p>\n</div>\n",
            "<div class=\"box box-top\" style=\"margin-block-end:0\">\n<p class=\"ps-top\" style=\"margin-block-end:0\">x</p>\n</div>\n",
            "<div class=\"blank-line\"><br/></div>\n",
            "<div class=\"box box-col\" style=\"margin-block-start:0\">\n<p class=\"ps-col\" style=\"margin-block-start:0\">x</p>\n</div>\n"
          ],
    testCase "the rule of the box; no indent and no outer margin of the paragraphs in a box; the spaces before and after on the box" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara {hpsSpaceAfter = 2}), ("col", (boxed "a") {hpsSpaceBefore = 1, hpsSpaceAfter = 3})]}
      cssLines "div.box" cfg
        @?= [ "div.box-col { background-color: rgb(230, 230, 230); padding: 0.5em; }",
              "div.box > p { padding-inline-start: 0; padding-inline-end: 0; }",
              "div.box > p:first-child { margin-block-start: 0; }",
              "div.box > p:last-child { margin-block-end: 0; }",
              "div.box:has(> p.ps-col:first-child) { margin-block-start: 1em; }",
              "div.box:has(> p.ps-col:last-child) { margin-block-end: 3em; }"
            ]
      cssLines "p:not([class]) + div.box" cfg @?= ["p:not([class]) + div.box:has(> p.ps-col:first-child) { margin-block-start: 2em; }"],
    testCase "a book without boxes writes no rule of a box, and the rule of pre is as it was" $ do
      let cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("col", boxed "a")]}
      cssLines "div.box" cfg0 {hcParaStyles = Map.fromList [("body", plainPara)]} @?= []
      cssLines "pre" cfg @?= cssLines "pre" cfg0
  ]

-- | A solid rule of 0.5pt as wide as the line, 1em above and nothing below.
solid :: HtmlRule
solid = HtmlRule (Just "100%") Nothing Nothing "0.5pt solid" "1em" "0"

ruleTests :: [TestTree]
ruleTests =
  [ testCase "the rule before a paragraph style is its ::before, a block with a border, space-before above and space-after below" $
      cssLines "p.ps-sec::" cfg0 {hcParaStyles = Map.fromList [("sec", ruled (Just solid) Nothing)]}
        @?= ["p.ps-sec::before { content: \"\"; display: block; width: 100%; border-block-start: 0.5pt solid; margin-block: 1em 0; }"],
    testCase "the rule after is ::after with the same order of spaces" $
      cssLines "p.ps-sec::" cfg0 {hcParaStyles = Map.fromList [("sec", ruled Nothing (Just solid {hrOuter = "2pt", hrInner = "3pt"}))]}
        @?= ["p.ps-sec::after { content: \"\"; display: block; width: 100%; border-block-start: 0.5pt solid; margin-block: 2pt 3pt; }"],
    testCase "indents without a width are margin-inline-start and margin-inline-end, and no width" $
      cssLines "p.ps-sec::" cfg0 {hcParaStyles = Map.fromList [("sec", ruled (Just (HtmlRule Nothing (Just "-2em") (Just "1em") "1pt dashed rgb(255, 0, 0)" "0" "0")) Nothing)]}
        @?= ["p.ps-sec::before { content: \"\"; display: block; border-block-start: 1pt dashed rgb(255, 0, 0); margin-block: 0 0; margin-inline-start: -2em; margin-inline-end: 1em; }"],
    testCase "the rules of the body style go to the paragraphs without a class" $
      map (T.takeWhile (/= ' ')) (cssLines "p:not([class])::" cfg0 {hcParaStyles = Map.fromList [("body", ruled (Just solid) (Just solid))]})
        @?= ["p:not([class])::before", "p:not([class])::after"],
    testCase "the code style writes no rules" $
      filter ("::" `T.isInfixOf`) (cssLines "p" cfg0 {hcParaStyles = Map.fromList [("code", ruled (Just solid) (Just solid))]}) @?= [],
    testCase "the rules of a heading level are h<level>::before and ::after; a level without rules writes none" $
      map (T.takeWhile (/= ' ')) (cssLines "h" cfg0 {hcHeadingRules = Map.fromList [(1, (Nothing, Nothing)), (3, (Just solid, Just solid))]})
        @?= ["h3::before", "h3::after"]
  ]

tests :: [TestTree]
tests =
  [ testCase "root ADR 0850 I4: a table of contents set by hand is the list of a @toc without a body of its depth, in HTML and in XHTML" $
      forM_ [1 .. 3] $ \depth -> do
        let heading n l = Block (at n) Nothing Nothing (Heading l noHeadingAttrs [Text (at (n + 1)) "題"])
            book toc = assembled [Block (at 1) Nothing Nothing toc : [heading (10 * l) l | l <- [1 .. 3]]]
            byHand = book (TocBlock depth (para 2 [CharStyle (at 3) "strong" [Text (at 4) "手で組んだ目次"]] :| []))
            made = book (ChannelOutput (TocOutput depth))
            parts site = (sitePages site, siteCss site, siteAssets site, siteLicenses site, siteDiagnostics site)
        forM_ [byHand, automaticToc byHand] $ \b -> do
          parts (renderHtml cfg0 ft b) @?= parts (renderHtml cfg0 ft made)
          parts (renderXhtml cfg0 ft b) @?= parts (renderXhtml cfg0 ft made)
        assertBool "the list" (T.count "<li" (bodyA cfg0 byHand) == depth),
    testCase "root ADR 0470 I5: HTML consumes note-local ordinals without changing shared-span legacy marks" $
      forM_ [(channel, variant) | channel <- [FootnoteChannel, SidenoteChannel, EndnoteChannel], variant <- [0 :: Int .. 3]] $ \(channel, variant) -> do
        let note = case channel of FootnoteChannel -> Note; SidenoteChannel -> Sidenote; EndnoteChannel -> Endnote
            items = [citeItem "a"]
            mark = Cite (at 3) items
            noteBodyOf :: Int -> [Block]
            noteBodyOf n = if n == 1 then [para 4 first, para 5 [mark]] else [para 4 [mark]]
            raw = Cite (at 3) [citeItem "a"]
            first = case variant of
              1 -> [Ruby (at 3) () (RubyAnnotation [raw] "a" Nothing defaultRubyOptions), Ruby (at 3) () (RubyAnnotation [raw] "b" Nothing defaultRubyOptions)]
              2 -> [CharStyle (at 3) "strong" [Lang (at 3) "ja" [mark, mark]]]
              3 -> [Kenten (at 3) Nothing [Ruby (at 3) () (RubyAnnotation [raw] "a" Nothing defaultRubyOptions), mark]]
              _ -> [mark, mark]
            base =
              (bookOf [para 0 [mark, note (at 1) 1 Nothing (noteBodyOf 1), note (at 1) 2 Nothing (noteBodyOf 2)]])
                { bookBibliographies = [(Nothing, [("a", 1)])],
                  bookCiteMarks = Map.singleton (fidA, at 3) (Nothing, 1),
                  bookCitationPieces = Map.singleton (at 3) [(items, [CiteText "GLOBAL"])]
                }
            table = Map.fromList [(NoteCitationContext (at 1) channel n occurrence, (at 3, items, [CiteText text])) | (n, occurrence, text) <- [(1, 0, "N1-0"), (1, 1, "N1-1"), (1, 2, "N1-2"), (2, 0, "N2-0")]]
            output = bodyA cfg0 base {bookNoteCitationPieces = table}
        forM_ ["N1-0", "N1-1", "N1-2", "N2-0"] $ \text -> T.count text output @?= 1
        T.count "GLOBAL" output @?= 1
        T.count "GLOBAL" (bodyA cfg0 base) @?= 5
        let equivalent = Map.map (\(source, values, _) -> (source, values, [CiteText "GLOBAL"])) table
            mismatched = Map.map (\(source, _, pieces) -> (source, [citeItem "different"], pieces)) table
        bodyA cfg0 base {bookNoteCitationPieces = equivalent} @?= bodyA cfg0 base
        bodyA cfg0 base {bookNoteCitationPieces = mismatched} @?= bodyA cfg0 base,
    testCase "root ADR 0468 I2: heading style has its own selector without paragraph spacing" $ do
      let h = HtmlHeadingStyle "title" (Just "20pt") ["text-align: center"] noFeatures Nothing
          cfg = cfg0 {hcHeadingStyles = Map.singleton 1 h}
          book = bookOf [Block (at 1) Nothing Nothing (Heading 1 noHeadingAttrs [Text (at 1) "題名"])]
      assertBool "heading class" ("class=\"ps-title\"" `T.isInfixOf` bodyA cfg book)
      let rules = cssLines "h1.ps-title" cfg
      assertBool "pitch and alignment" (any (T.isInfixOf "line-height: 20pt") rules && any (T.isInfixOf "text-align: center") rules)
      assertBool "no padding or margin" (all (\r -> not ("padding" `T.isInfixOf` r || "margin" `T.isInfixOf` r)) rules),
    testCase "root ADR 0398 A2: text and rule separators are distinct XHTML blocks" $ do
      let a = Block (at 1) Nothing Nothing (Separator "scene")
          b = Block (at 2) Nothing Nothing (Separator "rule")
          appearances = Map.fromList [((at 1, "scene"), SeparatorTextAppearance 1 1 "center" "＊" Nothing), ((at 2, "rule"), SeparatorRuleAppearance 1 1 "end" Nothing 19660 Nothing StrokeSolid)]
          body = bodyA cfg0 ((bookOf [a, b]) {bookSeparators = appearances})
      assertBool "text" ("class=\"separator separator-text\"" `T.isInfixOf` body)
      assertBool "rule" ("class=\"separator separator-rule\"" `T.isInfixOf` body)
      assertBool "one line, margins" ("block-size: 1lh" `T.isInfixOf` siteCss (renderXhtml cfg0 ft ((bookOf [a, b]) {bookSeparators = appearances}))),
    testCase "root ADR 0398 I4: separator boundaries override global and file paragraph margins" $ do
      let sep = Block (at 2) Nothing Nothing (Separator "scene")
          ps = plainPara {hpsSpaceBefore = 2, hpsSpaceAfter = 3, hpsSpaceBetween = 4}
          cfg = cfg0 {hcParaStyles = Map.fromList [("body", ps), ("quote", ps)], hcLocalStyles = Map.singleton fidA (HtmlLocalStyles Map.empty (Map.singleton "quote" ps) Nothing Nothing Map.empty)}
          book = (bookOf [styled 1 "quote", sep, para 3 [txt "after"]]) {bookSeparators = Map.singleton (at 2, "scene") (SeparatorTextAppearance 0 0 "center" "*" Nothing)}
          body = bodyA cfg book
      assertBool "preceding paragraph has no boundary margin" ("<p class=\"ps-quote\" style=\"margin-block-end:0\">" `T.isInfixOf` body)
      assertBool "following paragraph has no boundary margin" ("<p style=\"margin-block-start:0\">" `T.isInfixOf` body),
    testCase "root ADR 0398 I4: generated paragraphs sharing a source span retain non-boundary spacing" $ do
      let paragraph text = Block (at 1) Nothing Nothing (Paragraph Nothing [txt text])
          sep = Block (at 2) Nothing Nothing (Separator "scene")
          book = (bookOf [paragraph "first", paragraph "before", sep, paragraph "after", paragraph "last"]) {bookSeparators = Map.singleton (at 2, "scene") (SeparatorTextAppearance 0 0 "center" "*" Nothing)}
          body = bodyA cfg0 book
      assertBool "first paragraph is unchanged" ("<p>first</p>" `T.isInfixOf` body)
      assertBool "last paragraph is unchanged" ("<p>last</p>" `T.isInfixOf` body),
    testCase "root ADR 0398 I4: adjacent visible separators serialize one maximum margin in both writing modes" $ do
      let a = Block (at 1) Nothing Nothing (Separator "a")
          b = Block (at 3) Nothing Nothing (Separator "b")
          blank = Block (at 2) Nothing Nothing (BlankLines 4)
          appearances = Map.fromList [((at 1, "a"), SeparatorTextAppearance 0 2 "center" "A" Nothing), ((at 3, "b"), SeparatorTextAppearance 3 0 "center" "B" Nothing)]
      mapM_
        ( \vertical ->
            mapM_
              ( \(between, margin) -> do
                  let body = bodyA (cfg0 {hcVertical = vertical}) ((bookOf ([a] <> between <> [b])) {bookSeparators = appearances})
                  assertBool "first separator ends at zero" ("margin-block-start:0lh;margin-block-end:0lh\"><span>A" `T.isInfixOf` body)
                  assertBool "next separator owns the maximum" (("margin-block-start:" <> margin <> "lh;margin-block-end:0lh\"><span>B") `T.isInfixOf` body)
                  T.count "<br/>" body @?= 0
              )
              [([], "3"), ([blank], "4")]
        )
        [False, True],
    testCase "root ADR 0398 I4: explicit blank lines and visible margins use the maximum" $ do
      let sep = Block (at 2) Nothing Nothing (Separator "scene")
          before = Block (at 1) Nothing Nothing (Paragraph Nothing [Text (at 1) "前"])
          lastPara = Block (at 4) Nothing Nothing (Paragraph Nothing [Text (at 4) "後"])
          blank = Block (at 3) Nothing Nothing (BlankLines 2)
          appearances = Map.singleton (at 2, "scene") (SeparatorTextAppearance 1 1 "center" "＊" Nothing)
          body = bodyA cfg0 ((bookOf [before, blank, sep, blank, lastPara]) {bookSeparators = appearances})
      assertBool "before max" ("class=\"blank-line\"" `T.isInfixOf` body)
      T.count "<br/>" body @?= 3,
    testCase "root ADR 0398 A2 A4: rule stroke parameters and vertical direction remain in SVG" $ do
      let rule stroke = (bookOf [Block (at 1) Nothing Nothing (Separator "scene")]) {bookSeparators = Map.singleton (at 1, "scene") (SeparatorRuleAppearance 0 0 "center" (Just 655360) 32768 Nothing stroke)}
          dashed = bodyA cfg0 (rule (StrokeDashed 131072 65536))
          dotted = bodyA cfg0 (rule (StrokeDotted 65536))
          japanese = bodyA cfg0 (rule (StrokeJapaneseDots 65536))
          multiple = bodyA cfg0 (rule (StrokeMulti [1, 1, 1]))
          wavy = bodyA cfg0 (rule StrokeWavy)
          vertical = bodyA (cfg0 {hcVertical = True}) (rule (StrokeDashed 131072 65536))
      assertBool "dash and gap" ("stroke-dasharray=\"2pt 1pt\"" `T.isInfixOf` dashed)
      assertBool "round dots" ("stroke-linecap=\"round\"" `T.isInfixOf` dotted)
      assertBool "square dots" ("stroke-linecap=\"square\"" `T.isInfixOf` japanese)
      assertBool "multiple strokes" (T.count "<line" multiple == 2)
      assertBool "wavy path" ("<path" `T.isInfixOf` wavy)
      assertBool "vertical path" ("y2=\"100%\"" `T.isInfixOf` vertical),
    testCase "root ADR 0398 A2: a rule line spans the whole SVG, the measure, in both writing modes" $ do
      let rule = (bookOf [Block (at 1) Nothing Nothing (Separator "scene")]) {bookSeparators = Map.singleton (at 1, "scene") (SeparatorRuleAppearance 1 1 "center" Nothing 32768 Nothing StrokeSolid)}
          horizontal = bodyA cfg0 rule
          vertical = bodyA (cfg0 {hcVertical = True}) rule
      assertBool (T.unpack horizontal) ("inline-size:100%" `T.isInfixOf` horizontal)
      assertBool (T.unpack horizontal) ("<line x1=\"0\" y1=\"50%\" x2=\"100%\" y2=\"50%\"" `T.isInfixOf` horizontal)
      assertBool (T.unpack vertical) ("<line x1=\"50%\" y1=\"0\" x2=\"50%\" y2=\"100%\"" `T.isInfixOf` vertical),
    testCase "root ADR 0398 A4: paragraphs next to blank lines drop their margin on that side in both writing modes" $
      mapM_
        ( \vertical -> do
            let blank n = Block (at 2) Nothing Nothing (BlankLines n)
                body = bodyA (cfg0 {hcVertical = vertical}) (bookOf [para 1 [txt "a"], blank 2, para 3 [txt "b"], para 4 [txt "c"]])
            assertBool (T.unpack body) ("<p style=\"margin-block-end:0\">a</p>\n<div class=\"blank-line\"><br/><br/></div>\n<p style=\"margin-block-start:0\">b</p>\n<p>c</p>\n" `T.isInfixOf` body)
        )
        [False, True],
    testCase "root ADR 0398 A4: no blank line is written before a break, so the paragraph keeps its margin" $ do
      let body = bodyA cfg0 (bookOf [para 1 [txt "a"], Block (at 2) Nothing Nothing (BlankLines 2), Block (at 3) Nothing Nothing (ForcedBreak BreakPage), para 4 [txt "b"]])
      assertBool (T.unpack body) ("<p>a</p>" `T.isInfixOf` body)
      T.count "<br/>" body @?= 0,
    testGroup "the rules of paragraph styles and headings (golem-driver ADR 0027)" ruleTests,
    testGroup "the boxes of paragraph styles (docs/adr/0271)" boxTests,
    testGroup "the alignment, spaces and end indent of paragraph styles (docs/adr/0189)" alignSpaceTests,
    testGroup "the spaces of paragraph styles redefined in files (docs/adr/0217)" fileSpaceTests,
    testGroup "blocks" blockTests,
    testGroup
      "colours: R = 255 × (1 − C) × (1 − K), rounded"
      [ testCase "white for no ink" $ cmykToRgb (0, 0, 0, 0) @?= (255, 255, 255),
        testCase "black for full K" $ cmykToRgb (0, 0, 0, 100) @?= (0, 0, 0),
        -- 255 × 0.8 × 0.9 = 183.6, 255 × 0.6 × 0.9 = 137.7, 255 × 0.4 × 0.9 = 91.8
        testCase "K scales every channel" $ cmykToRgb (20, 40, 60, 10) @?= (184, 138, 92),
        testCase "a swatch is a CSS rule with rgb()" $
          -- 255 × 0.2 = 51
          cssLines ".swatch-" cfg0 {hcSwatches = Map.fromList [("accent", (0, 80, 100, 0))]} @?= [".swatch-accent { color: rgb(255, 51, 0); }"],
        testCase "ADR 0363: the list marker alone takes the colour and size" $ do
          let accent = HtmlCharStyle Nothing False False (Just "accent") noFeatures False Nothing Nothing Nothing [] False (Just "2em")
              cfg = cfg0 {hcSwatches = Map.singleton "accent" (0, 80, 100, 0), hcCharStyles = Map.singleton "accent" accent, hcLists = Just (HtmlLists ("•" :| []) (defaultNumberFormat False :| []) Nothing (Just "accent"))}
          cssLines ":is(ol, ul)" cfg @?= [":is(ol, ul)[class^=\"list-\"] > li::marker { color: rgb(255, 51, 0); font-size: 2em; }"]
          cssLines ":is(ol, ul)" cfg0 @?= [],
        testCase "a character style with a swatch has its rgb() colour" $
          let term = HtmlCharStyle Nothing False False (Just "accent") noFeatures False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcSwatches = Map.fromList [("accent", (0, 80, 100, 0))], hcCharStyles = Map.fromList [("term", term)]}
           in cssLines ".cs-term" cfg @?= [".cs-term { color: rgb(255, 51, 0); }"],
        -- the background and the padding of inline code (golem-driver ADR 0029)
        testCase "code with a background: background-color and padding-inline" $
          let code = HtmlCharStyle Nothing False False Nothing noFeatures True (Just "code-bg") (Just "0.25em") Nothing [] False Nothing
              cfg = cfg0 {hcSwatches = Map.fromList [("code-bg", (0, 0, 0, 8))], hcCharStyles = Map.fromList [("code", code)]}
           in cssLines "code {" cfg @?= ["code { background-color: rgb(235, 235, 235); padding-inline: 0.25em; }"],
        testCase "a style based on code with a background: the same two in its cs- rule" $
          let path = HtmlCharStyle Nothing False False Nothing noFeatures True (Just "code-bg") (Just "0.25em") Nothing [] False Nothing
              cfg = cfg0 {hcSwatches = Map.fromList [("code-bg", (0, 0, 0, 8))], hcCharStyles = Map.fromList [("path", path)]}
           in cssLines ".cs-path" cfg @?= [".cs-path { hyphens: none; background-color: rgb(235, 235, 235); padding-inline: 0.25em; }"],
        testCase "ADR 0369 I1: inv1_ruby_reading_style_case_1 no reading style writes no rule for rt" $
          let accent = HtmlCharStyle Nothing False False (Just "accent") noFeatures False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcSwatches = Map.fromList [("accent", (0, 80, 100, 0))], hcCharStyles = Map.fromList [("accent", accent)]}
           in cssLines "ruby > rt" cfg @?= [],
        testCase "ADR 0369 I1: inv1_ruby_reading_style_case_2 a colour alone: the colour and half the size" $
          let accent = HtmlCharStyle Nothing False False (Just "accent") noFeatures False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcRubyReadingStyle = Just "accent", hcSwatches = Map.fromList [("accent", (0, 80, 100, 0))], hcCharStyles = Map.fromList [("accent", accent)]}
           in cssLines "ruby > rt" cfg @?= ["ruby > rt { color: rgb(255, 51, 0); font-size: 0.5em; }"],
        testCase "ADR 0369 I1: inv1_ruby_reading_style_case_3 a size: that size" $
          let large = HtmlCharStyle Nothing False False Nothing noFeatures False Nothing Nothing Nothing [] False (Just "8pt")
              cfg = cfg0 {hcRubyReadingStyle = Just "large", hcCharStyles = Map.fromList [("large", large)]}
           in cssLines "ruby > rt" cfg @?= ["ruby > rt { font-size: 8pt; }"],
        testCase "ADR 0369 I1: the reading style is on rt alone, not on the base" $
          let accent = HtmlCharStyle Nothing False False (Just "accent") noFeatures False Nothing Nothing Nothing [] False (Just "0.8em")
              cfg = cfg0 {hcRubyReadingStyle = Just "accent", hcSwatches = Map.fromList [("accent", (0, 80, 100, 0))], hcCharStyles = Map.fromList [("accent", accent)]}
           in [l | l <- cssLines "ruby" cfg, not ("ruby > rt " `T.isPrefixOf` l)] @?= cssLines "ruby" cfg {hcRubyReadingStyle = Nothing},
        testCase "ADR 0369 I1: a local reading style inherits only character properties" $
          let local = HtmlCharStyle Nothing False False Nothing noFeatures False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcRubyReadingStyle = Just "reading", hcLocalStyles = Map.singleton fidA (HtmlLocalStyles (Map.singleton "reading" local) Map.empty Nothing Nothing Map.empty)}
           in cssLines "body.file-1 ruby > rt" cfg
                @?= ["body.file-1 ruby > rt { font-family: inherit; color: inherit; font-weight: inherit; font-style: inherit; font-size: 0.5em; }"],
        testCase "a file's code style without a background resets them: transparent and 0" $
          let code = HtmlCharStyle Nothing False False Nothing noFeatures True Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcLocalStyles = Map.fromList [(fidA, HtmlLocalStyles (Map.fromList [("code", code)]) Map.empty Nothing Nothing Map.empty)]}
           in cssLines "body.file-1 code" cfg
                @?= ["body.file-1 code { font-family: inherit; font-weight: normal; font-style: normal; color: inherit; background-color: transparent; padding-inline: 0; }"],
        testCase "a file's code style with a background has its rgb() and padding" $
          let code = HtmlCharStyle Nothing False False Nothing noFeatures True (Just "code-bg") (Just "0.25em") Nothing [] False Nothing
              cfg = cfg0 {hcSwatches = Map.fromList [("code-bg", (0, 0, 0, 8))], hcLocalStyles = Map.fromList [(fidA, HtmlLocalStyles (Map.fromList [("code", code)]) Map.empty Nothing Nothing Map.empty)]}
           in cssLines "body.file-1 code" cfg
                @?= ["body.file-1 code { font-family: inherit; font-weight: normal; font-style: normal; color: inherit; background-color: rgb(235, 235, 235); padding-inline: 0.25em; }"],
        testCase "a file's character style that is not code has no background" $
          let term = HtmlCharStyle Nothing False False Nothing noFeatures False (Just "code-bg") (Just "0.25em") Nothing [] False Nothing
              cfg = cfg0 {hcSwatches = Map.fromList [("code-bg", (0, 0, 0, 8))], hcLocalStyles = Map.fromList [(fidA, HtmlLocalStyles (Map.fromList [("term", term)]) Map.empty Nothing Nothing Map.empty)]}
           in cssLines "body.file-1 .cs-term" cfg
                @?= ["body.file-1 .cs-term { font-family: inherit; font-weight: normal; font-style: normal; color: inherit; }"],
        testCase "a background swatch that is not defined writes no background-color" $
          let code = HtmlCharStyle Nothing False False Nothing noFeatures True (Just "nowhere") (Just "0.25em") Nothing [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("code", code)]}
           in cssLines "code {" cfg @?= ["code { padding-inline: 0.25em; }"],
        -- a range that does not break (docs/adr ADR 0272)
        testCase "a character style that does not break: white-space: nowrap in its cs- rule" $
          let nb = HtmlCharStyle Nothing False False Nothing noFeatures False Nothing Nothing Nothing [] True Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("no-break", nb)]}
           in cssLines ".cs-no-break" cfg @?= [".cs-no-break { white-space: nowrap; }"],
        testCase "a soft hyphen stays as it is in the HTML (docs/adr ADR 0272)" $
          bodyA cfg0 (bookOf [para 0 [txt "in\xAD\&com"]]) @?= "<p>in\xAD\&com</p>\n",
        testCase "code without a background: padding-inline only" $
          let code = HtmlCharStyle Nothing False False Nothing noFeatures True Nothing (Just "0.25em") Nothing [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("code", code)]}
           in cssLines "code {" cfg @?= ["code { padding-inline: 0.25em; }"],
        -- the OpenType features of a style (docs/adr/0268)
        testCase "features are one font-feature-settings" $
          let sc = HtmlCharStyle Nothing False False Nothing noFeatures {hfOpenType = [("smcp", 1), ("liga", 0)]} False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("sc", sc)]}
           in cssLines ".cs-sc" cfg @?= [".cs-sc { font-feature-settings: \"smcp\" 1, \"liga\" 0; }"],
        testCase "proportional-metrics adds palt to the end of the same declaration" $
          let sc = HtmlCharStyle Nothing False False Nothing noFeatures {hfOpenType = [("smcp", 1), ("liga", 0), ("salt", 2)], hfProportional = Just True} False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("sc", sc)]}
           in cssLines ".cs-sc" cfg @?= [".cs-sc { font-feature-settings: \"smcp\" 1, \"liga\" 0, \"salt\" 2, \"palt\" 1; }"],
        testCase "a paragraph style's features are in its rule" $
          let ps = plainPara {hpsFeatures = noFeatures {hfOpenType = [("tnum", 1)]}}
              cfg = cfg0 {hcParaStyles = Map.fromList [("table-cell", ps)]}
           in assertBool (show (cssLines "p.ps-table-cell" cfg)) (any ("font-feature-settings: \"tnum\" 1;" `T.isInfixOf`) (cssLines "p.ps-table-cell" cfg)),
        testCase "a style without features has the CSS of before" $
          let tight = HtmlCharStyle Nothing False False Nothing noFeatures {hfProportional = Just True} False Nothing Nothing Nothing [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("tight", tight)]}
           in cssLines ".cs-tight" cfg @?= [".cs-tight { font-feature-settings: \"palt\" 1; }"],
        -- superscript and subscript (docs/adr/0269)
        testCase "the built-in superscript and subscript are sup and sub without a class" $
          let pos e = HtmlCharStyle Nothing False False Nothing noFeatures False Nothing Nothing (Just e) [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("superscript", pos "sup"), ("subscript", pos "sub")]}
           in bodyA cfg (bookOf [para 0 [txt "m", CharStyle (at 1) "superscript" [txt "2"], txt "H", CharStyle (at 2) "subscript" [txt "2"], txt "O"]])
                @?= "<p>m<sup>2</sup>H<sub>2</sub>O</p>\n",
        testCase "another style of a position is sup or sub with its class" $
          let x = HtmlCharStyle Nothing False False Nothing noFeatures False Nothing Nothing (Just "sup") [] False Nothing
              cfg = cfg0 {hcCharStyles = Map.fromList [("x", x)]}
           in bodyA cfg (bookOf [para 0 [CharStyle (at 1) "x" [txt "2"]]]) @?= "<p><sup class=\"cs-x\">2</sup></p>\n",
        testCase "coloured text is a span with the class of its swatch" $
          bodyA cfg0 (bookOf [para 0 [Color (at 1) "accent" [txt "赤"]]]) @?= "<p><span class=\"swatch-accent\">赤</span></p>\n"
      ],
    testCase "the page is polyglot XHTML in the language of the book" $
      let page = fromMaybe "" (lookup "a.xhtml" (sitePages (renderXhtml cfg0 ft (bookOf [para 0 [txt "本文"]]))))
       in T.takeWhile (/= '>') (snd (T.breakOn "<html" page)) @?= "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"ja\" xml:lang=\"ja\"",
    testCase "text is escaped for XML" $
      bodyA cfg0 (bookOf [para 0 [txt "a < b & \"c\" > d"]]) @?= "<p>a &lt; b &amp; &quot;c&quot; &gt; d</p>\n",
    testCase "a sidenote is a numbered mark and an aside after the paragraph" $
      bodyA cfg0 (bookOf [para 0 [txt "本文", Sidenote (at 1) 1 Nothing (noteBody (at 1) [txt "補足。"]), txt "。"]])
        @?= "<p>本文<sup class=\"sidenote-ref\">1</sup>。</p>\n<aside class=\"sidenote\"><span class=\"number\">1</span>補足。</aside>\n",
    testGroup "golem-html ADR 0001: the body of a sidenote is written once, after the element its mark is in" $
      let side i n t = Sidenote (at i) n Nothing (noteBody (at i) [txt t])
          mark n = "<sup class=\"sidenote-ref\">" <> n <> "</sup>"
          beside n t = "<aside class=\"sidenote\"><span class=\"number\">" <> n <> "</span>" <> t <> "</aside>\n"
          noteMark = "<a epub:type=\"noteref\" class=\"noteref\" href=\"#note-1\" id=\"noteref-1\">1</a>"
          out bodies = bodyA cfg0 (bookOf [Block (at i) Nothing Nothing b | (i, b) <- zip [0, 10 ..] bodies])
       in [ testCase "a heading" $ do
              let html = out [Heading 1 noHeadingAttrs [txt "題", side 1 1 "補足。"]]
              assertBool (T.unpack html) (("題" <> mark "1" <> "</h1>\n" <> beside "1" "補足。") `T.isSuffixOf` html),
            testCase "an item of one paragraph, an item in an item, and an item of two paragraphs" $
              out [BulletList [ListItem Nothing [para 1 [txt "甲", side 2 1 "一。"]], ListItem Nothing [para 3 [txt "乙"], Block (at 4) Nothing Nothing (OrderedList [ListItem Nothing [para 5 [txt "丙", side 6 2 "二。"]]])], ListItem Nothing [para 7 [txt "丁", side 8 3 "三。"], para 9 [txt "戊"]]]]
                @?= T.concat
                  [ "<ul>\n<li>甲" <> mark "1" <> "\n" <> beside "1" "一。" <> "</li>\n",
                    "<li>\n<p>乙</p>\n<ol>\n<li>丙" <> mark "2" <> "\n" <> beside "2" "二。" <> "</li>\n</ol>\n</li>\n",
                    "<li>\n<p>丁" <> mark "3" <> "</p>\n" <> beside "3" "三。" <> "<p>戊</p>\n</li>\n</ul>\n"
                  ],
            testCase "the terms of a definition list: at the start of the first definition, for HTML has no aside in dl or dt" $ do
              out [DefList [DefGroup [[txt "甲", side 1 1 "一。"], [txt "乙", side 2 2 "二。"]] [[para 3 [txt "説明", side 4 3 "三。"]], [para 5 [txt "別"]]]]]
                @?= T.concat ["<dl>\n<dt>甲" <> mark "1" <> "</dt>\n<dt>乙" <> mark "2" <> "</dt>\n<dd>\n", beside "1" "一。", beside "2" "二。", "<p>説明" <> mark "3" <> "</p>\n", beside "3" "三。", "</dd>\n<dd>\n<p>別</p>\n</dd>\n</dl>\n"]
              out [DefList [DefGroup [[txt "甲", side 1 1 "一。"]] []]] @?= "<dl>\n<dt>甲" <> mark "1" <> "</dt>\n<dd>\n" <> beside "1" "一。" <> "</dd>\n</dl>\n",
            testCase "the caption of a figure: after the figure, as those of tables and code blocks" $
              bodyA cfg0 (captionedFigure [para 3 [txt "一", side 4 1 "甲。"], (para 5 [txt "b", side 6 2 "c."]) {blockLang = Just "en"}] Nothing)
                @?= T.concat
                  [ "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\">一" <> mark "1" <> "</span><span class=\"para\" lang=\"en\" xml:lang=\"en\">b" <> mark "2" <> "</span></figcaption>\n</figure>\n",
                    beside "1" "甲。",
                    "<aside class=\"sidenote\" lang=\"en\" xml:lang=\"en\"><span class=\"number\">2</span>c.</aside>\n"
                  ],
            testCase "a theorem" $
              out [TheoremBlock (StyleRef "theorem" mempty) (TheoremHead Nothing False) [txt "命題", side 1 1 "補足。"]]
                @?= "<p class=\"para-theorem\">命題" <> mark "1" <> "</p>\n" <> beside "1" "補足。",
            testCase "the body of a note: after its paragraph in the list of the notes" $
              out [Paragraph Nothing [txt "本文", Note (at 1) 1 Nothing (noteBody (at 1) [txt "注", side 2 1 "補足。"])]]
                @?= T.concat ["<p>本文" <> noteMark <> "</p>\n", "<section class=\"notes\">\n<h2>注</h2>\n<aside epub:type=\"footnote\" id=\"note-1\"><p><a href=\"#noteref-1\">1</a> 注" <> mark "1" <> "</p>\n", beside "1" "補足。", "</aside>\n</section>\n"],
            testCase "the body of a sidenote: after it" $
              out [Paragraph Nothing [txt "本文", Sidenote (at 1) 1 Nothing (noteBody (at 1) [txt "外", side 2 2 "内。"])]]
                @?= "<p>本文" <> mark "1" <> "</p>\n" <> beside "1" ("外" <> mark "2") <> beside "2" "内。",
            testCase "the table of contents has the mark of a heading and not the body" $ do
              let title = [txt "題", side 1 1 "補足。"]
                  html = bodyA cfg0 ((bookOf [Block (at 0) Nothing Nothing (ChannelOutput (TocOutput 1)), Block (at 9) Nothing Nothing (Heading 1 noHeadingAttrs title)]) {bookToc = [TocEntry 1 Nothing title "h" fidA (at 9)]})
              (T.count (mark "1") html, T.count "補足。" html) @?= (2, 1),
            testCase "root ADR 0857 I1, I2: a book with copies of a title with notes has each mark and each body once" $
              let title = [txt "題", side 2 0 "傍注の本文。", Note (at 3) 0 Nothing (noteBody (at 3) [txt "脚注の本文。"]), Endnote (at 4) 0 Nothing (noteBody (at 4) [txt "後注の本文。"])]
                  book =
                    assembled
                      [ [ Block (at 0) Nothing Nothing (ChannelOutput (TocOutput 1)),
                          Block (at 1) (Just "h") Nothing (Heading 1 noHeadingAttrs title),
                          para 5 [Ref (at 5) RefTitle "h", Ref (at 6) RefTitle "h", Ref (at 7) RefPage "h"]
                        ]
                      ]
                  html = bodyA cfg0 book
               in [T.count t html | t <- ["傍注の本文。", "脚注の本文。", "後注の本文。", "class=\"sidenote-ref\"", "class=\"noteref\"", "class=\"endnoteref\"", "題</a>"]] @?= [1, 1, 1, 1, 1, 1, 4]
          ],
    testCase "sidenotes are smaller than the text when no size is given (golem-driver ADR 0011)" $
      cssLines ".sidenote" cfg0 @?= [".sidenote { font-size: 0.85em; }"],
    testCase "I5: a note of two paragraphs is a p for each, the link back at the start of the first (docs/adr/0263)" $
      bodyA cfg0 (bookOf [para 0 [txt "本文", Note (at 1) 1 Nothing [Block (at 1) Nothing Nothing (Paragraph Nothing [txt p]) | p <- ["一。", "二。"]]]])
        @?= T.concat
          [ "<p>本文<a epub:type=\"noteref\" class=\"noteref\" href=\"#note-1\" id=\"noteref-1\">1</a></p>\n",
            "<section class=\"notes\">\n<h2>注</h2>\n",
            "<aside epub:type=\"footnote\" id=\"note-1\"><p><a href=\"#noteref-1\">1</a> 一。</p><p>二。</p></aside>\n",
            "</section>\n"
          ],
    testCase "style.css takes the margins and the indents off the paragraphs of notes (docs/adr/0263)" $
      cssLines "section.notes" cfg0 @?= ["section.notes aside p { margin-block: 0; padding-inline-start: 0; text-indent: 0; }"],
    testCase "a footnote links to its note at the end of the file, which links back" $
      bodyA cfg0 (bookOf [para 0 [txt "本文", Note (at 1) 1 Nothing (noteBody (at 1) [txt "注の本文。"])], para 5 [txt "次。"]])
        @?= T.concat
          [ "<p>本文<a epub:type=\"noteref\" class=\"noteref\" href=\"#note-1\" id=\"noteref-1\">1</a></p>\n",
            "<p>次。</p>\n",
            "<section class=\"notes\">\n<h2>注</h2>\n",
            "<aside epub:type=\"footnote\" id=\"note-1\"><p><a href=\"#noteref-1\">1</a> 注の本文。</p></aside>\n",
            "</section>\n"
          ],
    testGroup "notes at the end of the chapter (golem-driver ADR 0026)" chapterNoteTests,
    testGroup
      "ruby"
      [ testCase "root ADR 0379 I1, root ADR 0511: both readings, size, alignment, and outside kenten survive XHTML" $ do
          let opts = defaultRubyOptions {roSize = Just (RubySizeRelative (3 / 4)), roAlign = Just "start", roOtherKenten = [Just "dot"]}
              seg = RubyAnnotation [Text (at 1) "漢"] "かん" (Just "K") opts
              html = bodyA cfg0 (bookOf [para 0 [Ruby (at 1) () seg]])
          mapM_ (\piece -> assertBool (T.unpack piece) (piece `T.isInfixOf` html)) ["ruby-position:under", "ruby-position:over", "ruby-align:start", "font-size:0.75em", "かん", "kenten-dot", "text-emphasis-position:under left"],
        testCase "group ruby is one rt between rp" $
          bodyA cfg0 (bookOf [para 0 [Ruby (at 1) () (RubyAnnotation [Text (at 1) "漢字"] "かんじ" Nothing defaultRubyOptions)]])
            @?= "<p><ruby>漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby></p>\n",
        testCase "root ADR 0511 I4: adjacent rubies are mono ruby of one rt per segment" $
          bodyA cfg0 (bookOf [para 0 [ruby 1 "漢" "かん", ruby 2 "字" "じ"]])
            @?= "<p><ruby class=\"mono\">漢<rp>（</rp><rt>かん</rt><rp>）</rp>字<rp>（</rp><rt>じ</rt><rp>）</rp></ruby></p>\n",
        testCase "root ADR 0511 I5: separate writes adjacent rubies one by one" $
          bodyA cfg0 {hcRubyAdjacent = RubyAdjacentSeparate} (bookOf [para 0 [ruby 1 "東" "とう", ruby 2 "京" "きょう"]])
            @?= bodyA cfg0 (bookOf [para 0 [ruby 1 "東" "とう", Text (at 3) "", ruby 2 "京" "きょう"]]),
        testCase "root ADR 0511 I6: rubies not next to each other are written one by one, whatever adjacent is" $
          sequence_
            [ bodyA cfg0 (bookOf [para 0 is]) @?= bodyA cfg0 {hcRubyAdjacent = RubyAdjacentSeparate} (bookOf [para 0 is])
            | is <-
                [ [ruby 1 "東" "とう", Text (at 3) " ", ruby 2 "京" "きょう"],
                  [CharStyle (at 3) "bold" [ruby 1 "東" "とう"], ruby 2 "京" "きょう"],
                  [Ruby (at 1) () (RubyAnnotation [Text (at 1) "東"] "とう" Nothing defaultRubyOptions {roSize = Just (RubySizeRelative (1 / 2))}), ruby 2 "京" "きょう"],
                  [Ruby (at 1) () (RubyAnnotation [Text (at 1) "東"] "とう" (Just "Tō") defaultRubyOptions), ruby 2 "京" "きょう"],
                  [ruby 1 "東" "", ruby 2 "京" "きょう"]
                ]
            ],
        -- root ADR 0507: the tracking inside a ruby and a tate-chu-yoko
        testCase "root ADR 0507: a base-tracking puts the base of each segment in a span of its own" $ do
          let cfg = cfg0 {hcRubyBaseTracking = 100}
          bodyA cfg (bookOf [para 0 [ruby 1 "漢" "かん", ruby 2 "字" "じ"]])
            @?= "<p><ruby class=\"mono\"><span class=\"ruby-base\">漢</span><rp>（</rp><rt>かん</rt><rp>）</rp><span class=\"ruby-base\">字</span><rp>（</rp><rt>じ</rt><rp>）</rp></ruby></p>\n"
          cssLines ".ruby-base" cfg @?= [".ruby-base { letter-spacing: 0.1em; }"],
        testCase "root ADR 0507: no base-tracking, no reading tracking and no tracking anywhere write nothing" $ do
          cssLines ".ruby-base" cfg0 @?= []
          cssLines "rt { letter" cfg0 @?= []
          cssLines ".tcy {" cfg0 @?= [".tcy { text-combine-upright: all; -epub-text-combine: horizontal; }"],
        testCase "root ADR 0507: with a tracking in a style, the reading and a tate-chu-yoko do not inherit it" $ do
          let cfg = cfg0 {hcParaStyles = Map.insert "body" plainPara {hpsFeatures = noFeatures {hfTracking = Just 50}} (hcParaStyles cfg0)}
          cssLines "rt { letter" cfg @?= ["rt { letter-spacing: 0; }"]
          cssLines ".tcy {" cfg @?= [".tcy { text-combine-upright: all; -epub-text-combine: horizontal; }", ".tcy { letter-spacing: 0; }"],
        testCase "root ADR 0507: the tracking of [composition.tate-chu-yoko] is the letter-spacing of the tate-chu-yoko" $
          cssLines ".tcy {" cfg0 {hcTcyTracking = -50} @?= [".tcy { text-combine-upright: all; -epub-text-combine: horizontal; }", ".tcy { letter-spacing: -0.05em; }"]
      ],
    testCase "kenten is a span with the class of its shape" $
      bodyA cfg0 (bookOf [para 0 [Kenten (at 1) (Just "dot") [txt "傍点"]]]) @?= "<p><span class=\"kenten kenten-dot\">傍点</span></p>\n",
    testGroup "root ADR 0859: a literal tate-chu-yoko of a horizontal book is its text" plainTcyTests,
    testCase "tate-chu-yoko is a span of class tcy in a vertical book" $
      bodyA cfg0 {hcVertical = True} (bookOf [para 0 [Tcy (at 1) (TcyLiteral "12")]]) @?= "<p><span class=\"tcy\">12</span></p>\n",
    testCase "a number is kanji in a vertical book" $
      bodyA cfg0 {hcVertical = True} (bookOf [para 0 [Number (at 1) 12 Nothing]]) @?= "<p>十二</p>\n",
    testCase "a number is arabic in a horizontal book" $
      bodyA cfg0 (bookOf [para 0 [Number (at 1) 12 Nothing]]) @?= "<p>12</p>\n",
    -- golem-parser ADR 0011
    testCase "vertical = auto: two digits or fewer in tate-chu-yoko, the others in kanji" $ do
      let num cfg n = bodyA cfg (bookOf [para 0 [Number (at 1) n Nothing]])
          auto = cfg0 {hcVertical = True, hcNumberDefault = "auto"}
      num auto 9 @?= "<p><span class=\"tcy\">9</span></p>\n"
      num auto 99 @?= "<p><span class=\"tcy\">99</span></p>\n"
      num auto 100 @?= "<p>百</p>\n"
      num auto {hcNumberDefault = "auto-digits"} 100 @?= "<p>一〇〇</p>\n"
      num auto {hcVertical = False} 100 @?= "<p>100</p>\n",
    testCase "a heading is h1 with the anchor of the heading as id" $
      let info = HeadingInfo 1 Nothing Nothing [txt "はじめに"] "intro" fidA
          book = (bookOf [Block (at 0) (Just "intro") Nothing (Heading 1 (HeadingAttrs Nothing Nothing True False) [txt "はじめに"])]) {bookHeadings = Map.fromList [(at 0, info)]}
       in bodyA cfg0 book @?= "<h1 id=\"intro\">はじめに</h1>\n",
    testCase "the first h1 is the title of the page" $
      let info = HeadingInfo 1 Nothing Nothing [txt "はじめに"] "intro" fidA
          book = (bookOf [Block (at 0) Nothing Nothing (Heading 1 (HeadingAttrs Nothing Nothing True False) [txt "はじめに"])]) {bookHeadings = Map.fromList [(at 0, info)]}
          page = fromMaybe "" (lookup "a.xhtml" (sitePages (renderXhtml cfg0 ft book)))
       in fst (T.breakOn "</title>" (T.drop 7 (snd (T.breakOn "<title>" page)))) @?= "はじめに",
    testGroup
      "the separator after a number (golem-html ADR 0002)"
      [ testCase "an ideographic space after the number of a heading in a Japanese book" $
          let info = HeadingInfo 1 (Just [Just 1]) (Just "第一章") [txt "はじめに"] "intro" fidA
              book = (bookOf [Block (at 0) (Just "intro") Nothing (Heading 1 noHeadingAttrs [txt "はじめに"])]) {bookHeadings = Map.fromList [(at 0, info)]}
           in bodyA cfg0 book @?= "<h1 id=\"intro\"><span class=\"number\">第一章</span>\x3000はじめに</h1>\n",
        testCase "a space after the number of a heading in an English book" $
          let info = HeadingInfo 1 (Just [Just 1]) (Just "1") [txt "Introduction"] "intro" fidA
              book = (bookOf [Block (at 0) (Just "intro") Nothing (Heading 1 noHeadingAttrs [txt "Introduction"])]) {bookHeadings = Map.fromList [(at 0, info)]}
           in bodyA cfg0 {hcLanguage = "en"} book @?= "<h1 id=\"intro\"><span class=\"number\">1</span> Introduction</h1>\n",
        testCase "nothing more after a number that ends with a space" $
          let info = HeadingInfo 1 (Just [Just 1]) (Just "Chapter 1: ") [txt "Introduction"] "intro" fidA
              book = (bookOf [Block (at 0) (Just "intro") Nothing (Heading 1 noHeadingAttrs [txt "Introduction"])]) {bookHeadings = Map.fromList [(at 0, info)]}
           in bodyA cfg0 {hcLanguage = "en"} book @?= "<h1 id=\"intro\"><span class=\"number\">Chapter 1: </span>Introduction</h1>\n",
        testCase "an ideographic space after the number of a caption, outside the span" $
          let fig = Figure (FigureFile "images/a.png") Nothing "代替" Nothing Nothing [para 3 [txt "キャプション"]] Nothing False False Nothing noPlacement
              book = (bookOf [Block (at 0) Nothing Nothing (FigureBlock fig)]) {bookFigures = Map.fromList [(at 0, "図1-1")]}
           in bodyA cfg0 book @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\"><span class=\"number\">図1-1</span>\x3000キャプション</span></figcaption>\n</figure>\n",
        -- docs/adr/0200
        testCase "a figure without a number: no number span; without a caption either: no figcaption" $ do
          let fig cap = Figure (FigureFile "images/a.png") Nothing "代替" Nothing Nothing cap Nothing False True Nothing noPlacement
          bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (FigureBlock (fig [para 3 [txt "キャプション"]]))])
            @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\">キャプション</span></figcaption>\n</figure>\n"
          bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (FigureBlock (fig []))])
            @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n</figure>\n",
        -- root ADR 0509
        testCase "root ADR 0509: caption-position, caption-align and caption-gap in figure and figcaption, [figures] for those not written" $ do
          let fig = Figure (FigureFile "images/a.png") Nothing "代替" Nothing Nothing [para 3 [txt "キャプション"]] Nothing False True Nothing
              out cfg pl = bodyA cfg (bookOf [Block (at 0) Nothing Nothing (FigureBlock (fig pl))])
              img = "<img src=\"images/a.png\" alt=\"代替\"/>\n"
          out cfg0 noPlacement @?= "<figure>\n" <> img <> "<figcaption><span class=\"para\">キャプション</span></figcaption>\n</figure>\n"
          out cfg0 noPlacement {fpCaptionPosition = Just FigCaptionAbove} @?= "<figure>\n<figcaption><span class=\"para\">キャプション</span></figcaption>\n" <> img <> "</figure>\n"
          out cfg0 noPlacement {fpCaptionPosition = Just FigCaptionSide, fpCaptionGap = Just "1zw"} @?= "<figure style=\"display: flex\">\n" <> img <> "<figcaption style=\"margin-inline-start: 1em\"><span class=\"para\">キャプション</span></figcaption>\n</figure>\n"
          out cfg0 noPlacement {fpCaptionAlign = Just FigCaptionCenter, fpCaptionGap = Just "3pt"} @?= "<figure>\n" <> img <> "<figcaption style=\"text-align: center; margin-block-start: 3pt\"><span class=\"para\">キャプション</span></figcaption>\n</figure>\n"
          out cfg0 {hcFigureCaptionPosition = FigCaptionAbove, hcFigureCaptionAlign = Just FigCaptionEnd, hcFigureCaptionGap = WidthZw 1} noPlacement
            @?= "<figure>\n<figcaption style=\"text-align: end; margin-block-end: 1em\"><span class=\"para\">キャプション</span></figcaption>\n" <> img <> "</figure>\n"
          out cfg0 {hcFigureCaptionPosition = FigCaptionAbove} noPlacement {fpCaptionPosition = Just FigCaptionBelow, fpCaptionGap = Just "0"} @?= out cfg0 noPlacement
          -- a figure of extent or spread is one image, its caption below for [figures] side
          out cfg0 {hcFigureCaptionPosition = FigCaptionSide} noPlacement {fpExtent = Just ExtentBleed} @?= out cfg0 noPlacement
          out cfg0 {hcFigureCaptionPosition = FigCaptionSide} noPlacement {fpSpread = True} @?= out cfg0 noPlacement,
        testCase "root ADR 0641: align in figure, [figures] align for a figure that does not write it" $ do
          let out cfg wrap pl = bodyA cfg (bookOf [Block (at 0) Nothing Nothing (FigureBlock (Figure (FigureFile "images/a.png") Nothing "代替" wrap Nothing [para 3 [txt "キャプション"]] Nothing False True Nothing pl))])
              figure decl caption = "<figure style=\"" <> decl <> "\">\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption style=\"" <> caption <> "\"><span class=\"para\">キャプション</span></figcaption>\n</figure>\n"
              centred = cfg0 {hcFigureAlign = FigCaptionCenter}
              beside = noPlacement {fpCaptionPosition = Just FigCaptionSide}
          -- the caption at the start does not take the alignment of the image
          out centred Nothing noPlacement @?= figure "text-align:center" "text-align: start"
          out centred {hcFigureCaptionAlign = Nothing} Nothing noPlacement @?= figure "text-align:center" "text-align: center"
          out cfg0 {hcFigureAlign = FigCaptionEnd} Nothing noPlacement @?= figure "text-align:end" "text-align: start"
          -- the argument before [figures]
          out centred Nothing noPlacement {fpAlign = Just FigCaptionStart} @?= out cfg0 Nothing noPlacement
          out centred Nothing noPlacement {fpAlign = Just FigCaptionEnd} @?= figure "text-align:end" "text-align: start"
          out cfg0 Nothing noPlacement {fpAlign = Just FigCaptionCenter} @?= out centred Nothing noPlacement
          -- not for a figure with its caption beside the image, nor for a wrapped one
          out centred Nothing beside @?= out cfg0 Nothing beside
          out centred (Just WrapStart) noPlacement @?= out cfg0 (Just WrapStart) noPlacement
          out cfg0 (Just WrapStart) noPlacement {fpAlign = Just FigCaptionEnd} @?= out cfg0 (Just WrapStart) noPlacement,
        testCase "root ADR 0641: the spaces before and after a figure, beside paragraphs and blank lines" $ do
          let fig = FigureBlock (Figure (FigureFile "images/a.png") Nothing "代替" Nothing Nothing [] Nothing False True Nothing noPlacement)
              spaces b a = cfg0 {hcFigureSpaces = const (b, a)}
              -- the start tag of the figure between these blocks
              tag cfg earlier later = (<> ">") (T.takeWhile (/= '>') (snd (T.breakOn "<figure" (bodyA cfg (bookOf ([Block (at 0) Nothing Nothing b | b <- earlier] <> [Block (at 1) Nothing Nothing fig] <> [Block (at 2) Nothing Nothing b | b <- later]))))))
              para' = Paragraph Nothing [txt "本文"]
              spacious cfg n = cfg {hcParaStyles = Map.singleton "body" plainPara {hpsSpaceAfter = n}}
          tag cfg0 [para'] [para'] @?= "<figure>"
          tag (spaces (Just (SpaceLines 2)) Nothing) [para'] [para'] @?= "<figure style=\"margin-block-start: 2em\">"
          tag (spaces (Just (SpaceLength (12 * 65536))) (Just (SpaceLines 0))) [para'] [para'] @?= "<figure style=\"margin-block-start: 12pt; margin-block-end: 0\">"
          -- after the alignment of the image
          tag (spaces Nothing (Just (SpaceLines 1))) {hcFigureAlign = FigCaptionCenter} [] [] @?= "<figure style=\"text-align:center; margin-block-end: 1em\">"
          -- the greater of the space after the paragraph before and the space before the figure
          tag (spacious (spaces (Just (SpaceLines 1)) Nothing) 3) [para'] [] @?= "<figure style=\"margin-block-start: 3em\">"
          tag (spacious (spaces (Just (SpaceLines 4)) Nothing) 3) [para'] [] @?= "<figure style=\"margin-block-start: 4em\">"
          -- only the blank lines beside them
          tag (spaces (Just (SpaceLines 1)) (Just (SpaceLines 1))) [para', BlankLines 2] [BlankLines 2, para'] @?= "<figure style=\"margin-block-start: 0; margin-block-end: 0\">",
        testCase "root ADR 0509: number-style on span.number, title-style on a span of the title" $ do
          let fig = Figure (FigureFile "images/a.png") Nothing "代替" Nothing Nothing [para 3 [txt "キャプション"]] Nothing False False Nothing noPlacement
              book = (bookOf [Block (at 0) Nothing Nothing (FigureBlock fig)]) {bookFigures = Map.fromList [(at 0, "図1-1")]}
          bodyA cfg0 {hcFigureNumberStyle = Just "num", hcFigureTitleStyle = Just "ttl"} book
            @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\"><span class=\"number cs-num\">図1-1</span>\x3000<span class=\"cs-ttl\">キャプション</span></span></figcaption>\n</figure>\n",
        -- docs/adr/0190
        testCase "the width of a figure: width and max-width in a horizontal book, height and max-height in a vertical one, in pt, em and %" $ do
          let imgOf cfg w wr =
                let fig = Figure (FigureFile "images/a.png") Nothing "代替" wr w [] Nothing False False Nothing noPlacement
                 in T.takeWhile (/= '\n') (T.drop 1 (T.dropWhile (/= '\n') (bodyA cfg (bookOf [Block (at 0) Nothing Nothing (FigureBlock fig)]))))
          imgOf cfg0 (Just "10zw") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 10em; max-width: 100%\"/>"
          imgOf cfg0 (Just "50%") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 50%; max-width: 100%\"/>"
          imgOf cfg0 (Just "12.5%") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 12.5%; max-width: 100%\"/>"
          imgOf cfg0 (Just "25.4mm") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 72pt; max-width: 100%\"/>"
          imgOf cfg0 (Just "40Q") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 28.3465pt; max-width: 100%\"/>"
          imgOf cfg0 (Just "1in") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 72pt; max-width: 100%\"/>"
          imgOf cfg0 (Just "10.5pt") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 10.5pt; max-width: 100%\"/>"
          imgOf cfg0 {hcVertical = True} (Just "1.5zw") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"height: 1.5em; max-height: 100%\"/>"
          imgOf cfg0 {hcVertical = True} (Just "40mm") Nothing @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"height: 113.3858pt; max-height: 100%\"/>"
          -- a wrapped figure is placed as any other, with its width
          imgOf cfg0 (Just "8zw") (Just WrapEnd) @?= "<img src=\"images/a.png\" alt=\"代替\" style=\"width: 8em; max-width: 100%\"/>"
          -- no width, no style
          imgOf cfg0 Nothing Nothing @?= "<img src=\"images/a.png\" alt=\"代替\"/>"
          imgOf cfg0 {hcVertical = True} Nothing Nothing @?= "<img src=\"images/a.png\" alt=\"代替\"/>",
        testCase "the table of contents" $
          let entry = TocEntry 1 (Just "第一章") [txt "はじめに"] "intro" fidA (at 9)
              book = (bookOf [Block (at 0) Nothing Nothing (ChannelOutput (TocOutput 2))]) {bookToc = [entry]}
           in bodyA cfg0 book @?= "<nav epub:type=\"toc\" class=\"toc\">\n<ol>\n<li class=\"toc-1\"><a href=\"#intro\">第一章\x3000はじめに</a></li>\n</ol>\n</nav>\n"
      ],
    testCase "a labelled paragraph has the label as id" $
      bodyA cfg0 (bookOf [Block (at 0) (Just "quote-1") Nothing (Paragraph Nothing [txt "引用"])]) @?= "<p id=\"quote-1\">引用</p>\n",
    testGroup
      "cross references"
      [ testCase "a page reference in the same file links to the anchor with the title of the target" $
          let book = (bookOf [para 0 [Ref (at 1) RefPage "intro", txt "を見よ。"]]) {bookLabels = Map.fromList [("intro", LabelTarget (at 9) Nothing [txt "はじめに"] "intro" fidA Nothing (Just (PageByTitle [txt "はじめに"])))]}
           in bodyA cfg0 book @?= "<p><a href=\"#intro\">はじめに</a>を見よ。</p>\n",
        testCase "root ADR 0858 I1, I2, I3: a page reference writes the title of its target, its number or the title before it" $ do
          -- what the reference points at, and what is written: a title, a number or nothing
          let cases =
                [ ("a heading", [[heading 1 "x" noHeadingAttrs [txt "題"]]], Just (True, "題")),
                  ("a heading with a short title", [[heading 1 "x" noHeadingAttrs {haTocTitle = Just [txt "短い題"]} [txt "長い題"]]], Just (True, "短い題")),
                  ("a heading without a title", [[heading 1 "x" noHeadingAttrs []]], Just (False, "1")),
                  ("a numbered formula", [[Block (at 1) Nothing Nothing (MathBlock (MathBlockBody "x" "equation" [MathRow (at 2) "x" [MathAtom "x"] True (Just "A") (Just "x")]))]], Just (False, "A")),
                  ("a paragraph after a heading", [[heading 1 "h" noHeadingAttrs [txt "節"], target]], Just (True, "節")),
                  ("a paragraph after a heading without a title", [[heading 1 "h" noHeadingAttrs [txt "節"], heading 3 "g" noHeadingAttrs [], target]], Just (True, "節")),
                  ("a paragraph after a heading of the file before", [[heading 1 "h" noHeadingAttrs [txt "前の章"]], [target]], Just (True, "前の章")),
                  ("a paragraph of a book without a heading", [[target]], Nothing)
                ]
              target = Block (at 20) (Just "x") Nothing (Paragraph Nothing [txt "段落"])
              heading n name attrs = Block (at n) (Just name) Nothing . Heading 1 attrs
          forM_ cases $ \(name, files, expected) -> do
            let html = bodyA cfg0 (assembled ((para 30 [txt "前", Ref (at 31) RefPage "x", txt "後"] : concat (take 1 files)) : drop 1 files))
                href = if length files > 1 then "b.xhtml#x" else "#x"
                link t = "<a href=\"" <> href <> "\">" <> t <> "</a>"
            assertEqual name ("<p>前" <> maybe "" (link . snd) expected <> "後</p>") (T.takeWhile (/= '\n') html),
        testCase "a page reference to another file links to its page" $
          let book =
                (bookOf [para 0 [Ref (at 1) RefPage "second"]])
                  { bookDocs = [Document fidA [para 0 [Ref (at 1) RefPage "second"]], Document fidB []],
                    bookLabels = Map.fromList [("second", LabelTarget (mkSpan fidB 0 1) Nothing [txt "次の章"] "second" fidB Nothing (Just (PageByTitle [txt "次の章"])))]
                  }
           in bodyA cfg0 book @?= "<p><a href=\"b.xhtml#second\">次の章</a></p>\n",
        -- docs/adr/0267
        testCase "I11 a resolved [ref-number] and [ref-title] link to the place of their label" $
          let book =
                (bookOf [para 0 [Resolved (at 1) RefNumber "intro" [txt "1"], txt "と", Resolved (at 2) RefTitle "second" [txt "次の章"]]])
                  { bookDocs = [Document fidA [para 0 [Resolved (at 1) RefNumber "intro" [txt "1"], txt "と", Resolved (at 2) RefTitle "second" [txt "次の章"]]], Document fidB []],
                    bookLabels =
                      Map.fromList
                        [ ("intro", LabelTarget (at 9) Nothing [txt "はじめに"] "intro" fidA Nothing (Just (PageByTitle [txt "はじめに"]))),
                          ("second", LabelTarget (mkSpan fidB 0 1) Nothing [txt "次の章"] "second" fidB Nothing (Just (PageByTitle [txt "次の章"])))
                        ]
                  }
           in bodyA cfg0 book @?= "<p><a href=\"#intro\">1</a>と<a href=\"b.xhtml#second\">次の章</a></p>\n",
        testCase "I11 a resolved reference copied into the table of contents is its text alone" $
          let entry = TocEntry 1 (Just "第一章") [txt "見出し", Resolved (at 3) RefNumber "intro" [txt "2"]] "intro" fidA (at 9)
              book = (bookOf [Block (at 0) Nothing Nothing (ChannelOutput (TocOutput 2))]) {bookToc = [entry], bookLabels = Map.fromList [("intro", LabelTarget (at 9) Nothing [txt "見出し"] "intro" fidA Nothing (Just (PageByTitle [txt "見出し"])))]}
           in bodyA cfg0 book @?= "<nav epub:type=\"toc\" class=\"toc\">\n<ol>\n<li class=\"toc-1\"><a href=\"#intro\">第一章\x3000見出し2</a></li>\n</ol>\n</nav>\n",
        testCase "I11 a resolved reference inside another is the text of the outer link" $
          let book = (bookOf [para 0 [Resolved (at 1) RefTitle "intro" [txt "題", Resolved (at 2) RefNumber "other" [txt "3"]]]]) {bookLabels = Map.fromList [("intro", LabelTarget (at 9) Nothing [txt "題"] "intro" fidA Nothing (Just (PageByTitle [txt "題"]))), ("other", LabelTarget (at 8) Nothing [txt "他"] "other" fidA Nothing (Just (PageByTitle [txt "他"])))]}
           in bodyA cfg0 book @?= "<p><a href=\"#intro\">題3</a></p>\n",
        testCase "I11 a resolved reference whose label the book does not have is its text" $
          bodyA cfg0 (bookOf [para 0 [Resolved (at 1) RefNumber "missing" [txt "1"]]]) @?= "<p>1</p>\n"
      ],
    testCase "an index mark is an empty span with an id from its position" $
      bodyA cfg0 (bookOf [para 0 [txt "組版", IndexMark (at 7) (IndexEntry [[txt "組版"]] ["くみはん"] IndexPoint)]]) @?= "<p>組版<span id=\"i-0-7\"></span></p>\n",
    testCase "I7: the index links each location by its order; without headings as before" $
      let book = (bookOf [Block (at 0) Nothing Nothing (ChannelOutput IndexOutput)]) {bookIndexes = [((fidA, at 0), [IndexSection "か" [IndexGroup [indexTerm "組版", indexTerm "和文組版"] ["くみはん", "わぶんくみはん"] [AtMark (fidA, at 7), AtMark (fidA, at 20)] []]])], bookAnchors = Map.fromList [(at 7, "i-0-7"), (at 20, "i-0-20")]}
       in bodyA cfg0 {hcIndexSectionHeadings = False} book @?= "<section class=\"index\">\n<ul>\n<li>組版 / 和文組版 <a href=\"#i-0-7\">1</a>, <a href=\"#i-0-20\">2</a></li>\n</ul>\n</section>\n",
    testCase "the index: a heading and a list for each section, a range of two links, a reference not linked (docs/adr/0265)" $ do
      let g1 = IndexGroup [indexTerm "組版"] ["くみはん"] [Between (fidA, at 7) (fidA, at 20), AtMark (fidA, at 30)] [(SeeAuto, [indexTerm "印刷"])]
          g2 = IndexGroup [indexTerm "タイプセッティング"] ["たいぷせってぃんぐ"] [] [(SeeAuto, [indexTerm "組版"])]
          book = (bookOf [Block (at 0) Nothing Nothing (ChannelOutput IndexOutput)]) {bookIndexes = [((fidA, at 0), [IndexSection "か" [g1], IndexSection "た" [g2]])], bookAnchors = Map.fromList [(at n, "i-0-" <> T.pack (show n)) | n <- [7, 20, 30]]}
          e1 = "<li>組版 <a href=\"#i-0-7\">1</a>–<a href=\"#i-0-20\">2</a>, <a href=\"#i-0-30\">3</a>（印刷をも見よ）</li>\n"
          e2 = "<li>タイプセッティング（組版を見よ）</li>\n"
      bodyA cfg0 book @?= "<section class=\"index\">\n<p class=\"index-heading\">か</p>\n<ul>\n" <> e1 <> "</ul>\n<p class=\"index-heading\">た</p>\n<ul>\n" <> e2 <> "</ul>\n</section>\n"
      bodyA cfg0 {hcIndexSectionHeadings = False} book @?= "<section class=\"index\">\n<ul>\n" <> e1 <> e2 <> "</ul>\n</section>\n",
    testCase "a citation links to its numbered entry in the bibliography" $
      let book =
            (bookOf [para 0 [txt "文献", Cite (at 1) [citeItem "knuth1981"]], Block (at 5) Nothing Nothing (ChannelOutput BibliographyOutput)])
              { bookBibliographies = [(Just (fidA, at 5), [("knuth1981", 1)])],
                bookCiteMarks = Map.fromList [((fidA, at 1), (Just (fidA, at 5), 1))]
              }
          cfg = cfg0 {hcBibliography = Map.fromList [("knuth1981", [EntryText "Knuth, Breaking Paragraphs into Lines."])]}
       in bodyA cfg book
            @?= "<p>文献<span class=\"cite\">[<a href=\"#cite-knuth1981\">1</a>]</span></p>\n<ol class=\"bibliography\">\n<li id=\"cite-knuth1981\">Knuth, Breaking Paragraphs into Lines.</li>\n</ol>\n",
    multipleBibliographyTests,
    citeLinkTests,
    channelTests,
    samePlaceTests,
    -- docs/adr ADR 0182
    testCase "a link is an a element with the URL as written, & as &amp;" $
      bodyA cfg0 (bookOf [para 0 [Link (at 1) "https://example.com/?a=1&b=組" [txt "例"], Link (at 2) "https://example.com/" [CharStyle (at 2) "url" [txt "https://example.com/"]]]])
        @?= "<p><a href=\"https://example.com/?a=1&amp;b=組\">例</a><a href=\"https://example.com/\"><span class=\"cs-url\">https://example.com/</span></a></p>\n",
    testCase "a heading with a link: the link stays in the heading, and the copy in a table of contents has its text alone" $
      let h = Block (at 0) (Just "intro") Nothing (Heading 1 noHeadingAttrs [txt "見出し", Link (at 1) "https://example.com/" [txt "例"]])
          site = renderXhtml cfg0 ft (assembled [[h, Block (at 5) Nothing Nothing (ChannelOutput (TocOutput 2))]])
          page = maybe "" bodyOf (lookup "a.xhtml" (sitePages site))
       in (T.count "<a href=\"https://example.com/\">" page, T.isInfixOf "<a href=\"https://example.com/\">例</a></h1>" page) @?= (1, True),
    -- golem-doc ADR 0005
    testCase "root ADR 0470 I2: bibliography character styles wrap only their fields" $
      let book = (bookOf [Block (at 5) Nothing Nothing (ChannelOutput BibliographyOutput)]) {bookBibliographies = [(Just (fidA, at 5), [("k", 1)])]}
          cfg = cfg0 {hcBibliography = Map.singleton "k" [EntryStyled "italic" [EntryText "Title"], EntryText ". ", EntryStyled "bold" [EntryUrl "https://example.org"]]}
       in bodyA cfg book @?= "<ol class=\"bibliography\">\n<li id=\"cite-k\"><span class=\"cs-italic\">Title</span>. <span class=\"cs-bold\"><a class=\"cs-url\" href=\"https://example.org\">https://example.org</a></span></li>\n</ol>\n",
    testCase "a URL of http or https in the bibliography is a link of class cs-url; another is a span" $
      let book =
            (bookOf [para 0 [Cite (at 1) [citeItem "a"], Cite (at 2) [citeItem "b"]], Block (at 5) Nothing Nothing (ChannelOutput BibliographyOutput)])
              { bookBibliographies = [(Just (fidA, at 5), [("a", 1), ("b", 2)])],
                bookCiteMarks = Map.fromList [((fidA, at 1), (Just (fidA, at 5), 1)), ((fidA, at 2), (Just (fidA, at 5), 2))]
              }
          cfg = cfg0 {hcBibliography = Map.fromList [("a", [EntryText "A. ", EntryUrl "HTTPS://example.com/?a=1&b=2"]), ("b", [EntryText "B. ", EntryUrl "javascript:alert(1)"])]}
       in bodyA cfg book
            @?= "<p><span class=\"cite\">[<a href=\"#cite-a\">1</a>]</span><span class=\"cite\">[<a href=\"#cite-b\">2</a>]</span></p>\n<ol class=\"bibliography\">\n<li id=\"cite-a\">A. <a class=\"cs-url\" href=\"HTTPS://example.com/?a=1&amp;b=2\">HTTPS://example.com/?a=1&amp;b=2</a></li>\n<li id=\"cite-b\">B. <span class=\"cs-url\">javascript:alert(1)</span></li>\n</ol>\n",
    testCase "root ADR 0531 I4: identical figures use the first image path and retain their alt text" $ do
      let figure n path alt = Block (at n) Nothing Nothing (FigureBlock (Figure (FigureFile path) Nothing alt Nothing Nothing [] Nothing False False Nothing noPlacement))
          book = (bookOf [figure 0 "images/z.png" "一枚目", figure 1 "images/a.png" "二枚目"]) {bookImages = Map.fromList [("images/a.png", "same"), ("images/z.png", "same")]}
          site = renderHtml cfg0 ft book
          page = lookup "a.html" (sitePages site)
      siteAssets site @?= [("images/z.png", "images/z.png")]
      fmap (T.count "src=\"images/z.png\"") page @?= Just 2
      fmap (T.isInfixOf "alt=\"二枚目\"") page @?= Just True,
    testCase "a figure uses its web image and copies it as an asset" $
      let fig = Figure (FigureFile "images/a.pdf") (Just "images/a.png") "代替" Nothing Nothing [para 3 [txt "キャプション"]] Nothing False False Nothing noPlacement
          site = renderXhtml cfg0 ft (bookOf [Block (at 0) Nothing Nothing (FigureBlock fig)])
       in (maybe "" bodyOf (lookup "a.xhtml" (sitePages site)), siteAssets site)
            @?= ("<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\">キャプション</span></figcaption>\n</figure>\n", [("images/a.png", "images/a.png")]),
    testCase "a line break is br" $
      bodyA cfg0 (bookOf [para 0 [txt "一行目", LineBreak (at 1), txt "二行目"]]) @?= "<p>一行目<br/>二行目</p>\n",
    testCase "a proof comment is written only in the dev profile" $
      ( bodyA cfg0 {hcDev = True} (bookOf [para 0 [ProofComment (at 1) "要確認"]]),
        bodyA cfg0 (bookOf [para 0 [ProofComment (at 1) "要確認"]])
      )
        @?= ("<p><span class=\"proof\">要確認</span></p>\n", "<p></p>\n"),
    testCase "one page per source file, named .xhtml" $
      map fst (sitePages (renderXhtml cfg0 ft (bookOf []) {bookDocs = [Document fidA [], Document fidB []]})) @?= ["a.xhtml", "b.xhtml"],
    -- a round trip: an escape that drops or rewrites characters fails too (docs/adr/0066)
    testProperty "escapeXml leaves no markup characters, and unescaping gives the text back" $
      property $ do
        t <- forAll (Gen.text (Range.linear 0 20) (Gen.element ("a<>&\"'漢" :: String)))
        let e = escapeXml t
        unescapeXml e === t
        T.filter (`elem` ("<>\"" :: String)) e === ""
        -- every & starts one of the four references
        filter (\rest -> not (any (`T.isPrefixOf` rest) xmlReferences)) (drop 1 (T.splitOn "&" e)) === []
  ]

-- | The references escapeXml writes, without their &.
xmlReferences :: [Text]
xmlReferences = ["amp;", "lt;", "gt;", "quot;"]

-- | The inverse of escapeXml, written from the four references it writes.
unescapeXml :: Text -> Text
unescapeXml t = case T.uncons t of
  Nothing -> ""
  Just ('&', rest)
    | Just r <- T.stripPrefix "amp;" rest -> "&" <> unescapeXml r
    | Just r <- T.stripPrefix "lt;" rest -> "<" <> unescapeXml r
    | Just r <- T.stripPrefix "gt;" rest -> ">" <> unescapeXml r
    | Just r <- T.stripPrefix "quot;" rest -> "\"" <> unescapeXml r
  Just (c, rest) -> T.cons c (unescapeXml rest)

-- | Tables, lists, definition lists, the depth of the contents and code lines.
blockTests :: [TestTree]
blockTests =
  [ testCase "a table: th in the head, td in the body, the class of each column's alignment" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock (plainTable [AlignRight, AlignCenter, AlignLeft, AlignDefault] [[txt "a"], [txt "b"], [txt "c"], [txt "d"]] [[[txt "1"], [txt "2"], [txt "3"], [txt "4"]]]))])
        @?= T.concat
          [ "<table>\n<thead>\n",
            "<tr><th class=\"align-right\">a</th><th class=\"align-center\">b</th><th class=\"align-left\">c</th><th>d</th></tr>\n",
            "</thead>\n<tbody>\n",
            "<tr><td class=\"align-right\">1</td><td class=\"align-center\">2</td><td class=\"align-left\">3</td><td>4</td></tr>\n",
            "</tbody>\n</table>\n"
          ],
    testCase "root ADR 0636 I6: a region over two columns: colspan on its first cell, the joined cell not written" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock (plainTable [] [[txt "a"], [txt "b"]] [[[txt "1"], [JoinLeft (at 0)]]]))])
        @?= "<table>\n<thead>\n<tr><th>a</th><th>b</th></tr>\n</thead>\n<tbody>\n<tr><td colspan=\"2\">1</td></tr>\n</tbody>\n</table>\n",
    testCase "root ADR 0636 I6: a region over three rows: rowspan on its first cell" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock (plainTable [] [[txt "a"], [txt "b"]] [[[txt "1"], [txt "2"]], [[JoinUp (at 0)], [txt "3"]], [[JoinUp (at 0)], [txt "4"]]]))])
        @?= "<table>\n<thead>\n<tr><th>a</th><th>b</th></tr>\n</thead>\n<tbody>\n<tr><td rowspan=\"3\">1</td><td>2</td></tr>\n<tr><td>3</td></tr>\n<tr><td>4</td></tr>\n</tbody>\n</table>\n",
    testCase "root ADR 0636 I6: the colspans of each row and of the regions from the rows above make the columns, a 2 × 2 region and joins in the header" $ do
      let j = JoinLeft (at 0)
          u = JoinUp (at 0)
          t = plainTable [] [[txt "a"], [j], [txt "c"]] [[[txt "1"], [j], [txt "2"]], [[u], [u], [txt "3"]], [[txt "4"], [txt "5"], [j]]]
          out = bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock t)])
          rows = filter ("<tr>" `T.isPrefixOf`) (T.lines out)
          spanOf key cellText = case T.breakOn (key <> "=\"") cellText of
            (_, rest) | not (T.null rest) -> read (T.unpack (T.takeWhile (/= '"') (T.drop (T.length key + 2) rest)))
            _ -> 1 :: Int
          cellsOf r = drop 2 (T.splitOn "<t" r)
          -- the columns each row's cells take, and those the regions from the rows above take
          widths = [sum [spanOf "colspan" x | x <- cellsOf r] | r <- rows]
          spans = [[(spanOf "colspan" x, spanOf "rowspan" x) | x <- cellsOf r] | r <- rows]
          fromAbove k = sum [cs | (i, r) <- zip [0 ..] spans, i < k, (cs, rs) <- r, i + rs > k]
      out
        @?= "<table>\n<thead>\n<tr><th colspan=\"2\">a</th><th>c</th></tr>\n</thead>\n<tbody>\n<tr><td colspan=\"2\" rowspan=\"2\">1</td><td>2</td></tr>\n<tr><td>3</td></tr>\n<tr><td>4</td><td colspan=\"2\">5</td></tr>\n</tbody>\n</table>\n"
      [w + fromAbove k | (k, w) <- zip [0 ..] widths] @?= [3, 3, 3, 3],
    testCase "root ADR 0636 I6: a line break in a cell is br" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock (plainTable [] [[txt "a"]] [[[txt "1", LineBreak (at 0), txt "2"]]]))])
        @?= "<table>\n<thead>\n<tr><th>a</th></tr>\n</thead>\n<tbody>\n<tr><td>1<br/>2</td></tr>\n</tbody>\n</table>\n",
    testCase "the cells after the last alignment are not dropped" $
      bodyA cfg0 (bookOf [Block (at 0) (Just "t") Nothing (TableBlock (plainTable [AlignLeft] [[txt "a"], [txt "b"]] [[[txt "1"], [txt "2"]], [[txt "3"], [txt "4"]]]))])
        @?= "<table id=\"t\">\n<thead>\n<tr><th class=\"align-left\">a</th><th>b</th></tr>\n</thead>\n<tbody>\n<tr><td class=\"align-left\">1</td><td>2</td></tr>\n<tr><td class=\"align-left\">3</td><td>4</td></tr>\n</tbody>\n</table>\n",
    testCase "I4: a table without a caption, widths or style is written as before docs/adr/0262" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock (plainTable [AlignDefault] [[txt "a"]] [[[txt "1"]]]))])
        @?= "<table>\n<thead>\n<tr><th>a</th></tr>\n</thead>\n<tbody>\n<tr><td>1</td></tr>\n</tbody>\n</table>\n",
    testCase "a table with a caption: the caption first, the table number in its span and the separator (docs/adr/0262)" $ do
      let t = (plainTable [AlignDefault] [[txt "a"]] [[[txt "1"]]]) {tableCaption = Just [txt "題目"]}
          book = (bookOf [Block (at 0) Nothing Nothing (TableBlock t)]) {bookTables = Map.fromList [(at 0, "表1-1")]}
      bodyA cfg0 book @?= "<table>\n<caption><span class=\"para\"><span class=\"number\">表1-1</span>\x3000題目</span></caption>\n<thead>\n<tr><th>a</th></tr>\n</thead>\n<tbody>\n<tr><td>1</td></tr>\n</tbody>\n</table>\n"
      -- the caption is the first child below too; style.css puts it at the bottom
      bodyA cfg0 {hcTableCaptionBelow = True} book @?= bodyA cfg0 book
      -- without a number, the caption alone
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock t {tableNoNumber = True})]) @?= "<table>\n<caption><span class=\"para\">題目</span></caption>\n<thead>\n<tr><th>a</th></tr>\n</thead>\n<tbody>\n<tr><td>1</td></tr>\n</tbody>\n</table>\n",
    testCase "caption-position below writes caption-side: bottom in style.css, above writes nothing (docs/adr/0262)" $ do
      cssLines "table > caption" cfg0 {hcTableCaptionBelow = True} @?= ["table > caption { caption-side: bottom; }"]
      cssLines "table > caption" cfg0 @?= [],
    testCase "a table with widths has a colgroup: zw in em, a length in pt, % as %, auto without a width (docs/adr/0262)" $ do
      let t = (plainTable [AlignDefault, AlignDefault, AlignDefault, AlignDefault] [[txt "a"], [txt "b"], [txt "c"], [txt "d"]] []) {tableWidths = [ColumnZw 8, columnAbsolute 655360, ColumnPercent 25, ColumnAuto]}
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock t)])
        @?= "<table>\n<colgroup><col style=\"width: 8em\"/><col style=\"width: 10pt\"/><col style=\"width: 25%\"/><col/></colgroup>\n<thead>\n<tr><th>a</th><th>b</th><th>c</th><th>d</th></tr>\n</thead>\n<tbody>\n</tbody>\n</table>\n",
    testCase "a table of a paragraph style has its ps- class; style.css writes the font and size of table and of it (docs/adr/0262)" $ do
      let t = (plainTable [AlignDefault] [[txt "a"]] []) {tableStyle = Just "small"}
      take 1 (T.lines (bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (TableBlock t)]))) @?= ["<table class=\"ps-small\">"]
      let cfg = cfg0 {hcTableFaces = Map.fromList [("table", Face Nothing (Just "0.8em")), ("small", Face Nothing (Just "0.7em"))]}
      cssLines "table" cfg @?= ["table.ps-small th, table.ps-small td { font-size: 0.7em; }", "table:not([class]) th, table:not([class]) td { font-size: 0.8em; }"]
      cssLines "table" cfg0 {hcTableFaces = Map.fromList [("table", noFace)]} @?= [],
    testCase "root ADR 0526: a table of a table style but default has its class, after that of its paragraph style" $ do
      let t = plainTable [AlignDefault] [[txt "a"]] []
          first' c b = take 1 (T.lines (bodyA c (bookOf [Block (at 0) Nothing Nothing (TableBlock b)])))
      first' cfg0 t {tableStyleName = Just "grid"} @?= ["<table class=\"table-style-grid\">"]
      first' cfg0 t {tableStyleName = Just "grid", tableStyle = Just "small"} @?= ["<table class=\"ps-small table-style-grid\">"]
      first' cfg0 t {tableStyleName = Just "default"} @?= ["<table>"]
      first' cfg0 {hcTableStyle = "grid"} t @?= ["<table class=\"table-style-grid\">"]
      first' cfg0 {hcTableStyle = "grid"} t {tableStyleName = Just "default"} @?= ["<table>"],
    testCase "root ADR 0526: style.css writes the rules of each table style the tables use, in logical properties, and of default when it is written" $ do
      let rules = HtmlTableRules "none" "0.6pt solid" "none" "none" "0.3pt solid" "none" "0.3pt dashed rgb(255, 0, 0)"
          cfg = cfg0 {hcTableRules = Map.fromList [("grid", rules), ("unused", rules)]}
          t = (plainTable [AlignDefault] [[txt "a"]] []) {tableStyleName = Just "grid"}
          sheet c = T.lines (siteCss (renderXhtml c ft (bookOf [Block (at 0) Nothing Nothing (TableBlock t)])))
      filter (T.isPrefixOf "table.table-style-") (sheet cfg)
        @?= [ "table.table-style-grid { border-collapse: collapse; border-block-start: none; border-block-end: 0.6pt solid; border-inline-start: none; border-inline-end: none; }",
              "table.table-style-grid > thead > tr > th { border-block-end: 0.3pt solid; }",
              "table.table-style-grid > tbody > tr + tr > td { border-block-start: none; }",
              "table.table-style-grid th + th, table.table-style-grid td + td { border-inline-start: 0.3pt dashed rgb(255, 0, 0); }"
            ]
      filter (T.isPrefixOf "table {") (sheet cfg) @?= []
      filter (T.isPrefixOf "table {") (sheet cfg {hcTableRules = Map.fromList [("default", rules)]}) @?= ["table { border-collapse: collapse; border-block-start: none; border-block-end: 0.6pt solid; border-inline-start: none; border-inline-end: none; }"],
    testCase "root ADR 0526 I1: without table styles style.css has no rules of tables" $
      filter (T.isInfixOf "border") (T.lines (siteCss (renderXhtml cfg0 ft (bookOf [Block (at 0) Nothing Nothing (TableBlock (plainTable [AlignDefault] [[txt "a"]] []))])))) @?= [],
    testCase "root ADR 0526: the face of the built-in table goes to a table whose only class is its table style" $ do
      let cfg = cfg0 {hcTableFaces = Map.fromList [("table", Face Nothing (Just "0.8em"))]}
          t = (plainTable [AlignDefault] [[txt "a"]] []) {tableStyleName = Just "grid"}
      filter (T.isInfixOf "table-style") (T.lines (siteCss (renderXhtml cfg ft (bookOf [Block (at 0) Nothing Nothing (TableBlock t)]))))
        @?= ["table[class^=\"table-style-\"] th, table[class^=\"table-style-\"] td { font-size: 0.8em; }"],
    testCase "a numbered list starts at the number of its first item; a later number is the value of its item" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (OrderedList [ListItem (Just 3) [para 1 [txt "三"]], ListItem Nothing [para 2 [txt "四"]], ListItem (Just 7) [para 3 [txt "七"]]])])
        @?= "<ol start=\"3\">\n<li>三</li>\n<li>四</li>\n<li value=\"7\">七</li>\n</ol>\n",
    testCase "a numbered list without numbers has neither start nor value" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (OrderedList [ListItem Nothing [para 1 [txt "一"]], ListItem Nothing [para 2 [txt "二"]]])])
        @?= "<ol>\n<li>一</li>\n<li>二</li>\n</ol>\n",
    testCase "an item of more than one block has its blocks inside; lists inside take the class of their depth, up to the last marker" $
      let lists = Just (HtmlLists ("・" :| ["◦"]) (defaultNumberFormat False :| []) Nothing Nothing)
          ul n bs = Block (at n) Nothing Nothing (BulletList [ListItem Nothing bs])
          book = bookOf [ul 0 [para 1 [txt "a"], ul 2 [para 3 [txt "b"], ul 4 [para 5 [txt "c"]]]]]
       in bodyA cfg0 {hcLists = lists} book
            @?= T.concat
              [ "<ul class=\"list-1\">\n<li>\n<p>a</p>\n",
                "<ul class=\"list-2\">\n<li>\n<p>b</p>\n",
                "<ul class=\"list-2\">\n<li>c</li>\n</ul>\n",
                "</li>\n</ul>\n",
                "</li>\n</ul>\n"
              ],
    testCase "a definition list: every term, then every definition, of each group" $
      bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (DefList [DefGroup [[txt "HTTP"], [txt "HyperText"]] [[para 1 [txt "共有"]], [para 2 [txt "転送"]]], DefGroup [[txt "決定性"]] [[para 3 [txt "同じ出力"]]]])])
        @?= "<dl>\n<dt>HTTP</dt>\n<dt>HyperText</dt>\n<dd>\n<p>共有</p>\n</dd>\n<dd>\n<p>転送</p>\n</dd>\n<dt>決定性</dt>\n<dd>\n<p>同じ出力</p>\n</dd>\n</dl>\n",
    testCase "the table of contents takes the headings up to its depth, the depth itself included" $
      let entry l a = TocEntry l Nothing [txt a] a fidA (at 9)
          book = (bookOf [Block (at 0) Nothing Nothing (ChannelOutput (TocOutput 2))]) {bookToc = [entry 1 "h1", entry 2 "h2", entry 3 "h3", entry 2 "h2b"]}
       in bodyA cfg0 book
            @?= "<nav epub:type=\"toc\" class=\"toc\">\n<ol>\n<li class=\"toc-1\"><a href=\"#h1\">h1</a></li>\n<li class=\"toc-2\"><a href=\"#h2\">h2</a></li>\n<li class=\"toc-2\"><a href=\"#h2b\">h2b</a></li>\n</ol>\n</nav>\n",
    testCase "code lines: the number, the diff mark, the classes of a highlight and of the diff, and the callouts" $
      let code =
            Code
              { codeLang = Nothing,
                codeLangSpan = Nothing,
                codeNumbers = Just True,
                codeFile = Nothing,
                codeCaption = Nothing,
                codeDiff = True,
                codeLines =
                  [ CodeLine "a" (Just 1) (Just DiffContext) False [] Nothing,
                    CodeLine "b" Nothing (Just DiffRemoved) False [] Nothing,
                    CodeLine "c<" (Just 2) (Just DiffAdded) True [1, 2] Nothing
                  ],
                codeNoNumber = False
              }
       in bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (CodeBlock code)])
            @?= T.concat
              [ "<pre><code>",
                "<span class=\"line\"><span class=\"ln\" aria-hidden=\"true\">1</span><span class=\"dm\" aria-hidden=\"true\"> </span>a</span>\n",
                "<span class=\"line del\"><span class=\"ln\" aria-hidden=\"true\"></span><span class=\"dm\" aria-hidden=\"true\">-</span>b</span>\n",
                "<span class=\"line hl add\"><span class=\"ln\" aria-hidden=\"true\">2</span><span class=\"dm\" aria-hidden=\"true\">+</span>c&lt; <span class=\"callout\">①</span> <span class=\"callout\">②</span></span>",
                "</code></pre>\n"
              ],
    testCase "code without numbers, a diff or marks is its escaped text" $
      bodyA cfg0 (bookOf [Block (at 0) (Just "c") Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [CodeLine "a & b" (Just 1) Nothing False [] Nothing, CodeLine "c" (Just 2) Nothing False [] Nothing] False))])
        @?= "<pre id=\"c\"><code>a &amp; b\nc</code></pre>\n"
  ]

-- | The table of contents page of the HTML target, moved from golem-driver (docs/adr ADR 0090), in the HTML syntax (root ADR 0432).
indexPageTests :: TestTree
indexPageTests =
  testGroup
    "indexPage (docs/adr ADR 0090)"
    [ testCase "a book of two files with a numbered heading of level 1 and a heading of level 2" $
        indexPage cfg0 ft twoHeadings
          @?= T.concat
            [ "<!DOCTYPE html>\n<html lang=\"ja\">\n",
              "<head>\n<meta charset=\"UTF-8\">\n<title>本</title>\n<link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\">\n</head>\n",
              "<body>\n<h1>本</h1>\n<nav class=\"toc\">\n<ol>\n",
              "<li class=\"toc-1\"><a href=\"a.html#intro\">第一章\x3000はじめに</a></li>\n",
              "<li class=\"toc-2\"><a href=\"b.html#detail\">細部</a></li>\n",
              "</ol>\n</nav>\n</body>\n</html>\n"
            ],
      testCase "the title and the language are escaped in title, h1 and lang (root ADR 0432)" $ do
        let page = indexPage cfg0 {hcTitle = "<A & B>", hcLanguage = "ja&<"} ft twoHeadings
        assertBool (T.unpack page) ("<title>&lt;A &amp; B&gt;</title>" `T.isInfixOf` page)
        assertBool (T.unpack page) ("<h1>&lt;A &amp; B&gt;</h1>" `T.isInfixOf` page)
        assertBool (T.unpack page) ("<html lang=\"ja&amp;&lt;\">" `T.isInfixOf` page),
      testCase "with @toc of depth 1, the heading of level 2 is not listed (golem-epub ADR 0002)" $ do
        let page = indexPage cfg0 ft twoHeadings {bookTocDepth = Just 1}
        assertBool (T.unpack page) ("a.html#intro" `T.isInfixOf` page)
        assertBool (T.unpack page) (not ("b.html#detail" `T.isInfixOf` page))
    ]
  where
    twoHeadings =
      (bookOf [])
        { bookToc =
            [ TocEntry 1 (Just "第一章") [txt "はじめに"] "intro" fidA (at 0),
              TocEntry 2 Nothing [txt "細部"] "detail" fidB (mkSpan fidB 0 1)
            ]
        }

-- | Language spans and the language of blocks (docs/adr ADR 0187).
langTests :: TestTree
langTests =
  testGroup
    "the language of spans and blocks (docs/adr ADR 0187)"
    [ testCase "a language span is a span with lang and xml:lang, even in the language of the book" $
        bodyA cfg0 (bookOf [para 0 [Lang (at 1) "fr" [txt "x"], Lang (at 2) "ja" [txt "和"]]])
          @?= "<p><span lang=\"fr\" xml:lang=\"fr\">x</span><span lang=\"ja\" xml:lang=\"ja\">和</span></p>\n",
      testCase "the tag is escaped" $
        bodyA cfg0 (bookOf [para 0 [Lang (at 1) "x-a&b" [txt "x"]]]) @?= "<p><span lang=\"x-a&amp;b\" xml:lang=\"x-a&amp;b\">x</span></p>\n",
      testCase "the outermost element of a block with a language has lang and xml:lang" $ do
        let withLang l b = b {blockLang = Just l}
        bodyA cfg0 (bookOf [withLang "en" (para 0 [txt "a"])]) @?= "<p lang=\"en\" xml:lang=\"en\">a</p>\n"
        bodyA cfg0 (bookOf [withLang "en" (Block (at 0) (Just "h") Nothing (Heading 1 noHeadingAttrs [txt "a"]))]) @?= "<h1 id=\"h\" lang=\"en\" xml:lang=\"en\">a</h1>\n"
        bodyA cfg0 (bookOf [withLang "en" (Block (at 0) Nothing Nothing (BulletList [ListItem Nothing [para 1 [txt "a"]]]))]) @?= "<ul lang=\"en\" xml:lang=\"en\">\n<li>a</li>\n</ul>\n"
        bodyA cfg0 (bookOf [withLang "en" (Block (at 0) Nothing Nothing (OrderedList [ListItem Nothing [para 1 [txt "a"]]]))]) @?= "<ol lang=\"en\" xml:lang=\"en\">\n<li>a</li>\n</ol>\n"
        bodyA cfg0 (bookOf [withLang "en" (Block (at 0) Nothing Nothing (DefList [DefGroup [[txt "t"]] [[para 1 [txt "d"]]]]))]) @?= "<dl lang=\"en\" xml:lang=\"en\">\n<dt>t</dt>\n<dd>\n<p>d</p>\n</dd>\n</dl>\n"
        assertBool "table" ("<table lang=\"en\" xml:lang=\"en\">" `T.isPrefixOf` bodyA cfg0 (bookOf [withLang "en" (Block (at 0) Nothing Nothing (TableBlock (plainTable [AlignDefault] [[txt "a"]] [[[txt "b"]]])))]))
        bodyA cfg0 (bookOf [withLang "en" (Block (at 0) Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [CodeLine "a" (Just 1) Nothing False [] Nothing] False)))]) @?= "<pre lang=\"en\" xml:lang=\"en\"><code>a</code></pre>\n",
      testCase "the blocks of the body of @lang: each with its own attributes, nothing around them" $
        bodyA cfg0 (bookOf [(para 0 [txt "a"]) {blockLang = Just "en"}, (para 1 [txt "b"]) {blockLang = Just "en"}])
          @?= "<p lang=\"en\" xml:lang=\"en\">a</p>\n<p lang=\"en\" xml:lang=\"en\">b</p>\n",
      testCase "a paragraph of its own language in an item keeps its element" $
        bodyA cfg0 (bookOf [Block (at 0) Nothing Nothing (BulletList [ListItem Nothing [(para 1 [txt "a"]) {blockLang = Just "de"}]])])
          @?= "<ul>\n<li>\n<p lang=\"de\" xml:lang=\"de\">a</p>\n</li>\n</ul>\n",
      testCase "the sidenotes of a paragraph with a language have it too" $
        bodyA cfg0 (bookOf [(para 0 [txt "a", Sidenote (at 1) 1 Nothing (noteBody (at 1) [txt "s"])]) {blockLang = Just "en"}])
          @?= "<p lang=\"en\" xml:lang=\"en\">a<sup class=\"sidenote-ref\">1</sup></p>\n<aside class=\"sidenote\" lang=\"en\" xml:lang=\"en\"><span class=\"number\">1</span>s</aside>\n",
      testCase "the spans stay in the items of @toc, the toc page and the copies; character styles drop out of the toc page" $ do
        let title = [txt "見出し", Lang (at 1) "en" [CharStyle (at 1) "strong" [txt "Tokyo"]]]
            h = Block (at 0) (Just "intro") Nothing (Heading 1 noHeadingAttrs title)
            book = assembled [[h, Block (at 5) Nothing Nothing (ChannelOutput (TocOutput 2))]]
            body = bodyA cfg0 book
        assertBool (T.unpack body) ("<span lang=\"en\" xml:lang=\"en\"><strong>Tokyo</strong></span></a>" `T.isInfixOf` body)
        let page = indexPage cfg0 ft book
        assertBool (T.unpack page) ("見出し<span lang=\"en\">Tokyo</span></a></li>" `T.isInfixOf` page),
      testCase "the toc page writes the language of a heading around its title" $ do
        let h = Block (at 0) (Just "intro") (Just "en") (Heading 1 noHeadingAttrs [txt "Tokyo"])
            page = indexPage cfg0 ft (assembled [[h]])
        assertBool (T.unpack page) ("<a href=\"a.html#intro\">1\x3000<span lang=\"en\">Tokyo</span></a>" `T.isInfixOf` page),
      testCase "the body of a note is in the language of its mark" $ do
        let book = assembled [[para 0 [txt "本文", Lang (at 1) "en" [txt "text", Note (at 2) 1 Nothing (noteBody (at 2) [txt "a note"])]]]]
            body = bodyA cfg0 book
        assertBool (T.unpack body) ("</a> <span lang=\"en\" xml:lang=\"en\">a note</span></p></aside>" `T.isInfixOf` body)
    ]

xhtmlTests :: TestTree
xhtmlTests = testGroup "XHTML and CSS (golem-html ADR 0001)" (tests <> [indexPageTests, langTests, pageBreakTests, genericFontTests, ipaFontTests, fontLicenseTests, openingIndentTests, fitCharactersTests, styleArgumentTests, dropCapsTests, captionParagraphTests, inlineFontTests, emojiTests])

-- | A book of the paragraph styles caption and sidenote, and body of the defaults.
captionCfg :: HtmlParaStyle -> HtmlParaStyle -> HtmlConfig
captionCfg caption sidenote = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("caption", caption), ("sidenote", sidenote)]}

{- | The rules of the CSS that root ADR 0506 writes: those of the paragraphs
of captions and of sidenotes with an indent, a space or a line.
-}
captionRules :: HtmlConfig -> [Text]
captionRules cfg =
  [ l
  | l <- cssLines "" cfg,
    any (`T.isInfixOf` l) ["figcaption .para", "caption .para", ".sidenote"],
    any (`T.isInfixOf` l) ["padding-inline", "text-indent", "margin-block-start"]
  ]

-- | A figure of a.gm with its caption paragraphs and its number.
captionedFigure :: [Block] -> Maybe Text -> Book
captionedFigure cap number =
  let fig = Figure (FigureFile "images/a.png") Nothing "代替" Nothing Nothing cap Nothing False False Nothing noPlacement
   in (bookOf [Block (at 0) Nothing Nothing (FigureBlock fig)]) {bookFigures = Map.fromList [(at 0, n) | Just n <- [number]]}

-- | The number of times a text is in another.
countOf :: Text -> Text -> Int
countOf needle hay = length (T.breakOnAll needle hay)

-- | The paragraphs of captions and sidenotes in HTML and EPUB (root ADR 0506).
captionParagraphTests :: TestTree
captionParagraphTests =
  testGroup
    "the paragraphs of captions and sidenotes (root ADR 0506)"
    [ testCase "root ADR 0506 I1: a first-line indent of caption is a rule of the paragraphs of captions" $
        captionRules (captionCfg plainPara {hpsFirstLineIndent = "1em"} plainPara)
          @?= ["figcaption .para, caption .para { padding-inline-start: 0em; text-indent: 1em; }"],
      testCase "root ADR 0506 I1: the indent and the end indent of caption" $
        captionRules (captionCfg plainPara {hpsIndent = "2em", hpsEndIndent = "1em"} plainPara)
          @?= [ "figcaption .para, caption .para { padding-inline-start: 2em; text-indent: 0em; }",
                "figcaption .para, caption .para { padding-inline-end: 1em; }"
              ],
      testCase "root ADR 0506 I1: space-between of caption is the margin between its paragraphs" $
        captionRules (captionCfg plainPara {hpsSpaceBetween = 1} plainPara)
          @?= ["figcaption .para + .para, caption .para + .para { margin-block-start: 1em; }"],
      testCase "root ADR 0506 I1: the indents of sidenote are a rule of .sidenote" $ do
        captionRules (captionCfg plainPara plainPara {hpsIndent = "1em"})
          @?= [".sidenote { padding-inline-start: 1em; text-indent: 0em; }"]
        captionRules (captionCfg plainPara plainPara {hpsEndIndent = "1em"})
          @?= [".sidenote { padding-inline-end: 1em; }"],
      testCase "root ADR 0506 I2: caption and sidenote without the keys write none of the rules" $ do
        captionRules cfg0 @?= []
        captionRules (captionCfg plainPara plainPara) @?= []
        captionRules (captionCfg plainPara {hpsKeepLines = True} plainPara) @?= [],
      testCase "root ADR 0506 I2: space-between and line-breaks of sidenote write no rule" $
        captionRules (captionCfg plainPara plainPara {hpsSpaceBetween = 1, hpsKeepLines = True}) @?= [],
      testCase "root ADR 0506 I1: a file whose caption differs from that of style.toml writes the rules on its page" $ do
        let local = HtmlLocalStyles Map.empty (Map.fromList [("caption", plainPara {hpsSpaceBetween = 1})]) Nothing Nothing Map.empty
            cfg = (captionCfg plainPara {hpsFirstLineIndent = "1em"} plainPara) {hcLocalStyles = Map.fromList [(fidA, local)]}
            css = T.lines (siteCss (renderXhtml cfg ft (bookOf [])))
        [l | l <- css, "body.file-1 figcaption" `T.isPrefixOf` l]
          @?= [ "body.file-1 figcaption .para, body.file-1 caption .para { padding-inline-start: 0em; text-indent: 0em; }",
                "body.file-1 figcaption .para + .para, body.file-1 caption .para + .para { margin-block-start: 1em; }"
              ],
      testCase "root ADR 0506: the font and the size of caption are on the captions of tables too" $
        cssLines "figcaption, " cfg0 {hcCaptionFace = Face Nothing (Just "0.9em")} @?= ["figcaption, table > caption { font-size: 0.9em; }"],
      testCase "root ADR 0506 I3: a caption of two paragraphs is two .para, the number in the first" $
        bodyA cfg0 (captionedFigure [para 3 [txt "一"], para 4 [txt "二"]] (Just "図1"))
          @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\"><span class=\"number\">図1</span>\x3000一</span><span class=\"para\">二</span></figcaption>\n</figure>\n",
      testCase "root ADR 0506 I3: a caption of no paragraph with a number is one .para of the number" $
        bodyA cfg0 (captionedFigure [] (Just "図1"))
          @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\"><span class=\"number\">図1</span></span></figcaption>\n</figure>\n",
      testCase "root ADR 0506 I3: the format of the caption is in the paragraphs as in the PDF" $
        let book = (captionedFigure [para 3 [txt "一"], para 4 [txt "二"]] (Just "1")) {bookTitleFormats = Map.fromList [((fidA, Nothing), [TitleText "図", TitleNumber, TitleText "（", TitleTitle, TitleText "）"])]}
         in countOf "class=\"para\"" (bodyA cfg0 book) @?= 2,
      testCase "root ADR 0506: a paragraph of a caption with a language has it on its .para" $
        bodyA cfg0 (captionedFigure [Block (at 3) Nothing (Just "en") (Paragraph Nothing [txt "a"])] Nothing)
          @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\" lang=\"en\" xml:lang=\"en\">a</span></figcaption>\n</figure>\n",
      testCase "root ADR 0506: the captions of a table and of a code block are one .para" $ do
        let table = (plainTable [AlignLeft] [] [[[txt "1"]]]) {tableCaption = Just [txt "表題"]}
            code = Code Nothing Nothing Nothing Nothing (Just [txt "題"]) False [] False
            tableBook = (bookOf [Block (at 0) Nothing Nothing (TableBlock table)]) {bookTables = Map.fromList [(at 0, "表1")]}
            codeBook = (bookOf [Block (at 0) Nothing Nothing (CodeBlock code)]) {bookListings = Map.fromList [(at 0, "リスト1")]}
        assertBool (T.unpack (bodyA cfg0 tableBook)) ("<caption><span class=\"para\"><span class=\"number\">表1</span>\x3000表題</span></caption>" `T.isInfixOf` bodyA cfg0 tableBook)
        assertBool (T.unpack (bodyA cfg0 codeBook)) ("<figcaption><span class=\"para\">リスト1\x3000題</span></figcaption>" `T.isInfixOf` bodyA cfg0 codeBook),
      testCase "root ADR 0506 I4: a caption that keeps its lines has a .line for each line of its paragraph" $ do
        let body = bodyA (captionCfg plainPara {hpsKeepLines = True} plainPara) (captionedFigure [para 3 [txt "一", LineBreak (at 3), txt "二"], para 4 [txt "三"]] (Just "図1"))
        body
          @?= "<figure>\n<img src=\"images/a.png\" alt=\"代替\"/>\n<figcaption><span class=\"para\"><span class=\"line\"><span class=\"number\">図1</span>\x3000一</span><br/>\n<span class=\"line\">二</span></span><span class=\"para\"><span class=\"line\">三</span></span></figcaption>\n</figure>\n"
        countOf "class=\"line\"" body @?= 3,
      testCase "root ADR 0506 I4: a caption that joins its lines has no .line" $
        countOf "class=\"line\"" (bodyA (captionCfg plainPara plainPara) (captionedFigure [para 3 [txt "一", LineBreak (at 3), txt "二"]] (Just "図1"))) @?= 0
    ]

{- | The table of root ADR 0469 I2, the same as in the tests of golem-typeset:
a paragraph, the language of its block, and whether its first character
is an opening bracket.
-}
openingTable :: [(String, [Inline], Maybe Text, Bool)]
openingTable =
  [ ("「 first", [txt "「あ」"], Nothing, True),
    ("あ first", [txt "あ「い」"], Nothing, False),
    ("( first in a [lang en] span", [Lang (at 0) "en" [txt "(a)"]], Nothing, False),
    ("“ first in a [lang en] span", [Lang (at 0) "en" [txt "“a”"]], Nothing, False),
    ("“ first in a block of ja", [txt "“あ”"], Just "ja", True),
    ("“ first in a block of en", [txt "“a”"], Just "en", False),
    ("an empty paragraph", [], Nothing, False),
    ("「 first in a character style after an empty text", [txt "", CharStyle (at 0) "em" [txt "「あ」"]], Nothing, True),
    ("「 first in the base of ruby", [Ruby (at 0) () (RubyAnnotation [Text (at 0) "「漢"] "かん" Nothing defaultRubyOptions)], Nothing, True),
    ("a line break first", [LineBreak (at 0), txt "「あ」"], Nothing, False)
  ]

-- | A paragraph style of a first-line indent, with opening-indent = "half" or not (root ADR 0469).
openingPara :: Bool -> HtmlIndent -> HtmlParaStyle
openingPara half f = openingWith (if half then HtmlOpeningHalf f else HtmlOpeningNormal) f

-- | A paragraph style of a first-line indent and an opening-indent (root ADR 0788).
openingWith :: HtmlOpening -> HtmlIndent -> HtmlParaStyle
openingWith opening f =
  plainPara
    { hpsFirstLineIndent = case f of
        IndentEm r -> T.pack (show (fromRational r :: Double)) <> "em"
        IndentAbs _ -> "10pt",
      hpsOpening = opening
    }

-- | The indent and the opening brackets of paragraphs in HTML and EPUB (root ADR 0469).
openingIndentTests :: TestTree
openingIndentTests =
  testGroup
    "root ADR 0469"
    ( [ testCase ("root ADR 0469 I2: " <> name) $ do
          let cfg keep = cfg0 {hcParaStyles = Map.singleton "body" (openingPara True (IndentEm 1)) {hpsKeepLines = keep}}
              opening keep xs = "data-opening" `T.isInfixOf` bodyA (cfg keep) (bookOf [Block (at 0) Nothing blang (Paragraph Nothing xs)])
          (opening False is, opening True (is <> [LineBreak (at 9), txt "「い」"])) @?= (opens, opens)
      | (name, is, blang, opens) <- openingTable
      ]
        <> [ testCase "root ADR 0469 I1: a style without opening-indent writes no data-opening" $ do
               let cfg = cfg0 {hcParaStyles = Map.fromList [("body", openingPara False (IndentEm 1)), ("x", openingPara False (IndentEm 1))]}
                   site = renderXhtml cfg ft (bookOf [para 0 [txt "「あ」"], Block (at 1) Nothing Nothing (Paragraph (Just "x") [txt "「い」"])])
               filter (T.isInfixOf "data-opening") (siteCss site : map snd (sitePages site)) @?= [],
             testCase "root ADR 0469 I3: two paragraphs of body that start with 「 keep the rules but the indent" $ do
               let with half = cfg0 {hcParaStyles = Map.singleton "body" (openingPara half (IndentEm 1)) {hpsSpaceBetween = 1}}
                   book = bookOf [para 0 [txt "「あ」"], para 1 [txt "「い」"]]
                   opened = cssLines "" (with True)
               filter (T.isInfixOf "data-opening") opened @?= ["p[data-opening] { text-indent: 0.5em; }"]
               filter (not . T.isInfixOf "data-opening") opened @?= cssLines "" (with False)
               T.replace " data-opening=\"\"" "" (bodyA (with True) book) @?= bodyA (with False) book
               T.count "data-opening" (bodyA (with True) book) @?= 2,
             testCase "root ADR 0469 I4: a first-line indent of 1em becomes 0.5em" $
               openingRules (IndentEm 1) @?= ["p[data-opening] { text-indent: 0.5em; }", "p.ps-x[data-opening] { text-indent: 0.5em; }"],
             testCase "root ADR 0469 I4: a first-line indent of 0.25em becomes 0" $
               openingRules (IndentEm (1 / 4)) @?= ["p[data-opening] { text-indent: 0; }", "p.ps-x[data-opening] { text-indent: 0; }"],
             testCase "root ADR 0469 I4: a first-line indent of -1em stays -1em" $
               openingRules (IndentEm (-1)) @?= ["p[data-opening] { text-indent: -1em; }", "p.ps-x[data-opening] { text-indent: -1em; }"],
             testCase "root ADR 0469 I4: a first-line indent in pt is max() of CSS" $
               openingRules (IndentAbs 655360) @?= ["p[data-opening] { text-indent: max(min(10pt, 0em), 10pt - 0.5em); }", "p.ps-x[data-opening] { text-indent: max(min(10pt, 0em), 10pt - 0.5em); }"],
             testCase "root ADR 0469 I4: a style that keeps its lines takes half off its first line only" $ do
               let cfg = cfg0 {hcParaStyles = Map.singleton "v" (openingPara True (IndentEm 1)) {hpsKeepLines = True}}
               filter (T.isInfixOf "data-opening") (cssLines "" cfg) @?= ["p.ps-v[data-opening] > .line:first-child { text-indent: 0.5em; }"],
             testCase "root ADR 0469 I4: a style of a file writes its rule under the class of the file" $ do
               let local = HtmlLocalStyles Map.empty (Map.fromList [("body", openingPara True (IndentEm 1)), ("x", openingPara True (IndentEm 2))]) Nothing Nothing Map.empty
                   cfg = cfg0 {hcLocalStyles = Map.singleton fidA local}
               filter (T.isInfixOf "data-opening") (cssLines "" cfg) @?= ["body.file-1 p:not([class])[data-opening] { text-indent: 0.5em; }", "body.file-1 p.ps-x[data-opening] { text-indent: 1.5em; }"],
             testCase "root ADR 0469: a paragraph in a list, which has no indent, has no data-opening" $ do
               let cfg = cfg0 {hcParaStyles = Map.singleton "body" (openingPara True (IndentEm 1))}
               assertBool "no data-opening" (not ("data-opening" `T.isInfixOf` bodyA cfg (bookOf [Block (at 0) Nothing Nothing (BulletList [ListItem Nothing [para 1 [txt "「あ」"]]])])))
           ]
        <> [ testCase ("root ADR 0788 I6: a first-line indent of " <> name <> " in tight is " <> value) $ do
               tightRules f @?= ["p[data-opening] { text-indent: " <> T.pack value <> "; }", "p.ps-x[data-opening] { text-indent: " <> T.pack value <> "; }"]
               T.count "data-opening" (bodyA (tight f) tightBook) @?= 2
           | (name, f, value) <- [("1em", IndentEm 1, "0"), ("0.25em", IndentEm (1 / 4), "0"), ("2em", IndentEm 2, "1em"), ("10pt", IndentAbs 655360, "max(0em, 10pt - 1em)")]
           ]
        <> [ testCase ("root ADR 0788 I7: a first-line indent of " <> name <> " in tight writes no data-opening") $ do
               tightRules f @?= []
               filter (T.isInfixOf "data-opening") (map snd (sitePages (renderXhtml (tight f) ft tightBook))) @?= []
           | (name, f) <- [("0", IndentEm 0), ("0pt", IndentAbs 0), ("-1em", IndentEm (-1)), ("-10pt", IndentAbs (-655360))]
           ]
        <> [ testCase "root ADR 0788 I6: a tight style that keeps its lines and one of a file write the rule at the same places as half" $ do
               let keeps opening = filter (T.isInfixOf "data-opening") (cssLines "" cfg0 {hcParaStyles = Map.singleton "v" (openingWith opening (IndentEm 2)) {hpsKeepLines = True}})
                   local opening = filter (T.isInfixOf "data-opening") (cssLines "" cfg0 {hcLocalStyles = Map.singleton fidA (HtmlLocalStyles Map.empty (Map.singleton "body" (openingWith opening (IndentEm 2))) Nothing Nothing Map.empty)})
               keeps (HtmlOpeningTight (IndentEm 2)) @?= map (T.replace "1.5em" "1em") (keeps (HtmlOpeningHalf (IndentEm 2)))
               local (HtmlOpeningTight (IndentEm 2)) @?= map (T.replace "1.5em" "1em") (local (HtmlOpeningHalf (IndentEm 2)))
               (length (keeps (HtmlOpeningTight (IndentEm 2))), length (local (HtmlOpeningTight (IndentEm 2)))) @?= (1, 1)
           ]
    )
  where
    openingRules f = filter (T.isInfixOf "data-opening") (cssLines "" cfg0 {hcParaStyles = Map.fromList [("body", openingPara True f), ("x", openingPara True f)]})
    tight f = cfg0 {hcParaStyles = Map.fromList [("body", openingWith (HtmlOpeningTight f) f), ("x", openingWith (HtmlOpeningTight f) f)]}
    tightRules f = filter (T.isInfixOf "data-opening") (cssLines "" (tight f))
    tightBook = bookOf [para 0 [txt "「あ」"], Block (at 1) Nothing Nothing (Paragraph (Just "x") [txt "「い」"]), para 2 [txt "あ"]]

-- | The fonts of a site, embedded or named by generic families (root ADR 0423).
genericFontTests :: TestTree
genericFontTests =
  testGroup
    "root ADR 0423"
    [ testCase "root ADR 0423 I1: a site of generic families has no @font-face and no font among its assets" $ do
        let site = renderXhtml (withBody False) ft (bookOf [])
        (filter (T.isPrefixOf "@font-face") (T.lines (siteCss site)), [a | (a, _) <- siteAssets site, a == "fonts/b.otf"]) @?= ([], []),
      testCase "root ADR 0423 I2: the body of a site of generic families names only the generic family of body" $
        cssLines "body {" (withBody False) @?= ["body { font-family: sans-serif; }"],
      testCase "root ADR 0423 I3: the body of a site that embeds the fonts ends with the generic family of body" $ do
        cssLines "body {" (withBody True) @?= ["body { font-family: \"golem-body-ja\", sans-serif; }"]
        cssLines "@font-face" (withBody True) @?= ["@font-face { font-family: \"golem-body-ja\"; src: url(\"fonts/b.otf\"); }"],
      testCase "root ADR 0423 I5: without generic-family, the body of a site that embeds the fonts ends with serif" $
        cssLines "body {" (withBody True) {hcGenericFamilies = Map.empty} @?= ["body { font-family: \"golem-body-ja\", serif; }"]
    ]
  where
    withBody embed = cfg0 {hcFonts = Map.singleton "body" (Just "fonts/b.otf", Nothing), hcEmbedFonts = embed, hcGenericFamilies = Map.singleton "body" "sans-serif"}

-- | IPA words in an element with the font of ipa (root ADR 0601).
ipaFontTests :: TestTree
ipaFontTests =
  testGroup
    "root ADR 0601"
    [ testCase "root ADR 0601 I3: each IPA word is in an element of the class ipa, its text unchanged, Latin and Japanese text outside it" $
        bodyA cfg0 (bookOf [para 0 [txt "発音ˈfoʊnətɪkを word tʃ."]])
          @?= "<p>発音<span class=\"ipa\">ˈfoʊnətɪk</span>を word <span class=\"ipa\">tʃ.</span></p>\n",
      testCase "root ADR 0601 I3: a combining mark stays in the IPA word of its base" $
        bodyA cfg0 (bookOf [para 0 [txt "t̪ʰ"]]) @?= "<p><span class=\"ipa\">t̪ʰ</span></p>\n",
      testCase "root ADR 0601 I3: a site that embeds the fonts sets .ipa in the ipa face of body, then its latin and ja faces" $ do
        cssLines "@font-face" (withIpa True) @?= ["@font-face { font-family: \"golem-body-latin\"; src: url(\"fonts/l.otf\"); }", "@font-face { font-family: \"golem-body-ja\"; src: url(\"fonts/b.otf\"); }", "@font-face { font-family: \"golem-body-ipa\"; src: url(\"fonts/i.ttf\"); }"]
        cssLines ".ipa {" (withIpa True) @?= [".ipa { font-family: \"golem-body-ipa\", \"golem-body-latin\", \"golem-body-ja\", sans-serif; }"]
        [a | (a, _) <- siteAssets (renderXhtml (withIpa True) ft (bookOf [])), a == "fonts/i.ttf"] @?= ["fonts/i.ttf"],
      testCase "root ADR 0601 I3, I5: without ipa, or without embedding, the style sheet has no rule for .ipa" $ do
        cssLines ".ipa" (withIpa True) {hcIpaFonts = Map.empty} @?= []
        cssLines ".ipa" (withIpa False) @?= []
        cssLines "@font-face" (withIpa False) @?= []
    ]
  where
    withIpa embed = cfg0 {hcFonts = Map.singleton "body" (Just "fonts/b.otf", Just "fonts/l.otf"), hcIpaFonts = Map.singleton "body" "fonts/i.ttf", hcEmbedFonts = embed, hcGenericFamilies = Map.singleton "body" "sans-serif"}

-- | The license documents of the fonts a site embeds (root ADR 0433).
fontLicenseTests :: TestTree
fontLicenseTests =
  testGroup
    "root ADR 0433"
    [ testCase "root ADR 0433 I1: a site that embeds the fonts copies each license document to fonts/ by its own name" $ do
        let site = renderXhtml (licensed True ["fonts/OFL.txt", "licenses/LICENSE-B.md"]) ft (bookOf [])
        siteAssets site @?= [("fonts/LICENSE-B.md", "licenses/LICENSE-B.md"), ("fonts/OFL.txt", "fonts/OFL.txt"), ("fonts/b.otf", "fonts/b.otf")]
        siteLicenses site @?= ["fonts/LICENSE-B.md", "fonts/OFL.txt"],
      testCase "root ADR 0433 I5: a site of generic families copies no license document" $ do
        let site = renderXhtml (licensed False ["fonts/OFL.txt"]) ft (bookOf [])
        (siteAssets site, siteLicenses site) @?= ([], []),
      testCase "root ADR 0433 I6: one license document that two fonts name is copied once" $ do
        let site = renderXhtml (licensed True ["fonts/OFL.txt", "fonts/OFL.txt"]) ft (bookOf [])
        [a | (a, _) <- siteAssets site, a == "fonts/OFL.txt"] @?= ["fonts/OFL.txt"]
        siteLicenses site @?= ["fonts/OFL.txt"],
      testCase "root ADR 0433 I1: the HTML syntax copies the same license documents as the XHTML syntax" $ do
        let cfg = licensed True ["fonts/OFL.txt"]
        (siteAssets (renderHtml cfg ft (bookOf [])), siteLicenses (renderHtml cfg ft (bookOf []))) @?= (siteAssets (renderXhtml cfg ft (bookOf [])), siteLicenses (renderXhtml cfg ft (bookOf [])))
    ]
  where
    licensed embed ls = cfg0 {hcFonts = Map.singleton "body" (Just "fonts/b.otf", Nothing), hcEmbedFonts = embed, hcFontLicenses = ls}

-- | Fixed-page positions are empty anchors in the original text (root ADR 0386).
pageBreakTests :: TestTree
pageBreakTests = testCase "root ADR 0386 I1: each page-list destination occurs once in body order" $ do
  let sp = mkSpan fidA 0 4
      book = bookOf [Block sp Nothing Nothing (Paragraph Nothing [Text sp "日本語句"])]
      anchors = Map.singleton sp [(0, "GolemFixedPage-1", "i"), (2, "GolemFixedPage-2", "1")]
      body = maybe "" bodyOf (lookup "a.xhtml" (sitePages (renderXhtmlWithPageBreaks cfg0 ft book anchors)))
  [T.takeWhile (/= '"') piece | piece <- drop 1 (T.splitOn "id=\"" body)] @?= ["GolemFixedPage-1", "GolemFixedPage-2"]
  assertBool "body text retains its order" ("日本<span" `T.isInfixOf` body && "></span>語句" `T.isInfixOf` body)

-- | A paragraph in a style with keys (root ADR 0467).
keyedPara :: Int -> Text -> [(Text, Text)] -> Block
keyedPara n name kvs = Block (at n) Nothing Nothing (Paragraph (Just (StyleRef name (Map.fromList [(k, StyleString v) | (k, v) <- kvs]))) [txt "x"])

-- | The style without a name of a name and keys.
keyedRef :: Text -> [(Text, Text)] -> StyleRef
keyedRef name kvs = StyleRef name (Map.fromList [(k, StyleString v) | (k, v) <- kvs])

-- | The CSS of a config over a book.
cssOf :: HtmlConfig -> Book -> [Text]
cssOf cfg book = T.lines (siteCss (renderXhtml cfg ft book))

{- | The classes and the CSS of the styles without a name (root ADR 0467):
ps-NAME and pso-N, numbered from 1 in the order of the document.
-}
styleArgumentTests :: TestTree
styleArgumentTests =
  testGroup
    "the paragraph styles without a name (root ADR 0467)"
    [ testCase "root ADR 0467 I1: a paragraph without keys has the class of its name alone" $ do
        let html = bodyA cfg0 (bookOf [styled 1 "quote", para 2 [txt "y"]])
        assertBool (T.unpack html) ("<p class=\"ps-quote\">x</p>" `T.isInfixOf` html)
        assertBool (T.unpack html) (not ("pso-" `T.isInfixOf` html)),
      testCase "root ADR 0467 I5: styles without a name are numbered in the order they first come, equal ones alike" $ do
        let book = bookOf [keyedPara 1 "body" [("line-pitch", "16pt")], keyedPara 2 "quote" [("indent", "1zw")], keyedPara 3 "body" [("line-pitch", "16pt")], keyedPara 4 "body" [("line-pitch", "18pt")]]
            html = bodyA cfg0 book
        anonymousStyleNumbers book @?= Map.fromList [(keyedRef "body" [("line-pitch", "16pt")], 1), (keyedRef "quote" [("indent", "1zw")], 2), (keyedRef "body" [("line-pitch", "18pt")], 3)]
        T.count "class=\"ps-body pso-1\"" html @?= 2
        T.count "class=\"ps-quote pso-2\"" html @?= 1
        T.count "class=\"ps-body pso-3\"" html @?= 1,
      testCase "root ADR 0467 I2: the CSS of a style without a name is a rule p.ps-NAME.pso-N with its declarations" $ do
        let ref = keyedRef "quote" [("indent", "3zw")]
            ps = plainPara {hpsIndent = "3em"}
            cfg = cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("quote", plainPara)], hcAnonymousStyles = Map.singleton ref ps}
            css = cssOf cfg (bookOf [keyedPara 1 "quote" [("indent", "3zw")], keyedPara 2 "quote" [("indent", "3zw")]])
            own = [l | l <- css, "p.ps-quote.pso-1 {" `T.isPrefixOf` l]
        assertBool (show css) (any ("padding-inline-start: 3em" `T.isInfixOf`) own)
        assertBool (show css) (any ("p.ps-quote.pso-1 + p.ps-quote.pso-1 {" `T.isPrefixOf`) css),
      testCase "root ADR 0467 I5: the space between two paragraphs of the same style without a name is its space-between" $ do
        let ref = keyedRef "body" [("space-between", "2")]
            ps = plainPara {hpsSpaceBetween = 2}
            cfg = cfg0 {hcParaStyles = Map.singleton "body" plainPara, hcAnonymousStyles = Map.singleton ref ps}
            css = cssOf cfg (bookOf [keyedPara 1 "body" [("space-between", "2")], keyedPara 2 "body" [("space-between", "2")]])
        assertBool (show css) (any (\l -> "p.ps-body.pso-1 + p.ps-body.pso-1 {" `T.isPrefixOf` l && "margin-block-start: 2em" `T.isInfixOf` l) css),
      testCase "root ADR 0467 I2: a table in a style without a name has both classes" $ do
        let t = (plainTable [AlignDefault] [[txt "a"]] []) {tableStyle = Just (keyedRef "quote" [("line-pitch", "16pt")])}
            html = bodyA cfg0 (bookOf [Block (at 1) Nothing Nothing (TableBlock t)])
        assertBool (T.unpack html) ("<table class=\"ps-quote pso-1\">" `T.isInfixOf` html)
    ]

-- | The width and the spacing of a paragraph style of fit-characters in HTML and EPUB (root ADR 0466).
fitCharactersTests :: TestTree
fitCharactersTests =
  testGroup
    "root ADR 0466"
    [ testCase "root ADR 0466 I1: a style without fit-characters writes no width" $
        filter (T.isInfixOf "text-justify") (cssLines "" cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("x", plainPara)]}) @?= [],
      testCase "root ADR 0466 I2: a style of fit-characters = 4 is 4em wide, justified between its characters" $
        filter (T.isInfixOf "text-justify") (cssLines "" cfg0 {hcParaStyles = Map.fromList [("body", plainPara), ("title", plainPara {hpsFitCharacters = Just 4})]})
          @?= ["p.ps-title { width: 4em; text-align: justify; text-align-last: justify; text-justify: inter-character; }"],
      testCase "root ADR 0466 I2: a style of a file writes its rule under the class of the file" $ do
        let local = HtmlLocalStyles Map.empty (Map.fromList [("title", plainPara {hpsFitCharacters = Just 3})]) Nothing Nothing Map.empty
        filter (T.isInfixOf "text-justify") (cssLines "" cfg0 {hcLocalStyles = Map.singleton fidA local})
          @?= ["body.file-1 p.ps-title { width: 3em; text-align: justify; text-align-last: justify; text-justify: inter-character; }"]
    ]

-- | The CSS and excluded paragraphs of drop caps (root ADR 0465).
dropCapsTests :: TestTree
dropCapsTests =
  testGroup
    "root ADR 0465"
    [ testCase "root ADR 0465 I1: styles without a drop cap leave markup and CSS unchanged" $ do
        filter (T.isInfixOf "initial-letter") (cssLines "" cfg0) @?= []
        assertBool "no exclusion marker" (not ("data-no-drop" `T.isInfixOf` bodyA cfg0 (bookOf [paragraph [txt "あいう"]]))),
      testCase "root ADR 0465 I2: a named style writes initial-letter and its explicit gap" $
        filter (T.isInfixOf "initial-letter") (cssLines "" cfg)
          @?= ["p.ps-lead:not([data-no-drop])::first-letter { initial-letter: 3; margin-inline-end: 2pt; }"],
      testCase "root ADR 0465 I2: a file style writes its scoped drop-cap rule" $ do
        let local = HtmlLocalStyles Map.empty (Map.singleton "lead" dropped) Nothing Nothing Map.empty
        filter (T.isInfixOf "initial-letter") (cssLines "" cfg0 {hcLocalStyles = Map.singleton fidA local})
          @?= ["body.file-1 p.ps-lead:not([data-no-drop])::first-letter { initial-letter: 3; margin-inline-end: 2pt; }"],
      testCase "root ADR 0465 I5, I7, root ADR 0510 I8: ruby initials, list items and frames are excluded" $ do
        let bodyParagraph = paragraph [txt "あいう"]
            book = bookOf [bodyParagraph, Block (at 1) Nothing Nothing (BulletList [ListItem Nothing [bodyParagraph]]), Block (at 2) Nothing Nothing (FrameBlock "f" [bodyParagraph]), paragraph [Ruby (at 3) () (RubyAnnotation [Text (at 3) "漢"] "かん" Nothing defaultRubyOptions)]]
        T.count "data-no-drop" (bodyA cfg book) @?= 3,
      testCase "root ADR 0465 I2: only the first source-line indent is suppressed for kept lines" $ do
        let rules = cssLines "" cfg {hcParaStyles = Map.singleton "lead" dropped {hpsKeepLines = True}}
        assertBool "only the first source line" ("p.ps-lead:not([data-no-drop]) > .line:first-child { text-indent: 0; }" `elem` rules)
    ]
  where
    dropped = plainPara {hpsDropCap = Just (3, "2pt")}
    cfg = cfg0 {hcParaStyles = Map.singleton "lead" dropped}
    paragraph xs = Block (at 0) Nothing Nothing (Paragraph (Just (styleNamed "lead")) xs)

inlineFontTests :: TestTree
inlineFontTests =
  testGroup
    "inline font controls"
    [ testCase "root ADR 0582 I1, I2: both web syntaxes keep variation sequences and CID slot text" $
        checkBoth cfg0 [VariationGlyph (at 1) '葛' '\xE0100' Nothing, DirectCid (at 2) (at 2, 83) (at 2, "body") (at 2, "Adobe-Japan1") "永"] "<p>葛\xE0100\&永</p>\n",
      testCase "root ADR 0582 I3: inline features keep role, paragraph and character features in both syntaxes" $
        let role = Map.singleton "body" [("liga", 1), ("onum", 1)]
            ps = plainPara {hpsFeatures = noFeatures {hfOpenType = [("kern", 0)]}}
            cs = HtmlCharStyle Nothing False False Nothing noFeatures {hfOpenType = [("ss07", 1)]} False Nothing Nothing Nothing [] False Nothing
            cfg = cfg0 {hcFontRoleFeatures = role, hcParaStyles = Map.singleton "body" ps, hcCharStyles = Map.singleton "custom" cs}
            phrase = OpenTypeFeatures (at 1) [(at 1, "smcp"), (at 1, "-liga")] Nothing [CharStyle (at 2) "custom" [OpenTypeFeatures (at 3) [(at 3, "salt=2")] Nothing [txt "abc"]]]
         in checkBoth cfg [txt "before", phrase, txt "after"] "<p>before<span class=\"cs-custom\"><span style=\"font-feature-settings: &quot;kern&quot; 0, &quot;liga&quot; 0, &quot;onum&quot; 1, &quot;salt&quot; 2, &quot;smcp&quot; 1, &quot;ss07&quot; 1\">abc</span></span>after</p>\n",
      testCase "root ADR 0582 I3, A2: variation CSS splits Japanese and Latin runs and keeps graphemes together" $
        let resolve _ isLatin _ = Just (if isLatin then "latin" else "ja", Right [("wght", if isLatin then 700 else 500)])
            cfg = cfg0 {hcEmbedFonts = False, hcInlineFontAxes = Just resolve}
            phrase = FontAxes (at 1) Nothing [(at 2, "wght", 650)] [txt "A\x0301\&B葛"]
         in checkBoth cfg [txt "(", phrase, txt ")"] "<p>(<span style=\"font-variation-settings: &quot;wght&quot; 700\">A\x0301\&B</span><span style=\"font-variation-settings: &quot;wght&quot; 500\">葛</span>)</p>\n",
      testCase "root ADR 0587 I5, A4: embedded IVS support, missing glyphs and generic families in both syntaxes" $ do
        let ivs = VariationGlyph (at 1) '葛' '\xE0100' (Just "木")
            unbacked = VariationGlyph (at 2) '葛' '\xE0101' Nothing
            resolve role latin axes request =
              Just (role == "body" && not latin && null axes && request == HtmlVariation '葛' '\xE0100')
            embedded = cfg0 {hcEmbedFonts = True, hcInlineGlyphSupport = Just resolve}
            generic = embedded {hcEmbedFonts = False}
            book = bookOf [para 0 [ivs, unbacked]]
        checkBoth embedded [ivs, unbacked] "<p>葛\xE0100\&葛\xE0101</p>\n"
        checkBoth generic [ivs, unbacked] "<p>木葛\xE0101</p>\n"
        checkBoth embedded {hcInlineGlyphSupport = Just (\_ _ _ _ -> Just False)} [ivs] "<p>木</p>\n"
        forM_ [(renderHtml, "HTML"), (renderXhtml, "EPUB")] $ \(render, target) ->
          forM_ [embedded, generic] $ \cfg -> do
            let ds = siteDiagnostics (render cfg ft book)
            map (\d -> (diagCode d, diagSeverity d, diagSpan d)) ds @?= [(DiagnosticCode "G08125", Warning, at 2)]
            assertBool "output target in warning" (all (T.isPrefixOf target . diagMessage) ds),
      testCase "root ADR 0587 I5, A4: explicit alternates probe the active language and features and can replace the slot" $ do
        let resolve role latin _ request =
              Just (role == "body" && latin && request == HtmlAlternate "en" False [("liga", 0), ("salt", 2)] "salt" "a")
            cfg = cfg0 {hcEmbedFonts = True, hcInlineGlyphSupport = Just resolve}
            atFeatures word fallback =
              Lang (at 1) "en" [OpenTypeFeatures (at 2) [(at 2, "salt=2"), (at 2, "-liga")] fallback [txt word]]
        forM_ [renderHtml, renderXhtml] $ \render -> do
          let siteOf value = render cfg ft (bookOf [para 0 [value]])
              bodyOfSite = T.concat . map (bodyOf . snd) . sitePages
              supported = siteOf (atFeatures "a" (Just "A"))
              replaced = siteOf (atFeatures "b" (Just "B"))
              site = siteOf (atFeatures "b" Nothing)
          siteDiagnostics supported @?= []
          assertBool "original glyph request kept on supported face" (T.isInfixOf "&quot;salt&quot; 2\">a</span>" (bodyOfSite supported))
          siteDiagnostics replaced @?= []
          assertBool "alternative kept" (T.isInfixOf ">B</span>" (bodyOfSite replaced))
          map diagSpan (siteDiagnostics site) @?= [at 2]
          assertBool "original slot kept" (any (T.isInfixOf ">b</span>" . snd) (sitePages site)),
      testCase "root ADR 0582 I5: web diagnostics keep the axis argument's source span" $ do
        let finding = diagnostic "G08111" Error (at 2) "bad axis"
            cfg = cfg0 {hcInlineFontAxes = Just (\_ _ _ -> Just ("body", Left [finding]))}
            book = bookOf [para 0 [FontAxes (at 1) Nothing [(at 2, "wght", 650)] [txt "aa"]]]
        forM_ [renderHtml, renderXhtml] $ \render ->
          siteDiagnostics (render cfg ft book) @?= [finding],
      testCase "root ADR 0702 I4: render expanded cells as MathML in HTML and XHTML" $ do
        let row1 = MathRow (at 1) "\\vec{x} &= a" [MathAtom "x", MathAtom "a"] True (Just "*") Nothing
            mb = MathBlockBody "\\begin{align} \\vec{x} &= a \\tag{*} \\end{align}" "align" [row1]
            inlineM = MathInline (at 2) "\\vec{y}" (MathAtom "y")
            book = bookOf [Block (at 0) Nothing Nothing (MathBlock mb), para 3 [inlineM]]
        forM_ [renderHtml, renderXhtml] $ \render -> do
          case map (bodyOf . snd) (sitePages (render cfg0 ft book)) of
            [out] -> do
              assertBool "display mathml cells" ("display=\"block\" alttext=\"x\"><mi>x</mi></math>" `T.isInfixOf` out)
              assertBool "second cell" ("display=\"block\" alttext=\"a\"><mi>a</mi></math>" `T.isInfixOf` out)
              assertBool "equation container" ("class=\"equation\"" `T.isInfixOf` out)
              assertBool "math tag once" ("<span class=\"equation-number\">(*)</span>" `T.isInfixOf` out)
              assertBool "inline mathml" ("display=\"inline\" alttext=\"y\"><mi>y</mi></math>" `T.isInfixOf` out)
            _ -> assertFailure "expected 1 page",
      testCase "root ADR 0783 I11: a paragraph with a displayed formula is one p, the formula a grid of spans" $ do
        let row = MathRow (at 1) "x" [MathAtom "x"] False Nothing Nothing
            formula = DisplayMath (at 1) Nothing (MathBlockBody "x" "" [row])
            theorem title is = Block (at 5) Nothing Nothing (TheoremBlock (StyleRef "proof" mempty) (TheoremHead title False) is)
            grid = "<span class=\"equation\" style=\"grid-template-columns: 1fr repeat(1, auto) 1fr\"><span class=\"equation-row\"><math"
        forM_ [renderHtml, renderXhtml] $ \render -> do
          let one bs = case map (bodyOf . snd) (sitePages (render cfg0 ft (bookOf bs))) of
                [out] -> pure out
                _ -> assertFailure "expected 1 page" >> pure ""
          out <- one [para 0 [txt "前", formula, txt "後"]]
          T.count "<p" out @?= 1
          T.count "<div class=\"equation" out @?= 0
          assertBool (T.unpack out) (("前" <> grid) `T.isInfixOf` out)
          assertBool (T.unpack out) ("</math></span></span>後</p>" `T.isInfixOf` out)
          headed <- one [theorem (Just (TheoremTitle "証明" Nothing)) [formula, txt "後"]]
          assertBool (T.unpack headed) (("証明</span>" <> grid) `T.isInfixOf` headed)
          continued <- one [theorem Nothing [txt "続き"]]
          assertBool (T.unpack continued) ("<p class=\"para-proof\">続き</p>" `T.isInfixOf` continued),
      testCase "golem-html ADR 0001: a displayed formula, its rows and a theorem have the ids of their labels" $ do
        let row = MathRow (at 1) "x" [MathAtom "x"] True Nothing (Just "row")
            m = MathBlockBody "x" "" [row]
        forM_ [renderHtml, renderXhtml] $ \render -> do
          let one bs = case map (bodyOf . snd) (sitePages (render cfg0 ft (bookOf bs))) of
                [out] -> pure out
                _ -> assertFailure "expected 1 page" >> pure ""
              has part out = assertBool (T.unpack out) (part `T.isInfixOf` out)
          block <- one [Block (at 0) (Just "f") Nothing (MathBlock m)]
          has "<div id=\"f\" class=\"equation\"" block
          has "<div id=\"row\" class=\"equation-row\"" block
          inside <- one [para 0 [txt "前", DisplayMath (at 1) (Just "f") m]]
          has "<span id=\"f\" class=\"equation\"" inside
          has "<span id=\"row\" class=\"equation-row\"" inside
          theorem <- one [Block (at 5) (Just "t") Nothing (TheoremBlock (StyleRef "claim" mempty) (TheoremHead Nothing False) [txt "主張"])]
          has "<p id=\"t\" class=\"para-claim\">主張" theorem,
      testCase "root ADR 0783 I14: a book without a displayed formula in a paragraph has no rule for one" $ do
        let row = MathRow (at 1) "x" [MathAtom "x"] False Nothing Nothing
            m = MathBlockBody "x" "" [row]
            sheetOf bs = siteCss (renderHtml cfg0 ft (bookOf bs))
            rule = "span.equation { text-indent: 0; }"
        T.count rule (sheetOf [Block (at 0) Nothing Nothing (MathBlock m)]) @?= 0
        T.count rule (sheetOf [para 0 [txt "前", DisplayMath (at 1) Nothing m]]) @?= 1
    ]
  where
    checkBoth cfg xs expected =
      forM_ [renderHtml, renderXhtml] $ \render ->
        map (bodyOf . snd) (sitePages (render cfg ft (bookOf [para 0 xs]))) @?= [expected]

{- | Emoji upright in vertical HTML and EPUB (root ADR 0621): each RGI
emoji cluster of the body text of a vertical book in a span of the class
emoji, and the rule of .emoji in the style sheet only with one.
-}
emojiTests :: TestTree
emojiTests =
  testGroup
    "emoji upright in vertical text (root ADR 0621)"
    [ testCase "root ADR 0621 I1, I3: a vertical body without emoji has no span.emoji and no rule of .emoji" $
        forBoth vertical [para 0 [txt "あいう"]] $ \body sheet -> do
          body @?= "<p>あいう</p>\n"
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I1, I3, I4: one emoji in a vertical body is in span.emoji and the rule is written" $
        forBoth vertical [para 0 [txt "あ😀い"]] $ \body sheet -> do
          body @?= "<p>あ" <> wrapped "😀" <> "い</p>\n"
          emojiRules sheet @?= [emojiRule],
      testCase "root ADR 0621 I1, I4: adjacent emoji, keycaps, flags and ZWJ sequences are a span each" $
        forBoth vertical [para 0 [txt "ハート\x2764\xFE0F番号1\xFE0F\x20E3旗🇯🇵家族\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466"]] $ \body _ ->
          body @?= "<p>ハート" <> wrapped "\x2764\xFE0F" <> "番号" <> wrapped "1\xFE0F\x20E3" <> "旗" <> wrapped "🇯🇵" <> "家族" <> wrapped "\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466" <> "</p>\n",
      testCase "root ADR 0621 I1, I4: emoji next to each other are separate spans" $
        forBoth vertical [para 0 [txt "\x2764\xFE0F\&1\xFE0F\x20E3🇯🇵\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466"]] $ \body _ ->
          body @?= "<p>" <> T.concat (map wrapped ["\x2764\xFE0F", "1\xFE0F\x20E3", "🇯🇵", "\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466"]) <> "</p>\n",
      testCase "root ADR 0621 I5: a lone writing hand without VS16 is not wrapped" $
        forBoth vertical [para 0 [txt "✍"]] $ \body sheet -> do
          body @?= "<p>✍</p>\n"
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I5: a heart with VS15 is not wrapped" $
        forBoth vertical [para 0 [txt "❤\xFE0E"]] $ \body _ ->
          body @?= "<p>❤\xFE0E</p>\n",
      testCase "root ADR 0621 I6, I3: emoji in inline code is not wrapped and writes no rule" $
        forBoth vertical [para 0 [CharStyle (at 1) "code" [txt "😀"]]] $ \body sheet -> do
          body @?= "<p><code>😀</code></p>\n"
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I6: emoji in a code block is not wrapped" $
        forBoth vertical [Block (at 0) Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [CodeLine "😀" Nothing Nothing False [] Nothing] False))] $ \body sheet -> do
          assertBool (T.unpack body) (not (hasEmojiSpan body))
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I6: emoji in upright is not wrapped" $
        forBoth vertical [para 0 [Upright (at 1) "😀"]] $ \body sheet -> do
          body @?= "<p><span class=\"upright\">😀</span></p>\n"
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I6: emoji in tate-chu-yoko is not wrapped" $
        forBoth vertical [para 0 [Tcy (at 1) (TcyLiteral "😀")]] $ \body sheet -> do
          body @?= "<p><span class=\"tcy\">😀</span></p>\n"
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I1, I5: emoji in a heading is wrapped" $
        forBoth vertical [Block (at 0) Nothing Nothing (Heading 1 noHeadingAttrs [txt "題😀"])] $ \body sheet -> do
          assertBool (T.unpack body) (("題" <> wrapped "😀") `T.isInfixOf` body)
          emojiRules sheet @?= [emojiRule],
      testCase "root ADR 0621 I1: emoji in the base of a ruby, in a warichu and in an upright unit is wrapped" $ do
        forBoth vertical [para 0 [ruby 1 "😀" "えがお"]] $ \body _ ->
          assertBool (T.unpack body) (wrapped "😀" `T.isInfixOf` body)
        forBoth vertical [para 0 [Warichu (at 1) "あ😀"]] $ \body _ ->
          assertBool (T.unpack body) (wrapped "😀" `T.isInfixOf` body)
        forBoth vertical [para 0 [InlineUnit (at 1) (UnitAttrs Nothing UnitIdeograph UnitUpright Nothing) "(^_^)😀"]] $ \body _ ->
          assertBool (T.unpack body) (wrapped "😀" `T.isInfixOf` body),
      testCase "root ADR 0621 I1: emoji in a note is wrapped" $
        forBoth vertical [para 0 [txt "本文", Note (at 1) 1 Nothing [para 2 [txt "注😀"]]]] $ \body _ ->
          assertBool (T.unpack body) (("注" <> wrapped "😀") `T.isInfixOf` body),
      testCase "root ADR 0621: a sideways unit is turned as a whole, its emoji not wrapped (root ADR 0602 I3)" $
        forBoth vertical [para 0 [InlineUnit (at 1) (UnitAttrs Nothing UnitIdeograph UnitSideways Nothing) "(^_^)😀"]] $ \body sheet -> do
          assertBool (T.unpack body) (not (hasEmojiSpan body))
          emojiRules sheet @?= [],
      testCase "root ADR 0621 I1: with a character advance, the emoji is in span.emoji inside its advance" $
        forBoth vertical {hcCharacterAdvance = Just "1em"} [para 0 [txt "😀"]] $ \body _ ->
          body @?= "<p><span class=\"character-advance\">" <> wrapped "😀" <> "</span></p>\n",
      testCase "root ADR 0621 I2: a horizontal book does not wrap emoji and writes no rule" $
        forBoth cfg0 [para 0 [txt "あ😀\x2764\xFE0F"]] $ \body sheet -> do
          body @?= "<p>あ😀\x2764\xFE0F</p>\n"
          emojiRules sheet @?= []
          sheet @?= siteCss (renderXhtml cfg0 ft (bookOf [para 0 [txt "あ"]])),
      testProperty "root ADR 0621 I1, I4, I5: emoji mixed with Japanese, each RGI cluster in its own span.emoji and the text unchanged" $ property $ do
        pieces <- forAll (Gen.list (Range.linear 0 12) (Gen.element ["あ", "漢", "a", "1", "😀", "\x2764\xFE0F", "1\xFE0F\x20E3", "🇯🇵", "\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466", "✍", "❤\xFE0E", "👍🏽"]))
        let input = T.concat pieces
            body = bodyA vertical (bookOf [para 0 [txt input]])
            spans = [fst (T.breakOn "</span>" s) | s <- drop 1 (T.splitOn emojiOpen body)]
            expected = filter isEmojiCluster (graphemeClusters input)
        stripTags body === input <> "\n"
        spans === expected
        all isEmojiCluster spans === True
    ]
  where
    vertical = cfg0 {hcVertical = True}
    emojiOpen = "<span class=\"emoji\">"
    wrapped e = emojiOpen <> e <> "</span>"
    emojiRule = ".emoji { text-orientation: upright; -epub-text-orientation: upright; }"
    emojiRules = filter (T.isInfixOf ".emoji") . T.lines
    hasEmojiSpan = T.isInfixOf "class=\"emoji\""
    forBoth cfg blocks check =
      forM_ [renderHtml, renderXhtml] $ \render -> do
        let site = render cfg ft (bookOf blocks)
        check (T.concat (map (bodyOf . snd) (sitePages site))) (siteCss site)
    stripTags t = case T.breakOn "<" t of
      (before, rest)
        | T.null rest -> before
        | otherwise -> before <> stripTags (T.drop 1 (T.dropWhile (/= '>') rest))

-- | A term of an index without markup (root ADR 0789).
indexTerm :: Text -> IndexTerm
indexTerm t = IndexTerm t [txt t]
