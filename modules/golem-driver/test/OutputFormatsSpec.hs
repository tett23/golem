-- | The output formats that the existing targets and declarations choose (root ADR 0684).
module OutputFormatsSpec (outputFormatsTests) where

import Codec.Archive.Zip (findEntryByPath, fromEntry, toArchive)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf)
import Golem.Driver
import Golem.Syntax
import Support
import System.Directory (doesDirectoryExist)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

outputFormatsTests :: TestTree
outputFormatsTests =
  testGroup
    "publication output formats (root ADR 0684)"
    [ testCase "root ADR 0684 I1, A1: existing outputs" $ do
        allTargets @?= [TargetHtml, TargetEpub, TargetText, TargetPdf]
        -- without an intent: PDF 1.6 without the output intents of PDF/X-4 and PDF/A, and PDF/UA-1 where it is declared
        withBuild (miniManifest <> "pdfua = \"1\"\n") horizontalStyle [] $ \tmp written -> do
          let pdfIn d = [b | (p, b) <- written, takeDirectory p == tmp </> d, ".pdf" `isSuffixOf` p]
          [printPdf] <- pure (pdfIn "build/pdf")
          [screenPdf] <- pure (pdfIn "build/pdf-screen")
          BS.take 8 printPdf @?= "%PDF-1.6"
          BS.take 8 screenPdf @?= "%PDF-1.7"
          mapM_ (\(name, s) -> assertBool name (not (has s "GTS_PDFX") && not (has s "GTS_PDFA1"))) [("print", printPdf), ("screen", screenPdf)]
          assertBool "PDF/UA-1 of print" (has printPdf "pdfuaid:part")
          assertBool "no PDF/UA-1 of the screen" (not (has screenPdf "pdfuaid:part"))
          -- EPUB 3.3, the only version: the package document says version="3.0" and has its navigation document
          archive <- toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub/book.epub")
          let entry p = maybe "" (BL.toStrict . fromEntry) (findEntryByPath p archive)
          assertBool "version=\"3.0\"" (has (entry "OEBPS/package.opf") "version=\"3.0\"")
          assertBool "navigation document" (not (BS.null (entry "OEBPS/nav.xhtml")))
          mapM_ (\d -> doesDirectoryExist (tmp </> d) >>= assertBool d) ["build/html", "build/text/vertical", "build/text/horizontal"]
        -- with an intent: PDF/X-4, and PDF/A-2a on top of it where it is declared
        withBuild (miniManifest <> "pdfa = \"2a\"\n") (horizontalStyle <> "\n[color]\nintent = \"x.icc\"\n") [("x.icc", "fake profile")] $ \tmp written -> do
          [printPdf] <- pure [b | (p, b) <- written, takeDirectory p == tmp </> "build/pdf", ".pdf" `isSuffixOf` p]
          assertBool "PDF/X-4" (has printPdf "GTS_PDFX")
          assertBool "PDF/A-2a" (has printPdf "GTS_PDFA1" && has printPdf "pdfaid:part")
    ]

-- | Builds the one-chapter project to every target and the PDF for the screen, and hands over the root and what was written.
withBuild :: BS.ByteString -> BS.ByteString -> [(FilePath, BS.ByteString)] -> (FilePath -> [(FilePath, BS.ByteString)] -> IO ()) -> IO ()
withBuild manifest style files k = withSystemTempDirectory "golem-formats" $ \tmp -> do
  writeProject tmp manifest style "# 章\n\n本文。\n" files
  r <- build (defaultOptions tmp) {optTargets = Just (allTargets <> [TargetPdfScreen]), optFonts = fakeProvider}
  map diagCode (filter isError (brDiagnostics r)) @?= []
  written <- mapM (\p -> (p,) <$> BS.readFile p) (filter (".pdf" `isSuffixOf`) (brWritten r))
  k tmp written

has :: BS.ByteString -> BS.ByteString -> Bool
has s needle = needle `BS.isInfixOf` s

