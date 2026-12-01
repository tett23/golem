{- | Stable sorting of already resolved bibliography fields (root ADR
0470). The author key is supplied after normalization, and the payload
always travels with its fields, including citation locators.
-}
module Golem.Assemble.BibliographySort
  ( SortFields (..),
    sortBibliographyEntries,
    authorSortKey,
    authorNeedsSortKeyWarning,
    bibliographyYearSuffixes,
  )
where

import Data.List (elemIndex, findIndex, sortBy, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble.BibliographyNames (BibliographyName (..))
import Golem.Assemble.Formats (lowerAlphaNotation, writeNumber)
import Golem.Unicode.Latin (latinSortKey)
import Golem.Unicode.Script (isHanOrKana)

{- | Resolved keys; each author key is lowercase with Latin diacritics
removed, and the list keeps the authors in their written order.
-}
data SortFields = SortFields
  { sfAuthors :: ![Text],
    sfYear :: !(Maybe Integer),
    sfTitle :: !Text,
    sfLanguage :: !Text,
    sfCitation :: !Int
  }
  deriving stock (Eq, Show)

{- | Sort by the declared keys in order, retaining input order for ties.
Author lists compare lexicographically, a proper prefix first, so a single
author precedes a coauthored work by the same first author (root ADR 0488).
A language order groups primary subtags, with unlisted languages at @*@
or at the end; without an order their primary subtags are compared.
No declaration defaults are supplied by this function.
-}
sortBibliographyEntries :: [Text] -> Maybe [Text] -> (a -> SortFields) -> [a] -> [a]
sortBibliographyEntries keys languageOrder fieldsOf =
  map snd . sortBy (\(a, _) (b, _) -> foldMap (compareKey a b) keys) . map (\entry -> (fieldsOf entry, entry))
  where
    compareKey a b = \case
      "author" -> compare (sfAuthors a) (sfAuthors b)
      "year" -> compare (sfYear a) (sfYear b)
      "title" -> compare (sfTitle a) (sfTitle b)
      "language" -> case languageOrder of
        Nothing -> compare (primary (sfLanguage a)) (primary (sfLanguage b))
        Just order -> compare (rank order (sfLanguage a)) (rank order (sfLanguage b))
      "citation" -> compare (sfCitation a) (sfCitation b)
      _ -> EQ
    primary = T.toLower . T.takeWhile (/= '-')
    rank order language =
      fromMaybe (fromMaybe (length order) (elemIndex "*" order)) (findIndex ((== primary language) . T.toLower) order)

-- | An explicit reading, or family and given joined by the configured separator.
authorSortKey :: Text -> Maybe Text -> Maybe BibliographyName -> Text
authorSortKey separator explicit author = latinSortKey $ case explicit of
  Just reading | not (T.null (T.strip reading)) -> reading
  _ -> maybe "" written author
  where
    written (LiteralName text) = text
    written (PersonalName family given) = T.intercalate separator (catMaybes [family, given])

{- | The caller supplies each key with its first-citation number and its
same-author-year group. Only ambiguous groups receive suffixes, in citation
order (root ADR 0488); a repeated key counts from its smallest number and does
not add names. Equal numbers fall back to key order.
-}
bibliographyYearSuffixes :: (Ord group) => [(Text, Int, group)] -> Map Text Text
bibliographyYearSuffixes entries =
  Map.fromList
    [ (key, fromMaybe "" (writeNumber lowerAlphaNotation index))
    | members <- Map.elems groups,
      Map.size members > 1,
      (key, index) <- zip (map snd (sortOn fst [(number, member) | (member, number) <- Map.toList members])) [1 :: Integer ..]
    ]
  where
    groups = Map.fromListWith (Map.unionWith min) [(group, Map.singleton key number) | (key, number, group) <- entries]

{- | The caller says whether this author appears in a bibliography. No
warning is needed outside a listing sorted by author (root ADR 0470 I7).
-}
authorNeedsSortKeyWarning :: Bool -> [Text] -> Maybe Text -> Maybe BibliographyName -> Bool
authorNeedsSortKeyWarning listed keys reading author =
  listed
    && "author" `elem` keys
    && maybe True (T.null . T.strip) reading
    && case author of
      Just (PersonalName (Just family) _) -> T.any isHanOrKana family
      _ -> False
