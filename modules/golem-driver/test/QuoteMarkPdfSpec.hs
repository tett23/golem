{- | I3 and I4 of root ADR 0631 in the PDF: a mark [q] places that is no
bracket and no character of both scripts is set as an opening or a
closing bracket, its aki and its line breaking those of 「 and 」 (I3); a
mark of both scripts is set as the same character written directly, in
the same font and class (I4).
-}
module QuoteMarkPdfSpec (quoteMarkPdfTests) where

import Data.ByteString qualified as BS
import Data.Text qualified as T
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | Each glyph drawn: the character of the fake fonts (the glyph is the code point) and its origin.
placed :: BS.ByteString -> T.Text -> IO [(Int, BS.ByteString, BS.ByteString)]
placed page source = do
  pdf <- miniPdf fakeProvider True page (source <> "\n") []
  content <- BS.concat <$> pageContents pdf
  pure [(dGlyph d, dX d, dY d) | d <- drawnGlyphs content]

-- | The glyphs of ❝ and ❞ read as those of 「 and 」.
asKagi :: (Int, a, b) -> (Int, a, b)
asKagi (g, x, y)
  | g == fromEnum '❝' = (fromEnum '「', x, y)
  | g == fromEnum '❞' = (fromEnum '」', x, y)
  | otherwise = (g, x, y)

-- | I3: the paragraph with [q "❝❞"] is set as the one with 「」 in their place.
asBrackets :: String -> BS.ByteString -> T.Text -> T.Text -> TestTree
asBrackets name page quoted kagi = testCase name $ do
  q <- placed page quoted
  k <- placed page kagi
  map asKagi q @?= k

-- | The Japanese and the Latin fonts of the body (root ADR 0628).
realFonts :: IO [(FilePath, BS.ByteString)]
realFonts = do
  noto <- notoBytes
  sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  pure [("fonts/noto.otf", noto), ("fonts/sans.otf", sans)]

-- | I4: the paragraph with [q] draws what the one written directly draws.
sameAsWritten :: String -> BS.ByteString -> T.Text -> T.Text -> TestTree
sameAsWritten name page quoted written = testCase name $ do
  files <- realFonts
  let style = page <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/sans.otf\"\n"
      drawn source = do
        pdf <- miniPdf realProvider True style (source <> "\n") files
        drawnGlyphs . BS.concat <$> pageContents pdf
  q <- drawn quoted
  w <- drawn written
  q @?= w

quoteMarkPdfTests :: TestTree
quoteMarkPdfTests =
  testGroup
    "the marks [q] places in the PDF (root ADR 0631)"
    [ asBrackets "root ADR 0631 I3: [q \"❝❞\": 東京]と言った。 is set as 「東京」と言った。" horizontalStyle "[q \"❝❞\": 東京]と言った。" "「東京」と言った。",
      asBrackets "root ADR 0631 I3: in vertical text" pdfStyle "彼は[q \"❝❞\": 東京]、[q \"❝❞\": 大阪]と言った。" "彼は「東京」、「大阪」と言った。",
      -- the line holds 12 characters: ❞ is the 13th, at the start of the second line
      asBrackets
        "root ADR 0631 I3: the closing mark does not start a line"
        horizontalStyle
        "[q \"❝❞\": 一二三四五六七八九十一]と言った。"
        "「一二三四五六七八九十一」と言った。",
      -- ❝ is the 12th, at the end of the first line
      asBrackets
        "root ADR 0631 I3: the opening mark does not end a line"
        horizontalStyle
        "一二三四五六七八九十一[q \"❝❞\": 東京]と言った。"
        "一二三四五六七八九十一「東京」と言った。",
      testCase "root ADR 0631 I3: ❝ and ❞ written directly are no brackets, and are set otherwise" $ do
        q <- placed horizontalStyle "[q \"❝❞\": 一二三四五六七八九十一]と言った。"
        w <- placed horizontalStyle "❝一二三四五六七八九十一❞と言った。"
        assertBool "the same positions" (q /= w)
        q' <- placed horizontalStyle "一二三四五六七八九十一[q \"❝❞\": 東京]と言った。"
        w' <- placed horizontalStyle "一二三四五六七八九十一❝東京❞と言った。"
        assertBool "the same positions" (q' /= w'),
      sameAsWritten "root ADR 0631 I4: He said [q \"“”\": Tokyo]. in a Japanese book" horizontalStyle "He said [q \"“”\": Tokyo]." "He said “Tokyo”.",
      sameAsWritten "root ADR 0631 I4: [lang en: [q: Tokyo]]" horizontalStyle "[lang en: [q: Tokyo]]" "[lang en: “Tokyo”]",
      sameAsWritten "root ADR 0631 I4: [q \"“”\": 東京]と言った。, Japanese on both sides" horizontalStyle "[q \"“”\": 東京]と言った。" "“東京”と言った。",
      sameAsWritten "root ADR 0631 I4: [q: 東京と[q: 大阪]] in vertical text" pdfStyle "[q: 東京と[q: 大阪]]" "「東京と『大阪』」"
    ]
