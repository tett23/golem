-- | The nodes at one place in the manuscript, told apart by their order there (root ADR 0810).
module SamePlaceSpec (tests) where

import Control.Monad (forM_, replicateM)
import Control.Monad.State.Strict (evalState, state)
import Data.Bifunctor (first)
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Doc.IR
import Golem.Doc.Made (Placed, traversePlaced, traverseSpans, withoutPlaces)
import Golem.DocGen (genDocument)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

cfg :: AssembleConfig
cfg = AssembleConfig Map.empty "図{n}" Map.empty NumberPerFile [] "リスト{n}" "表{n}" Map.empty 16 NumberPerChapter theorems "({n})"
  where
    theorems = Map.fromList [("numbered", TheoremSpec "numbered" True "{n}" "" False), ("bare", TheoremSpec "bare" False "{n}" "" False)]

sp :: Int -> SrcSpan
sp s = mkSpan (FileId 1) s (s + 1)

-- | The elements of the small documents.
data Element
  = ChapterHeading
  | BareHeading
  | Fig
  | BareFig
  | Listing
  | BareListing
  | CaptionedTable
  | PlainTable
  | BareTable
  | Theorem
  | BareTheorem
  | Row
  | TaggedRow
  | BareRow
  | Toc
  | Index
  | MarkInText
  | MarkInNote
  | Item
  | LabelledNote
  | BareNote
  deriving stock (Eq, Show, Enum, Bounded)

-- | The element at a place, and with a name of its own for its label.
block :: (Int, (Element, Int)) -> Block
block (i, (e, s)) = Block (if inParagraph then sp (100 + i) else sp s) Nothing Nothing $ case e of
  ChapterHeading -> Heading 1 noHeadingAttrs [text]
  BareHeading -> Heading 1 noHeadingAttrs {haNoNumber = True} [text]
  Fig -> figure False
  BareFig -> figure True
  Listing -> CodeBlock (Code Nothing Nothing Nothing Nothing (Just [text]) False [] False)
  BareListing -> CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [] False)
  CaptionedTable -> table (Just [text]) False
  PlainTable -> table Nothing False
  BareTable -> table (Just [text]) True
  Theorem -> TheoremBlock "numbered" (TheoremHead (Just (TheoremTitle "定理" Nothing)) False) [text]
  BareTheorem -> TheoremBlock "bare" (TheoremHead (Just (TheoremTitle "証明" Nothing)) False) [text]
  Row -> formula True Nothing
  TaggedRow -> formula True (Just "甲")
  BareRow -> formula False Nothing
  Toc -> ChannelOutput (TocOutput 2)
  Index -> ChannelOutput IndexOutput
  MarkInText -> Paragraph Nothing [mark]
  MarkInNote -> Paragraph Nothing [Note (sp (200 + i)) 1 Nothing [Block (sp (300 + i)) Nothing Nothing (Paragraph Nothing [mark])]]
  Item -> Paragraph Nothing [ChannelItem (sp s) (ChannelItemData "terms" Nothing Nothing [text])]
  LabelledNote -> Paragraph Nothing [Note (sp s) 1 (Just ("n" <> T.pack (show i))) []]
  BareNote -> Paragraph Nothing [Note (sp s) 1 Nothing []]
  where
    inParagraph = e `elem` [Row, TaggedRow, BareRow, MarkInText, MarkInNote, Item, LabelledNote, BareNote]
    text = Text (sp s) "甲"
    figure noNumber = FigureBlock (Figure (FigureFile "a.png") Nothing "alt" Nothing Nothing [] Nothing False noNumber Nothing noPlacement)
    table cap noNumber = TableBlock (plainTable [AlignDefault] [[text]] []) {tableCaption = cap, tableNoNumber = noNumber}
    formula numbered tag = MathBlock (MathBlockBody "x" "" [MathRow (sp s) "x" [MathAtom "x"] numbered tag Nothing])
    mark = IndexMark (sp s) (IndexEntry [[text]] ["こう"] IndexPoint)

document :: [(Element, Int)] -> Document
document es = Document (FileId 1) (zipWith (curry block) [0 ..] es)

-- | The spans of the nodes the book finds by their places, in the order of the documents.
placesOf :: [Document] -> [(Placed, SrcSpan)]
placesOf = concatMap (getConst . traversePlaced (\p s -> Const [(p, s)]))

-- | The documents with a range of its own for each of those nodes.
apart :: [Document] -> [Document]
apart docs = evalState (traverse (traversePlaced (\_ s -> state $ \i -> (mkSpan (spanFile s) i (i + 1), i + 10))) docs) 1000

-- | Random documents whose nodes are at a few places.
genCrowded :: Gen [Document]
genCrowded = do
  docs <- Gen.list (Range.linear 0 3) genDocument
  width <- Gen.int (Range.linear 1 8)
  let crowd s = Identity (mkSpan (FileId 1) (spanStart s `mod` width) (spanStart s `mod` width + 1))
      crowded = map (runIdentity . traverseSpans crowd) docs
  twice <- Gen.bool
  pure (if twice then crowded <> crowded else crowded)

{- | What a book says of its nodes: the documents, which have the numbers of
theorems and formulas in them, the numbers of the others, the entries of the
contents, of the indexes and of the channels. The first argument renames the
places of the nodes, and the names of the ids are left out, as are the places in
the documents (a theorem without a number becomes a paragraph).
-}
said :: (SrcSpan -> SrcSpan) -> Book -> ([Document], [(SrcSpan, (Maybe Text, [Inline]))], [(SrcSpan, Text)], [(SrcSpan, Maybe Text, [Inline])], [(SrcSpan, [([IndexTerm], [IndexLocator])])], [(SrcSpan, [(Maybe Text, [SrcSpan])])])
said r b =
  ( map (runIdentity . traverseSpans (const (Identity (sp 0)))) (bookDocs b),
    renamed [(s, (hiNumberText h, withoutPlaces (hiTitle h))) | (s, h) <- Map.toList (bookHeadings b)],
    concat [renamed (Map.toList (m b)) | m <- [bookFigures, bookListings, bookTables]],
    [(r (teSpan e), teNumber e, withoutPlaces (teTitle e)) | e <- bookToc b],
    [(r at, [(map plain (igTerms g), map locator (igLocators g)) | s <- sections, g <- isGroups s]) | ((_, at), sections) <- bookIndexes b],
    [(r at, [(ceKey e, map (r . snd) (ceLocations e)) | e <- entries]) | ((_, at), _, entries) <- bookChannels b]
  )
  where
    renamed xs = Map.toList (Map.fromList (map (first r) xs))
    plain t = t {itInlines = withoutPlaces (itInlines t)}
    locator = \case
      AtMark a -> AtMark (r <$> a)
      Between a c -> Between (r <$> a) (r <$> c)

-- | What the book of the documents told apart says, and what that of the documents with ranges of their own says.
bothSaid :: [Document] -> (Book, Book)
bothSaid docs = (book (tellApart docs), book (apart docs))
  where
    book = fst . assemble cfg (\_ _ _ -> Right "")

agrees :: [Document] -> Bool
agrees docs = said rename told == said id own
  where
    (told, own) = bothSaid docs
    names = Map.fromList (zip (map snd (placesOf (tellApart docs))) (map snd (placesOf (apart docs))))
    rename s = Map.findWithDefault s s names

-- | The orders of the elements of a document of one kind each at one place.
ordersOf :: [Element] -> [Int]
ordersOf es = [spanNth s | (_, s) <- placesOf (tellApart [document [(e, 1) | e <- es]])]

tests :: TestTree
tests =
  testGroup
    "nodes at one place (root ADR 0810)"
    [ testProperty "root ADR 0810 I4: no two nodes have the same range and order" $ property $ do
        docs <- forAll genCrowded
        let places = map snd (placesOf (tellApart docs))
        Map.size (Map.fromList (map (,()) places)) === length places,
      testProperty "root ADR 0810 I5: nothing but the order changes" $ property $ do
        docs <- forAll genCrowded
        map (runIdentity . traverseSpans (\s -> Identity s {spanNth = 0})) (tellApart docs) === docs,
      testProperty "root ADR 0810 I6: every order is 0 when no two nodes are at one range" $ property $ do
        docs <- forAll (apart <$> genCrowded)
        tellApart docs === docs,
      testProperty "root ADR 0810 I7, I8: random books say of each node what books with ranges of their own say" $ property $ do
        docs <- forAll genCrowded
        let (told, own) = bothSaid docs
            names = Map.fromList (zip (map snd (placesOf (tellApart docs))) (map snd (placesOf (apart docs))))
        said (\s -> Map.findWithDefault s s names) told === said id own,
      testCase "root ADR 0810 I7, I8: so does every document of up to three elements at two places" $ do
        let placed = [(e, s) | e <- [minBound .. maxBound], s <- [1, 2]]
        take 3 [es | k <- [0 .. 3], es <- replicateM k placed, not (agrees [document es])] @?= [],
      testCase "root ADR 0810 I4: every kind of element is told apart, whatever the kind of the other" $
        forM_ [minBound .. maxBound] $ \e -> do
          -- the block of a formula has a place of its own
          let own = filter (\(_, s) -> spanStart s == 1) (placesOf (tellApart [document [(e, 1), (Fig, 1), (e, 1)]]))
          map (spanNth . snd) own @?= [0, 1, 2],
      testCase "root ADR 0810: the order goes through the documents, and a book without chapters has none" $ do
        ordersOf [CaptionedTable, Listing] @?= [0, 1]
        map (spanNth . snd) (placesOf (tellApart [document [(Fig, 1)], document [(Fig, 1)]])) @?= [0, 1]
        tellApart [] @?= [],
      testGroup
        "root ADR 0810 I9: the ids of HTML"
        [ testCase "from the second of one name in a document, the name with its number" $ do
            let ids es = idsOf [document es]
            ids [(ChapterHeading, 1), (ChapterHeading, 2), (ChapterHeading, 1), (BareHeading, 1)] @?= ["h-1-1", "h-1-2", "h-1-1-2", "h-1-1-3"]
            ids [(MarkInText, 1), (Item, 1), (MarkInNote, 1), (Item, 1)] @?= ["i-1-1", "c-terms-1-1", "i-1-1-2", "c-terms-1-1-2"],
          testCase "a chapter listed twice has the same ids in both" $ do
            let doc = document [(ChapterHeading, 1), (ChapterHeading, 1)]
            idsOf [doc, doc] @?= ["h-1-1", "h-1-1-2", "h-1-1", "h-1-1-2"],
          testCase "headings of one start and two ends are at order 0, and their ids differ" $ do
            let docs = tellApart [Document (FileId 1) [heading (mkSpan (FileId 1) 1 e) Nothing | e <- [5, 6]]]
            map (spanNth . snd) (placesOf docs) @?= [0, 0]
            idsOf docs @?= ["h-1-1", "h-1-1-2"],
          testCase "the id of a label is the label, and takes no number" $
            idsOf [Document (FileId 1) [heading (sp 1) l | l <- [Nothing, Just "intro", Nothing]]] @?= ["h-1-1", "intro", "h-1-1-2"],
          testCase "an entry of the contents has the id of its heading" $ do
            let book = fst (assemble cfg (\_ _ _ -> Right "") (tellApart [document [(ChapterHeading, 1), (ChapterHeading, 1)]]))
            map teAnchor (bookToc book) @?= ["h-1-1", "h-1-1-2"]
            map (htmlIdAt book . teSpan) (bookToc book) @?= ["h-1-1", "h-1-1-2"]
        ]
    ]
  where
    heading s l = Block s l Nothing (Heading 1 noHeadingAttrs [])
    -- the ids of the headings, the marks and the items, in the order of the documents
    idsOf docs =
      let told = tellApart docs
          book = fst (assemble cfg (\_ _ _ -> Right "") told)
       in filter (/= "") (map (htmlIdAt book . snd) (placesOf told))
