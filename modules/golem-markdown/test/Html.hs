{- | An HTML renderer for the tree of "Golem.Markdown.Parse", written for the
tests only: it follows the HTML renderer of cmark 0.31 and of the GFM
extensions of cmark-gfm, so that the examples of the CommonMark 0.31.2
specification and of the GFM specification can be compared as they are
(root ADR 0607, テスト設計).
-}
module Html (renderHtml) where

import Data.ByteString qualified as BS
import Data.Char (chr, ord)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Golem.Markdown.Tree
import Numeric (showHex)

-- | The HTML of the blocks, as cmark renders a document.
renderHtml :: [Block] -> Text
renderHtml = T.concat . foldl (block False) [] . withoutNotes
  where
    withoutNotes = filter (\case FootnoteDef {} -> False; _ -> True)

-- | Appends a newline unless the output is empty or ends with one.
cr :: [Text] -> [Text]
cr acc = case reverse (filter (not . T.null) acc) of
  [] -> acc
  (t : _) | T.last t == '\n' -> acc
  _ -> acc <> ["\n"]

block :: Bool -> [Text] -> Block -> [Text]
block tight acc = \case
  Paragraph _ is
    | tight -> acc <> [inlines is]
    | otherwise -> cr acc <> ["<p>", inlines is, "</p>\n"]
  Heading _ n is -> let h = T.pack (show n) in cr acc <> ["<h" <> h <> ">", inlines is, "</h" <> h <> ">\n"]
  ThematicBreak _ -> cr acc <> ["<hr />\n"]
  CodeBlock _ info ls ->
    let open = case maybe [] T.words info of
          (w : _) -> "<pre><code class=\"language-" <> escape w <> "\">"
          [] -> "<pre><code>"
     in cr acc <> [open, escape (T.concat [l <> "\n" | (_, l) <- ls]), "</code></pre>\n"]
  HtmlBlock _ ls -> cr (cr acc <> [T.concat [l <> "\n" | (_, l) <- ls]])
  BlockQuote _ bs -> cr (foldl (block False) (cr acc <> ["<blockquote>\n"]) bs) <> ["</blockquote>\n"]
  List _ kind t items ->
    let open = case kind of
          Bullet _ -> "<ul>\n"
          Ordered 1 _ -> "<ol>\n"
          Ordered n _ -> "<ol start=\"" <> T.pack (show n) <> "\">\n"
        close = case kind of Bullet _ -> "</ul>\n"; Ordered _ _ -> "</ol>\n"
     in foldl (item t) (cr acc <> [open]) items <> [close]
  Table _ aligns header rows ->
    let cell tag a is = "<" <> tag <> attr a <> ">" <> inlines is <> "</" <> tag <> ">\n"
        attr = \case
          AlignNone -> ""
          AlignLeft -> " align=\"left\""
          AlignCenter -> " align=\"center\""
          AlignRight -> " align=\"right\""
        row tag cs = "<tr>\n" <> T.concat (zipWith (cell tag) aligns cs) <> "</tr>\n"
        body
          | null rows = ""
          | otherwise = "<tbody>\n" <> T.concat (map (row "td") rows) <> "</tbody>\n"
     in cr acc <> ["<table>\n<thead>\n", row "th" header, "</thead>\n", body, "</table>\n"]
  FootnoteDef {} -> acc

item :: Bool -> [Text] -> Item -> [Text]
item tight acc (Item _ task bs) =
  let box = case task of
        Nothing -> []
        Just False -> ["<input disabled=\"\" type=\"checkbox\"> "]
        Just True -> ["<input checked=\"\" disabled=\"\" type=\"checkbox\"> "]
   in foldl (block tight) (cr acc <> ["<li>"] <> box) bs <> ["</li>\n"]

inlines :: [Inline] -> Text
inlines = T.concat . map inline

inline :: Inline -> Text
inline = \case
  Str t -> escape t
  SoftBreak -> "\n"
  HardBreak -> "<br />\n"
  CodeSpan t -> "<code>" <> escape t <> "</code>"
  Emph is -> "<em>" <> inlines is <> "</em>"
  Strong is -> "<strong>" <> inlines is <> "</strong>"
  Strikethrough _ is -> "<del>" <> inlines is <> "</del>"
  Link url title is -> "<a href=\"" <> href url <> "\"" <> titled title <> ">" <> inlines is <> "</a>"
  Autolink url t -> "<a href=\"" <> href url <> "\">" <> escape t <> "</a>"
  Image _ url title is -> "<img src=\"" <> href url <> "\" alt=\"" <> plain is <> "\"" <> titled title <> " />"
  RawHtml _ t -> t
  FootnoteRef _ l -> escape ("[^" <> l <> "]")
  MathInline t -> "$" <> escape t <> "$"
  where
    titled t
      | T.null t = ""
      | otherwise = " title=\"" <> escape t <> "\""

-- | The text of an image description: its text, code and HTML escaped.
plain :: [Inline] -> Text
plain = T.concat . map go
  where
    go = \case
      Str t -> escape t
      SoftBreak -> " "
      HardBreak -> " "
      CodeSpan t -> escape t
      Emph is -> plain is
      Strong is -> plain is
      Strikethrough _ is -> plain is
      Link _ _ is -> plain is
      Autolink _ t -> escape t
      Image _ _ _ is -> plain is
      RawHtml _ t -> escape t
      FootnoteRef _ l -> escape ("[^" <> l <> "]")
      MathInline t -> escape ("$" <> t <> "$")

escape :: Text -> Text
escape = T.concatMap $ \case
  '&' -> "&amp;"
  '<' -> "&lt;"
  '>' -> "&gt;"
  '"' -> "&quot;"
  c -> T.singleton c

-- | houdini_escape_href of cmark.
href :: Text -> Text
href = T.concat . map byte . BS.unpack . encodeUtf8
  where
    byte w
      | w == 38 = "&amp;"
      | w == 39 = "&#x27;"
      | safe w = T.singleton (chr (fromIntegral w))
      | otherwise = T.pack ('%' : hex2 (fromIntegral w))
    safe w = w < 128 && chr (fromIntegral w) `elem` safeChars
    safeChars = ['a' .. 'z'] <> ['A' .. 'Z'] <> ['0' .. '9'] <> "!#$%()*+,-./:;=?@_~"
    hex2 n = let s = map toUpperHex (showHex (n :: Int) "") in if length s == 1 then '0' : s else s
    toUpperHex c
      | c >= 'a' && c <= 'f' = chr (ord c - 32)
      | otherwise = c
