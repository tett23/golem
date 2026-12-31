-- | The body of @toc (root ADR 0850).
module TocSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.List (sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Assemble.Toc (isTocEntry)
import Golem.Doc.IR
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

cfg :: AssembleConfig
cfg = AssembleConfig (Map.fromList [(1, "第{n}章")]) "図{n}" Map.empty NumberPerFile [] "リスト{n}" "表{n}" Map.empty 16 NumberPerChapter theorems "({n})"
  where
    theorems = Map.fromList [("theorem", TheoremSpec {thsCounter = "theorem", thsNumbered = True, thsNumber = "{n}", thsNameStyle = "strong", thsQed = False})]

sp :: Int -> SrcSpan
sp s = mkSpan (FileId 1) s (s + 1)

noEval :: DocValues -> SrcSpan -> DeferredExpr -> Either Diagnostic Text
noEval _ _ _ = Right ""

run :: [Block] -> (Book, [Diagnostic])
run bs = assemble cfg noEval [Document (FileId 1) bs]

codeOf :: Diagnostic -> Text
codeOf d = let DiagnosticCode c = diagCode d in c

codes :: [Diagnostic] -> [Text]
codes = map codeOf

at :: Int -> BlockBody -> Block
at s = Block (sp s) Nothing Nothing

para :: Int -> [Inline] -> Block
para s is = at s (Paragraph Nothing is)

tocBlock :: Int -> NonEmpty Block -> Block
tocBlock d held = at 0 (TocBlock d held)

automatic :: Int -> Block
automatic d = at 0 (ChannelOutput (TocOutput d))

-- | How the body refers to a heading.
data Shown = Unlabelled | Forgotten | ByNumber | ByTitle | ByPageInStyle
  deriving stock (Eq, Show, Enum, Bounded)

data Head = Head {hdLevel :: Int, hdNoToc :: Bool, hdShown :: Shown}
  deriving stock (Eq, Show)

allHeads :: [Head]
allHeads = Head <$> [1, 2, 3] <*> [False, True] <*> [minBound .. maxBound]

label :: Int -> Text
label i = "h" <> T.pack (show i)

headingAt :: Int -> Head -> Block
headingAt i h = (at (100 * i) (Heading (hdLevel h) noHeadingAttrs {haNoToc = hdNoToc h} [Text (sp (100 * i + 1)) "見出し"])) {blockLabel = if hdShown h == Unlabelled then Nothing else Just (label i)}

-- | A paragraph of the body for the headings, one after the other.
bodyOf :: [(Int, Head)] -> NonEmpty Block
bodyOf hs = para 1 [Text (sp 2) "目次"] :| [para (10 + i) (refs i (hdShown h)) | (i, h) <- hs]
  where
    refs i = \case
      Unlabelled -> [Text (sp 3) "名前のない見出し"]
      Forgotten -> [Text (sp 3) "忘れた見出し"]
      ByNumber -> [Ref (sp 4) RefNumber (label i)]
      ByTitle -> [Ref (sp 5) RefTitle (label i)]
      ByPageInStyle -> [CharStyle (sp 6) "strong" [Ref (sp 7) RefPage (label i)]]

booksUpTo :: Int -> [[(Int, Head)]]
booksUpTo n = concatMap (\k -> map (zip [1 ..]) (replicateM k allHeads)) [0 .. n]

tests :: TestTree
tests =
  testGroup
    "a table of contents set by hand (root ADR 0850)"
    [ testCase "root ADR 0850 I2 I3: G04018 once at each heading the list without a body has and the body does not show, every book of up to 3 headings" $
        forM_ ([(2, hs) | hs <- booksUpTo 3] <> [(d, hs) | d <- [1, 3], hs <- booksUpTo 2]) $ \(d, hs) -> do
          let heads = [headingAt i h | (i, h) <- hs]
              listed = [teSpan e | e <- bookToc (fst (run (automatic d : heads))), teLevel e <= d]
              shown = [sp (100 * i) | (i, h) <- hs, hdShown h `elem` [ByTitle, ByPageInStyle]]
              found = [diagSpan w | w <- snd (run (tocBlock d (bodyOf hs) : heads)), codeOf w == "G04018"]
          assertEqual (show (d, hs)) [s | s <- listed, s `notElem` shown] found,
      testCase "root ADR 0850 I2: a book without headings and a body of a paragraph give no warning" $
        codes (snd (run [tocBlock 2 (bodyOf [])])) @?= [],
      testCase "root ADR 0850 I2: the same heading twice gives no warning" $ do
        let h = headingAt 1 (Head 1 False ByTitle)
            twice = para 10 [Ref (sp 11) RefTitle "h1", Ref (sp 12) RefTitle "h1"]
        codes (snd (run [tocBlock 2 (twice :| [twice {blockSpan = sp 20}]), h])) @?= [],
      testCase "root ADR 0850 I2: with depth=2 a forgotten heading of level 2 is warned of, one of level 3 is not" $ do
        let hs = [(1, Head 1 False ByTitle), (2, Head 2 False Forgotten), (3, Head 3 False Forgotten)]
        [diagSpan d | d <- snd (run (tocBlock 2 (bodyOf hs) : [headingAt i h | (i, h) <- hs]))] @?= [sp 200],
      testCase "root ADR 0850 I2: the warning is at the heading, related to @toc, and says how to refer to it" $ do
        let warnings shown = snd (run (tocBlock 2 (bodyOf [(1, Head 1 False shown)]) : [headingAt 1 (Head 1 False shown)]))
            parts d = (codeOf d, diagSeverity d, diagSpan d, diagRelated d)
            expected = ("G04018", Warning, sp 100, [(sp 0, "本体のある @toc")])
        map parts (warnings Forgotten) @?= [expected]
        map parts (warnings Unlabelled) @?= [expected]
        assertBool "the label" (all (("[ref-title h1]" `T.isInfixOf`) . diagMessage) (warnings Forgotten))
        assertBool "the attribute" (all (("@label" `T.isInfixOf`) . diagMessage) (warnings Unlabelled)),
      testCase "root ADR 0850 I5: the headings, the depth and the count of @toc are those of the list without a body" $ do
        let hs = [headingAt 1 (Head 1 False ByTitle), headingAt 2 (Head 2 False ByTitle)]
            held = bodyOf [(1, Head 1 False ByTitle), (2, Head 2 False ByTitle)]
            (byHand, _) = run (tocBlock 1 held : hs)
            (made, _) = run (automatic 1 : hs)
        bookToc byHand @?= bookToc made
        bookTocDepth byHand @?= bookTocDepth made
        bookDocs (automaticToc byHand) @?= bookDocs made
        codes (snd (run (tocBlock 1 held : hs <> [(automatic 2) {blockSpan = sp 900}]))) @?= ["G04002"],
      testCase "root ADR 0850 I4: a body of blank lines that are all dropped leaves none, and the list of the other outputs stays" $ do
        let (book, ds) = run [tocBlock 2 (at 30 (BlankLines 16) :| [])]
        codes ds @?= ["G04011"]
        map blockBody (concatMap docBlocks (bookDocs book)) @?= [TocBlock 2 (at 30 (BlankLines 0) :| [])]
        bookDocs (automaticToc book) @?= bookDocs (fst (run [automatic 2])),
      testCase "root ADR 0850 I7: each thing the body cannot hold is G04017 once, at its place" $
        forM_ forbidden $ \(name, b, place) -> do
          let found = snd (run [tocBlock 2 (para 1 [Text (sp 2) "目次"] :| [b])])
          assertEqual name [("G04017", Error, sp place)] [(codeOf d, diagSeverity d, diagSpan d) | d <- found, diagSeverity d == Error],
      testCase "root ADR 0850 I7: they are found in a list, a table and a character style too" $ do
        let note = Note (sp 60) 1 Nothing [para 61 [Text (sp 62) "注"]]
            cell = at 40 (TableBlock (plainTable [AlignDefault] [[Text (sp 41) "a"]] [[[CharStyle (sp 42) "strong" [note]]]]))
        [diagSpan d | d <- snd (run [tocBlock 2 (at 30 (BulletList [ListItem Nothing [cell]]) :| [])]), codeOf d == "G04017"] @?= [sp 60],
      testCase "root ADR 0850 I7: a heading and a note in the body are two errors" $ do
        let note = para 40 [Note (sp 41) 1 Nothing [para 42 [Text (sp 43) "注"]]]
        sort [diagSpan d | d <- snd (run [tocBlock 2 (at 30 (Heading 1 noHeadingAttrs [Text (sp 31) "章"]) :| [note])]), diagSeverity d == Error] @?= [sp 30, sp 41],
      testCase "root ADR 0850 I7: a figure, a table, a code block and a formula without a number are not errors" $
        forM_ [figure True, captioned True, code True, formula False] $ \b ->
          codes (snd (run [tocBlock 2 (at 30 b :| [])])) @?= [],
      testCase "root ADR 0850 I6: an entry is a paragraph at the top of the body with [ref-title] or [ref-page]" $
        map
          isTocEntry
          [ para 1 [Ref (sp 2) RefTitle "a"],
            para 1 [CharStyle (sp 2) "strong" [Resolved (sp 3) RefTitle "a" []], Ref (sp 4) RefPage "a"],
            para 1 [Ref (sp 2) RefNumber "a"],
            para 1 [Text (sp 2) "扉"],
            at 1 (BulletList [ListItem Nothing [para 2 [Ref (sp 3) RefTitle "a"]]])
          ]
          @?= [True, True, False, False, False]
    ]
  where
    figure noNumber = FigureBlock (Figure (FigureFile "a.png") Nothing "alt" Nothing Nothing [] Nothing False noNumber Nothing noPlacement)
    captioned noNumber = TableBlock (plainTable [AlignDefault] [[Text (sp 31) "a"]] []) {tableCaption = Just [Text (sp 32) "表題"], tableNoNumber = noNumber}
    code noNumber = CodeBlock (Code Nothing Nothing Nothing Nothing (Just [Text (sp 31) "例"]) False [] noNumber)
    formula numbered = MathBlock (MathBlockBody "x" "equation" [mathRow numbered])
    mathRow numbered = MathRow {mathRowSpan = sp 33, mathRowSource = "x", mathRowCells = [], mathRowNumbered = numbered, mathRowTag = Nothing, mathRowLabel = Nothing}
    text = [Text (sp 34) "文"]
    inline i = para 30 [CharStyle (sp 31) "strong" [i]]
    -- the name, the block, and where the error is
    forbidden =
      [ ("見出し", at 30 (Heading 1 noHeadingAttrs text), 30),
        ("@label", (para 30 text) {blockLabel = Just "x"}, 30),
        ("@toc", at 30 (ChannelOutput (TocOutput 2)), 30),
        ("本体のある @toc", at 30 (TocBlock 2 (para 40 text :| [])), 30),
        ("@index", at 30 (ChannelOutput IndexOutput), 30),
        ("@bibliography", at 30 (ChannelOutput BibliographyOutput), 30),
        ("@channel", at 30 (ChannelOutput (CustomOutput "memo" Nothing)), 30),
        ("図版", at 30 (figure False), 30),
        ("表", at 30 (captioned False), 30),
        ("コードブロック", at 30 (code False), 30),
        ("数式", at 30 (formula True), 30),
        ("定理", at 30 (TheoremBlock (styleNamed "theorem") (TheoremHead (Just (TheoremTitle "定理" Nothing)) False) text), 30),
        ("脚注", inline (Note (sp 50) 1 Nothing [para 51 text]), 50),
        ("傍注", inline (Sidenote (sp 50) 1 Nothing [para 51 text]), 50),
        ("後注", inline (Endnote (sp 50) 1 Nothing [para 51 text]), 50),
        ("索引の印", inline (IndexMark (sp 50) (IndexEntry [text] [] IndexPoint)), 50),
        ("引用", inline (Cite (sp 50) [CiteItem "k" Nothing [] []]), 50),
        ("チャネルの項目", inline (ChannelItem (sp 50) (ChannelItemData "memo" Nothing Nothing text)), 50)
      ]
