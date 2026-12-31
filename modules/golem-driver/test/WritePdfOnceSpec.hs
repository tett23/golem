{- | The PDF for print is serialized once when a file next to it needs its
bytes (root ADR 0881). The names of the tests have the numbers of the
invariants of the ADR. I3, the order of the files, is read in the code.
-}
module WritePdfOnceSpec (writePdfOnceTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Maybe (mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Golem.Driver
import Golem.Pdf (sha256)
import Golem.Syntax
import Numeric (showHex)
import Support
import System.FilePath (replaceFileName)
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

writePdfOnceTests :: TestTree
writePdfOnceTests =
  testGroup
    "the PDF is serialized once (root ADR 0881)"
    [ testCase "root ADR 0881 I1: with every set of the files next to it, the PDF is that of golem preflight" $
        forM_ books $ \(name, style, source) -> withSystemTempDirectory "golem-once" $ \dir -> do
          writeProject dir miniManifest style source []
          -- golem preflight, of the profile prod, keeps the PDF in memory and writes no file
          checked <- preflight (defaultPreflightOptions dir) {poFonts = fakeProvider}
          forM_ settings $ \setting -> do
            (pdf, _) <- written setting dir
            assertBool (name <> show setting) (Just pdf == prPdf checked),
      testCase "root ADR 0881 I2: every file next to the PDF names the SHA-256 of the file of the PDF" $
        forM_ books $ \(name, style, source) -> withSystemTempDirectory "golem-once" $ \dir -> do
          writeProject dir miniManifest style source []
          forM_ settings $ \setting@(sourceMap, forced) -> do
            (pdf, path) <- written setting dir
            let records = ["layout-map.json" | sourceMap] <> ["forced-print.json" | forced] <> ["plates.json" | "plates" `T.isPrefixOf` T.pack name]
            forM_ records $ \file -> do
              record <- BS.readFile (replaceFileName path file)
              case eitherDecodeStrict' record of
                Right (Object o) -> assertEqual (name <> show setting <> file) (Just (String (hex pdf))) (KeyMap.lookup "pdfSha256" o)
                other -> assertFailure (show other)
    ]
  where
    settings = [(sourceMap, forced) | sourceMap <- [False, True], forced <- [False, True]]
    books =
      [ ("one page", horizontalStyle, "本文\n"),
        ("pages", horizontalStyle, T.replicate 60 "長い段落の本文が続く。\n\n"),
        ("plates, one page", horizontalStyle <> plate, "[color red: 赤]と本文\n"),
        ("plates, pages", horizontalStyle <> plate, T.replicate 60 "[color red: 赤]の本文が続く。\n\n")
      ]
    plate = "\n[color.swatches.red]\nplates = { \"P red\" = 65535 }\n\n[[plate]]\nname = \"P red\"\nrole = \"spot\"\ncmyk = [0, 20000, 50000, 10000]\n"
    hex = T.concat . map (\b -> T.justifyRight 2 '0' (T.pack (showHex b ""))) . BS.unpack . sha256

-- | The PDF a build wrote, and its path.
written :: (Bool, Bool) -> FilePath -> IO (BS.ByteString, FilePath)
written (sourceMap, forced) dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optProfile = Prod, optFonts = fakeProvider, optSourceMap = sourceMap, optForcePrint = if forced then passed else Set.empty}
  filter isError (brDiagnostics r) @?= []
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [path] -> (,path) <$> BS.readFile path
    paths -> assertFailure (show paths)

passed :: Set.Set ForceCode
passed = Set.fromList (mapMaybe forcedCode ["G07120"])
