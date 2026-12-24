{- | layout-map.json, the source map that @golem build --source-map@ writes
next to the PDF (root ADR 0663): the inputs of the build, each page with
its boxes, its writing mode, the rectangles of its columns and its folds
(root ADR 0797), and the runs of the drawn clusters. UTF-8 JSON with the keys of every object in
the ascending order of their UTF-8 bytes, without spaces and without a
newline at the end; the lengths are integers, the coordinates of the PDF
times 65536.
-}
module Golem.Driver.LayoutMap
  ( layoutMapJson,
    layoutMapJsonWith,
  )
where

import Control.Monad (join)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Containers.ListUtils (nubOrd)
import Data.IntSet qualified as IntSet
import Data.List (intersperse, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Length (Sp (..))
import Golem.Pdf.Marks (Folds (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.View (PageFrame (..), RunRole (..), SourceRun (..))
import Golem.Syntax (FileId, LineCol (..), SrcSpan (..), jsonString, mkLineIndex, offsetToUtf16LineCol)
import Golem.Syntax.Sha256 (sha256)
import Golem.Unicode.Grapheme (graphemeClusters)

{- | The map of a PDF: its bytes, the inputs as logical names and their
contents, the manuscripts by their files with their names and texts, and
the frames of its pages with their runs. The runs are numbered from 0 in
the order of the pages and in the reading order of each page; the lines
with a run of the body are numbered from 0 in the order of their first
such runs.
-}
layoutMapJson :: ByteString -> [(Text, ByteString)] -> Map FileId (Text, Text) -> [PageFrame] -> ByteString
layoutMapJson = layoutMapJsonWith "final"

-- | 'layoutMapJson' of a mode: @final@, or @galley@ for the galley (root ADR 0662).
layoutMapJsonWith :: Text -> ByteString -> [(Text, ByteString)] -> Map FileId (Text, Text) -> [PageFrame] -> ByteString
layoutMapJsonWith mode pdf inputs manuscripts frames =
  BL.toStrict . B.toLazyByteString $
    object
      [ ("inputs", array [object [("name", text name), ("sha256", hex (sha256 content))] | (name, content) <- sortOn (TE.encodeUtf8 . fst) inputs]),
        ("mode", text mode),
        ("pages", array (map page numbered)),
        ("pdfSha256", hex (sha256 pdf)),
        ("runs", array [run r | (_, rs) <- numbered, r <- rs]),
        ("version", B.intDec 1)
      ]
  where
    -- the runs of each page, each with its id and page
    flat = [(n, r) | (n, f) <- zip [1 :: Int ..] frames, r <- pfRuns f]
    lineIds = Map.fromList (zip (nubOrd [(n, srLine r) | (n, r) <- flat, srRole r == RoleBody]) [0 :: Int ..])
    runsOfPage = Map.fromAscListWith (flip (<>)) [(n, [Numbered i n (if srRole r == RoleBody then Map.lookup (n, srLine r) lineIds else Nothing) r]) | (i, (n, r)) <- zip [0 :: Int ..] flat]
    numbered = [(f, Map.findWithDefault [] n runsOfPage) | (n, f) <- zip [1 ..] frames]
    page (f, rs) =
      let firsts = [firstRun c rs | c <- [1 .. length (pfColumns f)]]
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
      (name, _) <- Map.lookup (spanFile sp) manuscripts
      b <- IntSet.lookupLE (spanStart sp) =<< Map.lookup (spanFile sp) boundaries
      pure (name, position (spanFile sp) b)
    start (name, p) = object [("file", text name), ("position", p)]
    run (Numbered i n lineId r) =
      object
        [ ("column", maybe nullValue B.intDec (srColumn r)),
          ("id", B.intDec i),
          ("lineId", maybe nullValue B.intDec lineId),
          ("page", B.intDec n),
          ("rect", rect (srRect r)),
          ("role", text (roleName (srRole r))),
          ("sources", array [object [("end", position (spanFile sp) (spanEnd sp)), ("file", text name), ("start", position (spanFile sp) (spanStart sp))] | sp <- srSources r, Just (name, _) <- [Map.lookup (spanFile sp) manuscripts]])
        ]
    roleName = \case
      RoleBody -> "body"
      RoleRuby -> "ruby"
      RoleCopy -> "copy"
      RoleGenerated -> "generated"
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
    object fs = B.char7 '{' <> mconcat (intersperse (B.char7 ',') [text k <> B.char7 ':' <> v | (k, v) <- fs]) <> B.char7 '}'
    array vs = B.char7 '[' <> mconcat (intersperse (B.char7 ',') vs) <> B.char7 ']'

-- | A run with its id, its page and its line id.
data Numbered = Numbered
  { nId :: !Int,
    _nPage :: !Int,
    _nLine :: !(Maybe Int),
    nRun :: !SourceRun
  }
