{-# LANGUAGE CPP #-}

module SpecimenSpec (specimenTests) where

import Control.Monad (forM_, unless)
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as BL
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import System.Directory (doesPathExist)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (IOMode (..), withBinaryFile)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), StdStream (..), proc, waitForProcess, withCreateProcess)
#if defined(darwin_HOST_OS)
import System.Process (readCreateProcessWithExitCode)
#endif
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

specimenTests :: TestTree
specimenTests =
  testGroup
    "root ADR 0688"
    $ [ testCase "I3: advertises a versioned contract and fails closed without a native boundary" $
          withSystemTempDirectory "golem-specimen-capability" $ \root -> do
            available <- capabilities root
            available @?= (os == "darwin")
            unless available $ do
              (code, pdf, diagnostics) <- runSpecimen root [] (request "" "" "")
              code @?= ExitFailure 1
              pdf @?= BS.empty
              assertBool (show diagnostics) ("specimen-isolation-unavailable" `BS.isInfixOf` diagnostics),
        testCase "I1, A1: the isolated executable renders IVS, CID, features and inline axes" $
          withSystemTempDirectory "golem-specimen-font" $ \root -> do
            available <- capabilities root
            if not available
              then pure ()
              else do
                noto <- BS.readFile "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf"
                serif <- BS.readFile "../../examples/driver/tempest/fonts/SourceSerifVariable-Roman.ttf"
                let source = TE.encodeUtf8 "[ivs \"U+E0101\": 㐂]\n\n[cid 1403 font=\"body\" collection=\"Adobe-Identity\": 日]\n\n[ot-features \"-liga\": office]\n\n[font-axes axes=\"wght=650\": Example]\n"
                    input = request source noto serif
                (code, pdf, diagnostics) <- runSpecimen root [] input
                code @?= ExitSuccess
                diagnostics @?= "[]\n"
                assertBool "PDF header" ("%PDF-" `BS.isPrefixOf` pdf)
                runSpecimen root [] input >>= (@?= (code, pdf, diagnostics))
                doesPathExist (root </> "build") >>= (@?= False),
        testCase "I2: a host project and an existing manuscript import remain outside the specimen input" $
          withSystemTempDirectory "golem-specimen-outside" $ \root -> do
            available <- capabilities root
            if not available
              then pure ()
              else do
                serif <- BS.readFile "../../examples/driver/tempest/fonts/SourceSerifVariable-Roman.ttf"
                BS.writeFile (root </> "secret.gm") "@set marker = \"HOST ONLY CANARY\"\n"
                BS.writeFile (root </> "manifest.toml") "not a specimen manifest"
                (success, fontPdf, diagnostics) <- runSpecimen root [] (request "Example.\n" "" serif)
                success @?= ExitSuccess
                diagnostics @?= "[]\n"
                assertBool "ignores the ambient manifest" ("%PDF-" `BS.isPrefixOf` fontPdf)
                (code, pdf, outsideDiagnostic) <- runSpecimen root [] (request "@import secret.gm * as hidden\n\n[= hidden.marker]\n" "" serif)
                code @?= ExitFailure 1
                pdf @?= BS.empty
                assertBool (show outsideDiagnostic) ("G03002" `BS.isInfixOf` outsideDiagnostic)
                BS.readFile (root </> "secret.gm") >>= (@?= "@set marker = \"HOST ONLY CANARY\"\n")
                doesPathExist (root </> "build") >>= (@?= False),
        testCase "I3: a truncated or oversized request does not return PDF bytes" $
          withSystemTempDirectory "golem-specimen-invalid" $ \root -> do
            available <- capabilities root
            if not available
              then pure ()
              else do
                forM_ ["GSP1", "GSP1\255\255\255\255"] $ \input -> do
                  (code, pdf, diagnostics) <- runSpecimen root [] input
                  code @?= ExitFailure 1
                  pdf @?= BS.empty
                  assertBool (show diagnostics) ("specimen-invalid-input" `BS.isInfixOf` diagnostics)
      ]
      <> platformTests

platformTests :: [TestTree]
#if defined(darwin_HOST_OS)
platformTests =
  [ testCase "I2: the native boundary closes inherited descriptors and denies host read, write, network and process creation" $
        withSystemTempDirectory "golem-specimen-kernel" $ \root -> do
          let executable = root </> "specimen-boundary"
              input = root </> "canary.input"
              output = root </> "canary.output"
          BS.writeFile input "HOST ONLY CANARY"
          (built, _, compilerError) <- readCreateProcessWithExitCode
            (proc "/usr/bin/cc" ["-Wall", "-Wextra", "-Werror", "test/specimen-boundary.c", "cbits/specimen-isolation.c", "-o", executable]) ""
          assertBool compilerError (built == ExitSuccess)
          (checked, _, errors) <- readCreateProcessWithExitCode (proc executable [input, output]) ""
          assertBool errors (checked == ExitSuccess)
          doesPathExist output >>= (@?= False)
  ]
#else
platformTests = []
#endif

capabilities :: FilePath -> IO Bool
capabilities root = do
  (code, out, err) <- runSpecimen root ["--capabilities"] BS.empty
  code @?= ExitSuccess
  err @?= BS.empty
  either assertFailure pure (J.eitherDecodeStrict' out >>= parseEither capability)
  where
    capability :: J.Value -> Parser Bool
    capability = J.withObject "specimen capability" $ \obj -> do
      version <- obj J..: "version"
      if (version :: Int) == 1 then obj J..: "available" else fail "unknown specimen version"

request :: BS.ByteString -> BS.ByteString -> BS.ByteString -> BS.ByteString
request manuscript japanese latin =
  BL.toStrict . Builder.toLazyByteString $
    Builder.byteString "GSP1" <> foldMap field [manuscript, japanese, latin]
  where
    field bytes =
      Builder.word32BE (fromIntegral (BS.length bytes) :: Word32) <> Builder.byteString bytes

runSpecimen :: FilePath -> [String] -> BS.ByteString -> IO (ExitCode, BS.ByteString, BS.ByteString)
runSpecimen root args requestBytes = do
  let file name = root </> name
  BS.writeFile (file "transport.input") requestBytes
  code <- withBinaryFile (file "transport.input") ReadMode $ \input ->
    withBinaryFile (file "transport.pdf") WriteMode $ \output ->
      withBinaryFile (file "transport.json") WriteMode $ \errors ->
        withCreateProcess (proc "golem" ("specimen" : args)) {cwd = Just root, std_in = UseHandle input, std_out = UseHandle output, std_err = UseHandle errors} $ \_ _ _ process ->
          waitForProcess process
  (,,) code <$> BS.readFile (file "transport.pdf") <*> BS.readFile (file "transport.json")
