{- | The items of a paragraph and the breaks by their sums, against those of
before (root ADR 0869): @test/golden/item-work.tsv@ is what the code before
that ADR gave.
-}
module ItemWorkSpec (itemWorkTests, itemRows) where

import Control.Monad (forM_)
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Lazy qualified as TL
import Data.Text.Lazy.Encoding qualified as TLE
import Data.Vector.Unboxed qualified as VU
import Fixtures (fs, look0, sp, sp0)
import Golem.Doc.IR (Inline, InlineF (..), RubyAnnotation (..), TcyContent (..), defaultRubyOptions)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (noBoxSource)
import Hedgehog (Gen, annotateShow, assert, cover, forAll, property, withTests, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

itemWorkTests :: TestTree
itemWorkTests =
  testGroup
    "The work on items (root ADR 0869)"
    [ goldenVsString "root ADR 0869 I1: the items of small paragraphs are those before the change" "test/golden/item-work.tsv" $
        pure (TLE.encodeUtf8 (TL.fromStrict itemRows)),
      testProperty "root ADR 0869 I2: the breaks by the sums are those by integers without a bound" $
        withTests 3000 . property $ do
          ps <- forAll genParams
          its <- forAll genItems
          widths <- forAll (Gen.list (Range.linear 1 3) (Sp <$> Gen.integral (Range.linear 0 400)))
          let lineWidth i = (widths <> repeat (last widths)) !! min i 3
              slow = breakByIntegers ps lineWidth its
          annotateShow slow
          cover 5 "one line" (length (brLines slow) == 1)
          cover 20 "two lines or more" (length (brLines slow) > 1)
          cover 5 "an overfull line" (any lineOverfull (brLines slow))
          fmap (\sums -> breakBySums sums ps lineWidth its) (itemSums ps its) === Just slow
          breakParagraph ps lineWidth its === slow,
      testProperty "root ADR 0869 I2: the same with lengths next to the limits" $
        withTests 1000 . property $ do
          ps <- forAll genParams
          its <- forAll (map widen <$> genItems)
          width <- forAll (Sp <$> Gen.integral (Range.linear 0 (2 ^ (40 :: Int) - 1)))
          let slow = breakByIntegers ps (const width) its
          assert (isJust (itemSums ps its))
          fmap (\sums -> breakBySums sums ps (const width) its) (itemSums ps its) === Just slow,
      testCase "root ADR 0869 I2: a paragraph that fits exactly, one that is 1 sp over, an empty one and one of a character" $
        forM_ [defaultParams, defaultParams {pPretolerance = -1, pTolerance = 0}] $ \ps ->
          forM_ [finish [], finish [box 100], finish [box 101], finish [box 40, glue 10 0 0, box 50], finish [box 40, glue 10 0 0, box 51], finish [box 40, glue 10 3 2, box 51]] $ \its -> do
            let slow = breakByIntegers ps (const 100) its
            fmap (\sums -> breakBySums sums ps (const 100) its) (itemSums ps its) @?= Just slow,
      testCase "root ADR 0869 I2, I3: a length of 2^40 - 1 is summed, one of 2^40 is not, either way" $
        forM_ lengthPlaces $ \(name, place) ->
          forM_ [1, -1] $ \sign -> do
            let (ps, its) = place (sign * (2 ^ (40 :: Int) - 1))
                (ps', its') = place (sign * 2 ^ (40 :: Int))
            assertBool (name <> " below") (isJust (itemSums ps its))
            assertBool (name <> " at") (isNothing (itemSums ps' its'))
            same ps its
            same ps' its',
      testCase "root ADR 0869 I2, I3: a stretch of 2^50 is summed, one of 1 sp more is not, either way" $
        forM_ [1, -1] $ \sign ->
          forM_ [\y -> (defaultParams, finish [box 5, glue 1 y 0, box 5]), \y -> (defaultParams {pEndStretch = y}, finish [box 5])] $ \place -> do
            let (ps, its) = place (sign * filStretch)
                (ps', its') = place (sign * (filStretch + 1))
            assertBool "at" (isJust (itemSums ps its))
            assertBool "over" (isNothing (itemSums ps' its'))
            same ps its
            same ps' its',
      testCase "root ADR 0869 I2, I3: widths and shrinks that come to 2^47 - 1 are summed, to 2^47 not" $ do
        -- 127 widths and one of a shrink, each 2^40 - 1, and what is left
        let most = 2 ^ (40 :: Int) - 1
            its left = replicate 126 (box most) <> [glue 0 0 most, box most, box left]
            left0 = 2 ^ (47 :: Int) - 1 - 128 * most
        fmap (VU.last . VU.map (\(w, _, z, _) -> w + z)) (itemSums defaultParams (its left0)) @?= Just (2 ^ (47 :: Int) - 1)
        assertBool "at" (isNothing (itemSums defaultParams (its (left0 + 1))))
        same defaultParams (finish (its left0))
        same defaultParams (finish (its (left0 + 1))),
      testCase "root ADR 0869 I2, I3: stretches that come to 2^58 - 1 are summed, to 2^58 not" $ do
        let its y = replicate 255 (glue 0 filStretch 0) <> [box 5, glue 0 y 0]
        assertBool "below" (isJust (itemSums defaultParams (its (filStretch - 1))))
        assertBool "at" (isNothing (itemSums defaultParams (its filStretch)))
        same defaultParams (finish (its (filStretch - 1)))
        same defaultParams (finish (its filStretch)),
      testCase "root ADR 0869 I3: a line of more fills than 64 bits hold the stretch of" $ do
        let its = finish (box 10 : replicate 8192 fillGlue <> [box 10])
        assertBool "not summed" (isNothing (itemSums defaultParams its))
        case brLines (breakParagraph defaultParams (const 100) its) of
          [l] -> do
            assertBool "a positive ratio" (lineRatio l > 0)
            assertBool "a positive ratio of the glue" (glueRatio l > 0)
          ls -> assertFailure (show (length ls) <> " lines")
    ]
  where
    same ps its =
      forM_ [0, 10, 2 ^ (39 :: Int), 2 ^ (40 :: Int) - 1] $ \width ->
        breakParagraph ps (const width) its @?= breakByIntegers ps (const width) its

box :: Sp -> Item
box w = boxWith w 0 0 0 0 True

boxWith :: Sp -> Sp -> Sp -> Sp -> Sp -> Bool -> Item
boxWith w ps pe es ee expandable = Box w (BoxContent "x" expandable ps pe 0 look0 es ee [] 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing)

-- | The items with the end of a paragraph.
finish :: [Item] -> [Item]
finish its = its <> [glue 0 filStretch 0, Penalty 0 (negate infPenalty) NoHyphen]

-- | A paragraph with a length at each place whose size has the limit.
lengthPlaces :: [(String, Sp -> (Params, [Item]))]
lengthPlaces =
  [ ("width of a box", \x -> (defaultParams, finish [box 5, glue 1 1 1, box x])),
    ("width of a glue", \x -> (defaultParams, finish [box 5, glue x 1 1, box 5])),
    ("shrink", \x -> (defaultParams, finish [box 5, glue 1 1 x, box 5])),
    ("width of a penalty", \x -> (defaultParams, finish [box 5, Penalty x 0 NoHyphen, box 5])),
    ("protrusion at the start", \x -> (protruding, finish [boxWith 5 x 0 0 0 True])),
    ("protrusion at the end", \x -> (protruding, finish [boxWith 5 0 x 0 0 True])),
    ("protrusion of a pattern hyphen", \x -> (protruding, finish [box 5, Penalty 1 0 (PatternHyphen x), box 5])),
    ("protrusion of a soft hyphen", \x -> (protruding, finish [box 5, Penalty 1 0 (SoftHyphen x), box 5])),
    ("edge at the start", \x -> (defaultParams, finish [boxWith 5 0 0 x 0 True])),
    ("edge at the end", \x -> (defaultParams, finish [boxWith 5 0 0 0 x True])),
    ("emergency stretch", \x -> (defaultParams {pEmergencyStretch = x}, finish [box 5]))
  ]
  where
    protruding = defaultParams {pProtrusion = True}

genParams :: Gen Params
genParams = do
  pre <- Gen.element [-1, 0, 100, 1000]
  tol <- Gen.element [0, 200, 2000, 9999]
  emergency <- Sp <$> Gen.element [0, 0, 5, 40]
  expansion <- Gen.element [Nothing, Just (20, 5), Just (50, 50), Just (3, 5), Just (10000, 1)]
  protrusion <- Gen.bool
  end <- Gen.element [0, 0, filStretch]
  pullIn <- Gen.bool
  limit <- Gen.element [Nothing, Just 1]
  penalties <- Gen.element [(10, 10000, 10000), (0, 0, 0), (100, 3000, 50)]
  let (line, double, adj) = penalties
  pure defaultParams {pPretolerance = pre, pTolerance = tol, pEmergencyStretch = emergency, pExpansion = expansion, pProtrusion = protrusion, pEndStretch = end, pPullInFirst = pullIn, pStretchLimit = limit, pLinePenalty = line, pDoubleHyphenDemerits = double, pAdjDemerits = adj}

genItems :: Gen [Item]
genItems = finish <$> Gen.list (Range.linear 0 40) genItem

genItem :: Gen Item
genItem =
  Gen.frequency
    [ (8, boxWith <$> small 0 90 <*> small (-4) 6 <*> small (-4) 6 <*> small (-9) 3 <*> small (-9) 3 <*> Gen.bool),
      (6, glue <$> small 0 12 <*> small 0 9 <*> small 0 5),
      (1, pure fillGlue),
      ( 4,
        Penalty
          <$> small 0 8
          <*> Gen.element [-infPenalty, -50, 0, 50, 50, 100, infPenalty]
          <*> Gen.choice [pure NoHyphen, pure ExplicitHyphen, PatternHyphen <$> small 0 4, SoftHyphen <$> small 0 4, pure (WrapMark "\x23CE")]
      )
    ]
  where
    small a b = Sp <$> Gen.integral (Range.linearFrom 0 a b)

-- | An item with its lengths near 2^40, in the proportions they had.
widen :: Item -> Item
widen = \case
  Box w c -> Box (large w) c {bcEdgeStart = large (bcEdgeStart c), bcEdgeEnd = large (bcEdgeEnd c), bcProtrudeStart = large (bcProtrudeStart c), bcProtrudeEnd = large (bcProtrudeEnd c)}
  Glue w y z k zw -> Glue (large w) (if y == filStretch then y else large y) (large z) k zw
  Penalty w p h -> Penalty (large w) p $ case h of
    PatternHyphen q -> PatternHyphen (large q)
    SoftHyphen q -> SoftHyphen (large q)
    _ -> h
  where
    large x = Sp (unSp x * 12216795864)

-- | A row for each item of each small paragraph, in horizontal and in vertical text.
itemRows :: Text
itemRows =
  T.unlines
    [ T.intercalate "\t" (name : direction : T.pack (show i) : fields item)
    | (name, inls) <- paragraphs,
      (direction, vertical) <- [("横", False), ("縦", True)],
      (i, item) <- zip [0 :: Int ..] (fst (composeInlines (defaultComposeEnv fs) {ceVertical = vertical, ceProtrusion = True} inls))
    ]
  where
    fields = \case
      Box w c -> ["box", bcText c, T.pack (show (boxKind c)), number w, number (bcEdgeStart c), number (bcEdgeEnd c), number (bcProtrudeStart c), number (bcProtrudeEnd c)]
      Glue w y z kind zw -> ["glue", T.pack (show kind), number w, number y, number z, number zw]
      Penalty w p hyphen -> ["penalty", T.pack (show p), number w, T.pack (show hyphen)]
    number = T.pack . show . unSp

paragraphs :: [(Text, [Inline])]
paragraphs =
  [ ("空", []),
    ("一字", [sp0 "漢"]),
    ("約物", [sp0 "「（漢）」、・字。――……々ー"]),
    ("和欧", [sp0 "和文 text と (paren)、a/b"]),
    ("半角の括弧", [sp0 "漢(字)漢 [字] {字}a(b)"]),
    ("数", [sp0 "12月3日、100円 第1"]),
    ("合成", [sp0 "e\x0301(か\x3099)\x0301\&漢"]),
    ("絵文字", [sp0 "漢\x2615\xFE0F字"]),
    ("語", [sp0 "\x2019tis don\x2019t well-known co\x2014op"]),
    ("ルビ", [sp0 "あ", Ruby sp () (RubyAnnotation [Text sp "漢"] "かん" Nothing defaultRubyOptions), sp0 "（い"]),
    ("縦中横", [sp0 "第", Tcy sp (TcyLiteral "12"), sp0 "月"]),
    ("コード", [sp0 "名", CharStyle sp "code" [sp0 "a_b/c--d (e)"], sp0 "。"]),
    ("アキ", [sp0 "（", Kern sp (1 / 4), sp0 "漢", Fill sp, sp0 "」"])
  ]
