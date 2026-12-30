{- | The boxes of a line that need nothing but the glyphs of their text, in
unboxed arrays: the glyphs drawn, the boxes they are of, and the places of
their characters in the source. A box that needs more - a colour glyph, an
outline, a synthetic style, an offset out of the range of the arrays - is
drawn by the general path, which gives the same marks and uses.
-}
module Golem.Typeset.PlainRun
  ( PlainBox (..),
    PlainGlyph (..),
    PlainLine (..),
    BoxInfo (..),
    SourceTable (..),
    Place (..),
    DrawnUse (..),
    plainBox,
    plainLine,
    plainReplacements,
    glyphUses,
    plainUses,
    plainUse,
    clusterAt,
    glyphBox,
    glyphPart,
    placesOf,
    placesFrom,
    sourceTable,
    emSp,
    phoneticCharacter,
  )
where

import Control.DeepSeq (NFData (..))
import Control.Monad (guard)
import Data.Int (Int32)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Ratio (denominator, numerator)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Unsafe qualified as TU
import Data.Vector.Unboxed qualified as U
import Data.Word (Word16, Word8)
import Golem.Layout.Look (Look (..), Synthetic (..))
import Golem.LayoutSpec (Rect (..), baselineRatio)
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Preflight.View qualified as V
import Golem.Project.Style.Resolve (SizeSource)
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan, spanLength)
import Golem.Syntax.Span (Segment (..), SegmentKind (..))
import Golem.Typeset.Fonts
import Golem.Typeset.GlyphUse
import Golem.Typeset.TextLayer (ClusterPart (..), actualTextForCluster)
import Golem.Unicode.CharClass (CharClass (..), charClass)
import Golem.Unicode.Grapheme (isTieBar)
import System.Environment (lookupEnv)
import System.IO.Unsafe (unsafePerformIO)

data PlainGlyph = PlainGlyph
  { -- | the number of the font reference
    pgFont :: !Int32,
    pgScale :: !Int32,
    pgGid :: !Word16,
    pgCode :: !Word16,
    pgX :: !Int32,
    pgY :: !Int32,
    -- | the em box along the line, on the page: its lower end and its length
    pgLow :: !Int32,
    pgLength :: !Int32,
    pgPart :: !ClusterPart,
    pgText :: !Text
  }

-- | What the glyphs of a box share.
data BoxInfo = BoxInfo
  { biLook :: !Look,
    biSizeSource :: !SizeSource,
    -- | the inline text the box is of
    biSpan :: !SrcSpan,
    -- | the characters of the box, where the source has them
    biAt :: !(Maybe SrcSpan),
    biVertical :: !Bool,
    -- | the em boxes across the line: their lower edge
    biAcross :: !Int32
  }

data PlainBox = PlainBox
  { pbInfo :: !BoxInfo,
    pbSize :: !Int32,
    pbGlyphs :: ![PlainGlyph],
    pbPlaces :: ![Place]
  }

{- | The characters of a stretch of text in the source: each its own bytes
('WrittenPlace'), one character made of one token ('TokenPlace'), or
characters the source does not have ('NoPlace').
-}
data Place = Place
  { plKind :: !Word8,
    -- | the length of the text in bytes
    plBytes :: !Int32,
    plFile :: !Int32,
    plFrom :: !Int32,
    plTo :: !Int32
  }
  deriving stock (Eq, Show)

writtenPlace, tokenPlace, noPlace :: Word8
writtenPlace = 0
tokenPlace = 1
noPlace = 2

{- | The places of the text of a line. A row is a stretch of the text that
starts at 'stByte'; written text next to each other in the source is one
row, so a character is found from the row it is in and its distance from
the start of the row.
-}
data SourceTable = SourceTable
  { stByte :: !(U.Vector Int32),
    stKind :: !(U.Vector Word8),
    stFile :: !(U.Vector Int32),
    stFrom :: !(U.Vector Int32),
    stTo :: !(U.Vector Int32)
  }
  deriving stock (Eq, Show)

data PlainLine = PlainLine
  { pnBuf :: !P.GlyphBuf,
    pnLow :: !(U.Vector Int32),
    pnLength :: !(U.Vector Int32),
    pnPlaces :: !SourceTable,
    -- | each box with the glyph after its last
    pnBoxes :: ![(BoxInfo, Int)]
  }

-- | A glyph drawn by the general path, or a row of plain boxes.
data DrawnUse = OneUse !GlyphUse | PlainUses !PlainLine

-- | Everything a plain line holds is evaluated with it.
instance NFData DrawnUse where
  rnf = \case
    OneUse u -> rnf u
    PlainUses line -> line `seq` ()

glyphUses :: [DrawnUse] -> [GlyphUse]
glyphUses = concatMap $ \case
  OneUse u -> [u]
  PlainUses line -> plainUses line

partNumber :: ClusterPart -> Word8
partNumber = \case
  ClusterWhole -> 0
  ClusterLead -> 1
  ClusterRest -> 2

-- | Which glyph of its cluster a glyph of a plain line is.
glyphPart :: P.GlyphBuf -> Int -> ClusterPart
glyphPart buf i = case P.gbPart buf U.! i of
  0 -> ClusterWhole
  1 -> ClusterLead
  _ -> ClusterRest

-- | A character of an IPA run or its marks, drawn as one positioned group (root ADR 0597).
phoneticCharacter :: Char -> Bool
phoneticCharacter c =
  charClass c == Phonetic
    || isTieBar c
    || (c >= '\x0318' && c <= '\x033F' && c /= '\x0327' && c /= '\x0328')
    || (c >= '\x1DC4' && c <= '\x1DC9')

{- | The glyphs of the text of a box in a look from a point, as the general
path draws them, when they are plain: vertical or horizontal, turned as a
whole or not, at a scale in permille over 1000.
-}
plainBox :: LoadedFonts -> (SizeSource, SrcSpan, Maybe SrcSpan) -> Look -> Bool -> Bool -> Int -> (Sp, Sp) -> Text -> Maybe PlainBox
plainBox fonts (source, sp, at) look v rotated scale (bx, by) txt = do
  guard (not (T.null txt) && plainLook && T.all plainCharacter txt)
  size32 <- P.toInt32 size
  scale32 <- P.toInt32 (toInteger (1000 + scale))
  guard (scale32 > 0)
  glyphs <- place 0 [found | (role, r, _) <- runsOf fonts look txt, found <- shapedRun role r]
  first : _ <- pure glyphs
  guard (not (T.null (pgText first)) && pgPart first /= ClusterRest)
  places <- placesOf sp (textOf glyphs)
  across <- P.toInt32 (if v then x0 - size `div` 2 else y0 - emSp size (1 - baselineRatio))
  pure (PlainBox (BoxInfo look source sp at v across) size32 (map (scaled scale32) glyphs) places)
  where
    size = unSp (lkSize look)
    shift = unSp (lkBaselineShift look)
    (x0, y0) = if v then (unSp bx + shift, unSp by) else (unSp bx, unSp by + shift)
    vv = v && not rotated
    plainLook =
      null (lkOutlineRanges look)
        && isNothing (lkOutline look)
        && isNothing (lkInlineGlyph look)
        && unstyled (lkSynthetic look)
        && unstyled (lkLatinSynthetic look)
    unstyled s = not (synSlant s || synBold s)
    plainCharacter c = c /= '\xFE0E' && (v || not (phoneticCharacter c))
    shapedRun role r =
      let shaped = lfShape fonts ((shapingForFonts fonts vv look (T.head r)) {shRole = role, shVertical = vv}) r
       in if lkTracking look == 0 then map (,0) shaped else zip shaped (map (unSp . fst) (trackingAfter (lookTracking look) (T.length r) shaped))
    scaled s g = if pgScale g == 1 then g {pgScale = if v then 1000 else s} else g
    -- the glyphs from an offset along the line, each checked to fit the arrays
    place _ [] = Just []
    place !off ((sh, extra) : rest) = do
      let face = shFace sh
          turned = shTurned sh && vv
          end = off + emSp size (shAdvance sh) + extra
          (gx, gy)
            | turned = (x0 - emSp size (lfEmBoxCentral fonts face), y0 - off)
            | v = (x0, y0 - off)
            | otherwise = (x0 + off, y0)
          frame
            | v && (rotated || turned) = FrameTurned
            | v = FrameUpright
            | otherwise = FrameHorizontal scale
          (Sp mx, Sp my)
            | shOffset sh == (0, 0) = (Sp gx, Sp gy)
            | otherwise = offsetOrigin (Sp size) frame (shOffset sh) (Sp gx, Sp gy)
          font = 2 * face + (if vv && not turned then 1 else 0)
          extent = max 0 (end - off)
      guard (shScale sh == 1 && isNothing (lfColour fonts face))
      glyph <-
        PlainGlyph
          <$> P.toInt32 (toInteger font)
          <*> pure (if v && (rotated || turned) then P.turnedRun else 1)
          <*> word16 (shGlyph sh)
          <*> word16 (lfCode fonts face (shGlyph sh))
          <*> P.toInt32 mx
          <*> P.toInt32 my
          <*> P.toInt32 (if v then y0 - end else x0 + off)
          <*> P.toInt32 extent
          <*> pure (shPart sh)
          <*> pure (shText sh)
      (glyph :) <$> place end rest

word16 :: Int -> Maybe Word16
word16 n
  | n >= 0 && n <= 0xFFFF = Just (fromIntegral n)
  | otherwise = Nothing

-- | An amount in em at a size, rounded once, half to even, as 'Golem.Length.zwToSp'.
emSp :: Integer -> Rational -> Integer
emSp size r
  | d == 1 = n
  | otherwise = case compare (2 * m) d of
      LT -> q
      GT -> q + 1
      EQ -> if even q then q else q + 1
  where
    d = denominator r
    n = numerator r * size
    (q, m) = n `divMod` d

textOf :: [PlainGlyph] -> Text
textOf = \case
  [g] -> pgText g
  gs -> T.concat (map pgText gs)

{- | The places of the characters of a text, from the table of the origins
of its span as 'Golem.Syntax.Span.tracedCharacters' reads it: nothing when
the table does not fit the text.
-}
placesOf :: SrcSpan -> Text -> Maybe [Place]
placesOf sp text = case spanOrigins sp of
  Nothing
    | bytes text == spanLength sp -> pure <$> placeOf (Segment OneToOneSegment 0 sp) (bytes text)
    | otherwise -> Just [Place noPlace (fromIntegral (bytes text)) 0 0 0]
  Just segments -> go segments text
  where
    bytes = TU.lengthWord8
    go [] rest = if T.null rest then Just [] else Nothing
    go (segment : more) rest
      | n < 1 || taken <= 0 = Nothing
      | segKind segment == TokenSegment && n /= 1 = Nothing
      | segKind segment == OneToOneSegment && taken /= spanLength (segSpan segment) = Nothing
      | otherwise = (:) <$> placeOf segment taken <*> go more (TU.dropWord8 taken rest)
      where
        n = segCount segment
        -- not above 0 when fewer characters are left
        taken = T.measureOff n rest
    placeOf (Segment kind _ s) len
      | kind == NodeSegment || isNothing (spanSourceNode s) = Just (Place noPlace (fromIntegral len) 0 0 0)
      | FileId file <- spanFile s = do
          from <- P.toInt32 (toInteger (spanStart s))
          to <- P.toInt32 (toInteger (spanEnd s))
          file32 <- P.toInt32 (toInteger file)
          pure (Place (if kind == TokenSegment then tokenPlace else writtenPlace) (fromIntegral len) file32 from to)

-- | The plain boxes next to each other on a line, in arrays.
plainLine :: [PlainBox] -> PlainLine
plainLine boxes =
  PlainLine
    { pnBuf = P.glyphBuf (T.concat (map pgText glyphs)) (if wholeRuns then lineRuns [(pbSize b, g) | b <- boxes, g <- pbGlyphs b] else concatMap boxRuns boxes),
      pnLow = U.fromListN n (map pgLow glyphs),
      pnLength = U.fromListN n (map pgLength glyphs),
      pnPlaces = sourceTable (concatMap pbPlaces boxes),
      pnBoxes = infos 0 boxes
    }
  where
    glyphs = concatMap pbGlyphs boxes
    n = length glyphs
    infos _ [] = []
    infos !from (b : rest) = let !next = from + length (pbGlyphs b); !info = pbInfo b in (info, next) : infos next rest
    boxRuns b = runsBy (pbSize b) (pbGlyphs b)
    -- a run goes on over the boxes of one font, size and scale
    lineRuns = \case
      [] -> []
      (size, g) : rest ->
        let (same, rest') = span (\(s, x) -> s == size && pgFont x == pgFont g && pgScale x == pgScale g) rest
         in P.BufRun (pgFont g) size (pgScale g) (bufGlyph g : map (bufGlyph . snd) same) : lineRuns rest'
    runsBy size = \case
      [] -> []
      g : rest ->
        let (same, rest') = span (\x -> pgFont x == pgFont g && pgScale x == pgScale g) rest
         in P.BufRun (pgFont g) size (pgScale g) (map bufGlyph (g : same)) : runsBy size rest'
    bufGlyph g = P.BufGlyph (pgGid g) (pgCode g) (pgX g) (pgY g) (fromIntegral (TU.lengthWord8 (pgText g))) (partNumber (pgPart g))

-- | GOLEM_IR_RUNS: the runs of a line go over its boxes (trial 3).
wholeRuns :: Bool
wholeRuns = unsafePerformIO (maybe False (const True) <$> lookupEnv "GOLEM_IR_RUNS")
{-# NOINLINE wholeRuns #-}

sourceTable :: [Place] -> SourceTable
sourceTable places =
  SourceTable
    (U.fromListN n [b | (b, _) <- rows])
    (U.fromListN n [plKind p | (_, p) <- rows])
    (U.fromListN n [plFile p | (_, p) <- rows])
    (U.fromListN n [plFrom p | (_, p) <- rows])
    (U.fromListN n [plTo p | (_, p) <- rows])
  where
    rows = go 0 places
    n = length rows
    go _ [] = []
    go !from (p : q : rest)
      | plKind p == plKind q, plKind p == noPlace || (plKind p == writtenPlace && plFile p == plFile q && plTo p == plFrom q) = go from (p {plBytes = plBytes p + plBytes q, plTo = plTo q} : rest)
    go !from (p : rest) = (from, p) : go (from + plBytes p) rest

{- | The places of the characters of a stretch of the text of a line, by
its bytes, the first row looked at from a row at or before it: the places
in the order of the characters, a token whole, and nothing for characters
the source does not have. The row of the end comes with them.
-}
placesFrom :: SourceTable -> Int -> Int32 -> Int32 -> (Int, [Maybe SrcSpan])
placesFrom table row0 from to = go (seek row0) from
  where
    rows = U.length (stByte table)
    endOf r = if r + 1 < rows then stByte table U.! (r + 1) else maxBound
    seek r
      | endOf r <= from = seek (r + 1)
      | otherwise = r
    go r b
      | b >= to = (r, [])
      | otherwise =
          let next = min to (endOf r)
              kind = stKind table U.! r
              place' lo hi = mkSpan (FileId (fromIntegral (stFile table U.! r))) (fromIntegral lo) (fromIntegral hi)
              here
                | kind == noPlace = Nothing
                | kind == tokenPlace = Just (place' (stFrom table U.! r) (stTo table U.! r))
                | otherwise = let start = stFrom table U.! r - stByte table U.! r in Just (place' (start + b) (start + next))
              (r', more) = if next < to then go (r + 1) next else (r, [])
           in (r', here : more)

{- | The clusters of a stretch of glyphs whose text the ToUnicode entries of
their font do not give back, each with its text (golem-driver ADR 0030).
-}
plainReplacements :: Map P.FontRef (Map Int Text) -> P.GlyphBuf -> Int -> Int -> [(Int, Int, Text)]
plainReplacements entries buf from to = go from
  where
    go i
      | i >= to = []
      | Just t <- replaced i next = (i, next, t) : go next
      | otherwise = go next
      where
        next
          | glyphPart buf i == ClusterLead = lastRest (i + 1)
          | otherwise = i + 1
    lastRest i
      | i < to && glyphPart buf i == ClusterRest = lastRest (i + 1)
      | otherwise = i
    replaced i next =
      let font = P.FontRef (fromIntegral (P.gbRunFont buf U.! fromIntegral (P.gbRun buf U.! i)))
       in actualTextForCluster (Map.findWithDefault Map.empty font entries) [(fromIntegral (P.gbGlyph buf U.! j), P.glyphText buf j, glyphPart buf j) | j <- [i .. next - 1]]

-- | The uses of the glyphs of a plain line one by one, as the general path gives them.
plainUses :: PlainLine -> [GlyphUse]
plainUses line = [plainUse line info from i | (from, (info, next)) <- zip (0 : map snd (pnBoxes line)) (pnBoxes line), i <- [from .. next - 1]]

-- | The use of a glyph of a box of a plain line, from the first glyph of the box.
plainUse :: PlainLine -> BoxInfo -> Int -> Int -> GlyphUse
plainUse line info from i =
  GlyphUse
    { guRef = P.FontRef font,
      guGlyph = fromIntegral (P.gbGlyph buf U.! i),
      guText = text,
      guFace = font `div` 2,
      guSize = size,
      guColor = lkColor (biLook info),
      guPart = glyphPart buf i,
      guSizeSource = biSizeSource info,
      guGlyphPart = V.PartBase,
      guSpan = biSpan info,
      guAt = clusterAt line info from i,
      guLook = biLook info,
      guOutlineStatus = RegularGlyph,
      guBox = glyphBox line info i,
      guOrigins = Just (characterPlaces (pnPlaces line) (P.textStart buf i) text),
      guJoined = False
    }
  where
    buf = pnBuf line
    r = fromIntegral (P.gbRun buf U.! i)
    font = fromIntegral (P.gbRunFont buf U.! r)
    text = P.glyphText buf i
    size = Sp (toInteger (P.gbRunSize buf U.! r))

-- | The characters of the cluster of a glyph in the source, within those of its box (golem-pdf ADR 0019).
clusterAt :: PlainLine -> BoxInfo -> Int -> Int -> SrcSpan
clusterAt line info from i = case biAt info of
  Nothing -> biSpan info
  Just box
    | start == end, i > from -> clusterAt line info from (i - 1)
    | spanEnd here <= spanEnd box -> here
    | otherwise -> box
    where
      here = mkSpan (spanFile box) (spanStart box + start - before) (spanStart box + end - before)
  where
    buf = pnBuf line
    before = P.textStart buf from
    start = P.textStart buf i
    end = P.textStart buf (i + 1)

-- | The em box of a glyph along its advance (root ADR 0663).
glyphBox :: PlainLine -> BoxInfo -> Int -> Rect
glyphBox line info i
  | biVertical info = Rect across low size len
  | otherwise = Rect low across len size
  where
    buf = pnBuf line
    size = Sp (toInteger (P.gbRunSize buf U.! fromIntegral (P.gbRun buf U.! i)))
    low = Sp (toInteger (pnLow line U.! i))
    len = Sp (toInteger (pnLength line U.! i))
    across = Sp (toInteger (biAcross info))

-- | The place of each character of a text that starts at a byte of the text of a line.
characterPlaces :: SourceTable -> Int -> Text -> [Maybe SrcSpan]
characterPlaces table start text = go start (T.unpack text)
  where
    go _ [] = []
    go b (c : rest) =
      let next = b + TU.lengthWord8 (T.singleton c)
       in snd (placesFrom table 0 (fromIntegral b) (fromIntegral next)) <> go next rest
