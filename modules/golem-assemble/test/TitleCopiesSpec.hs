{- | The titles copied to the table of contents and to the references hold no
mark of a note, of an index nor of a channel (root ADR 0857).
-}
module TitleCopiesSpec (tests) where

import BibliographyStyleFixture (emptyBibliographyStyle)
import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Assemble
import Golem.Assemble.BibliographyNotes (prepareBibliographyNotes)
import Golem.Bibliography.Style
import Golem.Doc.IR
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

at :: Int -> SrcSpan
at n = mkSpan (FileId 0) n (n + 1)

config :: AssembleConfig
config = AssembleConfig Map.empty "{n}" Map.empty NumberPerBook [] "{n}" "{n}" Map.empty 16 NumberPerBook Map.empty "({chapter}.{n})"

run :: [Block] -> (Book, [Diagnostic])
run bs = assemble config (\_ _ _ -> Right "") [Document (FileId 0) bs]

text :: Text -> InlineF r
text = Text (at 1)

-- | The three channels of notes.
notes :: [(String, Int -> InlineF r)]
notes =
  [ ("a footnote", \n -> Note (at n) 0 Nothing (body n)),
    ("a sidenote", \n -> Sidenote (at n) 0 Nothing (body n)),
    ("an endnote", \n -> Endnote (at n) 0 Nothing (body n))
  ]
  where
    body n = noteBody (at n) [Text (at n) "注"]

-- | The elements around a mark, with whether a copy keeps them.
wrappers :: [(String, [InlineF ()] -> [InlineF ()], [InlineF ()] -> [InlineF ()])]
wrappers =
  [ ("nothing", id, id),
    kept "kenten" (\xs -> [Kenten (at 1) Nothing xs]),
    kept "a colour" (\xs -> [Color (at 1) "red" xs]),
    kept "a character style" (\xs -> [CharStyle (at 1) "strong" xs]),
    kept "OpenType features" (\xs -> [OpenTypeFeatures (at 1) [] Nothing xs]),
    kept "font axes" (\xs -> [FontAxes (at 1) Nothing [] xs]),
    kept "a font fallback" (\xs -> [FontFallback (at 1) [] xs]),
    kept "an outline" (\xs -> [Outlined (at 1) xs]),
    kept "a language" (\xs -> [Lang (at 1) "en" xs]),
    ("a link", \xs -> [Link (at 1) "https://example.com/" xs], id),
    kept "a distributed phrase" (\xs -> [Distribute (at 1) (AkiZw 5) xs]),
    kept "the box of a regex style" (\xs -> [Boxed (at 1) (InlineBox BoxFit 1 Nothing) xs]),
    kept "two of them" (\xs -> [Lang (at 1) "en" [Distribute (at 1) (AkiZw 5) xs]])
  ]
  where
    kept name f = (name, f, f)

heading :: Int -> HeadingAttrs -> [Inline] -> Block
heading n attrs = Block (at n) (Just "h") Nothing . Heading 1 attrs

reference :: Int -> Block
reference n = Block (at n) Nothing Nothing (Paragraph Nothing [Ref (at n) RefTitle "h"])

codesAt :: [Diagnostic] -> [(DiagnosticCode, Severity, Int)]
codesAt ds = [(diagCode d, diagSeverity d, spanStart (diagSpan d)) | d <- ds]

tests :: TestTree
tests =
  testGroup
    "titles copied to other places"
    [ testCase "root ADR 0857 I2: the copies of a heading, of a short title and of a caption have no mark, whatever is around it" $ do
        let marks =
              [(name, f 50) | (name, f) <- notes]
                <> [ ("an index mark", IndexMark (at 50) (IndexEntry [[text "語"]] ["ご"] IndexPoint)),
                     ("a channel item", ChannelItem (at 50) (ChannelItemData "terms" Nothing Nothing []))
                   ]
        forM_ [(m, w) | m <- marks, w <- wrappers] $ \((what, mark), (around, wrap, copied)) -> do
          let written = text "題" : wrap [text "語", mark]
              expected = text "題" : copied [text "語"]
              name = what <> " in " <> around
              copiesOf bs = let (book, _) = run (bs <> [reference 90]) in (map teTitle (bookToc book), ltTitle <$> Map.lookup "h" (bookLabels book))
              code = Code Nothing Nothing Nothing Nothing (Just written) False [] False
              table = (plainTable [AlignDefault] [[text "頭"]] []) {tableCaption = Just written}
          assertEqual name ([expected], Just expected) (copiesOf [heading 10 noHeadingAttrs written])
          assertEqual (name <> ", @toc-title") ([expected], Just expected) (copiesOf [heading 10 noHeadingAttrs {haTocTitle = Just written} [text "長い題"]])
          assertEqual (name <> ", code") ([], Just expected) (copiesOf [Block (at 10) (Just "h") Nothing (CodeBlock code)])
          assertEqual (name <> ", table") ([], Just expected) (copiesOf [Block (at 10) (Just "h") Nothing (TableBlock table)]),
      testCase "root ADR 0857 I2: a mark in the base of a ruby is dropped and the base stays" $
        forM_ notes $ \(name, note) -> do
          let ruby base = Ruby (at 1) () (RubyAnnotation base "だい" Nothing defaultRubyOptions)
              (book, _) = run [heading 10 noHeadingAttrs [ruby [text "題", note 50]]]
          assertEqual name [[ruby [text "題"]]] (map teTitle (bookToc book)),
      testCase "root ADR 0857 I4: [ref-title] and @toc leave the numbers of the notes" $
        forM_ (zip [0 :: Int ..] notes) $ \(channel, (name, note)) -> do
          let written = [heading 10 noHeadingAttrs [text "題", note 50], Block (at 20) Nothing Nothing (Paragraph Nothing [note 60])]
              toc = Block (at 5) Nothing Nothing (ChannelOutput (TocOutput 2))
              numbered bs = [(sp, n) | d <- bookDocs (fst (run bs)), (sp, n, _) <- notesOf d]
              notesOf = case channel of
                0 -> documentNotes
                1 -> \(Document _ bs) -> [(sp, n, []) | Block _ _ _ body <- bs, (sp, n) <- sidenotesOf body]
                _ -> documentEndnotes
              sidenotesOf = \case
                Heading _ _ is -> sides is
                Paragraph _ is -> sides is
                _ -> []
              sides is = [(sp, n) | (_, sp, n, _) <- inlineSidenotes is]
          assertEqual name [(at 50, 1), (at 60, 2)] (numbered written)
          assertEqual name (numbered written) (numbered (toc : take 1 written <> [reference 15, reference 16] <> drop 1 written)),
      testCase "root ADR 0857 I2: a title of notes alone, whatever is around them, is no title" $
        forM_ [(n, w) | n <- notes, w <- wrappers] $ \((what, note), (around, wrap, _)) ->
          forM_ [[], [text " 　"]] $ \space -> do
            let (book, ds) = run [heading 10 noHeadingAttrs (wrap (space <> [note 50])), reference 90]
                name = what <> " in " <> around
            assertEqual name [[]] (map teTitle (bookToc book))
            assertEqual name [(DiagnosticCode "G04006", Error, 90)] (codesAt ds),
      testCase "root ADR 0857 I3: a title without a mark is copied as it is, an empty one too" $
        forM_ [[text "題"], [text ""], [Lang (at 1) "en" []]] $ \title -> do
          let (book, ds) = run [heading 10 noHeadingAttrs title, reference 90]
          map teTitle (bookToc book) @?= [title]
          codesAt ds @?= [],
      -- a link has no notes (G02128), so none is around these
      testCase "root ADR 0857 I5: one G04107 at each note of a short title, whatever is around it, with @toc or without it" $
        forM_ [(n, w, t) | n <- notes, w@(name, _, _) <- wrappers, name /= "a link", t <- [[], [Block (at 5) Nothing Nothing (ChannelOutput (TocOutput 2))]]] $ \((what, note), (around, wrap, _), toc) -> do
          let warned is = codesAt (snd (run (toc <> [heading 10 noHeadingAttrs {haTocTitle = Just is} [text "題", note 70]])))
              name = what <> " in " <> around
          assertEqual name [] (warned [text "短い題"])
          assertEqual name [(DiagnosticCode "G04107", Warning, 50)] (warned (text "短い題" : wrap [note 50]))
          assertEqual name [(DiagnosticCode "G04107", Warning, 50), (DiagnosticCode "G04107", Warning, 55)] (warned (wrap [note 50] <> wrap [note 55])),
      testCase "root ADR 0857 I5: a note in the body of a note of a short title has its own G04107" $
        codesAt (snd (run [heading 10 noHeadingAttrs {haTocTitle = Just [text "短い題", Note (at 50) 0 Nothing (noteBody (at 50) [Sidenote (at 51) 0 Nothing (noteBody (at 51) [text "注"])])]} [text "題"]]))
          @?= [(DiagnosticCode "G04107", Warning, 50), (DiagnosticCode "G04107", Warning, 51)],
      testCase "root ADR 0857 I2, I4, I5: a citation a style makes a note of is one note, in no copy, and warned of in a short title" $ do
        let style = emptyBibliographyStyle {bsCitationMode = Just "note"} :: BibliographyStyle Int
            cite n = Cite (at n) [CiteItem "a" Nothing [] []]
            cited attrs is = assemble config (\_ _ _ -> Right "") (prepareBibliographyNotes style [Document (FileId 0) [heading 10 attrs is, reference 90]])
            (book, ds) = cited noHeadingAttrs [text "題", cite 50]
            (short, shortDs) = cited noHeadingAttrs {haTocTitle = Just [text "短い題", cite 50]} [text "題"]
        map teTitle (bookToc book) @?= [[text "題"]]
        [n | d <- bookDocs book, (_, n, _) <- documentNotes d] @?= [1]
        codesAt ds @?= []
        map teTitle (bookToc short) @?= [[text "短い題"]]
        codesAt shortDs @?= [(DiagnosticCode "G04107", Warning, 50)]
    ]
