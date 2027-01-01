{- | The initial rows of a drop cap (root ADR 0476) in free alignment, on
every small input: the placement ends, and puts them in one column wherever
a normal empty column holds them.
-}
module FreeInitialRowsSpec (freeInitialRowsTests) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp)
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import PaginateFixtures (breakingBefore)
import System.Timeout (timeout)
import Test.Tasty
import Test.Tasty.HUnit

-- | The flow that the paragraph of the drop cap comes in.
data Route
  = -- | a paragraph, its keep with the initial rows, as golem-typeset gives it
    Alone
  | -- | the first verse line of a stanza
    Verse
  | -- | a paragraph with a formula taller than the pitch: a stanza of its rows
    Tall
  | -- | a stanza of one verse line in a box
    BoxedVerse
  | -- | the first verse line of a stanza in a box with another paragraph
    BoxedVerses
  deriving stock (Eq, Show, Enum, Bounded)

-- | What is before the paragraph on its page.
data Control
  = NoControl
  | -- | @page-lines
    Adjusted Int
  | -- | another number of lines in the master frame of the next page
    NextMaster Int
  deriving stock (Eq, Show)

data Input = Input
  { inRoute :: Route,
    inColumns :: Int,
    inCapacity :: Int,
    inControl :: Control,
    -- | the plain lines before the paragraph
    inBefore :: Int,
    -- | the initial rows
    inHard :: Int,
    -- | the rows of the paragraph, the blank ones of the drop cap with them
    inRows :: Int,
    -- | the lines of the note of its first row
    inNote :: Int
  }
  deriving stock (Show)

inputs :: [Input]
inputs =
  [ Input route columns capacity control before hard (hard + more) note
  | route <- [minBound .. maxBound],
    columns <- [1, 2],
    capacity <- [2 .. 7],
    control <- [NoControl, Adjusted (-1), Adjusted 1, NextMaster (capacity - 1), NextMaster (capacity + 1)],
    before <- [0 .. 2],
    hard <- [1 .. 4],
    more <- [0 .. 3],
    note <- [0 .. 3]
  ]

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 0) i (i + 1)

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

pitch :: Sp
pitch = 10

grid :: Int -> Sp
grid n = fromIntegral n * pitch

-- | The rows of the paragraph, from id 10, the note at the first.
rowsOf :: Input -> [LineBox]
rowsOf i = [(line k) {lbNotes = [NoteBody (NoteId (spanAt 900) 0) (inNote i) | k == 10, inNote i > 0]} | k <- [10 .. 9 + inRows i]]

flowsOf :: Input -> [FlowAt Sp]
flowsOf i =
  [FParagraph defaultKeep (map line [0 .. inBefore i - 1]) | inBefore i > 0]
    <> case inControl i of
      NoControl -> []
      Adjusted n -> [FAdjustLines (spanAt 0) n]
      NextMaster n -> [FMaster n]
    <> case inRoute i of
      Alone -> [FParagraph withInitial (rowsOf i)]
      Verse -> [FStanza defaultKeep [rowsOf i, map line [100, 101]]]
      Tall -> [FStanza withInitial (map pure (rowsOf i))]
      BoxedVerse -> [FBoxed 200 pitch pitch [FStanza defaultKeep [rowsOf i]]]
      BoxedVerses -> [FBoxed 200 pitch pitch [FStanza defaultKeep [rowsOf i], FParagraph defaultKeep (map line [100, 101])]]
  where
    withInitial = Keep (max 2 (inHard i)) 2 False

-- | The pages with the initial rows given by the id of the first.
pagesWith :: Map Int (Int, SrcSpan) -> Input -> Either PhysicalFailure [PageOutAt Sp]
pagesWith hard i = paginatePhysical settings (flowsOf i)
  where
    settings =
      PhysicalSettings
        { physicalPagePitch = pitch,
          physicalFontSize = pitch,
          physicalCapacity = grid (inCapacity i),
          physicalMaxCapacity = grid (inCapacity i + 2),
          physicalSeparator = pitch,
          physicalColumns = ColumnSet (inColumns i) 0 0 0,
          physicalPitches = Map.empty,
          physicalFaces = Map.empty,
          physicalBoxPadding = Map.empty,
          physicalWrappedBefore = Map.empty,
          physicalHeadingBounds = Map.empty,
          physicalRetention = Nothing,
          physicalHeld = Set.empty,
          physicalAvoid = \_ _ _ _ -> [],
          physicalHardPrefixes = hard,
          physicalBreaking = breakingBefore
        }

hardOf :: Input -> Map Int (Int, SrcSpan)
hardOf i = Map.singleton 10 (inHard i, spanAt 10)

-- | The result, when it ends in a time far over what the smallest input takes on a loaded machine.
ended :: Input -> IO (Either PhysicalFailure [PageOutAt Sp])
ended i = timeout 20000000 (evaluate (length (show result))) >>= maybe (assertFailure (show i <> ": does not end")) (const (pure result))
  where
    result = pagesWith (hardOf i) i

-- | The column each line is in.
columnsOf :: [PageOutAt Sp] -> Map Int (Int, Int)
columnsOf pages = Map.fromList [(k, (poNumber p, poColumn p)) | p <- pages, (_, SLine k) <- poSlots p]

together :: Int -> [PageOutAt Sp] -> Bool
together hard pages = case [Map.lookup k (columnsOf pages) | k <- [10 .. 9 + hard]] of
  Just first : rest -> all (== Just first) rest
  _ -> False

-- | The lines of the columns that the pages gone on to have, when nothing else is in them.
laterCapacity :: Input -> Int
laterCapacity i = case inControl i of
  NextMaster n -> n
  _ -> inCapacity i

-- | The lines that the sides of the box take.
boxExtent :: Input -> Int
boxExtent i = if inRoute i `elem` [BoxedVerse, BoxedVerses] then 2 else 0

-- | The lines that the initial rows take, with their note and the sides of their box.
initialExtent :: Input -> Int
initialExtent i = inHard i + (if inNote i > 0 then inNote i + 1 else 0) + boxExtent i

-- | The lines that the first row takes, with the first line of its note and the sides of its box.
rowExtent :: Input -> Int
rowExtent i = 1 + (if inNote i > 0 then 2 else 0) + boxExtent i

placedAt :: Input -> IO [Maybe (Int, Int)]
placedAt i = ended i >>= either (assertFailure . show) (\pages -> pure [Map.lookup k (columnsOf pages) | k <- [10 .. 9 + inRows i]])

freeInitialRowsTests :: TestTree
freeInitialRowsTests =
  testGroup
    "the initial rows of a drop cap in free alignment (root ADR 0476)"
    ( [ testCase ("root ADR 0476 I1, I2, I3: every small input ends with the initial rows in one column, " <> show route) $
          forM_ [i | i <- inputs, inRoute i == route] $ \i ->
            ended i >>= \case
              Left failure@PhysicalPrefixTooTall {} -> assertBool (show i <> ": an empty column holds the initial rows: " <> show failure) (initialExtent i > laterCapacity i)
              -- a row alone that its column does not hold, drop cap or not
              Left failure -> assertBool (show i <> ": a column holds the first row: " <> show failure) (rowExtent i > min (inCapacity i) (laterCapacity i))
              Right pages -> do
                assertBool (show i <> ": the initial rows are not in one column: " <> show (columnsOf pages)) (together (inHard i) pages)
                assertBool (show i <> ": not every row is placed") (all (`Map.member` columnsOf pages) [10 .. 9 + inRows i])
      | route <- [minBound .. maxBound]
      ]
        <> [ testCase "root ADR 0476 I5: a paragraph without initial rows is placed as in a book that has none" $
               forM_ inputs $ \i ->
                 pagesWith (Map.singleton 5000 (inHard i, spanAt 10)) i @?= pagesWith Map.empty i,
             testCase "root ADR 0476 I1: a last row alone goes on when an empty column holds the initial rows only, and that is recorded" $
               forM_ [(Alone, 3), (Verse, 3), (BoxedVerse, 5), (BoxedVerses, 5)] $ \(route, capacity) -> do
                 let i = Input route 1 capacity NoControl 0 3 4 0
                 placed <- placedAt i
                 (route, placed) @?= (route, [Just (1, 0), Just (1, 0), Just (1, 0), Just (2, 0)])
                 pages <- either (assertFailure . show) pure (pagesWith (hardOf i) i)
                 assertBool (show (route, map poUnmet pages)) (route == BoxedVerse || ShortPart LastPart 10 2 1 `elem` concatMap poUnmet pages),
             testCase "root ADR 0476 I3: a shortened column sends on a paragraph that the next column holds whole" $
               forM_ [Verse, BoxedVerses] $ \route -> do
                 let i = Input route 1 (if route == Verse then 4 else 6) (Adjusted (-1)) 0 3 4 0
                 placed <- placedAt i
                 (route, placed) @?= (route, replicate 4 (Just (2, 0))),
             testCase "root ADR 0476 I3: a column made longer takes initial rows that a normal one does not hold" $
               forM_ [Alone, Verse] $ \route -> do
                 placed <- placedAt (Input route 1 2 (Adjusted 1) 0 3 4 0)
                 (route, placed) @?= (route, [Just (1, 0), Just (1, 0), Just (1, 0), Just (2, 0)]),
             testCase "root ADR 0476 I2: initial rows over the columns of the next master frame end as unplaceable" $
               forM_ [Alone, Verse] $ \route ->
                 ended (Input route 1 4 (NextMaster 2) 2 3 4 0) >>= (@?= Left (PhysicalPrefixTooTall (spanAt 10) 3)),
             testCase "root ADR 0476 I3: a paragraph goes whole to a longer column of the next master frame" $ do
               placed <- placedAt (Input Verse 2 3 (NextMaster 6) 3 3 4 0)
               placed @?= replicate 4 (Just (2, 0))
           ]
    )
