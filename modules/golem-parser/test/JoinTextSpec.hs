{- | The neighbouring texts joined in one pass (root ADR 0617): 'joinText'
against the definition of dfa398987, copied here as a reference
function, on every small sequence of inlines (root ADR 0204).
-}
module JoinTextSpec (tests) where

import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Parser.AST
import Golem.Syntax.Span
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "join neighbouring texts in one pass (root ADR 0617)"
    [ testCase "root ADR 0617 I3, I4, I5: joinText gives what the old one gives, no texts in a row, tables that count the characters" $
        check [show c <> ": " <> why | c <- cases, Just why <- [joinCase (map located c)]]
    ]

-- | I3, I4 and I5 of joinText on a sequence.
joinCase :: [Located Inline] -> Maybe String
joinCase xs
  | Just why <- same (oldJoinText xs) r = Just ("I3: " <> why)
  | inRow (map isText r) = Just ("I4: " <> show r)
  | not (countsFit (runs (map isText xs)) [(s, t) | Located s (Text t) <- r]) = Just ("I5: " <> show r)
  | otherwise = Nothing
  where
    r = joinText xs

-- | Fails with the first of the failures.
check :: [String] -> Assertion
check = \case
  [] -> pure ()
  (why : _) -> assertFailure why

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

-- | An escape is not text, and 'joinText' does not join it (golem-parser ADR 0010).
located :: (Kind, SrcSpan) -> Located Inline
located (k, sp) = maybe (Located sp (Escaped '#')) (\(s, t) -> Located s (Text t)) (piece k sp)

isText :: Located Inline -> Bool
isText = \case
  Located _ (Text _) -> True
  _ -> False

-- | The ranges: two files, the starts and the ends in {0, 1, 3} with s <= e.
allSpans :: [SrcSpan]
allSpans = [SrcSpan f s e | f <- [f0, f1], s <- ends, e <- ends, s <= e]
  where
    ends = [0, 1, 3]

-- | Fewer ranges for the sequences of length 3.
someSpans :: [SrcSpan]
someSpans = [SrcSpan f0 0 1, SrcSpan f0 1 3, SrcSpan f1 0 3]

-- | Fewer still for the sequences of length 4, to keep the time of the suite.
fewSpans :: [SrcSpan]
fewSpans = [SrcSpan f0 1 3, SrcSpan f1 0 1]

{- | Every sequence of length 0 to 4 of the six kinds, the first range made
or borrowed: with every range up to length 2, 'someSpans' at length 3
and 'fewSpans' at length 4.
-}
cases :: [[(Kind, SrcSpan)]]
cases = concatMap (filter validRuns . made) (concatMap seqs [0 .. 4 :: Int])
  where
    validRuns = \case
      (k1, s1) : rest@((k2, _) : _)
        | k1 /= Other && k2 /= Other ->
            let (run, tail') = span ((/= Other) . fst) rest
             in spanStart s1 >= 0 && all ((>= spanStart s1) . spanEnd . snd) run && validRuns tail'
      _ : rest -> validRuns rest
      [] -> True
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

-- | I5 at every text joined from two or more that carries origins.
countsFit :: [Int] -> [(SrcSpan, Text)] -> Bool
countsFit rs ts = and [sum (maybe [] (map segCount) (spanOrigins s)) == T.length t | (r, (s, t)) <- zip rs ts, r >= 2, isJust (spanOrigins s)]

{- | Equal by '==', and by the made and the table of every span ('=='
does not compare them).
-}
same :: [Located Inline] -> [Located Inline] -> Maybe String
same a b
  | a /= b = Just (show a <> " /= " <> show b)
  | map meta a /= map meta b = Just ("tables: " <> show a)
  | otherwise = Nothing
  where
    meta (Located s _) = (spanMade s, isJust (spanOrigins s))

-- | joinText of dfa398987.
oldJoinText :: [Located Inline] -> [Located Inline]
oldJoinText (Located a (Text x) : Located b (Text y) : rest) =
  oldJoinText (Located (joinTexts (a, x) (b, y)) (Text (x <> y)) : rest)
oldJoinText (x : rest) = x : oldJoinText rest
oldJoinText [] = []

-- | joinTexts matching 00c1cd19d.
joinTexts :: (SrcSpan, Text) -> (SrcSpan, Text) -> SrcSpan
joinTexts (a, x) (b, y) = oldJoinOrigins (a, x) (b, y) (mkSpan (spanFile a) (spanStart a) (spanEnd b))

-- | joinOrigins matching 00c1cd19d.
oldJoinOrigins :: (SrcSpan, Text) -> (SrcSpan, Text) -> SrcSpan -> SrcSpan
oldJoinOrigins (a, x) (b, y) target
  | isJust (spanOrigins a) || isJust (spanOrigins b) = withOrigins (textSegments a x <> textSegments b y) target
  | otherwise = target
