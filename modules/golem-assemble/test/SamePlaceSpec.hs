-- | The elements at the same place that the book cannot tell apart, G04015 and G04016 (root ADR 0810).
module SamePlaceSpec (tests) where

import Control.Monad (replicateM)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Doc.IR
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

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
  Listing -> CodeBlock (Code Nothing Nothing Nothing (Just [text]) False [] False)
  BareListing -> CodeBlock (Code Nothing Nothing Nothing Nothing False [] False)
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

-- | What an element counts as, by the table of the ADR; Nothing for one that is not counted.
counted :: Element -> Maybe (Text, Text)
counted = \case
  ChapterHeading -> Just ("G04015", "見出し")
  BareHeading -> Just ("G04015", "見出し")
  Fig -> Just ("G04015", "図版")
  Listing -> Just ("G04015", "コード")
  CaptionedTable -> Just ("G04015", "表")
  Theorem -> Just ("G04015", "定理")
  Row -> Just ("G04015", "式の行")
  Toc -> Just ("G04015", "一覧の出力")
  Index -> Just ("G04015", "一覧の出力")
  MarkInText -> Just ("G04016", marks)
  MarkInNote -> Just ("G04016", marks)
  Item -> Just ("G04016", marks)
  LabelledNote -> Just ("G04016", marks)
  _ -> Nothing
  where
    marks = "ページをたどる印（索引の印、チャンネルの項目、ラベル付きの注）"

expected :: [(Element, Int)] -> [(Text, SrcSpan, Text)]
expected es =
  sort
    [ (code, sp s, message code kind n)
    | (((code, kind), s), n) <- Map.toList (Map.fromListWith (+) [((c, s), 1 :: Int) | (e, s) <- es, Just c <- [counted e]]),
      n > 1
    ]
  where
    message code kind n
      | code == "G04016" = "同じ位置に、" <> kind <> "が " <> T.pack (show n) <> " 個あり、ページを区別できません"
      | otherwise = "同じ位置に" <> kind <> "が " <> T.pack (show n) <> " 個あり、番号、目次、一覧を区別できません。ブロックコマンドなら、一回の呼び出しで一つだけ返すように分けてください"

overlaps :: [Document] -> [Diagnostic]
overlaps docs = [d | d <- snd (assemble cfg (\_ _ _ -> Right "") docs), diagCode d `elem` map DiagnosticCode ["G04015", "G04016"]]

found :: [Document] -> [(Text, SrcSpan, Text)]
found docs = sort [(c, diagSpan d, diagMessage d) | d <- overlaps docs, let DiagnosticCode c = diagCode d]

document :: [(Element, Int)] -> Document
document es = Document (FileId 1) (zipWith (curry block) [0 ..] es)

tests :: TestTree
tests =
  testGroup
    "elements at the same place (root ADR 0810)"
    [ testCase "root ADR 0810 I1: one diagnostic for each kind and range, for every document of up to three elements at two places" $ do
        let placed = [(e, s) | e <- [minBound .. maxBound], s <- [1, 2]]
            wrong = [(es, found [document es]) | k <- [0 .. 3], es <- replicateM k placed, found [document es] /= expected es]
        take 3 wrong @?= [],
      testCase "root ADR 0810 I1: the elements of a chapter listed twice are at the same places" $ do
        let es = [(ChapterHeading, 1), (CaptionedTable, 2), (PlainTable, 3)]
        found [document es, document es] @?= expected (es <> es),
      testCase "root ADR 0810 I1: elements in containers count, but a figure of a frame, which has no number, does not" $ do
        let inQuote = Block (sp 50) Nothing Nothing . QuoteBlock
            inFrame = Block (sp 51) Nothing Nothing . FrameBlock "f"
            two e = zipWith (curry block) [0 ..] [(e, 1), (e, 1)]
            of' b = [c | (c, _, _) <- found [Document (FileId 1) [b]]]
        of' (inQuote (two Fig)) @?= ["G04015"]
        of' (inFrame (two Fig)) @?= []
        of' (inFrame (two MarkInText)) @?= ["G04016"],
      testCase "root ADR 0810 I2: S1 gives both as warnings, and prod makes only G04015 an error" $ do
        let ds = overlaps [document [(ChapterHeading, 1), (ChapterHeading, 1), (MarkInText, 2), (Item, 2)]]
            severities p = [(c, diagSeverity (adjustForProfile p d)) | d <- ds, let DiagnosticCode c = diagCode d]
        severities Dev @?= [("G04015", Warning), ("G04016", Warning)]
        severities Prod @?= [("G04015", Error), ("G04016", Warning)],
      testCase "root ADR 0810: the place is the range, with where it was made when the first element borrowed it" $ do
        let made = (sp 1) {spanMade = Borrowed (sp 90)}
            at s = Block s Nothing Nothing (Heading 1 noHeadingAttrs [])
            places b1 b2 = [(diagSpan d, map fst (diagRelated d)) | d <- overlaps [Document (FileId 1) [at b1, at b2]]]
        places made (sp 1) @?= [(sp 1, [sp 90])]
        places (sp 1) made @?= [(sp 1, [])]
    ]
