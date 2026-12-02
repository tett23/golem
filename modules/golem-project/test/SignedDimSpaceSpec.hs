{- | A space after the minus of a dimension (root ADR 0486): the minus and
the number are written together, and the rest of the reading is the one
before the ADR.
-}
module SignedDimSpaceSpec (tests) where

import Data.Char (isSpace)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Dim (..), parseDim, parseSignedDim)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | `parseSignedDim` before root ADR 0486, copied to compare with.
before :: Text -> Maybe Dim
before t = case T.stripPrefix "-" (T.strip t) of
  Just rest
    | not ("-" `T.isPrefixOf` rest) -> negateDim <$> parseDim rest
    | otherwise -> Nothing
  Nothing -> parseDim t
  where
    negateDim = \case
      Abs x -> Abs (negate x)
      Zw r -> Zw (negate r)

-- | The spaces that may follow the minus: ASCII, a tab, a full-width one, and others of `isSpace`.
spaces :: [Text]
spaces = [" ", "\t", "\x3000", "\n", "\x2003", "\xa0", "  "]

-- | Texts after the minus and its space: dimensions, zero, a minus again, and others that are not.
rests :: [Text]
rests = ["5mm", "1zw", "0", "-0", "-5mm", "10.5pt", "13Q", "zw", "1 zw", "x"]

-- | The padding around a whole value.
pads :: [Text]
pads = ["", " ", "\x3000", "\t"]

-- | Whether a text is the one of I1: after the strip, a minus and a space.
minusThenSpace :: Text -> Bool
minusThenSpace t = case T.uncons (T.strip t) of
  Just ('-', rest) -> maybe False (isSpace . fst) (T.uncons rest)
  _ -> False

-- | Texts that are not of I1: with no minus, with a minus right before the number, and others.
others :: [Text]
others =
  [p <> s <> n <> u <> p | p <- pads, s <- ["", "-", "--", "+", "-+"], n <- ["", "0", "5", "1.5", "0.125", ".5", "5.", "\xff15"], u <- ["mm", "zw", "pt", "in", "Q", "H", " mm", "", "cm"]]
    <> ["-", "-0", "0", "-1-2mm", "-\x200b" <> "5mm"]

codes :: Either [Diagnostic] a -> [Text]
codes = either (map (\d -> let DiagnosticCode c = diagCode d in c)) (const [])

tests :: TestTree
tests =
  testGroup
    "root ADR 0486"
    [ testCase "root ADR 0486 I1: a space after the minus is not a dimension" $ do
        let texts = [p <> "-" <> s <> r <> p | p <- pads, s <- spaces, r <- rests]
            read' = [t | t <- texts, isJust (parseSignedDim t)]
        assertBool "every text is of I1" (all minusThenSpace texts)
        take 5 read' @?= [],
      testCase "root ADR 0486 I1: the rows of the table are not dimensions" $
        map parseSignedDim ["- 5mm", "-\x3000\&5mm", "-\t5mm", " - 1zw ", "- 0", "- -0"] @?= replicate 6 Nothing,
      testCase "root ADR 0486 I2: a text with no space after the minus reads as before" $ do
        let texts = filter (not . minusThenSpace) others
            differ = [t | t <- texts, parseSignedDim t /= before t]
        assertBool "the texts cover dimensions" (any (isJust . before) texts)
        differ @?= [],
      testCase "root ADR 0486 I2: the rows of the table read as before" $ do
        parseSignedDim "-5mm" @?= before "-5mm"
        assertBool "-5mm is a dimension" (isJust (parseSignedDim "-5mm"))
        parseSignedDim "-0" @?= Just (Abs 0)
        parseSignedDim " -1zw " @?= Just (Zw (-1))
        map parseSignedDim ["-", "--1zw", "\xff15mm"] @?= replicate 3 Nothing,
      testCase "root ADR 0486 I3: a space after the minus of first-line-indent is one G03006" $
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nindent = \"2zw\"\nfirst-line-indent = \"- 1zw\"\n") @?= ["G03006"],
      testCase "root ADR 0486 I3: a minus right before the number of first-line-indent is no error" $
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nindent = \"2zw\"\nfirst-line-indent = \"-1zw\"\n") @?= []
    ]
