{- | The text outside the body (root ADR 0789): inlines made characters,
for a key, a bookmark or metadata, and the inlines that a text which is
set in another place cannot hold.
-}
module Golem.Doc.Plain
  ( inlineTextWith,
    placedInline,
    deferredInline,
    unlikeText,
    anchoredInline,
    drawsNothing,
    unconvertedStyle,
    unconvertedBracketed,
  )
where

import Data.Char (isSpace)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR

{- | The character style of the tag set in place of what an import could not
convert (root ADR 0834, 'Golem.Doc.Unconverted').
-}
unconvertedStyle :: Text
unconvertedStyle = "golem:unconverted"

-- | The words of a tag between the brackets it has where it has no ground.
unconvertedBracketed :: Text -> Text
unconvertedBracketed t = "【" <> t <> "】"

{- | The plain text of an inline, with the text of a number given: the
notations of numbers are in golem-numerals, which the library of golem-doc
does not depend on (root ADR 0173).
-}
inlineTextWith :: (Rational -> Text) -> InlineF r -> Text
inlineTextWith number = text
  where
    text :: InlineF s -> Text
    text = \case
      Text _ t -> t
      QuoteMark _ _ t -> t
      Ruby _ _ a -> foldMap text (raBase a)
      Kenten _ _ xs -> foldMap text xs
      Color _ _ xs -> foldMap text xs
      CharStyle _ name xs
        | name == unconvertedStyle -> unconvertedBracketed (foldMap text xs)
        | otherwise -> foldMap text xs
      OpenTypeFeatures _ _ _ xs -> foldMap text xs
      FontAxes _ _ _ xs -> foldMap text xs
      FontFallback _ _ xs -> foldMap text xs
      Outlined _ xs -> foldMap text xs
      VariationGlyph _ base selector _ -> T.pack [base, selector]
      DirectCid _ _ _ _ fallback -> fallback
      Link _ _ xs -> foldMap text xs
      Lang _ _ xs -> foldMap text xs
      Resolved _ _ _ xs -> foldMap text xs
      Distribute _ _ xs -> foldMap text xs
      Boxed _ _ xs -> foldMap text xs
      Tcy _ t -> case t of TcyLiteral literal -> literal; TcyNumber q -> number q
      Warichu _ t -> t
      Upright _ t -> t
      InlineUnit _ _ t -> t
      Number _ n _ -> number n
      -- a fill is a space (root ADR 0491)
      Fill _ -> " "
      MathInline _ src _ -> src
      DisplayMath _ _ m -> mathBlockSource m
      TikzInline _ alt _ _ -> alt
      HideInline _ _ -> "黒塗り"
      _ -> ""

{- | Whether an inline is, or holds at any depth, one that stands for its
own place or only at the top of a paragraph (root ADR 0789): a note, an
index mark, a citation, a reference, a channel item or a line break. The
text of a term is set in the index, where none of them means anything.
-}
placedInline :: InlineF r -> Bool
placedInline = holds $ \case
  Note {} -> True
  Sidenote {} -> True
  Endnote {} -> True
  IndexMark {} -> True
  Cite {} -> True
  Ref {} -> True
  Resolved {} -> True
  ChannelItem {} -> True
  LineBreak {} -> True
  _ -> False

{- | Whether the text of an inline is known only with the numbers of the
whole book: it is, or holds at any depth, an expression not yet evaluated.
-}
deferredInline :: InlineF r -> Bool
deferredInline = holds $ \case
  Deferred {} -> True
  _ -> False

{- | Whether the characters of an inline are not what it shows (root ADR
0790): it is, or holds at any depth, a formula, a picture of TikZ, a
blacked-out width or a fill.
-}
unlikeText :: InlineF r -> Bool
unlikeText = holds $ \case
  MathInline {} -> True
  DisplayMath {} -> True
  TikzInline {} -> True
  HideInline {} -> True
  Fill {} -> True
  _ -> False

{- | Whether an inline is, or holds at any depth, one that a copy of a title
drops (root ADR 0857, 'withoutAnchors'): a note, an index mark or a channel
item.
-}
anchoredInline :: InlineF r -> Bool
anchoredInline = holds $ \case
  Note {} -> True
  Sidenote {} -> True
  Endnote {} -> True
  IndexMark {} -> True
  ChannelItem {} -> True
  Resolved _ _ _ xs -> any anchoredInline xs
  _ -> False

{- | Whether inlines draw no character, formula nor picture (root ADR 0857):
nothing, spaces, or elements around nothing else.
-}
drawsNothing :: [InlineF r] -> Bool
drawsNothing = not . any draws
  where
    draws :: InlineF s -> Bool
    draws = holds $ \case
      Text _ t -> inked t
      QuoteMark _ _ t -> inked t
      Tcy _ (TcyLiteral t) -> inked t
      Tcy _ (TcyNumber _) -> True
      Warichu _ t -> inked t
      Upright _ t -> inked t
      InlineUnit _ _ t -> inked t
      Resolved _ _ _ xs -> any draws xs
      VariationGlyph {} -> True
      DirectCid {} -> True
      Number {} -> True
      Ref {} -> True
      Deferred {} -> True
      Cite {} -> True
      Note {} -> True
      Sidenote {} -> True
      Endnote {} -> True
      MathInline {} -> True
      DisplayMath {} -> True
      TikzInline {} -> True
      HideInline {} -> True
      _ -> False
    inked = T.any (not . isSpace)

-- | Whether an inline or one at any depth in its text is one asked for.
holds :: (forall s. InlineF s -> Bool) -> InlineF r -> Bool
holds asked i =
  asked i || case i of
    Ruby _ _ a -> any (holds asked) (raBase a)
    Kenten _ _ xs -> any (holds asked) xs
    Color _ _ xs -> any (holds asked) xs
    CharStyle _ _ xs -> any (holds asked) xs
    OpenTypeFeatures _ _ _ xs -> any (holds asked) xs
    FontAxes _ _ _ xs -> any (holds asked) xs
    FontFallback _ _ xs -> any (holds asked) xs
    Outlined _ xs -> any (holds asked) xs
    Link _ _ xs -> any (holds asked) xs
    Lang _ _ xs -> any (holds asked) xs
    Distribute _ _ xs -> any (holds asked) xs
    Boxed _ _ xs -> any (holds asked) xs
    _ -> False
