{- | The codes of the evaluation split by cause (root ADR 0547): the G02
rows of docs/research/2026-12-08-adr-0547-diagnostic-split-table.md. Each
cause alone has its code, the input without the cause has none, the
causes of two old codes in one input have their codes once each (I2), and
the severity and the span of each stay those of the old code (I3).
-}
module DiagnosticSplitSpec (tests) where

import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Doc.IR (ChannelDecl (..), ChannelOrder (..))
import Golem.Eval.File.Context (Asset (..), EvalContext (..), PluginHook (..), VarImports (..), noPlugins)
import Golem.Eval.Functions
import Golem.Eval.Value (Value (..))
import Golem.Project.Style.Types (LineBreaks (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

ctx :: EvalContext
ctx =
  baseCtx
    { ctxImports = ResolvedImports (Map.fromList [("common/values.gm", Map.fromList [("price", VInt 100)])]),
      ctxSwatches = Set.fromList ["accent"],
      ctxCharStyles = Set.fromList ["term"],
      ctxParaStyles = Map.fromList [("body", JoinLines), ("caption", JoinLines)],
      ctxCiteKeys = Set.fromList ["knuth1981"],
      ctxAssets =
        Map.fromList
          [ ("images/a.png", AssetPresent),
            ("images/a.pdf", AssetPresent),
            ("x.tsv", AssetText (FileId 5) "a\tb\tc\n1\t2\t3\n"),
            ("src/Main.hs", AssetText (FileId 22) "l1\nl2\nl3\n")
          ],
      ctxPlugins = noPlugins {phChannels = Map.fromList [("glossary", ChannelDecl "glossary" OrderReading False)]},
      ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" book) False Set.empty
    }

-- | A .emet whose helper is no pub fn.
book :: FunctionNamespace
book =
  emptyNamespace
    { fnExpr = Map.fromList [("total", ExprFunction (Params [ArgNat] Nothing []) ArgNat "" (\vs _ -> Right (case vs of [v] -> v; _ -> VNat 0)))],
      fnOthers = Map.fromList [("helper", "pub だけの関数です")]
    }

-- | The code, the severity, the start and the end of each diagnostic.
sites :: Text -> [(Text, Severity, Int, Int)]
sites src = [(diagCodeText d, diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- fst (evalSource ctx src)]

codes :: Text -> [Text]
codes = sort . map diagCodeText . fst . evalSource ctx

-- | The input gives the code at the span, and nothing else.
gives :: Text -> (Text, Int, Int) -> Assertion
gives src (c, s, e) = sites src @?= [(c, Error, s, e)]

tests :: TestTree
tests =
  testGroup
    "the codes of the evaluation split by cause (root ADR 0547)"
    [ namesTests,
      manifestKeyTests,
      styleNameTests,
      valueTests,
      countTests,
      codeBlockTests,
      figureAndTableTests,
      linkAndRangeTests,
      writtenExpressionTests,
      noteAndCiteTests
    ]

namesTests :: TestTree
namesTests =
  testGroup
    "G02002, G02009 and G02022"
    [ testCase "root ADR 0547 I2, I3: a function that is no pub fn called from an expression is G02100, and a pub fn is none" $ do
        let imported = "@import functions/book.emet * as book\n\n"
        gives (imported <> "[= book.helper(1)]\n") ("G02100", 42, 56)
        codes (imported <> "[= book.total(1)]\n") @?= []
        codes (imported <> "[= book.nosuch(1)]\n") @?= ["G02002"]
        codes (imported <> "[= book.helper(1)] [= y]\n") @?= ["G02002", "G02100"],
      testCase "root ADR 0547 I2, I3: a function, a block or an inline command through a namespace of variables is G02160" $ do
        let imported = "@import common/values.gm * as v\n\n"
        gives (imported <> "[= v.f(1)]\n") ("G02160", 36, 42)
        gives (imported <> "@v.x\n") ("G02160", 34, 37)
        gives (imported <> "[v.x]\n") ("G02160", 34, 37)
        codes (imported <> "[= v.price]\n") @?= []
        codes (imported <> "[= w.f(1)]\n") @?= ["G02002"]
        codes (imported <> "@w.x\n") @?= ["G02009"]
        codes (imported <> "[w.x]\n") @?= ["G02022"]
        codes (imported <> "[v.x] [nosuch]\n") @?= ["G02022", "G02160"],
      testCase "root ADR 0547 I2, I3: @set without one name of a variable is G02183, an unknown block command G02009" $ do
        gives "@set\n" ("G02183", 1, 4)
        gives "@set a b\n" ("G02183", 1, 4)
        codes "@set a = 1\n" @?= []
        codes "@set\n\n@nosuch\n" @?= ["G02009", "G02183"]
    ]

manifestKeyTests :: TestTree
manifestKeyTests =
  testGroup
    "G02050"
    [ testCase "root ADR 0547 I2, I3: a key of manifest.toml that a file cannot override is G02164, a key manifest.toml does not have G02050" $ do
        gives "@manifest title=x\n" ("G02164", 10, 17)
        gives "@manifest paragraph-separater=line\n" ("G02050", 10, 34)
        codes "@manifest paragraph-separator=line\n" @?= []
        codes "@manifest title=x paragraph-separater=line\n" @?= ["G02050", "G02164"],
      testCase "root ADR 0547 I2, I3: the keys inside the tables of manifest.toml are G02164 too" $
        mapM_
          (\k -> (k, codes ("@manifest " <> k <> "=x\n")) @?= (k, ["G02164"]))
          ["isbn", "pdfa", "pdfua", "page-map", "fonts", "variants", "silence-notices", "silence-info", "check", "requires", "file", "master", "body-frame", "page-numbering", "start", "style", "name", "reading", "role", "printing", "url", "path", "overrides", "block-overrides", "data", "plugin", "function", "filter", "files"],
      testCase "root ADR 0547 I3: the other keys of a @manifest with a key of manifest.toml still apply" $
        codes "@manifest title=x paragraph-separator=blank-line\n\na\nb\n" @?= ["G02164"]
    ]

styleNameTests :: TestTree
styleNameTests =
  testGroup
    "G02017, G02018 and G02047"
    [ testCase "root ADR 0547 I2, I3: a swatch or a character style not written as one name is G02161" $ do
        gives "[color accent accent: x]\n" ("G02161", 0, 24)
        gives "[style term term: x]\n" ("G02161", 0, 20)
        codes "[color accent: x]\n" @?= []
        codes "[style term: x]\n" @?= []
        codes "[color nosuch: x]\n" @?= ["G02017"]
        codes "[style nosuch: x]\n" @?= ["G02018"]
        codes "[color nosuch extra: x]\n" @?= ["G02017", "G02161"],
      testCase "root ADR 0547 I2, I3: @style without one name is G02161, an unknown paragraph style G02047" $ do
        gives "@style\nx\n" ("G02161", 0, 7)
        codes "@style body\nx\n" @?= []
        codes "@style nosuch\nx\n" @?= ["G02047"]
    ]

valueTests :: TestTree
valueTests =
  testGroup
    "G02019, G02042, G02081, G02086 and G02090"
    [ testCase "root ADR 0547 I2, I3: a style of number-text out of its words is G02162, and no number G02019" $ do
        gives "[number-text 1 style=roman]\n" ("G02162", 0, 27)
        codes "[number-text 1 style=kanji]\n" @?= []
        codes "[number-text]\n" @?= ["G02019"],
      testCase "root ADR 0547 I2, I3: an empty word or reading of an index is G02163, sub without sub-reading G02042" $ do
        gives "[index reading=くみはん sub=\"\" sub-reading=わ: 組版]\n" ("G02163", 0, 59)
        codes "[index reading=くみはん sub=わ sub-reading=わ: 組版]\n" @?= []
        codes "[index reading=くみはん sub=和文: 組版]\n" @?= ["G02042"],
      testCase "root ADR 0547 I2, I3: align= of as many values as the columns is none, of fewer G02172" $ do
        gives "@table x.tsv align=left,right\n" ("G02172", 13, 29)
        codes "@table x.tsv align=left,right,center\n" @?= []
        codes "@table x.tsv align=middle\n" @?= ["G02081"],
      testCase "root ADR 0547 I2, I3: digits of round past 1000 are G02173, a number past the limit G02086" $ do
        gives "[= round(1.5, 1001)]\n" ("G02173", 3, 19)
        codes "[= round(1.5, 1000)]\n" @?= []
        codes "[= 2 ** 5000]\n" @?= ["G02086"],
      testCase "root ADR 0547 I2, I3: @channel without one name is G02174, an undeclared one G02090" $ do
        gives "@channel\n" ("G02174", 0, 9)
        gives "@channel glossary glossary\n" ("G02174", 0, 27)
        codes "@channel glossary\n" @?= []
        codes "@channel unknown\n" @?= ["G02090"]
    ]

countTests :: TestTree
countTests =
  testGroup
    "G02055, G02058, G02070, G02092 and G02099"
    [ testCase "root ADR 0547 I2, I3: two amounts of [aki] are G02165, an amount it cannot read G02055, a slot G02038" $ do
        gives "[aki 二分 四分]\n" ("G02165", 0, 19)
        gives "[aki 二分 size=1]\n" ("G02165", 0, 19)
        gives "[aki 二分: 文]\n" ("G02038", 0, 17)
        codes "[aki 二分]\n" @?= []
        codes "[aki x]\n" @?= ["G02055"],
      testCase "root ADR 0547 I2, I3: one amount of [aki] written as an expression is G02055, not G02165" $ do
        gives "[aki [= 1]]\n" ("G02055", 0, 11)
        codes "[aki [= 1] [= 2]]\n" @?= ["G02165"]
        codes "[aki [= 1]] [aki 二分 四分]\n" @?= ["G02055", "G02165"],
      testCase "root ADR 0547 I2, I3: two arguments of @page-break are G02165, a side out of its words G02058" $ do
        gives "@page-break recto verso\n" ("G02165", 0, 24)
        codes "@page-break recto\n" @?= []
        codes "@page-break x\n" @?= ["G02058"],
      testCase "root ADR 0547 I2, I3: two arguments of @need-lines are G02165, a value out of the range G02070" $ do
        gives "@need-lines 2 3\n" ("G02165", 0, 16)
        codes "@need-lines 2\n" @?= []
        codes "@need-lines 0\n" @?= ["G02070"],
      testCase "root ADR 0547 I2, I3: two arguments of @blank-line are G02165, a word G02092, a body G02097" $ do
        gives "@blank-line 1 2\n" ("G02165", 0, 16)
        gives "@blank-line\n  あ\n" ("G02097", 0, 18)
        codes "@blank-line 1\n" @?= []
        codes "@blank-line x\n" @?= ["G02092"],
      testCase "root ADR 0547 I2, I3: two arguments of @page-lines are G02165, a value with no sign G02099" $ do
        gives "@page-lines +1 +2\n" ("G02165", 0, 18)
        codes "@page-lines +1\n" @?= []
        codes "@page-lines 2\n" @?= ["G02099"]
    ]

codeBlockTests :: TestTree
codeBlockTests =
  testGroup
    "G02069"
    [ testCase "root ADR 0547 I2, I3: a wrong value of a key of a code block is G02166, a key it does not take G02069" $ do
        gives "``` numbers=x\na\n```\n" ("G02166", 4, 13)
        gives "``` diff=yes\na\n```\n" ("G02166", 4, 12)
        codes "``` numbers=2\na\n```\n" @?= []
        codes "``` unknown=1\na\n```\n" @?= ["G02069"]
        codes "``` unknown=1 diff=yes\na\n```\n" @?= ["G02069", "G02166"],
      testCase "root ADR 0547 I2, I3: a line of highlight= the code does not have is G02167" $ do
        gives "``` highlight=9\na\nb\nc\n```\n" ("G02167", 4, 15)
        codes "``` highlight=3\na\nb\nc\n```\n" @?= [],
      testCase "root ADR 0547 I2, I3: a line of diff=true that starts with another character is G02168" $ do
        gives "``` diff=true\n+a\nxa\n```\n" ("G02168", 17, 19)
        codes "``` diff=true\n+a\n a\n```\n" @?= [],
      testCase "root ADR 0547 I2, I3: a callout out of 1 to 50 is G02169" $ do
        gives "``` callouts=true\nfoo <51>\n```\n" ("G02169", 18, 26)
        codes "``` callouts=true\nfoo <50>\n```\n" @?= [],
      testCase "root ADR 0547 I2, I3: @caption without text on a code block or a table is G02170" $ do
        gives "@caption\n```\na\n```\n" ("G02170", 0, 9)
        gives "@caption\n| a |\n|---|\n| 1 |\n" ("G02170", 0, 9)
        codes "@caption コード\n```\na\n```\n" @?= []
    ]

figureAndTableTests :: TestTree
figureAndTableTests =
  testGroup
    "G02075, G02133 and G02135"
    [ testCase "root ADR 0547 I2, I3: page= on a figure that is no PDF is G02171, a wrong page of a PDF G02075" $ do
        gives "@figure images/a.png page=1 alt=x\n" ("G02171", 0, 34)
        codes "@figure images/a.png alt=x\n" @?= []
        codes "@figure images/a.pdf page=0 web=images/a.png alt=x\n" @?= ["G02075"],
      testCase "root ADR 0547 I2, I3: a width of 0 is G02177, one it cannot read G02133 or G02135" $ do
        gives "@figure images/a.png width=0zw alt=x\n" ("G02177", 21, 30)
        codes "@figure images/a.png width=1zw alt=x\n" @?= []
        codes "@figure images/a.png width=abc alt=x\n" @?= ["G02133"]
        gives "@column-widths 0zw\n| a |\n|---|\n| 1 |\n" ("G02177", 15, 18)
        codes "@column-widths 1zw\n| a |\n|---|\n| 1 |\n" @?= []
        codes "@column-widths abc\n| a |\n|---|\n| 1 |\n" @?= ["G02135"]
        codes "@column-widths 0zw abc\n| a | b |\n|---|---|\n| 1 | 2 |\n" @?= ["G02135", "G02177"]
    ]

linkAndRangeTests :: TestTree
linkAndRangeTests =
  testGroup
    "G02110 and G02124"
    [ testCase "root ADR 0547 I2, I3: an end of a range evaluated to no number is G02175, an end it cannot read G02110" $ do
        gives "[= \"a\"...3]\n" ("G02175", 3, 10)
        gives "@listing src/Main.hs lines=[= \"a\"...3]\n" ("G02175", 27, 38)
        codes "@listing src/Main.hs lines=[= 1...3]\n" @?= []
        codes "@listing src/Main.hs lines=x...3\n" @?= ["G02110"],
      testCase "root ADR 0547 I2, I3: a URL of [link] that is no string is G02176, no URL G02124" $ do
        gives "[link example: 例]\n" ("G02176", 0, 19)
        gives "[link [= 1]: 例]\n" ("G02176", 0, 17)
        codes "[link \"https://example.com/\": 例]\n" @?= []
        codes "[link: 例]\n" @?= ["G02124"]
    ]

writtenExpressionTests :: TestTree
writtenExpressionTests =
  testGroup
    "G02116 for G02131, G02135 and G02142"
    [ testCase "root ADR 0547 I2, I3: a tag of [lang] and @lang written as an expression is G02116, two tags G02131" $ do
        gives "[lang [= \"en\"]: x]\n" ("G02116", 0, 18)
        gives "@lang [= \"en\"]\n  x\n" ("G02116", 0, 19)
        codes "[lang en: x]\n" @?= []
        codes "[lang en ja: x]\n" @?= ["G02131"],
      testCase "root ADR 0547 I2, I3: a value of @column-widths written as an expression is G02116" $ do
        gives "@column-widths [= \"1zw\"]\n| a |\n|---|\n| 1 |\n" ("G02116", 15, 24)
        codes "@column-widths 1zw\n| a |\n|---|\n| 1 |\n" @?= [],
      testCase "root ADR 0547 I2, I3: a name of a note written as an expression is G02116, two names G02142" $ do
        gives "本文[note [= \"a\"]]。\n" ("G02116", 6, 20)
        codes "本文[note a]。\n\n@note a\n  注。\n" @?= []
        codes "本文[note a b]。\n" @?= ["G02142"]
    ]

noteAndCiteTests :: TestTree
noteAndCiteTests =
  testGroup
    "G02142 and G02148"
    [ testCase "root ADR 0547 I2, I3: a name of a note of characters it does not take is G02178" $ do
        gives "本文[note K]。\n" ("G02178", 6, 14)
        gives "本文[endnote K]。\n" ("G02178", 6, 17)
        gives "@note K\n  注。\n" ("G02178", 0, 17)
        codes "本文[note k]。\n\n@note k\n  注。\n" @?= [],
      testCase "root ADR 0547 I2, I3: a negative page of cite is G02103, one that is no integer G02104, an empty one G02148" $ do
        gives "[cite knuth1981 page=-1]\n" ("G02103", 21, 23)
        gives "[cite knuth1981 page=1.5]\n" ("G02104", 21, 24)
        codes "[cite knuth1981 page=1]\n" @?= []
        codes "[cite knuth1981 page=\"\"]\n" @?= ["G02148"]
    ]

