{- | Markdown output (root ADR 0606): one GitHub Flavored Markdown file per
source file, horizontal, with HTML for what Markdown does not have (ruby,
kenten, languages, units). What neither can show is left out.
-}
module Golem.Markdown
  ( MarkdownConfig (..),
    renderMarkdown,
  )
where

import Data.Char (isAlpha, isAlphaNum, isAscii, isControl, isDigit, isSpace)
import Data.List (intercalate)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Assemble.BibliographyNoteContext (citationCount, citationOffsets)
import Golem.Bibliography (EntryPart (..))
import Golem.Doc.Citation (CitePiece (..), citationText)
import Golem.Doc.IR
import Golem.Doc.Made (pictureKey)
import Golem.Doc.Paragraph (ParagraphPart (..), paragraphParts)
import Golem.Doc.Plain (unconvertedBracketed, unconvertedStyle)
import Golem.Numerals (circled)
import Golem.Numerals.Number (renderIRNumber)
import Golem.Numerals.Numbering (numberedTitleText)
import Golem.Syntax.Span
import System.FilePath.Posix (replaceExtension, splitDirectories, takeDirectory)

{- | What the output takes from the project: the language of the book, the
profile dev, whether the captions of tables are after them, the
formatted bibliography by key, and the path of the image of a figure under
build/markdown, which is that of the HTML output.
-}
data MarkdownConfig = MarkdownConfig
  { mcLanguage :: Text,
    mcDev :: Bool,
    mcTableCaptionBelow :: Bool,
    mcBibliography :: Map Text [EntryPart Inline],
    mcImagePath :: Text -> FilePath
  }

-- | How the characters of text are written: in Markdown, inside an HTML element, or as they are (code, comparisons).
data Mode = InMarkdown | InHtml | Raw
  deriving stock (Eq)

data Ctx = Ctx
  { cCfg :: MarkdownConfig,
    cBook :: Book,
    cFiles :: FileTable,
    -- | the path of the Markdown file being written, under build/markdown
    cPath :: FilePath,
    cMode :: Mode,
    -- | what a line break is written as: a hard break, a space in a heading, <br> in a cell
    cBreak :: Text,
    -- | inside a cell of a table, where a pipe ends the cell
    cInTable :: Bool,
    cNoteCitationContext :: !(Maybe NoteCitationContext),
    cDocumentIndex :: Int
  }

-- | The Markdown file of a source file: its path with the extension .md (root ADR 0606).
markdownPath :: FileTable -> FileId -> FilePath
markdownPath ft fid = replaceExtension (fromMaybe "unknown" (lookupPath fid ft)) "md"

-- | One Markdown file per source file, at the path of the source with the extension .md.
renderMarkdown :: MarkdownConfig -> FileTable -> Book -> [(FilePath, Text)]
renderMarkdown cfg ft book =
  [ (markdownPath ft fid, file (Ctx cfg book ft (markdownPath ft fid) InMarkdown "\\\n" False Nothing docIndex) d)
  | (docIndex, d@(Document fid _)) <- zip [0 ..] (bookDocs book)
  ]

-- | The blocks, an empty line between two, then the definitions of the notes; a newline at the end, nothing for an empty file.
file :: Ctx -> Document -> Text
file c d@(Document _ bs) =
  let body = joinBlocks (map (block c) bs)
      defs =
        [definition c FootnoteChannel sp n (noteLabel FootnoteChannel n) ps | (sp, n, ps) <- documentNotes d]
          <> [definition c SidenoteChannel sp n (noteLabel SidenoteChannel n) ps | (sp, n, ps) <- documentSidenotes d]
          <> [definition c EndnoteChannel sp n (noteLabel EndnoteChannel n) ps | (sp, n, ps) <- documentEndnotes d]
      full = joinBlocks (body : defs)
   in if T.null full then "" else full <> "\n"

{- | The label of a GFM footnote: the number of a note; a sidenote and an
endnote, which are numbered apart from the notes, with s and e before it.
-}
noteLabel :: NoteChannelKind -> Int -> Text
noteLabel channel n = prefix <> T.pack (show n)
  where
    prefix = case channel of
      FootnoteChannel -> ""
      SidenoteChannel -> "s"
      EndnoteChannel -> "e"

-- | The definition of a GFM footnote: its paragraphs, those after the first indented by four spaces.
definition :: Ctx -> NoteChannelKind -> SrcSpan -> Int -> Text -> [[Inline]] -> Text
definition c channel sp n label ps =
  let paras = [paragraph context xs | (context, xs) <- noteContexts c channel sp n ps]
   in "[^" <> label <> "]: " <> indentRest 4 (joinBlocks paras)

{- | The sidenotes of a document in the order of the text, each followed by
those in its own body, then those in the bodies of the notes and of the
endnotes.
-}
documentSidenotes :: Document -> [(SrcSpan, Int, [[Inline]])]
documentSidenotes d@(Document _ bs) =
  concatMap within (concatMap blockInlines bs) <> concat [concatMap within ps | (_, _, ps) <- documentNotes d <> documentEndnotes d]
  where
    within is = concat [(sp, n, noteParagraphs body) : concatMap within (noteParagraphs body) | (_, sp, n, body) <- inlineSidenotes is]

-- | The inlines of a block, through lists, definition lists, tables, captions, frames, quotes and theorems.
blockInlines :: Block -> [[Inline]]
blockInlines (Block _ _ _ body) = case body of
  Paragraph _ is -> [is]
  Heading _ _ is -> [is]
  BulletList items -> concatMap (concatMap blockInlines . itemBlocks) items
  OrderedList items -> concatMap (concatMap blockInlines . itemBlocks) items
  DefList gs -> concat [ts <> concatMap (concatMap blockInlines) ds | DefGroup ts ds <- gs]
  TableBlock t -> maybe [] pure (tableCaption t) <> tableHeader t <> concat (tableRows t)
  CodeBlock code -> maybe [] pure (codeCaption code)
  FigureBlock f -> concatMap blockInlines (figCaption f)
  FrameBlock _ bs -> concatMap blockInlines bs
  QuoteBlock bs -> concatMap blockInlines bs
  TheoremBlock _ _ is -> [is]
  _ -> []

joinBlocks :: [Text] -> Text
joinBlocks = T.intercalate "\n\n" . filter (not . T.null)

-- | The lines after the first indented by n spaces; empty lines stay empty.
indentRest :: Int -> Text -> Text
indentRest n t = case T.splitOn "\n" t of
  [] -> ""
  first : rest -> T.intercalate "\n" (first : [if T.null l then l else T.replicate n " " <> l | l <- rest])

block :: Ctx -> Block -> Text
block c (Block sp _ _ body) = case body of
  Paragraph _ is -> paragraph c is
  Heading l _ is ->
    let num = Map.lookup sp (bookHeadings (cBook c)) >>= hiNumberText
        title = numbered c (spanFile sp, Just l) (inlines c {cBreak = " "} is) num
     in T.dropWhileEnd (== ' ') (T.replicate (max 1 (min 6 l)) "#" <> " " <> edgeSpaces title)
  BulletList items -> T.intercalate "\n" [item "- " it | it <- items]
  OrderedList items -> T.intercalate "\n" [item (T.pack (show n) <> ". ") it | (n, it) <- zip (itemNumbers items) items]
  DefList gs ->
    T.intercalate
      "\n"
      [ listItem "- " (joinBlocks (T.intercalate "\\\n" [strong (inlines c {cBreak = " "} t) | t <- ts] : [joinBlocks (map (block c) d) | d <- ds]))
      | DefGroup ts ds <- gs
      ]
  -- the caption a paragraph before or after the rows, as in plain text (docs/adr/0262)
  TableBlock t ->
    let cell = c {cBreak = "<br>", cInTable = True}
        width = maximum (1 : length (tableAligns t) : length (tableHeader t) : map length (tableRows t))
        row cs = "|" <> T.concat [" " <> x <> " |" | x <- take width (map (edgeSpaces . inlines cell) cs <> repeat "")]
        delimiter = "|" <> T.concat [" " <> align a <> " |" | a <- take width (tableAligns t <> repeat AlignDefault)]
        rows = T.intercalate "\n" (row (tableHeader t) : delimiter : map row (tableRows t))
        caption = [paragraphText (numbered c (spanFile sp, Nothing) (inlines c {cBreak = " "} is) (Map.lookup sp (bookTables (cBook c)))) | Just is <- [tableCaption t]]
     in joinBlocks (if mcTableCaptionBelow (cCfg c) then rows : caption else caption <> [rows])
  -- the caption, the file name, then the lines with the diff marks and the callouts (golem-driver ADR 0023)
  CodeBlock code ->
    let mark l = case clDiff l of
          Just DiffAdded -> "+"
          Just DiffRemoved -> "-"
          Just DiffContext -> " "
          Nothing -> ""
        line l = mark l <> clText l <> T.concat [" " <> circled n | n <- clCallouts l]
        ls = map line (codeLines code)
        fence = T.replicate (max 3 (1 + maximum (0 : map (longestRun '`') ls))) "`"
        info = maybe "" (T.filter (\ch -> not (isSpace ch) && ch /= '`')) (codeLang code)
        caption = [paragraphText (numbered c (spanFile sp, Nothing) (inlines c {cBreak = " "} is) (Map.lookup sp (bookListings (cBook c)))) | Just is <- [codeCaption code]]
        name = [paragraphText (esc c f) | Just f <- [codeFile code]]
     in joinBlocks (caption <> name <> [T.intercalate "\n" ([fence <> info] <> ls <> [fence])])
  -- a figure drawn by Emet: its line of plain text
  FigureBlock f | maybe False (`Map.member` bookDrawings (cBook c)) (figureFileSource (figSource f)) -> paragraphText (esc c (figAlt f))
  FigureBlock f ->
    let num = Map.lookup sp (bookFigures (cBook c))
        cap = T.concat [inlines c {cBreak = " "} is | Block _ _ _ (Paragraph _ is) <- figCaption f]
        caption = T.strip (numbered c (spanFile sp, Nothing) cap num)
        image = imageOf c (figAlt f) (fromMaybe (fromMaybe "" (figureFileSource (figSource f))) (figWeb f))
     in joinBlocks [image, if T.null caption then "" else paragraphText caption]
  -- the titles, each a link to the file of its heading
  ChannelOutput (TocOutput depth) -> toc depth
  -- a table set by hand is for the PDF alone (root ADR 0850)
  TocBlock depth _ -> toc depth
  ChannelOutput IndexOutput -> ""
  ChannelOutput (CustomOutput _ _) -> T.intercalate "\n" ["- " <> edgeSpaces (inlines c {cBreak = " "} (ceBody e)) | e <- channelAt (cBook c) sp]
  ChannelOutput BibliographyOutput ->
    let entries = bibliographyEntriesFor (cBook c) (Just (spanFile sp, sp)) (mcBibliography (cCfg c))
        label k n = esc c (bibliographyLabelFor (cBook c) (Just (spanFile sp, sp)) k n)
     in T.intercalate "\n" ["- " <> edgeSpaces (label k n <> maybe (esc c k) (T.concat . map entryPart) (Map.lookup k entries)) | (k, n) <- bibliographyAt (cBook c) sp]
  ForcedBreak _ -> ""
  PageControl _ -> ""
  BlankLines _ -> ""
  Separator name -> case Map.lookup (sp, name) (bookSeparators (cBook c)) of
    Just (SeparatorTextAppearance _ _ _ content _) -> paragraphText (esc c content)
    Just SeparatorRuleAppearance {} -> "---"
    Nothing -> ""
  FrameBlock _ bs -> joinBlocks (map (block c) bs)
  PathBlock _ -> ""
  MasterBlock _ -> ""
  HideBlock _ _ -> paragraphText (esc c "[黒塗り]")
  HidePage {} -> ""
  -- the art the web output did not make an image of: its lines
  TextArtBlock t -> paragraphText (T.intercalate "\\\n" (map (esc c) (taLines t)))
  QuoteBlock bs -> T.intercalate "\n" [if T.null line then ">" else "> " <> line | line <- T.lines (joinBlocks (map (block c) bs))]
  MathBlock m -> displayedMath m
  TheoremBlock _ _ xs -> paragraph c xs
  where
    toc depth =
      T.intercalate
        "\n"
        [ "- [" <> numbered c (spanFile (teSpan e), Just (teLevel e)) (inlines c {cBreak = " "} (teTitle e)) (teNumber e) <> "](" <> fileLink c (teFile e) <> ")"
        | e <- bookToc (cBook c),
          teLevel e <= depth
        ]
    item marker it = listItem marker (itemBody it)
    entryPart = \case
      EntryText t -> esc c t
      EntryMarkup _ is -> inlines c {cBreak = " "} is
      EntryUrl t -> esc c t
      EntryStyled _ parts -> T.concat (map entryPart parts)
    itemBody (ListItem _ bs) = joinItem [(b, t) | b <- bs, let t = block c b, not (T.null t)]
    strong t = if T.null t then "" else "**" <> t <> "**"
    align = \case
      AlignDefault -> "---"
      AlignLeft -> ":---"
      AlignCenter -> ":---:"
      AlignRight -> "---:"

-- | An item: the marker, then its body indented to where the body starts.
listItem :: Text -> Text -> Text
listItem marker body
  | T.null body = T.stripEnd marker
  | otherwise = marker <> indentRest (T.length marker) body

{- | The blocks of an item: a list that can interrupt a paragraph on the
next line, the others after an empty line.
-}
joinItem :: [(Block, Text)] -> Text
joinItem = \case
  [] -> ""
  [(_, t)] -> t
  (_, t) : rest@((Block _ _ _ next, u) : _) -> t <> (if tight next u then "\n" else "\n\n") <> joinItem rest
  where
    firstLine = T.takeWhile (/= '\n')
    tight next u = case next of
      BulletList _ -> T.length (firstLine u) > 1
      OrderedList items | take 1 (itemNumbers items) == [1] -> T.length (firstLine u) > 2
      _ -> False

{- | A paragraph on one line, a line break a hard break; no line break at its ends.
| A displayed formula, a paragraph of Markdown of its own (root ADR 0783).
-}
displayedMath :: MathBlockBody -> Text
displayedMath m = "$$\n" <> mathBlockSource m <> "\n$$"

paragraph :: Ctx -> [Inline] -> Text
paragraph c is = joinBlocks (map part (paragraphParts is))
  where
    part = \case
      TextPart xs -> paragraphText (inlines c (trim xs))
      MathPart _ _ m -> displayedMath m
    trim = reverse . dropWhile isLineBreak . reverse . dropWhile isLineBreak

-- | Text as the lines of a paragraph, each kept from starting a block or losing its spaces at its ends.
paragraphText :: Text -> Text
paragraphText = T.intercalate "\n" . map (lineStart . edgeSpaces) . T.splitOn "\n"
  where
    -- = makes the line before a heading; digits and . or ) start an ordered list
    lineStart l = case T.uncons l of
      Just ('=', _) -> "\\" <> l
      _ ->
        let digits = T.takeWhile isDigit l
            after = T.drop (T.length digits) l
         in case T.uncons after of
              Just (d, _) | not (T.null digits), T.length digits <= 9, d `elem` ['.', ')'] -> digits <> "\\" <> after
              _ -> l

-- | Spaces and tabs at the ends of a line, which Markdown strips, as character references.
edgeSpaces :: Text -> Text
edgeSpaces l =
  let (lead, rest) = T.span blank l
      body = T.dropWhileEnd blank rest
      trail = T.drop (T.length body) rest
   in refs lead <> body <> refs trail
  where
    blank ch = ch == ' ' || ch == '\t'
    refs = T.concatMap (\ch -> if ch == '\t' then "&#9;" else "&#32;")

-- | A title with its number and the separator of the language, or by the format of its level (root ADR 0463).
numbered :: Ctx -> (FileId, Maybe Int) -> Text -> Maybe Text -> Text
numbered _ _ title Nothing = title
numbered c key title (Just n) =
  numberedTitleText (mcLanguage (cCfg c)) (Map.lookup key (bookTitleSeparators (cBook c))) (Map.lookup key (bookTitleFormats (cBook c))) (esc c n) title

-- | The longest run of a character in a text.
longestRun :: Char -> Text -> Int
longestRun ch = maximum . (0 :) . map T.length . filter (T.isPrefixOf (T.singleton ch)) . T.group

-- | The path from the directory of one file to another, both under the same root, with slashes.
relativePath :: FilePath -> FilePath -> FilePath
relativePath from to =
  let fromDirs = filter (/= ".") (splitDirectories (takeDirectory from))
      toParts = filter (/= ".") (splitDirectories to)
      common = length (takeWhile id (zipWith (==) fromDirs (take (length toParts - 1) toParts)))
   in intercalate "/" (replicate (length fromDirs - common) ".." <> drop common toParts)

-- | The link to the Markdown file of a source file.
fileLink :: Ctx -> FileId -> Text
fileLink c fid = destination c (T.pack (relativePath (cPath c) (markdownPath (cFiles c) fid)))

-- | An image of a source with its words.
imageOf :: Ctx -> Text -> Text -> Text
imageOf c alt source = "![" <> esc c alt <> "](" <> destination c (T.pack (relativePath (cPath c) (mcImagePath (cCfg c) source))) <> ")"

-- | The destination of a link: in angle brackets when it has spaces, its parentheses escaped otherwise.
destination :: Ctx -> Text -> Text
destination c u =
  pipes c $
    if T.null u || T.any (\ch -> isSpace ch || ch == '<' || ch == '>') u
      then "<" <> T.concatMap (\ch -> if ch `elem` ['<', '>', '\\'] then "\\" <> T.singleton ch else T.singleton ch) u <> ">"
      else T.concatMap (\ch -> if ch `elem` ['(', ')', '\\'] then "\\" <> T.singleton ch else T.singleton ch) u

-- | In a cell, a pipe that is not text escaped, which GFM takes off before the inlines.
pipes :: Ctx -> Text -> Text
pipes c = if cInTable c then T.replace "|" "\\|" else id

-- | The ASCII characters that mean something in Markdown (root ADR 0606, root ADR 0643).
special :: Char -> Bool
special ch = ch `elem` ("\\`*_[]<>#+-.!|~&$" :: String)

-- | The characters of text in the mode of the context.
esc :: Ctx -> Text -> Text
esc c = case cMode c of
  Raw -> id
  InMarkdown -> T.concatMap (\ch -> if special ch then "\\" <> T.singleton ch else T.singleton ch)
  InHtml -> T.concatMap $ \case
    '&' -> "&amp;"
    '<' -> "&lt;"
    '>' -> "&gt;"
    '"' -> "&quot;"
    ch | special ch -> "\\" <> T.singleton ch
    ch -> T.singleton ch

-- | The value of an attribute of an HTML element.
attribute :: Ctx -> Text -> Text
attribute c = T.concatMap $ \case
  '&' -> "&amp;"
  '<' -> "&lt;"
  '>' -> "&gt;"
  '"' -> "&quot;"
  '|' | cInTable c -> "&#124;"
  ch -> T.singleton ch

-- | An HTML element around inlines.
element :: Ctx -> Text -> [(Text, Text)] -> [InlineF r] -> Text
element c name attrs xs
  | cMode c == Raw = inlines c xs
  | otherwise = "<" <> name <> T.concat [" " <> k <> "=\"" <> attribute c v <> "\"" | (k, v) <- attrs] <> ">" <> inlines (inHtml c) xs <> "</" <> name <> ">"

inHtml :: Ctx -> Ctx
inHtml c = c {cMode = InHtml, cBreak = "<br>"}

-- | Inline code: in one more backtick than its longest run, with a space at each end where Markdown would take one off.
codeSpan :: Ctx -> Text -> Text
codeSpan c t
  | cMode c == Raw = t
  | T.null t = ""
  | otherwise =
      let ticks = T.replicate (1 + longestRun '`' t) "`"
          pad = T.head t == '`' || T.last t == '`' || (T.head t == ' ' && T.last t == ' ' && not (T.all (== ' ') t))
          space = if pad then " " else ""
       in ticks <> space <> pipes c t <> space <> ticks

-- | Whether a URL is written as an autolink: an absolute URI without spaces and angle brackets.
autolinkable :: Text -> Bool
autolinkable u =
  let (scheme, rest) = T.span (\ch -> isAscii ch && (isAlphaNum ch || ch `elem` ['+', '.', '-'])) u
   in T.length scheme >= 2
        && T.length scheme <= 32
        && isAlpha (T.head scheme)
        && T.isPrefixOf ":" rest
        && not (T.any (\ch -> isSpace ch || isControl ch || ch == '<' || ch == '>') u)

inlines :: Ctx -> [InlineF r] -> Text
inlines c xs = T.concat [inline context x | (context, x) <- inlineContexts c xs]

inline :: Ctx -> InlineF r -> Text
inline c = \case
  Text _ t -> esc c t
  -- a quotation mark [q] placed, as its text (root ADR 0631)
  QuoteMark _ _ t -> esc c t
  Ruby _ _ a
    | cMode c == Raw -> inlines c (raBase a)
    | otherwise -> "<ruby>" <> inlines (inHtml c) (raBase a) <> "<rp>（</rp><rt>" <> esc (inHtml c) (raReading a) <> "</rt><rp>）</rp></ruby>"
  -- the class of the kenten of the HTML output; none (from a plugin) is sesame (golem-driver ADR 0019)
  Kenten _ sh xs -> element c "span" [("class", "kenten kenten-" <> fromMaybe "sesame" sh)] xs
  Color _ _ xs -> inlines c xs
  CharStyle _ s xs
    | s `elem` ["strong", "bold"] -> around "**" xs
    | s == "italic" -> around "*" xs
    | s == "code" -> codeSpan c (inlines c {cMode = Raw} xs)
    -- the tag of what an import could not convert, its command as code (root ADR 0834)
    | s == unconvertedStyle -> case T.splitOn "`" (unconvertedBracketed (inlines c {cMode = Raw} xs)) of
        [before, command, after] -> esc c before <> codeSpan c command <> esc c after
        ts -> esc c (T.intercalate "`" ts)
  CharStyle _ _ xs -> inlines c xs
  VariationGlyph _ base selector _ -> esc c (T.pack [base, selector])
  DirectCid _ _ _ _ text -> esc c text
  OpenTypeFeatures _ _ _ xs -> inlines c xs
  FontAxes _ _ _ xs -> inlines c xs
  FontFallback _ _ xs -> inlines c xs
  Outlined _ xs -> inlines c xs
  Boxed _ _ xs -> inlines c xs
  Tcy _ (TcyLiteral t) -> esc c t
  Tcy _ (TcyNumber q) -> esc c (renderIRNumber q)
  Warichu _ t -> esc c ("（" <> t <> "）")
  Upright _ t -> esc c t
  -- a unit with its reading as the label of an image, as in the HTML output (root ADR 0602)
  InlineUnit _ a t -> case unitAlt a of
    Just alt | cMode c /= Raw -> "<span role=\"img\" aria-label=\"" <> attribute c alt <> "\">" <> esc (inHtml c) t <> "</span>"
    _ -> esc c t
  Number _ n _ -> esc c (renderIRNumber n)
  -- a reference to a page: there are no pages
  Ref {} -> ""
  Deferred {} -> ""
  Note _ n _ _ -> noteRef FootnoteChannel n
  Sidenote _ n _ _ -> noteRef SidenoteChannel n
  Endnote _ n _ _ -> noteRef EndnoteChannel n
  IndexMark {} -> ""
  ChannelItem {} -> ""
  -- the mark of the default style; nothing when a number is not known (docs/adr/0266)
  Cite sp is -> case traverse (\i -> (,) i . Just <$> citeNumber (cBook c) sp (citKey i)) is of
    Just ns -> T.concat [case piece of CiteInlines _ xs -> inlines c xs; _ -> esc c (citationText [piece]) | piece <- citationPiecesInNoteFor (cBook c) (cNoteCitationContext c) sp ns]
    Nothing -> ""
  ProofComment _ t -> if mcDev (cCfg c) then esc c ("【校正：" <> t <> "】") else ""
  LineBreak _ -> if cMode c == Raw then " " else cBreak c
  JoinLeft _ -> ""
  JoinUp _ -> ""
  Kern {} -> ""
  Aki _ (AkiZw r) -> T.replicate (fromInteger (max 0 (floor r))) "\x3000"
  Aki _ (AkiAbs _) -> ""
  Fill _ -> " "
  HideInline _ _ -> esc c "[黒塗り]"
  MathInline _ src _ -> "$" <> src <> "$"
  -- written by the paragraph it is in (root ADR 0783)
  DisplayMath _ _ m -> displayedMath m
  -- a picture of TikZ, as a figure (root ADR 0786)
  TikzInline _ alt body opts
    | cMode c /= Raw,
      Just source <- Map.lookup (pictureKey body opts) (bookLinePictures (cBook c)) >>= lpImage ->
        imageOf c alt source
    | otherwise -> esc c alt
  Link _ u xs
    | cMode c == Raw -> inlines c xs
    | inlines c {cMode = Raw} xs == u && autolinkable u -> "<" <> pipes c u <> ">"
    | otherwise -> "[" <> inlines c xs <> "](" <> destination c u <> ")"
  Lang _ l xs -> element c "span" [("lang", l)] xs
  -- a cross reference: its text, a link to the file of its target
  Resolved _ _ label xs -> case Map.lookup label (bookLabels (cBook c)) of
    Just t | cMode c /= Raw -> "[" <> inlines c xs <> "](" <> fileLink c (ltFile t) <> ")"
    _ -> inlines c xs
  Distribute _ _ xs -> inlines c xs
  where
    around d xs
      | cMode c == Raw = inlines c xs
      | otherwise = let t = inlines c xs in if T.null t then "" else d <> t <> d
    noteRef channel n = if cMode c == Raw then "" else "[^" <> noteLabel channel n <> "]"

-- These offsets are structural and pure: retries never consume a counter.
inlineContexts :: Ctx -> [InlineF r] -> [(Ctx, InlineF r)]
inlineContexts c xs = case cNoteCitationContext c of
  Nothing -> map (c,) xs
  Just context -> [(c {cNoteCitationContext = Just context {nccOccurrence = nccOccurrence context + offset}}, value) | (offset, value) <- citationOffsets xs]

arrayContexts :: Ctx -> [[InlineF r]] -> [(Ctx, [InlineF r])]
arrayContexts c arrays = case cNoteCitationContext c of
  Nothing -> map (c,) arrays
  Just context -> [(c {cNoteCitationContext = Just context {nccOccurrence = nccOccurrence context + offset}}, xs) | (offset, xs) <- zip (scanl (\n xs -> n + citationCount xs) 0 arrays) arrays]

noteContexts :: Ctx -> NoteChannelKind -> SrcSpan -> Int -> [[Inline]] -> [(Ctx, [Inline])]
noteContexts c channel sp n = arrayContexts context
  where
    context = c {cNoteCitationContext = if Map.null (bookNoteCitationPieces (cBook c)) then Nothing else Just (NoteCitationContextInDocument sp channel n 0 (cDocumentIndex c))}
