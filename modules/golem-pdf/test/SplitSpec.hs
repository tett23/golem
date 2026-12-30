-- | A document parted by its plates of finishing (root ADR 0840): what each PDF puts on each plate, point by point.
module SplitSpec (tests) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (nub, (\\))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Split
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "the plates of finishing in PDFs of their own (root ADR 0840)"
    [ testCase "root ADR 0840 I2, I3, I4, I6: split plates paint the same places" $
        forM_ [1 .. 3] $ \count -> do
          let finishing = take count ["P foil", "P spot uv", "P emboss"]
              areas = [(20, 20, 40, 40), (0, 0, 40, 40), (10, 10, 20, 50)]
              paints' = kinds (last finishing)
              pieces =
                [ (background : [k r | (k, r) <- [(a, r1), (b, r2)]], show (count, i, j, r1, r2))
                | (i, a) <- zip [0 :: Int ..] (kinds "P foil"),
                  (j, b) <- zip [0 :: Int ..] (paints' <> [printAfter | carries a]),
                  let (r1, r2) = ((0, 0, 40, 40), areas !! ((i + j) `mod` length areas))
                ]
          forM_ pieces $ \(ps, name) -> compareParts name finishing ps,
      testCase "root ADR 0840 I2: three plates one over another, with print between" $ do
        let finishing = ["P foil", "P spot uv"]
            all' = (0, 0, 40, 40)
        forM_ [(a, b, c) | a <- kinds "P foil", b <- kinds "P spot uv" <> kinds "P foil", c <- [solid "P foil" 0, solid "P spot uv" 30000]] $ \(a, b, c) ->
          compareParts "three" finishing [background, a all', b (20, 0, 20, 60), c (10, 10, 20, 20)],
      testCase "root ADR 0840 I2: the colours a container hands on" $ do
        let foil = SetColor (swatch [("P foil", 65535)])
            red = SetColor (swatch [("P red", 20000)])
            at n = Rule (rectOf (n * 10, 0, 8, 8))
        forM_
          [ [ActualText "a" [foil], at 1, red, at 2],
            [ActualText "a" [foil, at 0, red], at 1],
            [foil, Saved [red, at 0], at 1, Clipped (rectOf (0, 0, 25, 25)) [at 2, red, at 3], at 4],
            [red, Translated (pt 5) 0 [foil, at 0], at 1, SetOpacity 1, at 2]
          ]
          $ \ms -> compareParts (show (length ms)) ["P foil"] [Direct ms],
      testCase "root ADR 0840 I6: what is left of a DeviceN has the colorants it had, those at 0 too" $ do
        let doc = documentOf [Direct [SetColor (swatch [("P foil", 65535), ("Cyan", 0), ("Black", 32768)]), Rule (rectOf (0, 0, 10, 10))]]
        spaces (left ["P foil"] doc) @?= [PsDeviceN ["Cyan", "Black"]]
        spaces (left ["P foil"] (documentOf [Direct [SetColor (swatch [("P foil", 65535), ("Black", 32768)]), Rule (rectOf (0, 0, 10, 10))]])) @?= [PsSeparation "Black"]
        spaces (left ["P foil"] (documentOf [Direct [SetColor (swatch [("P foil", 65535), ("P red", 1)]), Rule (rectOf (0, 0, 10, 10))]])) @?= [PsSeparation "P red"],
      testCase "root ADR 0840 I5: page boxes" $
        forM_ [(style, bleed, folds) | style <- [Nothing, Just Western, Just Japanese], bleed <- [0, pt 9], folds <- [[], [pt 20, pt 50]]] $ \(style, bleed, folds) -> do
          let paper n =
                framePageWith
                  style
                  bleed
                  (pt 80, pt 60)
                  (Just (FoldShape True (pt 20) 16384))
                  (Folds folds (map (const (pt 30)) (take 1 folds)))
                  [Artifact Layout [DeclaredPlates [ink "P foil"]], Artifact Layout [SetColor (swatch [("P foil", 65535)]), Rule (rectOf (n, 0, 10, 10))]]
                  []
              doc = (documentOf []) {docPages = map paper [1, 2, 3]}
              plate = either (error . T.unpack) id (onePlate none "P foil" [2, 3] doc)
              allBoxes d = [(pageMediaBox p, pageTrimBox p, pageBleedBox p) | p <- docPages d]
              rects d = [[args | (op, args) <- fromMaybe [] (contentOperations c), op `elem` ["re", "cm"]] | c <- contentsOf (documentObjects d)]
          allBoxes plate @?= drop 1 (allBoxes doc)
          rects plate @?= drop 1 (rects doc)
          nub (concatMap (colours . documentObjects) [plate]) @?= [("k", ["0", "0", "0", "1"])]
          assertBool "All stays on the marks of the PDF for print" (null style || "All" `elem` allNames (documentObjects (left ["P foil"] doc)))
    ]
  where
    spaces d = nub [paSpace p | p <- paintsOf (documentObjects d)]
    left plates = either (error . T.unpack) id . withoutPlates none (Set.fromList plates)
    colours d = [(op, args) | c <- contentsOf d, (op, args) <- fromMaybe [] (contentOperations c), op `elem` ["k", "scn"]]

none :: Repaint
none = Repaint (\_ _ -> Left "no figure of a PDF")

pt :: Integer -> Sp
pt n = Sp (n * 65536)

rectOf :: (Integer, Integer, Integer, Integer) -> Rect
rectOf (x, y, w, h) = Rect (pt x) (pt y) (pt w) (pt h)

ink :: Text -> SpotInk
ink name = SpotInk name (0, 0, 0, 0)

swatch :: [(Text, Int)] -> Swatch
swatch inks = PrintSwatch (0, 0, 0, 0) [(ink name, t) | (name, t) <- inks] over

over :: Overprint
over = Overprint True True 1

-- | A paint of a rectangle: marks, or marks with the image or the drawing they place.
data Piece = Direct [Mark] | WithImage ImageData ([Mark] -> [Mark]) Rect | WithForm Drawing Rect

type Paint' = (Integer, Integer, Integer, Integer) -> Piece

-- | The print under the finishing, which knocks out.
background :: Piece
background = Direct [SetColor (Swatch 10 20 0 40), Rule (rectOf (5, 5, 50, 30)), SetColor (PrintSwatch (0, 0, 0, 0) [(ink "P red", 40000)] (Overprint False False 0)), Rule (rectOf (30, 0, 20, 70))]

solid :: Text -> Int -> Paint'
solid plate t r = Direct [SetColor (swatch [(plate, t)]), Rule (rectOf r)]

-- | A process colour that sets no overprint, so it has that of the colour before it.
printAfter :: Paint'
printAfter r = Direct [SetColor (Swatch 0 50 0 0), Rule (rectOf r)]

kinds :: Text -> [Paint']
kinds plate =
  [solid plate t | t <- [0, 30000, 65535]]
    <> [ \r -> Direct [SetColor (swatch [(plate, 65535), ("P red", 20000)]), Rule (rectOf r)],
         \r -> Direct [SetColor (swatch [("Black", 32768), ("Cyan", 0), (plate, 50000)]), Rule (rectOf r)],
         \r@(x, y, w, h) -> Direct [GradientPath NonZero (rectPath r) (Gradient (Axial (fromInteger x, fromInteger y) (fromInteger (x + w), fromInteger (y + h))) ramp)],
         \r -> WithImage pixels (\ms -> [Saved (SetColor (swatch [(plate, 0)]) : ms)]) (rectOf r),
         \r -> WithForm drawing (rectOf r)
       ]
  where
    ramp = PlateGradient over [ink plate] [(0, (0, 0, 0, 0), [0]), (1 / 2, (0, 0, 0, 0), [1]), (1, (0, 0, 0, 0), [1 / 4])]
    pixels = ImageData 2 2 8 (CsInks [ink plate] over) Nothing (BS.pack [0, 255, 128, 64]) False False Nothing
    box x y w h = [SegMove (x, y), SegLine (x + w, y), SegLine (x + w, y + h), SegLine (x, y + h), SegClose]
    drawing =
      Drawing
        (40, 40)
        [ DrawProcessPath (Just (swatch [(plate, 40000), ("P red", 10000)])) Nothing (box 0 0 20 40),
          DrawGroup [1, 0, 0, 1, 10, 0] (Just (0, 0, 20, 20)) [DrawProcessPath (Just (swatch [(plate, 65535)])) Nothing (box 0 0 40 40), DrawProcessGradient (Axial (0, 0) (20, 0)) ramp (box 5 5 10 10)],
          DrawPdfOps
            ( [PdfSaveState, PdfFillProcessColor (swatch [(plate, 0)])]
                <> [PdfMove (0, 0), PdfLine (8, 0), PdfLine (8, 8), PdfLine (0, 8), PdfClose, PdfFill]
                <> [PdfRestoreState, PdfFillProcessColor (swatch [("P red", 65535)]), PdfMove (30, 30), PdfLine (40, 30), PdfLine (40, 40), PdfLine (30, 40), PdfClose, PdfFill]
            )
        ]
        [1, 0, 0, 1, 0, 0]

-- | Whether the colour of a paint stays in force for the next one.
carries :: Paint' -> Bool
carries k = case k (0, 0, 1, 1) of
  Direct (SetColor _ : _) -> True
  _ -> False

rectPath :: (Integer, Integer, Integer, Integer) -> Path
rectPath (x, y, w, h) = Path [SubPath (p x y) [LineTo (p (x + w) y), LineTo (p (x + w) (y + h)), LineTo (p x (y + h))] True]
  where
    p a b = (pt a, pt b)

documentOf :: [Piece] -> Document
documentOf pieces =
  Document
    { docPages = [Page box box box [Artifact Layout [DeclaredPlates (map ink ["P foil", "P spot uv", "P emboss", "P red"])], Artifact Layout (concat marksOf)] []],
      docFonts = Map.empty,
      docImages = Map.fromList [(ImageRef n, image) | (n, WithImage image _ _) <- numbered],
      docForms = Map.fromList [(FormRef n, DrawnForm d) | (n, WithForm d _) <- numbered],
      docTitle = "",
      docDate = (2026, 12, 30),
      docId = documentId "urn:test",
      docInstanceId = instanceId [],
      docProducer = "",
      docPdfX = Nothing,
      docLang = "ja",
      docPdfUa = Nothing,
      docStructure = structElem SDocument [],
      docPageLabels = [],
      docOutline = [],
      docScreen = False
    }
  where
    numbered = zip [1 ..] pieces
    box = rectOf (0, 0, 80, 80)
    marksOf = [case piece of Direct ms -> ms; WithImage _ wrap r -> wrap [Image (ImageRef n) r]; WithForm _ r -> [Form (FormRef n) r] | (n, piece) <- numbered]

compareParts :: String -> [Text] -> [Piece] -> Assertion
compareParts name finishing pieces = do
  let doc = documentOf pieces
      whole = documentObjects doc
      part = either (error . T.unpack) documentObjects
      left = part (withoutPlates none (Set.fromList finishing) doc)
      points = [(x + 1 / 3, y + 1 / 5) | x <- [0, 10 .. 70], y <- [0, 10 .. 70]]
      wholes = platesAt whole points
      strip = Map.filterWithKey (\k _ -> k `notElem` finishing)
      inks = colorantsOf' whole
  forM_ (zip3 points wholes (platesAt left points)) $ \(at, there, here) ->
    assertEqual (name <> ": the print at " <> show at) (strip there) here
  assertEqual (name <> ": the names left") [] (filter (`elem` finishing) (allNames left))
  assertBool (name <> ": the colorants left") (all (`elem` (inks \\ finishing)) (colorantsOf' left))
  forM_ finishing $ \plate -> do
    let apart = part (onePlate none plate [1] doc)
        blacks = platesAt apart points
    forM_ (zip3 points wholes blacks) $ \(at, there, here) ->
      assertEqual (name <> ": " <> T.unpack plate <> " at " <> show at) (amount plate there) (amount "Black" here)
    assertBool (name <> ": only the black of DeviceCMYK") (all onlyBlack (paintsOf apart))
    assertEqual (name <> ": no other colorant") Map.empty (Map.filterWithKey (\k v -> k /= "Black" && v /= 0) (Map.unionsWith max blacks))
  where
    amount plate = Map.findWithDefault 0 plate
    onlyBlack p = paSpace p == PsDeviceCmyk && (null (paComponents p) || take 3 (paComponents p) == ["0", "0", "0"])
    colorantsOf' pdf = nub (concat [case paSpace p of PsSeparation n -> [n]; PsDeviceN ns -> ns; PsDeviceCmyk -> ["Cyan", "Magenta", "Yellow", "Black"]; _ -> [] | p <- paintsOf pdf])

-- ------------------------------------------------------------------ a reader of the plates, apart from Golem.Pdf.Paint

-- | The bytes of the content of every page.
contentsOf :: PdfObjects -> [ByteString]
contentsOf pdf = [streamOf pdf (at' "Contents" p) | p <- pagesIn pdf]

pagesIn :: PdfObjects -> [Obj]
pagesIn (PdfObjects _ objects _) = [o | o@(ODict kv) <- objects, lookup "Type" kv == Just (OName "Page")]

resolve :: PdfObjects -> Obj -> Obj
resolve pdf@(PdfObjects _ objects _) = \case
  ORef n -> resolve pdf (objects !! (n - 1))
  o -> o

at' :: Text -> Obj -> Obj
at' key = \case
  ODict kv -> fromMaybe ONull (lookup key kv)
  OStream kv _ -> fromMaybe ONull (lookup key kv)
  _ -> ONull

get :: PdfObjects -> [Text] -> Obj -> Obj
get pdf keys o = foldl (\x k -> resolve pdf (at' k x)) (resolve pdf o) keys

streamOf :: PdfObjects -> Obj -> ByteString
streamOf pdf o = case resolve pdf o of
  s@(OStream _ bytes) | at' "Filter" s == OName "FlateDecode" -> either error id (inflateUpTo 10000000 bytes)
  OStream _ bytes -> bytes
  _ -> ""

-- | A name without the escape of a space, the only one here.
spelled :: Text -> Text
spelled = T.replace "#20" " "

allNames :: PdfObjects -> [Text]
allNames (PdfObjects _ objects _) = concatMap go objects
  where
    go = \case
      OName n -> [spelled n]
      OArr os -> concatMap go os
      ODict kv -> concatMap (go . snd) kv
      OStream kv _ -> concatMap (go . snd) kv
      _ -> []

number :: Obj -> Rational
number = \case
  OInt n -> fromInteger n
  OReal t -> decimal (T.unpack t)
  o -> error (show o)

decimal :: String -> Rational
decimal s = case s of
  '-' : rest -> negate (decimal rest)
  _ -> let (whole, frac) = break (== '.') s; digits = drop 1 frac in fromInteger (read ('0' : whole)) + (if null digits then 0 else read digits % 10 ^ length digits)

type Matrix6' = (Rational, Rational, Rational, Rational, Rational, Rational)

data State = State
  { stMatrix :: Matrix6',
    -- | whether the point is in every clip
    stInside :: Bool,
    stColour :: [(Text, Rational)],
    stSpace :: Maybe Obj,
    stOver :: Bool,
    stMode :: Bool
  }

-- | The amounts of each plate at points of the first page, in points.
platesAt :: PdfObjects -> [(Rational, Rational)] -> [Map Text Rational]
platesAt pdf = map (platesOf pdf (operationsOf (streamOf pdf (at' "Contents" (first' (pagesIn pdf))))))
  where
    first' xs = case xs of x : _ -> x; [] -> error "no page"

operationsOf :: ByteString -> [(ByteString, [ByteString])]
operationsOf = fromMaybe (error "content") . contentOperations

platesOf :: PdfObjects -> [(ByteString, [ByteString])] -> (Rational, Rational) -> Map Text Rational
platesOf pdf operations point = Map.filter (/= 0) (runContent (at' "Resources" page) (State (1, 0, 0, 1, 0, 0) True [] Nothing False False) operations Map.empty)
  where
    page = first (pagesIn pdf)
    runContent res start ops painted0 =
      let (_, _, _, _, painted) = foldl (step res) (start, [], [], False, painted0) ops in painted
    back (a, b, c, d, e, f) (x, y) = let det = a * d - b * c; (u, v) = (x - e, y - f) in ((d * u - c * v) / det, (a * v - b * u) / det)
    times (a, b, c, d, e, f) (a', b', c', d', e', f') = (a * a' + b * c', a * b' + b * d', c * a' + d * c', c * b' + d * d', e * a' + f * c' + e', e * b' + f * d' + f')
    six = \case [a, b, c, d, e, f] -> (a, b, c, d, e, f); xs -> error (show xs)
    -- every path here is a rectangle on the axes
    inPath st path = not (null path) && let (x, y) = back (stMatrix st) point in x >= minimum (map fst path) && x <= maximum (map fst path) && y >= minimum (map snd path) && y <= maximum (map snd path)
    lay st space colour plates
      | stOver st = Map.union (Map.fromList [c | c@(_, t) <- colour, not (stMode st && space == Just (OName "DeviceCMYK") && t == 0)]) plates
      | otherwise = Map.union (Map.fromList colour) (Map.map (const 0) plates)
    names space = case resolve pdf <$> space of
      Just (OName "DeviceCMYK") -> ["Cyan", "Magenta", "Yellow", "Black"]
      Just (OArr (OName "Separation" : OName n : _)) -> [spelled n]
      Just (OArr (OName "DeviceN" : OArr ns : _)) -> [spelled n | OName n <- ns]
      o -> error ("space " <> show o)
    process = Just (OName "DeviceCMYK")
    elements key o = case resolve pdf (at' key o) of OArr xs -> xs; x -> error (show x)
    first xs = case xs of x : _ -> x; [] -> error "none"
    step res acc@(st, stack, path, clipping, painted) (op, args) = case (op, args) of
      ("q", _) -> (st, st : stack, path, clipping, painted)
      ("Q", _) -> (first stack, drop 1 stack, path, clipping, painted)
      ("cm", _) -> (st {stMatrix = times (six (map num args)) (stMatrix st)}, stack, path, clipping, painted)
      ("re", _) | [x, y, w, h] <- map num args -> (st, stack, path <> [(x, y), (x + w, y + h)], clipping, painted)
      ("m", _) | [x, y] <- map num args -> (st, stack, path <> [(x, y)], clipping, painted)
      ("l", _) | [x, y] <- map num args -> (st, stack, path <> [(x, y)], clipping, painted)
      ("h", _) -> acc
      ("W", _) -> (st, stack, path, True, painted)
      ("n", _) -> done st painted
      ("f", _) -> done st (if stInside st && inPath st path then lay st (stSpace st) (stColour st) painted else painted)
      ("k", _) -> (st {stSpace = process, stColour = zip (names process) (map num args)}, stack, path, clipping, painted)
      ("K", _) -> acc
      ("cs", [n]) -> (st {stSpace = Just (spaceNamed n)}, stack, path, clipping, painted)
      _ | op `elem` ["sc", "scn"] -> (st {stColour = zip (names (stSpace st)) (map num args)}, stack, path, clipping, painted)
      ("CS", _) -> acc
      ("SCN", _) -> acc
      ("SC", _) -> acc
      ("gs", [n]) ->
        let state = get pdf ["ExtGState", name n] res
         in (st {stOver = at' "op" state == OBool True, stMode = at' "OPM" state == OInt 1}, stack, path, clipping, painted)
      ("sh", [n]) -> (st, stack, path, clipping, if stInside st then shade st (get pdf ["Shading", name n] res) painted else painted)
      ("Do", [n]) ->
        let object = get pdf ["XObject", name n] res
         in case at' "Subtype" object of
              OName "Image" -> (st, stack, path, clipping, if stInside st then image st object painted else painted)
              _ ->
                let st' = st {stMatrix = times (six (map number (elements "Matrix" object))) (stMatrix st)}
                    corners = case map number (elements "BBox" object) of [x0, y0, x1, y1] -> [(x0, y0), (x1, y1)]; box -> error (show box)
                 in (st, stack, path, clipping, runContent (at' "Resources" object) st' {stInside = stInside st && inPath st' corners} (operationsOf (streamOf pdf object)) painted)
      _ | op `elem` ["BMC", "BDC", "EMC", "w", "J", "j", "M", "d"] -> acc
      _ -> error (show (op, args))
      where
        num = decimal . BC.unpack
        name = T.pack . drop 1 . BC.unpack
        spaceNamed n = case name n of
          "DeviceCMYK" -> OName "DeviceCMYK"
          other -> get pdf ["ColorSpace", other] res
        done state plates = (if clipping then state {stInside = stInside state && inPath state path} else state, stack, [], False, plates)
    shade st shading plates =
      let (x0, y0, x1, y1) = case map number (elements "Coords" shading) of [a, b, c, d] -> (a, b, c, d); coords -> error (show coords)
          (x, y) = back (stMatrix st) point
          t = max 0 (min 1 (((x - x0) * (x1 - x0) + (y - y0) * (y1 - y0)) / ((x1 - x0) ^ (2 :: Int) + (y1 - y0) ^ (2 :: Int))))
          space = Just (resolve pdf (at' "ColorSpace" shading))
       in lay st space (zip (names space) (apply (at' "Function" shading) t)) plates
    apply f t =
      let o = resolve pdf f
       in case at' "FunctionType" o of
            OInt 2 -> [a + t * (b - a) | (a, b) <- zip (map number (elements "C0" o)) (map number (elements "C1" o))]
            OInt 3 ->
              let edges = 0 : map number (elements "Bounds" o) <> [1]
                  parts = zip3 (elements "Functions" o) edges (drop 1 edges)
                  (g, a, b) = first ([p | p@(_, _, b') <- parts, t <= b'] <> [last parts])
               in apply g ((t - a) / (b - a))
            _ -> error ("function " <> show o)
    image st object plates =
      let space = Just (resolve pdf (at' "ColorSpace" object))
          (w, h) = (number (at' "Width" object), number (at' "Height" object))
          n = length (names space)
          (x, y) = back (stMatrix st) point
          (column, row) = (floor (x * w), floor ((1 - y) * h)) :: (Int, Int)
          samples = streamOf pdf object
          value i = fromIntegral (BS.index samples ((row * round w + column) * n + i)) / 255
       in if x > 0 && x < 1 && y > 0 && y < 1 then lay st space (zip (names space) (map value [0 .. n - 1])) plates else plates
