-- | The line styles and the paths of style.toml (root ADR 0525).
module PathsSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Sp (..))
import Golem.Project.PathData (Path (..), Segment (..), SubPath (..))
import Golem.Project.Style.Checks (parseStyle, pathStyleWarnings)
import Golem.Project.Style.Types (FrameDef (..), FrameXFrom (..), LineStyleDef (..), MasterDef (..), PathDef (..), RuleStyle (..), Style (..))
import Golem.Syntax
import Support (offsetOf)
import Test.Tasty
import Test.Tasty.HUnit

page :: Text -> Text
page layout = "[page]\nsize = \"A4\"\n" <> layout <> "[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", " <> (if layout == "" then "gutter" else "left") <> " = \"25mm\" }\n"

facing :: Text -> Text
facing = (page "" <>)

single :: Text -> Text
single = (page "layout = \"single\"\n" <>)

errors :: Text -> [(DiagnosticCode, Int)]
errors src = either (map (\d -> (diagCode d, spanStart (diagSpan d)))) (const []) (parseStyle (FileId 0) src)

codes :: Text -> [DiagnosticCode]
codes = map fst . errors

styleOf :: Text -> Style
styleOf src = either (error . show) id (parseStyle (FileId 0) src)

warnings :: Text -> [(DiagnosticCode, Severity)]
warnings src = [(diagCode d, diagSeverity d) | d <- pathStyleWarnings (FileId 0) src (styleOf src)]

rect :: Text
rect = "x = \"0mm\"\ny = \"0mm\"\nwidth = \"10mm\"\nheight = \"10mm\"\n"

tests :: TestTree
tests =
  testGroup
    "the line styles and the paths of style.toml (root ADR 0525)"
    [ testCase "root ADR 0525: a line style has the weight, the swatch and the style of a rule spec, 0.3pt solid by default" $ do
        let s = styleOf (facing "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[line-styles.a]\n[line-styles.b]\nweight = \"1pt\"\ncolor = \"red\"\nstyle = \"dashed\"\n")
        Map.lookup "a" (stLineStyles s) @?= Just (LineStyleDef (Sp 19661) Nothing RuleSolid)
        Map.lookup "b" (stLineStyles s) @?= Just (LineStyleDef (Sp 65536) (Just "red") (RuleDashed (Sp 196608) (Sp 131072))),
      testCase "root ADR 0525: the keys of a line style are checked as those of a rule spec (G03006), other keys are unknown" $
        forM_
          [ "weight = \"0pt\"\n",
            "style = \"zigzag\"\n",
            "dash = \"1pt\"\n",
            "length = \"10mm\"\n",
            "space-before = \"1pt\"\n"
          ]
          $ \body -> codes (facing ("[line-styles.a]\n" <> body)) @?= [DiagnosticCode "G03006"],
      testCase "root ADR 0525: the swatch of a line style must be there (G03013)" $
        codes (facing "[line-styles.a]\ncolor = \"none-such\"\n") @?= [DiagnosticCode "G03013"],
      testCase "root ADR 0525: the names of line styles and of paths are style names (G03006)" $ do
        codes (facing "[line-styles.Bad]\n") @?= [DiagnosticCode "G03006"]
        codes (facing "[paths.Bad]\npath = \"M 0 0 L 1 0\"\n") @?= [DiagnosticCode "G03006"],
      testCase "root ADR 0525: a path is read in its unit, open or closed, with x-from and line-style" $ do
        let s = styleOf (facing "[line-styles.l]\n[paths.a]\npath = \"M 0 0 L 1 0 M 0 1 L 1 1 L 1 2 Z\"\nunit = \"pt\"\nx-from = \"outside\"\nline-style = \"l\"\n")
        Map.lookup "a" (stPaths s)
          @?= Just
            ( PathDef
                (Just (Path [SubPath (0, 0) [LineTo (65536, 0)] False, SubPath (0, 65536) [LineTo (65536, 65536), LineTo (65536, 131072)] True]))
                FromOutside
                (Just "l")
            ),
      testCase "root ADR 0525: a master page keeps the names of its paths in order, a frame its line style" $ do
        let s = styleOf (facing ("[line-styles.l]\n[frames.f]\n" <> rect <> "line-style = \"l\"\n[paths.a]\npath = \"M 0 0 L 1 0\"\n[paths.b]\npath = \"M 0 0 L 1 0\"\n[masters.body]\npaths = [\"b\", \"a\"]\n"))
        fmap mdPaths (Map.lookup "body" (stMasters s)) @?= Just ["b", "a"]
        fmap frLineStyle (Map.lookup "f" (stFrames s)) @?= Just (Just "l"),
      testCase "root ADR 0525 I9: a path without path is G03309, once" $ do
        let src = facing "[paths.a]\nunit = \"pt\"\n"
        errors src @?= [(DiagnosticCode "G03309", offsetOf src "a]\nunit")],
      testCase "root ADR 0525 I9: two names of the paths of a master page that [paths] does not have are two G03310" $
        codes (facing "[masters.body]\npaths = [\"x\", \"y\"]\n") @?= [DiagnosticCode "G03310", DiagnosticCode "G03310"],
      testCase "root ADR 0525 I9: a line-style that [line-styles] does not have is G03311 at each value" $ do
        let src = facing ("[frames.f]\n" <> rect <> "line-style = \"none-such\"\n[paths.a]\npath = \"M 0 0 L 1 0\"\nline-style = \"none-such\"\n")
        map fst (errors src) @?= [DiagnosticCode "G03311", DiagnosticCode "G03311"]
        map snd (errors src) @?= [offsetOf src "\"none-such\"\n[paths", T.length src - T.length "\"none-such\"\n"],
      testCase "root ADR 0525 I9: a subpath of no length is G03312, for each subpath" $
        codes (facing "[paths.a]\npath = \"M 1 1 L 1 1 M 2 2 L 3 3 M 4 4 L 4 4\"\n") @?= [DiagnosticCode "G03312", DiagnosticCode "G03312"],
      testCase "root ADR 0525: x-from inside or outside of a path in the single-page mode is G03288, as for a frame" $
        forM_ ["inside", "outside"] $ \side ->
          codes (single ("[paths.a]\npath = \"M 0 0 L 1 0\"\nx-from = \"" <> side <> "\"\n")) @?= [DiagnosticCode "G03288"],
      testCase "root ADR 0525 I9: a path of a master page without a line style is G03313, a warning, once for each name" $ do
        let src = facing "[line-styles.l]\n[paths.a]\npath = \"M 0 0 L 1 0\"\n[paths.b]\npath = \"M 0 0 L 1 0\"\nline-style = \"l\"\n[masters.body]\npaths = [\"a\", \"b\"]\n"
        codes src @?= []
        warnings src @?= [(DiagnosticCode "G03313", Warning)],
      testCase "root ADR 0525 I2: [paths] and [line-styles] used by nothing put out nothing" $ do
        let src = facing "[line-styles.l]\n[paths.a]\npath = \"M 0 0 L 1 0\"\n"
        codes src @?= []
        warnings src @?= []
    ]
