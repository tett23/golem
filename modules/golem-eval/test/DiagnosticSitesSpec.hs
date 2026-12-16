{- | Diagnostic sites of the evaluator that no other test reaches:
G02046 for a @style body whose paragraphs all come out empty, G03157
for an aki amount in a dimension of @style-def, and G03146 and G03013 for
the name and the swatches of a gradient of @style-def (root ADR 0547).
-}
module DiagnosticSitesSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Project.Style.Types (LineBreaks (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

ctx :: EvalContext
ctx =
  baseCtx
    { ctxParaStyles = Map.fromList [("body", JoinLines), ("verse", KeepLines)]
    }

-- | The code, message, start and end of each diagnostic of the parser and the evaluator.
diags :: Text -> [(Text, Text, Int, Int)]
diags = map diagSite . fst . evalSource ctx

blocks :: Text -> [BlockBody]
blocks = resultBodies . evalResult ctx

styleBodyTests :: TestTree
styleBodyTests =
  testGroup
    "G02046: a @style body with no paragraph left"
    [ testCase "a keep-lines body whose only line is an unknown command reports G02022 and then G02046 on the @style" $
        diags "@style verse\n  [nope]\n"
          @?= [ ("G02022", "未知のコマンドです: nope", 16, 20),
                ("G02046", "@style の本体に段落がありません", 0, 22)
              ],
      testCase "the @style with no paragraph left makes no block" $
        blocks "@style verse\n  [nope]\n" @?= []
    ]

styleDefTests :: TestTree
styleDefTests =
  testGroup
    "G03157: an aki amount where @style-def wants a dimension (docs/adr ADR 0019, root ADR 0547)"
    [ testCase "root ADR 0547 I2, I3: an aki name in indent is G03157 (ADR 0019: indent = 二分)" $
        [c | (c, _, _, _) <- diags "@style-def paragraph letter indent=二分\n\nx\n"] @?= ["G03157"],
      testCase "the message names the value and how to write a dimension" $
        [m | (_, m, _, _) <- diags "@style-def paragraph letter indent=二分\n\nx\n"]
          @?= ["@style-def の値が不正です: アキの量の指定が正しくありません: アキの量の名前と百分率は、アキの量を書く欄でだけ使えます。寸法は 0.5zw や 2mm のように書きます: 二分 (indent)"],
      testCase "ADR 0346 I4: an undefined layout value points at its use" $
        [(c, start, end) | (c, _, start, end) <- diags "@style-def paragraph letter indent=missing\n\nx\n"] @?= [("G03257", 35, 42)]
    ]

gradientTests :: TestTree
gradientTests =
  testGroup
    "a gradient of @style-def (root ADR 0547)"
    [ testCase "root ADR 0547 I2, I3: a name of the wrong form is G03146" $
        [c | (c, _, _, _) <- diags "@style-def gradient Dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:red, 1:blue\"\n\nx\n"] @?= ["G03146"],
      testCase "root ADR 0547 I2, I3: a missing swatch of a stop is G03013" $
        [c | (c, _, _, _) <- diags "@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:nosuch, 1:nosuch\"\n\nx\n"] @?= ["G03013"]
    ]

tests :: TestTree
tests = testGroup "diagnostic sites" [styleBodyTests, styleDefTests, gradientTests]
