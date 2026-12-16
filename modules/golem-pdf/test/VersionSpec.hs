-- | Opt-in PDF 2.0 (root ADR 0686).
module VersionSpec (tests) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import ImportSpec (classicPdf, stream)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "selecting PDF 2.0"
    [ testCase "root ADR 0686 I1: explicit legacy versions preserve legacy bytes" $ do
        let plain = book False
            screen = book True
            profiles = plain {docPdfX = Just (PdfX "profile" "JP" ["既存"] [] (Just PdfA2a)), docPdfUa = Just PdfUa1}
        writePdfWithVersion Pdf16 (["unused"], []) Map.empty plain @?= writePdfWithImageDigests Map.empty plain
        writePdfWithVersion Pdf17 (["unused"], []) Map.empty screen @?= writePdfWithImageDigests Map.empty screen
        writePdfWithVersion Pdf16 ([], ["unused"]) Map.empty profiles @?= writePdfWithImageDigests Map.empty profiles,
      testCase "root ADR 0686 I2: final objects contain PDF 2.0 XMP and two identical initial IDs" $ do
        let input = book False
            output = writePdfWithVersion Pdf20 (["山田&", "Lin"], ["編集"]) Map.empty input
        (_, _, packet) <- either assertFailure pure (inspect20 output)
        mapM_
          (\part -> assertBool (show part) (TE.encodeUtf8 part `BS.isInfixOf` packet))
          [ "<rdf:li xml:lang=\"x-default\">題 &amp; &lt;字&gt;</rdf:li>",
            "<dc:creator><rdf:Seq><rdf:li>山田&amp;</rdf:li><rdf:li>Lin</rdf:li></rdf:Seq></dc:creator>",
            "<dc:contributor><rdf:Bag><rdf:li>編集</rdf:li></rdf:Bag></dc:contributor>",
            "<xmp:CreateDate>2026-12-13T00:00:00Z</xmp:CreateDate>",
            "<pdf:Producer>Golem &amp; test</pdf:Producer>",
            "<xmpMM:DocumentID>uuid:" <> uuidText (docId input) <> "</xmpMM:DocumentID>",
            "<xmpMM:InstanceID>uuid:" <> uuidText (docInstanceId input) <> "</xmpMM:InstanceID>"
          ]
        assertBool "valid UTF-8" (either (const False) (const True) (TE.decodeUtf8' packet))
        assertBool "no conformance declaration" (not (any (`BS.isInfixOf` packet) ["pdfxid:", "pdfaid:", "pdfuaid:"])),
      testCase "root ADR 0686 I2: changing just the header does not produce these PDF 2.0 objects" $
        case inspect20 (pdf20Header (writePdfWithImageDigests Map.empty (book False))) of
          Left _ -> pure ()
          Right _ -> assertFailure "accepted legacy objects with a PDF 2.0 header",
      testCase "root ADR 0686 I4: the target keeps its page boxes, content bytes and link structure" $
        mapM_ checkGeometry [False, True],
      testCase "root ADR 0686 A3: clips a version-2.0 figure declared by the header or catalog" $ do
        let modern = pdf20Header (figure "" "")
            upgraded = figure "/Version /2.0" ""
        mapM_
          ( \pdf -> do
              placed <- either (assertFailure . show) pure (importPage 1 pdf)
              ipBox placed @?= (10, 20, 110, 80)
              ipSize placed @?= (60, 100)
              ipRotate placed @?= 90
              ipContent placed @?= "0 0 50 50 re f"
          )
          [modern, upgraded],
      testCase "root ADR 0686 A3: refuses page output intents for the effective PDF 2.0 version" $ do
        let intents = "/OutputIntents [<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (Test) >>]"
            isRefused pdf = case importPage 1 pdf of
              Left problem -> assertBool (show problem) ("OutputIntents" `BS.isInfixOf` TE.encodeUtf8 (importErrorText problem))
              Right _ -> assertFailure "a page output intent was lost while importing the figure"
        isRefused (figure "/Version /2.0" intents)
        isRefused (figure "/Version 5 0 R" intents)
        isRefused (pdf20Header (figure "/Version /1.7" intents))
        assertBool "keep old import handling" (either (const False) (const True) (importPage 1 (figure "" intents)))
    ]

pdf20Header :: ByteString -> ByteString
pdf20Header source = "%PDF-2.0" <> BS.drop 8 source

figure :: ByteString -> ByteString -> ByteString
figure version extra =
  classicPdf
    ""
    [ (1, "<< /Type /Catalog /Pages 2 0 R " <> version <> " >>"),
      (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
      (3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 120 120] /CropBox [10 20 110 80] /Rotate 90 /Resources <<>> /Contents 4 0 R " <> extra <> " >>"),
      (4, stream "" "0 0 50 50 re f"),
      (5, "/2.0")
    ]

inspect20 :: ByteString -> Either String (IntMap.IntMap Obj, [(T.Text, Obj)], ByteString)
inspect20 bytes = do
  require (BS.isPrefixOf "%PDF-2.0\n" bytes) "header"
  (objects, trailer) <- either (Left . show) Right (readInspectionObjects bytes)
  trailerKeys <- asDict trailer
  require (isNothing (lookup "Info" trailerKeys)) "Info"
  case lookup "ID" trailerKeys of
    Just (OArr [OStr a, OStr b]) -> require (a == b && a == docInstanceId (book False)) "initial ID"
    _ -> Left "missing initial ID"
  catalog <- object objects (lookup "Root" trailerKeys) >>= asDict
  require (isNothing (lookup "Version" catalog)) "catalog version override"
  packet <-
    object objects (lookup "Metadata" catalog) >>= \case
      OStream keys xml | lookup "Type" keys == Just (OName "Metadata"), lookup "Subtype" keys == Just (OName "XML") -> Right xml
      x -> Left (show x)
  pure (objects, catalog, packet)

checkGeometry :: Bool -> IO ()
checkGeometry onScreen = do
  let input = book onScreen
      after = writePdfWithVersion Pdf20 ([], []) Map.empty input
  (beforeObjects, _) <- either (assertFailure . show) pure (readInspectionObjects (writePdfWithImageDigests Map.empty input))
  (afterObjects, catalog, _) <- either assertFailure pure (inspect20 after)
  beforePage <- either assertFailure pure (object beforeObjects (Just (ORef 3)) >>= asDict)
  afterPage <- either assertFailure pure (object afterObjects (Just (ORef 3)) >>= asDict)
  let keys = ["MediaBox", "BleedBox", "TrimBox", "StructParents"]
  map (`lookup` afterPage) keys @?= map (`lookup` beforePage) keys
  IntMap.lookup 4 afterObjects @?= IntMap.lookup 4 beforeObjects
  annotation <- case lookup "Annots" afterPage of
    Just (OArr [ref]) -> either assertFailure pure (object afterObjects (Just ref) >>= asDict)
    x -> assertFailure (show x)
  lookup "Subtype" annotation @?= Just (OName "Link")
  lookup "StructParent" annotation @?= Just (OInt 1)
  tree <- either assertFailure pure (object afterObjects (lookup "StructTreeRoot" catalog) >>= asDict)
  lookup "Namespaces" tree @?= Nothing
  lookup "RoleMap" tree @?= Nothing
  assertBool "structure tree has a parent tree" (isJust (lookup "ParentTree" tree))
  assertBool "the link element and MCID are written" (all (`BS.isInfixOf` after) ["/S /Link", "/K [0", "/Alt"])

require :: Bool -> String -> Either String ()
require True _ = Right ()
require False problem = Left problem

asDict :: Obj -> Either String [(T.Text, Obj)]
asDict (ODict keys) = Right keys
asDict x = Left (show x)

object :: IntMap.IntMap Obj -> Maybe Obj -> Either String Obj
object objects (Just (ORef n)) = maybe (Left (show n)) Right (IntMap.lookup n objects)
object _ x = Left (show x)

book :: Bool -> Document
book onScreen =
  Document
    { docPages =
        [ Page
            (Rect 0 0 655360 655360)
            (Rect 65536 65536 524288 524288)
            (Rect 32768 32768 589824 589824)
            [Tagged leaf [ActualText "文" [Rule rect]]]
            [LinkAnnotation rect (UriAction "https://example.test/") (Just annot) (Just "リンク")]
        ],
      docFonts = Map.empty,
      docImages = Map.empty,
      docForms = Map.empty,
      docTitle = "題 & <字>",
      docDate = (2026, 12, 13),
      docId = documentId "urn:uuid:11111111-2222-4333-8444-555555555555",
      docInstanceId = instanceId ["fixture", "instance"],
      docProducer = "Golem & test",
      docPdfX = Nothing,
      docLang = "ja",
      docPdfUa = Nothing,
      docStructure = structElem SDocument [KidElem ((structElem SLink [KidLeaf leaf, KidAnnot annot]) {seAlt = Just "リンク"})],
      docPageLabels = [],
      docOutline = [],
      docScreen = onScreen
    }
  where
    rect = Rect 65536 65536 65536 65536
    leaf = LeafId [0]
    annot = AnnotId [0]
