{- | The lists of the fonts next to the outputs (root ADR 0895). The fake
ktav of 'checkedFixture' keeps what license bom reads and what it writes in
boms/, so that a list in build/ is the answer to one input.
-}
module FontBomSpec (fontBomTests) where

import CommandsSpec (ApprovalReply (..), appendUtf8, approvedExchange, checkedFixture, filesUnder, fontHash, fontPath, golemAt, treeOf, writeUtf8)
import Control.Monad (forM, forM_)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, nub, sort, sortOn)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver.Version (golemVersion)
import Golem.Syntax.Sha256 (sha256)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing, createDirectoryLink, doesDirectoryExist)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.Info (os)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit
import Text.Printf (printf)

-- Windows refuses every build checked by ktav with G08126.
fontBomTests :: TestTree
fontBomTests =
  testGroup "lists of fonts (root ADR 0895)" $
    if os == "mingw32" then [] else [writtenTests, editionTests, keptTests, failureTests, staleTests, figureTests, noticeTests]

writtenTests :: TestTree
writtenTests =
  testGroup
    "written"
    [ testGroup
        "root ADR 0895 I1, I2, I3, I8: each PDF, and the HTML and the EPUB that bundle fonts, has one list"
        [ testCase (unwords targets <> ", " <> fonts) $ inBook $ \project ktav -> do
            webFonts project fonts
            checked project ktav targets
            boms <- bomsOf project
            map fst boms @?= sort [bomPath t | t <- targets, fonts == "embed" || t `notElem` ["html", "epub"]]
            inputs <- answered project boms
            forM_ inputs $ \(path, input) -> do
              let target = targetOfPath path
              forM_ [("version", J.Number 1), ("target", String (T.pack target)), ("generator", object ["name" .= ("golem" :: Text), "version" .= golemVersion]), ("figureFonts", J.toJSON ([] :: [Value]))] $ \(key, value) ->
                field key input @?= value
              field "fonts" input @?= J.toJSON [object ["target" .= target, "role" .= ("body" :: Text), "path" .= fontPath, "face" .= (0 :: Int), "sha256" .= fontHash, "use" .= useOf target, "documents" .= [d | target `elem` ["html", "epub"], d <- [licenseDocument]]]]
              assertArtifact project path input
            -- what is served has no list
            served <- treeOf (project </> "build/html")
            filter (".cdx.json" `isSuffixOf`) (map fst served) @?= []
        | (targets, fonts) <-
            [([t], "embed") | t <- everyTarget]
              <> [(everyTarget, "embed"), (["pdf", "html"], "embed"), (["pdf", "epub"], "embed"), (everyTarget, "generic"), (["html", "epub"], "generic")]
        ],
      testCase "root ADR 0895 I1, I2: a PDF whose letters are all paths has a list of no fonts" $ inBook $ \project ktav -> do
        style <- readFile (project </> "style.toml")
        length style `seq` writeUtf8 (project </> "style.toml") (unlines (filter (not . isPrefixOf "folio = ") (lines style)))
        writeUtf8 (project </> "chapters/01.gm") "[outline: Every letter is a path.]\n"
        checked project ktav ["pdf"]
        boms <- bomsOf project
        map fst boms @?= ["pdf/fonts.cdx.json"]
        [(path, input)] <- answered project boms
        field "fonts" input @?= J.toJSON ([] :: [Value])
        assertArtifact project path input,
      testCase "root ADR 0895 I1, I3: the list of an earlier build gives way to the new one" $ inBook $ \project ktav -> do
        checked project ktav ["html"]
        writePrevious project ["html"]
        checked project ktav ["html"]
        boms <- bomsOf project
        map fst boms @?= ["font-bom/html/fonts.cdx.json"]
        _ <- answered project boms
        pure (),
      testCase "root ADR 0895 I1: the command of a list names the project, the approval and the folder of the state" $ inBook $ \project ktav -> do
        (code, _, errs) <- golemAt project ["build", "--check-font-licenses", "--ktav", ktav, "--ktav-state-dir", "state", "--target", "pdf"]
        assertEqual errs ExitSuccess code
        calls <- filter (" license bom " `isInfixOf`) . lines <$> readFile (project </> "calls")
        root <- canonicalizePath project
        calls @?= ["--json license bom --project " <> root <> " --require-approved --state-dir state"]
    ]

editionTests :: TestTree
editionTests =
  testCase "root ADR 0895 I1, I6: an edition has its lists in its own folder, and leaves those of the book" $ inBook $ \project ktav -> do
    checked project ktav ["pdf", "html"]
    before <- treeOf (project </> "build")
    copyFile (project </> "manifest.toml") (project </> "pocket.toml")
    writeUtf8 (project </> "pocket-publication.toml") "version = 1\n\n[selection]\nbook = \"pocket\"\n\n[profiles.pocket]\nkind = \"book\"\nmanifest = \"pocket.toml\"\noutput = \"pocket\"\n"
    (code, _, errs) <- golemAt project (["build", "--check-font-licenses", "--ktav", ktav, "--publication", "pocket-publication.toml"] <> targetArgs ["pdf", "html"])
    assertEqual errs ExitSuccess code
    after <- treeOf (project </> "build")
    filter (not . isPrefixOf "editions/" . fst) after @?= before
    boms <- filter (isPrefixOf "editions/" . fst) <$> bomsOf project
    map fst boms @?= ["editions/pocket/font-bom/html/fonts.cdx.json", "editions/pocket/pdf/fonts.cdx.json"]
    _ <- answered project boms
    -- an unchecked build of the edition takes its lists away, not those of the book
    (again, _, why) <- golemAt project (["build", "--publication", "pocket-publication.toml"] <> targetArgs ["pdf", "html"])
    assertEqual why ExitSuccess again
    bomsOf project >>= (@?= [b | b@(path, _) <- before, "fonts.cdx.json" `isSuffixOf` path])

keptTests :: TestTree
keptTests =
  testCase "root ADR 0895 I10: the kept PDF has the list next to the PDF" $ inBook $ \project ktav -> do
    checked project ktav ["pdf", "pdf:bunko"]
    forM_ [("pdf", "pdf"), ("pdf-outputs/bunko", "pdf-outputs/bunko")] $ \(folder, kept) -> do
      bom <- BS.readFile (project </> "build" </> folder </> "fonts.cdx.json")
      BS.readFile (project </> ".golem/kept-pdf" </> kept </> "0001-dev/fonts.cdx.json") >>= (@?= bom)

failureTests :: TestTree
failureTests =
  testGroup
    "a list that cannot be made"
    $ [ testCase ("root ADR 0895 I4: " <> mode <> " keeps build/ as it was") $ inBook $ \project ktav -> do
          checked project ktav ["pdf", "html"]
          writeUtf8 (project </> "chapters/01.gm") "Another text.\n"
          before <- treeOf (project </> "build")
          kept <- filesUnder (project </> ".golem/kept-pdf")
          writeUtf8 (project </> "mode") mode
          refused project ktav ["pdf", "html"] said
          treeOf (project </> "build") >>= (@?= before)
          filesUnder (project </> ".golem/kept-pdf") >>= (@?= kept)
      | (mode, said) <- failures
      ]
      <> [ testCase "root ADR 0895 I4: without build/, a list that cannot be made leaves none" $
             forM_ failures $ \(mode, said) -> inBook $ \project ktav -> do
               writeUtf8 (project </> "mode") mode
               refused project ktav ["pdf", "html"] said
               doesDirectoryExist (project </> "build") >>= (@?= False)
         ]
  where
    failures =
      [ ("denied", []),
        ("bom-refused", ["font_not_approved"]),
        ("bom-killed", []),
        ("bom-empty", []),
        ("bom-unknown", ["unrecognized subcommand", "ktav v1.0.0", "1.0.0-rc9", "ktav を新しくしてから"])
      ]
    refused project ktav targets said = do
      (code, _, errs) <- golemAt project (["build", "--check-font-licenses", "--ktav", ktav] <> targetArgs targets)
      assertBool errs (code == ExitFailure 1 && "G08126" `isInfixOf` errs)
      forM_ said $ \text -> assertBool (text <> ": " <> errs) (text `isInfixOf` errs)
      -- an older ktav alone is named
      assertBool errs (("v1.0.0" `isInfixOf` errs) == any ("v1.0.0" `isInfixOf`) said)

staleTests :: TestTree
staleTests =
  testGroup
    "lists of earlier builds"
    [ testCase "root ADR 0895 I5, I7: a build without the check takes the lists away, and its outputs are the same" $ inBook $ \project ktav -> do
        checked project ktav everyTarget
        built <- treeOf (project </> "build")
        length (filter (("fonts.cdx.json" `isSuffixOf`) . fst) built) @?= length everyTarget
        unchecked project everyTarget
        treeOf (project </> "build") >>= (@?= [f | f@(path, _) <- built, not ("fonts.cdx.json" `isSuffixOf` path)])
        doesDirectoryExist (project </> "build/font-bom") >>= (@?= False),
      testGroup
        "root ADR 0895 I5: an output that bundles no fonts any more has no list"
        [ testCase how $ inBook $ \project ktav -> do
            checked project ktav ["html", "epub"]
            bomsOf project >>= (@?= 2) . length
            webFonts project "generic"
            build' project ktav ["html", "epub"]
            bomsOf project >>= (@?= [])
            doesDirectoryExist (project </> "build/font-bom") >>= (@?= False)
        | (how, build') <- [("checked", checked), ("unchecked", \project _ -> unchecked project)]
        ],
      testGroup
        "root ADR 0895 I6: the lists of the outputs not chosen stay"
        [ testCase (how <> " " <> unwords chosen) $ inBook $ \project ktav -> do
            writePrevious project everyTarget
            build' project ktav chosen
            after <- bomsOf project
            forM_ everyTarget $ \target ->
              (lookup (bomPath target) after == Just "previous") @?= (target `notElem` chosen)
        | (how, build') <- [("checked", checked), ("unchecked", \project _ -> unchecked project)],
          chosen <- [["pdf"], ["html"], ["pdf:bunko", "epub"]]
        ],
      testCase "root ADR 0895 I6: a galley writes no list and leaves every list" $ inBook $ \project ktav -> do
        writePrevious project everyTarget
        before <- bomsOf project
        forM_ [[], ["--check-font-licenses", "--ktav", ktav]] $ \check -> do
          (code, _, errs) <- golemAt project (["build", "--galley"] <> check)
          assertEqual errs ExitSuccess code
          bomsOf project >>= (@?= before),
      testGroup
        "root ADR 0895 I5: what is not a folder in the place of the list of the HTML stops the build"
        [ testCase how $ inBook $ \project ktav -> do
            createDirectoryIfMissing True (project </> "build")
            createDirectoryIfMissing True (project </> "elsewhere/html")
            writeUtf8 (project </> "elsewhere/html/fonts.cdx.json") "another list"
            place project
            before <- treeOf (project </> "elsewhere")
            (code, _, errs) <- golemAt project ["build", "--target", "html"]
            assertBool errs (code == ExitFailure 1 && said `isInfixOf` errs)
            (checkedCode, _, why) <- golemAt project ["build", "--target", "html", "--check-font-licenses", "--ktav", ktav]
            assertBool why (checkedCode == ExitFailure 1 && "G08126" `isInfixOf` why && "build/font-bom" `isInfixOf` why)
            treeOf (project </> "elsewhere") >>= (@?= before)
            doesDirectoryExist (project </> "build/html") >>= (@?= False)
        | (how, said, place) <-
            [ ("a file", "G08104", \project -> writeUtf8 (project </> "build/font-bom") "a file"),
              ("a link", "G08013", \project -> createDirectoryLink (project </> "elsewhere") (project </> "build/font-bom"))
            ]
        ]
    ]

figureTests :: TestTree
figureTests =
  testGroup
    "root ADR 0895 I9: the fonts of the PDF figures placed"
    [ testCase name $ inBook $ \project ktav -> do
        forM_ files $ \(path, bytes) -> do
          createDirectoryIfMissing True (takeDirectory (project </> path))
          BS.writeFile (project </> path) bytes
        copyFile "../golem-driver/test/fixtures/figure-plates/images/gray.png" (project </> "web.png")
        writeUtf8 (project </> "chapters/01.gm") ("# Figures\n\nText.\n\n" <> concat ["@nonumber\n@figure " <> path <> " web=web.png alt=\"a\" page=" <> show page <> "\n\n" | (path, page) <- placed])
        let pdfs = ["pdf", "pdf-screen", "pdf:bunko"]
        checked project ktav (pdfs <> ["html", "epub"])
        inputs <- answered project =<< bomsOf project
        forM_ inputs $ \(path, input) ->
          field "figureFonts" input
            @?= J.toJSON
              [ object ["figure" .= figure, "sha256" .= hex (sha256 bytes), "names" .= names]
              | targetOfPath path `elem` pdfs,
                (figure, names) <- expected,
                Just bytes <- [lookup figure files]
              ]
    | (name, files, placed, expected) <- cases
    ]
  where
    a = "figures/a.pdf"
    b = "figures/b.pdf"
    cases :: [(String, [(FilePath, ByteString)], [(FilePath, Int)], [(FilePath, [Text])])]
    cases =
      [ ("no PDF figure", [], [], []),
        ("a figure without fonts", [(a, fontPdf [[]])], [(a, 1)], [(a, [])]),
        ("a figure of one font", [(a, fontPdf [["ABCDEF+Helvetica"]])], [(a, 1)], [(a, ["ABCDEF+Helvetica"])]),
        ("a figure of two fonts, by their names", [(a, fontPdf [["B", "A"]])], [(a, 1)], [(a, ["A", "B"])]),
        ("a figure in two places", [(a, fontPdf [["A"]])], [(a, 1), (a, 1)], [(a, ["A"])]),
        ("two pages of a file, and not its third", [(a, fontPdf [["A"], ["B", "A"], ["C"]])], [(a, 1), (a, 2)], [(a, ["A", "B"])]),
        ("two figures, and a file that is not placed", [(a, fontPdf [["A"]]), (b, fontPdf [[]]), ("figures/c.pdf", fontPdf [["C"]])], [(b, 1), (a, 1)], [(a, ["A"]), (b, [])])
      ]

noticeTests :: TestTree
noticeTests =
  testGroup
    "the completion of --font-approval"
    $ [ testCase ("root ADR 0895 I11: " <> unwords targets <> ", " <> fonts <> ": fontBoms are the lists and the inputs of the build checked by ktav") $ inBook $ \project ktav -> do
          webFonts project fonts
          BS.writeFile (project </> "a.pdf") (fontPdf [["A"]])
          copyFile "../golem-driver/test/fixtures/figure-plates/images/gray.png" (project </> "web.png")
          writeUtf8 (project </> "chapters/01.gm") "# Figures\n\n@nonumber\n@figure a.pdf web=web.png alt=\"a\"\n"
          (code, _, rest, errs, staged) <- approvedExchange project Approve (targetArgs targets)
          assertEqual errs ExitSuccess code
          filter ("fonts.cdx.json" `isSuffixOf`) (map fst staged) @?= []
          complete <- either assertFailure pure (J.eitherDecodeStrict' rest)
          field "version" complete @?= J.Number 1
          checked project ktav targets
          inputs <- answered project =<< bomsOf project
          told complete @?= [("build/" <> T.pack path, input) | (path, input) <- inputs]
      | (targets, fonts) <- [(everyTarget, "embed"), (["pdf", "html"], "generic"), (["html"], "generic")]
      ]
      <> [ testCase "root ADR 0895 I11: a galley has an empty list of fontBoms" $ inBook $ \project _ -> do
             (code, _, rest, errs, _) <- approvedExchange project Approve ["--galley"]
             assertEqual errs ExitSuccess code
             complete <- either assertFailure pure (J.eitherDecodeStrict' rest)
             field "fontBoms" complete @?= J.toJSON ([] :: [Value]),
           testCase "root ADR 0895 A4: the completion kept for the readers of other programs is as Golem writes it" $ inBook $ \project _ -> do
             BS.writeFile (project </> "a.pdf") (fontPdf [["ABCDEF+Helvetica"]])
             copyFile "../golem-driver/test/fixtures/figure-plates/images/gray.png" (project </> "web.png")
             writeUtf8 (project </> "chapters/01.gm") "# Figures\n\n@nonumber\n@figure a.pdf web=web.png alt=\"a\"\n"
             (code, _, rest, errs, _) <- approvedExchange project Approve (targetArgs ["pdf", "html"])
             assertEqual errs ExitSuccess code
             example <- BS.readFile "test/fixtures/font-approval-complete.json"
             -- but for the strings and how many there are of a kind
             let shape = \case
                   String _ -> String ""
                   Array values -> J.toJSON (nub (map shape (toList values)))
                   Object pairs -> Object (fmap shape pairs)
                   value -> value
             (shape <$> J.eitherDecodeStrict' rest) @?= (shape <$> J.eitherDecodeStrict' example)
         ]
  where
    told complete = sortOn fst [(path, field "input" bom) | Array boms <- [field "fontBoms" complete], bom <- toList boms, String path <- [field "path" bom]]

-- ------------------------------------------------------------------ the book

everyTarget :: [String]
everyTarget = ["pdf", "pdf-screen", "pdf:bunko", "html", "epub"]

-- | 'checkedFixture' without the check in its manifest, with a named PDF.
inBook :: (FilePath -> FilePath -> IO a) -> IO a
inBook action = checkedFixture False $ \project ktav -> do
  appendUtf8 (project </> "manifest.toml") "\n[pdf-outputs.bunko]\nfrom = \"pdf\"\n"
  action project ktav

webFonts :: FilePath -> String -> IO ()
webFonts project fonts = do
  manifest <- readFile (project </> "manifest.toml")
  length manifest `seq` writeUtf8 (project </> "manifest.toml") (unlines [if "fonts = " `isPrefixOf` line then "fonts = " <> show fonts else line | line <- lines manifest])

targetArgs :: [String] -> [String]
targetArgs = concatMap (\target -> ["--target", target])

checked :: FilePath -> FilePath -> [String] -> IO ()
checked project ktav targets = do
  (code, _, errs) <- golemAt project (["build", "--check-font-licenses", "--ktav", ktav] <> targetArgs targets)
  assertEqual errs ExitSuccess code

unchecked :: FilePath -> [String] -> IO ()
unchecked project targets = do
  (code, _, errs) <- golemAt project ("build" : targetArgs targets)
  assertEqual errs ExitSuccess code

-- | The place of the list of a target, from build/.
bomPath :: String -> FilePath
bomPath = \case
  "html" -> "font-bom/html/fonts.cdx.json"
  "pdf:bunko" -> "pdf-outputs/bunko/fonts.cdx.json"
  target -> target <> "/fonts.cdx.json"

targetOfPath :: FilePath -> String
targetOfPath path = head' [target | target <- everyTarget, bomPath target == path]
  where
    head' = \case
      target : _ -> target
      [] -> path

useOf :: String -> Text
useOf = \case
  "html" -> "html-bundle"
  "epub" -> "epub-bundle"
  _ -> "pdf-subset"

licenseDocument :: Value
licenseDocument = object ["path" .= ("fonts/LICENSE-SourceSerif4.md" :: Text), "sha256" .= ("f570e537a1e682351461f2f7019f91a321328bebac9648381b514c628785bdd0" :: Text)]

-- | A list of an earlier build for each target.
writePrevious :: FilePath -> [String] -> IO ()
writePrevious project targets = forM_ targets $ \target -> do
  let path = project </> "build" </> bomPath target
  createDirectoryIfMissing True (takeDirectory path)
  writeUtf8 path "previous"

-- | The lists in build/, by their paths from it.
bomsOf :: FilePath -> IO [(FilePath, ByteString)]
bomsOf project = filter (("fonts.cdx.json" `isSuffixOf`) . fst) <$> treeOf (project </> "build")

-- | The input of ktav of each list: the list is its answer, byte for byte.
answered :: FilePath -> [(FilePath, ByteString)] -> IO [(FilePath, Value)]
answered project boms = do
  exchanges <- treeOf (project </> "boms")
  forM boms $ \(path, bytes) -> do
    let inputs = [input | (name, answer) <- exchanges, answer == bytes, ".out" `isSuffixOf` name, Just input <- [lookup (take (length name - 4) name <> ".in") exchanges]]
    case inputs of
      input : _ -> (path,) <$> either assertFailure pure (J.eitherDecodeStrict' input)
      [] -> assertFailure (path <> " is no answer of ktav: " <> show bytes)

-- | I2: the PDF or the EPUB next to the list and its SHA-256, or null for the HTML.
assertArtifact :: FilePath -> FilePath -> Value -> IO ()
assertArtifact project path input
  | targetOfPath path == "html" = field "artifact" input @?= Null
  | otherwise = do
      let folder = takeDirectory (project </> "build" </> path)
      files <- filter (\name -> any (`isSuffixOf` name) [".pdf", ".epub"]) <$> filesUnder folder
      case files of
        [name] -> BS.readFile (folder </> name) >>= \bytes -> field "artifact" input @?= object ["name" .= name, "sha256" .= hex (sha256 bytes)]
        _ -> assertFailure (show files)

field :: Text -> Value -> Value
field key = \case
  Object o | Just value <- KeyMap.lookup (Key.fromText key) o -> value
  value -> error (T.unpack key <> " is not in " <> show value)

hex :: ByteString -> Text
hex = T.pack . concatMap (printf "%02x") . BS.unpack

-- | A PDF of a page for each list of names, with a Type 1 font of each name in its resources.
fontPdf :: [[Text]] -> ByteString
fontPdf pages =
  body <> "xref\n0 " <> num (length objects + 1) <> "\n0000000000 65535 f \n" <> BS.concat [B8.pack (printf "%010d 00000 n \n" at) | at <- init offsets] <> "trailer\n<< /Size " <> num (length objects + 1) <> " /Root 1 0 R >>\nstartxref\n" <> num (BS.length body) <> "\n%%EOF\n"
  where
    num = B8.pack . show
    heading = "%PDF-1.4\n"
    written = zipWith (\n object' -> num n <> " 0 obj\n" <> object' <> "\nendobj\n") [1 :: Int ..] objects
    offsets = scanl (+) (BS.length heading) (map BS.length written)
    body = heading <> BS.concat written
    stream content = "<< /Length " <> num (BS.length content) <> " >>\nstream\n" <> content <> "\nendstream"
    firstPage = 5
    pageAt i = firstPage + i
    objects =
      [ "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [" <> BS.intercalate " " [num (pageAt i) <> " 0 R" | i <- [0 .. length pages - 1]] <> "] /Count " <> num (length pages) <> " >>",
        stream "0 0 0 1 k 0 0 10 10 re f",
        stream "font"
      ]
        <> [ "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 40 20] /Contents 3 0 R /Resources << /Font << " <> BS.concat ["/F" <> num i <> " << /Type /Font /Subtype /Type1 /BaseFont /" <> B8.pack (T.unpack name) <> " /FirstChar 0 /LastChar 0 /Widths [500] /FontDescriptor << /Type /FontDescriptor /FontName /X /Flags 4 /FontFile 4 0 R >> >> " | (i, name) <- zip [1 :: Int ..] names] <> ">> >> >>"
           | names <- pages
           ]
