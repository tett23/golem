-- | Where the operators of a PDF paint (root ADR 0838), on hand-made objects and on those of a document.
module PaintAreaSpec (tests) where

import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BC
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Geometry.Painted (Box (..), Region, overlap, regionParts)
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Test.Tasty
import Test.Tasty.HUnit

-- | A page of 100pt with a content, whose resources have plates, graphics states, an image, a figure and a font.
page :: ByteString -> PdfObjects
page content =
  PdfObjects
    "1.6"
    [ ODict [("Type", OName "Catalog"), ("Pages", ORef 2)],
      ODict [("Type", OName "Pages"), ("Kids", OArr [ORef 3]), ("Count", OInt 1), ("MediaBox", OArr (map OInt [0, 0, 100, 100]))],
      ODict [("Type", OName "Page"), ("Parent", ORef 2), ("Resources", resources), ("Contents", ORef 4)],
      OStream [] content,
      OStream [("Subtype", OName "Image"), ("ColorSpace", OName "DeviceCMYK"), ("Width", OInt 1), ("Height", OInt 1), ("BitsPerComponent", OInt 8)] "\0\0\0\0",
      OStream [("Subtype", OName "Form"), ("BBox", OArr (map OInt [0, 0, 10, 10])), ("Matrix", OArr (map OInt [2, 0, 0, 2, 0, 0])), ("Group", ODict [("S", OName "Transparency")]), ("Resources", resources)] "/Foil cs 1 scn 5 5 20 20 re f",
      ODict
        [ ("Subtype", OName "TrueType"),
          ("FirstChar", OInt 65),
          ("Widths", OArr [OInt 500, OInt 700]),
          ("FontDescriptor", ODict [("Ascent", OInt 800), ("Descent", OInt (-200))])
        ]
    ]
    (ODict [("Root", ORef 1)])
  where
    resources =
      ODict
        [ ("ColorSpace", ODict [("Foil", OArr [OName "Separation", OName "P foil", OName "DeviceCMYK", ONull]), ("Both", OArr [OName "DeviceN", OArr [OName "P foil", OName "P red"], OName "DeviceCMYK", ONull])]),
          ( "ExtGState",
            ODict
              [ ("Over", ODict [("OP", OBool True), ("op", OBool True)]),
                ("Lines", ODict [("OP", OBool True), ("op", OBool False)]),
                ("Alone", ODict [("OP", OBool True)]),
                ("Half", ODict [("ca", OReal "0.5")]),
                ("Multiply", ODict [("BM", OName "Multiply")])
              ]
          ),
          ("XObject", ODict [("Im", ORef 5), ("Fm", ORef 6)]),
          ("Font", ODict [("F1", ORef 7)])
        ]

areas :: ByteString -> [PaintArea]
areas = paintAreas glyphs . page

-- | Every glyph of the page 1/2 em wide and high on the baseline, but code 32.
glyphs :: Text -> Int -> Maybe (Rational, Rational, Rational, Rational)
glyphs _ code = if code == 32 then Nothing else Just (0, 0, 1 / 2, 1 / 2)

-- | The box around the parts of a region; nothing when it has no area.
regionBounds :: Region -> Maybe Box
regionBounds r = case regionParts r of
  [] -> Nothing
  bs -> Just (Box (minimum [x | Box x _ _ _ <- bs]) (minimum [y | Box _ y _ _ <- bs]) (maximum [x | Box _ _ x _ <- bs]) (maximum [y | Box _ _ _ y <- bs]))

-- | The bounds of each area in pt.
bounds :: ByteString -> [Maybe Box]
bounds = map (fmap inPt . regionBounds . parRegion) . areas
  where
    inPt (Box x0 y0 x1 y1) = Box (x0 / 65536) (y0 / 65536) (x1 / 65536) (y1 / 65536)

only :: Rational -> Rational -> Rational -> Rational -> [Maybe Box]
only a b c d = [Just (Box a b c d)]

tests :: TestTree
tests =
  testGroup
    "the areas a PDF paints (root ADR 0838)"
    [ testCase "root ADR 0838: a path covers its shape in its matrix and clips" $ do
        bounds "10 20 30 40 re f" @?= only 10 20 40 60
        bounds "q 2 0 0 2 5 5 cm 10 20 30 40 re f Q 1 1 1 1 re f" @?= only 25 45 85 125 <> only 1 1 2 2
        bounds "q 0 0 20 100 re W n 10 20 30 40 re f Q 10 20 30 40 re f" @?= only 10 20 20 60 <> only 10 20 40 60
        bounds "0 0 m 10 0 l 10 10 l h 20 20 m 30 20 l 20 30 l f" @?= only 0 0 30 30
        bounds "0 0 m 0 40 40 40 40 0 c f" @?= only 0 0 40 30,
      testCase "root ADR 0838: a line covers its width" $ do
        bounds "4 w 10 10 m 50 10 l S" @?= only 10 8 50 12
        bounds "2 0 0 2 0 0 cm 4 w 10 10 20 20 re S" @?= only 16 16 64 64
        bounds "4 w 10 10 m 50 10 l 50 50 l s" @?= bounds "4 w 10 10 m 50 10 l 50 50 l h S"
        length (bounds "10 10 20 20 re B") @?= 2,
      testCase "root ADR 0838: a text covers the boxes of its glyphs, an image its square, a shading its clip" $ do
        bounds "BT /F1 10 Tf 1 0 0 1 20 30 Tm <41> Tj ET" @?= only 20 30 25 35
        bounds "BT /F1 10 Tf 0 -1 1 0 20 30 Tm <41> Tj ET" @?= only 20 25 25 30
        bounds "BT /F1 10 Tf 20 30 Td (AB) Tj (A) Tj [(A) -1000 (A)] TJ ET" @?= only 20 30 30 35 <> only 32 30 37 35 <> only 37 30 57 35
        bounds "BT /F1 10 Tf 2 Tr 2 w 20 30 Td (A) Tj ET" @?= only 20 30 25 35 <> only 19 29 26 36
        bounds "BT /F1 10 Tf 3 Tr (A) Tj 0 Tr ( ) Tj ET" @?= [Nothing]
        bounds "q 30 0 0 40 10 20 cm /Im Do Q" @?= only 10 20 40 60
        bounds "q 10 10 5 5 re W n /None sh Q" @?= []
        [parColorants a | a <- areas "/Foil cs 1 scn 30 0 0 40 10 20 cm /Im Do"] @?= [Nothing],
      testCase "root ADR 0838: a figure is drawn in its matrix and its box" $
        bounds "1 0 0 1 50 50 cm /Fm Do" @?= only 60 60 70 70,
      testCase "root ADR 0838 I2: the overprint of the operator that paints" $ do
        let flags = map parOverprint . areas
        flags "/Over gs 0 0 1 1 re B" @?= [True, True]
        flags "/Lines gs 0 0 1 1 re B" @?= [False, True]
        flags "/Alone gs 0 0 1 1 re B" @?= [True, True]
        flags "q /Over gs Q 0 0 1 1 re f" @?= [False]
        flags "/Lines gs BT /F1 10 Tf 2 Tr (A) Tj ET /Im Do /Fm Do" @?= [False, True, False, False],
      testCase "root ADR 0838: what is painted transparently" $ do
        let flags = map parTransparent . areas
        flags "/Half gs 0 0 1 1 re B" @?= [True, False]
        flags "/Multiply gs 0 0 1 1 re B" @?= [True, True]
        flags "0 0 1 1 re f /Fm Do q /Half gs /Fm Do Q /Fm Do" @?= [False, False, True, False],
      testCase "root ADR 0838: the colorants of a paint and those with ink" $
        [(parColorants a, parInked a) | a <- areas "0 0 1 1 re f /Foil cs 0 scn 0 0 1 1 re f 1 scn 0 0 1 1 re f /Both cs 0 1 scn 0 0 1 1 re f"]
          @?= [(Nothing, []), (Just ["P foil"], []), (Just ["P foil"], ["P foil"]), (Just ["P foil", "P red"], ["P red"])],
      testCase "root ADR 0838 I3: the areas of a document are exact to 1 sp" $
        [ [overlap (parRegion a) (parRegion b) | (a, b) <- zip painted (drop 1 painted)]
        | gap <- [-1, 0, 1],
          let painted = paintAreas glyphs (exactObjects (document [Rule (Rect 1000001 7 999999 65537), Rule (Rect (Sp (2000000 + gap)) 7 12345 65537)]))
        ]
          @?= [[True], [False], [False]],
      testCase "root ADR 0838: the PDF written keeps its four decimals" $ do
        let marks = [Rule (Rect 1000001 7 999999 65537)]
            content objs = [BC.unpack b | OStream _ b <- take 1 (drop 3 (pdfObjects objs))]
        assertBool "the exact objects have the stream of the PDF" (content (documentObjects (document marks)) /= content (exactObjects (document marks)))
        map paOperator (paintsOf (documentObjects (document marks))) @?= ["f"],
      testCase "root ADR 0838: the fonts by the names of their resources" $
        fontResourceNames (document [GlyphRun (FontRef 7) 10 [(1, 0, 0)], Saved [GlyphRun (FontRef 2) 10 [(1, 0, 0)]], GlyphRun (FontRef 7) 10 []])
          @?= Map.fromList [("F1", FontRef 7), ("F2", FontRef 2)]
    ]

document :: [Mark] -> Document
document marks =
  Document
    { docPages = [Page box box box [Artifact Layout marks] []],
      docFonts = Map.empty,
      docImages = Map.empty,
      docForms = Map.empty,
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
    box = Rect 0 0 6553600 6553600
