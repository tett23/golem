-- | The outline of a wrapped figure on @figure (root ADR 0464).
module FigureOutlineSpec (tests) where

import Data.List (sort, tails)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..))
import Golem.Parser (parseAst)
import Golem.Project.PathData (Path (..))
import Golem.Project.Style.Types (OutlineDef (..), Style (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- a context with images/a.png and the outlines round (readable) and broken (not readable)
octx :: EvalContext
octx =
  baseCtx
    { ctxAssets = Map.fromList [(path, AssetPresent) | path <- ["images/a.png", "images/a.pdf", "images/a.gif", "images/web.webp"]],
      ctxStyle = (ctxStyle baseCtx) {stOutlines = Map.fromList [("round", OutlineDef (Right (Path []))), ("broken", OutlineDef (Left "閉じていない部分パスがあります"))]}
    }

run :: Text -> ([BlockBody], [(Text, Severity, Text)])
run src = let (ds, r) = evalSource octx src in (resultBodies r, [(diagCodeText d, diagSeverity d, diagMessage d) | d <- ds])

outlines :: Text -> [Maybe Text]
outlines src = [figOutline f | FigureBlock f <- fst (run src)]

-- Each flag introduces one error. Pairs whose conditions cannot both
-- hold are excluded. A known outline isolates the no-wrap warning.
figureWithErrors :: [Text] -> Text
figureWithErrors codes =
  T.unwords ("@figure" : source : alt <> web <> wrap <> width <> page <> rotate <> outline) <> "\n"
  where
    has = (`elem` codes)
    source
      | has "G02029" = "images/a.pdf"
      | has "G02074" = "images/a.gif"
      | otherwise = "images/a.png"
    alt = ["alt=x" | not (has "G02028")]
    web = ["web=images/web.webp" | has "G02073"]
    wraps = has "G02031" || has "G02285" && not (has "G02286")
    wrap
      | has "G02030" = ["wrap=left"]
      | wraps = ["wrap=start"]
      | otherwise = []
    width
      | has "G02133" = ["width=wrong"]
      | wraps && not (has "G02031") = ["width=4zw"]
      | otherwise = []
    page = ["page=0" | has "G02171"]
    rotate = ["rotate=45" | has "G02087"]
    outline
      | has "G02285" = ["outline=missing"]
      | has "G02286" = ["outline=round"]
      | otherwise = []

figureCodes :: [Text]
figureCodes = ["G02028", "G02029", "G02030", "G02031", "G02073", "G02074", "G02087", "G02133", "G02171", "G02285", "G02286"]

failedChecks :: Text -> [Text]
failedChecks src = sort [code | (code, _, _) <- snd (run src)]

figureArgumentTests :: [TestTree]
figureArgumentTests =
  [ testCase ("root ADR 0517 I1, root ADR 0568 I1: " <> T.unpack a <> " and " <> T.unpack b <> " once each") $
      failedChecks (figureWithErrors [a, b]) @?= [a, b]
  | a : rest <- tails figureCodes,
    b <- rest,
    (a, b)
      `notElem` [ ("G02029", "G02073"),
                  -- page= on a PDF is G02075, not G02171 (root ADR 0547)
                  ("G02029", "G02171"),
                  ("G02029", "G02074"),
                  ("G02030", "G02031"),
                  ("G02030", "G02286"),
                  ("G02031", "G02133"),
                  ("G02031", "G02286")
                ]
  ]
    <> [ testCase ("root ADR 0517 I4: " <> T.unpack code <> " retains its single diagnostic") $
           failedChecks (figureWithErrors [code]) @?= [code]
       | code <- figureCodes
       ]
    <> [ testCase "root ADR 0517 I1: written figure errors are available without loading the image" $ do
           let (file, _, _) = parseAst (FileId 1) "@figure images/a.gif rotate=45\n"
           sort (map diagCodeText (staticCommandDiagnostics octx {ctxAssets = Map.empty} file))
             @?= ["G02028", "G02074", "G02087"],
         testCase "root ADR 0517 I1: figure spreads defer only the checks that need the spread" $ do
           let src = "@figure images/a.png wrap=left **[{alt: \"x\", width: \"wrong\"}]\n"
               (file, _, _) = parseAst (FileId 1) src
           map diagCodeText (staticCommandDiagnostics octx file) @?= ["G02030"]
           failedChecks src @?= ["G02030", "G02133"],
         testCase "root ADR 0517 I3: invalid wrap with no width leaves out G02031" $
           failedChecks "@figure images/a.png alt=x wrap=left\n" @?= ["G02030"],
         testCase "root ADR 0517 I3: rotate and wrap conflict only when both values are known" $ do
           failedChecks "@figure images/a.png alt=x wrap=start width=4zw rotate=45\n" @?= ["G02087"]
           failedChecks "@figure images/a.png alt=x wrap=left width=4zw rotate=true\n" @?= ["G02030"]
       ]

tests :: TestTree
tests =
  testGroup
    "the outline of @figure (root ADR 0464)"
    $ [ testCase "root ADR 0464 I1: a figure without outline has none" $ do
          outlines "@figure images/a.png alt=x wrap=start width=10zw\n" @?= [Nothing]
          snd (run "@figure images/a.png alt=x wrap=start width=10zw\n") @?= [],
        testCase "root ADR 0464: a wrapped figure keeps the name of its outline" $ do
          outlines "@figure images/a.png alt=x wrap=end width=10zw outline=round\n" @?= [Just "round"]
          snd (run "@figure images/a.png alt=x wrap=end width=10zw outline=round\n") @?= [],
        testCase "root ADR 0464 I6: an outline style.toml has, though it cannot be read, is no error of the figure (G03300 is at the style)" $
          snd (run "@figure images/a.png alt=x wrap=end width=10zw outline=broken\n") @?= [],
        testCase "root ADR 0464 I1, I6: outline=missing is G02285, and the figure is set by its rectangle" $ do
          let (bs, ds) = run "@figure images/a.png alt=x wrap=start width=10zw outline=missing\n"
          ds @?= [("G02285", Error, "輪郭 missing がありません")]
          [(figWrap f, figOutline f) | FigureBlock f <- bs] @?= [(Just WrapStart, Nothing)],
        testCase "root ADR 0464 I6: outline on a figure without wrap is the warning G02286, and the outline is not used" $ do
          let (bs, ds) = run "@figure images/a.png alt=x outline=round\n"
          ds @?= [("G02286", Warning, "outline は wrap のある図版にだけ使います")]
          [figOutline f | FigureBlock f <- bs] @?= [Nothing],
        testCase "root ADR 0517 I1: unknown outline without wrap has both diagnostics" $
          failedChecks "@figure images/a.png alt=x outline=missing\n" @?= ["G02285", "G02286"],
        testCase "root ADR 0464 I6: each @figure with an outline that is missing is one G02285, each without wrap one G02286" $
          [c | (c, _, _) <- snd (run "@figure images/a.png alt=x wrap=start width=10zw outline=missing\n\n@figure images/a.png alt=x wrap=start width=10zw outline=missing\n\n@figure images/a.png alt=y outline=round\n\n@figure images/a.png alt=z outline=round\n")]
            @?= ["G02285", "G02285", "G02286", "G02286"]
      ]
      <> figureArgumentTests
