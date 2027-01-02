{- | The second pass over a drawn page (root ADR 0898): what the glyphs of a
page stand for depends on the ToUnicode entries of its fonts, which come
from the glyphs of every page. The first pass leaves the clusters in the
marks ('P.PendingText', 'P.GlyphSlice') and this one puts their text in
ActualText where the entries do not give it back (golem-driver ADR 0030).
-}
module Golem.Typeset.TextPass
  ( TextEntries,
    entriesFor,
    glyphsToSettle,
    entriesOfGlyphs,
    settleText,
  )
where

import Data.IntSet (IntSet)
import Data.IntSet qualified as IntSet
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as U
import Golem.Pdf qualified as P
import Golem.Typeset.PlainRun (plainReplacements)

-- | The ToUnicode entries of fonts: the text of each glyph (golem-driver ADR 0030).
type TextEntries = Map P.FontRef (Map Int Text)

-- | The entries of the glyphs that content leaves to be settled, and no other.
entriesFor :: [P.Content] -> TextEntries -> TextEntries
entriesFor contents entries
  | Map.null entries = entries
  | otherwise = entriesOfGlyphs (glyphsToSettle contents) entries

-- | The glyphs whose entries settle content, by their fonts.
glyphsToSettle :: [P.Content] -> Map P.FontRef IntSet
glyphsToSettle = foldl' ofContent Map.empty

entriesOfGlyphs :: Map P.FontRef IntSet -> TextEntries -> TextEntries
entriesOfGlyphs glyphs entries = Map.intersectionWith (\table found -> Map.fromDistinctAscList [(g, t) | g <- IntSet.toAscList found, Just t <- [Map.lookup g table]]) entries glyphs

ofContent :: Map P.FontRef IntSet -> P.Content -> Map P.FontRef IntSet
ofContent found = \case
  P.Tagged _ marks -> foldl' ofMark found marks
  P.Artifact _ marks -> foldl' ofMark found marks
  P.Moved _ contents -> foldl' ofContent found contents

ofMark :: Map P.FontRef IntSet -> P.Mark -> Map P.FontRef IntSet
ofMark found = \case
  P.GlyphSlice buf from to _ -> foldl' (run buf) found (P.runsIn buf from to)
  P.PendingText clusters _ -> foldl' (foldl' (\m (font, glyph) -> Map.alter (Just . maybe (IntSet.singleton glyph) (IntSet.insert glyph)) font m)) found (map P.tcGlyphs clusters)
  mark -> foldl' ofMark found (fst (P.marksWithin mark))
  where
    run buf m (r, from, to) =
      let insertAll s = foldl' (\s' i -> IntSet.insert (fromIntegral (P.gbGlyph buf U.! i)) s') s [from .. to - 1]
       in Map.alter (Just . insertAll . fromMaybe IntSet.empty) (P.FontRef (fromIntegral (P.gbRunFont buf U.! r))) m

-- | Content with the text of its clusters settled by the entries of its glyphs ('entriesFor').
settleText :: TextEntries -> P.Content -> P.Content
settleText entries = \case
  P.Tagged leaf marks -> P.Tagged leaf (concatMap settled marks)
  P.Artifact kind marks -> P.Artifact kind (concatMap settled marks)
  P.Moved move contents -> P.Moved move (map (settleText entries) contents)
  where
    settled = \case
      P.GlyphSlice buf from to _ -> [P.GlyphSlice buf from to (plainReplacements entries buf from to)]
      P.PendingText clusters marks -> settledClusters clusters marks
      mark -> case P.marksWithin mark of
        ([], _) -> [mark]
        (marks, around) -> [around (concatMap settled marks)]
    settledClusters clusters marks
      | not (any replaced clusters) = marks
      | [cluster] <- clusters = [P.ActualText (P.tcText cluster) marks]
      | otherwise = cut clusters marks
    -- a cluster to replace is drawn alone, and the others between two of them together
    cut clusters marks = case clusters of
      [] -> []
      cluster : rest
        | replaced cluster -> let (own, others) = takeGlyphs (glyphCount [cluster]) marks in P.ActualText (P.tcText cluster) own : cut rest others
        | otherwise ->
            let (same, rest') = break replaced clusters
                (own, others) = takeGlyphs (glyphCount same) marks
             in own <> cut rest' others
    glyphCount = sum . map (length . P.tcGlyphs)
    replaced cluster =
      P.tcText cluster /= case P.tcGlyphs cluster of
        [glyph] -> entry glyph
        glyphs -> T.concat (map entry glyphs)
    entry (font, glyph) = fromMaybe "" (Map.lookup font entries >>= Map.lookup glyph)

-- | The first glyphs of the runs of glyphs, and the rest of them.
takeGlyphs :: Int -> [P.Mark] -> ([P.Mark], [P.Mark])
takeGlyphs n marks
  | n <= 0 = ([], marks)
  | otherwise = case marks of
      [] -> ([], [])
      mark : rest -> case mark of
        P.GlyphRun font size glyphs -> split (P.GlyphRun font size) glyphs
        P.ScaledGlyphRun font size scale glyphs -> split (P.ScaledGlyphRun font size scale) glyphs
        P.RotatedGlyphRun font size glyphs -> split (P.RotatedGlyphRun font size) glyphs
        P.StyledGlyphRun style font size glyphs -> split (P.StyledGlyphRun style font size) glyphs
        P.TransformedGlyphRun font size stroke glyphs -> split (P.TransformedGlyphRun font size stroke) glyphs
        _ -> let (own, others) = takeGlyphs n rest in (mark : own, others)
        where
          split :: ([a] -> P.Mark) -> [a] -> ([P.Mark], [P.Mark])
          split build glyphs = case splitAt n glyphs of
            (own, []) -> let (more, others) = takeGlyphs (n - length own) rest in (build own : more, others)
            (own, others) -> ([build own], build others : rest)
