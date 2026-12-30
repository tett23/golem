{-# LANGUAGE MagicHash #-}

{- | What the fonts, the checks and the source map read of the glyphs of a
page, gathered in one pass over them.
-}
module Golem.Typeset.PageSummary
  ( GlyphMapPage,
    MissingFeatures,
    GlyphFold (..),
    SummaryLine (..),
    foldGlyphs,
    missingFeaturesAcross,
    checkedGlyphs,
    lineRuns,
  )
where

import Control.Monad (join)
import Data.Containers.ListUtils (nubOrd)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (groupBy, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, listToMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Exts (isTrue#, reallyUnsafePtrEquality#)
import Golem.Layout.Look (InlineGlyph (..), Look (..))
import Golem.LayoutSpec (Rect (..))
import Golem.Length (Sp)
import Golem.Pdf qualified as P
import Golem.Preflight.View qualified as V
import Golem.Project.Feature (normalFeatures, parseFeature)
import Golem.Project.Style.Resolve (SizeSource (..))
import Golem.Syntax (FileId, SrcSpan (..), mkSpan, spanLength)
import Golem.Syntax.Span (plainSpan)
import Golem.Typeset.Flow.Units (isLatin)
import Golem.Typeset.Fonts (LoadedFonts (..), latinIn, lookFeatures)
import Golem.Typeset.GlyphUse
import Golem.Typeset.TextLayer (ClusterPart (..))

-- | The glyphs of each font with the text each stands for, and the first place of each in the source.
type GlyphMapPage = (Map P.FontRef [(Int, Text, ClusterPart)], Map (P.FontRef, Int) SrcSpan)

type MissingFeatures = Map (FilePath, Text, Maybe SrcSpan) (Set.Set Int)

-- | A glyph of a font on a page: the text it stands for best, which glyph of the cluster, and its first place in the source.
data Seen = Seen !Text !ClusterPart !SrcSpan

-- | The glyphs of one look in a row: whether it turns a feature on, and the faces drawn with the side of each.
data LookRun = NoLook | LookRun Look !Bool ![(Int, Bool)]

data GlyphFold = GlyphFold
  { gfFonts :: !(IntMap (IntMap Seen)),
    gfRoles :: !(Map P.FontRef (Set.Set Text)),
    -- | in the order of their first use, the last first
    gfSwatches :: ![Text],
    -- | the uses not drawn as text of their font, or with a problem, the last first
    gfSpecial :: ![GlyphUse],
    gfRegular :: !Bool,
    gfRun :: !LookRun,
    gfMissing :: !MissingFeatures
  }

{- | The glyphs of a page, in the order drawn: those of its fonts, the roles
of the fonts, the swatches, the uses that are not regular, whether there is
a regular one, and the features no face of a run has.
-}
foldGlyphs :: LoadedFonts -> Int -> [GlyphUse] -> (GlyphMapPage, Map P.FontRef (Set.Set Text), [Text], [GlyphUse], Bool, MissingFeatures)
foldGlyphs fonts page uses =
  ( (Map.fromDistinctAscList [(P.FontRef r, textsOf seen) | (r, seen) <- fontsSeen], Map.fromDistinctAscList [((P.FontRef r, g), at) | (r, seen) <- fontsSeen, (g, Seen _ _ at) <- IntMap.toAscList seen]),
    gfRoles done,
    reverse (gfSwatches done),
    reverse (gfSpecial done),
    gfRegular done,
    flushRun (gfRun done) (gfMissing done)
  )
  where
    done = foldl' step (GlyphFold IntMap.empty Map.empty [] [] False NoLook Map.empty) uses
    fontsSeen = IntMap.toAscList (gfFonts done)
    textsOf seen = [(g, t, part) | (g, Seen t part _) <- IntMap.toAscList seen, g /= 0]
    step acc u =
      let look = guLook u
          first = fst <$> T.uncons (guText u)
          !texted = not (drawnAsMarks (guOutlineStatus u))
          (run, missing) = stepRun look first u (gfRun acc) (gfMissing acc)
       in GlyphFold
            { gfFonts = if texted then seeing u (gfFonts acc) else gfFonts acc,
              gfRoles = if texted then addTo (guRef u) (if maybe False (isLatin look) first then lkLatinFace look else lkFace look) (gfRoles acc) else gfRoles acc,
              gfSwatches = case guColor u of
                Just c | c `notElem` gfSwatches acc -> c : gfSwatches acc
                _ -> gfSwatches acc,
              gfSpecial = case guOutlineStatus u of
                RegularGlyph -> gfSpecial acc
                _ -> u : gfSpecial acc,
              gfRegular = case guOutlineStatus u of
                RegularGlyph -> True
                _ -> gfRegular acc,
              gfRun = run,
              gfMissing = missing
            }
    stepRun look first u run missing
      | V.PartKenten <- guGlyphPart u = (run, missing)
      | Just CidRequest {} <- lkInlineGlyph look = (run, missing)
      | otherwise = case run of
          LookRun current turns faces | sameLook turns current look -> (LookRun current turns (if turns then adding faces else faces), missing)
          _ ->
            let turns = turnsOn fonts look
             in (LookRun look turns (if turns then adding [] else []), flushRun run missing)
      where
        adding faces = case first of
          Just c | let side = (guFace u, latinIn look c), side `notElem` faces -> side : faces
          _ -> faces
    flushRun run missing = case run of
      LookRun look True faces -> foldl' (\m (k, v) -> Map.insertWith Set.union k v m) missing (missingOfRun fonts page look faces)
      _ -> missing
    -- after a look that turns nothing on, an equal look starts a run that turns nothing on
    sameLook turns a b = samePlace a b || (turns && a == b)

samePlace :: a -> a -> Bool
samePlace a b = isTrue# (reallyUnsafePtrEquality# a b)

seeing :: GlyphUse -> IntMap (IntMap Seen) -> IntMap (IntMap Seen)
seeing u = IntMap.alter (Just . add . fromMaybe IntMap.empty) font
  where
    P.FontRef font = guRef u
    new
      | T.null (guText u) || guPart u == ClusterRest = Seen T.empty ClusterRest (guAt u)
      | otherwise = Seen (guText u) (guPart u) (guAt u)
    add seen = case IntMap.lookup (guGlyph u) seen of
      Just old
        | keeps old -> seen
        | otherwise -> IntMap.insert (guGlyph u) (better old) seen
      Nothing -> IntMap.insert (guGlyph u) new seen
    Seen newText newPart newAt = new
    earlier at = (spanFile newAt, spanStart newAt) <= (spanFile at, spanStart at)
    keeps (Seen _ part at) = newPart >= part && not (earlier at)
    better (Seen t part at) =
      let at' = if earlier at then newAt else at
       in if newPart < part then Seen newText newPart at' else Seen t part at'

addTo :: (Ord k, Ord v) => k -> v -> Map k (Set.Set v) -> Map k (Set.Set v)
addTo k v m = case Map.lookup k m of
  Just vs | Set.member v vs -> m
  Just vs -> Map.insert k (Set.insert v vs) m
  Nothing -> Map.insert k (Set.singleton v) m

-- | The tags turned on in the role of a side and the look.
enabledTags :: LoadedFonts -> Look -> Bool -> [Text]
enabledTags fonts look latin =
  [t | (t, v) <- normalFeatures (mapMaybe parseFeature (lfRoleFeatures fonts role <> lookFeatures look)), v /= 0]
  where
    role = if latin then lkLatinFace look else lkFace look

turnsOn :: LoadedFonts -> Look -> Bool
turnsOn fonts look = not (null (enabledTags fonts look False) && null (enabledTags fonts look True))

missingOfRun :: LoadedFonts -> Int -> Look -> [(Int, Bool)] -> [((FilePath, Text, Maybe SrcSpan), Set.Set Int)]
missingOfRun fonts page look faces =
  [ ((fst (lfFaceFile fonts face), tag, inlineSource tag), Set.singleton page)
  | let ja = enabledTags fonts look False
        la = enabledTags fonts look True
        sides = [(face, tags) | (face, latin) <- faces, let tags = if latin then la else ja, not (null tags)],
    tag <- nubOrd (concatMap snd sides),
    let having = nubOrd [face | (face, tags) <- sides, tag `elem` tags],
    not (any (\face -> lfHasFeature fonts face tag) having),
    face <- having
  ]
  where
    inlineSource tag =
      listToMaybe [sp | (sp, feature) <- reverse (lkInlineFeatures look), Just (provided, _) <- [parseFeature feature], provided == tag]

missingFeaturesAcross :: LoadedFonts -> [(Int, [GlyphUse])] -> MissingFeatures
missingFeaturesAcross fonts pages =
  Map.fromListWith
    Set.union
    [ found
    | (i, us) <- pages,
      run@(u0 : _) <- groupBy (\a b -> guLook a == guLook b) [u | u <- us, guGlyphPart u /= V.PartKenten, not (direct (guLook u))],
      let look = guLook u0,
      turnsOn fonts look,
      found <- missingOfRun fonts i look (nubOrd [(guFace u, latinIn look c) | u <- run, Just (c, _) <- [T.uncons (guText u)]])
    ]
  where
    direct look = case lkInlineGlyph look of
      Just CidRequest {} -> True
      _ -> False

-- | A line drawn, as the source map and the checks read it.
data SummaryLine = SummaryLine
  { slColumn :: !(Maybe Int),
    slKind :: !Text,
    slCopy :: !Bool,
    slSpan :: !SrcSpan,
    -- | drawn again on the other page of its spread (root ADR 0492)
    slPartner :: !Bool,
    slUses :: [GlyphUse]
  }

type CheckedKey = (Sp, V.GlyphPart, Maybe Text, SizeSource, Maybe SrcSpan)

{- | The glyphs the checks of golem preflight read, each with the span of
its line: every glyph 0, and of the others the first in the source for each
size and definition, as G09004 names the first of its group.
-}
checkedGlyphs :: [(SrcSpan, GlyphUse)] -> [(SrcSpan, GlyphUse)]
checkedGlyphs = go Map.empty
  where
    go :: Map CheckedKey (SrcSpan, GlyphUse) -> [(SrcSpan, GlyphUse)] -> [(SrcSpan, GlyphUse)]
    go firsts = \case
      [] -> Map.elems firsts
      found@(_, u) : rest
        | guGlyph u == 0 -> found : go firsts rest
        | otherwise ->
            let key = (guSize u, guGlyphPart u, guColor u, guSizeSource u, if guSizeSource u == SourceFigure then Just (guSpan u) else Nothing)
             in case Map.lookup key firsts of
                  Just (_, old) | guSpan old <= guSpan u -> go firsts rest
                  _ -> let !firsts' = Map.insert key found firsts in go firsts' rest

{- | The clusters drawn on a page in reading order (root ADR 0663): the
lines of the columns in the order of the columns, then the other lines;
not the lines drawn again on the other page of a spread. A cluster is a
glyph with text and the glyphs without text after it. Its characters
come from the source where the table of the origins of its span gives
them; where the table does not, a cluster of a manuscript has the span
of its element and no first character. A ruby or a kenten mark is of a
ruby, a line drawn again or of a table of contents is a copy, a running
head, a folio and a cluster with no place in a manuscript are generated.
-}
lineRuns :: Set.Set FileId -> [SummaryLine] -> [V.SourceRun]
lineRuns manuscripts ls =
  [ run i line cluster
  | (i, line) <- zip [0 ..] (sortOn (fromMaybe maxBound . slColumn) ls),
    not (slPartner line),
    cluster <- drawnClusters (slUses line)
  ]
  where
    drawnClusters = \case
      [] -> []
      u : rest -> let (more, rest') = span (\x -> T.null (guText x) || guJoined x) rest in (u : more) : drawnClusters rest'
    run i line cluster@(u : _) =
      let chars = traverse guOrigins cluster
          known = maybe [] (concatMap catMaybes) chars
          inManuscript = Set.member (spanFile (guSpan u)) manuscripts && spanLength (guSpan u) > 0
          sources = case chars of
            Just _ -> merged known
            Nothing -> [plainSpan (guSpan u) | inManuscript]
          kind = slKind line
          role
            | kind `elem` ["柱", "ノンブル"] = V.RoleGenerated
            | guGlyphPart u `elem` [V.PartRuby, V.PartKenten] = V.RoleRuby
            | slCopy line || kind == "目次の行" = V.RoleCopy
            | null sources = V.RoleGenerated
            | otherwise = V.RoleBody
       in V.SourceRun (slColumn line) i (foldr1 unionRect (map guBox cluster)) role sources (plainSpan <$> join (chars >>= listToMaybe >>= listToMaybe))
    run _ _ [] = error "lineRuns: an empty cluster"
    -- the places of the characters, those next to each other in one file as one (root ADR 0663)
    merged = foldr adjoin []
      where
        adjoin a (b : rest) | spanFile a == spanFile b && spanEnd a == spanStart b = mkSpan (spanFile a) (spanStart a) (spanEnd b) : rest
        adjoin a rest = plainSpan a : rest

-- | The smallest rectangle that holds two.
unionRect :: Rect -> Rect -> Rect
unionRect (Rect x y w h) (Rect x' y' w' h') =
  let x0 = min x x'
      y0 = min y y'
   in Rect x0 y0 (max (x + w) (x' + w') - x0) (max (y + h) (y' + h') - y0)
