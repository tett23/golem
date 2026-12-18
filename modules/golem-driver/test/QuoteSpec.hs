{- | Quotes and fences of prose in the PDF (root ADR 0696): their
paragraphs are broken as other paragraphs, and a quote is a BlockQuote
of the structure tree.
-}
module QuoteSpec (quoteTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..))
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The structure tree of the PDF of a one-chapter project.
structureOf :: T.Text -> IO T.Text
structureOf source = withSystemTempDirectory "golem-quote" $ \tmp -> do
  writeProject tmp miniManifest horizontalStyle source []
  r <- builtStructure (defaultOptions tmp) {optFonts = fakeProvider}
  either (\ds -> assertFailure (show (map diagCode ds)) >> pure "") pure r

-- | The lines below each line named so in a tree, by their indentation, without it.
childrenOf :: T.Text -> T.Text -> [[T.Text]]
childrenOf name tree = go [(T.length (T.takeWhile (== ' ') l), T.strip l) | l <- T.lines tree]
  where
    go = \case
      [] -> []
      (d, l) : rest
        | l == name -> let (kids, _) = span ((> d) . fst) rest in map snd kids : go rest
        | otherwise -> go rest

{- | The blocks of a.gm after the evaluation of a project of a quote
between paragraphs, with the manifest given more.
-}
evaluatedBlocks :: T.Text -> IO [Block]
evaluatedBlocks extra = withSystemTempDirectory "golem-quote" $ \tmp -> do
  writeProject tmp (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"]} <> extra)) horizontalStyle "前。\n\n> 一。\n>\n> 二。\n\n後。\n" []
  BS.writeFile (tmp </> "f.emet") "@filter\npub same :: Blocks -> Blocks\nsame bs = bs\n"
  e <- evaluateProject Dev tmp >>= either (\f -> assertFailure (show (map diagCode (pfDiagnostics f))) >> fail "unreachable") pure
  pure [b | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm", Just r <- [Map.lookup fid (evResults e)], b <- docBlocks (erDocument r)]

quoteTests :: TestTree
quoteTests =
  testGroup
    "quotes and fences of prose (root ADR 0696)"
    [ testCase "root ADR 0696 I2: wrap long prose without a code notice" $
        withSystemTempDirectory "golem-quote" $ \tmp -> do
          let long = T.replicate 40 "あ"
              before = "> " <> long <> "\n\n```quote\n" <> long <> "\n```\n\n```prose\n" <> long <> "\n```\n\n"
              source = before <> "```\n" <> long <> "\n```\n"
          writeProject tmp miniManifest horizontalStyle source []
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
          [diagCode d | d <- brDiagnostics r, isError d] @?= []
          -- the code alone is wrapped as code, and G07030 is at its first line
          [spanStart (diagSpan d) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07030"] @?= [BS.length (TE.encodeUtf8 before)],
      testCase "root ADR 0696 I1, A3: a quote is a BlockQuote of its paragraphs; a fence of prose makes plain paragraphs" $ do
        t <- structureOf "前。\n\n> 一。\n>\n> 二。\n\n```quote\n三。\n```\n\n```prose\n四。\n```\n"
        length (filter (== "P") (map T.strip (T.lines t))) @?= 5
        map (length . filter (== "P")) (childrenOf "BlockQuote" t) @?= [2, 1],
      testCase "root ADR 0696 I5: filters preserve quote boundaries (Emet)" $ do
        plain <- evaluatedBlocks ""
        filtered <- evaluatedBlocks "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"same\"\nfiles = [\"a.gm\"]\n"
        [length bs | Block _ _ _ (QuoteBlock bs) <- plain] @?= [2]
        filtered @?= plain
    ]
