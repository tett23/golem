{- | The conversion of golem import latex as a wasm reactor (root ADR 0883).
The module asks for nothing of its own: a file beside the manuscript is asked
for by the answer of a step, and golem hands it over with the next one, so
the conversion goes on where it was. cbits/entry.c exports the steps.
-}
module Main (main) where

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
import Foreign.StablePtr (StablePtr, newStablePtr)
import Foreign.Storable (poke)
import Golem.Markdown.Convert (LatexFile, LatexImport, importLatex)
import Golem.Markdown.LaTeX.Exchange (Request (..), decodeFile, decodeRequest, encodeAnswer)
import Golem.Syntax.Span (FileId (..))
import System.IO.Unsafe (unsafePerformIO)

-- | A conversion that is done, or that waits for a file.
data Ask a = Done a | Need FilePath (LatexFile -> Ask a)

instance Functor Ask where
  fmap f = \case
    Done a -> Done (f a)
    Need path k -> Need path (fmap f . k)

instance Applicative Ask where
  pure = Done
  f <*> a = f >>= (<$> a)

instance Monad Ask where
  Done a >>= f = f a
  Need path k >>= f = Need path (\file -> k file >>= f)

{-# NOINLINE waiting #-}
waiting :: IORef (LatexFile -> Ask LatexImport)
waiting = unsafePerformIO (newIORef (const (error "no file was asked for")))

-- | The last answer: its length in four bytes, and its bytes.
{-# NOINLINE result #-}
result :: IORef (Ptr Word8)
result = unsafePerformIO (newIORef nullPtr)

foreign export ccall "import_result" importResult :: IO (Ptr Word8)

importResult :: IO (Ptr Word8)
importResult = readIORef result

foreign export ccall "import_step_start" startStep :: IO (StablePtr (Ptr Word8 -> Word32 -> IO Word32))

startStep :: IO (StablePtr (Ptr Word8 -> Word32 -> IO Word32))
startStep = newStablePtr start

foreign export ccall "import_step_give" giveStep :: IO (StablePtr (Word32 -> Ptr Word8 -> Word32 -> IO Word32))

giveStep :: IO (StablePtr (Word32 -> Ptr Word8 -> Word32 -> IO Word32))
giveStep = newStablePtr give

-- | Not called: the module is a reactor (-no-hs-main).
main :: IO ()
main = pure ()

-- | The first step, with a request: 0 when the result is the import, 1 when it is the path of a file to hand over.
start :: Ptr Word8 -> Word32 -> IO Word32
start p n =
  taken p n >>= \bytes -> case decodeRequest bytes of
    Just r -> step (importLatex (`Need` Done) (reFigureAlts r) (reName r) (FileId 0) (reBytes r))
    Nothing -> error "no request"

-- | The next step, with the file.
give :: Word32 -> Ptr Word8 -> Word32 -> IO Word32
give kind p n = do
  bytes <- taken p n
  k <- readIORef waiting
  maybe (error "no such kind") (step . k) (decodeFile kind bytes)

-- | The bytes of a buffer of import_alloc, which is given back.
taken :: Ptr Word8 -> Word32 -> IO ByteString
taken p n = BS.packCStringLen (castPtr p, fromIntegral n) <* free p

step :: Ask LatexImport -> IO Word32
step = \case
  Need path k -> writeIORef waiting k >> handOut (TE.encodeUtf8 (T.pack path)) >> pure 1
  Done r -> handOut (encodeAnswer r) >> pure 0

handOut :: ByteString -> IO ()
handOut bytes = do
  readIORef result >>= \old -> if old == nullPtr then pure () else free old
  p <- mallocBytes (4 + BS.length bytes)
  poke (castPtr p) (fromIntegral (BS.length bytes) :: Word32)
  BU.unsafeUseAsCStringLen bytes $ \(from, n) -> copyBytes (p `plusPtr` 4) (castPtr from) n
  writeIORef result p
