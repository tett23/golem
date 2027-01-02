{- | Parallel composition on several OS threads (Medium tests).

The PDF pipeline composes paragraphs, figure captions and tables with
'Control.Concurrent.Async.mapConcurrently' when 'optParallel' is set
(golem-driver ADR 0001 and 0002). The tests of the suites split from
golem-driver-test (root ADR 0416) compare parallel and sequential builds
on one capability, where the green threads never run at the same time
and the foreign calls into sofel never overlap.
This suite is built with -threaded and -N (one capability per
processor), so that the threads really run at once;
its tests check what ADR 0001 requires of parallel runs: the output and the
diagnostics equal those of a sequential run (docs/adr/0002 determinism),
and the diagnostics are in the order of the files, the positions and the
codes.

GOLEM_RACE_TESTS=n multiplies the number of the tests of each property
by n and builds the fixture books in parallel n times (1 by default); the
pull requests run with 1, the nightly race.yml with 40 (docs/adr/0075).
-}
module ParallelSpec (parallelTests, sourceMapChildKey, sourceMapChild) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import GHC.Conc (getNumCapabilities)
import Golem.Driver
import Golem.Syntax
import Golem.TestSupport.Parallel (inParallel)
import Golem.Typeset (Shaping (..))
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import ResidentSpec (residentParallelTests)
import Support
import System.Directory (listDirectory)
import System.Environment (getEnvironment, getExecutablePath)
import System.FilePath (takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcess)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testPropertyNamed)

-- | What a build left: each diagnostic as (file path, code, start, message), and the PDF.
type Outcome = ([(FilePath, DiagnosticCode, Int, Text)], Maybe BS.ByteString)

{- | Builds a project of chapters, in the order given, to PDF. The style is
written with its files; the fake body font is added when the style names
no font.
-}
buildChapters :: FontProvider -> Bool -> BS.ByteString -> [(FilePath, BS.ByteString)] -> [(FilePath, Text)] -> IO Outcome
buildChapters fonts parallel style files chapters = withSystemTempDirectory "golem-parallel" $ \tmp -> do
  let names = T.intercalate ", " [T.pack (show name) | (name, _) <- chapters]
  TIO.writeFile (tmp </> "manifest.toml") ("chapters = [" <> names <> "]\n" <> T.dropWhile (/= '\n') (TE.decodeUtf8 miniManifest))
  writeStyleWithFont tmp style
  writeFiles tmp files
  forM_ chapters $ \(name, src) -> TIO.writeFile (tmp </> name) src
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fonts, optParallel = parallel}
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  let path d = maybe "?" (takeFileName . siPath) (Map.lookup (spanFile (diagSpan d)) (brSources r))
  pure ([(path d, diagCode d, spanStart (diagSpan d), diagMessage d) | d <- brDiagnostics r], pdf)

-- | The same build in sequence, then in parallel on every capability.
sequentialAndParallel :: FontProvider -> BS.ByteString -> [(FilePath, BS.ByteString)] -> [(FilePath, Text)] -> IO (Outcome, Outcome)
sequentialAndParallel fonts style files chapters = do
  s <- buildChapters fonts False style files chapters
  p <- buildChapters fonts True style files chapters
  pure (s, p)

-- * generated manuscripts

-- | Japanese prose with punctuation, brackets and a few Latin letters.
genProse :: Gen Text
genProse = Gen.text (Range.linear 1 160) (Gen.element ("吾輩は猫である。名前はまだ無い、どこで生れたかとんと見当がつかぬ。「何でも薄暗い」——じめじめした所でニャーニャー泣いていた事だけは記憶しているAB12" :: String))

-- | One block: a paragraph (most often), a heading, a list or a small table.
genBlock :: Gen Text
genBlock =
  Gen.frequency
    [ (6, genProse),
      (1, ("# " <>) <$> Gen.text (Range.linear 1 8) (Gen.element ("見出しの章節" :: String))),
      (1, T.unlines . map ("- " <>) <$> Gen.list (Range.linear 1 4) genProse),
      (1, pure "| 項目 | 値 |\n|:---|---:|\n| 幅 | 10 |\n| 高さ | 20 |\n")
    ]

genChapter :: Gen Text
genChapter = T.intercalate "\n\n" <$> Gen.list (Range.linear 1 12) genBlock

-- | Chapters of different sizes, named c1.gm.., listed in a shuffled order.
genChapters :: Gen [(FilePath, Text)]
genChapters = do
  bodies <- Gen.list (Range.linear 1 5) genChapter
  Gen.shuffle [("c" <> show i <> ".gm", b) | (i, b) <- zip [1 :: Int ..] bodies]

-- | Noto Serif JP of the 蟹工船 fixture as the body font, set horizontally or vertically.
notoStyle :: Bool -> BS.ByteString
notoStyle vertical =
  (if vertical then replaceIn "writing-mode = \"horizontal\"" "writing-mode = \"vertical\"" horizontalStyle else horizontalStyle)
    <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\n"

-- * the tests

-- | The tests, the repetitions multiplied by the factor of 'raceFactor'.
parallelTests :: Int -> TestTree
parallelTests race =
  testGroup
    "parallel composition on every capability (golem-driver ADR 0001, 0002; Medium)"
    [ residentParallelTests,
      testPropertyNamed
        "a generated manuscript with the fake fonts gives the bytes and diagnostics of a sequential build"
        "prop_parallelFakeFontsMatchSequential"
        ( withTests (fromIntegral (25 * race)) . property $ do
            chapters <- forAll genChapters
            (s, p) <- evalIO (sequentialAndParallel fakeProvider horizontalStyle [] chapters)
            p === s
        ),
      testPropertyNamed
        "a generated manuscript shaped by sofel gives the bytes and diagnostics of a sequential build"
        "prop_parallelRealFontsMatchSequential"
        ( withTests (fromIntegral (8 * race)) . property $ do
            chapters <- forAll genChapters
            vertical <- forAll Gen.bool
            noto <- evalIO notoBytes
            (s, p) <- evalIO (sequentialAndParallel realProvider (notoStyle vertical) [("fonts/noto.otf", noto)] chapters)
            p === s
        ),
      testCase "layout errors of three chapters come in the order of the codes, the manifest and the positions" $ do
        let wide = "| " <> T.intercalate " | " (replicate 13 "字") <> " |\n|" <> T.replicate 13 "---|" <> "\n| " <> T.intercalate " | " (replicate 13 "字") <> " |\n"
            -- the bullet • and its gap take two characters a level (golem-driver ADR 0044):
            -- the items 三, 四 and 五 leave less than 8 characters of 12 (G07027); the passes
            -- that find them and the table errors are not the order of the files
            deep = "- 一\n  - 二\n    - 三\n      - 四\n        - 五の項目。\n"
            chapters = [("z.gm", wide), ("a.gm", "前。\n\n" <> wide), ("m.gm", deep <> "\n" <> wide <> "\n" <> wide)]
        (ds, pdf) <- buildChapters fakeProvider True horizontalStyle [] chapters
        -- byte offsets: "前。" is 6 bytes and two newlines; the items of deep are 6, 8, 10
        -- and 12 bytes before "四", 62 bytes in all, then a newline; a table is 214 bytes
        -- (two rows of 80 and a rule of 54), then a newline
        (pdf, [(f, c, at) | (f, c, at, _) <- ds])
          @?= ( Nothing,
                [ ("m.gm", DiagnosticCode "G07027", 14),
                  ("m.gm", DiagnosticCode "G07027", 24),
                  ("m.gm", DiagnosticCode "G07027", 36),
                  ("z.gm", DiagnosticCode "G07041", 0),
                  ("a.gm", DiagnosticCode "G07041", 8),
                  ("m.gm", DiagnosticCode "G07041", 63),
                  ("m.gm", DiagnosticCode "G07041", 278)
                ]
              ),
      testPropertyNamed
        "advances and pair kerns asked from every capability at once are those asked in sequence"
        "prop_memoConcurrentMatchesSequential"
        ( withTests (fromIntegral (10 * race)) . property $ do
            pairs <- forAll (Gen.list (Range.linear 32 128) ((,,) <$> Gen.bool <*> Gen.element ("漢字「」、。ーabAV1" :: String) <*> Gen.element ("漢字「」、。ーabAV1" :: String)))
            -- two loads: the sequential answers must not warm the cache the threads use
            alone <- evalIO notoFonts
            shared <- evalIO notoFonts
            let ask fonts (v, a, b) = (lfAdvance fonts (Shaping "body" v [] False) a, lfPairKern fonts (Shaping "body" v [] False) a b)
            together <- evalIO (inParallel [pure (ask shared k) | k <- pairs])
            together === map (Right . ask alone) pairs
        ),
      testGroup "fixture books" [bookTest race "tempest", bookTest race "kanikosen"],
      testCase "root ADR 0880 I3: a build with a source map writes the same bytes on 1, 2 and 10 capabilities" $ do
        one <- buildOnCapabilities 1
        -- 17 pages or more: three parts
        assertBool "17 pages" (any ("\"page\":17," `BS.isInfixOf`) one)
        forM_ [2, 10] $ \n -> buildOnCapabilities n >>= assertBool (show n <> " capabilities") . (== one),
      testCase "root ADR 0893 I5, root ADR 0894 I1, I4: a book of three rounds of page references writes the same bytes on 1, 2 and 10 capabilities" $ do
        sequential <- withSystemTempDirectory "golem-rounds" $ \dir -> pageRounds dir >> buildWithMap False dir >> mappedOutput dir
        forM_ [1, 2, 10] $ \n -> onCapabilities n pageRounds >>= assertBool (show n <> " capabilities") . (== sequential),
      testCase "root ADR 0892 I1, I2: a book of long chapters between page breaks writes the same bytes on 1, 2 and 10 capabilities" $ do
        one <- onCapabilities 1 longChapters
        -- more pages than the chapters: each breaks inside
        assertBool "20 pages" (any ("\"page\":20," `BS.isInfixOf`) one)
        forM_ [2, 10] $ \n -> onCapabilities n longChapters >>= assertBool (show n <> " capabilities") . (== one)
    ]

-- | The variable that gives a run of this program the project to build, instead of the tests.
sourceMapChildKey :: String
sourceMapChildKey = "GOLEM_SOURCE_MAP_CHILD"

-- | Builds the project of a directory with its source map, and prints the number of capabilities.
sourceMapChild :: FilePath -> IO ()
sourceMapChild dir = do
  buildWithMap True dir
  getNumCapabilities >>= print

-- | Builds the PDF of the project of a directory with its source map, on the fake fonts; no errors allowed.
buildWithMap :: Bool -> FilePath -> IO ()
buildWithMap parallel dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optParallel = parallel, optSourceMap = True}
  assertEqual "no errors" [] [(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d]

-- | Writes the book of three rounds of page references, with the font its style names (root ADR 0894).
pageRounds :: FilePath -> IO ()
pageRounds dir = do
  copyTree (bookDir "page-rounds") dir
  noto <- notoBytes
  writeFiles dir [("fonts/ja.otf", noto), ("fonts/latin.otf", noto)]

-- | The PDF, layout-map.json and pages.json of a book of several parts of the source map (root ADR 0880).
buildOnCapabilities :: Int -> IO [BS.ByteString]
buildOnCapabilities n = onCapabilities n $ \dir -> do
  BS.writeFile (dir </> "manifest.toml") miniManifest
  writeStyleWithFont dir horizontalStyle
  TIO.writeFile (dir </> "a.gm") (T.intercalate "\n\n" [T.pack (show i) <> T.replicate 5 "吾輩は猫である。名前はまだ無い、どこで生れたかとんと見当がつかぬ。" | i <- [1 .. 60 :: Int]])

{- | Writes a book of six chapters between page breaks, each of several
pages: their headings, figures and notes leave lines empty at the foot of a
page, so that the search of page breaks has pages to close early, and the
references give it a second round (root ADR 0892).
-}
longChapters :: FilePath -> IO ()
longChapters dir = do
  BS.writeFile (dir </> "manifest.toml") miniManifest
  writeStyleWithFont dir horizontalStyle
  tinyImage >>= writeFiles dir
  TIO.writeFile (dir </> "a.gm") (T.intercalate "\n\n@page-break\n\n" (map chapter [1 .. 6]))
  where
    chapter c = T.intercalate "\n\n" (concat [block c i | i <- [1 .. 8 + 3 * c :: Int]])
    block :: Int -> Int -> [Text]
    block c i =
      ["# 章" <> shown c | i == 1]
        <> ["## 節" <> shown i | i `mod` 4 == 2]
        <> ["@figure images/tiny.jpg alt=\"t\"\n  図。" | i `mod` 5 == c `mod` 5]
        <> ["@label p" <> shown c <> "\n" <> sentences 2 <> "[ref-page p" <> shown (c `mod` 6 + 1) <> "]。" | i == 3]
        <> [sentences (1 + (c * i) `mod` 4) <> (if i `mod` 3 == 0 then "[note: " <> sentences (1 + i `mod` 2) <> "]" else "")]
    sentences n = T.replicate n "吾輩は猫である。名前はまだ無い、どこで生れたかとんと見当がつかぬ。"
    shown = T.pack . show

{- | The PDF, layout-map.json and pages.json of the project an action
writes, built afresh by a run of this program with @+RTS -Nn@: no program
changes its own number of capabilities (scripts/ci/rts-capabilities.sh).
-}
onCapabilities :: Int -> (FilePath -> IO ()) -> IO [BS.ByteString]
onCapabilities n write = withSystemTempDirectory "golem-capabilities" $ \dir -> do
  write dir
  self <- getExecutablePath
  env <- getEnvironment
  out <- readCreateProcess (proc self ["+RTS", "-N" <> show n, "-RTS"]) {env = Just ((sourceMapChildKey, dir) : env)} ""
  lines out @?= [show n]
  mappedOutput dir

-- | The layout-map.json, the pages.json and the only PDF of a project built.
mappedOutput :: FilePath -> IO [BS.ByteString]
mappedOutput dir = do
  pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory (dir </> "build/pdf")
  length pdfs @?= 1
  mapM (BS.readFile . ((dir </> "build/pdf") </>)) (["layout-map.json", "pages.json"] <> pdfs)

{- | A fixture book built in parallel on every capability gives the PDF of
a sequential build, n times (the factor of GOLEM_RACE_TESTS).
-}
bookTest :: Int -> FilePath -> TestTree
bookTest n name = testCase (name <> ": parallel builds on every capability give the bytes of a sequential build") $ do
  sequential <- buildBookWith False name
  parallel <- replicateM n (buildBookWith True name)
  map (== sequential) parallel @?= replicate n True

-- | Builds a copy of a book fixture to PDF; no errors allowed.
buildBookWith :: Bool -> FilePath -> IO BS.ByteString
buildBookWith parallel name = withSystemTempDirectory "golem-book" $ \tmp -> do
  copyTree (bookDir name) tmp
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optParallel = parallel}
  assertEqual "no errors" [] [(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d]
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> BS.readFile p
    other -> assertFailure (show other)
