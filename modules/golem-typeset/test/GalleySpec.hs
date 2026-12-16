{- | What the galley draws over its pages (root ADR 0662): the line numbers
and the redlines in the right column, tied to their lines, with the lines
that do not fit sent to the pages at the end. The body is given; the marks
never move it, which the tests of golem-cli check on the PDF.
-}
module GalleySpec (galleyTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Sp (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Syntax (FileId (..), mkSpan)
import Golem.Typeset.Galley
import Test.Tasty
import Test.Tasty.HUnit

pt :: Integer -> Sp
pt n = Sp (n * 65536)

-- | Every character 9pt wide in 9pt, so that a measure counts characters.
width :: Sp -> Text -> Sp
width size t = size * fromIntegral (T.length t)

{- | A page of the format: the column of the redlines 180pt wide (20
characters) at 400pt, the band from 100pt to 400pt (25 lines of 12pt),
the line numbers ending at 50pt.
-}
overlay :: [GalleyTicket] -> GalleyOverlay
overlay = GalleyOverlay (pt 9) (pt 50) (pt 9) (pt 12) (pt 400, pt 180) (pt 10) (pt 100, pt 400) (pt 56, pt 490)

-- | The lines of a page: each 10pt high on an 18pt pitch from the top, each glyph one byte of file 0 from @from@.
page :: Int -> Int -> [GalleyLine]
page n from = [GalleyLine (Rect (pt 56) (pt 390 - pt 18 * fromIntegral i) (pt 300) (pt 10)) [(sp (from + i * 10 + k), Rect (pt 56 + pt 10 * fromIntegral k) (pt 390 - pt 18 * fromIntegral i) (pt 10) (pt 10)) | k <- [0 .. 9]] | i <- [0 .. n - 1]]
  where
    sp b = mkSpan (FileId 0) b (b + 1)

ticket :: Text -> Int -> Int -> Text -> GalleyTicket
ticket i s e = GalleyTicket i (FileId 0) s e "[山田 12/11]"

texts :: [GalleyMark] -> [Text]
texts ms = [t | GalleyText _ _ True t <- ms]

rules :: [GalleyMark] -> Int
rules ms = length [() | GalleyRule _ <- ms]

-- | A text of n lines in the column: 20 characters each, the first holding the number and the label.
textOf :: Int -> Text
textOf n = T.replicate (20 * n - T.length "1 [山田 12/11] ") "あ"

galleyTests :: TestTree
galleyTests =
  testGroup
    "the line numbers and the redlines of the galley (root ADR 0662)"
    [ testCase "root_adr0662_i1_margin: without redlines the column is empty, and each line of the body has its number" $ do
        let d = galleyMarks width False (overlay []) [page 3 0, page 2 30]
        map texts (gdPages d) @?= [[], []]
        [[t | GalleyText _ _ False t <- ms] | ms <- gdPages d] @?= [["1", "2", "3"], ["1", "2"]]
        gdMore d @?= []
        gdStops d @?= [],
      testCase "root_adr0662_i1_margin: a redline that just fills the column adds no page" $ do
        let d = galleyMarks width False (overlay [ticket "a" 0 1 (textOf 25)]) [page 3 0]
        length (texts (concat (gdPages d))) @?= 25
        gdMore d @?= [],
      testCase "root_adr0662_i1_margin: one line over goes to a page at the end, its number in both places" $ do
        let d = galleyMarks width False (overlay [ticket "a" 0 1 (textOf 26)]) [page 3 0]
        length (texts (concat (gdPages d))) @?= 25
        map texts (gdMore d) @?= [["1 続き " <> T.takeEnd 20 (textOf 26)]]
        assertBool "the number on the page" (any ("1 [山田 12/11]" `T.isPrefixOf`) (take 1 (texts (concat (gdPages d))))),
      testCase "root_adr0662_i1_margin: redlines on one line go in the order of their starts and IDs, each under the one before, with a leader each" $ do
        let d = galleyMarks width False (overlay [ticket "b" 3 4 "後", ticket "c" 1 2 "二", ticket "a" 1 2 "一"]) [page 3 0]
            ms = concat (gdPages d)
        texts ms @?= ["1 [山田 12/11] 一", "2 [山田 12/11] 二", "3 [山田 12/11] 後"]
        [y | GalleyText _ (_, y) True _ <- ms] @?= let tops = [pt 400, pt 388, pt 376] in map (\t -> t - Sp (unSp (pt 9) * 88 `div` 100)) tops
        rules ms @?= 9,
      testCase "root_adr0662_i2_redlines: an empty range is tied to the character after it, at the end of the manuscript to the one before" $ do
        let d = galleyMarks width False (overlay [ticket "a" 10 10 "挿入", ticket "b" 30 30 "末尾"]) [page 3 0]
            -- the redlines are at the tops of their lines: line 2 (bytes 10 to 19) and line 3 (20 to 29)
            ys = [y | GalleyText _ (_, y) True _ <- concat (gdPages d)]
        ys @?= map (\top -> top - Sp (unSp (pt 9) * 88 `div` 100)) [pt 382, pt 364],
      testCase "root_adr0662_i2_redlines: a redline with no glyph of the body stops the galley with its ID" $ do
        let d = galleyMarks width False (overlay [ticket "a" 0 1 "x", GalleyTicket "z" (FileId 9) 0 1 "[山田 12/11]" "x"]) [page 1 0]
        gdStops d @?= [("z", "本文に対応する文字がありません")]
    ]
