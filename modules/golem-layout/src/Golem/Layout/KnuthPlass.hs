{- | Knuth–Plass line breaking (golem-layout ADR 0001) with the
microtypography of ADR 0005. Integer arithmetic only: TeX's badness
approximation, exact rational adjustment ratios, ties broken as TeX
breaks them (ADR 0008).
-}
module Golem.Layout.KnuthPlass
  ( Sp (..),
    Item (..),
    glue,
    fillGlue,
    isFillGlue,
    flattenLine,
    isOpened,
    GlueKind (..),
    glueKindName,
    adjustableGlueKinds,
    outlinedSpaceCount,
    AdjustOrder (..),
    Hyphen (..),
    isPatternHyphen,
    endsWithHyphen,
    BoxContent (..),
    MathBox (..),
    mathBoxMark,
    Leaf (..),
    noLeaf,
    MarkBox (..),
    MarkNumber (..),
    NoteChannel (..),
    Params (..),
    defaultParams,
    Line (..),
    lineOverfull,
    Breaks (..),
    breakParagraph,
    itemsAfterBreak,
    badness,
    infPenalty,
    filStretch,
    lineDemerits,
    Fitness,
    fitnessOf,
    placeLine,
    glueRatio,
    glueAmounts,
    reachedLimit,
    irTrial,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString.Char8 qualified as BC
import Data.IntMap.Strict qualified as IntMap
import Data.List (mapAccumL, maximumBy, sortOn)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Ord (Down (..), comparing)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as VU
import GHC.Generics (Generic)
import Golem.Doc.IR (MathExpr)
import Golem.Layout.Look (BoxSource, Look (..))
import Golem.Length (Sp (..))
import System.Environment (lookupEnv)
import System.IO (stderr)
import System.IO.Unsafe (unsafePerformIO)

{- | Whether a trial of the item IR is on (PoC, 2026-12-30): its number is in
GOLEM_POC_IR, a comma-separated list. One binary measures each alone.
-}
irTrial :: Int -> Bool
irTrial n = show n `elem` trials

trials :: [String]
trials = unsafePerformIO (maybe [] (words . map (\c -> if c == ',' then ' ' else c)) <$> lookupEnv "GOLEM_POC_IR")
{-# NOINLINE trials #-}

counting :: Bool
counting = irTrial 0
{-# NOINLINE counting #-}

-- | One letter for each item, for the counts of the runs and the neighbours.
itemLetter :: Item -> Char
itemLetter = \case
  Box _ c
    | T.null (bcText c) -> 'M'
    | lkCode (bcLook c) -> 'C'
    | bcExpandable c -> 'E'
    | T.compareLength (bcText c) 1 == EQ -> 'J'
    | otherwise -> 'B'
  Glue w y z _ _
    | w == 0 && y == 0 && z == 0 -> '0'
    | y >= filStretch -> 'f'
    | w == 0 -> 's'
    | y == 0 && z == 0 -> 'k'
    | otherwise -> 'g'
  Penalty w p h
    | p >= infPenalty -> 'I'
    | p <= negate infPenalty -> 'F'
    | isPatternHyphen h -> 'h'
    | h == ExplicitHyphen -> 'x'
    | w /= 0 -> 'w'
    | p == 0 -> 'z'
    | otherwise -> 'p'

{- | What a box shows. Golem's composition fills these in; the algorithm
only reads the microtypography fields.
-}
data BoxContent = BoxContent
  { bcText :: !Text,
    -- | glyph widths may be expanded or compressed (Latin glyphs, ADR 0005)
    bcExpandable :: !Bool,
    -- | how far the box may stick out at the start or end of a line (ADR 0005)
    bcProtrudeStart :: !Sp,
    bcProtrudeEnd :: !Sp,
    -- | opaque data for later stages (ruby, rotation…)
    bcTag :: !Int,
    -- | the look of the box; the algorithm does not read it (golem-driver ADR 0004)
    bcLook :: !Look,
    -- | at the line start (end), the space added inside the line: a ruby's overhang taken back (golem-layout ADR 0009)
    bcEdgeStart :: !Sp,
    bcEdgeEnd :: !Sp,
    {- | the look of each base character of a ruby box (golem-layout ADR
    0011); empty for any other box. The algorithm does not read it.
    -} bcBaseLooks :: ![Look],
    {- | the padding of inline code before and after its characters
    (golem-driver ADR 0029), inside the width: the glyphs start
    'bcPadStart' after the start of the box. The algorithm does not read it.
    -} bcPadStart :: !Sp,
    bcPadEnd :: !Sp,
    {- | the definition that decided the size of the box and where its
    characters are in the source (golem-cli ADR 0008), for golem preflight.
    The span can also carry original ranges in scalar order for 'bcText'
    (root ADR 0663). The algorithm and drawing do not read this field.
    -} bcSource :: !BoxSource,
    {- | of the mark of a note (docs/adr/0177): the look of its place and its
    parts; Nothing for any other box. The algorithm does not read it.
    -} bcMark :: !(Maybe MarkBox),
    {- | the leaf of the structure tree of the PDF that the characters of
    the box belong to (docs/adr ADR 0183); the reading of a ruby box is
    the next leaf. The algorithm does not read it.
    -} bcLeaf :: !Leaf,
    {- | where the first character of the box is in the source, a byte
    offset in the file of the span of 'bcSource' (docs/adr ADR 0195): the
    character itself, where the span is that of the whole text; -1 for
    characters the source does not have. The algorithm does not read it,
    and nothing that draws the box does.
    -} bcAt :: !Int,
    -- | the two lines of an inline cutting note (root ADR 0380)
    bcWarichu :: !(Maybe (Text, Text)),
    {- | of the box of a [distribute] (root ADR 0491): the width written and
    the boxes of its phrase laid in the box, which 'flattenLine' puts in
    its place once the lines are broken; Nothing for any other box. The
    algorithm does not read it.
    -} bcInner :: !(Maybe (Sp, [Item])),
    -- | Typed payload for math boxes carried from composition to drawing (root ADR 0761).
    bcMath :: !(Maybe MathBox)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | Typed payload for math boxes carried from composition to drawing (root ADR 0761).
data MathBox
  = MathBoxDisplay !Int !Text ![[MathExpr]] !Text
  | MathBoxPhantom !Text
  | MathBoxNumber !Text !Text
  | MathBoxPiece !Int !MathExpr
  | -- | a picture of TikZ by its name, with its width, height and depth in the size of the type (root ADR 0786)
    MathBoxPicture !Text !Rational !Rational !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The text of a math box: one object replacement character (root ADR 0761).
mathBoxMark :: Text
mathBoxMark = "\xFFFC"

{- | What the mark of a note keeps for its drawing (docs/adr/0177): the
look of its place, whose size and face place the mark, and its parts,
each with the kind of its box (the 'bcTag' of a box of its own), its text
and where it starts along the line from the start of the box.
-}
data MarkBox = MarkBox
  { mbPlace :: !Look,
    mbParts :: ![(Int, Text, Sp)],
    {- | with notes numbered per page (docs/adr/0383): the channel and the
    number of the mark, which the layout numbers again once the pages are
    settled; Nothing otherwise
    -} mbNumber :: !(Maybe MarkNumber)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The channel of a note mark numbered per page (docs/adr/0383): the
notes and the sidenotes count apart. The endnotes are a channel of their
own, never numbered per page (root ADR 0412).
-}
data NoteChannel = ChannelNote | ChannelSidenote | ChannelEndnote
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

{- | The number of a mark of a channel (docs/adr/0383): before the pages
are settled, its place in the book; whether it is the mark in the
text (the call), not the one at the start of the body; and whether it is
the number alone of a reference to the note (root ADR 0422), without the
text around the number of the format of the channel.
-}
data MarkNumber
  = MarkNumber
      { mnChannel :: !NoteChannel,
        mnNumber :: !Int,
        mnCall :: !Bool,
        mnBare :: !Bool
      }
  | CiteNoteMarkNumber
      { mnChannel :: !NoteChannel,
        mnNumber :: !Int,
        mnCall :: !Bool,
        mnBare :: !Bool,
        mnCiteNotation :: !(Maybe Text)
      }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A leaf of the structure tree of the PDF (docs/adr ADR 0183): the place
of the composition, which the caller names, and the leaf in it, numbered
in the order of the inlines. A box of no place is not read: an artifact.
-}
data Leaf = Leaf
  { leafSite :: ![Int],
    leafIndex :: !Int
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

-- | The leaf of a box of no place.
noLeaf :: Leaf
noLeaf = Leaf [] 0

-- | What kind of break a penalty is (ADR 0008).
data Hyphen
  = -- | a prohibition, a break between mono ruby bases, the paragraph end
    NoHyphen
  | {- | a break found by Liang's patterns; the line ends with a hyphen
    drawn, which protrudes by the amount given (golem-layout ADR 0014)
    -}
    PatternHyphen !Sp
  | -- | the break after a hyphen or dash written in the word; nothing is added
    ExplicitHyphen
  | {- | a break inside inline code other than at a space (golem-layout ADR
    0034); the line ends with the mark given drawn, as wide as the penalty
    -}
    WrapMark !Text
  | {- | a break at a soft hyphen (U+00AD) written in the word (docs/adr
    ADR 0272); the line ends with a hyphen drawn, which protrudes by the
    amount given, as at a break of the patterns, but the first pass takes it
    -}
    SoftHyphen !Sp
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | Whether a break is one found by the patterns.
isPatternHyphen :: Hyphen -> Bool
isPatternHyphen = \case
  PatternHyphen _ -> True
  _ -> False

{- | Whether a line broken there ends with a hyphen drawn: a break of the
patterns or at a soft hyphen (docs/adr ADR 0272).
-}
endsWithHyphen :: Hyphen -> Bool
endsWithHyphen = \case
  PatternHyphen _ -> True
  SoftHyphen _ -> True
  _ -> False

data Item
  = Box {itemWidth :: !Sp, itemContent :: !BoxContent}
  | Glue
      { itemWidth :: !Sp,
        itemStretch :: !Sp,
        itemShrink :: !Sp,
        -- | the space it is made of (docs/adr/0278)
        itemKind :: !GlueKind,
        {- | the size of its characters, 1 zw (docs/adr/0278): of the aki its
        amounts are of, of the space; 0 for 'OtherGlue'
        -} itemZw :: !Sp
      }
  | Penalty {itemWidth :: !Sp, itemPenalty :: !Int, itemHyphen :: !Hyphen}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A glue of no kind and no size ('OtherGlue').
glue :: Sp -> Sp -> Sp -> Item
glue w y z = Glue w y z OtherGlue 0

{- | The glue of a [fill] (root ADR 0491): no width, a stretch without
bound, no shrink. No line breaks at it, and none drops it at the start
of a line.
-}
fillGlue :: Item
fillGlue = Glue 0 filStretch 0 FillGlue 0

-- | Whether an item is the glue of a [fill] that stretches (root ADR 0491).
isFillGlue :: Item -> Bool
isFillGlue = \case
  Glue {itemKind = FillGlue, itemStretch = y} -> y > 0
  _ -> False

{- | A set line with each box of a [distribute] replaced by the boxes laid
in it (root ADR 0491), which are as wide as the box: where the items are
placed does not change. The boxes after the first of each are marked as
opened ('isOpened'), so that the items of the line can still be counted
as they were broken.
-}
flattenLine :: Line -> Line
flattenLine l = l {lineItems = concatMap open (lineItems l)}
  where
    open = \case
      Box _ BoxContent {bcInner = Just (_, first : rest)} -> first : map opened rest
      x -> [x]
    opened = \case
      Box w c -> Box w c {bcInner = Just (0, [])}
      x -> x

-- | Whether an item is a box of a [distribute] after its first that 'flattenLine' put in a line (root ADR 0491).
isOpened :: Item -> Bool
isOpened = \case
  Box _ BoxContent {bcInner = Just (_, [])} -> True
  _ -> False

{- | The kind of a glue, the space it is made of (docs/adr/0278): the
places of line adjustment of JLReq 3.8.3 and 3.8.4. A space between two
characters takes the first kind of the list that it is.
-}
data GlueKind
  = -- | a space between words, not in inline code nor in a range of superscript or subscript
    WordSpaceGlue
  | -- | a space before or after a middle dot
    MiddleDotGlue
  | -- | a space before an opening bracket or after a closing one
    BracketsGlue
  | -- | a space after a comma
    CommaGlue
  | -- | a space after a full stop in the line
    FullStopGlue
  | -- | the space at the start of a paragraph
    ParagraphStartGlue
  | -- | a space between a Japanese character and a Latin one
    JapaneseWesternGlue
  | -- | a space between other Japanese characters
    BetweenCharactersGlue
  | -- | any other glue: of a space of code, the end of a paragraph
    OtherGlue
  | -- | the glue of a [fill] (root ADR 0491): the only glue that stretches in its line
    FillGlue
  | OutlinedWordSpaceGlue !Int
  | OutlinedOtherSpaceGlue !Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

-- | The kinds that can have a named stage in line adjustment.
adjustableGlueKinds :: [GlueKind]
adjustableGlueKinds = [WordSpaceGlue, MiddleDotGlue, BracketsGlue, CommaGlue, FullStopGlue, ParagraphStartGlue, JapaneseWesternGlue, BetweenCharactersGlue]

-- | A written inter-word space can concatenate whitespace with one glue.
outlinedSpaceCount :: GlueKind -> Maybe Int
outlinedSpaceCount (OutlinedWordSpaceGlue n) = Just n
outlinedSpaceCount (OutlinedOtherSpaceGlue n) = Just n
outlinedSpaceCount _ = Nothing

adjustmentKind :: GlueKind -> GlueKind
adjustmentKind OutlinedWordSpaceGlue {} = WordSpaceGlue
adjustmentKind OutlinedOtherSpaceGlue {} = OtherGlue
adjustmentKind kind = kind

-- | The name of a kind in shrink-order and stretch-order (docs/adr/0278); 'OtherGlue' has none.
glueKindName :: GlueKind -> Maybe Text
glueKindName = name . adjustmentKind
  where
    name = \case
      WordSpaceGlue -> Just "word-space"
      MiddleDotGlue -> Just "middle-dot"
      BracketsGlue -> Just "brackets"
      CommaGlue -> Just "comma"
      FullStopGlue -> Just "full-stop"
      ParagraphStartGlue -> Just "paragraph-start"
      JapaneseWesternGlue -> Just "japanese-western"
      BetweenCharactersGlue -> Just "between-characters"
      _ -> Nothing

{- | How the shortfall or the excess of a set line is spread over its glue
(docs/adr/0278): by one ratio over all of it, or in stages of kinds, each
used up to its limit before the next.
-}
data AdjustOrder
  = AdjustUniform
  | AdjustStaged {aoShrink :: [[GlueKind]], aoStretch :: [[GlueKind]]}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A hyphen break, of any kind (of the patterns, written, soft; docs/adr
ADR 0272): consecutive ones cost 'pDoubleHyphenDemerits'. A break with the
wrap mark of code is not one (golem-layout ADR 0034).
-}
itemFlagged :: Item -> Bool
itemFlagged = \case
  Penalty _ _ (PatternHyphen _) -> True
  Penalty _ _ ExplicitHyphen -> True
  Penalty _ _ (SoftHyphen _) -> True
  _ -> False

infPenalty :: Int
infPenalty = 10000

-- | The badness of a line beyond the scale, TeX's inf_bad: the cap of 'badness'.
infBad :: Int
infBad = 10000

{- | The stretch of the glue that ends a paragraph: large enough that the
last line always has badness 0, standing in for TeX's fil.
-}
filStretch :: Sp
filStretch = 2 ^ (50 :: Int)

data Params = Params
  { pPretolerance :: !Int,
    pTolerance :: !Int,
    pEmergencyStretch :: !Sp,
    pLinePenalty :: !Int,
    pDoubleHyphenDemerits :: !Int,
    pAdjDemerits :: !Int,
    -- | glyph expansion: (limit, step) in permille (ADR 0005)
    pExpansion :: !(Maybe (Int, Int)),
    pProtrusion :: !Bool,
    {- | the stretch at the end of every line, of a paragraph whose lines are
    not justified (docs/adr/0189): 'filStretch' there, 0 otherwise. It
    counts in the badness of a line only, not in its ratio
    -} pEndStretch :: !Sp,
    {- | pull in first (docs/adr/0274): a line that shrinks to fit within
    the shrink of its glue, the compression of the glyphs left out, has the
    badness 0 and is decent; the paragraph style's line-adjustment
    -} pPullInFirst :: !Bool,
    {- | the most the glue of a set line stretches, as a ratio
    (docs/adr/0274): the paragraph style's stretch-limit in permille. It
    changes where the items of a line are placed, not the breaks
    -} pStretchLimit :: !(Maybe Rational),
    {- | the order the glue of a set line shrinks and stretches in
    (docs/adr/0278): the paragraph style's shrink-order and stretch-order.
    It changes where the items of a line are placed, not the breaks
    -} pAdjustOrder :: !AdjustOrder
  }
  deriving stock (Eq, Show)

defaultParams :: Params
defaultParams = Params 100 200 0 10 10000 10000 Nothing False 0 False Nothing AdjustUniform

data Line = Line
  { -- | the items of the line, discardable items after the break removed
    lineItems :: ![Item],
    -- | the adjustment ratio (negative when shrinking)
    lineRatio :: !Rational,
    -- | the target width
    lineTarget :: !Sp,
    -- | the expansion of the glyphs in permille, a multiple of the step
    lineExpansion :: !Int,
    -- | protrusion at the start and the end
    lineProtrusion :: !(Sp, Sp),
    {- | how far the line sticks out past its target (docs/adr ADR 0210):
    its natural width, every shrink and the compression of the glyphs
    taken, less the target; 0 when it fits
    -} lineOverflow :: !Sp,
    -- | the edges of the first and the last box (golem-layout ADR 0009)
    lineEdge :: !(Sp, Sp),
    -- | the most its glue stretches, as a ratio, from 'pStretchLimit' (docs/adr/0274)
    lineStretchLimit :: !(Maybe Rational),
    -- | the order its glue shrinks and stretches in, from 'pAdjustOrder' (docs/adr/0278)
    lineAdjustOrder :: !AdjustOrder
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The natural width exceeds the target even when fully shrunk: 'lineOverflow' is positive.
lineOverfull :: Line -> Bool
lineOverfull = (> 0) . lineOverflow

data Breaks = Breaks
  { brLines :: ![Line],
    -- | the break positions (indices into the items)
    brPositions :: ![Int],
    brDemerits :: !Integer,
    -- | which pass succeeded: 1 pretolerance, 2 tolerance, 3 emergency, 4 overfull allowed
    brPass :: !Int
  }
  deriving stock (Eq, Show)

-- ------------------------------------------------------------------ TeX arithmetic

-- | TeX's badness: approximately 100 (t/s)^3, capped at 10000.
badness :: Sp -> Sp -> Int
badness (Sp t) (Sp s)
  | t == 0 = 0
  | s <= 0 = 10000
  | otherwise =
      let r
            | t <= 7230584 = (t * 297) `div` s
            | s >= 1663497 = t `div` (s `div` 297)
            | otherwise = t
       in if r > 1290 then 10000 else fromInteger ((r * r * r + 0x20000) `div` 0x40000)

-- | 0 very loose, 1 loose, 2 decent, 3 tight.
type Fitness = Int

fitnessOf :: Bool -> Int -> Fitness
fitnessOf shrinking b
  | shrinking = if b > 12 then 3 else 2
  | b >= 100 = 0
  | b > 12 = 1
  | otherwise = 2

lineDemerits :: Params -> Int -> Int -> Integer
lineDemerits ps b p =
  let l = toInteger (pLinePenalty ps + b)
      -- TeX caps the line's part (ADR 0008)
      base = if abs l >= 10000 then 100000000 else l * l
      pen = toInteger p
   in if p >= 0
        then base + pen * pen
        else if p > negate infPenalty then base - pen * pen else base

-- ------------------------------------------------------------------ the algorithm

data Totals = Totals {tW :: !Sp, tY :: !Sp, tZ :: !Sp, tE :: !Sp}

{- | What a break at a position gives every line that ends there, taken
once for the position (root ADR 0764).
-}
data BreakInfo = BreakInfo
  { biPos :: !Int,
    biTotals :: !Totals,
    biPenW :: !Sp,
    biPen :: !Int,
    biForced :: !Bool,
    biFlagged :: !Bool,
    -- | the protrusion of a pattern hyphen or a soft hyphen at the break
    biHyphenProtrude :: !(Maybe Sp),
    -- | the last box before the break, -1 for none
    biLastBox :: !Int
  }

-- | Demerits of a line forced through in the last pass.
overfullDemerits :: Integer
overfullDemerits = 10 ^ (8 :: Int)

data Node = Node
  { nPos :: !Int, -- the break position; -1 for the start
    nLine :: !Int, -- lines before this break
    nFit :: !Fitness,
    nFlagged :: !Bool,
    nDem :: !Integer,
    nPrev :: !(Maybe Node)
  }

{- | Whether an item after a break starts the next line: a box, a forced
break and a fill (root ADR 0491) do; the other items there are discarded.
-}
startsLine :: Item -> Bool
startsLine = \case
  Box {} -> True
  Penalty _ p _ -> p <= negate infPenalty
  Glue {itemKind = FillGlue} -> True
  _ -> False

{- | The items of the line after a break at index i, as 'breakParagraph'
starts it: the items after i, those before the first that 'startsLine'
discarded (root ADR 0674).
-}
itemsAfterBreak :: [Item] -> Int -> [Item]
itemsAfterBreak items i = dropWhile (not . startsLine) (drop (i + 1) items)

{- | Breaks a paragraph. @lineWidth i@ is the target length of line i
(from 0), so lines can differ in length (L*(i), ADR 0001 and 0004).
-}
breakParagraph :: Params -> (Int -> Sp) -> [Item] -> Breaks
breakParagraph ps lineWidth items
  | counting = unsafePerformIO (r <$ BC.hPutStr stderr (BC.pack ("IRCOUNT " <> show (brPass r) <> " " <> show (length (brLines r)) <> " " <> map itemLetter items <> "\n")))
  | otherwise = r
  where
    r
      | trial5, Just sums <- itemSums ps items = breakWith sums ps lineWidth items
      | otherwise = breakParagraph' ps lineWidth items

trial5 :: Bool
trial5 = irTrial 5
{-# NOINLINE trial5 #-}

{- | The sums of the width, the stretch, the shrink and the width of the
expandable boxes before each item, unboxed; Nothing where a length is 2^40
or more, or the widths and shrinks add up to 2^47 or the stretches to 2^58,
beyond which the arithmetic of a line could leave an Int. A stretch
without bound is 2^50 ('filStretch').
-}
itemSums :: Params -> [Item] -> Maybe (VU.Vector (Int, Int, Int, Int))
itemSums ps items = if ok then Just sums else Nothing
  where
    ok =
      all bounded items
        && small (pEmergencyStretch ps)
        && pEndStretch ps <= filStretch
        && maybe True ((<= 10000) . uncurry reachedLimit) (pExpansion ps)
        && within (2 ^ (47 :: Int)) (\(w, _, z, _) -> abs w + abs z)
        && within (2 ^ (58 :: Int)) (\(_, y, _, _) -> abs y)
    within :: Int -> ((Int, Int, Int, Int) -> Int) -> Bool
    within limit f = VU.foldl' (\acc x -> min limit (acc + f x)) 0 sizes < limit
    sizes = VU.fromList (map sizeOf items)
    sums = VU.scanl' (\(a, b, c, d) (w, y, z, e) -> (a + w, b + y, c + z, d + e)) (0, 0, 0, 0) sizes
    bounded = \case
      Box w c -> small w && small (bcEdgeStart c) && small (bcEdgeEnd c) && small (bcProtrudeStart c) && small (bcProtrudeEnd c)
      Glue w y z _ _ -> small w && y <= filStretch && y >= negate filStretch && small z
      Penalty w _ _ -> small w
    small (Sp x) = x < 2 ^ (40 :: Int) && x > negate (2 ^ (40 :: Int))
    sizeOf = \case
      Box w c -> let v = int w in (v, 0, 0, if bcExpandable c then v else 0)
      Glue w y z _ _ -> (int w, int y, int z, 0)
      Penalty {} -> (0, 0, 0, 0)

int :: Sp -> Int
int (Sp x) = fromInteger x

-- | 'badness' in Int: the products stay below 2^45 and 2^31 (golem-layout ADR 0008).
badnessInt :: Int -> Int -> Int
badnessInt t s
  | t == 0 = 0
  | s <= 0 = 10000
  | otherwise =
      let r
            | t <= 7230584 = (t * 297) `quot` s
            | s >= 1663497 = t `quot` (s `quot` 297)
            | otherwise = t
       in if r > 1290 then 10000 else (r * r * r + 0x20000) `quot` 0x40000

{- | A break of 'breakWith', with what every line from it takes from it: the
start of the line, its length, the sums before it (the width with the
protrusion and the edge of its first box), and that box.
-}
data From = From
  { fPos :: !Int,
    fLine :: !Int,
    fFit :: !Fitness,
    fFlagged :: !Bool,
    fDem :: !Integer,
    fPrev :: !(Maybe From),
    fStart :: !Int,
    -- | lazy: no line may follow the break
    fTarget :: Int,
    fW :: !Int,
    fY :: !Int,
    fZ :: !Int,
    fE :: !Int,
    -- | the first box at or after the start, and what it takes off the width when the line holds it
    fFirst :: !Int,
    fHead :: !Int
  }

-- | A candidate break of 'breakWith', with what every line to it takes from it.
data To = To
  { oPos :: !Int,
    oW :: !Int,
    oY :: !Int,
    oZ :: !Int,
    oE :: !Int,
    oPenW :: !Int,
    oPen :: !Int,
    oForced :: !Bool,
    oFlagged :: !Bool,
    -- | the last box before it, and what it (or no box) takes off the width
    oLast :: !Int,
    oTail :: !Int,
    oNoTail :: !Int
  }

{- | 'breakParagraph' in Int, the sums and the boxes at the ends of the lines
taken once for a break: what a line from a break to a candidate needs is
in the two of them.
-}
breakWith :: VU.Vector (Int, Int, Int, Int) -> Params -> (Int -> Sp) -> [Item] -> Breaks
breakWith sums ps lineWidth items =
  case [r | pass <- [1 | pPretolerance ps >= 0] <> [2, 3, 4], Just r <- [attempt pass]] of
    r : _ -> r
    [] -> error "breakParagraph: the overfull pass always succeeds"
  where
    attempt :: Int -> Maybe Breaks
    attempt pass =
      let tol = case pass of
            1 -> pPretolerance ps
            -- the last pass takes any line of finite badness ('breakParagraph')
            4 -> infBad - 1
            _ -> pTolerance ps
          emergency = if pass >= 3 then int (pEmergencyStretch ps) else 0
       in if pass == 3 && pEmergencyStretch ps <= 0
            then Nothing
            else fmap (\r -> r {brPass = pass}) (run tol (emergency + int (pEndStretch ps)) (if pass /= 1 then allCandidates else plainCandidates) (pass == 4))
    arr = V.fromList items
    n = V.length arr
    at i = arr `V.unsafeIndex` i
    isBoxAt i = case at i of
      Box {} -> True
      _ -> False
    isBreak i = case at i of
      Penalty _ p _ -> p < infPenalty
      Glue {itemKind = FillGlue} -> False
      Glue {} -> i > 0 && isBoxAt (i - 1)
      Box {} -> False
    ixs = VU.enumFromN 0 n
    firstBoxAt = VU.scanr' (\i next -> if isBoxAt i then i else next) n ixs
    startsAt = VU.scanr' (\i next -> if startsLine (at i) then i else next) n ixs
    lastBoxBefore = VU.scanl' (\prev i -> if isBoxAt i then i else prev) (-1) ixs
    after i
      | i < 0 = 0
      | otherwise = startsAt `VU.unsafeIndex` (i + 1)
    allCandidates = map toOf (filter isBreak [0 .. n - 1])
    plainCandidates = filter (not . isPattern . oPos) allCandidates
    isPattern i = case at i of
      Penalty _ _ (PatternHyphen _) -> True
      _ -> False
    from pos line fit flagged dem prev =
      let s = after pos
          (w, y, z, e) = sums `VU.unsafeIndex` s
          firstIx = firstBoxAt `VU.unsafeIndex` s
          headOf = if firstIx < n then case at firstIx of Box _ c -> (if pProtrusion ps then int (bcProtrudeStart c) else 0) - int (bcEdgeStart c); _ -> 0 else 0
       in From pos line fit flagged dem prev s (int (lineWidth line)) w y z e firstIx headOf
    toOf b =
      let (w, y, z, e) = sums `VU.unsafeIndex` b
          (penW, pen, forced, flagged, hyphen) = case at b of
            Penalty pw p f ->
              ( int pw,
                p,
                p <= negate infPenalty,
                itemFlagged (at b),
                case f of
                  PatternHyphen q -> Just q
                  SoftHyphen q -> Just q
                  _ -> Nothing
              )
            _ -> (0, 0, False, False, Nothing)
          lastIx = lastBoxBefore `VU.unsafeIndex` b
          noTail = if pProtrusion ps then maybe 0 int hyphen else 0
          tailOf = case if lastIx >= 0 then Just (at lastIx) else Nothing of
            Just (Box _ c) -> (if pProtrusion ps then int (fromMaybe (bcProtrudeEnd c) hyphen) else 0) - int (bcEdgeEnd c)
            _ -> noTail
       in To b w y z e penW pen forced flagged lastIx tailOf noTail
    -- the limit the steps reach (golem-layout ADR 0029)
    reached = maybe 0 (uncurry reachedLimit) (pExpansion ps)
    run tol extra candidates allowOverfull =
      let start = from (-1) 0 2 False 0 Nothing
          step actives !b =
            let visit !survivors !newNodes = \case
                  [] -> foldl' (flip (:)) (IntMap.elems newNodes) survivors
                  a : rest ->
                    evaluate tol extra a b $ \fit d feasible _ alive ->
                      let survivors' = if alive && not (oForced b) then a : survivors else survivors
                          at4 = (fLine a + 1) * 4 + fit
                          dem = fDem a + d
                          newNodes'
                            | feasible = case IntMap.lookup at4 newNodes of
                                Just old | dem > fDem old -> newNodes
                                _ -> IntMap.insert at4 (from (oPos b) (fLine a + 1) fit (oFlagged b) dem (Just a)) newNodes
                            | otherwise = newNodes
                       in visit survivors' newNodes' rest
             in visit [] IntMap.empty actives
          go actives = \case
            [] -> actives
            b : rest -> case step actives b of
              []
                | allowOverfull -> case pushOut actives b of
                    Just node -> go [node] [c | c <- candidates, oPos c > fPos node]
                    Nothing -> go (overfullRescue actives b) rest
              next -> go next rest
          pushOut actives b =
            let options =
                  [ (Down (oPos p), fDem a + d, Down (fPos a), from (oPos p) (fLine a + 1) fit (oFlagged p) (fDem a + d) (Just a))
                  | a <- actives,
                    (p, fit, d) <- take 1 [(p, fit, d) | p <- reverse (takeWhile ((< oPos b) . oPos) candidates), oPos p > fStart a, Just (fit, d) <- [evaluate tol extra a p (\fit d _ fits _ -> if fits then Just (fit, d) else Nothing)]]
                  ]
             in case sortOn (\(k1, k2, k3, _) -> (k1, k2, k3)) options of
                  (_, _, _, node) : _ -> Just node
                  [] -> Nothing
          overfullRescue actives b =
            case sortOn (\a -> oW b - fW a - fTarget a) actives of
              (a : _) -> [from (oPos b) (fLine a + 1) 3 (oFlagged b) (fDem a + overfullDemerits) (Just a)]
              [] -> []
          finalActives = go [start] candidates
          ends = [a | a <- finalActives, fPos a == n - 1]
          key a = case walk a of
            x : rest -> (Down (fFit x), [(fPos y, fFit y) | y <- rest])
            [] -> (Down 0, [])
       in case ends of
            [] -> Nothing
            _ ->
              let least = minimum (map fDem ends)
               in Just (assemble (maximumBy (comparing key) [a | a <- ends, fDem a == least]))
    evaluate :: Int -> Int -> From -> To -> (Fitness -> Integer -> Bool -> Bool -> Bool -> r) -> r
    {-# INLINE evaluate #-}
    evaluate tol extra a b k =
      let natural = oW b - fW a + oPenW b - (if fFirst a < oPos b then fHead a else 0) - (if oLast b >= fStart a then oTail b else oNoTail b)
          ex = (oE b - fE a) * reached `div` 1000
          stretch = oY b - fY a + extra + ex
          glueShrink = oZ b - fZ a
          shrink = glueShrink + ex
          shortfall = fTarget a - natural
          !overfull = negate shortfall > shrink && shortfall < 0
          !bad
            | shortfall > 0 = badnessInt shortfall stretch
            | shortfall == 0 = 0
            | overfull = 10000
            | pPullInFirst ps && negate shortfall <= glueShrink = 0
            | otherwise = badnessInt (negate shortfall) shrink
          !fit = fitnessOf (shortfall < 0) bad
          d =
            lineDemerits ps bad (oPen b)
              + (if fFlagged a && oFlagged b then toInteger (pDoubleHyphenDemerits ps) else 0)
              + (if abs (fit - fFit a) > 1 then toInteger (pAdjDemerits ps) else 0)
          !alive = negate (shortfall + oPenW b) <= shrink
          !feasible = not overfull && bad <= tol
          !fits = not overfull
       in k fit d feasible fits alive
    walk nd = case fPrev nd of
      Nothing -> []
      Just p -> nd : walk p
    assemble best =
      let chain = reverse (walk best)
          positions = map fPos chain
       in Breaks [mkLine a (toOf (fPos b)) | (a, b) <- zip (maybe [] (const (origin best : init chain)) (fPrev best)) chain] positions (fDem best) 0
    origin nd = maybe nd origin (fPrev nd)
    mkLine a b =
      let s = fStart a
          its = slice s
          slice j
            | j >= oPos b = [x | x@(Penalty w _ _) <- [at (oPos b)], w > 0]
            | otherwise = at j : slice (j + 1)
          held = fFirst a < oPos b
          tailHeld = oLast b >= s
          content j = case at j of
            Box _ c -> Just c
            _ -> Nothing
          firstBox = if held then content (fFirst a) else Nothing
          lastBox = if tailHeld then content (oLast b) else Nothing
          protS = if pProtrusion ps then maybe 0 bcProtrudeStart firstBox else 0
          edgeS = maybe 0 bcEdgeStart firstBox
          edgeE = maybe 0 bcEdgeEnd lastBox
          taken = if tailHeld then oTail b else oNoTail b
          protE = Sp (toInteger taken) + edgeE
          sp = Sp . toInteger
          natural = sp (oW b - fW a + oPenW b) - protS - protE + edgeS + edgeE
          target = lineWidth (fLine a)
          e = oE b - fE a
          ex = sp (e * reached `div` 1000)
          stretch = sp (oY b - fY a) + ex
          shrink = sp (oZ b - fZ a) + ex
          shortfall = target - natural
          ratio
            | shortfall > 0 && stretch > 0 = unSp shortfall % unSp stretch
            | shortfall < 0 && shrink > 0 = max (-1) (unSp shortfall % unSp shrink)
            | otherwise = 0
          overflow = max 0 (natural - shrink - target)
          expansion = case pExpansion ps of
            Just (limit, stp) | e > 0 -> expansionStep limit stp ratio
            _ -> 0
       in Line its ratio target expansion (protS, protE) overflow (edgeS, edgeE) (pStretchLimit ps) (pAdjustOrder ps)

breakParagraph' :: Params -> (Int -> Sp) -> [Item] -> Breaks
breakParagraph' ps lineWidth items =
  case firstJust [attempt pass | pass <- passes] of
    Just r -> r
    Nothing -> error "breakParagraph: the overfull pass always succeeds"
  where
    passes = [1 | pPretolerance ps >= 0] <> [2, 3, 4]
    attempt pass =
      let tol = case pass of
            1 -> pPretolerance ps
            {- the last pass takes any line of finite badness; a line beyond
            the scale (TeX's inf_bad) is made only by pushing out what does
            not fit ('pushOut'): its demerits are capped, so they cannot tell
            a line of a few spaced-out characters from a nearly full one -}
            4 -> infBad - 1
            _ -> pTolerance ps
          emergency = if pass >= 3 then pEmergencyStretch ps else 0
          -- the first pass, like TeX's, uses explicit hyphens but no pattern hyphens (ADR 0008)
          usePatterns = pass /= 1
       in if pass == 3 && pEmergencyStretch ps <= 0
            then Nothing
            else fmap (\r -> r {brPass = pass}) (run tol emergency usePatterns (pass == 4))
    firstJust = listToMaybe . concatMap (maybe [] pure)
    arr = V.fromList items
    n = V.length arr
    at i = arr `V.unsafeIndex` i
    -- prefix sums of width, stretch, shrink, expandable box width
    prefix = V.scanl' add (Totals 0 0 0 0) arr
    add (Totals w y z e) = \case
      Box w' c -> Totals (w + w') y z (if bcExpandable c then e + w' else e)
      Glue w' y' z' _ _ -> Totals (w + w') (y + y') (z + z') e
      Penalty {} -> Totals w y z e
    sumsTo i = prefix `V.unsafeIndex` i -- totals of items [0, i)
    isBreak i = case at i of
      Penalty _ p _ -> p < infPenalty
      -- no line breaks at a fill (root ADR 0491)
      Glue {itemKind = FillGlue} -> False
      Glue {} -> i > 0 && isBox (at (i - 1))
      Box {} -> False
    isBox = \case
      Box {} -> True
      _ -> False
    {- for each index, the first box at or after it, the last box before it,
    and the first item at or after it that starts a line; n, -1 and n for
    none (root ADR 0764) -}
    firstBoxAt = firstFrom isBox
    startsAt = firstFrom startsLine
    firstFrom p = VU.constructrN (n + 1) $ \v ->
      let j = n - VU.length v
       in if j == n then n else if p (at j) then j else VU.unsafeHead v
    lastBoxBefore = VU.constructN (n + 1) $ \v ->
      let i = VU.length v
       in if i == 0 then -1 else if isBox (at (i - 1)) then i - 1 else VU.unsafeLast v
    -- where the line after a break at i starts: discardable items are skipped
    after i
      | i < 0 = 0
      | otherwise = startsAt `VU.unsafeIndex` (i + 1)
    -- the candidate breaks, with the pattern hyphens and without (root ADR 0764)
    allCandidates = [i | i <- [0 .. n - 1], isBreak i]
    plainCandidates = filter (not . patternAt) allCandidates
    breakInfo b =
      let (penW, pen, forced, hyphen) = case at b of
            Penalty w p f ->
              ( w,
                p,
                p <= negate infPenalty,
                case f of
                  PatternHyphen q -> Just q
                  SoftHyphen q -> Just q
                  _ -> Nothing
              )
            _ -> (0, 0, False, Nothing)
       in BreakInfo b (sumsTo b) penW pen forced (flaggedAt b) hyphen (lastBoxBefore `VU.unsafeIndex` b)
    run tol emergency usePatterns allowOverfull =
      let candidates = if usePatterns then allCandidates else plainCandidates
          start = Node (-1) 0 2 False 0 Nothing
          {- one pass over the actives (root ADR 0764): the survivors in their
          order, then the new nodes in the order of (line, fitness), the key
          line * 4 + fitness, fitness being 0 to 3 -}
          step actives b =
            let bi = breakInfo b
                visit !survivors !newNodes = \case
                  [] -> foldl' (flip (:)) (IntMap.elems newNodes) survivors
                  a : rest ->
                    evaluate tol emergency a bi $ \fit d feasible _ alive ->
                      let -- a node whose line is already overfull, but the width of the penalty at b, can never be used again (golem-layout ADR 0036)
                          survivors' = if alive && not (biForced bi) then a : survivors else survivors
                          node' = Node b (nLine a + 1) fit (biFlagged bi) (nDem a + d) (Just a)
                          -- equal demerits keep the later predecessor, as TeX does (ADR 0008):
                          -- the actives are in the order of their positions, then fitness
                          newNodes'
                            | feasible = IntMap.insertWith (\new old -> if nDem new <= nDem old then new else old) ((nLine a + 1) * 4 + fit) node' newNodes
                            | otherwise = newNodes
                       in visit survivors' newNodes' rest
             in visit [] IntMap.empty actives
          -- nothing is left at b when every line from the actives overflows there, or b is a forced break no feasible line reaches
          go actives = \case
            [] -> actives
            b : rest -> case step actives b of
              []
                | allowOverfull -> case pushOut actives b of
                    Just node -> go [node] [c | c <- candidates, c > nPos node]
                    Nothing -> go (overfullRescue actives b) rest
              next -> go next rest
          {- what does not fit goes to the next line (JLReq 追い出し): from
          the active whose line can end latest before b without overflowing,
          the line ends there, however loose; the breaking starts over after it -}
          pushOut actives b =
            let options =
                  [ (Down p, nDem a + d, Down (nPos a), Node p (nLine a + 1) fit (flaggedAt p) (nDem a + d) (Just a))
                  | a <- actives,
                    -- the line holds a box at least, and does not overflow
                    (p, fit, d) <- take 1 [(p, fit, d) | p <- reverse (takeWhile (< b) candidates), p > after (nPos a), Just (fit, d) <- [evaluate tol emergency a (breakInfo p) (\fit d _ fits _ -> if fits then Just (fit, d) else Nothing)]]
                  ]
             in case sortOn (\(k1, k2, k3, _) -> (k1, k2, k3)) options of
                  (_, _, _, node) : _ -> Just node
                  [] -> Nothing
          overfullRescue actives b =
            case sortOn (overflow b) actives of
              (a : _) -> [Node b (nLine a + 1) 3 (flaggedAt b) (nDem a + overfullDemerits) (Just a)]
              [] -> []
          overflow b a = tW (sumsTo b) - tW (sumsTo (after (nPos a))) - lineWidth (nLine a)
          finalActives = go [start] candidates
          ends = [a | a <- finalActives, nPos a == n - 1]
          -- of the least demerits, the path whose last line is loosest (TeX's
          -- strict < at the end), then whose (position, fitness) from the
          -- second-to-last break is greatest: the one TeX keeps, merging line
          -- counts (ADR 0008, ADR 0010)
          key a = case walk a of
            x : rest -> (Down (nFit x), [(nPos y, nFit y) | y <- rest])
            [] -> (Down 0, [])
       in case ends of
            [] -> Nothing
            _ ->
              let least = minimum (map nDem ends)
               in Just (assemble (maximumBy (comparing key) [a | a <- ends, nDem a == least]))
    {- the line from an active to a break: its fitness, its demerits, and
    whether it is feasible, fits (is not overfull) and leaves the active
    alive, given to the continuation -}
    evaluate :: Int -> Sp -> Node -> BreakInfo -> (Fitness -> Integer -> Bool -> Bool -> Bool -> r) -> r
    {-# INLINE evaluate #-}
    evaluate tol emergency a bi k =
      let s = after (nPos a)
          tw = biTotals bi
          ts = sumsTo s
          penW = biPenW bi
          (protS, protE, edgeS, edgeE) = boxBounds s bi
          natural = tW tw - tW ts + penW - protS - protE + edgeS + edgeE
          (ey, ez) = expansionOf (tE tw - tE ts)
          stretch = tY tw - tY ts + emergency + ey + pEndStretch ps
          glueShrink = tZ tw - tZ ts
          shrink = glueShrink + ez
          shortfall = lineWidth (nLine a) - natural
          (bad, shrinking, overfull)
            | shortfall > 0 = (badness shortfall stretch, False, False)
            | shortfall == 0 = (0, False, False)
            | negate shortfall > shrink = (10000, True, True)
            {- pulling in first (docs/adr/0274): a line that shrinks within
            the shrink of its glue, the compression of the glyphs left out,
            has the badness 0, and is decent -}
            | pPullInFirst ps && negate shortfall <= glueShrink = (0, True, False)
            | otherwise = (badness (negate shortfall) shrink, True, False)
          !fit = fitnessOf shrinking bad
          !d =
            lineDemerits ps bad (biPen bi)
              + (if nFlagged a && biFlagged bi then toInteger (pDoubleHyphenDemerits ps) else 0)
              + (if abs (fit - nFit a) > 1 then toInteger (pAdjDemerits ps) else 0)
          {- the node lives on while the line to b, but the width of the
          penalty at b, does not overflow (golem-layout ADR 0036): a line that
          ends at a later break does not hold that width, the wrap mark of
          code (golem-layout ADR 0034) as wide as the text after it -}
          !alive = negate (shortfall + penW) <= shrink
          !feasible = not overfull && bad <= tol
          !fits = not overfull
       in k fit d feasible fits alive
    flaggedAt i = itemFlagged (at i)
    patternAt i = case at i of
      Penalty _ _ (PatternHyphen _) -> True
      _ -> False
    {- the protrusion at the start and the end of the line [s, b), and the
    edges of its first and last boxes, which count whether or not
    protrusion is on; the boxes found in the indices (root ADR 0764) -}
    boxBounds s bi =
      let firstIx = firstBoxAt `VU.unsafeIndex` s
          lastIx = biLastBox bi
          firstBox = if firstIx < biPos bi then boxContentAt firstIx else Nothing
          lastBox = if lastIx >= s then boxContentAt lastIx else Nothing
          -- a line ending at a pattern hyphen or a soft hyphen protrudes by the hyphen (golem-layout ADR 0014, docs/adr ADR 0272)
          (protS, protE)
            | not (pProtrusion ps) = (0, 0)
            | otherwise = (maybe 0 bcProtrudeStart firstBox, fromMaybe (maybe 0 bcProtrudeEnd lastBox) (biHyphenProtrude bi))
       in (protS, protE, maybe 0 bcEdgeStart firstBox, maybe 0 bcEdgeEnd lastBox)
    boxContentAt j = case at j of
      Box _ c -> Just c
      _ -> Nothing
    -- the limit the steps reach (golem-layout ADR 0029)
    expansionOf e = case pExpansion ps of
      Just (limit, stp) -> let m = toInteger (reachedLimit limit stp) in (Sp (unSp e * m `div` 1000), Sp (unSp e * m `div` 1000))
      Nothing -> (0, 0)
    walk nd = case nPrev nd of
      Nothing -> []
      Just p -> nd : walk p
    assemble best =
      let chain = reverse (walk best)
          positions = map nPos chain
          starts = 0 : map after (init positions)
          ls = [mkLine i s b | (i, s, b) <- zip3 [0 ..] starts positions]
       in Breaks ls positions (nDem best) 0
    mkLine i s b =
      let its = [at j | j <- [s .. b - 1]] <> [Penalty w p f | Penalty w p f <- [at b], w > 0]
          tw = sumsTo b
          ts = sumsTo s
          penW = case at b of
            Penalty w _ _ -> w
            _ -> 0
          (protS, protE, edgeS, edgeE) = boxBounds s (breakInfo b)
          edges = (edgeS, edgeE)
          natural = tW tw - tW ts + penW - protS - protE + edgeS + edgeE
          target = lineWidth i
          e = tE tw - tE ts
          (ey, ez) = expansionOf e
          stretch = tY tw - tY ts + ey
          shrink = tZ tw - tZ ts + ez
          shortfall = target - natural
          ratio
            | shortfall > 0 && stretch > 0 = unSp shortfall % unSp stretch
            | shortfall < 0 && shrink > 0 = max (-1) (unSp shortfall % unSp shrink)
            | otherwise = 0
          overflow = max 0 (natural - shrink - target)
          expansion = case pExpansion ps of
            Just (limit, stp) | e > 0 -> expansionStep limit stp ratio
            _ -> 0
       in Line its ratio target expansion (protS, protE) overflow edges (pStretchLimit ps) (pAdjustOrder ps)

{- | The expansion of a line in permille (golem-layout ADR 0029): the
ratio times the limit the steps reach, rounded to a multiple of the
step, towards zero for a line that stretches and away from it for one
that shrinks, so that the glue of a line that shrinks shrinks by no more
than the ratio; with integer arithmetic.
-}
expansionStep :: Int -> Int -> Rational -> Int
expansionStep limit stp ratio
  | m <= 0 = 0
  | otherwise =
      let raw = ratio * toRational m
          clamped = max (negate (toRational m)) (min (toRational m) raw)
          q = clamped / toRational stp
          steps = (if clamped < 0 then floor q else truncate q) :: Integer
       in fromInteger steps * stp
  where
    m = reachedLimit limit stp

{- | The limit of the glyph expansion the steps reach (golem-layout ADR
0029): the limit rounded down to a multiple of the step; 0 when the step
is not positive, is larger than the limit, or the limit is negative.
-}
reachedLimit :: Int -> Int -> Int
reachedLimit limit stp
  | stp <= 0 || limit <= 0 = 0
  | otherwise = limit `div` stp * stp

{- | The start offsets of the items of a set line. Expansion (a multiple
of the step) scales the expandable boxes; the glue takes up the rest, each
glue by its amount ('glueAmounts'). Offsets are rounded once from exact
rationals, so rounding never accumulates along the line.
-}
placeLine :: Line -> [(Item, Sp)]
placeLine l
  | trial6, Just placed <- placeUniform l = placed
  | otherwise = placeLine' l

trial6 :: Bool
trial6 = irTrial 6
{-# NOINLINE trial6 #-}

{- | 'placeLine' of a line whose glue takes up one ratio: one pass for the
sums, and one that adds the offsets over one denominator, which the ratio
and the expansion give. Nothing for a line with a [fill] or an order of
adjustment that has something to adjust.
-}
placeUniform :: Line -> Maybe [(Item, Sp)]
placeUniform l
  | fills || staged = Nothing
  | otherwise = Just (go (unSp (edgeS - protS) * den) its)
  where
    its = lineItems l
    (protS, protE) = lineProtrusion l
    (edgeS, edgeE) = lineEdge l
    x = toInteger (lineExpansion l)
    Totals natural0 ys zs expandable = foldl' total (Totals 0 0 0 0) its
    total (Totals w y z e) = \case
      Box w' c -> Totals (w + w') y z (if bcExpandable c then e + w' else e)
      Glue w' y' z' _ _ -> Totals (w + w') (y + y') (z + z') e
      Penalty {} -> Totals w y z e
    -- a penalty's width (a hyphen) counts only where the line breaks
    endWidth = case its of
      [] -> 0
      _ -> case last its of
        Penalty w _ _ -> w
        _ -> 0
    -- what the glue takes up, in thousandths of sp
    rest = unSp (lineTarget l - natural0 - endWidth + protS + protE - edgeS - edgeE) * 1000 - unSp expandable * x
    fills = any isFillGlue its
    staged = case lineAdjustOrder l of
      AdjustStaged {} -> rest /= 0
      AdjustUniform -> False
    ratio
      | rest > 0 && ys > 0 = maybe id min (lineStretchLimit l) (rest % (1000 * unSp ys))
      | rest < 0 && zs > 0 = max (-1) (rest % (1000 * unSp zs))
      | otherwise = 0
    (p, q) = (numerator ratio, denominator ratio)
    (den, unit)
      | x == 0 = (q, 1)
      | otherwise = (1000 * q, 1000)
    p' = p * unit
    expanded = (1000 + x) * q
    go !_ [] = []
    go !n (it : more) = (it, Sp (roundHalfEven n den)) : go n' more
      where
        n' = case it of
          Box (Sp w) c
            | x /= 0 && bcExpandable c -> n + w * expanded
            | otherwise -> n + w * den
          Glue (Sp w) (Sp y) (Sp z) _ _ -> n + w * den + (if ratio >= 0 then y else z) * p'
          Penalty {} -> n

-- | A quotient rounded once, half to even; the divisor is positive.
roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven n d
  | d == 1 = n
  | otherwise =
      let (q, m) = n `divMod` d
       in case compare (2 * m) d of
            LT -> q
            GT -> q + 1
            EQ -> if even q then q else q + 1

placeLine' :: Line -> [(Item, Sp)]
placeLine' l =
  let its = lineItems l
      (protS, _) = lineProtrusion l
      (edgeS, _) = lineEdge l
      ex = toRational (lineExpansion l) / 1000
      lastIx = length its - 1
      -- a penalty's width (a hyphen) counts only where the line breaks
      widths _ [] = []
      widths as ((i, it) : more) = case it of
        Box w c -> toRational (unSp w) * (if bcExpandable c then 1 + ex else 1) : widths as more
        Glue {itemWidth = w} -> case as of
          a : as' -> toRational (unSp w) + a : widths as' more
          [] -> toRational (unSp w) : widths [] more
        Penalty w _ _ -> (if i == lastIx then toRational (unSp w) else 0) : widths as more
      offsets = scanl (+) (toRational (unSp (edgeS - protS))) (widths (glueAmounts l) (zip [0 :: Int ..] its))
   in zip its (map (Sp . round) offsets)

{- | What a set line has to take up by its glue (docs/adr/0274): its
target less its natural width and the share of the glyph expansion;
negative when the glue shrinks.
-}
lineRest :: Line -> Rational
lineRest l =
  let its = lineItems l
      (protS, protE) = lineProtrusion l
      (edgeS, edgeE) = lineEdge l
      ex = toRational (lineExpansion l) / 1000
      lastIx = length its - 1
      natural = toRational (unSp (sum [itemWidth it | (i, it) <- zip [0 :: Int ..] its, not (isPenalty it) || i == lastIx] - protS - protE + edgeS + edgeE))
      isPenalty = \case
        Penalty {} -> True
        _ -> False
      expandable = toRational (unSp (sum [w | Box w c <- its, bcExpandable c]))
   in toRational (unSp (lineTarget l)) - natural - expandable * ex

{- | The ratio by which the glue of a set line is stretched or shrunk,
after the glyph expansion has taken its share; a line that stretches no
more than its stretch limit (docs/adr/0274), what is left of the line
left after its last item. It places the glue of a line of 'AdjustUniform'.
-}
glueRatio :: Line -> Rational
glueRatio l =
  let its = lineItems l
      rest = lineRest l
      ys = toRational (unSp (sum [itemStretch g | g@Glue {} <- its]))
      zs = toRational (unSp (sum [itemShrink g | g@Glue {} <- its]))
   in if rest > 0 && ys > 0
        then maybe id min (lineStretchLimit l) (rest / ys)
        else if rest < 0 && zs > 0 then max (-1) (rest / zs) else 0

{- | What each glue of a set line adds to its width, in the order of the
glue (docs/adr/0278); negative where it shrinks. A line of 'AdjustUniform'
takes 'glueRatio' of each. A line of 'AdjustStaged' takes its stages in
order, the kinds of no stage last: each stage up to the shrink or the
stretch of its glue, its glue in proportion to it. What stretching is
left past every stage goes to the glue that stretches, in proportion to
its size, so that each widens by as many em; in proportion to its
stretch where none has a size. A line with the glue of the end of a
paragraph, which takes every stretch, stretches as one of
'AdjustUniform'. The stretch limit (docs/adr/0274) caps what the line
stretches by before the stages share it.
-}
glueAmounts :: Line -> [Rational]
glueAmounts l
  {- a line with fills (root ADR 0491): what the line leaves goes to them
  alone, in equal parts, the odd sp one at a time from the first; the
  other glue keeps its width. A line that shrinks leaves them none -}
  | fills > 0,
    rest > 0 =
      let (q, r) = floor rest `divMod` fills
          share k = toRational (q + (if k < r then 1 else 0))
       in snd (mapAccumL (\k g -> if isFillGlue g then (k + 1, share k) else (k, 0)) 0 gs)
  | otherwise = case lineAdjustOrder l of
      AdjustStaged shrinkOrder stretchOrder
        | rest < 0 -> staged shrinkOrder itemShrink (negate rest) negate (const [])
        | rest > 0, not (any ((>= filStretch) . itemStretch) gs) -> staged stretchOrder itemStretch capped id spread
      _ -> uniform
  where
    gs = [g | g@Glue {} <- lineItems l]
    fills = toInteger (length (filter isFillGlue gs))
    rest = lineRest l
    num = toRational . unSp
    uniform =
      let r = glueRatio l
       in [num (if r >= 0 then itemStretch g else itemShrink g) * r | g <- gs]
    ys = sum (map (num . itemStretch) gs)
    capped = maybe rest (\m -> min rest (m * ys)) (lineStretchLimit l)
    -- the stage of a kind: the first that has it, after every stage for one in none
    stageOf order k = case [i | (i, ks) <- zip [0 :: Int ..] order, k `elem` ks] of
      i : _ -> i
      [] -> length order
    {- each stage up to its limit, in order, its glue in proportion to its
    limit; what is left past the last stage to 'extra' -}
    staged order limitOf amount sign extra =
      let limits = map (num . limitOf) gs
          kinds = map (stageOf order . adjustmentKind . itemKind) gs
          go _ [] = []
          go remaining (k : ks) =
            let cap = sum [lim | (lim, k') <- zip limits kinds, k' == k]
                took = min remaining cap
             in (k, if cap > 0 then took / cap else 0) : go (remaining - took) ks
          shares = go amount [0 .. length order]
          base = [sign (lim * fromMaybe 0 (lookup k shares)) | (lim, k) <- zip limits kinds]
          left = amount - sum limits
       in if left > 0 then zipWith (+) base (extra left <> repeat 0) else base
    -- what is left past every stage, by size, or by stretch where no glue that stretches has a size
    spread left =
      let stretching = [num (itemStretch g) > 0 | g <- gs]
          sizes = [if st then num (itemZw g) else 0 | (g, st) <- zip gs stretching]
          total = sum sizes
          stretches = [if st then num (itemStretch g) else 0 | (g, st) <- zip gs stretching]
       in if total > 0
            then [left * z / total | z <- sizes]
            else if ys > 0 then [left * y / ys | y <- stretches] else map (const 0) gs
