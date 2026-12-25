{- | The index columns after @page-lines in the PDF (root ADR 0025, root
ADR 0030): the switch counts only the lines of the type area, so the
columns of the index stay inside it and an index heading stays with its
first entry.
-}
module IndexColumnsSpec (indexColumnsTests) where

import Data.List (nub)
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
import Golem.Layout.Paginate (ColumnSetAt (..), PageOutAt (..), Slotted (..))
import Golem.Length (Sp (..))
import Golem.Typeset (PdfLayout (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

indexColumnsTests :: TestTree
indexColumnsTests =
  testGroup
    "the index columns after page-lines in the PDF (root ADR 0025, root ADR 0030)"
    [ testCase "root ADR 0025: after page-lines +3 and 12 lines on a page of 10, every index line is inside the type area and the heading keeps its first entry" $ do
        let style = replaceIn "lines = 30" "lines = 10" horizontalStyle <> "\n[index]\ncolumns = 2\n"
            source = T.unlines ("@page-lines +3\n" : ["本文の行" <> n <> "[index reading=あ" <> n <> ": 語あ" <> n <> "]。\n" | k <- [1 .. 12 :: Int], let n = T.pack (show k)]) <> "@index\n"
            -- the line pitch of horizontalStyle, 15pt
            pitch = Sp (15 * 65536)
        result <- layoutMiniWith miniManifest (withBodyFont style) source fakeFontFiles
        case result of
          Right (_, pl) -> do
            let index = [p | p <- plPages pl, csColumns (poColumnSet p) == 2]
                outside = [(poNumber p, poColumn p, at) | p <- index, (at, _) <- poSlots p, at >= 10 * pitch]
            assertBool "the index has columns" (not (null index))
            outside @?= []
            -- the first column of the index holds the heading and its first entry
            assertBool (show (map poSlots index)) (maybe False ((>= 2) . length . poSlots) (listToMaybe index))
          Left errs -> assertFailure (show errs),
      testCase "root ADR 0441 I1, I2: after page-lines -3, a line and a note of two, no index line on the page of the switch reaches the separator or the note" $ do
        let style = replaceIn "lines = 30" "lines = 10" horizontalStyle <> "\n[index]\ncolumns = 2\n"
            marks = T.concat ["[index reading=あ" <> n <> ": 語あ" <> n <> "]" | k <- [1 .. 12 :: Int], let n = T.pack (show k)]
            source = "@page-lines -3\n\n本文[note: " <> T.replicate 20 "注" <> "]" <> marks <> "。\n\n@index\n"
            pitch = Sp (15 * 65536)
        result <- layoutMiniWith miniManifest (withBodyFont style) source fakeFontFiles
        case result of
          Right (_, pl) -> case [p | p <- plPages pl, poNumber p == 1, csColumns (poColumnSet p) == 1] of
            body : _ -> do
              let notes = sum [n | (_, _, n) <- poFootnotes body]
                  -- the separator takes a line at most
                  end = min (10 * pitch) (poLines body - fromIntegral (notes + 1) * pitch)
                  index = [at | p <- plPages pl, poNumber p == 1, csColumns (poColumnSet p) == 2, (at, _) <- poSlots p]
              assertBool ("a note of two lines: " <> show (poFootnotes body)) (notes == 2)
              assertBool ("the index starts on the page: " <> show index) (not (null index))
              assertBool (show (poLines body, notes, index)) (all (\at -> at + pitch <= end) index)
            [] -> assertFailure "no column of the body on page 1"
          Left errs -> assertFailure (show errs),
      testCase "root ADR 0819 I7, I9: a paragraph of space-after = 1 or a blank line before @index leaves a line before its columns, on the grid and freely" $
        sequence_
          [ do
              result <- layoutMiniWith miniManifest (withBodyFont st) source fakeFontFiles
              case result of
                Right (_, pl) -> nub [(poNumber p, csFirstLine (poColumnSet p)) | p <- plPages pl, csColumns (poColumnSet p) == 2] @?= [(1, Sp (2 * 15 * 65536))]
                Left errs -> assertFailure (show errs)
          | free <- [False, True],
            source <- ["@style quote\n本文" <> threeMarks <> "。\n\n@index\n", "本文" <> threeMarks <> "。\n\n@blank-line 1\n\n@index\n"],
            let st = (if free then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" else id) horizontalStyle <> "\n[index]\ncolumns = 2\n\n[paragraph-styles.quote]\nspace-after = 1\n"
          ],
      testCase "root ADR 0819 I1: a heading right before @index leaves no line" $ do
        result <- layoutMiniWith miniManifest (withBodyFont (horizontalStyle <> "\n[headings.2]\nlines = 2\n\n[index]\ncolumns = 2\n")) ("本文" <> threeMarks <> "。\n\n## 索引\n\n@index\n") fakeFontFiles
        case result of
          Right (_, pl) -> do
            let ends = [at | p <- plPages pl, csColumns (poColumnSet p) == 1, (at, SHeading _ _) <- poSlots p]
                starts = nub [csFirstLine (poColumnSet p) | p <- plPages pl, csColumns (poColumnSet p) == 2]
            (length ends, starts) @?= (1, [at + 2 * Sp (15 * 65536) | at <- ends])
          Left errs -> assertFailure (show errs)
    ]
  where
    threeMarks = T.concat ["[index reading=あ" <> n <> ": 語" <> n <> "]" | k <- [1 .. 3 :: Int], let n = T.pack (show k)]
