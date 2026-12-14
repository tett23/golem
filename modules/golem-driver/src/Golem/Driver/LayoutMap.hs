{- | layout-map.json, the source map that @golem build --source-map@ writes
next to the PDF (root ADR 0663): the inputs of the build, each page with
its boxes, its writing mode and the rectangles of its columns, and the
runs of the drawn clusters. UTF-8 JSON with the keys of every object in
the ascending order of their UTF-8 bytes, without spaces and without a
newline at the end; the lengths are integers, the coordinates of the PDF
times 65536.
-}
module Golem.Driver.LayoutMap
  ( layoutMapJson,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.List (intersperse, sortOn)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Length (Sp (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.View (PageFrame (..))
import Golem.Syntax (jsonString)
import Golem.Syntax.Sha256 (sha256)

{- | The map of a PDF: its bytes, the inputs as logical names and their
contents, and the frames of its pages. The runs and the starts of the
columns are not recorded yet: the runs are empty and each column has no
first run and no start.
-}
layoutMapJson :: ByteString -> [(Text, ByteString)] -> [PageFrame] -> ByteString
layoutMapJson pdf inputs frames =
  BL.toStrict . B.toLazyByteString $
    object
      [ ("inputs", array [object [("name", text name), ("sha256", hex (sha256 content))] | (name, content) <- sortOn (TE.encodeUtf8 . fst) inputs]),
        ("mode", text "final"),
        ("pages", array (map page frames)),
        ("pdfSha256", hex (sha256 pdf)),
        ("runs", array []),
        ("version", B.intDec 1)
      ]
  where
    page f =
      let nulls = array (map (const (B.string7 "null")) (pfColumns f))
       in object
            [ ("columnRects", array (map rect (pfColumns f))),
              ("firstRunByColumn", nulls),
              ("mediaBox", rect (pfMediaBox f)),
              ("pageStart", B.string7 "null"),
              ("starts", nulls),
              ("trimBox", rect (pfTrimBox f)),
              ("writingMode", text (if pfVertical f then "vertical" else "horizontal"))
            ]
    rect (Rect x y w h) = array (map (B.integerDec . unSp) [x, y, x + w, y + h])
    text = B.byteString . TE.encodeUtf8 . jsonString
    hex bs = B.char7 '"' <> B.byteStringHex bs <> B.char7 '"'
    object fs = B.char7 '{' <> mconcat (intersperse (B.char7 ',') [text k <> B.char7 ':' <> v | (k, v) <- fs]) <> B.char7 '}'
    array vs = B.char7 '[' <> mconcat (intersperse (B.char7 ',') vs) <> B.char7 ']'
