-- | For the seeds given: whether placing the flows alone (no search, no reuse) finishes, and the smallest flows that do not.
module Main (main) where

import Control.Exception (evaluate)
import Control.Monad
import Control.Monad.Trans.State.Strict (evalState)
import Data.Map.Strict qualified as Map
import Data.Maybe
import Gen
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Types
import System.Environment (getArgs)
import System.Timeout (timeout)

main :: IO ()
main = do
  args <- getArgs
  let quick = take 1 args == ["quick"]
      seeds = map read (if quick then drop 1 args else args)
  forM_ (seeds :: [Int]) $ \seed -> do
    let c = evalState caseG (fromIntegral seed * 2654435761 + 12345)
        -- the placing before the ADR: no search
        finishes hard flows = isJust <$> timeout 700000 (evaluate (length (show (paginateHardPrefixes (cBreaking c) hard (\_ _ _ _ -> []) (cHeld c) (cCap c + 2) 1 (cBase c) (cCap c) flows))))
    o <- finishes (cHard c) (cOld c)
    n <- finishes (cHard c) (cNew c)
    putStrLn ("seed " <> show seed <> " cap " <> show (cCap c) <> " columns " <> show (csColumns (cBase c)) <> " hard " <> show (Map.size (cHard c)) <> " old finishes " <> show o <> " new finishes " <> show n)
    when (o && n) $ do
      -- the search without the round before
      let search flows = paginateGridRound Nothing (cCfg c) (cBalance c) (cBreaking c) (cHard c) (cHeld c) (cCap c + 2) 1 (cBase c) (cCap c) flows
      a <- isJust <$> timeout 5000000 (evaluate (length (show (fst (search (cOld c))))))
      b <- isJust <$> timeout 5000000 (evaluate (length (show (fst (search (cNew c))))))
      putStrLn ("  the search without reuse finishes: old " <> show a <> " new " <> show b)
    unless (quick || o && n) $ do
      let start = if o then cNew c else cOld c
          shrink hard fs = do
            let tries = [take i fs <> drop (i + w) fs | w <- takeWhile (> 0) (iterate (`div` 2) (length fs `div` 2)) <> [1], i <- [0, w .. length fs - 1]]
            next <- firstM (fmap not . finishes hard) tries
            maybe (pure fs) (shrink hard) next
      small <- shrink (cHard c) start
      withoutHard <- finishes Map.empty small
      putStrLn ("  without hard it finishes: " <> show withoutHard)
      mapM_ (putStrLn . ("  " <>) . take 400 . show) small
  where
    firstM _ [] = pure Nothing
    firstM p (x : xs) = p x >>= \yes -> if yes then pure (Just x) else firstM p xs
