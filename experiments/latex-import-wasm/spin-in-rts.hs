{-# LANGUAGE MagicHash #-}
import Control.Concurrent
import Control.Exception
import GHC.Exts
import System.CPUTime
loop :: Int# -> Int
loop n = case n of { -1# -> 0; _ -> loop (andI# (n *# 5# +# 1#) 1048575#) }
{-# NOINLINE loop #-}
main :: IO ()
main = do
  me <- myThreadId
  _ <- forkIO (let w = getCPUTime >>= \t -> if t > 2*10^(12::Int) then throwTo me (userError "limit") else threadDelay 50000 >> w in w)
  r <- try (evaluate (loop 5#)) :: IO (Either SomeException Int)
  print r
