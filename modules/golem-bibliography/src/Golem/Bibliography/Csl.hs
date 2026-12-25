{- | Reading CSL-JSON into the entries of the bibliography (docs/adr ADR
0089): which fields are read and how is golem-doc ADR 0004 and 0005.
Finding and reading the files, and the diagnostics, stay in golem-driver.
-}
module Golem.Bibliography.Csl
  ( CslJsonError (..),
    CslRecord,
    CslPerson (..),
    decodeCslRecords,
    decodeCslItems,
    isSupplement,
    WrittenMarkup (..),
    MarkupProblem (..),
    writtenMarkup,
    recordMarkup,
    recordMarkups,
    setRecordMarkup,
    recordEntry,
    recordValue,
    recordText,
    recordNumberText,
    recordNames,
    recordDate,
    cslEntry,
    cslYear,
  )
where

import Control.DeepSeq (NFData)
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as JK
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe, maybeToList)
import Data.Scientific (FPFormat (..), Scientific, base10Exponent, coefficient, formatScientific, normalize, toBoundedInteger)
import Data.Text qualified as T
import Data.Vector qualified as V
import GHC.Generics (Generic)
import Golem.Bibliography (CslDate (..), CslEntry (..), CslName (..))
import Golem.Syntax.Chars (firstUnwritable)

{- | Why a file of CSL-JSON is not read: not JSON (the message of aeson),
not an array, or a string or a key with a character that cannot be written
to the output (docs/adr/0159): the first such character, the JSON Pointer
of the first such string, and how many more strings have one.
-}
data CslJsonError
  = CslNotJson String
  | CslNotArray
  | CslUnwritable Char T.Text Int
  deriving stock (Eq, Show)

{- | A CSL item with its original fields for a declared bibliography
style (root ADR 0470). The constructor is private so that every record
has the same entry eligibility rules as 'cslEntry'. Its markup, by the name
of its field, is of inlines @a@ of the caller (root ADR 0790); a decoded
record has none until the caller reads what is written.
-}
data CslRecord a = CslRecord !CslEntry !J.Object !(Map T.Text [a])
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A personal or literal name with its explicit bibliography sort key.
data CslPerson = CslPerson !CslName !(Maybe T.Text)
  deriving stock (Eq, Show)

-- | The existing view used by the default bibliography formatter.
recordEntry :: CslRecord a -> CslEntry
recordEntry (CslRecord entry _ _) = entry

{- | Reads the whole CSL array, retaining each eligible item's fields.
Unwritable characters anywhere in the file reject it, including fields no
selected style uses.
-}
decodeCslRecords :: BL.ByteString -> Either CslJsonError [CslRecord a]
decodeCslRecords = fmap (map snd) . decodeCslItems

-- | 'decodeCslRecords' with the index of each item in the array.
decodeCslItems :: BL.ByteString -> Either CslJsonError [(Int, CslRecord a)]
decodeCslItems source = case J.eitherDecode source of
  Left err -> Left (CslNotJson err)
  Right v@(J.Array xs) -> case unwritables v of
    (c, path) : rest -> Left (CslUnwritable c path (length rest))
    [] -> Right (mapMaybe (traverse record) (zip [0 ..] (V.toList xs)))
  Right _ -> Left CslNotArray
  where
    record v@(J.Object object) = (\entry -> CslRecord entry object Map.empty) <$> cslEntry v
    record _ = Nothing

{- | Whether an item has only markup (root ADR 0790): @id@ and @custom@ alone,
with @custom.golem@.
-}
isSupplement :: CslRecord a -> Bool
isSupplement record@(CslRecord _ object _) = all (`elem` ["id", "custom"]) (KM.keys object) && isJust (markupObject record)

markupObject :: CslRecord a -> Maybe J.Value
markupObject record = case recordValue "custom" record of
  Just (J.Object custom) -> KM.lookup "golem" custom
  _ -> Nothing

-- | The markup of one field in @custom.golem@: its JSON Pointer in the item, its field and the text of the field.
data WrittenMarkup = WrittenMarkup {wmPointer :: !T.Text, wmField :: !T.Text, wmSource :: !T.Text, wmStandard :: !T.Text}
  deriving stock (Eq, Show)

-- | Why a value in @custom.golem@ is no markup of a field.
data MarkupProblem = MarkupNoField | MarkupNotText | MarkupNoStandard
  deriving stock (Eq, Show)

{- | What an item writes in @custom.golem@ for the fields of an item, in the
order of the names (root ADR 0790): each markup, or the pointer of a value
that is none. The two items are one but for a supplement.
-}
writtenMarkup :: CslRecord a -> CslRecord b -> [Either (T.Text, MarkupProblem) WrittenMarkup]
writtenMarkup standard item = case markupObject item of
  Nothing -> []
  Just (J.Object fields) -> [field (JK.toText key) value | (key, value) <- sortOn (JK.toText . fst) (KM.toList fields)]
  Just _ -> [Left (place, MarkupNotText)]
  where
    place = "/custom/golem"
    field key value = case value of
      _ | key `notElem` markupFields -> Left (pointer, MarkupNoField)
      J.String source -> case recordText key standard of
        Just text -> Right (WrittenMarkup pointer key source text)
        Nothing -> Left (pointer, MarkupNoStandard)
      _ -> Left (pointer, MarkupNotText)
      where
        pointer = place <> "/" <> pointerToken key

-- | The fields of words, which can have markup (root ADR 0790).
markupFields :: [T.Text]
markupFields =
  ["title", "title-short", "original-title", "part-title", "reviewed-title", "volume-title", "volume-title-short", "event-title"]
    <> ["container-title", "container-title-short", "collection-title"]
    <> ["publisher", "publisher-place", "original-publisher", "original-publisher-place", "archive", "archive-place"]
    <> ["genre", "medium", "note"]

-- | The inlines of a field with markup.
recordMarkup :: CslRecord a -> T.Text -> Maybe [a]
recordMarkup (CslRecord _ _ markup) key = Map.lookup key markup

-- | The inlines of every field with markup, in the order of the names.
recordMarkups :: CslRecord a -> [[a]]
recordMarkups (CslRecord _ _ markup) = Map.elems markup

-- | A record with the markup of a field, or without any for it.
setRecordMarkup :: T.Text -> Maybe [a] -> CslRecord a -> CslRecord a
setRecordMarkup key inlines (CslRecord entry object markup) = CslRecord entry object (Map.alter (const inlines) key markup)

-- | The original value, including fields outside the legacy entry view.
recordValue :: T.Text -> CslRecord a -> Maybe J.Value
recordValue key (CslRecord _ object _) = KM.lookup (JK.fromText key) object

-- | A nonblank string or a bounded integer as text, by its CSL field name.
recordText :: T.Text -> CslRecord a -> Maybe T.Text
recordText key (CslRecord _ object _) = strOrInt key object

{- | Any JSON number as decimal text (root ADR 0480 I6): an integral value
as its integer, another as its fixed-point decimal. A value that would need
more than 1024 digits stays in exponent form ("1.0e1000000000"), which is
not an integer, so an explicit ordinal keeps it as written instead of
expanding a power of ten.
-}
recordNumberText :: T.Text -> CslRecord a -> Maybe T.Text
recordNumberText key record = case recordValue key record of
  Just (J.Number n) -> Just (T.pack (numberText (normalize n)))
  _ -> Nothing
  where
    numberText n
      | width n > 1024 = formatScientific Exponent Nothing n
      | base10Exponent n >= 0 = show (coefficient n * 10 ^ base10Exponent n)
      | otherwise = formatScientific Fixed Nothing n
    width n = length (show (abs (coefficient n))) + abs (base10Exponent n)

-- | Eligible names in order, each retaining its own explicit sort key.
recordNames :: T.Text -> CslRecord a -> [CslPerson]
recordNames key (CslRecord _ object _) = case KM.lookup (JK.fromText key) object of
  Just (J.Array names) -> mapMaybe person (V.toList names)
  _ -> []
  where
    person value@(J.Object fields) = (\n -> CslPerson n (str "golem-sort-key" fields)) <$> name value
    person _ = Nothing

-- | A date with the same date-parts and literal rules as the default entry.
recordDate :: T.Text -> CslRecord a -> Maybe CslDate
recordDate key (CslRecord _ object _) = KM.lookup (JK.fromText key) object >>= date

{- | The strings and keys of a JSON value with a character that cannot be
written, each with its first such character and its JSON Pointer (RFC
6901), in order: arrays by index, objects by the code points of the keys,
a key before its value; not in the order of aeson's KeyMap.
-}
unwritables :: J.Value -> [(Char, T.Text)]
unwritables = go ""
  where
    go path = \case
      J.String t -> [(c, path) | c <- maybeToList (firstUnwritable t)]
      J.Array xs -> concat [go (path <> "/" <> T.pack (show i)) x | (i, x) <- zip [0 :: Int ..] (V.toList xs)]
      J.Object o ->
        concat
          [ [(c, here) | c <- maybeToList (firstUnwritable k)] <> go here x
          | (k, x) <- sortOn fst [(JK.toText k', x') | (k', x') <- KM.toList o],
            let here = path <> "/" <> pointerToken k
          ]
      _ -> []

-- | A key in a JSON Pointer: ~ is ~0 and / is ~1 (RFC 6901, 3).
pointerToken :: T.Text -> T.Text
pointerToken = T.replace "/" "~1" . T.replace "~" "~0"

{- | The fields of a CSL-JSON item that the bibliography shows; Nothing
without a string id (golem-doc ADR 0004, 0005). An empty string, or one
of spaces only, is a field that is not there.
-}
cslEntry :: J.Value -> Maybe CslEntry
cslEntry = \case
  J.Object o -> do
    J.String k <- KM.lookup "id" o
    pure
      CslEntry
        { ceId = k,
          ceType = str "type" o,
          ceLanguage = str "language" o,
          ceAuthors = case KM.lookup "author" o of
            Just (J.Array as) -> mapMaybe name (V.toList as)
            _ -> [],
          ceTitle = str "title" o,
          ceContainerTitle = str "container-title" o,
          ceVolume = strOrInt "volume" o,
          ceIssue = strOrInt "issue" o,
          cePage = strOrInt "page" o,
          cePublisher = str "publisher" o,
          ceIssued = KM.lookup "issued" o >>= date,
          ceUrl = str "URL" o,
          ceAccessed = KM.lookup "accessed" o >>= date
        }
  _ -> Nothing

present :: T.Text -> Maybe T.Text
present s = if T.null (T.strip s) then Nothing else Just s

str :: T.Text -> J.Object -> Maybe T.Text
str k o = case KM.lookup (JK.fromText k) o of
  Just (J.String s) -> present s
  _ -> Nothing

-- a string, or an integer as its decimal digits; a number that is not an integer is not read
strOrInt :: T.Text -> J.Object -> Maybe T.Text
strOrInt k o = case KM.lookup (JK.fromText k) o of
  Just (J.String s) -> present s
  Just (J.Number n) -> T.pack . show <$> (toBoundedInteger n :: Maybe Int)
  _ -> Nothing

-- literal first; a name with neither family nor given is left out
name :: J.Value -> Maybe CslName
name = \case
  J.Object a -> case (str "literal" a, str "family" a, str "given" a) of
    (Just l, _, _) -> Just (LiteralName l)
    (_, Nothing, Nothing) -> Nothing
    (_, f, g) -> Just (PersonalName f g)
  _ -> Nothing

-- the year, month and day of the first date-parts, or else the literal
date :: J.Value -> Maybe CslDate
date = \case
  J.Object i -> case KM.lookup "date-parts" i of
    Just (J.Array ps)
      | (J.Array y : _) <- V.toList ps,
        (yv : rest) <- V.toList y,
        Just yr <- dateYear yv ->
          let mo = case rest of
                (m : _) -> datePart m
                [] -> Nothing
              dy = case rest of
                (_ : d : _) | Just _ <- mo -> datePart d
                _ -> Nothing
           in Just (DateParts yr mo dy)
    _ -> DateLiteral <$> str "literal" i
  _ -> Nothing

-- a number, or a string of ASCII digits
dateYear :: J.Value -> Maybe Integer
dateYear = \case
  J.Number n -> cslYear n
  J.String s | Just t <- digits s, T.length t <= 15 -> Just (read (T.unpack t))
  _ -> Nothing

datePart :: J.Value -> Maybe Int
datePart = \case
  J.Number n -> toBoundedInteger n
  J.String s | Just t <- digits s, T.length t <= 9 -> Just (read (T.unpack t))
  _ -> Nothing

digits :: T.Text -> Maybe T.Text
digits s = if not (T.null s) && T.all isDigit s then Just s else Nothing

{- | The year of a CSL-JSON number (docs/adr ADR 0035): Nothing from 10^15
up, 0 below 0.1, and otherwise the number rounded. It is judged from the
coefficient and the exponent, so that 1e1000000000 does not become an
integer of a billion digits.
-}
cslYear :: Scientific -> Maybe Integer
cslYear n
  | c == 0 = Just 0
  | magnitude > 15 = Nothing
  | magnitude < 0 = Just 0
  | otherwise = Just (round n)
  where
    c = coefficient n
    magnitude = length (show (abs c)) + base10Exponent n
