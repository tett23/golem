{- | layout-map.json, the source map that @golem build --source-map@ writes
next to the PDF (root ADR 0663): the inputs of the build, each page with
its boxes, its writing mode, the rectangles of its columns and its folds
(root ADR 0797), and the runs of the drawn clusters. UTF-8 JSON with the keys of every object in
the ascending order of their UTF-8 bytes, without spaces and without a
newline at the end; the lengths are integers, the coordinates of the PDF
times 65536.
-}
module Golem.Driver.LayoutMap
  ( layoutMapJsonWith,
  )
where

import Control.Monad (join)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.IORef (IORef, readIORef, writeIORef)
import Data.List (intersperse, mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import GHC.Conc (pseq)
import Golem.Length (Sp (..))
import Golem.Pdf.Marks (Folds (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer (parPages)
import Golem.Preflight.PageRuns (pageRuns, runCount, sharedRuns)
import Golem.Preflight.View (PageFrame (..), RunRole (..), SourceRun (..))
import Golem.Resident qualified as R
import Golem.Syntax (FileId, LineCol (..), SrcSpan (..), jsonString, mkLineIndex, offsetToUtf16LineCol)
import Golem.Syntax.Sha256 (sha256)
import Golem.Unicode.Grapheme (graphemeClusters)
import System.IO.Unsafe (unsafePerformIO)

{- | The map of a PDF: its mode (@final@, or @galley@ for the galley, root
ADR 0662), its bytes, the inputs as logical names and their
contents, the manuscripts by their files with their names and texts, and
the frames of its pages with their runs. The runs are numbered from 0 in
the order of the pages and in the reading order of each page; the lines
with a run of the body are numbered from 0 in the order of their first
such runs. The hashes and the parts of the pages and of the runs are made
on several capabilities; the bytes do not depend on how many there are.
-}
layoutMapJsonWith :: Text -> ByteString -> [(Text, ByteString)] -> Map FileId (Text, Text) -> [PageFrame] -> ByteString
layoutMapJsonWith mode pdf inputs manuscripts frames =
  -- what every part reads is made once, before the parts; the hash of the PDF is the last, as it may still have to be made
  names
    `pseq` indexes
    `pseq` parPages (map snd hashed <> runParts <> pageParts <> [pdfHash])
    `pseq` BL.toStrict . B.toLazyByteString
    $ object
      [ ("inputs", array [object [("name", text name), ("sha256", hex h)] | (name, h) <- hashed]),
        ("mode", text mode),
        ("pages", joined pageParts),
        ("pdfSha256", hex pdfHash),
        ("runs", joined runParts),
        ("version", B.intDec 1)
      ]
  where
    pdfHash = sha256 pdf
    hashed
      | resident = unsafePerformIO $ do
          before <- readIORef hashMemory
          let one (name, content) = case Map.lookup name before of
                Just (content', h) | content == content' -> (name, (content, h))
                _ -> (name, (content, sha256 content))
              made = map one (sortOn (TE.encodeUtf8 . fst) inputs)
          writeIORef hashMemory (Map.fromList made)
          pure [(name, h) | (name, (_, h)) <- made]
      | otherwise = [(name, sha256 content) | (name, content) <- sortOn (TE.encodeUtf8 . fst) inputs]
    -- the elements of the two arrays, a few pages at a time, with commas between them
    resident = unsafePerformIO (R.keeps R.PartMap)
    runParts
      | resident = [BL.toStrict (B.toLazyByteString (commas (concat [map (keptRun n first firstLine) (kmRuns k) | (NumberedPage _ n first _, firstLine, k) <- ps]))) | ps <- chunksOf pagesInPart keptPages]
      | otherwise = [part [run r | p <- ps, r <- runsOn p] | ps <- chunksOf pagesInPart numbered]
    pageParts
      | resident = [BL.toStrict (B.toLazyByteString (commas [filled first (kmPage k) | (NumberedPage _ _ first _, _, k) <- ps])) | ps <- chunksOf pagesInPart keptPages]
      | otherwise = [part (map page ps) | ps <- chunksOf pagesInPart numbered]
    {- of a resident process, each page as it was written but for the ids of
    its runs and lines and its number, which those before it move -}
    keptRun n first firstLine (KeptRun before i line after) =
      B.byteString before <> B.intDec (first + i) <> B.string7 ",\"lineId\":" <> maybe nullValue (B.intDec . (firstLine +)) line <> B.string7 ",\"page\":" <> B.intDec n <> B.byteString after
    filled first = mconcat . map (\(bytes, i) -> B.byteString bytes <> maybe mempty (B.intDec . (first +)) i)
    keptPages = [(p, firstLineOf p, k) | (p, k) <- zip numbered kept]
    firstLineOf (NumberedPage _ _ _ ids) = if IntMap.null ids then 0 else minimum (IntMap.elems ids)
    kept
      | resident = unsafePerformIO $ do
          before <- readIORef mapMemory
          let unmoved = case before of
                Just (_, texts) -> Map.intersectionWith agreement texts manuscripts
                Nothing -> Map.empty
              one p@(NumberedPage f n _ _) = case before >>= Map.lookup n . fst of
                Just k | sameFrame f (kmFrame k), all (reaches unmoved) (Map.toList (kmReach k)) -> (True, k)
                _ -> (False, keepPage p)
              made = parPages (map one numbered)
          R.count "mapPages" (length made)
          R.count "mapPagesKept" (length (filter fst made))
          writeIORef mapMemory (Just (Map.fromList [(n, k) | (NumberedPage _ n _ _, (_, k)) <- zip numbered made], manuscripts))
          pure (map snd made)
      | otherwise = []
    sameFrame a b = pfMediaBox a == pfMediaBox b && pfTrimBox a == pfTrimBox b && pfVertical a == pfVertical b && pfColumns a == pfColumns b && pfFolds a == pfFolds b && sharedRuns (pfRuns a) (pfRuns b)
    keepPage p@(NumberedPage f _ first ids) =
      let firstLine = firstLineOf p
          rs = runsOn p
          strict = BL.toStrict . B.toLazyByteString
          keptOf r@(Numbered i _ line _) = KeptRun (strict (runHead r)) (i - first) (subtract firstLine <$> line) (strict (runTail r))
          runs = map keptOf rs
          reach = Map.fromListWith max [(spanFile sp, max (spanEnd sp) (spanStart sp)) | r <- rs, sp <- maybe id (:) (srFirst (nRun r)) (srSources (nRun r))]
          holes = pagePieces p
       in foldr seq () runs `seq` foldr (\(b, i) z -> b `seq` maybe () (`seq` ()) i `seq` z) () holes `seq` reach `seq` IntMap.size ids `seq` KeptPage f runs holes reach
    -- of a page's object, the pieces with the id from the first of the page after each
    pagePieces p@(NumberedPage f _ first _) =
      let rs = runsOn p
          firsts = [firstRun c rs | c <- [1 .. length (pfColumns f)]]
          starts = map (>>= startOf) firsts
          strict = BL.toStrict . B.toLazyByteString
          ids = [maybe (strict nullValue, Nothing) (\run' -> ("", Just (nId run' - first))) found | found <- firsts]
          comma = (",", Nothing)
       in [(strict ("{\"columnRects\":" <> array (map rect (pfColumns f)) <> ",\"firstRunByColumn\":["), Nothing)]
            <> intersperse comma ids
            <> [(strict ("]" <> foldMap (\(Folds xs ys) -> ",\"folds\":" <> object [("x", sps xs), ("y", sps ys)]) (pfFolds f) <> "," <> B.byteString (BS.drop 1 (strict (object (pageTail f firsts starts))))), Nothing)]
    runHead (Numbered _ _ _ r) = "{\"column\":" <> maybe nullValue B.intDec (srColumn r) <> ",\"id\":"
    runTail r = "," <> B.byteString (BS.drop 1 (BL.toStrict (B.toLazyByteString (object (runEnd r)))))
    part = BL.toStrict . B.toLazyByteString . commas
    -- a part of pages without a run is empty
    joined = array . map B.byteString . filter (not . BS.null)
    -- each page with the ids of its first run and of its lines, numbered on from those of the pages before it
    numbered = snd (mapAccumL numberPage (0, 0) (zip [1 ..] (zip frames bodyLines)))
    numberPage (first, firstLine) (n, (f, ls)) =
      ((first + runCount (pfRuns f), firstLine + length ls), NumberedPage f n first (IntMap.fromList (zip ls [firstLine ..])))
    -- the lines of each page with a run of the body, in the order of their first such runs
    bodyLines = parPages (map (whole . nubInt . map srLine . filter ((== RoleBody) . srRole) . pageRuns . pfRuns) frames)
    whole xs = length xs `seq` xs
    nubInt = go IntSet.empty
      where
        go _ [] = []
        go seen (x : xs) | IntSet.member x seen = go seen xs
        go seen (x : xs) = x : go (IntSet.insert x seen) xs
    -- the runs of a page, made from its arrays for each reader
    runsOn (NumberedPage f n first lineIds) =
      [Numbered i n (if srRole r == RoleBody then IntMap.lookup (srLine r) lineIds else Nothing) r | (i, r) <- zip [first ..] (pageRuns (pfRuns f))]
    page p@(NumberedPage f _ _ _) =
      let rs = runsOn p
          firsts = [firstRun c rs | c <- [1 .. length (pfColumns f)]]
          starts = map (>>= startOf) firsts
       in object $
            [ ("columnRects", array (map rect (pfColumns f))),
              ("firstRunByColumn", array (map (maybe nullValue (B.intDec . nId)) firsts))
            ]
              -- only with panels or folds (root ADR 0797)
              <> [("folds", object [("x", sps xs), ("y", sps ys)]) | Just (Folds xs ys) <- [pfFolds f]]
              <> pageTail f firsts starts
    pageTail :: PageFrame -> [Maybe Numbered] -> [Maybe (ByteString, B.Builder)] -> [(ByteString, B.Builder)]
    pageTail f firsts starts =
      [ ("mediaBox", rect (pfMediaBox f)),
        ("pageStart", maybe nullValue start (join (listToMaybe [s | (Just _, s) <- zip firsts starts]))),
        ("starts", array (map (maybe nullValue start) starts)),
        ("trimBox", rect (pfTrimBox f)),
        ("writingMode", text (if pfVertical f then "vertical" else "horizontal"))
      ]
    {- the first run of the body with a place in a manuscript on the first
    line of a column that has one -}
    firstRun c rs = case [r | r <- rs, srColumn (nRun r) == Just c, srRole (nRun r) == RoleBody, not (null (srSources (nRun r)))] of
      r : _ -> Just r
      [] -> Nothing
    -- the place before the grapheme cluster of the first character of a run, when that is known
    startOf r = do
      sp <- srFirst (nRun r)
      name <- Map.lookup (spanFile sp) names
      b <- IntSet.lookupLE (spanStart sp) =<< Map.lookup (spanFile sp) boundaries
      pure (name, position (spanFile sp) b)
    start (name, p) = object [("file", B.byteString name), ("position", p)]
    run numberedRun@(Numbered i n lineId r) =
      object $
        [ ("column", maybe nullValue B.intDec (srColumn r)),
          ("id", B.intDec i),
          ("lineId", maybe nullValue B.intDec lineId),
          ("page", B.intDec n)
        ]
          <> runEnd numberedRun
    runEnd (Numbered _ _ _ r) =
      [ ("rect", rect (srRect r)),
        ("role", text (roleName (srRole r))),
        ("sources", array [object [("end", position (spanFile sp) (spanEnd sp)), ("file", B.byteString name), ("start", position (spanFile sp) (spanStart sp))] | sp <- srSources r, Just name <- [Map.lookup (spanFile sp) names]])
      ]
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
    object fs = B.char7 '{' <> mconcat (intersperse (B.char7 ',') [B.char7 '"' <> B.byteString k <> B.string7 "\":" <> v | (k, v) <- fs]) <> B.char7 '}'
    array vs = B.char7 '[' <> commas vs <> B.char7 ']'
    commas = mconcat . intersperse (B.char7 ',')

-- | The pages in a part, few enough that the parts of a book of a hundred pages keep every capability busy.
pagesInPart :: Int
pagesInPart = 8

chunksOf :: Int -> [a] -> [[a]]
chunksOf n xs = case splitAt n xs of
  ([], _) -> []
  (a, b) -> a : chunksOf n b

-- | A run with its id, its page and its line id.
data Numbered = Numbered
  { nId :: !Int,
    _nPage :: !Int,
    _nLine :: !(Maybe Int),
    nRun :: !SourceRun
  }

-- | A page with its number, the id of its first run and the ids of its lines.
data NumberedPage = NumberedPage !PageFrame !Int !Int !(IntMap Int)

-- | A run as written before its id, its id and its line from the first of the page, and what is written after the number of the page.
data KeptRun = KeptRun !ByteString !Int !(Maybe Int) !ByteString

-- | A page of the build before: its frame, its runs, its object, and how far it reads into each manuscript.
data KeptPage = KeptPage
  { kmFrame :: !PageFrame,
    kmRuns :: ![KeptRun],
    kmPage :: ![(ByteString, Maybe Int)],
    kmReach :: !(Map FileId Int)
  }

mapMemory :: IORef (Maybe (Map Int KeptPage, Map FileId (Text, Text)))
mapMemory = R.newMemory Nothing
{-# NOINLINE mapMemory #-}

hashMemory :: IORef (Map Text (ByteString, ByteString))
hashMemory = R.newMemory Map.empty
{-# NOINLINE hashMemory #-}

-- | Up to which byte two manuscripts agree: all of them, when they are equal.
agreement :: (Text, Text) -> (Text, Text) -> Int
agreement (name, a) (name', b)
  | name /= name' = 0
  | a == b = maxBound
  | otherwise = lineStart (go 0)
  where
    x = TE.encodeUtf8 a
    y = TE.encodeUtf8 b
    go i
      | i < BS.length x && i < BS.length y && BS.index x i == BS.index y i = go (i + 1)
      | otherwise = i
    -- a cluster may go on over the first difference, but not over the newline before it
    lineStart i = maybe 0 (+ 1) (BS.elemIndexEnd 10 (BS.take i x))

reaches :: Map FileId Int -> (FileId, Int) -> Bool
reaches unmoved (fid, to) = maybe False (>= to) (Map.lookup fid unmoved)
