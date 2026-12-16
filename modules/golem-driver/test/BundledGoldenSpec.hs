{- | The commands that Golem implements in bundled Emet keep their outputs
(root ADR 0611 I1). Two books call every command that a bundled entry
implements: examples/driver/bundled/ once each in the ordinary way, and
test/fixtures/bundled-diagnostics/ once each with a diagnostic (out of
examples/driver/, whose books the PDF tests build without errors). For each book the
golden holds the semantic IR of each chapter (what golem inspect --as ir
shows), every diagnostic of the build with its code, severity, span and
message, the dependencies the evaluation collects (the import edges and
the files it reads), and the SHA-256 of every output of the four
targets. The goldens were written before root ADR 0611 changed the
bundled commands, and a command rewritten in bundled Emet later must
keep them.

The PDF takes the page of scripts/determinism/pdf-style.toml with the
fonts of the sample golden, and its hash is that of the dump of
'pdfDump', which normalises the version of Golem; the EPUB's is that of
'epubDump'; the HTML and the plain text are hashed as they are.
-}
module BundledGoldenSpec (bundledGoldenTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Pdf.Sha256 (sha256)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Project.Imports (ImportGraph (..), ImportSite (..))
import Golem.Syntax
import Golem.Syntax.ShowTree (showTree)
import OutputGoldenSpec (copyFonts, epubDump, pdfDump)
import Support (copyTree)
import System.FilePath (makeRelative, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.Golden (goldenVsStringDiff)

bundledGoldenTests :: TestTree
bundledGoldenTests =
  testGroup
    "the outputs of the commands that bundled Emet implements (root ADR 0611)"
    [ golden "root ADR 0611 I1: the ordinary calls of every bundled command keep their IR, diagnostics, dependencies and outputs" "../../examples/driver/bundled" "bundled",
      golden "root ADR 0611 I1: a call of every bundled command with a diagnostic keeps its IR, diagnostics, dependencies and outputs" "test/fixtures/bundled-diagnostics" "bundled-diagnostics"
    ]
  where
    golden name dir book =
      goldenVsStringDiff name (\ref new -> ["diff", "-u", ref, new]) ("test/golden/adr-0611-i1-" <> book <> ".txt") (record dir)

-- | The record of a book: its IR, diagnostics, dependencies and outputs.
record :: FilePath -> IO BL.ByteString
record dir = withSystemTempDirectory "golem-0611" $ \tmp -> do
  copyTree dir tmp
  copyFonts tmp
  style <- BS.readFile (tmp </> "style.toml")
  pdfStyle <- BS.readFile "../../scripts/determinism/pdf-style.toml"
  BS.writeFile (tmp </> "style.toml") (pdfStyle <> "\n[fonts.code]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n\n" <> style)
  evaluated <- evaluateProject Dev tmp
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetEpub, TargetHtml, TargetText], optProfile = Dev}
  outputs <- mapM (output tmp) (sort (brWritten r))
  pure . B.toLazyByteString . mconcat $
    ["# IR\n"]
      <> either (const ["(the project did not load)\n"]) irOf evaluated
      <> ["# diagnostics\n"]
      <> map (line . diagnosticLine) (brDiagnostics r)
      <> ["# dependencies\n"]
      <> either (map (line . ("project failure: " <>) . diagnosticLine) . pfDiagnostics) dependenciesOf evaluated
      <> ["# outputs\n"]
      <> outputs
  where
    line t = B.byteString (TE.encodeUtf8 t) <> "\n"
    irOf e =
      [ line ("## " <> T.pack (sfPath sf)) <> line (showTree fid (show (erDocument r)))
      | (fid, sf) <- Map.toList (projectSources (evProject e)),
        Just r <- [Map.lookup fid (evResults e)]
      ]
    dependenciesOf e =
      let ImportGraph graph = projectImports (evProject e)
          pathOf fid = maybe (T.pack (show fid)) (T.pack . sfPath) (Map.lookup fid (projectSources (evProject e)))
       in [line ("import " <> pathOf fid <> " -> " <> isPath site) | (fid, sites) <- Map.toList graph, (_, site) <- sites]
            <> [line ("read " <> T.pack f) | f <- Set.toList (evTableFiles e)]
    output tmp path = do
      bytes <- BS.readFile path
      let dumped
            | ".pdf" `isSuffixOf` path = BL.toStrict (pdfDump bytes)
            | ".epub" `isSuffixOf` path = BL.toStrict (epubDump bytes)
            | otherwise = bytes
      pure (B.string8 (makeRelative tmp path) <> "  " <> mconcat (map B.word8HexFixed (BS.unpack (sha256 dumped))) <> "\n")

diagnosticLine :: Diagnostic -> Text
diagnosticLine d =
  let DiagnosticCode c = diagCode d
      sp = diagSpan d
   in T.intercalate "\t" [c, T.pack (show (diagSeverity d)), T.pack (show (spanFile sp, spanStart sp, spanEnd sp)), diagMessage d]
