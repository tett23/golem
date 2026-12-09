-- | The table styles of style.toml (root ADR 0526).
module TableStylesSpec (tests) where

import Control.Monad (forM_)
import Data.Text (Text)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Resolve (TableRules (..), tableRulesOf, tableStyleOf)
import Golem.Project.Style.Types (LineStyleDef (..), RuleStyle (..), Style)
import Golem.Syntax
import Support (offsetOf)
import Test.Tasty
import Test.Tasty.HUnit

page :: Text
page = "[page]\nsize = \"A4\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", gutter = \"25mm\" }\n"

errors :: Text -> [(DiagnosticCode, Int)]
errors src = either (map (\d -> (diagCode d, spanStart (diagSpan d)))) (const []) (parseStyle (FileId 0) src)

codes :: Text -> [DiagnosticCode]
codes = map fst . errors

styleOf :: Text -> Style
styleOf src = either (error . show) id (parseStyle (FileId 0) (page <> src))

solid :: Sp -> LineStyleDef
solid w = LineStyleDef w Nothing RuleSolid

-- | The rules of the built-in default: 0.6pt before and after, 0.3pt below the header row.
builtin :: TableRules
builtin = TableRules (Just (solid 39322)) (Just (solid 39322)) Nothing Nothing (Just (solid 19661)) Nothing Nothing

tests :: TestTree
tests =
  testGroup
    "the table styles of style.toml (root ADR 0526)"
    [ testCase "root ADR 0526 I1: a book without table styles sets every table by the built-in default, the rules of before" $ do
        tableRulesOf (styleOf "") Nothing @?= builtin
        tableStyleOf (styleOf "") Nothing @?= "default"
        tableStyleOf (styleOf "") (Just "default") @?= "default",
      testCase "root ADR 0526 I8: a key a rule table does not write takes the default of a rule spec, a rule a style does not write that of default" $ do
        let s = styleOf "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[table-styles.a]\nframe-before = { color = \"red\" }\n"
        tableRulesOf s (Just "a") @?= builtin {trFrameBefore = Just (LineStyleDef 19661 (Just "red") RuleSolid)},
      testCase "root ADR 0526 I8: a rule of default written is that of every other style that does not write it" $ do
        let s = styleOf "[table-styles.default]\nrows = { }\n[table-styles.a]\ncolumns = { weight = \"1pt\" }\n"
        trRows (tableRulesOf s (Just "a")) @?= Just (solid 19661)
        trColumns (tableRulesOf s (Just "a")) @?= Just (solid 65536)
        trRows (tableRulesOf s Nothing) @?= Just (solid 19661)
        trColumns (tableRulesOf s Nothing) @?= Nothing,
      testCase "root ADR 0526 I8: false draws no rule, a name is the line style of [line-styles]" $ do
        let s = styleOf "[line-styles.thick]\nweight = \"2pt\"\nstyle = \"thick-thin\"\n[table-styles.a]\nframe-before = false\nframe-after = \"thick\"\n"
        trFrameBefore (tableRulesOf s (Just "a")) @?= Nothing
        trFrameAfter (tableRulesOf s (Just "a")) @?= Just (LineStyleDef 131072 Nothing (RuleMulti [2, 1, 1])),
      testCase "root ADR 0526 I7: [tables] table-style is the table style of a table without one, and of one whose name is not there" $ do
        let s = styleOf "[tables]\ntable-style = \"a\"\n[table-styles.a]\ncolumns = { }\n"
        tableStyleOf s Nothing @?= "a"
        tableStyleOf s (Just "none-such") @?= "a"
        tableStyleOf s (Just "default") @?= "default"
        trColumns (tableRulesOf s Nothing) @?= Just (solid 19661),
      testCase "root ADR 0526 I7: [tables] table-style of a name that is not there is G03314 once, at its value, and the tables take default" $ do
        let src = page <> "[tables]\ntable-style = \"none-such\"\n"
        errors src @?= [(DiagnosticCode "G03314", offsetOf src "\"none-such\"")]
        codes (page <> "[tables]\ntable-style = \"default\"\n") @?= []
        codes (page <> "[tables]\ntable-style = \"a\"\n[table-styles.a]\n") @?= [],
      testCase "root ADR 0526: the keys of a rule are those of a line style, any other is G03136 (root ADR 0547), a wrong value G03006, one out of its range G03143, one of a wrong type G03142"
        $ forM_
          [ ("frame-before = { length = \"10mm\" }\n", "G03136"),
            ("frame-before = { weight = \"0pt\" }\n", "G03143"),
            ("frame-before = true\n", "G03006"),
            ("frame-before = 1\n", "G03142"),
            ("diagonal = false\n", "G03136")
          ]
        $ \(body, code) -> codes (page <> "[table-styles.a]\n" <> body) @?= [DiagnosticCode code],
      testCase "root ADR 0526: the name of a table style is a style name (G03146, root ADR 0547)" $
        codes (page <> "[table-styles.Bad]\n") @?= [DiagnosticCode "G03146"],
      testCase "root ADR 0526: a name of a rule that [line-styles] does not have is G03311, at each value" $
        codes (page <> "[table-styles.a]\nframe-before = \"none-such\"\ncolumns = \"none-such\"\n") @?= [DiagnosticCode "G03311", DiagnosticCode "G03311"],
      testCase "root ADR 0526: the swatch of a rule must be there (G03013)" $
        codes (page <> "[table-styles.a]\nrows = { color = \"none-such\" }\n") @?= [DiagnosticCode "G03013"]
    ]
