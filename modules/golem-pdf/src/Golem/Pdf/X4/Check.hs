-- | Shared object lookup and locations for PDF/X-4 checks.
module Golem.Pdf.X4.Check
  ( X4Problem (..),
    x4Rule,
    x4Clause,
    x4Unchecked,
    x4Object,
    x4Page,
    issue,
    unchecked,
    order,
    Location (..),
    Objects,
    Resolver,
    resolve,
    objectNumber,
    fields,
    field,
    array,
    name,
    string,
    pdfText,
    rawName,
    box,
    Box,
    inside,
    containsKey,
    nameAt,
    roleAt,
    decimal,
  )
where

import Control.Monad (guard)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (chr)
import Data.IntMap.Strict qualified as IntMap
import Data.List (sortOn)
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf.Import (unescapeName)
import Golem.Pdf.Object
import Text.Read (readMaybe)

-- | A violated rule, or a rule whose inputs we could not interpret.
data X4Problem
  = X4Problem {x4Requirement :: !Text, x4Detail :: !Text}
  | X4Finding
      { x4Requirement :: !Text,
        x4Detail :: !Text,
        findingRule :: !Text,
        findingClause :: !Text,
        findingUnchecked :: !Bool,
        findingObject :: !(Maybe Int),
        findingPage :: !(Maybe Int)
      }
  deriving stock (Eq, Ord, Show)

x4Rule, x4Clause :: X4Problem -> Text
x4Rule X4Problem {} = ""
x4Rule X4Finding {findingRule = rule} = rule
x4Clause X4Problem {} = ""
x4Clause X4Finding {findingClause = clause} = clause

x4Unchecked :: X4Problem -> Bool
x4Unchecked X4Problem {} = False
x4Unchecked X4Finding {findingUnchecked = skipped} = skipped

x4Object, x4Page :: X4Problem -> Maybe Int
x4Object X4Problem {} = Nothing
x4Object X4Finding {findingObject = object} = object
x4Page X4Problem {} = Nothing
x4Page X4Finding {findingPage = page} = page

data Location = Location {locationObject :: !(Maybe Int), locationPage :: !(Maybe Int)}
  deriving stock (Eq, Ord, Show)

issue, unchecked :: Text -> Text -> Text -> Location -> Text -> X4Problem
issue clause rule subject (Location object page) reason = X4Finding subject reason rule clause False object page
unchecked clause rule subject (Location object page) reason = X4Finding subject reason rule clause True object page

order :: [X4Problem] -> [X4Problem]
order = sortOn (\p -> (clause (x4Clause p), x4Page p, x4Object p, x4Rule p, x4Unchecked p, x4Detail p)) . Set.toList . Set.fromList
  where
    clause = map (fromMaybe (0 :: Int) . readMaybe . T.unpack) . T.splitOn "."

type Objects = IntMap.IntMap Obj

type Resolver = Obj -> Either Text Obj

resolve :: Objects -> Resolver
resolve objects = go Set.empty
  where
    go seen (ORef ref)
      | Set.member ref seen = Left "間接参照が循環しています"
      | Set.size seen >= 128 = Left "間接参照の連鎖が長すぎます"
      | otherwise = maybe (Left ("間接参照先がありません: " <> T.pack (show ref))) (go (Set.insert ref seen)) (IntMap.lookup ref objects)
    go _ value = Right value

objectNumber :: Obj -> Maybe Int
objectNumber (ORef ref) = Just ref
objectNumber _ = Nothing

fields :: Obj -> [(Text, Obj)]
fields (ODict kv) = kv
fields (OStream kv _) = kv
fields _ = []

field :: Text -> Obj -> Maybe Obj
field key = lookup key . fields

containsKey :: Text -> Obj -> Bool
containsKey key = any ((== key) . fst) . fields

array :: Obj -> Maybe [Obj]
array (OArr xs) = Just xs
array _ = Nothing

name :: Obj -> Maybe Text
name (OName n) = Just n
name _ = Nothing

nameAt :: Resolver -> Text -> Obj -> Maybe Text
nameAt get key obj = field key obj >>= either (const Nothing) name . get

roleAt :: Resolver -> Text -> Text -> Obj -> Bool
roleAt get key value obj = nameAt get key obj == Just value

string :: Obj -> Maybe ByteString
string (OStr s) = Just s
string (OHex s) = Just s
string _ = Nothing

{- | PDF Reference 3.8.1 and Appendix D. PDFDocEncoding's nonidentity
positions include gaps as well as printable characters.
-}
pdfText :: ByteString -> Maybe Text
pdfText s
  | Just unicode <- BS.stripPrefix "\xfe\xff" s = do
      guard (validUTF16 unicode)
      pure (TE.decodeUtf16BE unicode)
  | otherwise = T.pack <$> traverse decode (BS.unpack s)
  where
    validUTF16 bytes = even (BS.length bytes) && units 0
      where
        len = BS.length bytes
        units offset
          | offset == len = True
          | high >= 0xd8 && high <= 0xdb = offset + 2 < len && low >= 0xdc && low <= 0xdf && units (offset + 4)
          | high >= 0xdc && high <= 0xdf = False
          | otherwise = units (offset + 2)
          where
            high = BS.index bytes offset
            low = BS.index bytes (offset + 2)
    decode w
      | w `elem` [0x7f, 0x9f, 0xad] = Nothing
      | w >= 0x18 && w <= 0x1f = Just ("˘ˇˆ˙˝˛˚˜" !! fromIntegral (w - 0x18))
      | w >= 0x80 && w <= 0x9e = Just ("•†‡…—–ƒ⁄‹›−‰„“”‘’‚™ﬁﬂŁŒŠŸŽıłœšž" !! fromIntegral (w - 0x80))
      | w == 0xa0 = Just '€'
      | otherwise = Just (chr (fromIntegral w))

rawName :: Text -> ByteString
rawName = unescapeName . TE.encodeUtf8

type Box = (Rational, Rational, Rational, Rational)

box :: Resolver -> Obj -> Maybe Box
box get obj = case get obj of
  Right (OArr [a, b, c, d]) -> do
    [x0, y0, x1, y1] <- traverse (either (const Nothing) decimal . get) [a, b, c, d]
    pure (min x0 x1, min y0 y1, max x0 x1, max y0 y1)
  _ -> Nothing

inside :: Box -> Box -> Bool
inside (l, b, r, t) (l', b', r', t') = l' <= l && b' <= b && r <= r' && t <= t'

decimal :: Obj -> Maybe Rational
decimal (OInt i) = Just (fromInteger i)
decimal (OReal t) = do
  let (sign, digits) = maybe (1, fromMaybe t (T.stripPrefix "+" t)) (-1,) (T.stripPrefix "-" t)
      (whole, rest) = T.breakOn "." digits
      fractional = T.drop 1 rest
      allDigits = whole <> fractional
  value <- readMaybe (T.unpack allDigits) :: Maybe Integer
  pure (fromInteger (sign * value) / 10 ^ T.length fractional)
decimal _ = Nothing
