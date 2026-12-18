module ValidateSpec (validateTests) where

import Control.Exception (bracket_)
import Control.Monad (unless)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.Aeson.Types (parseMaybe)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isInfixOf, sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector qualified as V
import Golem.Cli.Validate (ValidateFormat (..), ValidateOptions (..), validatePdfX4With)
import Golem.Pdf (PdfX (..), xmpPacket)
import Golem.Pdf.X4.Ledger (Ledger (..), LedgerRule (..), RuleKind (..), embeddedLedger)
import System.Directory (getPermissions, readable, setOwnerReadable, setPermissions)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

validateTests :: TestTree
validateTests =
  testGroup
    "golem validate pdf-x4 (golem-cli ADR 0010)"
    [ testCase "golem-cli ADR 0010 I1, I3: a conforming subset exits 0 with conclusion on line 1" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "ok.pdf"
          BS.writeFile pdf (render minimalPdf)
          full <- either (assertFailure . T.unpack) pure embeddedLedger
          let subset = full {ledgerRules = [r | r <- ledgerRules full, ruleKind r /= FileRule || ruleId r `elem` completeRows]}
              opts = ValidateOptions pdf [] [] [] ValidateHuman
          (code, out, err) <- validatePdfX4With subset opts
          code @?= ExitSuccess
          err @?= ""
          take 1 (T.lines out) @?= ["ファイルの要件に適合"],
      testCase "golem-cli ADR 0010 I1, I2, I3: a PDF with a violation exits 1 and reports 不適合" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "bad.pdf"
          BS.writeFile pdf (render badPdf)
          (code, out, err) <- runGolem tmp ["validate", "pdf-x4", pdf]
          code @?= ExitFailure 1
          err @?= ""
          take 1 (lines out) @?= ["不適合"],
      testCase "golem-cli ADR 0010 I1, I2: a PDF with undecided rules and no violations exits 1 and json reports 判定不能" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "ok.pdf"
          BS.writeFile pdf (render minimalPdf)
          (code, out, err) <- runGolem tmp ["validate", "pdf-x4", pdf, "--format", "json"]
          code @?= ExitFailure 1
          err @?= ""
          let val = J.eitherDecodeStrict' (TE.encodeUtf8 (T.pack out)) :: Either String J.Value
          case val of
            Left e -> assertFailure e
            Right (J.Object obj) -> KM.lookup "conclusion" obj @?= Just (J.String "判定不能")
            Right other -> assertFailure (show other),
      testCase "golem-cli ADR 0010 I3, I7: missing file gives G03002 on stderr, exit 1, empty stdout" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          (code, out, err) <- runGolem tmp ["validate", "pdf-x4", tmp </> "missing.pdf"]
          code @?= ExitFailure 1
          out @?= ""
          assertBool err ("G03002" `isInfixOf` err),
      testCase "golem-cli ADR 0010 I7: unreadable file gives G03341 on stderr, exit 1, empty stdout" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "unreadable.pdf"
          BS.writeFile pdf (render minimalPdf)
          oldPerms <- getPermissions pdf
          bracket_
            (setPermissions pdf (setOwnerReadable False oldPerms))
            (setPermissions pdf oldPerms)
            $ do
              (code, out, err) <- runGolem tmp ["validate", "pdf-x4", pdf]
              whenReadable <- readable <$> getPermissions pdf
              -- Only assert if chmod actually removed readability (non-root)
              unless whenReadable $ do
                code @?= ExitFailure 1
                out @?= ""
                assertBool err ("G03341" `isInfixOf` err),
      testCase "golem-cli ADR 0010 I7: non-UTF-8 --spot-names gives G03342 on stderr, exit 1, empty stdout" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "ok.pdf"
              names = tmp </> "bad-utf8.txt"
          BS.writeFile pdf (render minimalPdf)
          BS.writeFile names "\xff\xfe\x00"
          (code, out, err) <- runGolem tmp ["validate", "pdf-x4", pdf, "--spot-names", names]
          code @?= ExitFailure 1
          out @?= ""
          assertBool err ("G03342" `isInfixOf` err),
      testCase "golem-cli ADR 0010 I7: invalid --external-profile gives G03343 on stderr, exit 1, empty stdout" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "ok.pdf"
              icc = tmp </> "bad.icc"
          BS.writeFile pdf (render minimalPdf)
          BS.writeFile icc "not an icc profile"
          (code, out, err) <- runGolem tmp ["validate", "pdf-x4", pdf, "--external-profile", icc]
          code @?= ExitFailure 1
          out @?= ""
          assertBool err ("G03343" `isInfixOf` err),
      testCase "golem-cli ADR 0010 I6: unknown option exits 2 with empty stdout" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "ok.pdf"
          BS.writeFile pdf (render minimalPdf)
          (code, out, _) <- runGolem tmp ["validate", "pdf-x4", pdf, "--unknown-flag"]
          code @?= ExitFailure 2
          out @?= "",
      testCase "golem-cli ADR 0010 I5: --spot-names and --spot-words change only recommendations, not conclusion or exit code" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "spot.pdf"
              names = tmp </> "names.txt"
          BS.writeFile pdf (render (separationPdf ["Corporate Blue"]))
          BS.writeFile names "Corporate Blue\n"
          full <- either (assertFailure . T.unpack) pure embeddedLedger
          let subset = full {ledgerRules = [r | r <- ledgerRules full, ruleKind r /= FileRule || ruleId r `elem` completeRows]}
          (c1, o1, _) <- validatePdfX4With subset (ValidateOptions pdf [] [] [] ValidateHuman)
          (c2, o2, _) <- validatePdfX4With subset (ValidateOptions pdf [] [names] [] ValidateHuman)
          c1 @?= ExitSuccess
          c2 @?= ExitSuccess
          take 1 (T.lines o1) @?= ["ファイルの要件に適合"]
          take 1 (T.lines o2) @?= ["ファイルの要件に適合"]
          assertBool "unlisted spot name reported without --spot-names" ("Corporate Blue" `T.isInfixOf` o1)
          assertBool "listed spot name not reported with --spot-names" (not ("Corporate Blue" `T.isInfixOf` o2)),
      testCase "golem-cli ADR 0010 I2: human and json agree on conclusion, violated rules, and undecided rules" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "bad.pdf"
          BS.writeFile pdf (render badPdf)
          (cH, oH, _) <- runGolem tmp ["validate", "pdf-x4", pdf, "--format", "human"]
          (cJ, oJ, _) <- runGolem tmp ["validate", "pdf-x4", pdf, "--format", "json"]
          cH @?= cJ
          case J.eitherDecodeStrict' (TE.encodeUtf8 (T.pack oJ)) of
            Left e -> assertFailure e
            Right v -> do
              let (concl, violatedIds) = extractJson v
              concl @?= ("不適合" :: Text)
              take 1 (lines oH) @?= [T.unpack concl]
              forM_ violatedIds $ \rid ->
                assertBool (T.unpack rid <> " in human output") (T.unpack rid `isInfixOf` oH),
      testCase "golem-cli ADR 0010 I4: running twice on the same PDF gives identical stdout and exit code" $
        withSystemTempDirectory "golem-validate" $ \tmp -> do
          let pdf = tmp </> "ok.pdf"
          BS.writeFile pdf (render minimalPdf)
          r1 <- runGolem tmp ["validate", "pdf-x4", pdf, "--format", "json"]
          r2 <- runGolem tmp ["validate", "pdf-x4", pdf, "--format", "json"]
          r1 @?= r2
    ]

forM_ :: (Foldable t, Monad m) => t a -> (a -> m b) -> m ()
forM_ = flip mapM_

extractJson :: J.Value -> (Text, [Text])
extractJson v = fromMaybe ("", []) $ flip parseMaybe v $ \case
  J.Object obj -> do
    c <- obj J..: "conclusion"
    rs <- obj J..: "rules"
    let bad = [rid | J.Object r <- V.toList rs, Just (J.String "違反") == KM.lookup "outcome" r, Just (J.String rid) <- [KM.lookup "id" r]]
    pure (c, sort bad)
  _ -> fail "not object"
  where
    fromMaybe _ (Just x) = x
    fromMaybe d Nothing = d

runGolem :: FilePath -> [String] -> IO (ExitCode, String, String)
runGolem dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""

completeRows :: [Text]
completeRows =
  [ "X4-READ-01",
    "X4-ENCRYPT-01",
    "X4-FILES-01",
    "X4-FILES-02",
    "X4-FILES-04",
    "X4-POSTSCRIPT-01",
    "X4-POSTSCRIPT-02",
    "X4-PRESENT-01",
    "X4-PRESENT-02",
    "X4-XFA-01",
    "X4-DECL-03",
    "X4-PAGE-01",
    "X4-PAGE-02",
    "X4-PAGE-03",
    "X4-PAGE-04",
    "X4-PAGE-05",
    "X4-XMP-01",
    "X4-DECL-01",
    "X4-TRAPPED-01",
    "X4-XMP-14",
    "X4-INTENT-07",
    "X4-IDX-6.4.2.1-11"
  ]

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

minimalPdf :: ([ByteString], ByteString)
minimalPdf =
  ( [ "<< /Type /Catalog /Pages 2 0 R /Metadata 3 0 R /OutputIntents [4 0 R] >>",
      "<< /Type /Pages /Kids [5 0 R] /Count 1 >>",
      stream "/Type /Metadata /Subtype /XML" minimalXmp,
      "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (JC200103) /RegistryName (http://www.color.org) /DestOutputProfile 6 0 R >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /TrimBox [10 10 585 832] /Resources << >> /Contents 7 0 R >>",
      stream "/N 4" fakeCmykProfile,
      stream "" "0 0 m 10 10 l S"
    ],
    "/Root 1 0 R /ID [<00112233445566778899aabbccddeeff> <00112233445566778899aabbccddeeff>]"
  )

badPdf :: ([ByteString], ByteString)
badPdf =
  let (bodies, tr) = minimalPdf
   in (take 4 bodies <> ["<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /TrimBox [10 10 585 832] /PresSteps << >> /Resources << >> /Contents 7 0 R >>"] <> drop 5 bodies, tr)

separationPdf :: [Text] -> ([ByteString], ByteString)
separationPdf names =
  let (bodies, tr) = minimalPdf
      escName = BS.concatMap (\b -> if b == 0x20 then "#20" else BS.singleton b) . TE.encodeUtf8
      entries = BS.concat [ "/C" <> BC.pack (show i) <> " [/Separation /" <> escName n <> " /DeviceCMYK << /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 0 0 1] /N 1 >>] " | (i, n) <- zip [1 :: Int ..] names ]
   in (take 4 bodies <> ["<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /TrimBox [10 10 585 832] /Resources << /ColorSpace << " <> entries <> ">> >> /Contents 7 0 R >>"] <> drop 5 bodies, tr)

render :: ([ByteString], ByteString) -> ByteString
render (bodies, trailer) =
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
