{- | What an import could not convert, from the conversion to the outputs
(root ADR 0834), with golem run as a process: the errors of prod, the names
and the summary of dev, and the examples of the research of LaTeX templates.
-}
module UnconvertedSpec (unconvertedTests) where

import Control.Monad (forM, forM_, unless)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.List (isInfixOf, isSuffixOf, sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist, listDirectory, removeFile, removePathForcibly)
import System.Exit (ExitCode (..))
import System.FilePath (takeExtension, takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

-- | The options of each output, the galley among them.
targets :: [[String]]
targets = [["--target", t] | t <- ["html", "epub", "text", "markdown", "pdf", "pdf-screen", "pdf:lab"]] <> [["--galley"]]

-- | The same outputs in two builds, for the tests of many builds.
atOnce :: [[String]]
atOnce = [concat (filter (/= ["--galley"]) targets), ["--galley"]]

-- | The outputs of text in one build. golem-driver-page-test reads the PDF of the same books.
texts :: [String]
texts = concat [["--target", t] | t <- ["html", "epub", "text", "markdown"]]

unconvertedTests :: TestTree
unconvertedTests =
  testGroup
    "what an import could not convert (root ADR 0834)"
    [ testCase "root ADR 0834 I3: prod stops with an error for each mark and writes no output, for every target" $
        inBook twoMarks $ \dir -> forM_ targets $ \target -> do
          (code, _, err) <- golem dir (["build", "--profile", "prod", "--no-notices"] <> target)
          assertEqual err (ExitFailure 1) code
          assertEqual err 2 (count "error[G02827]" err)
          written dir >>= assertEqual (show target) [],
      testCase "root ADR 0834 I3: golem preflight, golem check in prod and --force-print in dev stop with the same errors" $
        inBook twoMarks $ \dir ->
          forM_
            [ ["preflight"],
              ["preflight", "--force-print", "G07107"],
              ["check", "--profile", "prod"],
              ["build", "--target", "pdf", "--force-print", "G07107"],
              ["build", "--target", "pdf", "--force-print", "G07107", "--profile", "prod"]
            ]
            $ \args -> do
              (code, _, err) <- golem dir args
              assertEqual (show args <> err) (ExitFailure 1) code
              assertEqual (show args <> err) 2 (count "error[G02827]" err)
              written dir >>= assertEqual (show args) [],
      testCase "root ADR 0834 I3: --force-print does not take the code of a mark" $
        inBook twoMarks $ \dir -> do
          (code, _, _) <- golem dir ["build", "--target", "pdf", "--force-print", "G02827"]
          assertBool (show code) (code /= ExitSuccess)
          written dir >>= (@?= []),
      testCase "root ADR 0834 I5, I6: dev warns of each mark, names the outputs as unfinished and leaves the source of the marks out of them" $
        inBook twoMarks $ \dir -> forM_ targets $ \target -> do
          cleared dir
          (code, _, err) <- golem dir (["build", "--no-notices"] <> target)
          assertEqual err ExitSuccess code
          assertEqual err 2 (count "warning[G02827]" err)
          last (lines err) @?= "書きかけの出力: 変換できなかった箇所が 2 件残っています。提出には使えません"
          files <- written dir
          assertBool (show target) (not (null files))
          assertNamed target files
          contents <- readable dir files
          forM_ contents $ \(path, text) -> assertBool (path <> T.unpack text) (not (any (`T.isInfixOf` text) ["目印", "secret"])),
      testCase "root ADR 0834 I5: without the marks the same targets have no unfinished name and no list" $
        inBook twoMarks $ \dir -> forM_ atOnce $ \target -> do
          cleared dir
          (_, _, _) <- golem dir (["build", "--no-notices"] <> target)
          before <- written dir
          writeText (dir </> "a.gm") "# 見出し\n\n文です。\n"
          (code, _, err) <- golem dir (["build", "--no-notices"] <> target)
          (code, err) @?= (ExitSuccess, "")
          unmarked <- written dir
          assertBool (show before) (any ("unconverted" `isInfixOf`) before || any ("UNCONVERTED.txt" `isSuffixOf`) before)
          filter (\p -> "unconverted" `isInfixOf` p || "UNCONVERTED" `isInfixOf` p) unmarked @?= []
          writeText (dir </> "a.gm") twoMarks,
      testCase "root ADR 0834 I5: UNCONVERTED.txt lists the places of the marks" $
        inBook twoMarks $ \dir -> forM_ ["html", "markdown"] $ \target -> do
          _ <- golem dir ["build", "--target", target]
          list <- readText (dir </> "build" </> target </> "UNCONVERTED.txt")
          T.lines list
            @?= [ "書きかけの出力: 変換できなかった箇所が 2 件残っています。提出には使えません",
                  "",
                  "a.gm:3:4: 変換できなかった `\\term` が残っています（main.tex:12:4）",
                  "a.gm:5:1: 変換できなかった `\\begin{lemma}` が残っています（main.tex:20:1）"
                ],
      testCase "root ADR 0834: the tags of the outputs, and the words of a heading in the contents" $
        inBook "# 方法[unconverted \"\\\\foo{甲}\" source=\"main.tex:1:4\"]\n\n@toc\n\nこれは[unconverted \"\\\\term{ml}\"]です。\n" $ \dir -> do
          _ <- golem dir ["build", "--target", "html"]
          html <- T.concat . map snd . filter ((== ".html") . takeExtension . fst) <$> (readable dir =<< written dir)
          assertBool (T.unpack html) ("<span class=\"unconverted\"" `T.isInfixOf` html && "未変換：`\\term`</span>" `T.isInfixOf` html)
          assertBool (T.unpack html) ("【未変換：`\\foo`（main.tex:1:4）】" `T.isInfixOf` html)
          _ <- golem dir ["build", "--target", "text"]
          text <- T.concat . map snd <$> (readable dir =<< written dir)
          assertBool (T.unpack text) ("これは【未変換：`\\term`】です。" `T.isInfixOf` text),
      testCase "root ADR 0834: --format json has unconverted in the facts, without the summary" $
        inBook twoMarks $ \dir -> do
          (code, _, err) <- golem dir ["build", "--target", "text", "--format", "json"]
          code @?= ExitSuccess
          case eitherDecodeStrict' (TE.encodeUtf8 (T.pack err)) of
            Right (Array ds) ->
              length [() | Object d <- toList ds, Just (Object facts) <- [KeyMap.lookup "facts" d], KeyMap.lookup "unconverted" facts == Just (Bool True)] @?= 2
            other -> assertFailure (show other <> err),
      testCase "root ADR 0834: a PDF with marks is not kept, and the kept PDF of an earlier build stays" $
        inBook "文です。\n" $ \dir -> do
          _ <- golem dir ["build", "--target", "pdf"]
          kept <- listDirectory (dir </> ".golem/kept-pdf/pdf")
          kept @?= ["0001-dev"]
          writeText (dir </> "a.gm") twoMarks
          (code, _, err) <- golem dir ["build", "--target", "pdf"]
          assertEqual err ExitSuccess code
          listDirectory (dir </> ".golem/kept-pdf/pdf") >>= (@?= kept),
      testCase "root ADR 0834: golem import latex ends with the counts, and exits with 0" $
        withSystemTempDirectory "golem-unconverted" $ \dir -> do
          writeText (dir </> "main.tex") "\\section*{甲}\n\\foo{a}と\\foo{b}。\n\n\\noindent 乙\n"
          (code, _, err) <- golem dir ["import", "latex", "main.tex", "--output", "a.gm"]
          assertEqual err ExitSuccess code
          count "warning[G10100]" err @?= 2
          count "warning[G10103]" err @?= 1
          assertBool err ("`\\foo` を変換できなかった" `isInfixOf` err)
          last (lines err) @?= "変換できなかった箇所: 2 件（命令などの種類: 1）、一部を落とした項目: 1 件"
          gm <- readText (dir </> "a.gm")
          gm @?= "@nonumber\n@notoc\n# 甲\n\n[unconverted \"\\\\foo{a}\" source=\"main.tex:2:1\"]と[unconverted \"\\\\foo{b}\" source=\"main.tex:2:9\"]。\n\n乙\n",
      testCase "root ADR 0834 A1: the examples of the research with marks write no file in prod, for every target" $
        withExamples $ \name dir marks -> unless (marks == 0) $ forM_ atOnce $ \target -> do
          (code, _, err) <- golem dir (["build", "--profile", "prod", "--no-notices"] <> target)
          assertEqual (name <> err) (ExitFailure 1) code
          assertEqual (name <> err) marks (count "error[G02827]" err)
          written dir >>= assertEqual (name <> show target) [],
      testCase "root ADR 0834 A2: in dev the commands of the examples are in the tags only, in the outputs of text" $
        withExamples $ \name dir marks -> do
          (code, _, err) <- golem dir (["build", "--no-notices"] <> texts)
          assertEqual (name <> err) ExitSuccess code
          assertEqual (name <> err) marks (count "warning[G02827]" err)
          files <- written dir
          unless (marks == 0) (assertNamed texts files)
          contents <- readable dir files
          forM_ [t | t@(path, _) <- contents, takeFileName path /= "UNCONVERTED.txt"] $ \(path, text) ->
            -- Markdown writes the numbers 1.1 and 1-1 of a section and a table as 1\.1 and 1\-1
            let outside = T.replace "1\\-1" "1-1" (T.replace "1\\.1" "1.1" (withoutTags text))
             in assertBool (name <> path <> T.unpack outside) (not ("\\" `T.isInfixOf` outside))
    ]
  where
    golem dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""
    count what = length . filter (what `isInfixOf`) . lines

-- | A book with an inline mark and a mark of a block, their sources with words no output may have.
twoMarks :: Text
twoMarks = "# 見出し\n\nこれは[unconverted \"\\\\term{目印 secret}\" source=\"main.tex:12:4\"]です。\n\n@unconverted source=\"main.tex:20:1\"\n```tex\n\\begin{lemma}[目印]\nsecret\n\\end{lemma}\n```\n"

inBook :: Text -> (FilePath -> IO a) -> IO a
inBook source k = withSystemTempDirectory "golem-unconverted" $ \dir -> do
  createDirectoryIfMissing True (dir </> "fonts")
  BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" >>= BS.writeFile (dir </> "fonts/body.otf")
  writeText (dir </> "manifest.toml") (manifestToml testManifest {tmTargets = ["html", "epub", "text", "markdown", "pdf", "pdf-screen"]} <> "\n[pdf-outputs.lab]\nfrom = \"pdf\"\n")
  writeText (dir </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = 'fonts/body.otf'\n"
  writeText (dir </> "a.gm") source
  k dir

{- | Each example of docs/research/latex-template-import, its body converted
into the book, with its name and the number of its marks.
-}
withExamples :: (String -> FilePath -> Int -> IO ()) -> IO ()
withExamples k = do
  names <- sort . filter (".body.tex" `isSuffixOf`) <$> listDirectory examples
  length names @?= 19
  forM_ names $ \name -> inBook "" $ \dir -> do
    source <- BS.readFile (examples </> name)
    -- a table with a caption takes its number from its chapter (root ADR 0835)
    BS.writeFile (dir </> "main.tex") (TE.encodeUtf8 "\\chapter{章}\n" <> source)
    -- the conversion writes a new file only
    removeFile (dir </> "a.gm")
    (code, _, err) <- readCreateProcessWithExitCode (proc "golem" ["import", "latex", "main.tex", "--output", "a.gm"]) {cwd = Just dir} ""
    assertEqual (name <> err) ExitSuccess code
    k name dir (length (filter ("warning[G10100]" `isInfixOf`) (lines err)))
  where
    examples = "test/fixtures/latex-template-import"

-- | Without the outputs of the builds before, which a build of another target leaves.
cleared :: FilePath -> IO ()
cleared dir = removePathForcibly (dir </> "build")

-- | The files under build/, relative to the book.
written :: FilePath -> IO [FilePath]
written dir = do
  there <- doesDirectoryExist (dir </> "build")
  if there then under "build" else pure []
  where
    under rel = do
      entries <- sort <$> listDirectory (dir </> rel)
      concat
        <$> forM
          entries
          ( \entry -> do
              let path = rel </> entry
              isFile <- doesFileExist (dir </> path)
              if isFile then pure [path] else under path
          )

-- | The outputs with -unconverted in their names, or the list beside those that link to each other.
assertNamed :: [String] -> [FilePath] -> Assertion
assertNamed target files = do
  let lists = filter ((== "UNCONVERTED.txt") . takeFileName) files
      outputs = [f | f <- files, takeExtension f `elem` [".pdf", ".epub", ".txt"], f `notElem` lists]
  length lists @?= length (filter (`elem` ["html", "markdown"]) target)
  assertBool (show files) (all ("-unconverted" `isInfixOf`) outputs)
  assertBool (show files) (not (null outputs) || not (null lists))

-- | The files of text among the outputs.
readable :: FilePath -> [FilePath] -> IO [(FilePath, Text)]
readable dir files = forM (filter ((`elem` [".html", ".txt", ".md"]) . takeExtension) files) $ \path -> (path,) <$> readText (dir </> path)

-- | The text without the tags of what is not converted.
withoutTags :: Text -> Text
withoutTags t = case T.breakOn "未変換：" t of
  (before, rest)
    | T.null rest -> before
    | otherwise -> before <> withoutTags (T.drop 1 (T.dropWhile (`notElem` ("】<\n" :: String)) (T.drop 1 rest)))

readText :: FilePath -> IO Text
readText path = TE.decodeUtf8 <$> BS.readFile path

writeText :: FilePath -> Text -> IO ()
writeText path = BS.writeFile path . TE.encodeUtf8
