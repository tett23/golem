module Bibliography0487Spec (tests) where

import BibliographyStyleFixture (emptyBibliographyStyle)
import Control.Monad (forM_, replicateM)
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble.BibliographyCitations (BibliographyCitationRecord (..), BibliographyCitationUse (..), bibliographyCitationMarkDoubledPeriods)
import Golem.Assemble.BibliographyRecords (bibliographyRecordDoubledPeriodsWithSuffix, formatBibliographyRecordWithSuffix)
import Golem.Bibliography (entryText)
import Golem.Bibliography.Csl (CslRecord, decodeCslRecords)
import Golem.Bibliography.Formats (BibliographyFragment (..), bibliographyDoubledPeriods)
import Golem.Bibliography.Style
import Golem.Doc.IR (CiteItem (..), Inline)
import Golem.Syntax.Span (FileId (..), mkSpan)
import Test.Tasty
import Test.Tasty.HUnit

-- | An item of a key alone, a helper of the tests (root ADR 0495).
citeItem :: Text -> CiteItem r
citeItem k = CiteItem k Nothing [] []

tests :: TestTree
tests =
  testGroup
    "root ADR 0487 doubled periods"
    [ testCase "root ADR 0487 I1: the count equals the field-then-literal period boundaries of every short fragment list" $
        forM_ [0 .. 4] $ \size -> forM_ (replicateM size alphabet) $ \fragments ->
          length (bibliographyDoubledPeriods fragments) @?= boundaries fragments,
      testCase "root ADR 0487 I1: each reported name is the field before the boundary, in order" $
        bibliographyDoubledPeriods [BibliographyField "author" "J." Nothing, BibliographyLiteral ". ", BibliographyField "title" "T." Nothing, BibliographyLiteral ".", BibliographyField "year" "2020." Nothing]
          @?= ["author", "title"],
      testCase "root ADR 0487 I1: the rows of the table through a declared entry" $
        forM_ entryRows $ \(label, declaration, json, expected) -> do
          record <- one json
          assertEqual label (Right expected) (bibliographyRecordDoubledPeriodsWithSuffix "" declaration 1 record),
      testCase "root ADR 0487 I2, root ADR 0495 I3: the entry text keeps the doubled period" $ do
        record <- one (author "J.")
        fmap entryText (formatBibliographyRecordWithSuffix "" (declared ["{author}", ". {year}", "."] False) 1 record) @?= Right "Smith, J.. 2020.",
      testCase "root ADR 0487 I1: every note citation counts, initial and subsequent, with its key" $ do
        record <- one "{\"id\":\"a\",\"title\":\"Done.\"}"
        let style = (declared ["{title}", "."] False) {bsCitationMode = Just "note", bsCitation = Just ["{title}", "."], bsSubsequent = Just ["{title}", "."]}
            item use = (citeItem "a", BibliographyCitationRecord record style 1 "" use)
        bibliographyCitationMarkDoubledPeriods [item BibliographyInitialCitation] @?= Right [("a", "title")]
        bibliographyCitationMarkDoubledPeriods [item (BibliographyDeferredSubsequentCitation (mkSpan (FileId 1) 0 1) 1)] @?= Right [("a", "title")]
        bibliographyCitationMarkDoubledPeriods [item BibliographyInitialCitation, item BibliographyInitialCitation] @?= Right [("a", "title"), ("a", "title")]
    ]

alphabet :: [BibliographyFragment ()]
alphabet =
  [ BibliographyField "f" "x." Nothing,
    BibliographyField "f" "." Nothing,
    BibliographyField "f" "x.." Nothing,
    BibliographyField "f" "x" Nothing,
    BibliographyField "f" "x．" Nothing,
    BibliographyField "f" "x…" Nothing,
    BibliographyLiteral ". ",
    BibliographyLiteral ".",
    BibliographyLiteral " (",
    BibliographyLiteral "．"
  ]

-- | The oracle: walk the list and look at each field and the fragment after it.
boundaries :: [BibliographyFragment ()] -> Int
boundaries = \case
  BibliographyField _ value _ : rest@(BibliographyLiteral next : _) -> (if lastIsPeriod value && firstIsPeriod next then 1 else 0) + boundaries rest
  _ : rest -> boundaries rest
  [] -> 0
  where
    lastIsPeriod value = fmap snd (T.unsnoc value) == Just '.'
    firstIsPeriod next = fmap fst (T.uncons next) == Just '.'

entryRows :: [(String, BibliographyStyle Int, Text, [Text])]
entryRows =
  [ ("J. before '. {year}'", declared chicago False, author "J.", ["author"]),
    ("John before '. {year}'", declared chicago False, author "John", []),
    ("J. before ' ({year})'", declared ["{author}", " ({year})", "."] False, author "J.", []),
    ("J. with initials '{i}'", initialsAs "{i}", author "J.", []),
    ("J. with initials '{i}.'", initialsAs "{i}.", author "J.", ["author"]),
    ("a title ending with a period", declared ["{title}", ". "] False, title "Done.", ["title"]),
    ("a value that is one period", declared ["{title}", ". "] False, title ".", ["title"]),
    ("a value ending with two periods", declared ["{title}", ". "] False, title "Done..", ["title"]),
    ("a full-width period", declared ["{title}", ". "] False, title "Done．", []),
    ("an ellipsis", declared ["{title}", ". "] False, title "Done…", []),
    ("the last field", declared ["{title}"] False, title "Done.", []),
    ("an omitted piece changes the neighbour", declared ["{title}", " vol. {volume}", ". end"] False, title "Done.", ["title"])
  ]
  where
    chicago = ["{author}", ". {year}", ". {title}", "."]
    initialsAs format = (declared chicago True) {bsNames = Map.singleton "author" (nameOptions True (Just format))}

declared :: [Text] -> Bool -> BibliographyStyle Int
declared pieces initials =
  emptyBibliographyStyle
    { bsTypes = Map.singleton "default" (BibliographyType (Just pieces) Map.empty),
      bsNames = Map.singleton "author" (nameOptions initials (if initials then Just "{i}." else Nothing))
    }

nameOptions :: Bool -> Maybe Text -> BibliographyNames
nameOptions initials format =
  emptyBibliographyNames
    { bnOrder = Just "family-given",
      bnPartDelimiter = Just ", ",
      bnInitials = Just initials,
      bnInitialFormat = format,
      bnInitialDelimiter = Just " ",
      bnDelimiter = Just ", ",
      bnLastDelimiter = Just ", "
    }

author :: Text -> Text
author given = "{\"id\":\"a\",\"title\":\"T\",\"issued\":{\"date-parts\":[[2020]]},\"author\":[{\"family\":\"Smith\",\"given\":\"" <> given <> "\"}]}"

title :: Text -> Text
title value = "{\"id\":\"a\",\"title\":\"" <> value <> "\"}"

one :: Text -> IO (CslRecord Inline)
one json = case decodeCslRecords (BL.fromStrict (TE.encodeUtf8 ("[" <> json <> "]"))) of
  Right [record] -> pure record
  other -> assertFailure (show (fmap length other)) >> fail "one record"
