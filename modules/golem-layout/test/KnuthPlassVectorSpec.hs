-- | Parity and index bounds tests for Vector-backed 'breakParagraph' (root ADR 0728).
module KnuthPlassVectorSpec (knuthPlassVectorTests) where

import Data.List (maximumBy, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Ord (Down (..), comparing)
import Data.Ratio ((%))
import Fixtures (look0)
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (noBoxSource)
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

knuthPlassVectorTests :: TestTree
knuthPlassVectorTests =
  testGroup
    "Knuth-Plass Vector (root ADR 0728)"
    [ testGroup "root ADR 0728 I1: vector breakParagraph parity" parityTests,
      testGroup "root ADR 0728 I2: index bounds" boundsTests,
      testGroup "breakParagraph without repeated scans (root ADR 0764)" optTests
    ]

box :: Sp -> Item
box w = Box w (BoxContent "x" True 1 1 0 look0 0 0 [] 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing)

endPenalty :: Item
endPenalty = Penalty 0 (negate infPenalty) NoHyphen

finishItems :: [Item]
finishItems = [fillGlue, endPenalty]

mkParagraph :: [Sp] -> [Item]
mkParagraph ws = concat [box w : [glue 6 3 2 | i < length ws - 1] | (i, w) <- zip [0 :: Int ..] ws] <> finishItems

parityCases :: [(String, Params, Int -> Sp, [Item])]
parityCases =
  [ ("empty with finish", defaultParams, const 100, finishItems),
    ("single box", defaultParams, const 100, mkParagraph [30]),
    ("short paragraph", defaultParams, const 120, mkParagraph [40, 35, 30, 45]),
    ( "long paragraph across passes",
      defaultParams {pProtrusion = True, pExpansion = Just (20, 5), pPullInFirst = True},
      \i -> if i == 0 then 90 else 110,
      mkParagraph (replicate 24 38)
    ),
    ( "forced break and fill glue",
      defaultParams,
      const 100,
      [box 30, glue 6 3 2, box 40, Penalty 0 (negate infPenalty) NoHyphen, box 25, fillGlue, box 20] <> finishItems
    ),
    ( "pass 4 overfull and pushOut",
      defaultParams {pPretolerance = 100, pTolerance = 200, pEmergencyStretch = 0},
      const 50,
      [box 70, glue 6 3 2, box 20, glue 6 3 2, box 65] <> finishItems
    ),
    ( "pattern and soft hyphens",
      defaultParams,
      const 80,
      [box 45, Penalty 5 50 (PatternHyphen 2), box 45, glue 6 3 2, box 40, Penalty 4 50 (SoftHyphen 1), box 40] <> finishItems
    )
  ]

parityTests :: [TestTree]
parityTests =
  [ testCase name $ breakParagraph ps lw its @?= breakParagraphMap ps lw its
  | (name, ps, lw, its) <- parityCases
  ]

boundsTests :: [TestTree]
boundsTests =
  [ testCase "n = 0 (only finish) and single penalty do not throw index errors" $ do
      let b0 = breakParagraph defaultParams (const 100) finishItems
      brPass b0 @?= 1
      b0 @?= breakParagraphMap defaultParams (const 100) finishItems
      let b1 = breakParagraph defaultParams (const 100) [endPenalty]
      brPass b1 @?= 4
      b1 @?= breakParagraphMap defaultParams (const 100) [endPenalty],
    testCase "trailing non-line-start items reach sumsTo n safely" $ do
      let its = [box 30, glue 6 3 2, endPenalty, glue 6 3 2, endPenalty]
      breakParagraph defaultParams (const 100) its @?= breakParagraphMap defaultParams (const 100) its
  ]

-- | A box of a width with the edges at its start and end (root ADR 0764).
edgeBox :: Sp -> Sp -> Sp -> Item
edgeBox w s e = case box w of
  Box bw c -> Box bw c {bcEdgeStart = s, bcEdgeEnd = e, bcProtrudeStart = 2, bcProtrudeEnd = 3}
  other -> other

optCases :: [(String, Params, Int -> Sp, [Item])]
optCases =
  [ ( "no protrusion, boxes with edges",
      defaultParams {pProtrusion = False},
      const 90,
      [edgeBox 30 2 1, glue 6 3 2, edgeBox 35 0 4, glue 6 3 2, box 30, glue 6 3 2, edgeBox 28 3 3] <> finishItems
    ),
    ( "protrusion, boxes with edges",
      defaultParams {pProtrusion = True},
      const 90,
      [edgeBox 30 2 1, glue 6 3 2, edgeBox 35 0 4, glue 6 3 2, box 30, glue 6 3 2, edgeBox 28 3 3] <> finishItems
    ),
    ( "a hyphen after no box",
      defaultParams {pProtrusion = True},
      const 60,
      [box 40, glue 6 3 2, Penalty 0 0 NoHyphen, glue 6 3 2, Penalty 5 50 (PatternHyphen 2), glue 6 3 2, Penalty 4 50 (SoftHyphen 1), box 40] <> finishItems
    ),
    ( "equal demerits at one line and fitness",
      defaultParams,
      const 72,
      mkParagraph (replicate 12 30)
    ),
    ( "runs of items that do not start a line",
      defaultParams,
      const 80,
      [box 30, glue 6 3 2, glue 6 3 2, Penalty 0 50 NoHyphen, glue 6 3 2, box 30, glue 6 3 2, Penalty 0 0 NoHyphen, Penalty 0 10 NoHyphen, box 35] <> finishItems
    )
  ]

optTests :: [TestTree]
optTests =
  [ testGroup
      "root ADR 0764 I1: optimized breakParagraph matches reference output"
      [testCase name $ breakParagraph ps lw its @?= breakParagraphMap ps lw its | (name, ps, lw, its) <- optCases],
    testCase "root ADR 0764 I2, I4: precomputed box and after indices match linear scans" $ do
      mapM_
        (\its -> breakParagraph defaultParams {pProtrusion = True} (const 70) its @?= breakParagraphMap defaultParams {pProtrusion = True} (const 70) its)
        [ finishItems,
          [box 30] <> finishItems,
          [Penalty 5 50 (PatternHyphen 2), glue 6 3 2, Penalty 4 50 (SoftHyphen 1)] <> finishItems,
          [glue 6 3 2, glue 6 3 2, Penalty 0 50 NoHyphen, box 20] <> finishItems
        ],
    testCase "root ADR 0764 I3: IntMap key preserves fitness ordering and tie-break" $
      -- equal boxes give lines of equal demerits; the widths make lines of every fitness, very loose to tight
      mapM_
        ( \(ps, w) ->
            let its = mkParagraph (replicate 16 30)
             in breakParagraph ps (const w) its @?= breakParagraphMap ps (const w) its
        )
        [ (defaultParams {pAdjDemerits = adj, pPretolerance = pre}, w)
        | adj <- [0, 10000],
          pre <- [-1, 100],
          w <- [60, 66, 70, 72, 78, 90, 102, 108, 140]
        ],
    testProperty "root ADR 0764 I1: random paragraphs match the reference" $ property $ do
      its <- forAll genParagraph
      width <- forAll (Gen.integral (Range.linear 40 160))
      protrude <- forAll Gen.bool
      let ps = defaultParams {pProtrusion = protrude}
      breakParagraph ps (const (Sp width)) its === breakParagraphMap ps (const (Sp width)) its
  ]

-- | A paragraph of boxes of a few widths (equal demerits among them), glue, penalties and hyphens.
genParagraph :: Gen [Item]
genParagraph = (<> finishItems) <$> Gen.list (Range.linear 0 40) item
  where
    item =
      Gen.frequency
        [ (5, box . Sp <$> Gen.element [20, 30, 40]),
          (2, edgeBox . Sp <$> Gen.element [20, 30] <*> (Sp <$> Gen.integral (Range.linear 0 3)) <*> (Sp <$> Gen.integral (Range.linear 0 3))),
          (4, pure (glue 6 3 2)),
          (1, (\p -> Penalty 0 p NoHyphen) <$> Gen.element [0, 50, 100]),
          (1, pure (Penalty 5 50 (PatternHyphen 2))),
          (1, pure (Penalty 4 50 (SoftHyphen 1)))
        ]

-- Reference Map-based implementation (pre-ADR 0728) for parity verification.
data TotalsRef = TotalsRef {trW :: !Sp, trY :: !Sp, trZ :: !Sp, trE :: !Sp}

data NodeRef = NodeRef
  { nrPos :: !Int,
    nrLine :: !Int,
    nrFit :: !Fitness,
    nrFlagged :: !Bool,
    nrDem :: !Integer,
    nrPrev :: !(Maybe NodeRef)
  }

data EvalRef = EvalRef !Int !Fitness !Integer !Bool !Bool !Bool

breakParagraphMap :: Params -> (Int -> Sp) -> [Item] -> Breaks
breakParagraphMap ps lineWidth items =
  case firstJust [attempt pass | pass <- passes] of
    Just r -> r
    Nothing -> error "breakParagraphMap: the overfull pass always succeeds"
  where
    passes = [1 | pPretolerance ps >= 0] <> [2, 3, 4]
    attempt pass =
      let tol = case pass of
            1 -> pPretolerance ps
            4 -> 9999
            _ -> pTolerance ps
          emergency = if pass >= 3 then pEmergencyStretch ps else 0
          usePatterns = pass /= 1
       in if pass == 3 && pEmergencyStretch ps <= 0
            then Nothing
            else fmap (\r -> r {brPass = pass}) (run tol emergency usePatterns (pass == 4))
    firstJust = listToMaybe . concatMap (maybe [] pure)
    arr = Map.fromList (zip [0 ..] items)
    n = length items
    at i = arr Map.! i
    prefix = scanl add (TotalsRef 0 0 0 0) items
    add (TotalsRef w y z e) = \case
      Box w' c -> TotalsRef (w + w') y z (if bcExpandable c then e + w' else e)
      Glue w' y' z' _ _ -> TotalsRef (w + w') (y + y') (z + z') e
      Penalty {} -> TotalsRef w y z e
    pre = Map.fromList (zip [0 ..] prefix)
    sumsTo i = pre Map.! i
    isBreak i = case at i of
      Penalty _ p _ -> p < infPenalty
      Glue {itemKind = FillGlue} -> False
      Glue {} -> i > 0 && isBox (at (i - 1))
      Box {} -> False
    isBox = \case
      Box {} -> True
      _ -> False
    startsLineRef = \case
      Box {} -> True
      Penalty _ p _ -> p <= negate infPenalty
      Glue {itemKind = FillGlue} -> True
      Glue {} -> False
    itemFlaggedRef = \case
      Penalty _ _ ExplicitHyphen -> True
      Penalty _ _ (PatternHyphen _) -> True
      Penalty _ _ (SoftHyphen _) -> True
      _ -> False
    after i
      | i < 0 = 0
      | otherwise = skip (i + 1)
      where
        skip j
          | j >= n = j
          | startsLineRef (at j) = j
          | otherwise = skip (j + 1)
    run tol emergency usePatterns allowOverfull =
      let candidates = [i | i <- [0 .. n - 1], isBreak i, usePatterns || not (patternAt i)]
          start = NodeRef (-1) 0 2 False 0 Nothing
          step actives b =
            let evals = [(a, evaluate tol emergency a b) | a <- actives]
                feasible = [(a, fit, d) | (a, EvalRef _ fit d True _ _) <- evals]
                forced = case at b of
                  Penalty _ p _ -> p <= negate infPenalty
                  _ -> False
                survivors = if forced then [] else [a | (a, EvalRef _ _ _ _ _ alive) <- evals, alive]
                newNodes =
                  Map.elems $
                    foldl'
                      ( \m (a, fit, d) ->
                          let node' = NodeRef b (nrLine a + 1) fit (flaggedAt b) (nrDem a + d) (Just a)
                           in Map.insertWith (\new old -> if nrDem new <= nrDem old then new else old) (nrLine a + 1, fit) node' m
                      )
                      Map.empty
                      feasible
             in survivors <> newNodes
          go actives = \case
            [] -> actives
            b : rest -> case step actives b of
              []
                | allowOverfull -> case pushOut actives b of
                    Just node -> go [node] [c | c <- candidates, c > nrPos node]
                    Nothing -> go (overfullRescue actives b) rest
              next -> go next rest
          pushOut actives b =
            let options =
                  [ (Down p, nrDem a + d, Down (nrPos a), NodeRef p (nrLine a + 1) fit (flaggedAt p) (nrDem a + d) (Just a))
                  | a <- actives,
                    (p, EvalRef _ fit d _ _ _) <- take 1 [(p, ev) | p <- reverse (takeWhile (< b) candidates), p > after (nrPos a), ev@(EvalRef _ _ _ _ True _) <- [evaluate tol emergency a p]]
                  ]
             in case sortOn (\(k1, k2, k3, _) -> (k1, k2, k3)) options of
                  (_, _, _, node) : _ -> Just node
                  [] -> Nothing
          overfullRescue actives b =
            case sortOn (overflow b) actives of
              (a : _) -> [NodeRef b (nrLine a + 1) 3 (flaggedAt b) (nrDem a + 10 ^ (8 :: Int)) (Just a)]
              [] -> []
          overflow b a = trW (sumsTo b) - trW (sumsTo (after (nrPos a))) - lineWidth (nrLine a)
          finalActives = go [start] candidates
          ends = [a | a <- finalActives, nrPos a == n - 1]
          key a = case walk a of
            x : rest -> (Down (nrFit x), [(nrPos y, nrFit y) | y <- rest])
            [] -> (Down 0, [])
       in case ends of
            [] -> Nothing
            _ ->
              let least = minimum (map nrDem ends)
               in Just (assemble (maximumBy (comparing key) [a | a <- ends, nrDem a == least]))
    evaluate tol emergency a b =
      let s = after (nrPos a)
          tw = sumsTo b
          ts = sumsTo s
          penW = case at b of
            Penalty w _ _ -> w
            _ -> 0
          (protS, protE) = protrusionOf s b
          (edgeS, edgeE) = edgesOf s b
          natural = trW tw - trW ts + penW - protS - protE + edgeS + edgeE
          (ey, ez) = expansionOf (trE tw - trE ts)
          stretch = trY tw - trY ts + emergency + ey + pEndStretch ps
          glueShrink = trZ tw - trZ ts
          shrink = glueShrink + ez
          shortfall = lineWidth (nrLine a) - natural
          (bad, shrinking, overfull)
            | shortfall > 0 = (badness (unSp shortfall) (unSp stretch), False, False)
            | shortfall == 0 = (0, False, False)
            | negate shortfall > shrink = (10000, True, True)
            | pPullInFirst ps && negate shortfall <= glueShrink = (0, True, False)
            | otherwise = (badness (negate (unSp shortfall)) (unSp shrink), True, False)
          fit = fitnessOf shrinking bad
          pen = case at b of
            Penalty _ p _ -> p
            _ -> 0
          d =
            lineDemerits ps bad pen
              + (if nrFlagged a && flaggedAt b then toInteger (pDoubleHyphenDemerits ps) else 0)
              + (if abs (fit - nrFit a) > 1 then toInteger (pAdjDemerits ps) else 0)
          alive = negate (shortfall + penW) <= shrink
       in EvalRef bad fit d (not overfull && bad <= tol) (not overfull) alive
    flaggedAt i = itemFlaggedRef (at i)
    patternAt i = case at i of
      Penalty _ _ (PatternHyphen _) -> True
      _ -> False
    protrusionOf s b
      | not (pProtrusion ps) = (0, 0)
      | otherwise =
          let firstBox = listToMaybe [c | j <- [s .. b - 1], Box _ c <- [at j]]
              lastBox = listToMaybe [c | j <- [b - 1, b - 2 .. s], Box _ c <- [at j]]
              end = case at b of
                Penalty _ _ (PatternHyphen q) -> q
                Penalty _ _ (SoftHyphen q) -> q
                _ -> maybe 0 bcProtrudeEnd lastBox
           in (maybe 0 bcProtrudeStart firstBox, end)
    edgesOf s b =
      let firstBox = listToMaybe [c | j <- [s .. b - 1], Box _ c <- [at j]]
          lastBox = listToMaybe [c | j <- [b - 1, b - 2 .. s], Box _ c <- [at j]]
       in (maybe 0 bcEdgeStart firstBox, maybe 0 bcEdgeEnd lastBox)
    expansionOf e = case pExpansion ps of
      Just (limit, stp) -> let m = toInteger (reachedLimit limit stp) in (Sp (unSp e * m `div` 1000), Sp (unSp e * m `div` 1000))
      Nothing -> (0, 0)
    walk nd = case nrPrev nd of
      Nothing -> []
      Just p -> nd : walk p
    assemble best =
      let chain = reverse (walk best)
          positions = map nrPos chain
          starts = 0 : map after (init positions)
          ls = [mkLine i s b | (i, s, b) <- zip3 [0 ..] starts positions]
       in Breaks ls positions (nrDem best) 0
    mkLine i s b =
      let its = [at j | j <- [s .. b - 1]] <> [Penalty w p f | Penalty w p f <- [at b], w > 0]
          tw = sumsTo b
          ts = sumsTo s
          penW = case at b of
            Penalty w _ _ -> w
            _ -> 0
          (protS, protE) = protrusionOf s b
          edges@(edgeS, edgeE) = edgesOf s b
          natural = trW tw - trW ts + penW - protS - protE + edgeS + edgeE
          target = lineWidth i
          e = trE tw - trE ts
          (ey, ez) = expansionOf e
          stretch = trY tw - trY ts + ey
          shrink = trZ tw - trZ ts + ez
          shortfall = target - natural
          ratio
            | shortfall > 0 && stretch > 0 = unSp shortfall % unSp stretch
            | shortfall < 0 && shrink > 0 = max (-1) (unSp shortfall % unSp shrink)
            | otherwise = 0
          overflow = max 0 (natural - shrink - target)
          expansion = case pExpansion ps of
            Just (limit, stp) | e > 0 -> expansionStep limit stp ratio
            _ -> 0
       in Line its ratio target expansion (protS, protE) overflow edges (pStretchLimit ps) (pAdjustOrder ps)
    expansionStep limit stp ratio
      | m <= 0 = 0
      | otherwise =
          let raw = ratio * toRational m
              clamped = max (negate (toRational m)) (min (toRational m) raw)
              q = clamped / toRational stp
              steps = (if clamped < 0 then floor q else truncate q) :: Integer
           in fromInteger steps * stp
      where
        m = reachedLimit limit stp
