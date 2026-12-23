{- | Displayed formulas inside paragraphs, and the theorems the paragraphs
make, through the parts of Golem that this package puts together: the
formatter, the evaluation and the assembly (root ADR 0783).
-}
module DisplayMathSpec (displayMathTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..))
import Golem.Doc.IR
import Golem.Driver (Evaluated (..), evaluateProject)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Fmt (FormatResult (..), format)
import Golem.Parser (noDelimiters)
import Golem.Project (ProjectFailure (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The evaluation of a project of one chapter whose paragraphs end as given.
evaluated :: Text -> Text -> IO Evaluated
evaluated separator source = withSystemTempDirectory "golem-display-math" $ \dir -> do
  BS.writeFile (dir </> "manifest.toml") . TE.encodeUtf8 $
    manifestToml testManifest {tmSource = Just separator, tmTargets = ["text"]}
  BS.writeFile (dir </> "style.toml") . TE.encodeUtf8 $
    T.unlines
      [ "[page]",
        "size = \"A5\"",
        "binding = \"left\"",
        "writing-mode = \"horizontal\"",
        "",
        "[math]",
        "number = \"({n})\"",
        "",
        "[paragraph-styles.proof]",
        "",
        "[theorems.proof]",
        "name = \"証明\"",
        "numbered = false",
        "qed = true"
      ]
  BS.writeFile (dir </> "a.gm") (TE.encodeUtf8 source)
  evaluateProject Dev dir >>= either (assertFailure . show . pfDiagnostics) pure

-- | The blocks of the evaluation as text, without the positions in the manuscript.
withoutPositions :: Evaluated -> [String]
withoutPositions e = [blank (show (docBlocks (erDocument r))) | r <- Map.elems (evResults e)]
  where
    blank = \case
      s | Just rest <- following "spanStart = " s -> "spanStart" <> blank (dropWhile isDigit rest)
      s | Just rest <- following "spanEnd = " s -> "spanEnd" <> blank (dropWhile isDigit rest)
      c : rest -> c : blank rest
      [] -> []
    following p s = if take (length p) s == p then Just (drop (length p) s) else Nothing

math :: Text
math = "@math\n```\nx\n```\n"

displayMathTests :: TestTree
displayMathTests =
  testGroup
    "displayed formulas inside paragraphs (root ADR 0783)"
    [ testCase "root ADR 0783 I12: formatting leaves the evaluation as it is, but for the positions"
        $ forM_
          [ "a\n" <> math <> "b\n",
            "a\n\n" <> math <> "\nb\n",
            "a\n" <> math <> "\nb\n",
            "@style proof\n:::\na\n" <> math <> math <> "b\n:::\n",
            "- a\n  @math\n  ```\n  x\n  ```\n  b\n"
          ]
        $ \source -> forM_ ["blank-line", "line"] $ \separator -> do
          formatted <- case format noDelimiters source of
            Formatted t -> pure t
            Unformattable ds -> assertFailure (show ds)
          written <- evaluated separator source
          reformatted <- evaluated separator formatted
          withoutPositions reformatted @?= withoutPositions written,
      testCase "root ADR 0783 I15: the paragraphs the assembly gives no word are those of the @style that the evaluation warns about"
        $ forM_
          [ ("@style proof\na\n\n@style proof\nb\n\n@style proof\nc\n", [5, 8]),
            ("@style proof\na\n\n" <> math <> "\n@style proof\nb\n", [10]),
            ("@style proof\na\n\n@blank-line\n\n@style proof\nb\n\n@style proof\nc\n", [10]),
            ("@style proof\na\n\n- b\n\n@style proof\nc\n", [])
          ]
        $ \(source, expected) -> do
          e <- evaluated "blank-line" source
          let lineOf offset = 1 + T.count "\n" (TE.decodeUtf8 (BS.take offset (TE.encodeUtf8 source)))
              continued = [lineOf (spanStart (blockSpan b)) | Just book <- [evBook e], d <- bookDocs book, b@Block {blockBody = TheoremBlock _ TheoremHead {thTitle = Nothing} _} <- docBlocks d]
              warned = [lineOf (spanStart (diagSpan d)) | d <- evDiagnostics e, diagCode d == DiagnosticCode "G02825"]
          continued @?= expected
          -- the paragraph is on the line after its @style
          map (+ 1) warned @?= expected
    ]
