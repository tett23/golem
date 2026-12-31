{-# LANGUAGE MultiWayIf #-}

{- | The nodes of a LaTeX manuscript arranged as Golem writes them (root ADR
0835): the labels with what they name, the figures, the tables and the
theorems of their environments, and the environments that are not written
marked with why.
-}
module Golem.Markdown.LaTeX.Arrange
  ( arrange,
    blankNode,
    displayedSource,
    texNodeSpan,
    texSubnodes,
    placedLabels,
    labelNames,
    renameLabels,
  )
where

import Control.Applicative ((<|>))
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace, toLower)
import Data.List (partition, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe, maybeToList)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Foreign (dropWord8, lengthWord8, takeWord8)
import Golem.Markdown.LaTeX.Macro (Lexeme (..), nextLexeme, readGroup, skipArgumentSpace)
import Golem.Markdown.LaTeX.Syntax
import Golem.Markdown.Math (mathCommand)
import Golem.Math.Syntax (Display (..), DisplayRow (..), MathDiag, mathDiagnostic, parseDisplayWithDiags, parseMathWithDiags)
import Golem.Syntax.Diagnostic (Diagnostic (..))
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.Syntax.Text (tshow)
import Peg.Runtime (Pos (..), Span (..))

{- | The nodes with their labels and environments in place. The first argument
is the text of a range, the second the environments that @\\newtheorem@
declares.
-}
arrange :: (Span -> Text) -> Set Text -> [TexNode] -> [TexNode]
arrange textOf theorems = nodes False
  where
    -- whether the nodes are in a list or a note, where a theorem has no head (root ADR 0855)
    nodes inside = withLabels . map (node inside)

    -- a label after a heading names it
    withLabels = \case
      TexSection sp level star Nothing content : rest
        | (between, TexLabel _ l : after) <- span blankNode rest -> TexSection sp level star (Just l) content : between <> withLabels after
      n : rest -> n : withLabels rest
      [] -> []

    node inside = \case
      TexSection sp level star label content -> let (inner, others) = takeLabel content in TexSection sp level star (label <|> inner) (nodes inside others)
      TexEmph sp xs -> TexEmph sp (nodes inside xs)
      TexStrong sp xs -> TexStrong sp (nodes inside xs)
      TexFootnote sp xs -> TexFootnote sp (nodes True xs)
      TexHref sp url xs -> TexHref sp url (nodes inside xs)
      TexItemize sp before items -> TexItemize sp before [TexItem (nodes True xs) | TexItem xs <- items]
      TexEnumerate sp before items -> TexEnumerate sp before [TexItem (nodes True xs) | TexItem xs <- items]
      TexDescription sp items -> TexDescription sp [TexDescItem (nodes True <$> l) (nodes True xs) | TexDescItem l xs <- items]
      TexTabular sp pos spec parts -> TexTabular sp pos spec [case part of TexCellNode n -> TexCellNode (node inside n); _ -> part | part <- parts]
      TexCaption sp xs -> TexCaption sp (nodes inside xs)
      TexDisplayMath sp env _ body -> displayed sp env body
      TexInlineMath sp body
        | T.all isSpace written -> TexRaw sp "式が空です"
        | not (null (formulaLabels body)) -> TexRaw sp "行の中の式にはラベルを付けられません"
        | Just why <- unreadable (snd (parseMathWithDiags Map.empty written)) written -> TexRaw sp why
        where
          written = T.drop 6 (T.dropEnd 1 (mathCommand body))
      TexCite sp keys | any T.null (citeKeys keys) -> TexRaw sp "文献のキーとして読めません"
      TexRuby sp base reading
        | not (all plain base) || T.any (`elem` ("\\{}$" :: String)) reading || T.null (T.strip reading) || all blankNode base -> TexRaw sp "親文字と読みの、文字だけのルビではありません"
      TexEnvironment sp name option inner -> environment inside sp name option inner
      n -> n

    environment inside sp name option inner
      | name `elem` ["figure", "table"] = either (TexRaw sp) (if name == "figure" then TexFigure sp else TexTable sp) (float name option (map (node inside) inner))
      | name `elem` ["center", "flushright"], isNothing option = TexAligned sp name (nodes inside inner)
      | name `Set.member` theorems =
          if
            | Just _ <- option -> TexRaw sp "題のある定理の写し方が決まっていません"
            | inside -> TexRaw sp "リストと注の中の定理には、頭書きが付きません"
            | startsParagraph content -> TexTheorem sp name label content
            | Just why <- firstFormula -> TexRaw sp ("定理の先頭の数式を写せません。" <> why)
            | otherwise -> TexRaw sp "段落か数式で始まらない定理の写し方が決まっていません"
      | otherwise = TexRaw sp "対応していません"
      where
        (label, others) = takeLabel inner
        content = nodes inside others
        -- why the formula that a theorem starts with is a mark
        firstFormula = listToMaybe [why | TexRaw at why <- take 1 (dropWhile writesNothing content), TexDisplayMath from _ _ _ <- others, from == at]

    -- the head of a theorem is part of its first paragraph, or of the formula there (root ADR 0855)
    startsParagraph xs = case dropWhile writesNothing xs of
      [] -> False
      n : _ -> case n of
        TexRaw sp _ -> not (displayedSource (textOf sp))
        TexText {} -> True
        TexEmph {} -> True
        TexStrong {} -> True
        TexFootnote {} -> True
        TexLabel {} -> True
        TexRef {} -> True
        TexHref {} -> True
        TexUrl {} -> True
        TexInlineMath {} -> True
        TexDisplayMath {} -> True
        TexCite {} -> True
        TexRuby {} -> True
        TexVerb {} -> True
        _ -> False
    writesNothing = \case
      TexDropped {} -> True
      TexLineBreak _ -> True
      TexVerb _ body -> T.null body
      n -> blankNode n

    float name placement inEnvironment
      | [content] <- contents, null others, length captions <= 1, length labels <= 1, all oneLined captions = Right (TexFloat placement dropped content (listToMaybe captions) (listToMaybe labels))
      | otherwise = Left ("`" <> name <> "` に写せるのは、" <> (if name == "figure" then "画像一つ" else "`tabular` 一つ") <> "とキャプションとラベルだけです")
      where
        inner = concatMap centred inEnvironment
        -- center in a figure or a table is as centering is
        centred = \case
          TexAligned (Span from _) "center" xs -> let begin = "\\begin{center}" in TexDropped (Span from from {posOffset = posOffset from + T.length begin}) begin : concatMap centred xs
          n -> [n]
        (contents, afterContents) = partition isContent (filter (not . blankNode) inner)
        (dropped, afterDropped) = partition (\case TexDropped {} -> True; _ -> False) afterContents
        captions = mapMaybe captionOf afterDropped
        labels = [l | TexLabel _ l <- afterDropped]
        others = [() | n <- afterDropped, not (isLabel n), isNothing (captionOf n)]
        isContent = \case
          TexIncludeGraphics {} -> name == "figure"
          TexTabular {} -> name == "table"
          _ -> False
        isLabel = \case
          TexLabel {} -> True
          _ -> False
        -- a caption with a short form is a mark in the place of the caption
        captionOf = \case
          TexCaption _ xs -> Just xs
          n@(TexRaw sp _) | "\\caption[" `T.isPrefixOf` textOf sp -> Just [n]
          _ -> Nothing
        -- the caption of a table is on one line, and a mark has its source as it is
        oneLined xs = name == "figure" || and [not (T.any (`elem` ("\r\n" :: String)) (textOf sp)) | TexRaw sp _ <- concatMap texSubnodes xs]

    plain = \case
      TexText _ _ -> True
      _ -> False

-- | Whether a source is an environment or a displayed formula, which is no part of a line of text.
displayedSource :: Text -> Bool
displayedSource t = any (`T.isPrefixOf` t) ["\\begin{", "$$", "\\["]

-- | A node that says nothing: a comment, a blank line, or spaces.
blankNode :: TexNode -> Bool
blankNode = \case
  TexComment _ -> True
  TexParagraphBreak _ -> True
  TexText _ t -> T.all isSpace t
  _ -> False

-- | The first label right in the nodes, and the others.
takeLabel :: [TexNode] -> (Maybe Text, [TexNode])
takeLabel xs = case break (\case TexLabel {} -> True; _ -> False) xs of
  (before, TexLabel _ l : after) -> (Just l, before <> after)
  _ -> (Nothing, xs)

{- | A formula of its own lines as Golem writes it, or a mark where Golem cannot
read it. It has a number where TeX gives it one: a formula without a number is
@equation*@, whose rows Golem does not number, and the lines of @multline@ but
the one with the number have @\\notag@. The label of an equation is before it,
and those of the rows of the other environments stay in them. A label of what
has no number has nothing to name.
-}
displayed :: Span -> Text -> Text -> TexNode
displayed sp env body
  | any ("```" `T.isPrefixOf`) (T.split (`elem` ("\r\n" :: String)) written) = TexRaw sp "式に ``` で始まる行があります"
  | Just why <- listToMaybe (mapMaybe notRead (written : [plain | oneRow])) = TexRaw sp why
  | oneRow = TexDisplayMath sp env (TexMathLabels (listToMaybe kept) [] lost) written
  | otherwise = TexDisplayMath sp env (TexMathLabels Nothing kept lost) written
  where
    oneRow = env `elem` ["", "equation", "equation*"]
    notRead t = unreadable (snd (parseDisplayWithDiags Map.empty t)) t
    within name t = "\\begin{" <> name <> "}" <> t <> "\\end{" <> name <> "}"

    source = within (if T.null env then "equation*" else env) body
    labels = formulaLabels source
    Display rows = fst (parseDisplayWithDiags Map.empty source)
    -- whether a reference to the row has a number; \tag* has none in Golem
    numbered r = maybe (drNumbered r) (not . ("\x1d" `T.isPrefixOf`)) (drTag r)
    isTagged = isJust . drTag

    -- the labels that stay, by where they are, each the first of its number
    keptLabels
      | oneRow || broken = take 1 [l | any numbered (if broken then lineNumber else rows), l <- labels]
      | otherwise = [l | r <- rows, numbered r, isJust (drLabel r), Just l@(from, _, _) <- [snd <$> Map.lookupGE (fst (drSpan r)) labelsAt], from < snd (drSpan r)]
    labelsAt = Map.fromList [(from, l) | l@(from, _, _) <- labels]
    keptAt = Set.fromList [from | (from, _, _) <- keptLabels]
    kept = [l | (_, _, l) <- keptLabels]
    lost = [l | (from, _, l) <- labels, from `Set.notMember` keptAt]

    -- the row of multline that has its number: the one with a tag, or the last
    broken = env `elem` ["multline", "multline*"]
    lineNumber = case filter isTagged rows of
      r : _ -> [r]
      [] | all drNumbered rows -> take 1 (reverse rows)
      _ -> []

    plain = edited body [(from - shift, to - shift, "") | (from, to, _) <- labels]
      where
        shift = lengthWord8 source - lengthWord8 (body <> "\\end{" <> (if T.null env then "equation*" else env) <> "}")
    written
      | env == "equation" = plain
      | oneRow = within "equation*" plain
      | broken = lined (edited source (sortOn (\(from, to, _) -> (from, to)) ([(from, to, "") | (from, to, _) <- labels] <> concatMap lineEdit rows)))
      | otherwise = edited source [(from, to, "") | (from, to, _) <- labels, from `Set.notMember` keptAt]
    lineEdit r
      -- by the place: the cells could have macros that grow without a limit
      | drSpan r `elem` map drSpan lineNumber = [(at, at, "\\label{" <> l <> "}") | l <- kept]
      | env == "multline" && not (null lineNumber) = [(at, at, "\\notag ")]
      | otherwise = []
      where
        at = fst (drSpan r)
    -- a line without a number leaves the whole without one
    lined t
      | env == "multline" && null lineNumber = within "multline*" (T.drop (T.length "\\begin{multline}") (T.dropEnd (T.length "\\end{multline}") t))
      | otherwise = t

-- | The text with its ranges of bytes, in order, replaced.
edited :: Text -> [(Int, Int, Text)] -> Text
edited t = T.concat . go 0
  where
    go at = \case
      [] -> [dropWord8 (fromIntegral at) t]
      (from, to, new) : rest -> takeWord8 (fromIntegral (from - at)) (dropWord8 (fromIntegral at) t) : new : go to rest

{- | Why Golem cannot read a formula (root ADR 0835), from what its parser says
of it. A formula that defines commands is not read: its macros could grow
without a limit.
-}
unreadable :: [MathDiag] -> Text -> Maybe Text
unreadable diagnostics formula
  | any (`elem` ["newcommand", "renewcommand", "DeclareMathOperator"]) (commands formula) = Just "式の中に命令の定義があります"
  | otherwise = (\d -> "Golem の数式では組めません: " <> diagMessage (mathDiagnostic (mkSpan (FileId 0) 0 0) d)) <$> listToMaybe diagnostics
  where
    commands t = case nextLexeme False t of
      Nothing -> []
      Just (Command name, _, rest) -> name : commands rest
      Just (_, _, rest) -> commands rest

-- | The labels of a formula, each with its range of bytes.
formulaLabels :: Text -> [(Int, Int, Text)]
formulaLabels whole = go whole
  where
    at rest = lengthWord8 whole - lengthWord8 rest
    go t = case nextLexeme False t of
      Nothing -> []
      Just (Command "label", _, rest) | Just (label, after) <- readGroup (skipArgumentSpace rest) -> (at t, at after, label) : go after
      Just (_, _, rest) -> go rest

-- | A formula with the labels of its rows by other names.
renameLabels :: (Text -> Text) -> Text -> Text
renameLabels name formula = edited formula [(from, to, "\\label{" <> name label <> "}") | (from, to, label) <- formulaLabels formula]

-- | The keys of a citation.
citeKeys :: Text -> [Text]
citeKeys = map T.strip . T.splitOn ","

-- | The labels that have something to name, each with where it is, in order.
placedLabels :: [TexNode] -> [(Text, Span)]
placedLabels = concatMap $ \n ->
  map
    (,texNodeSpan n)
    ( case n of
        TexSection _ _ _ l _ -> maybeToList l
        TexDisplayMath _ _ ls _ -> maybeToList (mathLabel ls) <> mathRowLabels ls
        TexFigure _ f -> maybeToList (floatLabel f)
        TexTable _ f -> maybeToList (floatLabel f)
        TexTheorem _ _ l _ -> maybeToList l
        _ -> []
    )
    <> placedLabels (children n)

{- | The names of Golem for labels, in order (root ADR 0835): capitals are
small letters, each run of the characters that Golem does not take is one
hyphen, and a name that is taken has a number after it.
-}
labelNames :: [Text] -> Map Text Text
labelNames = fst . foldl add (Map.empty, Set.empty)
  where
    add (names, taken) label
      | label `Map.member` names = (names, taken)
      | otherwise = (Map.insert label name names, Set.insert name taken)
      where
        base = let written = squeezed label in if T.null written then "label" else written
        name = fromMaybe base (listToMaybe [n | n <- base : [base <> "-" <> tshow k | k <- [2 :: Int ..]], n `Set.notMember` taken])
    squeezed t = case T.uncons t of
      Nothing -> ""
      Just (c, rest)
        | allowed c -> let (these, others) = T.span allowed t in T.map lower these <> squeezed others
        | otherwise -> "-" <> squeezed (T.dropWhile (not . allowed) rest)
    lower c = if isAsciiUpper c then toLower c else c
    allowed c = isAsciiLower c || isAsciiUpper c || isDigit c || c == '-' || c == '_'

-- | A node and the nodes in it.
texSubnodes :: TexNode -> [TexNode]
texSubnodes n = n : concatMap texSubnodes (children n)

children :: TexNode -> [TexNode]
children = \case
  TexSection _ _ _ _ xs -> xs
  TexEmph _ xs -> xs
  TexStrong _ xs -> xs
  TexFootnote _ xs -> xs
  TexHref _ _ xs -> xs
  TexItemize _ before items -> before <> concat [xs | TexItem xs <- items]
  TexEnumerate _ before items -> before <> concat [xs | TexItem xs <- items]
  TexDescription _ items -> concat [fromMaybe [] l <> xs | TexDescItem l xs <- items]
  TexTabular _ _ _ parts -> [x | TexCellNode x <- parts]
  TexCaption _ xs -> xs
  TexRuby _ xs _ -> xs
  TexEnvironment _ _ _ xs -> xs
  TexFigure _ f -> floatContent f : fromMaybe [] (floatCaption f)
  TexTable _ f -> floatContent f : fromMaybe [] (floatCaption f)
  TexTheorem _ _ _ xs -> xs
  TexAligned _ _ xs -> xs
  _ -> []

texNodeSpan :: TexNode -> Span
texNodeSpan = \case
  TexSection sp _ _ _ _ -> sp
  TexParagraphBreak sp -> sp
  TexText sp _ -> sp
  TexEmph sp _ -> sp
  TexStrong sp _ -> sp
  TexFootnote sp _ -> sp
  TexLabel sp _ -> sp
  TexRef sp _ -> sp
  TexIncludeGraphics sp _ _ -> sp
  TexHref sp _ _ -> sp
  TexUrl sp _ -> sp
  TexInlineMath sp _ -> sp
  TexDisplayMath sp _ _ _ -> sp
  TexItemize sp _ _ -> sp
  TexEnumerate sp _ _ -> sp
  TexDescription sp _ -> sp
  TexVerbatim sp _ -> sp
  TexTabular sp _ _ _ -> sp
  TexTikz sp _ -> sp
  TexCaption sp _ -> sp
  TexCite sp _ -> sp
  TexRuby sp _ _ -> sp
  TexVerb sp _ -> sp
  TexLineBreak sp -> sp
  TexPageBreak sp -> sp
  TexContents sp -> sp
  TexBibliography sp _ -> sp
  TexDropped sp _ -> sp
  TexEnvironment sp _ _ _ -> sp
  TexFigure sp _ -> sp
  TexTable sp _ -> sp
  TexTheorem sp _ _ _ -> sp
  TexAligned sp _ _ -> sp
  TexRaw sp _ -> sp
  TexComment sp -> sp
