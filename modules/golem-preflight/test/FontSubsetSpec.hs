-- | Subsetted font, CID->GID, CFF, and ToUnicode checks, G09113 (root ADR 0676).
module FontSubsetSpec (tests, buildSimplePdf) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import FontTablesSpec (glyphs, sfnt, tablesOf)
import Golem.Length (Sp (..))
import Golem.Pdf (ArtifactKind (..), Content (..), Document (..), Font (..), FontProgram (..), FontRef (..), Mark (..), Page (..), StructType (..), writePdfWithImageDigests)
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Structure (structElem)
import Golem.Preflight.FontSubset (fontSubset)
import Golem.Preflight.Rules (Level (..), Rules (..), noneRules)
import Golem.Preflight.View (ExpectedGlyph (..), FontExpectation (..), View (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

validTrueType :: ByteString
validTrueType = sfnt (tablesOf (glyphs []))

-- | Minimal valid CID-keyed bare CFF font with 2 glyphs (.notdef and glyph 1).
minimalBareCff :: ByteString
minimalBareCff =
  BS.concat
    [ BS.pack [1, 0, 4, 1], -- header: major=1, minor=0, hdrSize=4, offSize=1
      nameIndex,
      topDictIndex,
      stringIndex,
      globalSubrIndex,
      charset,
      fdSelect,
      fdArray,
      charStrings
    ]
  where
    mkIndex [] = BS.pack [0, 0]
    mkIndex items =
      let n = length items
          offs = scanl (+) 1 (map BS.length items)
       in BS.pack [fromIntegral (n `div` 256), fromIntegral (n `mod` 256), 1]
            <> BS.pack (map fromIntegral offs)
            <> BS.concat items
    encInt :: Int -> ByteString
    encInt v = BS.pack [29, fromIntegral (v `div` 16777216), fromIntegral ((v `div` 65536) `mod` 256), fromIntegral ((v `div` 256) `mod` 256), fromIntegral (v `mod` 256)]
    nameIndex = mkIndex ["ABCDEF+TestCFF"]
    stringIndex = mkIndex ["Adobe", "Identity"]
    globalSubrIndex = mkIndex []
    -- Top DICT: ROS (391 392 0 12 30), charset (15), CharStrings (17), FDArray (12 36), FDSelect (12 37)
    headerAndNameLen = 4 + BS.length nameIndex
    topDictBodyLen = BS.length (mkTopDict 0 0 0 0)
    topDictIndexLen = 3 + 2 + topDictBodyLen
    baseOff = headerAndNameLen + topDictIndexLen + BS.length stringIndex + BS.length globalSubrIndex
    charsetOff = baseOff
    charset = BS.pack [0, 0, 1] -- format 0, glyph 1 -> CID 1
    fdSelectOff = charsetOff + BS.length charset
    fdSelect = BS.pack [0, 0, 0] -- format 0, 2 glyphs -> FD 0
    fdArrayOff = fdSelectOff + BS.length fdSelect
    fdArray = mkIndex [BS.pack [18, 0, 0]] -- dummy FD dict
    csOff = fdArrayOff + BS.length fdArray
    charStrings = mkIndex [BS.pack [14], BS.pack [14]] -- 2 endchar glyphs
    mkTopDict cOff fsOff faOff chOff =
      BS.concat
        [ encInt 391,
          encInt 392,
          encInt 0,
          BS.pack [12, 30], -- ROS
          encInt cOff,
          BS.pack [15], -- charset
          encInt fsOff,
          BS.pack [12, 37], -- FDSelect
          encInt faOff,
          BS.pack [12, 36], -- FDArray
          encInt chOff,
          BS.pack [17] -- CharStrings
        ]
    topDictIndex = mkIndex [mkTopDict charsetOff fdSelectOff fdArrayOff csOff]

sampleFont :: FontProgram -> [(Int, Text)] -> Font
sampleFont prog toU =
  Font
    { fontName = "ABCDEF+TestFont",
      fontProgram = prog,
      fontVertical = False,
      fontWidths = [(0, 500), (1, 500)],
      fontVerticalMetrics = [],
      fontDefaultVertical = (880, -1000),
      fontAscent = 800,
      fontDescent = -200,
      fontCapHeight = 700,
      fontStemV = 80,
      fontBBox = (0, -200, 1000, 800),
      fontItalicAngle = 0,
      fontToUnicode = [(fromIntegral g, t) | (g, t) <- toU],
      fontCidSystemInfo = ("Adobe", "Identity", 0)
    }

buildSimplePdf :: Font -> [[Mark]] -> ByteString
buildSimplePdf f pageMarks =
  let box = Rect 0 0 (Sp (65536 * 200)) (Sp (65536 * 200))
      mkPage ms = Page box box box [Artifact Layout ms] []
      doc =
        Document
          { docPages = map mkPage pageMarks,
            docFonts = Map.singleton (FontRef 0) f,
            docImages = Map.empty,
            docForms = Map.empty,
            docTitle = "T",
            docDate = (2026, 1, 1),
            docId = "id",
            docInstanceId = "inst",
            docProducer = "Golem",
            docPdfX = Nothing,
            docLang = "ja",
            docPdfUa = Nothing,
            docStructure = structElem SDocument [],
            docPageLabels = [],
            docOutline = [],
            docScreen = False
          }
   in writePdfWithImageDigests mempty doc

samplePdf :: FontProgram -> [(Int, Text)] -> [Mark] -> ByteString
samplePdf prog toU marks = buildSimplePdf (sampleFont prog toU) [marks]

baseView :: ByteString -> [FontExpectation] -> View
baseView pdf exps =
  View
    { vwPages = [],
      vwFonts = [],
      vwSwatchesUsed = Map.empty,
      vwBleed = 0,
      vwIntentProfile = Nothing,
      vwX4 = [],
      vwPdf = pdf,
      vwStyleSpan = mkSpan (FileId 0) 0 0,
      vwManifestSpan = mkSpan (FileId 1) 0 0,
      vwPaints = [],
      vwUnembeddedFonts = [],
      vwSpotColorants = [],
      vwPageImages = [],
      vwTransparencies = [],
      vwSpotRoles = Map.empty,
      vwFrames = [],
      vwFontExpectations = exps
    }

subsetRules :: Rules
subsetRules = noneRules {ruFontSubset = LevelError}

expFor :: [(Int, Text)] -> [FontExpectation]
expFor gs =
  [ FontExpectation
      { feFontName = "ABCDEF+TestFont",
        fePath = "fonts/test.ttf",
        feSourceSha256 = "00",
        feFaceIndex = 0,
        feAxes = [],
        feVertical = False,
        feIsComposite = False,
        feHasEvidence = True,
        feDefaultVertical = (880, -1000),
        feGlyphs = [ExpectedGlyph g g t 500 (-1000) (500, 880) 0 (mkSpan (FileId 0) 0 0) | (g, t) <- gs]
      }
  ]

tests :: TestTree
tests =
  testGroup
    "font subset, G09113 (root ADR 0676)"
    [ testCase "root_adr0676_i1_subset: valid TrueType PDF with matching ToUnicode passes" $ do
        let pdf = samplePdf (TrueTypeProgram validTrueType) [(1, "あ")] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]
            ds = fontSubset subsetRules (baseView pdf (expFor [(1, "あ")]))
        ds @?= [],
      testCase "root_adr0676_i1_subset: missing ToUnicode entry for used glyph is G09113" $ do
        let pdf = samplePdf (TrueTypeProgram validTrueType) [] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]
            ds = fontSubset subsetRules (baseView pdf [])
        map diagCode ds @?= [DiagnosticCode "G09113"]
        lookup "verification" (diagFacts (head' ds)) @?= Just (FactText "violation"),
      testCase "root_adr0676_i1_subset: ToUnicode mapped to different text than expected is G09113" $ do
        let pdf = samplePdf (TrueTypeProgram validTrueType) [(1, "い")] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]
            ds = fontSubset subsetRules (baseView pdf (expFor [(1, "あ")]))
        map diagCode ds @?= [DiagnosticCode "G09113"]
        lookup "expected" (diagFacts (head' ds)) @?= Just (FactText "あ")
        lookup "actual" (diagFacts (head' ds)) @?= Just (FactText "い"),
      testCase "root_adr0676_i1_subset: TrueType subset missing loca table is G09113" $ do
        let noLoca = sfnt [t | t@(tag, _, _) <- tablesOf (glyphs []), tag /= "loca"]
            pdf = samplePdf (TrueTypeProgram noLoca) [(1, "あ")] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]
            ds = fontSubset subsetRules (baseView pdf (expFor [(1, "あ")]))
        assertBool (show ds) (any (\d -> diagCode d == DiagnosticCode "G09113" && lookup "table" (diagFacts d) == Just (FactText "loca")) ds),
      testCase "root_adr0676_a2_cases: ActualText span exempts component glyphs from ToUnicode, and bare CFF needs no sfnt tables" $ do
        let pdfActual = samplePdf (TrueTypeProgram validTrueType) [] [ActualText "ffi" [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]]
        fontSubset subsetRules (baseView pdfActual []) @?= []
        let pdfCff = samplePdf (CffProgram minimalBareCff) [(1, "あ")] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]
        fontSubset subsetRules (baseView pdfCff (expFor [(1, "あ")])) @?= []
        let lig = "\x1F468\x200D\x1F469\x200D\x1F467"
            pdfLig = samplePdf (TrueTypeProgram validTrueType) [(1, lig)] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]
        fontSubset subsetRules (baseView pdfLig (expFor [(1, lig)])) @?= [],
      testCase "root_adr0676_i3_bytes: turning font-subset off yields no diagnostics, and multi-page usage aggregates pages ascending" $ do
        let pdf = buildSimplePdf (sampleFont (TrueTypeProgram validTrueType) []) [[GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]], [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(1, 0, 0)]]]
        fontSubset noneRules (baseView pdf []) @?= []
        let ds = fontSubset subsetRules (baseView pdf [])
        map diagCode ds @?= [DiagnosticCode "G09113"]
        lookup "pdf-pages" (diagFacts (head' ds)) @?= Just (FactInts [1, 2])
    ]
  where
    head' (x : _) = x
    head' [] = error "empty list"
