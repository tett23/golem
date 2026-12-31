-- | Subsetted font, CID->GID, CFF, and ToUnicode checks, G09113 (root ADR 0676).
module FontSubsetSpec (tests, buildSimplePdf) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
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
minimalBareCff = bareCff 2 (Just (BS.pack [0, 0, 1])) (BS.pack [0, 0, 0]) -- format 0 charset: glyph 1 -> CID 1; format 0 FDSelect: 2 glyphs -> FD 0

{- | CID-keyed bare CFF with @nGlyphs@ endchar glyphs and an FDArray of one FD.
The charset is placed last, so a short charset runs out of the bytes of the
CFF; 'Nothing' writes the predefined charset offset 0 into the Top DICT.
-}
bareCff :: Int -> Maybe ByteString -> ByteString -> ByteString
bareCff nGlyphs mCharset fdSelect =
  BS.concat
    [ BS.pack [1, 0, 4, 1], -- header: major=1, minor=0, hdrSize=4, offSize=1
      nameIndex,
      topDictIndex,
      stringIndex,
      globalSubrIndex,
      fdSelect,
      fdArray,
      charStrings,
      fromMaybe BS.empty mCharset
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
    fdSelectOff = baseOff
    fdArrayOff = fdSelectOff + BS.length fdSelect
    fdArray = mkIndex [BS.pack [18, 0, 0]] -- dummy FD dict
    csOff = fdArrayOff + BS.length fdArray
    charStrings = mkIndex (replicate nGlyphs (BS.pack [14])) -- endchar glyphs
    charsetOff = maybe 0 (const (csOff + BS.length charStrings)) mCharset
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

-- | Format 0 FDSelect that maps every glyph to FD 0.
fdSelectAll0 :: Int -> ByteString
fdSelectAll0 n = BS.pack (0 : replicate n 0)

-- | G09113 diagnostics for a PDF whose CFF font uses the given CIDs.
cffDiags :: ByteString -> [Int] -> [Diagnostic]
cffDiags cff cids =
  let pdf = samplePdf (CffProgram cff) [(c, "あ") | c <- cids] [GlyphRun (FontRef 0) (Sp (65536 * 10)) [(fromIntegral c, 0, 0) | c <- cids]]
   in fontSubset subsetRules (baseView pdf [])

-- | The @reason@ fact and the @cid@ fact of each diagnostic.
reasonsAndCids :: [Diagnostic] -> [(Text, Maybe Integer)]
reasonsAndCids ds =
  [ (r, cidOf d)
  | d <- ds,
    Just (FactText r) <- [lookup "reason" (diagFacts d)]
  ]
  where
    cidOf d = case lookup "cid" (diagFacts d) of
      Just (FactInt c) -> Just c
      _ -> Nothing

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
      vwFigureSwatches = Map.empty,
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
      vwPaintedPlates = Set.empty,
      vwSwatchPlates = Map.empty,
      vwPaintAreas = [],
      vwFrames = [],
      vwFontExpectations = exps,
      vwDiePdf = Nothing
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
        lookup "pdf-pages" (diagFacts (head' ds)) @?= Just (FactInts [1, 2]),
      testCase "root ADR 0767 I1, I4: a used CID that the charset maps to a GID below the CharStrings count passes" $ do
        cffDiags (bareCff 2 (Just (BS.pack [0, 0, 1])) (fdSelectAll0 2)) [] @?= []
        cffDiags (bareCff 2 (Just (BS.pack [0, 0, 1])) (fdSelectAll0 2)) [1] @?= []
        -- format 1: one range from CID 1000 with nLeft 0 covers glyph 1
        cffDiags (bareCff 2 (Just (BS.pack [1, 0x03, 0xE8, 0])) (fdSelectAll0 2)) [1000] @?= [],
      testCase "root ADR 0767 I2: each used CID that the charset lacks is one violation with its cid" $ do
        reasonsAndCids (cffDiags (bareCff 2 (Just (BS.pack [1, 0x03, 0xE8, 0])) (fdSelectAll0 2)) [999])
          @?= [(notInCharset, Just 999)]
        reasonsAndCids (cffDiags (bareCff 2 (Just (BS.pack [0, 0, 1])) (fdSelectAll0 2)) [2])
          @?= [(notInCharset, Just 2)],
      testCase "root ADR 0767 I3: FDSelect format 0 is read at the GID that the charset gives" $ do
        -- glyph 1 -> CID 2, glyph 2 -> CID 1; FDSelect: GID 0 -> FD 0, GID 1 -> FD 0, GID 2 -> FD 5
        let cff = bareCff 3 (Just (BS.pack [0, 0, 2, 0, 1])) (BS.pack [0, 0, 0, 5])
        cffDiags cff [2] @?= []
        reasonsAndCids (cffDiags cff [1]) @?= [("CFF の FDSelect が FDArray の範囲外を指しています", Just 1)],
      testCase "root ADR 0767 I5: a charset of any format that runs out before nGlyphs - 1 glyphs is one short-charset violation" $ do
        reasonsAndCids (cffDiags (bareCff 3 (Just (BS.pack [0, 0, 1])) (fdSelectAll0 3)) [])
          @?= [("CFF の format 0 charset が短すぎます", Nothing)]
        reasonsAndCids (cffDiags (bareCff 3 (Just (BS.pack [1])) (fdSelectAll0 3)) [])
          @?= [(shortCharset, Nothing)]
        -- format 2: one range from CID 1 with nLeft 1 covers glyphs 1 and 2
        cffDiags (bareCff 3 (Just (BS.pack [2, 0, 1, 0, 1])) (fdSelectAll0 3)) [2] @?= [],
      testCase "root ADR 0767 I6: without a usable charset a used CID is still taken as a GID" $ do
        cffDiags (bareCff 2 Nothing (fdSelectAll0 2)) [1] @?= []
        reasonsAndCids (cffDiags (bareCff 2 Nothing (fdSelectAll0 2)) [2])
          @?= [(outOfRange, Just 2)]
        reasonsAndCids (cffDiags (bareCff 3 (Just (BS.pack [1])) (fdSelectAll0 3)) [5])
          @?= [(shortCharset, Nothing), (outOfRange, Just 5)]
    ]
  where
    notInCharset = "使用 CID が CFF の charset にありません"
    shortCharset = "CFF の charset が短すぎます"
    outOfRange = "使用 CID に対応する CharStrings が範囲外です"
    head' (x : _) = x
    head' [] = error "empty list"
