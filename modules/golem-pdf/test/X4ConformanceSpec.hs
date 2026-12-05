-- | Read the completed print PDFs made by scripts/ci/conformance-pdfs.sh.
module X4ConformanceSpec (conformanceTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (nub, sort)
import Golem.Pdf.Object (ObjOf (..), PdfObjects (..))
import Golem.Pdf.X4 (verify, verifyPdf, x4Clause, x4Object, x4Rule, x4Unchecked)
import Golem.TestSupport.ExternalTool (optionalTool)
import System.Directory (findExecutable, listDirectory)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath (takeExtension, (</>))
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

conformanceTests :: TestTree
conformanceTests = testGroup "completed PDF and catalog references" [completedPdfs, incompleteReferences, incompleteIntent]

incompleteReferences :: TestTree
incompleteReferences =
  testCase "golem-pdf ADR 0016 I5: report unreadable document references as unchecked" $ do
    let catalog = ODict [("Type", OName "Catalog"), ("Pages", ORef 2), ("OutputIntents", OArr [ODict [("S", ORef 13)]]), ("Names", ORef 8), ("Perms", ORef 9), ("AcroForm", ORef 10)]
        trailer = ODict [("Root", ORef 1), ("Info", ORef 11), ("ID", OArr [OStr "doc", ORef 12])]
        pages = ODict [("Type", OName "Pages"), ("Kids", OArr [])]
        findings = verify (PdfObjects "1.6" [catalog, pages] trailer)
        expected = [("6.4.2.1", 1), ("6.10.2", 11), ("6.10.4", 12), ("6.11", 11), ("6.15", 9), ("6.18", 8), ("6.22", 8), ("6.26", 10)]
    assertEqual (show findings) expected $
      [(x4Clause p, n) | p <- findings, x4Unchecked p, Just n <- [x4Object p]]

incompleteIntent :: TestTree
incompleteIntent =
  testCase "golem-pdf ADR 0016 I5: unresolved print condition strings are unchecked" $ do
    let intent = ODict [("S", OName "GTS_PDFX"), ("OutputConditionIdentifier", ORef 4), ("RegistryName", ORef 5), ("Info", ORef 6)]
        catalog = ODict [("Type", OName "Catalog"), ("OutputIntents", OArr [ORef 2])]
        trailer = ODict [("Root", ORef 1)]
        findings = verify (PdfObjects "1.6" [catalog, intent] trailer)
        expected = [("output-condition-identifier", 4), ("output-condition-registry", 5), ("output-condition-info", 6)]
    assertEqual (show findings) expected $
      [(x4Rule p, n) | p <- findings, x4Clause p == "6.4.2.1", x4Unchecked p, Just n <- [x4Object p]]

completedPdfs :: TestTree
completedPdfs =
  testCase "golem-pdf ADR 0016 A2: read the completed print PDFs of the CI books" $ do
    dir <- lookupEnv "GOLEM_X4_CI_DIR"
    forM_ dir $ \root -> do
      files <- sort . filter ((== ".pdf") . takeExtension) <$> listDirectory root
      let required = ["conformance-horizontal.pdf", "conformance-vertical.pdf", "figures.pdf"]
      assertBool ("incomplete PDF/X-4 fixtures: " <> show files) (all (`elem` files) required)
      qpdf <- optionalTool "qpdf" (findExecutable "qpdf")
      forM_ files $ \file -> do
        let path = root </> file
        forM_ qpdf $ \tool -> do
          (code, out, err) <- readProcessWithExitCode tool ["--check", path] ""
          assertEqual (path <> "\n" <> out <> err) ExitSuccess code
        findings <- verifyPdf <$> BS.readFile path
        -- One unregistered test CMYK output condition per book. The figures
        -- also use one gray and one RGB profile marked ICC v4.3.
        let skipped = filter x4Unchecked findings
            violations = nub [(x4Object p, (x4Clause p, x4Rule p)) | p <- findings, not (x4Unchecked p)]
            expected =
              [("6.4.2.1", "output-condition-info")]
                <> [rule | file == "figures.pdf", rule <- replicate 2 ("6.4.3.3", "print-icc-profile")]
        assertEqual (path <> ": unchecked rules") [] skipped
        assertEqual (path <> ": " <> show findings) expected (map snd violations)
