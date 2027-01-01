{- | The initial rows of a drop cap (root ADR 0476) in the grid placement,
on every small input: each way that leads to 'placeLines' ends, and puts
them in one column wherever a normal empty column holds them.
-}
module InitialRowsSpec (initialRowsTests) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Layout.Paginate
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import PaginateFixtures (breakingBefore)
import System.Timeout (timeout)
import Test.Tasty
import Test.Tasty.HUnit

-- | The flow that the paragraph of the drop cap comes in.
data Route
  = -- | a paragraph, its keep with the initial rows, as golem-typeset gives it
    Alone
  | -- | the paragraph beside a figure
    Beside
  | -- | the paragraph beside a figure left out of its column for the frames of wrap around
    LeftOut
  | -- | the first verse line of a stanza
    Verse
  deriving stock (Eq, Show, Enum, Bounded)

data Input = Input
  { inRoute :: Route,
    inColumns :: Int,
    inCapacity :: Int,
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
  [ Input route columns capacity before hard (hard + more) note
  | route <- [minBound .. maxBound],
    columns <- [1, 2],
    capacity <- [3 .. 7],
    before <- [0 .. 2],
    hard <- [1 .. 4],
    more <- [0 .. 4],
    note <- [0 .. capacity + 1]
  ]

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 0) i (i + 1)

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

-- | The rows of the paragraph, from id 10, the note at the first.
rowsOf :: Input -> [LineBox]
rowsOf i = [(line k) {lbNotes = [NoteBody (NoteId (spanAt 900) 0) (inNote i) | k == 10, inNote i > 0]} | k <- [10 .. 9 + inRows i]]

flowsOf :: Input -> [Flow]
flowsOf i =
  [FParagraph defaultKeep (map line [0 .. inBefore i - 1]) | inBefore i > 0]
    <> case inRoute i of
      Alone -> [FParagraph (Keep (max 2 (inHard i)) 2 False) (rowsOf i)]
      Beside -> [FWrapped 800 1 [] [] (rowsOf i)]
      LeftOut -> [FWrapped 800 (inCapacity i) [] [] (rowsOf i)]
      Verse -> [FStanza defaultKeep [rowsOf i, map line [100, 101]]]

-- | The pages with the initial rows given by the id of the first.
pagesWith :: Map Int (Int, SrcSpan) -> Input -> [Flow] -> [PageOut]
pagesWith hard i = paginateHardPrefixes breakingBefore hard avoid Set.empty 1000 1 (ColumnSet (inColumns i) 0 0 0) (inCapacity i)
  where
    avoid _ _ _ _ = [(inCapacity i - 1, inCapacity i) | inRoute i == LeftOut]

hardOf :: Input -> Map Int (Int, SrcSpan)
hardOf i = Map.singleton 10 (inHard i, spanAt 10)

-- | The pages, when they end in a time far over what the smallest input takes on a loaded machine.
ended :: Input -> [PageOut] -> IO [PageOut]
ended i pages = timeout 20000000 (evaluate (length (show pages))) >>= maybe (assertFailure (show i <> ": does not end")) (const (pure pages))

-- | The column each line is in.
columnsOf :: [PageOut] -> Map Int (Int, Int)
columnsOf pages = Map.fromList [(k, (poNumber p, poColumn p)) | p <- pages, (_, SLine k) <- poSlots p]

unplaceable :: [PageOut] -> Bool
unplaceable pages = or [True | p <- pages, UnplaceablePrefix {} <- poUnmet p]

together :: Int -> [PageOut] -> Bool
together hard pages = case [Map.lookup k (columnsOf pages) | k <- [10 .. 9 + hard]] of
  Just first : rest -> all (== Just first) rest
  _ -> False

initialRowsTests :: TestTree
initialRowsTests =
  testGroup
    "the initial rows of a drop cap in the grid (root ADR 0476)"
    ( [ testCase ("root ADR 0476 I1, I2, I3: every small input ends with the initial rows in one column, " <> show route) $
          forM_ [i | i <- inputs, inRoute i == route] $ \i -> do
            pages <- ended i (pagesWith (hardOf i) i (flowsOf i))
            let notes = if inNote i > 0 then inNote i + 1 else 0
                fits = inHard i + notes <= inCapacity i
            if unplaceable pages
              then assertBool (show i <> ": an empty column holds the initial rows") (not fits)
              else do
                assertBool (show i <> ": the initial rows are not in one column: " <> show pages) (together (inHard i) pages)
                assertBool (show i <> ": not every row is placed") (all (`Map.member` columnsOf pages) [10 .. 9 + inRows i])
      | route <- [minBound .. maxBound]
      ]
        <> [ testCase "root ADR 0476 I5: a paragraph without initial rows is placed as in a book that has none" $
               forM_ inputs $ \i ->
                 pagesWith (Map.singleton 5000 (inHard i, spanAt 10)) i (flowsOf i) @?= pagesWith Map.empty i (flowsOf i),
             testCase "root ADR 0476 I1: a last row alone goes on when an empty column holds the initial rows only, and that is recorded" $
               forM_ [Beside, LeftOut, Verse] $ \route -> do
                 let i = Input route 1 3 0 3 4 0
                 pages <- ended i (pagesWith (hardOf i) i (flowsOf i))
                 [Map.lookup k (columnsOf pages) | k <- [10 .. 13]] @?= [Just (1, 0), Just (1, 0), Just (1, 0), Just (2, 0)]
                 -- the stanza records its last verse line alone the same way
                 Set.fromList [u | p <- pages, u@ShortPart {} <- poUnmet p] @?= Set.singleton (ShortPart LastPart 10 2 1),
             testCase "root ADR 0476 I3: a shortened column sends on a paragraph that the next column holds whole" $
               forM_ [Beside, Verse] $ \route -> do
                 let i = Input route 1 4 0 3 4 0
                 pages <- ended i (pagesWith (hardOf i) i (FAdjustLines (spanAt 0) (-1) : flowsOf i))
                 [Map.lookup k (columnsOf pages) | k <- [10 .. 13]] @?= replicate 4 (Just (2, 0)),
             testCase "root ADR 0476 I3: a column made longer takes initial rows that a normal one does not hold" $
               forM_ [Alone, Beside, Verse] $ \route -> do
                 let i = Input route 1 2 0 3 4 0
                 pages <- ended i (pagesWith (hardOf i) i (FAdjustLines (spanAt 0) 1 : flowsOf i))
                 [Map.lookup k (columnsOf pages) | k <- [10 .. 13]] @?= [Just (1, 0), Just (1, 0), Just (1, 0), Just (2, 0)],
             testCase "root ADR 0476 I2: initial rows over the columns of the next master frame end as unplaceable" $
               forM_ [Alone, Beside, Verse] $ \route -> do
                 let i = Input route 1 4 2 3 4 0
                     (plain, paragraph) = splitAt 1 (flowsOf i)
                 pages <- ended i (pagesWith (hardOf i) i (plain <> [FMaster 2] <> paragraph))
                 assertBool (show pages) (unplaceable pages),
             testCase "root ADR 0476 I3: a paragraph goes whole to a longer column of the next master frame" $
               forM_ [Beside, Verse] $ \route -> do
                 let i = Input route 2 3 3 3 4 0
                     (plain, paragraph) = splitAt 1 (flowsOf i)
                 pages <- ended i (pagesWith (hardOf i) i (plain <> [FMaster 6] <> paragraph))
                 [Map.lookup k (columnsOf pages) | k <- [10 .. 13]] @?= replicate 4 (Just (2, 0))
           ]
    )
