{- | The figures a block command of .emet returns (root ADR 0439): a
figure of its own at the top of the output, without a web image, whose
source is an SVG in a data: source; any other figure is E06104.
-}
module GmFigureSpec (gmFigureTests, gmPathTests) where

import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Golem.Doc.IR (Block (..), BlockBody (..), Figure (..), FigureSource (..), LocatedText (..), PathDecl (..), PathRef (..), noPlacement)
import Golem.Emet
import Golem.Emet.Gm (functionNamespaces)
import Golem.Emet.IR (decodeBlocks, encodeBlocks, runEnc)
import Golem.Eval.Functions (BlockFunction (..), FunctionNamespace (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

svg :: Text
svg = "data:image/svg+xml,<svg xmlns=\\\"http://www.w3.org/2000/svg\\\"></svg>"

figure :: Text -> Text -> Text
figure src web = "Block.FigureBlock (Block.Figure (Block.FigureFile \"" <> src <> "\") " <> web <> " \"x\" Nothing Nothing [] Nothing False True)"

-- | Calls the block command fig of main.emet without arguments or a body.
callFig :: Text -> IO (Either [Diagnostic] [Block])
callFig src = case load ("import Golem.Block\npub block fig :: Blocks\nfig = " <> src <> "\n") of
  (ds, Just p) | not (any isError ds) -> case Map.lookup "main.emet" (functionNamespaces noHandlers p) >>= Map.lookup "fig" . fnBlock of
    Just f -> pure (bfCall f [] Nothing [] callSpan)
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
        fmap (map (\(Block _ _ _ b) -> case b of FigureBlock f -> figSource f; _ -> FigureFile "")) r @?= Right [FigureFile "data:image/svg+xml,<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"],
      testCase "root ADR 0439 I7: a figure of a file of the project is E06104" $
        callFig ("[" <> figure "images/a.svg" "Nothing" <> "]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0439 I7: a figure of PNG in a data: source is E06104" $
        callFig ("[" <> figure "data:image/png,x" "Nothing" <> "]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0439 I7: a figure with a web image is E06104" $
        callFig ("[" <> figure svg "(Just \"images/a.png\")" <> "]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0439 I7: a figure in a bulleted list is E06104" $
        callFig ("[Block.BulletList [Block.ListItem Nothing [" <> figure svg "Nothing" <> "]]]") >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0701 I1, I2: file and tikz figure sources round trip through Emet" $ do
        let tikzFig = Figure (FigureTikz [LocatedText (SrcSpan (FileId 0) 10 20) "\\draw (0,0) -- (1,0);"] (Just (LocatedText (SrcSpan (FileId 0) 2 9) "scale=1"))) Nothing "diag" Nothing Nothing [] Nothing False False Nothing noPlacement
            fileFig = Figure (FigureFile "images/a.png") Nothing "alt" Nothing Nothing [] Nothing False False Nothing noPlacement
            bs = [Block callSpan Nothing Nothing (FigureBlock tikzFig), Block callSpan Nothing Nothing (FigureBlock fileFig)]
            (r, carried) = runEnc (encodeBlocks bs)
        decodeBlocks carried callSpan r @?= Right bs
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
        callFig "[Block.Heading 1 (Block.HeadingAttrs Nothing Nothing False False) []]" >>= (@?= ["E06104"]) . codesOfCall,
      testCase "root ADR 0580 I1: a block command can return Pdf.Program" $
        let src =
              "import Golem.Pdf\n"
                <> "pub block prog :: Pdf.Program\n"
                <> "prog = Pdf.Program 40 30 \"pdf art\" [Pdf.MoveTo 0 0, Pdf.LineTo 40 30, Pdf.Stroke]\n"
         in case load src of
              (ds, Just p)
                | not (any isError ds) ->
                    assertBool "prog exported" (isJust (Map.lookup "main.emet" (functionNamespaces noHandlers p) >>= Map.lookup "prog" . fnBlock))
              (ds, _) -> assertFailure (show ds)
    ]
