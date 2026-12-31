module Main (main) where

import Codec.Compression.Zlib qualified as Z
import Control.Monad (forM_)
import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Char (toUpper)
import Data.List (find, nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import DrawingSpec qualified
import FoldMarksSpec qualified
import FormMatrixSpec qualified
import GlyphBufSpec (glyphBufTests)
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer (Mark (..))
import Golem.TestSupport.Bytes (hex)
import Golem.TestSupport.ExternalTool (needsTool)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import HexSpec qualified
import HorizontalScalingSpec qualified
import ImageSpec qualified
import ImportSpec qualified
import Numeric (readHex)
import PaintAreaSpec qualified
import PaintSpec qualified
import RegistrationReader (PtRect (..), checkRegistration, pdfRegistration)
import ReplaceSpec qualified
import SecuritySpec qualified
import SplitSpec qualified
import StructureReader (pdfStructureText)
import System.Directory (findExecutable)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)
import UuidSpec qualified
import VersionSpec qualified
import X4ConformanceSpec qualified
import X4ExpectationsSpec (x4ExpectationTests)
import X4FixturesSpec (x4FixtureTests)
import X4OutputSpec qualified
import X4ValidateSpec (x4ValidateTests)

main :: IO ()
main = do
  enterPackageDirectory
  tinyJpeg <- BS.readFile "test/fixtures/tiny.jpg"
  defaultMainReportingSkips (const (tests tinyJpeg))

-- | The operators of the marks, as the product writes them in a page stream (root ADR 0495 I3).
contentStream :: Map.Map FontRef Int -> Map.Map ImageRef Int -> [Mark] -> ByteString
contentStream fontNames imageNames = BL.toStrict . B.toLazyByteString . foldMap (markWithCarrier Written fontNames imageNames Map.empty Map.empty Map.empty)

page :: [Mark] -> Page
page m = Page a4 a4 a4 [Tagged (LeafId [0]) m] []

a4 :: Rect
a4 = Rect 0 0 (595 * 65536) (842 * 65536)

font :: Font
font = Font "ABCDEF+Dummy" (TrueTypeProgram "not really a font") False [(1, 500), (2, 1000)] [] (880, -1000) 880 (-120) 700 80 (0, -120, 1000, 880) 0 [(1, "A"), (2, "漢")] ("Adobe", "Identity", 0)

{- | A real 2×3 baseline JPEG (test/fixtures/tiny.jpg, written by macOS sips,
which main reads) with an APP2 ICC segment spliced in after SOI. qpdf
--check decodes it.
-}
jpeg :: ByteString -> ByteString
jpeg tinyJpeg = BS.take 2 tinyJpeg <> segment 0xE2 ("ICC_PROFILE\0" <> BS.pack [1, 1] <> "fake-icc") <> BS.drop 2 tinyJpeg
  where
    segment m body = BS.pack [0xFF, m, fromIntegral ((BS.length body + 2) `shiftR` 8), fromIntegral (BS.length body + 2)] <> body

-- | A 2×2 RGBA PNG with the Sub and Paeth filters.
png :: ByteString
png =
  BS.concat
    [ BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
      chunk "IHDR" (be32 2 <> be32 2 <> BS.pack [8, 6, 0, 0, 0]),
      chunk "IDAT" (BL.toStrict (Z.compress (BL.fromStrict raw))),
      chunk "IEND" ""
    ]
  where
    -- row 0: Sub filter; row 1: Paeth filter
    raw = BS.pack ([1, 10, 20, 30, 255, 5, 5, 5, 129] <> [4, 1, 1, 1, 0, 1, 1, 1, 0])
    be32 :: Int -> ByteString
    be32 n = BS.pack [fromIntegral (n `shiftR` s) | s <- [24, 16, 8, 0 :: Int]]
    chunk name d = be32 (BS.length d) <> name <> d <> be32 0

documentWith :: ByteString -> [Page] -> Document
documentWith tinyJpeg ps =
  Document
    { docPages = ps,
      docFonts = Map.fromList [(FontRef 7, font)],
      docImages = Map.fromList [(ImageRef 1, either error id (readImage (jpeg tinyJpeg)))],
      docForms = Map.empty,
      docTitle = "見本",
      docDate = (2026, 10, 11),
      docId = documentId "urn:uuid:11111111-2222-4333-8444-555555555555",
      docInstanceId = instanceId ["source", "manifest"],
      docProducer = testProducer,
      docPdfX = Nothing,
      docLang = "ja",
      docPdfUa = Nothing,
      docStructure = structElem SDocument [KidLeaf (LeafId [0])],
      docPageLabels = [],
      docOutline = [],
      docScreen = False
    }

-- | A fixed Producer, so that the goldens do not change with the version (ADR 0005).
testProducer :: Text
testProducer = "Golem 0.0.0-test"

sample :: ByteString -> Document
sample tinyJpeg =
  documentWith
    tinyJpeg
    [ page [SetColor (Swatch 0 80 100 0), GlyphRun (FontRef 7) (10 * 65536) [(1, 72 * 65536, 700 * 65536), (2, 77 * 65536, 700 * 65536)], Rule (Rect 0 0 65536 32768)],
      page [Image (ImageRef 1) (Rect 0 0 (100 * 65536) (50 * 65536)), ScaledGlyphRun (FontRef 7) (9 * 65536) 1015 [(1, 0, 0)]]
    ]

{- | The numbers (from 1) of the pages that the page box check of 'verify'
reports (ADR 0002): one empty page for each (MediaBox, TrimBox, BleedBox),
in a PDF/X-4 document (root ADR 0495 I3).
-}
boxProblems :: ByteString -> [(Rect, Rect, Rect)] -> [Int]
boxProblems tinyJpeg boxes =
  nub $
    [ n
    | p <- verify (documentObjects (documentWith tinyJpeg [Page media trim bleed [] [] | (media, trim, bleed) <- boxes]) {docPdfX = Just (PdfX "fake-japan-color-profile" "JC200103" [] [] Nothing)}),
      x4Rule p == "page-box-containment",
      Just n <- [x4Page p]
    ]

-- | Boxes whose numbers are read as points, so that the PDF numbers keep each edge of them apart.
inPoints :: (Rect, Rect, Rect) -> (Rect, Rect, Rect)
inPoints (media, trim, bleed) = (pt media, pt trim, pt bleed)
  where
    pt (Rect x y w h) = Rect (x * 65536) (y * 65536) (w * 65536) (h * 65536)

countOf :: ByteString -> ByteString -> Int
countOf needle hay = case BS.breakSubstring needle hay of
  (_, rest) | BS.null rest -> 0
  (_, rest) -> 1 + countOf needle (BS.drop (BS.length needle) rest)

-- | Every xref entry points at "n 0 obj".
xrefConsistent :: ByteString -> Bool
xrefConsistent pdf =
  let (_, afterXref) = BS.breakSubstring "\nxref\n" pdf
      ls = drop 4 (BC.lines afterXref) -- "", "xref", "0 N", the free entry
      entries = takeWhile (BC.isSuffixOf " n ") ls
      offsets = [read (BC.unpack (BS.take 10 l)) :: Int | l <- entries]
      startxref = case drop 1 (dropWhile (/= "startxref") (BC.lines pdf)) of
        (l : _) -> read (BC.unpack l) :: Int
        [] -> -1
   in and [BC.pack (show n <> " 0 obj") `BS.isPrefixOf` BS.drop o pdf | (n, o) <- zip [1 :: Int ..] offsets]
        && "xref" `BS.isPrefixOf` BS.drop startxref pdf
        && not (null entries)

-- | The text between two markers, after the first occurrence of the first.
between :: ByteString -> ByteString -> ByteString -> Maybe ByteString
between open close hay = case BS.breakSubstring open hay of
  (_, rest) | BS.null rest -> Nothing
  (_, rest) -> Just (fst (BS.breakSubstring close (BS.drop (BS.length open) rest)))

-- | The document information dictionary: the object the trailer's /Info points at.
infoDict :: ByteString -> ByteString
infoDict pdf =
  let ref = case BC.readInt (BS.drop 6 (snd (BS.breakSubstring "/Info " pdf))) of
        Just (n, _) -> n
        Nothing -> -1
   in fst (BS.breakSubstring "\nendobj" (snd (BS.breakSubstring (BC.pack ("\n" <> show ref <> " 0 obj\n")) pdf)))

-- | Decodes hex digits of UTF-16BE that start with the byte order mark.
utf16FromHex :: ByteString -> Text
utf16FromHex h =
  let pairs s = if null s then [] else take 2 s : pairs (drop 2 s)
      bytes = BS.pack [fromIntegral n | p <- pairs (BC.unpack h), (n, _) <- take 1 (readHex p :: [(Integer, String)])]
   in TE.decodeUtf16BE (BS.drop 2 bytes)

-- | 3mm, 10mm and 13mm in sp (ADR 0004).
mm3, mm10, mm13 :: Sp
mm3 = 557314
mm10 = 1857713
mm13 = 2415027

-- | A trimmed page size for the crop mark tests.
trimSize :: (Sp, Sp)
trimSize = (297 * 65536, 420 * 65536)

-- | Whether the interiors of two rectangles meet.
overlaps :: Rect -> Rect -> Bool
overlaps (Rect x y w h) (Rect x' y' w' h') = x < x' + w' && x' < x + w && y < y' + h' && y' < y + h

-- | Whether the first rectangle lies inside the second.
within :: Rect -> Rect -> Bool
within (Rect x y w h) (Rect ox oy ow oh) = x >= ox && y >= oy && x + w <= ox + ow && y + h <= oy + oh

boxesOf :: Sheet -> (Rect, Rect, Rect)
boxesOf s = (shMedia s, shTrim s, shBleed s)

-- | The ColorSpace resource of the registration colour (ADR 0007).
registrationResource :: ByteString
registrationResource = "/ColorSpace << /Reg [/Separation /All /DeviceCMYK << /C0 [0 0 0 0] /C1 [1 1 1 1] /Domain [0 1] /FunctionType 2 /N 1 >>] >>"

-- | A sound document skeleton and single-rule mutations (golem-pdf ADR 0016).
verifyTests :: [TestTree]
verifyTests =
  [ testCase "golem-pdf ADR 0016 I1: zero and two PDF/X intents fail, and an indirect intent works" $ do
      icc <- testProfile
      let doc = ordinary icc
          intent = outputIntentDict (ORef 5)
      verify doc @?= []
      matching "output-intents" (doc {pdfObjects = ODict (replace "OutputIntents" (OArr []) catalog) : drop 1 (pdfObjects doc)}) @?= [(False, Just 1, Nothing)]
      matching "output-intents" (doc {pdfObjects = ODict (replace "OutputIntents" (OArr [intent, intent]) catalog) : drop 1 (pdfObjects doc)}) @?= [(False, Just 1, Nothing)]
      verify (modify 1 (update "OutputIntents" (OArr [ORef 8])) (append [intent] doc)) @?= [],
    testCase "golem-pdf ADR 0016 I1: an indirect XMP and Trapped agree with the Info dictionary" $ do
      icc <- testProfile
      let doc = ordinary icc
          settings x = modify 7 (update "Trapped" x) doc
      verify doc @?= []
      verify (settings (OName "False")) @?= []
      verify (modify 7 (update "Trapped" (ORef 8)) (append [OName "False"] doc)) @?= []
      matching "info-xmp-match" (settings (OName "True")) @?= [(False, Just 6, Nothing)],
    testCase "golem-pdf ADR 0016 I1: the XMP reader retains decoded text, namespaces and packet instructions" $ do
      icc <- testProfile
      let uid = BS.replicate 16 1
          packet = xmpPacket (Just (PdfX icc "Custom print" [] [] Nothing)) Nothing "Test & print" "Golem" (2026, 1, 2) uid uid
          replacePacket bytes = modify 6 (const (OStream [("Type", OName "Metadata")] bytes)) (modify 7 (update "Title" (OStr "Test & print")) (ordinary icc))
          alternatePrefix = replaceBytes "pdfxid:" "id:" (replaceBytes "xmlns:pdfxid=" "xmlns:id=" packet)
          headerWithBytes = replaceBytes " id=" " bytes='1024' id=" packet
          footerWithBytes = replaceBytes "end=\"w\"" "end='w' bytes='1024'" packet
          declaration = "<?xml version='1.0' encoding='UTF-16'?>"
          badXml = replaceBytes "</rdf:RDF>" "</rdf:Broken>" packet
          unboundPrefix = replaceBytes "pdfxid:GTS_PDFXVersion" "unknown:GTS_PDFXVersion" packet
      verify (replacePacket packet) @?= []
      verify (replacePacket ("\xef\xbb\xbf" <> packet)) @?= []
      verify (replacePacket ("\xfe\xff" <> TE.encodeUtf16BE (TE.decodeUtf8 packet))) @?= []
      verify (replacePacket ("\xff\xfe" <> TE.encodeUtf16LE (TE.decodeUtf8 packet))) @?= []
      verify (replacePacket ("\x00\x00\xfe\xff" <> TE.encodeUtf32BE (TE.decodeUtf8 packet))) @?= []
      verify (replacePacket ("\xff\xfe\x00\x00" <> TE.encodeUtf32LE (TE.decodeUtf8 packet))) @?= []
      verify (replacePacket ("\xff\xfe" <> TE.encodeUtf16LE (TE.decodeUtf8 (declaration <> packet)))) @?= []
      matching "xmp-xml" (replacePacket (declaration <> packet)) @?= [(False, Just 6, Nothing)]
      matching "xmp-prefix" (replacePacket alternatePrefix) @?= [(False, Just 6, Nothing)]
      matching "xmp-version" (replacePacket alternatePrefix) @?= []
      matching "xmp-packet-header" (replacePacket headerWithBytes) @?= [(False, Just 6, Nothing)]
      verify (replacePacket footerWithBytes) @?= []
      matching "xmp-xml" (replacePacket badXml) @?= [(False, Just 6, Nothing)]
      matching "xmp-xml" (replacePacket unboundPrefix) @?= [(False, Just 6, Nothing)],
    testCase "golem-pdf ADR 0016 I1: ArtBox alone works; adding TrimBox fails the exclusive choice" $ do
      icc <- testProfile
      let doc = modify 3 (update "ArtBox" (ORef 8)) (append [box] (ordinary icc))
      matching "page-trim-art-box" doc @?= [(False, Just 3, Just 1)]
      verify (modify 3 (edit (filter ((/= "TrimBox") . fst))) doc) @?= [],
    testCase "golem-pdf ADR 0016 I2: a touching Link rectangle is allowed, even while its action fails" $ do
      icc <- testProfile
      let orig = modify 3 (update "Annots" (OArr [ORef 8])) (ordinary icc)
          link x action = ODict ([("Type", OName "Annot"), ("Subtype", OName "Link"), ("Rect", OArr (map OInt [x, 40, 102, 50]))] <> action)
          uri = [("A", ODict [("S", OName "URI"), ("URI", OStr "https://example.com/")])]
          pair x a = [(x4Rule p, x4Object p, x4Page p) | p <- verify (append [link x a] orig)]
      pair 100 [] @?= []
      pair 99 [] @?= [("annotation-rect", Just 8, Just 1)]
      pair 100 uri @?= [("action", Just 8, Just 1)]
      pair 99 uri @?= [("annotation-rect", Just 8, Just 1), ("action", Just 8, Just 1)],
    testCase "golem-pdf ADR 0016 I2: an outline Dest is allowed and an action dictionary fails" $ do
      icc <- testProfile
      let doc = modify 1 (update "Outlines" (ORef 8)) (ordinary icc)
          outline key value = append [ODict [("First", ORef 9)], ODict [(key, value)]] doc
      verify (outline "Dest" (OArr [ORef 3, OName "Fit"])) @?= []
      matching "action" (outline "A" (ODict [("S", OName "GoTo"), ("D", OArr [ORef 3, OName "Fit"])])) @?= [(False, Just 9, Nothing)],
    testCase "golem-pdf ADR 0016 I2: only the resources exclusive to a non-print appearance are exempt" $ do
      icc <- testProfile
      let annotation = ODict [("Subtype", OName "Link"), ("Rect", OArr (map OInt [100, 40, 102, 50])), ("AP", ODict [("N", ORef 9)])]
          appearance = OStream [("Subtype", OName "Form"), ("Filter", OName "LZWDecode")] "invalid"
          pageWithAppearance = modify 3 (update "Annots" (OArr [ORef 8]))
          exclusivelyNonPrint = append [annotation, appearance] (pageWithAppearance (ordinary icc))
          alsoPrinted =
            modify
              3
              (update "Resources" (ODict [("XObject", ODict [("Fm", ORef 9)])]))
              (modify 4 (const (OStream [] "/Fm Do")) exclusivelyNonPrint)
      verify exclusivelyNonPrint @?= []
      assertBool "the shared stream's forbidden filter still matters" (not (null (matching "stream-filter" alsoPrinted))),
    testCase "golem-pdf ADR 0016 I3: unknown operators are reported in a page and its nested Form" $ do
      icc <- testProfile
      let doc = article icc "BX OuterPrivate EX /Form Do\n"
          resources = ODict [("XObject", ODict [("Form", ORef 8)])]
          form = OStream [("Subtype", OName "Form")] "% comment-with-fake-operator\nBX InnerPrivate EX BT (LiteralPrivate) Tj ET"
          attached = append [form] (modify 3 (update "Resources" resources) doc)
      matching "undefined-operator" attached @?= [(False, Just 4, Just 1), (False, Just 8, Just 1)],
    testCase "golem-pdf ADR 0016 I4, A1: shared and duplicated CMYK ICC profiles fail, a different profile passes" $ do
      icc <- testProfile
      let duplicate = OStream [("N", OInt 4)] icc
          different = OStream [("N", OInt 4)] (BS.take 84 icc <> BS.replicate 16 2 <> BS.drop 100 icc)
          result profile = append [duplicate, different] (iccDrawing icc profile)
          exposed = map (\p -> (x4Clause p, x4Rule p, x4Object p, x4Page p)) . verify
      exposed (result 5) @?= [("6.4.3.3", "same-cmyk-profile", Just 5, Just 1)]
      exposed (result 8) @?= [("6.4.3.3", "same-cmyk-profile", Just 8, Just 1)]
      verify (result 9) @?= [],
    testCase "golem-pdf ADR 0016 I5: a missing reference, a cycle and an unknown filter remain uninspected" $ do
      icc <- testProfile
      let doc = ordinary icc
          forContent value = modify 3 (update "Contents" value) doc
      matching "content-stream" (forContent (ORef 42)) @?= [(True, Just 42, Just 1)]
      matching "content-stream" (modify 4 (const (ORef 4)) doc) @?= [(True, Just 4, Just 1)]
      matching "content-stream" (modify 4 (const (OStream [("Filter", OName "UnknownFilter")] "stuff")) doc) @?= [(True, Just 4, Just 1)],
    testCase "golem-pdf ADR 0016 I6: page-tree order then object number order is stable" $ do
      icc <- testProfile
      let prepared = modify 2 (update "Kids" (OArr [ORef 8, ORef 3])) (article icc "FirstPrivate")
          extraPage = ODict [("Type", OName "Page"), ("MediaBox", box), ("ArtBox", box), ("Contents", ORef 9)]
          extraContent = OStream [] "SecondPrivate"
      matching "undefined-operator" (append [extraPage, extraContent] prepared) @?= [(False, Just 9, Just 1), (False, Just 4, Just 2)],
    testCase "golem-pdf ADR 0016 A1: unregistered condition needs Info, of the PDF text-string type" $ do
      icc <- testProfile
      let doc = ordinary icc
          alter f = modify 1 (update "OutputIntents" (OArr [edit f (outputIntentDict (ORef 5))])) doc
      matching "output-condition-info" (alter (filter ((/= "Info") . fst))) @?= [(False, Just 1, Nothing)]
      verify doc @?= [],
    testCase "golem-pdf ADR 0016 A1: malformed ICC and PDF text-string encoding are detected independently" $ do
      icc <- testProfile
      let doc = ordinary icc
          corrupt = modify 5 (const (OStream [("N", OInt 4)] "not an ICC profile\n")) doc
          raw = OHex "\xe7\x9c\x9f"
          encoded = OHex "\xfe\xff\x77\x1f"
          identifier value = modify 1 (update "OutputIntents" (OArr [update "OutputConditionIdentifier" value (outputIntentDict (ORef 5))])) doc
      matching "output-profile-icc" corrupt @?= [(False, Just 5, Nothing)]
      matching "output-condition-identifier" (identifier raw) @?= [(False, Just 1, Nothing)]
      verify (identifier encoded) @?= [],
    testCase "golem-pdf ADR 0016 A1: ICC 4.2 is supported but 4.3 and 4.4 are outside the referenced editions" $ do
      icc <- testProfile
      let profile minor = BS.take 8 icc <> BS.pack [4, minor, 0, 0] <> BS.drop 12 icc
          revise minor = modify 5 (const (OStream [("N", OInt 4)] (profile minor))) (ordinary icc)
      verify (revise 0x20) @?= []
      matching "output-profile-icc" (revise 0x30) @?= [(False, Just 5, Nothing)]
      matching "output-profile-icc" (revise 0x40) @?= [(False, Just 5, Nothing)],
    testCase "golem-pdf ADR 0016 A1: TR2 Identity and private Form operator fail while Default and BX/EX pass" $ do
      icc <- testProfile
      let resources = ODict [("XObject", ODict [("Fm", ORef 8)])]
          gs = ODict [("ExtGState", ODict [("GS", ORef 9)])]
          demo op transfer =
            append
              [OStream [("Subtype", OName "Form"), ("Resources", gs)] ("/GS gs BX " <> op <> " EX"), ODict [("TR2", OName transfer)]]
              (modify 3 (update "Resources" resources) (article icc "/Fm Do"))
      matching "graphics-transfer" (demo "" "Identity") @?= [(False, Just 9, Just 1)]
      matching "undefined-operator" (demo "PrivateOp" "Default") @?= [(False, Just 8, Just 1)]
      verify (demo "" "Default") @?= [],
    testCase "golem-pdf ADR 0016 A1: CID zero is .notdef and mode 3 alone permits an unembedded font" $ do
      icc <- testProfile
      let glyphs cs embedded =
            append
              [type0, cidFont embedded, OStream [] "embedded-program"]
              (modify 3 (update "Resources" fontResources) (article icc cs))
          type0 = ODict [("Type", OName "Font"), ("Subtype", OName "Type0"), ("Encoding", OName "Identity-H"), ("BaseFont", OName "Test"), ("DescendantFonts", OArr [ORef 9])]
          cidFont embedded = ODict [("Type", OName "Font"), ("Subtype", OName "CIDFontType2"), ("CIDToGIDMap", OName "Identity"), ("FontDescriptor", ODict [("FontFile2", ORef 10) | embedded])]
          fontResources = ODict [("Font", ODict [("F1", ORef 8)])]
      matching "glyph-notdef" (glyphs "BT /F1 10 Tf <0000> Tj ET" True) @?= [(False, Just 8, Just 1)]
      verify (glyphs "BT /F1 10 Tf <0001> Tj ET" True) @?= []
      verify (glyphs "BT /F1 10 Tf 3 Tr <0001> Tj ET" False) @?= []
      matching "font-not-embedded" (glyphs "BT /F1 10 Tf 3 Tr <0001> Tj 0 Tr <0001> Tj ET" False) @?= [(False, Just 8, Just 1)],
    testCase "golem-pdf ADR 0016 I5: unresolved font fields and short CID maps remain uninspected" $ do
      icc <- testProfile
      let doc =
            append
              [ ODict [("Type", OName "Font"), ("Subtype", OName "Type0"), ("Encoding", OName "Identity-H"), ("DescendantFonts", OArr [ORef 9])],
                ODict [("Type", OName "Font"), ("Subtype", OName "CIDFontType2"), ("FontDescriptor", ORef 10)],
                ODict [("FontFile2", ORef 11)],
                OStream [] "embedded-program"
              ]
              (modify 3 (update "Resources" (ODict [("Font", ODict [("F1", ORef 8)])])) (article icc "BT /F1 10 Tf <0001> Tj ET"))
          missing key n = modify n (update key (ORef 42)) doc
          unavailableFont mutated = do
            matching "font-embedding-input" mutated @?= [(True, Just 8, Just 1)]
            matching "font-not-embedded" mutated @?= []
      verify doc @?= []
      mapM_ unavailableFont [missing "DescendantFonts" 8, missing "FontDescriptor" 9, missing "FontFile2" 10]
      matching "glyph-resolution" (missing "CIDToGIDMap" 9) @?= [(True, Just 8, Just 1)]
      let short = modify 9 (update "CIDToGIDMap" (ORef 12)) (append [OStream [] "\0\0"] doc)
      matching "glyph-resolution" short @?= [(True, Just 8, Just 1)]
      matching "glyph-notdef" short @?= []
  ]
  where
    testProfile = BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
    matching rule doc = [(x4Unchecked p, x4Object p, x4Page p) | p <- verify doc, x4Rule p == rule]
    ordinary icc = article icc ""
    article icc content =
      let uid = BS.replicate 16 1
          xmp = xmpPacket (Just (PdfX icc "Custom print" [] [] Nothing)) Nothing "Test" "Golem" (2026, 1, 2) uid uid
       in PdfObjects
            "1.6"
            [ ODict catalog,
              ODict [("Type", OName "Pages"), ("Kids", OArr [ORef 3])],
              ODict [("Type", OName "Page"), ("MediaBox", box), ("TrimBox", box), ("BleedBox", box), ("Contents", ORef 4)],
              OStream [] content,
              OStream [("N", OInt 4)] icc,
              OStream [("Type", OName "Metadata"), ("Subtype", OName "XML")] xmp,
              ODict []
            ]
            (ODict [("Root", ORef 1), ("Info", ORef 7), ("ID", OArr [OHex uid, OHex uid])])
    iccDrawing icc profile =
      modify
        3
        (update "Resources" (ODict [("ColorSpace", ODict [("P", OArr [OName "ICCBased", ORef profile])])]))
        (article icc "/P cs 0 0 0 1 scn 0 0 10 10 re f")
    outputIntentDict profile =
      ODict [("S", OName "GTS_PDFX"), ("OutputConditionIdentifier", OStr "Custom print"), ("Info", OStr "Custom print"), ("DestOutputProfile", profile)]
    catalog = [("Type", OName "Catalog"), ("Pages", ORef 2), ("Metadata", ORef 6), ("OutputIntents", OArr [outputIntentDict (ORef 5)])]
    box = OArr (map OInt [0, 0, 100, 100])
    modify n f doc = doc {pdfObjects = zipWith (\i obj -> if i == n then f obj else obj) [1 :: Int ..] (pdfObjects doc)}
    append extra doc = doc {pdfObjects = pdfObjects doc <> extra}
    replaceBytes needle replacement rest =
      let (before, suffix) = BS.breakSubstring needle rest
       in if BS.null suffix then before else before <> replacement <> replaceBytes needle replacement (BS.drop (BS.length needle) suffix)
    update key value = edit (replace key value)
    replace key value fields = (key, value) : filter ((/= key) . fst) fields
    edit f (ODict entries) = ODict (f entries)
    edit _ obj = obj

{- | The PDF for the screen (root ADR 0431): version 1.7, the trimmed page
alone, and the swatches in the sRGB of golem-html's cmykToRgb.
-}
screenTests :: ByteString -> [TestTree]
screenTests tinyJpeg =
  [ testCase "root ADR 0431 I1: the PDF for the screen is version 1.7, the PDF for print 1.6" $ do
      assertBool "1.7" ("%PDF-1.7" `BS.isPrefixOf` writePdfWithImageDigests Map.empty (screen [ruleIn (Swatch 0 0 0 100)]))
      assertBool "1.6" ("%PDF-1.6" `BS.isPrefixOf` writePdfWithImageDigests Map.empty (printed [ruleIn (Swatch 0 0 0 100)])),
    testCase "root ADR 0431 I2: the pages of the PDF for the screen have a MediaBox and neither a TrimBox nor a BleedBox" $ do
      let pdf = writePdfWithImageDigests Map.empty (screen [ruleIn (Swatch 0 0 0 100)])
      assertBool "MediaBox" ("/MediaBox [0 0 595 842]" `BS.isInfixOf` pdf)
      assertBool "no TrimBox" (not ("/TrimBox" `BS.isInfixOf` pdf))
      assertBool "no BleedBox" (not ("/BleedBox" `BS.isInfixOf` pdf))
      assertBool "the PDF for print keeps them" (all (`BS.isInfixOf` writePdfWithImageDigests Map.empty (printed [ruleIn (Swatch 0 0 0 100)])) ["/TrimBox", "/BleedBox"]),
    testCase "root ADR 0431 I4: a swatch of the PDF for the screen is the sRGB of cmykToRgb, in the digits of the numbers of the PDF" $
      forM_ [(0, 0, 0, 0), (100, 100, 100, 100), (0, 100, 100, 0), (15, 30, 45, 60), (1, 2, 3, 99)] $ \cmyk@(c, m, y, k) -> do
        let content = contentOf (screen [ruleIn (Swatch c m y k)])
            (r, g, b) = cmykToRgb cmyk
            vs = BS.concat [TE.encodeUtf8 (showRationalDigits 4 (toInteger v % 255)) <> " " | v <- [r, g, b]]
        assertBool (show (cmyk, content)) (("/GolemSRGB cs " <> vs <> "sc /GolemSRGB CS " <> vs <> "SC") `BS.isInfixOf` content)
        assertBool "no CMYK" (not (" k " `BS.isInfixOf` content)),
    testCase "root ADR 0431 I4: the both ends of cmykToRgb" $ do
      cmykToRgb (0, 0, 0, 0) @?= (255, 255, 255)
      cmykToRgb (100, 100, 100, 100) @?= (0, 0, 0),
    testCase "root ADR 0431 I4: GolemSRGB of the pages is the ICCBased space of the document's sRGB profile" $ do
      let pdf = writePdfWithImageDigests Map.empty (screen [ruleIn (Swatch 0 100 0 0)])
      assertBool "the colour space" ("/ColorSpace << /GolemSRGB [/ICCBased " `BS.isInfixOf` pdf)
      assertBool "the profile" ("/N 3" `BS.isInfixOf` pdf)
  ]
  where
    ruleIn sw = [SetColor sw, Rule (Rect 0 0 65536 65536)]
    printed ms = documentWith tinyJpeg [page (concat ms)]
    screen ms = (printed ms) {docScreen = True}
    contentOf doc =
      let PdfObjects _ objs _ = documentObjects doc
       in case drop 3 objs of
            OStream _ body : _ -> BL.toStrict (Z.decompress (BL.fromStrict body))
            _ -> ""

marksTests :: ByteString -> [TestTree]
marksTests tinyJpeg =
  let (w, h) = trimSize
      b = mm3
   in [ testCase "no marks and no bleed: the three boxes are the trimmed page" $ do
          let s = sheet Nothing 0 (w, h)
          boxesOf s @?= (Rect 0 0 w h, Rect 0 0 w h, Rect 0 0 w h)
          shOrigin s @?= 0,
        testCase "bleed without marks: the MediaBox is the BleedBox" $ do
          let s = sheet Nothing b (w, h)
          boxesOf s @?= (Rect 0 0 (w + 2 * b) (h + 2 * b), Rect b b w h, Rect 0 0 (w + 2 * b) (h + 2 * b))
          shOrigin s @?= b,
        testCase "Japanese marks with 3mm of bleed" $ do
          let s = sheet (Just Japanese) b (w, h)
              m = b + mm13
          shOrigin s @?= m
          boxesOf s @?= (Rect 0 0 (w + 2 * m) (h + 2 * m), Rect m m w h, Rect (m - b) (m - b) (w + 2 * b) (h + 2 * b)),
        testCase "Western marks without bleed start 3mm out" $
          shOrigin (sheet (Just Western) 0 (w, h)) @?= mm3 + mm13,
        testCase "every sheet passes the page box checks (ADR 0004, root ADR 0495 I3)" $
          boxProblems tinyJpeg [boxesOf (sheet ms bl (w, h)) | ms <- [Nothing, Just Japanese, Just Western], bl <- [0, b]] @?= [],
        testCase "24 Japanese and 16 Western lines, outside the BleedBox and inside the MediaBox" $ do
          length (markRules Japanese b (w, h)) @?= 24
          length (markRules Western b (w, h)) @?= 16
          length (markRules Western 0 (w, h)) @?= 16
          forM_ [(Japanese, b), (Western, b), (Western, 0)] $ \(st, bl) -> do
            let s = sheet (Just st) bl (w, h)
                m = shOrigin s
                Rect bx by bw bh = shBleed s
                Rect mx my mw mh = shMedia s
                bleedT = Rect (bx - m) (by - m) bw bh
                mediaT = Rect (mx - m) (my - m) mw mh
            forM_ (markRules st bl (w, h)) $ \r -> do
              assertBool ("in the bleed: " <> show (st, bl, r)) (not (overlaps r bleedT))
              assertBool ("outside the media: " <> show (st, bl, r)) (within r mediaT),
        testCase "the four Japanese lines of the lower left corner" $ do
          let o = b
              l = mm10
          take 4 (markRules Japanese b (w, h))
            @?= [ Rect (-(o + l)) (-8192) l 16384,
                  Rect (-(o + l)) (-b - 8192) l 16384,
                  Rect (-8192) (-(o + l)) 16384 l,
                  Rect (-b - 8192) (-(o + l)) 16384 l
                ],
        testCase "root ADR 0492 I4: clipped marks are inside q, the rectangle, W n, and Q" $
          contentStream Map.empty Map.empty [Clipped (Rect (-(3 * 65536)) (-(3 * 65536)) (20 * 65536) (30 * 65536)) [Rule (Rect 0 0 65536 65536)]]
            @?= "q -3 -3 20 30 re W n\n0 0 1 1 re f\nQ\n",
        testCase "root ADR 0527 I6: marks clipped to a path are inside q, the path, W n, and Q" $
          contentStream Map.empty Map.empty [ClippedPath (Path [SubPath (0, 0) [LineTo (655360, 0), LineTo (655360, 655360)] True]) [Rule (Rect 0 0 65536 65536)]]
            @?= "q\n0 0 m\n10 0 l\n10 10 l\nh W n\n0 0 1 1 re f\nQ\n",
        testCase "a filled disc is four cubic curves, the control points 0.5523 of the radius away (golem-driver ADR 0028)" $
          contentStream Map.empty Map.empty [Disc (10 * 65536) (10 * 65536) (2 * 65536)]
            @?= "12 10 m\n12 11.1046 11.1046 12 10 12 c\n8.8954 12 8 11.1046 8 10 c\n8 8.8954 8.8954 8 10 8 c\n11.1046 8 12 8.8954 12 10 c\nf\n",
        testCase "a filled closed curve is m, the curves, h and f (golem-driver ADR 0028)" $
          contentStream Map.empty Map.empty [FilledPath NonZero (Path [SubPath (0, 0) [CurveTo (65536, 65536) (131072, 65536) (196608, 0), CurveTo (131072, -65536) (65536, -65536) (0, 0)] True])]
            @?= "0 0 m\n1 1 2 1 3 0 c\n2 -1 1 -1 0 0 c\nh f\n",
        testCase "a stroked path sets its width, its dash and round caps; closed, it ends with h S (docs/adr/0271)" $ do
          contentStream Map.empty Map.empty [StrokedPath (LineStroke (solidStroke 32768) [] 0) (Path [SubPath (0, 0) [LineTo (65536, 0)] False])]
            @?= "0.5 w\n0 0 m\n1 0 l\nS\n"
          contentStream Map.empty Map.empty [StrokedPath (LineStroke (solidStroke 65536) [196608, 131072] 0) (Path [SubPath (0, 0) [LineTo (65536, 0), LineTo (65536, 65536)] True])]
            @?= "1 w [3 2] 0 d\n0 0 m\n1 0 l\n1 1 l\nh S\n"
          contentStream Map.empty Map.empty [StrokedPath (LineStroke (Stroke 65536 RoundCap MiterJoin) [0, 196608] 0) (Path [SubPath (0, 0) [LineTo (65536, 0)] False])]
            @?= "1 w 1 J [0 3] 0 d\n0 0 m\n1 0 l\nS\n",
        testCase "root ADR 0525: the dash array of a stroked path is written with its phase" $
          contentStream Map.empty Map.empty [StrokedPath (LineStroke (Stroke 65536 RoundCap RoundJoin) [0, 196608] 98304) (Path [SubPath (0, 0) [LineTo (65536, 0)] False])]
            @?= "1 w 1 J 1 j [0 3] 1.5 d\n0 0 m\n1 0 l\nS\n",
        testCase "root ADR 0437: a path of two subpaths is filled by even-odd with f*, each closed by h" $
          contentStream Map.empty Map.empty [FilledPath EvenOdd (Path [SubPath (0, 0) [LineTo (65536, 0), LineTo (0, 65536)] True, SubPath (0, 0) [LineTo (65536, 65536)] False])]
            @?= "0 0 m\n1 0 l\n0 1 l\nh\n0 0 m\n1 1 l\nf*\n",
        testCase "root ADR 0437: square ends and round and bevelled corners are J and j; an empty path draws nothing" $ do
          contentStream Map.empty Map.empty [StrokedPath (LineStroke (Stroke 65536 SquareCap RoundJoin) [] 0) (Path [SubPath (0, 0) [LineTo (65536, 0)] False])]
            @?= "1 w 2 J 1 j\n0 0 m\n1 0 l\nS\n"
          contentStream Map.empty Map.empty [StrokedPath (LineStroke (Stroke 65536 ButtCap BevelJoin) [] 0) (Path [SubPath (0, 0) [LineTo (65536, 0)] False])]
            @?= "1 w 2 j\n0 0 m\n1 0 l\nS\n"
          contentStream Map.empty Map.empty [FilledPath NonZero (Path []), StrokedPath (LineStroke (solidStroke 65536) [] 0) (Path [])]
            @?= "",
        -- golem-driver ADR 0030
        testCase "ActualText wraps its marks in /Span with the replacement text, BDC to EMC" $ do
          let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [ActualText "ffi" [GlyphRun (FontRef 7) (10 * 65536) [(3, 0, 0)]]]
          cs @?= "/Span << /ActualText (ffi) >> BDC\nBT /F1 10 Tf\n1 0 0 1 0 0 Tm <0003> Tj\nET\nEMC\n",
        testCase "ActualText of a text that is not ASCII is UTF-16BE with the BOM" $ do
          let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [ActualText "\233" [GlyphRun (FontRef 7) (10 * 65536) [(3, 0, 0)]]]
          -- hexadecimal digits are case-insensitive in PDF; the writer writes them in lower case
          assertBool (show cs) ("/SPAN << /ACTUALTEXT <FEFF00E9> >> BDC\n" `BS.isPrefixOf` BC.map toUpper cs),
        testCase "root ADR 0828 I2: a PDFKit carrier has empty ActualText and a text glyph" $ do
          let rect = Rect (50 * 65536) (150 * 65536) (100 * 65536) (12 * 65536)
              carrier = Map.fromList [("Alpha Beta", (1, 1))]
              cs = BL.toStrict (B.toLazyByteString (markWithCarrier Written Map.empty Map.empty Map.empty Map.empty carrier (PdfKitCarrier OutlineHorizontal rect "Alpha Beta")))
          assertBool (show cs) ("/Span << /ActualText () >> BDC\n" `BS.isInfixOf` cs)
          assertBool (show cs) ("/Outline1 12 Tf" `BS.isInfixOf` cs)
          assertBool (show cs) (" 3 Tr\n" `BS.isInfixOf` cs),
        testCase "root ADR 0828 I4: a formula restores 3 Tr before painting its glyphs" $ do
          let rect = Rect 0 0 (100 * 65536) (12 * 65536)
              carrier = Map.fromList [("x", (1, 1))]
              visible = GlyphRun (FontRef 7) (10 * 65536) [(3, 0, 0)]
              cs = BL.toStrict (B.toLazyByteString (markWithCarrier Written (Map.singleton (FontRef 7) 1) Map.empty Map.empty Map.empty carrier (PdfKitFormula OutlineHorizontal rect "x" [visible])))
          assertBool (show cs) (" 3 Tr\n" `BS.isInfixOf` cs)
          assertBool (show cs) ("ET\nQ\nBT /F1 10 Tf" `BS.isInfixOf` cs),
        testCase "root ADR 0828 I4: a short existing OutlineCluster keeps its stream" $ do
          let rect = Rect 0 0 (6 * 65536) (12 * 65536)
              visible = Rule (Rect 0 0 65536 65536)
              cs = BL.toStrict (B.toLazyByteString (markWithCarrier Written Map.empty Map.empty Map.empty Map.empty (Map.singleton "x" (1, 1)) (OutlineCluster OutlineHorizontal rect "x" [visible])))
          cs @?= "q\n/Span << /ActualText (x) >> BDC\nBT /Outline1 12 Tf 100 Tz 3 Tr\n1 0 0 1 0 0 Tm <0001> Tj\nET\n0 0 1 1 re f\nEMC\nQ\n",
        testCase "root ADR 0828 I2: long carrier text uses short ToUnicode entries" $ do
          let rect = Rect 0 0 (100 * 65536) (12 * 65536)
              labelText = T.replicate 100 "あ" <> "🧪" <> T.replicate 100 "い"
              doc = documentWith tinyJpeg [page [PdfKitCarrier OutlineHorizontal rect labelText]]
              PdfObjects _ objects _ = documentObjects doc
              cmaps = [plain | OStream _ body <- objects, BS.take 1 body == "\x78", let plain = BL.toStrict (Z.decompress (BL.fromStrict body)), "begincmap" `BS.isInfixOf` plain]
              destinations = [value | cmap <- cmaps, line <- BC.lines cmap, [_, value] <- [BC.words line], "<" `BS.isPrefixOf` value]
          length cmaps @?= 1
          assertBool (show (map BS.length destinations)) (length destinations > 1 && all ((<= 242) . BS.length) destinations),
        testCase "a page with ActualText passes the PDF/X-4 checks, its font a resource" $ do
          let doc = (documentWith tinyJpeg [page [ActualText "ffi" [GlyphRun (FontRef 7) (10 * 65536) [(1, 0, 0)]]]]) {docPdfX = Just (PdfX "fake-japan-color-profile" "JC200103" [] [] Nothing)}
          filter ((== "6.5.1") . x4Clause) (verify (documentObjects doc)) @?= []
          assertBool "the font is a resource" ("/Font <<" `BS.isInfixOf` writePdfWithImageDigests Map.empty doc),
        testCase "a translated mark moves the origin inside q and Q" $
          contentStream Map.empty Map.empty [Translated 65536 131072 [Rule (Rect 0 0 65536 65536)]] @?= "q 1 0 0 1 1 2 cm\n0 0 1 1 re f\nQ\n",
        testCase "a turned mark turns its frame into the rectangle inside q and Q (golem-driver ADR 0034)" $ do
          let r = Rect 65536 131072 (30 * 65536) (40 * 65536 + 32768)
              inner = [Rule (Rect 0 0 65536 65536)]
          contentStream Map.empty Map.empty [Turned TurnedRight r inner] @?= "q 0 -1 1 0 1 42.5 cm\n0 0 1 1 re f\nQ\n"
          contentStream Map.empty Map.empty [Turned TurnedLeft r inner] @?= "q 0 1 -1 0 31 2 cm\n0 0 1 1 re f\nQ\n",
        testCase "images and fonts inside turned marks are page resources" $ do
          let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [Turned TurnedRight (Rect 0 0 65536 65536) [Image (ImageRef 1) (Rect 0 0 65536 65536), GlyphRun (FontRef 7) 65536 [(1, 0, 0)]]]])
          assertBool "XObject" ("/XObject << /Im1 " `BS.isInfixOf` pdf)
          assertBool "Font" ("/Font << /F1 " `BS.isInfixOf` pdf),
        testCase "images and fonts inside translated marks are page resources" $ do
          let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [Translated 65536 65536 [Saved [Image (ImageRef 1) (Rect 0 0 65536 65536)], GlyphRun (FontRef 7) 65536 [(1, 0, 0)]]]])
          assertBool "XObject" ("/XObject << /Im1 " `BS.isInfixOf` pdf)
          assertBool "Font" ("/Font << /F1 " `BS.isInfixOf` pdf)
          assertBool "jpeg" (jpeg tinyJpeg `BS.isInfixOf` pdf),
        testCase "a framed page without marks or bleed keeps its content (ADR 0004, root ADR 0495 I3)" $ do
          let content = [Tagged (LeafId [0]) [Rule (Rect 0 0 65536 65536)]]
          framePageWith Nothing 0 (w, h) Nothing (Folds [] []) content [] @?= Page (Rect 0 0 w h) (Rect 0 0 w h) (Rect 0 0 w h) content [],
        testCase "a framed page with Japanese marks draws them in the registration colour in page coordinates after the moved content (ADR 0007, root ADR 0495 I3)" $ do
          let content = [Tagged (LeafId [0]) [Rule (Rect 0 0 65536 65536)]]
              m = b + mm13
          pageContent (framePageWith (Just Japanese) b (w, h) Nothing (Folds [] []) content [])
            @?= [Moved (MoveBy m m) content, Artifact Pagination [RegistrationRules [Rect (x + m) (y + m) rw rh | Rect x y rw rh <- markRules Japanese b (w, h)]]],
        testCase "a framed page without marks has no registration rules (ADR 0007, root ADR 0495 I3)" $ do
          let content = [Tagged (LeafId [0]) [Rule (Rect 0 0 65536 65536)]]
          forM_ [0, b] $ \bl ->
            map snd (pdfRegistration (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [framePageWith Nothing bl (w, h) Nothing (Folds [] []) content []]))) @?= [[]],
        testCase "registration rules: q, the Separation All fill, the rectangles, Q" $
          contentStream Map.empty Map.empty [RegistrationRules [Rect 0 0 65536 65536]] @?= "q\n/Reg cs 1 scn\n0 0 1 1 re f\nQ\n",
        testCase "a page with registration rules has the Reg colour space resource" $ do
          let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [RegistrationRules [Rect 0 0 65536 65536]]])
          assertBool (show pdf) (registrationResource `BS.isInfixOf` pdf)
          assertBool "xref" (xrefConsistent pdf),
        testCase "a PDF without registration rules has no ColorSpace and no Separation" $ do
          let pdf = writePdfWithImageDigests Map.empty (sample tinyJpeg)
          assertBool "ColorSpace" (not ("/ColorSpace <<" `BS.isInfixOf` pdf))
          assertBool "Separation" (not ("/Separation" `BS.isInfixOf` pdf)),
        testCase "registration rules inside Translated and Saved still add the resource" $ do
          let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [Translated 65536 65536 [Saved [RegistrationRules [Rect 0 0 65536 65536]]]]])
          assertBool (show pdf) (registrationResource `BS.isInfixOf` pdf),
        testCase "framed pages keep the registration colour out of the BleedBox in the PDF written (ADR 0007, root ADR 0495 I3)" $
          forM_ [(st, bl) | st <- [Japanese, Western], bl <- [0, b]] $ \(st, bl) -> do
            let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [framePageWith (Just st) bl (w, h) Nothing (Folds [] []) [Tagged (LeafId [0]) [Rule (Rect 0 0 65536 65536)]] []])
            -- every line of the marks is read from the PDF, so the check is not empty
            map (length . snd) (pdfRegistration pdf) @?= [length (markRules st bl (w, h))]
            checkRegistration pdf @?= [],
        testCase "registration rules on the trimmed page are reported by page number in the PDF written (ADR 0007, root ADR 0495 I3)" $ do
          let framed = framePageWith Nothing b (w, h) Nothing (Folds [] []) [] []
              inside = framed {pageContent = [Artifact Layout [Translated b b [RegistrationRules [Rect 0 0 65536 65536]]]]}
          checkRegistration (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [framed, inside])) @?= [2],
        testCase "registration rules inside Translated are read at their moved positions from the PDF written (ADR 0007, root ADR 0495 I3)" $ do
          -- in whole points, which the PDF writes exactly
          let pt = (* 65536)
              content = [Artifact Layout [Rule (Rect 0 0 (pt 1) (pt 1)), Translated (pt 10) (pt 20) [Saved [RegistrationRules [Rect (pt 1) (pt 2) (pt 3) (pt 4)]], Translated (pt 100) (pt 200) [RegistrationRules [Rect 0 0 (pt 5) (pt 5)]]]]]
          map snd (pdfRegistration (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [Page a4 a4 a4 content []])))
            @?= [[PtRect 11 22 14 26, PtRect 110 220 115 225]],
        needsTool "qpdf" (findExecutable "qpdf") $ \qpdf ->
          testCase "qpdf --check accepts a page with Japanese marks (ADR 0007, root ADR 0495 I3)" $ do
            exe <- qpdf
            withSystemTempDirectory "golem-pdf" $ \dir -> do
              let path = dir </> "marks.pdf"
                  framed = framePageWith (Just Japanese) b (w, h) Nothing (Folds [] []) [Tagged (LeafId [0]) [GlyphRun (FontRef 7) (10 * 65536) [(1, 72 * 65536, 700 * 65536)]]] []
              BS.writeFile path (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [framed]) {docPdfX = Just (PdfX "fake" "JC200103" [] [] Nothing)})
              (code, out, err) <- readProcessWithExitCode exe ["--check", path] ""
              assertEqual (out <> err) ExitSuccess code
      ]

{- | The content streams of the pages computed by sparks (docs/adr ADR
0252): the bytes are those of the streams computed in order, for any
number of pages, and the pages keep their order.
-}
parallelTests :: ByteString -> [TestTree]
parallelTests tinyJpeg =
  [ testCase ("I1 I2 " <> show n <> " pages: writePdfWithImageDigests gives the bytes of writePdfWith id") $
      let doc = documentWith tinyJpeg (take n (cycle kinds))
       in writePdfWithImageDigests Map.empty doc == writePdfWith id doc @? "the PDF of the sparks differs from the sequential one"
  | n <- [1, 2, 8, 64]
  ]
    <> [ testCase "I2 the content stream of page k is the k-th page of docPages" $
           let numbered = [page [GlyphRun (FontRef 7) (10 * 65536) [(1, fromIntegral k * 65536, 700 * 65536)]] | k <- [1 .. 64 :: Int]]
               PdfObjects _ objs _ = documentObjects (documentWith tinyJpeg numbered)
               -- the object of page i (from 0) is 3 + 2i, numbered from 1, and its content stream the next
               contentOf i = case drop (3 + 2 * i) objs of
                 OStream _ body : _ -> BL.toStrict (Z.decompress (BL.fromStrict body))
                 _ -> ""
            in [k | k <- [1 .. 64 :: Int], not (("1 0 0 1 " <> BC.pack (show k) <> " 700 Tm") `BS.isInfixOf` contentOf (k - 1))] @?= [],
         testProperty "parPages is the identity on lists" . property $ do
           xs <- forAll (Gen.list (Range.linear 0 100) (Gen.int (Range.linear 0 1000)))
           parPages xs === xs
       ]
  where
    -- a blank page, glyphs, an image and a link
    kinds =
      [ page [],
        page [GlyphRun (FontRef 7) (10 * 65536) [(1, 72 * 65536, 700 * 65536), (2, 77 * 65536, 700 * 65536)]],
        page [Image (ImageRef 1) (Rect 0 0 (100 * 65536) (50 * 65536))],
        (page [GlyphRun (FontRef 7) (9 * 65536) [(2, 0, 0)]]) {pageAnnots = [LinkAnnotation (Rect 0 0 65536 65536) (UriAction "https://example.com/") Nothing Nothing]}
      ]

-- | The link annotations of pages (docs/adr ADR 0182).
linkTests :: ByteString -> [TestTree]
linkTests tinyJpeg =
  [ testCase "a link annotation: its dictionary, referred to from the /Annots of its page" $ do
      let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [annotated "https://example.com/"])
      assertBool (show pdf) ("<< /A << /S /URI /URI (https://example.com/) >> /Border [0 0 0] /F 4 /Rect [72 700 172 710] /Subtype /Link /Type /Annot >>" `BS.isInfixOf` pdf)
      -- the catalog, the page tree, the page, its content, the font (5): the annotation after them, before the information
      assertBool (show pdf) ("/Annots [10 0 R]" `BS.isInfixOf` pdf)
      assertBool (show pdf) ("\n10 0 obj\n<< /A << /S /URI" `BS.isInfixOf` pdf)
      assertBool "no /AP" (not ("/AP" `BS.isInfixOf` pdf))
      assertBool "xref" (xrefConsistent pdf),
    testCase "a page without annotations has no /Annots, and the PDF is the same as before" $ do
      let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [Rule (Rect 0 0 65536 65536)]])
      assertBool "no Annots" (not ("/Annots" `BS.isInfixOf` pdf))
      writePdfWithImageDigests Map.empty (documentWith tinyJpeg [(page []) {pageAnnots = []}]) @?= writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page []]),
    testCase "the annotations of each page in order, the pages in order" $ do
      let two = (page []) {pageAnnots = [LinkAnnotation r (UriAction "https://a.example/") Nothing Nothing, LinkAnnotation r (UriAction "https://b.example/") Nothing Nothing]}
          pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [two, annotated "https://c.example/"])
      assertBool (show pdf) ("/Annots [12 0 R 13 0 R]" `BS.isInfixOf` pdf && "/Annots [14 0 R]" `BS.isInfixOf` pdf)
      map (\u -> BS.length (fst (BS.breakSubstring u pdf))) ["(https://a.example/)", "(https://b.example/)", "(https://c.example/)"]
        @?= sort (map (\u -> BS.length (fst (BS.breakSubstring u pdf))) ["(https://a.example/)", "(https://b.example/)", "(https://c.example/)"])
      assertBool "xref" (xrefConsistent pdf),
    testCase "a URL outside ASCII as the %XX of its UTF-8 bytes, the %XX written kept" $ do
      asciiUri "https://ja.wikipedia.org/wiki/組版" @?= "https://ja.wikipedia.org/wiki/%E7%B5%84%E7%89%88"
      asciiUri "https://example.com/%E7%B5%84版?q=a&r=%41" @?= "https://example.com/%E7%B5%84%E7%89%88?q=a&r=%41"
      let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [annotated "https://example.com/%E7%B5%84版"])
      assertBool (show pdf) ("/URI (https://example.com/%E7%B5%84%E7%89%88)" `BS.isInfixOf` pdf),
    testCase "a framed page moves its annotations with its content" $ do
      let b = 3 * 65536
          framed = framePageWith (Just Japanese) b (100 * 65536, 100 * 65536) Nothing (Folds [] []) [] [LinkAnnotation (Rect 0 0 65536 65536) (UriAction "https://example.com/") Nothing Nothing]
          m = b + 2415027
      pageAnnots framed @?= [LinkAnnotation (Rect m m 65536 65536) (UriAction "https://example.com/") Nothing Nothing],
    testCase "root ADR 0350 I1, I2, I3, I4: print links retain text and outline destinations without page annotations" $ do
      let aid = AnnotId [1]
          leaf = LeafId [2]
          frame = (annotated "https://example.com/") {pageContent = [Tagged leaf [GlyphRun (FontRef 7) 65536 [(1, 0, 0)]]]}
          links = [l {annotLink = Just aid} | l <- pageAnnots frame]
          target = DestXyz 0 0
          plain = (documentWith tinyJpeg [frame {pageAnnots = links <> [LinkAnnotation (Rect 0 0 65536 65536) (GoTo target) (Just aid) Nothing]}]) {docOutline = outlineFromLevels [(1, "outline", target)], docStructure = structElem SDocument [KidElem (structElem SLink [KidLeaf leaf, KidAnnot aid])]}
          printDoc = plain {docPdfX = Just (PdfX "fake" "JC200103" [] [] Nothing)}
          electronic = writePdfWithImageDigests Map.empty plain
          printed = writePdfWithImageDigests Map.empty printDoc
      forM_ ["/Annots", "/Subtype /Link", "/Type /OBJR", "/S /URI"] $ \marker -> do
        assertBool (show marker) (marker `BS.isInfixOf` electronic)
        assertBool (show marker) (not (marker `BS.isInfixOf` printed))
      forM_ ["/S /Span", "/Outlines", "/Dest ["] $ \marker ->
        assertBool (show marker) (marker `BS.isInfixOf` printed)
      let objects = pdfObjects (documentObjects printDoc)
      [lookup "K" kvs | ODict kvs <- objects, lookup "S" kvs == Just (OName "Span")] @?= [Just (OArr [OInt 0])]
      let pages = [n | (n, ODict kvs) <- zip [1 ..] objects, lookup "Type" kvs == Just (OName "Page")]
          outlineTargets = [n | ODict kvs <- objects, Just (OArr (ORef n : _)) <- [lookup "Dest" kvs]]
      outlineTargets @?= pages
      filter ((== "6.18") . x4Clause) (verify (documentObjects printDoc)) @?= [],
    needsTool "qpdf" (findExecutable "qpdf") $ \qpdf ->
      testCase "qpdf --check accepts a PDF with link annotations" $ do
        exe <- qpdf
        withSystemTempDirectory "golem-pdf" $ \dir -> do
          let path = dir </> "links.pdf"
          BS.writeFile path (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [annotated "https://ja.wikipedia.org/wiki/組版", annotated "https://example.com/?a=(1)"]))
          (code, out, err) <- readProcessWithExitCode exe ["--check", path] ""
          assertEqual (out <> err) ExitSuccess code
  ]
  where
    r = Rect (72 * 65536) (700 * 65536) (100 * 65536) (10 * 65536)
    annotated u = (page [GlyphRun (FontRef 7) (10 * 65536) [(1, 72 * 65536, 700 * 65536)]]) {pageAnnots = [LinkAnnotation r (UriAction u) Nothing Nothing]}

-- | The links inside the document and the outline (docs/adr/0267).
insideTests :: ByteString -> [TestTree]
insideTests tinyJpeg =
  [ testCase "I1 a link to a place of the document has /Dest [p 0 R /XYZ null t null] and no /A; a link to a URL is as before" $ do
      let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [gone (DestXyz 1 (Sp 45907968)), annotatedUri])
      -- page 1 (from 0) is object 3 + 2
      assertBool (show pdf) ("<< /Border [0 0 0] /Dest [5 0 R /XYZ null 700.5 null] /F 4 /Rect [72 700 172 710] /Subtype /Link /Type /Annot >>" `BS.isInfixOf` pdf)
      assertBool (show pdf) ("<< /A << /S /URI /URI (https://example.com/) >> /Border [0 0 0] /F 4 /Rect [72 700 172 710] /Subtype /Link /Type /Annot >>" `BS.isInfixOf` pdf)
      countOf "/Dest " pdf @?= 1
      countOf "/A <<" pdf @?= 1
      assertBool "xref" (xrefConsistent pdf),
    testCase "I1 the /Contents and the /StructParent of a link inside the document are written as those of a link to a URL" $ do
      let aid = AnnotId [0, 1]
          link = LinkAnnotation r (GoTo (DestXyz 0 (Sp 0))) (Just aid) (Just "第2章")
          doc = (documentWith tinyJpeg [(page []) {pageAnnots = [link]}]) {docStructure = structElem SDocument [KidElem (structElem SReference [KidElem (structElem SLink [KidAnnot aid])])]}
          pdf = writePdfWithImageDigests Map.empty doc
      assertBool (show pdf) ("<< /Border [0 0 0] /Contents <feff" `BS.isInfixOf` pdf)
      assertBool (show pdf) ("/Dest [3 0 R /XYZ null 0 null] /F 4 /Rect [72 700 172 710] /StructParent 1 /Subtype /Link /Type /Annot >>" `BS.isInfixOf` pdf),
    testCase "I6 the parent of an item is the nearest item before it of a smaller level" $ do
      let titles ls = [(l, T.pack (show k), DestXyz 0 0) | (k, l) <- zip [0 :: Int ..] ls]
          shape = map (\(OutlineItem t _ ks) -> (t, shape' ks))
          shape' = map (\(OutlineItem t _ ks) -> (t, length ks))
      -- 1 then 2, 1 then 3 (skipped), 3 then 1 (back), the same level
      shape (outlineFromLevels (titles [1, 2])) @?= [("0", [("1", 0)])]
      shape (outlineFromLevels (titles [1, 3])) @?= [("0", [("1", 0)])]
      shape (outlineFromLevels (titles [3, 1])) @?= [("0", []), ("1", [])]
      shape (outlineFromLevels (titles [1, 1])) @?= [("0", []), ("1", [])]
      shape (outlineFromLevels (titles [1, 2, 3, 2, 1])) @?= [("0", [("1", 1), ("3", 0)]), ("4", [])]
      outlineFromLevels [] @?= [],
    testCase "I6 I7 the outline: /Parent, /First, /Last, /Prev, /Next, and /Count closed" $ do
      -- 1, 2, 2, 1: objects 7 (/Outlines), 8 (1), 9 (2), 10 (2), 11 (1)
      let items = outlineFromLevels [(1, "一", DestXyz 0 0), (2, "二", DestXyz 0 0), (2, "三", DestXyz 1 0), (1, "四", DestXyz 1 0)]
          objs = pdfObjects (documentObjects (documentWith tinyJpeg [page [], page []]) {docOutline = items})
          obj n = case drop (n - 1) objs of
            o : _ -> o
            [] -> ONull
          keys n = case obj n of
            ODict kvs -> [(k, v) | (k, v) <- kvs, k /= "Title"]
            _ -> []
      keys 7 @?= [("Type", OName "Outlines"), ("First", ORef 8), ("Last", ORef 11), ("Count", OInt 2)]
      keys 8 @?= [("Parent", ORef 7), ("Next", ORef 11), ("First", ORef 9), ("Last", ORef 10), ("Count", OInt (-2)), ("Dest", OArr [ORef 3, OName "XYZ", ONull, OReal "0", ONull])]
      keys 9 @?= [("Parent", ORef 8), ("Next", ORef 10), ("Dest", OArr [ORef 3, OName "XYZ", ONull, OReal "0", ONull])]
      keys 10 @?= [("Parent", ORef 8), ("Prev", ORef 9), ("Dest", OArr [ORef 5, OName "XYZ", ONull, OReal "0", ONull])]
      keys 11 @?= [("Parent", ORef 7), ("Prev", ORef 8), ("Dest", OArr [ORef 5, OName "XYZ", ONull, OReal "0", ONull])]
      [t | ODict kvs <- [obj 9], ("Title", t) <- kvs] @?= [pdfTextString "二"]
      let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [], page []]) {docOutline = items}
      assertBool (show pdf) ("/Outlines 7 0 R /PageMode /UseOutlines" `BS.isInfixOf` pdf)
      assertBool "xref" (xrefConsistent pdf),
    testCase "I7 the root counts the top items; an item without children has no /Count" $ do
      let items = outlineFromLevels [(1, "a", DestXyz 0 0), (1, "b", DestXyz 0 0), (1, "c", DestXyz 0 0)]
          pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page []]) {docOutline = items}
      assertBool (show pdf) ("<< /Count 3 /First 6 0 R /Last 8 0 R /Type /Outlines >>" `BS.isInfixOf` pdf)
      countOf "/Count" pdf @?= 2,
    -- the bytes of a PDF of this writer before docs/adr/0267, of every kind of page and a link to a URL
    goldenVsString "I8 a PDF without an outline and links inside the document is the same as before" "test/golden/without-outline.pdf" $
      pure (BL.fromStrict (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [], annotatedUri, page [Image (ImageRef 1) (Rect 0 0 (100 * 65536) (50 * 65536))]]))),
    testCase "I8 without an outline the catalog has no /Outlines and no /PageMode" $ do
      let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [gone (DestXyz 0 0)])
      assertBool "no Outlines" (not ("/Outlines" `BS.isInfixOf` pdf))
      assertBool "no PageMode" (not ("/PageMode" `BS.isInfixOf` pdf)),
    testCase "I10 the same document twice is the same bytes; the objects are the annotations, /Outlines, its items, the structure tree" $ do
      let doc = (documentWith tinyJpeg [gone (DestXyz 1 (Sp 65536)), annotatedUri]) {docOutline = outlineFromLevels [(1, "一", DestXyz 0 0), (2, "二", DestXyz 1 0)]}
          pdf = writePdfWithImageDigests Map.empty doc
      writePdfWithImageDigests Map.empty doc @?= pdf
      let at needle = BS.length (fst (BS.breakSubstring needle pdf))
      -- the two annotations, the outline and its two items, the structure tree root
      [at ("\n" <> BC.pack (show n) <> " 0 obj\n" <> what) | (n, what) <- [(12 :: Int, "<< /Border"), (13, "<< /A <<"), (14, "<< /Count 1"), (15, "<< /Count -1"), (16, "<< /Dest"), (17, "<< /K [")]]
        @?= sort [at ("\n" <> BC.pack (show n) <> " 0 obj\n" <> what) | (n, what) <- [(12 :: Int, "<< /Border"), (13, "<< /A <<"), (14, "<< /Count 1"), (15, "<< /Count -1"), (16, "<< /Dest"), (17, "<< /K [")]]
      assertBool (show pdf) (all (\(n, what) -> at ("\n" <> BC.pack (show n) <> " 0 obj\n" <> what) < BS.length pdf) [(12 :: Int, "<< /Border"), (13, "<< /A <<"), (14, "<< /Count 1"), (15, "<< /Count -1"), (16, "<< /Dest"), (17, "<< /K [")])
      assertBool "xref" (xrefConsistent pdf),
    needsTool "qpdf" (findExecutable "qpdf") $ \qpdf ->
      testCase "qpdf --check accepts a PDF with an outline and links inside the document" $ do
        exe <- qpdf
        withSystemTempDirectory "golem-pdf" $ \dir -> do
          let path = dir </> "outline.pdf"
          BS.writeFile path (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [gone (DestXyz 1 (Sp 65536)), annotatedUri]) {docOutline = outlineFromLevels [(1, "一", DestXyz 0 0), (2, "二", DestXyz 1 0), (1, "three", DestXyz 1 0)]})
          (code, out, err) <- readProcessWithExitCode exe ["--check", path] ""
          assertEqual (out <> err) ExitSuccess code
  ]
  where
    r = Rect (72 * 65536) (700 * 65536) (100 * 65536) (10 * 65536)
    glyphs = page [GlyphRun (FontRef 7) (10 * 65536) [(1, 72 * 65536, 700 * 65536)]]
    gone d = glyphs {pageAnnots = [LinkAnnotation r (GoTo d) Nothing Nothing]}
    annotatedUri = glyphs {pageAnnots = [LinkAnnotation r (UriAction "https://example.com/") Nothing Nothing]}

producerTests :: ByteString -> [TestTree]
producerTests tinyJpeg =
  [ testCase "the information dictionary has the Producer without an output intent" $ do
      let info = infoDict (writePdfWithImageDigests Map.empty (sample tinyJpeg))
      assertBool (show info) ("/Producer (Golem 0.0.0-test)" `BS.isInfixOf` info),
    testCase "with an output intent, the information dictionary and XMP both have the Producer" $ do
      let pdf = writePdfWithImageDigests Map.empty (sample tinyJpeg) {docPdfX = Just (PdfX "fake" "JC200103" [] [] Nothing)}
      assertBool "Info" ("/Producer (Golem 0.0.0-test)" `BS.isInfixOf` infoDict pdf)
      assertBool "XMP" ("<pdf:Producer>Golem 0.0.0-test</pdf:Producer>" `BS.isInfixOf` pdf),
    testCase "a PDF text string is literal for printable ASCII, otherwise UTF-16BE with a byte order mark" $ do
      pdfTextString "Golem 0.1.0-rc1" @?= OStr "Golem 0.1.0-rc1"
      case pdfTextString "ゴーレム" of
        OHex b -> BS.take 2 b @?= BS.pack [0xFE, 0xFF]
        other -> assertFailure (show other),
    testCase "the Producer is escaped in XMP" $ do
      let x = xmpPacket (Just (PdfX "" "JC200103" [] [] Nothing)) Nothing "t" "a<b&c" (2026, 10, 11) (documentId "x") (instanceId ["a"])
      assertBool (show x) ("<pdf:Producer>a&lt;b&amp;c</pdf:Producer>" `BS.isInfixOf` x),
    -- docs/adr ADR 0033
    testCase "contributors are a dc:contributor Bag in XMP, none without them" $ do
      let x = xmpPacket (Just (PdfX "" "JC200103" ["著者"] ["編集 & 者", "装丁者"] Nothing)) Nothing "t" "p" (2026, 10, 11) (documentId "x") (instanceId ["a"])
      assertBool (show x) (TE.encodeUtf8 "   <dc:contributor><rdf:Bag><rdf:li>編集 &amp; 者</rdf:li><rdf:li>装丁者</rdf:li></rdf:Bag></dc:contributor>\n" `BS.isInfixOf` x)
      let y = xmpPacket (Just (PdfX "" "JC200103" ["著者"] [] Nothing)) Nothing "t" "p" (2026, 10, 11) (documentId "x") (instanceId ["a"])
      assertBool (show y) (not ("dc:contributor" `BS.isInfixOf` y)),
    testCase "the information dictionary and XMP agree" $ do
      let pdf = writePdfWithImageDigests Map.empty (sample tinyJpeg) {docPdfX = Just (PdfX "fake" "JC200103" ["山田 太郎"] [] Nothing)}
          info = infoDict pdf
          infoStr k = fromMaybe "" (between ("/" <> k <> " (") ")" info)
          xmp k = maybe "" TE.decodeUtf8 (between ("<" <> k <> ">") ("</" <> k <> ">") pdf)
          -- D:YYYYMMDDHHmmSSZ as YYYY-MM-DDTHH:mm:SSZ
          asXmpDate d =
            let part i n = take n (drop i d)
             in T.pack (part 0 4 <> "-" <> part 4 2 <> "-" <> part 6 2 <> "T" <> part 8 2 <> ":" <> part 10 2 <> ":" <> part 12 2 <> "Z")
          infoDate k = asXmpDate (drop 2 (BC.unpack (infoStr k)))
          title = utf16FromHex (fromMaybe "" (between "/Title <" ">" info))
          xmpTitle = maybe "" TE.decodeUtf8 (between "<rdf:li xml:lang=\"x-default\">" "</rdf:li>" pdf)
          trapped = BC.takeWhile (`notElem` (" >/" :: String)) (fromMaybe "" (between "/Trapped /" ">" info))
      title @?= "見本"
      title @?= xmpTitle
      infoDate "CreationDate" @?= xmp "xmp:CreateDate"
      infoDate "ModDate" @?= xmp "xmp:ModifyDate"
      TE.decodeUtf8 (infoStr "Producer") @?= xmp "pdf:Producer"
      xmp "pdf:Producer" @?= testProducer
      TE.decodeUtf8 trapped @?= xmp "pdf:Trapped"
      xmp "pdf:Trapped" @?= "False"
  ]

-- | The catalog, the output intents and XMP of every PDF, of PDF/A-2a and of PDF/UA-1 (docs/adr ADR 0183).

{- | The labels of the pages as ISO 32000-1, 12.4.2 reads /PageLabels
(docs/adr/0260): for the page at each place from 0, the range whose first
page is the last at or before it, its prefix and its number from /St (1
without) in its style; Nothing without /PageLabels.
-}
readPageLabels :: PdfObjects -> Int -> Maybe [Text]
readPageLabels objs n = do
  ODict kvs <- find isCatalog (pdfObjects objs)
  ODict tree <- lookup "PageLabels" kvs
  OArr nums <- lookup "Nums" tree
  let ranges = pairs nums
  pure [labelAt (last [r | r@(first, _) <- ranges, first <= i]) i | i <- [0 .. n - 1]]
  where
    isCatalog = \case
      ODict kvs -> lookup "Type" kvs == Just (OName "Catalog")
      _ -> False
    pairs = \case
      OInt i : ODict d : rest -> (fromInteger i, d) : pairs rest
      _ -> []
    labelAt (first, d) i =
      let st = case lookup "St" d of
            Just (OInt s0) -> s0
            _ -> 1
          k = st + toInteger (i - first)
          prefix = case lookup "P" d of
            Just (OStr b) -> TE.decodeUtf8 b
            Just (OHex b) -> TE.decodeUtf16BE (BS.drop 2 b)
            _ -> ""
       in prefix <> case lookup "S" d of
            Just (OName "D") -> T.pack (show k)
            Just (OName "R") -> roman k
            Just (OName "r") -> T.toLower (roman k)
            _ -> ""
    roman k = T.concat (go k [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")])
      where
        go 0 _ = []
        go m ws@((w, t) : rest) = if m >= w then t : go (m - w) ws else go m rest
        go _ [] = []

-- | The page labels of the PDF (docs/adr/0260).
pageLabelTests :: ByteString -> [TestTree]
pageLabelTests tinyJpeg =
  [ testCase "I6: no ranges, no /PageLabels" $
      readPageLabels (documentObjects (docOf [])) 5 @?= Nothing,
    testCase "I6: of no notation, upper and lower Roman, and the prefix alone, mixed" $
      mapM_
        (\(rs, expected) -> (rs, readPageLabels (documentObjects (docOf rs)) 5) @?= (rs, Just expected))
        [ ([PageLabelRange 0 (Just LabelDecimal) "" 3], ["3", "4", "5", "6", "7"]),
          ([PageLabelRange 0 (Just LabelLowerRoman) "" 1, PageLabelRange 2 (Just LabelDecimal) "" 1], ["i", "ii", "1", "2", "3"]),
          ([PageLabelRange 0 (Just LabelUpperRoman) "" 4, PageLabelRange 3 (Just LabelDecimal) "" 4], ["IV", "V", "VI", "4", "5"]),
          ([PageLabelRange 0 Nothing "一" 1, PageLabelRange 1 Nothing "二" 1, PageLabelRange 2 (Just LabelDecimal) "" 1, PageLabelRange 4 Nothing "c" 1], ["一", "二", "1", "2", "c"])
        ],
    testCase "I6: /St is left out at 1, /S for the prefix alone, /P for an empty prefix" $ do
      let pdf = writePdfWithImageDigests Map.empty (docOf [PageLabelRange 0 (Just LabelLowerRoman) "" 1, PageLabelRange 2 (Just LabelDecimal) "" 1, PageLabelRange 4 Nothing "a" 1])
      assertBool "the tree" ("/PageLabels << /Nums [0 << /S /r >> 2 << /S /D >> 4 << /P (a) >>] >>" `BS.isInfixOf` pdf)
      assertBool "xref" (xrefConsistent pdf),
    testCase "I4: no ranges write the PDF as before" $
      writePdfWithImageDigests Map.empty (docOf []) @?= writePdfWithImageDigests Map.empty (documentWith tinyJpeg (replicate 5 (page [])))
  ]
  where
    docOf rs = (documentWith tinyJpeg (replicate 5 (page []))) {docPageLabels = rs}

conformanceTests :: ByteString -> [TestTree]
conformanceTests tinyJpeg =
  [ testCase "every PDF has the language of the book and shows its title" $ do
      let cat = catalogOf (documentObjects (sample tinyJpeg))
      lookup "Lang" cat @?= Just (OStr "ja")
      lookup "ViewerPreferences" cat @?= Just (ODict [("DisplayDocTitle", OBool True)])
      let en = catalogOf (documentObjects (sample tinyJpeg) {docLang = "en-US"})
      lookup "Lang" en @?= Just (OStr "en-US"),
    testCase "PDF/A-2a: two output intents, GTS_PDFX and GTS_PDFA1, on the same profile" $ do
      let objs = documentObjects (sample tinyJpeg) {docPdfX = Just (PdfX "fake" "JC200103" [] [] (Just PdfA2a))}
          intents = case lookup "OutputIntents" (catalogOf objs) of
            Just (OArr xs) -> [kvs | ODict kvs <- xs]
            other -> error (show other)
      map (lookup "S") intents @?= [Just (OName "GTS_PDFX"), Just (OName "GTS_PDFA1")]
      map (lookup "OutputConditionIdentifier") intents @?= replicate 2 (Just (OStr "JC200103"))
      case map (lookup "DestOutputProfile") intents of
        [Just (ORef a), Just (ORef b)] -> a @?= b
        other -> assertFailure (show other)
      -- the PDF/X-4 checks still pass (golem-cli ADR 0006)
      filter ((== "output-intents") . x4Rule) (verify objs) @?= [],
    testCase "PDF/X-4 alone has one output intent" $ do
      let objs = documentObjects (sample tinyJpeg) {docPdfX = Just (PdfX "fake" "JC200103" [] [] Nothing)}
      case lookup "OutputIntents" (catalogOf objs) of
        Just (OArr [_]) -> pure ()
        other -> assertFailure (show other),
    testCase "XMP: pdfaid:conformance is A; with PDF/UA-1 the extension schemas define pdfuaid:part" $ do
      let x = xmpPacket (Just (PdfX "" "JC200103" [] [] (Just PdfA2a))) (Just PdfUa1) "t" "p" (2026, 10, 11) (documentId "x") (instanceId ["a"])
      assertBool "part" ("<pdfaid:part>2</pdfaid:part>" `BS.isInfixOf` x)
      assertBool "conformance" ("<pdfaid:conformance>A</pdfaid:conformance>" `BS.isInfixOf` x)
      assertBool "pdfuaid" ("<pdfuaid:part>1</pdfuaid:part>" `BS.isInfixOf` x)
      assertBool "the schema of pdfuaid" ("<pdfaSchema:namespaceURI>http://www.aiim.org/pdfua/ns/id/</pdfaSchema:namespaceURI>" `BS.isInfixOf` x)
      assertBool "the schema of pdfxid" ("<pdfaSchema:namespaceURI>http://www.npes.org/pdfx/ns/id/</pdfaSchema:namespaceURI>" `BS.isInfixOf` x)
      assertBool "the schema of pdf" ("<pdfaSchema:namespaceURI>http://ns.adobe.com/pdf/1.3/</pdfaSchema:namespaceURI>" `BS.isInfixOf` x),
    testCase "PDF/UA-1 without an output intent has XMP with the title and pdfuaid, and no PDF/X" $ do
      let objs = documentObjects (sample tinyJpeg) {docPdfUa = Just PdfUa1}
          cat = catalogOf objs
          xmp = case lookup "Metadata" cat of
            Just (ORef n) | OStream _ b <- pdfObjects objs !! (n - 1) -> b
            other -> error (show other)
      lookup "OutputIntents" cat @?= Nothing
      assertBool "title" (TE.encodeUtf8 "<dc:title><rdf:Alt><rdf:li xml:lang=\"x-default\">見本</rdf:li></rdf:Alt></dc:title>" `BS.isInfixOf` xmp)
      assertBool "pdfuaid" ("<pdfuaid:part>1</pdfuaid:part>" `BS.isInfixOf` xmp)
      assertBool "no PDF/X" (not ("GTS_PDFXVersion" `BS.isInfixOf` xmp))
      assertBool "no extension schema" (not ("pdfaExtension" `BS.isInfixOf` xmp))
      assertBool "xref" (xrefConsistent (writePdfWithImageDigests Map.empty (sample tinyJpeg) {docPdfUa = Just PdfUa1})),
    testCase "root ADR 0727 I2: tagged content is /<type> << /MCID n >> BDC ... EMC, from 0 on each page in the order of the stream; artifacts carry their type" $ do
      let glyph = GlyphRun (FontRef 7) 65536 [(1, 0, 0)]
          (stream, leaves) = pageStreamWithCarrier Written (Map.fromList [(FontRef 7, 1)]) Map.empty Map.empty (\(LeafId l) -> if l == [1] then "H1" else "P") Map.empty Map.empty [Tagged (LeafId [1]) [glyph], Artifact Pagination [Rule (Rect 0 0 65536 65536)], Moved (MoveBy 65536 0) [Tagged (LeafId [2]) [glyph], Artifact Layout [glyph]], Tagged (LeafId [3]) []]
      leaves @?= [LeafId [1], LeafId [2]]
      stream
        @?= BS.concat
          [ "/H1 << /MCID 0 >> BDC\nBT /F1 1 Tf\n1 0 0 1 0 0 Tm <0001> Tj\nET\nEMC\n",
            "/Artifact << /Type /Pagination >> BDC\n0 0 1 1 re f\nEMC\n",
            "q 1 0 0 1 1 0 cm\n/P << /MCID 1 >> BDC\nBT /F1 1 Tf\n1 0 0 1 0 0 Tm <0001> Tj\nET\nEMC\n/Artifact << /Type /Layout >> BDC\nBT /F1 1 Tf\n1 0 0 1 0 0 Tm <0001> Tj\nET\nEMC\nQ\n"
          ],
    testCase "every PDF is marked and has a structure tree whose ParentTree reaches the elements; a leaf on two pages is an MCR on the second" $ do
      let glyph = GlyphRun (FontRef 7) 65536 [(1, 0, 0)]
          tree =
            structElem SDocument [KidElem (structElem SP [KidLeaf (LeafId [1])]), KidElem ((structElem SNote [KidLeaf (LeafId [2])]) {seId = Just "note-1"})]
          doc = (documentWith tinyJpeg [Page a4 a4 a4 [Tagged (LeafId [1]) [glyph]] [], Page a4 a4 a4 [Tagged (LeafId [1]) [glyph], Tagged (LeafId [2]) [glyph]] []]) {docStructure = tree}
          objs = documentObjects doc
          at n = pdfObjects objs !! (n - 1)
          dictAt n = case at n of
            ODict kvs -> kvs
            other -> error (show other)
          cat = catalogOf objs
          root = case lookup "StructTreeRoot" cat of
            Just (ORef n) -> n
            other -> error (show other)
          pages = [kvs | ODict kvs <- pdfObjects objs, lookup "Type" kvs == Just (OName "Page")]
      lookup "MarkInfo" cat @?= Just (ODict [("Marked", OBool True)])
      lookup "Type" (dictAt root) @?= Just (OName "StructTreeRoot")
      map (lookup "StructParents") pages @?= [Just (OInt 0), Just (OInt 1)]
      -- the elements in preorder after the root: Document, P, Note
      let docN = root + 1
          pN = root + 2
          noteN = root + 3
          pageRef i = case [ORef n | (n, ODict kvs) <- zip [1 ..] (pdfObjects objs), lookup "Type" kvs == Just (OName "Page")] of
            refs -> refs !! i
      lookup "S" (dictAt docN) @?= Just (OName "Document")
      lookup "P" (dictAt docN) @?= Just (ORef root)
      lookup "P" (dictAt pN) @?= Just (ORef docN)
      lookup "Pg" (dictAt pN) @?= Just (pageRef 0)
      lookup "K" (dictAt pN) @?= Just (OArr [OInt 0, ODict [("Type", OName "MCR"), ("Pg", pageRef 1), ("MCID", OInt 0)]])
      lookup "K" (dictAt noteN) @?= Just (OArr [OInt 1])
      lookup "ID" (dictAt noteN) @?= Just (OStr "note-1")
      lookup "ParentTree" (dictAt root) @?= Just (ODict [("Nums", OArr [OInt 0, OArr [ORef pN], OInt 1, OArr [ORef pN, ORef noteN]])])
      lookup "ParentTreeNextKey" (dictAt root) @?= Just (OInt 2)
      lookup "IDTree" (dictAt root) @?= Just (ODict [("Names", OArr [OStr "note-1", ORef noteN])])
      assertBool "xref" (xrefConsistent (writePdfWithImageDigests Map.empty doc)),
    testCase "a Link has an OBJR for each annotation of its lines; the annotation has Contents and StructParent; the page /Tabs /S" $ do
      let glyph = GlyphRun (FontRef 7) 65536 [(1, 0, 0)]
          aid = AnnotId [5]
          link = LinkAnnotation (Rect 0 0 65536 65536) (UriAction "https://example.com/") (Just aid) (Just "見本（https://example.com/）")
          tree = structElem SDocument [KidElem (structElem SP [KidElem (structElem SLink [KidLeaf (LeafId [1]), KidAnnot aid])])]
          doc = (documentWith tinyJpeg [Page a4 a4 a4 [Tagged (LeafId [1]) [glyph]] [link], Page a4 a4 a4 [Tagged (LeafId [1]) [glyph]] [link]]) {docStructure = tree}
          objs = documentObjects doc
          dictAt n = case pdfObjects objs !! (n - 1) of
            ODict kvs -> kvs
            other -> error (show other)
          numbered = zip [1 ..] (pdfObjects objs)
          annots = [n | (n, ODict kvs) <- numbered, lookup "Subtype" kvs == Just (OName "Link")]
          pages = [n | (n, ODict kvs) <- numbered, lookup "Type" kvs == Just (OName "Page")]
          linkElem = [n | (n, ODict kvs) <- numbered, lookup "S" kvs == Just (OName "Link")]
      length annots @?= 2
      map (lookup "StructParent" . dictAt) annots @?= [Just (OInt 2), Just (OInt 3)]
      map (lookup "Contents" . dictAt) annots @?= replicate 2 (Just (pdfTextString "見本（https://example.com/）"))
      map (lookup "Tabs" . dictAt) pages @?= replicate 2 (Just (OName "S"))
      case linkElem of
        [l] ->
          lookup "K" (dictAt l)
            @?= Just (OArr ([OInt 0, ODict [("Type", OName "MCR"), ("Pg", ORef (pages !! 1)), ("MCID", OInt 0)]] <> [ODict [("Type", OName "OBJR"), ("Obj", ORef a), ("Pg", ORef p)] | (a, p) <- zip annots pages]))
        other -> assertFailure (show other)
      assertBool "xref" (xrefConsistent (writePdfWithImageDigests Map.empty doc)),
    testCase "withOrphans is total, root ADR 0495 I3: a leaf drawn but not in the tree becomes a P at the end of the Document of the PDF written (golem checks G07107 first, docs/adr ADR 0216)" $ do
      let doc = (documentWith tinyJpeg [page [GlyphRun (FontRef 7) 65536 [(1, 0, 0)]]]) {docStructure = structElem SDocument []}
      pdfStructureText (writePdfWithImageDigests Map.empty doc) @?= "Document\n  P\n    \"A\"\n",
    testGroup
      "orphanLeaves: the leaves drawn that the tree has not, in the order first drawn (docs/adr ADR 0216)"
      [ testCase "S1: none when every leaf drawn is in the tree" $
          orphanLeaves (structElem SDocument [KidElem (structElem SP [KidLeaf (LeafId [1]), KidLeaf (LeafId [2])])]) [LeafId [2], LeafId [1], LeafId [2]] @?= [],
        testCase "S2: one orphan" $
          orphanLeaves (structElem SDocument [KidElem (structElem SP [KidLeaf (LeafId [1])])]) [LeafId [1], LeafId [5]] @?= [LeafId [5]],
        testCase "S2: two orphans in the order first drawn, one drawn on two pages counted once" $
          let leaves = [l | p <- [Page a4 a4 a4 [Tagged (LeafId [9]) [glyph], Tagged (LeafId [1]) [glyph]] [], Page a4 a4 a4 [Tagged (LeafId [3]) [glyph], Tagged (LeafId [9]) [glyph]] []], l <- contentLeaves (pageContent p)]
              glyph = GlyphRun (FontRef 7) 65536 [(1, 0, 0)]
           in orphanLeaves (structElem SDocument [KidElem (structElem SP [KidLeaf (LeafId [1])])]) leaves @?= [LeafId [9], LeafId [3]],
        testCase "contentLeaves: tagged content without marks is no leaf drawn" $
          contentLeaves [Tagged (LeafId [4]) [], Moved (MoveBy 0 0) [Tagged (LeafId [5]) [GlyphRun (FontRef 7) 65536 [(1, 0, 0)]]]] @?= [LeafId [5]]
      ],
    testCase "docs/adr ADR 0183, root ADR 0495 I3: the structure tree of the PDF written: types, attributes, IDs and the text of each leaf" $ do
      let f = font {fontToUnicode = [(1, "あ"), (2, "い")]}
          tree = (structElem SDocument [KidElem ((structElem SFigure [KidLeaf (LeafId [2])]) {seAlt = Just "絵"}), KidElem (structElem SP [KidLeaf (LeafId [1])])]) {seAttrs = [Attribute "Layout" [("WritingMode", OName "TbRl")]]}
          doc = (documentWith tinyJpeg [Page a4 a4 a4 [Tagged (LeafId [1]) [GlyphRun (FontRef 7) 65536 [(1, 0, 0), (2, 0, 0)]]] []]) {docFonts = Map.fromList [(FontRef 7, f)], docStructure = tree}
      pdfStructureText (writePdfWithImageDigests Map.empty doc) @?= "Document /Layout /WritingMode /TbRl\n  Figure Alt=\"絵\"\n  P\n    \"あい\"\n",
    testCase "without PDF/X-4 and PDF/UA there is no XMP" $
      lookup "Metadata" (catalogOf (documentObjects (sample tinyJpeg))) @?= Nothing
  ]
  where
    catalogOf objs = case pdfTrailer objs of
      ODict t | Just (ORef n) <- lookup "Root" t, ODict kvs <- pdfObjects objs !! (n - 1) -> kvs
      other -> error (show other)

tests :: ByteString -> TestTree
tests tinyJpeg =
  testGroup
    "golem-pdf (ADR 0001)"
    [ testCase "root ADR 0590 I5: disk output matches in-memory PDF and every cross-reference" $ do
        withSystemTempDirectory "golem-pdf" $ \dir -> do
          let path = dir </> "streamed.pdf"
              original = ImageRef 1
              duplicate = ImageRef 2
              figure i = Image i (Rect 0 0 65536 65536)
              sampleDoc = documentWith tinyJpeg [page [figure original], page [figure duplicate]]
              doc = sampleDoc {docImages = Map.insert duplicate (docImages sampleDoc Map.! original) (docImages sampleDoc)}
              digests = Map.fromList [(i, "same source") | i <- [original, duplicate]]
          writePdfFileWithImageDigests digests doc path
          disk <- BS.readFile path
          disk @?= writePdfWithImageDigests digests doc
          assertBool "all cross-references point at the start of their objects" (xrefConsistent disk),
      testGroup
        "showRationalDigits, the numbers of figure matrices (golem-pdf ADR 0008)"
        [ testCase (show n <> " digits of " <> show r <> " is " <> T.unpack t) $ showRationalDigits n r @?= t
        | (n, r, t) <-
            [ (6, -(1 / 3), "-0.333333"),
              (2, 1 / 8, "0.12"), -- 12.5 hundredths: half to the even 12
              (2, 3 / 8, "0.38"), -- 37.5 hundredths: half to the even 38
              (2, -(1 / 8), "-0.12"), -- half to even on the negative side too
              (2, -(1 / 1000), "0"), -- rounds to zero: no minus sign
              (10, 1 / 20, "0.05"),
              (0, 5 / 2, "2"),
              (3, 2, "2")
            ]
        ],
      testCase "numbers: zero, negatives, rounding half to even, trailing zeros" $ do
        spToPt 0 @?= "0"
        spToPt 65536 @?= "1"
        spToPt (-32768) @?= "-0.5"
        spToPt 1 @?= "0"
        spToPt 7 @?= "0.0001"
        spToPt 2048 @?= "0.0312" -- 0.03125: the 4th decimal stays even
        spToPt 6144 @?= "0.0938" -- 0.09375: rounds up to even
        spToPt (10 * 65536 + 6554) @?= "10.1",
      testCase "SHA-256 test vectors" $ do
        hex (sha256 "") @?= "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        hex (sha256 "abc") @?= "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        hex (sha256 (BS.replicate 1000 0x61)) @?= "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
      testCase "structure: header, xref offsets, trailer ID, sorted keys" $ do
        let pdf = writePdfWithImageDigests Map.empty (sample tinyJpeg)
        BS.take 9 pdf @?= "%PDF-1.6\n"
        assertBool "xref" (xrefConsistent pdf)
        assertBool "ID" ("/ID [<" `BS.isInfixOf` pdf)
        assertBool "dates from metadata" ("/CreationDate (D:20261011000000Z)" `BS.isInfixOf` pdf)
        assertBool "sorted keys" ("<< /Lang (ja) /MarkInfo << /Marked true >> /Pages 2 0 R /StructTreeRoot " `BS.isInfixOf` pdf),
      testCase "JPEG is embedded without decoding and keeps its ICC profile" $ do
        let pdf = writePdfWithImageDigests Map.empty (sample tinyJpeg)
        assertBool "jpeg bytes" (jpeg tinyJpeg `BS.isInfixOf` pdf)
        assertBool "DCT" ("/DCTDecode" `BS.isInfixOf` pdf)
        assertBool "ICC" ("/ICCBased" `BS.isInfixOf` pdf)
        fmap imgIcc (readImage (jpeg tinyJpeg)) @?= Right (Just "fake-icc"),
      testCase "PNG filters are reversed and alpha becomes a soft mask" $ do
        img <- either assertFailure pure (readImage png)
        imgData img @?= BS.pack [10, 20, 30, 15, 25, 35, 11, 21, 31, 16, 26, 36]
        imgAlpha img @?= Just (Alpha 8 (BS.pack [255, 128, 255, 128])),
      testCase "an RGB image without a profile gets the sRGB profile" $ do
        let p = srgbProfile
            be32 i = foldl (\acc b -> acc * 256 + fromIntegral b) (0 :: Int) (BS.unpack (BS.take 4 (BS.drop i p)))
        be32 0 @?= BS.length p
        BS.take 4 (BS.drop 36 p) @?= "acsp"
        BS.take 4 (BS.drop 12 p) @?= "mntr"
        be32 128 @?= 10
        -- every tag lies inside the profile
        assertBool "tags" (and [be32 (132 + 12 * k + 4) + be32 (132 + 12 * k + 8) <= BS.length p | k <- [0 .. 9]])
        img <- either assertFailure pure (readImage png)
        let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [Image (ImageRef 2) (Rect 0 0 65536 65536)]]) {docImages = Map.fromList [(ImageRef 2, img)]}
        assertBool "ICCBased" ("/ICCBased" `BS.isInfixOf` pdf)
        assertBool "N 3" ("/N 3" `BS.isInfixOf` pdf),
      testCase "an RGB image without a profile gets its own sRGB object; Info stays the Info" $ do
        img <- either assertFailure pure (readImage tinyJpeg)
        imgIcc img @?= Nothing
        let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [Image (ImageRef 2) (Rect 0 0 65536 65536)]]) {docImages = Map.fromList [(ImageRef 2, img)]}
            objectAt n = snd (BS.breakSubstring (BC.pack ("\n" <> show n <> " 0 obj\n")) pdf)
            refAfter key = case BC.readInt (BS.drop (BS.length key) (snd (BS.breakSubstring key pdf))) of
              Just (n, _) -> n
              Nothing -> -1
            icc = refAfter "/ICCBased "
            info = refAfter "/Info "
        assertBool "xref" (xrefConsistent pdf)
        assertBool ("ICCBased points at a profile stream, object " <> show icc) ("/N 3" `BS.isInfixOf` BS.take 200 (objectAt icc))
        assertBool ("Info points at the Info dictionary, object " <> show info) ("/CreationDate" `BS.isInfixOf` BS.take 300 (objectAt info)),
      testCase "content stream: glyph positions, colour, horizontal scaling" $ do
        let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [SetColor (Swatch 0 80 100 0), ScaledGlyphRun (FontRef 7) (10 * 65536) 985 [(2, 65536, -65536)]]
        cs @?= "0 0.8 1 0 k 0 0.8 1 0 K\nq BT /F1 10 Tf 98.5 Tz\n1 0 0 1 1 -1 Tm <0002> Tj\nET Q\n",
      testGroup
        "styled glyph runs and saved state (golem-driver ADR 0004)"
        [ testCase "a slanted, emboldened run sets its text matrix and stroke inside q and Q" $ do
            let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [StyledGlyphRun (RunStyle 1000 False (1 / 5) 16384) (FontRef 7) (10 * 65536) [(2, 65536, -65536)]]
            assertBool (show cs) ("q BT /F1 10 Tf 2 Tr 0.25 w" `BS.isInfixOf` cs)
            assertBool (show cs) ("1 0 0.2 1 1 -1 Tm <0002> Tj" `BS.isInfixOf` cs)
            assertBool (show cs) ("ET Q" `BS.isInfixOf` cs)
            assertBool "no scaling" (not ("Tz" `BS.isInfixOf` cs)),
          testCase "a turned run is slanted before it is turned" $ do
            let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [StyledGlyphRun (RunStyle 1000 True (1 / 5) 0) (FontRef 7) (10 * 65536) [(2, 65536, -65536)]]
            assertBool (show cs) ("0 -1 1 -0.2 1 -1 Tm <0002> Tj" `BS.isInfixOf` cs)
            assertBool "no stroke" (not ("Tr" `BS.isInfixOf` cs)),
          testCase "horizontal scaling is written only when it is not 1000" $ do
            let run sc = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [StyledGlyphRun (RunStyle sc False (1 / 5) 0) (FontRef 7) (10 * 65536) [(2, 0, 0)]]
            assertBool "Tz" ("105 Tz" `BS.isInfixOf` run 1050)
            assertBool "no Tz" (not ("Tz" `BS.isInfixOf` run 1000)),
          testCase "a transformed run gives each glyph its own text matrix (docs/adr ADR 0172)" $ do
            let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [TransformedGlyphRun (FontRef 7) (10 * 65536) 0 [((5 / 4, 0, 0, 1), 2, 65536, -65536), ((0, -(5 / 4), 1, 0), 3, 0, 0), ((1, 0, 0, 1245 / 1000), 4, 0, 0)]]
            cs @?= "BT /F1 10 Tf\n1.25 0 0 1 1 -1 Tm <0002> Tj\n0 -1.25 1 0 0 0 Tm <0003> Tj\n1 0 0 1.245 0 0 Tm <0004> Tj\nET\n",
          testCase "a transformed run with synthetic bold strokes inside q and Q (docs/adr ADR 0172)" $ do
            let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [TransformedGlyphRun (FontRef 7) (10 * 65536) 16384 [((5 / 4, 0, 1 / 5, 1), 2, 0, 0)]]
            cs @?= "q BT /F1 10 Tf 2 Tr 0.25 w\n1.25 0 0.2 1 0 0 Tm <0002> Tj\nET Q\n",
          testCase "the font of a transformed run is a page resource (docs/adr ADR 0172)" $ do
            let pdf = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [TransformedGlyphRun (FontRef 7) 65536 0 [((1, 0, 0, 1), 1, 0, 0)]]]) {docFonts = Map.fromList [(FontRef 7, font)]}
            assertBool "F1" ("/F1 " `BS.isInfixOf` pdf),
          testCase "saved marks restore the colour" $ do
            let cs = contentStream (Map.fromList [(FontRef 7, 1)]) Map.empty [Saved [SetColor (Swatch 0 80 100 0), GlyphRun (FontRef 7) (10 * 65536) [(2, 0, 0)]]]
            BS.take 2 cs @?= "q\n"
            assertBool (show cs) ("Q\n" `BS.isSuffixOf` cs)
            assertBool "fill" ("0 0.8 1 0 k" `BS.isInfixOf` cs)
            assertBool "stroke" ("0 0.8 1 0 K" `BS.isInfixOf` cs),
          testCase "fonts inside saved marks and styled runs are page resources" $ do
            let doc =
                  (documentWith tinyJpeg [page [Saved [GlyphRun (FontRef 7) 65536 [(1, 0, 0)]], StyledGlyphRun (RunStyle 1000 False (1 / 5) 0) (FontRef 8) 65536 [(2, 0, 0)]]])
                    { docFonts = Map.fromList [(FontRef 7, font), (FontRef 8, font)]
                    }
                pdf = writePdfWithImageDigests Map.empty doc
            assertBool "F1" ("/F1 " `BS.isInfixOf` pdf)
            assertBool "F2" ("/F2 " `BS.isInfixOf` pdf)
            countOf "/Type /FontDescriptor" pdf @?= 2
        ],
      testProperty "any page content is written with consistent xref" $ property $ do
        marks <- forAll (Gen.list (Range.linear 0 20) mark)
        assert (xrefConsistent (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page marks]))),
      testCase "PDF/X-4: output intent, XMP version, Trapped, boxes, embedded fonts, nothing forbidden (ADR 0002, root ADR 0495 I3)" $ do
        let px = PdfX "fake-japan-color-profile" "JC200103" ["山田 太郎"] [] Nothing
            pdf = writePdfWithImageDigests Map.empty (sample tinyJpeg) {docPdfX = Just px}
        BS.take 9 pdf @?= "%PDF-1.6\n"
        assertBool "output intent" ("/S /GTS_PDFX" `BS.isInfixOf` pdf && "/DestOutputProfile" `BS.isInfixOf` pdf)
        assertBool "condition" ("/OutputConditionIdentifier (JC200103)" `BS.isInfixOf` pdf)
        assertBool "xmp version" ("<pdfxid:GTS_PDFXVersion>PDF/X-4</pdfxid:GTS_PDFXVersion>" `BS.isInfixOf` pdf)
        assertBool "trapped" ("/Trapped /False" `BS.isInfixOf` pdf && "<pdf:Trapped>False</pdf:Trapped>" `BS.isInfixOf` pdf)
        countOf "/TrimBox" pdf @?= length (docPages (sample tinyJpeg))
        -- every font descriptor points at an embedded font program
        countOf "/FontFile2 " pdf + countOf "/FontFile3 " pdf @?= countOf "/Type /FontDescriptor" pdf
        assertBool "no forbidden entries" (not (any (`BS.isInfixOf` pdf) ["/Encrypt", "/JavaScript", "/JS ", "/URI", "/Launch", "/GoToR"]))
        assertBool "xref" (xrefConsistent pdf)
        -- the same checks as golem preflight (golem-cli ADR 0006)
        let objects = documentObjects (sample tinyJpeg) {docPdfX = Just px}
            findings = verify objects
        -- the fake output profile and the fake profile of the JPEG are violations of the fixture
        map x4Rule findings @?= ["output-profile-icc", "print-icc-profile"]
        verifyPdf pdf @?= findings
        -- the output intent Golem wrote before golem-pdf ADR 0018, built back, is found
        map x4Rule (verify (X4OutputSpec.withOldViolations objects)) @?= ["output-condition-info", "output-profile-icc", "print-icc-profile"]
        boxProblems tinyJpeg [inPoints (Rect 0 0 10 10, Rect 0 0 10 10, Rect (-1) 0 10 10)] @?= [1],
      testCase "the page box check: each edge of the TrimBox and the BleedBox, and boxes that meet (ADR 0002, root ADR 0495 I3)" $ do
        let media = Rect 0 0 100 100
            ok = (media, Rect 10 10 80 80, Rect 5 5 90 90)
        boxProblems tinyJpeg (map inPoints [ok, (media, media, media)]) @?= []
        -- the TrimBox past each edge of the BleedBox, then the BleedBox past each edge of the MediaBox
        boxProblems
          tinyJpeg
          ( map
              inPoints
              [ ok,
                (media, Rect 4 10 80 80, Rect 5 5 90 90),
                (media, Rect 10 4 80 80, Rect 5 5 90 90),
                (media, Rect 10 10 86 80, Rect 5 5 90 90),
                (media, Rect 10 10 80 86, Rect 5 5 90 90),
                (media, Rect 10 10 80 80, Rect (-1) 5 90 90),
                (media, Rect 10 10 80 80, Rect 5 (-1) 90 90),
                (media, Rect 10 10 80 80, Rect 5 5 96 90),
                (media, Rect 10 10 80 80, Rect 5 5 90 96)
              ]
          )
          @?= [2 .. 9],
      testCase "uuidText writes every byte as two hex digits in the 8-4-4-4-12 form" $
        uuidText (BS.pack [0 .. 15]) @?= "00010203-0405-0607-0809-0a0b0c0d0e0f",
      testGroup "X4.verify (golem-pdf ADR 0016)" verifyTests,
      X4ConformanceSpec.conformanceTests,
      X4OutputSpec.x4OutputTests,
      testGroup "crop marks and bleed (ADR 0004)" (marksTests tinyJpeg),
      FoldMarksSpec.foldMarksTests,
      testGroup "Producer (ADR 0005)" (producerTests tinyJpeg),
      testGroup "link annotations (docs/adr ADR 0182)" (linkTests tinyJpeg),
      testGroup "links inside the document and the outline (docs/adr/0267)" (insideTests tinyJpeg),
      testGroup "pages in parallel (docs/adr ADR 0252)" (parallelTests tinyJpeg),
      ImageSpec.tests,
      ImportSpec.tests,
      VersionSpec.tests,
      SecuritySpec.tests,
      x4ValidateTests,
      x4FixtureTests,
      x4ExpectationTests,
      UuidSpec.tests,
      HexSpec.tests,
      glyphBufTests,
      DrawingSpec.tests,
      FormMatrixSpec.tests,
      HorizontalScalingSpec.tests,
      PaintAreaSpec.tests,
      SplitSpec.tests,
      PaintSpec.tests,
      ReplaceSpec.tests,
      testGroup "exact widths and vertical metrics (golem-pdf ADR 0019)" (metricTests tinyJpeg),
      testGroup
        "CIDSystemInfo (ADR 0006)"
        [ testCase "the CIDFont carries the ROS of the font" $ do
            let doc = (sample tinyJpeg) {docFonts = Map.fromList [(FontRef 7, font {fontProgram = CffProgram "not really a font", fontCidSystemInfo = ("Adobe", "Japan1", 7)})]}
                pdf = writePdfWithImageDigests Map.empty doc
            assertBool "Japan1" ("/CIDSystemInfo << /Ordering (Japan1) /Registry (Adobe) /Supplement 7 >>" `BS.isInfixOf` pdf)
            assertBool "no Identity" (not ("/Ordering (Identity)" `BS.isInfixOf` pdf))
            assertBool "xref" (xrefConsistent pdf),
          testCase "Adobe-Identity-0 is written as before" $
            assertBool "Identity" ("/CIDSystemInfo << /Ordering (Identity) /Registry (Adobe) /Supplement 0 >>" `BS.isInfixOf` writePdfWithImageDigests Map.empty (sample tinyJpeg))
        ],
      testGroup "PDF/A-2a and PDF/UA-1 (docs/adr ADR 0183)" (conformanceTests tinyJpeg),
      testGroup "page labels (docs/adr/0260)" (pageLabelTests tinyJpeg),
      testGroup "the PDF for the screen (root ADR 0431)" (screenTests tinyJpeg),
      goldenVsString "XMP packet of PDF/A-2a and PDF/UA-1 (docs/adr ADR 0183)" "test/golden/xmp-pdfa-pdfua.xml" $
        pure (BL.fromStrict (xmpPacket (Just (PdfX "" "JC200103" ["山田 太郎"] [] (Just PdfA2a))) (Just PdfUa1) "見本 & <題>" testProducer (2026, 10, 11) (documentId "urn:uuid:11111111-2222-4333-8444-555555555555") (instanceId ["a"]))),
      goldenVsString "XMP packet of PDF/A-2a (docs/adr ADR 0183)" "test/golden/xmp-pdfa.xml" $
        pure (BL.fromStrict (xmpPacket (Just (PdfX "" "JC200103" ["山田 太郎"] [] (Just PdfA2a))) Nothing "見本 & <題>" testProducer (2026, 10, 11) (documentId "urn:uuid:11111111-2222-4333-8444-555555555555") (instanceId ["a"]))),
      goldenVsString "XMP packet of PDF/UA-1 without an output intent (docs/adr ADR 0183)" "test/golden/xmp-pdfua.xml" $
        pure (BL.fromStrict (xmpPacket Nothing (Just PdfUa1) "見本 & <題>" testProducer (2026, 10, 11) (documentId "urn:uuid:11111111-2222-4333-8444-555555555555") (instanceId ["a"]))),
      goldenVsString "XMP packet" "test/golden/xmp.xml" $
        pure (BL.fromStrict (xmpPacket (Just (PdfX "" "JC200103" ["山田 太郎"] [] Nothing)) Nothing "見本 & <題>" testProducer (2026, 10, 11) (documentId "urn:uuid:11111111-2222-4333-8444-555555555555") (instanceId ["a"]))),
      needsTool "qpdf" (findExecutable "qpdf") $ \qpdf ->
        testCase "qpdf --check accepts the output" $ do
          exe <- qpdf
          withSystemTempDirectory "golem-pdf" $ \dir -> do
            let path = dir </> "sample.pdf"
            BS.writeFile path (writePdfWithImageDigests Map.empty (sample tinyJpeg))
            (code, out, err) <- readProcessWithExitCode exe ["--check", path] ""
            assertEqual (out <> err) ExitSuccess code
    ]
  where
    sp = Sp <$> Gen.integral (Range.linearFrom 0 (-1000000) 100000000)
    -- translated marks nest other marks (ADR 0004)
    mark =
      Gen.recursive
        Gen.choice
        [ GlyphRun (FontRef 7) <$> sp <*> Gen.list (Range.linear 0 5) ((,,) <$> Gen.int (Range.linear 0 3) <*> sp <*> sp),
          Rule <$> (Rect <$> sp <*> sp <*> sp <*> sp),
          SetColor <$> (Swatch <$> pct <*> pct <*> pct <*> pct),
          RegistrationRules <$> Gen.list (Range.linear 0 3) (Rect <$> sp <*> sp <*> sp <*> sp)
        ]
        [Translated <$> sp <*> sp <*> Gen.list (Range.linear 0 3) mark]
    pct = Gen.int (Range.linear 0 100)

{- | The widths and the vertical metrics written exactly (golem-pdf ADR
0019), and the glyphs of a vertical font drawn where the marks put them at
the nominal position vector (500, 880).
-}
metricTests :: ByteString -> [TestTree]
metricTests tinyJpeg =
  [ testCase "golem-pdf ADR 0019 I4, I7: W writes 1000/unitsPerEm of an advance exactly, an integer as an integer" $ do
      let f = font {fontWidths = [(1, 1229 * 1000 / 2048), (2, 600 * 1000 / 1000), (3, 1 * 1000 / 2048)]}
          -- a font is written when a page draws with it
          pdf = readable (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [GlyphRun (FontRef 7) (10 * 65536) [(1, 0, 0)]]]) {docFonts = Map.fromList [(FontRef 7, f)]})
      assertBool (show (BS.take 80 (snd (BS.breakSubstring "/W [" pdf)))) ("/W [1 [600.09765625] 2 [600] 3 [0.48828125]]" `BS.isInfixOf` pdf),
    testCase "golem-pdf ADR 0019 I4: a width that is not a terminating decimal is rounded to six decimals, half to even, without trailing zeros" $ do
      let f = font {fontWidths = [(1, 1 * 1000 / 1536), (2, 2 * 1000 / 3), (3, 1 / 3), (4, 1 / 240)]}
          -- a font is written when a page draws with it
          pdf = readable (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [GlyphRun (FontRef 7) (10 * 65536) [(1, 0, 0)]]]) {docFonts = Map.fromList [(FontRef 7, f)]})
      -- 0.6510416…, 666.666…, 0.333…, 0.0041666… (to six decimals 0.004167)
      assertBool (show (BS.take 80 (snd (BS.breakSubstring "/W [" pdf)))) ("/W [1 [0.651042] 2 [666.666667] 3 [0.333333] 4 [0.004167]]" `BS.isInfixOf` pdf),
    testCase "golem-pdf ADR 0019 I6: W2 and DW2 are written as given, exactly" $ do
      let f = font {fontVertical = True, fontVerticalMetrics = [(1, (-1000, 250, 880)), (2, (negate (1229 * 1000 / 2048), 300.5, 1 * 1000 / 1536))], fontDefaultVertical = (868, -1024)}
          -- a font is written when a page draws with it
          pdf = readable (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [GlyphRun (FontRef 7) (10 * 65536) [(1, 0, 0)]]]) {docFonts = Map.fromList [(FontRef 7, f)]})
      assertBool (show (BS.take 80 (snd (BS.breakSubstring "/DW2" pdf)))) ("/DW2 [868 -1024]" `BS.isInfixOf` pdf)
      assertBool (show (BS.take 80 (snd (BS.breakSubstring "/W2" pdf)))) ("/W2 [1 1 -1000 250 880 2 2 -600.09765625 300.5 0.651042]" `BS.isInfixOf` pdf),
    testCase "golem-pdf ADR 0019 I6: a glyph of a vertical font moves by the difference of its position vector from (500, 880)" $ do
      -- at 10 pt, (250, 900) is 2.5 pt left and 0.2 pt up of (500, 880)
      let f = font {fontVertical = True, fontVerticalMetrics = [(1, (-1000, 250, 900)), (2, (-1000, 500, 880))]}
          run m = writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [m]]) {docFonts = Map.fromList [(FontRef 7, f)]}
          stream m = BS.concat (inflated (run m))
          ten = 10 * 65536
      assertBool "upright" ("1 0 0 1 97.5 700.2 Tm <0001> Tj" `BS.isInfixOf` stream (GlyphRun (FontRef 7) ten [(1, 100 * 65536, 700 * 65536)]))
      assertBool "the nominal vector stays" ("1 0 0 1 100 700 Tm <0002> Tj" `BS.isInfixOf` stream (GlyphRun (FontRef 7) ten [(2, 100 * 65536, 700 * 65536)]))
      -- horizontal scaling of 50%: the x of the vector is halved
      assertBool "scaled" ("1 0 0 1 98.75 700.2 Tm <0001> Tj" `BS.isInfixOf` stream (ScaledGlyphRun (FontRef 7) ten 500 [(1, 100 * 65536, 700 * 65536)]))
      -- the text matrix 0 -1 1 0 turns (-2.5, 0.2) to (0.2, 2.5)
      assertBool "turned" ("0 -1 1 0 100.2 702.5 Tm <0001> Tj" `BS.isInfixOf` stream (RotatedGlyphRun (FontRef 7) ten [(1, 100 * 65536, 700 * 65536)]))
      -- a horizontal font does not move
      let h = font {fontVerticalMetrics = [(1, (-1000, 250, 900))]}
          horizontal = BS.concat (inflated (writePdfWithImageDigests Map.empty (documentWith tinyJpeg [page [GlyphRun (FontRef 7) ten [(1, 100 * 65536, 700 * 65536)]]]) {docFonts = Map.fromList [(FontRef 7, h)]}))
      assertBool "horizontal" ("1 0 0 1 100 700 Tm <0001> Tj" `BS.isInfixOf` horizontal)
  ]
  where
    -- the bytes of a PDF with its streams inflated after them, for the dictionaries in object streams
    readable pdf = pdf <> BS.concat (inflated pdf)
    inflated pdf = case BS.breakSubstring "stream\n" pdf of
      (_, rest) | BS.null rest -> []
      (_, rest) ->
        let body = BS.drop 7 rest
            (content, rest') = BS.breakSubstring "\nendstream" body
         in [BL.toStrict (Z.decompress (BL.fromStrict content)) | BS.take 1 content == "\x78"] <> inflated rest'
