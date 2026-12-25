{- | The markup of a frame of a master page on one page (root ADR 0809): the
folio and the running head of the page in the places of the slots, and the
spaces at the ends beside a slot without a value left out.
-}
module Golem.Typeset.Flow.FrameMarkup
  ( fillMarkup,
  )
where

import Data.List (intercalate)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text qualified as T
import Golem.Assemble.FrameMarkup (FrameSlot, MarkupInlines (..))
import Golem.Doc.IR
import Golem.Syntax (SrcSpan)
import Golem.Typeset.Flow.Heads (inlinesInside, insideInline)

-- | An end of a paragraph.
data End = AtStart | AtEnd

{- | The paragraph of a markup, or none when nothing is left of it. The
function gives the lines of the value of a slot, none for a slot without a
value; the span is that of the breaks between them. An inline round a slot of
some lines is round each of the lines.
-}
fillMarkup :: SrcSpan -> (FrameSlot -> [[Inline]]) -> MarkupInlines -> [[Inline]]
fillMarkup site valueOf markup = [filled | not (null filled)]
  where
    filled = intercalate [LineBreak site] (NE.toList (segments (trimEnd AtEnd (trimEnd AtStart (miInlines markup)))))
    -- the lines of the value of a slot
    value :: Inline -> Maybe [[Inline]]
    value = \case
      LineBreak sp -> valueOf <$> Map.lookup sp (miSlots markup)
      _ -> Nothing
    withoutValue = maybe False null . value
    -- the inlines between the breaks of the values; an inline with nothing left in it is left out
    segments :: [Inline] -> NonEmpty [Inline]
    segments = foldr (joined . segment) ([] :| [])
    segment i
      | Just ls <- value i = fromMaybe ([] :| []) (NE.nonEmpty ls)
      | Just xs <- inlinesInside i = (\ys -> [insideInline (const ys) i | not (null ys)]) <$> segments xs
      | otherwise = [i] :| []
    -- the last line of the one and the first of the other are one
    joined a (b :| bs) = case NE.reverse a of
      l :| before -> NE.prependList (reverse before) ((l <> b) :| bs)
    {- the spaces from an end up to the first inline that is none, left out
    when a slot without a value is among them -}
    trimEnd end is
      | listToMaybe (solidOrGone end is) == Just True = strip end is
      | otherwise = is
    -- from an end, whether each inline that is no space is a slot without a value
    solidOrGone end is = concatMap one (ordered end is)
      where
        one i
          | withoutValue i = [True]
          | isSpace i = []
          | Just xs <- opened i = solidOrGone end xs
          | otherwise = [False]
    strip end = ordered end . go . ordered end
      where
        go = \case
          [] -> []
          i : rest
            | withoutValue i || isSpace i -> go rest
            | Text sp t <- i -> Text sp (dropSpaces end t) : rest
            | Just xs <- opened i -> case strip end xs of
                [] -> go rest
                xs' -> insideInline (const xs') i : rest
            | otherwise -> i : rest
    ordered = \case
      AtStart -> id
      AtEnd -> reverse
    dropSpaces = \case
      AtStart -> T.dropWhile spaceCharacter
      AtEnd -> T.dropWhileEnd spaceCharacter
    isSpace = \case
      Aki {} -> True
      Text _ t -> T.all spaceCharacter t
      _ -> False
    spaceCharacter c = c `elem` [' ', '\x3000']
    -- a phrase spread over a width is one thing, with the spaces in it
    opened = \case
      Distribute {} -> Nothing
      i -> inlinesInside i
