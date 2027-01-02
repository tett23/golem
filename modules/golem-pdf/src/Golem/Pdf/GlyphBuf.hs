{- | The glyphs of a line in unboxed arrays. A glyph is a row; the glyphs of
one font, size and matrix in a row are a run, a row of a table of its own.
The garbage collector does not look into the arrays, and the marks of a
page keep nothing of what the glyphs were made from.
-}
module Golem.Pdf.GlyphBuf
  ( GlyphBuf (..),
    BufRun (..),
    BufGlyph (..),
    glyphBuf,
    textStart,
    glyphText,
    runsIn,
    turnedRun,
    toInt32,
  )
where

import Control.Monad.ST (runST)
import Data.Int (Int32)
import Data.Text (Text)
import Data.Text.Unsafe qualified as TU
import Data.Vector.Unboxed qualified as U
import Data.Vector.Unboxed.Mutable qualified as MU
import Data.Word (Word16, Word8)
import GHC.Generics (Generic)
import Golem.Syntax.SameKey (SameKey)

data GlyphBuf = GlyphBuf
  { -- | the glyph of the font
    gbGlyph :: !(U.Vector Word16),
    -- | the code written, a CID (docs/adr ADR 0254)
    gbCode :: !(U.Vector Word16),
    -- | the origin on the page in sp
    gbX :: !(U.Vector Int32),
    gbY :: !(U.Vector Int32),
    -- | the end in 'gbText' of the text of the glyph, in bytes; it starts at the end of the glyph before
    gbTextEnd :: !(U.Vector Int32),
    -- | which glyph of its cluster the glyph is, as its maker numbers them
    gbPart :: !(U.Vector Word8),
    gbRun :: !(U.Vector Int32),
    gbText :: !Text,
    -- | the first glyph of each run, and the number of glyphs at the end
    gbRunFirst :: !(U.Vector Int32),
    gbRunFont :: !(U.Vector Int32),
    gbRunSize :: !(U.Vector Int32),
    -- | the horizontal scale in permille, or 'turnedRun'
    gbRunScale :: !(U.Vector Int32)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The scale of a run turned 90 degrees clockwise.
turnedRun :: Int32
turnedRun = 0

data BufRun = BufRun
  { brFont :: !Int32,
    brSize :: !Int32,
    brScale :: !Int32,
    brGlyphs :: ![BufGlyph]
  }
  deriving stock (Eq, Show)

data BufGlyph = BufGlyph
  { bgGlyph :: !Word16,
    bgCode :: !Word16,
    bgX :: !Int32,
    bgY :: !Int32,
    -- | the length of the text of the glyph in bytes
    bgTextLength :: !Int32,
    bgPart :: !Word8
  }
  deriving stock (Eq, Show)

-- | A number that fits, or nothing: a value is never cut.
toInt32 :: Integer -> Maybe Int32
toInt32 n
  | n >= -2147483648 && n <= 2147483647 = Just (fromInteger n)
  | otherwise = Nothing

-- | The runs in their order, over the text of their glyphs in one.
glyphBuf :: Text -> [BufRun] -> GlyphBuf
glyphBuf text runs = runST $ do
  glyphs <- MU.unsafeNew n
  codes <- MU.unsafeNew n
  xs <- MU.unsafeNew n
  ys <- MU.unsafeNew n
  ends <- MU.unsafeNew n
  parts <- MU.unsafeNew n
  owners <- MU.unsafeNew n
  let putRuns !_ firsts !_ !_ [] = pure (reverse firsts)
      putRuns !r firsts !i !end (run : rest) = do
        (i', end') <- putGlyphs r i end (brGlyphs run)
        putRuns (r + 1) (fromIntegral i : firsts) i' end' rest
      putGlyphs _ !i !end [] = pure (i, end)
      putGlyphs r !i !end (g : gs) = do
        let end' = end + bgTextLength g
        MU.write glyphs i (bgGlyph g)
        MU.write codes i (bgCode g)
        MU.write xs i (bgX g)
        MU.write ys i (bgY g)
        MU.write ends i end'
        MU.write parts i (bgPart g)
        MU.write owners i r
        putGlyphs r (i + 1) end' gs
  firsts <- putRuns 0 [] 0 0 runs
  GlyphBuf
    <$> U.unsafeFreeze glyphs
    <*> U.unsafeFreeze codes
    <*> U.unsafeFreeze xs
    <*> U.unsafeFreeze ys
    <*> U.unsafeFreeze ends
    <*> U.unsafeFreeze parts
    <*> U.unsafeFreeze owners
    <*> pure text
    <*> pure (U.fromListN (nRuns + 1) (firsts <> [fromIntegral n]))
    <*> pure (U.fromListN nRuns (map brFont runs))
    <*> pure (U.fromListN nRuns (map brSize runs))
    <*> pure (U.fromListN nRuns (map brScale runs))
  where
    nRuns = length runs
    n = sum (map (length . brGlyphs) runs)

-- | Where the text of a glyph starts in 'gbText', in bytes.
textStart :: GlyphBuf -> Int -> Int
textStart buf i = if i == 0 then 0 else fromIntegral (gbTextEnd buf U.! (i - 1))

-- | The text a glyph stands for.
glyphText :: GlyphBuf -> Int -> Text
glyphText buf i = TU.takeWord8 (fromIntegral (gbTextEnd buf U.! i) - from) (TU.dropWord8 from (gbText buf))
  where
    from = textStart buf i

-- | The runs of the glyphs from one to before another: the run, its first glyph there and the glyph after its last.
runsIn :: GlyphBuf -> Int -> Int -> [(Int, Int, Int)]
runsIn buf from to
  | from >= to = []
  | otherwise = go from
  where
    go i
      | i >= to = []
      | otherwise =
          let r = fromIntegral (gbRun buf U.! i)
              next = min to (fromIntegral (gbRunFirst buf U.! (r + 1)))
           in (r, i, next) : go next
