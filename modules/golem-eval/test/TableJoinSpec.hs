{- | Joined table cells, [br] in table cells and line breaks in the cells
of a CSV file (root ADR 0636): I1 by every placement of the joins in the
tables up to 3 × 3, I7, I8 and I9 by the table of the boundary inputs.
-}
module TableJoinSpec (tests) where

import Control.Monad (replicateM)
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..))
import Golem.Project.Style.Resolve (paraLineBreaks)
import Golem.Project.Style.Types (defaultStyle)
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

ctx :: EvalContext
ctx =
  baseCtx
    { ctxParaStyles = paraLineBreaks defaultStyle,
      ctxAssets =
        Map.fromList
          [ ("lf.csv", AssetText (FileId 5) "h\n\"a\nb\"\n"),
            ("crlf.csv", AssetText (FileId 6) "h\r\n\"a\r\nb\"\r\n"),
            ("edges.csv", AssetText (FileId 7) "h\n\"\na\n\nb\n\"\n"),
            ("plain.csv", AssetText (FileId 8) "h\nab\n")
          ]
    }

z :: SrcSpan
z = mkSpan (FileId 0) 0 0

-- | An inline without its spans.
unspan :: Inline -> Inline
unspan = \case
  Text _ t -> Text z t
  LineBreak _ -> LineBreak z
  JoinLeft _ -> JoinLeft z
  JoinUp _ -> JoinUp z
  Lang _ l xs -> Lang z l (map unspan xs)
  x -> x

-- | The diagnostic codes and the bodies without spans of a source.
run :: Text -> ([Text], [BlockBody])
run src =
  let (ds, r) = evalSource ctx src
   in (map diagCodeText ds, map unspanBody (resultBodies r))
  where
    unspanBody = \case
      Paragraph st is -> Paragraph st (map unspan is)
      TableBlock t -> TableBlock t {tableHeader = map (map unspan) (tableHeader t), tableRows = map (map (map unspan)) (tableRows t)}
      b -> b

-- | The header and the body cells of the one table of a source.
cellsOf :: Text -> ([Text], Maybe ([[Inline]], [[[Inline]]]))
cellsOf src = case run src of
  (cs, [TableBlock t]) -> (cs, Just (tableHeader t, tableRows t))
  (cs, _) -> (cs, Nothing)

-- | What a cell holds in the enumeration of I1.
data Cell = Content | ToLeft | ToUp
  deriving stock (Eq, Ord, Show, Enum, Bounded)

cellSource :: Cell -> Text
cellSource = \case
  Content -> "x"
  ToLeft -> "[join-left]"
  ToUp -> "[join-up]"

-- | A | table of rows of cells, the first the header row.
tableSource :: [[Cell]] -> Text
tableSource rows = T.unlines (concat [[line r] <> [separator | i == (0 :: Int)] | (i, r) <- zip [0 ..] rows])
  where
    line r = "| " <> T.intercalate " | " (map cellSource r) <> " |"
    separator = "|" <> T.concat (replicate (maybe 0 length (listToMaybe rows)) "---|")

{- | The placements of the joins that make rectangles, found without the
rule of the implementation: every partition of the grid into rectangles,
none across the header row and the body, each rectangle its first cell
content and every other cell a join to a cell of the same rectangle.
-}
acceptedPlacements :: Int -> Int -> Set.Set [[Cell]]
acceptedPlacements nrows ncols = Set.fromList (concatMap placements (partitions Set.empty))
  where
    cells = [(r, c) | r <- [0 .. nrows - 1], c <- [0 .. ncols - 1]]
    partitions covered = case [x | x <- cells, x `Set.notMember` covered] of
      [] -> [[]]
      (r0, c0) : _ ->
        [ rect : rest
        | h <- [1 .. nrows - r0],
          w <- [1 .. ncols - c0],
          let rect = [(r, c) | r <- [r0 .. r0 + h - 1], c <- [c0 .. c0 + w - 1]],
          all (`Set.notMember` covered) rect,
          -- the header row never joins the body
          not (r0 == 0 && h > 1),
          rest <- partitions (foldr Set.insert covered rect)
        ]
    placements rects =
      let choices = Map.fromList [(x, options rect x) | rect <- rects, x <- rect]
          grid = sequence [sequence [choices Map.! (r, c) | c <- [0 .. ncols - 1]] | r <- [0 .. nrows - 1]]
       in grid
    options rect (r, c) =
      let (r0, c0) = minimum rect
       in if (r, c) == (r0, c0) then [Content] else [ToLeft | c > c0] <> [ToUp | r > r0]

-- | Every grid of cells of a shape.
allGrids :: Int -> Int -> [[[Cell]]]
allGrids nrows ncols = replicateM nrows (replicateM ncols [minBound .. maxBound])

i1 :: TestTree
i1 =
  testGroup
    "root ADR 0636 I1: only joins that make rectangles are accepted, every placement up to 3 × 3"
    [ testCase ("root ADR 0636 I1: " <> show nrows <> " × " <> show ncols) $ do
        let accepted = acceptedPlacements nrows ncols
            wrong =
              [ (g, cs)
              | g <- allGrids nrows ncols,
                let (cs, found) = cellsOf (tableSource g)
                    ok = g `Set.member` accepted
                    expectedCodes = ["G02185" | not ok]
                    -- an accepted table keeps its marks; a refused one is a table without joins
                    expectedCells = Just (concatMap (map (cellIR ok)) (take 1 g), map (map (cellIR ok)) (drop 1 g)),
                cs /= expectedCodes || found /= expectedCells
              ]
        take 3 wrong @?= []
    | nrows <- [2, 3],
      ncols <- [1, 2, 3]
    ]
  where
    cellIR ok = \case
      Content -> [Text z "x"]
      ToLeft -> [JoinLeft z | ok]
      ToUp -> [JoinUp z | ok]

-- | The rows of the table of the boundary inputs of I1.
i1Rows :: TestTree
i1Rows =
  testGroup
    "root ADR 0636 I1: the boundary inputs"
    [ testCase "root ADR 0636 I1: [join-left] in a 1 × 1 table is G02185" $
        fst (cellsOf "| [join-left] |\n|---|\n| a |\n") @?= ["G02185"],
      testCase "root ADR 0636 I1: the second cell of a body row of two columns joins the first" $
        cellsOf "| a | b |\n|---|---|\n| c | [join-left] |\n" @?= ([], Just ([[Text z "a"], [Text z "b"]], [[[Text z "c"], [JoinLeft z]]])),
      testCase "root ADR 0636 I1: [join-up] in the first body row is G02185" $
        fst (cellsOf "| a | b |\n|---|---|\n| [join-up] | c |\n") @?= ["G02185"],
      testCase "root ADR 0636 I1: an L-shaped join is G02185, once for the table" $
        fst (cellsOf "| a | b |\n|---|---|\n| c | [join-left] |\n| [join-up] | d |\n| [join-up] | [join-left] |\n") @?= ["G02185"],
      testCase "root ADR 0636 I1: a 2 × 2 region by [join-left] and [join-up]" $
        fst (cellsOf "| a | b | c |\n|---|---|---|\n| d | [join-left] | e |\n| [join-up] | [join-up] | f |\n") @?= [],
      testCase "root ADR 0636 I1: blanks around a mark are not counted" $
        cellsOf "| a | b |\n|---|---|\n| c |   [join-left]   |\n" @?= ([], Just ([[Text z "a"], [Text z "b"]], [[[Text z "c"], [JoinLeft z]]]))
    ]

-- | The cells of a body row of a table of one column, its one cell.
oneCell :: Text -> ([Text], Maybe [Inline])
oneCell cell = case cellsOf ("| h |\n|---|\n| " <> cell <> " |\n") of
  (cs, Just (_, [[is]])) -> (cs, Just is)
  (cs, _) -> (cs, Nothing)

i7 :: TestTree
i7 =
  testGroup
    "root ADR 0636 I7: [br] at the top of a cell"
    [ testCase "root ADR 0636 I7: a[br]b is a cell of two lines" $
        oneCell "a[br]b" @?= ([], Just [Text z "a", LineBreak z, Text z "b"]),
      testCase "root ADR 0636 I7: [br]a is G02057, the [br] dropped" $
        oneCell "[br]a" @?= (["G02057"], Just [Text z "a"]),
      testCase "root ADR 0636 I7: a[br] is G02057, the [br] dropped" $
        oneCell "a[br]" @?= (["G02057"], Just [Text z "a"]),
      testCase "root ADR 0636 I7: a[br][br]b is G02057 once, one break kept" $
        oneCell "a[br][br]b" @?= (["G02057"], Just [Text z "a", LineBreak z, Text z "b"]),
      testCase "root ADR 0636 I7: of a[br][br]b, G02057 is at the second [br]" $ do
        -- "| h |\n|---|\n| " is 14 characters, so the first [br] starts at 15 and the second at 19
        let (ds, _) = evalSource ctx "| h |\n|---|\n| a[br][br]b |\n"
        [(diagCodeText d, spanStart (diagSpan d)) | d <- ds] @?= [("G02057", 19)],
      testCase "root ADR 0636 I7: k breaks between lines with content make k + 1 lines" $
        oneCell "a[br]b[br]c" @?= ([], Just [Text z "a", LineBreak z, Text z "b", LineBreak z, Text z "c"]),
      testCase "root ADR 0636 I7: [br] in a header cell" $
        cellsOf "| a[br]b |\n|---|\n| c |\n" @?= ([], Just ([[Text z "a", LineBreak z, Text z "b"]], [[[Text z "c"]]]))
    ]

i8 :: TestTree
i8 =
  testGroup
    "root ADR 0636 I8: a command where it cannot be written is its code, and the output is as without it"
    [ same "root ADR 0636 I8: [br] in a paragraph is G02186" "G02186" "x[br]y\n" "xy\n",
      same "root ADR 0636 I8: [br] nested in a cell is G02186" "G02186" "| h |\n|---|\n| [lang en: a[br]b] |\n" "| h |\n|---|\n| [lang en: ab] |\n",
      same "root ADR 0636 I8: [join-left] in a paragraph is G02184" "G02184" "x[join-left]\n" "x\n",
      same "root ADR 0636 I8: [join-up] in a paragraph is G02184" "G02184" "x[join-up]\n" "x\n",
      same "root ADR 0636 I8: x[join-left] in a cell is G02184" "G02184" "| h | i |\n|---|---|\n| a | x[join-left] |\n" "| h | i |\n|---|---|\n| a | x |\n",
      same "root ADR 0636 I8: [join-up] nested in a cell is G02184" "G02184" "| h | i |\n|---|---|\n| a | b |\n| c | [lang en: [join-up]] |\n" "| h | i |\n|---|---|\n| a | b |\n| c | [lang en: ] |\n"
    ]
  where
    same name code src without = testCase name $ do
      let (cs, out) = run src
      cs @?= [code]
      out @?= snd (run without)

i9 :: TestTree
i9 =
  testGroup
    "root ADR 0636 I9: line breaks in quotes in a CSV cell"
    [ csvCell "root ADR 0636 I9: LF in quotes is a line break" "lf.csv" [Text z "a", LineBreak z, Text z "b"],
      csvCell "root ADR 0636 I9: CRLF in quotes is a line break" "crlf.csv" [Text z "a", LineBreak z, Text z "b"],
      csvCell "root ADR 0636 I9: breaks at the edges dropped, a run of them one" "edges.csv" [Text z "a", LineBreak z, Text z "b"],
      csvCell "root ADR 0636 I9: a cell without a break is as before" "plain.csv" [Text z "ab"]
    ]
  where
    csvCell name file expected = testCase name $ do
      let (cs, found) = cellsOf ("@table " <> file <> "\n")
      cs @?= []
      fmap (concat . concat . snd) found @?= Just expected
      -- no character of a line break is left in a text
      assertBool "no LF or CR in the texts" (not (any (T.any (`elem` ['\n', '\r'])) [t | Just (_, rs) <- [found], Text _ t <- concat (concat rs)]))

tests :: TestTree
tests = testGroup "joined cells and line breaks in cells (root ADR 0636)" [i1, i1Rows, i7, i8, i9, sanity]
  where
    sanity =
      testCase "root ADR 0636 I1: the oracle accepts the grid without joins of every shape" $
        nub [Set.member (replicate r (replicate c Content)) (acceptedPlacements r c) | r <- [2, 3], c <- [1, 2, 3]] @?= [True]
