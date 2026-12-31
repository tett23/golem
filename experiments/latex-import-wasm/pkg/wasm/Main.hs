{- | A trial (root ADR 0883): the import of LaTeX as a wasm reactor. The module
asks for nothing of its own: a file beside the manuscript is asked for by the
answer 1 of import_start and import_give, and the host gives it with
import_give, so the conversion goes on where it was.
-}
module Main (main) where

import Control.Exception (AsyncException (HeapOverflow), handle, throwIO)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.IORef
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32, Word8)
import Foreign.Marshal.Alloc (free, mallocBytes)
import Foreign.Marshal.Utils (copyBytes)
import Foreign.Ptr (Ptr, castPtr, nullPtr, plusPtr)
import Foreign.Storable (poke)
import Golem.Markdown.Convert
import Golem.Syntax.Span (FileId (..))
import System.IO.Unsafe (unsafePerformIO)

-- | A conversion that is done, or that waits for a file.
data Ask a = Done a | Need FilePath (LatexFile -> Ask a)

instance Functor Ask where
  fmap f = \case Done a -> Done (f a); Need p k -> Need p (fmap f . k)

instance Applicative Ask where
  pure = Done
  f <*> a = f >>= (<$> a)

instance Monad Ask where
  Done a >>= f = f a
  Need p k >>= f = Need p (\file -> k file >>= f)

{-# NOINLINE waiting #-}
waiting :: IORef (LatexFile -> Ask LatexImport)
waiting = unsafePerformIO (newIORef (const (error "no file was asked for")))

{-# NOINLINE result #-}
result :: IORef (Ptr Word8)
result = unsafePerformIO (newIORef nullPtr)

foreign export ccall "import_alloc" importAlloc :: Word32 -> IO (Ptr Word8)

foreign export ccall "import_start" importStart :: Ptr Word8 -> Word32 -> IO Word32

foreign export ccall "import_give" importGive :: Word32 -> Ptr Word8 -> Word32 -> IO Word32

foreign export ccall "import_result" importResult :: IO (Ptr Word8)

-- | Not called: the module is a reactor (-no-hs-main).
main :: IO ()
main = pure ()

importAlloc :: Word32 -> IO (Ptr Word8)
importAlloc = mallocBytes . max 1 . fromIntegral

-- | The bytes of a buffer of importAlloc, which is given back.
taken :: Ptr Word8 -> Word32 -> IO ByteString
taken p n = BS.packCStringLen (castPtr p, fromIntegral n) <* free p

-- | The answer 2 when the heap reached the -M of the module (golem-import-poc.cabal).
bounded :: IO Word32 -> IO Word32
bounded = handle $ \case
  HeapOverflow -> pure 2
  other -> throwIO other

-- | 0: the result is there; 1: the result is the path of a file to give.
importStart :: Ptr Word8 -> Word32 -> IO Word32
importStart p n = bounded $ taken p n >>= step . importLatex (`Need` Done) [] "main.tex" (FileId 0)

-- | A file: 0 with its bytes, 1 there is none, 2 it is outside the folder, 3 it is too large.
importGive :: Word32 -> Ptr Word8 -> Word32 -> IO Word32
importGive kind p n = bounded $ do
  bytes <- taken p n
  k <- readIORef waiting
  step . k $ case kind of
    0 -> LatexFile bytes
    2 -> LatexFileOutside
    3 -> LatexFileTooLarge
    _ -> LatexFileMissing

-- | The length in four bytes, and the bytes.
importResult :: IO (Ptr Word8)
importResult = readIORef result

step :: Ask LatexImport -> IO Word32
step = \case
  Need path k -> writeIORef waiting k >> handOut (TE.encodeUtf8 (T.pack path)) >> pure 1
  Done r -> do
    handOut (maybe "" id (liSource r) <> TE.encodeUtf8 (T.pack ("\n==\n" <> show (liWarnings r) <> "\n==\n" <> show (liDiagnostics r) <> "\n")))
    pure 0

handOut :: ByteString -> IO ()
handOut bytes = do
  readIORef result >>= \old -> if old == nullPtr then pure () else free old
  p <- mallocBytes (4 + BS.length bytes)
  poke (castPtr p) (fromIntegral (BS.length bytes) :: Word32)
  BU.unsafeUseAsCStringLen bytes $ \(src, n) -> copyBytes (p `plusPtr` 4) (castPtr src) n
  writeIORef result p
