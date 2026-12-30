{- | golem build and golem preflight with --publication (root ADR 0664): the
inputs fixed in publication.lock.json, refused when a file differs, and the
same outputs wherever the project is.
-}
module PublicationSpec (publicationTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Driver.Version (golemVersion)
import Golem.Evaluate.Publication
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (PdfInput (..))
import Support (chapterMasters, copyTree, fakeProvider, layoutPages, writeTexts)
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
load tmp = either ((\ds -> Left (ds, map diagCode ds)) . failureDiagnostics) Right <$> loadPublication (FixInputs golemVersion) (diskFiles tmp) tmp (tmp </> "publication.toml")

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
  lock <- BS.readFile (tmp </> "publication.lock.json")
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
          before <- BS.readFile (tmp </> "publication.lock.json")
          BS.writeFile (tmp </> "profiles/lint.toml") "rules = [] \n"
          load tmp >>= \case
            Left (_, codes) -> codes @?= [DiagnosticCode "G03423"]
            Right _ -> assertFailure "resolved"
          kept <- BS.readFile (tmp </> "publication.lock.json")
          kept @?= before
          removeFile (tmp </> "publication.lock.json")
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
          missing <- not <$> doesFileExist (tmp </> "publication.lock.json")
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
            Right _ -> assertFailure "expected suite lock refusal",
      testCase "root_adr0848_i5_i6_equivalence: the table of contents, the index and the variables of each book are of its own sheets and pages" $
        withSystemTempDirectory "golem-editions" $ \tmp -> do
          editionProject tmp
          let own = diskFiles tmp
          inputs <- loadPublication WithoutLock own tmp (tmp </> "editions/bunko.toml") >>= either (assertFailure . show . failureDiagnostics) pure
          book <- pagesOf tmp own
          edition <- pagesOf tmp (publicationFiles inputs own)
          forM_ [(book, ["一", "二", "奥付"], "単行本"), (edition, ["一", "二", "解説", "奥付"], "文庫")] $ \(pages, titles, name) -> do
            contents <- maybe (assertFailure "no page") pure (listToMaybe pages)
            -- each entry has the page of its heading
            [(t, n) | l <- contents, t <- titles, Just n <- [T.stripPrefix t (T.filter (`notElem` ("…・ " :: String)) l)]]
              @?= [(t, digits n) | t <- titles, n <- take 1 [i | (i, ls) <- zip [1 :: Int ..] pages, i > 1, t `elem` ls]]
            let marked = [i | (i, ls) <- zip [1 :: Int ..] pages, any ("の港" `T.isInfixOf`) ls]
            [T.filter (/= '　') l | l <- last pages, "函館" `T.isInfixOf` l] @?= ["函館" <> digits n | n <- marked]
            assertBool ("the name of the book: " <> show (drop (length pages - 2) pages)) (any (name `elem`) pages)
          assertBool "the pages differ" (length book /= length edition)
    ]
  where
    -- the page numbers of a vertical book are written in kanji
    digits n
      | n < 10 = digit n
      | otherwise = (if n < 20 then "" else digit (n `div` 10)) <> "十" <> (if n `mod` 10 == 0 then "" else digit (n `mod` 10))
    digit k = T.take 1 (T.drop k "〇一二三四五六七八九")

{- | A vertical book in B6 and its edition of 105 mm x 148 mm with a
commentary, from the same sheets (root ADR 0848).
-}
editionProject :: FilePath -> IO ()
editionProject tmp = do
  createDirectoryIfMissing True (tmp </> "editions")
  writeTexts
    tmp
    [ ("manifest.toml", manifest ["toc.gm", "one.gm", "two.gm", "back.gm"] "単行本"),
      ("editions/bunko-manifest.toml", manifest ["toc.gm", "one.gm", "two.gm", "essay.gm", "back.gm"] "文庫"),
      ("style.toml", style "\"B6\"" 20 10),
      ("editions/bunko-style.toml", style "{ width = \"105mm\", height = \"148mm\" }" 14 7),
      ("editions/bunko.toml", "version = 1\n[selection]\nbook = \"bunko\"\n[profiles.bunko]\nkind = \"book\"\nmanifest = \"editions/bunko-manifest.toml\"\nstyle = \"editions/bunko-style.toml\"\noutput = \"bunko\"\n"),
      ("toc.gm", "@toc depth=1\n"),
      ("one.gm", "# 一\n\n" <> body),
      ("two.gm", "# 二\n\n[index reading=はこだて: 函館]の港。\n\n" <> body),
      ("essay.gm", "# 解説\n\n" <> body),
      ("back.gm", "# 奥付\n\n[= vars.edition_name]\n\n@index\n")
    ]
  where
    body = T.intercalate "\n" (replicate 6 "これは本文の段落である。海は暗く、船は進む。波の音が遠くまで聞こえていた。\n")
    manifest chapters name = manifestToml testManifest {tmChapters = chapters, tmTargets = ["pdf"], tmExtra = "\n[vars]\nedition_name = \"" <> name <> "\"\n"}
    style :: T.Text -> Int -> Int -> T.Text
    style size characters lines' =
      "[page]\nsize = "
        <> size
        <> "\nbinding = \"right\"\nwriting-mode = \"vertical\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = "
        <> T.pack (show characters)
        <> "\nlines = "
        <> T.pack (show lines')
        <> "\nline-pitch = \"22H\"\ncolumns = 1\nposition = { top = \"10mm\", gutter = \"12mm\" }\n\n[headings.1]\nnumber = \"\"\npage-break = \"recto\"\n"

-- | The lines of each page of the project as @files@ read it.
pagesOf :: FilePath -> Files -> IO [[T.Text]]
pagesOf tmp files =
  evaluateProjectWith files Map.empty Dev tmp >>= \case
    Left f -> assertFailure (show (pfDiagnostics f))
    Right e -> case (evBook e, filter isError (evDiagnostics e)) of
      (Just book, []) -> layoutPages fakeProvider (PdfInput files (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing) >>= either (assertFailure . show) pure
      (_, ds) -> assertFailure (show ds)
