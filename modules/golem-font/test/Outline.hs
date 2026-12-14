{- | The outlines of glyphs, for the tests of golem-pdf ADR 0019 that compare
a CFF table made CID-keyed with the font it came from. sofel reads them
with a C function of the test suite (root ADR 0495, I3): an OpenType font
in font units, a bare CFF table at 1000 pixels per em in 26.6. The points
are in em, so the two compare.
-}
module Outline
  ( GlyphOutline (..),
    OutlineSegment (..),
    glyphOutline,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Int (Int32)
import Data.Ratio ((%))
import Data.Word (Word32, Word8)
import Foreign.C.Types (CInt (..), CSize (..))
import Foreign.Marshal.Alloc (alloca)
import Foreign.Marshal.Array (peekArray)
import Foreign.Ptr (Ptr, castPtr)
import Foreign.Storable (peek)
import System.IO.Unsafe (unsafePerformIO)

foreign import ccall safe "golem_test_outline"
  c_outline :: Ptr Word8 -> CSize -> Word32 -> Ptr (Ptr Int32) -> Ptr CSize -> Ptr Word32 -> IO CInt

foreign import ccall unsafe "golem_test_outline_free" c_outlineFree :: Ptr Int32 -> IO ()

-- | A segment, its points in em with the baseline as the origin.
data OutlineSegment
  = OutlineMove !(Rational, Rational)
  | OutlineLine !(Rational, Rational)
  | OutlineQuad !(Rational, Rational) !(Rational, Rational)
  | OutlineCubic !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | OutlineClose
  deriving stock (Eq, Show)

data GlyphOutline = OutlinePath ![OutlineSegment] | OutlineReadFailure
  deriving stock (Eq, Show)

-- | The outline of a glyph of a font or of a bare CFF table.
glyphOutline :: ByteString -> Int -> GlyphOutline
glyphOutline bytes gid = unsafePerformIO $
  unsafeUseAsCStringLen bytes $ \(p, len) ->
    alloca $ \out -> alloca $ \count -> alloca $ \units -> do
      rc <- c_outline (castPtr p) (fromIntegral len) (fromIntegral gid) out count units
      if rc /= 0
        then pure OutlineReadFailure
        else do
          buf <- peek out
          n <- fromIntegral <$> peek count
          u <- toInteger <$> peek units
          values <- peekArray (7 * n) buf
          c_outlineFree buf
          let point x y = (toInteger x % u, toInteger y % u)
          pure (maybe OutlineReadFailure OutlinePath (segments point values))
  where
    segments _ [] = Just []
    segments point (tag : x : y : a : b : c : d : rest) = do
      s <- case tag of
        0 -> Just (OutlineMove (point x y))
        1 -> Just (OutlineLine (point x y))
        2 -> Just (OutlineQuad (point x y) (point a b))
        3 -> Just (OutlineCubic (point x y) (point a b) (point c d))
        4 -> Just OutlineClose
        _ -> Nothing
      (s :) <$> segments point rest
    segments _ _ = Nothing
