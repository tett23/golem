{- | The Form XObjects of figures at their own size (golem-pdf ADR 0022):
the Matrix of a form only turns it and moves its box to the origin, and
the cm that places it scales it to the rectangle.
-}
module FormMatrixSpec (tests) where

import Codec.Compression.Zlib qualified as Z
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Golem.Color qualified as Color
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Hedgehog (Gen, annotateShow, assert, evalEither, forAll, property)
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import ImportSpec (catalog, classicPdf, stream)
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)
import Text.Printf (printf)

-- | A document of one page that places each form once, in order.
formsDoc :: [(FormContent, Rect)] -> Document
formsDoc forms =
  Document
    { docPages = [Page box box box [Tagged (LeafId [0]) [Form (FormRef n) r | (n, (_, r)) <- numbered]] []],
      docFonts = Map.empty,
      docImages = Map.empty,
      docForms = Map.fromList [(FormRef n, f) | (n, (f, _)) <- numbered],
      docTitle = "t",
      docDate = (2026, 12, 10),
      docId = documentId "urn:uuid:11111111-2222-4333-8444-555555555555",
      docInstanceId = instanceId ["source"],
      docProducer = "Golem 0.0.0-test",
      docPdfX = Nothing,
      docLang = "ja",
      docPdfUa = Nothing,
      docStructure = structElem SDocument [KidLeaf (LeafId [0])],
      docPageLabels = [],
      docOutline = [],
      docScreen = False
    }
  where
    numbered = zip [1 ..] forms
    box = Rect 0 0 (3000 * 65536) (3000 * 65536)

-- | A drawing of the size given, with one stroked line.
drawing :: (Rational, Rational) -> FormContent
drawing (w, h) = DrawnForm (Drawing (w, h) [DrawPath (PathPaint Nothing NonZero (Just (PathStroke (Color.rgb8Clamped 0 0 0) (1 / 2) ButtCap MiterJoin 4 [] 0))) [SegMove (0, 0), SegLine (w, h)]] [1, 0, 0, 1, 0, 0])

-- | A PDF of one page with the media box and Rotate given.
rotatedPdf :: ByteString -> Int -> ByteString
rotatedPdf mediaBox r =
  classicPdf
    ""
    [ catalog,
      (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
      (3, "<< /Type /Page /Parent 2 0 R /MediaBox [" <> mediaBox <> "] /Rotate " <> BC.pack (show r) <> " /Resources << >> /Contents 4 0 R >>"),
      (4, stream "" "0 0 1 1 re f")
    ]

imported :: ByteString -> Int -> Either String FormContent
imported mediaBox r = either (Left . show) (Right . ImportedForm) (importPage 1 (rotatedPdf mediaBox r))

-- | A decimal number of PDF syntax as a rational.
decimal :: ByteString -> Maybe Rational
decimal s0 =
  let (sign, s) = maybe (1, s0) (-1,) (BC.stripPrefix "-" s0)
      (i, f) = BC.break (== '.') s
      frac = BS.drop 1 f
      digits = BC.all (`elem` ['0' .. '9'])
   in if BS.null s || not (digits i && digits frac)
        then Nothing
        else Just (sign * ((if BS.null i then 0 else fromInteger (read (BC.unpack i))) + (if BS.null frac then 0 else (read (BC.unpack frac) :: Integer) % (10 ^ BS.length frac))))

-- | The numbers of the array after @key@, at each place it is written.
arraysAfter :: ByteString -> ByteString -> [[Rational]]
arraysAfter key pdf = case BS.breakSubstring key pdf of
  (_, rest) | BS.null rest -> []
  (_, rest) ->
    let body = BS.drop (BS.length key) rest
        inside = BC.takeWhile (/= ']') body
     in maybe [] pure (mapM decimal (BC.words inside)) <> arraysAfter key body

-- | Every Flate stream of a PDF, inflated.
streams :: ByteString -> [ByteString]
streams pdf = case BS.breakSubstring "/Filter /FlateDecode" pdf of
  (_, rest) | BS.null rest -> []
  (_, rest) ->
    let (_, lenAt) = BS.breakSubstring "/Length " rest
        n = maybe 0 fst (BC.readInt (BS.drop 8 lenAt))
        (_, body) = BS.breakSubstring "stream\n" lenAt
        raw = BS.take n (BS.drop 7 body)
        inflated = BL.toStrict (Z.decompress (BL.fromStrict raw))
     in inflated : streams (BS.drop 7 body)

-- | The line that places the form @n@ in the content of the page.
placement :: Int -> ByteString -> Maybe ByteString
placement n pdf =
  let needle = " cm /Fm" <> BC.pack (show n) <> " Do Q"
   in case [l | s <- streams pdf, l <- BC.lines s, needle `BS.isSuffixOf` l] of
        [l] -> Just l
        _ -> Nothing

-- | The six numbers of the cm that places the form @n@.
placementCm :: Int -> ByteString -> Maybe [Rational]
placementCm n pdf = case placementCams n pdf of
  [cm] -> Just cm
  _ -> Nothing

placementCams :: Int -> ByteString -> [[Rational]]
placementCams n pdf =
  [ values
  | streamBytes <- streams pdf,
    line <- BC.lines streamBytes,
    needle `BS.isSuffixOf` line,
    Just rest <- [BC.stripPrefix "q " line],
    Just values <- [mapM decimal (take 6 (BC.words rest))]
  ]
  where
    needle = " cm /Fm" <> BC.pack (show n) <> " Do Q"

-- | The point mapped by a PDF matrix [a b c d e f].
apply :: [Rational] -> (Rational, Rational) -> (Rational, Rational)
apply [a, b, c, d, e, f] (x, y) = (a * x + c * y + e, b * x + d * y + f)
apply m _ = error ("not a matrix: " <> show m)

-- | I1: the linear part of the Matrix, for a drawing (Rotate 0) or a PDF figure of the Rotate given.
i1Expected :: Int -> [Rational]
i1Expected = \case
  90 -> [0, -1, 1, 0]
  180 -> [-1, 0, 0, -1]
  270 -> [0, 1, -1, 0]
  _ -> [1, 0, 0, 1]

i1Holds :: Int -> [Rational] -> Bool
i1Holds rot m = length m == 6 && take 4 m == i1Expected rot

{- | The exact source-to-target corner correspondence, without consulting
the writer's dimensions or rounding.
-}
placementHolds :: Rational -> Int -> [Rational] -> [Rational] -> [Rational] -> [Rational] -> SpRect -> Bool
placementHolds tolerance rot source emitted matrix cm (x, y, w, h) =
  and
    [ abs (actualX - x') <= tolerance && abs (actualY - y') <= tolerance
    | (box, target) <- [(source, wanted), (emitted, wanted)],
      (corner, (x', y')) <- zip (corners box) target,
      let (actualX, actualY) = apply cm (apply matrix corner)
    ]
  where
    left = x % 65536
    bottom = y % 65536
    right = (x + w) % 65536
    top = (y + h) % 65536
    bl = (left, bottom)
    br = (right, bottom)
    tl = (left, top)
    tr = (right, top)
    wanted = case rot of
      90 -> [tl, bl, tr, br]
      180 -> [tr, tl, br, bl]
      270 -> [br, tr, bl, tl]
      _ -> [bl, br, tl, tr]
    corners [l, b, r, t] = [(l, b), (r, b), (l, t), (r, t)]
    corners box = error ("not a box: " <> show box)

sourceBox :: FormContent -> [Rational]
sourceBox (DrawnForm d) = let (w, h) = drSize d in [0, 0, w, h]
sourceBox (ImportedForm f) = let (l, b, r, t) = ipBox f in [l, b, r, t]

-- | The BBox, the Matrix and the cm of the form 1 of a PDF.
written :: ByteString -> Maybe ([Rational], [Rational], [Rational])
written pdf = case (arraysAfter "/BBox [" pdf, arraysAfter "/Matrix [" pdf, placementCm 1 pdf) of
  ([bbox], [matrix], Just cm) -> Just (bbox, matrix, cm)
  _ -> Nothing

-- | The BBox, the Matrix and the cm of a form placed alone in a rectangle.
writtenAlone :: FormContent -> SpRect -> Either String ([Rational], [Rational], [Rational])
writtenAlone f r =
  let pdf = writePdfWithImageDigests Map.empty (formsDoc [(f, toRect r)])
   in maybe (Left ("no BBox, Matrix or cm: " <> show (placement 1 pdf))) Right (written pdf)

-- | The I1 and the I2 test of a form of the Rotate given placed in a rectangle.
checks :: String -> Int -> IO FormContent -> SpRect -> [TestTree]
checks name rot form r =
  [ testCase ("golem-pdf ADR 0022 I1: " <> name) $ do
      (_, matrix, _) <- written'
      assertBool (show matrix) (i1Holds rot matrix),
    testCase ("golem-pdf ADR 0023 I1: placement error from exact rectangle: " <> name) $ do
      f <- form
      (bbox, matrix, cm) <- either assertFailure pure (writtenAlone f r)
      assertBool (show (bbox, matrix, cm)) (placementHolds (1 / 65536) rot (sourceBox f) bbox matrix cm r)
  ]
  where
    written' = form >>= \f -> either assertFailure pure (writtenAlone f r)

-- | A rectangle as the four integers of sp of a 'Rect'.
type SpRect = (Integer, Integer, Integer, Integer)

toRect :: SpRect -> Rect
toRect (x, y, w, h) = Rect (fromInteger x) (fromInteger y) (fromInteger w) (fromInteger h)

-- | A rectangle in pt, each number rounded to sp.
rectPt :: Rational -> Rational -> Rational -> Rational -> SpRect
rectPt x y w h = (sp x, sp y, sp w, sp h)
  where
    sp v = round (v * 65536)

genDrawn :: Gen (Rational, Rational)
genDrawn = (,) <$> size <*> size
  where
    size = (% 100) <$> Gen.integral (Range.linear 1 1440000)

genRect :: Gen SpRect
genRect = (,,,) <$> coord <*> coord <*> extent <*> extent
  where
    coord = Gen.integral (Range.linear 0 (1000 * 65536))
    extent = Gen.integral (Range.linear 1 (2000 * 65536))

-- | A media box of hundredths of a pt, written with two decimals.
genBox :: Gen ByteString
genBox = do
  x0 <- Gen.integral (Range.linearFrom 0 (-50000) 50000)
  y0 <- Gen.integral (Range.linearFrom 0 (-50000) 50000)
  w <- Gen.integral (Range.linear 100 1440000)
  h <- Gen.integral (Range.linear 100 1440000)
  pure (BC.unwords [BC.pack (hundredths v) | v <- [x0, y0, x0 + w, y0 + h]])
  where
    hundredths :: Integer -> String
    hundredths v = printf "%s%d.%02d" (if v < 0 then "-" else "" :: String) (abs v `div` 100) (abs v `mod` 100)

importedIO :: ByteString -> Int -> IO FormContent
importedIO box rot = either assertFailure pure (imported box rot)

tests :: TestTree
tests =
  testGroup
    "figure forms at their own size (golem-pdf ADR 0022)"
    [ testGroup
        "the boundary inputs"
        ( concat
            [ checks ("a drawing of " <> label (w, h) <> " placed in " <> label (rw, rh)) 0 (pure (drawing (w, h))) (rectPt 7 11 rw rh)
            | (w, h, rw, rh) <-
                [ (20, 10, 20, 10),
                  (20, 10, 40, 5),
                  (1, 1, 1, 1),
                  (300, 180, 1530709 % 10000, 918425 % 10000),
                  (1000, 1000, 10, 10),
                  (3, 3, 1, 1),
                  (14400, 14400, 2000, 2000),
                  (1000003, 1000003, 2007, 2007),
                  (4 / 10000000, 4 / 10000000, 1, 1),
                  (3, 3, 0, -2)
                ]
            ]
            <> checks "a PDF figure of 2384 by 3370 placed in 10 by 10" 0 (importedIO "0 0 2384 3370" 0) (rectPt 7 11 10 10)
            <> concat
              [ checks ("a PDF figure of Rotate " <> show rot <> " with the crop box " <> BC.unpack box <> " placed in 50 by 40") rot (importedIO box rot) (rectPt 7 11 50 40)
              | rot <- [0, 90, 180, 270],
                box <- ["10 20 110 70", "0 0 100 50", "-30.5 12.25 69.5 62.25"]
              ]
            <> [ testCase ("golem-pdf ADR 0022 I1: a drawing of " <> label (w, h) <> " placed in " <> label (rw, rh) <> " has the identity Matrix and a cm that scales by " <> BC.unpack scale) $ do
                   let pdf = writePdfWithImageDigests Map.empty (formsDoc [(drawing (w, h), toRect (rectPt 7 11 rw rh))])
                   assertBool (show pdf) ("/Matrix [1 0 0 1 0 0]" `BS.isInfixOf` pdf)
                   placement 1 pdf @?= Just ("q " <> scale <> " 7 11 cm /Fm1 Do Q")
               | (w, h, rw, rh, scale) <-
                   [ (20, 10, 20, 10, "1 0 0 1"),
                     (20, 10, 40, 5, "2 0 0 0.5"),
                     (1, 1, 1, 1, "1 0 0 1"),
                     (1000, 1000, 10, 10, "0.01 0 0 0.01")
                   ]
               ]
        ),
      testProperty "golem-pdf ADR 0022 I1: a drawing of any size placed in any rectangle has the identity linear part" . property $ do
        size <- forAll genDrawn
        r <- forAll genRect
        (_, matrix, _) <- evalEither (writtenAlone (drawing size) r)
        annotateShow matrix
        assert (i1Holds 0 matrix),
      testProperty "golem-pdf ADR 0023 I1: a drawing fits the exact placement within 1 sp" . property $ do
        size <- forAll genDrawn
        r <- forAll genRect
        (bbox, matrix, cm) <- evalEither (writtenAlone (drawing size) r)
        annotateShow (bbox, matrix, cm)
        assert (placementHolds (1 / 65536) 0 (sourceBox (drawing size)) bbox matrix cm r),
      testProperty "golem-pdf ADR 0022 I1: a PDF figure of any crop box and Rotate has the linear part of its Rotate" . property $ do
        box <- forAll genBox
        rot <- forAll (Gen.element [0, 90, 180, 270])
        r <- forAll genRect
        f <- evalEither (imported box rot)
        (_, matrix, _) <- evalEither (writtenAlone f r)
        annotateShow matrix
        assert (i1Holds rot matrix),
      testProperty "golem-pdf ADR 0023 I1: a PDF figure fits the exact placement within 1 sp" . property $ do
        box <- forAll genBox
        rot <- forAll (Gen.element [0, 90, 180, 270])
        r <- forAll genRect
        f <- evalEither (imported box rot)
        (bbox, matrix, cm) <- evalEither (writtenAlone f r)
        annotateShow (bbox, matrix, cm)
        assert (placementHolds (1 / 65536) rot (sourceBox f) bbox matrix cm r),
      testGroup
        "terminating transforms are exact"
        ( testCase "golem-pdf ADR 0023 I2: terminating transforms are exact at a translation of 1 sp" (exact 0 (drawing (20, 10)) (1, 1, 40 * 65536, 10 * 65536))
            : [ testCase ("golem-pdf ADR 0023 I2: terminating transforms are exact at Rotate " <> show rot) $ do
                  f <- importedIO "-10.0000001 -20.0000001 89.9999999 29.9999999" rot
                  exact rot f (rectPt 0 0 50 100)
              | rot <- [0, 90, 180, 270]
              ]
        ),
      testCase "golem-pdf ADR 0023 I3: shared box preserves extents" $ do
        let f = drawing (1 / 3, 4 / 10000000)
            small = rectPt 0 0 1 1
            large = rectPt 0 0 1000003 100003
            empty = rectPt 1 1 0 0
            d = (formsDoc [(f, toRect small)]) {docPages = [Page box box box [Tagged (LeafId [0]) [Form (FormRef 1) (toRect small), Saved [Form (FormRef 1) (toRect large)], Form (FormRef 1) (toRect empty)]] []]}
            box = toRect (rectPt 0 0 1000010 100010)
            pdf = writePdfWithImageDigests Map.empty d
            source = sourceBox f
        case (arraysAfter "/BBox [" pdf, arraysAfter "/Matrix [" pdf, placementCams 1 pdf) of
          ([bbox@[l, b, r, t]], [matrix], cms@[_, _, zero]) -> do
            assertBool (show bbox) (l == 0 && b == 0 && r >= 1 / 3 && t == 4 / 10000000)
            assertBool (show (bbox, cms)) (and (zipWith (placementHolds (1 / 65536) 0 source bbox matrix) cms [small, large, empty]))
            zero @?= [0, 0, 0, 0, 1, 1]
          unexpected -> assertFailure (show unexpected),
      testCase "golem-pdf ADR 0023 I4: repeated writes agree" $ do
        f <- importedIO "10 20 110 70" 90
        let d = formsDoc [(drawing (20, 10), toRect (rectPt 0 0 40 5)), (f, toRect (rectPt 50 50 30 40))]
        writePdfWithImageDigests Map.empty d @?= writePdfWithImageDigests Map.empty d
    ]
  where
    exact rot f r = do
      (bbox, matrix, cm) <- either assertFailure pure (writtenAlone f r)
      assertBool (show (bbox, matrix, cm)) (placementHolds 0 rot (sourceBox f) bbox matrix cm r)
    label (a, b) = show (fromRational a :: Double) <> " by " <> show (fromRational b :: Double)
