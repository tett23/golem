module Main (main) where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Eval.File.Context (Overrides (..), Space (..), Usage (..), noOverrides)
import Golem.Lint
import Golem.Parser (parse)
import Golem.Parser.SourceSettings
import Golem.Syntax
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

-- | The blank-line style, which the tests are written in (the default before docs/adr/0193).
blankLine :: SourceSettings
blankLine = SourceSettings BlankLineSeparated

newlineCodes :: Text -> [Text]
newlineCodes = newlineCodesWith (Set.fromList ["verse"])

newlineCodesWith :: Set.Set Text -> Text -> [Text]
newlineCodesWith = newlineCodesIn blankLine

newlineCodesIn :: SourceSettings -> Set.Set Text -> Text -> [Text]
newlineCodesIn source keep src = [c | d <- latinJoinedByNewline source keep noOverrides (FileId 0) (fst (parse (FileId 0) src)), let DiagnosticCode c = diagCode d]

usage :: Usage
usage = Usage [] Set.empty Map.empty [] [] Set.empty noOverrides

codes :: [Diagnostic] -> [Text]
codes = map (\d -> let DiagnosticCode c = diagCode d in c)

sp :: SrcSpan
sp = mkSpan (FileId 0) 0 1

-- | (code, start, end) of each G05001 with the keep style verse.
newlineSpans :: SourceSettings -> Text -> [(Text, Int, Int)]
newlineSpans source src =
  [ (c, spanStart (diagSpan d), spanEnd (diagSpan d))
  | d <- latinJoinedByNewline source (Set.fromList ["verse"]) noOverrides (FileId 0) (fst (parse (FileId 0) src)),
    let DiagnosticCode c = diagCode d
  ]

-- | (code, start, end) of each G05101 of a source.
numberSpans :: Text -> [(Text, Int, Int)]
numberSpans src =
  [ (c, spanStart (diagSpan d), spanEnd (diagSpan d))
  | d <- numberPeriodLines (FileId 0) (fst (parse (FileId 0) src)),
    let DiagnosticCode c = diagCode d
  ]

-- | (code, message) of each diagnostic.
coded :: [Diagnostic] -> [(Text, Text)]
coded = map (\d -> let DiagnosticCode c = diagCode d in (c, diagMessage d))

tests :: TestTree
tests =
  testGroup
    "golem-lint (ADR 0001)"
    [ testCase "G05001 only between Latin characters" $ do
        newlineCodes "This is\nEnglish\n" @?= ["G05001"]
        newlineCodes "日本語の\n文章\n" @?= []
        newlineCodes "Golem は\n日本語\n" @?= []
        newlineCodes "日本語\nGolem\n" @?= []
        newlineCodes "Ελληνικά\nκείμενο\n" @?= ["G05001"],
      testCase "root ADR 0784: the TeX of a formula is not text of G05001 and G05101" $ do
        newlineCodes "[math: a\nb]\n" @?= []
        newlineCodes "This [math: a\nb] is\n" @?= []
        newlineCodes "This [math: a] is\nEnglish\n" @?= ["G05001"]
        numberSpans "式 [math: a\n1. b]\n" @?= [],
      testCase "root ADR 0786: the source of a picture is not text of G05001 and G05101" $ do
        newlineCodes "This [math alt=\"x\": \\tikz\n\\fill (0,0);] is\n" @?= []
        numberSpans "図 [math alt=\"x\": \\tikz\n1. b;]\n" @?= [],
      testCase "G05001 sees through indentation of continuation lines but not commands" $ do
        newlineCodes "- word\n  word\n" @?= ["G05001"]
        newlineCodes "[strong: a]\n[strong: b]\n" @?= [],
      testCase "G05001 does not apply to the line breaks of keep styles (docs/adr ADR 0003, 0005)" $ do
        newlineCodes "@style verse\n  Full fathom five\n  Of his bones\n" @?= []
        newlineCodes "@style verse\nFull fathom five\nOf his bones\n" @?= []
        newlineCodes "@label song\n@style verse\nFull fathom five\nOf his bones\n" @?= []
        newlineCodes "Full fathom five\nOf his bones\n" @?= ["G05001"]
        newlineCodes "@style verse\n  [note: a\n  b] x\n" @?= ["G05001"]
        newlineCodes "@style quote\n  Full fathom five\n  Of his bones\n" @?= ["G05001"]
        newlineCodes "@style quote\nFull fathom five\nOf his bones\n" @?= ["G05001"]
        newlineCodesWith (Set.fromList ["verse", "quote"]) "@style quote\n  Full fathom five\n  Of his bones\n" @?= []
        -- a style a file defines (docs/adr ADR 0014)
        newlineCodesWith (Set.fromList ["verse", "letter"]) "@style letter\n  Full fathom five\n  Of his bones\n" @?= []
        newlineCodes "@figure a.png alt=x\n  Full fathom\n  five\n" @?= ["G05001"],
      testCase "root ADR 0471: a @style the file overrides keeps no lines; before the @import line, and in another file, it does" $ do
        let codesWith o s = [c | d <- latinJoinedByNewline blankLine (Set.fromList ["verse"]) o (FileId 0) (fst (parse (FileId 0) s)), let DiagnosticCode c = diagCode d]
            src = "@style verse\n  Full fathom five\n  Of his bones\n"
        -- listed by an @import line before it, or by a plugin
        codesWith (Overrides Set.empty [(BlockSpace, "style", 0)]) src @?= ["G05001"]
        codesWith (Overrides (Set.fromList [(BlockSpace, "style")]) []) src @?= ["G05001"]
        codesWith (Overrides (Set.fromList [(BlockSpace, "style")]) []) ("@label song\n" <> src) @?= ["G05001"]
        -- listed by an @import line after it, or as an inline command alone
        codesWith (Overrides Set.empty [(BlockSpace, "style", 1000)]) src @?= []
        codesWith (Overrides (Set.fromList [(InlineSpace, "style")]) []) src @?= [],
      testCase "G05001 does not apply to hard line breaks (docs/adr ADR 0016)" $ do
        newlineCodes "Full fathom\\\nfive\n" @?= []
        newlineCodes "Full fathom\nfive\n" @?= ["G05001"],
      testCase "G05001 sees through the spaces the language ignores at the end of a line (golem-lint ADR 0002)" $ do
        newlineSpans blankLine "word  \nword\n" @?= [("G05001", 6, 7)]
        newlineCodes "word\t\nword\n" @?= ["G05001"]
        newlineCodes "- word  \n   word\n" @?= ["G05001"]
        newlineCodes "word\x3000\nword\n" @?= []
        newlineCodes "word\\ \nword\n" @?= []
        newlineCodes "word  \\\nword\n" @?= []
        newlineCodes "語  \nword\n" @?= [],
      testCase "G05001 does not apply to the newlines that separate paragraphs (docs/adr ADR 0013)" $ do
        let lineCodes = newlineCodesIn (SourceSettings LineSeparated) (Set.fromList ["verse"])
        lineCodes "Full fathom\nfive\n" @?= []
        newlineCodes "Full fathom\nfive\n" @?= ["G05001"]
        lineCodes "- Full fathom\n  five\n" @?= []
        lineCodes "@style quote\n  Full fathom\n  five\n" @?= []
        lineCodes "[note: a\nb] x\n" @?= ["G05001"],
      testCase "G05002 unused variable, unless an importer uses it" $ do
        let defining = FileLint (FileId 1) "common.gm" (fst (parse (FileId 1) "")) blankLine usage {usageDefined = [("x", sp), ("y", sp)]}
            importing = FileLint (FileId 2) "ch.gm" (fst (parse (FileId 2) "")) blankLine usage {usageImports = [("c", "common.gm", sp)], usageNamespaceRefs = Map.fromList [("c", Set.fromList ["x"])]}
        codes (lint (LintInput [defining, importing] Map.empty Set.empty (Set.fromList ["verse"]))) @?= ["G05002"],
      testCase "G05003 unused import" $ do
        let f = FileLint (FileId 1) "a.gm" (fst (parse (FileId 1) "")) blankLine usage {usageImports = [("v", "v.gm", sp)]}
        codes (lint (LintInput [f] Map.empty Set.empty (Set.fromList ["verse"]))) @?= ["G05003"],
      testCase "root ADR 0451 I2: G05003 at each listed name no one uses" $ do
        let at s = mkSpan (FileId 1) s (s + 1)
            f = FileLint (FileId 1) "a.gm" (fst (parse (FileId 1) "")) blankLine usage {usageListed = [("total", "total", "f.emet", at 3), ("price", "price", "v.gm", at 9), ("rate", "rate", "v.gm", at 6)], usageListedRefs = Set.fromList ["price"]}
            ds = lint (LintInput [f] Map.empty Set.empty Set.empty)
        coded ds @?= [("G05003", "使われていない import の名前です: total"), ("G05003", "使われていない import の名前です: rate")]
        map (spanStart . diagSpan) ds @?= [3, 6],
      testCase "root ADR 0451 I2: G05002 counts a variable an importer uses by its listed name" $ do
        let defining = FileLint (FileId 1) "common.gm" (fst (parse (FileId 1) "")) blankLine usage {usageDefined = [("x", sp), ("y", sp), ("z", sp)]}
            importing = FileLint (FileId 2) "ch.gm" (fst (parse (FileId 2) "")) blankLine usage {usageListed = [("x", "x", "common.gm", sp), ("y", "y", "common.gm", sp)], usageListedRefs = Set.fromList ["x"]}
            elsewhere = FileLint (FileId 3) "other.gm" (fst (parse (FileId 3) "")) blankLine usage {usageListed = [("z", "z", "other-common.gm", sp)], usageListedRefs = Set.fromList ["z"]}
        coded (lint (LintInput [defining, importing, elsewhere] Map.empty Set.empty Set.empty)) @?= [("G05002", "使われていない変数です: y"), ("G05002", "使われていない変数です: z"), ("G05003", "使われていない import の名前です: y")],
      testCase "root ADR 0458: G05003 counts an aliased item by its alias, at the alias" $ do
        let at s = mkSpan (FileId 1) s (s + 1)
            f = FileLint (FileId 1) "a.gm" (fst (parse (FileId 1) "")) blankLine usage {usageListed = [("sum", "total", "f.emet", at 3), ("cost", "price", "v.gm", at 9), ("amount", "total", "f.emet", at 6)], usageListedRefs = Set.fromList ["cost", "total"]}
            ds = lint (LintInput [f] Map.empty Set.empty Set.empty)
        coded ds @?= [("G05003", "使われていない import の名前です: sum"), ("G05003", "使われていない import の名前です: amount")]
        map (spanStart . diagSpan) ds @?= [3, 6],
      testCase "root ADR 0458: G05002 counts a variable an importer uses by its alias" $ do
        let defining = FileLint (FileId 1) "common.gm" (fst (parse (FileId 1) "")) blankLine usage {usageDefined = [("x", sp), ("y", sp)]}
            importing = FileLint (FileId 2) "ch.gm" (fst (parse (FileId 2) "")) blankLine usage {usageListed = [("a", "x", "common.gm", sp), ("y", "x", "common.gm", sp)], usageListedRefs = Set.fromList ["a", "y"]}
        coded (lint (LintInput [defining, importing] Map.empty Set.empty Set.empty)) @?= [("G05002", "使われていない変数です: y")],
      testCase "G05004 unreferenced labels are warnings, errors in prod" $ do
        let ds = lint (LintInput [] (Map.fromList [("a", sp), ("b", sp)]) (Set.fromList ["a"]) (Set.fromList ["verse"]))
        map diagSeverity ds @?= [Warning]
        map (diagSeverity . adjustForProfile Prod) ds @?= [Error]
        coded ds @?= [("G05004", "参照されていないラベルです: b")],
      testGroup
        "root ADR 0647: G05101, a line of a paragraph that starts with a number and a period"
        [ testCase "root ADR 0647 I1: a paragraph that starts with digits, a period and a space is one G05101 there" $ do
            numberSpans "1. 一つめ\n" @?= [("G05101", 0, 3)]
            numberSpans "12. 十二\n" @?= [("G05101", 0, 4)],
          testCase "root ADR 0647 I1: a period not followed by a space, or no digit before it, is no G05101" $ do
            numberSpans "1.5 倍\n" @?= []
            numberSpans "1.\n" @?= []
            numberSpans "1.\n\n次の段落。\n" @?= []
            numberSpans ". 一つめ\n" @?= []
            numberSpans "a1. 一つめ\n" @?= []
            numberSpans "１. 全角の数字\n" @?= []
            numberSpans "1.\x3000全角の空白\n" @?= []
            numberSpans "1\\. 逃がした点\n" @?= []
            numberSpans "第 1. 節\n" @?= [],
          testCase "root ADR 0647 I1: the list markers are no G05101, a body that starts with a number and a period is one" $ do
            numberSpans "+ 一つめ\n" @?= []
            numberSpans "- 一つめ\n" @?= []
            numberSpans "+ 1. 一つめ\n" @?= [("G05101", 2, 5)]
            numberSpans "- 1. 一つめ\n" @?= [("G05101", 2, 5)]
            numberSpans "- a\n  2. b\n" @?= [("G05101", 6, 9)],
          testCase "root ADR 0647 I1: headings, table cells, code blocks, arguments and commands are no G05101" $ do
            numberSpans "# 1. はじめに\n" @?= []
            numberSpans "[code: 1. x] y\n" @?= []
            numberSpans "| 1. a | b |\n| --- | --- |\n| 2. c | d |\n" @?= []
            numberSpans "```\n1. x\n```\n" @?= []
            numberSpans "@figure a.png alt=\"1. x\"\n" @?= [],
          testCase "root ADR 0647 I1: each line of a paragraph that starts so is one G05101, the others none" $ do
            numberSpans "1. a\n2. b\n" @?= [("G05101", 0, 3), ("G05101", 5, 8)]
            numberSpans "前の行\n1. a\n" @?= [("G05101", 10, 13)]
            numberSpans "前の行 1. a\n" @?= []
            numberSpans "1. a\n\n2. b\n" @?= [("G05101", 0, 3), ("G05101", 6, 9)],
          testCase "root ADR 0647 I1: the paragraphs in the bodies of block commands count" $ do
            numberSpans "@figure a.png alt=x\n  1. キャプション\n" @?= [("G05101", 22, 25)]
            numberSpans "@style quote\n  1. a\n" @?= [("G05101", 15, 18)],
          testCase "root ADR 0647 I1: G05101 is a notice with a message on the numbered lists, and lint reports it" $ do
            let f = FileLint (FileId 0) "a.gm" (fst (parse (FileId 0) "1. a\n")) blankLine usage
                ds = lint (LintInput [f] Map.empty Set.empty Set.empty)
            map (\d -> (diagCode d, diagSeverity d)) ds @?= [(DiagnosticCode "G05101", Notice)]
            map diagMessage ds @?= ["行頭の数とピリオドは番号付きリストになりません。番号付きリストは行頭に「+ 」を書きます"]
        ],
      testGroup
        "exact diagnostics"
        [ testCase "G05001 is the one character of the newline, with its message" $ do
            newlineSpans blankLine "This is\nEnglish\n" @?= [("G05001", 7, 8)]
            map diagMessage (latinJoinedByNewline blankLine Set.empty noOverrides (FileId 0) (fst (parse (FileId 0) "a\nb\n")))
              @?= ["改行の前後が欧文なので、単語が空白なしにつながります。一行で書いてください"],
          testCase "G05001 counts the offsets of the blocks and slots before it" $ do
            newlineSpans blankLine "日本語。\n\none\ntwo\nthree\n" @?= [("G05001", 17, 18), ("G05001", 21, 22)]
            newlineSpans blankLine "- word\n  word\n" @?= [("G05001", 6, 7)]
            newlineSpans blankLine "@style verse\n  [note: a\n  b] x\n" @?= [("G05001", 23, 24)]
            newlineSpans (SourceSettings LineSeparated) "x [note: a\nb] y\n" @?= [("G05001", 10, 11)],
          testCase "G05001 stops at commands and expressions" $ do
            newlineSpans blankLine "[= 1]word\nword[= 1]\n" @?= [("G05001", 9, 10)]
            newlineSpans blankLine "word [= 1]\nword\n" @?= []
            newlineSpans blankLine "word\n[= 1] word\n" @?= [],
          testCase "the scripts that count as Latin, at the edges of their blocks" $ do
            let latin = "Az09\x00C0\x00FF\x024F\x1E00\x1EFF\x0370\x03B1\x04FF"
                other = "_ \x00AA\x00BF\x00D7\x0250\x1F00\x0500\x3042漢\xFF10\xFF41"
            filter (not . isLatinScript) latin @?= ""
            filter isLatinScript other @?= "",
          testCase "G05002 names the variable that no one uses" $ do
            let defining = FileLint (FileId 1) "common.gm" (fst (parse (FileId 1) "")) blankLine usage {usageDefined = [("x", sp), ("y", sp), ("z", sp)], usageReferenced = Set.fromList ["z"]}
                importing = FileLint (FileId 2) "ch.gm" (fst (parse (FileId 2) "")) blankLine usage {usageImports = [("c", "common.gm", sp)], usageNamespaceRefs = Map.fromList [("c", Set.fromList ["x"])]}
            coded (lint (LintInput [defining, importing] Map.empty Set.empty Set.empty)) @?= [("G05002", "使われていない変数です: y")],
          testCase "G05002: a reference through an import of another file does not count" $ do
            let defining = FileLint (FileId 1) "common.gm" (fst (parse (FileId 1) "")) blankLine usage {usageDefined = [("x", sp)]}
                importing = FileLint (FileId 2) "ch.gm" (fst (parse (FileId 2) "")) blankLine usage {usageImports = [("c", "other.gm", sp)], usageNamespaceRefs = Map.fromList [("c", Set.fromList ["x"])]}
            coded (lint (LintInput [defining, importing] Map.empty Set.empty Set.empty)) @?= [("G05002", "使われていない変数です: x")],
          testCase "G05003 names the import, and a used import is no error" $ do
            let at s = mkSpan (FileId 1) s (s + 1)
                f = FileLint (FileId 1) "a.gm" (fst (parse (FileId 1) "")) blankLine usage {usageImports = [("w", "w.gm", at 5), ("v", "v.gm", at 2), ("u", "u.gm", at 8)], usageNamespaceRefs = Map.fromList [("u", Set.fromList ["k"])]}
                ds = lint (LintInput [f] Map.empty Set.empty Set.empty)
            coded ds @?= [("G05003", "使われていない import です: v"), ("G05003", "使われていない import です: w")]
            map (spanStart . diagSpan) ds @?= [2, 5]
        ]
    ]
