-- | @master, which selects the master page of the pages that follow (root ADR 0530).
module MasterSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Project.Style.Types (MasterDef (..), Style (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A context whose style has the master pages a and second-page.
mctx :: EvalContext
mctx = baseCtx {ctxStyle = (ctxStyle baseCtx) {stMasters = masters, stMasterDefs = masters}}
  where
    masters = Map.fromList [(n, MasterDef Nothing Nothing Nothing [] [] Nothing Nothing) | n <- ["a", "second-page"]]

-- | The kinds of the blocks (p for a paragraph, the name of a MasterBlock) and the codes and starts of the diagnostics.
run :: Text -> ([Text], [(Text, Int)])
run src = let (ds, r) = evalSource mctx src in (map kind (resultBodies r), [(diagCodeText d, spanStart (diagSpan d)) | d <- ds])
  where
    kind = \case
      MasterBlock n -> "master " <> n
      Paragraph _ _ -> "p"
      _ -> "other"

tests :: TestTree
tests =
  testGroup
    "@master (root ADR 0530)"
    [ testCase "root ADR 0530 I2: @master and a name of [masters] is a MasterBlock of the name, in its place" $ do
        run "前。\n\n@master second-page\n\n後。\n" @?= (["p", "master second-page", "p"], [])
        fst (run "@master a\n") @?= ["master a"],
      testCase "root ADR 0530 I7: @master without a name, with two names or with a body is G02333 alone, and the @master is dropped" $ do
        run "@master\n\n本文。\n" @?= (["p"], [("G02333", 0)])
        fst (run "@master a second-page\n") @?= []
        snd (run "@master a second-page\n") @?= [("G02333", 0)]
        fst (run "@master a\n  本文。\n") @?= []
        snd (run "@master a\n  本文。\n") @?= [("G02333", 0)]
        snd (run "@master key=a\n") @?= [("G02333", 0)],
      testCase "root ADR 0530 I7: @master of a name [masters] does not have is G02334 alone, and the @master is dropped" $ do
        run "@master none-such\n" @?= ([], [("G02334", 0)])
        snd (run "@master a\n\n@master none-such\n\n@master other\n") @?= [("G02334", 11), ("G02334", 30)]
    ]
