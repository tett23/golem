{- | The fill and the distribute of the composition (root ADR 0491): how a
line with fills spreads what it leaves over them alone, that no line
start drops a fill, and the box a distribute lays its phrase in.

Each case breaks the inlines into lines of a given length and checks the
lines it gets against the invariants, whatever the breaks are.
-}
module FillSpec (fillTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (fs, sp, sp0)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Align
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Test.Tasty
import Test.Tasty.HUnit

-- | The lines of inlines broken to a length, in an environment and an alignment.
linesOf :: ComposeEnv -> ParaAlign -> Sp -> [IR.Inline] -> [Line]
linesOf env a w is = brLines (breakAligned a defaultParams (const w) (fst (composeInlines env is)))

-- | Left justified, horizontal.
justified :: Sp -> [IR.Inline] -> [Line]
justified = linesOf (defaultComposeEnv fs) (Justified (Just LineStart))

fill :: IR.Inline
fill = IR.Fill sp

-- | The amounts of the fills of a set line, in order.
fills :: Line -> [Rational]
fills l = [a | (g, a) <- zip [g | g@Glue {} <- lineItems l] (glueAmounts l), isFillGlue g]

-- | The amounts of the glue of a set line that is not a fill.
others :: Line -> [Rational]
others l = [a | (g, a) <- zip [g | g@Glue {} <- lineItems l] (glueAmounts l), not (isFillGlue g)]

-- | The natural width of the contents of a set line.
natural :: Line -> Sp
natural l = sum [itemWidth it | it <- lineItems l, not (isPenalty it)]
  where
    isPenalty = \case
      Penalty {} -> True
      _ -> False

-- | Where the last box of a set line ends, shifted by its alignment.
contentEnd :: ParaAlign -> Bool -> Line -> Sp
contentEnd a final l = lineShift a final l + maximum (0 : [x + w | (Box w _, x) <- placeLine l])

{- | I1: a line with fills whose contents fit has fills that differ by 1sp
at most and fill the line with the contents, the other glue at its
natural width.
-}
i1 :: Line -> Assertion
i1 l
  | null (fills l) = assertFailure "no fill in the line"
  | otherwise = do
      assertBool "the fills differ by 1sp at most" (maximum (fills l) - minimum (fills l) <= 1)
      sum (fills l) + toRational (unSp (natural l)) @?= toRational (unSp (lineTarget l))
      assertBool "the other glue keeps its width" (all (== 0) (others l))

-- | The first line of lines.
firstLine :: [Line] -> Line
firstLine = \case
  l : _ -> l
  [] -> error "no line"

-- | The texts of the boxes of a set line.
texts :: Line -> Text
texts l = T.concat [bcText c | Box _ c <- lineItems l]

fillTests :: TestTree
fillTests =
  testGroup
    "root ADR 0491: fill and distribute in the composition"
    [ testCase "root ADR 0491 I1: 本文[fill]署名 on one line: 署名 at the end of the line, no glue at the end of the paragraph" $ do
        let ls = justified (10 * fs) [sp0 "本文", fill, sp0 "署名"]
        length ls @?= 1
        mapM_ i1 ls
        fills (firstLine ls) @?= [6 * toRational (unSp fs)]
        contentEnd (Justified (Just LineStart)) True (firstLine ls) @?= 10 * fs,
      testCase "root ADR 0491 I1: [fill]中央[fill]: the fills before and after differ by 1sp at most" $ do
        let ls = justified (10 * fs + 1) [fill, sp0 "中央", fill]
        length ls @?= 1
        mapM_ i1 ls
        fills (firstLine ls) @?= [4 * toRational (unSp fs) + 1, 4 * toRational (unSp fs)],
      testCase "root ADR 0491 I1: 本文[fill]署名 in vertical text: 署名 at the foot of the line" $ do
        let ls = linesOf (defaultComposeEnv fs) {ceVertical = True} (Justified (Just LineStart)) (10 * fs) [sp0 "本文", fill, sp0 "署名"]
        length ls @?= 1
        mapM_ i1 ls
        contentEnd (Justified (Just LineStart)) True (firstLine ls) @?= 10 * fs,
      testCase "root ADR 0491 I1: a paragraph of a fill alone: one line, the fill as long as the line" $ do
        let ls = justified (10 * fs) [fill]
        length ls @?= 1
        mapM_ i1 ls
        fills (firstLine ls) @?= [10 * toRational (unSp fs)],
      testCase "root ADR 0491 I1: contents as long as the line: the fill is 0" $ do
        let ls = justified (4 * fs) [sp0 "本文", fill, sp0 "署名"]
        length ls @?= 1
        mapM_ i1 ls
        fills (firstLine ls) @?= [0],
      testCase "root ADR 0491 I1: contents a character longer than the line: the line with the fill as I1 says" $ do
        let ls = justified (4 * fs) [sp0 "本文", fill, sp0 "署名一"]
        assertBool "more than one line" (length ls > 1)
        mapM_ i1 [l | l <- ls, not (null (fills l))],
      testCase "root ADR 0491 I1: a fill on the second line only: the first line as before" $ do
        let ls = justified (5 * fs) [sp0 "一二三四五六七", fill, sp0 "署名"]
        length ls @?= 2
        fills (firstLine ls) @?= []
        mapM_ i1 (drop 1 ls)
        contentEnd (Justified (Just LineStart)) True (ls !! 1) @?= 5 * fs,
      testCase "root ADR 0491 I2: the fill after a forced break is not dropped, 署名 at the end of the line" $ do
        let ls = justified (10 * fs) [sp0 "本文", IR.LineBreak sp, fill, sp0 "署名"]
        length ls @?= 2
        texts (ls !! 1) @?= "署名"
        mapM_ i1 (drop 1 ls)
        contentEnd (Justified (Just LineStart)) True (ls !! 1) @?= 10 * fs,
      testCase "root ADR 0491 I2: a fill that starts a line after a break is not dropped" $ do
        let ls = justified (4 * fs) [sp0 "一二三四", fill, sp0 "署名"]
        length ls @?= 2
        mapM_ i1 (drop 1 ls)
        contentEnd (Justified (Just LineStart)) True (ls !! 1) @?= 4 * fs,
      testCase "root ADR 0491 I1: align right: the line with a fill fills the line and does not move" $ do
        let a = Ragged LineEnd
            ls = linesOf (defaultComposeEnv fs) a (10 * fs) [sp0 "本文", fill, sp0 "署名"]
        length ls @?= 1
        mapM_ i1 ls
        lineShift a True (firstLine ls) @?= 0
        lineSlack (firstLine ls) @?= 0
        contentEnd a True (firstLine ls) @?= 10 * fs,
      testCase "root ADR 0491: no line breaks before or after a fill" $ do
        let ls = justified (3 * fs) [sp0 "一二", fill, sp0 "三四"]
        -- the line holds 二 and 三 with the fill between them or neither
        assertBool "二 and 三 on the same line" (any (\l -> "二" `T.isInfixOf` texts l && "三" `T.isInfixOf` texts l) ls),
      testCase "root ADR 0491 I3: [distribute 5zw: 東京都]: a box of 5zw, a space of 1zw between the characters" $ do
        let (w, its) = distributed (defaultComposeEnv fs) (IR.AkiZw 5) [sp0 "東京都"]
        w @?= 5 * fs
        sum (map itemWidth its) @?= 5 * fs
        gapsOf its @?= [fs, fs]
        edgesOf its @?= (0, 0),
      testCase "root ADR 0491 I3: [distribute 3zw: 東京都], just as long: no space between them" $ do
        let (w, its) = distributed (defaultComposeEnv fs) (IR.AkiZw 3) [sp0 "東京都"]
        w @?= 3 * fs
        gapsOf its @?= [0, 0],
      testCase "root ADR 0491 I4: [distribute 2zw: 東京都], a character too long: the phrase at its natural length" $ do
        let (w, its) = distributed (defaultComposeEnv fs) (IR.AkiZw 2) [sp0 "東京都"]
        w @?= 3 * fs
        gapsOf its @?= [0, 0],
      testCase "root ADR 0491 I3: [distribute 4zw: 東], one character: at the centre of the box" $ do
        let (w, its) = distributed (defaultComposeEnv fs) (IR.AkiZw 4) [sp0 "東"]
        w @?= 4 * fs
        edgesOf its @?= (Sp (unSp (3 * fs) `div` 2), 3 * fs - Sp (unSp (3 * fs) `div` 2)),
      testCase "root ADR 0491 I3: [distribute 4zw: 東京], two characters: at both ends, 2zw between them" $ do
        let (_, its) = distributed (defaultComposeEnv fs) (IR.AkiZw 4) [sp0 "東京"]
        gapsOf its @?= [2 * fs]
        edgesOf its @?= (0, 0),
      testCase "root ADR 0491 I3: [distribute 6zw: 「東京」]: the spaces spread differ by 1sp at most" $ do
        let (w, its) = distributed (defaultComposeEnv fs) (IR.AkiZw 6) [sp0 "「東京」"]
        w @?= 6 * fs
        sum (map itemWidth its) @?= 6 * fs
        let gs = gapsOf its
        assertBool ("the spaces spread differ by 1sp at most: " <> show gs) (maximum gs - minimum gs <= 1),
      testCase "root ADR 0491 I3: [distribute 5zw: 東京都] in vertical text: 5zw along the line" $ do
        let (w, its) = distributed (defaultComposeEnv fs) {ceVertical = True} (IR.AkiZw 5) [sp0 "東京都"]
        w @?= 5 * fs
        gapsOf its @?= [fs, fs],
      testCase "root ADR 0491 I3: a box of a distribute fitted as one grapheme: its length stays" $ do
        let env = defaultComposeEnv fs
            its = fst (composeInlines env [sp0 "本", IR.Distribute sp (IR.AkiZw 4) [sp0 "本文"]])
        case fitItems env (8 * fs) its of
          Just (fitted, _) -> [w | Box w c <- fitted, boxKind c == KindDistribute] @?= [4 * fs]
          Nothing -> assertFailure "not fitted",
      testCase "root ADR 0491 I5: a line that ends with a hyphen spreads the hyphen as a grapheme" $ do
        let env = defaultComposeEnv fs
            its = [b | b@Box {} <- fst (composeInlines env [sp0 "東京"])] <> [Penalty fs 50 (PatternHyphen 0)]
        case fitItemsWith (FitEnds True False False) env (6 * fs) its of
          Just (fitted, _) -> do
            sum [itemWidth it | it <- fitted] @?= 6 * fs
            [w | Box w c <- fitted, T.null (bcText c)] @?= [Sp (unSp (3 * fs) `div` 2), 3 * fs - Sp (unSp (3 * fs) `div` 2)]
            case reverse fitted of
              Penalty {} : _ -> pure ()
              _ -> assertFailure "the hyphen does not end the line"
          Nothing -> assertFailure "not fitted",
      testCase "root ADR 0491: no break at the start of a line before 。 after a distribute, one between it and an ideograph" $ do
        let its = fst (composeInlines (defaultComposeEnv fs) [sp0 "本", IR.Distribute sp (IR.AkiZw 3) [sp0 "東京"], sp0 "。"])
            breaksAround = [p | (Penalty _ p _, k) <- zip its [0 :: Int ..], k > 0, k < length its - 3]
        -- one break before the box, none between it and 。
        breaksAround @?= [0]
    ]
  where
    -- the width of the box of a distribute and the boxes laid in it
    distributed env w is = case [(bw, inner) | Box bw c <- fst (composeInlines env [IR.Distribute sp w is]), boxKind c == KindDistribute, Just (_, inner) <- [bcInner c]] of
      [x] -> x
      other -> error (show (length other))
    -- the spaces between the boxes of text, in order
    gapsOf its =
      let runs = [(bcText c, bw) | Box bw c <- its]
       in segments runs
    segments xs = case dropWhile (T.null . fst) xs of
      [] -> []
      _ : rest ->
        let (spaces, more) = span (T.null . fst) rest
         in if null more then [] else sum (map snd spaces) : segments more
    -- the spaces before the first box of text and after the last
    edgesOf its =
      let runs = [(bcText c, bw) | Box bw c <- its]
       in (sum (map snd (takeWhile (T.null . fst) runs)), sum (map snd (takeWhile (T.null . fst) (reverse runs))))
