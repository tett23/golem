{- | The galley of golem build --galley (root ADR 0662): the book set
again in the format of [galley], apart from the final layout, and the
redlines to print in its right column, from a snapshot or from the
tickets of .golem/redlines/. The functions are pure: golem-driver reads
the files and writes build/galley.
-}
module Golem.Driver.Galley
  ( GalleyRequest (..),
    galleyDir,
    galleyStyle,
    galleyBook,
    galleyOverlay,
    redlineLabel,
    Snapshot (..),
    SnapshotTicket (..),
    parseSnapshot,
    snapshotTickets,
  )
where

import Control.Monad (unless, when)
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isDigit, isHexDigit, isUpper)
import Data.Either (lefts, rights)
import Data.List (sortOn)
import Data.List.NonEmpty (nonEmpty)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector qualified as V
import Golem.Assemble (Book (..))
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..), Figure (..), InlineF (..), ListItem (..), figureFileSource)
import Golem.Evaluate.Edition
  ( buildDirOf,
  )
import Golem.Length (Unit (..), toSp)
import Golem.Project.Galley (Galley (..), GalleyArea (..))
import Golem.Project.Publication (EditionName)
import Golem.Project.Style.Types (Dim (..), Grid (..), GridAlignment (..), GridPosition (..), Page (..), PageLayout (..), PageSize (..), Style (..))
import Golem.Syntax (FileId)
import Golem.Syntax.Sha256 (sha256)
import Golem.Typeset.Galley (GalleyOverlay (..), GalleyTicket (..))
import Numeric (showHex)

{- | What golem build --galley asks for: whether the redlines are printed,
and the snapshot to print them from instead of .golem/redlines/.
-}
data GalleyRequest = GalleyRequest
  { grShowRedlines :: !Bool,
    grSnapshot :: !(Maybe FilePath)
  }
  deriving stock (Eq, Show)

-- | Where the galley is written, from the root of the project.
galleyDir :: Maybe EditionName -> FilePath
galleyDir edition = buildDirOf edition <> "/galley"

{- | The style of the galley: that of the book, with the page of the
format: its paper and writing mode, one page after another, its type and
pitch, its lines and columns, at its top and left margins. The names of
the paragraph and character styles stay; the master pages, the text
frames, the sidenotes, the output intent and the hidden folios of the
final layout go.
-}
galleyStyle :: Galley -> GalleyArea -> Style -> Style
galleyStyle g a st =
  st
    { stPage = Just (Page (NamedSize (gaPaper g)) SinglePage (gaVertical g) (Just grid) 0 Nothing Nothing),
      stMasters = Map.empty,
      stMasterDefs = Map.empty,
      stFrames = Map.empty,
      stFrameLinks = Map.empty,
      stSidenotes = Nothing,
      stIntent = Nothing
    }
  where
    (top, _, _, left) = gaMargins a
    grid =
      Grid
        { gridFontSize = Abs (gaFontSize a),
          gridCharacters = fromInteger (gaCharacters a),
          gridLines = fromInteger (gaLines a),
          gridLinePitch = Abs (gaPitch a),
          gridAlignment = maybe AlignGrid gridAlignment (stPage st >>= pageGrid),
          gridColumns = gaColumns g,
          gridColumnGap = if gaColumns g > 1 then Just (Abs (gaColumnGap a)) else Nothing,
          gridTop = Abs top,
          gridPosition = LeftPosition (Abs left),
          gridCharacterAdvance = Nothing
        }

{- | The book of the galley: each figure as a paragraph of its number as
[figures] number writes it (図 without one) and its alternative text in
brackets, the paragraphs of a text frame in the
flow, a sidenote as a footnote, and no master page.
-}
galleyBook :: Book -> Book
galleyBook book = book {bookDocs = [d {docBlocks = concatMap block (docBlocks d)} | d <- bookDocs book]}
  where
    block b = case blockBody b of
      FigureBlock fig -> [b {blockBody = Paragraph Nothing [Text (blockSpan b) (figureText (blockSpan b) fig)]}]
      FrameBlock _ bs -> [b {blockBody = QuoteBlock (concatMap block bs)}]
      QuoteBlock bs -> [b {blockBody = QuoteBlock (concatMap block bs)}]
      TocBlock depth held -> [b {blockBody = TocBlock depth left} | Just left <- [nonEmpty (concatMap block held)]]
      MasterBlock _ -> []
      Paragraph st is -> [b {blockBody = Paragraph st (map inline is)}]
      Heading n at is -> [b {blockBody = Heading n at (map inline is)}]
      BulletList items -> [b {blockBody = BulletList (map item items)}]
      OrderedList items -> [b {blockBody = OrderedList (map item items)}]
      _ -> [b]
    item i = i {itemBlocks = concatMap block (itemBlocks i)}
    figureText sp fig =
      let number = Map.lookup sp (bookFigures book)
          alt = if T.null (figAlt fig) then fromMaybe "tikz" (figureFileSource (figSource fig)) else figAlt fig
       in "［" <> fromMaybe "図" number <> "　" <> alt <> "］"
    inline :: InlineF r -> InlineF r
    inline = \case
      Sidenote sp n l bs -> Note sp n l bs
      Kenten sp s xs -> Kenten sp s (map inline xs)
      Color sp c xs -> Color sp c (map inline xs)
      CharStyle sp c xs -> CharStyle sp c (map inline xs)
      OpenTypeFeatures sp fs fb xs -> OpenTypeFeatures sp fs fb (map inline xs)
      FontAxes sp n as xs -> FontAxes sp n as (map inline xs)
      Distribute sp w xs -> Distribute sp w (map inline xs)
      Boxed sp bx xs -> Boxed sp bx (map inline xs)
      Link sp u xs -> Link sp u (map inline xs)
      Lang sp l xs -> Lang sp l (map inline xs)
      Resolved sp k l xs -> Resolved sp k l (map inline xs)
      x -> x

{- | What the galley draws over its pages for its area: the line numbers in
9pt ending 2mm left of the text; the redlines in 9pt on a pitch of 12pt in
the right column, between the top and bottom margins; the pages of the
redlines that do not fit across the page between the margins.
-}
galleyOverlay :: Galley -> GalleyArea -> [GalleyTicket] -> GalleyOverlay
galleyOverlay g a tickets =
  GalleyOverlay
    { goNumberSize = pt 9,
      goNumberRight = left - toSp Mm 2,
      goNoteSize = pt 9,
      goNotePitch = pt 12,
      goColumn = gaRedlineColumn a,
      goGap = colX - left - textWidth,
      goBand = (bottom, ph - top),
      goSpread = (left, pw - right),
      goTickets = tickets
    }
  where
    pt = toSp Pt
    (pw, ph) = gaPage a
    (top, right, bottom, left) = gaMargins a
    (colX, _) = gaRedlineColumn a
    cols = toInteger (gaColumns g)
    -- the width of the text area, as the page geometry makes it
    textWidth
      | gaVertical g = gaPitch a * fromInteger (gaLines a - 1) + gaFontSize a
      | otherwise = gaFontSize a * fromInteger (cols * gaCharacters a) + gaColumnGap a * fromInteger (cols - 1)

{- | The label of the author and the date of a redline, @[山田 12/11]@: the
month and the day of the date written in created_at, an RFC 3339 time,
at its own offset; never in the time zone of the machine.
-}
redlineLabel :: Text -> Text -> Either Text Text
redlineLabel author createdAt = case T.unpack createdAt of
  y1 : y2 : y3 : y4 : '-' : m1 : m2 : '-' : d1 : d2 : 'T' : rest
    | all isDigit [y1, y2, y3, y4, m1, m2, d1, d2],
      validTime rest,
      let month = read [m1, m2] :: Int
          day = read [d1, d2] :: Int,
      month >= 1 && month <= 12 && day >= 1 && day <= daysIn (read [y1, y2, y3, y4]) month ->
        Right ("[" <> author <> " " <> T.pack (show month) <> "/" <> T.pack (show day) <> "]")
  _ -> Left "created_at が RFC 3339 の時刻ではありません"
  where
    daysIn :: Int -> Int -> Int
    daysIn y m
      | m == 2 = if (y `mod` 4 == 0 && y `mod` 100 /= 0) || y `mod` 400 == 0 then 29 else 28
      | m `elem` [4, 6, 9, 11] = 30
      | otherwise = 31
    validTime s = case s of
      h1 : h2 : ':' : n1 : n2 : ':' : s1 : s2 : zone
        | all isDigit [h1, h2, n1, n2, s1, s2],
          (read [h1, h2] :: Int) < 24,
          (read [n1, n2] :: Int) < 60,
          (read [s1, s2] :: Int) < 61 ->
            validZone (dropFraction zone)
      _ -> False
    dropFraction = \case
      '.' : ds@(_ : _) -> dropWhile isDigit ds
      z -> z
    validZone = \case
      "Z" -> True
      [sign, h1, h2, ':', n1, n2] -> sign `elem` ['+', '-'] && all isDigit [h1, h2, n1, n2] && (read [h1, h2] :: Int) < 24 && (read [n1, n2] :: Int) < 60
      _ -> False

-- | A ticket of a snapshot, as written.
data SnapshotTicket = SnapshotTicket
  { stkId :: !Text,
    stkFile :: !Text,
    stkStart :: !Int,
    stkEnd :: !Int,
    stkAuthor :: !Text,
    stkCreatedAt :: !Text,
    stkText :: !Text
  }
  deriving stock (Eq, Show)

-- | A snapshot of the redlines to print (version 1): the manuscripts by their paths with their SHA-256, and the tickets.
data Snapshot = Snapshot
  { snapFiles :: !(Map Text Text),
    snapTickets :: ![SnapshotTicket]
  }
  deriving stock (Eq, Show)

{- | A snapshot from its bytes: UTF-8 JSON of version 1 with exactly
@version@, @files@ and @tickets@, files a table of relative paths to
SHA-256 in lower case, each ticket with exactly @id@, @file@, @start@,
@end@, @author@, @created_at@ and @text@; or why it cannot be read.
-}
parseSnapshot :: ByteString -> Either Text Snapshot
parseSnapshot bytes = do
  top <- case Aeson.decodeStrict' bytes of
    Just (Object o) -> Right o
    _ -> Left "JSON のオブジェクトとして読めません"
  unless (sortOn id (map Key.toText (KM.keys top)) == ["files", "tickets", "version"]) $ Left "version、files、tickets のほかの欄があるか、欄が足りません"
  unless (KM.lookup "version" top == Just (Aeson.Number 1)) $ Left "未知の版です"
  files <- case KM.lookup "files" top of
    Just (Object fs) -> fmap Map.fromList . mapM file $ KM.toList fs
    _ -> Left "files が表ではありません"
  tickets <- case KM.lookup "tickets" top of
    Just (Array ts) -> mapM ticket (V.toList ts)
    _ -> Left "tickets が配列ではありません"
  pure (Snapshot files tickets)
  where
    file (k, v) = case v of
      String h | T.length h == 64, T.all (\c -> isHexDigit c && not (isUpper c)) h, relative (Key.toText k) -> Right (Key.toText k, h)
      _ -> Left ("files の " <> Key.toText k <> " が相対パスと小文字の SHA-256 の組ではありません")
    relative t = not (T.null t) && not ("/" `T.isPrefixOf` t) && not (T.any (\c -> c == '\\' || c == '\0') t) && all (`notElem` ["", ".", ".."]) (T.splitOn "/" t)
    ticket = \case
      Object o
        | sortOn id (map Key.toText (KM.keys o)) == ["author", "created_at", "end", "file", "id", "start", "text"],
          Just i <- str "id" o,
          not (T.null i),
          Just f <- str "file" o,
          Just s <- nat "start" o,
          Just e <- nat "end" o,
          Just a <- str "author" o,
          Just c <- str "created_at" o,
          Just t <- str "text" o ->
            Right (SnapshotTicket i f s e a c t)
      _ -> Left "tickets の項目が id、file、start、end、author、created_at、text の組ではありません"
    str k o = case KM.lookup k o of
      Just (String t) -> Just t
      _ -> Nothing
    nat k o = case Aeson.fromJSON <$> KM.lookup k o of
      Just (Aeson.Success i) | i >= (0 :: Int) -> Just i
      _ -> Nothing

{- | The tickets of a snapshot to print, given the manuscripts of the
project by their paths with their files and bytes; or each ticket that
stops the galley, with its ID (or the path of a manuscript) and why: a
manuscript whose SHA-256 is not the one of the snapshot or that the
project does not have, an ID given twice, a range outside its manuscript
or backwards, a date that is not RFC 3339.
-}
snapshotTickets :: Map Text (FileId, ByteString) -> Snapshot -> Either [(Text, Text)] [GalleyTicket]
snapshotTickets manuscripts snap = case fileStops <> ticketStops of
  [] -> Right (rights results)
  stops -> Left stops
  where
    fileStops =
      [ (path, why)
      | (path, digest) <- Map.toList (snapFiles snap),
        why <- case Map.lookup path manuscripts of
          Nothing -> ["プロジェクトにない原稿です"]
          Just (_, bytes) -> ["原稿の SHA-256 がスナップショットと一致しません" | hex (sha256 bytes) /= digest]
      ]
    counts = Map.fromListWith (+) [(stkId t, 1 :: Int) | t <- snapTickets snap]
    results = map one (snapTickets snap)
    ticketStops = lefts results
    one t = do
      let stop why = Left (stkId t, why)
      when (Map.findWithDefault 0 (stkId t) counts > 1) $ stop "ID が重複しています"
      unless (Map.member (stkFile t) (snapFiles snap)) $ stop "files にない原稿を指しています"
      (fid, bytes) <- maybe (stop "プロジェクトにない原稿を指しています") Right (Map.lookup (stkFile t) manuscripts)
      unless (stkStart t <= stkEnd t && stkEnd t <= BS.length bytes) $ stop "範囲が原稿の外にあります"
      label <- either stop Right (redlineLabel (stkAuthor t) (stkCreatedAt t))
      pure (GalleyTicket (stkId t) fid (stkStart t) (stkEnd t) label (stkText t))
    hex = T.pack . concatMap (\w -> let s = showHex w "" in if length s == 1 then '0' : s else s) . BS.unpack
