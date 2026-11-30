{- | Reading CSL-JSON into the entries of the bibliography (docs/adr ADR
0089): which fields are read and how is golem-doc ADR 0004 and 0005.
Finding and reading the files, and the diagnostics, stay in golem-driver.
-}
module Golem.Bibliography.Csl
  ( CslJsonError (..),
    decodeCslJson,
    CslRecord,
    CslPerson (..),
    decodeCslRecords,
    recordEntry,
    recordValue,
    recordText,
    recordUnscaledIntegerText,
    recordNumberText,
    recordNames,
    recordDate,
    cslEntry,
    cslYear,
  )
where

import Data.Aeson qualified as J
import Data.Aeson.Key qualified as JK
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.List (sortOn)
import Data.Maybe (mapMaybe, maybeToList)
import Data.Scientific (FPFormat (..), Scientific, base10Exponent, coefficient, formatScientific, normalize, toBoundedInteger)
import Data.Text qualified as T
import Data.Vector qualified as V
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
has the same entry eligibility rules as 'cslEntry'.
-}
data CslRecord = CslRecord !CslEntry !J.Object
  deriving stock (Eq, Show)

-- | A personal or literal name with its explicit bibliography sort key.
data CslPerson = CslPerson !CslName !(Maybe T.Text)
  deriving stock (Eq, Show)

-- | The existing view used by the default bibliography formatter.
recordEntry :: CslRecord -> CslEntry
recordEntry (CslRecord entry _) = entry

{- | Reads the whole CSL array, retaining each eligible item's fields.
Unwritable characters anywhere in the file reject it, just as in
'decodeCslJson', including fields no selected style uses.
-}
decodeCslRecords :: BL.ByteString -> Either CslJsonError [CslRecord]
decodeCslRecords source = case J.eitherDecode source of
  Left err -> Left (CslNotJson err)
  Right v@(J.Array xs) -> case unwritables v of
    (c, path) : rest -> Left (CslUnwritable c path (length rest))
    [] -> Right (mapMaybe record (V.toList xs))
  Right _ -> Left CslNotArray
  where
    record v@(J.Object object) = (`CslRecord` object) <$> cslEntry v
    record _ = Nothing

-- | The original value, including fields outside the legacy entry view.
recordValue :: T.Text -> CslRecord -> Maybe J.Value
recordValue key (CslRecord _ object) = KM.lookup (JK.fromText key) object

-- | A nonblank string or a bounded integer as text, by its CSL field name.
recordText :: T.Text -> CslRecord -> Maybe T.Text
recordText key (CslRecord _ object) = strOrInt key object

{- | A JSON number whose Scientific exponent is zero, without narrowing its
already parsed coefficient. This neither expands a power of ten nor changes
'recordText', the legacy entry view or the guarded CSL year projection.
The original JSON token is not retained.
-}
recordUnscaledIntegerText :: T.Text -> CslRecord -> Maybe T.Text
recordUnscaledIntegerText key record = case recordValue key record of
  Just (J.Number n) | base10Exponent n == 0 -> Just (T.pack (show (coefficient n)))
  _ -> Nothing

{- | Any JSON number as decimal text (root ADR 0480 I6): an integral value
as its integer, another as its fixed-point decimal. A value that would need
more than 1024 digits stays in exponent form ("1.0e1000000000"), which is
not an integer, so an explicit ordinal keeps it as written instead of
expanding a power of ten.
-}
recordNumberText :: T.Text -> CslRecord -> Maybe T.Text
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
recordNames :: T.Text -> CslRecord -> [CslPerson]
recordNames key (CslRecord _ object) = case KM.lookup (JK.fromText key) object of
  Just (J.Array names) -> mapMaybe person (V.toList names)
  _ -> []
  where
    person value@(J.Object fields) = (\n -> CslPerson n (str "golem-sort-key" fields)) <$> name value
    person _ = Nothing

-- | A date with the same date-parts and literal rules as the default entry.
recordDate :: T.Text -> CslRecord -> Maybe CslDate
recordDate key (CslRecord _ object) = KM.lookup (JK.fromText key) object >>= date

{- | The entries of a CSL-JSON array, in order; the items that are not
entries are left out. The whole file is refused when a string or a key
anywhere in it, read by Golem or not, has a character that cannot be
written to the output (docs/adr/0159, docs/adr ADR 0042).
-}
decodeCslJson :: BL.ByteString -> Either CslJsonError [CslEntry]
decodeCslJson = fmap (map recordEntry) . decodeCslRecords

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
    -- ~ is ~0 and / is ~1 (RFC 6901, 3)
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
