-- | The markup in the terms of the index (root ADR 0789).
module IndexMarkupSpec (tests) where

import Control.Monad (forM_)
import Data.List (permutations)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Assemble
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.IR
import Golem.Doc.Made (withoutPlaces)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

cfg :: AssembleConfig
cfg = AssembleConfig Map.empty "図{n}" Map.empty NumberPerFile [] "リスト{n}" "表{n}" Map.empty 16 NumberPerChapter Map.empty "({chapter}.{n})"

sp :: Int -> SrcSpan
sp s = mkSpan (FileId 1) s (s + 1)

-- | A mark at a place, whose terms are built with the span of the place.
mark :: Int -> [SrcSpan -> [Inline]] -> [Text] -> IndexKind -> Inline
mark s terms readings = IndexMark (sp s) . IndexEntry (map ($ sp s) terms) readings

plain, upright, tcy, strong :: SrcSpan -> [Inline]
plain s = [Text s "SM"]
upright s = [Upright s "SM"]
tcy s = [Tcy s (TcyLiteral "SM")]
strong s = [CharStyle s "strong" [Text s "SM"]]

-- | The same marks with their terms made text.
flat :: Inline -> Inline
flat = \case
  IndexMark s e -> IndexMark s e {ieTerms = [[Text s (foldMap inlineText t)] | t <- ieTerms e]}
  i -> i

assembled :: [Inline] -> (Book, [(Text, Int)])
assembled marks =
  let docs = [Document (FileId 1) [Block (sp 0) Nothing Nothing (Paragraph Nothing marks), Block (sp 1000) Nothing Nothing (ChannelOutput IndexOutput)]]
      (book, ds) = assemble cfg (\_ _ _ -> Right "") docs
   in (book, [(c, spanStart (diagSpan d)) | d <- ds, let DiagnosticCode c = diagCode d])

groups :: [Inline] -> [IndexGroup]
groups = concatMap isGroups . concatMap snd . bookIndexes . fst . assembled

-- | The terms as shown, without the places of the source.
looks :: [Inline] -> [[[Inline]]]
looks marks = [map (withoutPlaces . itInlines) (igTerms g) | g <- groups marks]

at0 :: (SrcSpan -> [Inline]) -> [Inline]
at0 f = withoutPlaces (f (sp 0))

tests :: TestTree
tests =
  testGroup
    "markup in the terms of the index"
    [ testCase "root ADR 0789 I1: keep entries and order without markup" $ do
        let marks =
              [ mark 1 [strong] ["えすえむ"] IndexPoint,
                mark 2 [\s -> [Text s "店"]] ["みせ"] IndexPoint,
                mark 3 [\s -> [Text s "店"], \s -> upright s <> [Text s "の店"]] ["みせ", "えすえむのみせ"] IndexPoint,
                mark 4 [plain] ["えすえむ"] IndexRangeBegin,
                mark 5 [upright] ["えすえむ"] IndexRangeEnd,
                mark 6 [tcy] ["さど"] IndexPoint,
                mark 7 [\s -> [Text s "縄"]] ["なわ"] (IndexSee SeeAuto ["SM"])
              ]
            shape ms =
              [ [(map itText (igTerms g), igReadings g, igLocators g, [(k, map itText ts) | (k, ts) <- igSee g]) | g <- isGroups s]
              | (_, sections) <- bookIndexes (fst (assembled ms)),
                s <- sections
              ]
            headings ms = [isHeading s | (_, sections) <- bookIndexes (fst (assembled ms)), s <- sections]
        length (concat (shape marks)) @?= 5
        shape marks @?= shape (map flat marks)
        headings marks @?= headings (map flat marks),
      testCase "root ADR 0789 I2: take the look of the first marked-up term" $ do
        looks [mark 1 [upright] ["え"] IndexPoint] @?= [[at0 upright]]
        looks [mark 1 [plain] ["え"] IndexPoint] @?= [[at0 plain]]
        forM_ (permutations [plain, upright, tcy, strong]) $ \order ->
          looks [mark i [t] ["え"] IndexPoint | (i, t) <- zip [1 ..] order]
            @?= [[at0 (firstOf [t | t <- order, at0 t /= at0 plain])]]
        -- the look is that of the whole mark
        looks [mark 1 [upright, plain] ["え", "え"] IndexPoint, mark 2 [plain, tcy] ["え", "え"] IndexPoint] @?= [[at0 upright, at0 plain]]
        -- a term split into two texts has no markup
        looks [mark 1 [\s -> [Text s "S", Text s "M"]] ["え"] IndexPoint, mark 2 [tcy] ["え"] IndexPoint] @?= [[at0 tcy]],
      testCase "root ADR 0789 I3: warn once of different looks" $ do
        let found ms = [d | d@("G04106", _) <- snd (assembled ms)]
            marks ts = [mark i [t] ["え"] IndexPoint | (i, t) <- zip [1 ..] ts]
        found (marks [plain, plain]) @?= []
        found (marks [plain, upright, plain, upright]) @?= []
        found (marks [plain, upright, plain, tcy]) @?= [("G04106", 4)]
        found (marks [upright, tcy, strong, tcy]) @?= [("G04106", 2)]
        -- another reading is another entry
        found [mark 1 [upright] ["え"] IndexPoint, mark 2 [tcy] ["さ"] IndexPoint] @?= []
        -- the same text in other pieces, and a comment of the proof, are no other look
        let pieces ts s = [Text s t | t <- ts] <> upright s
        found [mark 1 [pieces ["a", "/", "b"]] ["え"] IndexPoint, mark 2 [pieces ["a/b"]] ["え"] IndexPoint] @?= []
        found [mark 1 [\s -> plain s <> [ProofComment s "確認"]] ["え"] IndexPoint, mark 2 [upright] ["え"] IndexPoint] @?= []
        -- one for each entry
        found [mark 1 [upright] ["え"] IndexPoint, mark 2 [upright] ["さ"] IndexPoint, mark 3 [tcy] ["え"] IndexPoint, mark 4 [tcy] ["さ"] IndexPoint] @?= [("G04106", 3), ("G04106", 4)],
      testCase "root ADR 0789 I4: show a reference as its target" $ do
        let target = mark 1 [upright] ["え"] IndexPoint
            sub = mark 2 [upright, strong] ["え", "え"] IndexPoint
            shown hasPages kind to =
              [ withoutPlaces (indexReferences hasPages (igSee g))
              | g <- groups [target, sub, mark 3 [\s -> [Text s "縄"]] ["なわ"] (IndexSee kind to)],
                map itText (igTerms g) == ["縄"]
              ]
            text = Text (sp 0)
        forM_ [(SeeAuto, False, "を見よ"), (SeeAuto, True, "をも見よ"), (SeeOnly, True, "を見よ"), (SeeAlso, False, "をも見よ")] $ \(kind, hasPages, word) -> do
          shown hasPages kind ["SM"] @?= [withoutPlaces ([text "（"] <> upright (sp 0) <> [text (word <> "）")])]
          shown hasPages kind ["SM", "SM"] @?= [withoutPlaces ([text "（"] <> upright (sp 0) <> [text "："] <> strong (sp 0) <> [text (word <> "）")])]
    ]
  where
    firstOf = \case
      x : _ -> x
      [] -> plain
