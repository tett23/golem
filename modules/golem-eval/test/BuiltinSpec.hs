-- | The built-in inline commands as a sum type (docs/adr ADR 0027).
module BuiltinSpec (tests) where

import Control.Monad (forM_)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text qualified as T
import Golem.Doc.IR (BlockBody (FrameBlock, Separator), ChannelDecl (ChannelDecl), ChannelOrder (OrderReading), blockBody, blockSpan)
import Golem.Eval.Builtin
import Golem.Eval.File.Context (EvalContext (..), PluginBlockCommand (..), PluginCommand (..), PluginHook (..), builtinInlineCommands, noPlugins)
import Golem.Eval.Value (Value (VArray, VHash, VString))
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Project.Style.Types (LineBreaks (JoinLines))
import Golem.Syntax (FileId (..), diagMessage, diagSpan, mkSpan)
import Support (baseCtx, diagCodeText, diagSite, evalSource, resultBlocks, staticCommandDiagnostics)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "built-in inline commands (docs/adr ADR 0027)"
    [ testCase "root ADR 0545 I1, I2: explicit unknown keys retain their own sites and do not hide a known value error" $ do
        let src = "[kenten wrong=1 other=2 shape=unknown: x]\n"
        unknowns (sourceDiagnostics src) @?= [site src "wrong", site src "other"]
        unknowns (diagnostics baseCtx src) @?= [site src "wrong", site src "other"]
        sort (map diagCodeText (diagnostics baseCtx src)) @?= ["G02039", "G02339", "G02339"],
      testCase "root ADR 0545 I1, I2: repeated unknowns and separate expansions each report once" $ do
        let src = "[kenten wrong=1 wrong=2 **[{extra: 3, wrong: 4}]: x]\n"
            spread = "**[{extra: 3, wrong: 4}]"
            repeated = fst (site src "wrong=2")
        unknowns (diagnostics baseCtx src) @?= [site src "wrong", (repeated, repeated + 5), site src spread, site src spread]
        map diagCodeText (diagnostics baseCtx src) @?= replicate 4 "G02339"
        map diagCodeText (diagnostics baseCtx "[kenten wrong=1 **[0]: x]\n") @?= ["G02339", "G02112"],
      testCase "root ADR 0545 I1: standalone block commands and attached attributes check expanded names" $ do
        let block = "@toc **[{wrong: 1}]\n"
            attribute = "@notoc **[{wrong: 1}]\n# Heading\n"
        unknowns (diagnostics baseCtx block) @?= [site block "**[{wrong: 1}]"]
        unknowns (diagnostics baseCtx attribute) @?= [site attribute "**[{wrong: 1}]"],
      testCase "root ADR 0545 I3: plugin overrides retain their own keyword contracts" $ do
        let overrides =
              noPlugins
                { phOverrides = Map.singleton BKenten (PluginCommand (\_ _ _ -> Right ([], []))),
                  phBlockOverrides = Map.singleton BlockToc (PluginBlockCommand (\_ _ _ -> Right ([], Map.empty, [])))
                }
        map diagCodeText (diagnostics (baseCtx {ctxPlugins = overrides}) "[kenten wrong=1 **[{extra: 2}]: x]\n\n@toc wrong=1\n") @?= [],
      testCase "root ADR 0567 I1, I5: dedicated settings, citation and retired spelling diagnostics stay in place" $ do
        forM_
          [ ("@manifest paragraph-separater=line\n", ["G02050"]),
            ("@manifest title=x title=x\n", ["G02077"]),
            ("[cite key pages=1]\n", ["G02021", "G02297"]),
            ("@table src=table.csv\n", ["G02252"]),
            ("@listing code.hs src=another.hs\n", ["G02253"]),
            ("@listing src=a.hs src=b.hs\n", ["G02077"])
          ]
          (\(src, codes) -> assertEqual (T.unpack src) codes (map diagCodeText (diagnostics baseCtx src))),
      testCase "root ADR 0567 I2, I5: a retired source key does not hide an independent unknown key" $ do
        let src = "@table src=table.csv typo=1\n"
            ds = diagnostics baseCtx src
        unknowns ds @?= [site src "typo"]
        sort (map diagCodeText ds) @?= ["G02252", "G02339"],
      testCase "root ADR 0567 I2, I3: a failed expansion does not hide the explicit key or a successful expansion" $ do
        let src = "[strong typo=1 **[0] **[{extra: 2}]: text]\n"
            ds = diagnostics baseCtx src
        unknowns ds @?= [site src "typo", site src "**[{extra: 2}]"]
        sort (map diagCodeText ds) @?= ["G02112", "G02339", "G02339"],
      testCase "root ADR 0567 I2, I3: known values and unknown keys are checked separately" $ do
        let src = "@toc typo=1 depth=7\n"
            ds = diagnostics baseCtx src
        unknowns ds @?= [site src "typo"]
        sort (map diagCodeText ds) @?= ["G02025", "G02339"],
      testCase "root ADR 0514 I1, I4: a rejected prose slot still reports its unknown command" $
        sort (map diagCodeText (fst (evalSource baseCtx "[cite key: [unknown]]\n"))) @?= ["G02022", "G02038"],
      testCase "root ADR 0514 I1, I2: every unknown name is reported once" $
        map diagCodeText (fst (evalSource baseCtx "@unknown\n\n[unknown] [unknown]\n")) @?= ["G02009", "G02022", "G02022"],
      testCase "root ADR 0515 I1, I3: errors in arguments and prose slots are independent" $
        sort (map diagCodeText (fst (evalSource baseCtx "[shy extra: one|two]\n"))) @?= ["G02038", "G02152"],
      testCase "root ADR 0515 I2: positional spreads keep their evaluation-time diagnostics" $ do
        map diagCodeText (fst (evalSource baseCtx "[shy *[[\"a\", \"b\"]]]\n")) @?= ["G02152"]
        map diagCodeText (fst (evalSource baseCtx "[shy *[[]]]\n")) @?= [],
      testCase "root ADR 0515 I4: an invalid kenten slot count is reported once" $
        map diagCodeText (fst (evalSource baseCtx "[kenten: one|two]\n")) @?= ["G02038"],
      testCase "root ADR 0515 I1: all inline commands have source fixtures with zero to three arguments and slots" $
        forM_ [(name, args, slots) | name <- map builtinName allBuiltins, args <- [0 .. 3], slots <- [0 .. 3]] $ \(name, args, slots) -> do
          let positional = case name of
                "link" -> " \"https://example.com/\""
                "number-text" -> " 1"
                "lang" -> " en"
                "aki" -> " 0"
                _ -> " x"
              src = "[" <> name <> T.replicate args positional <> (if slots == 0 then "" else ": " <> T.intercalate "|" (replicate slots "text")) <> "]\n"
              (file, _, _) = parseAst (FileId 1) src
              ctx = baseCtx {ctxSwatches = Set.singleton "x", ctxCharStyles = Set.singleton "x"}
              expected =
                ["G02038" | if name == "math" then args > 0 || slots == 0 else invalidSlots name args slots]
                  <> argumentCodes name args
                  <> ["G02342" | slots == 1, name `elem` ["ivs", "cid", "ot-features", "font-axes", "font-fallback"]]
                  <> ["G02820" | slots == 1, name == "dakuten"]
          assertEqual (T.unpack src) expected (map diagCodeText (staticCommandDiagnostics ctx file)),
      testCase "root ADR 0515 I1: all block commands have fixtures with zero to three arguments and optional bodies" $
        forM_ [(name, args, body) | name <- builtinBlockCommands, args <- [0 .. 3], body <- [False, True]] $ \(name, args, body) -> do
          let loc = A.Located (mkSpan (FileId 1) 0 10)
              positional = case name of
                "figure" -> "x.png"
                "page-break" -> "recto"
                "need-lines" -> "1"
                "no-page-break" -> "1"
                "blank-line" -> "1"
                "page-lines" -> "+1"
                "number" -> "1"
                "style" -> "body"
                "column-widths" -> "auto"
                "lang" -> "en"
                _ -> "x"
              argv = replicate args (loc (A.Positional (A.Word positional))) <> [loc (A.Keyword (loc "alt") (A.Word "x")) | name == "figure"]
              blocks = [loc (A.Paragraph [loc (A.Text "body")]) | body]
              file = A.File (FileId 1) [loc (A.BlockCommand (loc name) argv Nothing blocks)]
              ctx = baseCtx {ctxMeta = Map.fromList [("language", VString "ja"), ("printings", VArray [VHash Map.empty])], ctxParaStyles = Map.singleton "body" JoinLines, ctxPlugins = noPlugins {phChannels = Map.singleton "x" (ChannelDecl "x" OrderReading False)}}
              expected = blockCodes name args body <> ["G02097" | name == "blank-line", args > 0, body]
          assertEqual (show (name, args, body)) expected (map diagCodeText (staticCommandDiagnostics ctx file)),
      testCase "root ADR 0518 I1, I3: source layout names use the spans of the unmodified IR" $ do
        let src = "[= missing]\n\n@frame absent-frame\n  本文。\n\n@separator absent-separator\n"
            (file, _, _) = parseAst (FileId 1) src
            (ds, result) = evalSource baseCtx src
            expected =
              [ ("G03289", "[frames] にないフレームの名前です: absent-frame"),
                ("G04105", "区切りスタイルがありません: absent-separator")
              ]
            layoutFindings findings =
              [(diagCodeText d, diagMessage d, diagSpan d) | d <- findings, diagCodeText d `elem` map fst expected]
            irSites = [blockSpan b | b <- resultBlocks result, case blockBody b of FrameBlock {} -> True; Separator {} -> True; _ -> False]
            wanted = [(code, message, irSite) | ((code, message), irSite) <- zip expected irSites]
        length irSites @?= 2
        layoutFindings (staticCommandDiagnostics baseCtx file) @?= wanted
        layoutFindings ds @?= wanted,
      testCase "root ADR 0518 I1: trailing argument errors do not hide missing layout names" $ do
        let src = "@frame absent-frame \"not-a-variable\"\n\n@separator absent-separator extra\n"
            (file, _, _) = parseAst (FileId 1) src
            expected = ["G02158", "G02255", "G03289", "G04105"]
        sort (map diagCodeText (staticCommandDiagnostics baseCtx file)) @?= expected
        sort (map diagCodeText (diagnostics baseCtx src)) @?= expected,
      testCase "root ADR 0518 I2: the default separator and a plugin override do not use explicit style lookup" $ do
        let override = noPlugins {phBlockOverrides = Map.singleton BlockSeparator (PluginBlockCommand (\_ _ _ -> Right ([], Map.empty, [])))}
            check context src = let (file, _, _) = parseAst (FileId 1) src in map diagCodeText (staticCommandDiagnostics context file)
        check baseCtx "@separator default\n" @?= []
        check (baseCtx {ctxPlugins = override}) "@separator absent-separator\n" @?= []
        check baseCtx "@separator *[[\"absent-separator\"]]\n" @?= [],
      testCase "root ADR 0515 I5: every named block command has a signature" $
        map (isJust . blockSignature) builtinBlockCommands @?= replicate (length builtinBlockCommands) True,
      testCase "root ADR 0515 I1, I3: the frame signature accepts a content reference and rejects a quoted one once" $ do
        let valid = "@set content\n  text\n\n@frame box content\n"
            malformed = "@frame box \"content\"\n"
            checked source =
              let (file, _, _) = parseAst (FileId 1) source
               in map diagCodeText (staticCommandDiagnostics baseCtx file)
        checked valid @?= []
        checked malformed @?= ["G02255"]
        map diagCodeText (fst (evalSource baseCtx valid)) @?= []
        map diagCodeText (fst (evalSource baseCtx malformed)) @?= ["G02255"],
      testCase "root ADR 0380 I1: warichu and upright are built-in prose commands" $
        assertBool "both commands are built in" (all (isJust . parseBuiltin) ["warichu", "upright"]),
      testCase "parseBuiltin is the inverse of builtinName" $
        [(b, parseBuiltin (builtinName b)) | b <- allBuiltins] @?= [(b, Just b) | b <- allBuiltins],
      testCase "allBuiltins holds every constructor once" $ do
        sort allBuiltins @?= [minBound .. maxBound]
        length allBuiltins @?= length [minBound .. maxBound :: BuiltinInline],
      testCase "parseBuiltin rejects names that are not built in" $
        map parseBuiltin ["nope", "", "Strong", "greet", "strong "] @?= replicate 5 Nothing,
      testCase "builtinInlineCommands keeps its names and order" $
        builtinInlineCommands @?= ["strong", "bold", "italic", "code", "ruby", "kenten", "color", "style", "warichu", "upright", "tcy", "number-text", "ref-number", "ref-title", "ref-page", "note", "sidenote", "endnote", "index", "cite", "cites", "aki", "kern", "link", "lang", "q", "shy", "fill", "br", "join-left", "join-up", "distribute", "ivs", "cid", "ot-features", "font-axes", "font-fallback", "outline", "hide", "dakuten", "math", "unconverted"],
      -- docs/adr ADR 0031, root ADR 0471: a plugin may override every built-in inline command
      testCase "root ADR 0471 I2: every built-in inline command is one a plugin may override" $
        map builtinName allBuiltins @?= builtinInlineCommands,
      testCase "takesNoSlot marks the commands without a prose slot" $
        [builtinName b | b <- allBuiltins, takesNoSlot b] @?= ["number-text", "ref-number", "ref-title", "ref-page", "cite", "shy", "fill", "br", "join-left", "join-up", "unconverted"],
      testCase "pluginCommandName refuses every built-in name" $ do
        map pluginCommandName builtinInlineCommands @?= map (const Nothing) builtinInlineCommands
        fmap unPluginCommandName (pluginCommandName "greet") @?= Just "greet"
        assertBool "a non-built-in name" (isJust (pluginCommandName "nope"))
    ]
  where
    diagnostics ctx src = fst (evalSource ctx src)
    sourceDiagnostics src = let (file, _, _) = parseAst (FileId 1) src in staticCommandDiagnostics baseCtx file
    unknowns ds = [(start, end) | ("G02339", _, start, end) <- map diagSite ds]
    site src key = let start = T.length (fst (T.breakOn key src)) in (start, start + T.length key)
    invalidSlots name args slots
      | name `elem` ["number-text", "ref-number", "ref-title", "ref-page", "cite", "shy", "fill", "br", "join-left", "join-up", "unconverted"] = slots > 0
      | name `elem` ["note", "endnote"] = slots > 1 || slots > 0 && args > 0
      | name == "cites" = slots == 0 || args > 0
      | name == "link" = slots > 1
      | name `elem` ["aki", "kern", "distribute"] = False
      | otherwise = slots /= 1
    argumentCodes name args =
      ["G02131" | name == "lang", args /= 1]
        <> ["G02124" | name == "link", args /= 1]
        <> ["G02019" | name == "number-text", args /= 1]
        <> ["G02152" | name == "shy", args /= 0]
        <> ["G02301" | name == "fill", args /= 0]
        <> [if args == 1 then "G02827" else "G02828" | name == "unconverted"]
    blockCodes name count body =
      ["G02096" | name `elem` ["column-break", "printings"], count > 0]
        <> ["G02096" | name == "no-page-break", count > 1]
        <> ["G02158" | name == "separator", count /= 1 || body]
        <> ["G02183" | name == "set", count /= 1]
        <> ["G02255" | name == "frame", count `notElem` [1, 2]]
        <> ["G02032" | name == "figure", count /= 1]
        <> ["G02034" | name == "table", count == 0]
        <> ["G02130" | name == "table", count > 1]
        <> ["G02036" | name == "listing", count == 0]
        <> ["G02253" | name == "listing", count > 1]
        <> ["G02131" | name == "lang", body, count /= 1]
        <> ["G02097" | body, name `elem` ["printings", "page-break", "column-break", "no-page-break", "need-lines", "page-lines", "toc", "index", "bibliography", "channel", "table", "listing", "import", "path"]]
        -- the evaluation reports it, after the static pass
        <> ["G02174" | name == "channel", count /= 1]
