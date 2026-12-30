{- | How a book is bound (root ADR 0842): [production] of manifest.toml, and
the instructions written next to the PDF for print, production.json for
programs and production.txt for people.
-}
module Golem.Project.Production
  ( Method (..),
    methodWords,
    Production (..),
    Binding (..),
    Instructions (..),
    instructionsOf,
    instructionsJson,
    instructionsText,
    readInstructions,
    trimMm,
  )
where

import Control.DeepSeq (NFData)
import Data.Aeson (Object, Value (..), eitherDecodeStrict', toEncoding, withArray, withObject, withText, (.:), (.=))
import Data.Aeson.Encoding qualified as Json
import Data.Aeson.Key (Key)
import Data.Aeson.Types (Parser, parseEither, (<?>))
import Data.Aeson.Types qualified as Aeson
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.Foldable (toList)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Length (Sp, Unit (..), fromSp)
import Golem.Length.Decimal (showRationalDigits)
import Golem.Project.Paper
import System.FilePath.Posix qualified as Posix
import System.FilePath.Windows qualified as Windows

-- | Bound by glue, sewn through the fold with wire, or in a case.
data Method = Perfect | Saddle | Case
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

-- | The words of the methods in manifest.toml and in production.json.
methodWords :: [(Text, Method)]
methodWords = [(methodWord m, m) | m <- [minBound .. maxBound]]

methodWord :: Method -> Text
methodWord = \case
  Perfect -> "perfect"
  Saddle -> "saddle"
  Case -> "case"

-- | [production] of manifest.toml: what is not written is not guessed.
data Production = Production
  { prodMethod :: !(Maybe Method),
    prodBodyPaper :: !(Maybe Paper)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The side the book is bound on.
data Binding = BoundLeft | BoundRight
  deriving stock (Eq, Show)

-- | What production.json says, but the keys of the ADRs to come, which are null or empty.
data Instructions = Instructions
  { inPdf :: !Text,
    inPdfSha256 :: !Text,
    inPageCount :: !Integer,
    -- | the width and the height of the trimmed page
    inTrimMm :: !(Rational, Rational),
    -- | left, bottom, right and top of the TrimBox of the first page, in pt
    inTrimBox :: ![Rational],
    -- | none for a book of single pages (root ADR 0400)
    inBinding :: !(Maybe Binding),
    inMethod :: !(Maybe Method),
    inBodyPaper :: !(Maybe Paper),
    inBlockThicknessMm :: !(Maybe Rational)
  }
  deriving stock (Eq, Show)

{- | The instructions of a PDF by its name, its digest, the number of its
pages and the edges of the TrimBox of the first: the block is as thick as
its leaves, without the cover and the correction of a printer.
-}
instructionsOf :: Production -> Maybe Binding -> Text -> Text -> Integer -> (Sp, Sp, Sp, Sp) -> Instructions
instructionsOf production binding pdf digest pageCount (left, bottom, right, top) =
  Instructions
    { inPdf = pdf,
      inPdfSha256 = digest,
      inPageCount = pageCount,
      inTrimMm = (trimMm (right - left), trimMm (top - bottom)),
      inTrimBox = map (places 4 . fromSp Pt) [left, bottom, right, top],
      inBinding = binding,
      inMethod = prodMethod production,
      inBodyPaper = prodBodyPaper production,
      inBlockThicknessMm = (fromInteger (leavesOf pageCount) *) <$> (prodBodyPaper production >>= paperThicknessMm)
    }

leavesOf :: Integer -> Integer
leavesOf pageCount = (pageCount + 1) `div` 2

-- | A side of the trimmed page in mm to four places, so that a size given to 0.001 mm is itself again.
trimMm :: Sp -> Rational
trimMm = places 4 . fromSp Mm

places :: Int -> Rational -> Rational
places n number = round (number * scale) % 1 / scale
  where
    scale = 10 ^ n

-- | production.json: every key of version 1 in its order, on one line.
instructionsJson :: Instructions -> BL.ByteString
instructionsJson i =
  Json.encodingToLazyByteString
    ( Json.pairs $
        "version" .= (1 :: Int)
          <> "pdf" .= inPdf i
          <> "pdfSha256" .= inPdfSha256 i
          <> "pageCount" .= inPageCount i
          <> "leaves" .= leavesOf (inPageCount i)
          <> Json.pair "trim" (Json.pairs ("widthMm" .= decimalJson width <> "heightMm" .= decimalJson height))
          <> "trimBox" .= map decimalJson (inTrimBox i)
          <> "binding" .= (bindingWord <$> inBinding i)
          <> "method" .= (methodWord <$> inMethod i)
          <> "signature" .= Null
          <> "thread" .= Null
          <> Json.pair "bodyPaper" (maybe Json.null_ (toEncoding . paperJson) (inBodyPaper i))
          <> "blockThicknessMm" .= (decimalJson <$> inBlockThicknessMm i)
          <> "die" .= Null
          <> "edges" .= ([] :: [Value])
          <> "inserts" .= ([] :: [Value])
    )
    <> "\n"
  where
    (width, height) = inTrimMm i

bindingWord :: Binding -> Text
bindingWord = \case
  BoundLeft -> "left"
  BoundRight -> "right"

-- | production.txt: the same in Japanese, a line for each.
instructionsText :: Instructions -> Text
instructionsText i =
  T.unlines
    [ "本文の PDF: " <> inPdf i,
      "SHA-256: " <> inPdfSha256 i,
      "仕上がり: 幅 " <> number width <> " mm、高さ " <> number height <> " mm",
      "ページ数: " <> T.show (inPageCount i) <> "（" <> leaves <> "）",
      "製本: " <> maybe "綴じの側は未指定" side (inBinding i) <> "、" <> maybe "方式は未指定" method (inMethod i),
      "本文用紙: " <> maybe "未指定" paper (inBodyPaper i),
      "束幅: " <> maybe "未指定" block (inBlockThicknessMm i)
    ]
  where
    (width, height) = inTrimMm i
    number = showRationalDigits 12
    leaves = T.show (leavesOf (inPageCount i)) <> " 葉"
    side = \case
      BoundLeft -> "左綴じ"
      BoundRight -> "右綴じ"
    method = \case
      Perfect -> "無線綴じ"
      Saddle -> "中綴じ"
      Case -> "上製"
    -- a name on lines of its own would break the one line of the paper
    paper p = T.unwords (T.words (paperName p)) <> "、" <> weight (paperWeight p) <> "、" <> maybe "紙厚は未指定" (\t -> "紙厚 " <> number t <> " mm") (paperThicknessMm p)
    weight = \case
      GrammageGsm gsm -> number gsm <> " g/m2"
      Ream kg w h sheets -> number kg <> " kg（" <> number w <> " × " <> number h <> " mm、" <> T.show sheets <> " 枚）"
    block t = number t <> " mm（" <> maybe "" (\one -> leaves <> " × " <> number one <> " mm。") (inBodyPaper i >>= paperThicknessMm) <> "表紙と補正を含まない）"

{- | production.json as golem cover reads it: version 1, with every key of
the table and no other. The error names the key.
-}
readInstructions :: ByteString -> Either Text Instructions
readInstructions bytes = first T.pack (eitherDecodeStrict' bytes >>= parseEither (withObject "production.json" instructions))

instructions :: Object -> Parser Instructions
instructions fields = do
  version <- fields .: "version"
  require (version == Number 1) "version は 1 でなければなりません"
  knownKeys ["version", "pdf", "pdfSha256", "pageCount", "leaves", "trim", "trimBox", "binding", "method", "signature", "thread", "bodyPaper", "blockThicknessMm", "die", "edges", "inserts"] fields
  pdf <- fields .: "pdf"
  require (plainName (T.unpack pdf)) "pdf は同じフォルダーのファイルの名前でなければなりません"
  digest <- fields .: "pdfSha256"
  require (T.length digest == 64 && T.all (\c -> isDigit c || c >= 'a' && c <= 'f') digest) "pdfSha256 は小文字の十六進 64 桁でなければなりません"
  pageCount <- positiveCount fields "pageCount"
  leaves <- positiveCount fields "leaves"
  require (leaves == leavesOf pageCount) "leaves が pageCount と合いません"
  trim <- within "trim" (withObject "trim" (\sides -> knownKeys ["widthMm", "heightMm"] sides >> (,) <$> positiveNumber sides "widthMm" <*> positiveNumber sides "heightMm"))
  trimBox <- fields .: "trimBox" >>= withArray "trimBox" (traverse coordinate . toList)
  require (length trimBox == 4) "trimBox は四つの数でなければなりません"
  binding <- nullable fields "binding" (word "binding" [(bindingWord b, b) | b <- [BoundLeft, BoundRight]])
  method <- nullable fields "method" (word "method" methodWords)
  _ <- nullable fields "signature" (const (positiveCount fields "signature"))
  _ <- nullable fields "thread" (withText "thread" pure)
  paper <- nullable fields "bodyPaper" (withObject "bodyPaper" parsePaper)
  block <- nullable fields "blockThicknessMm" (const (positiveNumber fields "blockThicknessMm"))
  _ <- nullable fields "die" (withObject "die" pure)
  _ <- fields .: "edges" >>= withArray "edges" pure
  _ <- fields .: "inserts" >>= withArray "inserts" pure
  pure (Instructions pdf digest pageCount trim trimBox binding method paper block)
  where
    -- a part of the file, named in the errors
    within key part = fields .: key >>= (<?> Aeson.Key key) . part
    coordinate = \case
      Number n | Just exact <- exactDecimal n -> pure exact
      _ -> fail "trimBox には数を書きます"
    word key known value = withText (T.unpack key) (maybe (fail (T.unpack (key <> " は " <> T.intercalate "、" (map fst known) <> " のいずれかでなければなりません"))) pure . (`lookup` known)) value

plainName :: FilePath -> Bool
plainName name = name `notElem` ["", ".", ".."] && Posix.takeFileName name == name && Windows.takeFileName name == name && '\0' `notElem` name

-- | A key that must be there, and may be null.
nullable :: Object -> Key -> (Value -> Parser a) -> Parser (Maybe a)
nullable fields key read' =
  fields .: key >>= \case
    Null -> pure Nothing
    value -> Just <$> (read' value <?> Aeson.Key key)
