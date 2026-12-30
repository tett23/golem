{- | An action on every element with one worker for each processor. A thread
for every element would start them all, and the stacks and the half made
values of thousands of paragraphs would be alive, and copied, at once.
-}
module Golem.Typeset.Workers (mapWorkers) where

import Control.Concurrent (getNumCapabilities)
import Control.Concurrent.Async (replicateConcurrently_)
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)

-- | The results in the order of the elements. The first exception stops the workers and is thrown.
mapWorkers :: (a -> IO b) -> [a] -> IO [b]
mapWorkers act xs = do
  slots <- mapM (\x -> (,) x <$> newIORef (error "mapWorkers: an element without a result")) xs
  queue <- newIORef slots
  let worker =
        atomicModifyIORef' queue next >>= \case
          Nothing -> pure ()
          Just (x, slot) -> (act x >>= writeIORef slot) *> worker
      next = \case
        [] -> ([], Nothing)
        s : rest -> (rest, Just s)
  workers <- getNumCapabilities
  replicateConcurrently_ workers worker
  mapM (readIORef . snd) slots
