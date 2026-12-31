{- | The text frames across the gutter of a spread (root ADR 0492): their
lines drawn again on the other page of the spread, clipped to the bleed
box, the body of that page kept off the frames of wrap around, and what
golem preflight measures of them.

The books are A5 and horizontal, with the fake fonts, whose glyph is the
code of its character: the frames hold katakana, the body hiragana, so
that the glyphs of the frames are told apart from those of the body.
-}
module GutterFramesSpec (gutterFramesTests, framesFirstTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Layout.KnuthPlass (Line (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..), columnsFor)
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Preflight.View (LineView (..), PageView (..), View (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Support
import System.FilePath (takeDirectory)
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A frame of style.toml: its name and its keys.
frameDef :: T.Text -> T.Text -> BS.ByteString
frameDef name keys = TE.encodeUtf8 ("\n[frames." <> name <> "]\n" <> keys)

-- | The width and the height of A5, and the bleed of the books, in pt.
pageW, pageH, bleedPt :: Rational
pageW = 148 * 72 / 25.4
pageH = 210 * 72 / 25.4
bleedPt = 3 * 72 / 25.4

{- | horizontalStyle bound on the right or on the left, with a bleed of
3mm, a character style u underlined, and frames.
-}
gutterStyle :: Bool -> [BS.ByteString] -> BS.ByteString
gutterStyle right defs =
  replaceIn "size = \"A5\"" "size = \"A5\"\nbleed = \"3mm\"" (if right then replaceIn "binding = \"left\"" "binding = \"right\"" horizontalStyle else horizontalStyle)
    <> "\n[character-styles.u]\nunderline = true\n\n[character-styles.tiny]\nsize = \"2pt\"\nunderline = true\n"
    <> mconcat defs

{- | The frame title from the outside: 330pt from the fore-edge, 150pt wide
(past the gutter by about 60pt), from 100pt down the page, three lines
high; with more keys.
-}
titleFrame :: T.Text -> BS.ByteString
titleFrame more = frameDef "title" ("x = \"330pt\"\ny = \"100pt\"\nwidth = \"150pt\"\nheight = \"45pt\"\nx-from = \"outside\"\n" <> more)

-- | The frame title inside the page: 30pt from the fore-edge, so its lines stop before the gutter.
insideFrame :: BS.ByteString
insideFrame = frameDef "title" "x = \"30pt\"\ny = \"100pt\"\nwidth = \"150pt\"\nheight = \"45pt\"\nx-from = \"outside\"\n"

-- | The paragraph of @frame title: a line of 15 characters across the gutter, and one of 6 that stops before it.
framed :: T.Text
framed = "@frame title\n  アイウエオカキクケコサシスセソタチツテトナ\n\n"

-- | Body, @frame title after the first 34 lines (page 2), and more body: three pages.
onPage2 :: T.Text -> T.Text
onPage2 frame = longPara 40 <> frame <> longPara 40

-- | Whether a character is of the frames (katakana).
frameChar :: Int -> Bool
frameChar g = g >= 0x30A0 && g <= 0x30FF

-- | A number of a content stream.
number :: BS.ByteString -> Rational
number t = case BC.split '.' t of
  [i] -> fromInteger (read (BC.unpack (BC.filter (/= '-') i))) * sign
  [i, f] -> (fromInteger (read (BC.unpack (BC.filter (/= '-') i))) + fromInteger (read (BC.unpack f)) / 10 ^ BS.length f) * sign
  _ -> 0
  where
    sign = if "-" `BS.isPrefixOf` t then -1 else 1

{- | The glyphs of the frames a content stream draws: the glyph, its origin
in pt, and whether it is drawn in a clip (between a re W n and the end of
its artifact).
-}
frameGlyphs :: BS.ByteString -> [(Int, Rational, Rational, Bool)]
frameGlyphs content = go False (BC.lines content)
  where
    go _ [] = []
    go clipped (l : rest)
      | " re W n" `BS.isSuffixOf` l = go True rest
      | l == "EMC" = go False rest
      | otherwise = case drawnGlyphs l of
          [d] | frameChar (dGlyph d) -> (dGlyph d, number (dX d), number (dY d), clipped) : go clipped rest
          _ -> go clipped rest

-- | Whether numbers of a content stream, written to 1/10000pt, are those of a rectangle.
near :: [Rational] -> [Rational] -> Bool
near xs ys = length xs == length ys && and (zipWith (\a b -> abs (a - b) <= 1 / 1000) xs ys)

-- | The rectangles of the clips of a content stream, in pt.
clips :: BS.ByteString -> [[Rational]]
clips content = [map number (take 4 (drop 1 ws)) | l <- BC.lines content, let ws = BC.words l, take 1 ws == ["q"], drop 5 ws == ["re", "W", "n"]]

-- | Whether the glyphs of the body are drawn in a clip.
bodyClipped :: BS.ByteString -> Bool
bodyClipped content = go False (BC.lines content)
  where
    go _ [] = False
    go clipped (l : rest)
      | " re W n" `BS.isSuffixOf` l = go True rest
      | l == "EMC" = go False rest
      | otherwise = case drawnGlyphs l of
          [d] | not (frameChar (dGlyph d)) && clipped -> True
          _ -> go clipped rest

-- | The lines of glyphs, by their baselines, each in order.
linesOf :: [(Int, Rational, Rational, Bool)] -> Map.Map Rational [(Int, Rational, Rational, Bool)]
linesOf gs = Map.fromListWith (flip (<>)) [(y, [g]) | g@(_, _, y, _) <- gs]

-- | Whether a line of 10pt glyphs sticks out past the gutter of a page: on the right or on the left.
acrossGutter :: Bool -> [(Int, Rational, Rational, Bool)] -> Bool
acrossGutter gutterRight gs
  | gutterRight = maximum [x | (_, x, _, _) <- gs] + 10 > pageW
  | otherwise = minimum [x | (_, x, _, _) <- gs] < 0

-- | Glyphs moved along the lines, without the clip, rounded to 1/1000pt.
movedBy :: Rational -> [(Int, Rational, Rational, Bool)] -> [(Int, Integer, Integer)]
movedBy dx gs = sort [(g, round ((x + dx) * 1000), round (y * 1000)) | (g, x, y, _) <- gs]

-- | The PDFs for print and for the screen of a book, after a build without errors.
buildBoth :: BS.ByteString -> T.Text -> IO (BS.ByteString, BS.ByteString)
buildBoth style source = withSystemTempDirectory "golem-gutter" $ \tmp -> do
  writeProject tmp miniManifest style source []
  r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [TargetPdf, TargetPdfScreen]}
  map diagCode (filter isError (brDiagnostics r)) @?= []
  written <- mapM (\p -> (p,) <$> BS.readFile p) (brWritten r)
  let pdfIn d = case [b | (p, b) <- written, takeDirectory p `endsWith` d, ".pdf" `isSuffixOf` p] of
        [b] -> pure b
        other -> assertFailure (d <> ": " <> show (length other) <> " PDFs")
  (,) <$> pdfIn "build/pdf" <*> pdfIn "build/pdf-screen"
  where
    endsWith a b = b `isSuffixOf` a

-- | The content streams of the pages of the PDF for print of a book.
contentsOf :: BS.ByteString -> T.Text -> IO [BS.ByteString]
contentsOf style source = buildBoth style source >>= pageContents . fst

-- | The diagnostics and the view of golem preflight of a book.
preflightOf :: BS.ByteString -> T.Text -> IO ([Diagnostic], View)
preflightOf style source = withSystemTempDirectory "golem-gutter" $ \tmp -> do
  writeProject tmp miniManifest style source []
  p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
  view <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
  pure (prDiagnostics p, view)

-- | The G09012 of a code: its message and its pages.
liveArea :: [Diagnostic] -> [(T.Text, Maybe Fact)]
liveArea ds = [(diagMessage d, lookup "pdf-pages" (diagFacts d)) | d <- ds, diagCode d == DiagnosticCode "G09012"]

-- | The pages a diagnostic of a code names, for messages that have a text.
pagesOfCode :: T.Text -> T.Text -> [Diagnostic] -> [Maybe Fact]
pagesOfCode code needle ds = [lookup "pdf-pages" (diagFacts d) | d <- ds, diagCode d == DiagnosticCode code, needle `T.isInfixOf` diagMessage d]

{- | I2: the lines of the frame of page 2 across the gutter are drawn on
page 3 once, moved by the width of the page, and no other line is.
-}
drawnOnPartner :: Bool -> Assertion
drawnOnPartner right = do
  cs <- contentsOf (gutterStyle right [titleFrame ""]) (onPage2 framed)
  case map frameGlyphs cs of
    [p1, p2, p3] -> do
      p1 @?= []
      let lines2 = Map.elems (linesOf p2)
          across = filter (acrossGutter (not right)) lines2
      assertEqual "two lines on page 2" 2 (length lines2)
      -- from the outside, the short line starts at the fore-edge bound left, at the gutter bound right
      assertEqual "the lines across the gutter" (if right then 2 else 1) (length across)
      movedBy 0 p3 @?= movedBy (if right then pageW else negate pageW) (concat across)
    other -> assertFailure (show (length other) <> " pages")

gutterFramesTests :: TestTree
gutterFramesTests =
  testGroup
    "text frames across the gutter of a spread (root ADR 0492)"
    [ testCase "root ADR 0492 I2: bound left, the line across the gutter of page 2 is drawn at the left of page 3" $ drawnOnPartner False,
      testCase "root ADR 0492 I2: bound right, the line across the gutter of page 2 (from the outside) is drawn at the right of page 3" $ drawnOnPartner True,
      testCase "root ADR 0492 I2: a vertical frame across the gutter: only its lines across it, vertical, on the other page" $ do
        cs <- contentsOf (gutterStyle False [frameDef "title" "x = \"330pt\"\ny = \"100pt\"\nwidth = \"150pt\"\nheight = \"80pt\"\nx-from = \"outside\"\nwriting-mode = \"vertical\"\n"]) (onPage2 "@frame title\n  アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホ\n\n")
        case map frameGlyphs cs of
          [_, p2, p3] -> do
            -- the columns of a vertical frame, by their x
            let columns = Map.elems (Map.fromListWith (flip (<>)) [(x, [g]) | g@(_, x, _, _) <- p2])
                across = [c | c@((_, x, _, _) : _) <- columns, x + 5 > pageW]
            assertBool "columns across the gutter and before it" (not (null across) && length across < length columns)
            movedBy 0 p3 @?= movedBy (negate pageW) (concat across)
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0492 I3: the first page and a last even page draw their frames across the gutter on no other page" $ do
        first <- contentsOf (gutterStyle False [titleFrame ""]) (framed <> longPara 60)
        case map frameGlyphs first of
          p1 : rest -> do
            assertBool "the frame on page 1, across the gutter" (any (acrossGutter False) (Map.elems (linesOf p1)))
            concat rest @?= []
          [] -> assertFailure "no pages"
        lastEven <- contentsOf (gutterStyle False [titleFrame ""]) (longPara 40 <> framed <> longPara 2)
        case map frameGlyphs lastEven of
          [p1, p2] -> do
            p1 @?= []
            assertBool "the frame on page 2, across the gutter" (any (acrossGutter True) (Map.elems (linesOf p2)))
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0492 I4: the lines across the gutter are clipped to the bleed box on both pages, the others not, and to the trimmed page on the screen" $ do
        (printPdf, screenPdf) <- buildBoth (gutterStyle False [titleFrame ""]) (onPage2 framed)
        cs <- pageContents printPdf
        case cs of
          [_, c2, c3] -> do
            forM_ (Map.elems (linesOf (frameGlyphs c2))) $ \l ->
              assertEqual "clipped when across the gutter" (acrossGutter True l) (all (\(_, _, _, k) -> k) l)
            assertBool "every glyph on page 3 is clipped" (all (\(_, _, _, k) -> k) (frameGlyphs c3))
            forM_ [c2, c3] $ \c -> do
              assertBool "the body is not clipped" (not (bodyClipped c))
              forM_ (clips c) $ \r -> assertBool (show r) (near r [negate bleedPt, negate bleedPt, pageW + 2 * bleedPt, pageH + 2 * bleedPt])
          other -> assertFailure (show (length other) <> " pages")
        screen <- pageContents screenPdf
        forM_ (concatMap clips screen) $ \r -> assertBool (show r) (near r [0, 0, pageW, pageH])
        assertBool "clips on the screen" (not (all (null . clips) screen)),
      testCase "root ADR 0492 I4: an underline of a line across the gutter is drawn on the other page, clipped" $ do
        cs <- contentsOf (gutterStyle False [titleFrame ""]) (onPage2 "@frame title\n  [style u: アイウエオカキクケコサシ]\n\n")
        case cs of
          [_, _, c3] -> do
            -- the underline is a filled rectangle after the clip, before the end of the artifact
            let afterClip = drop 1 (dropWhile (not . (" re W n" `BS.isSuffixOf`)) (BC.lines c3))
                inClip = takeWhile (/= "EMC") afterClip
            assertBool (show inClip) (any (" re f" `BS.isSuffixOf`) inClip)
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0492 I9: a frame that stops before the gutter draws nothing on the other page and nothing clipped" $ do
        cs <- contentsOf (gutterStyle False [insideFrame]) (onPage2 framed)
        case map frameGlyphs cs of
          [p1, p2, p3] -> do
            (p1, p3) @?= ([], [])
            assertBool "the frame on page 2" (not (null p2))
            concatMap clips cs @?= []
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0492 I7: a frame of a master page across the gutter of every page is no G07140, and its lines drawn again are in no check but G09012" $ do
        let style = gutterStyle False [titleFrame "text = \"アイウエオカキクケコサシ\"\n"] <> "\n[masters.body]\nframes = [\"title\"]\n"
        cs <- contentsOf style (longPara 80)
        case map frameGlyphs cs of
          [p1, p2, p3] -> do
            -- page 2 has its own line and that of page 3; page 3 its own and that of page 2
            length p1 @?= 12
            length p2 @?= 24
            length p3 @?= 24
          other -> assertFailure (show (length other) <> " pages")
        (ds, view) <- preflightOf style (longPara 80)
        [(pvIndex p, length [() | l <- pvLines p, lvKind l == "フレームの行"]) | p <- vwPages view] @?= [(1, 1), (2, 2), (3, 2)]
        [(pvIndex p, pvSpreadPartner p) | p <- vwPages view] @?= [(1, False), (2, True), (3, True)]
        [c | d <- ds, DiagnosticCode c <- [diagCode d], c `elem` ["G07140", "G07105", "G07122", "G09004", "G09013"]] @?= [],
      testCase "root ADR 0492 I5, I6: golem preflight measures no gutter of a page with the other page for a line across it, and the gutter of page 1" $ do
        (ds, _) <- preflightOf (gutterStyle False [titleFrame "text = \"アイウエオカキクケコサシ\"\n"] <> "\n[masters.body]\nframes = [\"title\"]\n") (longPara 80)
        [pages | (m, pages) <- liveArea ds, "のど" `T.isInfixOf` m] @?= [Just (FactInts [1])],
      testCase "root ADR 0492 I5, I6: across the gutter and the head, the head is G09012 on both pages" $ do
        let style = gutterStyle False [frameDef "title" "x = \"330pt\"\ny = \"0pt\"\nwidth = \"150pt\"\nheight = \"15pt\"\nx-from = \"outside\"\ntext = \"アイウエオカキクケコサシ\"\n"] <> "\n[masters.body]\nframes = [\"title\"]\n"
        (ds, _) <- preflightOf style (longPara 80)
        pagesOfCode "G09012" "天" ds @?= [Just (FactInts [1, 2, 3])],
      testCase "root ADR 0492 I5, I7: a thin underline and small glyphs across the gutter are G09018 and G09004 of the page of their frame alone, and no G09012 at the gutter" $ do
        -- of two inks, as G09004 is of small glyphs of more inks than one
        let style = gutterStyle False [titleFrame ""] <> "\n[color.swatches]\nmixed = { cmyk = [50, 50, 0, 0] }\n"
            source = onPage2 ("@frame title\n  [style tiny: [color mixed: " <> T.replicate 2 "アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホ" <> "]]\n\n")
        (ds, _) <- preflightOf style source
        pagesOfCode "G09018" "" ds @?= [Just (FactInts [2])]
        -- the glyphs too small are drawn on both pages, and checked on the page of the frame
        contentsOf style source >>= (@?= [0, 60, 60]) . map (length . frameGlyphs)
        pagesOfCode "G09004" "" ds @?= [Just (FactInts [2])]
        [m | (m, _) <- liveArea ds, "のど" `T.isInfixOf` m] @?= [],
      testCase "root ADR 0492 I8: the body of both pages of a spread keeps off a frame of wrap around across the gutter" $ do
        -- 380pt from the fore-edge, 120pt wide, 150pt to 210pt down the page: in the margin of its own page, over the column of the other page
        let style = gutterStyle False [frameDef "side" "x = \"380pt\"\ny = \"150pt\"\nwidth = \"120pt\"\nheight = \"60pt\"\nwrap = \"around\"\nx-from = \"outside\"\n"] <> "\n[masters.body]\nframes = [\"side\"]\n"
        (geom, pl) <- layoutOk style (longPara 100) []
        let pw = fst (pgPageSize geom)
            ph = snd (pgPageSize geom)
            -- along the lines, how much of the column the frame of the other page takes: at the end on page 2, at the start on page 3
            takenOf col n = if even n then rectX col + rectW col - (2 * pw - toSp Pt 500) else toSp Pt 500 - pw - rectX col
            beside =
              [ (n, slIndent sl, slIndent sl + lineTarget (slLine sl), rectW col, takenOf col n)
              | p <- plPages pl,
                let n = poNumber p,
                col : _ <- [drop (poColumn p) (columnsFor geom n)],
                (slot, SLine lid) <- poSlots p,
                Just sl <- [Map.lookup lid (plLines pl)],
                let colTop = rectY col + rectH col
                    base = slot + sum (take 1 (pgLineGrid geom))
                    descent = Sp (unSp (slSize sl) * 12 `div` 100)
                    (a, b) = (base + descent - slSize sl, base + descent)
                    (f0, f1) = (colTop - (ph - toSp Pt 150), colTop - (ph - toSp Pt 210)),
                a < f1 && b > f0
              ]
        assertBool (show beside) (any (\(n, _, _, _, _) -> n == 2) beside && any (\(n, _, _, _, _) -> n == 3) beside)
        forM_ beside $ \(n, start, end, measure, taken) -> case n of
          1 -> (start, end) @?= (0, measure)
          _
            | even n -> assertBool (show (n, end, measure, taken)) (taken > 0 && end <= measure - taken)
            | otherwise -> assertBool (show (n, start, taken)) (taken > 0 && start >= taken)
    ]

-- | The line style l of a 2pt solid line.
lineStyleL :: BS.ByteString
lineStyleL = "\n[line-styles.l]\nweight = \"2pt\"\n"

-- | Whether a line of a content stream is a part of a path or strokes one.
pathLine :: BS.ByteString -> Bool
pathLine l = case BC.words l of
  [] -> False
  ws -> last ws `elem` ["m", "l", "c", "h", "S"]

-- | The lines of the paths of a content stream.
pathLines :: BS.ByteString -> [BS.ByteString]
pathLines = filter pathLine . BC.lines

-- | The x of the translations (cm of 1 0 0 1) of a content stream, in pt.
translations :: BS.ByteString -> [Rational]
translations c = [number x | l <- BC.lines c, ["q", "1", "0", "0", "1", x, _, "cm"] <- [BC.words l]]

{- | The indices of the lines of a content stream: those that draw the
glyphs of the frames or paths, and those that draw other glyphs.
-}
frameAndOther :: BS.ByteString -> ([Int], [Int])
frameAndOther c =
  let ls = zip [0 :: Int ..] (BC.lines c)
      glyphsOf l = map dGlyph (drawnGlyphs l)
   in ( [i | (i, l) <- ls, pathLine l || any frameChar (glyphsOf l)],
        [i | (i, l) <- ls, let gs = glyphsOf l, not (null gs), not (any frameChar gs)]
      )

-- | Whether everything of the frames of a content stream comes before the glyphs of the body, the running head and the folio.
framesFirst :: BS.ByteString -> Assertion
framesFirst c = case frameAndOther c of
  (fs@(_ : _), os@(_ : _)) -> assertBool (show (maximum fs, minimum os)) (maximum fs < minimum os)
  other -> assertFailure (show other)

{- | I3: the border of the frame of page 2 across the gutter is drawn on
page 3 too, the same path moved by the width of the page, clipped.
-}
borderOnPartner :: Bool -> Assertion
borderOnPartner right = do
  cs <- contentsOf (gutterStyle right [lineStyleL, titleFrame "line-style = \"l\"\n"]) (onPage2 framed)
  case cs of
    [c1, c2, c3] -> do
      pathLines c1 @?= []
      assertBool "the border on page 2" (not (null (pathLines c2)))
      pathLines c3 @?= pathLines c2
      -- the page itself is moved by the bleed; the border, by the width of the page
      let movedBy' c = [x | x <- translations c, near [x] [if right then pageW else negate pageW]]
      (length (movedBy' c2), length (movedBy' c3)) @?= (0, 1)
      forM_ (clips c3) $ \r -> assertBool (show r) (near r [negate bleedPt, negate bleedPt, pageW + 2 * bleedPt, pageH + 2 * bleedPt])
      assertBool "clipped on page 3" (not (null (clips c3)))
    other -> assertFailure (show (length other) <> " pages")

framesFirstTests :: TestTree
framesFirstTests =
  testGroup
    "the frames drawn first and their borders across the gutter (root ADR 0533)"
    [ testCase "root ADR 0533 I2: the lines of a frame without a border come before the body, the running head and the folio" $ do
        cs <- contentsOf (gutterStyle False [insideFrame]) (onPage2 framed)
        case cs of
          [_, c2, _] -> framesFirst c2
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0533 I2: the border and the lines of a frame of a master come before the body on every page" $ do
        cs <- contentsOf (gutterStyle False [lineStyleL, titleFrame "text = \"アイウエオカキクケコサシ\"\nline-style = \"l\"\n"] <> "\n[masters.body]\nframes = [\"title\"]\n") (longPara 80)
        length cs @?= 3
        mapM_ framesFirst cs,
      testCase "root ADR 0533 I3: bound left, the border across the gutter of page 2 is drawn at the left of page 3" $ borderOnPartner False,
      testCase "root ADR 0533 I3: bound right, the border across the gutter of page 2 is drawn at the right of page 3" $ borderOnPartner True,
      testCase "root ADR 0533 I3: a border whose band just touches the gutter is not drawn on the other page" $ do
        -- 1pt from the gutter, of a 2pt line: the outer edge of its band on the gutter
        cs <- contentsOf (gutterStyle False [lineStyleL, frameDef "title" "x = \"1pt\"\ny = \"100pt\"\nwidth = \"150pt\"\nheight = \"45pt\"\nx-from = \"inside\"\nline-style = \"l\"\n"]) (onPage2 framed)
        case cs of
          [_, c2, c3] -> do
            assertBool "the border on page 2" (not (null (pathLines c2)))
            pathLines c3 @?= []
            concatMap clips cs @?= []
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0533 I3: the borders across the gutter of the first page and of a last even page are on no other page" $ do
        first <- contentsOf (gutterStyle False [lineStyleL, titleFrame "line-style = \"l\"\n"]) (framed <> longPara 60)
        case first of
          c1 : rest -> do
            assertBool "the border on page 1" (not (null (pathLines c1)))
            concatMap pathLines rest @?= []
          [] -> assertFailure "no pages"
        lastEven <- contentsOf (gutterStyle False [lineStyleL, titleFrame "line-style = \"l\"\n"]) (longPara 40 <> framed <> longPara 2)
        case lastEven of
          [c1, c2] -> do
            pathLines c1 @?= []
            assertBool "the border on page 2" (not (null (pathLines c2)))
          other -> assertFailure (show (length other) <> " pages"),
      testCase "root ADR 0533 I4: in the single-page layout, a border across the right edge is drawn on its own page alone" $ do
        let single = replaceIn "binding = \"left\"" "layout = \"single\"" (replaceIn "gutter =" "left =" (gutterStyle False []))
        cs <- contentsOf (single <> lineStyleL <> frameDef "title" "x = \"330pt\"\ny = \"100pt\"\nwidth = \"150pt\"\nheight = \"45pt\"\nline-style = \"l\"\n") (onPage2 framed)
        case cs of
          [c1, c2, c3] -> do
            assertBool "the border on page 2" (not (null (pathLines c2)))
            (pathLines c1, pathLines c3) @?= ([], [])
          other -> assertFailure (show (length other) <> " pages")
    ]
