{- | The mark of a citation in the text, in the default style of numbers
(docs/adr/0266). Every output sets the same pieces: the PDF and the plain
text join their text, the HTML links each number to its entry.
-}
module Golem.Doc.Citation
  ( CitePiece (..),
    citationPieces,
    affixPieces,
    citationText,
    citationOffsets,
    citationCount,
  )
where

import Control.DeepSeq (NFData)
import Data.Functor (void)
import Data.List (mapAccumL, sortOn)
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Doc.IR
import Golem.Doc.Plain (inlineTextWith)
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Span (SrcSpan)

{- | A piece of a mark: a number and the key it stands for, text, or the
label of a locator and its value (docs/adr/0277), which the PDF does not
break between and the HTML joins with U+00A0.
-}
data CitePiece
  = CiteNumber !Text !Int -- a number and the key it stands for
  | CiteReference !Text !Text -- a key and its explicitly formatted number
  | CiteNoteNumber !SrcSpan !Int !(Maybe Text) !(Maybe Text) -- first-note identity, S1 number, notation and preformatted value (root ADR 0470)
  | CiteText !Text -- text: brackets, separators, an unnumbered key
  | CiteInlines !Text ![Inline] -- text with markup: its characters, and what is set (root ADR 0790)
  | CiteLocator !Text !Text -- the label of a locator and its value: "pp." "5–7"
  | CiteLocatorFormatted !Text !Text !Text !Bool -- label, literal delimiter, value, and whether the label follows (root ADR 0480)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The pieces of the mark of a citation, from its items with their
numbers, in the order written:

1. Without a locator, the numbers ascending, three or more consecutive
   ones as @a–b@ (U+2013), the rest separated by @, @: @[1, 3–5, 7]@.
2. With a locator in any item, the items as written, separated by @; @,
   each number followed by @, @ and its locator: @[1, p. 5]@.
3. A page is @p. 5@, @p. xii@, and a range @pp. 5–7@; a range of equal
   ends is @p. 5@.

An item without a number stands as its key, after the numbers in rule 1;
the PDF sets it so, the HTML and the plain text leave the mark out. Literal
prefixes and suffixes stay with their item (root ADR 0385). A visible
affix prevents a run from hiding individual numbers; empty affixes do not.
-}
citationPieces :: (Rational -> Text) -> [(CiteItem r, Maybe Int)] -> [CitePiece]
citationPieces number items =
  [CiteText "["] <> body <> [CiteText "]"]
  where
    body
      | any (isJust . citLocator . fst) items = joinWith "; " (map located items)
      | any (hasAffix . fst) items =
          joinWith ", " (map located (sortOn snd [(i, Just n) | (i, Just n) <- items] <> [(i, Nothing) | (i, Nothing) <- items]))
      | otherwise =
          let numbered = sortOn snd [(citKey i, n) | (i, Just n) <- items]
              unnumbered = [[CiteText (citKey i)] | (i, Nothing) <- items]
           in joinWith ", " (map runPieces (runs numbered) <> unnumbered)
    hasAffix item = not (null (affixPieces number (citPrefix item) <> affixPieces number (citSuffix item)))
    located (i, n) =
      affixPieces number (citPrefix i)
        <> [maybe (CiteText (citKey i)) (CiteNumber (citKey i)) n]
        <> maybe [] (\l -> [CiteText ", ", locatorPiece l]) (citLocator i)
        <> affixPieces number (citSuffix i)
    runPieces = \case
      [(k, n)] -> [CiteNumber k n]
      run@((k, n) : _ : _ : _) | (k', n') <- last run -> [CiteNumber k n, CiteText "\x2013", CiteNumber k' n']
      run -> joinWith ", " [[CiteNumber k n] | (k, n) <- run]
    joinWith sep = \case
      [] -> []
      [x] -> x
      x : rest -> x <> [CiteText sep] <> joinWith sep rest

-- | The pieces of a prefix or a suffix: its text, or its inlines when it has markup (root ADR 0790). The text of a number is given, as to 'inlineTextWith'.
affixPieces :: (Rational -> Text) -> [InlineF r] -> [CitePiece]
affixPieces number inlines = case traverse plain inlines of
  Just texts -> [CiteText text | let text = T.concat texts, not (T.null text)]
  Nothing -> [CiteInlines (foldMap (inlineTextWith number) inlines) (map void inlines)]
  where
    plain = \case
      Text _ text -> Just text
      _ -> Nothing

-- | The runs of consecutive numbers of a list of ascending numbers.
runs :: [(Text, Int)] -> [[(Text, Int)]]
runs = foldr step []
  where
    step x@(_, n) = \case
      (r@((_, m) : _) : rest) | m == n + 1 -> (x : r) : rest
      rs -> [x] : rs

-- | The piece of a locator: the page in the default style, its label and its value (docs/adr/0277).
locatorPiece :: Locator -> CitePiece
locatorPiece (Locator label v) = case (label, v) of
  (LocatorPage, LocRange a b) | a /= b -> CiteLocator "pp." (tshow a <> "\x2013" <> tshow b)
  (LocatorPage, _) -> CiteLocator "p." (valueText v)
  -- the other kinds are not set yet and have no label: Validate stops them before an output
  (_, _) -> CiteText (valueText v)
  where
    valueText = \case
      LocNumber n -> tshow n
      LocRange a _ -> tshow a
      LocText t -> t
    tshow :: Integer -> Text
    tshow = T.pack . show

-- | The text of the pieces joined, as the PDF and the plain text set it.
citationText :: [CitePiece] -> Text
citationText = T.concat . map piece
  where
    piece = \case
      CiteNumber _ n -> T.pack (show n)
      CiteReference _ t -> t
      CiteNoteNumber _ n _ value -> fromMaybe (T.pack (show n)) value
      CiteText t -> t
      CiteInlines t _ -> t
      CiteLocator l v -> l <> " " <> v
      CiteLocatorFormatted label delimiter value after -> if after then value <> delimiter <> label else label <> delimiter <> value

{- | Offsets of direct children within one note; descendants inherit the
same starting offset. Nested note bodies belong to another context.
-}
citationOffsets :: [InlineF r] -> [(Int, InlineF r)]
citationOffsets = snd . mapAccumL (\n value -> (n + countInline value, (n, value))) 0

citationCount :: [InlineF r] -> Int
citationCount = sum . map countInline

countInline :: InlineF r -> Int
countInline = \case
  Cite {} -> 1
  Ruby _ _ a -> citationCount (raBase a)
  Kenten _ _ xs -> citationCount xs
  Color _ _ xs -> citationCount xs
  CharStyle _ _ xs -> citationCount xs
  OpenTypeFeatures _ _ _ xs -> citationCount xs
  FontAxes _ _ _ xs -> citationCount xs
  FontFallback _ _ xs -> citationCount xs
  Outlined _ xs -> citationCount xs
  Link _ _ xs -> citationCount xs
  Lang _ _ xs -> citationCount xs
  Resolved _ _ _ xs -> citationCount xs
  Distribute _ _ xs -> citationCount xs
  Boxed _ _ xs -> citationCount xs
  _ -> 0
