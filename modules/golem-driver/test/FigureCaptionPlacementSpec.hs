{- | The position, the alignment and the gap of the captions of figures in
the PDF (root ADR 0509): above, below and beside the image, aligned in
their length, the gap a least space before the next grid line.
-}
module FigureCaptionPlacementSpec (tests) where

import Data.Containers.ListUtils (nubOrd)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Golem.Doc.IR (FigureCaptionPosition (..))
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Syntax (DiagnosticCode (..), diagCode)
import Golem.Typeset (PartLine (..), PdfLayout (..), PlacedFigure (..))
import Golem.Typeset.Flow.Types (FigurePart (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- images/tiny.jpg is 2 by 3 pixels: at 8zw it is 80pt by 120pt, 8 grid lines of 15pt
figureWith :: T.Text -> T.Text
figureWith args = "@figure images/tiny.jpg alt=\"t\"" <> args <> "\n  キャプション。\n\n"

placed :: T.Text -> T.Text -> IO PlacedFigure
placed figures args = do
  img <- tinyImage
  (_, pl) <- layoutOk (replaceIn "[figures]" ("[figures]\n" <> figures) horizontal24) (figureWith args <> longPara 2) img
  (_, pf, _, _) <- theFigure pl
  pure pf

tests :: TestTree
tests =
  testGroup
    "the captions of figures (root ADR 0509)"
    [ testCase "root ADR 0509 I3: a figure without the arguments puts its caption below at the grid line after the image" $ do
        pf <- placed "" " width=8zw"
        (pfCaptionAt pf, pfImageOffset pf, pfCaptionOffset pf, pfCaptionStart pf, pfLines pf) @?= (FigCaptionBelow, 0, 120 * pt, 0, 9),
      testCase "root ADR 0509 I4: caption-gap=1zw puts the caption a grid line further" $ do
        pf <- placed "" " width=8zw caption-gap=1zw"
        (pfCaptionOffset pf, pfLines pf) @?= (135 * pt, 10),
      testCase "root ADR 0509 I4: caption-position=above puts the image at the grid line after the caption" $ do
        pf <- placed "" " width=8zw caption-position=above"
        (pfCaptionAt pf, pfCaptionOffset pf, pfImageOffset pf, pfLines pf) @?= (FigCaptionAbove, 0, 15 * pt, 9),
      testCase "root ADR 0509 I5: a caption beside the image is as long as the measure less the image and the gap, past them" $ do
        pf <- placed "" " width=8zw caption-position=side caption-gap=10pt"
        (pfCaptionAt pf, pfCaptionStart pf, map (lineTarget . ptLine) (pfCaption pf), pfCaptionOffset pf, pfLines pf) @?= (FigCaptionSide, 90 * pt, [150 * pt], 0, 8),
      testCase "root ADR 0509 I5, I6: an image as wide as the column with its caption beside it is G07148 once, the caption below" $ do
        img <- tinyImage
        (_, pl) <- layoutOk horizontal24 (figureWith " caption-position=side" <> longPara 2) img
        (_, pf, _, _) <- theFigure pl
        pfCaptionAt pf @?= FigCaptionBelow
        filter (== DiagnosticCode "G07148") (map diagCode (plNotices pl)) @?= [DiagnosticCode "G07148"],
      testCase "root ADR 0509 I5: a caption beside the image that leaves 4 characters is no G07148" $ do
        img <- tinyImage
        -- 240pt less 200pt leaves 40pt, 4 characters of 10pt
        (_, pl) <- layoutOk horizontal24 (figureWith " width=20zw caption-position=side" <> longPara 2) img
        (_, pf, _, _) <- theFigure pl
        pfCaptionAt pf @?= FigCaptionSide
        filter (== DiagnosticCode "G07148") (map diagCode (plNotices pl)) @?= [],
      testCase "root ADR 0513 I3: in horizontal writing the first line of a side caption is on the grid line of the top edge of the image" $ do
        pf <- placed "" " width=8zw caption-position=side"
        (pfCaptionAt pf, pfImageOffset pf, pfCaptionOffset pf) @?= (FigCaptionSide, 0, 0),
      testCase "root ADR 0513 I3: in vertical writing the first line of a side caption is on the grid line of the right edge of the image" $ do
        img <- tinyImage
        (_, pl) <- layoutOk pdfStyle ("@nonumber\n" <> figureWith " width=10zw caption-position=side" <> longPara 2) img
        (_, pf, _, _) <- theFigure pl
        (pfCaptionAt pf, pfImageOffset pf, pfCaptionOffset pf) @?= (FigCaptionSide, 0, 0),
      testCase "root ADR 0509: caption-align=center and end move the line within the measure" $ do
        start <- placed "" " width=8zw"
        center <- placed "" " width=8zw caption-align=center"
        end <- placed "" " width=8zw caption-align=end"
        let indents p = map ptIndent (pfCaption p)
        assertBool (show (indents start, indents center, indents end)) (indents start < indents center && indents center < indents end),
      testCase "root ADR 0509: [figures] gives the arguments a figure does not write" $ do
        pf <- placed "caption-position = \"above\"\ncaption-gap = \"1zw\"\n" " width=8zw"
        (pfCaptionAt pf, pfImageOffset pf) @?= (FigCaptionAbove, 30 * pt)
        pf' <- placed "caption-position = \"above\"\n" " width=8zw caption-position=below"
        pfCaptionAt pf' @?= FigCaptionBelow,
      testCase "root ADR 0509: number-style takes the number and the separator, title-style the caption" $ do
        let colored = "\n[color.swatches]\nred = { cmyk = [0, 100, 100, 0] }\nblue = { cmyk = [100, 50, 0, 0] }\n\n[character-styles.num]\ncolor = \"red\"\n\n[character-styles.ttl]\ncolor = \"blue\"\n"
        plain <- captionColors "" ""
        all ((== Nothing) . snd) plain @? show plain
        styled <- captionColors "number-style = \"num\"\ntitle-style = \"ttl\"\n" colored
        assertBool (show styled) (not (null styled))
        -- F1 and the separator in red, the caption in blue
        T.concat [t | (t, Just "red") <- styled] @?= "F1\x3000"
        concat [T.unpack t | (t, Just "blue") <- styled] @?= "キャプション。",
      testCase "root ADR 0509: with title-format, number-style takes the number at {number} alone" $ do
        let colored = "\n[color.swatches]\nred = { cmyk = [0, 100, 100, 0] }\n\n[character-styles.num]\ncolor = \"red\"\n"
        styled <- captionColors "number-style = \"num\"\n" (colored <> "\n[paragraph-styles.caption]\ntitle-format = \"{number}: {title}\"\n")
        T.concat [t | (t, Just _) <- styled] @?= "F1",
      testCase "root ADR 0509 I2: split=2 places two parts of the image in order, the caption with the last" $ do
        img <- tinyImage
        -- 240pt by 360pt, the column 445pt: two parts of 180pt after 4 lines of text
        (_, pl) <- layoutOk horizontal24 (longPara 8 <> figureWith " split=2" <> longPara 2) img
        let parts = placedParts pl
        map (fmap fprIndex . pfPart . snd) parts @?= [Just 0, Just 1]
        map (pfAcross . snd) parts @?= [180 * pt, 180 * pt]
        map (null . pfCaption . snd) parts @?= [True, False]
        assertBool (show (map fst parts)) (and (zipWith (<) (map fst parts) (drop 1 (map fst parts)))),
      testCase "root ADR 0509 I2: split with the caption above puts the caption with the first part" $ do
        img <- tinyImage
        (_, pl) <- layoutOk horizontal24 (figureWith " split=3 caption-position=above" <> longPara 2) img
        map (null . pfCaption . snd) (placedParts pl) @?= [False, True, True],
      testCase "root ADR 0509 I2: split=2 of an image no column holds shrinks the whole image once, with one G07039" $ do
        img <- tinyImage
        -- 10 lines of 15pt: 145pt a column, 135pt with the caption line of the last part; the image 240pt by 360pt
        (_, pl) <- layoutOk (replaceIn "lines = 30" "lines = 10" horizontal24) (figureWith " split=2" <> longPara 2) img
        let parts = placedParts pl
        length parts @?= 2
        assertBool (show (map (pfAcross . snd) parts)) (all ((<= 135 * pt) . pfAcross . snd) parts)
        length (nubOrd (map (pfAlong . snd) parts)) @?= 1
        filter (== DiagnosticCode "G07039") (map diagCode (plNotices pl)) @?= [DiagnosticCode "G07039"]
    ]
  where
    -- the figures of a layout by the place of their slots: page, column and grid line
    placedParts pl = [((poNumber p, poColumn p, slot), pf) | p <- gridPages pl, (slot, SFigure fid) <- poSlots p, Just pf <- [Map.lookup fid (plFigures pl)]]
    captionColors figures extra = do
      img <- tinyImage
      (_, pl) <- layoutOk (replaceIn "[figures]" ("[figures]\n" <> figures) horizontal24 <> extra) (figureWith " width=8zw" <> longPara 2) img
      (_, pf, _, _) <- theFigure pl
      pure [(bcText c, lkColor (bcLook c)) | pl' <- pfCaption pf, Box _ c <- lineItems (ptLine pl'), not (T.null (bcText c))]
