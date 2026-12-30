-- | A first group of source-level argument and profile checks (root ADR 0518).
module StaticLiteralSpec (tests) where

import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Doc.IR (ChannelDecl (..), ChannelOrder (..))
import Golem.Eval.Builtin (BuiltinInline (BCite))
import Golem.Eval.File.Context (EvalContext (..), PluginCommand (..), PluginHook (..), noPlugins)
import Golem.Eval.LiteralChecks (NameRule (..), literalNameDiagnostic, proofCommentDiagnostic, tcyNumberNotice)
import Golem.Eval.Value (Value (..))
import Golem.Parser (parseAst)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (LineBreaks (..))
import Golem.Syntax (Diagnostic, FileId (..), Profile (..), Severity (..), diagSeverity, diagSpan, mkSpan, spanStart)
import Support
import Test.Tasty
import Test.Tasty.HUnit

staticCodes :: EvalContext -> Text -> [Text]
staticCodes ctx = sort . map diagCodeText . staticFor ctx

staticFor :: EvalContext -> Text -> [Diagnostic]
staticFor ctx src =
  let (file, _, _) = parseAst (FileId 1) src
   in staticCommandDiagnostics ctx file

runtimeCodes :: EvalContext -> Text -> [Text]
runtimeCodes ctx = sort . map diagCodeText . fst . evalSource ctx

tests :: TestTree
tests =
  testGroup
    "source-level literal values and profiles (root ADR 0518)"
    [ testCase "root ADR 0519 I1, I2: a failing value does not hide reserved names and a misplaced setting" $ do
        let src =
              "[= missing]\n\n@set doc = 1 / 0\n\n@manifest paragraph-separator=line\n\n"
                <> "@import common/values.gm * as meta\n\n@import common/values.gm { price as nil }\n"
        staticCodes baseCtx src @?= ["G02023", "G02023", "G02049", "G02275"]
        runtimeCodes baseCtx src @?= ["G02002", "G02023", "G02023", "G02049", "G02275"],
      testCase "root ADR 0519 I1, I2: the file header accepts settings until the first unrelated command" $ do
        let header = "@manifest paragraph-separator=line\n@style-def paragraph custom-verse based-on=body\n"
            source = header <> "@label text\n@style-def paragraph other based-on=body\nText.\n"
        staticCodes baseCtx source @?= ["G02049"]
        runtimeCodes baseCtx source @?= ["G02049"],
      testCase "root ADR 0519 I1, I2: a reserved content declaration and its nested misplaced setting are still checked" $ do
        let source = "@set doc\n:::\n@manifest paragraph-separator=line\n\nText.\n:::\n"
        staticCodes baseCtx source @?= ["G02023", "G02049"]
        runtimeCodes baseCtx source @?= ["G02023", "G02049"],
      testCase "root ADR 0519 I3: repeat declarations and undefined names still depend on evaluation" $ do
        let redeclare = "@set x = 1 / 0\n\n@set x = 2\n\n[= x]\n"
            failFirst = "[= missing + another]\n"
        staticCodes baseCtx (redeclare <> failFirst) @?= []
        runtimeCodes baseCtx redeclare @?= ["G02003"]
        runtimeCodes baseCtx failFirst @?= ["G02002"],
      testCase "root ADR 0518 I1, I3: extra arguments cannot hide written swatch and character style names" $ do
        let source = "[color missing extra: text][style \"missing\" *[0]: text]\n"
        staticCodes baseCtx source @?= ["G02017", "G02018"]
        -- the extra argument of color is a cause of its own (root ADR 0547 I2)
        runtimeCodes baseCtx ("[= missing]\n\n" <> source) @?= ["G02002", "G02017", "G02018", "G02111", "G02161"],
      testCase "root ADR 0518 I1, I3: written int64 overflow is checked in each receiving command" $ do
        let n = "9223372036854775808"
            commands =
              [ "[number-text " <> n <> "]\n",
                "@number " <> n <> "\n# Heading\n",
                "@no-page-break " <> n <> "\n",
                "@blank-line " <> n <> "\n",
                "[aki " <> n <> "zw]\n",
                "[distribute \"" <> n <> "zw\": text]\n",
                "[ruby reading size=\"" <> n <> "zw\": text]\n",
                "``` numbers=" <> n <> "\nx\n```\n",
                "@listing x.txt numbers=" <> n <> "\n"
              ]
            plugin = PluginCommand (\_ _ _ -> Right ([], []))
            pluginCtx = baseCtx {ctxPlugins = noPlugins {phOverrides = Map.singleton BCite plugin}}
        mapM_ (\source -> staticCodes baseCtx source @?= ["G02091"]) commands
        runtimeCodes baseCtx ("[= missing]\n\n[aki " <> n <> "zw]\n") @?= ["G02002", "G02091"]
        staticCodes pluginCtx ("[cite " <> n <> "]\n") @?= ["G02091"]
        runtimeCodes pluginCtx ("[cite " <> n <> "]\n") @?= ["G02091"],
      testCase "root ADR 0518 I2, I3: deferred values and computed code numbers keep the existing IR check" $ do
        let computed = ["[number-text [= 2 ** 63]]\n", "@blank-line [= 2 ** 63]\n", "``` numbers=9223372036854775807\na\nb\n```\n"]
        mapM_
          ( \source -> do
              staticCodes baseCtx source @?= []
              runtimeCodes baseCtx source @?= ["G02091"]
          )
          computed,
      testCase "root ADR 0518 I1, I3: written blank-line runs are checked across transparent page controls" $ do
        let source = "@blank-line 0\n\nText.\n\n@blank-line 1\n@need-lines [= 3]\n@blank-line 2\n"
        staticCodes baseCtx source @?= ["G02094", "G02254"]
        runtimeCodes baseCtx (source <> "\n[= missing]\n") @?= ["G02002", "G02094", "G02254"],
      testCase "root ADR 0518 I2: a mixed or dynamic blank-line run keeps its evaluated result" $ do
        let mixed = "@blank-line 0\n@blank-line [= 2]\n"
            dynamic = "@blank-line [= 1]\n@blank-line [= 2]\n"
        staticCodes baseCtx mixed @?= []
        runtimeCodes baseCtx mixed @?= []
        staticCodes baseCtx dynamic @?= []
        runtimeCodes baseCtx dynamic @?= ["G02094"],
      testCase "root ADR 0518 I1, I3: a known KeepLines paragraph reports escaped edge blanks before evaluation" $ do
        let ctx = baseCtx {ctxParaStyles = Map.fromList [("verse", KeepLines), ("body", JoinLines)]}
            paragraph = "\\ text\\ \n"
            source = "@style verse\n" <> paragraph
        staticCodes ctx source @?= ["G02064", "G02079"]
        runtimeCodes ctx ("[= missing]\n\n" <> source) @?= ["G02002", "G02064", "G02079"]
        staticCodes ctx ("@style body\n" <> paragraph) @?= []
        staticCodes ctx ("@style verse line-breaks=join\n" <> paragraph) @?= [],
      testCase "root ADR 0518 I1, I3: invalid written labels and note names survive slot and evaluation errors" $ do
        let source = "[ref-title Bad: text][note Bad label=\"Bad\": text][sidenote label=Bad: text]\n\n@label \"Bad\"\nText.\n\n@endnote \"Bad\"\n  Text.\n"
        staticCodes baseCtx source @?= ["G02026", "G02026", "G02026", "G02026", "G02038", "G02038", "G02178", "G02178"]
        runtimeCodes baseCtx ("[= missing]\n\n" <> source) @?= ["G02002", "G02026", "G02026", "G02026", "G02026", "G02038", "G02038", "G02178", "G02178"]
        staticCodes baseCtx "[ref-title valid][note valid label=tag]\n\n@label valid\nText.\n" @?= [],
      testCase "root ADR 0518 I2: invalid names from a spread stay in evaluation" $ do
        let source = "[ref-title *[[\"Bad\"]]][note *[[\"Bad\"]]]\n"
        staticCodes baseCtx source @?= []
        runtimeCodes baseCtx source @?= ["G02026", "G02178"],
      testCase "root ADR 0851: a form= of [ref-number] that is not auto, full or bare is one G02357, written or evaluated" $ do
        let written = ["[ref-number a form=long]\n", "[ref-number a form=\"\"]\n", "[ref-number a form=Full]\n"]
            evaluated = ["[ref-number a form=[= \"long\"]]\n", "[ref-number a **[{form: \"long\"}]]\n", "[ref-number a form=NumberStyle.Kanji]\n"]
        map (staticCodes baseCtx) written @?= map (const ["G02357"]) written
        map (runtimeCodes baseCtx) written @?= map (const ["G02357"]) written
        map (runtimeCodes baseCtx) evaluated @?= map (const ["G02357"]) evaluated
        runtimeCodes baseCtx "[ref-number Bad form=long]\n" @?= ["G02026", "G02357"]
        runtimeCodes baseCtx "[ref-title a form=full][ref-page a form=full]\n" @?= ["G02339", "G02339"]
        staticCodes baseCtx "[ref-number a][ref-number a form=auto][ref-number a form=full][ref-number a form=bare]\n" @?= [],
      testCase "root ADR 0518 I1, I3: an invalid written index range survives another index error" $ do
        let source = "[index range=start: entry][index range=\"middle\" reading=word: entry]\n"
        staticCodes baseCtx source @?= ["G02144", "G02144"]
        runtimeCodes baseCtx ("[= missing]\n\n" <> source) @?= ["G02002", "G02020", "G02144", "G02144"]
        staticCodes baseCtx "[index reading=word range=begin: entry]\n" @?= [],
      testCase "root ADR 0518 I2: an index range from a spread stays in evaluation" $ do
        let source = "[index **[{range: \"middle\", reading: \"word\"}]: entry]\n"
        staticCodes baseCtx source @?= []
        runtimeCodes baseCtx source @?= ["G02144"],
      testCase "root ADR 0518 I1, I3: written absolute paths, URLs and paths past the root are diagnosed without reading assets" $ do
        let source = "@figure /photo.svg alt=photo web=\"https://example.com/photo.svg\"\n\n@table \"../table.csv\" extra.csv\n\n@listing \"https://example.com/file.txt\"\n"
        staticCodes baseCtx source @?= ["G02060", "G02060", "G02060", "G02060", "G02130"]
        staticCodes baseCtx "@figure photo.svg alt=photo\n\n@listing sub/../source.txt\n" @?= [],
      testCase "root ADR 0518 I1, I3: written language tags are checked with other argument and slot errors" $ do
        let source = "[= missing]\n\n[lang e_n extra: text|alt]\n\n@lang \"e_n\"\n  Text.\n"
        staticCodes baseCtx source @?= ["G02038", "G02131", "G02132", "G02132"]
        runtimeCodes baseCtx source @?= ["G02002", "G02038", "G02131", "G02132", "G02132"]
        staticCodes baseCtx "[lang en-US: text]\n\n@lang ja\n  Text.\n" @?= [],
      testCase "root ADR 0518 I2: a language tag from a spread is checked by evaluation" $ do
        let source = "[lang *[[\"e_n\"]]: text]\n"
        staticCodes baseCtx source @?= []
        runtimeCodes baseCtx source @?= ["G02132"],
      testCase "root ADR 0518 I1, I3: a written aki amount is checked with an invalid prose slot" $ do
        let source = "[aki nope: text][aki \"bogus\"]\n"
        staticCodes baseCtx source @?= ["G02055", "G02055"]
        -- the prose slot is a cause of its own (root ADR 0547 I2)
        runtimeCodes baseCtx ("[= missing]\n\n" <> source) @?= ["G02002", "G02038", "G02055", "G02055"]
        staticCodes baseCtx "[aki 0.2zw][aki \"25%\"]\n" @?= [],
      testCase "root ADR 0518 I2: a spread aki amount keeps its evaluation error" $ do
        let source = "[aki *[[\"bogus\"]]]\n"
        staticCodes baseCtx source @?= []
        runtimeCodes baseCtx source @?= ["G02055"],
      testCase "root ADR 0518 I1, I3: written table format and cell mode are checked despite invalid paths" $ do
        let source = "@table x.csv extra.csv format=xml cells=\"markup\"\n"
        staticCodes baseCtx source @?= ["G02080", "G02084", "G02130"]
        runtimeCodes baseCtx ("[= missing]\n\n" <> source) @?= ["G02002", "G02080", "G02084", "G02130"]
        staticCodes baseCtx "@table x.csv format=csv cells=text\n" @?= []
        staticCodes baseCtx "@table x.csv format=csv format=xml cells=html cells=markup\n" @?= ["G02080", "G02084", "G02084"],
      testCase "root ADR 0518 I2: table arguments from a spread keep the evaluation codes" $ do
        let source = "@table x.csv **[{format: \"xml\", cells: \"html\"}]\n"
        staticCodes baseCtx source @?= []
        runtimeCodes baseCtx source @?= ["G02080", "G02084"],
      testCase "root ADR 0518 I1, I2, I3: written widths are diagnosed without a table, expressions stay in evaluation" $ do
        let widths = "@column-widths wide \"0zw\" [= 3]\n"
            table = "| a | b |\n|---|---|\n| 1 | 2 |\n"
        -- a width of 0 is G02177 and an expression G02116 (root ADR 0547)
        staticCodes baseCtx (widths <> "@table missing.csv\n") @?= ["G02135", "G02177"]
        staticCodes baseCtx (widths <> table) @?= ["G02135", "G02177"]
        runtimeCodes baseCtx (widths <> table) @?= ["G02116", "G02135", "G02177"],
      testCase "root ADR 0518 I4: reusable name and profile checks retain the diagnostic sites" $ do
        let sp = mkSpan (FileId 1) 7 15
            knownName = (== "known")
            nameResult rule name = (\d -> (diagCodeText d, diagSeverity d, diagSpan d)) <$> literalNameDiagnostic rule knownName sp name
        nameResult KentenShapeName "known" @?= Nothing
        nameResult KentenShapeName "missing" @?= Just ("G02039", Error, sp)
        nameResult SwatchName "missing" @?= Just ("G02017", Error, sp)
        nameResult CharacterStyleName "missing" @?= Just ("G02018", Error, sp)
        proofCommentDiagnostic Dev sp @?= Nothing
        ((\d -> (diagCodeText d, diagSeverity d, diagSpan d)) <$> proofCommentDiagnostic Prod sp)
          @?= Just ("G02005", Warning, sp)
        ((\d -> (diagCodeText d, diagSeverity d, diagSpan d)) <$> tcyNumberNotice sp "12")
          @?= Just ("G02063", Notice, sp)
        tcyNumberNotice sp "１２" @?= Nothing,
      testCase "root ADR 0518 I1, I3: an unknown kenten shape and the slot error both have one diagnostic" $ do
        let src = "[= missing]\n\n[kenten shape=star: 本文|別]\n"
        staticCodes baseCtx src @?= ["G02038", "G02039"]
        runtimeCodes baseCtx src @?= ["G02002", "G02038", "G02039"],
      testCase "root ADR 0518 I1: both a word and a quoted string name an unknown kenten shape" $ do
        staticCodes baseCtx "[kenten shape=star: 文]\n" @?= ["G02039"]
        staticCodes baseCtx "[kenten shape=\"star\": 文]\n" @?= ["G02039"]
        staticCodes baseCtx "[kenten shape=dot: 文]\n" @?= [],
      testCase "root ADR 0518 I1, I3: unknown swatches and character styles are found before S0" $ do
        let src = "[= missing]\n\n[color mauve: 文][style \"missing\": 文]\n"
        staticCodes baseCtx src @?= ["G02017", "G02018"]
        runtimeCodes baseCtx src @?= ["G02002", "G02017", "G02018"],
      testCase "root ADR 0518 I1, I3: a written paragraph style name retains its paragraph site" $ do
        let paragraph = "@style missing\nText [= missing].\n"
        staticCodes baseCtx paragraph @?= ["G02047"]
        runtimeCodes baseCtx paragraph @?= ["G02002", "G02047"]
        map (spanStart . diagSpan) (staticFor baseCtx paragraph) @?= [15],
      testCase "root ADR 0573 I2: the written and evaluated checks of a table style use the table namespace" $ do
        let table styleName = "@style " <> styleName <> "\n| a |\n|---|\n| b |\n"
            bad = table "\"body\""
        staticCodes baseCtx bad @?= ["G02318"]
        runtimeCodes baseCtx bad @?= ["G02318"]
        map (spanStart . diagSpan) (staticFor baseCtx bad) @?= [0]
        staticCodes baseCtx (table "default") @?= []
        runtimeCodes baseCtx (table "default") @?= []
        staticCodes baseCtx ("@style body\n" <> table "default") @?= []
        runtimeCodes baseCtx ("@style body\n" <> table "default") @?= ["G02012"]
        staticCodes baseCtx ("@style default\n" <> bad) @?= ["G02318"]
        runtimeCodes baseCtx ("@style default\n" <> bad) @?= ["G02012", "G02318"],
      testCase "root ADR 0518 I2: a local paragraph style and a line style use different tables" $ do
        let local = "@style-def paragraph local\n\n@style local\nText.\n"
            path = "@style rule\n@path d=\"M 0 0 L 10 10\"\n"
        staticCodes baseCtx local @?= []
        staticCodes baseCtx path @?= [],
      testCase "root ADR 0518 I1, I3: printings checks source metadata despite a failing argument" $ do
        let metadata = Map.singleton "language" (VString "en-US")
            ctx = baseCtx {ctxMeta = metadata}
            written = "@printings *[missing]\n"
        staticCodes ctx written @?= ["G02076", "G02098"]
        runtimeCodes ctx written @?= ["G02002", "G02076", "G02098"]
        map (spanStart . diagSpan) (staticFor ctx written) @?= [0, 0]
        style <- either (assertFailure . show) pure (parseStyle (FileId 9) "[printings]\nformat = \"{year}\"\n")
        staticCodes ctx {ctxStyle = style} "@printings\n" @?= ["G02098"]
        staticCodes ctx {ctxMeta = Map.fromList [("language", VString "JA-JP"), ("printings", VArray [VHash Map.empty])]} "@printings\n" @?= [],
      testCase "root ADR 0518 I1, I2, I3: channel declarations are checked at the command and a spread is checked during evaluation" $ do
        let failed = baseCtx {ctxPlugins = noPlugins {phFailed = True}}
            known = baseCtx {ctxPlugins = noPlugins {phChannels = Map.singleton "glossary" (ChannelDecl "glossary" OrderReading False)}}
            literal = "@channel \"unknown\"\n"
            dynamic = "@channel *[[\"unknown\"]]\n"
        staticCodes baseCtx literal @?= ["G02090"]
        staticCodes failed literal @?= ["G02282"]
        runtimeCodes failed literal @?= ["G02282"]
        map (spanStart . diagSpan) (staticFor failed literal) @?= [0]
        staticCodes failed dynamic @?= []
        runtimeCodes failed dynamic @?= ["G02282"]
        staticCodes failed "@channel\n" @?= ["G02174"]
        staticCodes known "@channel glossary style=body\n" @?= []
        staticCodes known "@channel glossary style=missing **[unknown]\n" @?= ["G02047"]
        runtimeCodes known "@channel glossary style=missing **[unknown]\n" @?= ["G02002", "G02047"],
      testCase "root ADR 0518 I1, I3: an invalid toc depth and an unrelated failure both appear once" $ do
        let written = ["@toc depth=0\n", "@toc depth=7\n", "@toc depth=x\n", "@toc depth=\"7\"\n"]
        mapM_
          ( \src -> do
              staticCodes baseCtx src @?= ["G02025"]
              runtimeCodes baseCtx ("[= missing]\n\n" <> src) @?= ["G02002", "G02025"]
          )
          written,
      testCase "root ADR 0518 I2, I3: toc depth from an expression or spread is checked once by evaluation" $ do
        let dynamic = ["@toc depth=[= 7]\n", "@toc **[{depth: 7}]\n"]
        mapM_
          ( \src -> do
              staticCodes baseCtx src @?= []
              runtimeCodes baseCtx src @?= ["G02025"]
          )
          dynamic,
      testCase "root ADR 0518 I1, I3: written page control values report their dedicated codes" $ do
        let cases =
              [ ("@page-break middle", "G02058"),
                ("@need-lines 0", "G02070"),
                ("@page-lines +0", "G02099"),
                ("@no-page-break invalid", "G02156"),
                ("@blank-line invalid", "G02092")
              ]
            quoted =
              [ ("@page-break \"middle\"", "G02058"),
                ("@need-lines \"0\"", "G02070"),
                ("@page-lines \"+0\"", "G02099"),
                ("@no-page-break \"invalid\"", "G02156"),
                ("@blank-line \"invalid\"", "G02092")
              ]
        mapM_
          ( \(written, code) -> do
              staticCodes baseCtx (written <> "\n") @?= [code]
              runtimeCodes baseCtx ("[= missing]\n\n" <> written <> "\n") @?= ["G02002", code]
          )
          (cases <> quoted),
      testCase "root ADR 0518 I1: invalid layout bodies do not hide explicit page control values" $ do
        let source = "@page-lines 0\n  本体\n\n@blank-line invalid\n  本体\n"
        staticCodes baseCtx source @?= ["G02097", "G02097", "G02099"]
        runtimeCodes baseCtx source @?= ["G02097", "G02097", "G02099"],
      testCase "root ADR 0518 I1, I3: a bad spread cannot hide a written page control value" $ do
        let source = "@need-lines invalid *[0]\n"
        staticCodes baseCtx source @?= ["G02070"]
        runtimeCodes baseCtx source @?= ["G02070", "G02111"],
      testCase "root ADR 0518 I2, I3: dynamic page control values keep the evaluation codes" $ do
        let cases =
              [ ("@page-break *[[\"middle\"]]\n", "G02058"),
                ("@need-lines [= 0]\n", "G02070"),
                ("@page-lines *[[\"+0\"]]\n", "G02099"),
                ("@no-page-break [= \"invalid\"]\n", "G02156"),
                ("@blank-line [= \"invalid\"]\n", "G02092"),
                ("@no-page-break [= 0 - 1]\n", "G02103"),
                ("@need-lines [= 1 / 2]\n", "G02104")
              ]
        mapM_
          ( \(src, code) -> do
              staticCodes baseCtx src @?= []
              runtimeCodes baseCtx src @?= [code]
          )
          cases,
      testCase "root ADR 0518 I1, I3: written URLs keep the four dedicated diagnostics" $ do
        let cases =
              [ ("[link https://example.com/: 例]\n", "G02176"),
                ("[link \"https://example.com/%zz\": 例]\n", "G02125"),
                ("[link \"mailto:a@example.com\": 例]\n", "G02126"),
                ("[link \"https://例え.jp/\": 例]\n", "G02127")
              ]
        mapM_
          ( \(src, code) -> do
              staticCodes baseCtx src @?= [code]
              runtimeCodes baseCtx ("[= missing]\n\n" <> src) @?= ["G02002", code]
          )
          cases,
      testCase "root ADR 0518 I1, I3: invalid slots and an invalid URL report independently" $ do
        let badBody = "[link \"https://example.com/%zz\": a|b]\n"
            badSpread = "[link \"https://example.com/%zz\" *[0]]\n"
        staticCodes baseCtx badBody @?= ["G02038", "G02125"]
        runtimeCodes baseCtx badBody @?= ["G02038", "G02125"]
        staticCodes baseCtx badSpread @?= ["G02125"]
        runtimeCodes baseCtx badSpread @?= ["G02111", "G02125"],
      testCase "root ADR 0518 I2, I3: URLs supplied by evaluation retain their diagnostics" $ do
        let cases =
              [ ("[link [= 3]: 例]\n", "G02176"),
                ("[link [= \"https://example.com/%zz\"]: 例]\n", "G02125"),
                ("[link *[[\"mailto:a@example.com\"]]: 例]\n", "G02126"),
                ("[link [= \"https://例え.jp/\"]: 例]\n", "G02127")
              ]
        mapM_
          ( \(src, code) -> do
              staticCodes baseCtx src @?= []
              runtimeCodes baseCtx src @?= [code]
          )
          cases,
      testCase "root ADR 0518 I1, I3: written display numbers and heading numbers show dedicated diagnostics" $
        mapM_
          ( \(src, code) -> do
              staticCodes baseCtx src @?= [code]
              runtimeCodes baseCtx ("[= missing]\n\n" <> src) @?= ["G02002", code]
          )
          [ ("[number-text invalid]\n", "G02019"),
            ("[number-text \"1\"]\n", "G02019"),
            ("[number-text 3 style=roman]\n", "G02162"),
            ("@number invalid\n# 見出し\n", "G02027"),
            ("@number \"1\"\n# 見出し\n", "G02027")
          ],
      testCase "root ADR 0518 I1, I3: numeric style errors survive unrelated failures without repeated codes" $ do
        let missingNumber = "[number-text [= missing] style=roman]\n"
            wrongSlot = "[number-text 3 style=roman: 文]\n"
            redundant = "[number-text [= \"invalid\"] style=roman]\n"
        staticCodes baseCtx missingNumber @?= ["G02162"]
        runtimeCodes baseCtx missingNumber @?= ["G02002", "G02162"]
        staticCodes baseCtx wrongSlot @?= ["G02038", "G02162"]
        runtimeCodes baseCtx wrongSlot @?= ["G02038", "G02162"]
        -- a number and a style that are both wrong are two causes (root ADR 0547 I2)
        runtimeCodes baseCtx redundant @?= ["G02019", "G02162"],
      testCase "root ADR 0518 I2: numeric values from evaluation and literal code keep their existing behavior" $ do
        let computed = ["[number-text [= \"invalid\"]]\n", "[number-text 3 **[{style: \"roman\"}]]\n", "@number [= \"invalid\"]\n# 見出し\n"]
        mapM_ (\src -> staticCodes baseCtx src @?= []) computed
        map (runtimeCodes baseCtx) computed @?= [["G02019"], ["G02162"], ["G02027"]]
        staticCodes baseCtx "[code: ##1.2.3## ##3:roman##]\n" @?= []
        staticCodes baseCtx "[style *[[\"code\"]]: ##1.2.3##]\n" @?= [],
      testCase "root ADR 0518 I1, I3: written numeric and range errors use their original codes" $
        mapM_
          ( \(src, code) -> do
              staticCodes baseCtx src @?= [code]
              runtimeCodes baseCtx ("[= missing]\n\n" <> src) @?= ["G02002", code]
          )
          [ ("[number-text 1e1301]\n", "G02086"),
            ("@toc depth=1e1301\n", "G02086"),
            ("[number-text 3...1]\n", "G02106"),
            ("[number-text 1...3]\n", "G02113"),
            ("@need-lines 1...3\n", "G02113"),
            ("```text highlight=invalid\nx\n```\n", "G02105"),
            ("```text highlight=3...1\nx\n```\n", "G02106"),
            ("```text highlight=1-3\nx\n```\n", "G02251")
          ],
      testCase "root ADR 0518 I1: an argument count or body error cannot hide a written numeric limit" $
        mapM_
          ( \(src, expected) -> do
              staticCodes baseCtx src @?= expected
              runtimeCodes baseCtx src @?= expected
          )
          [ ("[number-text 1e1301 extra]\n", ["G02019", "G02086"]),
            ("@blank-line 1e1301\n  body\n", ["G02086", "G02097"])
          ],
      testCase "root ADR 0518 I1: listing checks written ranges even when the file cannot be read" $
        mapM_
          ( \(arg, code) -> do
              let src = "@listing missing.hs " <> arg <> "\n"
              staticCodes baseCtx src @?= [code]
              runtimeCodes baseCtx src @?= ["G02033", code]
          )
          [("lines=invalid", "G02105"), ("lines=3...1", "G02106"), ("lines=1-3", "G02251"), ("highlight=3...1", "G02106")],
      testCase "root ADR 0518 I2, I3: a written cite range is checked and computed ranges stay in evaluation" $ do
        let citeCtx = baseCtx {ctxCiteKeys = Set.singleton "a"}
            literal = "[cite a page=3...1]\n"
            computed = [("[cite a page=[= 3...1]]\n", "G02106"), ("[number-text [= 1...3]]\n", "G02113"), ("[number-text [= 2 ** 4096]]\n", "G02086")]
        staticCodes citeCtx literal @?= ["G02106"]
        runtimeCodes citeCtx literal @?= ["G02106"]
        mapM_
          ( \(src, code) -> do
              staticCodes citeCtx src @?= []
              runtimeCodes citeCtx src @?= [code]
          )
          computed,
      testCase "root ADR 0518 I1, I2: plugin overrides keep their numeric argument reader" $ do
        let plugin = PluginCommand (\_ _ _ -> Right ([], []))
            pluginCtx = baseCtx {ctxPlugins = noPlugins {phOverrides = Map.singleton BCite plugin}}
            literal = "[cite 3...1]\n"
            computed = "[cite [= 3...1]]\n"
        staticCodes pluginCtx literal @?= ["G02106"]
        runtimeCodes pluginCtx literal @?= ["G02106"]
        staticCodes pluginCtx computed @?= []
        runtimeCodes pluginCtx computed @?= ["G02106"]
        staticCodes pluginCtx "[cite 1...3]\n" @?= []
        runtimeCodes pluginCtx "[cite 1...3]\n" @?= [],
      testCase "root ADR 0518 I2, I3: a swatch supplied by a positional spread is checked once" $ do
        let src = "[color *[[\"mauve\"]]: 文]\n"
        staticCodes baseCtx src @?= []
        runtimeCodes baseCtx src @?= ["G02017"],
      testCase "root ADR 0518 I3: a known written swatch and an extra argument retain the arity diagnostic" $ do
        let src = "[color mauve extra: 文]\n"
            ctx = baseCtx {ctxSwatches = Set.singleton "mauve"}
        staticCodes ctx src @?= []
        runtimeCodes ctx src @?= ["G02161"],
      testCase "root ADR 0518 I2, I3: a kenten shape from a spread is checked once by evaluation" $ do
        let src = "[kenten **[{shape: \"star\"}]: 文]\n"
        staticCodes baseCtx src @?= []
        runtimeCodes baseCtx src @?= ["G02039"],
      testCase "root ADR 0518 I1, I3: written ASCII digits in tcy produce a single notice" $ do
        staticCodes baseCtx "[tcy: 12]\n" @?= ["G02063"]
        staticCodes baseCtx "[tcy: １２]\n" @?= []
        runtimeCodes baseCtx "[tcy: 12]\n" @?= ["G02063"],
      testCase "root ADR 0518 I1, I3: the static pass reports proof comments in prod" $ do
        let src = "[= missing]\n\n本文%%= 確認 %%.\n"
            prod = baseCtx {ctxProfile = Prod}
        staticCodes baseCtx src @?= []
        staticCodes prod src @?= ["G02005"]
        runtimeCodes prod src @?= ["G02002", "G02005"]
    ]
