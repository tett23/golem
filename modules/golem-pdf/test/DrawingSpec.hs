-- | Drawings of SVG figures as Form XObjects (golem-pdf ADR 0009).
module DrawingSpec (tests) where

import Codec.Compression.Zlib qualified as Z
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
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
            assertEqual (out <> err) ExitSuccess code,
      testCase "root ADR 0580 I1, I2: DrawPdfOps serializes PDF operators and converts process colors for screen" $ do
        let ops =
              [ PdfSaveState,
                PdfConcatMatrix [1, 0, 0, 1, 2, 3],
                PdfRect 0 0 10 10,
                PdfClip,
                PdfMove (0, 0),
                PdfLine (10, 0),
                PdfCurve (10, 5) (5, 10) (0, 10),
                PdfClose,
                PdfFillEvenOdd,
                PdfLineWidth 2,
                PdfLineCap 1,
                PdfLineJoin 2,
                PdfMiterLimit 5,
                PdfDash [3, 1] 0,
                PdfFillColorSpace "DeviceCMYK",
                PdfFillProcessColor (Swatch 0 100 100 0),
                PdfStrokeColorSpace "DeviceCMYK",
                PdfStrokeProcessColor (Swatch 100 0 0 0),
                PdfRect 1 1 5 5,
                PdfClipEvenOdd,
                PdfRect 1 1 5 5,
                PdfFillStroke,
                PdfRestoreState
              ]
            d = Drawing (20, 20) [DrawPdfOps ops] [1, 0, 0, 1, 0, 0]
            content = drawingContent d
            screenContent = drawingContent (screenDrawing d)
        mapM_ (\needle -> assertBool (show needle) (needle `BS.isInfixOf` content)) ["q\n", "1 0 0 1 2 3 cm\n", "0 0 10 10 re\n", "W n\n", "W* n\n", "f*\n", "2 w\n", "1 J\n", "2 j\n", "5 M\n", "[3 1] 0 d\n", "/DeviceCMYK cs\n", "sc\n", "SC\n", "B\n", "Q\n"]
        assertBool "screenDrawing uses GolemSRGB" ("/GolemSRGB cs" `BS.isInfixOf` screenContent && not ("/DeviceCMYK cs 0 1 1 0 sc" `BS.isInfixOf` screenContent)),
      testCase "root ADR 0792 I1, I2, I4: every pair of a fill and a stroke in process colours, overprints and plates paints with its own colours and overprint" $
        sequence_
          [ do
              let ops = [PdfFillProcessColor fill, PdfStrokeProcessColor line, PdfSaveState, PdfRect 0 0 5 5, op, PdfRestoreState, PdfMove (0, 0), PdfLine (5, 5), PdfClose, op]
                  drawn = paintedWith (drawingContent (Drawing (20, 20) [DrawPdfOps ops] [1, 0, 0, 1, 0, 0]))
                  one = [(True, fill) | op /= PdfStroke] <> [(False, line) | op `notElem` [PdfFill, PdfFillEvenOdd]]
              assertEqual (show (fill, line, op)) (map (uncurry expectedPaint) (one <> one)) drawn
          | fill <- palette,
            line <- palette,
            op <- [PdfFill, PdfFillEvenOdd, PdfStroke, PdfFillStroke, PdfFillStrokeEvenOdd]
          ],
      testCase "root ADR 0792 I1, I2: the fill and the stroke of a path of an Emet drawing keep their own overprint" $
        sequence_
          [ assertEqual
              (show (fill, line))
              ([expectedPaint True sw | Just sw <- [fill]] <> [expectedPaint False sw | Just sw <- [line]])
              (paintedWith (drawingContent (Drawing (20, 20) [DrawProcessPath fill ((,2) <$> line) [SegMove (0, 0), SegLine (5, 0), SegLine (5, 5), SegClose]] [1, 0, 0, 1, 0, 0])))
          | fill <- Nothing : map Just palette,
            line <- Nothing : map Just palette
          ],
      testCase "root ADR 0792 I5: the resources of a drawing name the spaces and the states its content uses, and no others" $
        sequence_
          [ do
              let d = Drawing (20, 20) items [1, 0, 0, 1, 0, 0]
                  pdf = writePdfWithImageDigests Map.empty (doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm d)] Map.empty)
                  names line' = [w | w <- BC.words line', "/Plate" `BS.isPrefixOf` w]
                  used = Set.fromList (concatMap names (BC.lines (drawingContent d)))
                  form = BC.unlines [l | l <- BC.lines pdf, "/Subtype /Form" `BS.isInfixOf` l]
              assertEqual (show items) used (Set.fromList (names form))
          | fill <- palette,
            line <- palette,
            items <-
              [ [DrawProcessPath (Just fill) (Just (line, 1)) [SegMove (0, 0), SegLine (5, 0), SegClose]],
                [DrawGroup [1, 0, 0, 1, 2, 2] Nothing [DrawProcessPath (Just fill) Nothing [SegMove (0, 0), SegLine (5, 0), SegClose]]],
                [DrawPdfOps [PdfFillProcessColor fill, PdfStrokeProcessColor line, PdfRect 0 0 5 5, PdfFillStroke]],
                -- the space of a shading is written in it, not named by the content (root ADR 0793)
                [DrawProcessGradient (Axial (0, 0) (9, 0)) (swatchGradient [(0, fill), (1, line)]) [SegMove (0, 0), SegLine (5, 0), SegClose]]
              ]
          ],
      testCase "root ADR 0792 I3: process colours without overprint keep the operators they had" $ do
        let content = drawingContent (Drawing (20, 20) [DrawProcessPath (Just (Swatch 0 50 0 0)) (Just (Swatch 0 0 0 100, 2)) [SegMove (0, 0), SegLine (5, 0), SegClose], DrawPdfOps [PdfFillProcessColor (Swatch 0 50 0 0), PdfRect 0 0 5 5, PdfFill]] [1, 0, 0, 1, 0, 0])
        content @?= "1 0 0 -1 0 20 cm\n/GolemSRGB cs /GolemSRGB CS\nq\n0 0.5 0 0 k\n0 0 0 1 K 2 w 0 J 0 j 4 M [] 0 d\n0 0 m\n5 0 l\nh\nB\nQ\n/DeviceCMYK cs 0 0.5 0 0 sc\n0 0 5 5 re\nf\n",
      testCase "root ADR 0792 I6: a drawing on the screen is that of the alternate colours" $
        sequence_
          [ screenDrawing (drawing sw) @?= screenDrawing (drawing (let (c, m, y, k) = alternateSwatch sw in Swatch c m y k))
          | let drawing c = Drawing (9, 9) [DrawProcessPath (Just c) (Just (c, 1)) [SegMove (0, 0), SegLine (5, 0), SegClose], DrawPdfOps [PdfFillProcessColor c, PdfStrokeProcessColor c, PdfRect 0 0 5 5, PdfFillStroke]] [1, 0, 0, 1, 0, 0],
            sw <- palette
          ],
      testCase "root ADR 0792 I2, I4: one B has the op of the fill and the OP of the stroke, and becomes f and S where both read other OPMs" $ do
        let over s f mode = PrintSwatch (0, 0, 0, 100) [] (Overprint s f mode)
            plain = Swatch 0 50 0 0
            path = "0 0 5 5 re\n"
            tailOf ops = snd (BS.breakSubstring "/PlateOP" (drawingContent (Drawing (20, 20) [DrawPdfOps ops] [1, 0, 0, 1, 0, 0])))
            both fill line = tailOf [PdfFillProcessColor fill, PdfStrokeProcessColor line, PdfRect 0 0 5 5, PdfFillStroke]
        both (over False True 1) plain @?= "/PlateOP011 gs\n" <> path <> "B\n"
        both plain (over True False 1) @?= "/PlateOP101 gs\n" <> path <> "B\n"
        both (over True True 1) (over True True 0) @?= "/PlateOP111 gs\n" <> path <> "f\n/PlateOP110 gs\n" <> path <> "S\n",
      testCase "root ADR 0792 I2, I4: a colour set inside a path, and a restored state, put the gs before the whole path" $ do
        let over = PrintSwatch (0, 0, 0, 100) [] (Overprint True True 1)
            plain = Swatch 0 50 0 0
            content ops = BC.lines (drawingContent (Drawing (20, 20) [DrawPdfOps ops] [1, 0, 0, 1, 0, 0]))
        drop 2 (content [PdfMove (0, 0), PdfFillProcessColor over, PdfLine (5, 5), PdfLine (0, 5), PdfFill])
          @?= ["/PlateOP111 gs", "0 0 m", "/DeviceCMYK cs 0 0 0 1 sc", "5 5 l", "0 5 l", "f"]
        [l | l <- content [PdfFillProcessColor plain, PdfSaveState, PdfFillProcessColor over, PdfRect 0 0 5 5, PdfFill, PdfRestoreState, PdfRect 0 0 5 5, PdfFill, PdfRect 1 1 5 5, PdfFill], l `elem` ["q", "Q", "f"] || "/PlateOP" `BS.isPrefixOf` l]
          @?= ["q", "/PlateOP111 gs", "f", "Q", "/PlateOP000 gs", "f", "f"]
        -- a clip ends a path without paint, and the colour of a bare colour space does not overprint
        [l | l <- content [PdfFillProcessColor over, PdfRect 0 0 5 5, PdfClip, PdfFillColorSpace "DeviceCMYK", PdfRect 0 0 5 5, PdfFill], "/PlateOP" `BS.isPrefixOf` l]
          @?= ["/PlateOP000 gs"],
      testCase "root ADR 0792 I3, root ADR 0793 I3, I4: a gradient in process colours keeps its operators, and the overprint of a swatch before it does not reach it" $ do
        let stops = [(0, (60, 0, 90, 0)), (1, (0, 50, 0, 0))]
            gradient = PdfProcessShading (Axial (0, 0) (9, 0)) (swatchGradient [(at, Swatch c m y k) | (at, (c, m, y, k)) <- stops])
            content ops = drawingContent (Drawing (20, 20) [DrawPdfOps ops] [1, 0, 0, 1, 0, 0])
        content [gradient] @?= "1 0 0 -1 0 20 cm\n/GolemSRGB cs /GolemSRGB CS\n/Sh1 sh\n"
        BC.lines (content [PdfFillProcessColor (PrintSwatch (0, 0, 0, 100) [] (Overprint True True 1)), PdfRect 0 0 5 5, PdfFill, gradient])
          @?= ["1 0 0 -1 0 20 cm", "/GolemSRGB cs /GolemSRGB CS", "/DeviceCMYK cs 0 0 0 1 sc", "/PlateOP111 gs", "0 0 5 5 re", "f", "/PlateOP000 gs", "/Sh1 sh"],
      testCase "root ADR 0792 I3, I5: a drawing without operators and one in process colours have no resources of plates" $
        sequence_
          [ assertBool (show ops) (not ("/Plate" `BS.isInfixOf` pdf))
          | ops <- [[], [PdfFillProcessColor (Swatch 0 50 0 0), PdfRect 0 0 5 5, PdfFill]],
            let pdf = writePdfWithImageDigests Map.empty (doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm (Drawing (20, 20) [DrawPdfOps ops] [1, 0, 0, 1, 0, 0]))] Map.empty)
          ],
      testCase "root ADR 0793 I1, I2: the shading of every gradient of two or three stops has the plates of all of them, and at each stop its tints" $
        sequence_
          [ do
              let offsets = if length stops == 2 then [0, 1] else [0, 1 / 3, 1]
                  (space, function) = writtenShading (Gradient (Axial (0, 0) (10, 0)) (swatchGradient (zip offsets stops)))
                  process = any (null . swatchInks) stops
                  plates = Set.fromList [colorantName n | sw <- stops, (SpotInk n _, _) <- swatchInks sw]
                  names = [n | process, n <- ["Cyan", "Magenta", "Yellow", "Black"]] <> Set.toAscList plates
                  tint sw n = case swatchInks sw of
                    [] -> let (c, m, y, k) = alternateSwatch sw in maybe 0 Color.percentRatio (lookup n [("Cyan", c), ("Magenta", m), ("Yellow", y), ("Black", k)])
                    inks -> maybe 0 (\t -> toInteger t % 65535) (lookup n [(colorantName n', t) | (SpotInk n' _, t) <- inks])
              assertEqual (show stops) (names, process && not (null plates)) space
              assertBool (show stops) (and [near (function at) (map (tint sw) names) | (at, sw) <- zip offsets stops])
              -- linear between the first two stops
              assertBool (show stops) $ case (offsets, stops) of
                (_ : at : _, a : b : _) -> near (function (at / 2)) [(tint a n + tint b n) / 2 | n <- names]
                _ -> False
          | stops <- sequence [stopSwatches, stopSwatches] <> sequence [stopSwatches, stopSwatches, stopSwatches]
          ],
      testCase "root ADR 0793 I2: 32 plates, and 28 with a process colour, make a DeviceN of 32" $ do
        let ink n = SpotInk ("P" <> T.pack (show (n :: Int))) (0, 0, 0, 65535)
            spread from to = PrintSwatch (0, 0, 0, 100) [(ink n, 65535) | n <- [from .. to]] knockout
            colorants stops = length (fst (fst (writtenShading (Gradient (Axial (0, 0) (10, 0)) (swatchGradient (zip [0, 1] stops))))))
        colorants [spread 1 16, spread 17 32] @?= 32
        colorants [spread 1 28, Swatch 0 50 0 0] @?= 32,
      testCase "root ADR 0793 I3: sh paints with the overprint of fills of its stops, after any swatch, in a drawing, in an operator program and on a page" $
        sequence_
          [ do
              let colors = swatchGradient (zip [0, 1] stops)
                  gradient = Gradient (Axial (0, 0) (9, 0)) colors
                  content items = drawingContent (Drawing (20, 20) items [1, 0, 0, 1, 0, 0])
                  segs = [SegMove (0, 0), SegLine (5, 0), SegLine (5, 5), SegClose]
                  onPage = GradientPath NonZero (Path [SubPath (0, 0) [LineTo (65536, 0), LineTo (0, 65536)] True]) gradient
                  page marks = BL.toStrict (B.toLazyByteString (foldMap (markWithCarrier Written Map.empty Map.empty Map.empty (gradientNames [gradient]) Map.empty) marks))
              assertEqual (show (before, stops)) [over] (shadedWith (content [DrawProcessPath (Just before) Nothing segs, DrawProcessGradient (Axial (0, 0) (9, 0)) colors segs]))
              assertEqual (show (before, stops)) [over, over] (shadedWith (content [DrawPdfOps [PdfFillProcessColor before, PdfRect 0 0 5 5, PdfFill, PdfProcessShading (Axial (0, 0) (9, 0)) colors, PdfRect 0 0 5 5, PdfFill, PdfProcessShading (Axial (0, 0) (9, 0)) colors]]))
              assertEqual (show (before, stops)) [over] (shadedWith (page [Saved [SetColor before], onPage]))
          | before <- palette,
            (over, stops) <-
              [ (False, [Swatch 0 50 0 0, Swatch 0 0 0 100]),
                (False, [PrintSwatch (0, 0, 0, 100) [] (Overprint True False 1), Swatch 0 50 0 0]),
                (False, [PrintSwatch (0, 0, 0, 100) [(leaf, 65535)] (Overprint False False 1), PrintSwatch (0, 0, 0, 0) [(leaf, 0)] knockout]),
                (True, [PrintSwatch (0, 0, 0, 100) [] (Overprint False True 1), PrintSwatch (0, 50, 0, 0) [] (Overprint True True 1)]),
                (True, [PrintSwatch (60, 0, 90, 0) [(leaf, 65535)] (Overprint True True 0), PrintSwatch (0, 0, 0, 0) [(leaf, 0)] (Overprint True True 0)])
              ]
          ],
      testCase "root ADR 0793 I4: stops in process colours whose fills do not overprint are those without the keys" $
        sequence_
          [ swatchGradient [(0, PrintSwatch (0, 50, 0, 0) [] overprint), (1, Swatch 0 0 0 100)] @?= CmykGradient [(0, (0, 50, 0, 0)), (1, (0, 0, 0, 100))]
          | overprint <- [Overprint False False 1, Overprint True False 0, Overprint True False 1]
          ],
      testCase "root ADR 0793 I2, I3: stops in process colours that overprint are DeviceCMYK, with their own gs alone" $ do
        let over = Overprint False True 1
            colors = swatchGradient [(0, PrintSwatch (0, 50, 0, 0) [] over), (1, PrintSwatch (0, 0, 0, 100) [] over)]
            d = Drawing (20, 20) [DrawPdfOps [PdfProcessShading (Axial (0, 0) (9, 0)) colors]] [1, 0, 0, 1, 0, 0]
        drawingPlates d @?= PlateUses [] [] [over] []
        lookup "ColorSpace" (writtenDictionary (Gradient (Axial (0, 0) (9, 0)) colors)) @?= Just (OName "DeviceCMYK"),
      testCase "root ADR 0793 I5: a gradient on the screen is that of the alternate colours" $
        sequence_
          [ do
              let screen sws = screenGradient (Gradient (Axial (0, 0) (10, 0)) (swatchGradient (zip [0, 1 / 3, 1] sws)))
                  drawn sws = let colors = swatchGradient (zip [0, 1 / 3, 1] sws) in screenDrawing (Drawing (9, 9) [DrawProcessGradient (Axial (0, 0) (9, 0)) colors [SegMove (0, 0), SegLine (5, 0), SegClose], DrawPdfOps [PdfProcessShading (Axial (0, 0) (9, 0)) colors]] [1, 0, 0, 1, 0, 0])
                  alternates = [let (c, m, y, k) = alternateSwatch sw in Swatch c m y k | sw <- stops]
              screen stops @?= screen alternates
              drawn stops @?= drawn alternates
          | stops <- sequence [stopSwatches, stopSwatches, stopSwatches]
          ]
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

-- | A process colour, two that overprint in each mode, a plate at half and at 0, a plate that overprints and two plates.
palette :: [Swatch]
palette =
  [ Swatch 0 50 0 0,
    PrintSwatch (0, 0, 0, 100) [] (Overprint True True 1),
    PrintSwatch (25, 0, 0, 0) [] (Overprint True True 0),
    PrintSwatch (30, 0, 45, 0) [(leaf, 32768)] knockout,
    PrintSwatch (0, 0, 0, 0) [(leaf, 0)] knockout,
    PrintSwatch (60, 0, 90, 0) [(leaf, 65535)] (Overprint True True 0),
    PrintSwatch (95, 30, 95, 40) [(leaf, 13107), (moss, 65535)] (Overprint False True 1)
  ]

leaf, moss :: SpotInk
leaf = SpotInk "Leaf" (39321, 0, 58982, 0)
moss = SpotInk "Moss \28145" (55705, 19660, 62258, 26214)

-- | The stops of the tests of root ADR 0793: a process colour, a plate, the same at 0, another and both.
stopSwatches :: [Swatch]
stopSwatches =
  [ Swatch 0 50 0 0,
    PrintSwatch (60, 0, 90, 0) [(leaf, 65535)] knockout,
    PrintSwatch (0, 0, 0, 0) [(leaf, 0)] knockout,
    PrintSwatch (43, 15, 48, 20) [(moss, 32768)] knockout,
    PrintSwatch (95, 30, 95, 40) [(leaf, 13107), (moss, 65535)] knockout
  ]

-- | Equal within the digits the PDF is written with.
near :: [Rational] -> [Rational] -> Bool
near a b = length a == length b && and [abs (x - y) < 1 / 10 ^ (9 :: Int) | (x, y) <- zip a b]

-- | The dictionary of the shading of a drawing of one gradient, its references to colour spaces resolved.
writtenDictionary :: Gradient -> [(Text, Obj)]
writtenDictionary (Gradient geometry colors) =
  case [d | OStream form _ <- objects, Just (ODict resources) <- [lookup "Resources" form], Just (ODict [(_, ODict d)]) <- [lookup "Shading" resources]] of
    [d] -> [(k, resolve v) | (k, v) <- d]
    _ -> error "one shading expected"
  where
    objects = pdfObjects (documentObjects (doc [Form (FormRef 1) (Rect 0 0 65536 65536)] [(FormRef 1, DrawnForm drawing)] Map.empty))
    drawing = Drawing (20, 20) [DrawProcessGradient geometry colors [SegMove (0, 0), SegLine (5, 0), SegLine (5, 5), SegClose]] [1, 0, 0, 1, 0, 0]
    resolve = \case
      ORef n -> objects !! (n - 1)
      o -> o

{- | The colorants of the shading written for a gradient, in order, with
whether its space says that some are process colorants, and its function.
-}
writtenShading :: Gradient -> (([Text], Bool), Rational -> [Rational])
writtenShading gradient = (maybe (error "no space") space (lookup "ColorSpace" d), maybe (error "no function") evaluate (lookup "Function" d))
  where
    d = writtenDictionary gradient
    process = ["Cyan", "Magenta", "Yellow", "Black"]
    space = \case
      OName "DeviceCMYK" -> (process, False)
      OArr (OName "Separation" : OName n : _) -> ([n], False)
      OArr [OName "DeviceN", OArr names, OName "DeviceCMYK", _, ODict attributes]
        | Just (ODict colorants) <- lookup "Colorants" attributes,
          let inks = [n | OName n <- names],
          map fst colorants == filter (`notElem` process) inks ->
            case lookup "Process" attributes of
              Nothing -> (inks, False)
              Just (ODict [("ColorSpace", OName "DeviceCMYK"), ("Components", OArr components)])
                | components == map OName process -> (inks, True)
              other -> error (show other)
      other -> error (show other)
    evaluate function x = case function of
      ODict f
        | Just (OArr c0) <- lookup "C0" f, Just (OArr c1) <- lookup "C1" f -> [number a + x * (number b - number a) | (a, b) <- zip c0 c1]
        | Just (OArr parts) <- lookup "Functions" f,
          Just (OArr bounds) <- lookup "Bounds" f ->
            let edges = 0 : map number bounds <> [1]
             in case [(part, (x - low) / (high - low)) | (part, low, high) <- zip3 parts edges (drop 1 edges), x <= high] of
                  (part, y) : _ -> evaluate part y
                  [] -> error "outside"
      other -> error (show other)
    number = \case
      OInt n -> fromInteger n
      OReal t -> case T.splitOn "." t of
        [whole, fraction] -> fromInteger (read (T.unpack whole)) + read (T.unpack fraction) % (10 ^ T.length fraction)
        _ -> fromInteger (read (T.unpack t))
      other -> error (show other)

-- | Whether fills overprint at each sh of a content stream.
shadedWith :: ByteString -> [Bool]
shadedWith = go False [] . BC.lines
  where
    go _ _ [] = []
    go over stack (l : ls)
      | "q" `elem` BC.words l = go over (over : stack) ls
      | l == "Q", top : rest <- stack = go top rest ls
      | "/PlateOP" `BS.isPrefixOf` l = go (BC.index l 9 == '1') stack ls
      | " sh" `BS.isSuffixOf` l = over : go over stack ls
      | otherwise = go over stack ls

{- | What a fill (True) or a stroke in a swatch reads: the colour operands
with the space, whether it overprints, and the overprint mode where it
matters, for a process colour that overprints.
-}
expectedPaint :: Bool -> Swatch -> (Bool, [ByteString], Bool, Maybe Int)
expectedPaint isFill sw = (isFill, colour, over, if null (swatchInks sw) && over then Just mode else Nothing)
  where
    Overprint stroke fill mode = swatchOverprint sw
    over = if isFill then fill else stroke
    ratio n = BC.pack . trim . show $ (fromIntegral n / 100 :: Double)
    trim t = if ".0" `isSuffixOf` t then take (length t - 2) t else t
    colour = case swatchInks sw of
      [] -> let (c, m, y, k) = alternateSwatch sw in "/DeviceCMYK" : map ratio [c, m, y, k]
      inks -> ("/" <> TE.encodeUtf8 (spotSpaceName (map fst inks))) : map (TE.encodeUtf8 . componentRatio . snd) inks

{- | Each fill and stroke of a content stream with the colour and the
overprint in force. A gs or a colour between the operators of a path
fails: the PDF does not allow it.
-}
paintedWith :: ByteString -> [(Bool, [ByteString], Bool, Maybe Int)]
paintedWith = go start [] [] . BC.words
  where
    start = ((["?"], ["?"], (False, False, 0 :: Int)), False)
    go _ _ _ [] = []
    go st@((f, s, o@(ostroke, ofill, mode)), inPath) stack args (w : ws)
      | w `elem` ["m", "l", "c", "h", "re"] = go ((f, s, o), True) stack [] ws
      | w `elem` ["f", "f*"] = paint True : go ((f, s, o), False) stack [] ws
      | w == "n" = go ((f, s, o), False) stack [] ws
      | w == "S" = paint False : go ((f, s, o), False) stack [] ws
      | w `elem` ["B", "B*"] = paint True : paint False : go ((f, s, o), False) stack [] ws
      | w `elem` ["k", "K", "cs", "CS", "sc", "scn", "SC", "SCN", "gs", "q", "Q"], inPath = error ("inside a path: " <> show w)
      | w == "k" = go (("/DeviceCMYK" : operands, s, o), inPath) stack [] ws
      | w == "K" = go ((f, "/DeviceCMYK" : operands, o), inPath) stack [] ws
      | w == "cs" = go ((take 1 args, s, o), inPath) stack [] ws
      | w == "CS" = go ((f, take 1 args, o), inPath) stack [] ws
      | w `elem` ["sc", "scn"] = go ((take 1 f <> operands, s, o), inPath) stack [] ws
      | w `elem` ["SC", "SCN"] = go ((f, take 1 s <> operands, o), inPath) stack [] ws
      | w == "gs" = go ((f, s, case BC.unpack (BC.concat args) of { '/' : 'P' : 'l' : 'a' : 't' : 'e' : 'O' : 'P' : [a, b, c] -> (a == '1', b == '1', fromEnum c - 48); n -> error n }), inPath) stack [] ws
      | w == "q" = go st (st : stack) [] ws
      | w == "Q" = case stack of top : rest -> go top rest [] ws; [] -> error "Q"
      | w `elem` ["w", "J", "j", "M", "d", "cm"] = go st stack [] ws
      | otherwise = go st stack (w : args) ws
      where
        operands = reverse args
        paint isFill =
          let colour = if isFill then f else s
              over = if isFill then ofill else ostroke
           in (isFill, colour, over, if take 1 colour == ["/DeviceCMYK"] && over then Just mode else Nothing)
