{- | golem build and golem preflight with --publication (root ADR 0664): the
inputs fixed in publication.lock.json, refused when a file differs, and the
same outputs wherever the project is.
-}
module PublicationSpec (publicationTests) where

import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Driver.Publication
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Syntax
import Support (copyTree)
import System.Directory (copyFile, createDirectoryIfMissing, doesFileExist, listDirectory, removeFile)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The project of scripts/determinism/ with its PDF style.toml, the fonts and a publication file.
publicationProject :: FilePath -> IO ()
publicationProject tmp = do
  copyTree "../../scripts/determinism" tmp
  removeFile (tmp </> "hashes.txt")
  BS.readFile (tmp </> "pdf-style.toml") >>= BS.writeFile (tmp </> "style.toml")
  removeFile (tmp </> "pdf-style.toml")
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "fonts/ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
  createDirectoryIfMissing True (tmp </> "profiles")
  BS.writeFile (tmp </> "profiles/lint.toml") "rules = []\n"
  BS.writeFile (tmp </> "profiles/body.ktav") "recipe\n"
  BS.writeFile (tmp </> "profiles/preflight.toml") "based-on = \"print\"\n"
  BS.writeFile (tmp </> "publication.toml") . TE.encodeUtf8 . T.unlines $
    [ "version = 1",
      "[selection]",
      "label = \"house\"",
      "book = \"vol1\"",
      "author = \"writer\"",
      "[profiles.house]",
      "kind = \"label\"",
      "locked = [\"trim\"]",
      "trim = { width = \"148mm\", height = \"210mm\" }",
      "preflight = \"profiles/preflight.toml\"",
      "[profiles.vol1]",
      "kind = \"book\"",
      "lint = \"profiles/lint.toml\"",
      "[profiles.writer]",
      "kind = \"author\"",
      "fonts = { body = { ja = \"fonts/ja.otf\", latin = \"fonts/latin.otf\", recipe = \"profiles/body.ktav\" } }"
    ]

load :: FilePath -> IO (Either ([Diagnostic], [DiagnosticCode]) PublicationInputs)
load tmp = either (\(ds, _) -> Left (ds, map diagCode ds)) Right <$> loadPublication tmp (tmp </> "publication.toml")

-- | The PDF and publication.lock.json of a build with --publication.
built :: FilePath -> IO (BS.ByteString, BS.ByteString)
built tmp = do
  inputs <- load tmp >>= either (assertFailure . show . snd) pure
  r <- build (defaultOptions tmp) {optFiles = publicationFiles inputs (diskFiles tmp), optTargets = Just [TargetPdf]}
  assertBool ("no error: " <> T.unpack (renderJson (brSources r) (brDiagnostics r))) (not (any isError (brDiagnostics r)))
  pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory (tmp </> "build" </> "pdf")
  pdf <- case pdfs of
    [p] -> BS.readFile (tmp </> "build" </> "pdf" </> p)
    _ -> assertFailure ("one PDF: " <> show pdfs)
  lock <- BS.readFile (tmp </> lockFileName)
  pure (pdf, lock)

publicationTests :: TestTree
publicationTests =
  testGroup
    "--publication (root ADR 0664)"
    [ testCase "root_adr0664_a1_replay: two places give the same PDF and the same lock" $
        withSystemTempDirectory "golem-publication-a" $ \a ->
          withSystemTempDirectory "golem-publication-b" $ \b -> do
            publicationProject a
            publicationProject b
            (pdfA, lockA) <- built a
            (pdfB, lockB) <- built b
            assertEqual "lock" lockA lockB
            assertEqual "PDF" pdfA pdfB
            inputs <- load a >>= either (assertFailure . show . snd) pure
            style <- filesRead (publicationFiles inputs (diskFiles a)) "style.toml"
            assertBool "the trim of the label" ("148mm" `BS.isInfixOf` style)
            assertBool "no absolute path in the lock" (not (TE.encodeUtf8 (T.pack a) `BS.isInfixOf` lockA)),
      testCase "root_adr0664_i2_lock: one byte of a fixed file differs: refused, and the lock is kept" $
        withSystemTempDirectory "golem-publication" $ \tmp -> do
          publicationProject tmp
          _ <- load tmp >>= either (assertFailure . show . snd) pure
          before <- BS.readFile (tmp </> lockFileName)
          BS.writeFile (tmp </> "profiles/lint.toml") "rules = [] \n"
          load tmp >>= \case
            Left (_, codes) -> codes @?= [DiagnosticCode "G03423"]
            Right _ -> assertFailure "resolved"
          kept <- BS.readFile (tmp </> lockFileName)
          kept @?= before
          removeFile (tmp </> lockFileName)
          load tmp >>= either (assertFailure . show . snd) (const (pure ())),
      testCase "root ADR 0797 A11: a trim replaces the panels of size, and the folds left over warn and do not stop the PDF" $
        withSystemTempDirectory "golem-publication" $ \tmp -> do
          publicationProject tmp
          style <- TE.decodeUtf8 <$> BS.readFile (tmp </> "style.toml")
          BS.writeFile (tmp </> "style.toml") . TE.encodeUtf8 $
            T.replace "size = \"B6\"\nbinding = \"right\"" "size = { panels = [\"210mm\", \"210mm\"], height = \"297mm\" }\nlayout = \"single\"\nbleed = \"3mm\"\nfolds = [\"panels\", \"74mm\", \"210mm\"]\nfold-marks = \"dashed\"" (T.replace "gutter =" "left =" (T.replace "bottom-outside" "bottom-right" style))
          inputs <- load tmp >>= either (assertFailure . show . snd) pure
          r <- build (defaultOptions tmp) {optProfile = Prod, optFiles = publicationFiles inputs (diskFiles tmp), optTargets = Just [TargetPdf], optMarks = JapaneseMarks}
          map diagMessage (filter isError (brDiagnostics r)) @?= []
          assertBool "a PDF" (any (".pdf" `isSuffixOf`) (brWritten r))
          -- "panels" without panels, and 210 mm out of the MediaBox of a page of 148 mm
          length [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07173"] @?= 2,
      testCase "root_adr0664_i2_lock: a style that changes the locked trim: refused before a lock is written" $
        withSystemTempDirectory "golem-publication" $ \tmp -> do
          publicationProject tmp
          BS.writeFile (tmp </> "profiles/a4.toml") "[page]\nsize = \"A4\"\n"
          BS.writeFile (tmp </> "publication.toml") . TE.encodeUtf8 . T.unlines $
            [ "version = 1",
              "[selection]",
              "label = \"house\"",
              "book = \"vol1\"",
              "[profiles.house]",
              "kind = \"label\"",
              "locked = [\"trim\"]",
              "[profiles.vol1]",
              "kind = \"book\"",
              "style = \"profiles/a4.toml\""
            ]
          load tmp >>= \case
            Left (_, codes) -> codes @?= [DiagnosticCode "G03421"]
            Right _ -> assertFailure "resolved"
          missing <- not <$> doesFileExist (tmp </> lockFileName)
          assertBool "no lock" missing,
      testCase "root_adr0665_a1_restore: two workspaces with suite.lock.toml record suiteSha256 and build identical PDFs" $
        withSystemTempDirectory "golem-suite-a" $ \a ->
          withSystemTempDirectory "golem-suite-b" $ \b -> do
            let suiteToml =
                  TE.encodeUtf8 . T.unlines $
                    ["version = 1"]
                      <> concatMap
                        ( \tid ->
                            [ "[tools." <> tid <> "]",
                              "repository = \"https://github.com/tett23/" <> tid <> "\"",
                              "version = \"0.1.0\"",
                              "commit = \"0123456789abcdef0123456789abcdef01234567\"",
                              "source-sha256 = \"" <> T.replicate 64 "a" <> "\"",
                              "purpose = \"suite\"",
                              "dependencies = []",
                              "source-only = true",
                              "artifacts = {}"
                            ]
                        )
                        ["aleph", "emet", "golem", "ktav", "mimoid", "panini-lint", "peg-hs", "shem", "sofel"]
            publicationProject a
            publicationProject b
            BS.writeFile (a </> "suite.lock.toml") suiteToml
            BS.writeFile (b </> "suite.lock.toml") suiteToml
            (pdfA, lockA) <- built a
            (pdfB, lockB) <- built b
            assertEqual "lock" lockA lockB
            assertEqual "PDF" pdfA pdfB
            assertBool "suiteSha256 recorded" ("\"suiteSha256\"" `BS.isInfixOf` lockA),
      testCase "root_adr0665_i2_hash: invalid suite.lock.toml is refused before typesetting" $
        withSystemTempDirectory "golem-suite-bad" $ \tmp -> do
          publicationProject tmp
          BS.writeFile (tmp </> "suite.lock.toml") "version = 1\n[tools.golem]\n"
          load tmp >>= \case
            Left (_, codes) -> codes @?= [DiagnosticCode "G03422"]
            Right _ -> assertFailure "expected suite lock refusal"
    ]
