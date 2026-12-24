-- | Format one mark from already resolved records; first-note selection belongs to the caller.
module Golem.Assemble.BibliographyCitations
  ( BibliographyCitationUse (..),
    BibliographyCitationRecord (..),
    formatBibliographyCitationMark,
    bibliographyCitationMarkDoubledPeriods,
  )
where

import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Golem.Assemble.BibliographyRecords
import Golem.Assemble.BibliographySort (authorSortKey)
import Golem.Assemble.CitationFormats (joinBibliographyCitations)
import Golem.Assemble.Plain (inlineText)
import Golem.Bibliography (CslDate (..), CslName (..))
import Golem.Bibliography.Csl (CslPerson (..), CslRecord, recordDate, recordNames)
import Golem.Bibliography.Names qualified as Names
import Golem.Bibliography.Style
import Golem.Doc.Citation (CitePiece (..))
import Golem.Doc.IR (CiteItem (..), citationYearOnly)
import Golem.Syntax (SrcSpan)

data BibliographyCitationUse
  = BibliographyInitialCitation
  | BibliographySubsequentCitation !Integer
  | BibliographyDeferredSubsequentCitation !SrcSpan !Int
  deriving stock (Eq, Show)

data BibliographyCitationRecord d = BibliographyCitationRecord
  { bcrRecord :: !CslRecord,
    bcrStyle :: !(BibliographyStyle d),
    bcrNumber :: !Int,
    bcrYearSuffix :: !Text,
    bcrUse :: !BibliographyCitationUse
  }

{- | The caller resolves language overlays, assigned numbers, year suffixes and
the use of each citation. This function keeps those choices with the item
through sorting, then applies its literal affixes and the book's envelope.
-}
formatBibliographyCitationMark :: BibliographyStyle d -> [(CiteItem (), BibliographyCitationRecord d)] -> Either BibliographyProblem [CitePiece]
formatBibliographyCitationMark global input = do
  ordered <- case bsCitationSort global of
    Just "year" -> pure (sortOn citationYear input)
    Just "author-year" -> do
      keys <- traverse citationAuthorYear input
      pure (map snd (sortOn fst (zip keys input)))
    _ -> pure input
  pieces <- traverse citation ordered
  pure (joinBibliographyCitations (fromMaybe "" (bsCitationPrefix global)) (fromMaybe "" (bsCitationSuffix global)) (fromMaybe "" (bsCitationDelimiter global)) pieces)
  where
    citationYear (_, value) = case recordDate "issued" (bcrRecord value) of
      Just (DateParts year _ _) -> Just year
      _ -> Nothing
    citationAuthorYear pair@(_, value) = do
      separator <- maybe (Left (missingItem "names.author.part-delimiter がありません")) Right (Map.lookup "author" (bsNames (bcrStyle value)) >>= bnPartDelimiter)
      -- The whole author list, as in the list's author key (root ADR 0488).
      let bibName = \case
            PersonalName family given -> Names.PersonalName family given
            LiteralName literal -> Names.LiteralName literal
      pure ([authorSortKey separator reading (Just (bibName name)) | CslPerson name reading <- recordNames "author" (bcrRecord value)], citationYear pair)
    citation (item, value) = do
      pieces <- formatBibliographyCitationFormWithSuffix (citationForm item value) (bcrYearSuffix value) (bcrStyle value) (bcrNumber value) (citLocator item) (bcrRecord value)
      let literal inlines = [CiteText text | let text = foldMap inlineText inlines, text /= ""]
      pure (literal (citPrefix item) <> pieces <> literal (citSuffix item))

{- | The cited key and field of each place in the items where a field's
period meets the next literal's (root ADR 0487), in input order. The
literal affixes and the envelope of the mark are not looked at.
-}
bibliographyCitationMarkDoubledPeriods :: [(CiteItem (), BibliographyCitationRecord d)] -> Either BibliographyProblem [(Text, Text)]
bibliographyCitationMarkDoubledPeriods = fmap concat . traverse doubled
  where
    doubled (item, value) = map (citKey item,) <$> bibliographyCitationDoubledPeriodsWithSuffix (citationForm item value) (bcrYearSuffix value) (bcrStyle value) (bcrNumber value) (citLocator item) (bcrRecord value)

-- | A note-mode style chooses by the use; any style takes the year form for a year-only item.
citationForm :: CiteItem () -> BibliographyCitationRecord d -> BibliographyCitationForm
citationForm item value = case bcrUse value of
  BibliographySubsequentCitation firstNote | note -> SubsequentCitationForm firstNote
  BibliographyDeferredSubsequentCitation target number | note -> DeferredSubsequentCitationForm (target, number)
  _ | citationYearOnly item -> YearCitationForm
  _ -> OrdinaryCitationForm
  where
    note = bsCitationMode (bcrStyle value) == Just "note"
