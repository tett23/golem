-- | A first group of source-level argument and profile checks (root ADR 0518).
module StaticLiteralSpec (tests) where

import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Doc.IR (ChannelDecl (..), ChannelOrder (..))
import Golem.Eval.Builtin (BuiltinInline (BCite))
import Golem.Eval.File.Block (staticCommandDiagnostics)
import Golem.Eval.File.Context (EvalContext (..), PluginCommand (..), PluginHook (..), noPlugins)
import Golem.Eval.LiteralChecks (NameRule (..), literalNameDiagnostic, proofCommentDiagnostic, tcyNumberNotice)
import Golem.Eval.Value (Value (..))
import Golem.Parser (parseAst)
import Golem.Project.Style.Checks (parseStyle)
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
    [ testCase "root ADR 0518 I4: reusable name and profile checks retain the diagnostic sites" $ do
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
      testCase "root ADR 0518 I1, I3: written paragraph style names retain the paragraph and table sites" $ do
        let paragraph = "@style missing\nText [= missing].\n"
            table = "@style \"missing\"\n| a |\n| --- |\n| b |\n"
        staticCodes baseCtx paragraph @?= ["G02047"]
        runtimeCodes baseCtx paragraph @?= ["G02002", "G02047"]
        map (spanStart . diagSpan) (staticFor baseCtx paragraph) @?= [15]
        staticCodes baseCtx table @?= ["G02047"]
        runtimeCodes baseCtx table @?= ["G02047"]
        map (spanStart . diagSpan) (staticFor baseCtx table) @?= [0],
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
        staticCodes failed "@channel\n" @?= ["G02090"]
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
        staticCodes baseCtx source @?= ["G02092", "G02097", "G02099"]
        runtimeCodes baseCtx source @?= ["G02092", "G02097", "G02099"],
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
              [ ("[link https://example.com/: 例]\n", "G02124"),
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
              [ ("[link [= 3]: 例]\n", "G02124"),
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
            ("[number-text 3 style=roman]\n", "G02019"),
            ("@number invalid\n# 見出し\n", "G02027"),
            ("@number \"1\"\n# 見出し\n", "G02027"),
            ("##1.2.3##\n", "G02078"),
            ("##3:roman##\n", "G02019")
          ],
      testCase "root ADR 0518 I1, I3: numeric style errors survive unrelated failures without repeated codes" $ do
        let missingNumber = "[number-text [= missing] style=roman]\n"
            wrongSlot = "[number-text 3 style=roman: 文]\n"
            redundant = "[number-text [= \"invalid\"] style=roman]\n"
        staticCodes baseCtx missingNumber @?= ["G02019"]
        runtimeCodes baseCtx missingNumber @?= ["G02002", "G02019"]
        staticCodes baseCtx wrongSlot @?= ["G02019", "G02038"]
        runtimeCodes baseCtx wrongSlot @?= ["G02019", "G02038"]
        runtimeCodes baseCtx redundant @?= ["G02019"],
      testCase "root ADR 0518 I2: numeric values from evaluation and literal code keep their existing behavior" $ do
        let computed = ["[number-text [= \"invalid\"]]\n", "[number-text 3 **[{style: \"roman\"}]]\n", "@number [= \"invalid\"]\n# 見出し\n"]
        mapM_ (\src -> staticCodes baseCtx src @?= []) computed
        map (runtimeCodes baseCtx) computed @?= [["G02019"], ["G02019"], ["G02027"]]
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
            ("@blank-line 1e1301\n  body\n", ["G02086", "G02092"])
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
      testCase "root ADR 0518 I3: an invalid number of swatches has just the arity diagnostic" $ do
        let src = "[color mauve extra: 文]\n"
        staticCodes baseCtx src @?= []
        runtimeCodes baseCtx src @?= ["G02017"],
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
