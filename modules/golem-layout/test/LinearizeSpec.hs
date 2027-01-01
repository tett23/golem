{- | Tests for root ADR 0759 (I1-I5): linearized helpers in
'Golem.Layout.Japanese' match the pre-change reference definitions and preserve
exact output order, indices, nodes, and owners.
-}
module LinearizeSpec (linearizeTests) where

import Data.IntSet qualified as IntSet
import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (fs, look0, sp)
import Golem.Doc.Citation (CitePiece (..))
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (LinkTarget (..), Look (..), noBoxSource)
import Golem.Syntax (FileId (..), mkSpan)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

-- | Reference implementation of 'trailingSpaces' before root ADR 0759.
trailingSpacesRef :: IntSet.IntSet -> [Item] -> IntSet.IntSet
trailingSpacesRef codeSpaces its = IntSet.fromList (concatMap before ends)
  where
    indexed = zip [0 :: Int ..] its
    ends = [k | (k, _) <- indexed, isLineEnd (drop k its)] <> [length its]
    before e =
      let run = takeWhile (not . stops . snd) (reverse (take e indexed))
          isSpace' k x = isWordSpace x || (IntSet.member k codeSpaces && isGlue x)
       in if any (uncurry isSpace') run then [k | (k, x) <- run, isSpace' k x || isKept x] else []
    isGlue = \case
      Glue {} -> True
      _ -> False
    stops = \case
      Box {} -> True
      Penalty _ p _ -> p <= negate infPenalty
      _ -> False
    isKept = \case
      Penalty _ p NoHyphen -> p >= infPenalty
      _ -> False
    isLineEnd = \case
      Penalty _ p NoHyphen : Glue 0 y 0 OtherGlue _ : Penalty _ q NoHyphen : _ -> p >= infPenalty && y == filStretch && q <= negate infPenalty
      _ -> False
    isWordSpace = \case
      Glue {itemStretch = y} -> y > 0 && y < filStretch
      _ -> False

-- | Reference implementation of 'markLabelBox' before root ADR 0759.
markLabelBoxRef :: ComposeEnv -> NoteChannel -> Int -> [Item] -> [Item]
markLabelBoxRef env ch n items =
  case [i | (i, Box _ c) <- zip [0 :: Int ..] items, isLabel c] of
    ixs@(i0 : _)
      | (before, Box _ c : _) <- splitAt i0 items,
        Box w c' <- markItemRef env (bcLook c) ch n ->
          before <> [Box w c' {bcSource = bcSource c, bcLeaf = bcLeaf c, bcAt = bcAt c}] <> drop (maximum ixs + 1) items
    _ -> items
  where
    isLabel c = bcLeaf c == Leaf (ceSite env) 0
    markItemRef e lk channel num =
      case markLabelBox e channel num [Box 0 (mkContent (Leaf (ceSite e) 0) lk "m")] of
        Box w c : _ -> Box w c
        _ -> Box 0 (mkContent (Leaf (ceSite e) 0) lk "m")

mkContent :: Leaf -> Look -> Text -> BoxContent
mkContent leaf lk t = BoxContent t False 0 0 0 lk 0 0 [] 0 0 noBoxSource Nothing leaf 0 Nothing Nothing Nothing

mkBoxItem :: [Int] -> Int -> Text -> Item
mkBoxItem site idx t = Box fs (mkContent (Leaf site idx) look0 t)

mkKernBox :: Text -> Item
mkKernBox t = Box (Sp (unSp fs `div` 4)) (mkContent noLeaf look0 t) {bcTag = fromEnum KindKern}

mkWordSpace :: Item
mkWordSpace = Glue (Sp (unSp fs `div` 4)) (Sp (unSp fs `div` 8)) (Sp (unSp fs `div` 12)) WordSpaceGlue fs

mkCodeSpace :: Item
mkCodeSpace = Glue (Sp (unSp fs `div` 4)) 0 0 OtherGlue 0

mkFill :: Item
mkFill = Glue 0 filStretch 0 OtherGlue 0

mkLineEnd :: [Item]
mkLineEnd = [Penalty 0 infPenalty NoHyphen, mkFill, Penalty 0 (negate infPenalty) NoHyphen]

genItem :: Gen Item
genItem =
  Gen.choice
    [ pure (mkBoxItem [1] 1 "a"),
      pure mkWordSpace,
      pure mkCodeSpace,
      pure mkFill,
      pure (Penalty 0 infPenalty NoHyphen),
      pure (Penalty 0 0 NoHyphen),
      pure (Penalty 0 (negate infPenalty) NoHyphen),
      pure (Penalty 0 infPenalty ExplicitHyphen)
    ]

genItemsWithLineEnds :: Gen [Item]
genItemsWithLineEnds = concat <$> Gen.list (Range.linear 0 30) (Gen.frequency [(5, pure <$> genItem), (1, pure mkLineEnd)])

envWithSite :: ComposeEnv
envWithSite =
  (defaultComposeEnv fs)
    { ceSite = [7, 0],
      ceRestyle = \lk -> \case
        IR.CharStyle _ "code" _ -> lk {lkCode = True}
        IR.CharStyle _ "em" _ -> lk {lkTracking = 100}
        IR.Link _ tgt _ -> lk {lkLink = Just (LinkUri tgt)}
        _ -> lk
    }

txt :: Text -> IR.Inline
txt = IR.Text sp

linearizeTests :: TestTree
linearizeTests =
  testGroup
    "linearized layout helpers (root ADR 0759)"
    [ testCase "root ADR 0759 I1: composeInlinesTree handles empty input" $ do
        let (items, anchors, nodes) = composeInlinesTree envWithSite []
        items @?= mkLineEnd
        anchors @?= []
        nodes @?= [NodeLeaf 0],
      testCase "root ADR 0759 I1: composeInlinesTree and locatorItems preserve indices, anchors, code spaces, and nodes" $ do
        let nsp = mkSpan (FileId 1) 3 9
            note = IR.Note nsp 1 Nothing (IR.noteBody nsp [txt "n"])
            codeSpan = IR.CharStyle sp "code" [txt "a b"]
            loc = IR.Cite sp [IR.CiteItem "k" Nothing [] []]
            envLoc = envWithSite {ceCitePieces = \_ _ -> Just [CiteLocatorFormatted "pp." " " "5-7" False]}
            (items, anchors, nodes) = composeInlinesTree envLoc [txt "x", note, codeSpan, loc, note, txt "y"]
            bodyTexts = [bcText c | Box _ c <- items, not (T.null (bcText c))]
        assertBool "contains locator text" (any (`T.isInfixOf` T.concat bodyTexts) ["pp.", "5"])
        assertBool "contains code spaces" (any (\case Glue _ 0 0 _ _ -> True; _ -> False) items)
        length anchors @?= 2
        case anchors of
          [AnchorNote i1 _ _ _, AnchorNote i2 _ _ _] ->
            assertBool ("anchor indices strictly ascending: " <> show (i1, i2)) (i1 < i2 && i2 < length items)
          other -> assertFailure ("unexpected anchors: " <> show other)
        assertBool "nodes non-empty" (not (null nodes)),
      testCase "root ADR 0759 I2: fitItemsWith place preserves grapheme grouping order with consecutive Right tokens" $ do
        let b1 = mkBoxItem [7, 0] 0 "あ"
            b2 = mkBoxItem [7, 0] 1 "い"
            b3 = mkBoxItem [7, 0] 2 "う"
            k1 = mkKernBox ""
            k2 = mkKernBox ""
            gNonWord = Glue (Sp (unSp fs `div` 8)) 0 0 FullStopGlue fs
            -- Right at start, middle, and end
            input = [k1, k2, b1, gNonWord, k1, b2, b3, k1, gNonWord] <> mkLineEnd
        case fitItemsWith (FitEnds False False False) envWithSite (12 * fs) input of
          Nothing -> assertFailure "expected fitItemsWith to succeed"
          Just (out, atFn) -> do
            let placedTexts = [bcText c | Box _ c <- out, not (T.null (bcText c))]
            placedTexts @?= ["あ", "い", "う"]
            sum [itemWidth it | it <- out] @?= 12 * fs
            let mapped = map atFn [0 .. length input - 1]
            assertBool ("mapping monotonic: " <> show mapped) (and (zipWith (<=) mapped (drop 1 mapped)))
            -- Leading Left with no trailing Right produces no extra empty group
            let onlyLeft = [b1, b2] <> mkLineEnd
            case fitItemsWith (FitEnds False False False) envWithSite (6 * fs) onlyLeft of
              Nothing -> assertFailure "expected onlyLeft fit to succeed"
              Just (outL, _) -> do
                let bodyL = take (length outL - 3) outL
                -- For 2 graphemes of width fs in 6*fs, there is exactly one spacer of 4*fs between them
                [w | Box w c <- bodyL, T.null (bcText c)] @?= [4 * fs]
                [bcText c | Box _ c <- bodyL, not (T.null (bcText c))] @?= ["あ", "い"],
      testCase "root ADR 0759 I3: rubySegments and rubyBase preserve nodes, leaf numbers, and owners" $ do
        let base1 = [IR.CharStyle sp "em" [IR.Text sp "第", IR.Resolved sp IR.RefNumber "sec1" [IR.Text sp "1"]], IR.Text sp "章"]
            r1 = IR.Ruby sp () (IR.RubyAnnotation base1 "だい" Nothing IR.defaultRubyOptions)
            r2 = IR.Ruby sp () (IR.RubyAnnotation [IR.Text sp "節"] "せつ" Nothing IR.defaultRubyOptions)
            r3 = IR.Ruby sp () (IR.RubyAnnotation [IR.Resolved sp IR.RefTitle "t1" [IR.Text sp "題"]] "だい" Nothing IR.defaultRubyOptions)
            (items, _, nodes) = composeInlinesTree envWithSite [txt "前", r1, r2, r3, txt "後"]
            rbNodes = [rb | NodeElem RoleRuby ruby <- nodes, NodeElem RoleRubyBase rb <- ruby]
            rtNodes = [rt | NodeElem RoleRuby ruby <- nodes, NodeElem (RoleRubyText _) rt <- ruby]
            refCount ns = length [() | NodeElem RoleReference _ <- ns]
            rubyBoxes = [c | Box _ c <- items, boxKind c `elem` [KindRuby, KindGroupRuby]]
        length rbNodes @?= 3
        length rtNodes @?= 3
        map refCount rbNodes @?= [1, 0, 1]
        map refCount rtNodes @?= [0, 0, 0]
        assertBool "ruby boxes carry base looks" (not (null rubyBoxes) && not (any (null . bcBaseLooks) rubyBoxes))
        -- r1 has RefNumber (leaf 3) with chars 第=1, 1=3, 章=4; r2 has no nested ref (Nothing); r3 has RefTitle (leaf 11)
        let baseLeafIds = [lkRubyBaseLeaf lk | c <- rubyBoxes, lk <- bcBaseLooks c]
        baseLeafIds @?= [Just 1, Just 3, Just 4, Nothing, Just 11],
      testCase "root ADR 0759 I4: trailingSpaces matches reference on edge cases" $ do
        let cases =
              [ (IntSet.empty, []),
                (IntSet.empty, [mkBoxItem [1] 0 "a", mkWordSpace]),
                (IntSet.empty, [mkWordSpace, mkLineEndHead]),
                (IntSet.empty, [Penalty 0 infPenalty NoHyphen, mkWordSpace] <> mkLineEnd),
                (IntSet.empty, [mkWordSpace] <> mkLineEnd <> [Penalty 0 infPenalty NoHyphen, mkWordSpace] <> mkLineEnd),
                (IntSet.fromList [0, 1, 2, 3], [mkCodeSpace, mkWordSpace] <> mkLineEnd),
                (IntSet.fromList [1, 2], [mkCodeSpace] <> mkLineEnd),
                (IntSet.fromList [2], [mkWordSpace] <> mkLineEnd),
                (IntSet.fromList [1], [mkBoxItem [1] 0 "a", mkCodeSpace, Penalty 0 infPenalty NoHyphen, mkFill])
              ]
        mapM_ (\(cs, its) -> assertEqual (show (cs, its)) (trailingSpacesRef cs its) (trailingSpaces cs its)) cases,
      testProperty "root ADR 0759 I4: trailingSpaces matches reference definition" $
        property $ do
          its <- forAll genItemsWithLineEnds
          csList <- forAll (Gen.list (Range.linear 0 10) (Gen.int (Range.linear 0 (max 0 (length its + 2)))))
          let cs = IntSet.fromList csList
          trailingSpaces cs its === trailingSpacesRef cs its,
      testCase "root ADR 0759 I5: markLabelBox matches reference on label positions" $ do
        let site = [7, 0]
            lbl = mkBoxItem site 0
            other = mkBoxItem site 1
            cases =
              [ [],
                [other "a", other "b"],
                [lbl "1", other "a"],
                [other "a", lbl "1", other "b"],
                [other "a", lbl "1", lbl "2", other "b"],
                [other "a", lbl "1", other "x", lbl "2", other "b"],
                [lbl "1", lbl "2"]
              ]
        mapM_ (\its -> assertEqual (show its) (markLabelBoxRef envWithSite ChannelNote 3 its) (markLabelBox envWithSite ChannelNote 3 its)) cases
    ]
  where
    mkLineEndHead = Penalty 0 infPenalty NoHyphen
