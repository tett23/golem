{- | How a book is bound (root ADR 0842): [production] of manifest.toml, and
the instructions written next to the PDF for print, production.json for
programs and production.txt for people.
-}
module Golem.Project.Production
  ( Method (..),
    methodWords,
    Production (..),
    InsertKind (..),
    insertKindWords,
    InsertPosition (..),
    Insert (..),
    BoundInsert (..),
    boundOrder,
    EdgeSide (..),
    edgeSideWords,
    EdgeFinish (..),
    edgeFinishWords,
    Edges (..),
    edgesPhrase,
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
import Control.Monad (forM_)
import Data.Aeson (Object, Value (..), eitherDecodeStrict', toEncoding, withArray, withObject, withText, (.:), (.=))
import Data.Aeson.Encoding qualified as Json
import Data.Aeson.Key (Key)
import Data.Aeson.Key qualified as Key
import Data.Aeson.Types (Parser, parseEither, (<?>))
import Data.Aeson.Types qualified as Aeson
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.Foldable (toList)
import Data.List (mapAccumL, sort, sortOn)
import Data.List.NonEmpty (NonEmpty (..), nonEmpty)
import Data.Maybe (isJust)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Length (Sp, Unit (..), fromSp)
import Golem.Length.Decimal (showRationalDigits)
import Golem.Project.Die
import Golem.Project.Paper
import System.FilePath.Posix qualified as Posix
import System.FilePath.Windows qualified as Windows

-- | Bound by glue, sewn through the fold with wire, or in a case.
data Method = Perfect | Saddle | Case
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The words of the methods in manifest.toml and in production.json.
methodWords :: [(Text, Method)]
methodWords = [("perfect", Perfect), ("saddle", Saddle), ("case", Case)]

-- | [production] of manifest.toml: what is not written is not guessed.
data Production = Production
  { prodMethod :: !(Maybe Method),
    prodBodyPaper :: !(Maybe Paper),
    -- | as they are written, not as they are bound (root ADR 0847)
    prodInserts :: ![Insert],
    prodEdges :: !(Maybe Edges)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A side of the block that is cut, in the order production.json lists them
(root ADR 0845): the fore edge, the head and the tail.
-}
data EdgeSide = Fore | Head | Tail
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

-- | The words of the sides in manifest.toml and in production.json.
edgeSideWords :: [(Text, EdgeSide)]
edgeSideWords = [("fore", Fore), ("head", Head), ("tail", Tail)]

-- | Dyed or gilded, with the name of the colour a printer gives it.
data EdgeFinish = Dye !Text | Foil !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The words of the finishes in manifest.toml and in production.json.
edgeFinishWords :: [(Text, Text -> EdgeFinish)]
edgeFinishWords = [("dye", Dye), ("foil", Foil)]

-- | The cut edges that are finished, all alike (root ADR 0845).
data Edges = Edges
  { edgeFinish :: !EdgeFinish,
    -- | each once, in the order written
    edgeSides :: !(NonEmpty EdgeSide)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A flyleaf, an endpaper without the side pasted to the cover, or a title on a paper of its own (root ADR 0847).
data InsertKind = Flyleaf | Endpaper | TitleSheet
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The words of the kinds in manifest.toml and in production.json.
insertKindWords :: [(Text, InsertKind)]
insertKindWords = [("flyleaf", Flyleaf), ("endpaper", Endpaper), ("title", TitleSheet)]

-- | Before the body, after a page of it, or after all of it.
data InsertPosition = AtFront | AfterPage !Int | AtBack
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | Sheets that are bound in and are not pages of the body (root ADR 0847).
data Insert = Insert
  { insKind :: !InsertKind,
    insPosition :: !InsertPosition,
    insLeaves :: !Int,
    insPaper :: !Paper,
    insColor :: !(Maybe Text),
    -- | the PDF printed on them, as it is written
    insArtwork :: !(Maybe FilePath)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The side the book is bound on.
data Binding = BoundLeft | BoundRight
  deriving stock (Eq, Show)

-- | An insert with the name and the digest of the PDF printed on it, which is next to production.json.
data BoundInsert = BoundInsert
  { biInsert :: !Insert,
    biPdf :: !(Maybe (Text, Text))
  }
  deriving stock (Eq, Show)

{- | The inserts in the order they are bound, each with its place in the
order written, from 0, and the name of the copy of its PDF. Those of one
place keep the order written.
-}
boundOrder :: [Insert] -> [(Int, Insert, Maybe FilePath)]
boundOrder written = snd (mapAccumL named (1 :: Int) (sortOn (place . insPosition . snd) (zip [0 ..] written)))
  where
    place = \case
      AtFront -> (0 :: Int, 0)
      AfterPage n -> (1, n)
      AtBack -> (2, 0)
    named n (index, insert) = case insArtwork insert of
      Nothing -> (n, (index, insert, Nothing))
      Just _ -> (n + 1, (index, insert, Just ("insert-" <> show n <> ".pdf")))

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
    inBlockThicknessMm :: !(Maybe Rational),
    -- | in the order they are bound
    inInserts :: ![BoundInsert],
    inEdges :: !(Maybe Edges),
    -- | what the page is cut to (root ADR 0843)
    inDie :: !(Maybe DieInstructions)
  }
  deriving stock (Eq, Show)

{- | The instructions of a PDF by its name, its digest, the number of its
pages and the edges of the TrimBox of the first: the block is as thick as
its leaves and its inserts, given as they are bound, without the cover and the correction of a printer.
The die is none.
-}
instructionsOf :: Production -> [BoundInsert] -> Maybe Binding -> Text -> Text -> Integer -> (Sp, Sp, Sp, Sp) -> Instructions
instructionsOf production inserts binding pdf digest pageCount (left, bottom, right, top) =
  Instructions
    { inPdf = pdf,
      inPdfSha256 = digest,
      inPageCount = pageCount,
      inTrimMm = (trimMm (right - left), trimMm (top - bottom)),
      inTrimBox = map (places 4 . fromSp Pt) [left, bottom, right, top],
      inBinding = binding,
      inMethod = prodMethod production,
      inBodyPaper = prodBodyPaper production,
      inBlockThicknessMm = (+) . (fromInteger (leavesOf pageCount) *) <$> (prodBodyPaper production >>= paperThicknessMm) <*> insertsThicknessMm inserts,
      inInserts = inserts,
      inEdges = prodEdges production,
      inDie = Nothing
    }

-- | How thick all the inserts are, when the thickness of every paper is known.
insertsThicknessMm :: [BoundInsert] -> Maybe Rational
insertsThicknessMm = fmap sum . traverse (\(BoundInsert insert _) -> (fromIntegral (insLeaves insert) *) <$> paperThicknessMm (insPaper insert))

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
          <> "method" .= (wordOf methodWords <$> inMethod i)
          <> "signature" .= Null
          <> "thread" .= Null
          <> Json.pair "bodyPaper" (maybe Json.null_ (toEncoding . paperJson) (inBodyPaper i))
          <> "blockThicknessMm" .= (decimalJson <$> inBlockThicknessMm i)
          <> Json.pair "die" (maybe Json.null_ dieEncoding (inDie i))
          <> Json.pair "edges" (Json.list id (maybe [] edgesJson (inEdges i)))
          <> Json.pair "inserts" (Json.list insertJson (inInserts i))
    )
    <> "\n"
  where
    (width, height) = inTrimMm i

{- | An object for each side, in the order of the sides. What is null is for a
finish printed from a PDF, which a dye and a foil are not (root ADR 0845).
-}
edgesJson :: Edges -> [Json.Encoding]
edgesJson (Edges finish sides) =
  [ Json.pairs $
      "side" .= wordOf edgeSideWords side
        <> "finish" .= word'
        <> "color" .= color
        <> mconcat [key .= Null | key <- edgeNullKeys]
        <> "template" .= False
  | side <- sort (toList sides)
  ]
  where
    (word', color) = case finish of
      Dye name -> ("dye" :: Text, name)
      Foil name -> ("foil", name)

edgeNullKeys :: [Key]
edgeNullKeys = ["pdf", "pdfSha256", "widthMm", "heightMm", "bleedMm"]

insertJson :: BoundInsert -> Json.Encoding
insertJson (BoundInsert insert pdf) =
  Json.pairs $
    "kind" .= wordOf insertKindWords (insKind insert)
      <> "position" .= position
      <> "afterPage" .= page
      <> "leaves" .= insLeaves insert
      <> Json.pair "paper" (toEncoding (paperJson (insPaper insert)))
      <> "color" .= insColor insert
      <> "pdf" .= (fst <$> pdf)
      <> "pdfSha256" .= (snd <$> pdf)
  where
    (position, page) = case insPosition insert of
      AtFront -> ("front" :: Text, Nothing)
      AfterPage n -> ("after-page", Just n)
      AtBack -> ("back", Nothing)

-- | The word of a value in a table that has them all.
wordOf :: (Eq a) => [(Text, a)] -> a -> Text
wordOf known value = T.concat [name | (name, v) <- known, v == value]

bindingWord :: Binding -> Text
bindingWord = \case
  BoundLeft -> "left"
  BoundRight -> "right"

-- | production.txt: the same in Japanese, a line for each, and with inserts the order they are bound in.
instructionsText :: Instructions -> Text
instructionsText i =
  T.unlines $
    [ "本文の PDF: " <> inPdf i,
      "SHA-256: " <> inPdfSha256 i,
      "仕上がり: 幅 " <> number width <> " mm、高さ " <> number height <> " mm",
      "ページ数: " <> T.show (inPageCount i) <> "（" <> leaves <> "）",
      "製本: " <> maybe "綴じの側は未指定" side (inBinding i) <> "、" <> maybe "方式は未指定" method (inMethod i),
      "本文用紙: " <> maybe "未指定" paper (inBodyPaper i),
      "束幅: " <> maybe "未指定" block (inBlockThicknessMm i)
    ]
      <> ["型: " <> diePhrase die | Just die <- [inDie i]]
      <> maybe [] edgeLines (inEdges i)
      <> (if null (inInserts i) then [] else "綴じる順:" : ["  " <> T.show n <> ". " <> part | (n, part) <- zip [1 :: Int ..] (bound 1 (inInserts i))] <> ["本文のページ数に、別紙は含まない。"])
      -- whether a printer counts a printed flyleaf in the pages is not in their guides
      <> ["印刷する別紙があるので、総ページ数に数えるかを印刷所に確かめる。" | any (isJust . biPdf) (inInserts i)]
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
    edgeLines edges =
      ["小口の加工: " <> edgesPhrase edges]
        <> ["断面を整えるために、仕上がりが 1〜2 mm 小さくなる例がある。仕上がりの寸法を印刷所に確かめる。" | Foil _ <- [edgeFinish edges]]
        <> ["表紙の PP と一緒に注文できるかは、加工と印刷所によって違う。印刷所の条件と照らす。"]
    paper p = oneLine (paperName p) <> "、" <> weight (paperWeight p) <> "、" <> maybe "紙厚は未指定" (\t -> "紙厚 " <> number t <> " mm") (paperThicknessMm p)
    weight = \case
      GrammageGsm gsm -> number gsm <> " g/m2"
      Ream kg w h sheets -> number kg <> " kg（" <> number w <> " × " <> number h <> " mm、" <> T.show sheets <> " 枚）"
    block t = number t <> " mm（" <> maybe "" (\one -> leaves <> " × " <> number one <> " mm" <> withSheets <> "。") (inBodyPaper i >>= paperThicknessMm) <> "表紙と補正を含まない）"
    withSheets = maybe "" (\t -> " と別紙 " <> number t <> " mm") (if null (inInserts i) then Nothing else insertsThicknessMm (inInserts i))
    -- the pages of the body from the next one not bound, cut where an insert goes in
    bound next = \case
      [] -> body next (inPageCount i)
      b@(BoundInsert insert _) : rest -> case insPosition insert of
        AtFront -> line b : bound next rest
        AfterPage n -> body next (toInteger n) <> (line b : bound (max next (toInteger n + 1)) rest)
        AtBack -> body next (inPageCount i) <> (line b : bound (inPageCount i + 1) rest)
    body from to
      | from > to = []
      | from == to = ["本文 " <> T.show from <> " ページ"]
      | otherwise = ["本文 " <> T.show from <> "〜" <> T.show to <> " ページ"]
    line (BoundInsert insert pdf) =
      kind (insKind insert)
        <> (" " <> T.show (insLeaves insert) <> " 枚（")
        <> T.intercalate "、" (oneLine (paperName (insPaper insert)) : [oneLine color | Just color <- [insColor insert]] <> [maybe "印刷なし" fst pdf])
        <> "）"
    kind = \case
      Flyleaf -> "遊び紙"
      Endpaper -> "見返し"
      TitleSheet -> "別紙の扉"

-- | The finish, the sides in their order and the colour: @箔、小口と天、金@ (root ADR 0845).
edgesPhrase :: Edges -> Text
edgesPhrase (Edges finish sides) = name <> "、" <> T.intercalate "と" (map side (sort (toList sides))) <> "、" <> oneLine color
  where
    (name, color) = case finish of
      Dye c -> ("染め", c)
      Foil c -> ("箔", c)
    side = \case
      Fore -> "小口"
      Head -> "天"
      Tail -> "地"

-- | A name on lines of its own would break the one line it is on.
oneLine :: Text -> Text
oneLine = T.unwords . T.words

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
  require (plainName (T.unpack pdf)) "pdf は同じフォルダのファイルの名前でなければなりません"
  digest <- fields .: "pdfSha256" >>= sha256Hex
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
  die <- nullable fields "die" (withObject "die" parseDie)
  edges <- within "edges" (withArray "edges" (fmap concat . traverse (withObject "edges" edgeFrom) . toList)) >>= edgesFrom
  inserts <- within "inserts" (withArray "inserts" (traverse (withObject "inserts" insertFrom) . toList))
  pure (Instructions pdf digest pageCount trim trimBox binding method paper block inserts edges die)
  where
    -- a part of the file, named in the errors
    within key part = fields .: key >>= (<?> Aeson.Key key) . part
    coordinate = \case
      Number n | Just exact <- exactDecimal n -> pure exact
      _ -> fail "trimBox には数を書きます"

word :: Text -> [(Text, a)] -> Value -> Parser a
word key known = withText (T.unpack key) (maybe (fail (T.unpack (key <> " は " <> T.intercalate "、" (map fst known) <> " のいずれかでなければなりません"))) pure . (`lookup` known))

sha256Hex :: Text -> Parser Text
sha256Hex digest = do
  require (T.length digest == 64 && T.all (\c -> isDigit c || c >= 'a' && c <= 'f') digest) "pdfSha256 は小文字の十六進 64 桁でなければなりません"
  pure digest

-- | A side of edges with its finish, with every key of the table of root ADR 0845 and no other.
edgeFrom :: Object -> Parser [(EdgeSide, EdgeFinish)]
edgeFrom fields = do
  knownKeys (["side", "finish", "color", "template"] <> edgeNullKeys) fields
  side <- fields .: "side" >>= word "side" edgeSideWords
  finish <- fields .: "finish" >>= word "finish" edgeFinishWords
  color <- fields .: "color"
  require (not (T.null (T.strip color))) "color は空にできません"
  forM_ edgeNullKeys $ \key -> do
    value <- fields .: key
    require (value == Null) (show (Key.toText key) <> " は、染めと箔では null でなければなりません")
  template <- fields .: "template"
  require (template == Bool False) "template は、染めと箔では false でなければなりません"
  pure [(side, finish color)]

-- | The sides of edges, in their order and all of one finish.
edgesFrom :: [(EdgeSide, EdgeFinish)] -> Parser (Maybe Edges)
edgesFrom found = case nonEmpty found of
  Nothing -> pure Nothing
  Just sides@((_, finish) :| _) -> do
    require (and (zipWith (<) (map fst found) (drop 1 (map fst found)))) "edges は、fore、head、tail の順に一つずつでなければなりません"
    require (all ((== finish) . snd) found) "edges の finish と color は、どの辺でも同じでなければなりません"
    pure (Just (Edges finish (fst <$> sides)))

-- | An object of inserts, with every key of the table of root ADR 0847 and no other.
insertFrom :: Object -> Parser BoundInsert
insertFrom fields = do
  knownKeys ["kind", "position", "afterPage", "leaves", "paper", "color", "pdf", "pdfSha256"] fields
  kind <- fields .: "kind" >>= word "kind" insertKindWords
  page <- nullable fields "afterPage" (const (positiveCount fields "afterPage"))
  position <-
    fields .: "position" >>= \case
      String "front" | Nothing <- page -> pure AtFront
      String "back" | Nothing <- page -> pure AtBack
      String "after-page" | Just n <- page -> pure (AfterPage (fromInteger n))
      _ -> fail "position は front、back、after-page のいずれかで、after-page のときだけ afterPage に番号があります"
  leaves <- positiveCount fields "leaves"
  paper <- fields .: "paper" >>= withObject "paper" parsePaper
  color <- nullable fields "color" (withText "color" pure)
  require (maybe True (not . T.null . T.strip) color) "color は空にできません"
  pdf <- nullable fields "pdf" (withText "pdf" pure)
  require (maybe True (plainName . T.unpack) pdf) "pdf は同じフォルダのファイルの名前でなければなりません"
  digest <- nullable fields "pdfSha256" (withText "pdfSha256" sha256Hex)
  require (isJust pdf == isJust digest) "pdf と pdfSha256 は、両方を書くか、両方を null にします"
  pure (BoundInsert (Insert kind position (fromInteger leaves) paper color Nothing) ((,) <$> pdf <*> digest))

plainName :: FilePath -> Bool
plainName name = name `notElem` ["", ".", ".."] && Posix.takeFileName name == name && Windows.takeFileName name == name && '\0' `notElem` name

-- | A key that must be there, and may be null.
nullable :: Object -> Key -> (Value -> Parser a) -> Parser (Maybe a)
nullable fields key read' =
  fields .: key >>= \case
    Null -> pure Nothing
    value -> Just <$> (read' value <?> Aeson.Key key)
