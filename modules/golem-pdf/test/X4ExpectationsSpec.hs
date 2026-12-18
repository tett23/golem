{- | The InDesign and Acrobat PDFs of the research against the expectations
drawn from the decisions (golem-pdf ADR 0017 A4). A rule the preflight does
not implement in full is undecided when the preflight finds nothing, so the
test asks of an expected violation only that the rule neither conforms nor
is not applicable, and of an expected nonconforming PDF that it does not
conform; when an expected rule is violated, the PDF must be nonconforming.
-}
module X4ExpectationsSpec (x4ExpectationTests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf.X4.Ledger (loadLedger)
import Golem.Pdf.X4.Validate
import Test.Tasty
import Test.Tasty.HUnit

research :: FilePath
research = "../../docs/golem-pdf/research/"

ids :: Text -> [Text]
ids t = if t == "-" then [] else T.splitOn "," t

x4ExpectationTests :: TestTree
x4ExpectationTests =
  testCase "golem-pdf ADR 0017 A4: the InDesign and Acrobat PDFs agree with test/x4-a4-expectations.tsv as far as the rules decide" $ do
    table <- map (T.splitOn "\t") . drop 1 . T.lines . TE.decodeUtf8 <$> BS.readFile "test/x4-a4-expectations.tsv"
    ledger <- loadLedger "../../docs/golem-pdf/x4-ledger" >>= either (assertFailure . T.unpack) pure
    wrong <- fmap concat . mapM (check ledger) $ table
    wrong @?= []
  where
    check ledger = \case
      [file, conclusion, violated, notViolated, _] -> do
        v <- validate ledger (Callers [] [] []) <$> BS.readFile (research <> T.unpack file)
        let results = [(resultRule r, r) | r <- validationRules v]
            violation i = case lookup i results of
              Nothing -> [(file, i, "no such rule")]
              Just r -> [(file, i, T.pack (show (resultOutcome r))) | resultOutcome r `elem` [Conforms, NotApplicable]]
            noViolation i = case lookup i results of
              Nothing -> [(file, i, "no such rule")]
              Just r -> [(file, i, "Violates") | resultOutcome r == Violates]
            concluded
              | conclusion == "不適合" && validationConclusion v == ConformsToFileRequirements = [(file, "conclusion", "conforms")]
              | any (\i -> fmap resultOutcome (lookup i results) == Just Violates) (ids violated) && validationConclusion v /= Nonconforming = [(file, "conclusion", T.pack (show (validationConclusion v)))]
              | otherwise = []
        pure (concatMap violation (ids violated) <> concatMap noViolation (ids notViolated) <> concluded)
      row -> pure [(T.intercalate "\t" row, "row", "not 5 columns")]
