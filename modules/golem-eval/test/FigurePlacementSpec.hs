-- | The arguments of @figure that place it and its caption (root ADR 0509).
module FigurePlacementSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..))
import Golem.Syntax (Diagnostic (..), spanStart)
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- a context with images/a.png
pctx :: EvalContext
pctx = baseCtx {ctxAssets = Map.fromList [("images/a.png", AssetPresent)]}

run :: Text -> ([BlockBody], [Text])
run src = let (ds, r) = evalSource pctx src in (resultBodies r, map diagCodeText ds)

placements :: Text -> [FigurePlacement]
placements src = [figPlacement f | FigureBlock f <- fst (run src)]

tests :: TestTree
tests =
  testGroup
    "the arguments of @figure that place it and its caption (root ADR 0509)"
    [ testCase "root ADR 0509 I3: a figure without them has none" $ do
        placements "@figure images/a.png alt=x\n" @?= [noPlacement]
        snd (run "@figure images/a.png alt=x\n") @?= [],
      testCase "root ADR 0509: each value of caption-position and caption-align, and caption-gap as written" $ do
        placements "@figure images/a.png alt=x caption-position=above caption-align=center caption-gap=1zw\n" @?= [FigurePlacement (Just FigCaptionAbove) (Just FigCaptionCenter) (Just "1zw") Nothing False Nothing Nothing Nothing Nothing Nothing]
        placements "@figure images/a.png alt=x caption-position=below caption-align=start caption-gap=0\n" @?= [FigurePlacement (Just FigCaptionBelow) (Just FigCaptionStart) (Just "0") Nothing False Nothing Nothing Nothing Nothing Nothing]
        placements "@figure images/a.png alt=x caption-position=side caption-align=end caption-gap=3mm\n" @?= [FigurePlacement (Just FigCaptionSide) (Just FigCaptionEnd) (Just "3mm") Nothing False Nothing Nothing Nothing Nothing Nothing],
      testCase "root ADR 0509 I6: caption-position=left is G02305 once, and the figure is left out" $ do
        run "@figure images/a.png alt=x caption-position=left\n" @?= ([], ["G02305"]),
      testCase "root ADR 0509 I6: caption-align=middle is G02306 once" $
        snd (run "@figure images/a.png alt=x caption-align=middle\n") @?= ["G02306"],
      testCase "root ADR 0509 I6: a caption-gap that is no dimension is G02307 once" $ do
        snd (run "@figure images/a.png alt=x caption-gap=wide\n") @?= ["G02307"]
        snd (run "@figure images/a.png alt=x caption-gap=10%\n") @?= ["G02307"],
      testCase "root ADR 0509 I6: a negative caption-gap is G02308 once, not G02307" $
        snd (run "@figure images/a.png alt=x caption-gap=\"-1zw\"\n") @?= ["G02308"],
      testCase "root ADR 0509 I6: each cause of a figure is reported, each at once" $
        snd (run "@figure images/a.png alt=x caption-position=left caption-align=middle caption-gap=wide\n") @?= ["G02305", "G02306", "G02307"],
      testCase "root ADR 0509: split keeps the number of the parts" $ do
        map fpSplit (placements "@figure images/a.png alt=x split=2\n") @?= [Just 2]
        map fpSplit (placements "@figure images/a.png alt=x split=4 width=10zw\n") @?= [Just 4],
      testCase "root ADR 0509 I6: a split that is no integer is G02309 once" $ do
        run "@figure images/a.png alt=x split=two\n" @?= ([], ["G02309"])
        snd (run "@figure images/a.png alt=x split=2.5\n") @?= ["G02309"],
      testCase "root ADR 0509 I6: a split less than 2 is G02310 once, not G02309" $ do
        run "@figure images/a.png alt=x split=1\n" @?= ([], ["G02310"])
        snd (run "@figure images/a.png alt=x split=0\n") @?= ["G02310"]
        snd (run "@figure images/a.png alt=x split=-2\n") @?= ["G02310"],
      testCase "root ADR 0509 I6: split with wrap or with rotate is G02312 once for each pair" $ do
        run "@figure images/a.png alt=x split=2 wrap=start width=10zw\n" @?= ([], ["G02312"])
        snd (run "@figure images/a.png alt=x split=2 rotate=true\n") @?= ["G02312"]
        snd (run "@figure images/a.png alt=x split=2 rotate=true wrap=start width=10zw\n") @?= ["G02312", "G02312", "G02312"],
      testCase "root ADR 0513 I1: a figure with k pairs that cannot go together has k G02312" $ do
        let g02312 src = length (filter (== "G02312") (snd (run src)))
        g02312 "@figure images/a.png alt=x split=2 wrap=start width=10zw\n" @?= 1
        g02312 "@figure images/a.png alt=x split=2 rotate=true wrap=start width=10zw\n" @?= 3,
      testCase "root ADR 0513 I2: G02312 is at the later of the two arguments in the source" $ do
        let at src = [T.drop (spanStart (diagSpan d)) src | let (ds, _) = evalSource pctx src, d <- ds, diagCodeText d == "G02312"]
            starts = map (T.takeWhile (/= '='))
        starts (at "@figure images/a.png alt=x split=2 wrap=start width=10zw\n") @?= ["wrap"]
        starts (at "@figure images/a.png alt=x wrap=start width=10zw split=2\n") @?= ["split"]
        starts (at "@figure images/a.png alt=x rotate=true split=2\n") @?= ["split"],
      testCase "root ADR 0509: spread and extent as written" $ do
        map (\p -> (fpSpread p, fpExtent p)) (placements "@figure images/a.png alt=x spread=true\n") @?= [(True, Nothing)]
        map (\p -> (fpSpread p, fpExtent p)) (placements "@figure images/a.png alt=x extent=bleed\n") @?= [(False, Just ExtentBleed)]
        map (\p -> (fpSpread p, fpExtent p)) (placements "@figure images/a.png alt=x spread=false extent=trim\n") @?= [(False, Just ExtentTrim)],
      testCase "root ADR 0509 I6: an extent that is neither trim nor bleed is G02311 once" $
        run "@figure images/a.png alt=x extent=page\n" @?= ([], ["G02311"]),
      testCase "root ADR 0509 I6, root ADR 0513 I1: split=2 spread=true wrap=start is three G02312, one for each pair" $
        filter (== "G02312") (snd (run "@figure images/a.png alt=x split=2 spread=true wrap=start\n")) @?= ["G02312", "G02312", "G02312"],
      testCase "root ADR 0513 I1, I2: split=2 spread=true is one G02312 at spread; spread=true split=2 one at split" $ do
        let at src = [T.takeWhile (/= '=') (T.drop (spanStart (diagSpan d)) src) | let (ds, _) = evalSource pctx src, d <- ds, diagCodeText d == "G02312"]
        at "@figure images/a.png alt=x split=2 spread=true\n" @?= ["spread"]
        at "@figure images/a.png alt=x spread=true split=2\n" @?= ["split"],
      testCase "root ADR 0509 I6: extent and spread with wrap, rotate or width are G02312" $ do
        snd (run "@figure images/a.png alt=x extent=trim width=10zw\n") @?= ["G02312"]
        snd (run "@figure images/a.png alt=x spread=true rotate=true\n") @?= ["G02312"],
      testCase "root ADR 0509 I6: extent=trim caption-position=side is G02313 once" $ do
        run "@figure images/a.png alt=x extent=trim caption-position=side\n" @?= ([], ["G02313"])
        snd (run "@figure images/a.png alt=x spread=true caption-position=side\n") @?= ["G02313"]
        snd (run "@figure images/a.png alt=x spread=false caption-position=side\n") @?= [],
      testCase "root ADR 0509 I6: each figure reports its own" $
        snd (run "@figure images/a.png alt=x caption-position=left\n\n@figure images/a.png alt=y caption-position=top\n") @?= ["G02305", "G02305"],
      testCase "root ADR 0641: @figure align, space-before, space-after and invalid align G03430" $ do
        placements "@figure images/a.png alt=x align=center space-before=1 space-after=1zw\n" @?= [FigurePlacement Nothing Nothing Nothing Nothing False Nothing Nothing (Just FigCaptionCenter) (Just "1") (Just "1zw")]
        snd (run "@figure images/a.png alt=x align=middle\n") @?= ["G03430"]
    ]
