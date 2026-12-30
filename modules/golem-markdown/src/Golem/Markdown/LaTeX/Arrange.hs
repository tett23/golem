{-# LANGUAGE MultiWayIf #-}

{- | The nodes of a LaTeX manuscript arranged as Golem writes them (root ADR
0835): the labels with what they name, the figures, the tables and the
theorems of their environments, and the environments that are not written
marked with why.
-}
module Golem.Markdown.LaTeX.Arrange
  ( arrange,
    blankNode,
    texNodeSpan,
    texSubnodes,
    placedLabels,
    labelNames,
  )
where

import Control.Applicative ((<|>))
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace, toLower)
import Data.List (partition)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Markdown.LaTeX.Macro (readGroup)
import Golem.Markdown.LaTeX.Syntax
import Golem.Markdown.Math (mathCommand)
import Golem.Syntax.Text (tshow)
import Peg.Runtime (Span)

{- | The nodes with their labels and environments in place. The first argument
is the text of a range, the second the environments that @\\newtheorem@
declares.
-}
arrange :: (Span -> Text) -> Set Text -> [TexNode] -> [TexNode]
arrange textOf theorems = nodes
  where
    nodes = withLabels . map node

    -- a label after a heading names it
    withLabels = \case
      TexSection sp level star Nothing content : rest
        | (between, TexLabel _ l : after) <- span blankNode rest -> TexSection sp level star (Just l) content : between <> withLabels after
      n : rest -> n : withLabels rest
      [] -> []

    node = \case
      TexSection sp level star label content -> let (inner, others) = takeLabel content in TexSection sp level star (label <|> inner) (nodes others)
      TexEmph sp xs -> TexEmph sp (nodes xs)
      TexStrong sp xs -> TexStrong sp (nodes xs)
      TexFootnote sp xs -> TexFootnote sp (nodes xs)
      TexHref sp url xs -> TexHref sp url (nodes xs)
      TexItemize sp items -> TexItemize sp [TexItem (nodes xs) | TexItem xs <- items]
      TexEnumerate sp items -> TexEnumerate sp [TexItem (nodes xs) | TexItem xs <- items]
      TexDescription sp items -> TexDescription sp [TexDescItem (nodes <$> l) (nodes xs) | TexDescItem l xs <- items]
      TexTabular sp pos spec parts -> TexTabular sp pos spec [case part of TexCellNode n -> TexCellNode (node n); _ -> part | part <- parts]
      TexCaption sp xs -> TexCaption sp (nodes xs)
      TexDisplayMath sp "equation" Nothing body | Just (l, others) <- equationLabel body -> TexDisplayMath sp "equation" (Just l) others
      TexInlineMath sp body | T.all isSpace (T.drop 6 (T.dropEnd 1 (mathCommand body))) -> TexRaw sp "式が空です"
      TexCite sp keys | any T.null (citeKeys keys) -> TexRaw sp "文献のキーとして読めません"
      TexRuby sp base reading
        | not (all plain base) || T.any (`elem` ("\\{}$" :: String)) reading || T.null (T.strip reading) || all blankNode base -> TexRaw sp "親文字と読みの、文字だけのルビではありません"
      TexEnvironment sp name option inner -> environment sp name option inner
      n -> n

    environment sp name option inner
      | name `elem` ["figure", "table"] = either (TexRaw sp) (if name == "figure" then TexFigure sp else TexTable sp) (float name option (map node inner))
      | name `elem` ["center", "flushright"], isNothing option = TexAligned sp name (nodes inner)
      | name `Set.member` theorems =
          if
            | not (styleName name) -> TexRaw sp "名前を段落スタイルの名前にできません"
            | Just _ <- option -> TexRaw sp "題のある定理の写し方が決まっていません"
            | otherwise -> let (label, others) = takeLabel inner in TexTheorem sp name label (nodes others)
      | otherwise = TexRaw sp "対応していません"

    float name placement inner
      | [content] <- contents, null others, length captions <= 1, length labels <= 1, all oneLined captions = Right (TexFloat placement dropped content (listToMaybe captions) (listToMaybe labels))
      | otherwise = Left ("`" <> name <> "` に写せるのは、" <> (if name == "figure" then "画像一つ" else "`tabular` 一つ") <> "とキャプションとラベルだけです")
      where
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

-- | The one label of a formula, and the formula without it.
equationLabel :: Text -> Maybe (Text, Text)
equationLabel body = case T.breakOnAll "\\label{" body of
  [(before, rest)] | Just (label, after) <- readGroup (T.drop 6 rest) -> Just (label, before <> after)
  _ -> Nothing

-- | The keys of a citation.
citeKeys :: Text -> [Text]
citeKeys = map T.strip . T.splitOn ","

-- | Whether Golem can name a paragraph style so.
styleName :: Text -> Bool
styleName t = maybe False (isAsciiLower . fst) (T.uncons t) && T.all (\c -> isAsciiLower c || isDigit c || c == '-') t

-- | The labels that have something to name, each with where it is, in order.
placedLabels :: [TexNode] -> [(Text, Span)]
placedLabels = concatMap $ \n ->
  catMaybes
    [ (,texNodeSpan n) <$> case n of
        TexSection _ _ _ l _ -> l
        TexDisplayMath _ _ l _ -> l
        TexFigure _ f -> floatLabel f
        TexTable _ f -> floatLabel f
        TexTheorem _ _ l _ -> l
        _ -> Nothing
    ]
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
  TexItemize _ items -> concat [xs | TexItem xs <- items]
  TexEnumerate _ items -> concat [xs | TexItem xs <- items]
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
  TexItemize sp _ -> sp
  TexEnumerate sp _ -> sp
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
