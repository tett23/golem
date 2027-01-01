{-# LANGUAGE MagicHash #-}

{- | Proof of concept (branch poc/resident-incremental): what one resident
process keeps in memory between the builds of a book.

Each package keeps its own values in references of the whole process, made
with 'newMemory', and uses them only when its part is on. A process that
does not call 'startResident' keeps nothing and builds as before.
-}
module Golem.Resident
  ( Part (..),
    startResident,
    keeps,
    newMemory,
    samePointer,
    same,
    count,
    noteChanged,
    buildNumber,
    takeCounts,
  )
where

import Data.Bits (testBit)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import GHC.Exts (isTrue#, reallyUnsafePtrEquality#)
import System.IO.Unsafe (unsafePerformIO)

-- | The parts that can be turned on apart, to measure each alone.
data Part
  = -- | the sources parsed and the sheets evaluated (S0)
    PartSheets
  | -- | the units composed, the intervals of the page breaks and the page numbers
    PartLayout
  | -- | the pages drawn
    PartPages
  | -- | the content streams of the pages
    PartStreams
  | -- | the runs of the source map
    PartMap
  | -- | the places in the manuscripts that stay when the text before them grows
    PartPlaces
  deriving (Eq, Show, Enum, Bounded)

parts :: IORef Int
parts = unsafePerformIO (newIORef 0)
{-# NOINLINE parts #-}

-- | Turns on the parts of the bits given.
startResident :: Int -> IO ()
startResident = writeIORef parts

keeps :: Part -> IO Bool
keeps part = (`testBit` fromEnum part) <$> readIORef parts

-- | A reference for the whole process; for a top level value with NOINLINE.
newMemory :: a -> IORef a
newMemory = unsafePerformIO . newIORef
{-# NOINLINE newMemory #-}

-- | Whether two values are one in memory: False tells nothing.
samePointer :: a -> a -> Bool
samePointer a b = a `seq` b `seq` isTrue# (reallyUnsafePtrEquality# a b)

-- | Equality that does not walk a value shared by both.
same :: (Eq a) => a -> a -> Bool
same a b = samePointer a b || a == b

counts :: IORef [(String, [Int])]
counts = unsafePerformIO (newIORef [])
{-# NOINLINE counts #-}

-- | Notes a number of the build that runs, for its report.
count :: String -> Int -> IO ()
count name n = n `seq` atomicModifyIORef' counts (\cs -> ((name, [n]) : cs, ()))

-- | Notes a list of numbers of the build that runs, for its report.
noteChanged :: String -> [Int] -> IO ()
noteChanged name ns = sum ns `seq` atomicModifyIORef' counts (\cs -> ((name, ns) : cs, ()))

takeCounts :: IO [(String, [Int])]
takeCounts = do
  atomicModifyIORef' builds (\n -> (n + 1, ()))
  reverse <$> atomicModifyIORef' counts (\cs -> ([], cs))

builds :: IORef Int
builds = unsafePerformIO (newIORef 0)
{-# NOINLINE builds #-}

-- | The number of the build that runs.
buildNumber :: IO Int
buildNumber = readIORef builds
