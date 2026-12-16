-- | URLs written in a bibliography piece reach the outputs as URLs (root ADR 0626).
module Bibliography0626Spec (tests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Syntax (isError)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "root ADR 0626: URLs in bibliography pieces"
    [ testCase "root ADR 0626 I1: the DOI URL of the paper sample (discourse-politeness) breaks inside its line in PDF" $ do
        let dir = "../../samples/papers/discourse-politeness/"
            url = "https://doi.org/10.20721/nihongokyoiku.162.0_34"
        manifest <- BS.readFile (dir <> "manifest.toml")
        style <- BS.readFile (dir <> "style.toml")
        paper <- BS.readFile (dir <> "paper.gm")
        references <- BS.readFile (dir <> "references.json")
        (_, pl) <- layoutMiniWith manifest (withoutFonts style) "" [("paper.gm", paper), ("references.json", references)] >>= either (assertFailure . show) pure
        let ls = lineTexts pl
            -- the line where the URL starts and the line after it
            pairs = [(this, next) | (this, next) <- zip ls (drop 1 ls), url `T.isInfixOf` (this <> next)]
        assertBool (show ls) (not (any (url `T.isInfixOf`) ls))
        case pairs of
          [(this, next)] -> do
            -- the URL starts after the text before it, not on a line of its own
            assertBool (show (this, next)) (not ("https://" `T.isPrefixOf` this))
            assertBool (show (this, next)) ("https://" `T.isInfixOf` this)
          _ -> assertFailure (show ls),
      testCase "root ADR 0626 I1: a URL written in a piece is a link in HTML" $
        withSystemTempDirectory "golem-0626" $ \tmp -> do
          BS.writeFile (tmp </> "manifest.toml") ("bibliography = [\"refs.json\"]\n" <> miniManifest <> "[targets.html]\n")
          BS.writeFile (tmp </> "style.toml") (horizontalStyle <> declaration)
          TIO.writeFile (tmp </> "a.gm") "本文[cite a]。\n\n@bibliography\n"
          BS.writeFile (tmp </> "refs.json") "[{\"id\": \"a\", \"type\": \"book\", \"title\": \"A\", \"DOI\": \"10.1/x\"}]"
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
          assertEqual "no errors" [] (filter isError (brDiagnostics r))
          page <- TIO.readFile (tmp </> "build/html/a.html")
          assertBool (T.unpack page) ("A. <a class=\"cs-url\" href=\"https://doi.org/10.1/x\">https://doi.org/10.1/x</a>." `T.isInfixOf` page)
    ]
  where
    declaration =
      BC.unlines
        [ "[bibliography]",
          "style='custom'",
          "[bibliography.styles.custom]",
          "citation-mode='numeric'",
          "citation=['{number}']",
          "citation-delimiter=', '",
          "citation-prefix='['",
          "citation-suffix=']'",
          "citation-sort='written'",
          "sort=['citation']",
          "hanging-indent='0pt'",
          "year-suffix=false",
          "page-range='full'",
          "range-delimiter='-'",
          "[bibliography.styles.custom.types.book]",
          "pieces=['{title}. ', 'https://doi.org/{DOI}.']"
        ]

{- | The style of a sample without its fonts: the tests lay it out with the
fake fonts (the fonts of the samples are copied in by hand).
-}
withoutFonts :: BS.ByteString -> BS.ByteString
withoutFonts = BC.unlines . go . BC.lines
  where
    go = \case
      l : rest
        | "[fonts." `BS.isPrefixOf` l -> go (dropWhile (not . ("[" `BS.isPrefixOf`)) rest)
        | "font = " `BS.isPrefixOf` l -> go rest
        | otherwise -> l : go rest
      [] -> []
