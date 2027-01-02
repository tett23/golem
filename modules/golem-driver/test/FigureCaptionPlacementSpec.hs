{- | The position, the alignment and the gap of the captions of figures in
the PDF (root ADR 0509): above, below and beside the image, aligned in
their length, the gap a least space before the next grid line.
-}
module FigureCaptionPlacementSpec (tests) where

import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.Containers.ListUtils (nubOrd)
import Data.List (isPrefixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Doc.IR (FigureCaptionPosition (..))
import Golem.Driver (BuildOptions (..), BuildResult (..), Target (..), build, defaultOptions)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Syntax (DiagnosticCode (..), diagCode, isError)
import Golem.Typeset (PartLine (..), PdfLayout (..), PlacedFigure (..))
import Golem.Typeset.Flow.Types (FigurePart (..))
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- images/tiny.jpg is 2 by 3 pixels: at 8zw it is 80pt by 120pt, 8 grid lines of 15pt
figureWith :: T.Text -> T.Text
figureWith args = "@figure images/tiny.jpg alt=\"t\"" <> args <> "\n  キャプション。\n\n"

placed :: T.Text -> T.Text -> IO PlacedFigure
placed figures args = placedCaption figures args "キャプション。"

-- | The figure of a source with the caption, its [figures] and its arguments.
placedCaption :: T.Text -> T.Text -> T.Text -> IO PlacedFigure
placedCaption figures args caption = do
  img <- tinyImage
  (_, pl) <- layoutOk (replaceIn "[figures]" ("[figures]\n" <> figures) horizontal24) ("@figure images/tiny.jpg alt=\"t\"" <> args <> "\n  " <> caption <> "\n\n" <> longPara 2) img
  (_, pf, _, _) <- theFigure pl
  pure pf

-- | The start tag of the figcaption of the figure in HTML, with its [figures] and its arguments.
figcaptionTag :: T.Text -> T.Text -> IO T.Text
figcaptionTag = htmlTag "<figcaption"

-- | The start tag that begins with the text, in the HTML of the figure with its [figures] and its arguments.
htmlTag :: T.Text -> T.Text -> T.Text -> IO T.Text
htmlTag = htmlTagWith horizontal24

-- | The style with lines placed freely (root ADR 0397).
freeGrid :: BS.ByteString
freeGrid = replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" horizontal24

htmlTagWith :: BS.ByteString -> T.Text -> T.Text -> T.Text -> IO T.Text
htmlTagWith style begin figures args = withSystemTempDirectory "golem-0645" $ \tmp -> do
  img <- tinyImage
  BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "[targets.html]\n")
  BS.writeFile (tmp </> "style.toml") (replaceIn "[figures]" ("[figures]\n" <> figures) style)
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 (figureWith args))
  writeFiles tmp img
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  page <- TIO.readFile (tmp </> "build/html/a.html")
  pure (T.takeWhile (/= '>') (snd (T.breakOn begin page)) <> ">")

{- | The lines of a caption as text, without the places in the source,
which differ with the arguments written.
-}
noSpans :: [PartLine] -> String
noSpans = go . show
  where
    go = \case
      [] -> []
      r@(c : rest) -> case [drop (length k) r | k <- ["spanStart = ", "spanEnd = ", "bcAt = "], k `isPrefixOf` r] of
        (rest' : _) -> go (dropWhile isDigit rest')
        [] -> c : go rest

-- | The default alignment of the captions of figures (root ADR 0645).
defaultAlignTests :: [TestTree]
defaultAlignTests =
  [ testCase "root ADR 0645 I1: a one-line caption without caption-align is where caption-align=center puts it" $ do
      dflt <- placed "" " width=8zw"
      center <- placed "" " width=8zw caption-align=center"
      start <- placed "" " width=8zw caption-align=start"
      noSpans (pfCaption dflt) @?= noSpans (pfCaption center)
      assertBool (show (map ptIndent (pfCaption start), map ptIndent (pfCaption dflt))) (map ptIndent (pfCaption start) < map ptIndent (pfCaption dflt)),
    testCase "root ADR 0645 I1: every line of a caption of two lines without caption-align is where caption-align=center puts it" $ do
      let long = T.replicate 40 "あ"
      dflt <- placedCaption "" " width=8zw" long
      center <- placedCaption "" " width=8zw caption-align=center" long
      assertBool (show (length (pfCaption dflt))) (length (pfCaption dflt) >= 2)
      noSpans (pfCaption dflt) @?= noSpans (pfCaption center),
    testCase "root ADR 0645 I1: caption-position=above without caption-align is centred too" $ do
      dflt <- placed "" " width=8zw caption-position=above"
      center <- placed "" " width=8zw caption-position=above caption-align=center"
      noSpans (pfCaption dflt) @?= noSpans (pfCaption center),
    testCase "root ADR 0645 I2: [figures] caption-align = \"start\" sets the caption as caption-align=start, justified from the start" $ do
      viaFigures <- placedCaption "caption-align = \"start\"\n" " width=8zw" (T.replicate 40 "あ")
      viaArgument <- placedCaption "" " width=8zw caption-align=start" (T.replicate 40 "あ")
      noSpans (pfCaption viaFigures) @?= noSpans (pfCaption viaArgument)
      map ptIndent (pfCaption viaFigures) @?= map (const 0) (pfCaption viaFigures),
    testCase "root ADR 0645 I3: a caption beside the image without caption-align is set as caption-align=start" $ do
      dflt <- placed "" " width=8zw caption-position=side"
      start <- placed "" " width=8zw caption-position=side caption-align=start"
      (pfCaptionAt dflt, noSpans (pfCaption dflt)) @?= (FigCaptionSide, noSpans (pfCaption start)),
    testCase "root ADR 0645 I3: [figures] caption-position = \"side\" without caption-align is set as caption-align=start" $ do
      dflt <- placed "caption-position = \"side\"\n" " width=8zw"
      start <- placed "caption-position = \"side\"\n" " width=8zw caption-align=start"
      (pfCaptionAt dflt, noSpans (pfCaption dflt)) @?= (FigCaptionSide, noSpans (pfCaption start)),
    testCase "root ADR 0641: [figures] align is on the figure in HTML, the argument before it" $ do
      htmlTag "<figure" "align = \"center\"\n" "" >>= (@?= "<figure style=\"text-align:center\">")
      htmlTag "<figure" "align = \"end\"\n" "" >>= (@?= "<figure style=\"text-align:end\">")
      htmlTag "<figure" "align = \"center\"\n" " align=start" >>= (@?= "<figure>")
      htmlTag "<figure" "" "" >>= (@?= "<figure>"),
    testCase "root ADR 0641: the spaces of [figures] and of the figure are on the figure in HTML" $ do
      let spaces = "space-before = 2\nspace-after = 1\n"
      htmlTag "<figure" spaces "" >>= (@?= "<figure style=\"margin-block-start: 2em; margin-block-end: 1em\">")
      htmlTag "<figure" spaces " space-before=3 space-after=0" >>= (@?= "<figure style=\"margin-block-start: 3em; margin-block-end: 0\">")
      -- a length on the grid takes the lines it reaches into, as in the PDF
      htmlTag "<figure" "" " space-before=16pt" >>= (@?= "<figure style=\"margin-block-start: 2em\">")
      htmlTag "<figure" "space-before = 0\n" "" >>= (@?= "<figure>")
      -- lengths in free placement
      htmlTagWith freeGrid "<figure" "space-before = \"12pt\"\n" " space-after=1" >>= (@?= "<figure style=\"margin-block-start: 12pt; margin-block-end: 15pt\">"),
    testCase "root ADR 0645 I1: HTML writes text-align: center on the figcaption of a figure without caption-align" $ do
      figcaptionTag "" "" >>= (@?= "<figcaption style=\"text-align: center\">")
      figcaptionTag "" " caption-position=above" >>= (@?= "<figcaption style=\"text-align: center\">"),
    testCase "root ADR 0645 I2, I3: HTML writes no text-align for caption-align = \"start\" nor for a caption beside the image" $ do
      figcaptionTag "caption-align = \"start\"\n" "" >>= (@?= "<figcaption>")
      figcaptionTag "" " caption-position=side" >>= (@?= "<figcaption>")
  ]

tests :: TestTree
tests =
  testGroup
    "the captions of figures (root ADR 0509)"
    ( [ testCase "root ADR 0509 I3: a figure without the arguments puts its caption below at the grid line after the image" $ do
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
          start <- placed "" " width=8zw caption-align=start"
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
        <> defaultAlignTests
    )
  where
    -- the figures of a layout by the place of their slots: page, column and grid line
    placedParts pl = [((poNumber p, poColumn p, slot), pf) | p <- gridPages pl, (slot, SFigure fid) <- poSlots p, Just pf <- [Map.lookup fid (plFigures pl)]]
    captionColors figures extra = do
      img <- tinyImage
      (_, pl) <- layoutOk (replaceIn "[figures]" ("[figures]\n" <> figures) horizontal24 <> extra) (figureWith " width=8zw" <> longPara 2) img
      (_, pf, _, _) <- theFigure pl
      pure [(bcText c, lkColor (bcLook c)) | pl' <- pfCaption pf, Box _ c <- lineItems (ptLine pl'), not (T.null (bcText c))]
