{- | The Markdown target (root ADR 0606): the files of a build, their bytes
in two builds, when the target is built, and the images it copies; and
its round trip with the import of root ADR 0607 (I6).
-}
module MarkdownTargetSpec (markdownTargetTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BS8
import Data.List (isPrefixOf, isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Markdown.Import (convertMarkdown)
import Golem.Syntax
import Support
import System.Directory (doesDirectoryExist, removeDirectoryRecursive)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

markdownTargetTests :: TestTree
markdownTargetTests =
  testGroup
    "the Markdown target (root ADR 0606)"
    [ testCase "root ADR 0606 I1, I2: two builds write the same files, one per source file, of the same bytes" $
        withSystemTempDirectory "golem-markdown" $ \tmp -> do
          copyTree fixture tmp
          first <- markdownBuild tmp
          removeDirectoryRecursive (tmp </> "build")
          second <- markdownBuild tmp
          Map.keys first @?= ["chapters/01.md", "chapters/02.md", "front.md"]
          second @?= first,
      testCase "root ADR 0606 I5: without [targets.markdown] a build without --target writes no build/markdown" $
        withSystemTempDirectory "golem-markdown" $ \tmp -> do
          copyTree fixture tmp
          -- the PDF of the sample stops without its fonts; the other targets are written
          _ <- build (defaultOptions tmp) {optTargets = Just allTargets}
          doesDirectoryExist (tmp </> "build" </> "html") >>= (@?= True)
          doesDirectoryExist (tmp </> "build" </> "markdown") >>= (@?= False),
      testCase "root ADR 0606: with [targets.markdown] a build without --target writes build/markdown" $
        withSystemTempDirectory "golem-markdown" $ \tmp -> do
          copyTree fixture tmp
          BS.appendFile (tmp </> "manifest.toml") "\n[targets.markdown]\n"
          -- the PDF of the sample stops without its fonts; the other targets are written
          _ <- build (defaultOptions tmp) {optTargets = Just allTargets}
          doesDirectoryExist (tmp </> "build" </> "html") >>= (@?= True)
          doesDirectoryExist (tmp </> "build" </> "markdown") >>= (@?= True),
      testCase "root ADR 0606: the images of the HTML output are copied to the same paths" $
        withSystemTempDirectory "golem-markdown" $ \tmp -> do
          copyTree "../../examples/driver/complex-horizontal" tmp
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetMarkdown]}
          assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
          html <- buildFiles (tmp </> "build" </> "html")
          markdown <- buildFiles (tmp </> "build" </> "markdown")
          let images = Map.filterWithKey (\p _ -> "images/" `isPrefixOf` p) html
          assertBool "the book has images" (not (Map.null images))
          Map.filterWithKey (\p _ -> not (".md" `isSuffixOf` p)) markdown @?= images,
      testCase "root ADR 0607 I6: Markdown of a source, imported, written and imported again, is the first import" $
        withSystemTempDirectory "golem-markdown" $ \tmp -> do
          unnumbered tmp
          md <- markdownOf tmp roundTripSource
          roundTrip tmp md,
      testCase "root ADR 0607 I6: the Markdown of the sample without dropped elements and links to files round-trips" $
        withSystemTempDirectory "golem-markdown" $ \tmp -> do
          unnumbered tmp
          files <- markdownBuild tmp
          let imported md = convertMarkdown (FileId 0) (TE.decodeUtf8 md)
              kept = [md | (p, md) <- Map.toList files, ".md" `isSuffixOf` p, null (snd (imported md)), webLinksOnly (fst (imported md))]
          assertBool "a file of the sample has no dropped element" (not (null kept))
          mapM_ (roundTrip tmp) kept
    ]

{- | The sample with headings without numbers. The Markdown of root
ADR 0606 writes a number as text of its heading, which the import keeps
and a build numbers again; so the round trip of I6 holds for headings
without numbers only.
-}
unnumbered :: FilePath -> IO ()
unnumbered dir = do
  copyTree fixture dir
  BS.writeFile (dir </> "style.toml") (BS.concat ["[headings." <> BS8.pack (show n) <> "]\nnumber = \"\"\n" | n <- [1 .. 6 :: Int]])

{- | Whether every link of a source goes to http or https. A link to
another Markdown file of the book, which root ADR 0606 writes for a cross
reference, is G02126 in a build, so the round trip of I6 holds for links
to the web only.
-}
webLinksOnly :: T.Text -> Bool
webLinksOnly src = all (\(_, rest) -> any (`T.isPrefixOf` T.drop (T.length "[link \"") rest) ["http://", "https://"]) (T.breakOnAll "[link \"" src)

{- | A source with the elements that root ADR 0607 keeps: a heading,
emphasis, code, lists, a table, a code block, a link and a note.
-}
roundTripSource :: T.Text
roundTripSource =
  T.unlines
    [ "# 見出し",
      "",
      "本文の[strong: 強い]と[italic: 斜め]と[code: a`b]の段落。",
      "",
      "- 項目一",
      "- 項目二",
      "",
      "+ 一つめ",
      "+ 二つめ",
      "",
      "| 列 | 列二 |",
      "| :--- | ---: |",
      "| a | b |",
      "",
      "```hs",
      "main = pure ()",
      "```",
      "",
      "[link \"https://example.com/\": 例]の文に注[note: 注の本文。]を付ける。"
    ]

{- | Imports the Markdown with no diagnostic, builds the source to Markdown
in place of chapters/01.gm of the project, and imports that again: the
same source (root ADR 0607 I6).
-}
roundTrip :: FilePath -> BS.ByteString -> IO ()
roundTrip dir md = do
  let (first, ds) = convertMarkdown (FileId 0) (TE.decodeUtf8 md)
  assertEqual (T.unpack first) [] (map diagCode ds)
  assertBool "the import has text" (not (T.null first))
  again <- markdownOf dir first
  fst (convertMarkdown (FileId 0) (TE.decodeUtf8 again)) @?= first

-- | The Markdown of a source as chapters/01.gm of the project.
markdownOf :: FilePath -> T.Text -> IO BS.ByteString
markdownOf dir source = do
  BS.writeFile (dir </> "chapters" </> "01.gm") (TE.encodeUtf8 source)
  files <- markdownBuild dir
  maybe (assertFailure "no chapters/01.md") pure (Map.lookup "chapters/01.md" files)

-- | Builds the Markdown alone, without errors; the files under build/markdown and their bytes.
markdownBuild :: FilePath -> IO (Map.Map FilePath BS.ByteString)
markdownBuild dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetMarkdown]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  buildFiles (dir </> "build" </> "markdown")
