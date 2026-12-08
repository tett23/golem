{- | The Markdown target (root ADR 0606): the files of a build, their bytes
in two builds, when the target is built, and the images it copies.
-}
module MarkdownTargetSpec (markdownTargetTests) where

import Data.ByteString qualified as BS
import Data.List (isPrefixOf, isSuffixOf)
import Data.Map.Strict qualified as Map
import Golem.Driver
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
          Map.filterWithKey (\p _ -> not (".md" `isSuffixOf` p)) markdown @?= images
    ]

-- | Builds the Markdown alone, without errors; the files under build/markdown and their bytes.
markdownBuild :: FilePath -> IO (Map.Map FilePath BS.ByteString)
markdownBuild dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetMarkdown]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  buildFiles (dir </> "build" </> "markdown")
