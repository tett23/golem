-- | The output intents, the sRGB profile and the font streams of a PDF/X-4 PDF (golem-pdf ADR 0018).
module X4OutputSpec (x4OutputTests, withOldViolations) where

import Codec.Compression.Zlib qualified as Z
import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

x4OutputTests :: TestTree
x4OutputTests =
  testGroup
    "golem-pdf ADR 0018: the output of PDF/X-4 passes its own checks"
    [ testCase "golem-pdf ADR 0018 I1: the built-in sRGB profile is v4.2 and its other bytes are those of before" $ do
        BS.unpack (BS.take 4 (BS.drop 8 srgbProfile)) @?= [0x04, 0x20, 0, 0]
        -- with the version of before (4.3), the bytes are those of before
        let before = BS.take 8 srgbProfile <> BS.pack [0x04, 0x30, 0, 0] <> BS.drop 12 srgbProfile
        BS.length before @?= 628
        hexOf (sha256 before) @?= "1a925edf2dd3e76c675bd5a32e5118dfd643ddb062c3509178946ca291f167d5",
      testCase "golem-pdf ADR 0018 I1: the sRGB profile written for a drawing is v4.2" $
        forM_ [Nothing, Just ("JC200103", cmyk)] $ \px -> do
          let objs = pdfObjects (documentObjects (drawingDoc px))
              profiles = [inflate b | OStream d b <- objs, lookup "N" d == Just (OInt 3)]
          profiles @?= [srgbProfile]
          map (BS.unpack . BS.take 4 . BS.drop 8) profiles @?= [[0x04, 0x20, 0, 0]],
      testCase "golem-pdf ADR 0018 I2: an output intent of a registered condition has the RegistryName of the ICC and no Info" $
        forM_ pdfAs $ \pdfA -> do
          let intents = intentsOf (fontDoc [] (Just (registered, cmyk)) pdfA)
          length intents @?= maybe 1 (const 2) pdfA
          forM_ intents $ \intent -> do
            lookup "RegistryName" intent @?= Just (OStr "http://www.color.org")
            lookup "Info" intent @?= Nothing,
      testCase "golem-pdf ADR 0018 I3: an output intent of an unregistered condition has no RegistryName and has Info" $
        forM_ [(c, pdfA) | c <- unregistered, pdfA <- pdfAs] $ \(condition, pdfA) -> do
          let intents = intentsOf (fontDoc [] (Just (condition, cmyk)) pdfA)
          length intents @?= maybe 1 (const 2) pdfA
          forM_ intents $ \intent -> do
            lookup "RegistryName" intent @?= Nothing
            assertBool (show intent) (lookup "Info" intent /= Nothing),
      testCase "golem-pdf ADR 0018 I4: the identifier, OutputCondition and Info are the text strings of the table" $
        forM_ [(c, pdfA) | c <- registered : unregistered, pdfA <- pdfAs] $ \(condition, pdfA) -> do
          let intents = intentsOf (fontDoc [] (Just (condition, cmyk)) pdfA)
              (outputCondition, info) =
                if condition == registered then (Just "Japan Color 2001 Coated", Nothing) else (Just condition, Just condition)
          forM_ intents $ \intent -> do
            (lookup "OutputConditionIdentifier" intent >>= textOf) @?= Just condition
            (lookup "OutputCondition" intent >>= textOf) @?= outputCondition
            (lookup "Info" intent >>= textOf) @?= info
            -- ASCII is a literal string, the rest UTF-16BE with the byte order mark
            forM_ [v | k <- ["OutputConditionIdentifier", "OutputCondition", "Info"], Just v <- [lookup k intent]] $ \v ->
              if T.all (\c -> c >= ' ' && c <= '~') condition
                then assertBool (show v) (isLiteral v)
                else assertBool (show v) (isUtf16 v)
          -- the intents of PDF/X and PDF/A differ only in S
          length (nubOn (filter ((/= "S") . fst)) intents) @?= 1,
      testCase "golem-pdf ADR 0018 I5: every FontFile2 has Length1, the length of its program before compression; FontFile3 has none" $ do
        serif <- BS.readFile "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf"
        -- a TrueType font with the hinting tables cvt, prep and fpgm
        andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
        let fonts =
              [ (FontRef 1, trueType "ABCDEF+SourceSerif" serif False),
                (FontRef 2, trueType "ABCDEG+Andika" andika False),
                (FontRef 3, (trueType "ABCDEH+SourceSerifVertical" serif True) {fontCidSystemInfo = ("Adobe", "Japan1", 6)}),
                (FontRef 4, (trueType "ABCDEI+Cff" "not really a CFF table" False) {fontProgram = CffProgram "not really a CFF table"})
              ]
            objs = pdfObjects (documentObjects (fontDoc fonts (Just (registered, cmyk)) Nothing))
            obj n = objs !! (fromIntegral n - 1)
            descriptors = [d | ODict d <- objs, lookup "Type" d == Just (OName "FontDescriptor")]
            programOf d key = [(name, obj n) | Just (OName name) <- [lookup "FontName" d], Just (ORef n) <- [lookup key d]]
            twos = concatMap (`programOf` "FontFile2") descriptors
            threes = concatMap (`programOf` "FontFile3") descriptors
        -- the three TrueType fonts and the carrier of the outlined text
        map fst twos @?= ["ABCDEF+SourceSerif", "ABCDEG+Andika", "ABCDEH+SourceSerifVertical", "GolemTextCarrier"]
        forM_ twos $ \(name, program) -> case program of
          OStream d bytes -> do
            lookup "Length1" d @?= Just (OInt (fromIntegral (BS.length (inflate bytes))))
            forM_ [p | (FontRef _, f) <- fonts, fontName f == name, TrueTypeProgram p <- [fontProgram f]] $ \p ->
              inflate bytes @?= p
          other -> assertFailure (T.unpack name <> ": " <> show other)
        map fst threes @?= ["ABCDEI+Cff"]
        forM_ threes $ \(_, program) -> case program of
          OStream d _ -> lookup "Length1" d @?= Nothing
          other -> assertFailure (show other),
      testCase "golem-pdf ADR 0018 I6: neither print-icc-profile nor output-condition-info for the conditions of the table" $ do
        profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
        forM_ [(c, pdfA) | c <- registered : unregistered, pdfA <- pdfAs] $ \(condition, pdfA) -> do
          let docs = [fontDoc [] (Just (condition, profile)) pdfA, (drawingDoc (Just (condition, profile))) {docPdfX = Just (pdfX condition profile pdfA)}]
          forM_ docs $ \d ->
            [x4Rule p | p <- verify (documentObjects d), x4Rule p `elem` ["print-icc-profile", "output-condition-info"]] @?= []
    ]
  where
    registered = "JC200103"
    unregistered = ["golem-test-cmyk", "日本の印刷条件"]
    pdfAs = [Nothing, Just PdfA2a]
    cmyk = "fake-cmyk-profile"
    nubOn f = Map.keys . Map.fromList . map (\x -> (show (f x), ()))

{- | The objects with the two violations Golem wrote before golem-pdf ADR
0018, built back: output intents without RegistryName and Info, and the
built-in sRGB profile marked v4.3. The tests of the detection of
golem-pdf ADR 0016 make their violations with it.
-}
withOldViolations :: PdfObjects -> PdfObjects
withOldViolations objs = objs {pdfObjects = map change (pdfObjects objs)}
  where
    change = \case
      ODict d | lookup "Type" d == Just (OName "Catalog") -> ODict [(k, if k == "OutputIntents" then intents v else v) | (k, v) <- d]
      OStream d b | lookup "N" d == Just (OInt 3), lookup "Filter" d == Just (OName "FlateDecode"), inflate b == srgbProfile -> OStream [("N", OInt 3)] v43
      o -> o
    intents = \case
      OArr xs -> OArr [ODict [e | e@(k, _) <- i, k `notElem` ["RegistryName", "Info"]] | ODict i <- xs]
      o -> o
    v43 = BS.take 8 srgbProfile <> BS.pack [0x04, 0x30, 0, 0] <> BS.drop 12 srgbProfile

hexOf :: ByteString -> String
hexOf = concatMap (printf "%02x") . BS.unpack

inflate :: ByteString -> ByteString
inflate = BL.toStrict . Z.decompress . BL.fromStrict

-- | A PDF text string, read without the writer: printable ASCII, or UTF-16BE after the byte order mark.
textOf :: ObjOf Int -> Maybe Text
textOf = \case
  OStr b | BS.all (\w -> w >= 0x20 && w <= 0x7E) b -> Just (TE.decodeLatin1 b)
  OStr b -> utf16 b
  OHex b -> utf16 b
  _ -> Nothing
  where
    utf16 b = TE.decodeUtf16BE <$> BS.stripPrefix "\xfe\xff" b

isLiteral :: ObjOf Int -> Bool
isLiteral = \case
  OStr _ -> True
  _ -> False

isUtf16 :: ObjOf Int -> Bool
isUtf16 = \case
  OHex b -> "\xfe\xff" `BS.isPrefixOf` b
  OStr b -> "\xfe\xff" `BS.isPrefixOf` b
  _ -> False

-- | The dictionaries of the output intents of the catalog, in order.
intentsOf :: Document -> [[(Text, ObjOf Int)]]
intentsOf d =
  let objs = pdfObjects (documentObjects d)
      resolve = \case
        ORef n -> objs !! (n - 1)
        o -> o
   in case objs of
        ODict catalog : _ -> [i | Just (OArr xs) <- [resolve <$> lookup "OutputIntents" catalog], x <- xs, ODict i <- [resolve x]]
        _ -> []

pdfX :: Text -> ByteString -> Maybe PdfALevel -> PdfX
pdfX condition profile pdfA = PdfX profile condition [] [] pdfA

trueType :: Text -> ByteString -> Bool -> Font
trueType name program vertical =
  Font name (TrueTypeProgram program) vertical [(1, 500)] [] (880, -1000) 880 (-120) 700 80 (0, -120, 1000, 880) 0 [(1, "A")] ("Adobe", "Identity", 0)

a4 :: Rect
a4 = Rect 0 0 (595 * 65536) (842 * 65536)

-- | A page with a run of each font, and a text drawn as outlines, which brings the carrier font.
fontDoc :: [(FontRef, Font)] -> Maybe (Text, ByteString) -> Maybe PdfALevel -> Document
fontDoc fonts px pdfA =
  let runs = [GlyphRun f (10 * 65536) [(1, 72 * 65536, 700 * 65536)] | (f, _) <- fonts]
      outlined = OutlineCluster OutlineHorizontal (Rect 0 0 65536 65536) "字" []
   in (base [Page a4 a4 a4 [Tagged (LeafId [0]) (runs <> [outlined])] []])
        { docFonts = Map.fromList fonts,
          docPdfX = fmap (\(c, p) -> pdfX c p pdfA) px
        }

-- | A page with a drawing, which brings the sRGB profile.
drawingDoc :: Maybe (Text, ByteString) -> Document
drawingDoc px =
  (base [Page a4 a4 a4 [Tagged (LeafId [0]) [Form (FormRef 1) (Rect 0 0 65536 65536)]] []])
    { docForms = Map.fromList [(FormRef 1, DrawnForm (Drawing (1, 1) [] [1, 0, 0, 1, 0, 0]))],
      docPdfX = fmap (\(c, p) -> pdfX c p Nothing) px
    }

base :: [Page] -> Document
base ps =
  Document
    { docPages = ps,
      docFonts = Map.empty,
      docImages = Map.empty,
      docForms = Map.empty,
      docTitle = "見本",
      docDate = (2026, 12, 8),
      docId = documentId "urn:uuid:11111111-2222-4333-8444-555555555555",
      docInstanceId = instanceId ["source", "manifest"],
      docProducer = "Golem 0.0.0-test",
      docPdfX = Nothing,
      docLang = "ja",
      docPdfUa = Nothing,
      docStructure = structElem SDocument [KidLeaf (LeafId [0])],
      docPageLabels = [],
      docOutline = [],
      docScreen = False
    }
