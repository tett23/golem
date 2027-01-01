{-# LANGUAGE PatternSynonyms #-}
-- Differential test of the prototype dfed55830 (root ADR 0893 draft).
-- T1: solvedBefore's answer against solving the interval again.
-- T2: paginateGridRound with the round before against without it.
-- T3: ids moved (start state holds no id) ; T3n: start state holds ids (control).
-- T4: pages moved by an even number ; T4n: odd / from page 1 (controls).
module Main (main) where

import Control.Monad
import Control.Monad.Trans.State.Strict
import Data.Bits (shiftR)
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Maybe
import Data.Set qualified as Set
import Data.Word (Word64)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Code (CodeGeometry (..))
import Golem.Layout.Look (NoteId (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.BookParts (flowSlotIds)
import Golem.Layout.Paginate.Optimize
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (..))
import Golem.Syntax.Span (FileId (..), SrcSpan, pattern SrcSpan)
import System.Environment (getArgs)
import System.IO

type G = State Word64

next :: G Int
next = do
  s <- get
  let s' = s * 6364136223846793005 + 1442695040888963407
  put s'
  pure (fromIntegral (s' `shiftR` 33))

range :: Int -> Int -> G Int
range a b = (\x -> a + x `mod` (b - a + 1)) <$> next

oneIn :: Int -> G Bool
oneIn n = (== 0) <$> range 0 (n - 1)

pick :: [a] -> G a
pick xs = (xs !!) <$> range 0 (length xs - 1)

spanG :: G SrcSpan
spanG = (\r -> SrcSpan (FileId 0) r (r + 1)) <$> range 0 1000000

lineG :: G LineBox
lineG = do
  noted <- oneIn 9
  notes <- if noted then (\sp n -> [NoteBody (NoteId sp 0) n]) <$> spanG <*> range 1 4 else pure []
  pure (LineBox 0 notes [] [] 0)

linesG :: Int -> Int -> G [LineBox]
linesG a b = range a b >>= \n -> replicateM n lineG

keepG :: G Keep
keepG = do
  plain <- range 0 3
  if plain > 0 then pure defaultKeep else Keep <$> range 1 3 <*> range 1 3 <*> oneIn 5

geometry :: CodeGeometry
geometry = CodeGeometry 10 16 10 16 0

side :: RuleSide
side = RuleSide 2 2 1 False Nothing

simpleG :: Int -> G Flow
simpleG cap = do
  w <- range 0 9
  case w of
    0 -> FStanza <$> keepG <*> (range 1 4 >>= \n -> replicateM n (linesG 1 2))
    1 -> FHeading 1 False <$> range 1 3 <*> linesG 1 2
    2 -> (\n -> FFigure 0 n [] []) <$> range 2 (cap - 2)
    3 -> tableG
    _ -> FParagraph <$> keepG <*> linesG 1 9

tableG :: G Flow
tableG = FTable 0 <$> range 0 1 <*> linesG 0 1 <*> (range 1 6 >>= \n -> replicateM n (linesG 1 2)) <*> linesG 0 1 <*> oneIn 2

flowG :: Int -> G Flow
flowG cap = do
  w <- range 0 99
  case w of
    _ | w < 35 -> FParagraph <$> keepG <*> linesG 1 10
      | w < 40 -> FStanza <$> keepG <*> (range 1 5 >>= \n -> replicateM n (linesG 1 2))
      | w < 46 -> FHeading 1 <$> oneIn 12 <*> range 1 3 <*> linesG 1 2
      | w < 49 -> FDefTerm <$> linesG 1 2
      | w < 55 -> (\n -> FFigure 0 n [] []) <$> range 2 (cap - 1)
      | w < 56 -> (\a b -> FSplitFigure [FFigure 0 a [] [], FFigure 0 b [] []]) <$> range 2 (cap - 2) <*> range 2 (cap - 2)
      | w < 58 -> (\n ls -> FWrapped 0 n [] [] ls) <$> range 2 5 <*> linesG 1 6
      | w < 60 -> pure (FPageFigure 0 [] [])
      | w < 62 -> pure (FSpreadFigure 0 [] [])
      | w < 64 -> FContinued <$> keepG <*> linesG 1 6
      | w < 67 -> tableG
      | w < 71 -> FSpace <$> range 1 2
      | w < 73 -> FKeepNext <$> spanG <*> range 0 3
      | w < 75 -> FNoBreak <$> spanG
      | w < 76 -> FNoBreakLines <$> spanG <*> range 0 3
      | w < 78 -> FNeedLines <$> spanG <*> range 1 6
      | w < 79 -> FAdjustLines <$> spanG <*> range (-2) 2
      | w < 80 -> FBlank <$> spanG <*> range 1 2
      | w < 83 -> FCode geometry <$> range 0 1 <*> range 1 2 <*> keepG <*> oneIn 2 <*> linesG 1 12
      | w < 86 -> do
          heading <- oneIn 3
          body <- if heading then RuledHeading <$> oneIn 10 <*> range 1 2 <*> linesG 1 2 else RuledLines <$> keepG <*> linesG 1 5
          before <- oneIn 2
          after <- oneIn 2
          joined <- oneIn 2
          pure (FRuled 0 (if before then Just side else Nothing) (if after then Just side else Nothing) joined (RuleGrid 16 10) 0 body)
      | w < 89 -> FBoxed 0 <$> range 0 1 <*> range 0 1 <*> (range 1 3 >>= \n -> replicateM n (simpleG cap))
      | w < 94 -> do
          unit <- pick [KeepColumn, KeepPage, KeepSpread]
          sp <- spanG
          body <- range 1 3 >>= \n -> replicateM n (simpleG cap)
          kept <- range 0 5
          pure (FBookPart unit sp "part" (replicate kept 0) body)
      | otherwise -> FParagraph <$> keepG <*> linesG 1 14

endG :: G Flow
endG = do
  w <- range 0 9
  case w of
    _ | w < 5 -> pure (FBreak BreakPage)
      | w < 6 -> pure (FBreak BreakRecto)
      | w < 7 -> pure (FBreak BreakVerso)
      | otherwise -> FSection <$> (OfSection <$> range 0 9) <*> pick [BreakPage, BreakRecto, BreakVerso]

intervalG :: Int -> G [Flow]
intervalG cap = do
  n <- range 1 18
  body <- replicateM n (flowG cap)
  (\e -> body <> [e]) <$> endG

-- | Every id of the book given in the order written, from @start@.
number :: Int -> [Flow] -> [Flow]
number start flows = evalState (mapM go flows) start
  where
    fresh = state (\i -> (i, i + 1))
    ln lb = (\i -> lb {lbId = i}) <$> fresh
    go f = case f of
      FBookPart u sp k kept body -> (\b -> FBookPart u sp k (take (length kept) (concatMap flowSlotIds b)) b) <$> mapM go body
      FParagraph kp ls -> FParagraph kp <$> mapM ln ls
      FStanza kp vs -> FStanza kp <$> mapM (mapM ln) vs
      FHeading {} -> (\ls -> f {fhLines = ls}) <$> mapM ln (fhLines f)
      FDefTerm ls -> FDefTerm <$> mapM ln ls
      FFigure {} -> (\i -> f {ffId = i}) <$> fresh
      FSplitFigure ps -> FSplitFigure <$> mapM go ps
      FWrapped {} -> (\i b -> f {fwId = i, fwBeside = b}) <$> fresh <*> mapM ln (fwBeside f)
      FPageFigure {} -> (\i -> f {fpId = i}) <$> fresh
      FSpreadFigure {} -> (\i _ -> f {fsId = i}) <$> fresh <*> fresh
      FContinued kp ls -> FContinued kp <$> mapM ln ls
      FTable {} -> (\i h rs c -> f {ftId = i, ftHeader = h, ftRows = rs, ftCaption = c}) <$> fresh <*> mapM ln (ftHeader f) <*> mapM (mapM ln) (ftRows f) <*> mapM ln (ftCaption f)
      FCode {} -> (\rs -> f {fcRows = rs}) <$> mapM ln (fcRows f)
      FRuled {} -> do
        i <- fresh
        body <- case frBody f of
          RuledLines kp ls -> RuledLines kp <$> mapM ln ls
          b@RuledHeading {} -> (\ls -> b {rhLines = ls}) <$> mapM ln (rhLines b)
        pure f {frId = i, frBody = body}
      FBoxed {} -> (\i b -> f {fbId = i, fbBody = b}) <$> fresh <*> mapM go (fbBody f)
      _ -> pure f

data Case = Case
  { cCap :: Int,
    cBase :: ColumnSet,
    cCfg :: PageOptConfig,
    cBalance :: Bool,
    cBreaking :: PageBreaking,
    cHeld :: Set.Set SrcSpan,
    cOld :: [Flow],
    cNew :: [Flow]
  }

caseG :: G Case
caseG = do
  cap <- pick [8, 12, 17]
  cols <- pick [1, 1, 1, 1, 2]
  cfg <- PageOptConfig PageBreakOptimal <$> range 1 2 <*> range 0 3 <*> oneIn 2 <*> range 0 2
  balance <- oneIn 2
  breaking <- pick [PageBreaking 1 1, PageBreaking 2 2]
  m <- range 3 6
  ivs <- replicateM m (intervalG cap)
  at <- pick [0, 0, 1]
  how <- range 0 5
  changed <- case how of
    -- lines before: ids move, the pages may
    _ | how < 3 -> (\p -> p : ivs !! at) <$> (FParagraph defaultKeep <$> linesG 1 (3 * cap))
      -- a flow less
      | how < 4 -> pure (drop 1 (ivs !! at))
      -- another break at the end: the pages move, the ids do not
      | how < 5 -> (\e -> init (ivs !! at) <> [e]) <$> pick [FBreak BreakPage, FBreak BreakRecto, FBreak BreakVerso]
      | otherwise -> (\n -> FNeedLines (SrcSpan (FileId 1) 0 1) n : FSpace 2 : ivs !! at) <$> range 1 cap
  let ivs' = take at ivs <> [changed] <> drop (at + 1) ivs
      spans = [sp | FKeepNext sp _ <- concat ivs]
  heldHalf <- oneIn 2
  start <- range 0 5
  pure (Case cap (ColumnSet cols 100 10 0) cfg balance breaking (if heldHalf then Set.fromList (take (length spans `div` 2) spans) else Set.empty) (number start (concat ivs)) (number start (concat ivs')))

envOf :: Case -> Env
envOf c = Env (cCap c + 2) (max 1 (min 1 (cCap c - 2))) (cBase c) KeepColumn Nothing (cCap c) (cHeld c) (\_ _ _ _ -> []) Map.empty (cBreaking c)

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
        [a, b] -> (read a, read b)
        _ -> (1, 2000 :: Int)
  counts <- newIORef (Map.empty :: Map.Map String Int)
  let bump k = modifyIORef' counts (Map.insertWith (+) k 1)
      report k seed msg = do
        n <- Map.findWithDefault 0 k <$> readIORef counts
        bump k
        when (n < 3) (putStrLn (k <> " seed=" <> show seed <> " " <> msg))
  forM_ [from .. to] $ \seed -> do
    let c = evalState caseG (fromIntegral seed * 2654435761 + 12345)
        env = envOf c
        cfg = cCfg c
        oldIvs = splitIntervals (cBase c) (cOld c)
        newIvs = splitIntervals (cBase c) (cNew c)
        olds = chain env cfg oldIvs
        news = chain env cfg newIvs
    bump "cases"
    -- T1
    forM_ (zip3 [0 :: Int ..] olds news) $ \(i, old@(GridInterval (oldFlows, _) oldSt _ _), GridInterval iv st fresh _) -> do
      let k = fromMaybe 0 (listToMaybe (concatMap flowSlotIds (fst iv))) - fromMaybe 0 (listToMaybe (concatMap flowSlotIds oldFlows))
          pages = sPage st - sPage oldSt
      case solvedBefore env st iv old of
        Nothing -> bump "T1 not taken"
        Just got -> do
          bump ("T1 taken" <> (if k /= 0 then " ids" else "") <> (if pages /= 0 then " pages" else ""))
          unless (same got fresh) (report "T1 MISMATCH" seed ("interval=" <> show i <> " k=" <> show k <> " pages=" <> show pages <> " got=" <> show (dsOf got) <> " fresh=" <> show (dsOf fresh)))
    -- T2
    let run previous flows = paginateGridRound previous cfg (cBalance c) (cBreaking c) Map.empty (cHeld c) (cCap c + 2) 1 (cBase c) (cCap c) flows
        (_, memo) = run Nothing (cOld c)
        (withOld, _) = run (Just memo) (cNew c)
        (without, _) = run Nothing (cNew c)
    if withOld == without then bump "T2 same" else report "T2 MISMATCH" seed ""
    -- T3, T4 on the states of the round before
    forM_ (zip [0 :: Int ..] olds) $ \(i, GridInterval iv@(flows, more) st fresh _) -> do
      forM_ [1, -3, 1000] $ \k -> do
        let moved = solveFresh env cfg st (map (moveIds k) flows, more)
            ok = dsOf moved == dsOf fresh
        if holdsNoId st
          then if ok then bump "T3 same" else report "T3 MISMATCH (state holds no id)" seed ("interval=" <> show i <> " k=" <> show k)
          else if ok then bump "T3n same (state holds ids)" else report "T3n differs (state holds ids)" seed ("interval=" <> show i <> " k=" <> show k)
      forM_ [2, -2, 40, 1, 3] $ \m -> do
        let moved = solveFresh env cfg (movePages m st) iv
            ok = dsOf moved == [(p + m, d) | (p, d) <- dsOf fresh]
            allowed = even m && sPage st > 1 && sPage st + m > 1
            name
              | allowed = "T4"
              | odd m = "T4n odd"
              | otherwise = "T4n page 1"
        if ok
          then bump (name <> " same")
          else if allowed then report "T4 MISMATCH" seed ("interval=" <> show i <> " m=" <> show m <> " page=" <> show (sPage st)) else report (name <> " differs") seed ("interval=" <> show i <> " m=" <> show m <> " page=" <> show (sPage st))
    when (seed `mod` 200 == 0) (hPutStrLn stderr ("seed " <> show seed) >> hFlush stderr)
  readIORef counts >>= mapM_ (\(k, n) -> putStrLn (k <> ": " <> show n)) . Map.toList
