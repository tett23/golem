{- | Regex styles (docs/adr ADR 0015): the matches of the regex styles of a
paragraph style, laid on the semantic IR as 'CharStyle' at the end of the
evaluation of a file, so that every medium shows the same result.

Each paragraph is matched alone. Its target is the text of its inlines:
the characters of 'Text', the bases of 'Ruby' (not the readings), one
replacement character (U+FFFC) for an element that cannot be split or
whose text is not known yet ('Tcy', 'Number', 'Ref', 'Deferred', 'Cite'), for 'Aki',
'Fill' and for 'Note', 'Sidenote' and 'Endnote', a newline for 'LineBreak', and nothing for
'IndexMark', 'ProofComment' and 'ChannelItem' (golem-doc ADR 0007). A
'Distribute' stands for its phrase and is not split (root ADR 0491).
-}
module Golem.Eval.RegexStyle
  ( RegexRules,
    regexRules,
    RegexCandidate (..),
    regexStylesWithMatches,
    applyInitialStyles,
    dropCapDiagnostics,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Data.Char (GeneralCategory (..), generalCategory)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (find, groupBy, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Doc.IR hiding (joinSpans)
import Golem.Doc.Paragraph (ParagraphPart (..), paragraphParts)
import Golem.Doc.Plain (unconvertedStyle)
import Golem.Project.Style.Local (LocalValue (..), paraStyleWith)
import Golem.Project.Style.Types (CharBox (..), CharStyleDef (..), FrameDef (..), ParaStyleDef (..), RegexStyleDef (..), Style (..), charStyle, headingParaStyle, paraStyle)
import Golem.Regex (Regex, compile, matches)
import Golem.Syntax
import Golem.Syntax.Span (verbatimOrigins)
import Golem.Unicode.Grapheme (graphemeClusters)

{- | The compiled regex styles by paragraph style (body included), in
order: the pattern, the character style and the box of each (root ADR 0661).
-}
type RegexRules = Map Text [(Regex, Text, Maybe InlineBox)]

{- | Every paragraph style of a style, resolved through based-on, with its
regex styles compiled; a style without any is left out. The patterns were
checked when the style was read, so none fails to compile (one that does
is left out).
-}
regexRules :: Style -> RegexRules
regexRules style =
  Map.fromList
    [ (n, compiled)
    | n <- Map.keys (stParaStyles style),
      Just ParaStyleDef {psRegexStyles = Just rs} <- [paraStyle style (Just n)],
      let compiled = [(r, rdStyle d, ruleBox style d) | d <- rs, Right r <- [compile (rdPattern d)]],
      not (null compiled)
    ]

{- | The regex styles laid on every paragraph of a document: a paragraph
gets those of its paragraph style (body when it has none), a paragraph of
a caption those of caption, the body of a sidenote those of sidenote,
each cell of a table those of the paragraph style of its cells, table
when it has none (docs/adr/0262). A heading, each term of a definition
list and each paragraph of the body of a note get those of body, each
matched alone: the generated number of a heading and the mark of a note
are not in its text, and the mark of a note in a paragraph is one
character there (docs/adr/0368). The captions of tables and code blocks
are left as they are. The matches of each paragraph matched come with
them, in the order of the document (root ADR 0661): a paragraph without
regex styles is not matched.
-}
regexStylesWithMatches :: RegexRules -> Document -> ([[RegexCandidate]], Document)
regexStylesWithMatches rules d
  | Map.null rules = ([], d)
  | otherwise = (\bs -> d {docBlocks = bs}) <$> traverse (block Nothing) (docBlocks d)
  where
    rulesOf n = Map.findWithDefault [] n rules
    -- forced: the paragraph style of the paragraphs of a caption
    block forced b = (\bb -> b {blockBody = bb}) <$> body forced (blockBody b)
    body forced = \case
      Paragraph st is -> Paragraph st <$> paragraph (rulesOf (fromMaybe (fromMaybe "body" (styleRefNameOf st)) forced)) is
      Heading level attrs is -> Heading level attrs <$> paragraph (rulesOf "body") is
      BulletList items -> BulletList <$> traverse item items
      OrderedList items -> OrderedList <$> traverse item items
      DefList groups -> DefList <$> traverse (\g -> (\ts ds -> g {dgTerms = ts, dgDefs = ds}) <$> traverse (paragraph (rulesOf "body")) (dgTerms g) <*> traverse (traverse (block Nothing)) (dgDefs g)) groups
      FigureBlock fig -> (\c -> FigureBlock fig {figCaption = c}) <$> traverse (block (Just "caption")) (figCaption fig)
      FrameBlock name bs -> FrameBlock name <$> traverse (block Nothing) bs
      QuoteBlock bs -> QuoteBlock <$> traverse (block Nothing) bs
      TocBlock depth bs -> TocBlock depth <$> traverse (block Nothing) bs
      TheoremBlock st hd is -> TheoremBlock st hd <$> paragraph (rulesOf (fromMaybe (styleRefName st) forced)) is
      TableBlock t ->
        let cell = paragraph (rulesOf (fromMaybe "table" (styleRefNameOf (tableStyle t))))
         in (\h r -> TableBlock t {tableHeader = h, tableRows = r}) <$> traverse cell (tableHeader t) <*> traverse (traverse cell) (tableRows t)
      other -> pure other
    item i = (\bs -> i {itemBlocks = bs}) <$> traverse (block Nothing) (itemBlocks i)
    -- the matches of the paragraph first, then those of the bodies of its notes
    paragraph :: [(Regex, Text, Maybe InlineBox)] -> [Inline] -> ([[RegexCandidate]], [Inline])
    paragraph rs is = concat <$> traverse part (paragraphParts is)
      where
        -- the text on each side of a displayed formula is matched alone (root ADR 0783)
        part = \case
          TextPart xs -> textPart rs xs
          MathPart sp lbl m -> pure [DisplayMath sp lbl m]
    textPart rs is =
      let found = candidatesOf rs is
       in ([found | not (null rs)], ()) *> (wrap rs . boxRuns [(rcFrom c, rcTo c, b) | c <- found, rcBoxed c, Just b <- [ruleBoxOf rs (rcRule c)]] <$> traverse sidenotes is)
    notePara rs b = case blockBody b of
      Paragraph st is -> (\is' -> b {blockBody = Paragraph st is'}) <$> paragraph rs is
      _ -> pure b
    -- the bodies of notes and sidenotes
    sidenotes :: InlineF r -> ([[RegexCandidate]], InlineF r)
    sidenotes = \case
      -- the paragraphs of the body of a note, with the regex styles of body (docs/adr/0368)
      Note sp n lbl bs -> Note sp n lbl <$> traverse (notePara (rulesOf "body")) bs
      Sidenote sp n lbl bs -> Sidenote sp n lbl <$> traverse (notePara (rulesOf "sidenote")) bs
      -- the body of an endnote, as that of a note (root ADR 0412)
      Endnote sp n lbl bs -> Endnote sp n lbl <$> traverse (notePara (rulesOf "body")) bs
      Kenten sp k xs -> Kenten sp k <$> traverse sidenotes xs
      Color sp c xs -> Color sp c <$> traverse sidenotes xs
      CharStyle sp c xs -> CharStyle sp c <$> traverse sidenotes xs
      OpenTypeFeatures sp features fallback xs -> OpenTypeFeatures sp features fallback <$> traverse sidenotes xs
      FontAxes sp instanceName axes xs -> FontAxes sp instanceName axes <$> traverse sidenotes xs
      FontFallback sp roles xs -> FontFallback sp roles <$> traverse sidenotes xs
      Outlined sp xs -> Outlined sp <$> traverse sidenotes xs
      Link sp u xs -> Link sp u <$> traverse sidenotes xs
      Lang sp l xs -> Lang sp l <$> traverse sidenotes xs
      Resolved sp k l xs -> Resolved sp k l <$> traverse sidenotes xs
      Distribute sp w xs -> Distribute sp w <$> traverse sidenotes xs
      Boxed sp b xs -> Boxed sp b <$> traverse sidenotes xs
      Ruby sp r a -> (\base -> Ruby sp r a {raBase = base}) <$> traverse sidenotes (raBase a)
      other -> pure other

-- ------------------------------------------------------------------ the first character

{- | The character style of initial-style laid on the first character of
each paragraph at the top of a document (docs/adr/0374): the paragraphs
of the file and of the body form of @style, not those of lists, tables,
captions and notes. The first character is counted as a regex style
counts characters: an element that cannot be split is one character and
is wrapped whole, an element without a character is not counted, and the
styles written by hand are split and copied inside it.
-}
applyInitialStyles :: Style -> Document -> Document
applyInitialStyles style d = d {docBlocks = map block (docBlocks d)}
  where
    block b = case blockBody b of
      Paragraph st is | Just c <- refStyle st >>= psInitialStyle -> b {blockBody = Paragraph st (firstText c is)}
      Heading level attrs is | Just c <- headingParaStyle style level >>= psInitialStyle -> b {blockBody = Heading level attrs (headingInitialStyled c is)}
      -- the body of @toc is set at the top (root ADR 0850)
      TocBlock depth held -> b {blockBody = TocBlock depth (fmap block held)}
      _ -> b
    -- a paragraph that begins with a displayed formula has no first character (root ADR 0783)
    firstText c is = case break isDisplayMath is of
      (text, rest) -> initialStyled c text <> rest
    isDisplayMath = \case
      DisplayMath {} -> True
      _ -> False
    -- the style of a paragraph, the keys of @style over it (root ADR 0467)
    refStyle st = paraStyleWith style (styleRefNameOf st) (maybe [] refValues st)
    refValues r = [(k, case v of StyleWord w -> LocalWord w; StyleString t -> LocalString t) | (k, v) <- Map.toAscList (styleRefKeys r)]

{- | The inlines with their first character wrapped in a character style:
a base character and the combining characters after it (golem-driver
ADR 0036). Inlines without a character are left as they are.
-}
initialStyled :: Text -> [InlineF r] -> [InlineF r]
initialStyled name is = case T.uncons (T.concat (map targetOf is)) of
  Just (c, rest) | c /= '\n' -> wrapRuns (Labels [name] (IntMap.fromList [(p, [0]) | p <- [0 .. T.length (T.takeWhile isExtending rest)]])) 0 is
  _ -> is
  where
    isExtending x = generalCategory x `elem` [NonSpacingMark, SpacingCombiningMark, EnclosingMark]

-- | A heading's initial style covers one whole grapheme (root ADR 0468).
headingInitialStyled :: Text -> [InlineF r] -> [InlineF r]
headingInitialStyled name is = case graphemeClusters (T.concat (map targetOf is)) of
  first : _ | first /= "\n" -> wrapRuns (Labels [name] (IntMap.fromList [(p, [0]) | p <- [0 .. T.length first - 1]])) 0 is
  _ -> is

-- ------------------------------------------------------------------ wrapping

-- | The names of the regex styles and the regex styles of each position of the target.
data Labels = Labels ![Text] !(IntMap [Int])

{- | The inlines of a paragraph with the regex styles laid on them: the
characters the same set of regex styles matched form a run, wrapped at
the level of the inlines given, the first regex style outermost.
-}
wrap :: [(Regex, Text, Maybe InlineBox)] -> [InlineF r] -> [InlineF r]
wrap [] is = is
wrap rs is =
  let target = T.concat (map targetOf is)
      hits = [(p, i) | (i, (r, _, _)) <- zip [0 :: Int ..] rs, (a, b) <- matches r target, p <- [a .. b - 1]]
      labels = Labels [n | (_, n, _) <- rs] (IntMap.fromListWith (<>) [(p, [i]) | (p, i) <- hits])
   in wrapRuns labels 0 is

-- | The text an inline stands for in the target.
targetOf :: InlineF r -> Text
targetOf = \case
  Text _ x -> x
  QuoteMark _ _ x -> x
  Ruby _ _ a -> T.concat (map targetOf (raBase a))
  Kenten _ _ xs -> T.concat (map targetOf xs)
  Color _ _ xs -> T.concat (map targetOf xs)
  -- the tag of what an import could not convert is no text of the source (root ADR 0834)
  CharStyle _ name _ | name == unconvertedStyle -> "\xFFFC"
  CharStyle _ _ xs -> T.concat (map targetOf xs)
  OpenTypeFeatures _ _ _ xs -> T.concat (map targetOf xs)
  FontAxes _ _ _ xs -> T.concat (map targetOf xs)
  FontFallback _ _ xs -> T.concat (map targetOf xs)
  Outlined _ xs -> T.concat (map targetOf xs)
  VariationGlyph _ base selector _ -> T.pack [base, selector]
  DirectCid _ _ _ _ fallback -> fallback
  -- the text of a link, as that of a character style (docs/adr ADR 0182)
  Link _ _ xs -> T.concat (map targetOf xs)
  -- the text of a language span, likewise (docs/adr ADR 0187)
  Lang _ _ xs -> T.concat (map targetOf xs)
  -- the text of a resolved reference, likewise (docs/adr/0215)
  Resolved _ _ _ xs -> T.concat (map targetOf xs)
  -- the phrase of a distribute, likewise (root ADR 0491)
  Distribute _ _ xs -> T.concat (map targetOf xs)
  Boxed _ _ xs -> T.concat (map targetOf xs)
  LineBreak _ -> "\n"
  JoinLeft _ -> ""
  JoinUp _ -> ""
  IndexMark _ _ -> ""
  ChannelItem _ _ -> ""
  ProofComment _ _ -> ""
  Kern _ _ -> ""
  _ -> "\xFFFC"

width :: InlineF r -> Int
width = T.length . targetOf

-- | The regex styles of a position, in the order of the list.
labelAt :: Labels -> Int -> [Int]
labelAt (Labels _ m) p = reverse (IntMap.findWithDefault [] p m)

{- | A piece of the inlines: the regex styles all its characters have, or
Nothing for an inline that is never wrapped and cuts a run.
-}
type Piece r = (Maybe [Int], InlineF r)

-- | The inlines starting at a position of the target, each run of the same regex styles wrapped.
wrapRuns :: Labels -> Int -> [InlineF r] -> [InlineF r]
wrapRuns labels@(Labels names _) start is =
  concatMap run (groupBy sameRun (piecesOf labels start is))
  where
    sameRun (a, _) (b, _) = a == b && isJust a
    run = \case
      ps@((Just (l : ls), _) : _) -> [wrapIn (names !! l) [names !! x | x <- ls] (map snd ps)]
      ps -> map snd ps

-- | The inlines wrapped in character styles, the first outermost; the span runs from the first to the last.
wrapIn :: Text -> [Text] -> [InlineF r] -> InlineF r
wrapIn outer inner xs =
  let sp = case (xs, reverse xs) of
        (x : _, y : _) -> mkSpan (spanFile (spanOf x)) (spanStart (spanOf x)) (spanEnd (spanOf y))
        _ -> mkSpan (FileId 0) 0 0
   in CharStyle sp outer (foldr (\s content -> [CharStyle sp s content]) xs inner)

-- | The pieces of the inlines starting at a position of the target.
piecesOf :: Labels -> Int -> [InlineF r] -> [Piece r]
piecesOf labels = go
  where
    go _ [] = []
    go p (x : xs) = piecesOfOne labels p x <> go (p + width x) xs

piecesOfOne :: Labels -> Int -> InlineF r -> [Piece r]
piecesOfOne labels p = \case
  Text sp x
    | T.null x -> [(Just [], Text sp x)]
    | otherwise ->
        -- each piece keeps the part of the table of the origins of its characters (root ADR 0609)
        [ (Just l, Text (sliceOrigins sp x (i - p) (i - p + length run)) (T.pack (map (snd . snd) run)))
        | run@((l, (i, _)) : _) <- groupBy (\a b -> fst a == fst b) [(labelAt labels j, (j, c)) | (j, c) <- zip [p ..] (T.unpack x)]
        ]
  Kenten sp k xs -> container (Kenten sp k) xs
  Color sp c xs -> container (Color sp c) xs
  x@(CharStyle _ name _) | name == unconvertedStyle -> [(Nothing, x)]
  CharStyle sp c xs -> container (CharStyle sp c) xs
  x@(OpenTypeFeatures sp features fallback xs) -> fontContainer x (OpenTypeFeatures sp features fallback) xs
  x@(FontAxes sp instanceName axes xs) -> fontContainer x (FontAxes sp instanceName axes) xs
  x@(FontFallback sp roles xs) -> fontContainer x (FontFallback sp roles) xs
  x@(Outlined sp xs) -> fontContainer x (Outlined sp) xs
  x@(Ruby sp r a) -> case [labelAt labels i | i <- [p .. p + width x - 1]] of
    [] -> [(Just [], x)]
    l : rest
      | all (== l) rest -> [(Just l, x)]
      | otherwise ->
          -- a boundary inside the base: the base is wrapped inside, and the ruby is not wrapped
          [(Nothing, Ruby sp r a {raBase = wrapRuns labels p (raBase a)})]
  {- a link is not split (docs/adr ADR 0182): wrapped whole when its
  characters have the same regex styles, otherwise wrapped inside -}
  x@(Link sp u xs) -> case [labelAt labels i | i <- [p .. p + width x - 1]] of
    [] -> [(Just [], x)]
    l : rest
      | all (== l) rest -> [(Just l, x)]
      | otherwise -> [(Nothing, Link sp u (wrapRuns labels p xs))]
  -- a language span likewise, so that it stays one span as written (docs/adr ADR 0187)
  x@(Lang sp l xs) -> case [labelAt labels i | i <- [p .. p + width x - 1]] of
    [] -> [(Just [], x)]
    lb : rest
      | all (== lb) rest -> [(Just lb, x)]
      | otherwise -> [(Nothing, Lang sp l (wrapRuns labels p xs))]
  -- a resolved reference likewise, so that it stays one reference (docs/adr/0215)
  x@(Resolved sp k l xs) -> case [labelAt labels i | i <- [p .. p + width x - 1]] of
    [] -> [(Just [], x)]
    lb : rest
      | all (== lb) rest -> [(Just lb, x)]
      | otherwise -> [(Nothing, Resolved sp k l (wrapRuns labels p xs))]
  -- a distribute likewise, so that its phrase stays one box (root ADR 0491)
  x@(Distribute sp w xs) -> case [labelAt labels i | i <- [p .. p + width x - 1]] of
    [] -> [(Just [], x)]
    lb : rest
      | all (== lb) rest -> [(Just lb, x)]
      | otherwise -> [(Nothing, Distribute sp w (wrapRuns labels p xs))]
  -- a box of a regex style likewise, so that its run stays one box (root ADR 0661)
  x@(Boxed sp b xs) -> fontContainer x (Boxed sp b) xs
  x@(LineBreak _) -> [(Nothing, x)]
  x@(JoinLeft _) -> [(Nothing, x)]
  x@(JoinUp _) -> [(Nothing, x)]
  x@(Note {}) -> [(Nothing, x)]
  x@(Sidenote {}) -> [(Nothing, x)]
  x@(Endnote {}) -> [(Nothing, x)]
  x@(IndexMark {}) -> [(Nothing, x)]
  x@(ChannelItem {}) -> [(Nothing, x)]
  x@(ProofComment {}) -> [(Nothing, x)]
  x -> [(Just (labelAt labels p), x)]
  where
    -- A regex change inside a font scope cannot introduce a font boundary.
    fontContainer original rebuild xs =
      case [labelAt labels i | i <- [p .. p + width original - 1]] of
        [] -> [(Just [], original)]
        l : rest
          | all (== l) rest -> [(Just l, original)]
          | otherwise -> [(Nothing, rebuild (wrapRuns labels p xs))]
    -- a style written by hand is split at the boundaries and copied, inside the regex styles
    container mk xs = case groupBy (\a b -> fst a == fst b) (piecesOf labels p xs) of
      [] -> [(Just [], mk [])]
      groups -> [(l, mk (map snd ps)) | ps@((l, _) : _) <- groups]

spanOf :: InlineF r -> SrcSpan
spanOf = \case
  Text s _ -> s
  QuoteMark s _ _ -> s
  Ruby s _ _ -> s
  Kenten s _ _ -> s
  Color s _ _ -> s
  CharStyle s _ _ -> s
  OpenTypeFeatures s _ _ _ -> s
  FontAxes s _ _ _ -> s
  FontFallback s _ _ -> s
  Outlined s _ -> s
  InlineUnit s _ _ -> s
  VariationGlyph s _ _ _ -> s
  DirectCid s _ _ _ _ -> s
  Tcy s _ -> s
  Warichu s _ -> s
  Upright s _ -> s
  Number s _ _ -> s
  Ref s _ _ -> s
  Deferred s _ -> s
  Note s _ _ _ -> s
  Sidenote s _ _ _ -> s
  Endnote s _ _ _ -> s
  IndexMark s _ -> s
  Cite s _ -> s
  ProofComment s _ -> s
  LineBreak s -> s
  JoinLeft s -> s
  JoinUp s -> s
  Aki s _ -> s
  Kern s _ -> s
  Fill s -> s
  HideInline s _ -> s
  Distribute s _ _ -> s
  Boxed s _ _ -> s
  MathInline s _ _ -> s
  DisplayMath s _ _ -> s
  TikzInline s _ _ _ -> s
  ChannelItem s _ -> s
  Link s _ _ -> s
  Lang s _ _ -> s
  Resolved s _ _ _ -> s

{- | G07143 once per applicable non-text initial, before layout (root ADR
0465): of a paragraph at the top of the document, and of a paragraph of
a text frame of @frame, at any depth, in the paragraph style of its
frame (root ADR 0510), in the order of the document.
-}
dropCapDiagnostics :: Style -> Document -> [Diagnostic]
dropCapDiagnostics style doc = concatMap top (docBlocks doc)
  where
    warn sp = diagnostic "G07143" Warning sp "段落の先頭がテキストでないので、ドロップキャップを組みません"
    unsupported def is = isJust (psDropLines def) && isNothing (psFitCharacters def) && any draws is && isNothing (splitInitialText is)
    top = \case
      Block sp _ _ (Paragraph st is) -> [warn sp | Just def <- [paraStyleWith style (styleRefNameOf st) (maybe [] refValues st)], unsupported def is]
      -- the body of @toc is set at the top (root ADR 0850)
      Block _ _ _ (TocBlock _ held) -> concatMap top held
      b -> nested b
    -- the paragraphs of the frames among blocks
    nested b = case blockBody b of
      FrameBlock name bs -> [warn sp | Just f <- [Map.lookup name (stFrames style)], Just def <- [paraStyle style (frParagraphStyle f)], Block sp _ _ (Paragraph _ is) <- bs, unsupported def is]
      BulletList items -> concatMap nested (concatMap itemBlocks items)
      OrderedList items -> concatMap nested (concatMap itemBlocks items)
      DefList gs -> concatMap nested (concat (concatMap dgDefs gs))
      _ -> []
    refValues r = [(k, case v of StyleWord w -> LocalWord w; StyleString t -> LocalString t) | (k, v) <- Map.toAscList (styleRefKeys r)]
    draws = \case
      Text _ t -> not (T.null t)
      QuoteMark {} -> True
      CharStyle _ _ xs -> any draws xs
      OpenTypeFeatures _ _ _ xs -> any draws xs
      FontAxes _ _ _ xs -> any draws xs
      FontFallback _ _ xs -> any draws xs
      Outlined _ xs -> any draws xs
      Color _ _ xs -> any draws xs
      Lang _ _ xs -> any draws xs
      Link _ _ xs -> any draws xs
      Resolved _ _ _ xs -> any draws xs
      IndexMark {} -> False
      ProofComment {} -> False
      ChannelItem {} -> False
      _ -> True

-- ------------------------------------------------------------------ boxes (root ADR 0661)

{- | The box of a regex style: the kind of the regex style or else of its
character style, none when neither writes one; the width of the regex
style, of the character style, or else 1, above 0 (one of 0 or less is
G03338, and sets no box); the tracking inside of the character style.
-}
ruleBox :: Style -> RegexStyleDef -> Maybe InlineBox
ruleBox style d = do
  let cs = charStyle style (rdStyle d)
  kind <- rdBox d <|> (cs >>= csBox)
  let boxWidth = fromMaybe 1 (rdBoxWidth d <|> (cs >>= csBoxWidth))
  if boxWidth > 0
    then Just (InlineBox (case kind of CharBoxFit -> BoxFit; CharBoxTcy -> BoxTcy) boxWidth (cs >>= csInnerTracking))
    else Nothing

-- | The box of the i-th regex style of a list.
ruleBoxOf :: [(Regex, Text, Maybe InlineBox)] -> Int -> Maybe InlineBox
ruleBoxOf rs i = case drop i rs of
  (_, _, b) : _ -> b
  [] -> Nothing

{- | A match of a regex style in a paragraph and what came of it (root ADR
0661): the index of the regex style from 0, the characters of the target
it covers [from, to), the places of the source of those characters (the
bytes of each file, those next to each other joined; characters Golem
made have none), whether its character style is laid on it, whether it
is set in a box, the width of the box of its regex style, why (boxed,
no-box, replacement, ruby, grapheme, manual or overlap), and the regex
style whose box took its place.
-}
data RegexCandidate = RegexCandidate
  { rcRule :: !Int,
    rcFrom :: !Int,
    rcTo :: !Int,
    rcSpans :: ![SrcSpan],
    rcStyled :: !Bool,
    rcBoxed :: !Bool,
    rcWidth :: !(Maybe Rational),
    rcReason :: !Text,
    rcConflict :: !(Maybe Int)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The matches of the regex styles of a paragraph, all decided first: a
match of a regex style with a box that is not set in one is a run with a
character Golem replaced (an element that is not text, U+FFFC), a run on
the base of a ruby, a run that splits a grapheme, or a run with an
element written by hand (a style, a link, a line break, a kern or a mark
between its characters). The others are taken from the last regex style
to the first, from left to right in each; one that overlaps a box taken
is left out whole, one next to it is not. In the order of their starts,
then of their regex styles.
-}
candidatesOf :: [(Regex, Text, Maybe InlineBox)] -> [Inline] -> [RegexCandidate]
candidatesOf rs is =
  let target = T.concat (map targetOf is)
      kinds = IntMap.fromList (zip [0 ..] (concatMap kindsOf is))
      cuts = cutsOf 0 is
      origins = concatMap originsOf is
      bounds = Set.fromList (scanl (+) 0 (map T.length (graphemeClusters target)))
      found = [(i, a, b) | (i, (r, _, _)) <- zip [0 :: Int ..] rs, (a, b) <- matches r target]
      kindAt p = IntMap.findWithDefault Nothing p kinds
      refused :: (Int, Int) -> Maybe Text
      refused (a, b)
        | any ((== Just "replacement") . kindAt) [a .. b - 1] = Just "replacement"
        | any ((== Just "ruby") . kindAt) [a .. b - 1] = Just "ruby"
        | Set.notMember a bounds || Set.notMember b bounds = Just "grapheme"
        | any (isJust . kindAt) [a .. b - 1] || any (\c -> c > a && c < b) cuts = Just "manual"
        | otherwise = Nothing
      -- the boxes taken, from the last regex style to the first, left to right
      taken = foldl' take' [] (sortOn (\(i, a, _) -> (Down i, a)) [f | f@(i, _, _) <- found, isJust (ruleBoxOf rs i)])
      take' acc (i, a, b)
        | isJust (refused (a, b)) = acc
        | any (\(_, a', b') -> a < b' && a' < b) acc = acc
        | otherwise = (i, a, b) : acc
      candidate (i, a, b) =
        let box = ruleBoxOf rs i
            (boxed, reason, conflict)
              | isNothing box = (False, "no-box", Nothing)
              | (i, a, b) `elem` taken = (True, "boxed", Nothing)
              | Just why <- refused (a, b) = (False, why, Nothing)
              | otherwise = (False, "overlap", fmap (\(j, _, _) -> j) (find (\(_, a', b') -> a < b' && a' < b) taken))
         in RegexCandidate i a b (joinSpans (take (b - a) (drop a origins))) True boxed (ibWidth <$> box) reason conflict
   in map candidate (sortOn (\(i, a, _) -> (a, i)) found)

{- | Why each character of the target of the inlines cannot be in a box,
Nothing for a character of a text at the top of the paragraph.
-}
kindsOf :: InlineF r -> [Maybe Text]
kindsOf x = case x of
  Text _ t -> [if c == '\xFFFC' then Just "replacement" else Nothing | c <- T.unpack t]
  Ruby {} -> replicate (width x) (Just "ruby")
  _ | targetOf x == T.replicate (width x) "\xFFFC" -> replicate (width x) (Just "replacement")
  _ -> replicate (width x) (Just "manual")

-- | The places between two characters of the target where an element without a character is.
cutsOf :: Int -> [InlineF r] -> [Int]
cutsOf _ [] = []
cutsOf p (x : xs) = [p | width x == 0, not (isText x)] <> cutsOf (p + width x) xs
  where
    isText = \case
      Text {} -> True
      _ -> False

-- | The place in the source of each character of the target of an inline, when it has one.
originsOf :: InlineF r -> [Maybe SrcSpan]
originsOf x = case x of
  Text sp t -> fromMaybe (Nothing <$ T.unpack t) (tracedCharacters (verbatimOrigins sp t) t)
  Ruby _ _ a -> concatMap originsOf (raBase a)
  Kenten _ _ xs -> concatMap originsOf xs
  Color _ _ xs -> concatMap originsOf xs
  CharStyle _ _ xs -> concatMap originsOf xs
  OpenTypeFeatures _ _ _ xs -> concatMap originsOf xs
  FontAxes _ _ _ xs -> concatMap originsOf xs
  Link _ _ xs -> concatMap originsOf xs
  Lang _ _ xs -> concatMap originsOf xs
  Resolved _ _ _ xs -> concatMap originsOf xs
  Distribute _ _ xs -> concatMap originsOf xs
  Boxed _ _ xs -> concatMap originsOf xs
  _ -> replicate (width x) Nothing

-- | The places of characters as ranges of bytes: those next to each other in a file joined.
joinSpans :: [Maybe SrcSpan] -> [SrcSpan]
joinSpans = reverse . foldl' step [] . catMaybes
  where
    step (s : rest) o
      | spanFile s == spanFile o && spanEnd s == spanStart o = mkSpan (spanFile s) (spanStart s) (spanEnd o) : rest
    step acc o = mkSpan (spanFile o) (spanStart o) (spanEnd o) : acc

{- | The inlines with the runs of the boxes taken set in their boxes: the
characters of each are of texts at the top of the paragraph, a text
split where a box starts or ends; the span of a box runs from its first
text to its last.
-}
boxRuns :: [(Int, Int, InlineBox)] -> [Inline] -> [Inline]
boxRuns [] is = is
boxRuns boxes is = concatMap run (groupBy (\a b -> isJust (fst a) && fst a == fst b) (pieces 0 is))
  where
    boxAt p = find (\(_, (a, b, _)) -> a <= p && p < b) (zip [0 :: Int ..] boxes)
    pieces _ [] = []
    pieces p (x : xs) = case x of
      Text sp t
        | not (T.null t) ->
            [ (fst <$> boxAt i, Text (sliceOrigins sp t (i - p) (i - p + length grp)) (T.pack (map snd grp)))
            | grp@((i, _) : _) <- groupBy (\a b -> fmap fst (boxAt (fst a)) == fmap fst (boxAt (fst b))) (zip [p ..] (T.unpack t))
            ]
              <> pieces (p + T.length t) xs
      _ -> (Nothing, x) : pieces (p + width x) xs
    run = \case
      ps@((Just k, _) : _)
        | (_, (_, _, b)) : _ <- drop k (zip [0 :: Int ..] boxes) ->
            let xs = map snd ps
             in [Boxed (spanAcross xs) b xs]
      ps -> map snd ps
    spanAcross xs = case (xs, reverse xs) of
      (x : _, y : _) -> mkSpan (spanFile (spanOf x)) (spanStart (spanOf x)) (spanEnd (spanOf y))
      _ -> mkSpan (FileId 0) 0 0
