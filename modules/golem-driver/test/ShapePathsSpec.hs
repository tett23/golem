{- | The paths of master pages and the borders of text frames drawn in
the PDF (root ADR 0525): the strokes of the content streams, their
widths, ends, corners and dash arrays.
-}
module ShapePathsSpec (shapePathsTests) where

import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isPrefixOf)
import Data.Text qualified as T
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A stroke of a content stream: the line that sets its width, and the lines of its path.
data Stroke = Stroke {skSetup :: [BS.ByteString], skPath :: [BS.ByteString]}
  deriving stock (Eq, Show)

-- | The strokes of a content stream: each from a line that sets a width (w) to the line that strokes (S).
strokes :: BS.ByteString -> [Stroke]
strokes content = go (BC.lines content)
  where
    go ls = case break isWidth ls of
      (_, []) -> []
      (_, setup : rest) ->
        let (path, later) = break isStroke rest
         in Stroke (BC.words setup) (path <> take 1 later) : go (drop 1 later)
    isWidth l = " w" `BS.isInfixOf` l && not (" Tf" `BS.isInfixOf` l) && last' (BC.words l) /= "re"
    isStroke l = l == "S" || l == "h S"
    last' ws = if null ws then "" else last ws

-- | The width of a stroke in pt.
widthOf :: Stroke -> Rational
widthOf s = case break (== "w") (skSetup s) of
  (before, _ : _) | not (null before) -> ptToRational (last before)
  _ -> -1

-- | The x of the points of a stroke in pt.
xsOf :: Stroke -> [Rational]
xsOf s = [ptToRational x | l <- skPath s, let ws = BC.words l, not (null ws), last ws `elem` ["m", "l"], x : _ <- [ws]]

-- | The points of a stroke in pt.
pointsOf :: Stroke -> [(Rational, Rational)]
pointsOf s = [(ptToRational x, ptToRational y) | l <- skPath s, [x, y, op] <- [BC.words l], op `elem` ["m", "l"]]

style :: BS.ByteString -> BS.ByteString
style extra = horizontalStyle <> "\n[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n" <> extra

-- | The content streams of the pages of a book of the style and the text.
contents :: BS.ByteString -> T.Text -> IO [BS.ByteString]
contents st text = miniPdf fakeProvider True st text [] >>= inflateAll

-- | The strokes of every content stream of a book.
allStrokes :: BS.ByteString -> T.Text -> IO [Stroke]
allStrokes st text = concatMap strokes <$> contents st text

master :: BS.ByteString -> BS.ByteString
master paths = "\n[masters.body]\npaths = [" <> paths <> "]\n"

body :: T.Text
body = "本文。\n"

shapePathsTests :: [TestTree]
shapePathsTests =
  [ testCase "root ADR 0576 I3: a master gradient and its path mirror together on facing pages" $ do
      let st =
            style $
              "\n[color.swatches.ink]\ncmyk = [0, 0, 0, 100]\n"
                <> "[gradients.wash]\nkind = \"linear\"\nfrom = [\"20pt\", \"40pt\"]\nto = [\"100pt\", \"80pt\"]\nstops = [{ at = 0, color = \"red\" }, { at = 1, color = \"ink\" }]\n"
                <> "[paths.a]\nunit = \"pt\"\npath = \"M 20 40 L 100 80 L 20 80 Z\"\nx-from = \"outside\"\nfill = \"gradient:wash\"\n"
                <> master "\"a\""
      pdf <- miniPdf fakeProvider True st "一。\n\n@page-break\n\n二。\n" []
      streams <- inflateAll pdf
      let shadeCoords bytes = case BS.breakSubstring "/Coords [" bytes of
            (_, rest)
              | BS.null rest -> []
              | otherwise ->
                  let (values, remaining) = BC.break (== ']') (BS.drop (BS.length "/Coords [") rest)
                   in map ptToRational (BC.words values) : shadeCoords remaining
          pathPoints content =
            take 2 [(ptToRational x, ptToRational y) | [x, y, op] <- map BC.words (BC.lines content), op `elem` ["m", "l"]]
          close (x, y) (x', y') = abs (x - x') <= 1 / 100 && abs (y - y') <= 1 / 100
      case (shadeCoords pdf, map pathPoints (filter ("/Sh1 sh" `BS.isInfixOf`) streams)) of
        ([[x1, y1, x2, y2], [x3, y3, x4, y4]], [p1, p2]) -> do
          let pw = 148 * 72 / 254 * 10
          assertBool "the first shading follows the path" (length p1 == 2 && and (zipWith close [(x1, y1), (x2, y2)] p1))
          assertBool "the second shading follows the path" (length p2 == 2 && and (zipWith close [(x3, y3), (x4, y4)] p2))
          assertBool "the same placement reflects the shading" (close (pw - x1, y1) (x3, y3) && close (pw - x2, y2) (x4, y4))
        got -> assertFailure (show got),
    testCase "root ADR 0525 I3: a solid open path of a slanting segment is one S of the weight" $ do
      ss <- allStrokes (style ("[line-styles.l]\nweight = \"1pt\"\n[paths.a]\npath = \"M 20 40 L 100 80\"\nline-style = \"l\"\n" <> master "\"a\"")) body
      map widthOf ss @?= [1],
    testCase "root ADR 0525 I3: a solid closed path of curves is one S" $ do
      ss <- allStrokes (style ("[line-styles.l]\nweight = \"0.5pt\"\n[paths.a]\npath = \"M 60 50 C 60 61 51 70 40 70 C 29 70 20 61 20 50 C 20 39 29 30 40 30 C 51 30 60 39 60 50 Z\"\nline-style = \"l\"\n" <> master "\"a\"")) body
      map widthOf ss @?= [0.5]
      map (last . skPath) ss @?= ["h S"],
    testCase "root ADR 0525: a path parallel to an axis is drawn as a rule, filled, not stroked" $ do
      cs <- contents (style ("[line-styles.l]\nweight = \"1pt\"\n[paths.a]\npath = \"M 20 40 L 100 40\"\nline-style = \"l\"\n" <> master "\"a\"")) body
      concatMap strokes cs @?= []
      assertBool "a filled rectangle" (not (all (null . rulesIn) cs)),
    testCase "root ADR 0525 I6: the border of a rectangular frame of thick-thin is two S, the thick one outside" $ do
      ss <- allStrokes (style "[line-styles.l]\nweight = \"3pt\"\nstyle = \"thick-thin\"\n[frames.f]\nx = \"30mm\"\ny = \"30mm\"\nwidth = \"50mm\"\nheight = \"20mm\"\nline-style = \"l\"\n[masters.body]\nframes = [\"f\"]\n") body
      map widthOf ss @?= [1.5, 0.75]
      case ss of
        [thick, thin] -> assertBool "the thick line outside" (minimum (xsOf thick) < minimum (xsOf thin))
        _ -> assertFailure (show ss),
    testCase "root ADR 0525 I6: the border of a rectangular frame of thin-thick is two S, the thin one outside" $ do
      ss <- allStrokes (style "[line-styles.l]\nweight = \"3pt\"\nstyle = \"thin-thick\"\n[frames.f]\nx = \"30mm\"\ny = \"30mm\"\nwidth = \"50mm\"\nheight = \"20mm\"\nline-style = \"l\"\n[masters.body]\nframes = [\"f\"]\n") body
      map widthOf ss @?= [0.75, 1.5]
      case ss of
        [thin, thick] -> assertBool "the thin line outside" (minimum (xsOf thin) < minimum (xsOf thick))
        _ -> assertFailure (show ss),
    testCase "root ADR 0525 I6: frames going clockwise and counterclockwise both have the thick line of thick-thin outside" $
      mapM_
        ( \p -> do
            ss <- allStrokes (style ("[line-styles.l]\nweight = \"3pt\"\nstyle = \"thick-thin\"\n[frames.f]\npath = \"" <> p <> "\"\nline-style = \"l\"\n[masters.body]\nframes = [\"f\"]\n")) body
            case ss of
              [thick, thin] -> do
                map widthOf ss @?= [1.5, 0.75]
                assertBool (show ss) (minimum (xsOf thick) < minimum (xsOf thin))
              _ -> assertFailure (show ss)
        )
        ["M 30 30 L 80 30 L 80 50 L 30 50 Z", "M 30 30 L 30 50 L 80 50 L 80 30 Z"],
    testCase "root ADR 0525 I6, I7: a path of x-from outside of thick-thin on the left and the right pages is mirrored" $ do
      ss <- allStrokes (style ("[line-styles.l]\nweight = \"3pt\"\nstyle = \"thick-thin\"\n[paths.a]\npath = \"M 20 40 L 60 80 L 100 40\"\nx-from = \"outside\"\nline-style = \"l\"\n" <> master "\"a\"")) "一。\n\n@page-break\n\n二。\n"
      case ss of
        [a1, b1, a2, b2] -> do
          map widthOf ss @?= [1.5, 0.75, 1.5, 0.75]
          let pw = 148 * 72 / 254 * 10
              mirror = map (first (pw -))
              close (x, y) (x', y') = abs (x - x') <= 1 / 100 && abs (y - y') <= 1 / 100
              same ps qs = length ps == length qs && and (zipWith close ps qs)
          assertBool "the thick lines mirrored" (same (mirror (pointsOf a1)) (pointsOf a2))
          assertBool "the thin lines mirrored" (same (mirror (pointsOf b1)) (pointsOf b2))
        _ -> assertFailure (show ss),
    testCase "root ADR 0525: dots along a slanting path are a dash array of no length with round ends and a phase" $ do
      ss <- allStrokes (style ("[line-styles.l]\nweight = \"1pt\"\nstyle = \"dotted\"\n[paths.a]\npath = \"M 20 40 L 100 80\"\nline-style = \"l\"\n" <> master "\"a\"")) body
      case ss of
        [s] -> do
          assertBool (show s) (["1", "J", "1", "j"] `isPrefixOf` drop 2 (skSetup s))
          assertBool (show s) ("[0" `elem` skSetup s && "d" `elem` skSetup s)
        _ -> assertFailure (show ss),
    testCase "root ADR 0525 I2: a book that defines [paths] and [line-styles] without using them is the book without them" $ do
      with' <- contents (style "[line-styles.l]\nweight = \"1pt\"\n[paths.a]\npath = \"M 20 40 L 100 80\"\nline-style = \"l\"\n") body
      without <- contents (style "") body
      with' @?= without,
    testCase "root ADR 0525: a path of a master page without a line style draws nothing" $ do
      ss <- allStrokes (style ("[paths.a]\npath = \"M 20 40 L 100 80\"\n" <> master "\"a\"")) body
      ss @?= [],
    testCase "root ADR 0525 I3: a @path of a slanting segment with the @style of a line style is one S of the weight" $ do
      ss <- allStrokes (style "[line-styles.l]\nweight = \"1pt\"\n") "本文。\n\n@style l\n@path d=\"M 20 40 L 100 80\"\n"
      map widthOf ss @?= [1],
    testCase "root ADR 0525: the paths of the master page are drawn before those of @path" $ do
      ss <- allStrokes (style ("[line-styles.m]\nweight = \"2pt\"\n[line-styles.l]\nweight = \"1pt\"\n[paths.a]\npath = \"M 20 40 L 100 80\"\nline-style = \"m\"\n" <> master "\"a\"")) "本文。\n\n@style l\n@path d=\"M 30 40 L 110 80\"\n"
      map widthOf ss @?= [2, 1],
    testCase "root ADR 0525: a @path is drawn on the page of the last line of the block before it" $ do
      cs <- contents (style "[line-styles.l]\nweight = \"1pt\"\n") "一。\n\n@page-break\n\n二。\n\n@style l\n@path d=\"M 20 40 L 100 80\"\n"
      [(i, map widthOf (strokes c)) | (i, c) <- zip [1 :: Int ..] cs, not (null (strokes c))] @?= [(2, [1])],
    testCase "root ADR 0525 I6, I7: a @path of x-from outside of thick-thin on the left and the right pages is mirrored" $ do
      ss <- allStrokes (style "[line-styles.l]\nweight = \"3pt\"\nstyle = \"thick-thin\"\n") "一。\n\n@style l\n@path d=\"M 20 40 L 60 80 L 100 40\" x-from=outside\n\n@page-break\n\n二。\n\n@style l\n@path d=\"M 20 40 L 60 80 L 100 40\" x-from=outside\n"
      case ss of
        [a1, b1, a2, b2] -> do
          map widthOf ss @?= [1.5, 0.75, 1.5, 0.75]
          let pw = 148 * 72 / 254 * 10
              mirror = map (first (pw -))
              close (x, y) (x', y') = abs (x - x') <= 1 / 100 && abs (y - y') <= 1 / 100
              same ps qs = length ps == length qs && and (zipWith close ps qs)
          assertBool "the thick lines mirrored" (same (mirror (pointsOf a1)) (pointsOf a2))
          assertBool "the thin lines mirrored" (same (mirror (pointsOf b1)) (pointsOf b2))
        _ -> assertFailure (show ss)
  ]
