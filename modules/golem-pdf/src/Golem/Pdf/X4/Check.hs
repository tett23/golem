-- | Shared object lookup and locations for PDF/X-4 checks.
module Golem.Pdf.X4.Check
  ( X4Problem (..),
    x4Rule,
    x4Clause,
    x4Unchecked,
    x4Object,
    x4Page,
    x4Ledger,
    Reason (..),
    reasonText,
    x4Reason,
    limitMessages,
    notInRegistryList,
    subtype2PostScript,
    printerMarkOverlap,
    encodingAttribute,
    xmpValueMissing,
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

{- | Why a rule could not be decided (golem-pdf ADR 0017): it needs
running a program, a key, more resources than the fixed limits, or a
structure the checker cannot interpret but the standard does not reject;
or a reference name of the ICC registry that is not in the list of the
ledger (golem-pdf ADR 0021), or a condition whose basis is not yet
established (golem-pdf ADR 0024).
-}
data Reason = NeedsExecution | NeedsKey | OverLimit | Unreadable | NotInRegistryList | PendingEvidence
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The words of the ledger for the reasons (golem-pdf ADR 0017).
reasonText :: Reason -> Text
reasonText = \case
  NeedsExecution -> "実行が要る"
  NeedsKey -> "鍵が要る"
  OverLimit -> "リソースの上限を超えた"
  Unreadable -> "読めない"
  NotInRegistryList -> "登録簿の一覧に無い"
  PendingEvidence -> "判定の根拠が未確定"

{- | The reasons that an uninspected finding gives when a fixed limit
stopped the reading: they are 'OverLimit', every other one 'Unreadable'.
-}
limitMessages :: [Text]
limitMessages = [chainTooLong, "ページツリーの参照が深すぎます"]

{- | The detail of an uninspected finding whose printing condition is not in
the list of the ICC registry of the ledger: its reason is 'NotInRegistryList'.
-}
notInRegistryList :: Text
notInRegistryList = "印刷条件の参照名が、台帳の ICC の登録簿の一覧にありません"

chainTooLong :: Text
chainTooLong = "間接参照の連鎖が長すぎます"

-- | Why a finding is uninspected: Nothing for a violation (golem-pdf ADR 0017 I11).
x4Reason :: X4Problem -> Maybe Reason
x4Reason p
  | not (x4Unchecked p) = Nothing
  | x4Detail p `elem` limitMessages = Just OverLimit
  | x4Detail p == notInRegistryList = Just NotInRegistryList
  | x4Rule p `elem` ["xmp-doctype", "pending-evidence"] = Just PendingEvidence
  | otherwise = Just Unreadable

{- | The row of the rule ledger (docs/golem-pdf/x4-ledger/) a finding is
about (golem-pdf ADR 0017): the rule name with, where one rule name covers
rows of different causes, the subject or the detail of the finding.
-}
x4Ledger :: X4Problem -> Text
x4Ledger p = case x4Rule p of
  "pdf-structure" -> "X4-READ-01"
  "output-intents" -> "X4-INTENT-01"
  "output-condition-identifier" -> "X4-INTENT-02"
  "output-condition-registry"
    | x4Unchecked p -> "X4-IDX-6.4.2.1-11"
    | otherwise -> "X4-INTENT-05"
  "output-condition-info" -> "X4-INTENT-14"
  "output-profile-reference" -> "X4-INTENT-07"
  "output-profile-missing" -> "X4-INTENT-06"
  "output-profile-icc" -> "X4-ICC-01"
  "print-icc-profile" -> "X4-ICC-01"
  "same-cmyk-profile" -> "X4-COLOUR-09"
  "icc-overprint-mode" -> "X4-COLOUR-07"
  "device-colour-space" -> "X4-COLOUR-06"
  "print-colour-space" -> "X4-COLOUR-06"
  "devicen-attributes" -> "X4-SPOT-01"
  "colorant-name-encoding" -> "PDF16-NAME-01"
  "font-name-encoding" -> "PDF16-NAME-01"
  "font-not-embedded" -> "X4-IDX-6.5.1-1"
  "font-embedding-input" -> "X4-IDX-6.5.1-1"
  "print-font" -> "X4-IDX-6.5.1-1"
  "glyph-notdef" -> "X4-IDX-6.5.2-1"
  "glyph-resolution" -> "X4-IDX-6.5.2-1"
  "group-colour-space" -> "X4-IDX-6.20-3"
  "blend-mode" -> "X4-IDX-6.20-4"
  "content-stream" -> "X4-OPERATOR-01"
  "undefined-operator" -> "X4-OPERATOR-01"
  "extended-graphics-state"
    | "HTP" `T.isPrefixOf` x4Detail p -> "PDF16-EXT-10"
    | otherwise -> "PDF16-EXT-09"
  "graphics-transfer" -> "PDF16-EXT-11"
  "halftone-type" -> "X4-HALFTONE-01"
  "halftone-name" -> "X4-HALFTONE-02"
  "rendering-intent" -> "X4-RENDER-01"
  "access-control" -> "PDF16-PERMS-01"
  "encryption" -> "X4-ENCRYPT-01"
  "action" -> "X4-ACTION-01"
  "javascript" -> "X4-ACTION-02"
  "alternate-presentation" -> "X4-PRESENT-01"
  "page-presentation" -> "X4-PRESENT-02"
  "xfa" -> "X4-XFA-01"
  "external-file-specification" -> "X4-FILES-03"
  "external-stream" -> "X4-FILES-04"
  "opi" -> "X4-FILES-01"
  "reference-xobject" -> "X4-FILES-02"
  "postscript-xobject"
    | x4Detail p == subtype2PostScript -> "X4-POSTSCRIPT-02"
    | otherwise -> "X4-POSTSCRIPT-01"
  "stream-filter" -> "X4-FILTER-01"
  "page-tree" -> "X4-PAGE-01"
  "page-media-box" -> "X4-PAGE-01"
  "page-trim-art-box" -> "X4-PAGE-02"
  "page-box-value" -> "X4-PAGE-05"
  "page-box-containment"
    | " が BleedBox " `T.isInfixOf` x4Detail p -> "X4-PAGE-03"
    | " が CropBox " `T.isInfixOf` x4Detail p -> "X4-PAGE-04"
    | otherwise -> "X4-PAGE-05"
  "annotation-rect"
    | x4Detail p == printerMarkOverlap -> "X4-ANNO-02"
    | otherwise -> "X4-ANNO-01"
  "xmp-metadata" -> "X4-XMP-01"
  "xmp-filter" -> "X4-XMP-02"
  "xmp-xml" -> "X4-XMP-06"
  "xmp-doctype" -> "XMP-013"
  "pending-evidence" -> x4Requirement p
  "xmp-rdf" -> "X4-XMP-06"
  "xmp-prefix" -> "X4-XMP-03"
  "xmp-packet-header"
    | x4Detail p == encodingAttribute -> "X4-XMP-05"
    | otherwise -> "X4-XMP-04"
  "xmp-trapped" -> "X4-TRAPPED-01"
  "xmp-version" -> "X4-DECL-01"
  "xmp-pdfxid-property" -> "X4-DECL-02"
  "xmp-required" -> xmpRequired
  "xmp-date" -> xmpRequired
  "info-xmp-match"
    | x4Unchecked p || x4Detail p == xmpValueMissing -> "XMP-100"
    | otherwise -> maybe "XMP-100" (\n -> "XMP-" <> T.pack (show (100 + n :: Int))) (lookup (x4Requirement p) (zip infoKeys [1 ..]))
  "info-conformance" -> "X4-DECL-03"
  "trailer-id" -> "X4-XMP-14"
  _ -> ""
  where
    xmpRequired = case x4Requirement p of
      "DocumentID" -> "X4-XMP-07"
      "VersionID" -> "X4-XMP-08"
      "RenditionClass" -> "X4-XMP-09"
      "CreateDate" -> "X4-XMP-10"
      "ModifyDate" -> "X4-XMP-11"
      "MetadataDate" -> "X4-XMP-12"
      _ -> "X4-XMP-13"
    infoKeys = ["Title", "Author", "Subject", "Keywords", "Creator", "Producer", "CreationDate", "ModDate", "Trapped", "GTS_PDFXVersion"] :: [Text]

-- | The details whose rule name covers rows of different causes (golem-pdf ADR 0017).
subtype2PostScript, printerMarkOverlap, encodingAttribute, xmpValueMissing :: Text
subtype2PostScript = "フォームに Subtype2 の PS は指定できません"
printerMarkOverlap = "印刷用マークが仕上がりの領域に重なっています"
encodingAttribute = "パケットヘッダーに encoding 属性が使われています"
xmpValueMissing = "文書情報辞書の項目に対応する XMP の値がありません"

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
      | Set.size seen >= 128 = Left chainTooLong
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
