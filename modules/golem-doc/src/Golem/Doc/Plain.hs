{- | The text outside the body (root ADR 0789): inlines made characters,
for a key, a bookmark or metadata, and the inlines that a text which is
set in another place cannot hold.
-}
module Golem.Doc.Plain
  ( inlineText,
    placedInline,
    deferredInline,
  )
where

import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Numerals.Number (renderIRNumber)

-- | The plain text of inlines (used for titles in plain contexts).
inlineText :: InlineF r -> Text
inlineText = \case
  Text _ t -> t
  QuoteMark _ _ t -> t
  Ruby _ _ a -> foldMap inlineText (raBase a)
  Kenten _ _ xs -> foldMap inlineText xs
  Color _ _ xs -> foldMap inlineText xs
  CharStyle _ _ xs -> foldMap inlineText xs
  OpenTypeFeatures _ _ _ xs -> foldMap inlineText xs
  FontAxes _ _ _ xs -> foldMap inlineText xs
  FontFallback _ _ xs -> foldMap inlineText xs
  Outlined _ xs -> foldMap inlineText xs
  VariationGlyph _ base selector _ -> T.pack [base, selector]
  DirectCid _ _ _ _ fallback -> fallback
  Link _ _ xs -> foldMap inlineText xs
  Lang _ _ xs -> foldMap inlineText xs
  Resolved _ _ _ xs -> foldMap inlineText xs
  Distribute _ _ xs -> foldMap inlineText xs
  Boxed _ _ xs -> foldMap inlineText xs
  Tcy _ t -> case t of TcyLiteral literal -> literal; TcyNumber q -> renderIRNumber q
  Warichu _ t -> t
  Upright _ t -> t
  InlineUnit _ _ t -> t
  Number _ n _ -> renderIRNumber n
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
