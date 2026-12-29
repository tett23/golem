{-# OPTIONS_GHC -w #-}

-- | Counters of the intermediate values, for a measurement on this branch only: written to $GOLEM_IR_COUNTS.
module Golem.Typeset.IrCounts (irEnabled, irLog, irNote, irTally, irAssumed, irNoViews, irSkip) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Data.Char (isAlphaNum, isUpper)
import Data.List (foldl')
import Data.Map.Strict qualified as Map
import System.Environment (lookupEnv)
import System.IO.Unsafe (unsafePerformIO)

{-# NOINLINE target #-}
target :: Maybe FilePath
target = unsafePerformIO (lookupEnv "GOLEM_IR_COUNTS")

{-# NOINLINE lock #-}
lock :: MVar ()
lock = unsafePerformIO (newMVar ())

irEnabled :: Bool
irEnabled = maybe False (const True) target

irLog :: String -> [(String, Int)] -> IO ()
irLog group kvs = case target of
  Nothing -> pure ()
  Just path ->
    let s = concat [group <> "\t" <> k <> "\t" <> show v <> "\n" | (k, v) <- kvs]
     in length s `seq` withMVar lock (const (appendFile path s))

-- | Logs when the value is evaluated.
irNote :: String -> [(String, Int)] -> a -> a
irNote group kvs a
  | irEnabled = unsafePerformIO (irLog group kvs) `seq` a
  | otherwise = a
{-# NOINLINE irNote #-}

-- | The constructors in what 'show' gives, outside strings.
irTally :: (Show a) => a -> [(String, Int)]
irTally = Map.toList . go Map.empty . show
  where
    go !m = \case
      [] -> m
      '"' : cs -> go m (str cs)
      c : cs
        | isUpper c -> let (w, r) = span isAlphaNum cs in go (Map.insertWith (+) (c : w) 1 m) r
        | isAlphaNum c -> go m (dropWhile isAlphaNum cs)
        | otherwise -> go m cs
    str = \case
      [] -> []
      '\\' : _ : cs -> str cs
      '"' : cs -> cs
      _ : cs -> str cs

-- | The file the settled page labels are kept in between builds: $GOLEM_IR_ASSUMED.
{-# NOINLINE irAssumed #-}
irAssumed :: Maybe FilePath
irAssumed = unsafePerformIO (lookupEnv "GOLEM_IR_ASSUMED")

irNoViews, irSkip :: Bool
irNoViews = unsafePerformIO (maybe False (const True) <$> lookupEnv "GOLEM_IR_NOVIEWS")
irSkip = unsafePerformIO (maybe False (const True) <$> lookupEnv "GOLEM_IR_SKIP")
{-# NOINLINE irNoViews #-}
{-# NOINLINE irSkip #-}
