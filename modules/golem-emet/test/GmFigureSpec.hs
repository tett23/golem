{- | The figures a block command of .emet returns (root ADR 0439): a
figure of its own at the top of the output, without a web image, whose
source is an SVG in a data: source; any other figure is E06104.
-}
module GmFigureSpec (gmFigureTests, gmPathTests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR (Block (..), BlockBody (..), Figure (..), PathDecl (..), PathRef (..))
import Golem.Emet
import Golem.Emet.Gm (functionNamespaces)
import Golem.Eval.Functions (BlockFunction (..), FunctionNamespace (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

svg :: Text
svg = "data:image/svg+xml,<svg xmlns=\\\"http://www.w3.org/2000/svg\\\"></svg>"

figure :: Text -> Text -> Text
figure src web = "Block.FigureBlock (Block.Figure \"" <> src <> "\" " <> web <> " \"x\" Nothing Nothing [] Nothing False True)"

-- | Calls the block command fig of main.emet without arguments or a body.
callFig :: Text -> IO (Either [Diagnostic] [Block])
callFig src = case load ("import Golem.Block\npub block fig :: Blocks\nfig = " <> src <> "\n") of
  (ds, Just p) | not (any isError ds) -> case Map.lookup "main.emet" (functionNamespaces noHandlers p) >>= Map.lookup "fig" . fnBlock of
    Just f -> pure (bfCall f [] [] callSpan)
    Nothing -> assertFailure "no block command fig" >> fail "unreachable"
  (ds, _) -> assertFailure (show ds) >> fail "unreachable"

codesOfCall :: Either [Diagnostic] [Block] -> [Text]
codesOfCall = either (\ds -> [c | DiagnosticCode c <- map diagCode ds]) (const [])

gmFigureTests :: TestTree
gmFigureTests =
  testGroup
    "the figures of block commands (root ADR 0439)"
    [ testCase "root ADR 0439 I7: a figure of an SVG in a data: source passes as it is" $ do
        r <- callFig ("[" <> figure svg "Nothing" <> "]")
        fmap (map (\(Block _ _ _ b) -> case b of FigureBlock f -> figSource f; _ -> "")) r @?= Right ["data:image/svg+xml,<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"],
      testCase "root ADR 0439 I7: a figure of a file of the project is E06104" $
        callFig ("[" <> figure "images/a.svg" "Nothing" <> "]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0439 I7: a figure of PNG in a data: source is E06104" $
        callFig ("[" <> figure "data:image/png,x" "Nothing" <> "]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0439 I7: a figure with a web image is E06104" $
        callFig ("[" <> figure svg "(Just \"images/a.png\")" <> "]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0439 I7: a figure in a bulleted list is E06104" $
        callFig ("[Block.BulletList [Block.ListItem Nothing [" <> figure svg "Nothing" <> "]]]") >>= (@?= ["E06104"]) . codesOfCall
    ]

-- | The paths a block command of .emet returns (root ADR 0525).
gmPathTests :: TestTree
gmPathTests =
  testGroup
    "the paths of block commands (root ADR 0525)"
    [ testCase "root ADR 0525 I8: a block command returns a path declared, which passes as it is for the evaluation to take" $ do
        r <- callFig "[Block.PathBlock (Block.PathDeclared \"M 0 0 L 10 0\" \"mm\" \"left\" (Just \"rule\"))]"
        fmap (map (\(Block _ _ _ b) -> b)) r @?= Right [PathBlock (PathDeclared (PathDecl "M 0 0 L 10 0" "mm" "left" (Just "rule")))],
      testCase "root ADR 0579 I1: a painted path preserves its name when crossing from Emet" $ do
        r <- callFig "[Block.PathBlock (Block.PathPainted \"M 0 0 L 10 0 L 0 10 Z\" \"mm\" \"left\" Nothing (Block.GradientFill \"dusk\"))]"
        fmap (map (\(Block _ _ _ b) -> b)) r @?= Right [PathBlock (PathPainted (PathDecl "M 0 0 L 10 0 L 0 10 Z" "mm" "left" Nothing) "dusk")],
      testCase "root ADR 0525: a path by a number its body does not have is E06104" $
        callFig "[Block.PathBlock (Block.PathNumber 1)]" >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0611 I5: a pub block of a project that returns Block.Heading is one E06104, none of E06130 to E06134" $
        callFig "[Block.Heading 1 (Block.HeadingAttrs Nothing Nothing False False) []]" >>= (@?= ["E06104"]) . codesOfCall
    ]
