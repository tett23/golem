{- | Tests for root ADR 0765: placing a run of lines at once gives the state
that placing them one by one gives.
-}
module PutLinesSpec (putLinesTests) where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Golem.Layout.Paginate
import Golem.Layout.Paginate.State qualified as State
import Golem.Project.Style.Types (KeepParts (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import PaginateFixtures (breakingBefore, noAvoid)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

putLinesTests :: TestTree
putLinesTests =
  testGroup
    "placing lines at once (root ADR 0765)"
    [ testProperty "root ADR 0765 I1: putLinesKeeping matches foldl putLineKeeping" $ property $ do
        start@(capacity, sep, _, _, _) <- forAll genStart
        reserve <- forAll (Gen.int (Range.linear 0 4))
        ls <- forAll genLines
        let env = envOf capacity sep
        fields (State.putLinesKeeping env reserve (stateAt start env) ls) === fields (foldl' (legacyPutLineKeeping env reserve) (stateAt start env) ls),
      testProperty "root ADR 0765 I2: putLinesTake matches take and drop" $ property $ do
        start@(capacity, sep, _, _, _) <- forAll genStart
        ls <- forAll genLines
        k <- forAll (Gen.int (Range.linear (-1) (length ls + 1)))
        let env = envOf capacity sep
            (taken, rest) = State.putLinesTake env k (stateAt start env) ls
        (fields taken, rest) === (fields (foldl' (legacyPutLineKeeping env 0) (stateAt start env) (take k ls)), drop k ls),
      testProperty "root ADR 0765 I3: putLinesReserveFrom matches ruled lines fold" $ property $ do
        start@(capacity, sep, _, _, _) <- forAll genStart
        k2 <- forAll (Gen.element [0, 2])
        ls <- forAll genLines
        let env = envOf capacity sep
        fields (State.putLinesReserveFrom env (length ls - 1 + k2) (stateAt start env) ls)
          === fields (foldl' (\s' (j, l) -> legacyPutLineKeeping env (length ls - 1 - j + k2) s' l) (stateAt start env) (zip [0 ..] ls)),
      testCase "root ADR 0765 I1, I2, I3: no line gives the state back" $ do
        let env = envOf 10 1
            st = State.initialState env
        fields (State.putLines env st []) @?= fields st
        fields (fst (State.putLinesTake env 2 st [])) @?= fields st
        fields (State.putLinesReserveFrom env 3 st []) @?= fields st
        State.sHeadingOnly (State.putLines env st {State.sHeadingOnly = True} []) @?= True,
      testCase "root ADR 0765 I4, I5: note separator edge cases" $ do
        let env = envOf 3 1
            st = State.initialState env
            full = st {State.sUsed = 3}
            note = NoteBody (NoteId (spanAt 0) 1) 2
            noteLine = LineBox 0 [note] [] [] 0
            plain = LineBox 1 [] ["a"] [spanAt 1] 0
        -- I4: a line without notes leaves the notes as they are, whatever the reserve
        mapM_
          ( \r -> do
              let placed = State.putLinesKeeping env r st [plain]
              (State.sNoteLines placed, State.sNotes placed, State.sPendingNotes placed) @?= (0, [], [])
          )
          [0, 2]
        -- I5: no room for a note: the separator only with no reserve
        let kept = State.putLinesKeeping env 1 full [noteLine]
            unkept = State.putLinesKeeping env 0 full [noteLine]
        (State.sNoteLines kept, State.sPendingNotes kept) @?= (0, [(NoteId (spanAt 0) 1, 0, 2)])
        (State.sNoteLines unkept, State.sPendingNotes unkept) @?= (1, [(NoteId (spanAt 0) 1, 0, 2)])
        fields kept @?= fields (legacyPutLineKeeping env 1 full noteLine)
        fields unkept @?= fields (legacyPutLineKeeping env 0 full noteLine)
        fields (State.putLineKeeping env 1 full noteLine) @?= fields kept
    ]

{- | 'State.putLineKeeping' as it was before root ADR 0765 (main at
312e6ac32), the model the placing of runs of lines is checked against.
-}
legacyPutLineKeeping :: State.Env -> Int -> State.St -> LineBox -> State.St
legacyPutLineKeeping env reserve st l =
  let noteLines = sum (map nbLines (lbNotes l))
      sep = if State.sNoteLines st == 0 && noteLines > 0 then State.envSeparator env else 0
      room = State.cap env st - State.sUsed st - 1 - reserve - State.sNoteLines st - sep
      (shown, pending) = legacySplitNotes room (lbNotes l)
   in st
        { State.sSlots = (State.sUsed st, SLine (lbId l)) : State.sSlots st,
          State.sUsed = State.sUsed st + 1,
          State.sNoteLines = State.sNoteLines st + (if null shown && reserve > 0 then 0 else sep) + sum [c | (_, _, c) <- shown],
          State.sNotes = reverse shown <> State.sNotes st,
          State.sPendingNotes = reverse pending <> State.sPendingNotes st,
          State.sLabels = reverse (lbLabels l) <> State.sLabels st,
          State.sMarks = reverse (lbMarks l) <> State.sMarks st,
          State.sHeadingOnly = False
        }

legacySplitNotes :: Int -> [NoteBody] -> ([(NoteId, Int, Int)], [(NoteId, Int, Int)])
legacySplitNotes _ [] = ([], [])
legacySplitNotes r (NoteBody i len : rest)
  | len <= r = let (a, b) = legacySplitNotes (r - len) rest in ((i, 0, len) : a, b)
  | r > 0 = ([(i, 0, r)], (i, r, len - r) : [(j, 0, m) | NoteBody j m <- rest])
  | otherwise = ([], (i, 0, len) : [(j, 0, m) | NoteBody j m <- rest])

-- | The fields that placing a line changes, and those it must keep.
fields :: State.St -> ([(Int, Slotted)], Int, Int, [(NoteId, Int, Int)], [(NoteId, Int, Int)], [T.Text], [SrcSpan], Bool, (Int, Int, Int))
fields st = (State.sSlots st, State.sUsed st, State.sNoteLines st, State.sNotes st, State.sPendingNotes st, State.sLabels st, State.sMarks st, State.sHeadingOnly st, (State.sPage st, State.sColumn st, State.sCapacity st))

envOf :: Int -> Int -> State.Env
envOf capacity sep = State.Env maxBound sep (ColumnSet 1 0 0 0) KeepColumn Nothing capacity Set.empty noAvoid Map.empty breakingBefore

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 0) i (i + 1)

-- | A column of a capacity, a separator of notes, and the lines and notes already placed in it.
genStart :: Gen (Int, Int, Int, Int, Bool)
genStart = do
  capacity <- Gen.int (Range.linear 1 12)
  sep <- Gen.int (Range.linear 0 2)
  used <- Gen.int (Range.linear 0 capacity)
  noteLines <- Gen.int (Range.linear 0 3)
  headingOnly <- Gen.bool
  pure (capacity, sep, used, noteLines, headingOnly)

-- | The state of a start.
stateAt :: (Int, Int, Int, Int, Bool) -> State.Env -> State.St
stateAt (_, _, used, noteLines, headingOnly) env = (State.initialState env) {State.sUsed = used, State.sNoteLines = noteLines, State.sHeadingOnly = headingOnly}

genLines :: Gen [LineBox]
genLines = Gen.list (Range.linear 0 8) genLine
  where
    genLine = do
      i <- Gen.int (Range.linear 0 100)
      notes <- Gen.list (Range.linear 0 2) (NoteBody <$> (NoteId . spanAt <$> Gen.int (Range.linear 0 50) <*> Gen.int (Range.linear 0 5)) <*> Gen.int (Range.linear 0 4))
      labels <- Gen.list (Range.linear 0 2) (T.pack . show <$> Gen.int (Range.linear 0 9))
      marks <- Gen.list (Range.linear 0 2) (spanAt <$> Gen.int (Range.linear 0 50))
      pure (LineBox i notes labels marks 0)
