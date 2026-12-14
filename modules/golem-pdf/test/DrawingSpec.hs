-- | Drawings of SVG figures as Form XObjects (golem-pdf ADR 0009).
module DrawingSpec (tests) where

import Codec.Compression.Zlib qualified as Z
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Golem.Color qualified as Color
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Golem.TestSupport.ExternalTool (needsTool)
import ImportSpec (minimalPdf)
import System.Directory (findExecutable)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit
import X4OutputSpec (withOldViolations)

-- | An sRGB colour from 0 to 255.
rgb :: Int -> Int -> Int -> Color.Rgb8
rgb = Color.rgb8Clamped

-- | Two process shadings.
wash, dusk :: Gradient
wash = Gradient (Axial (0, 0) (1, 0)) (CmykGradient [(0, (0, 0, 0, 0)), (1, (0, 0, 0, 100))])
dusk = Gradient (Concentric (0, 0) 1) (CmykGradient [(0, (100, 0, 0, 0)), (1, (0, 0, 0, 100))])

-- | Every typed operator of root ADR 0580 once.
everyOperator :: [DrawOp]
everyOperator =
  [ OpGroup (Just [1, 0, 0, 1, 2, 3]) [OpRect (0, 0) 4 5, OpClip EvenOdd, OpShade wash],
    OpGroup Nothing [OpMove (0, 0)],
    OpLineWidth (1 / 2),
    OpLineCap RoundCap,
    OpLineJoin BevelJoin,
    OpMiterLimit 10,
    OpDash [1, 2] (1 / 2),
    OpFillColor (ProcessColor (0, 50, 0, 100)),
    OpStrokeColor (ProcessColor (100, 0, 0, 0)),
    OpMove (0, 0),
    OpLine (1, 0),
    OpCurve (1, 1) (0, 1) (0, 0),
    OpClose,
    OpFillStroke EvenOdd,
    OpMove (0, 0),
    OpLine (1, 0),
    OpClip NonZero
  ]
    <> concat [[OpRect (0, 0) 1 1, paint] | paint <- [OpFill NonZero, OpFill EvenOdd, OpFillStroke NonZero, OpStroke, OpEndPath]]

-- | A red square with a black outline, 20 by 10.
redSquare :: Drawing
redSquare =
  Drawing
    (20, 10)
    [ DrawGroup
        [1, 0, 0, 1, 2, 3]
        Nothing
        [ DrawPath
            (PathPaint (Just (rgb 255 0 0)) NonZero (Just (PathStroke (rgb 0 0 0) 1 ButtCap MiterJoin 4 [] 0)))
            [SegMove (0, 0), SegLine (5, 0), SegCurve (6, 1) (6, 2) (5, 5), SegClose]
        ]
    ]
    [1, 0, 0, 1, 0, 0]

doc :: [Mark] -> [(FormRef, FormContent)] -> Map.Map ImageRef ImageData -> Document
doc marks forms images =
  Document
    { docPages = [Page box box box [Tagged (LeafId [0]) marks] []],
      docFonts = Map.empty,
      docImages = images,
      docForms = Map.fromList forms,
      docTitle = "t",
      docDate = (2026, 10, 17),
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
    box = Rect 0 0 (100 * 65536) (100 * 65536)

count :: ByteString -> ByteString -> Int
count needle hay = case BS.breakSubstring needle hay of
  (_, rest) | BS.null rest -> 0
  (_, rest) -> 1 + count needle (BS.drop (BS.length needle) rest)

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

tests :: TestTree
tests =
  testGroup
    "SVG drawings (ADR 0009)"
    [ testCase "a drawing is one Form XObject without fonts, its colours in the sRGB ICCBased" $ do
        let r = Rect 0 0 (40 * 65536) (20 * 65536)
            pdf = writePdfWithImageDigests Map.empty (doc [Form (FormRef 1) r, Form (FormRef 1) r] [(FormRef 1, DrawnForm redSquare)] Map.empty)
        count "/Subtype /Form" pdf @?= 1
        count "/Font" pdf @?= 0
        count "DeviceRGB" pdf @?= 0
        let content = BS.concat (streams pdf)
        assertBool (show content) ("/GolemSRGB cs /GolemSRGB CS" `BS.isInfixOf` content)
        assertBool (show content) ("1 0 0 sc" `BS.isInfixOf` content)
        assertBool (show content) ("0 0 0 SC 1 w 0 J 0 j 4 M [] 0 d" `BS.isInfixOf` content)
        assertBool (show content) ("5 5 c" `BS.isInfixOf` content && "\nB\n" `BS.isInfixOf` content),
      testCase "drawingContent turns y upwards, then writes the group's matrix, its clip and the path in order" $
        drawingContent
          ( Drawing
              (10, 20)
              [ DrawGroup
                  [1, 0, 0, 1, 2, 3]
                  (Just (0, 0, 4, 5))
                  [DrawPath (PathPaint (Just (rgb 128 0 255)) EvenOdd Nothing) [SegMove (0, 0), SegLine (1 / 3, 1), SegClose]]
              ]
              [1, 0, 0, 1, 0, 0]
          )
          -- 128/255 = 0.50196 to four decimals; 1/3 rounded to 1/65536 is 21845/65536 = 0.333328
          @?= "1 0 0 -1 0 20 cm\n/GolemSRGB cs /GolemSRGB CS\nq 1 0 0 1 2 3 cm\n0 0 4 5 re W n\nq\n0.502 0 1 sc\n0 0 m\n0.333328 1 l\nh\nf*\nQ\nQ\n",
      testCase "root ADR 0580 A1: each typed operator is written as its PDF operator, in the order of the list, inside q and Q" $
        drawingContent (Drawing (10, 20) [DrawOperators everyOperator] [1, 0, 0, 1, 0, 0])
          @?= BC.unlines
            [ "1 0 0 -1 0 20 cm",
              "/GolemSRGB cs /GolemSRGB CS",
              "q",
              "q",
              "1 0 0 1 2 3 cm",
              "0 0 4 5 re",
              "W* n",
              "/Sh1 sh",
              "Q",
              "q",
              "0 0 m",
              "Q",
              "0.5 w",
              "1 J",
              "2 j",
              "10 M",
              "[1 2] 0.5 d",
              "/DeviceCMYK cs",
              "0 0.5 0 1 sc",
              "/DeviceCMYK CS",
              "1 0 0 0 SC",
              "0 0 m",
              "1 0 l",
              "1 1 0 1 0 0 c",
              "h",
              "B*",
              "0 0 m",
              "1 0 l",
              "W n",
              "0 0 1 1 re",
              "f",
              "0 0 1 1 re",
              "f*",
              "0 0 1 1 re",
              "B",
              "0 0 1 1 re",
              "S",
              "0 0 1 1 re",
              "n",
              "Q"
            ],
      testCase "root ADR 0580: an empty list of operators writes nothing, not even q and Q" $
        drawingContent (Drawing (1, 1) [DrawOperators []] [1, 0, 0, 1, 0, 0]) @?= "1 0 0 -1 0 1 cm\n/GolemSRGB cs /GolemSRGB CS\n",
      testCase "root ADR 0580 I2: each distinct shading of the operators is one resource of the drawing, also inside groups" $
        Map.elems (drawingGradients (Drawing (1, 1) [DrawOperators [OpShade wash, OpGroup Nothing [OpShade wash, OpShade dusk]]] [1, 0, 0, 1, 0, 0])) @?= [1, 2],
      testCase "root ADR 0580: the screen drawing turns process colours and shadings into sRGB" $
        case drItems (screenDrawing (Drawing (1, 1) [DrawOperators [OpGroup Nothing [OpFillColor (ProcessColor (0, 0, 0, 0)), OpShade wash]]] [1, 0, 0, 1, 0, 0])) of
          [DrawOperators [OpGroup Nothing [OpFillColor (RgbColor c), OpShade (Gradient _ (RgbGradient _))]]] -> Color.rgb8Components c @?= (255, 255, 255)
          other -> assertFailure (show other),
      testCase "a group without a clip has no re W n" $
        drawingContent (Drawing (1, 1) [DrawGroup [2, 0, 0, 2, 0, 0] Nothing []] [1, 0, 0, 1, 0, 0])
          @?= "1 0 0 -1 0 1 cm\n/GolemSRGB cs /GolemSRGB CS\nq 2 0 0 2 0 0 cm\nQ\n",
      testGroup
        "isolated lines in drawing Forms"
        [ testCase "golem-pdf ADR 0022 A2: a horizontal stroke keeps both endpoints and its quantized axis" $
            formStroke (DrawPath (strokeOnly black) [SegMove (10, 1 / 3), SegLine (110, 1 / 3)])
              @?= ["10 0.333328 m", "35 0.333328 85 0.333328 110 0.333328 c"],
          testCase "golem-pdf ADR 0022 A2: a descending vertical stroke keeps both endpoints and its axis" $
            formStroke (DrawPath (strokeOnly black) [SegMove (-(1 / 3), 9), SegLine (-(1 / 3), 1)])
              @?= ["-0.333328 9 m", "-0.333328 7 -0.333328 3 -0.333328 1 c"],
          testCase "filled, dashed, hairline, degenerate, diagonal and connected paths retain their line operators" $ do
            let start = SegMove (0, 0)
                stop = SegLine (8, 0)
                side = [start, stop]
                withFill = (strokeOnly black) {ppFill = Just (rgb 20 30 40)}
                dashed = strokeOnly black {psDash = [1]}
                hairline = strokeOnly black {psWidth = 0}
            map
              formStroke
              [ DrawPath withFill side,
                DrawPath dashed side,
                DrawPath hairline side,
                DrawPath (strokeOnly black) [start, SegLine (0, 0)],
                DrawPath (strokeOnly black) [start, SegLine (8, 4)],
                DrawPath (strokeOnly black) (side <> [SegLine (8, 2)])
              ]
              @?= [ ["0 0 m", "8 0 l"],
                    ["0 0 m", "8 0 l"],
                    ["0 0 m", "8 0 l"],
                    ["0 0 m", "0 0 l"],
                    ["0 0 m", "8 4 l"],
                    ["0 0 m", "8 0 l", "8 2 l"]
                  ],
          testCase "the input to SVG recoloring retains the line operator" $
            pathOperators (drawingContentForRecoloring (strokeDrawing (DrawPath (strokeOnly black) [SegMove (0, 0), SegLine (8, 0)])))
              @?= ["0 0 m", "8 0 l"]
        ],
      testCase "a dashed stroke writes its colour, width, cap, join, miter limit and dash array" $
        drawingContent (Drawing (1, 1) [DrawPath (PathPaint Nothing NonZero (Just (PathStroke (rgb 0 255 0) (1 / 2) RoundCap BevelJoin 10 [1, 2, 3] (1 / 2)))) [SegMove (0, 0), SegCurve (1, 0) (1, 1) (0, 1)]] [1, 0, 0, 1, 0, 0])
          @?= "1 0 0 -1 0 1 cm\n/GolemSRGB cs /GolemSRGB CS\nq\n0 1 0 SC 0.5 w 1 J 2 j 10 M [1 2 3] 0.5 d\n0 0 m\n1 0 1 1 0 1 c\nS\nQ\n",
      testGroup
        "the painting operator follows the fill, the fill rule and the stroke"
        [ testCase (name <> " paints with " <> show op) $
            let content = drawingContent (Drawing (1, 1) [DrawPath (PathPaint fill rule stroke) [SegMove (0, 0)]] [1, 0, 0, 1, 0, 0])
             in assertBool (show content) (("0 0 m\n" <> op <> "\nQ\n") `BS.isSuffixOf` content)
        | (name, fill, rule, stroke, op) <-
            [ ("a fill", Just (rgb 0 0 0), NonZero, Nothing, "f"),
              ("an even-odd fill", Just (rgb 0 0 0), EvenOdd, Nothing, "f*"),
              ("a fill and a stroke", Just (rgb 0 0 0), NonZero, Just black, "B"),
              ("an even-odd fill and a stroke", Just (rgb 0 0 0), EvenOdd, Just black, "B*"),
              ("a stroke", Nothing, NonZero, Just black, "S"),
              ("a stroke with the even-odd rule", Nothing, EvenOdd, Just black, "S"),
              ("neither", Nothing, NonZero, Nothing, "n")
            ]
        ],
      testGroup
        "root ADR 0496 I4: the fill rules, caps and joins of golem-geometry write the operators and numbers of before"
        ( [ testCase ("root ADR 0496 I4: " <> show rule <> (if stroked then " with a stroke" else "") <> " paints with " <> show op) $
              let content = drawingContent (Drawing (1, 1) [DrawPath (PathPaint (Just (rgb 0 0 0)) rule (if stroked then Just black else Nothing)) [SegMove (0, 0)]] [1, 0, 0, 1, 0, 0])
               in assertBool (show content) (("0 0 m\n" <> op <> "\nQ\n") `BS.isSuffixOf` content)
          | (rule, stroked, op) <- [(NonZero, False, "f"), (EvenOdd, False, "f*"), (NonZero, True, "B"), (EvenOdd, True, "B*")]
          ]
            <> [ testCase ("root ADR 0496 I4: " <> show cap <> " and " <> show join <> " write " <> show expected) $
                   let content = drawingContent (Drawing (1, 1) [DrawPath (PathPaint Nothing NonZero (Just black {psCap = cap, psJoin = join})) [SegMove (0, 0)]] [1, 0, 0, 1, 0, 0])
                    in assertBool (show content) (expected `BS.isInfixOf` content)
               | (cap, capNumber) <- [(ButtCap, "0"), (RoundCap, "1"), (SquareCap, "2")],
                 (join, joinNumber) <- [(MiterJoin, "0"), (RoundJoin, "1"), (BevelJoin, "2")],
                 let expected = " w " <> capNumber <> " J " <> joinNumber <> " j "
               ]
        ),
      testCase "golem-pdf ADR 0022 I1: a drawing keeps its size and identity Matrix" $ do
        let pdf = writePdfWithImageDigests Map.empty (doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm redSquare)] Map.empty)
        -- redSquare keeps its 20 by 10 box without scaling in the Matrix
        assertBool (show pdf) ("/BBox [0 0 20 10]" `BS.isInfixOf` pdf)
        assertBool (show pdf) ("/Matrix [1 0 0 1 0 0]" `BS.isInfixOf` pdf),
      testCase "golem-pdf ADR 0016 A1: a drawing has only the known output intent and ICC violations" $ do
        let objects = documentObjects (doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm redSquare)] Map.empty) {docPdfX = Just (PdfX "fake-cmyk-profile" "JC200103" [] [] Nothing)}
        -- the fake output profile is a violation of the fixture
        map x4Rule (verify objects) @?= ["output-profile-icc"]
        -- the output intent and the sRGB profile Golem wrote before golem-pdf ADR 0018, built back, are found
        map x4Rule (verify (withOldViolations objects)) @?= ["output-condition-info", "output-profile-icc", "print-icc-profile"],
      testCase "the sRGB profile is written once for images, PDF figures and drawings" $ do
        img <- either (assertFailure . show) pure (readImage rgbPng)
        page <- either (assertFailure . show) pure (importPage 1 rgbFigure)
        let r = Rect 0 0 65536 65536
            pdf = writePdfWithImageDigests Map.empty (doc [Image (ImageRef 1) r, Form (FormRef 1) r, Form (FormRef 2) r] [(FormRef 1, DrawnForm redSquare), (FormRef 2, ImportedForm page)] (Map.fromList [(ImageRef 1, img)]))
        count "/N 3" pdf @?= 1,
      testCase "the same drawing gives the same bytes" $ do
        let d = doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm redSquare)] Map.empty
        writePdfWithImageDigests Map.empty d @?= writePdfWithImageDigests Map.empty d,
      needsTool "qpdf" (findExecutable "qpdf") $ \qpdf ->
        testCase "qpdf --check accepts a drawing" $ do
          exe <- qpdf
          withSystemTempDirectory "golem-pdf" $ \dir -> do
            let path = dir </> "drawing.pdf"
            BS.writeFile path (writePdfWithImageDigests Map.empty (doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm redSquare)] Map.empty))
            (code, out, err) <- readProcessWithExitCode exe ["--check", path] ""
            assertEqual (out <> err) ExitSuccess code
    ]
  where
    black = PathStroke (rgb 0 0 0) 1 ButtCap MiterJoin 4 [] 0
    -- a PDF figure in DeviceRGB, which gets the sRGB profile
    rgbFigure = minimalPdfWith "1 0 0 rg 0 0 1 1 re f"

strokeOnly :: PathStroke -> PathPaint
strokeOnly s = PathPaint Nothing NonZero (Just s)

strokeDrawing :: DrawItem -> Drawing
strokeDrawing item = Drawing (120, 30) [item] [1, 0, 0, 1, 0, 0]

formStroke :: DrawItem -> [ByteString]
formStroke item =
  pathOperators . BS.concat . streams . writePdfWithImageDigests Map.empty $
    doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm (strokeDrawing item))] Map.empty

pathOperators :: ByteString -> [ByteString]
pathOperators = filter (\line -> any (`BS.isSuffixOf` line) [" m", " l", " c"]) . BC.lines

-- | The one-page PDF of ImportSpec with another content.
minimalPdfWith :: ByteString -> ByteString
minimalPdfWith content =
  let (before, rest) = BS.breakSubstring "0 0 0 1 k 0 0 100 50 re f" minimalPdf
      padded = content <> BS.replicate (25 - BS.length content) 32
   in before <> padded <> BS.drop 25 rest

-- | An RGB PNG of one pixel without a profile.
rgbPng :: ByteString
rgbPng =
  BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    <> chunk "IHDR" (be32 1 <> be32 1 <> BS.pack [8, 2, 0, 0, 0])
    <> chunk "IDAT" (BL.toStrict (Z.compress (BL.pack [0, 255, 0, 0])))
    <> chunk "IEND" ""
  where
    be32 :: Int -> ByteString
    be32 n = BS.pack [fromIntegral (n `div` (256 ^ i) `mod` 256) | i <- [3, 2, 1, 0 :: Int]]
    chunk name d = be32 (BS.length d) <> name <> d <> be32 0
