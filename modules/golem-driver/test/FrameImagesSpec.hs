{- | Images as the content of frames (root ADR 0527): the rectangle the
image of a frame is put in by each fitting, its size at 100%, its clip by
the path of the frame in the PDF, the images of the frames of master
pages, the HTML of a frame of a figure, and the diagnostics of the image
of a frame of style.toml.
-}
module FrameImagesSpec (frameImagesTests) where

import Codec.Picture qualified as J
import Codec.Picture.Metadata qualified as Met
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver (BuildOptions (..), BuildResult (..), Target (..), build, defaultOptions)
import Golem.LayoutSpec (PageGeometry (..), Rect (..))
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Project.Style.Types (FitAnchor (..), FrameFit (..), fitAnchorFractions)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), isError)
import Golem.Typeset (FrameImage (..), PdfLayout (..), PlacedFrame (..))
import Golem.Typeset.Flow.Geometry (fitImageRect)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A frame of style.toml: its name and its keys.
frameDef :: T.Text -> T.Text -> BS.ByteString
frameDef name keys = TE.encodeUtf8 ("\n[frames." <> name <> "]\n" <> keys)

-- | The frame photo, 50pt square at 20pt from the top left, with more keys.
photoFrame :: T.Text -> BS.ByteString
photoFrame more = frameDef "photo" ("x = \"20pt\"\ny = \"20pt\"\nwidth = \"50pt\"\nheight = \"50pt\"\n" <> more)

-- | The frame round, a circle of 50pt across, its box at 20pt from the top left, with more keys.
roundFrame :: T.Text -> BS.ByteString
roundFrame more = frameDef "round" ("path = \"M 70 45 C 70 58.8071 58.8071 70 45 70 C 31.1929 70 20 58.8071 20 45 C 20 31.1929 31.1929 20 45 20 C 58.8071 20 70 31.1929 70 45 Z\"\nunit = \"pt\"\n" <> more)

-- | A grey PNG of a width and a height, with a resolution in pixels per inch or none.
greyPng :: Int -> Int -> Maybe Int -> BS.ByteString
greyPng w h ppi =
  let image = J.generateImage (\x y -> fromIntegral ((x + y) `mod` 256)) w h :: J.Image J.Pixel8
   in BL.toStrict $ case ppi of
        Nothing -> J.encodePng image
        Just d -> J.encodePngWithMetadata (Met.insert Met.DpiX (fromIntegral d) (Met.singleton Met.DpiY (fromIntegral d))) image

-- | The frames of a layout with an image: the page, the name and the rectangle of the image.
frameImages :: PdfLayout -> [(Int, T.Text, Rect)]
frameImages pl = [(n, pfrName f, fiRect i) | (n, fs) <- Map.toList (plFrames pl), f <- fs, Just i <- [pfrImage f]]

-- | Whether two lengths are no more than 1sp apart.
near1 :: Sp -> Sp -> Bool
near1 a b = abs (a - b) <= 1

-- | Bounding rectangles in sp: of a square, of a wide one, of a tall one, of odd sizes and away from the origin.
bounds :: [Rect]
bounds = [Rect 0 0 6553600 6553600, Rect 1310720 2621440 6553600 3276800, Rect 327680 327680 2424832 5963776, Rect 7 11 101 37]

-- | Sizes of images at 100%, in sp: as large as some bounds, wide, tall, larger and smaller, and of no whole sp.
sizes :: [(Rational, Rational)]
sizes = [(6553600, 6553600), (13107200, 6553600), (6553600, 13107200), (37, 13), (99999999, 33), (1 / 3, 2 / 7), (6553600 / 3, 6553600 / 7)]

anchors :: [FitAnchor]
anchors = [AnchorTopLeft, AnchorTop, AnchorTopRight, AnchorLeft, AnchorCenter, AnchorRight, AnchorBottomLeft, AnchorBottom, AnchorBottomRight]

-- | Every bound, size and anchor, and the rectangle of a fitting.
cases :: FrameFit -> [(Rect, (Rational, Rational), FitAnchor, Rect)]
cases fit = [(b, s, a, fitImageRect fit a b s) | b <- bounds, s <- sizes, a <- anchors]

-- | The width and the height of a rectangle as rationals.
dims :: Rect -> (Rational, Rational)
dims (Rect _ _ (Sp w) (Sp h)) = (fromInteger w, fromInteger h)

-- | Whether a rectangle has the proportions of a size, but for the rounding of its edges (1sp on each).
proportional :: Rect -> (Rational, Rational) -> Bool
proportional r (iw, ih) = let (w, h) = dims r in abs (w * ih - h * iw) <= iw + ih

-- | Whether a rectangle holds another, 1sp of slack at each edge.
holds :: Rect -> Rect -> Bool
holds (Rect x y w h) (Rect x' y' w' h') = x <= x' + 1 && y <= y' + 1 && x + w + 1 >= x' + w' && y + h + 1 >= y' + h'

-- | Whether a rectangle is as wide or as high as another, within 1sp.
oneSideMeets :: Rect -> Rect -> Bool
oneSideMeets (Rect _ _ w h) (Rect _ _ w' h') = near1 w w' || near1 h h'

-- | Whether a rectangle is a size, within 1sp.
ofSize :: Rect -> (Rational, Rational) -> Bool
ofSize (Rect _ _ (Sp w) (Sp h)) (iw, ih) = abs (fromInteger w - iw) <= 1 && abs (fromInteger h - ih) <= 1

frameImagesTests :: TestTree
frameImagesTests =
  testGroup
    "images as the content of frames (root ADR 0527)"
    [ testCase "root ADR 0531 I4: a figure and a frame using identical PNG files share one image" $ do
        let png = greyPng 20 20 Nothing
        (codes, pdf) <- buildMini fakeProvider False (horizontalStyle <> photoFrame "") "@nonumber\n@figure first.png alt=一枚目\n\n@frame photo\n  @figure second.png alt=二枚目\n\n本文。\n" [("first.png", png), ("second.png", png)]
        codes @?= []
        bytes <- maybe (assertFailure "no PDF") pure pdf
        length (filter (BS.isInfixOf "/Subtype /Image") (BC.lines bytes)) @?= 1,
      testCase "root ADR 0729 I1: none puts the image at 100%, its anchor point at that of the bounds" $
        forM_ (cases FitNone) $ \(b@(Rect (Sp bx) (Sp by) (Sp bw) (Sp bh)), s, a, r@(Rect (Sp x) (Sp y) (Sp w) (Sp h))) ->
          let (ax, ay) = fitAnchorFractions a
              rx = fromInteger x + ax * fromInteger w
              ry = fromInteger y + (1 - ay) * fromInteger h
              tbx = fromInteger bx + ax * fromInteger bw
              tby = fromInteger by + (1 - ay) * fromInteger bh
           in assertBool (show (b, s, a, r)) (ofSize r s && abs (rx - tbx) <= 1 && abs (ry - tby) <= 1),
      testCase "root ADR 0729 A1: none aligns a 300x150 image in a 200x200 frame at the chosen anchor as InDesign 2027" $ do
        let b = Rect 0 0 (200 * 65536) (200 * 65536)
            s = (300 * 65536, 150 * 65536)
        fitImageRect FitNone AnchorTopLeft b s @?= Rect 0 (50 * 65536) (300 * 65536) (150 * 65536)
        fitImageRect FitNone AnchorTop b s @?= Rect (-(50 * 65536)) (50 * 65536) (300 * 65536) (150 * 65536)
        fitImageRect FitNone AnchorCenter b s @?= Rect (-(50 * 65536)) (25 * 65536) (300 * 65536) (150 * 65536)
        fitImageRect FitNone AnchorBottomRight b s @?= Rect (-(100 * 65536)) 0 (300 * 65536) (150 * 65536),
      testCase "root ADR 0527 I2: fill-proportionally keeps the proportions, holds the bounds and meets them on one side" $
        forM_ (cases FitFillProportionally) $ \(b, s, a, r) ->
          assertBool (show (b, s, a, r)) (proportional r s && holds r b && oneSideMeets r b),
      testCase "root ADR 0527 I3: fit-proportionally keeps the proportions, is in the bounds and meets them on one side" $
        forM_ (cases FitProportionally) $ \(b, s, a, r) ->
          assertBool (show (b, s, a, r)) (proportional r s && holds b r && oneSideMeets r b),
      testCase "root ADR 0527 I4: fit-content is the bounds" $
        forM_ (cases FitContent) $ \(b@(Rect bx by bw bh), s, a, r@(Rect x y w h)) ->
          assertBool (show (b, s, a, r)) (near1 x bx && near1 y by && near1 w bw && near1 h bh),
      testCase "root ADR 0527 I5: center puts the image at 100%, its centre at that of the bounds, whatever the anchor" $
        forM_ (cases FitCenter) $ \(b@(Rect bx by bw bh), s, a, r@(Rect x y w h)) ->
          assertBool (show (b, s, a, r)) (ofSize r s && abs ((2 * x + w) - (2 * bx + bw)) <= 2 && abs ((2 * y + h) - (2 * by + bh)) <= 2),
      testCase "root ADR 0527 I3: fit-proportionally at bottom-right puts the bottom right of a wide image at that of the bounds" $ do
        let b = Rect 6553600 6553600 6553600 6553600
        fitImageRect FitProportionally AnchorBottomRight b (13107200, 6553600) @?= Rect 6553600 6553600 6553600 3276800
        fitImageRect FitProportionally AnchorTopLeft b (13107200, 6553600) @?= Rect 6553600 9830400 6553600 3276800
        fitImageRect FitProportionally AnchorCenter b (13107200, 6553600) @?= Rect 6553600 8192000 6553600 3276800,
      testCase "root ADR 0527 I2: fill-proportionally of a wide image in a square meets its height, and the sides stick out" $
        fitImageRect FitFillProportionally AnchorCenter (Rect 0 0 6553600 6553600) (13107200, 6553600) @?= Rect (-3276800) 0 13107200 6553600,
      testCase "root ADR 0729 I1: none with an image as large as its frame lays it on the bounds" $
        fitImageRect FitNone AnchorBottomRight (Rect 100 200 6553600 6553600) (6553600, 6553600) @?= Rect 100 200 6553600 6553600,
      testCase "root ADR 0527: the edges of the rectangle are rounded half to even" $ do
        fitImageRect FitCenter AnchorCenter (Rect 0 0 3 3) (2, 2) @?= Rect 0 0 2 2
        fitImageRect FitCenter AnchorCenter (Rect 0 0 5 5) (2, 2) @?= Rect 2 2 2 2,
      testCase "root ADR 0527 I8: a PNG of 720 by 720 pixels without a resolution is put at 72 ppi, 10in square" $ do
        r <- layoutMini (horizontalStyle <> photoFrame "fit-anchor = \"top-left\"\n") "@frame photo\n  @figure photo.png alt=写真\n\n本文。\n" [("photo.png", greyPng 720 720 Nothing)]
        case r of
          Right (geom, pl) -> do
            let top = snd (pgPageSize geom) - toSp Pt 20
            frameImages pl @?= [(1, "photo", Rect (toSp Pt 20) (top - toSp In 10) (toSp In 10) (toSp In 10))]
          Left ds -> assertFailure (show ds),
      testCase "root ADR 0527: a PNG of 144 ppi, in pHYs 5669 pixels per metre, is put at its pixels at that resolution" $ do
        r <- layoutMini (horizontalStyle <> photoFrame "fit = \"none\"\n") "@frame photo\n  @figure photo.png alt=写真\n\n本文。\n" [("photo.png", greyPng 720 720 (Just 144))]
        -- 720 pixels at 5669 × 0.0254 ppi, a little more than 5in
        let side = toSp Pt (720 * 72 / (5669 * 254 / 10000))
        either (assertFailure . show) (\(_, pl) -> [(w, h) | (_, _, Rect _ _ w h) <- frameImages pl] @?= [(side, side)]) r,
      testCase "root ADR 0527 I4: fit-content puts the image of a master frame in the bounds of the frame" $ do
        r <- layoutMini (horizontalStyle <> photoFrame "image = \"photo.png\"\nalt = \"写真\"\nfit = \"fit-content\"\n" <> "\n[masters.body]\nframes = [\"photo\"]\n") "本文。\n" [("photo.png", greyPng 30 10 Nothing)]
        case r of
          Right (geom, pl) -> do
            let top = snd (pgPageSize geom) - toSp Pt 20
            frameImages pl @?= [(1, "photo", Rect (toSp Pt 20) (top - toSp Pt 50) (toSp Pt 50) (toSp Pt 50))]
          Left ds -> assertFailure (show ds),
      testCase "root ADR 0527 I6: the image of a frame is drawn clipped to the path of the frame, at its rectangle" $ do
        (codes, pdf) <- buildMini fakeProvider False (horizontalStyle <> roundFrame "fit = \"fill-proportionally\"\n") "@frame round\n  @figure photo.png alt=写真\n\n本文。\n" [("photo.png", greyPng 200 100 Nothing)]
        codes @?= []
        contents <- maybe (assertFailure "no PDF") pageContents pdf
        case [c | c <- contents, "/Im" `BS.isInfixOf` c] of
          [c] -> do
            let ls = BC.lines c
                (beforeClip, fromClip) = break (BS.isSuffixOf "W n") ls
                clipPath = reverse (takeWhile (/= "q") (reverse beforeClip))
                drawn = takeWhile (/= "Q") (drop 1 fromClip)
            assertBool "the path of the circle" (length [l | l <- clipPath, " c" `BS.isSuffixOf` l] == 4 && not (any (BS.isSuffixOf "re W n") (take 1 fromClip)))
            case [BC.words l | l <- drawn, " Do Q" `BS.isSuffixOf` l] of
              -- 200pt by 100pt filling 50pt across: 100pt by 50pt, its sides 25pt out of the circle
              [q : w : _ : _ : h : _] -> (q, w, h) @?= ("q", "100", "50")
              other -> assertFailure (show other)
          other -> assertFailure (show (length other) <> " streams with an image"),
      testCase "root ADR 0527 I7: a frame without an image is drawn without a clip of a path" $ do
        (codes, pdf) <- buildMini fakeProvider False (horizontalStyle <> frameDef "quote" "x = \"20pt\"\ny = \"20pt\"\nwidth = \"100pt\"\nheight = \"25pt\"\n") "@frame quote\n  文。\n\n本文。\n" []
        codes @?= []
        contents <- maybe (assertFailure "no PDF") pageContents pdf
        assertBool "no clip of a path" (not (any (elem "h W n" . BC.lines) contents)),
      testCase "root ADR 0531 I4: HTML copies identical image files once and preserves both alt texts" $
        withSystemTempDirectory "golem-html" $ \tmp -> do
          let png = greyPng 20 20 Nothing
          writeProject tmp (miniManifest <> "[targets.html]\n") horizontalStyle "@nonumber\n@figure z.png alt=一枚目\n\n@nonumber\n@figure a.png alt=二枚目\n" [("z.png", png), ("a.png", png)]
          result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
          [diagCode d | d <- brDiagnostics result, isError d] @?= []
          filter (\p -> p == tmp </> "build/html/z.png" || p == tmp </> "build/html/a.png") (brWritten result) @?= [tmp </> "build/html/z.png"]
          page <- TIO.readFile (tmp </> "build/html/a.html")
          T.count "src=\"z.png\"" page @?= 2
          assertBool "keeps alt from the second figure" (T.isInfixOf "alt=\"二枚目\"" page),
      testCase "root ADR 0527: HTML writes the image of @frame as an img with its alt in the aside of the frame" $ do
        page <- withSystemTempDirectory "golem-html" $ \tmp -> do
          writeProject tmp (miniManifest <> "[targets.html]\n") (horizontalStyle <> photoFrame "") "@frame photo\n  @figure photo.png alt=写真\n\n本文。\n" [("photo.png", greyPng 20 20 Nothing)]
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
          [diagCode d | d <- brDiagnostics r, isError d] @?= []
          TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack page) ("<aside class=\"frame frame-photo\">\n<img src=\"photo.png\" alt=\"写真\">" `T.isInfixOf` T.replace "/>" ">" page)
        assertBool "no figure element" (not ("<figure" `T.isInfixOf` page)),
      testCase "root ADR 0527: the image of a frame of style.toml that is not there is G02033, of another format G02074" $ do
        (missing, _) <- buildMini fakeProvider False (horizontalStyle <> photoFrame "image = \"missing.png\"\n" <> "\n[masters.body]\nframes = [\"photo\"]\n") "本文。\n" []
        missing @?= [DiagnosticCode "G02033"]
        (format, _) <- buildMini fakeProvider False (horizontalStyle <> photoFrame "image = \"photo.gif\"\n" <> "\n[masters.body]\nframes = [\"photo\"]\n") "本文。\n" [("photo.gif", "GIF89a")]
        format @?= [DiagnosticCode "G02074"]
    ]
