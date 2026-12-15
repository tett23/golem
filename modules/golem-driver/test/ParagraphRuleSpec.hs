-- | The rules of paragraph styles and headings (golem-driver ADR 0027, 0028).
module ParagraphRuleSpec (paragraphRuleTests) where

import Control.Monad (forM_, zipWithM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isSuffixOf, nub)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Layout.Paginate (HeadingBlock (..), PageOutAt (..), Slotted (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | Two lengths in pt within 1/100pt.
near :: Rational -> Rational -> Assertion
near a b = assertBool (show (fromRational a :: Double, fromRational b :: Double)) (abs (a - b) < 1 / 100)

mmPt :: Rational -> Rational
mmPt mm = mm * 72 / 25.4

-- | The rectangles filled, as x, y, width and height in pt.
rects :: BS.ByteString -> [(Rational, Rational, Rational, Rational)]
rects content = [(ptToRational x, ptToRational y, ptToRational w, ptToRational h) | [x, y, w, h] <- rulesIn content]

-- | The origin of the first glyph of a character.
glyphAt :: BS.ByteString -> Char -> IO (Rational, Rational)
glyphAt content c = case [(ptToRational (dX d), ptToRational (dY d)) | d <- drawnGlyphs content, dGlyph d == fromEnum c] of
  (p : _) -> pure p
  [] -> assertFailure ("no " <> [c])

-- | A style with a paragraph style sec of the rule before written.
withRule :: BS.ByteString -> BS.ByteString -> BS.ByteString
withRule style r = style <> "\n[paragraph-styles.sec]\nrule-before = { " <> r <> " }\n"

section :: T.Text
section = "前。\n\n@style sec\n  節。\n"

-- | A style with a paragraph style sec of a rule (rule-before or rule-after) written.
withRuleKey :: BS.ByteString -> BS.ByteString -> BS.ByteString -> BS.ByteString
withRuleKey key style r = style <> "\n[paragraph-styles.sec]\n" <> key <> " = { " <> r <> " }\n"

-- | horizontalStyle laid out freely (root ADR 0397).
freeStyle :: BS.ByteString
freeStyle = replaceIn "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" horizontalStyle

{- | The rules drawn, and the origins of the first glyphs of 節 (or 章) and
後, of a source with a paragraph before and after the ruled one.
-}
ruleLayout :: BS.ByteString -> T.Text -> Char -> IO ([(Rational, Rational, Rational, Rational)], (Rational, Rational), (Rational, Rational))
ruleLayout style source c = do
  content <- miniPdf fakeProvider True style source [] >>= fmap BS.concat . inflateAll
  ruled <- glyphAt content c
  next <- glyphAt content '後'
  pure (rects content, ruled, next)

-- | The rules of root ADR 0649: the space not written is the one written.
mirrorTests :: [TestTree]
mirrorTests =
  [ testCase "root ADR 0649 I1: grid: a rule after with the inner space 0.25zw alone is drawn and followed as with both spaces 0.25zw" $ do
      one <- ruleLayout (withRuleKey "rule-after" horizontalStyle "weight = \"0.5pt\", space-before = \"0.25zw\"") sectioned '節'
      both <- ruleLayout (withRuleKey "rule-after" horizontalStyle "weight = \"0.5pt\", space-before = \"0.25zw\", space-after = \"0.25zw\"") sectioned '節'
      one @?= both,
    testCase "root ADR 0649 I1: grid: a rule before with the outer space 1mm alone is drawn and followed as with both spaces 1mm" $ do
      one <- ruleLayout (withRuleKey "rule-before" horizontalStyle "weight = \"0.5pt\", space-before = \"1mm\"") sectioned '節'
      both <- ruleLayout (withRuleKey "rule-before" horizontalStyle "weight = \"0.5pt\", space-before = \"1mm\", space-after = \"1mm\"") sectioned '節'
      one @?= both,
    testCase "root ADR 0649 I1: free placement: a rule after with the inner space 0.25zw alone is as with both" $ do
      one <- ruleLayout (withRuleKey "rule-after" freeStyle "weight = \"0.5pt\", space-before = \"0.25zw\"") sectioned '節'
      both <- ruleLayout (withRuleKey "rule-after" freeStyle "weight = \"0.5pt\", space-before = \"0.25zw\", space-after = \"0.25zw\"") sectioned '節'
      one @?= both,
    testCase "root ADR 0649 I1: free placement: a rule before with the outer space 1mm alone is as with both" $ do
      one <- ruleLayout (withRuleKey "rule-before" freeStyle "weight = \"0.5pt\", space-before = \"1mm\"") sectioned '節'
      both <- ruleLayout (withRuleKey "rule-before" freeStyle "weight = \"0.5pt\", space-before = \"1mm\", space-after = \"1mm\"") sectioned '節'
      one @?= both,
    testCase "root ADR 0649 I1: a heading rule after with the inner space alone is as with both, in both placements" $ do
      let heading st r = st <> "\n[headings.1]\nrule-after = { weight = \"0.5pt\", " <> r <> " }\n"
      forM_ [horizontalStyle, freeStyle] $ \st -> do
        one <- ruleLayout (heading st "space-before = \"0.25zw\"") "# 章\n\n後。\n" '章'
        both <- ruleLayout (heading st "space-before = \"0.25zw\", space-after = \"0.25zw\"") "# 章\n\n後。\n" '章'
        one @?= both,
    testCase "root ADR 0649 I1: HTML: the margin of a rule with one space written has it on both sides" $ do
      (_, afterCss) <- htmlMini (withRuleKey "rule-after" horizontalStyle "space-before = \"3mm\"") sectioned
      assertBool (T.unpack afterCss) ("margin-block: 8.5039pt 8.5039pt;" `T.isInfixOf` afterCss)
      (_, before) <- htmlMini (withRuleKey "rule-before" horizontalStyle "space-after = \"1zw\"") sectioned
      assertBool (T.unpack before) ("margin-block: 10pt 10pt;" `T.isInfixOf` before),
    testCase "root ADR 0649 I2: grid: a rule after with both spaces keeps the inner space and at least the outer one" $ do
      ([(_, y, _, h)], (_, ySetsu), (_, yAto)) <- ruleLayout (withRuleKey "rule-after" horizontalStyle "weight = \"0.5pt\", space-before = \"3pt\", space-after = \"5pt\"") sectioned '節'
      -- the face of 節 ends 1.2pt below its baseline, that of 後 starts 8.8pt above it
      near ((ySetsu - 1.2) - (y + h)) 3
      assertBool (show (fromRational (y - (yAto + 8.8)) :: Double)) (y - (yAto + 8.8) >= 5),
    testCase "root ADR 0649 I2: grid: a rule after with neither space is in the middle between the faces" $ do
      ([(_, y, _, h)], (_, ySetsu), (_, yAto)) <- ruleLayout (withRuleKey "rule-after" horizontalStyle "weight = \"0.5pt\"") sectioned '節'
      near ((ySetsu - 1.2) - (y + h)) (y - (yAto + 8.8))
  ]
  where
    sectioned = "前。\n\n@style sec\n  節。\n\n後。\n"

paragraphRuleTests :: [TestTree]
paragraphRuleTests =
  mirrorTests
    <> [ testCase "horizontal: the rule before over the measure, the inner space to the em box of the first line" $ do
           content <- miniPdf fakeProvider True (withRule horizontalStyle "weight = \"0.5pt\", space-before = \"3pt\", space-after = \"2pt\"") section [] >>= fmap BS.concat . inflateAll
           (_, ySetsu) <- glyphAt content '節'
           (_, yMae) <- glyphAt content '前'
           case rects content of
             [(x, y, w, h)] -> do
               near x (mmPt 20)
               near w 120
               near h 0.5
               -- the em box of 節 starts 8.8pt above its baseline
               near (ySetsu + 8.8 - y) (-2)
               -- one grid line of area: 節 is two lines after 前
               near (yMae - ySetsu) 30
             other -> assertFailure (show other),
         testCase "vertical: a rule down from the top of the column, the inner space to the right of the first line" $ do
           content <- miniPdf fakeProvider True (withRule pdfStyle "weight = \"0.5pt\", space-before = \"3pt\", space-after = \"2pt\"") section [] >>= fmap BS.concat . inflateAll
           (xSetsu, _) <- glyphAt content '節'
           let size = 13 / 4 * 72 / 25.4
           case [r | r@(_, _, w, _) <- rects content, w < 1] of
             [(x, y, w, h)] -> do
               near w 0.5
               near (y + h) (mmPt (182 - 18))
               near h (42 * size)
               near (x - (xSetsu + size / 2)) 2
             other -> assertFailure (show other),
         testCase "length 10zw is ten characters of the size of the paragraph style" $ do
           let style = withRule horizontalStyle "length = \"10zw\"" <> "size = \"0.5zw\"\n"
           content <- miniPdf fakeProvider True style section [] >>= fmap BS.concat . inflateAll
           map (\(_, _, w, _) -> w) (rects content) `nearAll` [50],
         testCase "two columns: the rule from the start of the column of the paragraph" $ do
           content <- miniPdf fakeProvider True (withRule horizontal2 "weight = \"0.5pt\"") "前。\n\n@column-break\n\n@style sec\n  節。\n" [] >>= fmap BS.concat . inflateAll
           map (\(x, _, _, _) -> x) (rects content) `nearAll` [mmPt 20 + 140],
         testCase "start-indent and end-indent of -2zw: 2 characters out of the column on both sides" $ do
           content <- miniPdf fakeProvider True (withRule horizontalStyle "start-indent = \"-2zw\", end-indent = \"-2zw\"") section [] >>= fmap BS.concat . inflateAll
           case rects content of
             [(x, _, w, _)] -> near x (mmPt 20 - 20) >> near w 160
             other -> assertFailure (show other),
         testCase "keep-in-column = false: the rule of the first paragraph of a page in the head margin" $ do
           content <- miniPdf fakeProvider True (withRule horizontalStyle "weight = \"0.5pt\", space-after = \"2pt\", keep-in-column = false") "@style sec\n  節。\n" [] >>= fmap BS.concat . inflateAll
           (_, ySetsu) <- glyphAt content '節'
           let top = 595.2756 - mmPt 18
           -- 節 on the first grid line
           near (ySetsu + 8.8) top
           case rects content of
             [(_, y, _, _)] -> near y (top + 2)
             other -> assertFailure (show other),
         testCase "keep-in-column = false: the rule of the first paragraph of the second column in the head margin (golem-driver ADR 0040)" $ do
           content <- miniPdf fakeProvider True (withRule horizontal2 "weight = \"0.5pt\", space-after = \"2pt\", keep-in-column = false") "前。\n\n@column-break\n\n@style sec\n  節。\n" [] >>= fmap BS.concat . inflateAll
           (xSetsu, ySetsu) <- glyphAt content '節'
           let top = 595.2756 - mmPt 18
           -- 節 on the first grid line of the second column
           near (ySetsu + 8.8) top
           near xSetsu (mmPt 20 + 140)
           case rects content of
             [(x, y, _, _)] -> near x (mmPt 20 + 140) >> near y (top + 2)
             other -> assertFailure (show other),
         testCase "keep-in-column = false, vertical: the rule of the second column in the right margin, not in the gap (golem-driver ADR 0040)" $ do
           let style = replaceIn "characters = 42" "characters = 20" (replaceIn "columns = 1" "columns = 2\ncolumn-gap = \"2zw\"" pdfStyle)
           content <- miniPdf fakeProvider True (withRule style "weight = \"0.5pt\", space-after = \"2pt\", keep-in-column = false") "前。\n\n@column-break\n\n@style sec\n  節。\n" [] >>= fmap BS.concat . inflateAll
           (xSetsu, _) <- glyphAt content '節'
           (xMae, _) <- glyphAt content '前'
           let size = 13 / 4 * 72 / 25.4
               top = mmPt (182 - 18)
           -- 節 on the first grid line of the second column, as 前 of the first
           near xSetsu xMae
           case [r | r@(_, _, w, _) <- rects content, w < 1] of
             [(x, y, _, h)] -> do
               -- right of the right edge of the type area
               near (x - (xSetsu + size / 2)) 2
               -- over the second column only: below the first column and the gap
               near (y + h) (top - 22 * size)
               near h (20 * size)
             other -> assertFailure (show other),
         testCase "a heading rule after: the inner space below the last grid line of the heading" $ do
           let style = horizontalStyle <> "\n[headings.1]\nrule-after = { weight = \"0.5pt\", space-before = \"2pt\" }\n"
               source = "# 章\n\n本文。\n"
           (_, pl) <- layoutOk style source []
           content <- miniPdf fakeProvider True style source [] >>= fmap BS.concat . inflateAll
           (slot, span') <- case [(s, hbSpan hb) | p <- take 1 (gridPages pl), (s, SHeading lid _) <- poSlots p, Just hb <- [Map.lookup lid (plHeadings pl)]] of
             (x : _) -> pure x
             [] -> assertFailure "no heading"
           let top = 595.2756 - mmPt 18
               faceEnd = top - (fromIntegral (slot + span' - 1) * 15 + 10)
           case rects content of
             [(_, y, _, h)] -> near (y + h) (faceEnd - 2)
             other -> assertFailure (show other),
         testCase "a dotted rule of a colour: a disc a dot, in the CMYK of the swatch (golem-driver ADR 0028)" $ do
           let style = horizontalStyle <> "\n[color.swatches]\naccent = { cmyk = [0, 100, 100, 0] }\n" <> "\n[paragraph-styles.sec]\nrule-before = { weight = \"1pt\", style = \"dotted\", color = \"accent\", length = \"5zw\" }\n"
           content <- miniPdf fakeProvider True style section [] >>= fmap BS.concat . inflateAll
           let ls = map BC.words (BC.lines content)
           length [l | l <- ls, l == ["f"]] @?= 17
           assertBool "CMYK" (["0", "1", "1", "0", "k", "0", "1", "1", "0", "K"] `elem` ls),
         testCase "G07046: a ruled paragraph longer than a page is broken, with a notice, and the PDF is written" $ do
           let style = withRule fiveLines "weight = \"0.5pt\"" <> "rule-after = { weight = \"0.5pt\" }\n"
               source = "@style sec\n  " <> T.replicate 96 "あ" <> "\n"
           n <- notified miniManifest style source
           [(diagMessage d, diagSeverity d) | d <- g07046 n] @?= [("罫線を持つ段落が版面に入らないため、罫線を省いて分けて組みました（段落スタイル sec）", Notice)]
           assertBool "the PDF" (any ((".pdf" `isSuffixOf`) . fst) (nOutputs n))
           -- neither rule is drawn on any part (golem-driver ADR 0035)
           content <- miniPdf fakeProvider True style source [] >>= fmap BS.concat . inflateAll
           rects content @?= []
           quiet <- notified (miniManifest <> "\n[diagnostics]\nsilence-notices = [\"G07046\"]\n") style source
           g07046 quiet @?= [],
         testCase "G07046: a heading whose rule after does not fit an empty page loses it" $ do
           let style = fiveLines <> "\n[headings.2]\nlines = 3\nrule-before = { space-after = \"5pt\", space-before = \"10pt\" }\nrule-after = { space-before = \"20pt\" }\n"
           n <- notified miniManifest style "## 節\n\n本文。\n"
           map diagMessage (g07046 n) @?= ["罫線を持つ見出しが版面に入らないため、罫線を省きました（見出し 2）"],
         testCase "golem-driver ADR 0027, root ADR 0397 I8, I11: free placement, keep-in-column = false: the rule before of a heading after a paragraph stays in the column, clear of both faces" $ do
           let style = replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" horizontalStyle <> "\n[headings.1]\nlines = 1\nsize = \"15pt\"\nrule-before = { weight = \"10pt\", keep-in-column = false }\n"
           content <- miniPdf fakeProvider True style "前。\n\n# 章\n\n本文。\n" [] >>= fmap BS.concat . inflateAll
           (_, yMae) <- glyphAt content '前'
           (_, ySho) <- glyphAt content '章'
           -- 前 is 10pt, its em box 8.8pt above and 1.2pt below its baseline; 章 is 15pt, its em box 13.2pt above; one line of 15pt leaves 7.5pt above the em box of 章 in its box, less than the weight
           case rects content of
             [(_, y, _, h)] -> do
               assertBool ("below the face of 前: " <> show (fromRational (y + h) :: Double, fromRational yMae :: Double)) (y + h <= yMae - 1.2)
               assertBool ("above the face of 章: " <> show (fromRational y :: Double, fromRational ySho :: Double)) (y >= ySho + 13.2)
             other -> assertFailure (show other),
         testCase "root ADR 0449 I1, I2: laid out freely, the rule after of a paragraph and the rule before of the ruled heading after it share one area between the faces" $ do
           let style = replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" horizontalStyle <> "\n[paragraph-styles.sec]\nrule-after = { weight = \"3pt\" }\n\n[headings.1]\nlines = 1\nsize = \"15pt\"\nrule-before = { weight = \"3pt\" }\n"
           content <- miniPdf fakeProvider True style "@style sec\n  前。\n\n# 章\n\n本文。\n" [] >>= fmap BS.concat . inflateAll
           (_, yMae) <- glyphAt content '前'
           (_, ySho) <- glyphAt content '章'
           -- 前 is 10pt, its em box 1.2pt below its baseline; 章 is 15pt, its em box 13.2pt above its baseline
           case rects content of
             [(_, y1, _, h1), (_, y2, _, h2)] -> do
               let shown = show [(fromRational y1 :: Double, fromRational h1 :: Double), (fromRational y2, fromRational h2), (fromRational yMae, fromRational ySho)]
                   faceEnd = yMae - 1.2
                   faceStart = ySho + 13.2
               assertBool ("a rule over a face: " <> shown) (and [y + h <= faceEnd && y >= faceStart | (y, h) <- [(y1, h1), (y2, h2)]])
               assertBool ("overlapping rules: " <> shown) (y1 + h1 <= y2 || y2 + h2 <= y1)
               -- without spaces, the shared area puts the rules at a third and two thirds of the distance less the weights: three equal gaps
               let gaps = [faceEnd - (y1 + h1), y1 - (y2 + h2), y2 - faceStart]
               assertBool ("not one shared area: " <> shown) (maximum gaps - minimum gaps < 1 / 100)
             other -> assertFailure (show other),
         testCase "root ADR 0450 I1, I4: laid out freely, keep-in-column = false: the rule after whose place is past the column end is in the bottom margin, and the column closes" $ do
           -- 4 lines of 15pt laid out freely: the column is (4 - 1) x 15pt + 10pt long; the face of the third line ends at 42.5pt, the rule 13pt after it at 55.5pt
           let style = replaceIn "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" (replaceIn "lines = 30" "lines = 4" horizontalStyle) <> "\n[paragraph-styles.sec]\nrule-after = { weight = \"0.5pt\", space-before = \"13pt\", keep-in-column = false }\n"
               source = "@style sec\n  " <> T.replicate 29 "あ" <> "。\n\n次。\n"
               top = 595.2756 - mmPt 18
               bottom = top - (3 * 15 + 10)
           pages <- miniPdf fakeProvider True style source [] >>= pageContents
           let ruled = map rects pages
               has c content = not (null [() | d <- drawnGlyphs content, dGlyph d == fromEnum c])
           case ruled of
             [(_, y, _, h)] : _ -> do
               -- the rule lies below the column, its top 0.5pt below the column end, on the page
               near (y + h) (bottom - 0.5)
               assertBool (show ruled) (y >= 0)
             _ -> assertFailure (show ruled)
           -- the paragraph after goes on the next page
           map (has '次') pages @?= [False, True],
         testCase "golem-driver ADR 0027, root ADR 0352 I3: the rule after of a paragraph the next ruled paragraph cannot join in its column stays in the column" $ do
           -- 4 lines of 15pt; a paragraph of 3 lines and one of 1 line, both with rules before and after
           let style = withRule (replaceIn "lines = 30" "lines = 4" horizontalStyle) "weight = \"0.5pt\"" <> "rule-after = { weight = \"0.5pt\" }\n"
               source = "@style sec\n  " <> T.replicate 29 "あ" <> "。\n\n@style sec\n  い。\n"
               top = 595.2756 - mmPt 18
               -- the end of the em box of the fourth grid line
               bottom = top - (3 * 15 + 10)
           pages <- miniPdf fakeProvider True style source [] >>= pageContents
           let ruled = map rects pages
           assertBool (show ruled) (and [y >= bottom && y + h <= top | rs <- ruled, (_, y, _, h) <- rs])
           -- the first paragraph with its own rule after takes 1 + 3 + 1 lines: broken without rules
           map length ruled @?= [0, 2]
           n <- notified miniManifest style source
           map diagMessage (g07046 n) @?= ["罫線を持つ段落が版面に入らないため、罫線を省いて分けて組みました（段落スタイル sec）"],
         testCase "golem-driver ADR 0027, root ADR 0397 I8: laid out freely, the rule after of a paragraph the next ruled paragraph cannot join in its column stays in the column" $ do
           -- 4 lines of 15pt laid out freely; the rule after 15pt below the em box of the last line
           let style = withRule (replaceIn "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" (replaceIn "lines = 30" "lines = 4" horizontalStyle)) "weight = \"0.5pt\"" <> "rule-after = { weight = \"0.5pt\", space-before = \"15pt\" }\n"
               source = "@style sec\n  " <> T.replicate 29 "あ" <> "。\n\n@style sec\n  い。\n"
               top = 595.2756 - mmPt 18
               -- the length of the column: (4 - 1) x 15pt + 10pt
               bottom = top - (3 * 15 + 10)
           pages <- miniPdf fakeProvider True style source [] >>= pageContents
           let ruled = map rects pages
           assertBool (show ruled) (and [y >= bottom && y + h <= top | rs <- ruled, (_, y, _, h) <- rs])
           -- the first paragraph with its own rule after takes 45 + 13 pt: broken without rules
           map length ruled @?= [0, 2]
           n <- notified miniManifest style source
           map diagMessage (g07046 n) @?= ["罫線を持つ段落が版面に入らないため、罫線を省いて分けて組みました（段落スタイル sec）"],
         testCase "golem-driver ADR 0027, root ADR 0397 I8, I9: laid out freely, the rule after of a paragraph with a note stays above the notes" $ do
           -- 5 lines of 15pt laid out freely; a paragraph of two lines whose first line has a note of three lines
           let style = withRule (replaceIn "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" (replaceIn "lines = 30" "lines = 5" horizontalStyle)) "weight = \"0.5pt\"" <> "rule-after = { weight = \"0.5pt\", space-before = \"10pt\", space-after = 0 }\n"
               source = "@style sec\n  あ[note: " <> T.replicate 30 "注" <> "。]" <> T.replicate 18 "い" <> "。\n\n次。\n"
           pages <- miniPdf fakeProvider True style source [] >>= pageContents
           let top = 595.2756 - mmPt 18
               -- the end of the column: (5 - 1) x 15pt + 10pt
               bottom = top - (4 * 15 + 10)
               noteLines c = length (nub [ptToRational (dY d) | d <- drawnGlyphs c, dGlyph d == fromEnum '注'])
               shown = [(rects c, noteLines c) | c <- pages]
           case pages of
             first : _ -> do
               -- the two lines take 30pt and the rule after 10pt below the em box takes 5.5pt more; 34.5pt is left for the separator and the notes
               assertBool (show shown) (noteLines first == 1)
               -- the rule lies in the column and above the line of the note
               assertBool (show shown) (and [y >= bottom + 15 && y + h <= top | (_, y, _, h) <- rects first])
             [] -> assertFailure "no page"
           -- all three lines of the note are placed
           sum (map noteLines pages) @?= 3,
         testCase "a book without a broken block has no G07046" $ do
           n <- notified miniManifest (withRule horizontalStyle "weight = \"0.5pt\"") section
           g07046 n @?= [],
         testCase "the spaces of a rule in mm (golem-driver ADR 0035)" $ do
           content <- miniPdf fakeProvider True (withRule horizontalStyle "weight = \"0.5pt\", space-after = \"2mm\"") section [] >>= fmap BS.concat . inflateAll
           (_, ySetsu) <- glyphAt content '節'
           case rects content of
             [(_, y, _, _)] -> near (ySetsu + 8.8 - y) (negate (mmPt 2))
             other -> assertFailure (show other),
         testCase "a space of 1zw is a character of the size of the grid, not of the paragraph style (golem-driver ADR 0035)" $ do
           let ruleY extra = do
                 content <- miniPdf fakeProvider True (withRule horizontalStyle "weight = \"0.5pt\", space-after = \"1zw\"" <> extra) section [] >>= fmap BS.concat . inflateAll
                 case rects content of
                   [(_, y, _, _)] -> pure y
                   other -> assertFailure (show other)
           small <- ruleY "size = \"0.5zw\"\n"
           body <- ruleY ""
           content <- miniPdf fakeProvider True (withRule horizontalStyle "weight = \"0.5pt\", space-after = \"1zw\"") section [] >>= fmap BS.concat . inflateAll
           (_, ySetsu) <- glyphAt content '節'
           near small body
           near (ySetsu + 8.8 - body) (-10),
         testCase "HTML: the spaces of a rule in mm are pt; zw is the size of the grid in pt, one space on both sides (golem-driver ADR 0035, root ADR 0649)" $ do
           (_, mmCss) <- htmlMini (withRule horizontalStyle "space-before = \"3mm\"") section
           assertBool (T.unpack mmCss) ("margin-block: 8.5039pt 8.5039pt;" `T.isInfixOf` mmCss)
           (_, css) <- htmlMini (withRule horizontalStyle "space-before = \"1zw\", space-after = \"0.5zw\", length = \"10zw\"" <> "size = \"0.5zw\"\n") section
           assertBool (T.unpack css) ("margin-block: 10pt 5pt;" `T.isInfixOf` css)
           assertBool (T.unpack css) ("width: 10em" `T.isInfixOf` css)
           (_, hCss) <- htmlMini (horizontalStyle <> "\n[headings.2]\nrule-after = { space-before = \"1zw\" }\n") "## 節\n"
           assertBool (T.unpack hCss) ("margin-block: 10pt 10pt;" `T.isInfixOf` hCss)
           (_, noGrid) <- htmlMini "[paragraph-styles.sec]\nrule-before = { space-before = \"1zw\" }\n" section
           assertBool (T.unpack noGrid) ("margin-block: 1rem 1rem;" `T.isInfixOf` noGrid),
         testCase "HTML: the rule before is ::before with a block border; 10zw is 10em" $ do
           (_, css) <- htmlMini (withRule horizontalStyle "weight = \"0.5pt\", space-before = \"1zw\", space-after = \"0.5zw\"") section
           assertBool (T.unpack css) ("p.ps-sec::before { content: \"\"; display: block; width: 100%; border-block-start: 0.5pt solid; margin-block: 10pt 5pt; }" `T.isInfixOf` css)
           (_, css10) <- htmlMini (withRule horizontalStyle "length = \"10zw\"") section
           assertBool (T.unpack css10) ("width: 10em" `T.isInfixOf` css10),
         testCase "HTML: a heading rule after is h2::after; a negative start-indent is margin-inline-start" $ do
           (_, css) <- htmlMini (horizontalStyle <> "\n[headings.2]\nrule-after = { start-indent = \"-2zw\" }\n") "## 節\n"
           assertBool (T.unpack css) ("h2::after {" `T.isInfixOf` css)
           assertBool (T.unpack css) ("margin-inline-start: -2em" `T.isInfixOf` css),
         testCase "HTML: the line style and the colour (golem-driver ADR 0028)" $ do
           let swatch = "\n[color.swatches]\naccent = { cmyk = [0, 100, 100, 0] }\n"
               cssOf r = snd <$> htmlMini (horizontalStyle <> swatch <> "\n[paragraph-styles.sec]\nrule-before = { " <> r <> " }\n") section
           dashed <- cssOf "style = \"dashed\", color = \"accent\""
           assertBool (T.unpack dashed) ("border-block-start: 0.3pt dashed rgb(" `T.isInfixOf` dashed)
           thick <- cssOf "style = \"thick-thin\""
           assertBool (T.unpack thick) ("0.3pt double;" `T.isInfixOf` thick)
           dots <- cssOf "style = \"japanese-dots\""
           assertBool (T.unpack dots) ("0.3pt dotted;" `T.isInfixOf` dots)
           wavy <- cssOf "style = \"wavy\""
           assertBool (T.unpack wavy) ("0.3pt solid;" `T.isInfixOf` wavy)
       ]
  where
    notified manifest style source = buildNotified ([("manifest.toml", manifest), ("style.toml", withBodyFont style), ("a.gm", TE.encodeUtf8 source)] <> fakeFontFiles) id
    g07046 n = [d | d <- nDiagnostics n, diagCode d == DiagnosticCode "G07046"]
    nearAll xs ys = do
      length xs @?= length ys
      zipWithM_ near xs ys
