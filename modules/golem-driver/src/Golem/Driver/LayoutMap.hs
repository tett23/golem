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
import GHC.Conc (pseq)
import Golem.Length (Sp (..))
import Golem.Pdf.Marks (Folds (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer (parPages)
import Golem.Preflight.PageRuns (pageRuns, runCount)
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
such runs. The hashes and the parts of the pages and of the runs are made
on several capabilities; the bytes do not depend on how many there are.
-}
layoutMapJsonWith :: Text -> ByteString -> [(Text, ByteString)] -> Map FileId (Text, Text) -> [PageFrame] -> ByteString
layoutMapJsonWith mode pdf inputs manuscripts frames =
  -- what every part reads is made once, before the parts; the hash of the PDF is the last, as it may still have to be made
  names `pseq`
    indexes `pseq`
      parPages (map snd hashed <> runParts <> pageParts <> [pdfHash]) `pseq`
        BL.toStrict . B.toLazyByteString $
          object
            [ ("inputs", array [object [("name", text name), ("sha256", hex h)] | (name, h) <- hashed]),
              ("mode", text mode),
              ("pages", joined pageParts),
              ("pdfSha256", hex pdfHash),
              ("runs", joined runParts),
              ("version", B.intDec 1)
            ]
  where
    pdfHash = sha256 pdf
    hashed = [(name, sha256 content) | (name, content) <- sortOn (TE.encodeUtf8 . fst) inputs]
    -- the elements of the two arrays, a few pages at a time, with commas between them
    runParts = [part [run r | p <- ps, r <- runsOn p] | ps <- chunksOf pagesInPart numbered]
    pageParts = [part (map page ps) | ps <- chunksOf pagesInPart numbered]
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
    run (Numbered i n lineId r) =
      object
        [ ("column", maybe nullValue B.intDec (srColumn r)),
          ("id", B.intDec i),
          ("lineId", maybe nullValue B.intDec lineId),
          ("page", B.intDec n),
          ("rect", rect (srRect r)),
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
