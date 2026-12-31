{- | The order of S0 of the sheets of a book while a request for one of them
waits (root ADR 0872). The evaluation of the whole book and the requests
share the result of each sheet, which is evaluated once, by whichever comes
to it first. The evaluation of the whole book starts no sheet while a
request evaluates its own, and does not stop the one it has started.
-}
module Golem.Lsp.Schedule
  ( Asked,
    newAsked,
    whileAsked,
    noneAsked,
    Sheets (..),
    Shared,
    newShared,
    sheetsWith,
    evaluateWhole,
    evaluateAsked,
  )
where

import Control.Concurrent.STM
import Control.Exception (bracket_, evaluate, mask, onException)
import Data.Foldable (foldlM)
import Data.List (find)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set (Set)
import Data.Set qualified as Set

-- | How many requests evaluate their sheets now.
newtype Asked = Asked (TVar Int)

newAsked :: IO Asked
newAsked = Asked <$> newTVarIO 0

-- | Runs what a request does until the sheets it needs are evaluated.
whileAsked :: Asked -> IO a -> IO a
whileAsked (Asked count) = bracket_ (counted (+ 1)) (counted (subtract 1))
  where
    counted = atomically . modifyTVar' count

-- | Goes on when no request evaluates its sheets.
noneAsked :: Asked -> STM ()
noneAsked (Asked count) = readTVar count >>= check . (== 0)

-- | The sheets of a book and their S0.
data Sheets k v = Sheets
  { -- | each after those it imports
    shOrder :: ![k],
    shImports :: k -> [k],
    {- | S0 of a sheet with the results of the sheets it imports among those
    given, forced as far as the result is to be; Nothing for one that is
    not evaluated
    -} shEvaluate :: Map k v -> k -> Maybe (IO v)
  }

-- | The sheets that one evaluation of the whole book has started, with the results of those that ended.
newtype Shared k v = Shared (TVar (Map k (Maybe v)))

newShared :: IO (Shared k v)
newShared = Shared <$> newTVarIO Map.empty

-- | The sheets given and all that they import, in the order of the book.
sheetsWith :: (Ord k) => Sheets k v -> Set k -> [k]
sheetsWith sheets wanted = filter (`Set.member` closure) (shOrder sheets)
  where
    closure = go Set.empty (Set.toList wanted)
    go seen = \case
      [] -> seen
      k : ks
        | Set.member k seen -> go seen ks
        | otherwise -> go (Set.insert k seen) (shImports sheets k <> ks)

-- | The result of a sheet: that of the one who evaluates it already, or evaluated here once the first action lets it start.
sharedResult :: (Ord k) => Shared k v -> STM () -> k -> IO v -> IO v
sharedResult (Shared cells) mayStart k act = mask $ \restore -> do
  claimed <- atomically $ do
    now <- Map.lookup k <$> readTVar cells
    case now of
      Just (Just v) -> pure (Just v)
      Just Nothing -> retry
      Nothing -> mayStart >> Nothing <$ modifyTVar' cells (Map.insert k Nothing)
  case claimed of
    Just v -> pure v
    Nothing -> do
      v <- restore (act >>= evaluate) `onException` atomically (modifyTVar' cells (Map.delete k))
      v <$ atomically (modifyTVar' cells (Map.insert k (Just v)))

{- | S0 of every sheet: those open in the editor and what they import first,
as the action tells them before each, then the rest in the order of the book.
Each starts when the transaction given goes on.
-}
evaluateWhole :: (Ord k) => STM () -> Shared k v -> Sheets k v -> IO (Set k) -> IO (Map k v)
evaluateWhole mayStart shared sheets opened = go Map.empty (shOrder sheets)
  where
    go done [] = pure done
    go done left@(first : _) = do
      wanted <- opened
      let early = Set.fromList (sheetsWith sheets (Set.intersection wanted (Set.fromList left)))
          next = fromMaybe first (find (`Set.member` early) left)
      done' <- step mayStart shared sheets done next
      go done' (filter (/= next) left)

{- | S0 of the sheets that a request needs, given in the order of the book
with all that they import. A sheet that the function evaluates is of the
request alone, for a text that the evaluation of the whole book does not have.
-}
evaluateAsked :: (Ord k) => Shared k v -> Sheets k v -> (Map k v -> k -> Maybe (IO v)) -> [k] -> IO (Map k v)
evaluateAsked shared sheets own = foldlM next Map.empty
  where
    next done k = case own done k of
      Just act -> (\v -> Map.insert k v done) <$> act
      Nothing -> step (pure ()) shared sheets done k

step :: (Ord k) => STM () -> Shared k v -> Sheets k v -> Map k v -> k -> IO (Map k v)
step mayStart shared sheets done k = case shEvaluate sheets done k of
  Nothing -> pure done
  Just act -> (\v -> Map.insert k v done) <$> sharedResult shared mayStart k act
