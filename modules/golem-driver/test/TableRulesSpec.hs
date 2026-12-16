{- | The rules of tables by their table styles in the PDF (root ADR 0526):
I2 to I6, I9 and I10, with the HTML class and style sheet of a table
style.
-}
module TableRulesSpec (tableRulesTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (sort, sortOn)
import Data.Text qualified as T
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

content :: BS.ByteString -> T.Text -> IO BS.ByteString
content style source = miniPdf fakeProvider True style source [] >>= fmap BS.concat . inflateAll

-- | The content of each page.
pagesOf :: BS.ByteString -> T.Text -> IO [BS.ByteString]
pagesOf style source = miniPdf fakeProvider True style source [] >>= pageContents

approx :: Rational -> Rational -> Assertion
approx a b = assertBool (show (fromRational a :: Double, fromRational b :: Double)) (abs (a - b) < 1 / 100)

-- | The x in pt of the first glyph of a character drawn.
xOf :: BS.ByteString -> Char -> IO Rational
xOf c0 c = case [ptToRational (dX d) | d <- drawnGlyphs c0, dGlyph d == fromEnum c] of
  (x : _) -> pure x
  [] -> assertFailure ("no " <> [c])

-- | The y in pt of the first glyph of a character drawn.
yOf :: BS.ByteString -> Char -> IO Rational
yOf c0 c = case [ptToRational (dY d) | d <- drawnGlyphs c0, dGlyph d == fromEnum c] of
  (y : _) -> pure y
  [] -> assertFailure ("no " <> [c])

-- | A style with the table style t of the rules given, by [tables] table-style.
styled :: BS.ByteString -> BS.ByteString -> BS.ByteString
styled base rules = base <> "\n[tables]\ntable-style = \"t\"\n\n[table-styles.t]\n" <> rules

-- | A table of n columns, a header row and one body row, the cells of one character.
columnsTable :: Int -> T.Text
columnsTable n =
  let cells cs = "| " <> T.intercalate " | " (map T.singleton cs) <> " |\n"
   in cells (take n "項値名") <> "|" <> T.replicate n "---|" <> "\n" <> cells (take n "一二三")

centre :: R -> (Rational, Rational)
centre r = (rx r + rw r / 2, ry r + rh r / 2)

tableRulesTests :: [TestTree]
tableRulesTests =
  [ testCase "root ADR 0526 I2: a table of one column with columns has no rule between the columns" $ do
      c <- content (styled horizontalStyle "columns = { }\n") (columnsTable 1)
      down (rects c) @?= []
      length (across (rects c)) @?= 3,
    testCase "root ADR 0526 I2, I5: a table of two columns with columns has one rule, in the middle of the gap" $ do
      c <- content (styled horizontalStyle "columns = { }\n") (columnsTable 2)
      [r] <- pure (down (rects c))
      x2 <- xOf c '値'
      -- the gap is one character of the cells, 10pt
      approx (fst (centre r)) (x2 - 5)
      approx (rw r) 0.3,
    testCase "root ADR 0526 I2, I5: a vertical table of three columns with columns has two rules, in the middle of the gaps" $ do
      c <- content (styled pdfStyle "columns = { }\n") (columnsTable 3)
      let bands = across (rects c)
          gaps = [r | r <- bands, rh r < 0.5, rw r < 100]
      [y2, y3] <- mapM (yOf c) "値名"
      length gaps @?= 2
      -- each rule half the gap above the top of the em box of its column
      forM_ (zip (sortOn (negate . ry) gaps) [y2, y3]) $ \(r, y) ->
        assertBool (show (centre r, y)) (snd (centre r) > y),
    testCase "root ADR 0526 I3: a table of one body row with rows has no rule between the body rows" $ do
      c <- content (styled horizontalStyle "rows = { weight = \"0.4pt\" }\n") (columnsTable 2)
      [r | r <- across (rects c), approxEq (rh r) 0.4] @?= [],
    testCase "root ADR 0526 I3: three body rows on two pages as two and one have one rule on the first and none on the next" $ do
      let source = "一。\n\n| 項 | 値 |\n|---|---|\n| 甲 | 1 |\n| 乙 | 2 |\n| 丙 | 3 |\n"
      -- keep-first-rows = 1 and keep-last-rows = 1 break the three rows as two and one (root ADR 0646)
      pages <- pagesOf (replaceIn "table-style = \"t\"\n" "table-style = \"t\"\nkeep-first-rows = 1\nkeep-last-rows = 1\n" (styled fiveLines "rows = { weight = \"0.4pt\" }\n")) source
      [length [r | r <- across (rects p), approxEq (rh r) 0.4] | p <- pages] @?= [1, 0]
      -- the last row of each part has the rule after the part alone
      [length [r | r <- across (rects p), approxEq (rh r) 0.6] | p <- pages] @?= [2, 2],
    testCase "root ADR 0526 I4: a table with columns alone has the widths of the table without them" $ do
      let source = "| 項目 | 値 |\n|---|---|\n| 幅 | " <> T.replicate 20 "あ" <> " |\n"
      plain <- content horizontalStyle source
      ruled <- content (styled horizontalStyle "columns = { }\n") source
      a <- mapM (xOf plain) ("項値幅あ" :: String)
      b <- mapM (xOf ruled) ("項値幅あ" :: String)
      a @?= b,
    testCase "root ADR 0526 I9: frame-start on a table wider than the line takes half a gap from the line for the columns" $ do
      -- 120pt less a gap of 10pt and half a gap: two columns of 52.5pt
      let source = "| " <> T.replicate 8 "あ" <> " | " <> T.replicate 8 "い" <> " |\n|---|---|\n| 甲 | 乙 |\n"
      plain <- content horizontalStyle source
      c <- content (styled horizontalStyle "frame-start = { }\n") source
      [a0, i0] <- mapM (xOf plain) "あい"
      [a, i] <- mapM (xOf c) "あい"
      approx (i0 - a0) 65
      approx (a - a0) 5
      approx (i - a) 62.5
      [r] <- pure (down (rects c))
      approx (fst (centre r)) a0,
    testCase "root ADR 0526 I9: frame-start and frame-end on a table narrower than the line keep the natural widths" $ do
      c <- content (styled horizontalStyle "frame-start = { }\nframe-end = { }\n") (columnsTable 2)
      plain <- content horizontalStyle (columnsTable 2)
      [k0, v0] <- mapM (xOf plain) "項値"
      [k, v] <- mapM (xOf c) "項値"
      approx (k - k0) 5
      approx (v - k) (v0 - k0)
      let xs = sort (map (fst . centre) (down (rects c)))
      length xs @?= 2
      approx (minimum xs) k0
      -- half a gap after the end of the last column, of one character
      approx (last xs) (v + 10 + 5),
    testCase "root ADR 0526 I6: the rules between the columns run from the centre of frame-before to that of frame-after" $ do
      c <- content (styled horizontalStyle "columns = { }\n") (columnsTable 2)
      [r] <- pure (down (rects c))
      let tops = [snd (centre h) | h <- across (rects c), approxEq (rh h) 0.6]
      approx (ry r + rh r) (maximum tops)
      approx (ry r) (minimum tops),
    testCase "root ADR 0526 I6: without frame-before, the rules between the columns start c outside the ink of the first row" $ do
      on <- content (styled horizontalStyle "columns = { }\n") (columnsTable 2)
      off <- content (styled horizontalStyle "columns = { }\nframe-before = false\n") (columnsTable 2)
      [a] <- pure (down (rects on))
      [b] <- pure (down (rects off))
      b @?= a
      length (across (rects off)) @?= 2,
    testCase "root ADR 0526 I10: the thick line of thick-thin between vertical columns is at the start of the lines, above" $ do
      c <- content (styled pdfStyle "columns = { weight = \"1pt\", style = \"thick-thin\" }\n") (columnsTable 2)
      let parts = [r | r <- across (rects c), rw r < 100, rh r < 1]
      case sortOn (negate . ry) parts of
        [upper, lower] -> assertBool (show parts) (rh upper > rh lower)
        _ -> assertFailure (show parts),
    testCase "root ADR 0526 I10: the thick line of thick-thin of frame-after is outside the table, below" $ do
      c <- content (styled horizontalStyle "frame-after = { weight = \"1pt\", style = \"thick-thin\" }\n") (columnsTable 2)
      let parts = sortOn ry [r | r <- across (rects c), rh r > 0.2, rh r < 0.6, not (approxEq (rh r) 0.3)]
      case parts of
        [lower, upper] -> assertBool (show parts) (rh lower > rh upper)
        _ -> assertFailure (show parts),
    testCase "root ADR 0526: the rules of a table style are drawn by a name of [line-styles], with its swatch" $ do
      let style = styled horizontalStyle "columns = \"red\"\n" <> "\n[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[line-styles.red]\ncolor = \"red\"\n"
      c <- content style (columnsTable 2)
      length (down (rects c)) @?= 1
      assertBool "the swatch" ("0 1 1 0 k" `BS.isInfixOf` c || "1 1 0 k" `BS.isInfixOf` c),
    testCase "root ADR 0526: a table with @style takes its style, another [tables] table-style" $ do
      let style = styled horizontalStyle "columns = { }\n" <> "\n[table-styles.plain]\n"
      c <- content style ("@style plain\n" <> columnsTable 2 <> "\n本文。\n\n" <> columnsTable 2)
      length (down (rects c)) @?= 1,
    testCase "root ADR 0526: HTML puts the class of a table style that is not default, and its rules in the style sheet" $ do
      let style = styled horizontalStyle "columns = { }\nframe-before = false\n"
      (page, css) <- htmlMini style (columnsTable 2)
      assertBool (T.unpack page) ("<table class=\"table-style-t\">" `T.isInfixOf` page)
      assertBool (T.unpack css) ("table.table-style-t" `T.isInfixOf` css)
      assertBool (T.unpack css) ("border-inline-start: 0.3pt solid" `T.isInfixOf` css)
      assertBool (T.unpack css) ("border-block-start: none" `T.isInfixOf` css),
    testCase "root ADR 0526 I1: HTML of a book without table styles has no class nor rules of them" $ do
      (page, css) <- htmlMini horizontalStyle (columnsTable 2)
      assertBool (T.unpack page) (not ("table-style" `T.isInfixOf` page))
      assertBool (T.unpack css) (not ("table-style" `T.isInfixOf` css))
  ]
  where
    approxEq a b = abs (a - b) < 1 / 100
