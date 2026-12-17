{- | The sets of columns of [column-sets] and @columns in the PDF, the
HTML and the diagnostics (root ADR 0717).
-}
module ColumnSetsSpec (columnSetsTests) where

import Data.ByteString qualified as BS
import Data.List (nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Golem.Doc.IR (Block, Document (..))
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Layout.KnuthPlass (Line (..))
import Golem.Layout.Paginate (ColumnSetAt (..), PageOutAt (..), Slotted (..))
import Golem.Project (ProjectFailure (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

columnSetsTests :: TestTree
columnSetsTests =
  testGroup
    "the sets of columns of @columns (root ADR 0717)"
    [ testCase "root ADR 0717 I3: a switch in the middle of a page of one column splits the rest of the page into the columns of the set" $ do
        pl <- laid (paras 3 <> "@columns body\n\n" <> longPara 12)
        let page1 = [p | p <- plPages pl, poNumber p == 1]
            one = [p | p <- page1, csColumns (poColumnSet p) == 1]
            two = [p | p <- page1, csColumns (poColumnSet p) == 2]
        -- the three lines before it are lines of one column, of the measure of the page
        map (map fst . poSlots) one @?= [[0, pitch, 2 * pitch]]
        nub (map (lineTarget . slLine . snd) (concatMap (linesOf pl) one)) @?= [300 * pt]
        -- the rest of the page in two columns of 14 characters, 2 characters apart, from line 3 of the grid
        map (csFirstLine . poColumnSet) two @?= [3 * pitch, 3 * pitch]
        map (\p -> (csMeasure (poColumnSet p), csGap (poColumnSet p))) two @?= replicate 2 (140 * pt, 20 * pt)
        assertBool (show (map poSlots two)) (all (all ((>= 3 * pitch) . fst) . poSlots) two)
        nub (map (lineTarget . slLine . snd) (concatMap (linesOf pl) two)) @?= [140 * pt],
      testCase "root ADR 0717 I3: a switch right after the last line of a page of one column starts the columns on the next page" $ do
        pl <- laid (paras 10 <> "@columns body\n\n" <> longPara 4)
        [csColumns (poColumnSet p) | p <- plPages pl, poNumber p == 1, not (null (poSlots p))] @?= [1]
        nub [(csColumns (poColumnSet p), csFirstLine (poColumnSet p)) | p <- plPages pl, poNumber p == 2, not (null (poSlots p))] @?= [(2, 0)],
      testCase "root ADR 0717 I3: a switch at the start of the book sets the whole first page in the columns of the set" $ do
        pl <- laid ("@columns body\n\n" <> longPara 4)
        nub [(csColumns (poColumnSet p), csFirstLine (poColumnSet p)) | p <- plPages pl, poNumber p == 1, not (null (poSlots p))] @?= [(2, 0)],
      testCase "root ADR 0717 I3: in vertical writing, the rest of the page left of the switch is split into columns from top to bottom" $ do
        pl <- laidWith verticalColumns (paras 3 <> "@columns body\n\n" <> longPara 12)
        let two = [p | p <- plPages pl, poNumber p == 1, csColumns (poColumnSet p) == 2]
        map (csFirstLine . poColumnSet) two @?= [3 * pitch, 3 * pitch]
        nub (map (lineTarget . slLine . snd) (concatMap (linesOf pl) two)) @?= [140 * pt],
      testCase "root ADR 0717 I3: on the page of a switch with a footnote, the columns leave the lines of the note" $ do
        pl <- laid ("本文[note: " <> T.replicate 20 "注" <> "]。\n\n@columns body\n\n" <> longPara 12)
        let one = [p | p <- plPages pl, poNumber p == 1, csColumns (poColumnSet p) == 1]
            two = [p | p <- plPages pl, poNumber p == 1, csColumns (poColumnSet p) == 2]
            notes = sum [n | p <- one, (_, _, n) <- poFootnotes p]
            end = 10 * pitch - fromIntegral (notes + 1) * pitch
        assertBool ("a note: " <> show (map poFootnotes one)) (notes >= 1)
        assertBool (show (map poSlots two)) (not (null two) && all (all ((< end) . fst) . poSlots) two),
      testCase "root ADR 0717 I4: @columns back to one column from two goes on at the next page" $ do
        pl <- laid ("@columns body\n\n" <> paras 2 <> "@columns\n\n" <> paras 2)
        [(poNumber p, csColumns (poColumnSet p)) | p <- plPages pl, not (null (poSlots p))] @?= [(1, 2), (1, 2), (2, 1)],
      testCase "root ADR 0717 I4: from two columns to three goes on at the next page" $ do
        pl <- laid ("@columns body\n\n" <> paras 2 <> "@columns three\n\n" <> paras 2)
        [(poNumber p, csColumns (poColumnSet p)) | p <- plPages pl, not (null (poSlots p))] @?= [(1, 2), (1, 2), (2, 3), (2, 3)],
      testCase "root ADR 0717 I4: right after a page break, from two columns to three starts on that page" $ do
        pl <- laid ("@columns body\n\n" <> paras 2 <> "@page-break\n\n@columns three\n\n" <> paras 2)
        [(poNumber p, csColumns (poColumnSet p)) | p <- plPages pl, not (null (poSlots p))] @?= [(1, 2), (1, 2), (2, 3), (2, 3)],
      testCase "root ADR 0717 I5: @columns to a set equal to the one in effect gives the same PDF as without it" $ do
        with' <- miniPdf fakeProvider False style ("@columns body\n\n" <> paras 2 <> "@columns same\n\n" <> paras 2) []
        without <- miniPdf fakeProvider False style ("@columns body\n\n" <> paras 2 <> paras 2) []
        sameDrawing with' without,
      testCase "root ADR 0717 I1: @columns to the columns of the page at the start gives the same PDF as without it" $ do
        with' <- miniPdf fakeProvider False style ("@columns\n\n" <> paras 3) []
        without <- miniPdf fakeProvider False style (paras 3) []
        sameDrawing with' without,
      testCase "root ADR 0717 I6: the HTML of a manuscript with @columns is that of the manuscript without it" $ do
        with' <- htmlMini style "段落一。\n\n@columns body\n\n段落二。\n\n@columns\n\n段落三。\n"
        without <- htmlMini style "段落一。\n\n段落二。\n\n段落三。\n"
        with' @?= without,
      testCase "root ADR 0717 I8: @columns of a name [column-sets] does not have is G03398 and is dropped" $ do
        (codes, pdf) <- buildMini fakeProvider False style (paras 2 <> "@columns none-such\n\n" <> paras 2) []
        codes @?= [DiagnosticCode "G03398"]
        assertEqual "no PDF after an error" Nothing pdf
        sameBlocks (paras 2 <> "@columns none-such\n") (paras 2),
      testCase "root ADR 0717 I8: @columns of two arguments or with a body is G02821 and is dropped" $ do
        (codes, pdf) <- buildMini fakeProvider False style (paras 2 <> "@columns body three\n\n" <> paras 2) []
        codes @?= [DiagnosticCode "G02821"]
        assertEqual "no PDF after an error" Nothing pdf
        sameBlocks (paras 2 <> "@columns body three\n") (paras 2)
        (bodyCodes, _) <- buildMini fakeProvider False style (paras 2 <> "@columns body\n  本体。\n\n" <> paras 2) []
        bodyCodes @?= [DiagnosticCode "G02821"],
      testCase "root ADR 0717: @columns in a list item is G02071" $ do
        (codes, _) <- buildMini fakeProvider False style "- 項目\n\n  @columns body\n" []
        codes @?= [DiagnosticCode "G02071"],
      testCase "root ADR 0717 I7: an index of three columns in a set of two goes back to the two columns after it" $ do
        let st = style <> "\n[index]\ncolumns = 3\ncolumn-gap = \"1zw\"\n"
            marks = T.concat ["[index reading=あ" <> n <> ": 語" <> n <> "]" | k <- [1 .. 6 :: Int], let n = T.pack (show k)]
        pl <- laidWith st ("@columns body\n\n本文" <> marks <> "。\n\n@index\n\n" <> paras 2)
        let sets = [(poNumber p, csColumns (poColumnSet p)) | p <- plPages pl, not (null (poSlots p))]
        assertBool (show sets) (3 `elem` map snd sets)
        snd (last sets) @?= 2
        -- the index starts on the page after the columns of the body, and the body after it on the next one
        assertBool (show sets) (fst (last sets) > maximum [n | (n, 3) <- sets]),
      testCase "root ADR 0717 I7: an index of two columns in a set of two is set in that set" $ do
        let st = style <> "\n[index]\ncolumns = 2\n"
            marks = T.concat ["[index reading=あ" <> n <> ": 語" <> n <> "]" | k <- [1 .. 6 :: Int], let n = T.pack (show k)]
        pl <- laidWith st ("@columns body\n\n本文" <> marks <> "。\n\n@index\n\n" <> paras 2)
        nub [(csColumns (poColumnSet p), csMeasure (poColumnSet p)) | p <- plPages pl, not (null (poSlots p))] @?= [(2, 140 * pt)]
        nub (map (lineTarget . slLine . snd) (concatMap (linesOf pl) (plPages pl))) @?= [140 * pt],
      testCase "root ADR 0717: a wrapped figure in a set of two columns is G07026" $ do
        img <- tinyImage
        (codes, _) <- buildMini fakeProvider False (figStyle style) ("@columns body\n\n" <> wrapped "start" "30%" <> paras 2) img
        codes @?= [DiagnosticCode "G07026"],
      testCase "root ADR 0717: a set whose columns are shorter than 8 characters is G07172, at the value of its columns, and golem check reports it" $ do
        let st = style <> "\n[column-sets.narrow]\ncolumns = 4\ncolumn-gap = \"1zw\"\n"
        (errs, _) <- buildMiniErrors fakeProvider False st (paras 2) []
        map diagCode errs @?= [DiagnosticCode "G07172"]
        assertBool (show errs) (all ((> 0) . spanStart . diagSpan) errs),
      testCase "root ADR 0717: a set of two columns in a book with a sidenote column is G07001" $ do
        let st = replaceIn "characters = 12" "characters = 24" sidenoteStyle <> "\n[column-sets.body]\ncolumns = 2\ncolumn-gap = \"1zw\"\n"
        (codes, _) <- buildMini fakeProvider False st (paras 2) []
        codes @?= [DiagnosticCode "G07001"]
    ]
  where
    pitch = 15 * pt
    laid = laidWith style
    laidWith st source = do
      result <- layoutMini (withBodyFont st) source fakeFontFiles
      case result of
        Right (_, pl) -> pure pl
        Left errs -> assertFailure (show errs)
    linesOf pl p = sortOn fst [(at, sl) | (at, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)]]

{- | 30 characters of 10pt on 10 lines of 15pt; body: two columns of 14
characters 2 apart; same: as body; three: three columns of 9 characters
at least 1 apart.
-}
style :: BS.ByteString
style =
  replaceIn "lines = 30" "lines = 10" (replaceIn "characters = 12" "characters = 30" horizontalStyle)
    <> "\n[column-sets.body]\ncolumns = 2\ncolumn-gap = \"2zw\"\n\n[column-sets.same]\ncolumns = 2\ncolumn-gap = \"2zw\"\n\n[column-sets.three]\ncolumns = 3\ncolumn-gap = \"1zw\"\n"

-- | 'style' in vertical writing.
verticalColumns :: BS.ByteString
verticalColumns = replaceIn "writing-mode = \"horizontal\"" "writing-mode = \"vertical\"" (replaceIn "binding = \"left\"" "binding = \"right\"" style)

-- | The pages of two PDFs draw the same.
sameDrawing :: BS.ByteString -> BS.ByteString -> Assertion
sameDrawing a b = do
  pa <- pageContents a
  pb <- pageContents b
  assertBool "the pages draw the same" (pa == pb)

{- | The evaluated blocks of two manuscripts are the same: an error of the
evaluation writes no PDF and no HTML, so I8 is read in the blocks that
both are made of. The manuscripts differ after their common start, so the
blocks keep their places in the source.
-}
sameBlocks :: T.Text -> T.Text -> Assertion
sameBlocks a b = do
  ba <- blocksOf a
  bb <- blocksOf b
  assertBool "blocks" (not (null bb))
  ba @?= bb

-- | The blocks the evaluation made of a.gm.
blocksOf :: T.Text -> IO [Block]
blocksOf source = withSystemTempDirectory "golem-columns" $ \tmp -> do
  writeProject tmp miniManifest style source []
  ev <- evaluateProject Dev tmp
  e <- either (assertFailure . show . pfDiagnostics) pure ev
  pure (concat [docBlocks (erDocument r) | r <- Map.elems (evResults e)])

-- | n paragraphs of one line each.
paras :: Int -> T.Text
paras n = T.concat (replicate n "あいうえお。\n\n")
