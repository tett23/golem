{-# LANGUAGE AllowAmbiguousTypes #-}

{- | Books of two rounds for the reuse of the intervals of the round before
(root ADR 0893), from a seed: every constructor of 'Flow', what can reach
over the end of an interval, and the changes between two rounds.
-}
module RoundBooks
  ( Case (..),
    caseOf,
    envOfCase,
    flowCons,
    bodyCons,
    consIn,
    number,
  )
where

import Control.Monad (filterM, replicateM)
import Control.Monad.State.Strict (State, evalState, get, put, state)
import Data.Bits (shiftR)
import Data.Kind (Type)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import GHC.Generics
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Code (CodeGeometry (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.State (Env (..))
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)

-- | The names of the constructors, from the types themselves.
class Cons (f :: Type -> Type) where
  allCons :: [String]
  nameOf :: f p -> String

instance (Cons f) => Cons (D1 c f) where
  allCons = allCons @f
  nameOf (M1 x) = nameOf x

instance (Cons f, Cons g) => Cons (f :+: g) where
  allCons = allCons @f <> allCons @g
  nameOf (L1 x) = nameOf x
  nameOf (R1 x) = nameOf x

instance (Constructor c) => Cons (C1 c f) where
  allCons = [conName (undefined :: C1 c f ())]
  nameOf = conName

flowCons, bodyCons :: [String]
flowCons = allCons @(Rep (FlowAt Int))
bodyCons = allCons @(Rep (RuledBodyAt Int))

-- | The constructors in a flow, those inside it too.
consIn :: Flow -> [String]
consIn f =
  nameOf (from f) : case f of
    FBookPart _ _ _ _ body -> concatMap consIn body
    FSplitFigure parts -> concatMap consIn parts
    FBoxed {} -> concatMap consIn (fbBody f)
    FRuled {} -> [nameOf (from (frBody f))]
    _ -> []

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
spanG = (\r -> mkSpan (FileId 0) r (r + 1)) <$> range 0 1000000

linesG :: Int -> Int -> G [LineBox]
linesG a b = range a b >>= \n -> replicateM n lineG

labelsG :: G [T.Text]
labelsG = oneIn 15 >>= \yes -> if yes then (\n -> ["L" <> T.pack (show n)]) <$> range 0 999999 else pure []

marksG :: G [SrcSpan]
marksG = oneIn 15 >>= \yes -> if yes then (: []) <$> spanG else pure []

lineG :: G LineBox
lineG = do
  noted <- oneIn 9
  notes <- if noted then (\sp n -> [NoteBody (NoteId sp 0) n]) <$> spanG <*> range 1 4 else pure []
  ls <- labelsG
  ms <- marksG
  pure (LineBox 0 notes ls ms 0)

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
    2 -> figureG 2 (cap - 2)
    3 -> tableG
    _ -> FParagraph <$> keepG <*> linesG 1 9

tableG :: G Flow
tableG = FTable 0 <$> range 0 1 <*> linesG 0 1 <*> (range 1 6 >>= \n -> replicateM n (linesG 1 2)) <*> linesG 0 1 <*> oneIn 2

flowG :: Int -> G Flow
flowG cap = do
  w <- range 0 99
  case w of
    _
      | w < 35 -> FParagraph <$> keepG <*> linesG 1 10
      | w < 40 -> FStanza <$> keepG <*> (range 1 5 >>= \n -> replicateM n (linesG 1 2))
      | w < 46 -> FHeading 1 <$> oneIn 12 <*> range 1 3 <*> linesG 1 2
      | w < 49 -> FDefTerm <$> linesG 1 2
      | w < 55 -> figureG 2 (cap - 1)
      | w < 56 -> (\a b -> FSplitFigure [a, b]) <$> figureG 2 (cap - 2) <*> figureG 2 (cap - 2)
      | w < 58 -> FWrapped 0 <$> range 2 5 <*> labelsG <*> marksG <*> linesG 1 6
      | w < 60 -> FPageFigure 0 <$> labelsG <*> marksG
      | w < 62 -> FSpreadFigure 0 <$> labelsG <*> marksG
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

figureG :: Int -> Int -> G Flow
figureG a b = FFigure 0 <$> range a b <*> labelsG <*> marksG

setG :: G ColumnSet
setG = (\n -> ColumnSet n (if n == 1 then 300 else 150) 10 0) <$> pick [1, 1, 2, 2, 3]

-- | One flow, or flows that go together: the index in its own columns, another set of columns, another master frame.
chunkG :: Int -> G [Flow]
chunkG cap = do
  w <- range 0 99
  case w of
    _
      | w < 2 -> do
          set <- setG
          body <- range 1 4 >>= \n -> replicateM n (simpleG cap)
          pure ([FSwitchColumns set] <> body <> [FRestoreColumns])
      | w < 3 -> (: []) . FSwitchColumns <$> setG
      | w < 4 -> pure [FRestoreColumns]
      | w < 7 -> (\b s -> [FSetColumns b s]) <$> oneIn 2 <*> setG
      | w < 9 -> (: []) . FMaster <$> range (cap - 3) cap
      | w < 10 -> pure [FBreak BreakColumn]
      | otherwise -> (: []) <$> flowG cap

-- | The flow that ends an interval. A break of the column ends it in a set of one column only.
endG :: G Flow
endG = do
  w <- range 0 19
  case w of
    _
      | w < 9 -> pure (FBreak BreakPage)
      | w < 11 -> pure (FBreak BreakRecto)
      | w < 12 -> pure (FBreak BreakVerso)
      | w < 14 -> pure (FBreak BreakColumn)
      | w < 15 -> FSection <$> (OfSection <$> range 0 9) <*> pure BreakColumn
      | w < 16 -> (\sp k -> FSection (OfParagraph sp) k) <$> spanG <*> pick [BreakPage, BreakRecto, BreakVerso]
      | otherwise -> FSection <$> (OfSection <$> range 0 9) <*> pick [BreakPage, BreakRecto, BreakVerso]

-- | What is last in an interval: nothing of its own, or what reaches over its end.
edgeG :: Int -> G [Flow]
edgeG cap = do
  w <- range 0 31
  case w of
    -- figures sent on, more of them than a page takes
    0 -> do
      n <- range 2 4
      figs <- replicateM n (figureG (cap - 3) (cap - 1))
      (\p e -> p : figs <> [e]) <$> (FParagraph defaultKeep <$> linesG 3 (cap - 1)) <*> plainEnd
    -- a turned figure or one of a spread that waits
    1 -> do
      fig <- pick [FPageFigure 0 [] [], FSpreadFigure 0 [] []]
      (\p e -> [p, fig, e]) <$> (FParagraph defaultKeep <$> linesG 1 4) <*> plainEnd
    -- a footnote longer than the page
    2 -> do
      sp <- spanG
      n <- range cap (2 * cap)
      (\p e -> [p, FParagraph defaultKeep [LineBox 0 [NoteBody (NoteId sp 0) n] [] [] 0], e]) <$> (FParagraph defaultKeep <$> linesG 1 4) <*> plainEnd
    -- a start of a section in the empty column of a set begun below the lines of the page
    3 -> (\p s -> [p, FSetColumns True (ColumnSet 1 300 10 0), FSection (OfSection s) BreakColumn]) <$> (FParagraph defaultKeep <$> linesG 1 4) <*> range 0 9
    -- two columns begun inside a book part: the break of the column does not close the page
    4 -> do
      sp <- spanG
      p <- FParagraph defaultKeep <$> linesG 1 (cap - 1)
      pure [FBookPart KeepColumn sp "part" [] [FSetColumns True (ColumnSet 2 150 10 0), p], FBreak BreakColumn]
    -- a box
    5 -> (\b e -> [b, e]) <$> (FBoxed 0 1 1 <$> (range 1 3 >>= \n -> replicateM n (simpleG cap))) <*> endG
    -- a control of page breaks with the break right after it
    6 -> (\sp n e -> [FKeepNext sp n, e]) <$> spanG <*> range 0 3 <*> endG
    7 -> (\sp e -> [FNoBreak sp, e]) <$> spanG <*> endG
    _ -> (: []) <$> endG
  where
    plainEnd = pick [FBreak BreakPage, FBreak BreakPage, FBreak BreakColumn]

intervalG :: Int -> G [Flow]
intervalG cap =
  oneIn 14 >>= \bare ->
    if bare
      then pure [FBreak BreakPage]
      else do
        long <- oneIn 3
        n <- if long then range 6 18 else range 1 7
        body <- concat <$> replicateM n (chunkG cap)
        (body <>) <$> edgeG cap

{- | Every id of the book given in the order written, from @start@. With @shared@, a table, a ruled block and a box have
the id of their first line, as golem-typeset gives them (Build.hs, 'FTable' rowsStart, 'FRuled' nextId, 'FBoxed' nextId).
-}
number :: Bool -> Int -> [Flow] -> [Flow]
number shared start flows = evalState (mapM go flows) start
  where
    fresh = state (\i -> (i, i + 1))
    own = if shared then get else fresh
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
      FTable {} -> (\i h rs c -> f {ftId = i, ftHeader = h, ftRows = rs, ftCaption = c}) <$> own <*> mapM ln (ftHeader f) <*> mapM (mapM ln) (ftRows f) <*> mapM ln (ftCaption f)
      FCode {} -> (\rs -> f {fcRows = rs}) <$> mapM ln (fcRows f)
      FRuled {} -> do
        i <- own
        body <- case frBody f of
          RuledLines kp ls -> RuledLines kp <$> mapM ln ls
          b@RuledHeading {} -> (\ls -> b {rhLines = ls}) <$> mapM ln (rhLines b)
        pure f {frId = i, frBody = body}
      FBoxed {} -> (\i b -> f {fbId = i, fbBody = b}) <$> own <*> mapM go (fbBody f)
      _ -> pure f

-- | A book of two rounds and how it is laid out.
data Case = Case
  { cCap :: Int,
    cBase :: ColumnSet,
    cCfg :: PageOptConfig,
    cBalance :: Bool,
    cBreaking :: PageBreaking,
    cHeld :: Set.Set SrcSpan,
    -- | the hard initial rows, by the ids of the book before
    cHard :: Map.Map Int (Int, SrcSpan),
    cChange :: String,
    cOld :: [Flow],
    cNew :: [Flow]
  }

-- | The book of a seed.
caseOf :: Int -> Case
caseOf seed = evalState caseG (fromIntegral seed * 2654435761 + 12345)

-- | What 'paginateGridRound' gives the search of a book, with the most lines of a column two more than its lines and a separator of one line.
envOfCase :: Case -> Env
envOfCase c = Env (cCap c + 2) 1 (cBase c) KeepColumn Nothing (cCap c) (cHeld c) (\_ _ _ _ -> []) (cHard c) (cBreaking c)

caseG :: G Case
caseG = do
  cap <- pick [8, 12, 17]
  cols <- pick [1, 1, 1, 1, 2]
  cfg <- PageOptConfig PageBreakOptimal <$> range 1 2 <*> range 0 3 <*> oneIn 2 <*> range 0 2
  balance <- oneIn 2
  breaking <- pick [PageBreaking 1 1, PageBreaking 2 2]
  m <- range 3 6
  ivs0 <- replicateM m (intervalG cap)
  -- an interval that is on page 1 with the one after it
  onPage1 <- oneIn 8
  opening <- pick [FRestoreColumns, FSetColumns True (ColumnSet cols 100 10 0)]
  let ivs = if onPage1 then [opening, FSection (OfSection 1) BreakPage] : ivs0 else ivs0
  at <- if onPage1 then pure 0 else pick [0, 0, 1]
  how <- range 0 21
  let here = ivs !! at
      changed new = take at ivs <> [new] <> drop (at + 1) ivs
      -- the book before as it is
      only (name, new) = (name, ivs, new)
      withNext f = [if i == at + 1 then f iv else iv | (i, iv) <- zip [0 ..] ivs]
      at' v xs = take at xs <> [v] <> drop (at + 1) xs
  (change, olds, ivs') <-
    if how >= 18
      then special cap cols at here withNext at' how
      else fmap only $ case how of
        _
          | how < 4 -> (\p -> ("lines added", changed (p : here))) <$> (FParagraph defaultKeep <$> linesG 1 (3 * cap))
          | how < 6 -> (\k ls -> ("one or two whole pages of lines added", changed (FParagraph (Keep 1 1 False) (take (k * cap) ls) : here))) <$> range 1 2 <*> replicateM (2 * cap) (pure (LineBox 0 [] [] [] 0))
          | how < 7 -> (\k -> ("turned figures added", changed (replicate k (FPageFigure 0 [] []) <> here))) <$> range 1 2
          | how < 9 -> pure ("a flow less", changed (if length here > 2 then drop 1 here else here))
          | how < 10 -> (\e -> ("another break at the end", changed (init here <> [e]))) <$> pick [FBreak BreakPage, FBreak BreakRecto, FBreak BreakVerso]
          | how < 11 -> (\n -> ("lines left empty, the ids the same", changed (FNeedLines (mkSpan (FileId 1) 0 1) n : FSpace 2 : here))) <$> range 1 cap
          | how < 12 -> (\iv -> ("an interval more at the end", ivs <> [iv])) <$> intervalG cap
          | how < 13 -> pure ("the last interval gone", init ivs)
          | how < 14 -> pure ("flows without an id added", changed (FMaster cap : FRestoreColumns : here))
          | how < 15 -> do
              -- the last interval changes, those before it do not
              p <- FParagraph defaultKeep <$> linesG 1 cap
              pure ("lines added in the last interval", init ivs <> [p : last ivs])
          | how < 16 -> pure ("lines added and the last interval gone", changed (FDefTerm [LineBox 0 [] [] [] 0] : here) & init)
          -- what waits before it keeps its ids, the intervals after it do not
          | otherwise -> (\p -> ("lines added before the end of an interval", changed (init here <> [p, last here]))) <$> (FParagraph defaultKeep <$> linesG 1 3)
  let spans = [sp | FKeepNext sp _ <- concat olds]
  heldHalf <- oneIn 2
  start <- range 0 5
  shared <- oneIn 2
  let old = number shared start (concat olds)
      new = number shared start (concat ivs')
      firstChanged = length (takeWhile id (zipWith (==) old new))
      idsBefore = Set.fromList (concatMap flowSlotIds (take firstChanged old))
  hasHard <- oneIn 4
  hardBefore <- oneIn 2
  hard <-
    if not hasHard
      then pure Map.empty
      else do
        let starts = [(lbId l, length ls) | FParagraph _ ls@(l : _) <- old, length ls > 1, not hardBefore || Set.member (lbId l) idsBefore]
        chosen <- filterM (const (oneIn 2)) starts
        Map.fromList <$> mapM (\(i, n) -> (\r sp -> (i, (min n r, sp))) <$> range 2 3 <*> spanG) chosen
  pure (Case cap (ColumnSet cols 100 10 0) cfg balance breaking (if heldHalf then Set.fromList (take (length spans `div` 2) spans) else Set.empty) hard change old new)
  where
    x & f = f x

-- | Changes that need the interval after them to be of a kind: the name, the book before and the book after.
special :: Int -> Int -> Int -> [Flow] -> (([Flow] -> [Flow]) -> [[Flow]]) -> ([Flow] -> [[Flow]] -> [[Flow]]) -> Int -> G (String, [[Flow]], [[Flow]])
special cap cols at here withNext at' how
  | how < 19 = do
      -- pages of a figure of its own right before the next interval, or not
      n <- range 1 2
      bare <- oneIn 2
      let after = withNext (\iv -> if bare then [FBreak BreakPage] else iv)
          end = [FBreak BreakPage]
          texts = [FParagraph (Keep 1 1 False) (replicate (n * cap) (LineBox 0 [] [] [] 0))]
      swap <- oneIn 2
      let a = init here <> [FBreak BreakColumn] <> texts <> end
          b = init here <> [FBreak BreakColumn] <> replicate n (FPageFigure 0 [] []) <> end
      -- the break of the column splits the interval in a set of one column, in both alike
      pure ("pages of a turned figure for pages of lines", at' (if swap then a else b) after, at' (if swap then b else a) after)
  | how < 20 = do
      -- the same lines and ids placed as one slot or as many, in a column closed on the page the next interval starts on
      n <- range 2 4
      sp <- spanG
      want <- range 1 4
      first <- range 1 2
      tall <- range 2 (cap - 1)
      figure <- oneIn 2
      let rows = replicate n (LineBox 0 [] [] [] 0)
          tailOf = [FSetColumns True (ColumnSet 1 300 10 0), FSection (OfSection 1) BreakColumn]
          a = FCode geometry 0 1 (Keep 1 1 False) False rows : tailOf
          b = FParagraph (Keep 1 1 False) rows : tailOf
          block = if figure then FFigure 0 tall [] [] else FParagraph (Keep 1 1 True) (replicate tall (LineBox 0 [] [] [] 0))
          after = withNext (\iv -> FHeading 1 False first [LineBox 0 [] [] [] 0] : FFigure 0 1 [] [] : (if want == 4 then FNoBreak sp else FKeepNext sp want) : block : iv)
      swap <- oneIn 2
      pure ("the same lines as code or as a paragraph", at' (if swap then a else b) after, at' (if swap then b else a) after)
  | otherwise = do
      -- the next interval on page 1, or an even number of pages after it
      sp <- spanG
      big <- range cap (3 * cap)
      pages <- pick [1, 2]
      lead <- oneIn 3
      let opening = [FSetColumns True (ColumnSet cols 100 10 0)]
          texts = [FParagraph (Keep 1 1 False) (replicate (pages * 2 * cap * cols) (LineBox 0 [] [] [] 0))]
          end = [FSection (OfSection 1) BreakPage]
          part = FBookPart KeepSpread sp "part" (replicate big 0) [FParagraph defaultKeep (replicate big (LineBox 0 [] [] [] 0))]
          following = (if lead then [FParagraph defaultKeep (replicate 3 (LineBox 0 [] [] [] 0))] else []) <> [part]
          rest = [if i == 0 then following <> iv else iv | (i, iv) <- zip [0 :: Int ..] (drop at (withNext id))]
      swap <- oneIn 2
      let a = (opening <> end) : rest
          b = (opening <> texts <> end) : rest
      pure ("an interval on page 1 moved an even number of pages", if swap then a else b, if swap then b else a)
