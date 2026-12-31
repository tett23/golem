{- | The host of the wasm module of golem import latex (root ADR 0883): one
instance for one import, which can do nothing but calculate and ask for
files, within limits of its fuel and its memory. What the bytes of the
request, of the files and of the result say is of the caller and the module.
-}
module Golem.Plugin.Import
  ( Limits (..),
    importLimits,
    wasmLimits,
    Stopped (..),
    compileImport,
    runImport,
  )
where

import Control.Exception (bracket)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Data.Word (Word32, Word64, Word8)
import Foreign.C.String (CString)
import Foreign.C.Types (CInt (..), CSize (..))
import Foreign.Marshal.Alloc (alloca)
import Foreign.Ptr (Ptr, castPtr, nullPtr)
import Foreign.Storable (peek, poke)

data CImport

foreign import capi safe "golem_import.h golem_import_compile" c_compile :: Ptr Word8 -> CSize -> Ptr CSize -> Ptr CString -> IO (Ptr Word8)

foreign import capi safe "golem_import.h golem_import_open" c_open :: Ptr Word8 -> CSize -> Word64 -> Int64 -> Ptr CString -> IO (Ptr CImport)

foreign import capi safe "golem_import.h golem_import_free" c_free :: Ptr CImport -> IO ()

foreign import capi safe "golem_import.h golem_import_start" c_start :: Ptr CImport -> CInt -> Ptr Word8 -> CSize -> Ptr CString -> IO CInt

foreign import capi safe "golem_import.h golem_import_give" c_give :: Ptr CImport -> Word32 -> Ptr Word8 -> CSize -> Ptr CString -> IO CInt

foreign import capi safe "golem_import.h golem_import_result" c_result :: Ptr CImport -> Ptr (Ptr Word8) -> Ptr CSize -> Ptr CString -> IO CInt

foreign import capi unsafe "golem_import.h golem_import_used" c_used :: Ptr CImport -> IO Word64

foreign import capi unsafe "golem_import.h golem_import_free_bytes" c_freeBytes :: Ptr a -> IO ()

data Limits = Limits
  { limitFuel :: !Word64,
    -- | the bytes of the memory of the module, none for the 4 GiB of wasm32
    limitMemory :: !(Maybe Int64),
    -- | whether the module keeps its heap below 1 GiB, so that it stops by itself before 'limitMemory' does
    limitHeap :: !Bool
  }
  deriving stock (Eq, Show)

-- | The limits of golem import latex: 27 times the fuel of a paper of 300,000 characters, and 12 times its memory.
importLimits :: Limits
importLimits = Limits 300_000_000_000 (Just (1024 * 1024 * 1024)) True

-- | Those of @--no-resource-limits@: what wasm32 has.
wasmLimits :: Limits
wasmLimits = Limits maxBound Nothing False

-- | Why an instance gave no result.
data Stopped
  = OutOfFuel
  | -- | the heap reached the limit that the module keeps
    OutOfMemory
  | -- | anything else: a trap, or an answer that no module of golem gives
    Broken !Text
  deriving stock (Eq, Show)

{- | The machine code of a module, for the processors of this architecture
and system; or why there is none. golem has that of its own module in the
executable, made when golem is built, and this is for the modules of tests.
-}
compileImport :: ByteString -> IO (Either Text ByteString)
compileImport wasm =
  BU.unsafeUseAsCStringLen wasm $ \(p, n) -> alloca $ \size -> do
    (code, why) <- withMessage (c_compile (castPtr p) (fromIntegral n) size)
    if code == nullPtr
      then pure (Left why)
      else Right <$> taken code (peek size)

{- | Converts a request with machine code of 'compileImport'; any other bytes
could run as any code. The last argument answers a path that the module asks
for with a kind and bytes, or stops the import. The number is the fuel used.
-}
runImport :: ByteString -> Limits -> ByteString -> (ByteString -> IO (Either Text (Word32, ByteString))) -> IO (Either Stopped ByteString, Word64)
runImport code limits request file =
  BU.unsafeUseAsCStringLen code $ \(p, n) ->
    bracket (withMessage (c_open (castPtr p) (fromIntegral n) (limitFuel limits) (fromMaybe (-1) (limitMemory limits)))) (\(h, _) -> if h == nullPtr then pure () else c_free h) $ \(h, why) ->
      if h == nullPtr
        then pure (Left (Broken why), 0)
        else do
          answer <- stepped h =<< given request (\bytes len -> withMessage (c_start h (if limitHeap limits then 1 else 0) bytes len))
          (,) answer <$> c_used h
  where
    stepped h (status, why) = case status of
      0 -> result h
      1 ->
        result h >>= \case
          Left stopped -> pure (Left stopped)
          Right path ->
            file path >>= \case
              Left refused -> pure (Left (Broken refused))
              Right (kind, bytes) -> stepped h =<< given bytes (\p len -> withMessage (c_give h kind p len))
      _ -> pure (Left (stop status why))

    result h = alloca $ \out -> alloca $ \size -> do
      (status, why) <- withMessage (c_result h out size)
      if status == 0 then peek out >>= \p -> Right <$> taken p (peek size) else pure (Left (stop status why))

    stop status why = case status of
      2 -> OutOfMemory
      3 -> OutOfFuel
      _ -> Broken why

    given bytes f = BU.unsafeUseAsCStringLen bytes $ \(p, n) -> f (castPtr p) (fromIntegral n)

-- | The bytes of a buffer of malloc, which is given back.
taken :: Ptr Word8 -> IO CSize -> IO ByteString
taken p size = do
  n <- size
  BS.packCStringLen (castPtr p, fromIntegral n) <* c_freeBytes p

-- | A call with a place for a message, which is empty when there is none.
withMessage :: (Ptr CString -> IO a) -> IO (a, Text)
withMessage call = alloca $ \place -> do
  poke place nullPtr
  r <- call place
  text <- peek place
  if text == nullPtr
    then pure (r, "")
    else do
      message <- TE.decodeUtf8Lenient <$> BS.packCString text
      (r, message) <$ c_freeBytes text
