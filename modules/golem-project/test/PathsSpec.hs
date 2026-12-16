-- | The line styles and the paths of style.toml (root ADR 0525).
module PathsSpec (tests) where

import Control.Monad (forM_)
import Data.List (sort)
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

guide :: Text -> Text
guide d = "[paths.guide]\nunit = \"pt\"\npath = \"" <> d <> "\"\n"

guidePath :: Text -> Maybe Path
guidePath src = pdPath =<< Map.lookup "guide" (stPaths (styleOf (facing src)))

anchoredFrame :: Text -> Text -> Text
anchoredFrame p a =
  "[frames.box]\n" <> rect <> "position-anchor = { path = \"" <> p <> "\", point = \"" <> a <> "\" }\n"

pt :: (Integer, Integer) -> (Sp, Sp)
pt (x, y) = (Sp (65536 * x), Sp (65536 * y))

anchorTests :: TestTree
anchorTests =
  testGroup
    "path anchors (root ADR 0571)"
    [ testCase "root ADR 0571 I1, I2: names resolve in the original subpaths without changing the path" $ do
        let base = guide "M 0 0 L 5 0 Z M 1 2 C 2 3 3 4 4 5 L 1 2 Z"
            src = base <> "anchors = { start = [2, 1], end = [2, 2], explicit = [2, 3], other-name = [2, 3] }\n"
        guidePath src @?= guidePath base
        fmap pdAnchors (Map.lookup "guide" (stPaths (styleOf (facing src))))
          @?= Just (Map.fromList [("start", pt (1, 2)), ("end", pt (4, 5)), ("explicit", pt (1, 2)), ("other-name", pt (1, 2))])
        codes (facing (src <> anchoredFrame "guide" "end")) @?= [],
      testCase "root ADR 0571 I1, I4: range errors point at the subpath or node integer" $ do
        let bad body = facing (guide "M 0 0 L 10 10 Z" <> body)
            check src needle = errors src @?= [(DiagnosticCode "G03324", offsetOf src needle)]
        check (bad "anchors = { edge = [0, 1] }\n") "0, 1]"
        check (bad "anchors = { edge = [2, 1] }\n") "2, 1]"
        check (bad "anchors = { edge = { at = [1, 3] } }\n") "3]",
      testCase "root ADR 0571 I4: references to an absent path and anchor point at the corresponding field" $ do
        let named = guide "M 0 0 L 10 10" <> "anchors = { edge = [1, 2] }\n"
            absentPath = facing (named <> anchoredFrame "missing" "edge")
            absentPoint = facing (named <> anchoredFrame "guide" "missing")
        errors absentPath @?= [(DiagnosticCode "G03325", offsetOf absentPath "\"missing\"")]
        errors absentPoint @?= [(DiagnosticCode "G03326", offsetOf absentPoint "\"missing\"")],
      testCase "root ADR 0571 I4: invalid referenced paths and anchors do not add a reference error" $ do
        let src d a = facing (guide d <> a <> anchoredFrame "guide" "edge")
        codes (src "M 0 0 invalid" "anchors = { edge = [1, 1] }\n") @?= [DiagnosticCode "G03006"]
        codes (src "M 0 0 L 10 10" "anchors = { edge = [1, 3] }\n") @?= [DiagnosticCode "G03324"]
        codes (facing ("[paths.guide]\n" <> anchoredFrame "guide" "edge")) @?= [DiagnosticCode "G03309"],
      testCase "root ADR 0571 I4: malformed anchor tables, fields and incompatible frame keys are rejected" $ do
        forM_
          [ -- a value of a wrong type is G03142 (root ADR 0547)
            ("anchors = []\n", "G03142"),
            ("anchors = { Bad = [1, 1] }\n", "G03006"),
            ("anchors = { ok = [1, true] }\n", "G03142"),
            -- an anchor table without at is G03166 (root ADR 0547)
            ("anchors = { ok = { outgoing = [1, 2] } }\n", "G03166"),
            -- a number that is not finite is out of its range (G03143, root ADR 0547)
            ("anchors = { ok = { at = [1, 1], outgoing = [1, nan] } }\n", "G03143"),
            -- an unknown key of an anchor is G03136 (root ADR 0547)
            ("anchors = { ok = { at = [1, 1], extra = 1 } }\n", "G03136")
          ]
          (\(body, code) -> codes (facing (guide "M 0 0 L 10 10" <> body)) @?= [DiagnosticCode code])
        let p = guide "M 0 0 L 10 10" <> "anchors = { edge = [1, 1] }\n"
        forM_
          [ -- keys that cannot go with position-anchor are G03144 (root ADR 0547)
            (anchoredFrame "guide" "edge" <> "x-from = \"left\"\n", "G03144"),
            (anchoredFrame "guide" "edge" <> "path = \"M 0 0 L 10 10 Z\"\n", "G03144"),
            -- a position-anchor without point is G03166 (root ADR 0547)
            ("[frames.box]\n" <> rect <> "position-anchor = { path = \"guide\" }\n", "G03166"),
            -- an unknown key of position-anchor is G03136 (root ADR 0547)
            ("[frames.box]\n" <> rect <> "position-anchor = { path = \"guide\", point = \"edge\", extra = true }\n", "G03136")
          ]
          (\(body, code) -> codes (facing (p <> body)) @?= [DiagnosticCode code]),
      testCase "root ADR 0571 I5: a frame without an anchor keeps its original keys and dimension validation" $ do
        let plain = "[frames.box]\n" <> rect
            getFrame body = Map.lookup "box" (stFrames (styleOf (facing body)))
        getFrame plain @?= getFrame (guide "M 0 0 L 10 10" <> plain)
        codes (facing (plain <> "\n[frames.negative]\nx = \"-1pt\"\ny = 0\nwidth = \"10pt\"\nheight = \"10pt\"\n")) @?= [DiagnosticCode "G03143"],
      testCase "root ADR 0571 I6: one incoming handle turns a line into a cubic" $
        guidePath (guide "M 0 0 L 10 10" <> "anchors = { end = { at = [1, 2], incoming = [-3, 2] } }\n")
          @?= Just (Path [SubPath (0, 0) [CurveTo (0, 0) (pt (7, 12)) (pt (10, 10))] False]),
      testCase "root ADR 0571 I6: an outgoing handle replaces only its own cubic control" $
        guidePath (guide "M 0 0 C 1 2 8 9 10 10" <> "anchors = { start = { at = [1, 1], outgoing = [4, -3] } }\n")
          @?= Just (Path [SubPath (0, 0) [CurveTo (pt (4, -3)) (pt (8, 9)) (pt (10, 10))] False]),
      testCase "root ADR 0571 I6: both handles of the same section can be named independently" $
        guidePath (guide "M 0 0 L 10 10" <> "anchors = { start = { at = [1, 1], outgoing = [4, -3] }, end = { at = [1, 2], incoming = [-3, 2] } }\n")
          @?= Just (Path [SubPath (0, 0) [CurveTo (pt (4, -3)) (pt (7, 12)) (pt (10, 10))] False]),
      testCase "root ADR 0571 I6: a control in millimeters rounds once after adding its offset" $ do
        let pathInMm d = "[paths.guide]\npath = \"" <> d <> "\"\n"
        guidePath (pathInMm "M 1 0 L 4 5" <> "anchors = { first = { at = [1, 1], outgoing = [1, 0.5] } }\n")
          @?= guidePath (pathInMm "M 1 0 C 2 0.5 4 5 4 5"),
      testCase "root ADR 0571 I7: the implicit return can bend and does not acquire an anchor number" $ do
        let src = guide "M 0 0 L 10 10 Z" <> "anchors = { start = { at = [1, 1], incoming = [3, 0] }, end = [1, 2] }\n"
        guidePath src @?= Just (Path [SubPath (0, 0) [LineTo (pt (10, 10)), CurveTo (pt (10, 10)) (pt (3, 0)) (0, 0)] True])
        fmap pdAnchors (Map.lookup "guide" (stPaths (styleOf (facing src)))) @?= Just (Map.fromList [("start", (0, 0)), ("end", pt (10, 10))])
        codes (facing (src <> anchoredFrame "guide" "end")) @?= [],
      testCase "root ADR 0571 I6, I7: an explicitly closed path bends the written return segment" $
        guidePath (guide "M 0 0 L 10 10 L 0 0 Z" <> "anchors = { end = { at = [1, 3], incoming = [3, 0] } }\n")
          @?= Just (Path [SubPath (0, 0) [LineTo (pt (10, 10)), CurveTo (pt (10, 10)) (pt (3, 0)) (0, 0)] True]),
      testCase "root ADR 0571 I8, root ADR 0547 I2, I3: missing adjacency is G03167 and duplicate handles G03168, at the handle fields" $ do
        let src = facing (guide "M 0 0 L 10 10" <> "anchors = { a = { at = [1, 1], incoming = [1, 2], outgoing = [3, 4] }, b = { at = [1, 1], outgoing = [5, 6] } }\n")
        sort (errors src) @?= sort [(DiagnosticCode "G03167", offsetOf src "[1, 2]"), (DiagnosticCode "G03168", offsetOf src "[3, 4]"), (DiagnosticCode "G03168", offsetOf src "[5, 6]")],
      testCase "root ADR 0571 I8, root ADR 0547 I2, I3: a handle outside the coordinate range is G03143 at that handle" $ do
        let check d value =
              let src = facing (guide d <> "anchors = { start = { at = [1, 1], outgoing = " <> value <> " } }\n")
               in errors src @?= [(DiagnosticCode "G03143", offsetOf src value)]
        check "M 140737488355327 0 L 10 10" "[1, 0]"
        check "M -1 0 L 10 10" "[140737488355328, 0]"
    ]

gradientSwatches :: Text
gradientSwatches =
  "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[color.swatches.blue]\ncmyk = [100, 100, 0, 0]\n"

gradientDeclaration :: Text -> Text -> Text
gradientDeclaration coordinates stops =
  "[gradients.dusk]\n" <> coordinates <> "stops = " <> stops <> "\n"

linearGradientCoordinates :: Text
linearGradientCoordinates = "kind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\n"

validGradientStops :: Text
validGradientStops = "[{ at = 0, color = \"red\" }, { at = 0.55, color = \"red\" }, { at = 1, color = \"blue\" }]"

tests :: TestTree
tests =
  testGroup
    "the line styles and the paths of style.toml (root ADR 0525)"
    [ testCase "root ADR 0576 I5: a project path can name a gradient without a line style" $ do
        let src =
              facing $
                gradientSwatches
                  <> gradientDeclaration linearGradientCoordinates validGradientStops
                  <> guide "M 0 0 L 20 0 L 20 20 Z"
                  <> "fill = \"gradient:dusk\"\n[masters.front]\npaths = [\"guide\"]\n"
        codes src @?= []
        warnings src @?= [],
      testCase "root ADR 0576 I5: missing names, open paths and unknown swatches point to the value" $ do
        let settings = gradientSwatches <> gradientDeclaration linearGradientCoordinates validGradientStops
            missing = facing (settings <> guide "M 0 0 L 20 0 L 20 20 Z" <> "fill = \"gradient:missing\"\n")
            open = facing (settings <> guide "M 0 0 L 20 0 L 20 20" <> "fill = \"gradient:dusk\"\n")
            unknown = facing (gradientSwatches <> gradientDeclaration linearGradientCoordinates "[{ at = 0, color = \"unknown\" }, { at = 1, color = \"blue\" }]")
            check code source value = errors source @?= [(DiagnosticCode code, offsetOf source value)]
        check "G03013" missing "\"gradient:missing\""
        -- root ADR 0547 I2, I3: an open path filled with a gradient is G03169
        check "G03169" open "\"gradient:dusk\""
        check "G03013" unknown "\"unknown\"",
      testCase "root ADR 0576 I2, root ADR 0547 I2, I3: degenerate coordinates (G03144), a radius of 0 (G03143), missing endpoints and repeated stops (G03006) are errors" $ do
        let checkCode code coordinates stops =
              codes (facing (gradientSwatches <> gradientDeclaration coordinates stops)) @?= [DiagnosticCode code]
            check = checkCode "G03006"
        checkCode "G03144" "kind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"0pt\", \"0pt\"]\n" validGradientStops
        checkCode "G03143" "kind = \"radial\"\ncenter = [\"0pt\", \"0pt\"]\nradius = \"0pt\"\n" validGradientStops
        forM_
          [ "[{ at = 0, color = \"red\" }]",
            "[{ at = 0, color = \"red\" }, { at = 0.5, color = \"red\" }]",
            "[{ at = 0, color = \"red\" }, { at = 0, color = \"red\" }, { at = 1, color = \"blue\" }]"
          ]
          (check linearGradientCoordinates),
      anchorTests,
      testCase "root ADR 0525: a line style has the weight, the swatch and the style of a rule spec, 0.3pt solid by default" $ do
        let s = styleOf (facing "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[line-styles.a]\n[line-styles.b]\nweight = \"1pt\"\ncolor = \"red\"\nstyle = \"dashed\"\n")
        Map.lookup "a" (stLineStyles s) @?= Just (LineStyleDef (Sp 19661) Nothing RuleSolid)
        Map.lookup "b" (stLineStyles s) @?= Just (LineStyleDef (Sp 65536) (Just "red") (RuleDashed (Sp 196608) (Sp 131072))),
      testCase "root ADR 0525: the keys of a line style are checked as those of a rule spec (G03006), other keys are unknown (G03136, root ADR 0547), a weight of 0 is out of its range (G03143)"
        $ forM_
          [ ("weight = \"0pt\"\n", "G03143"),
            ("style = \"zigzag\"\n", "G03006"),
            -- a dash on a solid line is G03144 (root ADR 0547)
            ("dash = \"1pt\"\n", "G03144"),
            ("length = \"10mm\"\n", "G03136"),
            ("space-before = \"1pt\"\n", "G03136")
          ]
        $ \(body, code) -> codes (facing ("[line-styles.a]\n" <> body)) @?= [DiagnosticCode code],
      testCase "root ADR 0525: the swatch of a line style must be there (G03013)" $
        codes (facing "[line-styles.a]\ncolor = \"none-such\"\n") @?= [DiagnosticCode "G03013"],
      testCase "root ADR 0525: the names of line styles and of paths are style names (G03146, root ADR 0547)" $ do
        codes (facing "[line-styles.Bad]\n") @?= [DiagnosticCode "G03146"]
        codes (facing "[paths.Bad]\npath = \"M 0 0 L 1 0\"\n") @?= [DiagnosticCode "G03146"],
      testCase "root ADR 0525: a path is read in its unit, open or closed, with x-from and line-style" $ do
        let s = styleOf (facing "[line-styles.l]\n[paths.a]\npath = \"M 0 0 L 1 0 M 0 1 L 1 1 L 1 2 Z\"\nunit = \"pt\"\nx-from = \"outside\"\nline-style = \"l\"\n")
        Map.lookup "a" (stPaths s)
          @?= Just
            ( PathDef
                (Just (Path [SubPath (0, 0) [LineTo (65536, 0)] False, SubPath (0, 65536) [LineTo (65536, 65536), LineTo (65536, 131072)] True]))
                FromOutside
                (Just "l")
                Nothing
                Nothing
                Map.empty
                []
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
