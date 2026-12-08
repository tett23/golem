{- | Small PDF/X-4 files written by hand for the checker of golem-pdf ADR
0017: a minimal PDF/X-4 and the changes that make each fixture.
-}
module X4Pdf
  ( Pdf (..),
    minimalPdf,
    render,
    addObject,
    setObject,
    pageWith,
    catalogWith,
    trailerWith,
    fakeCmykProfile,
    nested,
    separationPdf,
    minimalXmp,
    stream,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Pdf (PdfX (..), xmpPacket)

{- | A PDF as the bodies of its objects, numbered from 1, and the entries
of its trailer besides Size.
-}
data Pdf = Pdf
  { pdfBodies :: ![ByteString],
    pdfTrailer :: !ByteString
  }

-- | A CMYK output profile that is only a valid header with no tags: 132 bytes.
fakeCmykProfile :: ByteString
fakeCmykProfile =
  BS.concat
    [ word32 132,
      "none",
      BS.pack [2, 0x10, 0, 0],
      "prtr",
      "CMYK",
      "Lab ",
      BS.replicate 12 0,
      "acsp",
      BS.replicate 88 0,
      word32 0
    ]
  where
    word32 n = BS.pack [fromIntegral (n `div` 16777216), fromIntegral (n `div` 65536 `mod` 256), fromIntegral (n `div` 256 `mod` 256), fromIntegral (n `mod` 256 :: Int)]

stream :: ByteString -> ByteString -> ByteString
stream dict bytes = "<< " <> dict <> " /Length " <> BC.pack (show (BS.length bytes)) <> " >>\nstream\n" <> bytes <> "\nendstream"

{- | Catalog, page tree, XMP, output intent, page, profile and content: a
PDF/X-4 on which the preflight finds nothing.
-}
minimalPdf :: Pdf
minimalPdf =
  Pdf
    [ "<< /Type /Catalog /Pages 2 0 R /Metadata 3 0 R /OutputIntents [4 0 R] >>",
      "<< /Type /Pages /Kids [5 0 R] /Count 1 >>",
      stream "/Type /Metadata /Subtype /XML" minimalXmp,
      "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /RegistryName (http://www.color.org) /DestOutputProfile 6 0 R >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /TrimBox [10 10 585 832] /Resources << >> /Contents 7 0 R >>",
      stream "/N 4" fakeCmykProfile,
      stream "" "0 0 m 10 10 l S"
    ]
    "/Root 1 0 R /ID [<00112233445566778899aabbccddeeff> <00112233445566778899aabbccddeeff>]"

-- | The XMP of 'minimalPdf'.
minimalXmp :: ByteString
minimalXmp =
  xmpPacket
    (Just (PdfX fakeCmykProfile "JC200103" [] [] Nothing))
    Nothing
    "見本"
    "Golem 0.0.0-test"
    (2026, 12, 8)
    (BS.pack [0 .. 15])
    (BS.pack [16 .. 31])

-- | The bytes: header, objects, a cross-reference table and the trailer.
render :: Pdf -> ByteString
render (Pdf bodies trailer) =
  let header = "%PDF-1.6\n%\xe2\xe3\xcf\xd3\n"
      objects = zipWith (\n b -> BC.pack (show n) <> " 0 obj\n" <> b <> "\nendobj\n") [1 :: Int ..] bodies
      offsets = scanl (+) (BS.length header) (map BS.length objects)
      xrefAt = last offsets
      entry o = BC.pack (pad 10 (show o)) <> " 00000 n \n"
      pad n s = replicate (n - length s) '0' <> s
      xref =
        "xref\n0 " <> BC.pack (show (length bodies + 1)) <> "\n0000000000 65535 f \n" <> BS.concat (map entry (init offsets))
      trail = "trailer\n<< /Size " <> BC.pack (show (length bodies + 1)) <> " " <> trailer <> " >>\nstartxref\n" <> BC.pack (show xrefAt) <> "\n%%EOF\n"
   in header <> BS.concat objects <> xref <> trail

-- | Add an object at the end; its number is the length of the list after.
addObject :: ByteString -> Pdf -> Pdf
addObject body p = p {pdfBodies = pdfBodies p <> [body]}

-- | Replace the body of object n.
setObject :: Int -> ByteString -> Pdf -> Pdf
setObject n body p = p {pdfBodies = [if i == n then body else b | (i, b) <- zip [1 ..] (pdfBodies p)]}

-- | The page with more entries and resources.
pageWith :: ByteString -> ByteString -> Pdf -> Pdf
pageWith entries resources =
  setObject 5 ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /TrimBox [10 10 585 832] /Resources << " <> resources <> " >> /Contents 7 0 R " <> entries <> " >>")

-- | The catalog with more entries.
catalogWith :: ByteString -> Pdf -> Pdf
catalogWith entries = setObject 1 ("<< /Type /Catalog /Pages 2 0 R /Metadata 3 0 R /OutputIntents [4 0 R] " <> entries <> " >>")

-- | The trailer with more entries.
trailerWith :: ByteString -> Pdf -> Pdf
trailerWith entries p = p {pdfTrailer = pdfTrailer p <> " " <> entries}

-- | n arrays around the integer 1.
nested :: Int -> ByteString
nested n = BS.replicate n 0x5b <> "1" <> BS.replicate n 0x5d

{- | The minimal PDF with a Separation colour space of each name in the
resources of its page (written with #xx for the bytes outside 33–126).
-}
separationPdf :: [Text] -> Pdf
separationPdf names =
  let fn = BS.length (BS.concat (pdfBodies minimalPdf)) `seq` (length (pdfBodies minimalPdf) + 1)
      spaces = BS.concat [" /CS" <> BC.pack (show i) <> " [/Separation /" <> escape n <> " /DeviceCMYK " <> BC.pack (show fn) <> " 0 R]" | (i, n) <- zip [0 :: Int ..] names]
   in pageWith "" ("/ColorSpace <<" <> spaces <> " >>") (addObject "<< /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 0 0 1] /N 1 >>" minimalPdf)
  where
    escape = BS.concatMap (\w -> if w > 32 && w < 127 && w `BS.notElem` "#/()<>[]{}%" then BS.singleton w else BC.pack ('#' : hex2 w)) . TE.encodeUtf8
    hex2 w = [digit (w `div` 16), digit (w `mod` 16)]
    digit d = "0123456789ABCDEF" !! fromIntegral d
