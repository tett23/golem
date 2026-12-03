-- | The arguments of @figure that place it and its caption (root ADR 0509).
module FigurePlacementSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..))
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
        placements "@figure images/a.png alt=x caption-position=above caption-align=center caption-gap=1zw\n" @?= [FigurePlacement (Just FigCaptionAbove) (Just FigCaptionCenter) (Just "1zw")]
        placements "@figure images/a.png alt=x caption-position=below caption-align=start caption-gap=0\n" @?= [FigurePlacement (Just FigCaptionBelow) (Just FigCaptionStart) (Just "0")]
        placements "@figure images/a.png alt=x caption-position=side caption-align=end caption-gap=3mm\n" @?= [FigurePlacement (Just FigCaptionSide) (Just FigCaptionEnd) (Just "3mm")],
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
      testCase "root ADR 0509 I6: each figure reports its own" $
        snd (run "@figure images/a.png alt=x caption-position=left\n\n@figure images/a.png alt=y caption-position=top\n") @?= ["G02305", "G02305"]
    ]
