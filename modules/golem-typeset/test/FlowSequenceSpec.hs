{- | The accumulation of the flow (root ADR 0882): the flow and the errors of
small books, as they were recorded with the lists before the change (I1),
and the allocation of the stage that makes the flow (I2).
-}
module FlowSequenceSpec (flowSequenceTests, bookInput) where

import Control.Exception (evaluate)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (AssembleConfig (..), assemble)
import Golem.Doc.IR
import Golem.Layout.Paginate (FlowAt (..), Keep (..), LineBox (..))
import Golem.LayoutSpec (PageGeometry, pageGeometry)
import Golem.Length (Sp)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Parser (noDelimiters)
import Golem.Project (loadProjectWith)
import Golem.Project.Files (memoryFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Golem.Typeset (PdfInput (..))
import Golem.Typeset.Flow.Build (buildFlowCached, lineSpacing)
import Golem.Typeset.Flow.Built (Built (..))
import Golem.Typeset.Flow.Input (noImages)
import Golem.Typeset.Flow.Types (emptyAssumed)
import Golem.Typeset.Timings (StageRunner (..), TimingsPhase (..))
import PlainRunSpec (testFonts)
import System.Mem (getAllocationCounter)
import Test.Tasty
import Test.Tasty.HUnit

styleText :: Text
styleText =
  T.unlines
    [ "[page]",
      "size = \"A5\"",
      "binding = \"left\"",
      "writing-mode = \"horizontal\"",
      "[page.grid]",
      "font-size = \"10pt\"",
      "characters = 12",
      "lines = 30",
      "line-pitch = \"15pt\"",
      "columns = 1",
      "position = { top = \"18mm\", gutter = \"20mm\" }",
      "[color.swatches]",
      "pale = { cmyk = [8, 0, 0, 0] }",
      "[paragraph-styles.verse]",
      "line-breaks = \"keep\"",
      "[paragraph-styles.framed]",
      "background = \"pale\"",
      "line-breaks = \"keep\""
    ]

manifestText :: Text
manifestText =
  T.unlines
    [ "chapters = [\"a.gm\"]",
      "[metadata]",
      "id = \"urn:uuid:11111111-2222-4333-8444-555555555555\"",
      "title = \"Flow\"",
      "language = \"ja\"",
      "date = 2026-12-31",
      "[source]",
      "paragraph-separator = \"blank-line\""
    ]

-- | The input of a book of one chapter of the blocks, its page geometry, and the diagnostics of its assembly.
bookInput :: [Block] -> IO (PdfInput, PageGeometry, [Diagnostic])
bookInput blocks = do
  style <- either (assertFailure . show) pure (parseStyle (FileId 9) styleText)
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 9) False style)
  let files = memoryFiles (Map.fromList [("manifest.toml", TE.encodeUtf8 manifestText), ("a.gm", "")])
  project <- loadProjectWith noDelimiters files Map.empty "" >>= either (const (assertFailure "the project")) pure
  let (book, diagnostics) = assemble config (\_ _ _ -> Right "") [Document (FileId 1) blocks]
  pure (PdfInput files project style book False [] Map.empty Nothing Map.empty Map.empty (FileId 9) Map.empty Map.empty styleText Map.empty Nothing, geom, diagnostics)
  where
    config = AssembleConfig Map.empty "{n}" Map.empty NumberPerFile [] "{n}" "{n}" Map.empty maxBound NumberPerChapter Map.empty "({n})"

-- | The flow of a book of one chapter of the blocks, and the bytes that the stage of the flow allocates.
flowOf :: [Block] -> IO (Built, Int64)
flowOf blocks = do
  (input, geom, diagnostics) <- bookInput blocks
  diagnostics @?= []
  spent <- newIORef 0
  let stages = StageRunner $ \phase force _ act -> do
        atStart <- getAllocationCounter
        made <- act
        evaluate (force made)
        atEnd <- getAllocationCounter
        case phase of
          PhaseLayoutFlow -> modifyIORef' spent (+ (atStart - atEnd))
          _ -> pure ()
        pure made
  built <- buildFlowCached lineSpacing stages Nothing "" input geom testFonts noImages Nothing emptyAssumed
  (built,) <$> readIORef spent

at :: Int -> SrcSpan
at n = mkSpan (FileId 1) n (n + 1)

text :: Int -> Text -> [Inline]
text n t = [Text (at n) t]

block :: Int -> BlockBody -> Block
block n = Block (at n) Nothing Nothing

para :: Int -> Block
para n = block n (Paragraph Nothing (text n "あ"))

-- | Three lines of a style that keeps its lines.
verse :: Text -> Int -> Block
verse style n = block n (Paragraph (Just (StyleRef style Map.empty)) (text n "い" <> [LineBreak (at n)] <> text n "ろ" <> [LineBreak (at n)] <> text n "は"))

table :: Int -> Block
table n = block n (TableBlock (plainTable [AlignDefault] [text n "表"] [[text n "a"], [text n "b"]]))

heading :: Int -> Text -> Block
heading n t = block n (Heading 1 noHeadingAttrs (text n t))

hide :: Int -> Block
hide n = block n (HideBlock (Just (AkiZw 0)) (AkiZw 1))

-- | The line of a number, with nothing attached.
line :: Int -> LineBox
line n = LineBox n [] [] [] 0

keep :: Keep
keep = Keep 2 2 False

-- | A line of the grid of the style.
grid :: Sp
grid = 983040

-- | A table of a header row and two rows of a line each, from the line of a number.
tableFrom :: Int -> Sp -> FlowAt Sp
tableFrom n before = FTable n before [line n] [[line (n + 1)], [line (n + 2)]] [] False

-- | A book, its flow and its errors, by their codes, places and messages.
type Recorded = (String, [Block], [FlowAt Sp], [(Text, SrcSpan, Text)])

recorded :: [Recorded]
recorded =
  [ ("no unit", [], [], []),
    ("one unit", [para 1], [FParagraph keep [line 0]], []),
    ( "the lines of a stanza after the first are added to it",
      [para 1, verse "verse" 2, para 3],
      [FParagraph keep [line 0], FSpace grid, FStanza keep [[line 1], [line 2], [line 3]], FSpace grid, FParagraph keep [line 4]],
      []
    ),
    ( "the lines of a stanza after the first are added in its box",
      [para 1, verse "framed" 2, para 3],
      [FParagraph keep [line 0], FBoxed 1 grid grid [FStanza keep [[line 1], [line 2], [line 3]]], FParagraph keep [line 4]],
      []
    ),
    ("a table first in the book", [table 1], [tableFrom 0 grid, FSpace grid], []),
    ( "a table after a heading, after a table and after a paragraph",
      [heading 1 "見", table 2, table 3, para 4, table 5],
      [FHeading 1 False (5 * grid) [line 0], tableFrom 1 0, FSpace grid, tableFrom 4 0, FSpace grid, FParagraph keep [line 7], tableFrom 8 grid, FSpace grid],
      []
    ),
    ( "the errors of a rectangle, a heading and a table",
      [hide 1, para 2, heading 3 long, hide 4, wideTable 5, hide 6],
      [FFigure 0 655360 [] [], FParagraph keep [line 1], FHeading 1 False (57 * grid) (map line [2 .. 39]), FFigure 40 655360 [] [], FFigure 41 655360 [] []],
      [ ("G07165", at 1, rectangle),
        ("G07024", at 3, "見出しが版面に入りません（1 の見出し: " <> long <> "）"),
        ("G07165", at 4, rectangle),
        ("G07041", at 5, "表の列の最小の幅の合計（1234.72mm）が使える幅（42.33mm）に収まりません"),
        ("G07165", at 6, rectangle)
      ]
    )
  ]
  where
    long = T.replicate 600 "長"
    wideTable n = block n (TableBlock (plainTable [AlignDefault] [text n "表"] [[text n (T.replicate 700 "a")]]))
    rectangle = "黒塗りの幅は段の幅以内の正の寸法で指定します"

flowSequenceTests :: TestTree
flowSequenceTests =
  testGroup
    "the flow in a sequence (root ADR 0882)"
    [ testGroup
        "root ADR 0882 I1: the flow and the errors are those recorded before the change"
        [ testCase name $ do
            (built, _) <- flowOf blocks
            bFlow built @?= flow
            [(code, diagSpan d, diagMessage d) | d <- bErrors built, let { DiagnosticCode code = diagCode d }] @?= errors
        | (name, blocks, flow, errors) <- recorded
        ],
      testCase "root ADR 0882 I2: the flow of 4,000 paragraphs allocates at most 5 times that of 1,000" $ growth para 1000,
      testCase "root ADR 0882 I2: the flow of 800 tables allocates at most 5 times that of 200" $ growth table 200
    ]
  where
    growth unit n = do
      (_, small) <- flowOf (map unit [1 .. n])
      (_, large) <- flowOf (map unit [1 .. 4 * n])
      assertBool (show large <> " bytes of the larger book, " <> show small <> " of the smaller") (small > 0 && large <= 5 * small)
