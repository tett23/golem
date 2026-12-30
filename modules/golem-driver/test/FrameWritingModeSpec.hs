{- | The writing mode of a text frame in the PDF (root ADR 0490): a frame
without one takes that of [page], a frame with one is set and drawn in
it whatever the book's, its paragraphs are broken as the body of a book
of its writing mode would be, and the body under a frame of wrap =
"around" does not depend on it.

The two books of specimens/frame-writing-modes put a vertical frame in
a horizontal book and a horizontal frame in a vertical book, with the
real fonts; the order of the characters in a line is read from the
glyphs of the fake fonts, whose glyph is the character.
-}
module FrameWritingModeSpec (frameWritingModeTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isInfixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Layout.Japanese (BoxKind (..), boxKind)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (Rect (..))
import Golem.Length (Sp (..))
import Golem.Typeset (PdfLayout (..), PlacedFrame (..), SetLine (..))
import SpecimenGeometrySpec (Input (..), jaLatin, layoutAndFontsOf, withInput)
import Support
import System.Directory (copyFile, createDirectoryIfMissing)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import TateChuYokoSpec (Glyph (..), fontEncodings, glyphsOf, pdfOf)
import Test.Tasty
import Test.Tasty.HUnit

-- | The book of a vertical frame in a horizontal book, and that of a horizontal frame in a vertical book.
inHorizontal, inVertical :: Input
inHorizontal = Input "frame-writing-modes-horizontal" "specimens/frame-writing-modes/horizontal" jaLatin
inVertical = Input "frame-writing-modes-vertical" "specimens/frame-writing-modes/vertical" jaLatin

-- | The paragraph of the frame of @frame of each book, as its chapter has it.
frameParagraph :: T.Text -> T.Text
frameParagraph first = first <> "Golem は [tcy: 12] 月に [number-text 2026] 年の見本を組んだ。ひらがなとカタカナの幅は、組む方向ごとに違うので、行の分かれ目も変わりうる。"

tateParagraph, yokoParagraph :: T.Text
tateParagraph = frameParagraph "かなの送りは、縦組みでは vpal で、横組みでは palt で詰まる。ﾊﾝｶｸの字は、横組みでは半角の送りになる。"
yokoParagraph = frameParagraph "かなの送りは、横組みでは palt で、縦組みでは vpal で詰まる。"

-- | The frames of a layout.
framesOf :: PdfLayout -> [PlacedFrame]
framesOf pl = concat (Map.elems (plFrames pl))

-- | The only frame of a name in a layout.
frameNamed :: T.Text -> PdfLayout -> IO PlacedFrame
frameNamed name pl = case [f | f <- framesOf pl, pfrName f == name] of
  [f] -> pure f
  other -> assertFailure (T.unpack name <> ": " <> show (length other) <> " frames")

-- | The text of each line of a frame.
frameLineTexts :: PlacedFrame -> [T.Text]
frameLineTexts f = [setLineText sl | (_, sl) <- pfrLines f]

{- | The lines of the body: each line's page, column, slot, text, how far
it starts from the line start of the column, and its target width.
-}
bodyLinesOf :: PdfLayout -> [(Int, Int, Sp, T.Text, Sp, Sp)]
bodyLinesOf pl = [(poNumber p, poColumn p, slot, setLineText sl, slIndent sl, lineTarget (slLine sl)) | p <- plPages pl, (slot, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)]]

{- | Whether the lines of a frame follow one another from right to left
(vertical) or from top to bottom (horizontal), PDF's y going up.
-}
linesInOrder :: Bool -> PlacedFrame -> Bool
linesInOrder vertical f =
  let rs = map fst (pfrLines f)
      key = if vertical then rectX else rectY
   in and (zipWith (\a b -> key b < key a) rs (drop 1 rs))

-- | The layout of a project with the real fonts.
layoutOfDir :: FilePath -> IO PdfLayout
layoutOfDir dir = (\(_, pl, _) -> pl) <$> layoutAndFontsOf dir

-- | The glyphs a PDF draws, in order: the encoding, the glyph, the size and the matrix.
glyphKeys :: BS.ByteString -> IO [(BS.ByteString, Int, Rational, [Rational])]
glyphKeys pdf = do
  encodings <- fontEncodings pdf
  contents <- pageContents pdf
  pure [(gEncoding g, gCode g, gSize g, gMatrix g) | c <- contents, g <- glyphsOf encodings c]

{- | A one-chapter book of the real fonts whose body is a paragraph in the
paragraph style framed of the specimens, at a line length of a number of
characters of 10pt, in a writing mode.
-}
withBodyBook :: Bool -> Int -> T.Text -> (FilePath -> IO a) -> IO a
withBodyBook vertical characters paragraph act = withSystemTempDirectory "golem-frame-body" $ \tmp -> do
  writeProject tmp miniManifest (TE.encodeUtf8 style) ("@style framed\n" <> paragraph <> "\n") []
  createDirectoryIfMissing True (tmp </> "fonts")
  forM_ jaLatin $ \(to, from) -> copyFile from (tmp </> "fonts" </> to)
  act tmp
  where
    style =
      T.unlines
        [ "[page]",
          "size = \"A5\"",
          if vertical then "binding = \"right\"" else "binding = \"left\"",
          if vertical then "writing-mode = \"vertical\"" else "writing-mode = \"horizontal\"",
          "",
          "[page.grid]",
          "font-size = \"10pt\"",
          "characters = " <> T.pack (show characters),
          "lines = 20",
          "line-pitch = \"16pt\"",
          "position = { top = \"60pt\", gutter = \"60pt\" }",
          "",
          "[fonts.body]",
          "ja = \"fonts/ja.otf\"",
          "latin = \"fonts/latin.otf\"",
          "",
          "[paragraph-styles.framed]",
          "first-line-indent = \"0zw\"",
          "proportional-metrics = true"
        ]

{- | I4: the lines of the frame of a specimen and its glyphs are those of
the paragraph as the body of a book of the frame's writing mode at the
frame's line length.
-}
sameAsBody :: Input -> T.Text -> Bool -> Int -> T.Text -> Assertion
sameAsBody input name vertical characters paragraph =
  withInput input $ \dir -> do
    frame <- layoutOfDir dir >>= frameNamed name
    framed <- pdfOf dir >>= glyphKeys
    withBodyBook vertical characters paragraph $ \body -> do
      bodyLayout <- layoutOfDir body
      let bodyTexts = [t | (_, _, _, t, _, _) <- bodyLinesOf bodyLayout]
      assertBool "several lines" (length bodyTexts > 2)
      frameLineTexts frame @?= bodyTexts
      bodyGlyphs <- pdfOf body >>= glyphKeys
      assertBool "glyphs" (not (null bodyGlyphs))
      assertBool "the glyphs of the body are those of the frame" (bodyGlyphs `isInfixOf` framed)

{- | I5: the body of a specimen as with its frame of wrap = "around" in the
other writing mode; the lines under the frame are cut.
-}
aroundUnchanged :: Input -> T.Text -> T.Text -> Assertion
aroundUnchanged input from to =
  withInput input $ \dir -> do
    before <- layoutOfDir dir
    style <- TIO.readFile (dir </> "style.toml")
    let key w = "wrap = \"around\"\nwriting-mode = \"" <> w <> "\""
        flipped = T.replace (key from) (key to) style
    assertBool "the writing mode of the frame changes" (flipped /= style)
    TIO.writeFile (dir </> "style.toml") flipped
    flippedLayout <- layoutOfDir dir
    frameBefore <- frameNamed "margin" before
    frameAfter <- frameNamed "margin" flippedLayout
    (pfrVertical frameBefore, pfrVertical frameAfter) @?= (to == "horizontal", to == "vertical")
    let lines' = bodyLinesOf before
        targets = [t | (_, _, _, _, _, t) <- lines']
    assertBool "lines cut by the frame" (minimum targets < maximum targets)
    bodyLinesOf flippedLayout @?= lines'

-- | A frame of 100pt square at 20pt from the left and 300pt from the top, with a writing mode if given.
squareFrame :: Maybe T.Text -> BS.ByteString
squareFrame mode =
  TE.encodeUtf8 ("\n[frames.f]\nx = \"20pt\"\ny = \"300pt\"\nwidth = \"100pt\"\nheight = \"100pt\"\n" <> maybe "" (\m -> "writing-mode = \"" <> m <> "\"\n") mode)

-- | A vertical book of the fake fonts, 12 characters of 10pt a line.
verticalMini :: BS.ByteString
verticalMini =
  "[page]\nsize = \"A5\"\nbinding = \"right\"\nwriting-mode = \"vertical\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n"

-- | The style of a book of a writing mode with the square frame f.
miniStyle :: Bool -> Maybe T.Text -> BS.ByteString
miniStyle vertical mode = (if vertical then verticalMini else horizontalStyle) <> squareFrame mode

-- | A source that puts a text in the frame f.
inFrame :: T.Text -> T.Text
inFrame text = "前。\n\n@frame f\n  " <> text <> "\n"

-- | Twenty characters, none of them twice: two lines of the frame f in either writing mode.
twenty :: T.Text
twenty = "甲乙丙丁戊己庚辛壬癸子丑寅卯辰巳午未申酉"

{- | I2, I3: the frame f of a text in a book is set in a writing mode:
its lines follow one another from right to left (vertical) or from top
to bottom (horizontal), and the characters of a line from top to bottom
or from left to right, read from the glyphs of the fake fonts.
-}
setIn :: Bool -> Maybe T.Text -> Bool -> T.Text -> Int -> Assertion
setIn bookVertical mode vertical text lineCount = do
  (_, pl) <- layoutOk (miniStyle bookVertical mode) (inFrame text) []
  frame <- frameNamed "f" pl
  pfrVertical frame @?= vertical
  length (pfrLines frame) @?= lineCount
  T.concat (frameLineTexts frame) @?= text
  assertBool "the lines in order" (linesInOrder vertical frame)
  drawn <- drawnGlyphs . BS.concat <$> (miniPdf fakeProvider True (miniStyle bookVertical mode) (inFrame text) [] >>= inflateAll)
  let at c = [(ptToRational (dX d), ptToRational (dY d)) | d <- drawn, dGlyph d == fromEnum c]
      along (x, y) = if vertical then negate y else x
      across (x, y) = if vertical then negate x else negate y
      only c = case at c of
        [p] -> pure p
        other -> assertFailure (c : ": " <> show other)
  positions <- mapM (mapM only . T.unpack) (frameLineTexts frame)
  forM_ positions $ \ps -> do
    assertBool ("the characters of a line in order: " <> show ps) (and (zipWith (\a b -> along b > along a) ps (drop 1 ps)))
    assertBool ("a line across: " <> show ps) (and (zipWith (\a b -> across a == across b) ps (drop 1 ps)))
  let firsts = [p | p : _ <- positions]
  assertBool ("the lines in order: " <> show firsts) (and (zipWith (\a b -> across b > across a) firsts (drop 1 firsts)))

-- | The glyphs of the PDF of a source in a style, with the fake fonts.
drawnOf :: BS.ByteString -> T.Text -> IO [Drawn]
drawnOf style source = drawnGlyphs . BS.concat <$> (miniPdf fakeProvider True style source [] >>= inflateAll)

frameWritingModeTests :: TestTree
frameWritingModeTests =
  testGroup
    "the writing mode of a text frame (root ADR 0490)"
    [ testCase "root ADR 0490 I1: a frame without writing-mode is horizontal in a horizontal book" $
        setIn False Nothing False twenty 2,
      testCase "root ADR 0490 I1: a frame without writing-mode is vertical in a vertical book" $
        setIn True Nothing True twenty 2,
      testCase "root ADR 0490 I1, I3: writing-mode = \"horizontal\" in a horizontal book draws as without it" $ do
        setIn False (Just "horizontal") False twenty 2
        written <- drawnOf (miniStyle False (Just "horizontal")) (inFrame twenty)
        unwritten <- drawnOf (miniStyle False Nothing) (inFrame twenty)
        written @?= unwritten,
      testCase "root ADR 0490 I1, I2: writing-mode = \"vertical\" in a vertical book draws as without it" $ do
        setIn True (Just "vertical") True twenty 2
        written <- drawnOf (miniStyle True (Just "vertical")) (inFrame twenty)
        unwritten <- drawnOf (miniStyle True Nothing) (inFrame twenty)
        written @?= unwritten,
      testCase "root ADR 0490 I2: a frame of writing-mode = \"vertical\" in a horizontal book is vertical" $
        setIn False (Just "vertical") True twenty 2,
      testCase "root ADR 0490 I3: a frame of writing-mode = \"horizontal\" in a vertical book is horizontal" $
        setIn True (Just "horizontal") False twenty 2,
      testCase "root ADR 0490 I2, I3: a frame of a paragraph of one line, in either writing mode in either book" $
        forM_ [(book, mode) | book <- [False, True], mode <- ["vertical", "horizontal"]] $ \(book, mode) ->
          setIn book (Just mode) (mode == "vertical") "甲乙丙" 1,
      testCase "root ADR 0490 I2, I3: the frames of the specimens are set in their writing modes, their lines in order" $ do
        withInput inHorizontal $ \dir -> do
          pl <- layoutOfDir dir
          forM_ ["tate", "margin"] $ \name -> do
            f <- frameNamed name pl
            (name, pfrVertical f, linesInOrder True f, length (pfrLines f) > 1) @?= (name, True, True, True)
        withInput inVertical $ \dir -> do
          pl <- layoutOfDir dir
          forM_ ["yoko", "margin"] $ \name -> do
            f <- frameNamed name pl
            (name, pfrVertical f, linesInOrder False f, length (pfrLines f) > 1) @?= (name, False, True, True),
      testCase "root ADR 0490 I4: a vertical frame in a horizontal book breaks and draws its paragraph as the body of a vertical book" $
        sameAsBody inHorizontal "tate" True 20 tateParagraph,
      testCase "root ADR 0490 I4: a horizontal frame in a vertical book breaks and draws its paragraph as the body of a horizontal book" $
        sameAsBody inVertical "yoko" False 18 yokoParagraph,
      testCase "root ADR 0859 I1, I3: [tcy: 12] is a box of one em in the vertical frame of a horizontal book, and plain text in the horizontal frame of a vertical book" $
        forM_ [(inHorizontal, "tate", [("12", True)]), (inVertical, "yoko", [])] $ \(input, name, expected) ->
          withInput input $ \dir -> do
            frame <- layoutOfDir dir >>= frameNamed name
            [(bcText c, w == lkSize (bcLook c)) | (_, sl) <- pfrLines frame, Box w c <- lineItems (slLine sl), boxKind c == KindTcy] @?= expected
            assertBool "the frame has the 12" (T.isInfixOf "12" (T.concat (frameLineTexts frame))),
      testCase "root ADR 0490 I5: the body of a horizontal book does not depend on the writing mode of its frame of wrap = \"around\"" $
        aroundUnchanged inHorizontal "vertical" "horizontal",
      testCase "root ADR 0490 I5: the body of a vertical book does not depend on the writing mode of its frame of wrap = \"around\"" $
        aroundUnchanged inVertical "horizontal" "vertical"
    ]
