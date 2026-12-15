{-# LANGUAGE CPP #-}

module SpecimenSpec (specimenTests) where

import Control.Monad (forM_, unless)
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf)
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import Golem.Pdf.Import (ImportedPage (ipContent), contentOperations, importPage)
import System.Directory (createDirectory, doesPathExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (IOMode (..), withBinaryFile)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), StdStream (..), proc, readCreateProcessWithExitCode, waitForProcess, withCreateProcess)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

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
                noto <- BS.readFile notoPath
                serif <- BS.readFile serifPath
                let source = TE.encodeUtf8 "[ivs \"U+E0101\": 㐂]\n\n[cid 1403 font=\"body\" collection=\"Adobe-Identity\": 日]\n\n[ot-features \"-liga\": office]\n\n[font-axes axes=\"wght=650\": Example]\n"
                    input = request source noto serif
                (code, pdf, diagnostics) <- runSpecimen root [] input
                code @?= ExitSuccess
                diagnostics @?= "[]\n"
                assertBool "PDF header" ("%PDF-" `BS.isPrefixOf` pdf)
                runSpecimen root [] input >>= (@?= (code, pdf, diagnostics))
                doesPathExist (root </> "build") >>= (@?= False),
        testCase "I1: each control changes the glyphs or their places that the specimen draws" $
          withSystemTempDirectory "golem-specimen-controls" $ \root -> do
            available <- capabilities root
            if not available
              then pure ()
              else do
                noto <- BS.readFile notoPath
                serif <- BS.readFile serifPath
                let glyphsOf source = do
                      (code, pdf, diagnostics) <- runSpecimen root [] (request (TE.encodeUtf8 source) noto serif)
                      code @?= ExitSuccess
                      diagnostics @?= "[]\n"
                      drawnGlyphs pdf
                    differ what on off = assertBool (what <> ": " <> show (on, off)) (not (null on) && on /= off)
                ivs <- glyphsOf "[ivs \"U+E0101\": 㐂]\n"
                noIvs <- glyphsOf "㐂\n"
                differ "the variation selector chooses another glyph" (map gId ivs) (map gId noIvs)
                cid <- glyphsOf "[cid 1403 font=\"body\" collection=\"Adobe-Identity\": 日]\n"
                noCid <- glyphsOf "日\n"
                differ "the CID chooses another glyph" (map gId cid) (map gId noCid)
                map gId cid @?= ["<057B>"]
                withoutLiga <- glyphsOf "[ot-features \"-liga\": office]\n"
                withLiga <- glyphsOf "office\n"
                assertBool ("-liga draws the letters of the ligature one by one: " <> show (withoutLiga, withLiga)) (length withoutLiga > length withLiga && not (null withLiga))
                bold <- glyphsOf "[font-axes axes=\"wght=650\": Example]\n"
                regular <- glyphsOf "[font-axes axes=\"wght=400\": Example]\n"
                map gId bold @?= map gId regular
                differ "the weight moves the glyphs after the first" (map gX bold) (map gX regular),
        testCase "I2: a normal build typesets the same manuscript and fonts as local files of its project" $
          withSystemTempDirectory "golem-specimen-control" $ \root -> do
            noto <- BS.readFile notoPath
            serif <- BS.readFile serifPath
            createDirectory (root </> "fonts")
            BS.writeFile (root </> "fonts" </> "ja.otf") noto
            BS.writeFile (root </> "fonts" </> "latin.ttf") serif
            BS.writeFile (root </> "manifest.toml") controlManifest
            BS.writeFile (root </> "style.toml") controlStyle
            BS.writeFile (root </> "sample.gm") controlsSource
            (code, _, diagnostics) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf", "--format", "json"]) {cwd = Just root} ""
            assertEqual diagnostics ExitSuccess code
            pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory (root </> "build" </> "pdf")
            normal <- case pdfs of
              [pdf] -> BS.readFile (root </> "build" </> "pdf" </> pdf) >>= drawnGlyphs
              _ -> assertFailure ("expected one PDF, got " <> show pdfs)
            assertBool "the normal build draws glyphs" (not (null normal))
            withSystemTempDirectory "golem-specimen-control-isolated" $ \transport -> do
              available <- capabilities transport
              if not available
                then pure ()
                else do
                  (specimenCode, pdf, specimenDiagnostics) <- runSpecimen transport [] (request controlsSource noto serif)
                  specimenCode @?= ExitSuccess
                  specimenDiagnostics @?= "[]\n"
                  specimen <- drawnGlyphs pdf
                  map gId specimen @?= map gId normal,
        testCase "I2: a host project and an existing manuscript import remain outside the specimen input" $
          withSystemTempDirectory "golem-specimen-outside" $ \root -> do
            available <- capabilities root
            if not available
              then pure ()
              else do
                serif <- BS.readFile serifPath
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

notoPath, serifPath :: FilePath
notoPath = "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf"
serifPath = "../../examples/driver/tempest/fonts/SourceSerifVariable-Roman.ttf"

-- | A glyph that a page draws: its glyph and the x of its text matrix.
data Glyph = Glyph {gId :: BS.ByteString, gX :: BS.ByteString}
  deriving stock (Eq, Show)

-- | The glyphs of the first page of a PDF, in the order of its content stream.
drawnGlyphs :: BS.ByteString -> IO [Glyph]
drawnGlyphs pdf = do
  content <- either (assertFailure . show) (pure . ipContent) (importPage 1 pdf)
  operations <- maybe (assertFailure "unreadable PDF content operations") pure (contentOperations content)
  pure (go "" operations)
  where
    go _ (("Tm", [_, _, _, _, x, _]) : rest) = go x rest
    go x (("Tj", [glyph]) : rest) = Glyph glyph x : go x rest
    go x (_ : rest) = go x rest
    go _ [] = []

-- | The four controls of the specimen in one manuscript.
controlsSource :: BS.ByteString
controlsSource = TE.encodeUtf8 "[ivs \"U+E0101\": 㐂]\n\n[cid 1403 font=\"body\" collection=\"Adobe-Identity\": 日]\n\n[ot-features \"-liga\": office]\n\n[font-axes axes=\"wght=650\": Example]\n"

-- | The manifest of the specimen, as a project of its own.
controlManifest :: BS.ByteString
controlManifest =
  BC.unlines
    [ "chapters = [\"sample.gm\"]",
      "[metadata]",
      "id = \"urn:uuid:ec46b779-cd90-442d-9c25-ad779a5cc090\"",
      "title = \"Font specimen\"",
      "language = \"ja\"",
      "date = 2000-01-01",
      "[targets.pdf]",
      "[source]",
      "paragraph-separator = \"line\""
    ]

-- | The fixed style of the specimen with the fonts as files of the project.
controlStyle :: BS.ByteString
controlStyle =
  BC.unlines
    [ "[page]",
      "size = \"A5\"",
      "binding = \"left\"",
      "writing-mode = \"horizontal\"",
      "[page.grid]",
      "font-size = \"18pt\"",
      "characters = 18",
      "lines = 18",
      "line-pitch = \"24pt\"",
      "columns = 1",
      "position = { top = \"18mm\", gutter = \"20mm\" }",
      "[fonts.body]",
      "ja = \"fonts/ja.otf\"",
      "latin = \"fonts/latin.ttf\""
    ]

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
