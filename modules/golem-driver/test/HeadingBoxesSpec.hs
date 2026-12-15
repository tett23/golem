{- | The boxes of headings through the driver (root ADR 0720): a book
without a box keeps its PDF (I1), the rectangle of the box (I2), the
lines of the heading and of what follows it (I3), the notice of a box past
the area of the grid lines of its heading (I5) and the CSS of h<l>.
-}
module HeadingBoxesSpec (headingBoxesTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Typeset (PdfLayout (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The swatch of the tests.
swatches :: BS.ByteString
swatches = "\n[color.swatches]\ngray = { cmyk = [0, 0, 0, 10] }\n"

-- | horizontalStyle (10pt on a pitch of 15pt, 12 characters a line) with a heading of 14pt in three grid lines, and the keys given.
styleWith :: T.Text -> BS.ByteString
styleWith keys = horizontalStyle <> swatches <> "\n[headings.2]\nsize = \"14pt\"\nlines = 3\n" <> TE.encodeUtf8 keys

-- | A section heading between two paragraphs.
source :: T.Text
source = "前。\n\n## 節\n\n本文。\n"

-- | The content streams of the pages of a book.
contentsOf :: BS.ByteString -> IO [BS.ByteString]
contentsOf style = miniPdf fakeProvider True style source [] >>= pageContents

-- | The rectangles filled, in pt: x, y, width, height.
rects :: [BS.ByteString] -> [[Rational]]
rects = map (map ptToRational) . concatMap rulesIn

-- | The notices of the layout, described.
noticesOf :: BS.ByteString -> IO [(T.Text, T.Text)]
noticesOf style = do
  (_, pl) <- layoutOk style source []
  pure [(c, m) | (c, m, _, _, _) <- map described (plNotices pl)]

headingBoxesTests :: TestTree
headingBoxesTests =
  testGroup
    "the boxes of headings through the driver (root ADR 0720)"
    [ testCase "root ADR 0720 I1: the five keys without a background or a border, and false, leave the PDF as without them" $ do
        plain <- miniPdf fakeProvider True (styleWith "") source []
        keys <- miniPdf fakeProvider True (styleWith "padding = \"1zw\"\nborder-width = \"1pt\"\nborder-style = \"dashed\"\nborder-sides = [\"start\"]\nborder-radius = \"2mm\"\n") source []
        off <- miniPdf fakeProvider True (styleWith "background = false\nborder = false\npadding = \"1zw\"\n") source []
        -- the same but for the ID, which comes from style.toml
        plainStreams <- inflateAll plain
        inflateAll keys >>= (@?= plainStreams)
        inflateAll off >>= (@?= plainStreams)
        rects <$> pageContents plain >>= (@?= []),
      testCase "root ADR 0720 I2: the box of a heading of 14pt is the measure of the column along the line, and 14pt with 0.5zw on either side across it" $ do
        boxed <- contentsOf (styleWith "background = \"gray\"\n")
        case rects boxed of
          [[_, y, w, h]] -> do
            w @?= 120
            h @?= 14 + 2 * 7
            -- the baseline of the heading is inside the box
            let baselines = [ptToRational (dY g) | g <- concatMap drawnGlyphs boxed, dSize g == "14"]
            assertBool (show (y, baselines)) (not (null baselines) && all (\b -> b > y && b < y + h) baselines)
          other -> assertFailure (show other),
      testCase "root ADR 0720 I2: a padding of 3pt makes the box 20pt across the lines" $ do
        boxed <- contentsOf (styleWith "background = \"gray\"\npadding = \"3pt\"\n")
        map (!! 3) (rects boxed) @?= [20],
      testCase "root ADR 0720 I3: the box changes neither the lines of the heading nor those after it" $ do
        plain <- contentsOf (styleWith "")
        forM_ ["background = \"gray\"\n", "background = \"gray\"\npadding = \"15.5000152587890625pt\"\n", "border = \"gray\"\nborder-width = \"2pt\"\nborder-radius = \"3pt\"\n"] $ \keys -> do
          boxed <- contentsOf (styleWith keys)
          (keys, concatMap drawnGlyphs boxed) @?= (keys, concatMap drawnGlyphs plain)
        (_, plainLayout) <- layoutOk (styleWith "") source []
        (_, boxedLayout) <- layoutOk (styleWith "background = \"gray\"\npadding = \"16pt\"\n") source []
        plHeadings boxedLayout @?= plHeadings plainLayout,
      testCase "root ADR 0720 I5: a box inside the three grid lines of 45pt, or on their ends, is no notice; one sp past them is one" $ do
        -- the heading of 14pt is 13pt after the face of its first grid line, which is 2.5pt after its line box: 15.5pt to either end
        inside <- noticesOf (styleWith "background = \"gray\"\npadding = \"3pt\"\n")
        inside @?= []
        onEnds <- noticesOf (styleWith "background = \"gray\"\npadding = \"15.5pt\"\n")
        onEnds @?= []
        past <- noticesOf (styleWith "background = \"gray\"\npadding = \"15.5000152587890625pt\"\n")
        past @?= [("G07170", "見出しの囲みが行取りの領域からはみ出します（2 の見出し: 節）")]
        -- drawn as it is
        boxed <- contentsOf (styleWith "background = \"gray\"\npadding = \"15.5000152587890625pt\"\n")
        length (rects boxed) @?= 1,
      testCase "root ADR 0720 I5: a heading without a box is no notice, whatever its padding" $
        noticesOf (styleWith "padding = \"40pt\"\n") >>= (@?= []),
      testCase "root ADR 0720 I2: HTML: h<l> takes the declarations of the box as a paragraph style does" $ do
        (_, css) <- htmlMini (styleWith "background = \"gray\"\npadding = \"0.4zw\"\nborder-radius = \"1.5mm\"\n") source
        let h2 = filter ("h2 {" `T.isPrefixOf`) (T.lines css)
        assertBool (T.unpack (T.unlines h2)) (any (\l -> all (`T.isInfixOf` l) ["background-color: rgb(", "padding: 0.4em", "border-start-start-radius: 4.252pt"]) h2)
        (_, plainCss) <- htmlMini (styleWith "") source
        assertBool "no box" (not (any (\l -> "h2 {" `T.isPrefixOf` l && "padding" `T.isInfixOf` l) (T.lines plainCss)))
    ]
