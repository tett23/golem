-- | The time the threads of the process were ready to run, for the detailed timings of golem build (root ADR 0831).
module Golem.Cli.RunnableTime (runnableTimeNs) where

import Data.Word (Word64)
import Foreign.C.Types (CInt (..))
import Foreign.Marshal.Alloc (alloca)
import Foreign.Ptr (Ptr)
import Foreign.Storable (peek)

{- | The nanoseconds the threads spent on a CPU or waiting for one so far,
added up; Nothing where the system does not tell it.
-}
runnableTimeNs :: IO (Maybe Word64)
runnableTimeNs = alloca $ \total -> do
  status <- readRunnable total
  if status == 0 then Just <$> peek total else pure Nothing

foreign import ccall safe "golem_runnable_ns" readRunnable :: Ptr Word64 -> IO CInt
