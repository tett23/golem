{- | Chapter-level pagination cache for the galley (root ADR 0662).
Records checkpoints at section boundaries ('FSection') so that unchanged
leading chapters are skipped and subsequent chapters whose carry-over state
and remaining flow match a previous run are reused by shifting page numbers
and slot IDs.
-}
module Golem.Layout.Paginate.Cache
  ( PaginateCheckpoint (..),
    placeAllWithCache,
    encodePaginateCache,
    decodePaginateCache,
    PhysicalCheckpoint (..),
    paginatePhysicalOptCached,
    encodePhysicalCache,
    decodePhysicalCache,

    -- * Serialization helpers reused by golem-typeset
    putText,
    getText,
    putSp,
    getSp,
    putSrcSpan, spanMark,
    getSrcSpan,
    getSourceNode,
    putSourceNode,
    putNoteId,
    getNoteId,
    putList,
    getList,
    putMaybe,
    getMaybe,
    putPair,
    getPair,
    putRuleGrid,
    getRuleGrid,
    putRuleSide,
    getRuleSide,
    putBreakKind,
    getBreakKind,
    putKeepParts,
    getKeepParts,
    putCodeGeometry,
    putPageOut,
    getPageOut,
  )
where

import Control.Monad (replicateM)
import Data.Binary (Binary (get, put), Get, Put, getWord8, putWord8)
import Data.Binary.Get (runGetOrFail)
import Data.Binary.Put (runPut)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Code (CodeGeometry (..))
import Golem.Layout.Paginate.BookParts (flowSlotIds)
import Golem.Layout.Paginate.Physical (PendingRule (..), PhysicalCursor (..), PhysicalFailure, PhysicalSettings (..), PhysicalState (..), Waiting (..), checkPhysicalNotes, finishPhysicalCursor, initial, paginatePhysicalOpt, placeNext)
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (PageBreakGreedy))
import Golem.Syntax.Sha256 (sha256)
import Golem.Syntax.Span (AnchorStep (..), FileId (..), Made (..), Segment (..), SourceNode (..), SrcSpan (..))

-- | The version goes up also when other page breaks are chosen (V3, V4): the pages kept are used for unchanged sections as they are.
cacheMagic :: ByteString
cacheMagic = "GOLEM_GALLEY_PAGINATE_V7"

data PaginateCheckpoint = PaginateCheckpoint
  { pcSection :: !Int,
    pcCarryKey :: !ByteString,
    pcSuffixHash :: !ByteString,
    pcBaseId :: !Int,
    pcStartPage :: !Int,
    pcPrefixPages :: ![PageOut],
    pcPrefixSections :: ![(Int, Int)],
    pcStartState :: !St,
    pcSuffixPages :: ![PageOut],
    pcSuffixSections :: ![(Int, Int)]
  }

encodePaginateCache :: [PaginateCheckpoint] -> ByteString
encodePaginateCache cps = BL.toStrict (runPut (putBytes cacheMagic >> putList putCheckpoint cps))

decodePaginateCache :: ByteString -> Maybe [PaginateCheckpoint]
decodePaginateCache bs = case runGetOrFail (getBytes >>= \m -> if m == cacheMagic then getList getCheckpoint else fail "bad magic") (BL.fromStrict bs) of
  Right (rest, _, cps) | BL.null rest -> Just cps
  _ -> Nothing

{- | Run pagination with optional previous checkpoints, returning the final 'St'
and the checkpoints recorded for the current run.
-}
placeAllWithCache ::
  (Env -> St -> Flow -> [Flow] -> St) ->
  (Env -> St -> St) ->
  Env ->
  Maybe [PaginateCheckpoint] ->
  St ->
  [Flow] ->
  (St, [PaginateCheckpoint])
placeAllWithCache stepFn closeFn env prevCache initSt allFlows =
  let (startSt, startFlows, skippedRecords, hitEnd) = case prevCache of
        Nothing -> (initSt, allFlows, [], False)
        Just cps -> skipLeading cps initSt allFlows []
      (finalClosed, newRecords) =
        if hitEnd
          then (startSt, [])
          else go (Map.fromList [(pcSection cp, cp) | cp <- fromMaybe [] prevCache]) startSt startFlows []
      doneForward = reverse (sDone finalClosed)
      allSecs = sSections finalClosed
      allRecords = reverse skippedRecords <> reverse newRecords
      checkpoints =
        [ PaginateCheckpoint
            { pcSection = sec,
              pcCarryKey = cKey,
              pcSuffixHash = sHash,
              pcBaseId = baseId,
              pcStartPage = sPage stAt,
              pcPrefixPages = take doneLen doneForward,
              pcPrefixSections = take secLen allSecs,
              pcStartState = stAt {sDone = [], sSections = []},
              pcSuffixPages = drop doneLen doneForward,
              pcSuffixSections = drop secLen allSecs
            }
        | (sec, cKey, sHash, baseId, stAt, doneLen, secLen) <- allRecords
        ]
   in (finalClosed, checkpoints)
  where
    skipLeading [] st flows acc = (st, flows, acc, False)
    skipLeading (cp : more) st flows acc =
      case findSectionBoundary (pcSection cp) flows of
        Nothing -> (st, flows, acc, False)
        Just restAtSec ->
          let baseId = fromMaybe 0 (listToMaybe (concatMap flowSlotIds restAtSec))
              cKey = computeCarryKey (pcStartState cp) baseId
              sHash = computeSuffixHash restAtSec baseId
              prefixDoneCount = length (pcPrefixPages cp)
              prefixSecCount = length (pcPrefixSections cp)
              stCandidate =
                (pcStartState cp)
                  { sDone = reverse (pcPrefixPages cp),
                    sSections = pcPrefixSections cp,
                    sPageShortfall = sPageShortfall initSt
                  }
           in if cKey == pcCarryKey cp && baseId == pcBaseId cp && sPage stCandidate == pcStartPage cp
                then
                  let rec = (pcSection cp, cKey, sHash, baseId, (pcStartState cp) {sPage = pcStartPage cp, sPageShortfall = sPageShortfall initSt}, prefixDoneCount, prefixSecCount)
                   in if sHash == pcSuffixHash cp
                        then
                          let fullDone = reverse (pcPrefixPages cp <> pcSuffixPages cp)
                              fullSecs = pcPrefixSections cp <> pcSuffixSections cp
                           in (stCandidate {sDone = fullDone, sSections = fullSecs, sUnmet = []}, [], rec : acc, True)
                        else skipLeading more stCandidate restAtSec (rec : acc)
                else (st, flows, acc, False)

    findSectionBoundary target = \case
      [] -> Nothing
      allF@(FSection (OfSection s) _ : _) | s == target -> Just allF
      (_ : fs) -> findSectionBoundary target fs

    go _ st [] acc = (closeFn env st, acc)
    go prevMap st allF@(f : rest) acc = case f of
      FSection (OfSection sec) _
        | not (null (sDone st)) && null (sDeferred st) ->
            let baseId = fromMaybe 0 (listToMaybe (concatMap flowSlotIds allF))
                cKey = computeCarryKey st baseId
                sHash = computeSuffixHash allF baseId
             in case Map.lookup sec prevMap of
                  Just cp
                    | pcCarryKey cp == cKey && pcSuffixHash cp == sHash ->
                        let deltaPage = sPage st - pcStartPage cp
                            deltaId = baseId - pcBaseId cp
                            shiftedPages = map (shiftPageOut deltaPage deltaId) (pcSuffixPages cp)
                            shiftedSecs = [(s, p + deltaPage) | (s, p) <- pcSuffixSections cp]
                            doneSt =
                              st
                                { sDone = reverse shiftedPages <> sDone st,
                                  sSections = sSections st <> shiftedSecs,
                                  sPage = case reverse shiftedPages of
                                    (lastP : _) -> poNumber lastP
                                    [] -> sPage st,
                                  sUnmet = []
                                }
                            rec = (sec, cKey, sHash, baseId, st, length (sDone st), length (sSections st))
                         in (doneSt, rec : acc)
                  _ ->
                    let rec = (sec, cKey, sHash, baseId, st, length (sDone st), length (sSections st))
                        st' = stepFn env {envCapacity = sCapacity st} st f rest
                     in go prevMap st' rest (rec : acc)
      _ ->
        let st' = stepFn env {envCapacity = sCapacity st} st f rest
         in go prevMap st' rest acc

-- | Shift page numbers and slot IDs in a cached 'PageOut'.
shiftPageOut :: Int -> Int -> PageOut -> PageOut
shiftPageOut dp di po =
  po
    { poNumber = poNumber po + dp,
      poSlots = [(pos, shiftSlotted di sl) | (pos, sl) <- poSlots po],
      poTables = [ts {tsTable = tsTable ts + di} | ts <- poTables po],
      poRules = [pr {prId = prId pr + di} | pr <- poRules po],
      poBoxes = [bs {bsBox = bsBox bs + di} | bs <- poBoxes po]
    }

shiftSlotted :: Int -> Slotted -> Slotted
shiftSlotted di = \case
  SLine i -> SLine (i + di)
  SFigure i -> SFigure (i + di)
  SWrapped i -> SWrapped (i + di)
  SPageFigure i -> SPageFigure (i + di)
  SHeading i n -> SHeading (i + di) n
  SCode i c g -> SCode (i + di) c g

computeCarryKey :: St -> Int -> ByteString
computeCarryKey st baseId = sha256 (BL.toStrict (runPut (putCarryState st baseId)))

computeSuffixHash :: [Flow] -> Int -> ByteString
computeSuffixHash flows baseId = sha256 (BL.toStrict (runPut (putList (putFlowRel baseId) flows)))

putCarryState :: St -> Int -> Put
putCarryState st baseId = do
  putBool (even (sPage st))
  putInt (sColumn st)
  putInt (sUsed st)
  putInt (sNoteLines st)
  putList (putPair putInt (putSlottedRel baseId)) (sSlots st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (sNotes st)
  putList putText (sLabels st)
  putList putSrcSpan (sMarks st)
  putList (putTableSegRel baseId) (sTables st)
  putList (putFlowRel baseId) (sDeferred st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (sPendingNotes st)
  putList putPending (sBreaks st)
  putColumnSet (sSet st)
  putColumnSet (sOuter st)
  putInt (sReserved st)
  putList (putPlacedRuleRel baseId) (sRules st)
  putMaybe (\(i, rg, rs, g) -> putInt (i - baseId) >> putRuleGrid rg >> putRuleSide rs >> putInt g) (sJoin st)
  putMaybe (putPair putSrcSpan putInt) (sNeed st)
  putMaybe (\(p, c) -> putInt (p - sPage st) >> putInt c) (sNeedAt st)
  putList (putPair putInt putInt) (sSpaces st)
  putInt (sAdjust st)
  putList (putUnmetRel baseId) (sUnmet st)
  putList (\(u, p, c, n, (k, b)) -> putUnmetRel baseId u >> putInt (p - sPage st) >> putInt c >> putInt n >> putInt k >> putBool b) (sNoBreak st)
  putList (putPair putSrcSpan putInt) (sBlank st)
  putInt (sBeforeSwitch st)
  putBool (sSeen st)
  putBool (sLastDeferred st)
  putBool (sHeadingOnly st)
  putMaybe (\ba -> putInt (baId ba - baseId) >> putInt (baBefore ba) >> putInt (baAfter ba) >> putInt (baStart ba) >> putBool (baTop ba)) (sBox st)
  putList (putBoxSegRel baseId) (sBoxes st)
  putInt (sSetAdjust st)
  putInt (sCapacity st)
  putMaybe putInt (sNextCapacity st)
  putList (putPair putInt putInt) [(p - sPage st, d) | (p, d) <- Map.toAscList (sPageShortfall st), p >= sPage st]

-- ------------------------------------------------------------------ Binary helpers

putBool :: Bool -> Put
putBool False = putWord8 0
putBool True = putWord8 1

getBool :: Get Bool
getBool = getWord8 >>= \case 0 -> pure False; 1 -> pure True; _ -> fail "invalid Bool"

putInt :: Int -> Put
putInt = put

getInt :: Get Int
getInt = get

putInteger :: Integer -> Put
putInteger = put

getInteger :: Get Integer
getInteger = get

putBytes :: ByteString -> Put
putBytes = put

getBytes :: Get ByteString
getBytes = get

putText :: Text -> Put
putText = putBytes . TE.encodeUtf8

getText :: Get Text
getText = TE.decodeUtf8 <$> getBytes

putList :: (a -> Put) -> [a] -> Put
putList f xs = putInt (length xs) >> mapM_ f xs

getList :: Get a -> Get [a]
getList g = getInt >>= \n -> replicateM n g

putMaybe :: (a -> Put) -> Maybe a -> Put
putMaybe _ Nothing = putWord8 0
putMaybe f (Just x) = putWord8 1 >> f x

getMaybe :: Get a -> Get (Maybe a)
getMaybe g = getWord8 >>= \case 0 -> pure Nothing; 1 -> Just <$> g; _ -> fail "invalid Maybe"

putPair :: (a -> Put) -> (b -> Put) -> (a, b) -> Put
putPair fa fb (a, b) = fa a >> fb b

getPair :: Get a -> Get b -> Get (a, b)
getPair ga gb = (,) <$> ga <*> gb

putSp :: Sp -> Put
putSp (Sp n) = putInteger n

getSp :: Get Sp
getSp = Sp <$> getInteger

spanMark :: Int
spanMark = 0x5bd1e995a7c3f00d

putSrcSpan :: SrcSpan -> Put
putSrcSpan (MkSrcSpan (FileId f) s e nth m orig sn) = do
  -- PoC: a mark by which the kept units find that a value has a span written out
  putInt spanMark
  putInt f
  putInt s
  putInt e
  putInt nth
  putMade m
  putMaybe (putList putSegment) orig
  putMaybe putSourceNode sn

getSrcSpan :: Get SrcSpan
getSrcSpan =
  MkSrcSpan . FileId
    <$> (getInt *> getInt)
    <*> getInt
    <*> getInt
    <*> getInt
    <*> getMade
    <*> getMaybe (getList getSegment)
    <*> getMaybe getSourceNode

putMade :: Made -> Put
putMade = \case
  Unmade -> putWord8 0
  Borrowed sp -> putWord8 1 >> putSrcSpan sp
  Placeless sp -> putWord8 2 >> putSrcSpan sp

getMade :: Get Made
getMade =
  getWord8 >>= \case
    0 -> pure Unmade
    1 -> Borrowed <$> getSrcSpan
    2 -> Placeless <$> getSrcSpan
    _ -> fail "invalid Made"

putSegment :: Segment -> Put
putSegment (Segment k n sp) = putInt (fromEnum k) >> putInt n >> putSrcSpan sp

getSegment :: Get Segment
getSegment = Segment . toEnum <$> getInt <*> getInt <*> getSrcSpan

putSourceNode :: SourceNode -> Put
putSourceNode (SourceNode path sp) = putList (\(AnchorStep k i) -> putText k >> putInt i) path >> putSrcSpan sp

getSourceNode :: Get SourceNode
getSourceNode = SourceNode <$> getList (AnchorStep <$> getText <*> getInt) <*> getSrcSpan

putNoteId :: NoteId -> Put
putNoteId (NoteId sp i) = putSrcSpan sp >> putInt i

getNoteId :: Get NoteId
getNoteId = NoteId <$> getSrcSpan <*> getInt

putBreakKind :: BreakKind -> Put
putBreakKind = \case
  BreakPage -> putWord8 0
  BreakRecto -> putWord8 1
  BreakVerso -> putWord8 2
  BreakColumn -> putWord8 3

getBreakKind :: Get BreakKind
getBreakKind =
  getWord8 >>= \case
    0 -> pure BreakPage
    1 -> pure BreakRecto
    2 -> pure BreakVerso
    3 -> pure BreakColumn
    _ -> fail "invalid BreakKind"

putKeepParts :: KeepParts -> Put
putKeepParts = \case
  KeepColumn -> putWord8 0
  KeepPage -> putWord8 1
  KeepSpread -> putWord8 2

getKeepParts :: Get KeepParts
getKeepParts =
  getWord8 >>= \case
    0 -> pure KeepColumn
    1 -> pure KeepPage
    2 -> pure KeepSpread
    _ -> fail "invalid KeepParts"

putRuleGrid :: RuleGrid -> Put
putRuleGrid (RuleGrid p f) = putSp p >> putSp f

getRuleGrid :: Get RuleGrid
getRuleGrid = RuleGrid <$> getSp <*> getSp

putRuleSide :: RuleSide -> Put
putRuleSide (RuleSide i o w c m) = putSp i >> putSp o >> putSp w >> putBool c >> putMaybe putSp m

getRuleSide :: Get RuleSide
getRuleSide = RuleSide <$> getSp <*> getSp <*> getSp <*> getBool <*> getMaybe getSp

putCodeGeometry :: CodeGeometry -> Put
putCodeGeometry (CodeGeometry gs gp s p pad) = putSp gs >> putSp gp >> putSp s >> putSp p >> putSp pad

putColumnSet :: ColumnSet -> Put
putColumnSet = putColumnSetWith putInt

getColumnSet :: Get ColumnSet
getColumnSet = getColumnSetWith getInt

putColumnSetWith :: (a -> Put) -> ColumnSetAt a -> Put
putColumnSetWith pa (ColumnSet c m g fl) = putInt c >> putSp m >> putSp g >> pa fl

getColumnSetWith :: Get a -> Get (ColumnSetAt a)
getColumnSetWith ga = ColumnSet <$> getInt <*> getSp <*> getSp <*> ga

putPlacedRule :: PlacedRule -> Put
putPlacedRule = putPlacedRuleRel 0

putPlacedRuleRel :: Int -> PlacedRule -> Put
putPlacedRuleRel baseId (PlacedRule i b at) = putInt (i - baseId) >> putBool b >> putSp at

getPlacedRule :: Get PlacedRule
getPlacedRule = PlacedRule <$> getInt <*> getBool <*> getSp

putSlottedRel :: Int -> Slotted -> Put
putSlottedRel baseId = \case
  SLine i -> putWord8 0 >> putInt (i - baseId)
  SFigure i -> putWord8 1 >> putInt (i - baseId)
  SWrapped i -> putWord8 2 >> putInt (i - baseId)
  SPageFigure i -> putWord8 3 >> putInt (i - baseId)
  SHeading i n -> putWord8 4 >> putInt (i - baseId) >> putInt n
  SCode i c g -> putWord8 5 >> putInt (i - baseId) >> putInt c >> putInt g

getSlotted :: Get Slotted
getSlotted =
  getWord8 >>= \case
    0 -> SLine <$> getInt
    1 -> SFigure <$> getInt
    2 -> SWrapped <$> getInt
    3 -> SPageFigure <$> getInt
    4 -> SHeading <$> getInt <*> getInt
    5 -> SCode <$> getInt <*> getInt <*> getInt
    _ -> fail "invalid Slotted"

putTableSegRel :: Int -> TableSegment -> Put
putTableSegRel = putTableSegRelWith putInt

getTableSeg :: Get TableSegment
getTableSeg = getTableSegWith getInt

putBoxSegRel :: Int -> BoxSegment -> Put
putBoxSegRel = putBoxSegRelWith putInt

getBoxSeg :: Get BoxSegment
getBoxSeg = getBoxSegWith getInt

putTableSegRelWith :: (a -> Put) -> Int -> TableSegmentAt a -> Put
putTableSegRelWith pa baseId (TableSegment t f h l) = putInt (t - baseId) >> pa f >> putMaybe pa h >> pa l

getTableSegWith :: Get a -> Get (TableSegmentAt a)
getTableSegWith ga = TableSegment <$> getInt <*> ga <*> getMaybe ga <*> ga

putBoxSegRelWith :: (a -> Put) -> Int -> BoxSegmentAt a -> Put
putBoxSegRelWith pa baseId (BoxSegment b f l) = putInt (b - baseId) >> pa f >> pa l

getBoxSegWith :: Get a -> Get (BoxSegmentAt a)
getBoxSegWith ga = BoxSegment <$> getInt <*> ga <*> ga

putAdjustLimit :: AdjustLimit -> Put
putAdjustLimit = \case
  AdjustNoRoom -> putWord8 0
  AdjustLinesPlaced -> putWord8 1
  AdjustOneLine -> putWord8 2

getAdjustLimit :: Get AdjustLimit
getAdjustLimit =
  getWord8 >>= \case
    0 -> pure AdjustNoRoom
    1 -> pure AdjustLinesPlaced
    2 -> pure AdjustOneLine
    _ -> fail "invalid AdjustLimit"

putPart :: Part -> Put
putPart FirstPart = putWord8 0
putPart LastPart = putWord8 1

getPart :: Get Part
getPart = getWord8 >>= \case 0 -> pure FirstPart; 1 -> pure LastPart; _ -> fail "invalid Part"

putUnmetRel :: Int -> Unmet -> Put
putUnmetRel baseId = \case
  SplitBookPart sp t kp -> putWord8 0 >> putSrcSpan sp >> putText t >> putKeepParts kp
  UnmetNoBreak sp -> putWord8 1 >> putSrcSpan sp
  UnmetNeedLines sp n -> putWord8 2 >> putSrcSpan sp >> putInt n
  UnmetAdjust sp n al -> putWord8 3 >> putSrcSpan sp >> putInt n >> putAdjustLimit al
  DroppedBlank sp -> putWord8 4 >> putSrcSpan sp
  TallHeading i n r -> putWord8 5 >> putInt (i - baseId) >> putInt n >> putInt r
  TallHeadingExtent i a b -> putWord8 6 >> putInt (i - baseId) >> putSp a >> putSp b
  UnmetKeepNext sp -> putWord8 7 >> putSrcSpan sp
  UnplaceableFootnote nid n -> putWord8 8 >> putNoteId nid >> putInt n
  UnplaceablePrefix sp n -> putWord8 9 >> putSrcSpan sp >> putInt n
  SplitKept i -> putWord8 10 >> putInt (i - baseId)
  UnplacedBlock i -> putWord8 11 >> putInt (i - baseId)
  UnkeptTableRows i -> putWord8 12 >> putInt (i - baseId)
  ShortPart p i a b -> putWord8 13 >> putPart p >> putInt (i - baseId) >> putInt a >> putInt b
  ShortCodePart i -> putWord8 14 >> putInt (i - baseId)

getUnmet :: Get Unmet
getUnmet =
  getWord8 >>= \case
    0 -> SplitBookPart <$> getSrcSpan <*> getText <*> getKeepParts
    1 -> UnmetNoBreak <$> getSrcSpan
    2 -> UnmetNeedLines <$> getSrcSpan <*> getInt
    3 -> UnmetAdjust <$> getSrcSpan <*> getInt <*> getAdjustLimit
    4 -> DroppedBlank <$> getSrcSpan
    5 -> TallHeading <$> getInt <*> getInt <*> getInt
    6 -> TallHeadingExtent <$> getInt <*> getSp <*> getSp
    7 -> UnmetKeepNext <$> getSrcSpan
    8 -> UnplaceableFootnote <$> getNoteId <*> getInt
    9 -> UnplaceablePrefix <$> getSrcSpan <*> getInt
    10 -> SplitKept <$> getInt
    11 -> UnplacedBlock <$> getInt
    12 -> UnkeptTableRows <$> getInt
    13 -> ShortPart <$> getPart <*> getInt <*> getInt <*> getInt
    14 -> ShortCodePart <$> getInt
    _ -> fail "invalid Unmet"

putPending :: Pending -> Put
putPending = \case
  PendingBreak bk -> putWord8 0 >> putBreakKind bk
  PendingStart so bk -> putWord8 1 >> putStartOf so >> putBreakKind bk

getPending :: Get Pending
getPending =
  getWord8 >>= \case
    0 -> PendingBreak <$> getBreakKind
    1 -> PendingStart <$> getStartOf <*> getBreakKind
    _ -> fail "invalid Pending"

putStartOf :: StartOf -> Put
putStartOf = \case
  OfSection i -> putWord8 0 >> putInt i
  OfParagraph sp -> putWord8 1 >> putSrcSpan sp

getStartOf :: Get StartOf
getStartOf =
  getWord8 >>= \case
    0 -> OfSection <$> getInt
    1 -> OfParagraph <$> getSrcSpan
    _ -> fail "invalid StartOf"

putKeep :: Keep -> Put
putKeep (Keep f l a) = putInt f >> putInt l >> putBool a

putLineBoxRel :: Int -> LineBox -> Put
putLineBoxRel baseId (LineBox i ns ls ms oh) = do
  putInt (i - baseId)
  putList (\(NoteBody nid k) -> putNoteId nid >> putInt k) ns
  putList putText ls
  putList putSrcSpan ms
  putSp oh

putFlowRel :: Int -> Flow -> Put
putFlowRel = putFlowRelWith putInt

putRuledBodyRelWith :: (a -> Put) -> Int -> RuledBodyAt a -> Put
putRuledBodyRelWith pa baseId = \case
  RuledLines k ls -> putWord8 0 >> putKeep k >> putList (putLineBoxRel baseId) ls
  RuledHeading r sp ls -> putWord8 1 >> putBool r >> pa sp >> putList (putLineBoxRel baseId) ls

putFlowRelWith :: (a -> Put) -> Int -> FlowAt a -> Put
putFlowRelWith pa baseId = \case
  FBookPart kp sp t ids body -> putWord8 0 >> putKeepParts kp >> putSrcSpan sp >> putText t >> putList (putInt . subtract baseId) ids >> putList (putFlowRelWith pa baseId) body
  FParagraph k ls -> putWord8 1 >> putKeep k >> putList (putLineBoxRel baseId) ls
  FStanza k vss -> putWord8 2 >> putKeep k >> putList (putList (putLineBoxRel baseId)) vss
  FHeading l r sp ls -> putWord8 3 >> putInt l >> putBool r >> pa sp >> putList (putLineBoxRel baseId) ls
  FDefTerm ls -> putWord8 4 >> putList (putLineBoxRel baseId) ls
  FFigure i ls lbs ms -> putWord8 5 >> putInt (i - baseId) >> pa ls >> putList putText lbs >> putList putSrcSpan ms
  FSplitFigure ps -> putWord8 6 >> putList (putFlowRelWith pa baseId) ps
  FWrapped i ls lbs ms b -> putWord8 7 >> putInt (i - baseId) >> pa ls >> putList putText lbs >> putList putSrcSpan ms >> putList (putLineBoxRel baseId) b
  FPageFigure i lbs ms -> putWord8 8 >> putInt (i - baseId) >> putList putText lbs >> putList putSrcSpan ms
  FSpreadFigure i lbs ms -> putWord8 9 >> putInt (i - baseId) >> putList putText lbs >> putList putSrcSpan ms
  FContinued k ls -> putWord8 10 >> putKeep k >> putList (putLineBoxRel baseId) ls
  FTable i sb hdr rows caption' cb -> putWord8 11 >> putInt (i - baseId) >> pa sb >> putList (putLineBoxRel baseId) hdr >> putList (putList (putLineBoxRel baseId)) rows >> putList (putLineBoxRel baseId) caption' >> putBool cb
  FSpace n -> putWord8 12 >> pa n
  FBreak bk -> putWord8 13 >> putBreakKind bk
  FSection so bk -> putWord8 14 >> putStartOf so >> putBreakKind bk
  FKeepNext sp n -> putWord8 15 >> putSrcSpan sp >> putInt n
  FCode cg c f k ct rs -> putWord8 16 >> putCodeGeometry cg >> pa c >> putInt f >> putKeep k >> putBool ct >> putList (putLineBoxRel baseId) rs
  FRuled i b a j g no body -> putWord8 17 >> putInt (i - baseId) >> putMaybe putRuleSide b >> putMaybe putRuleSide a >> putBool j >> putRuleGrid g >> putSp no >> putRuledBodyRelWith pa baseId body
  FBoxed i b a body -> putWord8 18 >> putInt (i - baseId) >> pa b >> pa a >> putList (putFlowRelWith pa baseId) body
  FSwitchColumns cs -> putWord8 19 >> putColumnSetWith pa cs
  FRestoreColumns -> putWord8 20
  FSetColumns b cs -> putWord8 21 >> putBool b >> putColumnSetWith pa cs
  FNoBreak sp -> putWord8 22 >> putSrcSpan sp
  FNoBreakLines sp n -> putWord8 23 >> putSrcSpan sp >> putInt n
  FNeedLines sp n -> putWord8 24 >> putSrcSpan sp >> putInt n
  FAdjustLines sp n -> putWord8 25 >> putSrcSpan sp >> putInt n
  FMaster n -> putWord8 26 >> putInt n
  FBlank sp n -> putWord8 27 >> putSrcSpan sp >> putInt n

putPageOut :: PageOut -> Put
putPageOut = putPageOutWith putInt

getPageOut :: Get PageOut
getPageOut = getPageOutWith getInt

putPageOutWith :: (a -> Put) -> PageOutAt a -> Put
putPageOutWith pa (PageOut num col blk slots fns lbs mks tbls cs rls lns unm secs bxs) = do
  putInt num
  putInt col
  putBool blk
  putList (putPair pa (putSlottedRel 0)) slots
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) fns
  putList putText lbs
  putList putSrcSpan mks
  putList (putTableSegRelWith pa 0) tbls
  putColumnSetWith pa cs
  putList putPlacedRule rls
  pa lns
  putList (putUnmetRel 0) unm
  putList putInt secs
  putList (putBoxSegRelWith pa 0) bxs

getPageOutWith :: Get a -> Get (PageOutAt a)
getPageOutWith ga =
  PageOut
    <$> getInt
    <*> getInt
    <*> getBool
    <*> getList (getPair ga getSlotted)
    <*> getList ((,,) <$> getNoteId <*> getInt <*> getInt)
    <*> getList getText
    <*> getList getSrcSpan
    <*> getList (getTableSegWith ga)
    <*> getColumnSetWith ga
    <*> getList getPlacedRule
    <*> ga
    <*> getList getUnmet
    <*> getList getInt
    <*> getList (getBoxSegWith ga)

putSt :: St -> Put
putSt st = do
  putInt (sPage st)
  putInt (sColumn st)
  putInt (sUsed st)
  putInt (sNoteLines st)
  putList (putPair putInt (putSlottedRel 0)) (sSlots st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (sNotes st)
  putList putText (sLabels st)
  putList putSrcSpan (sMarks st)
  putList (putTableSegRel 0) (sTables st)
  putList putPageOut (sDone st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (sPendingNotes st)
  putList putPending (sBreaks st)
  putList (putPair putInt putInt) (sSections st)
  putColumnSet (sSet st)
  putColumnSet (sOuter st)
  putInt (sReserved st)
  putList putPlacedRule (sRules st)
  putMaybe (\(i, rg, rs, g) -> putInt i >> putRuleGrid rg >> putRuleSide rs >> putInt g) (sJoin st)
  putMaybe (putPair putSrcSpan putInt) (sNeed st)
  putMaybe (putPair putInt putInt) (sNeedAt st)
  putList (putPair putInt putInt) (sSpaces st)
  putInt (sAdjust st)
  putList (putUnmetRel 0) (sUnmet st)
  putList (\(u, p, c, n, (k, b)) -> putUnmetRel 0 u >> putInt p >> putInt c >> putInt n >> putInt k >> putBool b) (sNoBreak st)
  putList (putPair putSrcSpan putInt) (sBlank st)
  putInt (sBeforeSwitch st)
  putBool (sSeen st)
  putBool (sLastDeferred st)
  putBool (sHeadingOnly st)
  putMaybe (\ba -> putInt (baId ba) >> putInt (baBefore ba) >> putInt (baAfter ba) >> putInt (baStart ba) >> putBool (baTop ba)) (sBox st)
  putList (putBoxSegRel 0) (sBoxes st)
  putInt (sSetAdjust st)
  putInt (sCapacity st)
  putMaybe putInt (sNextCapacity st)
  putList (putPair putInt putInt) [(p - sPage st, d) | (p, d) <- Map.toAscList (sPageShortfall st), p >= sPage st]
  putMaybe (\(a, b, c) -> putInt a >> putInt b >> putInt c) (sBalanceHeight st)

getSt :: Get St
getSt = do
  pg <- getInt
  col <- getInt
  used <- getInt
  nl <- getInt
  slots <- getList (getPair getInt getSlotted)
  notes <- getList ((,,) <$> getNoteId <*> getInt <*> getInt)
  lbs <- getList getText
  mks <- getList getSrcSpan
  tbls <- getList getTableSeg
  done <- getList getPageOut
  pnotes <- getList ((,,) <$> getNoteId <*> getInt <*> getInt)
  brks <- getList getPending
  secs <- getList (getPair getInt getInt)
  set' <- getColumnSet
  outer' <- getColumnSet
  res <- getInt
  rls <- getList getPlacedRule
  jn <- getMaybe ((,,,) <$> getInt <*> getRuleGrid <*> getRuleSide <*> getInt)
  nd <- getMaybe (getPair getSrcSpan getInt)
  nda <- getMaybe (getPair getInt getInt)
  spc <- getList (getPair getInt getInt)
  adj <- getInt
  unm <- getList getUnmet
  nb <- getList ((\u p c n k b -> (u, p, c, n, (k, b))) <$> getUnmet <*> getInt <*> getInt <*> getInt <*> getInt <*> getBool)
  blk <- getList (getPair getSrcSpan getInt)
  bsw <- getInt
  seen <- getBool
  ld <- getBool
  ho <- getBool
  bx <- getMaybe (BoxAt <$> getInt <*> getInt <*> getInt <*> getInt <*> getBool)
  bxs <- getList getBoxSeg
  sadj <- getInt
  cap' <- getInt
  ncap <- getMaybe getInt
  bh <- getMaybe ((,,) <$> getInt <*> getInt <*> getInt)
  pure (St pg col used nl slots notes lbs mks tbls done [] pnotes brks secs set' outer' res rls jn nd nda spc adj unm nb blk bsw seen ld ho bx bxs sadj cap' ncap bh Map.empty Map.empty [] [])

putCheckpoint :: PaginateCheckpoint -> Put
putCheckpoint cp = do
  putInt (pcSection cp)
  putBytes (pcCarryKey cp)
  putBytes (pcSuffixHash cp)
  putInt (pcBaseId cp)
  putInt (pcStartPage cp)
  putList putPageOut (pcPrefixPages cp)
  putList (putPair putInt putInt) (pcPrefixSections cp)
  putSt (pcStartState cp)
  putList putPageOut (pcSuffixPages cp)
  putList (putPair putInt putInt) (pcSuffixSections cp)

getCheckpoint :: Get PaginateCheckpoint
getCheckpoint =
  PaginateCheckpoint
    <$> getInt
    <*> getBytes
    <*> getBytes
    <*> getInt
    <*> getInt
    <*> getList getPageOut
    <*> getList (getPair getInt getInt)
    <*> getSt
    <*> getList getPageOut
    <*> getList (getPair getInt getInt)

-- ------------------------------------------------------------------ Physical (AlignFree) cache

data PhysicalCheckpoint = PhysicalCheckpoint
  { ppcSection :: !Int,
    ppcCarryKey :: !ByteString,
    ppcSuffixHash :: !ByteString,
    ppcBaseId :: !Int,
    ppcStartPage :: !Int,
    ppcPrefixPages :: ![PageOutAt Sp],
    ppcPrefixSections :: ![(Int, Int)],
    ppcStartState :: !PhysicalState,
    ppcSuffixPages :: ![PageOutAt Sp],
    ppcSuffixSections :: ![(Int, Int)]
  }

physicalMagic :: ByteString
physicalMagic = "GOLEM_GALLEY_PAG_FREE_V6"

encodePhysicalCache :: [PhysicalCheckpoint] -> ByteString
encodePhysicalCache cps = BL.toStrict (runPut (putBytes physicalMagic >> putList putPhysicalCheckpoint cps))

decodePhysicalCache :: ByteString -> Maybe [PhysicalCheckpoint]
decodePhysicalCache bs = case runGetOrFail (getMagic >> getList getPhysicalCheckpoint) (BL.fromStrict bs) of
  Left _ -> Nothing
  Right (_, _, !cps) -> Just cps
  where
    getMagic = do
      m <- getBytes
      if m == physicalMagic then pure () else fail "bad magic"

paginatePhysicalOptCached ::
  Maybe [PhysicalCheckpoint] ->
  PageOptConfig ->
  Bool ->
  PhysicalSettings ->
  [FlowAt Sp] ->
  Either PhysicalFailure ([PageOutAt Sp], Maybe [PhysicalCheckpoint])
paginatePhysicalOptCached prevCache optCfg balance cfg flows
  | not balance && (pocMode optCfg == PageBreakGreedy || pocShortfall optCfg <= 0) = do
      checkPhysicalNotes cfg flows
      let initSt = initial cfg
          (startSt, startFlows, skippedRecords, hitEnd) = case prevCache of
            Nothing -> (initSt, flows, [], False)
            Just cps -> skipLeading cps initSt flows []
      (finalClosed, newRecords) <-
        if hitEnd
          then Right (startSt, [])
          else go (Map.fromList [(ppcSection cp, cp) | cp <- fromMaybe [] prevCache]) startSt startFlows []
      let doneForward = reverse (psDone finalClosed)
          allSecs = psSections finalClosed
          allRecords = reverse skippedRecords <> reverse newRecords
          pages = finishPhysicalCursor cfg (PhysicalCursor finalClosed)
          checkpoints =
            [ PhysicalCheckpoint
                { ppcSection = sec,
                  ppcCarryKey = cKey,
                  ppcSuffixHash = sHash,
                  ppcBaseId = baseId,
                  ppcStartPage = psPage stAt,
                  ppcPrefixPages = take doneLen doneForward,
                  ppcPrefixSections = take secLen allSecs,
                  ppcStartState = stAt {psDone = [], psSections = []},
                  ppcSuffixPages = drop doneLen doneForward,
                  ppcSuffixSections = drop secLen allSecs
                }
            | (sec, cKey, sHash, baseId, stAt, doneLen, secLen) <- allRecords
            ]
      Right (pages, Just checkpoints)
  | otherwise = do
      pages <- paginatePhysicalOpt optCfg balance cfg flows
      Right (pages, Nothing)
  where
    skipLeading [] st fs acc = (st, fs, acc, False)
    skipLeading (cp : more) st fs acc =
      case findSec (ppcSection cp) fs of
        Nothing -> (st, fs, acc, False)
        Just restAtSec ->
          let baseId = fromMaybe 0 (listToMaybe (concatMap flowSlotIds restAtSec))
              cKey = computePhysicalCarryKey cfg (ppcStartState cp) baseId
              sHash = computePhysicalSuffixHash restAtSec baseId
              prefixDoneCount = length (ppcPrefixPages cp)
              prefixSecCount = length (ppcPrefixSections cp)
              stCandidate =
                (ppcStartState cp)
                  { psDone = reverse (ppcPrefixPages cp),
                    psSections = ppcPrefixSections cp
                  }
           in if cKey == ppcCarryKey cp && baseId == ppcBaseId cp && psPage stCandidate == ppcStartPage cp
                then
                  let rec = (ppcSection cp, cKey, sHash, baseId, (ppcStartState cp) {psPage = ppcStartPage cp}, prefixDoneCount, prefixSecCount)
                   in if sHash == ppcSuffixHash cp
                        then
                          let fullDone = reverse (ppcPrefixPages cp <> ppcSuffixPages cp)
                              fullSecs = ppcPrefixSections cp <> ppcSuffixSections cp
                           in (stCandidate {psDone = fullDone, psSections = fullSecs, psUnmet = []}, [], rec : acc, True)
                        else skipLeading more stCandidate restAtSec (rec : acc)
                else (st, fs, acc, False)

    findSec target = \case
      [] -> Nothing
      allF@(FSection (OfSection s) _ : _) | s == target -> Just allF
      (_ : fs) -> findSec target fs

    go _ st [] acc = Right (st, acc)
    go prevMap st allF@(f : rest) acc = case f of
      FSection (OfSection sec) _
        | not (null (psDone st)) && null (psDeferred st) -> do
            let baseId = fromMaybe 0 (listToMaybe (concatMap flowSlotIds allF))
                cKey = computePhysicalCarryKey cfg st baseId
                sHash = computePhysicalSuffixHash allF baseId
            case Map.lookup sec prevMap of
              Just cp
                | ppcCarryKey cp == cKey && ppcSuffixHash cp == sHash ->
                    let deltaPage = psPage st - ppcStartPage cp
                        deltaId = baseId - ppcBaseId cp
                        shiftedPages = map (shiftPageOutSp deltaPage deltaId) (ppcSuffixPages cp)
                        shiftedSecs = [(s, p + deltaPage) | (s, p) <- ppcSuffixSections cp]
                        doneSt =
                          st
                            { psDone = reverse shiftedPages <> psDone st,
                              psSections = psSections st <> shiftedSecs,
                              psPage = case reverse shiftedPages of
                                (lastP : _) -> poNumber lastP
                                [] -> psPage st,
                              psUnmet = []
                            }
                        rec = (sec, cKey, sHash, baseId, st, length (psDone st), length (psSections st))
                     in Right (doneSt, rec : acc)
              _ -> do
                let rec = (sec, cKey, sHash, baseId, st, length (psDone st), length (psSections st))
                st' <- placeNext cfg st f rest
                go prevMap st' rest (rec : acc)
      _ -> do
        st' <- placeNext cfg st f rest
        go prevMap st' rest acc

shiftPageOutSp :: Int -> Int -> PageOutAt Sp -> PageOutAt Sp
shiftPageOutSp dp di po =
  po
    { poNumber = poNumber po + dp,
      poSlots = [(pos, shiftSlotted di sl) | (pos, sl) <- poSlots po],
      poTables = [ts {tsTable = tsTable ts + di} | ts <- poTables po],
      poRules = [pr {prId = prId pr + di} | pr <- poRules po],
      poBoxes = [bs {bsBox = bsBox bs + di} | bs <- poBoxes po]
    }

computePhysicalCarryKey :: PhysicalSettings -> PhysicalState -> Int -> ByteString
computePhysicalCarryKey cfg st baseId = sha256 . BL.toStrict . runPut $ do
  putSp (physicalPagePitch cfg)
  putSp (physicalFontSize cfg)
  putSp (physicalCapacity cfg)
  putSp (physicalMaxCapacity cfg)
  putSp (physicalSeparator cfg)
  putColumnSetWith putSp (physicalColumns cfg)
  putBool (even (psPage st))
  putInt (psColumn st)
  putColumnSetWith putSp (psSet st)
  putColumnSetWith putSp (psOuter st)
  putSp (psUsed st)
  putSp (psNotesUsed st)
  putList (putPair putSp (putSlottedRel baseId)) (psSlots st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (psNotes st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (psCarry st)
  putList (putWaitingRel baseId) (psDeferred st)
  putList putText (psLabels st)
  putList putSrcSpan (psMarks st)
  putSp (psAdjustment st)
  putList (putUnmetRel baseId) (psUnmet st)
  putSp (psPendingSpace st)
  putBool (psBlankActive st)
  putList putSrcSpan (psBlankSpans st)
  putList (putTableSegRelWith putSp baseId) (psTables st)
  putList (putBoxSegRelWith putSp baseId) (psBoxes st)
  putList (putPlacedRuleRel baseId) (psRules st)
  putMaybe (putPendingRuleRel baseId) (psJoin st)
  putList (\(u, p, c, n, k, b) -> putUnmetRel baseId u >> putInt (p - psPage st) >> putInt c >> putInt n >> putInt k >> putBool b) (psWaits st)
  putSp (psReserved st)
  putSp (psSetAdjustment st)
  putSp (psCapacity st)
  putMaybe putSp (psNextCapacity st)

computePhysicalSuffixHash :: [FlowAt Sp] -> Int -> ByteString
computePhysicalSuffixHash flows baseId = sha256 (BL.toStrict (runPut (putList (putFlowRelWith putSp baseId) flows)))

putPendingRuleRel :: Int -> PendingRule -> Put
putPendingRuleRel baseId (PendingRule i side base pitch face) =
  putInt (i - baseId) >> putRuleSide side >> putSp base >> putSp pitch >> putSp face

getPendingRule :: Get PendingRule
getPendingRule = PendingRule <$> getInt <*> getRuleSide <*> getSp <*> getSp <*> getSp

putWaitingRel :: Int -> Waiting -> Put
putWaitingRel baseId = \case
  WaitingFigure i s lbs mks -> putWord8 0 >> putInt (i - baseId) >> putSp s >> putList putText lbs >> putList putSrcSpan mks
  WaitingTurned i lbs mks -> putWord8 1 >> putInt (i - baseId) >> putList putText lbs >> putList putSrcSpan mks
  WaitingSpread i lbs mks -> putWord8 2 >> putInt (i - baseId) >> putList putText lbs >> putList putSrcSpan mks
  WaitingSplit ws -> putWord8 3 >> putList (putWaitingRel baseId) ws

getWaiting :: Get Waiting
getWaiting =
  getWord8 >>= \case
    0 -> WaitingFigure <$> getInt <*> getSp <*> getList getText <*> getList getSrcSpan
    1 -> WaitingTurned <$> getInt <*> getList getText <*> getList getSrcSpan
    2 -> WaitingSpread <$> getInt <*> getList getText <*> getList getSrcSpan
    3 -> WaitingSplit <$> getList getWaiting
    _ -> fail "invalid Waiting"

putPhysicalState :: PhysicalState -> Put
putPhysicalState st = do
  putInt (psPage st)
  putInt (psColumn st)
  putColumnSetWith putSp (psSet st)
  putColumnSetWith putSp (psOuter st)
  putSp (psUsed st)
  putSp (psNotesUsed st)
  putList (putPair putSp (putSlottedRel 0)) (psSlots st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (psNotes st)
  putList (\(nid, a, b) -> putNoteId nid >> putInt a >> putInt b) (psCarry st)
  putList (putWaitingRel 0) (psDeferred st)
  putList putText (psLabels st)
  putList putSrcSpan (psMarks st)
  putList (putPageOutWith putSp) (psDone st)
  putSp (psAdjustment st)
  putList (putUnmetRel 0) (psUnmet st)
  putSp (psPendingSpace st)
  putBool (psBlankActive st)
  putList putSrcSpan (psBlankSpans st)
  putList (putTableSegRelWith putSp 0) (psTables st)
  putList (putBoxSegRelWith putSp 0) (psBoxes st)
  putList (putPlacedRuleRel 0) (psRules st)
  putMaybe (putPendingRuleRel 0) (psJoin st)
  putList (\(u, p, c, n, k, b) -> putUnmetRel 0 u >> putInt p >> putInt c >> putInt n >> putInt k >> putBool b) (psWaits st)
  putList (putPair putInt putInt) (psSections st)
  putSp (psReserved st)
  putSp (psSetAdjustment st)
  putSp (psCapacity st)
  putMaybe putSp (psNextCapacity st)
  putMaybe (\(p, s1, s2) -> putInt p >> putSp s1 >> putSp s2) (psBalanceHeight st)

getPhysicalState :: Get PhysicalState
getPhysicalState = do
  pg <- getInt
  col <- getInt
  set' <- getColumnSetWith getSp
  outer' <- getColumnSetWith getSp
  used <- getSp
  nused <- getSp
  slots <- getList (getPair getSp getSlotted)
  notes <- getList ((,,) <$> getNoteId <*> getInt <*> getInt)
  carry <- getList ((,,) <$> getNoteId <*> getInt <*> getInt)
  def <- getList getWaiting
  lbs <- getList getText
  mks <- getList getSrcSpan
  done <- getList (getPageOutWith getSp)
  adj <- getSp
  unm <- getList getUnmet
  pspc <- getSp
  blk <- getBool
  bsp <- getList getSrcSpan
  tbls <- getList (getTableSegWith getSp)
  bxs <- getList (getBoxSegWith getSp)
  rls <- getList getPlacedRule
  jn <- getMaybe getPendingRule
  wts <- getList ((,,,,,) <$> getUnmet <*> getInt <*> getInt <*> getInt <*> getInt <*> getBool)
  secs <- getList (getPair getInt getInt)
  res <- getSp
  sadj <- getSp
  cap' <- getSp
  ncap <- getMaybe getSp
  bh <- getMaybe ((,,) <$> getInt <*> getSp <*> getSp)
  pure (PhysicalState pg col set' outer' used nused slots notes carry def lbs mks done adj unm pspc blk bsp tbls bxs rls jn wts secs res sadj cap' ncap bh Map.empty Map.empty [] [])

putPhysicalCheckpoint :: PhysicalCheckpoint -> Put
putPhysicalCheckpoint cp = do
  putInt (ppcSection cp)
  putBytes (ppcCarryKey cp)
  putBytes (ppcSuffixHash cp)
  putInt (ppcBaseId cp)
  putInt (ppcStartPage cp)
  putList (putPageOutWith putSp) (ppcPrefixPages cp)
  putList (putPair putInt putInt) (ppcPrefixSections cp)
  putPhysicalState (ppcStartState cp)
  putList (putPageOutWith putSp) (ppcSuffixPages cp)
  putList (putPair putInt putInt) (ppcSuffixSections cp)

getPhysicalCheckpoint :: Get PhysicalCheckpoint
getPhysicalCheckpoint =
  PhysicalCheckpoint
    <$> getInt
    <*> getBytes
    <*> getBytes
    <*> getInt
    <*> getInt
    <*> getList (getPageOutWith getSp)
    <*> getList (getPair getInt getInt)
    <*> getPhysicalState
    <*> getList (getPageOutWith getSp)
    <*> getList (getPair getInt getInt)
