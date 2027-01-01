{- | page-values.json, the pages of a layout of the whole book that
@golem build --source-map@ writes next to layout-map.json (root ADR 0830):
the inputs of the build with their SHA-256, and the pages of the labels,
the marks, the headings and the sheets; and the numbers of the book (root
ADR 0872). The language server lays out one sheet with them.
-}
module Golem.Driver.PageValues
  ( PageValues,
    pageValuesJson,
    readPageValues,
    pagesInBook,
    sameInputs,
    SheetPlace (..),
    sheetPlace,
    documentsTogether,
    recordedNumbering,
    pageJson,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard)
import Data.Aeson qualified as Aeson
import Data.Aeson.Encoding qualified as Json
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Parser, parseMaybe)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BL
import Data.List (mapAccumL)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Read qualified as TR
import Golem.Assemble (Book (..))
import Golem.Assemble.Numbering
import Golem.Driver.FontApproval (digest)
import Golem.Layout.PageLabel (PageLabel (..), pageLabelText)
import Golem.Numerals.Notation (notationName, notationNamed)
import Golem.Syntax (FileId (..), SrcSpan (..), spanNth)
import Golem.Typeset.BookPages (BookPages (..), SheetPages (..), noPages)
import Golem.Unicode.Undecided (withQuestionMarks)

-- | What page-values.json records: the sheets by their paths, the headings by their places in their sheets.
data PageValues = PageValues
  { pvInputs :: !(Map Text Text),
    pvLabels :: !(Map Text PageLabel),
    pvMarks :: !(Map Text PageLabel),
    pvHeadings :: !(Map (Text, Int) PageLabel),
    pvSheets :: ![(Text, SheetRecord)],
    -- | the numbers of the book by the paths of its sheets; Nothing in the file of a golem that did not write them
    pvNumbering :: !(Maybe Recorded)
  }

-- | The numbers, and the publication file that the book was read by, from the root (root ADR 0848).
data Recorded = Recorded !(Maybe Text) !(Numbering Text)

-- | The first page of a sheet, whether it starts at the top of it, and its pages.
data SheetRecord = SheetRecord !PageLabel !Bool !Int

-- | The input whose value is not a hash but the version of the typesetter.
typesetterInput :: Text
typesetterInput = "typesetter:golem"

inputValue :: (Text, ByteString) -> (Text, Text)
inputValue (name, content)
  | name == typesetterInput = (name, TE.decodeUtf8Lenient content)
  | otherwise = (name, digest content)

-- | The headings of a book by their files and their places in them, from 0.
headingPlaces :: Book -> [(SrcSpan, (FileId, Int))]
headingPlaces book = snd (mapAccumL place Map.empty (Map.keys (bookHeadings book)))
  where
    place seen sp =
      let fid = spanFile sp
          n = Map.findWithDefault 0 fid seen
       in (Map.insert fid (n + 1) seen, (sp, (fid, n)))

-- | A mark by its path and its range, with its order among those of one range when that is not the first.
markName :: Text -> SrcSpan -> Text
markName path sp = path <> "#" <> number (spanStart sp) <> "-" <> number (spanEnd sp) <> (if spanNth sp == 0 then "" else "-" <> number (spanNth sp))
  where
    number = T.pack . show

-- | The span of a mark of a file of the book.
markSpan :: Map Text FileId -> Text -> Maybe SrcSpan
markSpan files name = do
  (path, range) <- pure (T.breakOnEnd "#" name)
  fid <- Map.lookup (T.dropEnd 1 path) files
  numbers <- traverse decimal (T.splitOn "-" range)
  case numbers of
    [from, to] -> Just (SrcSpan fid from to)
    [from, to, nth] -> Just (SrcSpan fid from to) {spanNth = nth}
    _ -> Nothing
  where
    decimal t = case TR.decimal t of
      Right (n, "") -> Just n
      _ -> Nothing

{- | The bytes of page-values.json: the publication file that the book was
read by, the inputs of layout-map.json, the paths of the sheets, the book and
its pages.
-}
pageValuesJson :: Maybe FilePath -> [(Text, ByteString)] -> Map FileId Text -> Book -> BookPages -> ByteString
pageValuesJson publication inputs paths book pages =
  BL.toStrict . Json.encodingToLazyByteString . Json.pairs $
    "version" Aeson..= (1 :: Int)
      <> Json.pair "inputs" (record Json.text (map inputValue inputs))
      <> Json.pair "labels" (record pageJson (Map.toList (bpLabels pages)))
      <> Json.pair "marks" (record pageJson [(markName path sp, l) | (sp, l) <- Map.toList (bpMarks pages), Just path <- [Map.lookup (spanFile sp) paths]])
      <> Json.pair
        "headings"
        ( Json.list
            id
            [ Json.pairs ("sheet" Aeson..= path <> "index" Aeson..= n <> Json.pair "page" (pageJson l))
            | (sp, (fid, n)) <- headingPlaces book,
              Just l <- [Map.lookup sp (bpHeadings pages)],
              Just path <- [Map.lookup fid paths]
            ]
        )
      <> Json.pair
        "sheets"
        ( Json.list
            id
            [ Json.pairs ("path" Aeson..= path <> Json.pair "first" (pageJson (spFirst s)) <> "startsPage" Aeson..= spStartsPage s <> "pages" Aeson..= spPages s)
            | s <- bpSheets pages,
              Just path <- [Map.lookup (spFile s) paths]
            ]
        )
      <> foldMap (Json.pair "numbering" . numberingJson (slashed <$> publication) . onSheets (`Map.lookup` paths)) (bookNumbering book)
  where
    record value entries = Json.pairs (foldMap (\(k, v) -> Json.pair (Key.fromText k) (value v)) (Map.toAscList (Map.fromList entries)))

{- | A page: its place in the book and its number as written; and the parts
that a layout counts on from, the number, its notation and the place of the
first page of its section.
-}
pageJson :: PageLabel -> Json.Encoding
pageJson l =
  Json.pairs $
    "physical" Aeson..= plIndex l
      <> "shown" Aeson..= withQuestionMarks (pageLabelText l)
      <> "number" Aeson..= plNumber l
      <> foldMap (("notation" Aeson..=) . notationName) (plNotation l)
      <> "sectionFirst" Aeson..= plSectionFirst l

-- | Nothing for what is not a page-values.json of this version.
readPageValues :: ByteString -> Maybe PageValues
readPageValues bytes = Aeson.decodeStrict' bytes >>= parseMaybe parser
  where
    parser = Aeson.withObject "page-values" $ \o -> do
      version <- o Aeson..: "version"
      if version /= (1 :: Int)
        then fail "version"
        else
          PageValues
            <$> o Aeson..: "inputs"
            <*> (o Aeson..: "labels" >>= pages)
            <*> (o Aeson..: "marks" >>= pages)
            <*> (Map.fromList <$> (o Aeson..: "headings" >>= traverse heading))
            <*> (o Aeson..: "sheets" >>= traverse sheet)
            <*> (o Aeson..:? "numbering" >>= traverse numberingOf)
    pages :: Aeson.Object -> Parser (Map Text PageLabel)
    pages o = Map.fromList <$> traverse (\(k, v) -> (Key.toText k,) <$> page v) (KeyMap.toList o)
    heading = Aeson.withObject "heading" $ \o -> do
      path <- o Aeson..: "sheet"
      n <- o Aeson..: "index"
      l <- o Aeson..: "page" >>= page
      pure ((path, n), l)
    sheet = Aeson.withObject "sheet" $ \o ->
      (,) <$> o Aeson..: "path" <*> (SheetRecord <$> (o Aeson..: "first" >>= page) <*> o Aeson..: "startsPage" <*> o Aeson..: "pages")
    page = Aeson.withObject "page" $ \o -> do
      written <- o Aeson..:? "notation"
      notation <- traverse (maybe (fail "notation") pure . notationNamed) written
      PageLabel <$> o Aeson..: "physical" <*> o Aeson..: "number" <*> pure notation <*> o Aeson..: "sectionFirst"

-- | The recorded pages in the book as it is now; what is no longer in it is left out.
pagesInBook :: Map FileId Text -> Book -> PageValues -> BookPages
pagesInBook paths book values =
  BookPages
    { bpLabels = pvLabels values,
      bpMarks = Map.fromList [(sp, l) | (name, l) <- Map.toList (pvMarks values), Just sp <- [markSpan files name]],
      bpHeadings = Map.fromList [(sp, l) | (sp, (fid, n)) <- headingPlaces book, Just path <- [Map.lookup fid paths], Just l <- [Map.lookup (path, n) (pvHeadings values)]],
      bpSheets = sheetsOf files values
    }
  where
    files = Map.fromList [(path, fid) | (fid, path) <- Map.toList paths]

{- | Whether the inputs recorded are those given: the same names with the
same contents, and each font recorded among the fonts given, which are all
that the style names and not only those a PDF embeds.
-}
sameInputs :: [(Text, ByteString)] -> [(Text, ByteString)] -> PageValues -> Bool
sameInputs inputs fonts values =
  others == Map.fromList (map inputValue inputs) && recordedFonts `Map.isSubmapOf` Map.fromList (map inputValue fonts)
  where
    (recordedFonts, others) = Map.partitionWithKey (\name _ -> "font:" `T.isPrefixOf` name) (pvInputs values)

-- | The recorded pages of the sheets that the book still has.
sheetsOf :: Map Text FileId -> PageValues -> [SheetPages]
sheetsOf files values = [SheetPages fid first top count | (path, SheetRecord first top count) <- pvSheets values, Just fid <- [Map.lookup path files]]

{- | The numbers of the book that the file has (root ADR 0872), when the book
was read by the publication given: another edition has other numbers (root
ADR 0848).
-}
recordedNumbering :: Maybe FilePath -> PageValues -> Maybe (Numbering Text)
recordedNumbering publication values = do
  Recorded by numbering <- pvNumbering values
  numbering <$ guard (by == (slashed <$> publication))

-- | A path with the separators of a manuscript's name.
slashed :: FilePath -> Text
slashed = T.map (\c -> if c == '\\' then '/' else c) . T.pack

{- | The places among the documents of a book, given by their paths, of those
laid out together with the one at a place ('sheetPlace'), before the book is
assembled (root ADR 0872).
-}
documentsTogether :: Maybe PageValues -> [Text] -> Int -> Set Int
documentsTogether values paths at = plDocuments (sheetPlace noPages {bpSheets = foldMap (sheetsOf files) values} (map (files Map.!) paths) at)
  where
    files = Map.fromList (zip paths (map FileId [0 ..]))

-- | Where a sheet is laid out in the book.
data SheetPlace = SheetPlace
  { -- | the places in the book of the documents laid out together
    plDocuments :: !(Set Int),
    -- | the page the first of them starts on
    plFirstPage :: !PageLabel,
    -- | whether the place is that of the last layout of the whole book
    plKnown :: !Bool
  }
  deriving stock (Eq, Show)

{- | The place of a sheet by the pages of the last layout of the whole book
(root ADR 0830): with the documents before it from the last that a break puts
at the top of a page, and with those after it up to the next one, since the
page breaks between are chosen together, when all of them have at most 30
pages. Otherwise it starts at the top of its
page alone, and its place is not known.
-}
sheetPlace :: BookPages -> [FileId] -> Int -> SheetPlace
sheetPlace pages documents at = case recorded =<< lookup at (zip [0 ..] documents) of
  Nothing -> SheetPlace (Set.singleton at) (maybe (PageLabel 1 1 Nothing 1) after previous) False
  Just sheet
    | length group == 1 || sum (map (maybe 0 spPages . recordAt) group) <= 30 -> SheetPlace (Set.fromList group) (maybe (spFirst sheet) spFirst (recordAt (firstOf group))) True
    | otherwise -> SheetPlace (Set.singleton at) (spFirst sheet) False
    where
      group = reverse (back (at - 1) (spStartsPage sheet)) <> [at] <> following (at + 1)
      following i = case recordAt i of
        Just s | not (spStartsPage s) -> i : following (i + 1)
        Nothing | i < length documents, not (null (following (i + 1))) -> i : following (i + 1)
        _ -> []
  where
    byFile = Map.fromList [(spFile s, s) | s <- bpSheets pages]
    recorded fid = Map.lookup fid byFile
    recordAt i = lookup i (zip [0 ..] documents) >>= recorded
    -- the documents before, the nearest first, up to the one that starts at the top of a page
    back i top
      | top || i < 0 = []
      | otherwise = i : back (i - 1) (maybe False spStartsPage (recordAt i))
    firstOf = Set.findMin . Set.fromList
    previous = case mapMaybe recordAt [at - 1, at - 2 .. 0] of
      s : _ -> Just s
      [] -> Nothing
    -- the page after the last of a sheet, for a sheet that the last layout did not have
    after s = (spFirst s) {plIndex = plIndex (spFirst s) + spPages s, plNumber = plNumber (spFirst s) + toInteger (spPages s)}

{- | The numbers of the book (root ADR 0872), by the names that root ADR 0872
gives them, and for a label the forms of its number and the place of the
mark of a note.
-}
numberingJson :: Maybe Text -> Numbering Text -> Json.Encoding
numberingJson publication n =
  Json.pairs $
    foldMap ("publication" Aeson..=) publication
      <> "chapters" Aeson..= nmChapters n
      <> Json.pair "labels" (Json.pairs (foldMap (\(name, l) -> Json.pair (Key.fromText name) (label l)) (Map.toAscList (nmLabels n))))
      <> "bibliographies" Aeson..= nmBibliographies n
      <> (if nmListed n then mempty else "listed" Aeson..= False)
      <> Json.pair "sheets" (Json.list sheet (nmSheets n))
  where
    label l =
      Json.pairs $
        "sheet" Aeson..= lnSheet l
          <> foldMap (Json.pair "number" . Json.pairs . written) (lnNumber l)
          <> foldMap (\(full, bare) -> "full" Aeson..= full <> "bare" Aeson..= bare) (lnForms l)
          <> "title" Aeson..= lnTitle l
          <> foldMap (("note" Aeson..=) . noteName) (lnNote l)
          <> foldMap ("mark" Aeson..=) (lnMark l)
    written = \case
      NumberValue v -> "value" Aeson..= v
      NumberText t -> "text" Aeson..= t
    sheet s =
      Json.pairs $
        "path" Aeson..= snSheet s
          <> Json.pair "before" (counters (snBefore s))
          <> "bibliography" Aeson..= snBibliography s
          <> Json.pair "headings" (Json.list heading (snHeadings s))
          <> foldMap ("master" Aeson..=) (snMaster s)
    heading h =
      Json.pairs $
        "level" Aeson..= hnLevel h
          <> foldMap ("numbers" Aeson..=) (hnNumbers h)
          <> foldMap ("number" Aeson..=) (hnNumber h)
          <> "title" Aeson..= hnTitle h
    -- a whole book has every count
    counters c =
      Json.pairs $
        "headings" Aeson..= coHeadings c
          <> foldMap ("unnumberedLevel" Aeson..=) (coUnnumbered c)
          <> foldMap ("chapter" Aeson..=) (coChapter c)
          <> "figure" Aeson..= coFigure c
          <> "listing" Aeson..= coListing c
          <> "table" Aeson..= coTable c
          <> "theorems" Aeson..= coTheorems c
          <> "math" Aeson..= coMath c
          <> "footnote" Aeson..= coFootnote c
          <> "sidenote" Aeson..= coSidenote c
          <> "endnote" Aeson..= coEndnote c

noteName :: NoteChannelKind -> Text
noteName = \case
  FootnoteChannel -> "footnote"
  SidenoteChannel -> "sidenote"
  EndnoteChannel -> "endnote"

numberingOf :: Aeson.Value -> Parser Recorded
numberingOf = Aeson.withObject "numbering" $ \o ->
  Recorded
    <$> o Aeson..:? "publication"
    <*> ( Numbering
            <$> o Aeson..: "chapters"
            <*> (o Aeson..: "labels" >>= traverse label)
            <*> o Aeson..: "bibliographies"
            <*> o Aeson..:? "listed" Aeson..!= True
            <*> (o Aeson..: "sheets" >>= traverse sheet)
        )
  where
    label = Aeson.withObject "label" $ \o ->
      LabelNumber
        <$> o Aeson..: "sheet"
        <*> (o Aeson..:? "number" >>= traverse written)
        <*> (liftA2 (,) <$> o Aeson..:? "full" <*> o Aeson..:? "bare")
        <*> o Aeson..: "title"
        <*> (o Aeson..:? "note" >>= traverse noteNamed)
        <*> o Aeson..:? "mark"
    written = Aeson.withObject "number" $ \o ->
      (NumberValue <$> o Aeson..: "value") <|> (NumberText <$> o Aeson..: "text")
    noteNamed name = maybe (fail "note") pure (lookup (name :: Text) [(noteName k, k) | k <- [FootnoteChannel, SidenoteChannel, EndnoteChannel]])
    sheet = Aeson.withObject "sheet" $ \o ->
      SheetNumbering
        <$> o Aeson..: "path"
        <*> (o Aeson..: "before" >>= counters)
        <*> o Aeson..: "bibliography"
        <*> (o Aeson..: "headings" >>= traverse heading)
        <*> o Aeson..:? "master"
    heading = Aeson.withObject "heading" $ \o ->
      HeadingNumber <$> o Aeson..: "level" <*> o Aeson..:? "numbers" <*> o Aeson..:? "number" <*> o Aeson..: "title"
    counters = Aeson.withObject "before" $ \o ->
      Counters . map Just
        <$> o Aeson..: "headings"
        <*> o Aeson..:? "unnumberedLevel"
        <*> (fmap Just <$> o Aeson..:? "chapter")
        <*> count o "figure"
        <*> count o "listing"
        <*> count o "table"
        <*> (Map.map Just <$> o Aeson..: "theorems")
        -- a counter that the book has not counted yet
        <*> pure (Just 0)
        <*> count o "math"
        <*> count o "footnote"
        <*> count o "sidenote"
        <*> count o "endnote"
    count o key = Just <$> o Aeson..: key
