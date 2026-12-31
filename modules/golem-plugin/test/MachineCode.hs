{- | The machine code of the modules of the tests of root ADR 0883, as
scripts\/latex-import\/compile.c makes that of golem. No product makes any,
so it is here (root ADR 0495).
-}
module MachineCode (compileImport) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Data.Word (Word8)
import Foreign.C.String (CString)
import Foreign.C.Types (CSize (..))
import Foreign.Marshal.Alloc (alloca, free)
import Foreign.Ptr (Ptr, castPtr, nullPtr)
import Foreign.Storable (peek, poke)

-- golem-plugin has it in its library
foreign import ccall safe "golem_import_compile" c_compile :: Ptr Word8 -> CSize -> Ptr CSize -> Ptr CString -> IO (Ptr Word8)

-- | The machine code, or why there is none.
compileImport :: ByteString -> IO (Either Text ByteString)
compileImport wasm =
  BU.unsafeUseAsCStringLen wasm $ \(p, n) -> alloca $ \size -> alloca $ \why -> do
    poke why nullPtr
    code <- c_compile (castPtr p) (fromIntegral n) size why
    if code == nullPtr
      then peek why >>= \text -> Left . TE.decodeUtf8Lenient <$> BS.packCString text <* free text
      else peek size >>= \len -> Right <$> BS.packCStringLen (castPtr code, fromIntegral len) <* free code
