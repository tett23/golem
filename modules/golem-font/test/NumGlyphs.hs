{- | The number of the glyphs of a font, for the tests that go through every
glyph (root ADR 0495, I3). The library reads it while loading and keeps no
field of it; the test suite counts the glyphs as FreeType does, with a C
function of its own, from the bytes of the font.
-}
module NumGlyphs (numGlyphs) where

import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Word (Word8)
import Foreign.C.Types (CInt (..), CSize (..))
import Foreign.Ptr (Ptr, castPtr)
import Golem.Font (Font, fontBytes)

foreign import ccall safe "golem_test_num_glyphs" c_numGlyphs :: Ptr Word8 -> CSize -> IO CInt

-- | The num_glyphs of FreeType for the font; fails when FreeType cannot open it.
numGlyphs :: Font -> IO Int
numGlyphs f = do
  n <- unsafeUseAsCStringLen (fontBytes f) $ \(p, len) -> fromIntegral <$> c_numGlyphs (castPtr p) (fromIntegral len)
  if n < 0 then fail "FreeType cannot open the font" else pure n
