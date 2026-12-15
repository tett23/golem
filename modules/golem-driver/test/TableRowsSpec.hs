{- | The body rows kept on each side of a break of a table (root ADR
0646): every table of 1 to 8 body rows after 0 to 5 lines of a paragraph,
on pages of 6 lines, the break moved one line at a time.
-}
module TableRowsSpec (tests, rowParts) where

import Control.Monad (forM_, unless)
import Data.ByteString qualified as BS
import Data.List (groupBy)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..))
import Support (buildMini, fakeProvider, horizontalStyle, layoutOk, replaceIn, setLineText)
import Test.Tasty
import Test.Tasty.HUnit

-- | The pages of 6 lines, the body of keep-first-lines and keep-last-lines 1, and the [tables] keys given.
style :: [(T.Text, T.Text)] -> BS.ByteString
style keys =
  replaceIn "lines = 30" "lines = 6" horizontalStyle
    <> "\n[paragraph-styles.body]\nkeep-first-lines = 1\nkeep-last-lines = 1\n"
    <> (if null keys then BS.empty else TE.encodeUtf8 ("\n[tables]\n" <> T.concat [k <> " = " <> v <> "\n" | (k, v) <- keys]))

-- | A paragraph of @filler@ lines, then a table of a header row and @n@ body rows.
source :: Int -> Int -> T.Text
source filler n =
  (if filler == 0 then "" else T.intercalate "\\\n" (replicate filler "f") <> "\n\n")
    <> "@column-widths 4zw\n| h |\n| --- |\n"
    <> T.concat (replicate n "| r |\n")

-- | The body rows of the table in each part, in order: the parts are the columns that hold any.
rowParts :: PdfLayout -> [Int]
rowParts layout =
  map length . groupBy (==) $
    [ (poNumber p, poColumn p)
    | p <- plPages layout,
      (_, SLine ident) <- poSlots p,
      Just cells <- [Map.lookup ident (plTableLines layout)],
      any ((== "r") . T.strip . setLineText . snd) cells
    ]

-- | Whether the notice of a table not broken as its keys ask is given.
noticed :: PdfLayout -> Bool
noticed layout = any ((== DiagnosticCode "G07171") . diagCode) (plNotices layout)

-- | Whether every break has kf rows or more before it and kl or more after it.
keptAt :: Int -> Int -> [Int] -> Bool
keptAt kf kl parts = all (>= kf) (dropLast parts) && all (>= kl) (drop 1 parts)
  where
    dropLast xs = take (length xs - 1) xs

cases :: [(Int, Int)]
cases = [(f, n) | f <- [0 .. 5], n <- [1 .. 8]]

tests :: TestTree
tests =
  testGroup
    "the body rows kept at table breaks (root ADR 0646)"
    [ testCase "root ADR 0646 I1: every break of a table has 2 body rows or more before it and after it, by default" $
        forM_ cases $ \(f, n) -> do
          (_, layout) <- layoutOk (style []) (source f n) []
          unless (noticed layout) $ assertBool (show (f, n, rowParts layout)) (keptAt 2 2 (rowParts layout)),
      testCase "root ADR 0646 I1: every break keeps the rows of keep-first-rows = 3 and keep-last-rows = 2" $
        forM_ cases $ \(f, n) -> do
          (_, layout) <- layoutOk (style [("keep-first-rows", "3"), ("keep-last-rows", "2")]) (source f n) []
          unless (noticed layout) $ assertBool (show (f, n, rowParts layout)) (keptAt 3 2 (rowParts layout)),
      testCase "root ADR 0646 I2: a table of fewer body rows than keep-first-rows + keep-last-rows is not broken" $
        forM_ [(f, n) | (f, n) <- cases, n < 4] $ \(f, n) -> do
          (_, layout) <- layoutOk (style []) (source f n) []
          unless (noticed layout) $ assertEqual (show (f, n)) [n] (rowParts layout),
      testCase "root ADR 0646 I3: with keep-first-rows = 1 and keep-last-rows = 1 the tables are broken as before the ADR" $ do
        parts <- mapM (\(f, n) -> rowParts . snd <$> layoutOk (style [("keep-first-rows", "1"), ("keep-last-rows", "1")]) (source f n) []) cases
        parts @?= beforeAdr,
      testCase "root ADR 0646 I2: a table of 3 body rows at the end of a page goes whole to the next page" $ do
        (_, layout) <- layoutOk (style []) (source 3 3) []
        rowParts layout @?= [3],
      testCase "root ADR 0646 I1: a table of 4 body rows with 2 on the page before is broken 2 and 2" $ do
        (_, layout) <- layoutOk (style []) (source 2 4) []
        rowParts layout @?= [2, 2],
      testCase "root ADR 0646 I1: a table of 8 body rows with 1 on the page before goes whole to the next page" $ do
        (_, layout) <- layoutOk (style []) (source 3 8) []
        rowParts layout @?= [5, 3],
      testCase "root ADR 0646 I1: a table whose last row alone would go on keeps two rows after the break" $ do
        -- 6 rows of which 5 fit after the header: 4 and 2
        (_, layout) <- layoutOk (style []) (source 0 6) []
        rowParts layout @?= [4, 2],
      testCase "root ADR 0646: a table that no column can break so gives the notice once and is broken as before" $ do
        -- keep-first-rows = 6 cannot be met on pages of 6 lines with a header row
        (_, layout) <- layoutOk (style [("keep-first-rows", "6")]) (source 0 8) []
        length (filter ((== DiagnosticCode "G07171") . diagCode) (plNotices layout)) @?= 1
        rowParts layout @?= [5, 3],
      testCase "root ADR 0646: the values of keep-first-rows and keep-last-rows are checked as keep-first-lines is" $ do
        let codes v = fst <$> buildMini fakeProvider True (style [("keep-first-rows", v)]) "x\n" []
            lastCodes v = fst <$> buildMini fakeProvider True (style [("keep-last-rows", v)]) "x\n" []
        zero <- codes "0"
        negative <- codes "-1"
        text <- codes "\"2\""
        lastZero <- lastCodes "0"
        assertBool (show zero) (DiagnosticCode "G03143" `elem` zero)
        assertBool (show negative) (DiagnosticCode "G02103" `elem` negative)
        assertBool (show text) (DiagnosticCode "G03142" `elem` text)
        assertBool (show lastZero) (DiagnosticCode "G03143" `elem` lastZero)
    ]

-- | The parts of 'cases' before root ADR 0646, without the keys, taken from the pagination before it.
beforeAdr :: [[Int]]
beforeAdr =
  [ [1],
    [2],
    [3],
    [4],
    [5],
    [5, 1],
    [5, 2],
    [5, 3],
    [1],
    [2],
    [3],
    [3, 1],
    [3, 2],
    [3, 3],
    [3, 4],
    [3, 5],
    [1],
    [2],
    [2, 1],
    [2, 2],
    [2, 3],
    [2, 4],
    [2, 5],
    [2, 5, 1],
    [1],
    [1, 1],
    [1, 2],
    [1, 3],
    [1, 4],
    [1, 5],
    [1, 5, 1],
    [1, 5, 2],
    [1],
    [2],
    [3],
    [4],
    [5],
    [5, 1],
    [5, 2],
    [5, 3],
    [1],
    [2],
    [3],
    [4],
    [5],
    [5, 1],
    [5, 2],
    [5, 3]
  ]
