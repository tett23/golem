{- | The declaration data of root ADR 0470. Optional members distinguish
an omitted key from an explicit empty value, including language overrides.
Dimensions are supplied by the project package; the format layer does
not depend on that package.
-}
module Golem.Bibliography.Style
  ( Bibliography (..),
    BibliographyStyle (..),
    BibliographyType (..),
    BibliographyTypeCitations (..),
    BibliographyNames (..),
    defaultBibliography,
    emptyBibliographyNames,
    emptyBibliographyTypeCitations,
    builtinBibliographyNames,
    bibliographyFields,
    bibliographyLocatorNames,
    bibliographyTypeFor,
    bibliographyTypeNameFor,
    bibliographyForLanguage,
    bibliographyForLanguages,
    overlayBibliographyStyle,
    overlayBibliographyNames,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Data.Char (isAsciiUpper, toLower)
import Data.List (sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Syntax.SameKey (SameKey)

-- | The selected name and the writer's declarations.
data Bibliography d = Bibliography
  { bibSelected :: !Text,
    bibStyles :: !(Map Text (BibliographyStyle d))
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | One declaration, or the partial declaration of a language override.
data BibliographyStyle d = BibliographyStyle
  { bsCitationMode :: !(Maybe Text),
    bsCitation :: !(Maybe [Text]),
    bsCitationYear :: !(Maybe [Text]),
    bsCitationDelimiter :: !(Maybe Text),
    bsCitationPrefix :: !(Maybe Text),
    bsCitationSuffix :: !(Maybe Text),
    bsCitationSort :: !(Maybe Text),
    bsSubsequent :: !(Maybe [Text]),
    bsNoteChannel :: !(Maybe Text),
    bsSort :: !(Maybe [Text]),
    bsLanguageOrder :: !(Maybe [Text]),
    bsLabel :: !(Maybe Text),
    bsHangingIndent :: !(Maybe d),
    bsYearSuffix :: !(Maybe Bool),
    bsPageRange :: !(Maybe Text),
    bsRangeDelimiter :: !(Maybe Text),
    bsMonths :: !(Maybe [Text]),
    bsLocatorLabels :: !(Map Text (Text, Text)),
    bsLocatorPositions :: !(Map Text Text),
    bsLocatorDelimiters :: !(Map Text Text),
    bsTypes :: !(Map Text BibliographyType),
    bsTypeCitations :: !(Map Text BibliographyTypeCitations),
    bsNames :: !(Map Text BibliographyNames),
    bsLanguages :: !(Map Text (BibliographyStyle d))
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The conditional pieces and per-field character styles of one entry type.
data BibliographyType = BibliographyType
  { btPieces :: !(Maybe [Text]),
    btCharStyles :: !(Map Text Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Citation templates of a type; the legacy entry constructor stays unchanged.
data BibliographyTypeCitations = BibliographyTypeCitations
  { btcCitation :: !(Maybe [Text]),
    btcCitationYear :: !(Maybe [Text]),
    btcSubsequent :: !(Maybe [Text])
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

emptyBibliographyTypeCitations :: BibliographyTypeCitations
emptyBibliographyTypeCitations = BibliographyTypeCitations Nothing Nothing Nothing

-- | The full, editor or short-name keys, with absence retained.
data BibliographyNames = BibliographyNames
  { bnOrder :: !(Maybe Text),
    bnPartDelimiter :: !(Maybe Text),
    bnInitials :: !(Maybe Bool),
    bnInitialFormat :: !(Maybe Text),
    bnInitialDelimiter :: !(Maybe Text),
    bnDelimiter :: !(Maybe Text),
    bnLastDelimiter :: !(Maybe Text),
    bnMax :: !(Maybe Int),
    bnUseFirst :: !(Maybe Int),
    bnUseLast :: !(Maybe Int),
    bnPairDelimiter :: !(Maybe Text),
    bnEtAl :: !(Maybe Text),
    bnLabel :: !(Maybe (Text, Text))
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

defaultBibliography :: Bibliography d
defaultBibliography = Bibliography "golem" Map.empty

emptyBibliographyNames :: BibliographyNames
emptyBibliographyNames = BibliographyNames Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing

builtinBibliographyNames :: [Text]
builtinBibliographyNames = ["golem", "ieee", "vancouver", "sist02", "unified-linguistics", "chicago-notes-bibliography", "chicago-author-date", "apa"]

{- | CSL variables (CSL-JSON input schema), plus the derived slots of
root ADR 0470. This table validates slot names; it does not discard data
from the input record. Case is significant, including DOI, URL and ISBN.
-}
bibliographyFields :: [Text]
bibliographyFields =
  [ "language",
    "abstract",
    "annote",
    "archive",
    "archive_collection",
    "archive_location",
    "archive-place",
    "authority",
    "call-number",
    "citation-label",
    "collection-title",
    "container-title",
    "container-title-short",
    "dimensions",
    "division",
    "DOI",
    "event",
    "event-title",
    "event-place",
    "genre",
    "ISBN",
    "ISSN",
    "jurisdiction",
    "keyword",
    "medium",
    "note",
    "original-publisher",
    "original-publisher-place",
    "original-title",
    "part-title",
    "PMCID",
    "PMID",
    "publisher",
    "publisher-place",
    "references",
    "reviewed-genre",
    "reviewed-title",
    "scale",
    "source",
    "status",
    "title",
    "title-short",
    "URL",
    "version",
    "volume-title",
    "volume-title-short",
    "year-suffix",
    "chapter-number",
    "citation-number",
    "collection-number",
    "edition",
    "first-reference-note-number",
    "issue",
    "locator",
    "number",
    "number-of-pages",
    "number-of-volumes",
    "page",
    "page-first",
    "part",
    "printing",
    "section",
    "supplement",
    "volume",
    "author",
    "chair",
    "collection-editor",
    "compiler",
    "composer",
    "container-author",
    "contributor",
    "curator",
    "director",
    "editor",
    "editorial-director",
    "executive-producer",
    "guest",
    "host",
    "interviewer",
    "illustrator",
    "narrator",
    "organizer",
    "original-author",
    "performer",
    "producer",
    "recipient",
    "reviewed-author",
    "script-writer",
    "series-creator",
    "translator",
    "accessed",
    "available-date",
    "event-date",
    "issued",
    "original-date",
    "submitted",
    "editor-label",
    "year",
    "month",
    "day",
    "first-note"
  ]

{- | The locator keys already used by the citation IR: the names of
golem-doc's LocatorLabel in its order, kept here so that this package
does not depend on golem-doc. A test of golem-assemble checks that the
two lists are equal (root ADR 0498 I3).
-}
bibliographyLocatorNames :: [Text]
bibliographyLocatorNames =
  [ "appendix",
    "article-locator",
    "book",
    "canon",
    "chapter",
    "column",
    "elocation",
    "equation",
    "figure",
    "folio",
    "issue",
    "line",
    "note",
    "opus",
    "page",
    "paragraph",
    "part",
    "rule",
    "section",
    "sub-verbo",
    "supplement",
    "table",
    "timestamp",
    "title",
    "verse",
    "volume"
  ]

-- | Apply a partial declaration over a base without supplying defaults.
overlayBibliographyStyle :: BibliographyStyle d -> BibliographyStyle d -> BibliographyStyle d
overlayBibliographyStyle base override =
  BibliographyStyle
    { bsCitationMode = bsCitationMode override <|> bsCitationMode base,
      bsCitation = bsCitation override <|> bsCitation base,
      bsCitationYear = bsCitationYear override <|> bsCitationYear base,
      bsCitationDelimiter = bsCitationDelimiter override <|> bsCitationDelimiter base,
      bsCitationPrefix = bsCitationPrefix override <|> bsCitationPrefix base,
      bsCitationSuffix = bsCitationSuffix override <|> bsCitationSuffix base,
      bsCitationSort = bsCitationSort override <|> bsCitationSort base,
      bsSubsequent = bsSubsequent override <|> bsSubsequent base,
      bsNoteChannel = bsNoteChannel override <|> bsNoteChannel base,
      bsSort = bsSort override <|> bsSort base,
      bsLanguageOrder = bsLanguageOrder override <|> bsLanguageOrder base,
      bsLabel = bsLabel override <|> bsLabel base,
      bsHangingIndent = bsHangingIndent override <|> bsHangingIndent base,
      bsYearSuffix = bsYearSuffix override <|> bsYearSuffix base,
      bsPageRange = bsPageRange override <|> bsPageRange base,
      bsRangeDelimiter = bsRangeDelimiter override <|> bsRangeDelimiter base,
      bsMonths = bsMonths override <|> bsMonths base,
      bsLocatorLabels = Map.union (bsLocatorLabels override) (bsLocatorLabels base),
      bsLocatorPositions = Map.union (bsLocatorPositions override) (bsLocatorPositions base),
      bsLocatorDelimiters = Map.union (bsLocatorDelimiters override) (bsLocatorDelimiters base),
      bsTypes = Map.unionWith overlayType (bsTypes base) (bsTypes override),
      bsTypeCitations = Map.unionWith overlayCitations (bsTypeCitations base) (bsTypeCitations override),
      bsNames = Map.unionWith overlayBibliographyNames (bsNames base) (bsNames override),
      bsLanguages = Map.unionWith overlayBibliographyStyle (bsLanguages base) (bsLanguages override)
    }
  where
    overlayCitations first second = BibliographyTypeCitations (btcCitation second <|> btcCitation first) (btcCitationYear second <|> btcCitationYear first) (btcSubsequent second <|> btcSubsequent first)
    overlayType first second = BibliographyType (btPieces second <|> btPieces first) (Map.union (btCharStyles second) (btCharStyles first))

-- | Keep inherited name options unless that option was explicitly written.
overlayBibliographyNames :: BibliographyNames -> BibliographyNames -> BibliographyNames
overlayBibliographyNames base override =
  BibliographyNames
    { bnOrder = bnOrder override <|> bnOrder base,
      bnPartDelimiter = bnPartDelimiter override <|> bnPartDelimiter base,
      bnInitials = bnInitials override <|> bnInitials base,
      bnInitialFormat = bnInitialFormat override <|> bnInitialFormat base,
      bnInitialDelimiter = bnInitialDelimiter override <|> bnInitialDelimiter base,
      bnDelimiter = bnDelimiter override <|> bnDelimiter base,
      bnLastDelimiter = bnLastDelimiter override <|> bnLastDelimiter base,
      bnMax = bnMax override <|> bnMax base,
      bnUseFirst = bnUseFirst override <|> bnUseFirst base,
      bnUseLast = bnUseLast override <|> bnUseLast base,
      bnPairDelimiter = bnPairDelimiter override <|> bnPairDelimiter base,
      bnEtAl = bnEtAl override <|> bnEtAl base,
      bnLabel = bnLabel override <|> bnLabel base
    }

{- | Use the declared entry type, or types.default only when that type is absent.
No pieces or styles are inferred when neither declaration exists (root ADR 0470).
-}
bibliographyTypeFor :: Text -> BibliographyStyle d -> Maybe BibliographyType
bibliographyTypeFor entryType declaration = do
  name <- bibliographyTypeNameFor entryType declaration
  Map.lookup name (bsTypes declaration)

-- | One table selection shared by list entries and type-specific citations.
bibliographyTypeNameFor :: Text -> BibliographyStyle d -> Maybe Text
bibliographyTypeNameFor entryType declaration
  | Map.member entryType (bsTypes declaration) = Just entryType
  | Map.member "default" (bsTypes declaration) = Just "default"
  | otherwise = Nothing

-- | Select partial language overlays; collisions retain their written keys.
bibliographyForLanguage :: Text -> BibliographyStyle d -> Either [Text] (BibliographyStyle d)
bibliographyForLanguage language base
  | not (null duplicates) = Left duplicates
  | otherwise = Right (foldl' overlayBibliographyStyle base selected)
  where
    written = Map.toList (bsLanguages base)
    groups = Map.fromListWith (<>) [(asciiLower key, [key]) | (key, _) <- written]
    duplicates = sort (concat [keys | keys <- Map.elems groups, length keys > 1])
    normalized = Map.fromList [(asciiLower key, value) | (key, value) <- written]
    parts = T.splitOn "-" (asciiLower language)
    prefixes = [T.intercalate "-" (take n parts) | n <- [1 .. length parts]]
    selected = mapMaybe (`Map.lookup` normalized) prefixes
    asciiLower = T.map (\c -> if isAsciiUpper c then toLower c else c)

-- | Resolve book-wide controls independently from record-local formatting.
bibliographyForLanguages :: Text -> Text -> BibliographyStyle d -> Either [Text] (BibliographyStyle d)
bibliographyForLanguages bookLanguage recordLanguage base = do
  book <- bibliographyForLanguage bookLanguage base
  record <- bibliographyForLanguage recordLanguage base
  pure
    record
      { bsCitationMode = bsCitationMode book,
        bsCitationDelimiter = bsCitationDelimiter book,
        bsCitationPrefix = bsCitationPrefix book,
        bsCitationSuffix = bsCitationSuffix book,
        bsCitationSort = bsCitationSort book,
        bsNoteChannel = bsNoteChannel book,
        bsSort = bsSort book,
        bsLanguageOrder = bsLanguageOrder book,
        bsYearSuffix = bsYearSuffix book,
        bsHangingIndent = bsHangingIndent book
      }
