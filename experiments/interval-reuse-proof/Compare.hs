{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}

{- | The functions of golem-layout that IntervalReuseModel.lean writes again
(K4 and K5 of design.md), on inputs from seeds: the inputs go to the file
given, a line each, and what the functions give to stdout. Compare.lean
reads the same lines and gives what the definitions of the model give.

A line is the name of the function and the integers of its arguments, a list
as its length and its elements. A state is the fields of 'D' in their order.
-}
module Main (main) where

import Control.Monad (replicateM)
import Control.Monad.State.Strict (State, evalState, state)
import Data.Bits (shiftR)
import Data.Map.Strict qualified as Map
import Data.Maybe (maybeToList)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Optimize (DPNode (..), accountClosedPageCosts, pruneLayer)
import Golem.Layout.Paginate.State (BoxAt (..), Env (..), St (..), initialState)
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import System.Environment (getArgs)

-- | A state as the model tells it: its fields by what they hold.
data D = D
  { dPage, dUsed, dLabels :: Int,
    dSlots, dDeferred, dBox, dBoxes, dTables, dRules, dJoin :: [Int],
    dOrigins :: [(Int, Int)],
    dNoBreak, dNeedAt, dBalance :: [Int],
    -- | the columns closed: the page, whether it is a figure of its own, the ids
    dDone :: [(Int, Bool, [Int])],
    dSections :: [Int],
    dShortfalls, dEmpties, dBodies :: [(Int, Int)],
    dUnmet :: [Int]
  }

data F = F {fKind, fSize :: Int, fIds :: [Int]}

type Q = State Word64

next :: Q Int
next = state $ \s -> let s' = s * 6364136223846793005 + 1442695040888963407 in (fromIntegral (s' `shiftR` 33), s')

range :: Int -> Int -> Q Int
range a b = (\x -> a + x `mod` (b - a + 1)) <$> next

pick :: [a] -> Q a
pick xs = (xs !!) <$> range 0 (length xs - 1)

-- | Mostly the first, now and then the second.
mostly :: Int -> Q a -> Q a -> Q a
mostly n usual other = range 1 n >>= \k -> if k == 1 then other else usual

few :: Int -> Q a -> Q [a]
few n one = range 0 n >>= \k -> replicateM k one

optional :: Q Int -> Q [Int]
optional one = mostly 4 (pure []) ((: []) <$> one)

ident :: Q Int
ident = range 1 9

-- | A state before or after an interval: most hold no id, some hold one in a field.
stateG :: Q D
stateG = do
  page <- range 1 6
  let near = range (max 1 (page - 2)) page
      sometimes = mostly 9 (pure []) . few 2
  D page
    <$> range 0 2
    <*> range 0 1
    <*> sometimes ident
    <*> sometimes ident
    <*> mostly 9 (pure []) (optional ident)
    <*> sometimes ident
    <*> sometimes ident
    <*> sometimes ident
    <*> mostly 9 (pure []) (optional ident)
    <*> mostly 9 (pure []) (Map.toAscList . Map.fromList <$> few 2 ((,) <$> ident <*> near))
    <*> mostly 6 (pure []) (few 2 near)
    <*> optional near
    <*> mostly 9 (pure []) (optional near)
    <*> few 2 (closedG page)
    <*> few 2 near
    <*> (Map.toAscList . Map.fromList <$> few 2 ((,) <$> near <*> range 0 2))
    <*> few 2 ((,) <$> near <*> range 0 3)
    <*> few 2 ((,) <$> near <*> range 0 3)
    <*> few 1 ident
  where
    closedG page = do
      -- now and then on the page of the state
      at <- mostly 6 (range (max 0 (page - 2)) (max 0 (page - 1))) (pure page)
      figure <- mostly 3 (pure False) (pure True)
      ids <- if figure then (: []) <$> ident else few 2 ident
      pure (at, figure, ids)

-- | The pages of a state so many on.
later :: Int -> D -> D
later m d =
  d
    { dPage = dPage d + m,
      dOrigins = [(i, p + m) | (i, p) <- dOrigins d],
      dNoBreak = map (+ m) (dNoBreak d),
      dNeedAt = map (+ m) (dNeedAt d),
      dBalance = map (+ m) (dBalance d),
      dDone = [(p + m, figure, ids) | (p, figure, ids) <- dDone d],
      dSections = map (+ m) (dSections d),
      dShortfalls = on (dShortfalls d),
      dEmpties = on (dEmpties d),
      dBodies = on (dBodies d)
    }
  where
    on xs = [(p + m, n) | (p, n) <- xs]

-- | A state with one field of another.
mixed :: D -> D -> Q D
mixed a b =
  pick
    [ a {dPage = dPage b},
      a {dUsed = dUsed b},
      a {dLabels = dLabels b},
      a {dSlots = dSlots b},
      a {dDeferred = dDeferred b},
      a {dBox = dBox b},
      a {dBoxes = dBoxes b},
      a {dTables = dTables b},
      a {dRules = dRules b},
      a {dJoin = dJoin b},
      a {dOrigins = dOrigins b},
      a {dNoBreak = dNoBreak b},
      a {dNeedAt = dNeedAt b},
      a {dBalance = dBalance b},
      a {dDone = dDone b},
      a {dDone = dDone b},
      a {dSections = dSections b},
      a {dShortfalls = dShortfalls b},
      a {dEmpties = dEmpties b},
      a {dBodies = dBodies b},
      a {dUnmet = dUnmet b}
    ]

-- | A state and one that the search may not tell from it: so many pages on, and often a field of another state.
pairG :: Q (D, D)
pairG = do
  a <- stateG
  m <- pick [-4, -3, -2, -1, 0, 0, 0, 1, 2, 2, 3, 4]
  let b = later m a
  other <- stateG
  b' <- mostly 2 (pure b) (mixed b other)
  pure (a, if dPage b' < 1 then a else b')

flowsG :: Int -> Q [F]
flowsG start = do
  kinds <- few 4 ((,) <$> range 0 11 <*> range 1 3)
  pure (go start kinds)
  where
    go _ [] = []
    go i ((kind, n) : rest) =
      let count = case kind of k | k `elem` [1, 5, 11] -> 0; 2 -> 1; 10 -> 1; 4 -> n; 3 -> n; 7 -> n + 1; 9 -> n + 1; _ -> n
       in F kind n [i .. i + count - 1] : go (i + count) rest

number :: (Int, Int) -> [Int]
number (a, b) = [a, b]

list :: (a -> [Int]) -> [a] -> [Int]
list f xs = length xs : concatMap f xs

ints :: [Int] -> [Int]
ints = list (: [])

encodeState :: D -> [Int]
encodeState d =
  [dPage d, dUsed d, dLabels d]
    <> concatMap (\f -> ints (f d)) [dSlots, dDeferred, dBox, dBoxes, dTables, dRules, dJoin]
    <> list number (dOrigins d)
    <> concatMap (\f -> ints (f d)) [dNoBreak, dNeedAt, dBalance]
    <> list (\(p, figure, ids) -> [p, fromEnum figure] <> ints ids) (dDone d)
    <> ints (dSections d)
    <> concatMap (\f -> list number (f d)) [dShortfalls, dEmpties, dBodies]
    <> ints (dUnmet d)

encodeFlows :: [F] -> [Int]
encodeFlows = list (\(F kind n ids) -> [kind, n] <> ints ids)

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 0) i (i + 1)

env :: Bool -> Env
env hardEmpty = Env 24 1 (ColumnSet 1 0 0 0) KeepColumn Nothing 24 Set.empty (\_ _ _ _ -> []) (if hardEmpty then Map.empty else Map.singleton 1 (2, spanAt 0)) (PageBreaking 1 1)

stateOf :: D -> St
stateOf d =
  (initialState (env True))
    { sPage = dPage d,
      sUsed = dUsed d,
      sLabels = replicate (dLabels d) (T.pack "a"),
      sSlots = [(0, SLine i) | i <- dSlots d],
      sDeferred = [FFigure i 2 [] [] | i <- dDeferred d],
      sBox = case dBox d of i : _ -> Just (BoxAt i 0 0 0 True); [] -> Nothing,
      sBoxes = [BoxSegment i 0 1 | i <- dBoxes d],
      sTables = [TableSegment i 0 Nothing 1 | i <- dTables d],
      sRules = [PlacedRule i False 0 | i <- dRules d],
      sJoin = case dJoin d of i : _ -> Just (i, RuleGrid 16 10, RuleSide 2 2 1 False Nothing, 1); [] -> Nothing,
      sDeferredOrigins = Map.fromList (dOrigins d),
      sNoBreak = [(UnmetNoBreak (spanAt 1), p, 0, 0, (1, False)) | p <- dNoBreak d],
      sNeedAt = case dNeedAt d of p : _ -> Just (p, 0); [] -> Nothing,
      sBalanceHeight = case dBalance d of p : _ -> Just (p, 0, 3); [] -> Nothing,
      sDone = [PageOut p 0 False [(0, if figure then SPageFigure i else SLine i) | i <- ids] [] [] [] [] (ColumnSet 1 0 0 0) [] 24 [] [] [] | (p, figure, ids) <- dDone d],
      sSections = [(1, p) | p <- dSections d],
      sPageShortfall = Map.fromList (dShortfalls d),
      sColumnEmpties = dEmpties d,
      sColumnBodyLines = dBodies d,
      sUnmet = map SplitKept (dUnmet d)
    }

-- | The fields of a state again, as 'stateOf' writes them.
fieldsOf :: St -> D
fieldsOf st =
  D
    { dPage = sPage st,
      dUsed = sUsed st,
      dLabels = length (sLabels st),
      dSlots = [i | (_, SLine i) <- sSlots st],
      dDeferred = [i | FFigure i _ _ _ <- sDeferred st],
      dBox = map baId (maybeToList (sBox st)),
      dBoxes = map bsBox (sBoxes st),
      dTables = map tsTable (sTables st),
      dRules = map prId (sRules st),
      dJoin = [i | (i, _, _, _) <- maybeToList (sJoin st)],
      dOrigins = Map.toAscList (sDeferredOrigins st),
      dNoBreak = [p | (_, p, _, _, _) <- sNoBreak st],
      dNeedAt = map fst (maybeToList (sNeedAt st)),
      dBalance = [p | (p, _, _) <- maybeToList (sBalanceHeight st)],
      dDone = [(poNumber c, not (null [() | (_, SPageFigure _) <- poSlots c]), concatMap (slot . snd) (poSlots c)) | c <- sDone st],
      dSections = map snd (sSections st),
      dShortfalls = Map.toAscList (sPageShortfall st),
      dEmpties = sColumnEmpties st,
      dBodies = sColumnBodyLines st,
      dUnmet = [i | SplitKept i <- sUnmet st]
    }
  where
    slot = \case
      SLine i -> [i]
      SPageFigure i -> [i]
      _ -> []

flowOf :: F -> Flow
flowOf (F kind n ids) = case (kind, ids) of
  (1, _) -> FSpace n
  (2, i : _) -> FFigure i n [] []
  (3, i : rest) -> FTable i 0 (ls (take 1 rest)) (map (ls . pure) (drop 1 rest)) [] False
  (4, i : rest) -> FWrapped i n [] [] (ls rest)
  (5, _) -> FKeepNext (spanAt 0) n
  (6, _) -> FBookPart KeepPage (spanAt 0) (T.pack "part") (take 2 ids) [FParagraph defaultKeep (ls ids)]
  (7, i : rest) -> FRuled i Nothing Nothing False (RuleGrid 16 10) 0 (RuledLines defaultKeep (ls rest))
  (8, _) -> FHeading 1 False n (ls ids)
  (9, i : rest) -> FBoxed i 0 0 [FParagraph defaultKeep (ls rest)]
  (10, i : _) -> FSpreadFigure i [] []
  (11, _) -> FSection (OfSection n) BreakPage
  _ -> FParagraph defaultKeep (ls ids)
  where
    ls = map (\i -> LineBox i [] [] [] 0)

-- | A line of the inputs and what the function gives.
data Line = Line String [Int] [Int]

solvedOut :: Maybe GridSolved -> [Int]
solvedOut = \case
  Nothing -> [0]
  Just (GridSolved st ds) -> 1 : encodeState (fieldsOf st) <> list number ds

movedByG, holdsG, moveSolvedG, solvedBeforeG, costsG, pruneG :: Q Line
movedByG = do
  (a, b) <- pairG
  let sa = stateOf a
      sb = stateOf b
  pure (Line "movedBy" (encodeState a <> encodeState b) (fromEnum (samePlacing sa sb) : ints (maybeToList (movedBy sa sb))))
holdsG = (\d -> Line "holdsNoId" (encodeState d) [fromEnum (holdsNoId (stateOf d))]) <$> stateG
moveSolvedG = do
  k <- range (-3) 3
  (guess, st) <- pairG
  out <- stateG
  ds <- few 3 ((,) <$> range 1 9 <*> range 0 2)
  pure (Line "moveSolved" (k : encodeState guess <> encodeState st <> encodeState out <> list number ds) (solvedOut (Just (moveSolved k (stateOf guess) (stateOf st) (GridSolved (stateOf out) ds)))))
solvedBeforeG = do
  hardEmpty <- mostly 5 (pure True) (pure False)
  (from, st) <- pairG
  out <- stateG
  ds <- few 3 ((,) <$> range 1 9 <*> range 0 2)
  start <- range 1 9
  k <- pick [0, 0, 1, 2, -1]
  old <- flowsG start
  let moved = [f {fIds = map (+ k) (fIds f)} | f <- old]
  other <- flowsG (start + k)
  at <- range 0 3
  new <- mostly 4 (pure moved) (pick [other, drop 1 moved, [if i == at then f {fIds = map (+ 1) (fIds f)} else f | (i, f) <- zip [0 ..] moved], [if i == at then f {fSize = fSize f + 1} else f | (i, f) <- zip [0 ..] moved]])
  more <- mostly 4 (pure True) (pure False)
  more' <- mostly 6 (pure more) (pure (not more))
  pure $
    Line
      "solvedBefore"
      ([fromEnum hardEmpty] <> encodeState st <> encodeFlows new <> [fromEnum more] <> encodeFlows old <> [fromEnum more'] <> encodeState from <> encodeState out <> list number ds)
      (solvedOut (solvedBefore (env hardEmpty) (stateOf st) (map flowOf new, more) (GridInterval (map flowOf old, more') (stateOf from) (GridSolved (stateOf out) ds) Map.empty)))
-- the pages closed are in order; 0 is no page
costsG = do
  spreads <- pick [True, False]
  weight <- range 0 4
  finished <- pick [True, False]
  first <- range 1 4
  count <- range 0 3
  bodies <- mapM (\p -> (,) p <$> range 0 6) (take count [first ..])
  empties <- few 3 ((,) <$> range first (first + 3) <*> range 0 3)
  lastFilled <- pick (0 : map fst bodies)
  pendingPage <- pick [0, max 0 (first - 1), first]
  pending <- range 0 9
  left <- if spreads then mostly 2 (pure []) ((\p n -> [(p, n)]) <$> range 1 4 <*> range 0 6) else pure []
  let (left', cost, (pendingPage', pending')) = accountClosedPageCosts (config spreads weight) finished lastFilled (pendingPage, if pendingPage == 0 then 0 else pending) (case left of x : _ -> Just x; [] -> Nothing) empties bodies
  pure $
    Line
      "accountClosedPageCosts"
      ([fromEnum spreads, weight, fromEnum finished, lastFilled, pendingPage, if pendingPage == 0 then 0 else pending] <> list number left <> list number empties <> list number bodies)
      (list number (maybeToList left') <> [cost, pendingPage', pending'])
pruneG = do
  spreads <- pick [True, False]
  most <- range 1 4
  flows <- flowsG 1
  (a, b) <- pairG
  c <- stateG
  count <- range 0 8
  nodes <- replicateM count $ do
    d <- pick [a, a, b, c]
    at <- range 0 (length flows)
    left <- if spreads then mostly 3 (pure []) ((\n -> [(2, n)]) <$> range 0 1) else pure []
    pages <- range 0 1
    cost <- range 0 1
    pendingPage <- range 0 1
    dRev <- few 2 (range 0 1)
    greedy <- mostly 4 (pure False) (pure True)
    pure (d, drop at flows, left, pages, cost, (pendingPage, pendingPage), dRev, greedy)
  let node i (d, fs, left, pages, cost, pending, dRev, greedy) =
        let start = intervalStart (config spreads 1) (stateOf d) (map flowOf fs)
         in DPNode (dpKey start, if spreads then left else []) () pages cost pending dRev [(i, 0)] greedy ([] :: [()])
      kept = pruneLayer most (zipWith node [0 ..] nodes)
      encode (d, fs, left, pages, cost, (page, pending), dRev, greedy) = encodeState d <> encodeFlows fs <> list number left <> [pages, cost, page, pending] <> ints dRev <> [fromEnum greedy]
  pure (Line "pruneLayer" ([fromEnum spreads, most] <> list encode nodes) (list (\n -> map fst (dpShortfallsRev n) <> [fromEnum (dpIsGreedy n)]) kept))

config :: Bool -> Int -> PageOptConfig
config spreads = PageOptConfig PageBreakOptimal 2 10 spreads

main :: IO ()
main =
  getArgs >>= \case
    [inputs] -> do
      let made = evalState (concat <$> replicateM 2000 (sequence [movedByG, movedByG, holdsG, moveSolvedG, solvedBeforeG, solvedBeforeG, solvedBeforeG, costsG, pruneG])) 893
          line name xs = unwords (name : map show xs)
      writeFile inputs (unlines [line name xs | Line name xs _ <- made])
      putStr (unlines [line name ys | Line name _ ys <- made])
    _ -> error "usage: Compare.hs INPUTS"
