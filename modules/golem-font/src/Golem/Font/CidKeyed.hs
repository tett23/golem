{- | A name-keyed CFF table made CID-keyed before it is embedded as
FontFile3 with the subtype CIDFontType0C (golem-pdf ADR 0019), and the
outlines of CFF CharStrings in exact numbers.

The CID-keyed table has the ROS Adobe-Identity-0 and a CIDCount of the
number of glyphs at the start of its Top DICT, which loses Encoding and
Private; a charset that gives each glyph its own number as its CID; an
FDArray of one Font DICT holding the original Private DICT, and an
FDSelect that gives every glyph that Font DICT. The glyph numbers and the
CharStrings stay, except the CharStrings that end in the seac form of
endchar (four arguments besides the width): those depend on the
StandardEncoding of a name-keyed font, so each becomes the outline of its
base glyph with the outline of its accent moved by adx and ady joined to
it, without hints. A table that is already CID-keyed is returned as it is.

The outlines are read with exact numbers: the operands are integers or
16.16 fixed numbers, and only the operators that keep them exact are run
(the path, hint and subroutine operators, and the arithmetic of add, sub,
neg, abs and the stack). A glyph whose outline needs div, mul, sqrt or
random cannot be written again exactly, and is a 'CidKeyedUnreadable' when
the glyph is used (golem-pdf ADR 0020).
-}
module Golem.Font.CidKeyed
  ( CidKeyedError (..),
    cidKeyedCff,
    seacComponents,
    cffGlyphTop,
  )
where

import Control.Monad (unless, when)
import Data.Array (Array, listArray, (!))
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.IntSet (IntSet)
import Data.IntSet qualified as IntSet
import Data.List (elemIndex)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Ratio (denominator, numerator)
import Data.Word (Word8)
import Golem.Font.Cff (sidGlyph, standardEncoding)

-- | Why a name-keyed table cannot be made CID-keyed (golem-pdf ADR 0019).
data CidKeyedError
  = -- | the table cannot be read as a CFF table
    CidKeyedMalformed
  | -- | the seac of a glyph used names a base or an accent glyph the font has not (G08115, golem-pdf ADR 0020)
    CidKeyedMissingComponent !Int
  | -- | the outline of the glyph's seac cannot be read exactly
    CidKeyedUnreadable !Int
  deriving stock (Eq, Show)

-- ------------------------------------------------------------------ reading

slice :: Int -> Int -> ByteString -> ByteString
slice off len = BS.take len . BS.drop off

uN :: Int -> ByteString -> Int -> Maybe Int
uN n b o
  | o < 0 || n < 1 || o + n > BS.length b = Nothing
  | otherwise = Just (BS.foldl' (\a w -> a `shiftL` 8 .|. fromIntegral w) 0 (slice o n b))

-- | The items of an INDEX at an offset, and the offset after it.
readIndex :: ByteString -> Int -> Maybe ([ByteString], Int)
readIndex = readIndexWith True

{- | An INDEX; with @ordered@ False, offsets that go back are taken as an
empty item, as FreeType reads such a CharStrings INDEX (root ADR 0420).
-}
readIndexWith :: Bool -> ByteString -> Int -> Maybe ([ByteString], Int)
readIndexWith ordered t o = do
  count <- uN 2 t o
  if count == 0
    then Just ([], o + 2)
    else do
      offSize <- uN 1 t (o + 2)
      unless (offSize >= 1 && offSize <= 4) Nothing
      offsets <- mapM (\i -> uN offSize t (o + 3 + i * offSize)) [0 .. count]
      let base = o + 3 + (count + 1) * offSize - 1
          end = base + last offsets
      unless (take 1 offsets == [1] && (not ordered || and (zipWith (<=) offsets (drop 1 offsets))) && all (\v -> base + v <= BS.length t) offsets) Nothing
      Just ([slice (base + a) (max 0 (b - a)) t | (a, b) <- zip offsets (drop 1 offsets)], end)

-- | An operand of a DICT: its bytes as written, and its value when it is an integer.
data Operand = Operand !ByteString !(Maybe Int)

-- | The entries of a DICT in order: the operator (12 x as 1200 + x) and its operands.
readDict :: ByteString -> Maybe [(Int, [Operand])]
readDict = go [] []
  where
    go entries ops b = case BS.uncons b of
      Nothing -> if null ops then Just (reverse entries) else Nothing
      Just (b0, rest)
        | b0 == 12 -> do
            (b1, rest') <- BS.uncons rest
            go ((1200 + fromIntegral b1, reverse ops) : entries) [] rest'
        | b0 <= 21 -> go ((fromIntegral b0, reverse ops) : entries) [] rest
        | b0 == 28 -> integer 3 (\bs -> signed 16 (fromIntegral (bs !! 1) `shiftL` 8 .|. fromIntegral (bs !! 2)))
        | b0 == 29 -> integer 5 (signed 32 . foldl (\a w -> a `shiftL` 8 .|. fromIntegral w) 0 . drop 1)
        | b0 == 30 ->
            let n = 1 + maybe (BS.length rest) (+ 1) (BS.findIndex (\w -> w .&. 0x0f == 0x0f || w .&. 0xf0 == 0xf0) rest)
             in if n > BS.length b then Nothing else go entries (Operand (BS.take n b) Nothing : ops) (BS.drop n b)
        | b0 >= 32 && b0 <= 246 -> integer 1 (const (fromIntegral b0 - 139))
        | b0 >= 247 && b0 <= 250 -> integer 2 (\bs -> (fromIntegral b0 - 247) * 256 + fromIntegral (bs !! 1) + 108)
        | b0 >= 251 && b0 <= 254 -> integer 2 (\bs -> negate ((fromIntegral b0 - 251) * 256 + fromIntegral (bs !! 1) + 108))
        | otherwise -> Nothing
      where
        integer n value
          | BS.length b < n = Nothing
          | otherwise = go entries (Operand (BS.take n b) (Just (value (BS.unpack (BS.take n b)))) : ops) (BS.drop n b)
    signed :: Int -> Int -> Int
    signed bits v = if v >= 1 `shiftL` (bits - 1) then v - 1 `shiftL` bits else v

intsOf :: [(Int, [Operand])] -> Int -> Maybe [Int]
intsOf d op = lookup op d >>= mapM (\(Operand _ v) -> v)

-- ------------------------------------------------------------------ the font

-- | The number of subroutines, and an array of them by their numbers from 0 (root ADR 0812).
data Subrs = Subrs !Int !(Array Int ByteString)

subrsOf :: [ByteString] -> Subrs
subrsOf items = Subrs n (listArray (0, n - 1) items)
  where
    n = length items

-- | What the outlines of a table need: its CharStrings, its subroutines and how a glyph of a code is found.
data Font = Font
  { fCharStrings :: ![ByteString],
    fGlobals :: !Subrs,
    fLocals :: !(Int -> Subrs),
    -- | the glyph of a SID by the charset; Nothing in a CID-keyed font
    fGlyphOfSid :: !(Maybe (Int -> Maybe Int))
  }

-- | The parts of a table, as read from its header.
data Parts = Parts
  { pNames :: !ByteString,
    pTop :: ![(Int, [Operand])],
    pStrings :: ![ByteString],
    pGlobalsBytes :: !ByteString,
    pFont :: !Font,
    pPrivate :: !(Maybe ([(Int, [Operand])], [ByteString]))
  }

readParts :: ByteString -> Maybe Parts
readParts t = do
  hdrSize <- uN 1 t 2
  when (hdrSize < 4) Nothing
  (_, namesEnd) <- readIndex t hdrSize
  (tops, topsEnd) <- readIndex t namesEnd
  (strings, stringsEnd) <- readIndex t topsEnd
  (globals, globalsEnd) <- readIndex t stringsEnd
  topBytes <- case tops of
    b : _ -> Just b
    [] -> Nothing
  top <- readDict topBytes
  csOff <- intsOf top 17 >>= single
  -- the CharStrings INDEX as FreeType reads it: an item whose offsets go back is empty
  (charStrings, _) <- readIndexWith False t csOff
  let nGlyphs = length charStrings
      privateAt d = case intsOf d 18 of
        Nothing -> Just Nothing
        Just [size, off] -> do
          when (off < 0 || size < 0 || off + size > BS.length t) Nothing
          p <- readDict (slice off size t)
          subrs <- case intsOf p 19 of
            Just [s] -> fst <$> readIndex t (off + s)
            Nothing -> Just []
            Just _ -> Nothing
          Just (Just (p, subrs))
        Just _ -> Nothing
  if isJust (lookup 1230 top)
    then do
      fdArrayOff <- intsOf top 1236 >>= single
      fdSelectOff <- intsOf top 1237 >>= single
      (fds, _) <- readIndex t fdArrayOff
      privates <- mapM (\fd -> readDict fd >>= privateAt) fds
      select <- fdSelect t nGlyphs fdSelectOff
      let none = subrsOf []
          -- one value for each Font DICT, made only when a glyph of it needs it
          tables = map (maybe none (subrsOf . snd)) privates
          locals g = fromMaybe none (select g >>= atMaybe tables)
      Just (Parts (slice hdrSize (namesEnd - hdrSize) t) top strings (slice stringsEnd (globalsEnd - stringsEnd) t) (Font charStrings (subrsOf globals) locals Nothing) Nothing)
    else do
      private <- privateAt top
      let charsetOff = fromMaybe 0 (intsOf top 15 >>= single)
          locals = subrsOf (maybe [] snd private)
      Just (Parts (slice hdrSize (namesEnd - hdrSize) t) top strings (slice stringsEnd (globalsEnd - stringsEnd) t) (Font charStrings (subrsOf globals) (const locals) (Just (sidGlyph t nGlyphs charsetOff))) private)
  where
    single = \case
      [v] -> Just v
      _ -> Nothing

-- | The Font DICT of each glyph by an FDSelect of format 0 or 3.
fdSelect :: ByteString -> Int -> Int -> Maybe (Int -> Maybe Int)
fdSelect t nGlyphs off =
  uN 1 t off >>= \case
    0 -> do
      fds <- mapM (\g -> uN 1 t (off + 1 + g)) [0 .. nGlyphs - 1]
      let m = Map.fromList (zip [0 ..] fds)
      Just (`Map.lookup` m)
    3 -> do
      n <- uN 2 t (off + 1)
      ranges <- mapM (\i -> (,) <$> uN 2 t (off + 3 + 3 * i) <*> uN 1 t (off + 5 + 3 * i)) [0 .. n - 1]
      sentinel <- uN 2 t (off + 3 + 3 * n)
      let m = Map.fromList ranges
      Just (\g -> if g >= sentinel then Nothing else snd <$> Map.lookupLE g m)
    _ -> Nothing

-- ------------------------------------------------------------------ outlines

type Point = (Rational, Rational)

data Segment = SLine !Point | SCurve !Point !Point !Point
  deriving stock (Eq, Show)

-- | A contour: its first point and its segments in order.
type Contour = (Point, [Segment])

data Outline = Outline
  { oWidth :: !(Maybe Rational),
    oContours :: ![Contour],
    -- | adx, ady, bchar and achar of a seac
    oSeac :: !(Maybe (Rational, Rational, Int, Int))
  }

data Failure = Unreadable | Missing
  deriving stock (Eq)

data St = St
  { stStack :: ![Rational],
    stPoint :: !Point,
    stDone :: ![Contour],
    stOpen :: !(Maybe (Point, [Segment])),
    stHints :: !Int,
    stWidthRead :: !Bool,
    stWidth :: !(Maybe Rational),
    stStore :: !(Map.Map Int Rational),
    stSteps :: !Int
  }

data Exit = Returned | Ended !(Maybe (Rational, Rational, Int, Int))

-- | Runs the CharString of a glyph, its subroutines included.
runGlyph :: Font -> Int -> Either Failure Outline
runGlyph font g = do
  cs <- maybe (Left Unreadable) Right (atMaybe (fCharStrings font) g)
  (st, exit) <- run font (fLocals font g) 0 cs (St [] (0, 0) [] Nothing 0 False Nothing Map.empty 0)
  -- a CharString that runs out without endchar ends there, as FreeType reads it (root ADR 0420)
  let seac = case exit of
        Returned -> Nothing
        Ended s -> s
      st' = closeOpen st
  Right (Outline (stWidth st') (reverse (stDone st')) seac)

-- | The contours of a glyph, the components of a seac included.
glyphContours :: Font -> Int -> Either Failure (Maybe Rational, [Contour], Bool)
glyphContours font g = do
  o <- runGlyph font g
  case oSeac o of
    Nothing -> Right (oWidth o, oContours o, False)
    Just (adx, ady, bchar, achar) -> do
      byName <- maybe (Left Unreadable) Right (fGlyphOfSid font)
      let component code = maybe (Left Missing) Right (byName (standardEncoding code))
      base <- component bchar
      accent <- component achar
      b <- runGlyph font base
      a <- runGlyph font accent
      when (isJust (oSeac b) || isJust (oSeac a)) (Left Unreadable)
      -- the accent first, as FreeType lays a seac out
      Right (oWidth o, oContours o <> map (moved (adx, ady)) (oContours a) <> oContours b, True)
  where
    moved (dx, dy) (p, ss) = (shift p, map (\case SLine q -> SLine (shift q); SCurve q r s -> SCurve (shift q) (shift r) (shift s)) ss)
      where
        shift (x, y) = (x + dx, y + dy)

atMaybe :: [a] -> Int -> Maybe a
atMaybe xs i
  | i < 0 = Nothing
  | otherwise = case drop i xs of
      x : _ -> Just x
      [] -> Nothing

-- | The subroutine that an operand calls: the operand plus the bias is its number.
calledSubr :: Subrs -> Integer -> Maybe ByteString
calledSubr (Subrs n items) operand
  | k >= 0 && k < n = Just (items ! k)
  | otherwise = Nothing
  where
    k = fromInteger operand + bias n

closeOpen :: St -> St
closeOpen st = case stOpen st of
  Just (p, ss@(_ : _)) -> st {stDone = (p, reverse ss) : stDone st, stOpen = Nothing}
  _ -> st {stOpen = Nothing}

bias :: Int -> Int
bias n
  | n < 1240 = 107
  | n < 33900 = 1131
  | otherwise = 32768

-- | The operators a glyph may run, its subroutines included.
stepLimit :: Int
stepLimit = 100000

run :: Font -> Subrs -> Int -> ByteString -> St -> Either Failure (St, Exit)
run font locals depth = go
  where
    go cs st0 = do
      let st = st0 {stSteps = stSteps st0 + 1}
      when (stSteps st > stepLimit) (Left Unreadable)
      case BS.uncons cs of
        -- the end of a CharString or a subroutine without endchar or return ends it, as FreeType reads it
        Nothing -> Right (st, Returned)
        Just (b0, rest)
          | b0 == 28 -> case BS.unpack (BS.take 2 rest) of
              [h, l] -> push (fromIntegral (signed16 (fromIntegral h `shiftL` 8 .|. fromIntegral l))) (BS.drop 2 rest) st
              _ -> Left Unreadable
          | b0 >= 32 && b0 <= 246 -> push (fromIntegral b0 - 139) rest st
          | b0 >= 247 && b0 <= 250 -> case BS.uncons rest of
              Just (b1, rest') -> push (fromIntegral ((fromIntegral b0 - 247) * 256 + fromIntegral b1 + 108 :: Int)) rest' st
              Nothing -> Left Unreadable
          | b0 >= 251 && b0 <= 254 -> case BS.uncons rest of
              Just (b1, rest') -> push (fromIntegral (negate ((fromIntegral b0 - 251) * 256 + fromIntegral b1 + 108) :: Int)) rest' st
              Nothing -> Left Unreadable
          | b0 == 255 -> case BS.unpack (BS.take 4 rest) of
              ws@[_, _, _, _] ->
                let v = foldl (\a w -> a `shiftL` 8 .|. fromIntegral w) 0 ws :: Integer
                    s = if v >= 0x80000000 then v - 0x100000000 else v
                 in push (fromInteger s / 65536) (BS.drop 4 rest) st
              _ -> Left Unreadable
          | b0 == 12 -> case BS.uncons rest of
              Just (b1, rest') -> escape b1 rest' st
              Nothing -> Left Unreadable
          | otherwise -> operator b0 rest st
    push v rest st
      | length (stStack st) >= 513 = Left Unreadable
      | otherwise = go rest st {stStack = v : stStack st}
    args = reverse . stStack
    clear st = st {stStack = []}
    -- the width before the arguments of the first stack-clearing operator
    withWidth expectedEven st =
      let as = args st
       in if stWidthRead st
            then (as, st)
            else
              if odd (length as) == expectedEven
                then case as of
                  w : rest -> (rest, st {stWidthRead = True, stWidth = Just w})
                  [] -> (as, st {stWidthRead = True})
                else (as, st {stWidthRead = True})
    -- an operator that takes exactly n arguments besides an optional width
    withWidthCount n st =
      let as = args st
       in if stWidthRead st
            then (as, st)
            else
              if length as == n + 1
                then case as of
                  w : rest -> (rest, st {stWidthRead = True, stWidth = Just w})
                  [] -> (as, st {stWidthRead = True})
                else (as, st {stWidthRead = True})
    moveTo (dx, dy) st =
      let st' = closeOpen st
          (x, y) = stPoint st'
          p = (x + dx, y + dy)
       in st' {stPoint = p, stOpen = Just (p, [])}
    lineTo (dx, dy) st =
      let (x, y) = stPoint st
          p = (x + dx, y + dy)
          (start, ss) = fromMaybe (stPoint st, []) (stOpen st)
       in st {stPoint = p, stOpen = Just (start, SLine p : ss)}
    curveTo (dxa, dya) (dxb, dyb) (dxc, dyc) st =
      let (x, y) = stPoint st
          a = (x + dxa, y + dya)
          b = (fst a + dxb, snd a + dyb)
          c = (fst b + dxc, snd b + dyc)
          (start, ss) = fromMaybe (stPoint st, []) (stOpen st)
       in st {stPoint = c, stOpen = Just (start, SCurve a b c : ss)}
    stems st =
      let (as, st') = withWidth True st
       in if odd (length as) then Left Unreadable else Right (clear st' {stHints = stHints st' + length as `div` 2})
    operator b0 rest st = case b0 of
      1 -> stems st >>= go rest
      3 -> stems st >>= go rest
      18 -> stems st >>= go rest
      23 -> stems st >>= go rest
      19 -> mask rest st
      20 -> mask rest st
      21 -> do
        let (as, st') = withWidthCount 2 st
        case as of
          [dx, dy] -> go rest (clear (moveTo (dx, dy) st'))
          _ -> Left Unreadable
      22 -> do
        let (as, st') = withWidthCount 1 st
        case as of
          [dx] -> go rest (clear (moveTo (dx, 0) st'))
          _ -> Left Unreadable
      4 -> do
        let (as, st') = withWidthCount 1 st
        case as of
          [dy] -> go rest (clear (moveTo (0, dy) st'))
          _ -> Left Unreadable
      5 -> pairs (args st) st >>= go rest . clear
      6 -> go rest (clear (alternating True (args st) st))
      7 -> go rest (clear (alternating False (args st) st))
      8 -> curves (args st) st >>= go rest . clear
      24 -> case splitAt (length (args st) - 2) (args st) of
        (cs', [dx, dy]) | length cs' `mod` 6 == 0 -> curves cs' st >>= go rest . clear . lineTo (dx, dy)
        _ -> Left Unreadable
      25 -> case splitAt (length (args st) - 6) (args st) of
        (ls, c@[_, _, _, _, _, _]) | even (length ls) -> pairs ls st >>= curves c >>= go rest . clear
        _ -> Left Unreadable
      26 -> vvcurve (args st) st >>= go rest . clear
      27 -> hhcurve (args st) st >>= go rest . clear
      30 -> go rest . clear =<< hvAlternating False (args st) st
      31 -> go rest . clear =<< hvAlternating True (args st) st
      10 -> call (stStack st) locals rest st
      29 -> call (stStack st) (fGlobals font) rest st
      11 -> Right (st, Returned)
      14 -> do
        let as0 = args st
            (as, st')
              | stWidthRead st = (as0, st)
              | odd (length as0) = case as0 of
                  w : r -> (r, st {stWidthRead = True, stWidth = Just w})
                  [] -> (as0, st)
              | otherwise = (as0, st {stWidthRead = True})
        case as of
          [] -> Right (st', Ended Nothing)
          [adx, ady, bchar, achar]
            | Just b <- code bchar,
              Just a <- code achar ->
                Right (st', Ended (Just (adx, ady, b, a)))
          _ -> Left Unreadable
      _ -> Left Unreadable
    code v = if denominator v == 1 && v >= 0 && v <= 255 then Just (fromInteger (numerator v)) else Nothing
    mask rest st = do
      let (as, st') = withWidth True st
      when (odd (length as)) (Left Unreadable)
      let hints = stHints st' + length as `div` 2
          n = (hints + 7) `div` 8
      when (BS.length rest < n) (Left Unreadable)
      go (BS.drop n rest) (clear st' {stHints = hints})
    call stack subrs rest st = case stack of
      i : below
        | depth < 10,
          denominator i == 1,
          Just body <- calledSubr subrs (numerator i) -> do
            (st', exit) <- run font locals (depth + 1) body st {stStack = below}
            case exit of
              Returned -> go rest st'
              Ended _ -> Right (st', exit)
      _ -> Left Unreadable
    pairs as st = case as of
      [] -> Right st
      dx : dy : more -> pairs more (lineTo (dx, dy) st)
      _ -> Left Unreadable
    alternating horizontal as st = case as of
      [] -> st
      d : more -> alternating (not horizontal) more (lineTo (if horizontal then (d, 0) else (0, d)) st)
    curves as st = case as of
      [] -> Right st
      a : b : c : d : e : f : more -> curves more (curveTo (a, b) (c, d) (e, f) st)
      _ -> Left Unreadable
    vvcurve as st = case as of
      [] -> Right st
      _
        | odd (length as),
          dx1 : more <- as -> case more of
            dya : dxb : dyb : dyc : rest' -> vvcurve rest' (curveTo (dx1, dya) (dxb, dyb) (0, dyc) st)
            _ -> Left Unreadable
      dya : dxb : dyb : dyc : rest' -> vvcurve rest' (curveTo (0, dya) (dxb, dyb) (0, dyc) st)
      _ -> Left Unreadable
    hhcurve as st = case as of
      [] -> Right st
      _
        | odd (length as),
          dy1 : more <- as -> case more of
            dxa : dxb : dyb : dxc : rest' -> hhcurve rest' (curveTo (dxa, dy1) (dxb, dyb) (dxc, 0) st)
            _ -> Left Unreadable
      dxa : dxb : dyb : dxc : rest' -> hhcurve rest' (curveTo (dxa, 0) (dxb, dyb) (dxc, 0) st)
      _ -> Left Unreadable
    -- hvcurveto (starting horizontal) and vhcurveto, with the last df
    hvAlternating horizontal as st = case as of
      [] -> Right st
      [a, b, c, d] -> Right (one horizontal a b c d 0 st)
      [a, b, c, d, e] -> Right (one horizontal a b c d e st)
      a : b : c : d : more -> hvAlternating (not horizontal) more (one horizontal a b c d 0 st)
      _ -> Left Unreadable
    one horizontal a b c d e st =
      if horizontal
        then curveTo (a, 0) (b, c) (e, d) st
        else curveTo (0, a) (b, c) (d, e) st
    escape b1 rest st = case b1 of
      35 -> case args st of
        [a, b, c, d, e, f, g, h, i, j, k, l, _] -> go rest (clear (curveTo (g, h) (i, j) (k, l) (curveTo (a, b) (c, d) (e, f) st)))
        _ -> Left Unreadable
      34 -> case args st of
        [dx1, dx2, dy2, dx3, dx4, dx5, dx6] -> go rest (clear (curveTo (dx4, 0) (dx5, negate dy2) (dx6, 0) (curveTo (dx1, 0) (dx2, dy2) (dx3, 0) st)))
        _ -> Left Unreadable
      36 -> case args st of
        [dx1, dy1, dx2, dy2, dx3, dx4, dx5, dy5, dx6] -> go rest (clear (curveTo (dx4, 0) (dx5, dy5) (dx6, negate (dy1 + dy2 + dy5)) (curveTo (dx1, dy1) (dx2, dy2) (dx3, 0) st)))
        _ -> Left Unreadable
      37 -> case args st of
        [dx1, dy1, dx2, dy2, dx3, dy3, dx4, dy4, dx5, dy5, d6] ->
          let dx = dx1 + dx2 + dx3 + dx4 + dx5
              dy = dy1 + dy2 + dy3 + dy4 + dy5
              last' = if abs dx > abs dy then (d6, negate dy) else (negate dx, d6)
           in go rest (clear (curveTo (dx4, dy4) (dx5, dy5) last' (curveTo (dx1, dy1) (dx2, dy2) (dx3, dy3) st)))
        _ -> Left Unreadable
      -- the arithmetic that keeps the numbers exact
      3 -> binary (\a b -> if a /= 0 && b /= 0 then 1 else 0) rest st
      4 -> binary (\a b -> if a /= 0 || b /= 0 then 1 else 0) rest st
      5 -> unary (\a -> if a == 0 then 1 else 0) rest st
      9 -> unary abs rest st
      10 -> binary (+) rest st
      11 -> binary (-) rest st
      14 -> unary negate rest st
      15 -> binary (\a b -> if a == b then 1 else 0) rest st
      18 -> case stStack st of
        _ : below -> go rest st {stStack = below}
        [] -> Left Unreadable
      20 -> case stStack st of
        i : v : below | Just k <- code i -> go rest st {stStack = below, stStore = Map.insert k v (stStore st)}
        _ -> Left Unreadable
      21 -> case stStack st of
        i : below | Just k <- code i, Just v <- Map.lookup k (stStore st) -> go rest st {stStack = v : below}
        _ -> Left Unreadable
      22 -> case stStack st of
        v2 : v1 : s2 : s1 : below -> go rest st {stStack = (if v1 <= v2 then s1 else s2) : below}
        _ -> Left Unreadable
      27 -> case stStack st of
        a : below -> go rest st {stStack = a : a : below}
        [] -> Left Unreadable
      28 -> case stStack st of
        a : b : below -> go rest st {stStack = b : a : below}
        _ -> Left Unreadable
      29 -> case stStack st of
        i : below
          | denominator i == 1 ->
              let k = numerator i
               in if k < 0
                    then case below of
                      top : _ -> go rest st {stStack = top : below}
                      [] -> Left Unreadable
                    else case atMaybe below (fromInteger k) of
                      Just v -> go rest st {stStack = v : below}
                      Nothing -> Left Unreadable
        _ -> Left Unreadable
      30 -> case stStack st of
        j : n : below
          | denominator j == 1,
            denominator n == 1,
            numerator n > 0,
            fromInteger (numerator n) <= length below ->
              let count = fromInteger (numerator n)
                  (top, rest') = splitAt count below
                  -- the top of the stack first: rolling by j moves the elements toward the top
                  bottomFirst = reverse top
                  k = fromInteger (numerator j) `mod` count
                  rolled = drop (count - k) bottomFirst <> take (count - k) bottomFirst
               in go rest st {stStack = reverse rolled <> rest'}
        _ -> Left Unreadable
      _ -> Left Unreadable
    unary f rest st = case stStack st of
      a : below -> go rest st {stStack = f a : below}
      [] -> Left Unreadable
    binary f rest st = case stStack st of
      b : a : below -> go rest st {stStack = f a b : below}
      _ -> Left Unreadable
    signed16 :: Int -> Int
    signed16 v = if v >= 0x8000 then v - 0x10000 else v

-- ------------------------------------------------------------------ writing

-- | A Type 2 CharString number: an integer in its shortest form, otherwise 16.16 fixed.
encodeNumber :: Rational -> Maybe [Word8]
encodeNumber v
  | denominator v == 1, n >= -107, n <= 107 = Just [fromInteger (n + 139)]
  | denominator v == 1, n >= 108, n <= 1131 = let w = n - 108 in Just [fromInteger (247 + w `div` 256), fromInteger (w `mod` 256)]
  | denominator v == 1, n <= -108, n >= -1131 = let w = negate n - 108 in Just [fromInteger (251 + w `div` 256), fromInteger (w `mod` 256)]
  | denominator v == 1, n >= -32768, n <= 32767 = Just [28, fromInteger ((n `shiftR` 8) .&. 0xff), fromInteger (n .&. 0xff)]
  | denominator f == 1,
    numerator f >= -0x80000000,
    numerator f <= 0x7fffffff =
      let u = numerator f .&. 0xffffffff
       in Just (255 : [fromInteger ((u `shiftR` s) .&. 0xff) | s <- [24, 16, 8, 0]])
  | otherwise = Nothing
  where
    n = numerator v
    f = v * 65536

-- | The CharString of a width and contours: an rmoveto, rlineto and rrcurveto for each, then endchar.
encodeOutline :: Maybe Rational -> [Contour] -> Maybe ByteString
encodeOutline width contours = do
  let go _ [] = Just []
      go (x, y) ((start@(sx, sy), ss) : more) = do
        move <- numbers [sx - x, sy - y]
        (end, body) <- segs start ss
        rest <- go end more
        Just (move <> [21] <> body <> rest)
      segs p [] = Just (p, [])
      segs (x, y) (s : more) = case s of
        SLine q@(qx, qy) -> do
          b <- numbers [qx - x, qy - y]
          (end, rest) <- segs q more
          Just (end, b <> [5] <> rest)
        SCurve (ax, ay) (bx, by) c@(cx, cy) -> do
          b <- numbers [ax - x, ay - y, bx - ax, by - ay, cx - bx, cy - by]
          (end, rest) <- segs c more
          Just (end, b <> [8] <> rest)
      numbers = fmap concat . mapM encodeNumber
  w <- maybe (Just []) encodeNumber width
  body <- go (0, 0) contours
  Just (BS.pack (w <> body <> [14]))

-- | A DICT integer operand of five bytes, so that its size does not depend on its value.
int5 :: Int -> ByteString
int5 v = BS.pack (29 : [fromIntegral ((v `shiftR` s) .&. 0xff) | s <- [24, 16, 8, 0]])

-- | The shortest DICT integer operand.
dictInt :: Int -> ByteString
dictInt v
  | v >= -107 && v <= 107 = BS.pack [fromIntegral (v + 139)]
  | v >= 108 && v <= 1131 = let w = v - 108 in BS.pack [fromIntegral (247 + w `div` 256), fromIntegral (w `mod` 256)]
  | v <= -108 && v >= -1131 = let w = negate v - 108 in BS.pack [fromIntegral (251 + w `div` 256), fromIntegral (w `mod` 256)]
  | v >= -32768 && v <= 32767 = BS.pack [28, fromIntegral ((v `shiftR` 8) .&. 0xff), fromIntegral (v .&. 0xff)]
  | otherwise = int5 v

operatorBytes :: Int -> ByteString
operatorBytes op = if op >= 1200 then BS.pack [12, fromIntegral (op - 1200)] else BS.pack [fromIntegral op]

entryBytes :: (Int, [Operand]) -> ByteString
entryBytes (op, operands) = BS.concat [b | Operand b _ <- operands] <> operatorBytes op

-- | An INDEX with offsets of the fewest bytes that hold the last.
writeIndex :: [ByteString] -> ByteString
writeIndex [] = BS.pack [0, 0]
writeIndex items =
  let offsets = scanl (+) 1 (map BS.length items)
      offSize = length (takeWhile (<= last offsets) [0xff, 0xffff, 0xffffff]) + 1
      be n v = BS.pack [fromIntegral ((v `shiftR` s) .&. 0xff) | s <- [8 * (n - 1), 8 * (n - 2) .. 0]]
   in be 2 (length items) <> BS.pack [fromIntegral offSize] <> BS.concat (map (be offSize) offsets) <> BS.concat items

-- | The 391 standard strings come before the String INDEX in the numbering of SIDs.
standardStrings :: Int
standardStrings = 391

{- | The table made CID-keyed (golem-pdf ADR 0019); a CID-keyed table as it
is. Of the glyphs used, given with .notdef always among them (golem-pdf ADR
0020), those whose seac names a glyph the font has not are each a
'CidKeyedMissingComponent', in the order of their numbers, before any other
error. A glyph not used whose seac names a glyph the font has not, or
cannot be read, is written as a CharString of length 0.
-}
cidKeyedCff :: IntSet -> ByteString -> Either [CidKeyedError] ByteString
cidKeyedCff usedGlyphs t = do
  parts <- maybe (Left [CidKeyedMalformed]) Right (readParts t)
  if isJust (lookup 1230 (pTop parts))
    then Right t
    else convert parts
  where
    convert parts = do
      let font = pFont parts
          glyphs = [0 .. length (fCharStrings font) - 1]
          rewritten = [(g, oSeac <$> runGlyph font g) | g <- glyphs]
          seacGlyphs = [g | (g, Right (Just _)) <- rewritten]
          flattened = [(g, glyphContours font g) | g <- seacGlyphs]
          isUsed g = g == 0 || IntSet.member g usedGlyphs
          missing = [CidKeyedMissingComponent g | (g, Left Missing) <- flattened, isUsed g]
          unreadable = [CidKeyedUnreadable g | (g, Left Unreadable) <- flattened, isUsed g]
          -- a glyph not used that cannot be written again is written empty (golem-pdf ADR 0020)
          rewrite g = \case
            Right (w, cs, _) | Just b <- encodeOutline w cs -> Right (g, b)
            _ | isUsed g -> Left [CidKeyedUnreadable g]
            _ -> Right (g, BS.empty)
      unless (null missing) (Left missing)
      unless (null unreadable) (Left unreadable)
      replaced <- mapM (uncurry rewrite) flattened
      let replacements = Map.fromList replaced
          charStrings = [Map.findWithDefault cs g replacements | (g, cs) <- zip glyphs (fCharStrings font)]
      Right (assemble parts charStrings)
    assemble parts charStrings =
      let nGlyphs = length charStrings
          (strings, registry) = stringFor "Adobe" (pStrings parts)
          (strings', ordering) = stringFor "Identity" strings
          dropped = [15, 16, 17, 18, 1220, 1230, 1234, 1236, 1237]
          kept = [e | e@(op, _) <- pTop parts, op `notElem` dropped]
          (privateDict, subrs) = fromMaybe ([], []) (pPrivate parts)
          -- the Private DICT with its Subrs written again right after it
          privateBytes subrsOff = BS.concat [if op == 19 then int5 subrsOff <> operatorBytes 19 else entryBytes e | e@(op, _) <- privateDict]
          privateSize = BS.length (privateBytes 0)
          privateOut = privateBytes privateSize
          subrsOut = if null subrs then BS.empty else writeIndex subrs
          topDict charsetAt fdSelectAt csAt fdArrayAt =
            BS.concat
              [ dictInt registry <> dictInt ordering <> dictInt 0 <> operatorBytes 1230,
                BS.concat (map entryBytes kept),
                dictInt nGlyphs <> operatorBytes 1234,
                int5 charsetAt <> operatorBytes 15,
                int5 fdSelectAt <> operatorBytes 1237,
                int5 csAt <> operatorBytes 17,
                int5 fdArrayAt <> operatorBytes 1236
              ]
          header = BS.pack [1, 0, 4, 4]
          names = pNames parts
          stringIndex = writeIndex strings'
          globalsBytes = pGlobalsBytes parts
          topSize = BS.length (writeIndex [topDict 0 0 0 0])
          charsetOff = BS.length header + BS.length names + topSize + BS.length stringIndex + BS.length globalsBytes
          charset = if nGlyphs >= 2 then BS.pack [2, 0, 1, fromIntegral ((nGlyphs - 2) `shiftR` 8), fromIntegral ((nGlyphs - 2) .&. 0xff)] else BS.pack [0]
          fdSelectOff = charsetOff + BS.length charset
          fdSelectBytes = BS.pack [3, 0, 1, 0, 0, 0, fromIntegral (nGlyphs `shiftR` 8), fromIntegral (nGlyphs .&. 0xff)]
          csOff = fdSelectOff + BS.length fdSelectBytes
          csIndex = writeIndex charStrings
          fdArrayOff = csOff + BS.length csIndex
          privateOff = fdArrayOff + BS.length (writeIndex [fontDict 0 0])
          fontDict size off = int5 size <> int5 off <> operatorBytes 18
          fdArray = writeIndex [fontDict (BS.length privateOut) privateOff]
       in BS.concat
            [ header,
              names,
              writeIndex [topDict charsetOff fdSelectOff csOff fdArrayOff],
              stringIndex,
              globalsBytes,
              charset,
              fdSelectBytes,
              csIndex,
              fdArray,
              privateOut,
              subrsOut
            ]
    -- the SID of a string, added at the end of the String INDEX when it is not there
    stringFor s strings = case elemIndex s strings of
      Just i -> (strings, standardStrings + i)
      Nothing -> (strings <> [s], standardStrings + length strings)

{- | The base and accent glyphs of the seacs of the glyphs in a name-keyed
CFF table (golem-pdf ADR 0019), which the subset keeps: a component the
font has not, and a glyph whose CharString cannot be run, give none.
-}
seacComponents :: ByteString -> [Int] -> [Int]
seacComponents t gids = case readParts t of
  Nothing -> []
  Just parts ->
    let font = pFont parts
        byName = fromMaybe (const Nothing) (fGlyphOfSid font)
     in [ c
        | g <- gids,
          Right o <- [runGlyph font g],
          Just (_, _, bchar, achar) <- [oSeac o],
          Just c <- map (byName . standardEncoding) [bchar, achar]
        ]

{- | The top of the control box of a glyph's outline in a CFF table, its
seac components included (golem-pdf ADR 0019): the largest y of the points
of its contours, the control points of curves among them. 'Just Nothing'
for a glyph that draws no contour, Nothing when the outline cannot be read
exactly.
-}
cffGlyphTop :: ByteString -> Int -> Maybe (Maybe Rational)
cffGlyphTop t g = do
  parts <- readParts t
  (_, contours, _) <- either (const Nothing) Just (glyphContours (pFont parts) g)
  let ys = concat [snd p : concatMap segmentYs ss | (p, ss) <- contours]
  Just (if null ys then Nothing else Just (maximum ys))
  where
    segmentYs = \case
      SLine (_, y) -> [y]
      SCurve (_, a) (_, b) (_, c) -> [a, b, c]
