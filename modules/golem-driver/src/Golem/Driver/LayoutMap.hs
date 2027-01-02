{- | layout-map.json, the source map that @golem build --source-map@ writes
next to the PDF (root ADR 0663): the inputs of the build, each page with
its boxes, its writing mode, the rectangles of its columns and its folds
(root ADR 0797), and the runs of the drawn clusters. UTF-8 JSON with the keys of every object in
the ascending order of their UTF-8 bytes, without spaces and without a
newline at the end; the lengths are integers, the coordinates of the PDF
times 65536.
-}
module Golem.Driver.LayoutMap
  ( layoutMapJsonReusing,
    MapKept,
  )
where

import Control.Monad (join)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (Builder)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.List (intersperse, mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Unsafe qualified as TU
import GHC.Conc (pseq)
import Golem.Length (Sp (..))
import Golem.Pdf.Marks (Folds (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer (parPages)
import Golem.Preflight.PageRuns (pageRuns, runCount)
import Golem.Preflight.View (PageFrame (..), RunRole (..), SourceRun (..))
import Golem.Syntax (FileId, LineCol (..), SrcSpan (..), jsonString, mkLineIndex, offsetToUtf16LineCol)
import Golem.Syntax.Reuse (Reuse (..), stateAfter, stateBefore)
import Golem.Syntax.SameKey (sameKey)
import Golem.Syntax.Sha256 (sha256)
import Golem.Unicode.Grapheme (graphemeClusters)

{- | What a map leaves for the next of the same book (root ADR 0896): the
inputs with their hashes, the manuscripts, and the pages by their places.
-}
data MapKept = MapKept !(Map Text (ByteString, ByteString)) !(Map FileId (Text, Text)) !(Map Int PageKept)

-- | A page of a map with the farthest byte that it reads of each manuscript.
data PageKept = PageKept !PageFrame !(Map FileId Int) !PagePart

{- | What a page writes, but the numbers that go on from the pages before it:
how many lines of the body it has, its runs, and of each column the place
of its first run among those of the page with where that starts.
-}
data PagePart = PagePart !Int ![RunPart] ![(Maybe Int, Maybe Builder)]

-- | A run as it is written before its id, its line of the body among those of the page, and from its rectangle on.
data RunPart = RunPart !Builder !(Maybe Int) !Builder

{- | The map of a PDF: its mode (@final@, or @galley@ for the galley, root
ADR 0662), its bytes, the inputs as logical names and their
contents, the manuscripts by their files with their names and texts, and
the frames of its pages with their runs. The runs are numbered from 0 in
the order of the pages and in the reading order of each page; the lines
with a run of the body are numbered from 0 in the order of their first
such runs. The hashes and the parts of the pages and of the runs are made
on several capabilities; the bytes do not depend on how many there are.

A page is taken from the
state when its frame is the same and every manuscript it reads is the same
as far as it reads it: the places in the source are written from no more of
the text.
-}
layoutMapJsonReusing :: Reuse MapKept -> Text -> ByteString -> [(Text, ByteString)] -> Map FileId (Text, Text) -> [PageFrame] -> (ByteString, Maybe MapKept)
layoutMapJsonReusing reuse mode pdf inputs manuscripts frames =
  ( -- what every part reads is made once, before the parts; the hash of the PDF is the last, as it may still have to be made
    names
      `pseq` indexes
      `pseq` parPages (map (snd . snd) hashed <> runParts <> pageParts <> [pdfHash])
      `pseq` BL.toStrict . B.toLazyByteString
      $ object
        [ ("inputs", array [object [("name", text name), ("sha256", hex h)] | (name, (_, h)) <- hashed]),
          ("mode", text mode),
          ("pages", joined pageParts),
          ("pdfSha256", hex pdfHash),
          ("runs", joined runParts),
          ("version", B.intDec 1)
        ],
    after <$ stateAfter reuse ()
  )
  where
    pdfHash = sha256 pdf
    (hashesBefore, manuscriptsBefore, pagesBefore) = case stateBefore reuse of
      Just (MapKept hashes texts pages) -> (hashes, texts, pages)
      Nothing -> (Map.empty, Map.empty, Map.empty)
    after = foldr (seq . evaluated) () keptPages `seq` MapKept (Map.fromList hashed) manuscripts (Map.fromList (zip [1 ..] keptPages))
    evaluated (PageKept _ _ (PagePart _ runs columns)) = foldr (\(RunPart _ line _) -> seq (maybe () (`seq` ()) line)) (foldr (\(at, _) -> seq (maybe () (`seq` ()) at)) () columns) runs
    hashed =
      [ (name, case Map.lookup name hashesBefore of Just (old, h) | old == content -> (old, h); _ -> (content, sha256 content))
      | (name, content) <- sortOn (TE.encodeUtf8 . fst) inputs
      ]
    -- how far each manuscript of the map before is the same, when it has the same name; no end when it is the same whole
    agreed = Map.mapMaybe id (Map.intersectionWith agreement manuscriptsBefore manuscripts)
    agreement (oldName, old) (name, now)
      | oldName /= name = Nothing
      | old == now = Just maxBound
      | otherwise = Just (maybe 0 (\(common, _, _) -> TU.lengthWord8 common) (T.commonPrefixes old now))
    -- the character at the farthest byte tells whether a grapheme cluster starts there
    reads' file far = maybe False (\same -> same == maxBound || far + 4 <= same) (Map.lookup file agreed)
    parts :: [PartOf]
    parts = case reuse of
      FromScratch -> parPages (map (ByReader . bodyLines) frames)
      Resident _ -> [Written part | PageKept _ _ part <- keptPages]
    -- the runs of a page that no state keeps are made from its arrays for each reader, so that those of the whole book never live together
    partOf (NumberedPage f _ _ _ part) = case part of
      Written written' -> written'
      ByReader ls -> pagePart f ls
    keptPages = parPages (zipWith keep [1 ..] frames)
    keep i frame = case Map.lookup i pagesBefore of
      Just old@(PageKept earlier far _) | sameKey earlier frame, and (Map.elems (Map.mapWithKey reads' far)) -> old
      _ -> PageKept frame (reach frame) (written (pagePart frame (bodyLines frame)))
    reach frame = Map.fromListWith max [(spanFile sp, max (spanStart sp) (spanEnd sp)) | r <- pageRuns (pfRuns frame), sp <- srSources r <> foldMap pure (srFirst r)]
    -- a part that stays is written once, and does not hold what it was written from
    written (PagePart lineCount runs columns) = PagePart lineCount (evaluatedList [RunPart (bytes a) line (bytes b) | RunPart a line b <- runs]) (evaluatedList [(at, bytes <$> opening) | (at, opening) <- columns])
    evaluatedList xs = foldr seq () xs `seq` xs
    bytes b = let whole = BL.toStrict (B.toLazyByteString b) in whole `seq` B.byteString whole
    -- the elements of the two arrays, a few pages at a time, with commas between them
    runParts = [chunk [run n i firstLine r | p@(NumberedPage _ n first firstLine _) <- ps, let PagePart _ rs _ = partOf p, (i, r) <- zip [first ..] rs] | ps <- chunksOf pagesInPart numbered]
    pageParts = [chunk (map page ps) | ps <- chunksOf pagesInPart numbered]
    chunk = BL.toStrict . B.toLazyByteString . commas
    -- a part of pages without a run is empty
    joined = array . map B.byteString . filter (not . BS.null)
    -- each page with the ids of its first run and of its first line, numbered on from those of the pages before it
    numbered = snd (mapAccumL numberPage (0, 0) (zip [1 ..] (zip frames parts)))
    numberPage (first, firstLine) (n, (f, part)) =
      ((first + runCount (pfRuns f), firstLine + linesIn part), NumberedPage f n first firstLine part)
    linesIn = \case
      Written (PagePart lineCount _ _) -> lineCount
      ByReader (BodyLines lineCount _) -> lineCount
    -- the lines of a page with a run of the body, in the order of their first such runs
    bodyLines f = uncurry BodyLines (foldl' numberLine (0, IntMap.empty) [srLine r | r <- pageRuns (pfRuns f), srRole r == RoleBody])
    pagePart f (BodyLines lineCount lineIds) =
      let rs = pageRuns (pfRuns f)
          firsts = [firstRun c rs | c <- [1 .. length (pfColumns f)]]
       in PagePart lineCount [RunPart (before r) (if srRole r == RoleBody then IntMap.lookup (srLine r) lineIds else Nothing) (rest r) | r <- rs] [(fst <$> first, start <$> (first >>= startOf . snd)) | first <- firsts]
    numberLine (!count, !ids) line
      | IntMap.member line ids = (count, ids)
      | otherwise = (count + 1 :: Int, IntMap.insert line count ids)
    page p@(NumberedPage f _ first _ _) =
      let PagePart _ _ columns = partOf p
       in object $
            [ ("columnRects", array (map rect (pfColumns f))),
              ("firstRunByColumn", array (map (maybe nullValue (B.intDec . (first +)) . fst) columns))
            ]
              -- only with panels or folds (root ADR 0797)
              <> [("folds", object [("x", sps xs), ("y", sps ys)]) | Just (Folds xs ys) <- [pfFolds f]]
              <> [ ("mediaBox", rect (pfMediaBox f)),
                   ("pageStart", fromMaybe nullValue (join (listToMaybe [s | (Just _, s) <- columns]))),
                   ("starts", array (map (fromMaybe nullValue . snd) columns)),
                   ("trimBox", rect (pfTrimBox f)),
                   ("writingMode", text (if pfVertical f then "vertical" else "horizontal"))
                 ]
    {- the first run of the body with a place in a manuscript on the first
    line of a column that has one, with its place among the runs of the page -}
    firstRun c rs = listToMaybe [r | r <- zip [0 ..] rs, srColumn (snd r) == Just c, srRole (snd r) == RoleBody, not (null (srSources (snd r)))]
    -- the place before the grapheme cluster of the first character of a run, when that is known
    startOf r = do
      sp <- srFirst r
      name <- Map.lookup (spanFile sp) names
      b <- IntSet.lookupLE (spanStart sp) =<< Map.lookup (spanFile sp) boundaries
      pure (name, position (spanFile sp) b)
    start (name, p) = object [("file", B.byteString name), ("position", p)]
    -- a run is an object of these keys in this order; the numbers that go on from the pages before are between the two parts
    run n i firstLine (RunPart ahead line behind) =
      ahead <> B.intDec i <> B.string7 ",\"lineId\":" <> maybe nullValue (B.intDec . (firstLine +)) line <> B.string7 ",\"page\":" <> B.intDec n <> behind
    before r = B.string7 "{\"column\":" <> maybe nullValue B.intDec (srColumn r) <> B.string7 ",\"id\":"
    rest r =
      B.char7 ','
        <> members
          [ ("rect", rect (srRect r)),
            ("role", text (roleName (srRole r))),
            ("sources", array [object [("end", position (spanFile sp) (spanEnd sp)), ("file", B.byteString name), ("start", position (spanFile sp) (spanStart sp))] | sp <- srSources r, Just name <- [Map.lookup (spanFile sp) names]])
          ]
        <> B.char7 '}'
    roleName = \case
      RoleBody -> "body"
      RoleRuby -> "ruby"
      RoleCopy -> "copy"
      RoleGenerated -> "generated"
    -- the names of the manuscripts as JSON, encoded once: every run has them
    names = Map.map (TE.encodeUtf8 . jsonString . fst) manuscripts
    indexes = Map.map (mkLineIndex . snd) manuscripts
    -- the byte offsets of the starts of the grapheme clusters of each manuscript
    boundaries = Map.map (\(_, t) -> IntSet.fromList (scanl (+) 0 (map (BS.length . TE.encodeUtf8) (graphemeClusters t)))) manuscripts
    position fid b =
      let LineCol l c = maybe (LineCol 0 0) (`offsetToUtf16LineCol` b) (Map.lookup fid indexes)
       in object [("byte", B.intDec b), ("column", B.intDec c), ("line", B.intDec l)]
    nullValue = B.string7 "null"
    rect (Rect x y w h) = sps [x, y, x + w, y + h]
    sps = array . map (B.integerDec . unSp)
    text = B.byteString . TE.encodeUtf8 . jsonString
    hex bs = B.char7 '"' <> B.byteStringHex bs <> B.char7 '"'
    -- the keys are written as they are: ASCII without a character that JSON escapes
    object fs = B.char7 '{' <> members fs <> B.char7 '}'
    members fs = mconcat (intersperse (B.char7 ',') [B.char7 '"' <> B.byteString k <> B.string7 "\":" <> v | (k, v) <- fs])
    array vs = B.char7 '[' <> commas vs <> B.char7 ']'
    commas = mconcat . intersperse (B.char7 ',')

-- | The pages in a part, few enough that the parts of a book of a hundred pages keep every capability busy.
pagesInPart :: Int
pagesInPart = 8

chunksOf :: Int -> [a] -> [[a]]
chunksOf n xs = case splitAt n xs of
  ([], _) -> []
  (a, b) -> a : chunksOf n b

-- | A page with its number, the ids of its first run and of its first line, and where what it writes is from.
data NumberedPage = NumberedPage !PageFrame !Int !Int !Int !PartOf

-- | What a page writes: as it is kept, or made again for each reader from the numbers of its lines.
data PartOf = Written !PagePart | ByReader !BodyLines

-- | How many lines of a page have a run of the body, and the place of each among them.
data BodyLines = BodyLines !Int !(IntMap.IntMap Int)
