-- | A displayed formula inside a paragraph in the PDF (root ADR 0783): the indents, the spaces, the boxes, the rules, the keeps and the structure.
module DisplayMathPdfSpec (displayMathPdfTests) where

import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Length (Sp (..))
import Golem.Syntax (diagCode)
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | 20 characters of 10pt a line, 15 lines, with a font for the formulas and what is given.
styleOf :: [T.Text] -> BS.ByteString
styleOf extra =
  TE.encodeUtf8 . T.unlines $
    [ "[page]",
      "size = \"A5\"",
      "binding = \"left\"",
      "writing-mode = \"horizontal\"",
      "",
      "[page.grid]",
      "font-size = \"10pt\"",
      "characters = 20",
      "lines = 15",
      "line-pitch = \"16pt\"",
      "columns = 1",
      "position = { top = \"18mm\", gutter = \"15mm\" }",
      "",
      "[fonts.body]",
      "ja = \"fonts/ja.otf\"",
      "latin = \"fonts/latin.otf\"",
      "",
      "[fonts.math]",
      "latin = \"fonts/math.otf\"",
      "",
      "[math]",
      "number = \"({n})\"",
      ""
    ]
      <> extra

fontFiles :: IO [(FilePath, BS.ByteString)]
fontFiles =
  traverse
    (\(to, from) -> (to,) <$> BS.readFile ("../../samples/math/fonts/" <> from))
    [("fonts/ja.otf", "NotoSerifJP-Regular.otf"), ("fonts/latin.otf", "SourceSerif4-Regular.otf"), ("fonts/math.otf", "STIX2Math.otf")]

-- | The grid line and the indent, in characters, of the lines of each page.
linesOf :: [T.Text] -> T.Text -> IO [[(Int, Rational)]]
linesOf extra src = do
  pl <- laid extra src
  pure [[(slot, zw (slIndent sl)) | (slot, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)]] | p <- gridPages pl]
  where
    zw (Sp n) = fromIntegral n / 655360

laid :: [T.Text] -> T.Text -> IO PdfLayout
laid extra src = do
  fonts <- fontFiles
  layoutMiniFonts realProvider miniManifest (styleOf extra) src fonts >>= either (assertFailure . show) (pure . snd)

-- | The grid lines of the lines of each page.
slotsOf :: [T.Text] -> T.Text -> IO [[Int]]
slotsOf extra src = map (map fst) <$> linesOf extra src

-- | How many rectangles the PDF fills: the rules and the backgrounds.
painted :: [T.Text] -> T.Text -> IO Int
painted extra src = do
  fonts <- fontFiles
  length . rulesIn . BS.concat <$> (miniPdf realProvider True (styleOf extra) src fonts >>= inflateAll)

-- | The structure tree of the PDF.
structureOf :: [T.Text] -> T.Text -> IO [T.Text]
structureOf extra src = do
  fonts <- fontFiles
  withSystemTempDirectory "golem-display-math" $ \dir -> do
    writeProject dir miniManifest (styleOf extra) src fonts
    r <- builtStructure (defaultOptions dir) {optFonts = realProvider}
    either (assertFailure . show . map diagCode) (pure . T.lines) r

quote :: [T.Text]
quote = ["[paragraph-styles.quote]", "indent = \"2zw\"", "first-line-indent = \"1zw\"", "space-before = 1", "space-after = 1", ""]

display :: [T.Text]
display = ["[paragraph-styles.display-math]", "space-before = 2", "space-after = 3", "space-between = 1", ""]

math :: T.Text -> T.Text
math tex = "@math\n```math\n" <> tex <> "\n```\n"

displayMathPdfTests :: TestTree
displayMathPdfTests =
  testGroup
    "a displayed formula inside a paragraph in the PDF (root ADR 0783)"
    [ testCase "root ADR 0783 I10: only the first text has the first-line indent, and every text the indent" $ do
        joined <- linesOf quote ("@style quote\n前の文\n" <> math "x = 1" <> "後の文\n")
        joined @?= [[(0, 3), (2, 0), (4, 2)]]
        apart <- linesOf quote ("@style quote\n前の文\n\n" <> math "x = 1" <> "\n@style quote\n後の文\n")
        apart @?= [[(0, 3), (2, 0), (4, 3)]],
      testCase "root ADR 0783 I10: no text has the first-line indent when a formula is first" $ do
        ls <- linesOf quote ("@style quote\n:::\n" <> math "x = 1" <> "後の文\n:::\n")
        ls @?= [[(0, 0), (2, 2)]],
      testCase "root ADR 0783 I10: opening-indent is of the first text alone" $ do
        let style = ["[paragraph-styles.quote]", "first-line-indent = \"1zw\"", "opening-indent = \"half\"", ""]
        ls <- linesOf style ("@style quote\n「前」\n" <> math "x = 1" <> "「後」\n")
        ls @?= [[(0, 1 / 2), (2, 0), (4, 0)]],
      testCase "root ADR 0783 I10: the space beside a formula is that of display-math, the space of the style is around the paragraph" $ do
        slots <- slotsOf (quote <> display) ("本文\n\n@style quote\n前の文\n" <> math "x = 1" <> math "y = 2" <> "後の文\n\n本文\n")
        slots @?= [[0, 2, 5, 7, 11, 13]],
      testCase "root ADR 0783 I10: keep-all-lines keeps the text and the formula together" $ do
        let quoteOnly = ["[paragraph-styles.quote]", "first-line-indent = \"0zw\"", ""]
            style = quoteOnly <> ["keep-all-lines = true", ""]
            before = T.replicate 14 "本文\n\n"
            source = "@style quote\n前の文\n" <> math "x = 1" <> "後の文\n"
        loose <- slotsOf quoteOnly (before <> source)
        kept <- slotsOf style (before <> source)
        map length loose @?= [15, 2]
        map length kept @?= [14, 3],
      testCase "root ADR 0783 I10: one box is around the text and the formula" $ do
        let style = ["[color.swatches]", "gray = { cmyk = [0, 0, 0, 20] }", "", "[paragraph-styles.quote]", "background = \"gray\"", ""]
        painted style ("@style quote\n前の文\n" <> math "x = 1" <> "後の文\n") >>= (@?= 1),
      testCase "root ADR 0783 I10: the rule before is before the first part, the rule after after the last" $ do
        let style = ["[paragraph-styles.quote]", "rule-before = { weight = \"1pt\", space-after = \"3pt\" }", "rule-after = { weight = \"1pt\", space-before = \"3pt\" }", ""]
        painted style ("@style quote\n前の文\n" <> math "x = 1" <> "後の文\n") >>= (@?= 2)
        painted style ("@style quote\n前の文\n" <> math "x = 1") >>= (@?= 2),
      testCase "root ADR 0783 I10: a style that keeps its lines keeps those of each text" $ do
        let style = ["[paragraph-styles.quote]", "line-breaks = \"keep\"", ""]
        slots <- slotsOf style ("@style quote\n一行め\n二行め\n" <> math "x = 1" <> "三行め\n四行め\n")
        slots @?= [[0, 1, 3, 5, 6]],
      testCase "root ADR 0783 I10: a paragraph of a theorem that starts with a formula has its word on a line of its own" $ do
        let style = ["[theorems.theorem]", "name = \"定理\"", "numbered = false", "", "[paragraph-styles.theorem]", "first-line-indent = \"1zw\"", ""]
        ls <- linesOf style ("@style theorem\n:::\n" <> math "x = 1" <> "後の文\n:::\n")
        ls @?= [[(0, 1), (2, 0), (4, 0)]],
      testCase "root ADR 0783 I11: the PDF has one P with a Formula for each row" $ do
        t <- structureOf [] ("前の文\n" <> math "\\begin{align}\nx &= 1 \\\\\ny &= 2\n\\end{align}" <> "後の文\n")
        let depth l = T.length (T.takeWhile (== ' ') l)
            named n = [l | l <- t, T.takeWhile (/= ' ') (T.strip l) == n]
        length (named "P") @?= 1
        length (named "Formula") @?= 2
        sort (map depth (named "Formula")) @?= map ((+ 2) . depth) (named "P" <> named "P")
    ]
