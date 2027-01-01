-- | The hypotheses of the Lean proof about a page placed (H1 Forward, H2 NoNewIds, H3 no wait at the end of an interval),
-- counted on every page that the search can place: every state reached with every d, a superset of those the search keeps.
module Main (main) where

import Control.Monad
import Control.Monad.Trans.State.Strict (evalState)
import Data.IORef
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Maybe
import Gen
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Optimize
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types
import Golem.Project.Style.Types (KeepParts (..))
import System.Environment (getArgs)
import System.IO
import System.Timeout (timeout)

envOf :: Case -> Env
envOf c = Env (cCap c + 2) (max 1 (min 1 (cCap c - 2))) (cBase c) KeepColumn Nothing (cCap c) (cHeld c) (\_ _ _ _ -> []) (cHard c) (cBreaking c)

-- | The head of 'placePage' (Paginate.hs of dfed55830, in 'solveGridInterval'): the state given to 'stepOnePageGrid' and what it gives.
placeOne :: Env -> Bool -> St -> [ResumeGrid] -> Int -> (Bool, St, [ResumeGrid], [PageOut])
placeOne env more st0 rem0 d =
  let p = sPage st0
      prevHead = take 1 (sDone st0)
      stRun = st0 {sPageShortfall = if d > 0 then Map.singleton p d else Map.empty, sDone = prevHead, sColumnEmpties = [], sColumnBodyLines = [], sUnmet = []}
      (finished, st1, rem1) = case stepOnePageGrid env more p stRun rem0 of
        Left (s', r') -> (False, s', r')
        Right s' -> (True, s', [])
   in (finished, st1, rem1, take (length (sDone st1) - length prevHead) (sDone st1))

flowHasId :: Flow -> Bool
flowHasId f = moveIds 1 f /= f

remHasId :: ResumeGrid -> Bool
remHasId = \case RFlow _ f -> flowHasId f; _ -> True

unmetHasId :: Unmet -> Bool
unmetHasId = \case
  TallHeading {} -> True
  TallHeadingExtent {} -> True
  SplitKept _ -> True
  UnplacedBlock _ -> True
  UnkeptTableRows _ -> True
  ShortCodePart _ -> True
  ShortPart {} -> True
  _ -> False

pageHasId :: PageOut -> Bool
pageHasId po = not (null (poSlots po) && null (poTables po) && null (poRules po) && null (poBoxes po)) || any unmetHasId (poUnmet po)

stateHasId :: St -> Bool
stateHasId s =
  not (null (sSlots s) && null (sTables s) && null (sRules s) && isNothing (sJoin s) && null (sDeferred s) && Map.null (sDeferredOrigins s) && isNothing (sBox s) && null (sBoxes s))

-- | The column closed last is read whole: on the page of the state, or one a control waits from.
headRead :: St -> [PageOut]
headRead s = [po | po <- take 1 (sDone s), poNumber po >= sPage s || any (\(_, p, _, _, _) -> p <= poNumber po) (sNoBreak s)]

-- | What is checked of one page placed: the name, whether it was looked at, whether it holds.
laws :: Env -> Bool -> St -> [ResumeGrid] -> Int -> [(String, Bool, Bool)]
laws env more st0 rem0 d =
  [ ("H1 状態のページ", True, sPage st1 >= p),
    ("H1 閉じた段", not (null closed), all ((>= p) . poNumber) closed),
    ("H1 本文の行数", not (null (sColumnBodyLines st1)), all ((>= p) . fst) (sColumnBodyLines st1)),
    ("H1 空き行", not (null (sColumnEmpties st1)), all ((>= p) . fst) (sColumnEmpties st1)),
    ("H1 最後に埋めたページ", lastFilled /= 0, lastFilled >= p),
    ("H1 待つ禁則", not (null waits), all (`elem` [q | (_, q, _, _, _) <- sNoBreak st0]) waits),
    ("H2 番号を作らない", noIdBefore, not (stateHasId st1 || any unmetHasId (sUnmet st1) || any remHasId rem1 || any pageHasId closed)),
    ("H3 終えた状態の sNoBreak", finished, null (sNoBreak st1)),
    ("H3 始めに禁則が待つページで終えた", finished && not (null (sNoBreak st0)), null (sNoBreak st1)),
    ("終えた状態の最後の段 <= sPage", finished && not (null lastDone), all ((<= sPage st1) . poNumber) lastDone),
    ("すべてのページの最後の段 <= sPage", not (null lastDone), all ((<= sPage st1) . poNumber) lastDone)
  ]
  where
    p = sPage st0
    (finished, st1, rem1, closed) = placeOne env more st0 rem0 d
    lastFilled = lastFilledPage closed
    lastDone = take 1 (sDone st1)
    waits = [q | (_, q, _, _, _) <- sNoBreak st1, q < p]
    noIdBefore = not (stateHasId st0 || any remHasId rem0 || any pageHasId (headRead st0))

-- | Every state the pages of an interval start with, with every d. A block that never fits under a d goes on for ever with
-- it, which the search leaves out by its rank ('mayRankBefore'): after 25 pages only d = 0 goes on.
reached :: Env -> Int -> Bool -> St -> [Flow] -> [(St, [ResumeGrid])]
reached env shortfall more st flows = go (0 :: Int) [(st, zipWith RFlow [length flows - 1, length flows - 2 ..] flows)]
  where
    go _ [] = []
    go n layer = layer <> go (n + 1) (take 64 (distinct [(s {sDone = closed <> take 1 (sDone st0), sPageShortfall = Map.empty, sColumnEmpties = [], sColumnBodyLines = []}, r) | (st0, rem0) <- layer, d <- [0 .. if n < 25 then shortfall else 0], let (finished, s, r, closed) = placeOne env more st0 rem0 d, not finished]))
    distinct = foldl' (\seen x@(s, r) -> if isJust (find (\(s', r') -> r' == r && samePlacing s' s) seen) then seen else seen <> [x]) []

intervalBroken :: Env -> Int -> String -> Bool -> St -> [Flow] -> Bool
intervalBroken env shortfall name more st flows =
  or [n == name && looked && not ok | (s, r) <- reached env shortfall more st flows, d <- [0 .. shortfall], (n, looked, ok) <- laws env more s r d]

main :: IO ()
main = do
  hSetBuffering stdout LineBuffering
  [from, to] <- map read <$> getArgs
  counts <- newIORef (Map.empty :: Map.Map String Int)
  forM_ [from .. to :: Int] $ \seed -> do
    mine <- newIORef Map.empty
    let bump k = modifyIORef' mine (Map.insertWith (+) k (1 :: Int))
        -- strict, the counts are many
        c = evalState caseG (fromIntegral seed * 2654435761 + 12345)
        env = envOf c
        cfg = cCfg c
        shortfall = pocShortfall cfg
    done <- timeout 4000000 $ do
      forM_ (cOld c : [cNew c]) $ \book -> do
        let ivs = splitIntervals (cBase c) book
            starts = scanl (\st (flows, more) -> let (s, _, _) = dpState (solveGridInterval env cfg more st flows) in s) (initialState env) ivs
        forM_ (zip ivs starts) $ \((flows, more), st) -> do
          let bare = filter (not . flowHasId) flows
              -- the interval as it is, and the same without the flows that hold an id (for H2)
              inputs = (False, flows) : [(True, bare) | bare /= flows, not (null bare)]
          forM_ inputs $ \(stripped, fs) -> do
            bump (if stripped then "区間（番号のある流れを除いたもの）" else "区間")
            forM_ (reached env shortfall more st fs) $ \(s, r) -> do
              forM_ [0 .. shortfall] $ \d -> do
                bump "置いたページ"
                forM_ (laws env more s r d) $ \(name, looked, ok) -> when looked $ do
                  bump (name <> "|見た")
                  unless ok $ do
                    n <- Map.findWithDefault 0 (name <> "|破れ") <$> readIORef counts
                    m <- Map.findWithDefault 0 (name <> "|破れ") <$> readIORef mine
                    bump (name <> "|破れ")
                    when (n + m < 1) $ do
                      let shrink xs = maybe xs shrink (find (intervalBroken env shortfall name more st) [take i xs <> drop (i + 1) xs | i <- [0 .. length xs - 1]])
                      putStrLn ("BROKEN " <> name <> " seed=" <> show seed <> " start page " <> show (sPage st) <> " cap " <> show (cCap c) <> " more " <> show more)
                      mapM_ (putStrLn . ("  " <>) . take 600 . show) (shrink fs)
                      hFlush stdout
    case done of
      Just () -> bump "本" >> readIORef mine >>= \m -> modifyIORef' counts (Map.unionWith (+) m)
      Nothing -> putStrLn ("timeout seed=" <> show seed) >> modifyIORef' counts (Map.insertWith (+) "timeout" 1)
  readIORef counts >>= mapM_ (\(k, n) -> putStrLn ("#\t" <> k <> "\t" <> show n)) . Map.toList
