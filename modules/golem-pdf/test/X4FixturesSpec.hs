{- | The fixtures of the PDF/X-4 file rules (golem-pdf ADR 0017 A2): each
row of test/x4-fixtures.tsv names a rule, a fixture of this module and the
state the checker gives the rule on it. scripts/ci/x4-fixtures.sh checks
the rows against the ledger.
-}
module X4FixturesSpec (x4FixtureTests) where

import Control.Monad (forM_, unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (nub, sort, (\\))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf (reasonText)
import Golem.Pdf.X4.Ledger (loadLedger)
import Golem.Pdf.X4.Validate
import Test.Tasty
import Test.Tasty.HUnit
import X4Pdf

-- | The fixtures by name: each changes the minimal PDF/X-4 in one place.
fixtures :: [(Text, ByteString)]
fixtures =
  [ ("minimal", render minimalPdf),
    ("broken-xref", fst (BS.breakSubstring "startxref\n" (render minimalPdf)) <> "startxref\n12\n%%EOF\n"),
    ("encrypt", render (trailerWith "/Encrypt << >>" minimalPdf)),
    ("image", render (xobject "/Subtype /Image /Width 1 /Height 1 /ColorSpace /DeviceGray /BitsPerComponent 8" "\0")),
    ("opi-image", render (xobject "/Subtype /Image /Width 1 /Height 1 /ColorSpace /DeviceGray /BitsPerComponent 8 /OPI << >>" "\0")),
    ("form", render (xobject "/Subtype /Form /BBox [0 0 1 1]" "")),
    ("ref-form", render (xobject "/Subtype /Form /BBox [0 0 1 1] /Ref << /F (a.pdf) /Page 0 >>" "")),
    ("ps-xobject", render (xobject "/Subtype /PS" "%!")),
    ("subtype2-form", render (xobject "/Subtype /Form /Subtype2 /PS /BBox [0 0 1 1]" "")),
    ("external-stream", render (addObject (stream "/F (a.bin)" "") minimalPdf)),
    ("names", render (catalogWith "/Names << >>" minimalPdf)),
    ("alternate-presentations", render (catalogWith "/Names << /AlternatePresentations << >> >>" minimalPdf)),
    ("pres-steps", render (pageWith "/PresSteps << >>" "" minimalPdf)),
    ("acroform", render (catalogWith "/AcroForm << /Fields [] >>" minimalPdf)),
    ("xfa", render (catalogWith "/AcroForm << /Fields [] /XFA [] >>" minimalPdf)),
    ("info", render (info "/Title (x)")),
    ("info-conformance", render (info "/GTS_PDFXConformance (PDF/X-4)")),
    ("no-mediabox", render (setObject 5 "<< /Type /Page /Parent 2 0 R /TrimBox [10 10 585 832] /Resources << >> /Contents 7 0 R >>" minimalPdf)),
    ("no-trimbox", render (setObject 5 "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << >> /Contents 7 0 R >>" minimalPdf)),
    ("bleedbox", render (pageWith "/BleedBox [5 5 590 837]" "" minimalPdf)),
    ("bleed-inside-trim", render (pageWith "/BleedBox [20 20 500 800]" "" minimalPdf)),
    ("cropbox", render (pageWith "/CropBox [0 0 595 842]" "" minimalPdf)),
    ("crop-inside-trim", render (pageWith "/CropBox [20 20 500 800]" "" minimalPdf)),
    ("trim-outside", render (setObject 5 "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /TrimBox [10 10 700 900] /Resources << >> /Contents 7 0 R >>" minimalPdf)),
    ("no-metadata", render (setObject 1 "<< /Type /Catalog /Pages 2 0 R /OutputIntents [4 0 R] >>" minimalPdf)),
    ("xmp-x3", render (xmp "<pdfxid:GTS_PDFXVersion>PDF/X-4</pdfxid:GTS_PDFXVersion>" "<pdfxid:GTS_PDFXVersion>PDF/X-3</pdfxid:GTS_PDFXVersion>")),
    ("xmp-unknown-trapped", render (xmp "<pdf:Trapped>False</pdf:Trapped>" "<pdf:Trapped>Unknown</pdf:Trapped>")),
    ("no-id", render minimalPdf {pdfTrailer = "/Root 1 0 R"}),
    ("profile-ref", render (setObject 4 "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /RegistryName (http://www.color.org) /DestOutputProfile 6 0 R /DestOutputProfileRef << /URLs [] >> >>" minimalPdf)),
    ("no-intents", render (setObject 1 "<< /Type /Catalog /Pages 2 0 R /Metadata 3 0 R >>" minimalPdf)),
    ("pdfx4p", render (x4pPdf "<< /ProfileName (Fake CMYK) /URLs [<< /FS /URL /F (https://example.com/fake.icc) >>] /CheckSum <00000000000000000000000000000000> /ProfileCS (CMYK) /ICCVersion <02100000> >>")),
    ("x4p-missing-key", render (x4pPdf "<< /ProfileName (Fake CMYK) /URLs [<< /FS /URL /F (https://example.com/fake.icc) >>] >>")),
    ("x4p-empty-urls", render (x4pPdf "<< /ProfileName (Fake CMYK) /URLs [] /CheckSum <00000000000000000000000000000000> /ProfileCS (CMYK) /ICCVersion <02100000> >>")),
    ("x4p-url-ef", render (x4pPdf "<< /ProfileName (Fake CMYK) /URLs [<< /FS /URL /F (https://example.com/fake.icc) /EF << >> >>] /CheckSum <00000000000000000000000000000000> /ProfileCS (CMYK) /ICCVersion <02100000> >>")),
    ("x4p-colorant-table", render (x4pPdf "<< /ProfileName (Fake CMYK) /URLs [<< /FS /URL /F (https://example.com/fake.icc) >>] /CheckSum <00000000000000000000000000000000> /ProfileCS (CMYK) /ICCVersion <02100000> /ColorantTable << >> >>")),
    ("x4p-both-profiles", render (setObject 4 "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /RegistryName (http://www.color.org) /DestOutputProfile 6 0 R /DestOutputProfileRef << /ProfileName (Fake CMYK) /URLs [<< /FS /URL /F (https://example.com/fake.icc) >>] /CheckSum <00000000000000000000000000000000> /ProfileCS (CMYK) /ICCVersion <02100000> >> >>" (setObject 3 (stream "/Type /Metadata /Subtype /XML" (xmpStr "PDF/X-4p")) minimalPdf))),
    ("x4p-upper-p", render (setObject 3 (stream "/Type /Metadata /Subtype /XML" (xmpStr "PDF/X-4P")) minimalPdf)),
    ("unlisted-registry-name", render (setObject 4 "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (Japan Web Coated \\(Ad\\)) /RegistryName (http://www.color.org) /DestOutputProfile 6 0 R >>" minimalPdf)),
    ("no-registry-name", render (setObject 4 "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /Info (JC200103) /DestOutputProfile 6 0 R >>" minimalPdf))
  ]
  where
    xmpStr ver =
      let (before, rest) = BS.breakSubstring "<pdfxid:GTS_PDFXVersion>PDF/X-4</pdfxid:GTS_PDFXVersion>" minimalXmp
       in before <> "<pdfxid:GTS_PDFXVersion>" <> ver <> "</pdfxid:GTS_PDFXVersion>" <> BS.drop (BS.length "<pdfxid:GTS_PDFXVersion>PDF/X-4</pdfxid:GTS_PDFXVersion>") rest
    x4pPdf refDict =
      setObject 4 ("<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /RegistryName (http://www.color.org) /DestOutputProfileRef " <> refDict <> " >>") (setObject 3 (stream "/Type /Metadata /Subtype /XML" (xmpStr "PDF/X-4p")) minimalPdf)
    n = length (pdfBodies minimalPdf) + 1
    ref = BC.pack (show n) <> " 0 R"
    xobject dict bytes = pageWith "" ("/XObject << /X1 " <> ref <> " >>") (addObject (stream ("/Type /XObject " <> dict) bytes) minimalPdf)
    info entries = trailerWith ("/Info " <> ref) (addObject ("<< " <> entries <> " >>") minimalPdf)
    xmp old new =
      let (before, rest) = BS.breakSubstring old minimalXmp
       in setObject 3 (stream "/Type /Metadata /Subtype /XML" (before <> new <> BS.drop (BS.length old) rest)) minimalPdf

outcomeWord :: Outcome -> Text
outcomeWord = \case
  Conforms -> "適合"
  Violates -> "違反"
  NotApplicable -> "非該当"
  Undetermined _ -> "判定不能"

expectedUndeterminedReason :: [(Text, Text)]
expectedUndeterminedReason =
  [ ("X4-IDX-6.4.2.1-11", "登録簿の一覧に無い")
  ]

x4FixtureTests :: TestTree
x4FixtureTests =
  testCase "golem-pdf ADR 0017 A2: each fixture gives its rule the state of test/x4-fixtures.tsv" $ do
    table <- map (T.splitOn "\t") . drop 1 . T.lines . TE.decodeUtf8 <$> BS.readFile "test/x4-fixtures.tsv"
    ledger <- loadLedger "../../docs/golem-pdf/x4-ledger" >>= either (assertFailure . T.unpack) pure
    let named = [(name, validate ledger (Callers [] [] []) bytes) | (name, bytes) <- fixtures]
        used = nub [name | [_, name, _] <- table]
    unless (sort used == sort (map fst fixtures)) $
      assertFailure ("fixtures without a row or rows without a fixture: " <> show ((map fst fixtures \\ used) <> (used \\ map fst fixtures)))
    let outcomeOf rule v = lookup rule [(resultRule r, resultOutcome r) | r <- validationRules v]
        matches rule expected outcome = case (expected, outcome) of
          ("判定不能", Just (Undetermined r)) -> lookup rule expectedUndeterminedReason == Just (reasonText r)
          (_, Just o) -> outcomeWord o == expected
          (_, Nothing) -> False
        wrong =
          [ (rule, name, expected, fmap (fmap outcomeWord . outcomeOf rule) (lookup name named))
          | [rule, name, expected] <- table,
            not (maybe False (matches rule expected . outcomeOf rule) (lookup name named))
          ]
    forM_ table $ \row -> unless (length row == 3) (assertFailure ("bad row " <> show row))
    wrong @?= []
