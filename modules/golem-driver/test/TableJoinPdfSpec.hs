{- | Joined cells and line breaks in the cells of a table in the PDF (root
ADR 0636): the width of a region and its content (I3), the rules on the
grid of the table (I4), the rows of a region in one column (I5), the
lines of a cell (I7, I9), G07163 and G07042.
-}
module TableJoinPdfSpec (tableJoinPdfTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Text qualified as T
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A rectangle of a rule: x, y, width and height in pt, y up.
data R = R {rx :: Rational, ry :: Rational, rw :: Rational, rh :: Rational}
  deriving stock (Eq, Show)

rects :: BS.ByteString -> [R]
rects c = [R (ptToRational x) (ptToRational y) (ptToRational w) (ptToRational h) | [x, y, w, h] <- rulesIn c]

-- | The rules across the page (horizontal bands) and down it (vertical bands).
across, down :: [R] -> [R]
across = filter (\r -> rw r > rh r)
down = filter (\r -> rh r > rw r)

content :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO BS.ByteString
content style source files = miniPdf fakeProvider True style source files >>= fmap BS.concat . inflateAll

approxEq :: Rational -> Rational -> Bool
approxEq a b = abs (a - b) < 1 / 100

approx :: Rational -> Rational -> Assertion
approx a b = assertBool (show (fromRational a :: Double, fromRational b :: Double)) (abs (a - b) < 1 / 100)

-- | The origin in pt of the first glyph of a character drawn.
at :: BS.ByteString -> Char -> IO (Rational, Rational)
at c0 c = case [(ptToRational (dX d), ptToRational (dY d)) | d <- drawnGlyphs c0, dGlyph d == fromEnum c] of
  (p : _) -> pure p
  [] -> assertFailure ("no " <> [c])

drawn :: BS.ByteString -> Char -> Bool
drawn c0 c = any ((== fromEnum c) . dGlyph) (drawnGlyphs c0)

-- | A style with the table style t of the rules given, by [tables] table-style.
styled :: BS.ByteString -> BS.ByteString -> BS.ByteString
styled base rules = base <> "\n[tables]\ntable-style = \"t\"\n\n[table-styles.t]\n" <> rules

-- | A table of two columns whose first body row is one region over both.
spanned :: T.Text
spanned = "| 項 | 値 |\n|---|---|\n| あいうえおか | [join-left] |\n| 甲 | 乙 |\n"

-- | A table of two columns whose first column joins its first two body rows.
rowSpanned :: T.Text
rowSpanned = "| 項 | 値 |\n|---|---|\n| 甲 | 1 |\n| [join-up] | 2 |\n| 丙 | 3 |\n"

errorsOf :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO [(T.Text, T.Text)]
errorsOf style source files = do
  (errs, _) <- buildMiniErrors fakeProvider True style source files
  pure [(c, diagMessage d) | d <- errs, let DiagnosticCode c = diagCode d]

tableJoinPdfTests :: [TestTree]
tableJoinPdfTests =
  [ testCase "root ADR 0636 I3: a region over two columns is as wide as its columns and the gap, its content within it" $ do
      c <- content horizontalStyle spanned []
      [(xa, ya), (xu, _), (xe, ye), (xk, _), (xo, _)] <- mapM (at c) "あうえ甲乙"
      -- the columns are those of the other cells, 10pt each, and the gap 10pt: the region is 30pt
      approx xa xk
      approx (xo - xk) 20
      approx (xu - xa) 20
      approx xe xa
      assertBool "the fourth character on the next line" (ye < ya)
      forM_ ("あいうえおか" :: String) $ \ch -> do
        (x, _) <- at c ch
        assertBool [ch] (x + 10 <= xk + 30),
    testCase "root ADR 0636 I4: no rule between the columns inside a region over them; the rule runs in the other rows" $ do
      c <- content (styled horizontalStyle "columns = { }\n") spanned []
      (_, ya) <- at c 'あ'
      (_, ye) <- at c 'え'
      (xo, _) <- at c '乙'
      let rs = down (rects c)
      length rs @?= 2
      forM_ rs $ \r -> do
        approx (rx r + rw r / 2) (xo - 5)
        assertBool (show r) (not (ry r < ya && ya < ry r + rh r) && not (ry r < ye && ye < ry r + rh r)),
    testCase "root ADR 0636 I4: the rule between two rows a region joins is left out over its column, from the centre of the rule between the columns" $ do
      c <- content (styled horizontalStyle "rows = { weight = \"0.4pt\" }\ncolumns = { }\n") rowSpanned []
      (xk, yk) <- at c '甲'
      (xv, _) <- at c '値'
      (_, y1) <- at c '1'
      -- the content of the region at the top of its first row
      approx yk y1
      case sortOn (negate . ry) [r | r <- across (rects c), approxEq (rh r) 0.4] of
        [first, second] -> do
          approx (rx first) (xv - 5)
          -- the rule after the last row of the region runs from the start of the table
          approx (rx second) xk
        other -> assertFailure (show other),
    testCase "root ADR 0636 I5: a region over two rows at the end of a column goes to the next with both rows" $ do
      let source = "一。\n\n| 項 | 値 |\n|---|---|\n| 甲 | 1 |\n| 乙 | 2 |\n| [join-up] | 3 |\n"
      -- keep-first-rows = 1 and keep-last-rows = 1, which break the rows as before root ADR 0646
      pages <- miniPdf fakeProvider True (fiveLines <> "\n[tables]\nkeep-first-rows = 1\nkeep-last-rows = 1\n") source [] >>= pageContents
      [(drawn p '甲', drawn p '乙', drawn p '2', drawn p '3') | p <- pages] @?= [(True, False, False, False), (False, True, True, True)],
    testCase "root ADR 0636 I5: without the join the same rows go two and one" $ do
      let source = "一。\n\n| 項 | 値 |\n|---|---|\n| 甲 | 1 |\n| 乙 | 2 |\n| 丙 | 3 |\n"
      -- keep-first-rows = 1 and keep-last-rows = 1, which break the rows as before root ADR 0646
      pages <- miniPdf fakeProvider True (fiveLines <> "\n[tables]\nkeep-first-rows = 1\nkeep-last-rows = 1\n") source [] >>= pageContents
      [(drawn p '甲', drawn p '乙', drawn p '3') | p <- pages] @?= [(True, True, False), (False, False, True)],
    testCase "root ADR 0636, root ADR 0637: G07042 for a region whose rows with the header row do not fit a column, at its first row as written" $ do
      -- three lines of a cell take two grid lines of fiveLines: each row with the header row fits, the three rows of the region do not
      let three = "あ[br]い[br]う"
          joined = "| 項 | 値 |\n|---|---|\n| 甲 | " <> three <> " |\n| [join-up] | " <> three <> " |\n| [join-up] | " <> three <> " |\n"
      errorsOf fiveLines joined [] >>= (@?= [("G07042", "表の 3 行目が見出しの行とともに一ページに収まりません")])
      errorsOf fiveLines (T.replace "[join-up]" "乙" joined) [] >>= (@?= []),
    testCase "root ADR 0636 I3, root ADR 0637 I2: G07163 for a region wider than its columns, none of them auto, at its first row as written" $
      errorsOf horizontalStyle "@column-widths 10pt 10pt\n| 項 | 値 |\n|---|---|\n| abcdefghijkl | [join-left] |\n" []
        >>= (@?= [("G07163", "表の結合したセルが、またがる列の幅に収まりません（3 行目の 1 列目から）")]),
    testCase "root ADR 0636 I7: a cell a[br]b has two lines" $ do
      c <- content horizontalStyle "| h |\n|---|\n| a[br]b |\n" []
      (xa, ya) <- at c 'a'
      (xb, yb) <- at c 'b'
      approx xa xb
      assertBool "b below a" (yb < ya),
    testCase "root ADR 0636 I9: a line break in quotes of a CSV cell is a line, no U+000A drawn and no G08100" $ do
      errorsOf horizontalStyle "@table t.csv\n" [("t.csv", "h\n\"a\nb\"\n")] >>= (@?= [])
      c <- content horizontalStyle "@table t.csv\n" [("t.csv", "h\n\"a\r\nb\"\n")]
      (xa, ya) <- at c 'a'
      (xb, yb) <- at c 'b'
      approx xa xb
      assertBool "b below a" (yb < ya)
      assertBool "no U+000A" (not (drawn c '\n') && not (drawn c '\r')),
    testCase "root ADR 0636 I4: a vertical table reads the rows and the columns in its direction" $ do
      c <- content (styled pdfStyle "columns = { }\n") spanned []
      let gaps = [r | r <- across (rects c), rh r < 0.5, rw r < 100]
      length gaps @?= 2
  ]
