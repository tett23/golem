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
import Data.List (intersperse, mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import GHC.Conc (par)
import Golem.Length (Sp (..))
import Golem.Pdf.Marks (Folds (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.PageRuns (bodyLines, pageRuns, runCount)
import Golem.Preflight.View (PageFrame (..), RunRole (..), SourceRun (..))
import Golem.Syntax (FileId, LineCol (..), SrcSpan (..), jsonString, mkLineIndex, offsetToUtf16LineCol)
import Golem.Syntax.Sha256 (sha256)
import Golem.Unicode.Grapheme (graphemeClusters)

{- | The map of a PDF: its mode (@final@, or @galley@ for the galley, root
ADR 0662), its bytes, the inputs as logical names and their
contents, the manuscripts by their files with their names and texts, and
the frames of its pages with their runs. The runs are numbered from 0 in
the order of the pages and in the reading order of each page; the lines
with a run of the body are numbered from 0 in the order of their first
such runs. The bytes come as the parts of the runs are made, so that a
writer keeps none of them.
-}
layoutMapJsonWith :: Text -> ByteString -> [(Text, ByteString)] -> Map FileId (Text, Text) -> [PageFrame] -> BL.ByteString
layoutMapJsonWith mode pdf inputs manuscripts frames =
  -- the parts that need no PDF first, then its hash: each a spark
  foldr par () (map snd hashed) `seq`
    foldr par () runParts `seq`
      foldr par () pageParts `seq`
        B.toLazyByteString $
          object
            [ ("inputs", array [object [("name", text name), ("sha256", hex h)] | (name, h) <- hashed]),
              ("mode", text mode),
              ("pages", array (map B.byteString (filter (not . BS.null) pageParts))),
              ("pdfSha256", hex (sha256 pdf)),
              ("runs", array (map B.byteString (filter (not . BS.null) runParts))),
              ("version", B.intDec 1)
            ]
  where
    hashed = [(name, sha256 content) | (name, content) <- sortOn (TE.encodeUtf8 . fst) inputs]
    -- the elements of the arrays of a few pages at a time, joined by commas
    parts = chunksOf 8 numbered
    joined = BL.toStrict . B.toLazyByteString . mconcat . intersperse (B.char7 ',')
    runParts = [joined (snd (mapAccumL run Nothing (concatMap runsOn ps))) | ps <- parts]
    pageParts = [joined (map page ps) | ps <- parts]
    chunksOf n xs = case splitAt n xs of
      ([], _) -> []
      (a, b) -> a : chunksOf n b
    -- each page with the ids of its first run and of its lines, numbered on from those of the pages before it
    numbered = snd (mapAccumL numberPage (0, 0) (zip [1 ..] (zip frames lineOrder)))
    numberPage (first, firstLine) (n, (f, ls)) =
      ((first + runCount (pfRuns f), firstLine + length ls), NumberedPage f n first (IntMap.fromList (zip ls [firstLine ..])))
    -- the lines of each page with a run of the body, in the order of their first such runs
    lineOrder = map (nubInt . bodyLines . pfRuns) frames
    nubInt = go IntSet.empty
      where
        go _ [] = []
        go seen (x : xs) | IntSet.member x seen = go seen xs
        go seen (x : xs) = x : go (IntSet.insert x seen) xs
    -- the runs of a page, made from its arrays for each reader
    runsOn (NumberedPage f n first lineIds) =
      [Numbered i n (if srRole r == RoleBody then IntMap.lookup (srLine r) lineIds else Nothing) r | (i, r) <- zip [first ..] (pageRuns (pfRuns f))]
    page p@(NumberedPage f _ _ _) =
      let firsts = [firstRun c (runsOn p) | c <- [1 .. length (pfColumns f)]]
          starts = map (>>= startOf) firsts
       in object $
            [ ("columnRects", array (map rect (pfColumns f))),
              ("firstRunByColumn", array (map (maybe nullValue (B.intDec . nId)) firsts))
            ]
              -- only with panels or folds (root ADR 0797)
              <> [("folds", object [("x", sps xs), ("y", sps ys)]) | Just (Folds xs ys) <- [pfFolds f]]
              <> [ ("mediaBox", rect (pfMediaBox f)),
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
    -- a run, from the last place found in the runs before it to that of its own
    run at (Numbered i n lineId r) =
      ( at',
        object
          [ ("column", maybe nullValue B.intDec (srColumn r)),
            ("id", B.intDec i),
            ("lineId", maybe nullValue B.intDec lineId),
            ("page", B.intDec n),
            ("rect", rect (srRect r)),
            ("role", text (roleName (srRole r))),
            ("sources", array sources)
          ]
      )
      where
        (at', sources) = mapAccumL source at [(sp, name) | sp <- srSources r, Just name <- [Map.lookup (spanFile sp) names]]
    source at (sp, name) =
      let start' = placeFrom at (spanFile sp) (spanStart sp)
          end = placeFrom (Just start') (spanFile sp) (spanEnd sp)
       in (Just end, object [("end", positionOf end), ("file", B.byteString name), ("start", positionOf start')])
    roleName = \case
      RoleBody -> "body"
      RoleRuby -> "ruby"
      RoleCopy -> "copy"
      RoleGenerated -> "generated"
    -- the names of the manuscripts as JSON, encoded once: every run has them
    names = Map.map (TE.encodeUtf8 . jsonString . fst) manuscripts
    indexes = Map.map (\(_, t) -> (mkLineIndex t, TE.encodeUtf8 t)) manuscripts
    -- the byte offsets of the starts of the grapheme clusters of each manuscript
    boundaries = Map.map (\(_, t) -> IntSet.fromList (scanl (+) 0 (map (BS.length . TE.encodeUtf8) (graphemeClusters t)))) manuscripts
    position fid b = positionOf (placeFrom Nothing fid b)
    positionOf (Place _ b l c) = object [("byte", B.intDec b), ("column", B.intDec c), ("line", B.intDec l)]
    {- the line and the column of a place: on from the last one when it is a
    little after it in its file, and from the start of its line otherwise -}
    placeFrom at fid b = case Map.lookup fid indexes of
      Nothing -> Place fid b 0 0
      Just (index, bytes)
        | Just (Place file b0 l c) <- at, file == fid, b0 <= b, b - b0 <= 256 -> BS.foldl' step (Place fid b l c) (BS.take (b - b0) (BS.drop b0 bytes))
        | otherwise -> let LineCol l c = offsetToUtf16LineCol index b in Place fid b l c
    step (Place fid b l c) byte
      | byte == 10 = Place fid b (l + 1) 0
      | byte >= 0x80 && byte < 0xC0 = Place fid b l c
      | byte >= 0xF0 = Place fid b l (c + 2)
      | otherwise = Place fid b l (c + 1)
    nullValue = B.string7 "null"
    rect (Rect x y w h) = sps [x, y, x + w, y + h]
    sps = array . map (B.integerDec . unSp)
    text = B.byteString . TE.encodeUtf8 . jsonString
    hex bs = B.char7 '"' <> B.byteStringHex bs <> B.char7 '"'
    -- the keys are written as they are: ASCII without a character that JSON escapes
    object fs = B.char7 '{' <> mconcat (intersperse (B.char7 ',') [B.char7 '"' <> B.byteString k <> B.string7 "\":" <> v | (k, v) <- fs]) <> B.char7 '}'
    array vs = B.char7 '[' <> mconcat (intersperse (B.char7 ',') vs) <> B.char7 ']'

-- | A byte of a file with its line and its column in UTF-16 units, both from 0.
data Place = Place !FileId !Int !Int !Int

-- | A run with its id, its page and its line id.
data Numbered = Numbered
  { nId :: !Int,
    _nPage :: !Int,
    _nLine :: !(Maybe Int),
    nRun :: !SourceRun
  }

-- | A page with its number, the id of its first run and the ids of its lines.
data NumberedPage = NumberedPage !PageFrame !Int !Int !(IntMap Int)
