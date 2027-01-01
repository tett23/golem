-- Differential test of the prototype dfed55830 (root ADR 0893 draft), widened: every constructor, the edges of the
-- intervals, hard prefixes, and mutants of 'solvedBefore'.
module Main (main) where

import Control.Exception (evaluate)
import Control.Monad
import Control.Monad.Trans.State.Strict (evalState)
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Maybe
import Data.Set qualified as Set
import Gen
import Golem.Layout.Paginate
import Golem.Layout.Paginate.BookParts (flowSlotIds)
import Golem.Layout.Paginate.Optimize
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleGrid (..))
import Golem.Project.Style.Types (KeepParts (..))
import Mutants
import System.Environment (getArgs)
import System.IO
import System.Timeout (timeout)

envOf :: Case -> Env
envOf c = Env (cCap c + 2) (max 1 (min 1 (cCap c - 2))) (cBase c) KeepColumn Nothing (cCap c) (cHeld c) (\_ _ _ _ -> []) (cHard c) (cBreaking c)

solveFresh :: Env -> PageOptConfig -> St -> ([Flow], Bool) -> GridSolved
solveFresh env cfg st (flows, more) =
  let w = solveGridInterval env cfg more st flows
      (st', _, _) = dpState w
   in GridSolved st' (dpShortfallsRev w)

-- | The intervals solved in turn, each from the state the one before gave.
chain :: Env -> PageOptConfig -> [([Flow], Bool)] -> [GridInterval]
chain env cfg = go (initialState env)
  where
    go _ [] = []
    go st (iv : rest) = let r@(GridSolved st' _) = solveFresh env cfg st iv in GridInterval iv st r Map.empty : go st' rest

same :: GridSolved -> GridSolved -> Bool
same (GridSolved a ds) (GridSolved b es) = ds == es && movedBy a b == Just 0

dsOf :: GridSolved -> [(Int, Int)]
dsOf (GridSolved _ ds) = ds

main :: IO ()
main = do
  args <- getArgs
  let (from, to) = case args of
        a : b : _ -> (read a, read b)
        _ -> (1, 2000 :: Int)
  counts <- newIORef (Map.empty :: Map.Map String Int)
  forM_ [from .. to] $ \seed -> do
    mine <- newIORef (Map.empty :: Map.Map String Int)
    done <- timeout 15000000 (runCase counts mine seed)
    case done of
      Just () -> readIORef mine >>= \m -> modifyIORef' counts (Map.unionWith (+) m)
      Nothing -> modifyIORef' counts (Map.insertWith (+) "timeout" 1) >> putStrLn ("timeout seed=" <> show seed)
    when (seed `mod` 250 == 0) (hPutStrLn stderr ("seed " <> show seed))
  readIORef counts >>= mapM_ (\(k, n) -> putStrLn ("#\t" <> k <> "\t" <> show n)) . Map.toList

runCase :: IORef (Map.Map String Int) -> IORef (Map.Map String Int) -> Int -> IO ()
runCase counts mine seed = do
  let add k n = modifyIORef' mine (Map.insertWith (+) k n)
      bump k = add k 1
      report k msg = do
        n <- (\a b -> Map.findWithDefault 0 k a + Map.findWithDefault 0 k b) <$> readIORef counts <*> readIORef mine
        bump k
        when (n < 3) (putStrLn (k <> " seed=" <> show seed <> " " <> msg) >> hFlush stdout)
      c = evalState caseG (fromIntegral seed * 2654435761 + 12345)
      env = envOf c
      cfg = cCfg c
      oldIvs = splitIntervals (cBase c) (cOld c)
      newIvs = splitIntervals (cBase c) (cNew c)
      olds = chain env cfg oldIvs
      news = chain env cfg newIvs
      hard = not (Map.null (cHard c))
  bump "cases"
  bump ("change " <> cChange c)
  when hard (bump (if cHardBefore c then "cases hard (変更の前だけ)" else "cases hard (どこでも)"))
  add "intervals old" (length olds)
  forM_ (flowCons <> bodyCons) $ \n -> add ("con " <> n) 0
  forM_ (concatMap consIn (cOld c)) $ \n -> bump ("con " <> n)
  forM_ (concatMap linesIn (cOld c)) $ \l -> do
    bump "line"
    unless (null (lbLabels l)) (bump "line label")
    unless (null (lbMarks l)) (bump "line mark")
    unless (null (lbNotes l)) (bump "line note")
  -- K2: the ids moved against the ids numbered from another start
  forM_ [1, -3, 1000] $ \k -> do
    let base = number False 10 (cOld c)
        wanted = number False (10 + k) (cOld c)
    forM_ (zip base wanted) $ \(f, w) ->
      if moveIds k f == w && moveIds (-k) w == f then bump "K2 same" else report "K2 MISMATCH" (show (take 1 (consIn f)))
    when (k == 1) $ forM_ leaks $ \l -> when (any (\(f, w) -> moveIdsBut l k f /= w) (zip base wanted)) (bump ("K2 found|moveIds " <> l))
  -- what the fields of a state hold together, in every state between two intervals and after the last one
  forM_ (olds <> news) $ \(GridInterval (_, more) _ (GridSolved s _) _) -> do
    let held n = maybe False (\free' -> not (free' s)) (lookup n heldFields)
        side = if more then "間" else "最後"
        check name bad = add ("inv " <> side <> " " <> name) (if bad then 1 else 0)
    bump ("inv states " <> side)
    check "sDeferred があり sDeferredOrigins が空" (held "sDeferred" && not (held "sDeferredOrigins"))
    check "sDeferredOrigins があり sDeferred も sSlots も空" (held "sDeferredOrigins" && not (held "sDeferred") && not (held "sSlots"))
    check "sTables があり sSlots が空" (held "sTables" && not (held "sSlots"))
    check "sRules があり sSlots が空" (held "sRules" && not (held "sSlots"))
    check "sBoxes があり sSlots が空" (held "sBoxes" && not (held "sSlots"))
    forM_ ["sTables", "sRules", "sBoxes", "sJoin", "sBox", "sNoBreak"] $ \n -> check (n <> " がある") (held n)
  -- T1 and the mutants
  found <- newIORef Set.empty
  forM_ (zip3 [0 :: Int ..] olds news) $ \(i, old@(GridInterval (oldFlows, oldMore) oldSt (GridSolved oldOut _) _), GridInterval iv st fresh _) -> do
    let idOf = fromMaybe 0 . listToMaybe . concatMap flowSlotIds
        k = idOf (fst iv) - idOf oldFlows
        pages = sPage st - sPage oldSt
        got = solvedBefore env st iv old
        kind = (if k == 0 then "k=0" else "k/=0") <> (if pages == 0 then " m=0" else if even pages then " m even" else " m odd")
        sameFlowsNow = length oldFlows == length (fst iv) && and (zipWith (\a b -> moveIds k a == b) oldFlows (fst iv))
        candidate = sameFlowsNow && oldMore == snd iv
    -- what the intervals after the first start with
    when (i > 0) $ do
      let tag name yes = when yes $ do
            bump ("edge " <> name <> "|all")
            when candidate (bump ("edge " <> name <> "|candidate " <> (if k == 0 then "k=0" else "k/=0") <> (if isJust got then " taken" else " solved again")))
          lastOf fs = listToMaybe (drop 1 (reverse fs))
      tag "0 すべての境" True
      tag "ページのずれ 0" (pages == 0)
      tag "ページのずれ 偶数" (pages /= 0 && even pages)
      tag "ページのずれ 奇数" (odd pages)
      tag "1ページ目から始まり、ずれる" (pages /= 0 && (sPage st == 1 || sPage oldSt == 1))
      tag "1ページ目から始まる" (sPage st == 1 || sPage oldSt == 1)
      tag "送った図版が待つ (sDeferred)" (not (null (sDeferred st)))
      tag "送った図版が始めのページの頭にある" (not (null [() | (_, SFigure _) <- sSlots st]))
      tag "続きの脚注 (sNotes/sPendingNotes)" (not (null (sNotes st) && null (sPendingNotes st)))
      tag "段の途中から始まる" (sColumn st > 0 || top st > 0 || any ((== sPage st) . poNumber) (take 1 (sDone st)))
      tag "図版だけのページの直後" (case sDone st of po : _ -> not (null [() | (_, SPageFigure _) <- poSlots po]) && poNumber po == sPage st - 1; _ -> False)
    when (i > 0 || length olds > 1) $ when (oldMore && not (null oldFlows)) $ do
      let before = listToMaybe (drop 1 (reverse oldFlows))
          tag name yes = when yes (bump ("edge " <> name <> "|all") >> when candidate (bump ("edge " <> name <> "|candidate " <> (if k == 0 then "k=0" else "k/=0") <> (if isJust got then " taken" else " solved again"))))
      tag "囲みが区間の最後" (case before of Just FBoxed {} -> True; _ -> False)
      tag "待つ禁則が区間の最後" (case before of Just (FKeepNext _ _) -> True; Just (FNoBreak _) -> True; Just (FNoBreakLines _ _) -> True; _ -> False)
    -- the fields of 'holdsNoId'
    when candidate $ forM_ [("始め", oldSt), ("終わり", oldOut)] $ \(side, s) -> do
      let held = [n | (n, free') <- heldFields, not (free' s)]
          final = if snd iv then "" else "(最後の区間)"
      forM_ held $ \n -> bump ("held " <> side <> final <> " " <> n)
      case held of [n] -> bump ("held alone " <> side <> final <> " " <> n); _ -> pure ()
    -- why it was not taken
    when candidate $ do
      bump ("T1 candidate " <> kind)
      when hard (bump ("hard candidate " <> (if k == 0 then "k=0" else "k/=0") <> (if isJust got then " taken" else " solved again")))
      when (hard && k /= 0 && isNothing got && isJust (solvedBefore env {envHardPrefixes = Map.empty} st iv old)) (bump "hard only condition 4 refused")
    case got of
      Nothing -> bump "T1 not taken"
      Just g -> do
        bump ("T1 taken " <> kind)
        if same g fresh then bump "T1 same" else report "T1 MISMATCH" ("interval=" <> show i <> " k=" <> show k <> " pages=" <> show pages <> " got=" <> show (dsOf g) <> " fresh=" <> show (dsOf fresh))
    forM_ mutants $ \mu -> case (muTake mu env st iv old, got) of
      (Nothing, Just _) -> bump ("mu lost|" <> muName mu)
      (Just g, before) -> do
        when (isNothing before) $ do
          bump ("mu extra|" <> muName mu)
          modifyIORef' found (Set.insert (muName mu))
        unless (same g fresh) $ do
          bump ("mu T1|" <> muName mu)
          when (hard && cHardBefore c) (bump ("mu T1 hard 変更の前だけ|" <> muName mu))
          if dsOf g /= dsOf fresh then bump ("mu T1 d|" <> muName mu) else bump ("mu T1 state only|" <> muName mu)
      _ -> pure ()
  -- T2: the whole, the rounds going on from each other too
  let run taker previous flows = paginateGridRoundBy taker previous cfg (cBalance c) (cBreaking c) (cHard c) (cHeld c) (cCap c + 2) 1 (cBase c) (cCap c) flows
      (oldPages, memo) = run solvedBefore Nothing (cOld c)
      (withOld, memo2) = run solvedBefore (Just memo) (cNew c)
      (without, _) = run solvedBefore Nothing (cNew c)
      (back, _) = run solvedBefore (Just memo2) (cOld c)
  if withOld == without then bump "T2 same" else report "T2 MISMATCH" ""
  if back == oldPages then bump "T2 back same" else report "T2 back MISMATCH" ""
  extra <- readIORef found
  forM_ mutants $ \mu -> when (Set.member (muName mu) extra) $ do
    n <- Map.findWithDefault 0 ("mu T2 ran|" <> muName mu) <$> readIORef counts
    when (n < 400) $ do
      bump ("mu T2 ran|" <> muName mu)
      unless (fst (run (muTake mu) (Just memo) (cNew c)) == without) $ do
        report ("mu T2|" <> muName mu) ""
  -- T3, T4 on one case of four
  when (seed `mod` 4 == 0) $ forM_ (zip [0 :: Int ..] olds) $ \(i, GridInterval iv@(flows, more) st fresh _) -> do
    unless hard $ forM_ [1, -3, 1000] $ \k -> do
      let ok = dsOf (solveFresh env cfg st (map (moveIds k) flows, more)) == dsOf fresh
          where_ = "interval=" <> show i <> " k=" <> show k
      if holdsNoId st
        then if ok then bump "T3 same" else report "T3 MISMATCH" where_
        else bump (if ok then "T3n same (state holds ids)" else "T3n differs (state holds ids)")
    forM_ [2, -2, 40, 1, 3] $ \m -> when (sPage st + m >= 1) $ do
      let ok = dsOf (solveFresh env cfg (movePages m st) iv) == [(p + m, d) | (p, d) <- dsOf fresh]
          name
            | even m && sPage st > 1 && sPage st + m > 1 = "T4"
            | odd m = "T4n odd"
            | otherwise = "T4n page 1"
      if ok then bump (name <> " same") else if name == "T4" then report "T4 MISMATCH" ("interval=" <> show i <> " m=" <> show m) else bump (name <> " differs")
  -- T5: states no interval starts with, an id put in one field that is also in the flows after the move
  when (seed `mod` 2 == 0 && not hard) $ forM_ (zip [0 :: Int ..] olds) $ \(i, GridInterval iv@(flows, more) st _ _) ->
    when (i > 0 && holdsNoId st) $ forM_ [1, 5] $ \k -> do
      let moved = map (moveIds k) flows
          ids = concatMap flowSlotIds moved
      forM_ (injections (sPage st) (ids <> figureIds moved)) $ \(field, inject) -> do
        let s = inject st
            old = GridInterval iv s (solveFresh env cfg s iv) Map.empty
            fresh = solveFresh env cfg s (moved, more)
        case [m | m <- mutants, muName m == "条件5 始めの " <> field] of
          mu : _ | Just g <- muTake mu env s (moved, more) old -> do
            bump ("T5 taken|" <> field)
            if same g fresh then pure () else bump ((if dsOf g /= dsOf fresh then "T5 d differs|" else "T5 state differs|") <> field)
          _ -> bump ("T5 refused by another field|" <> field)
  -- T6: flows whose ids moved but for one constructor: the leak takes them, 'solvedBefore' does not
  when (seed `mod` 5 == 0 && not hard) $ forM_ (zip [0 :: Int ..] olds) $ \(i, old@(GridInterval (flows, more) st (GridSolved out _) _)) ->
    when (i > 0 && holdsNoId st && holdsNoId out) $ forM_ [m | m <- mutants, isJust (muLeak m)] $ \mu -> do
      let leak = fromMaybe "" (muLeak mu)
          flows' = map (moveIdsBut leak 1) flows
      when (flows' /= map (moveIds 1) flows && flows' /= flows) $ case muTake mu env st (flows', more) old of
        Just g -> do
          bump ("T6 taken|" <> muName mu)
          when (isJust (solvedBefore env st (flows', more) old)) (report "T6 solvedBefore TOOK" "")
          let fresh = solveFresh env cfg st (flows', more)
          unless (same g fresh) (bump ((if dsOf g /= dsOf fresh then "T6 d differs|" else "T6 state differs|") <> muName mu))
        Nothing -> pure ()
  void (evaluate ())
  where
    figureIds fs = [ffId f | f@FFigure {} <- fs] <> [fpId f | f@FPageFigure {} <- fs]

-- | One field of a state given an id, some of the ids given tried.
injections :: Int -> [Int] -> [(String, St -> St)]
injections _ [] = []
injections p ids =
  [ (name, f x)
    | x <- Set.toList (Set.fromList [head' ids, ids !! (length ids `div` 2), last ids]),
      (name, f) <-
        [ ("sSlots", \i s -> s {sSlots = [(sUsed s, SLine i)], sUsed = sUsed s + 1}),
          ("sTables", \i s -> s {sTables = [TableSegment i 0 Nothing (-1)]}),
          ("sRules", \i s -> s {sRules = [PlacedRule i False 0, PlacedRule i True 0]}),
          ("sJoin", \i s -> s {sJoin = Just (i, RuleGrid 16 10, side, 0)}),
          ("sDeferred", \i s -> s {sDeferred = [FFigure i 3 [] []]}),
          ("sDeferredOrigins", \i s -> s {sDeferredOrigins = Map.singleton i (max 1 (p - 3))}),
          ("sBox", \i s -> s {sBox = Just (BoxAt i 0 0 0 False)}),
          ("sBoxes", \i s -> s {sBoxes = [BoxSegment i 0 0]}),
          ("sNoBreak", \_ s -> s {sNoBreak = [(UnmetNoBreak sp0, sPage s, sColumn s, length (sSlots s), (1, False))]}),
          ("sDone", \i s -> case sDone s of po : more -> s {sDone = po {poNumber = sPage s, poSlots = [(0, SLine i)]} : more, sColumn = sColumn s}; [] -> s)
        ]
  ]
  where
    head' = foldr const 0
    sp0 = spanAt 7
