{- | Replacing pages of a finished PDF (root ADR 0799). The PDFs are small
files written here: a book of pages that share a font, each with a content
stream and an image of its own.
-}
module ReplaceSpec (tests) where

import Control.Monad (void)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Either (isLeft)
import Data.List (isInfixOf, sort, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf (ImportError (..), PdfALevel (..), PdfUaPart (..), PdfX (..), sha256, verifyPdf, x4Detail, x4Page, x4Rule, xmpPacket)
import Golem.Pdf.Replace
import ImportSpec (updated, xrefStreamPdf)
import StructureReader
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)
import X4Pdf (Pdf (..), fakeCmykProfile, minimalXmp, render, stream)

-- ------------------------------------------------------------------ the books

data Book = Book
  { bkPages :: ![Leaf],
    bkCatalog :: !ByteString,
    bkTrailer :: !ByteString,
    bkIntent :: !(Maybe ByteString),
    bkXmp :: !ByteString,
    -- | objects after those of the pages
    bkExtra :: ![ByteString]
  }

data Leaf = Leaf
  { lfBoxes :: !ByteString,
    lfEntries :: !ByteString,
    lfResources :: !ByteString,
    lfContent :: !ByteString
  }

book :: Int -> Book
book n = Book (map leaf [1 .. n]) "" "/ID [<00112233445566778899aabbccddeeff> <00112233445566778899aabbccddeeff>]" (Just fakeCmykProfile) minimalXmp []

boxes :: ByteString
boxes = "/MediaBox [0 0 200 300] /BleedBox [10 10 190 290] /TrimBox [20 20 180 280]"

leaf :: Int -> Leaf
leaf i = Leaf boxes "" "" ("BT /F1 10 Tf 30 40 Td (page " <> number i <> ") Tj ET /Im1 Do")

number :: Int -> ByteString
number = BC.pack . show

-- | The number of the object of page i; its content and its image follow.
pageObject :: Int -> Int
pageObject i = 9 + 3 * (i - 1)

ref :: Int -> ByteString
ref n = number n <> " 0 R"

-- | The number of the first object of 'bkExtra'.
extraObject :: Book -> Int
extraObject b = pageObject (length (bkPages b) + 1)

imageBytes :: Int -> ByteString
imageBytes i = BS.pack [fromIntegral i, 255, 0, 13]

bodies :: Book -> [ByteString]
bodies b =
  [ "<< /Type /Catalog /Pages 2 0 R /Metadata 3 0 R " <> (if isJust (bkIntent b) then "/OutputIntents [4 0 R] " else "") <> bkCatalog b <> " >>",
    "<< /Type /Pages /Kids [" <> BC.unwords [ref (pageObject i) | i <- [1 .. length (bkPages b)]] <> "] /Count " <> number (length (bkPages b)) <> " >>",
    stream "/Type /Metadata /Subtype /XML" (bkXmp b),
    "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /RegistryName (http://www.color.org) /DestOutputProfile 5 0 R >>",
    stream "/N 4" (fromMaybe fakeCmykProfile (bkIntent b)),
    "<< /Type /Font /Subtype /Type1 /BaseFont /ABCDEF+Mincho /FirstChar 0 /LastChar 0 /Widths [500] /FontDescriptor 7 0 R >>",
    "<< /Type /FontDescriptor /FontName /ABCDEF+Mincho /Flags 4 /FontFile 8 0 R >>",
    stream "" "font program"
  ]
    <> concat
      [ [ "<< /Type /Page /Parent 2 0 R " <> lfBoxes l <> " /Resources << /Font << /F1 6 0 R >> /XObject << /Im1 " <> ref (pageObject i + 2) <> " >> " <> lfResources l <> " >> /Contents " <> ref (pageObject i + 1) <> " " <> lfEntries l <> " >>",
          stream "" (lfContent l),
          stream "/Type /XObject /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 /ColorSpace /DeviceGray" (imageBytes i)
        ]
      | (i, l) <- zip [1 ..] (bkPages b)
      ]
    <> bkExtra b

written :: Book -> ByteString
written b = render (Pdf (bodies b) ("/Root 1 0 R " <> bkTrailer b))

onLeaf :: Int -> (Leaf -> Leaf) -> Book -> Book
onLeaf i f b = b {bkPages = [if j == i then f l else l | (j, l) <- zip [1 ..] (bkPages b)]}

-- | A page to put in, of a file of its own.
fix :: ByteString
fix = written (fixOf id)

fixOf :: (Leaf -> Leaf) -> Book
fixOf f = onLeaf 1 (f . (\l -> l {lfContent = "BT /F1 10 Tf 30 40 Td (repaired) Tj ET /Im1 Do"})) (book 1)

-- ------------------------------------------------------------------ reading the outcome

done :: Either [Refusal] Replaced -> IO Replaced
done = either (assertFailure . ("refused: " <>) . show) pure

refused :: Either [Refusal] Replaced -> IO [Refusal]
refused = either pure (const (assertFailure "replaced"))

entry :: ByteString -> PdfValue -> Maybe PdfValue
entry k = \case
  PdfDict kvs -> lookup k kvs
  _ -> Nothing

type Objects = Map.Map Int (PdfValue, Maybe ByteString)

follow :: Objects -> PdfValue -> PdfValue
follow objects = \case
  PdfRef n -> maybe (PdfAtom "null") fst (Map.lookup n objects)
  v -> v

at :: Objects -> ByteString -> PdfValue -> PdfValue
at objects k v = maybe (PdfAtom "null") (follow objects) (entry k v)

catalogOf :: ByteString -> Objects -> PdfValue
catalogOf pdf objects = at objects "/Root" (trailerOf pdf)

trailerOf :: ByteString -> PdfValue
trailerOf pdf = maybe (PdfAtom "null") fst (pdfValue (pdfTokens (BS.drop 7 (snd (BS.breakSubstring "trailer" pdf)))))

-- | The numbers and the dictionaries of the pages.
pagesOf :: ByteString -> [(Int, PdfValue)]
pagesOf pdf = case at objects "/Kids" (at objects "/Pages" (catalogOf pdf objects)) of
  PdfArray kids -> [(n, follow objects k) | k@(PdfRef n) <- kids]
  _ -> []
  where
    objects = pdfIndirect pdf

-- | The streams the content and the resources of a page reach, with their dictionaries.
streamsOf :: ByteString -> Int -> [(PdfValue, ByteString)]
streamsOf pdf i = [(ordered v, s) | n <- reached [] (concatMap refs (catMaybes [entry "/Contents" page, entry "/Resources" page])), Just (v, Just s) <- [Map.lookup n objects]]
  where
    objects = pdfIndirect pdf
    page = snd (pagesOf pdf !! (i - 1))
    -- the order of the keys of a dictionary says nothing
    ordered = \case
      PdfDict kvs -> PdfDict (sortOn fst (map (fmap ordered) kvs))
      PdfArray xs -> PdfArray (map ordered xs)
      v -> v
    refs = \case
      PdfRef n -> [n]
      PdfArray xs -> concatMap refs xs
      PdfDict kvs -> concatMap (refs . snd) kvs
      PdfAtom _ -> []
    reached seen = \case
      [] -> reverse seen
      n : rest
        | n `elem` seen -> reached seen rest
        | otherwise -> reached (n : seen) (rest <> maybe [] (refs . fst) (Map.lookup n objects))

contentOf :: ByteString -> Int -> ByteString
contentOf pdf i = case streamsOf pdf i of
  (_, s) : _ -> s
  [] -> ""

boxesOf :: ByteString -> [[Maybe PdfValue]]
boxesOf pdf = [[entry k p | k <- ["/MediaBox", "/BleedBox", "/TrimBox", "/Rotate", "/UserUnit"]] | (_, p) <- pagesOf pdf]

profileOf :: ByteString -> Maybe ByteString
profileOf pdf = case at objects "/OutputIntents" (catalogOf pdf objects) of
  PdfArray (intent : _) | Just (PdfRef n) <- entry "/DestOutputProfile" (follow objects intent) -> Map.lookup n objects >>= snd
  _ -> Nothing
  where
    objects = pdfIndirect pdf

-- | I1 of the pages not replaced, and I2.
keeps :: ByteString -> [Int] -> ByteString -> IO ()
keeps base replacedPages out = do
  length (pagesOf out) @?= length (pagesOf base)
  map fst (pagesOf out) @?= map fst (pagesOf base)
  boxesOf out @?= boxesOf base
  profileOf out @?= profileOf base
  assertBool "the profile is found" (isJust (profileOf out) || not ("/OutputIntents" `BS.isInfixOf` base))
  mapM_ (\i -> (i, streamsOf out i) @?= (i, streamsOf base i)) [i | i <- [1 .. length (pagesOf base)], i `notElem` replacedPages]

replaceOne :: ByteString -> Int -> ByteString -> Either [Refusal] Replaced
replaceOne base n source = replacePages base [Replacement n source 1] Nothing

-- | What a page of the fix is refused for, when it goes in the first page of a book of two.
refusedLeaf :: (Leaf -> Leaf) -> (Leaf -> Leaf) -> IO [Refusal]
refusedLeaf ofBase ofFix = refused (replaceOne (written (onLeaf 1 ofBase (book 2))) 1 (written (fixOf ofFix)))

withBoxes :: ByteString -> Leaf -> Leaf
withBoxes b l = l {lfBoxes = b}

resources :: ByteString -> ByteString -> Leaf -> Leaf
resources r c l = l {lfResources = lfResources l <> r, lfContent = lfContent l <> " " <> c}

separation :: ByteString -> ByteString -> ByteString
separation name c1 = "[/Separation /" <> name <> " /DeviceCMYK << /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [" <> c1 <> "] /N 1 >>]"

spot :: ByteString -> ByteString -> Leaf -> Leaf
spot name c1 = resources ("/ColorSpace << /CS0 " <> separation name c1 <> " >>") "/CS0 cs 1 scn 0 0 1 1 re f"

platesOf :: ByteString -> ByteString
platesOf pdf = "{\"version\":1,\"pdfSha256\":\"" <> hex pdf <> "\",\"plates\":[{\"name\":\"Gold\",\"cmyk\":[0,20,60,20]}]}"

hex :: ByteString -> ByteString
hex = BC.pack . concatMap (printf "%02x") . BS.unpack . sha256

sha :: ByteString -> ByteString
sha = hex

declaring :: Maybe PdfALevel -> Maybe PdfUaPart -> ByteString
declaring a ua = xmpPacket (Just (PdfX fakeCmykProfile "JC200103" [] [] a)) ua "見本" "Golem 0.0.0-test" (2026, 12, 8) (BS.pack [0 .. 15]) (BS.pack [16 .. 31])

-- ------------------------------------------------------------------ the tests

tests :: TestTree
tests =
  testGroup
    "replacing pages of a finished PDF (root ADR 0799)"
    [ testCase "root ADR 0799 I2, I6: the only page of a PDF is replaced" $ do
        let base = written (book 1)
        r <- done (replaceOne base 1 fix)
        keeps base [1] (rdPdf r)
        assertBool "the content of the fix" ("(repaired)" `BS.isInfixOf` contentOf (rdPdf r) 1)
        replaceOne base 1 fix @?= Right r,
      testCase "root ADR 0799 I1, I2: the last page is replaced and the others are kept" $ do
        let base = written (book 3)
        r <- done (replaceOne base 3 fix)
        keeps base [3] (rdPdf r)
        assertBool "the content of the fix" ("(repaired)" `BS.isInfixOf` contentOf (rdPdf r) 3)
        assertBool "the old content is gone" (not ("(page 3)" `BS.isInfixOf` rdPdf r)),
      testCase "root ADR 0799 I1, I2: two pages are replaced from two pages of one file" $ do
        let base = written (book 4)
            source = written (onLeaf 2 (\l -> l {lfContent = "0 0 5 5 re f"}) (book 2))
        r <- done (replacePages base [Replacement 1 source 2, Replacement 3 source 1] Nothing)
        keeps base [1, 3] (rdPdf r)
        assertBool "page 1" ("0 0 5 5 re f" `BS.isInfixOf` contentOf (rdPdf r) 1)
        assertBool "page 3" ("(page 1)" `BS.isInfixOf` contentOf (rdPdf r) 3)
        map rgPage (rdPages r) @?= [1, 3],
      testCase "root ADR 0799 I1, I2: a base with object streams and a cross-reference stream" $ do
        let plain = written (book 3)
            numbered = zip [1 ..] (bodies (book 3))
            (direct, inside) = (filter (isStream . snd) numbered, filter (not . isStream . snd) numbered)
            isStream = BS.isInfixOf "\nstream\n"
        r <- done (replaceOne (xrefStreamPdf inside direct) 2 fix)
        keeps plain [2] (rdPdf r),
      testCase "root ADR 0799 I1, I2: a base with an incremental update keeps the updated page" $ do
        let first = written (book 3)
            content = "BT /F1 10 Tf 30 40 Td (corrected) Tj ET /Im1 Do"
            base = updated first [(fromIntegral (pageObject 3 + 1), stream "" content)]
        r <- done (replaceOne base 2 fix)
        keeps (written (onLeaf 3 (\l -> l {lfContent = content}) (book 3))) [2] (rdPdf r)
        assertBool "the old revision is gone" (not ("(page 3)" `BS.isInfixOf` rdPdf r)),
      testCase "root ADR 0799 I1: a compressed stream of a page kept is copied as it is written" $ do
        let raw = "78DACBCC2B2ECE484D010009DE0286>"
            b = book 2
            base =
              written
                (onLeaf 2 (\l -> l {lfResources = "/Properties << /MC0 << /X " <> ref (extraObject b) <> " >> >>"}) b)
                  { bkExtra = [stream "/Filter [/ASCIIHexDecode /FlateDecode]" raw]
                  }
        r <- done (replaceOne base 1 fix)
        assertBool "the bytes" (("/Filter [/ASCIIHexDecode /FlateDecode] /Length 31 >>\nstream\n" <> raw <> "\nendstream") `BS.isInfixOf` rdPdf r),
      testGroup
        "root ADR 0799 I4: a page that is not there is refused"
        [ testCase (show n) $ refused (replaceOne (written (book 3)) n fix) >>= (@?= [NoBasePage n 3])
        | n <- [0, 4]
        ],
      testCase "root ADR 0799 I4: a page the fix does not have is refused" $
        refused (replacePages (written (book 3)) [Replacement 1 fix 2] Nothing) >>= (@?= [PageRefused 1 (NoSuchPage 2 1)]),
      testCase "root ADR 0799 I2: boxes that differ by 0.01 pt are taken, and those of the base stay" $ do
        let base = written (book 2)
        r <- done (replaceOne base 1 (written (fixOf (withBoxes "/MediaBox [0.01 0 200.01 300.01] /BleedBox [10 9.99 190 290] /TrimBox [20 20 180.01 280]"))))
        keeps base [1] (rdPdf r),
      testGroup
        "root ADR 0799 I4: a box that differs by more than 0.01 pt is refused"
        [ testCase name $ refusedLeaf id (withBoxes given) >>= (@?= [BoxesDiffer 1 wrong])
        | (name, given, wrong) <-
            [ ("the width of the MediaBox", "/MediaBox [0 0 200.011 300] /BleedBox [10 10 190 290] /TrimBox [20 20 180 280]", ["MediaBox"]),
              ("the height of the BleedBox", "/MediaBox [0 0 200 300] /BleedBox [10 10 190 290.02] /TrimBox [20 20 180 280]", ["BleedBox"]),
              ("the position of the TrimBox", "/MediaBox [0 0 200 300] /BleedBox [10 10 190 290] /TrimBox [20.02 20 180.02 280]", ["TrimBox"]),
              ("no BleedBox", "/MediaBox [0 0 200 300] /TrimBox [20 20 180 280]", ["BleedBox"]),
              ("Rotate", boxes <> " /Rotate 180", ["Rotate"]),
              ("UserUnit", boxes <> " /UserUnit 2", ["MediaBox", "BleedBox", "TrimBox", "UserUnit"])
            ]
        ],
      testCase "root ADR 0847 I5: the trimmed size of a page is that shown, with Rotate and UserUnit" $ do
        let sizes page = pageTrimSizes (written (fixOf (withBoxes page)))
        map sizes [boxes, boxes <> " /Rotate 180", boxes <> " /Rotate 90", boxes <> " /Rotate -90", boxes <> " /UserUnit 2", "/MediaBox [0 0 200 300]", "/MediaBox [0 0 200 300] /CropBox [5 5 195 295]"]
          @?= map (Right . pure) [(160, 260), (160, 260), (260, 160), (260, 160), (320, 520), (200, 300), (190, 290)]
        assertBool "not a PDF" (isLeft (pageTrimSizes "not a PDF")),
      testCase "root ADR 0799 I2: pages of the same UserUnit are taken" $ do
        let base = written (onLeaf 1 (withBoxes (boxes <> " /UserUnit 2")) (book 2))
        r <- done (replaceOne base 1 (written (fixOf (withBoxes (boxes <> " /UserUnit 2.0")))))
        keeps base [1] (rdPdf r),
      testGroup
        "root ADR 0799 I4: crop marks on one of the two pages only are refused"
        [ testCase "only the fix" $ refusedLeaf id marks >>= (@?= [MarksDiffer 1 False]),
          testCase "only the base" $ refusedLeaf marks id >>= (@?= [MarksDiffer 1 True])
        ],
      testCase "root ADR 0799 I2: crop marks on both pages are taken, whatever the tint transform of All" $ do
        let base = written (onLeaf 1 marks (book 2))
        r <- done (replaceOne base 1 (written (fixOf (spot "All" "1 1 1 0.5"))))
        keeps base [1] (rdPdf r),
      testGroup
        "root ADR 0799 I4: the output intent"
        [ testCase "another profile is refused" $
            refused (replaceOne (written (book 2)) 1 (written (fixOf id) {bkIntent = Just (BS.take 60 fakeCmykProfile <> "x" <> BS.drop 61 fakeCmykProfile)})) >>= (@?= [IntentDiffers 1]),
          testCase "none is a warning" $ do
            r <- done (replaceOne (written (book 2)) 1 (written (fixOf id) {bkIntent = Nothing}))
            rdWarnings r @?= [IntentMissing 1]
        ],
      testCase "root ADR 0799 I4: a font that is not embedded is refused" $
        refusedLeaf id (resources "/Properties << /MC0 << /X << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >>" "") >>= (@?= [PageRefused 1 (FontNotEmbedded "Helvetica")]),
      testCase "root ADR 0799 I1: the subsets of one name stay two fonts" $ do
        r <- done (replaceOne (written (book 2)) 1 fix)
        length (filter (== "font program") [s | i <- [1, 2], (_, s) <- streamsOf (rdPdf r) i]) @?= 2
        length [() | (PdfDict kvs, _) <- Map.elems (pdfIndirect (rdPdf r)), lookup "/BaseFont" kvs == Just (PdfAtom "/ABCDEF+Mincho")] @?= 2,
      testGroup
        "root ADR 0799 I4: a spot colour that is not that of the base is refused"
        [ testCase "not in the base" $ refusedLeaf id (spot "Gold" "0 0.2 0.6 0.2") >>= (@?= [PageRefused 1 (SpotNotDefined "Gold")]),
          testCase "another tint transform" $ do
            let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
            refused (replacePages base [Replacement 1 (written (fixOf (spot "Gold" "0 0.2 0.6 0.3"))) 1] (Just (platesOf base))) >>= (@?= [PageRefused 1 (SpotDiffers "Gold")]),
          testCase "a DeviceN whose Colorants say otherwise" $ do
            let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
            refused (replacePages base [Replacement 1 (written (fixOf (deviceN "0 0 0 1"))) 1] (Just (platesOf base))) >>= (@?= [PageRefused 1 (SpotDiffers "Gold")])
        ],
      testCase "root ADR 0799 I1, I2: the spot colour of the base is taken, written in other numbers" $ do
        let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
        r <- done (replacePages base [Replacement 1 (written (fixOf (spot "Gold" "0.0 .2 0.60 0.2"))) 1] (Just (platesOf base)))
        keeps base [1] (rdPdf r)
        rdPlates r @?= Just (platesOf (rdPdf r)),
      testCase "root ADR 0799 I2: a DeviceN of the spot colours of the base is taken" $ do
        let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
        r <- done (replacePages base [Replacement 1 (written (fixOf (deviceN "0 0.2 0.6 0.2"))) 1] (Just (platesOf base)))
        keeps base [1] (rdPdf r),
      testGroup
        "root ADR 0799 I4: plates.json"
        [ testCase "a base with a spot colour needs it" $ do
            let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
            refused (replaceOne base 1 fix) >>= (@?= [PlatesMissing ["Gold"]]),
          testCase "one of another PDF is refused" $ do
            let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
            refused (replacePages base [Replacement 1 fix 1] (Just (platesOf fix))) >>= (@?= [PlatesMismatch]),
          testCase "one without the hash is refused" $ do
            refused (replacePages (written (book 2)) [Replacement 1 fix 1] (Just "{\"plates\":[{\"pdfSha256\":\"\"}]}")) >>= (@?= [PlatesMismatch]),
          testCase "root ADR 0839 A2: version 2 changes in its hash alone" $ do
            let base = written (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2))
                version2 pdf = "{\"version\":2,\"pdfSha256\":\"" <> hex pdf <> "\",\"plates\":[{\"name\":\"Gold\",\"role\":\"foil\",\"cmyk\":[0,13107,39321,13107],\"maxUm\":null,\"material\":\"\\\"pdfSha256\\\":\\\"" <> hex pdf <> "\\\" No.8\"},{\"name\":\"Sunk\",\"role\":\"deboss\",\"cmyk\":[0,0,0,0],\"maxUm\":null,\"material\":null}]}"
                (front, back) = BS.breakSubstring (hex base) (version2 base)
            r <- done (replacePages base [Replacement 1 fix 1] (Just (version2 base)))
            rdPlates r @?= Just (front <> hex (rdPdf r) <> BS.drop 64 back),
          testCase "root ADR 0799 A2: a plate whose last page is replaced leaves it, and the others keep their bytes" $ do
            let colours = resources ("/ColorSpace << /CS0 " <> separation "Gold" "0 0.2 0.6 0.2" <> " /CS1 " <> separation "Ni#22s" "0 0 0 0.5" <> " >>") "/CS0 cs 1 scn 0 0 1 1 re f /CS1 cs 1 scn 0 0 1 1 re f"
                base = written (onLeaf 2 (spot "Silver" "0 0 0 0.3") (onLeaf 1 colours (book 2)))
                silver = "{ \"name\" : \"Silver\", \"material\": \"Gold, [No. 1]\" }"
                plates pdf entries = "{\"version\":2,\"plates\": [" <> entries <> "] ,\n\"pdfSha256\":\"" <> hex pdf <> "\"}\n"
                whole = plates base ("{\"name\":\"Gold\"}, {\"name\":\"Ni\\u0022s\"} , " <> silver)
            one <- done (replacePages base [Replacement 1 fix 1] (Just whole))
            rdPlates one @?= Just (plates (rdPdf one) silver)
            both <- done (replacePages base [Replacement 1 fix 1, Replacement 2 fix 1] (Just whole))
            rdPlates both @?= Just (plates (rdPdf both) "")
            kept <- done (replacePages base [Replacement 2 base 1] (Just whole))
            rdPlates kept @?= Just (plates (rdPdf kept) "{\"name\":\"Gold\"},{\"name\":\"Ni\\u0022s\"}")
        ],
      testGroup
        "root ADR 0799: RGB and transparency that the base does not have are warnings"
        [ testCase "RGB" $ do
            r <- done (replaceOne (written (book 2) {bkIntent = Nothing}) 1 (written (fixOf (resources "" "1 0 0 rg 0 0 1 1 re f")) {bkIntent = Nothing}))
            rdWarnings r @?= [IntentMissing 1, NewRgb 1],
          testCase "RGB that another page of the base has" $ do
            let rgb = resources "" "1 0 0 rg 0 0 1 1 re f"
            r <- done (replaceOne (written (onLeaf 2 rgb (book 2)) {bkIntent = Nothing}) 1 (written (fixOf rgb) {bkIntent = Nothing}))
            rdWarnings r @?= [IntentMissing 1],
          testCase "transparency" $ do
            r <- done (replaceOne (written (book 2)) 1 (written (fixOf (resources "/ExtGState << /G0 << /ca .5 >> >>" "/G0 gs"))))
            rdWarnings r @?= [NewTransparency 1]
        ],
      testCase "root ADR 0799 I3: a violation that the base does not have is refused" $ do
        let bad = resources "/ExtGState << /G0 << /TR /Identity >> >>" "/G0 gs"
        refusedLeaf id bad >>= \case
          [NewViolations (_ : _)] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0799 I3: the violations of the base stay, and none is added" $ do
        let bad = resources "/ExtGState << /G0 << /TR /Identity >> >>" "/G0 gs"
            base = written (onLeaf 2 bad (book 2))
        r <- done (replaceOne base 1 fix)
        assertBool "the base has one" (not (null (verifyPdf base)))
        -- the objects of the page replaced have other numbers
        let without pdf = [(x4Page p, x4Rule p, x4Detail p) | p <- verifyPdf pdf]
        without (rdPdf r) @?= without base,
      testGroup
        "root ADR 0799: what verifyPdf cannot check is reported when the base does not have it"
        [ testCase name $ do
            let base = written (onLeaf 1 ofFirst (onLeaf 2 (spot "Gold" "0 0.2 0.6 0.2") (book 2)))
            r <- done (replacePages base [Replacement 1 (written (fixOf ofFix)) 1] (Just (platesOf base)))
            [(x4Page p, x4Rule p) | p <- rdUnchecked r] @?= added
        | let gold = deviceN "0 0.2 0.6 0.2"
              one = [(Just 1, "devicen-attributes")],
          (name, ofFirst, ofFix, added) <-
            [ ("a page with one more", id, gold, one),
              ("the page had it", gold, gold, []),
              ("the page had it and no longer has it", gold, id, [])
            ]
        ],
      testCase "root ADR 0799: of two fonts that verifyPdf cannot check, where the page had one, one is reported" $ do
        -- the second font is in the resources of a form that the page draws
        let form = stream "/Type /XObject /Subtype /Form /BBox [0 0 9 9] /Resources << /Font << /F2 13 0 R >> >>" "BT /F2 10 Tf (b) Tj ET"
            font = "<< /Type /Font /Subtype /Type1 /BaseFont /ABCDEF+Mincho /FirstChar 0 /LastChar 0 /Widths [500] /FontDescriptor 7 0 R >>"
            two = (fixOf (\l -> l {lfEntries = "", lfResources = "", lfContent = lfContent l <> " /Fm Do"})) {bkExtra = [form, font]}
            withForm = replaceFirst "/Im1 11 0 R" "/Im1 11 0 R /Fm 12 0 R" (bodies two)
            source = render (Pdf withForm ("/Root 1 0 R " <> bkTrailer two))
        r <- done (replaceOne (written (book 2)) 1 source)
        [(x4Page p, x4Rule p) | p <- rdUnchecked r] @?= [(Just 1, "glyph-resolution")],
      testGroup
        "root ADR 0799: a digital signature of the base is reported as no longer valid"
        [ testCase (BC.unpack entries) $ do
            r <- done (replaceOne (written (book 2) {bkCatalog = entries}) 1 fix)
            rdSignatureInvalid r @?= signed
        | (entries, signed) <-
            [ ("", False),
              ("/Perms << /DocMDP << /Type /Sig >> >>", True),
              ("/AcroForm << /Fields [] /SigFlags 1 >>", True),
              ("/AcroForm << /Fields [] /SigFlags 3 >>", True),
              ("/AcroForm << /Fields [] /SigFlags 2 >>", False),
              ("/AcroForm << /Fields [] >>", False)
            ]
        ],
      testCase "root ADR 0799: the annotations go and the bookmarks stay" $ do
        let b0 = book 3
            o = extraObject b0
            link = "<< /Type /Annot /Subtype /Link /Rect [0 0 5 5] /Border [0 0 0] /Dest [" <> ref (pageObject 2) <> " /Fit] >>"
            base =
              written
                (onLeaf 1 (\l -> l {lfEntries = "/Annots [" <> link <> "]"}) (onLeaf 2 (\l -> l {lfEntries = "/Annots [" <> link <> " " <> link <> "]"}) b0))
                  { bkCatalog = "/Outlines " <> ref o <> " /Dests << /three [" <> ref (pageObject 2) <> " /Fit] >>",
                    bkExtra =
                      [ "<< /Type /Outlines /First " <> ref (o + 1) <> " /Last " <> ref (o + 3) <> " /Count 3 >>",
                        "<< /Title (one) /Parent " <> ref o <> " /Next " <> ref (o + 2) <> " /Dest [" <> ref (pageObject 1) <> " /Fit] >>",
                        -- U+300D has the byte 0D, which a literal string cannot hold as it is
                        "<< /Title (\\376\\377\\060\\015) /Parent " <> ref o <> " /Prev " <> ref (o + 1) <> " /Next " <> ref (o + 3) <> " /A << /S /GoTo /D [" <> ref (pageObject 2) <> " /Fit] >> >>",
                        "<< /Title (three) /Parent " <> ref o <> " /Prev " <> ref (o + 2) <> " /Dest /three >>"
                      ]
                  }
        r <- done (replaceOne base 2 fix)
        rdPages r @?= [ReplacedPage 2 2 0 [] ["」", "three"]]
        let objects = pdfIndirect (rdPdf r)
        [isJust (entry "/Annots" p) | (_, p) <- pagesOf (rdPdf r)] @?= [True, False, False]
        assertBool "the bytes of the title" ("/Title <feff300d>" `BS.isInfixOf` rdPdf r)
        at objects "/First" (at objects "/Outlines" (catalogOf (rdPdf r) objects)) @?= PdfDict [("/Dest", PdfArray [PdfRef (pageObject 1), PdfAtom "/Fit"]), ("/Next", PdfRef (o + 2)), ("/Parent", PdfRef o), ("/Title", PdfAtom "(one)")],
      testCase "root ADR 0799: what the page had for its old content goes, and the annotations of the fix do not come" $ do
        let annot = "/Annots [<< /Type /Annot /Subtype /Link /Rect [0 0 5 5] >>]"
            base = written (onLeaf 1 (\l -> l {lfEntries = "/PieceInfo << /X << /Private (old) >> >> /LastModified (D:20261224)"}) (book 1))
        r <- done (replaceOne base 1 (written (fixOf (\l -> l {lfEntries = annot}))))
        rdPages r @?= [ReplacedPage 1 0 1 ["PieceInfo", "LastModified"] []]
        assertBool "gone" (not (any (`BS.isInfixOf` rdPdf r) ["/PieceInfo", "/Annots", "(old)"])),
      testCase "root ADR 0799: the structure tree is taken out of the whole document" $ do
        let b0 = book 2
            o = extraObject b0
            base =
              written
                (onLeaf 2 (\l -> l {lfEntries = "/StructParents 1"}) b0)
                  { bkCatalog = "/MarkInfo << /Marked true >> /StructTreeRoot " <> ref o <> " /Outlines " <> ref (o + 2),
                    bkExtra =
                      [ "<< /Type /StructTreeRoot /K " <> ref (o + 1) <> " >>",
                        "<< /Type /StructElem /S /P /P " <> ref o <> " /Pg " <> ref (pageObject 1) <> " /K 0 >>",
                        "<< /Type /Outlines /First " <> ref (o + 3) <> " /Last " <> ref (o + 3) <> " /Count 1 >>",
                        "<< /Title (one) /Parent " <> ref (o + 2) <> " /SE " <> ref (o + 1) <> " /Dest [" <> ref (pageObject 2) <> " /Fit] >>"
                      ]
                  }
        r <- done (replaceOne base 1 fix)
        rdStructureRemoved r @?= True
        assertBool "gone" (not (any (`BS.isInfixOf` rdPdf r) ["/Struct", "/MarkInfo", "/SE "]))
        plain <- done (replaceOne (written b0) 1 fix)
        rdStructureRemoved plain @?= False,
      testGroup
        "root ADR 0799 I4: a base that declares PDF/A or PDF/UA is refused"
        [ testCase (T.unpack name) $ refused (replaceOne (written (book 1) {bkXmp = xmp}) 1 fix) >>= (@?= [TaggedConformance name])
        | (name, xmp) <- [("PDF/A", declaring (Just PdfA2a) Nothing), ("PDF/UA", declaring Nothing (Just PdfUa1))] :: [(Text, ByteString)]
        ],
      testCase "root ADR 0799 I4: an encrypted base is refused" $
        refused (replaceOne (written (book 1) {bkTrailer = "/Encrypt << /Filter /Standard >>"}) 1 fix) >>= \case
          [BaseRefused why] | "暗号化" `isInfixOf` T.unpack why -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0799 I6: only the instance ID of the XMP and the second ID of the trailer are new" $ do
        let base = written (book 2)
        r <- done (replaceOne base 1 fix)
        other <- done (replaceOne base 2 fix)
        let out = rdPdf r
            objects = pdfIndirect out
            xmp = fromMaybe "" (Map.lookup 3 objects >>= snd)
            instanceOf x = BS.take 41 (BS.drop (BS.length "<xmpMM:InstanceID>") (snd (BS.breakSubstring "<xmpMM:InstanceID>" x)))
            ids pdf = entry "/ID" (trailerOf pdf)
        assertBool "another instance" (instanceOf xmp /= instanceOf minimalXmp)
        let (front, rest) = BS.breakSubstring (instanceOf minimalXmp) minimalXmp
        xmp @?= front <> instanceOf xmp <> BS.drop 41 rest
        case ids out of
          Just (PdfArray [PdfAtom a, PdfAtom b]) -> do
            a @?= "<00112233445566778899aabbccddeeff>"
            assertBool "the second" (b /= a)
            TE.encodeUtf8 (T.filter (/= '-') (TE.decodeUtf8 (BS.drop 5 (instanceOf xmp)))) @?= BS.init (BS.drop 1 b)
          v -> assertFailure (show v)
        assertBool "another replacement" (ids (rdPdf other) /= ids out),
      testCase "root ADR 0799 I2: a DeviceN of the base is taken where the base has no Separation of its spot colour" $ do
        let alone c1 = resources ("/ColorSpace << /CS0 [/DeviceN [/Gold /Black] /DeviceCMYK << /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [" <> c1 <> "] /N 1 >>] >>") "/CS0 cs 1 0 scn 0 0 1 1 re f"
            base = written (onLeaf 1 (alone "0 0.2 0.6 0.2") (book 2))
        r <- done (replacePages base [Replacement 1 base 1] (Just (platesOf base)))
        keeps base [1] (rdPdf r)
        refused (replacePages base [Replacement 1 (written (fixOf (alone "0 0.2 0.6 0.3"))) 1] (Just (platesOf base))) >>= (@?= [PageRefused 1 (SpotNotDefined "Gold")]),
      testCase "root ADR 0799 I2: the default colour spaces of a page, a pattern and a form stay those of what they draw" $ do
        let o = extraObject (book 2)
            defaults gamma = "/ColorSpace << /DefaultRGB [/CalRGB << /WhitePoint [0.95 1 1.09] /Gamma [" <> gamma <> "] >>] /DefaultGray [/CalGray << /WhitePoint [0.95 1 1.09] >>] /DefaultCMYK [/Lab << /WhitePoint [0.95 1 1.09] >>] >>"
            page = resources (defaults "1 1 1" <> " /Shading << /S0 << /ShadingType 2 /ColorSpace /DeviceRGB /Coords [0 0 1 1] /Function << /FunctionType 2 /Domain [0 1] /C0 [0 0 0] /C1 [1 0 0] /N 1 >> >> >> /Pattern << /P0 " <> ref o <> " >>") "1 0 0 rg 0 1 0 RG 0 0 1 1 re B 0.5 g 0 0 0 1 k /DeviceRGB cs 0 0 1 sc 0 0 1 1 re f /S0 sh /Pattern cs /P0 scn 0 0 1 1 re f"
            base =
              written
                (onLeaf 1 page (book 2))
                  { bkExtra =
                      [ stream ("/PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 9 9] /XStep 9 /YStep 9 /Resources << " <> defaults "2 2 2" <> " /XObject << /Fm " <> ref (o + 1) <> " >> >>") "0 1 0 rg 0 0 1 1 re f /Fm Do",
                        stream ("/Type /XObject /Subtype /Form /BBox [0 0 9 9] /Resources << " <> defaults "3 3 3" <> " >>") "0 0 1 rg 0 0 1 1 re f"
                      ]
                  }
        r <- done (replacePages base [Replacement 1 base 1] Nothing)
        sort (map snd (streamsOf (rdPdf r) 1)) @?= sort (map snd (streamsOf base 1))
        [length (T.breakOnAll name (TE.decodeLatin1 (rdPdf r))) | name <- ["/ColorSpace /DeviceRGB", "/DefaultRGB", "/DefaultGray", "/DefaultCMYK", "/GolemSRGB"]] @?= [1, 3, 3, 3, 0],
      testCase "root ADR 0799 I3: DeviceRGB that the output intent does not define is refused, not made sRGB" $
        refusedLeaf id (resources "" "1 0 0 rg 0 0 1 1 re f") >>= \case
          [NewViolations ps] -> map x4Rule ps @?= ["device-colour-space"]
          other -> assertFailure (show other),
      testCase "root ADR 0799 I2: content that a page names twice is not clipped to the page" $ do
        let b0 = book 2
            o = extraObject b0
            parts = ["q 0 0 0 1 k -50 10 20 20 re f Q", "1 0 0 1 100 0 cm"]
            contents = "/Contents [" <> BC.unwords (map ref [o, o + 1, o]) <> "]"
            twice = b0 {bkExtra = map (stream "") parts}
            base = render (Pdf (replaceFirst ("/Contents " <> ref (pageObject 1 + 1)) contents (bodies twice)) ("/Root 1 0 R " <> bkTrailer twice))
        r <- done (replaceOne base 1 base)
        keeps base [1] (rdPdf r)
        contentOf (rdPdf r) 1 @?= BC.intercalate "\n" (parts <> take 1 parts),
      testGroup
        "root ADR 0799 I4: crop marks drawn by an annotation, which goes with the page"
        [ testCase name $ outcome (replaceOne (written ofBase) 1 (written ofFix)) @?= expected
        | let annotated content b =
                (onLeaf 1 (\l -> l {lfEntries = "/Annots [<< /Type /Annot /Subtype /PrinterMark /Rect [0 0 5 5] /F 68 /AP << /N " <> ref (extraObject b) <> " >> >>]"}) b)
                  { bkExtra = [stream ("/Type /XObject /Subtype /Form /BBox [0 0 200 300] /Resources << /ColorSpace << /CS0 " <> separation "All" "1 1 1 1" <> " >> >>") content]
                  }
              printed = annotated "/CS0 cs 1 scn 0 0 5 5 re f"
              outcome = fmap (map rgAnnotations . rdPages),
          (name, ofBase, ofFix, expected) <-
            [ ("the base has them and the fix has none", printed (book 2), fixOf id, Left [MarksDiffer 1 True]),
              ("those of the fix are not copied", printed (book 2), printed (fixOf id), Left [MarksDiffer 1 True]),
              ("the content of the fix has them", printed (book 2), fixOf marks, Right [1]),
              ("the fix alone has them", book 2, printed (fixOf id), Right [0]),
              ("an annotation that draws no marks", annotated "" (book 2), fixOf id, Right [1])
            ]
        ],
      testGroup
        "root ADR 0799 I4: a base whose spot colour is named by reference needs plates.json"
        [ testCase name $ do
            let b0 = book 2
                o = extraObject b0
                base = written (onLeaf 2 (resources ("/ColorSpace << /CS0 " <> space (ref o) <> " >>") "/CS0 cs 1 scn 0 0 1 1 re f") b0) {bkExtra = [object]}
            refused (replaceOne base 1 fix) >>= (@?= [PlatesMissing ["Gold"]])
        | let tint = " /DeviceCMYK << /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 0.2 0.6 0.2] /N 1 >>]",
          (name, space, object) <-
            [ ("the colorant of a Separation", \n -> "[/Separation " <> n <> tint, "/Gold"),
              ("the colorants of a DeviceN", \n -> "[/DeviceN " <> n <> tint, "[/Gold]"),
              ("one colorant of a DeviceN", \n -> "[/DeviceN [" <> n <> "]" <> tint, "/Gold"),
              ("the family", \n -> "[" <> n <> " /Gold" <> tint, "/Separation")
            ]
        ],
      testCase "root ADR 0799 I4: a spot colour whose family is named by reference is compared with those of the base" $ do
        let b0 = fixOf id
            space = "[" <> ref (extraObject b0) <> " /Gold /DeviceCMYK << /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 0.2 0.6 0.2] /N 1 >>]"
            source = written (fixOf (resources ("/ColorSpace << /CS0 " <> space <> " >>") "/CS0 cs 1 scn 0 0 1 1 re f")) {bkExtra = ["/Separation"]}
        refused (replaceOne (written (book 2)) 1 source) >>= (@?= [PageRefused 1 (SpotNotDefined "Gold")]),
      testCase "root ADR 0799 I3: one more of a violation that the page had is refused" $ do
        let states n b =
              written
                (onLeaf 1 (resources ("/ExtGState << " <> BC.unwords ["/G" <> number i <> " " <> ref (extraObject b + i) | i <- [0 .. n - 1]] <> " >>") (BC.unwords ["/G" <> number i <> " gs" | i <- [0 .. n - 1]])) b)
                  { bkExtra = replicate n "<< /TR /Identity >>"
                  }
            one = states 1 (book 2)
        _ <- done (replaceOne one 1 (states 1 (fixOf id)))
        _ <- done (replaceOne (states 2 (book 2)) 1 (states 1 (fixOf id)))
        refused (replaceOne one 1 (states 2 (fixOf id))) >>= \case
          [NewViolations ps] -> map x4Rule ps @?= ["extended-graphics-state"]
          other -> assertFailure (show other),
      testGroup
        "root ADR 0799: a signed field tells of the digital signature where SigFlags does not"
        [ testCase name $ do
            r <- done (replaceOne (written (book 2) {bkCatalog = "/AcroForm << /Fields [" <> fieldOf <> "] >>"}) 1 fix)
            rdSignatureInvalid r @?= signed
        | (name, fieldOf, signed) <-
            [ ("a field with a signature", "<< /FT /Sig /T (a) /V << /Type /Sig /Contents <00> >> >>", True),
              ("a field in a field, with the type of its parent", "<< /FT /Sig /T (a) /Kids [<< /T (b) /V << /Contents <00> >> >>] >>", True),
              ("a field with no signature yet", "<< /FT /Sig /T (a) >>", False),
              ("a field of text", "<< /FT /Tx /T (a) /V (b) >>", False)
            ]
        ],
      testGroup
        "root ADR 0799 I6: the instance ID of an XMP is new in its own encoding"
        [ testCase name $ do
            let packet = mark <> encode (TE.decodeUtf8 minimalXmp)
                xmpOf r = fromMaybe "" (Map.lookup 3 (pdfIndirect (rdPdf r)) >>= snd)
            r <- done (replaceOne (written (book 2) {bkXmp = packet}) 1 fix)
            plain <- done (replaceOne (written (book 2)) 1 fix)
            let (front, new) = BS.breakSubstring (encode "<xmpMM:InstanceID>") (xmpOf r)
                (front', old) = BS.breakSubstring (encode "<xmpMM:InstanceID>") packet
                size = BS.length (encode (T.replicate 41 "0"))
                ends = BS.drop (BS.length (encode "<xmpMM:InstanceID>") + size)
            assertBool "another instance" (xmpOf r /= packet && xmpOf plain /= minimalXmp)
            (front, ends new) @?= (front', ends old)
        | (name, mark, encode) <-
            [ ("UTF-16BE", "\xfe\xff", TE.encodeUtf16BE),
              ("UTF-16LE", "\xff\xfe", TE.encodeUtf16LE),
              ("UTF-16LE without a mark", "", TE.encodeUtf16LE),
              ("UTF-32BE", "\0\0\xfe\xff", TE.encodeUtf32BE),
              ("UTF-32LE", "\xff\xfe\0\0", TE.encodeUtf32LE)
            ]
        ],
      testGroup
        "root ADR 0799 I2: the output intent of a page of its own is compared"
        [ testCase name $ do
            let b0 = book 2
                o = extraObject b0
                other = BS.take 60 fakeCmykProfile <> "x" <> BS.drop 61 fakeCmykProfile
                own = (onLeaf 1 (\l -> l {lfEntries = "/OutputIntents [<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (own) /DestOutputProfile " <> ref o <> " >>]"}) b0) {bkCatalog = version, bkExtra = [stream "/N 4" other]}
                shared = b0 {bkCatalog = version}
            void (replaceOne (written (if ofBase then own else shared)) 1 (written (if ofFix then own else shared))) @?= expected
        | (name, version, ofBase, ofFix, expected) <-
            [ ("the same on both pages", "/Version /2.0", True, True, Right ()),
              ("on the page of the fix", "/Version /2.0", False, True, Left [IntentDiffers 1]),
              ("on the page of the base", "/Version /2.0", True, False, Left [IntentDiffers 1]),
              ("on the page of the fix, before PDF 2.0, where it says nothing", "", False, True, Right ())
            ]
        ],
      testCase "root ADR 0799: a page replaced by itself draws the same" $ do
        let base = written (onLeaf 2 marks (book 3))
        r <- done (replacePages base [Replacement 2 base 2] Nothing)
        keeps base [2] (rdPdf r)
        contentOf (rdPdf r) 2 @?= contentOf base 2
        rdWarnings r @?= []
        sha (rdPdf r) /= sha base @? "the file is new"
    ]
  where
    -- in the bodies of the objects, before their offsets are counted
    replaceFirst old new = map (\b -> case BS.breakSubstring old b of (a, rest) | BS.null rest -> b | otherwise -> a <> new <> BS.drop (BS.length old) rest)
    marks = spot "All" "1 1 1 1"
    deviceN c1 =
      resources
        ( "/ColorSpace << /CS0 [/DeviceN [/Gold /Black] /DeviceCMYK << /FunctionType 4 /Domain [0 1 0 1] /Range [0 1 0 1 0 1 0 1] >> << /Colorants << /Gold "
            <> separation "Gold" c1
            <> " >> >>] >>"
        )
        "/CS0 cs 1 0 scn 0 0 1 1 re f"
