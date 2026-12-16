{- | The neighbouring texts joined in one pass (root ADR 0617): 'mergeText'
and 'mergeLocated' against the definitions of dfa398987, copied here as
reference functions, on every small sequence of inlines (root ADR 0204).
-}
module JoinTextSpec (tests) where

import Control.Exception (ErrorCall (..), evaluate, try)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Inline (mergeText)
import Golem.Eval.File.Text (mergeLocated)
import Golem.Parser.AST qualified as A
import Golem.Syntax
import Golem.Syntax.Span (Segment (..), SegmentKind (..), textSegments, verbatimOrigins, withOrigins)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "join neighbouring texts in one pass (root ADR 0617)"
    [ testCase "root ADR 0617 I1, I4, I5: mergeText gives what the old one gives or its error, no texts in a row, tables that count the characters" $
        mapM_ irCase cases,
      testCase "root ADR 0617 I1: the third text alone ending before the first starts raises the error at the third" $ do
        r <- outcome (mergeText [Text (SrcSpan f0 1 3) "ab", Text (SrcSpan f0 0 1) "c", Text (SrcSpan f1 3 0) "d"])
        either (@?= "mkSpan: invalid range (1,0)") (assertFailure . show) r,
      testCase "root ADR 0617 I2, I4, I5: mergeLocated gives what the old one gives, no texts in a row, tables that count the characters" $
        check [show c <> ": " <> why | c <- cases, Just why <- [locatedCase (map ast c)]]
    ]

-- | Fails with the first of the failures.
check :: [String] -> Assertion
check = \case
  [] -> pure ()
  (why : _) -> assertFailure why

{- | I1, I4 and I5 of mergeText on a sequence: the result of the old one, or
the same error, after forcing the spine and the span of each element.
-}
irCase :: [(Kind, SrcSpan)] -> Assertion
irCase c = do
  let xs = map ir c
  old <- outcome (oldMergeText xs)
  new <- outcome (mergeText xs)
  case (old, new) of
    (Left a, Left b) | a == b -> pure ()
    (Right a, Right b)
      | Just why <- sameIr a b -> assertFailure (show c <> ": I1: " <> why)
      | inRow (map isIrText b) -> assertFailure (show c <> ": I4: " <> show b)
      | not (countsFit (runs (map isIrText xs)) [(s, t) | Text s t <- b]) -> assertFailure (show c <> ": I5: " <> show b)
      | otherwise -> pure ()
    _ -> assertFailure (show c <> ": I1: " <> show old <> " /= " <> show new)

-- | I2, I4 and I5 of mergeLocated on a sequence.
locatedCase :: [A.Located A.Inline] -> Maybe String
locatedCase xs
  | Just why <- sameLocated (oldMergeLocated xs) r = Just ("I2: " <> why)
  | inRow (map isAstText r) = Just ("I4: " <> show r)
  | not (countsFit (runs (map isAstText xs)) [(s, t) | A.Located s (A.Text t) <- r]) = Just ("I5: " <> show r)
  | otherwise = Nothing
  where
    r = mergeLocated xs

f0, f1 :: FileId
f0 = FileId 0
f1 = FileId 1

-- | The six kinds of element of root ADR 0617.
data Kind = Fits | Unfit | Verbatim | NotVerbatim | Empty | Other
  deriving stock (Eq, Show, Enum, Bounded)

{- | A text of a kind at a span, Nothing for an inline that is not text: a
table that fits, one that does not, none with as many bytes as the range,
none with other bytes, and the empty text.
-}
piece :: Kind -> SrcSpan -> Maybe (SrcSpan, Text)
piece k sp = case k of
  Fits -> Just (withOrigins [Segment OneToOneSegment 1 (SrcSpan f s (s + 2)), Segment NodeSegment 1 (plainSpan sp)] sp, "éb")
  Unfit -> Just (withOrigins [Segment NodeSegment 1 (plainSpan sp)] sp, "abc")
  Verbatim -> Just (sp, T.replicate (max 0 (e - s)) "v")
  NotVerbatim -> Just (sp, T.replicate (max 0 (e - s) + 1) "w")
  Empty -> Just (sp, "")
  Other -> Nothing
  where
    SrcSpan f s e = sp

ir :: (Kind, SrcSpan) -> Inline
ir (k, sp) = maybe (LineBreak sp) (uncurry Text) (piece k sp)

ast :: (Kind, SrcSpan) -> A.Located A.Inline
ast (k, sp) = maybe (A.Located sp A.HardBreak) (\(s, t) -> A.Located s (A.Text t)) (piece k sp)

isIrText :: Inline -> Bool
isIrText = \case
  Text _ _ -> True
  _ -> False

isAstText :: A.Located A.Inline -> Bool
isAstText = \case
  A.Located _ (A.Text _) -> True
  _ -> False

-- | The ranges: two files, the starts and the ends in {-1, 0, 1, 3}.
allSpans :: [SrcSpan]
allSpans = [SrcSpan f s e | f <- [f0, f1], s <- ends, e <- ends]
  where
    ends = [-1, 0, 1, 3]

{- | Fewer ranges for the sequences of length 3: a negative start, an end
before a start, the other file, and ordinary ranges.
-}
someSpans :: [SrcSpan]
someSpans = [SrcSpan f0 0 1, SrcSpan f0 1 3, SrcSpan f1 3 0, SrcSpan f0 (-1) 1]

{- | Fewer still for the sequences of length 4, to keep the time of the
suite: an ordinary range, and one of the other file that ends before
the start of the first.
-}
fewSpans :: [SrcSpan]
fewSpans = [SrcSpan f0 1 3, SrcSpan f1 3 0]

{- | Every sequence of length 0 to 4 of the six kinds, the first range made
or borrowed: with every range up to length 2, 'someSpans' at length 3
and 'fewSpans' at length 4.
-}
cases :: [[(Kind, SrcSpan)]]
cases = concatMap made (concatMap seqs [0 .. 4 :: Int])
  where
    seqs n = mapM (const [(k, sp) | k <- [minBound .. maxBound], sp <- spansAt n]) [1 .. n]
    spansAt n
      | n <= 2 = allSpans
      | n == 3 = someSpans
      | otherwise = fewSpans
    made = \case
      [] -> [[]]
      ((k, sp) : rest) -> [(k, sp) : rest, (k, sp {spanMade = Borrowed (SrcSpan f1 0 0)}) : rest]

-- | The lengths of the runs of texts, in order.
runs :: [Bool] -> [Int]
runs = \case
  [] -> []
  bs@(True : _) -> let (ts, rest) = span id bs in length ts : runs rest
  (False : rest) -> runs rest

inRow :: [Bool] -> Bool
inRow bs = or (zipWith (&&) bs (drop 1 bs))

-- | I5 at every text joined from two or more.
countsFit :: [Int] -> [(SrcSpan, Text)] -> Bool
countsFit rs ts = and [maybe True ((== T.length t) . sum . map segCount) (spanOrigins s) | (r, (s, t)) <- zip rs ts, r >= 2]

{- | The result of a join, or the message of its error, after forcing the
spine and each element, which forces its span (root ADR 0617, test design).
-}
outcome :: [Inline] -> IO (Either String [Inline])
outcome xs = do
  r <- try (evaluate (length xs) >> mapM_ evaluate xs)
  pure $ case r of
    Left (ErrorCall msg) -> Left msg
    Right () -> Right xs

{- | Equal by '==', and by the made and the table of every span of a
text ('==' does not compare them).
-}
sameIr :: [Inline] -> [Inline] -> Maybe String
sameIr a b
  | a /= b = Just (show a <> " /= " <> show b)
  | [spanMade s | Text s _ <- a] /= [spanMade s | Text s _ <- b] = Just ("made: " <> show a)
  | [isJust (spanOrigins s) | Text s _ <- a] /= [isJust (spanOrigins s) | Text s _ <- b] = Just ("tables: " <> show a)
  | otherwise = Nothing

sameLocated :: [A.Located A.Inline] -> [A.Located A.Inline] -> Maybe String
sameLocated a b
  | a /= b = Just (show a <> " /= " <> show b)
  | [(spanMade s, spanOrigins s) | A.Located s _ <- a] /= [(spanMade s, spanOrigins s) | A.Located s _ <- b] = Just ("tables: " <> show a)
  | otherwise = Nothing

-- | mergeText of dfa398987.
oldMergeText :: [Inline] -> [Inline]
oldMergeText (Text a x : Text b y : rest) = oldMergeText (Text (joinOrigins [(a, x), (b, y)] (mkSpan (spanFile a) (spanStart a) (spanEnd b))) (x <> y) : rest)
oldMergeText (x : rest) = x : oldMergeText rest
oldMergeText [] = []

-- | mergeLocated of dfa398987.
oldMergeLocated :: [A.Located A.Inline] -> [A.Located A.Inline]
oldMergeLocated (A.Located a (A.Text x) : A.Located b (A.Text y) : rest) =
  oldMergeLocated (A.Located (joinTexts (a, x) (b, y)) (A.Text (x <> y)) : rest)
oldMergeLocated (x : rest) = x : oldMergeLocated rest
oldMergeLocated [] = []

-- | joinTexts of golem-syntax at dfa398987.
joinTexts :: (SrcSpan, Text) -> (SrcSpan, Text) -> SrcSpan
joinTexts (a, x) (b, y) = oldJoinOrigins (verbatimOrigins a x, x) (verbatimOrigins b y, y) (SrcSpan (spanFile a) (spanStart a) (spanEnd b))

-- | joinOrigins of golem-syntax at dfa398987.
oldJoinOrigins :: (SrcSpan, Text) -> (SrcSpan, Text) -> SrcSpan -> SrcSpan
oldJoinOrigins (a, x) (b, y) = withOrigins (textSegments a x <> textSegments b y)
