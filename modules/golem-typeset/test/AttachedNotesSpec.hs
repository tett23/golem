{- | What the marks of a line bring with them, the notes in the bodies of
notes with them, and the footnotes of it on the pages (root ADR 0875): every
small tree of notes, against every small column.
-}
module AttachedNotesSpec (attachedNotesTests) where

import Control.Monad (forM_)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Layout.Japanese (composeInlines, defaultComposeEnv)
import Golem.Layout.KnuthPlass (AdjustOrder (..), Line (..))
import Golem.Layout.Paginate
import Golem.Syntax (FileId (..), SrcSpan, mkSpan, spanStart)
import Golem.Typeset.Flow.Notes
import Golem.Typeset.Flow.Types (PartLine (..))
import Test.Tasty
import Test.Tasty.HUnit

-- | A note in the text or in the body of a note: whether it is a sidenote, the lines of its body, and the notes in it.
data Shape = Shape !Bool !Int [Shape]
  deriving stock (Show)

-- | A note with its place in the order of the marks, from 0.
data Placed = Placed !Int !Bool !Int [Placed]

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 1) i (i + 1)

-- | The notes numbered in the order of the marks: a note, those in its body, the next one.
place :: [Shape] -> [Placed]
place = snd . go 0
  where
    go n [] = (n, [])
    go n (Shape side size inner : rest) =
      let (n', inner') = go (n + 1) inner
          (n'', rest') = go n' rest
       in (n'', Placed n side size inner' : rest')

preorder :: [Placed] -> [(Int, Bool, Int)]
preorder = concatMap (\(Placed n side size inner) -> (n, side, size) : preorder inner)

-- | A note as an inline, an index mark at the end of its body: its lines are the length of the first text of the body.
inlineOf :: Placed -> Inline
inlineOf (Placed n side size inner) =
  (if side then Sidenote else Note) (spanAt n) (n + 1) Nothing [Block (spanAt n) Nothing Nothing (Paragraph Nothing (Text (spanAt n) (T.replicate size "字") : map inlineOf inner <> [ChannelItem (spanAt (100 + n)) (ChannelItemData "x" Nothing Nothing [])]))]

-- | The bodies set as many lines as the first text of the body has characters.
bodies :: NoteBodies
bodies =
  NoteBodies
    { nbFootnote = Just (\_ _ -> linesOf),
      nbSidenote = \_ _ body -> map (PartLine 0 0) (linesOf body),
      nbAnchors = snd . composeInlines (defaultComposeEnv 10) . concat
    }
  where
    linesOf body = replicate (sum (take 1 [T.length t | Text _ t <- concat body])) (Line [] 0 0 0 (0, 0) 0 (0, 0) Nothing AdjustUniform)

-- | What the marks of a text bring: a character before each note, each note after the character.
attachedOf :: [Placed] -> [(Int, Attached)]
attachedOf notes = attachedTo bodies (snd (composeInlines (defaultComposeEnv 10) (concat [[Text (spanAt 99) "甲", inlineOf note] | note <- notes])))

-- | Every footnote of up to 3 lines with up to two of up to 2 lines in it, and one of these with one more in it.
outers :: [Shape]
outers = [Shape False size inner | size <- [1 .. 3], inner <- [] : [[Shape False a []] | a <- [1, 2]] <> [[Shape False a [], Shape False b []] | a <- [1, 2], b <- [1, 2]] <> [[Shape False a [Shape False b []]] | a <- [1, 2], b <- [1, 2]]]

attachedNotesTests :: TestTree
attachedNotesTests =
  testGroup
    "the notes in the bodies of notes (root ADR 0875)"
    [ testCase "root ADR 0875 I1 I2: every footnote is set once and whole, in the order of the marks, for every small tree and column" $
        forM_ ([[a] | a <- outers] <> [[a, b] | a <- outers, b <- outers]) $ \shapes -> do
          let notes = place shapes
              attached = attachedNotes (attachedOf notes)
              expected = [(n, l) | (n, _, size) <- preorder notes, l <- [0 .. size - 1]]
              noteBodies = [NoteBody key (length ls) | (_, key, ls) <- attached]
          forM_ [(before, capacity) | before <- [0 .. 3], capacity <- [3 .. 7]] $ \(before, capacity) -> do
            let line i ns = LineBox i ns [] [] 0
                flow = [FParagraph (Keep 1 1 False) [line i []] | i <- [0 .. before - 1]] <> [FParagraph (Keep 1 1 False) [line before noteBodies], FParagraph (Keep 1 1 False) [line (before + 1) []]]
                pages = paginateHardPrefixes (PageBreaking 1 1) Map.empty (\_ _ _ _ -> []) Set.empty maxBound 1 (ColumnSet 1 0 0 0) capacity flow
                set = [(spanStart sp, l) | p <- pages, (NoteId sp _, from, count) <- poFootnotes p, l <- [from .. from + count - 1]]
            if set == expected then pure () else assertFailure (show (shapes, before, capacity, set)),
      testCase "root ADR 0875 I2 I3: footnotes and sidenotes in each other are in the order of the marks, at the item of the outermost mark" $
        forM_ [[Shape a 1 [Shape b 1 [Shape c 1 []], Shape d 1 []], Shape e 1 []] | a <- [False, True], b <- [False, True], c <- [False, True], d <- [False, True], e <- [False, True]] $ \shapes -> do
          let notes = place shapes
              attached = attachedOf notes
              -- the item of the first and of the second mark in the text
              items = case sort [i | (i, _, n) <- summary attached, n `elem` [0, 4]] of
                [first, second] -> [first, first, first, first, second]
                _ -> []
              summary as = [(i, False, spanStart sp) | (i, AttachedNote (NoteId sp _) _) <- as] <> [(i, True, spanStart sp) | (i, AttachedSidenote sp _) <- as]
              inOrder = [n | (_, a) <- attached, Just n <- [case a of AttachedNote (NoteId sp _) _ -> Just (spanStart sp); AttachedSidenote sp _ -> Just (spanStart sp); AttachedMark _ -> Nothing]]
          inOrder @?= [0 .. 4]
          -- the marks of the bodies, each once at the item of the outermost mark
          Map.fromList [(spanStart sp - 100, i) | (i, sp) <- attachedMarks attached] @?= Map.fromList (zip [0 ..] items)
          length (attachedMarks attached) @?= 5
          assertBool (show shapes) (and [i == items !! n && side == side' | (i, side, n) <- summary attached, (n', side', _) <- preorder notes, n == n']),
      testCase "root ADR 0875: with the notes at the end of the chapter the footnotes and what they hold are not here" $ do
        let notes = place [Shape False 1 [Shape False 1 []], Shape True 1 [Shape False 1 [], Shape True 1 []]]
            attached = attachedTo bodies {nbFootnote = Nothing} (snd (composeInlines (defaultComposeEnv 10) (map inlineOf notes)))
        length (attachedNotes attached) @?= 0
        [spanStart sp | (_, sp, _) <- attachedSidenotes attached] @?= [2, 4]
        [spanStart sp - 100 | (_, sp) <- attachedMarks attached] @?= [4, 2]
    ]
