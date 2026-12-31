module Main (main) where
import Data.Word
import Data.IORef
import Foreign.Marshal.Alloc
import Foreign.Ptr
import Foreign.Storable
import System.IO.Unsafe
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Foreign.Marshal.Utils
foreign export ccall "import_alloc" ia :: Word32 -> IO (Ptr Word8)
foreign export ccall "import_start" is :: Ptr Word8 -> Word32 -> IO Word32
foreign export ccall "import_give" ig :: Word32 -> Ptr Word8 -> Word32 -> IO Word32
foreign export ccall "import_result" ir :: IO (Ptr Word8)
{-# NOINLINE res #-}
res :: IORef (Ptr Word8)
res = unsafePerformIO (newIORef nullPtr)
main :: IO ()
main = pure ()
ia = mallocBytes . max 1 . fromIntegral
ig _ _ _ = pure 0
ir = readIORef res
-- a manuscript beginning with "A" keeps allocating and keeping; others are given back
is p n = do
  b <- BS.packCStringLen (castPtr p, fromIntegral n)
  let grow = sum (let xs = [1 .. 10 ^ (12 :: Int)] :: [Integer] in xs ++ xs)
  if BS.take 1 b == BS.pack [65] then print grow else pure ()
  q <- mallocBytes (4 + fromIntegral n)
  poke (castPtr q) n
  BU.unsafeUseAsCStringLen b $ \(s, m) -> copyBytes (q `plusPtr` 4) (castPtr s) m
  writeIORef res q >> pure 0
