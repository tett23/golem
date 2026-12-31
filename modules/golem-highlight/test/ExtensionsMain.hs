{- | The grammars of extensions/grammars/, which golem does not hold and a
project copies (root ADR 0887). Each NAME.hpeg has a sample of the language,
test/NAME.txt, and its tokens, test/NAME.tokens: a line KIND, a tab and the
text of each token, "-" as the kind of a token without one, and an empty line
at the end of each line of the sample.
-}
module Main (main) where

import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Highlight
import System.Directory (listDirectory)
import System.FilePath (dropExtension, takeExtension, (<.>), (</>))
import Test.Tasty (TestTree, defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

-- | The grammars, from the directory of golem-highlight, where the tests run.
grammars :: FilePath
grammars = "../../extensions/grammars"

main :: IO ()
main = do
  names <- filesOf ".hpeg" grammars
  defaultMain $
    testGroup
      "root ADR 0887: the grammars of extensions/grammars/"
      [ testCase "there is one" (assertBool "none" (not (null names))),
        testCase "I2: every grammar has a sample and its tokens, and nothing else is there" $ do
          samples <- filesOf ".txt" (grammars </> "test")
          tokens <- filesOf ".tokens" (grammars </> "test")
          (samples, tokens) @?= (names, names),
        testGroup "I1, I2: golem reads the grammar, and the tokens of the sample are the expected ones" (map sampleTest names)
      ]
  where
    filesOf ext dir = sort . map dropExtension . filter ((== ext) . takeExtension) <$> listDirectory dir

sampleTest :: FilePath -> TestTree
sampleTest name = testCase name $ do
  grammar <- readText (grammars </> name <.> "hpeg")
  code <- readText (grammars </> "test" </> name <.> "txt")
  expected <- readText (grammars </> "test" </> name <.> "tokens")
  languages <- either (assertFailure . show) pure (addGrammar (T.pack name) grammar builtIn)
  language <- maybe (assertFailure "the name is not of a language") pure (languageOf languages (T.pack name))
  tokens <- either (assertFailure . show) pure (tokenize languages language code)
  T.intercalate "\n" [T.concat [t | Token _ t <- line] | line <- tokens] @?= code
  let actual = T.unlines (concat [[maybe "-" kindName kind <> "\t" <> t | Token kind t <- line] <> [""] | line <- tokens])
  assertBool ("the tokens are not those of test/" <> name <> ".tokens, but:\n" <> T.unpack actual) (actual == expected)

readText :: FilePath -> IO Text
readText path = TE.decodeUtf8 <$> BS.readFile path
