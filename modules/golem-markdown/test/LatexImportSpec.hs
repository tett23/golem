-- the fuzzing imports each input twice, which these would make one import
-- and without the last flag GHC 9.10 makes wrong code of a length (GHC issue 27886)
{-# OPTIONS_GHC -fno-cse -fno-full-laziness -fno-float-in #-}

{- | golem import latex on the commands of theses (root ADR 0835): the
inputs of the table of the ADR, the 19 examples of the research note, and
the fuzzing. The fuzzing of a pull request draws 500 inputs of each kind from
a fixed seed; LATEX_FUZZ_SEED and LATEX_FUZZ_TESTS change both, and
LATEX_FUZZ_INPUT names a folder whose folder input has the files of each input
before it is converted, for an input that ends the process, and whose folder
failed has those of the last that did not pass, which is the smallest that was
found (scripts/ci/latex-fuzz.sh).
-}
module LatexImportSpec (Fuzzing, fuzzingFromEnvironment, latexImportTests) where

import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar)
import Control.DeepSeq (force)
import Control.Exception (SomeException, evaluate, try)
import Control.Monad (forM_, unless, when)
import Data.Bits (xor)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.Functor.Identity (runIdentity)
import Data.List (maximumBy, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Ord (comparing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeUtf8, decodeUtf8Lenient, encodeUtf8)
import Data.Word (Word64)
import Golem.Doc.Unconverted (commandChar)
import Golem.Markdown.Convert (ByteSpan (..), ConversionWarning (..), LatexFile (..), LatexImport (..), LatexTheorem (..), Treatment (..), importLatex)
import Golem.Parser (parseAst)
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Golem.Syntax.Span (FileId (..))
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Internal.Property (Skip (SkipNothing))
import Hedgehog.Internal.Seed qualified as Seed
import Hedgehog.Range qualified as Range
import KeptInput (keepInput)
import System.Environment (lookupEnv)
import System.Timeout (timeout)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (HedgehogReplay (..), testProperty)

-- | The seed, the number of inputs of each kind, and the folder for the files of an input.
data Fuzzing = Fuzzing Word64 Int (Maybe FilePath)

fuzzingFromEnvironment :: IO Fuzzing
fuzzingFromEnvironment = do
  seed <- lookupEnv "LATEX_FUZZ_SEED"
  tests <- lookupEnv "LATEX_FUZZ_TESTS"
  Fuzzing (maybe 835 read seed) (maybe 500 read tests) <$> lookupEnv "LATEX_FUZZ_INPUT"

-- | The import of a file with the files beside it; a path that leaves the folder is an error of the test.
importWith :: Map FilePath LatexFile -> ByteString -> LatexImport
importWith files = runIdentity . importLatex (pure . answer) [] "main.tex" (FileId 0)
  where
    answer path
      | "/" `T.isPrefixOf` T.pack path || ".." `elem` T.splitOn "/" (T.pack path) = error ("asked for " <> path)
      | otherwise = fromMaybe LatexFileMissing (Map.lookup path files)

texFiles :: [(FilePath, Text)] -> Map FilePath LatexFile
texFiles = Map.fromList . map (fmap (LatexFile . encodeUtf8))

importText :: Text -> LatexImport
importText = importWith Map.empty . encodeUtf8

-- | The source of an import, or its diagnostics as a source no test expects.
gmOf :: LatexImport -> Text
gmOf r = maybe (T.pack (show (liDiagnostics r))) decodeUtf8 (liSource r)

gm :: Text -> Text
gm = gmOf . importText

codes :: LatexImport -> [Text]
codes r = [c | Diagnostic {diagCode = DiagnosticCode c} <- liDiagnostics r]

-- | The reasons of the warnings of a code.
reasons :: Text -> LatexImport -> [Text]
reasons code r = [cwReason w | w <- liWarnings r, cwCode w == code]

-- | The import stops with the one error of the limits, which names the limit, and writes nothing.
stopsAt :: Text -> LatexImport -> Assertion
stopsAt limit r = do
  liSource r @?= Nothing
  assertBool (show (liDiagnostics r)) $ case liDiagnostics r of
    [d] -> diagCode d == DiagnosticCode "G10108" && diagSeverity d == Error && limit `T.isInfixOf` diagMessage d
    _ -> False

-- | Every byte of the input has one treatment (root ADR 0835 I1).
partitioned :: ByteString -> LatexImport -> Bool
partitioned bytes = tiled bytes . concat . take 1 . liTreatments

tiled :: ByteString -> [(ByteSpan, Treatment)] -> Bool
tiled bytes = go 0
  where
    go at = \case
      [] -> at == BS.length bytes
      (ByteSpan s e, _) : rest -> s == at && e > s && go e rest

-- | The treatment of the first place of a text in an input.
treatmentOf :: Text -> Text -> [Treatment]
treatmentOf needle src = [t | (ByteSpan s e, t) <- concat (take 1 (liTreatments (importText src))), s <= at, at < e]
  where
    at = BS.length (encodeUtf8 (fst (T.breakOn needle src)))

-- | A chain of definitions, each calling the next as many times as given.
chain :: Int -> Int -> Text
chain times n = T.concat ["\\newcommand{\\" <> name k <> "}{" <> (if k == n then "字" else T.replicate times ("\\" <> name (k + 1))) <> "}\n" | k <- [1 .. n]] <> "\\" <> name (1 :: Int) <> "\n"
  where
    name k = "x" <> T.map (\d -> toEnum (fromEnum 'a' + fromEnum d - fromEnum '0')) (T.pack (show k))

inDocument :: Text -> Text -> Text
inDocument preamble body = "\\documentclass{jsreport}\n" <> preamble <> "\n\\begin{document}\n" <> body <> "\n\\end{document}\n"

{- | The 19 examples of the research note: the definitions, the text, what the
source has, and the number of its marks.
-}
examples :: [(String, Text, Text, [Text], Int)]
examples =
  [ ( "a title page of its own",
      "\\makeatletter\n\\def\\studentnumber#1{\\gdef\\@studentnumber{#1}}\n\\renewcommand{\\maketitle}{\\begin{titlepage}{\\LARGE \\@title}\\end{titlepage}}\n\\makeatother\n\\title{題名}\\author{山田太郎}\\studentnumber{A123}",
      "\\maketitle\n本文です。",
      ["本文です。", "\\\\maketitle"],
      2
    ),
    ( "headings by startsection",
      "\\makeatletter\n\\renewcommand{\\section}{\\@startsection{section}{1}{\\z@}{1.5\\baselineskip}{.5\\baselineskip}{\\normalfont}}\n\\makeatother",
      "\\section{方法}\n本文です。",
      ["# 方法\n\n本文です。"],
      1
    ),
    ("chapter heads", "\\makeatletter\n\\def\\@makechapterhead#1{\\vspace*{2cm}{\\Huge 第\\thechapter 章 #1\\par}}\n\\makeatother", "\\chapter{序論}\n本文です。", ["# 序論\n\n本文です。"], 0),
    ("the form of a number", "\\renewcommand{\\thefigure}{\\thesection.\\arabic{figure}}", "\\begin{figure}[tb]\n\\centering\n\\caption{装置の図}\\label{fig:a}\n\\end{figure}\n図\\ref{fig:a}を見る。", ["装置の図"], 2),
    ("a theorem with a title", "\\newtheorem{theorem}{定理}[section]\n\\newtheorem{lemma}[theorem]{補題}", "\\begin{lemma}[小さい補題]\\label{lem:a}\n主張です。\n\\end{lemma}\n補題\\ref{lem:a}より従う。", ["小さい補題"], 2),
    ("a table", "\\makeatletter\n\\long\\def\\@makecaption#1#2{\\vskip 5pt \\setbox0=\\hbox{#1：#2}}\n\\makeatother", "\\begin{table}\n\\caption{測定の結果}\n\\begin{tabular}{lr}\n甲 & 1\\\\\n乙 & 2\n\\end{tabular}\n\\end{table}", ["@caption 測定の結果\n| 甲 | 1 |\n|:---|---:|\n| 乙 | 2 |"], 1),
    ("a figure and a table side by side", "\\makeatletter\n\\newcommand{\\figcaption}[1]{\\def\\@captype{figure}\\caption{#1}}\n\\makeatother", "\\begin{figure}\n\\begin{minipage}{.5\\linewidth}\n左の中身\\figcaption{左の図}\n\\end{minipage}\n\\end{figure}", ["左の中身"], 2),
    ("a command of a figure", "\\newcommand{\\fig}[4]{\\begin{figure}[tb]\\centering\\includegraphics[width=#2]{#1}\\caption{#3}\\label{#4}\\end{figure}}", "前の文です。\n\n\\fig{a.pdf}{8cm}{装置の図}{fig:a}\n\n図\\ref{fig:a}を見る。", ["@label fig-a\n@figure a.pdf alt=\"\"\n  装置の図\n", "図[ref-number fig-a]を見る。"], 0),
    ("ifnextchar", "\\makeatletter\n\\def\\memo{\\@ifnextchar[{\\@memo}{\\@memo[注]}}\n\\def\\@memo[#1]#2{【#1】#2}\n\\makeatother", "前の文。\\memo{確認する。}\\memo[重要]{直す。}後の文。", ["前の文。[unconverted ", "]後の文。"], 3),
    ("delimited arguments", "\\def\\ymd#1/#2/#3;{#1年#2月#3日}", "提出は\\ymd 2027/1/31;です。", ["提出は[unconverted \"\\\\ymd\" "], 2),
    ("a loop", "\\makeatletter\n\\newcommand{\\members}[1]{\\@for\\m:=#1\\do{\\m さん、}}\n\\makeatother", "参加者は\\members{山田,田中,鈴木}以上です。", ["参加者は[unconverted "], 2),
    ("csname", "\\newcommand{\\defterm}[2]{\\expandafter\\def\\csname term@#1\\endcsname{#2}}\n\\newcommand{\\term}[1]{\\csname term@#1\\endcsname}\n\\defterm{ml}{機械学習}", "これは\\term{ml}の論文です。", ["これは[unconverted "], 2),
    ("names of Japanese", "\\newcommand{\\図}[1]{図\\ref{#1}}\n\\def\\研究室#1{\\gdef\\labname{#1}}", "\\研究室{佐藤研究室}\\図{fig:a}を見る。", ["図[ref-number fig-a]を見る。"], 0),
    ("ruby", "\\newcommand{\\ruby}[2]{\\leavevmode\\vbox{\\halign{\\hfil##\\hfil\\cr\\tiny #2\\cr #1\\cr}}}", "これは\\ruby{漢字}{かんじ}です。", ["これは[ruby かんじ: 漢字]です。"], 1),
    ("a box of tcolorbox", "\\usepackage{tcolorbox}\n\\newtcolorbox{point}[1]{colback=white,title=#1}", "\\begin{point}{要点}\n大事なことです。\n\\end{point}", ["大事なことです。"], 2),
    ("a default argument", "\\newcommand{\\unit}[2][kg]{#2(#1)}", "重さは\\unit{10}で、長さは\\unit[m]{3}です。", ["重さは10(kg)で、長さは3(m)です。"], 0),
    ("an environment", "\\newenvironment{condition}{\\begin{quote}\\textbf{条件}\\ }{\\end{quote}}", "\\begin{condition}\n温度は20度です。\n\\end{condition}", ["\\begin{condition}\n温度は20度です。\n\\end{condition}"], 1),
    ("boxes", "\\newcommand{\\kintou}[2]{\\hbox to #1{\\kanjiskip=0pt plus 1fil #2}}", "氏名：\\kintou{5zw}{山田}です。", ["氏名：[unconverted "], 2),
    ("ifx", "\\makeatletter\n\\def\\@subtitle{}\n\\newcommand{\\subtitle}[1]{\\def\\@subtitle{#1}}\n\\newcommand{\\showsubtitle}{\\ifx\\@subtitle\\empty 副題なし\\else 副題：\\@subtitle\\fi}\n\\makeatother", "\\subtitle{実験の報告}\\showsubtitle 。", ["[unconverted \"\\\\showsubtitle\" "], 2)
  ]

latexImportTests :: Fuzzing -> TestTree
latexImportTests fuzzing =
  testGroup
    "import latex"
    [ testCase "root ADR 0835 I1: an empty file is an empty source" $ do
        let r = importText ""
        (liSource r, liWarnings r, liTreatments r) @?= (Just "", [], [[]]),
      testCase "root ADR 0835 I1: a call with and without its optional argument is expanded" $ do
        let define = "\\newcommand{\\unit}[2][kg]{#2(#1)}\n"
        gm (define <> "\\unit{10}と\\unit[m]{3}。\n") @?= "10(kg)と3(m)。\n"
        treatmentOf "\\unit{10}" (define <> "\\unit{10}と\\unit[m]{3}。\n") @?= [Expanded]
        treatmentOf "\\newcommand" (define <> "\\unit{10}\n") @?= [ReadAsDefinition],
      testCase "root ADR 0835 I1: a command with two definitions that differ is a mark" $ do
        let src = "\\newcommand{\\x}{甲}\n\\renewcommand{\\x}{乙}\n\n前\\x 後\n"
        assertBool (T.unpack (gm src)) ("前[unconverted \"\\\\x\" " `T.isInfixOf` gm src)
        assertBool (show (reasons "G10100" (importText src))) (any ("中身の違う定義" `T.isInfixOf`) (reasons "G10100" (importText src)))
        gm "\\newcommand{\\x}{甲}\n\\renewcommand{\\x}{甲}\n前\\x 後\n" @?= "前甲後\n",
      testCase "root ADR 0835 I1: a definition with an internal command is not expanded" $ do
        let src = inDocument "\\makeatletter\\newcommand{\\x}{\\@foo}\\makeatother" "前\\x 後"
        assertBool (T.unpack (gm src)) ("前[unconverted \"\\\\x\" " `T.isInfixOf` gm src)
        assertBool (show (reasons "G10100" (importText src))) (any ("`\\@foo`" `T.isInfixOf`) (reasons "G10100" (importText src)))
        treatmentOf "\\x 後" src @?= [Marked],
      testCase "root ADR 0835 I1: a definition in a group or after a condition is not expanded" $
        forM_ ["{\\newcommand{\\x}{甲}}", "\\ifdraft\\newcommand{\\x}{甲}\\fi", "\\AtBeginDocument{\\newcommand{\\x}{甲}}"] $ \define -> do
          let src = inDocument define "前\\x 後"
          assertBool (T.unpack (gm src)) ("前[unconverted \"\\\\x\" " `T.isInfixOf` gm src)
          assertBool (show (reasons "G10100" (importText src))) (any ("グループか条件分岐の中" `T.isInfixOf`) (reasons "G10100" (importText src))),
      testCase "root ADR 0835 I1: a call whose expansion has a command outside the range is one mark" $ do
        let src = "\\newcommand{\\x}[1]{甲\\foo{#1}}\n前\\x{乙}後\n"
        gm src @?= "前[unconverted \"\\\\x{乙}\" source=\"main.tex:2:2\"]後\n"
        assertBool (show (reasons "G10100" (importText src))) (any ("`\\foo`" `T.isInfixOf`) (reasons "G10100" (importText src))),
      testCase "root ADR 0835 I1: a command that stores a value is not in the text, and the warning has its name and value" $ do
        let src = inDocument "\\makeatletter\\def\\supervisor#1{\\gdef\\@supervisor{#1}}\\def\\pair#1#2{\\gdef\\@a{#1}\\gdef\\@b{#2}}\\makeatother" "\\supervisor{山田}\\pair{甲}{乙}\n本文。"
            r = importText src
        gmOf r @?= "本文。\n"
        forM_ [["`\\supervisor`", "山田"], ["`\\pair`", "甲", "乙"]] $ \parts -> assertBool (show (reasons "G10104" r)) (any (\w -> all (`T.isInfixOf` w) parts) (reasons "G10104" r))
        treatmentOf "\\supervisor{山田}" src @?= [TakenAsValue],
      testCase "root ADR 0835 I1: title, author and date are values" $ do
        let r = importText (inDocument "\\title{題}\n\\author{甲\\\\乙}\n\\date{}" "本文。")
        gmOf r @?= "本文。\n"
        length (reasons "G10104" r) @?= 3,
      testCase "root ADR 0835 I1: the preamble keeps in one mark what is not read, and none without it" $ do
        let r = importText (inDocument "\\usepackage[dvipdfmx]{graphicx}\n\\setlength{\\parindent}{1zw}\n\\newcommand{\\x}{甲}\n\\pagecolor{red}" "\\x。")
        gmOf r @?= "@unconverted source=\"main.tex:3:1\"\n```tex\n\\setlength{\\parindent}{1zw}\n\\pagecolor{red}\n```\n\n甲。\n"
        assertBool (show (reasons "G10105" r)) (any ("`jsreport`" `T.isInfixOf`) (reasons "G10105" r))
        assertBool (show (reasons "G10105" r)) (any (\w -> "`graphicx`" `T.isInfixOf` w && "dvipdfmx" `T.isInfixOf` w) (reasons "G10105" r))
        gm (inDocument "\\usepackage{a,b}\n% 注釈" "甲。") @?= "甲。\n",
      testGroup
        "root ADR 0835 I1: the 19 examples of the research note"
        [ testCase ("root ADR 0835 I1: " <> name) $ do
            let src = inDocument preamble body
                r = importText src
            forM_ parts $ \part -> assertBool (T.unpack (gmOf r)) (part `T.isInfixOf` gmOf r)
            assertEqual (T.unpack (gmOf r)) marks (length [() | w <- liWarnings r, cwCode w `elem` ["G10100", "G10102"]])
            assertBool (show (liTreatments r)) (partitioned (encodeUtf8 src) r)
        | (name, preamble, body, parts, marks) <- examples
        ],
      testCase "root ADR 0835 I2: a definition that calls itself stops at the limit of the depth" $
        stopsAt "深さ" (importText "\\newcommand{\\a}{\\a}\n\\a\n"),
      testCase "root ADR 0835 I2: 100 expansions in one another pass and 101 stop" $ do
        gm (chain 1 100) @?= "字\n"
        stopsAt "深さ" (importText (chain 1 101)),
      testCase "root ADR 0879 I2: 30 definitions that call the next twice stop at the limit of the number" $
        stopsAt "回数" (importText (chain 2 30)),
      testCase "root ADR 0879 I1, I2: 10,000 expansions pass and 10,001 stop at the limit of the number" $ do
        let calls n = importText ("\\newcommand{\\x}{字}\n" <> T.concat [T.replicate (min 100 (n - from)) "\\x" <> "\n" | from <- [0, 100 .. n - 1]])
            r = calls 10000
        codes r @?= []
        T.count "字" (gmOf r) @?= 10000
        stopsAt "展開の回数の上限 10000" (calls 10001),
      testCase "root ADR 0879 I1: the expansions of an import that starts again are counted from 0" $ do
        -- the call whose text is outside the range makes the import start again
        let r = importText ("\\newcommand{\\x}{字}\n\\newcommand{\\bad}{\\foo}\n\\bad\n" <> T.replicate 60 (T.replicate 100 "\\x" <> "\n"))
        T.count "字" (gmOf r) @?= 6000
        case reasons "G10100" r of
          [why] -> assertBool (T.unpack why) ("中身の `\\foo`" `T.isInfixOf` why)
          whys -> assertFailure (show whys),
      testCase "root ADR 0835 I2: a file that reads itself stops at the limit of the files" $
        stopsAt "ファイルの数" (importWith (texFiles [("a.tex", "甲\\input{a}\n")]) "\\input{a}\n"),
      testCase "root ADR 0835 I2: an expansion that grows stops at the limit of the text" $
        stopsAt "合計" (importText ("\\newcommand{\\x}{" <> T.replicate 100000 "字" <> "}\n" <> T.replicate 60 "\\x\n")),
      testCase "root ADR 0835 I2: the text at the beginning and at the end of an environment both count for the limit of the text" $ do
        let long = T.replicate 100000 "字"
            using begin end n = importText ("\\newenvironment{e}{" <> begin <> "}{" <> end <> "}\n" <> T.replicate n "\\begin{e}甲\\end{e}\n")
        -- 300,000 bytes for each text: 60 of them are over 16 MiB, and 30 are not
        stopsAt "合計" (using "" long 60)
        stopsAt "合計" (using long "" 60)
        stopsAt "合計" (using long long 30)
        codes (using "" long 1) @?= [],
      testCase "root ADR 0835 I2: a file over 4 MiB stops" $ do
        stopsAt "大きさ" (importWith (Map.fromList [("a.tex", LatexFileTooLarge)]) "\\input{a}\n")
        stopsAt "大きさ" (importText (T.replicate (4 * 1024 * 1024 + 1) "a")),
      testCase "root ADR 0835 I3: a path out of the folder is not opened, and is a mark" $
        forM_ ["../x", "/etc/passwd", "a/../../x", "~/x", "C:/x"] $ \path -> do
          let r = importText ("前\\input{" <> path <> "}後\n")
          gmOf r @?= "前[unconverted \"\\\\input{" <> path <> "}\" source=\"main.tex:1:2\"]後\n"
          assertBool (show (reasons "G10100" r)) (any ("フォルダの外" `T.isInfixOf`) (reasons "G10100" r)),
      testCase "root ADR 0835 I3: a file the reader finds outside is a mark" $
        gmOf (importWith (Map.fromList [("x.tex", LatexFileOutside)]) "\\input{x}\n") @?= "@unconverted source=\"main.tex:1:1\"\n```tex\n\\input{x}\n```\n",
      testCase "root ADR 0835: input reads the file in its place, and the places have its name" $ do
        let files = texFiles [("ch/one.tex", "\\section{甲}\n乙\\foo{丙}\n"), ("two.tex", "丁\n")]
            r = importWith files (encodeUtf8 "\\input{ch/one}\n\\include{two}\n戊\n")
        gmOf r @?= "# 甲\n\n乙[unconverted \"\\\\foo{丙}\" source=\"ch/one.tex:2:2\"] 丁 戊\n"
        map fst (liFiles r) @?= ["main.tex", "ch/one.tex", "two.tex"]
        [cwFile w | w <- liWarnings r, cwCode w == "G10100"] @?= [1],
      testCase "root ADR 0835: an environment that does not end in the file of an input leaves the input a mark" $
        gmOf (importWith (texFiles [("a.tex", "\\begin{lemma}甲\n")]) (encodeUtf8 "前\n\n\\input{a}\n\n後\n")) @?= "前\n\n@unconverted source=\"main.tex:3:1\"\n```tex\n\\input{a}\n```\n\n後\n",
      testCase "root ADR 0835: the definitions of a class and a package beside the input are read" $ do
        let files = texFiles [("lab.cls", "\\LoadClass{jsreport}\n\\RequirePackage{lab}\n\\def\\supervisor#1{\\gdef\\@supervisor{#1}}\n\\hoge{\\@foo}\n"), ("lab.sty", "\\newcommand{\\reffig}[1]{図\\ref{#1}}\n")]
            r = importWith files (encodeUtf8 (T.replace "jsreport" "lab" (inDocument "\\supervisor{山田}" "\\reffig{fig:a}")))
        gmOf r @?= "図[ref-number fig-a]\n"
        assertBool (show (reasons "G10104" r)) (any ("山田" `T.isInfixOf`) (reasons "G10104" r))
        assertBool (show (reasons "G10105" r)) (any ("`\\hoge`" `T.isInfixOf`) (reasons "G10105" r))
        assertBool (show (reasons "G10105" r)) (any ("`jsreport`" `T.isInfixOf`) (reasons "G10105" r)),
      testCase "root ADR 0835: a package after an end of a document that did not begin is in a warning" $
        forM_ [("the input", importText "\\end{document}\n\\usepackage{lab}\n"), ("an input of it", importWith (texFiles [("a.tex", "\\end{document}\n\\usepackage{lab}\n")]) "\\input{a}\n")] $ \(name, r) ->
          assertBool (name <> show (reasons "G10105" r)) (any ("`lab`" `T.isInfixOf`) (reasons "G10105" r)),
      testCase "root ADR 0835 I1: a command that loads a package, in what is not read for the definitions, is in the mark" $ do
        let files = texFiles [("lab.sty", "\\newcommand{\\y}{乙}\n")]
        gmOf (importWith files (encodeUtf8 "前\\input{\\usepackage{lab}}後\n")) @?= "前[unconverted \"\\\\input{\\\\usepackage{lab}}\" source=\"main.tex:1:2\"]後\n"
        gmOf (importWith files (encodeUtf8 "\\newcommand{\\x}{甲\\usepackage{lab}}\n前\\x 後\\y\n")) @?= "前[unconverted \"\\\\x\" source=\"main.tex:2:2\"] 後[unconverted \"\\\\y\" source=\"main.tex:2:6\"]\n",
      testCase "root ADR 0835: a comment in the parameters of a definition is none of them" $ do
        gm "\\def\\x%{乙}\n  {甲}\\x、丙\n" @?= "甲、丙\n"
        gm "\\def\\x#1% \n{甲#1}\\x{乙}\n" @?= "甲乙\n"
        gmOf (importWith (texFiles [("a.tex", "\\def\\x%\\end{document}")]) "\\input{a} QQ\n") @?= "[unconverted \"\\\\def\" source=\"a.tex:1:1\"][unconverted \"\\\\x\" source=\"a.tex:1:5\"] QQ\n",
      testCase "root ADR 0835: an input file that is not UTF-8 is G10001 in that file" $ do
        let r = importWith (Map.fromList [("a.tex", LatexFile (BS.pack [0x61, 0xff]))]) "\\input{a}\n"
        (liSource r, codes r) @?= (Nothing, ["G10001"])
        map fst (liFiles r) @?= ["main.tex", "a.tex"],
      testCase "root ADR 0835: a command of the table is written by the table when a file defines it too" $ do
        let r = importText (inDocument "\\renewcommand{\\section}[1]{甲#1}" "\\section{乙}")
        gmOf r @?= "# 乙\n"
        assertBool (show (reasons "G10105" r)) (any (\w -> "`\\section`" `T.isInfixOf` w && "定義し直" `T.isInfixOf` w) (reasons "G10105" r)),
      testCase "root ADR 0835: headings, with chapters and without" $ do
        gm "\\section{甲}\n\\subsection{乙}\n" @?= "# 甲\n\n## 乙\n"
        gm "\\chapter{甲}\n\\section{乙}\n\\subsection{丙}\n\\subsubsection{丁}\n" @?= "# 甲\n\n## 乙\n\n### 丙\n\n#### 丁\n"
        gm "\\section*{謝辞}\n甲\n" @?= "@nonumber\n@notoc\n# 謝辞\n\n甲\n"
        gm "\\section{甲}\n\\label{sec:a}\n乙\\ref{sec:a}\n" @?= "@label sec-a\n# 甲\n\n乙[ref-number sec-a]\n"
        gm "\\section{甲\\label{a}}\n" @?= "@label a\n# 甲\n",
      testCase "root ADR 0835: figures and tables" $ do
        gm "\\begin{figure}[tb]\n\\centering\n\\includegraphics[width=.8\\linewidth]{a.pdf}\n\\caption{図の\\emph{題}}\n\\label{fig:a}\n\\end{figure}\n" @?= "@label fig-a\n@figure a.pdf alt=\"\"\n  図の[italic: 題]\n"
        reasons "G10103" (importText "\\begin{figure}[tb]\\centering\\includegraphics[width=.8\\linewidth]{a.pdf}\\end{figure}\n") @?= ["`figure` の置き場所 `[tb]` を落としました", "`\\centering` を落としました", "`\\includegraphics` の指定 `width=.8\\linewidth` を落としました"]
        gm "\\begin{table}\n\\caption{表}\\label{tbl:a}\n\\begin{tabular}{lr}\\hline 甲 & 1\\\\ 乙 & 2\\\\\\hline\\end{tabular}\n\\end{table}\n" @?= "@label tbl-a\n@caption 表\n| 甲 | 1 |\n|:---|---:|\n| 乙 | 2 |\n"
        reasons "G10103" (importText "\\begin{tabular}{l}\\hline 甲\\\\\\hline\\end{tabular}\n") @?= ["`tabular` の横罫 `\\hline` を落としました"]
        -- a short caption has nothing to be written as, and the figure stays
        gm "\\begin{figure}\\includegraphics{a.pdf}\\caption[短]{長}\\end{figure}\n" @?= "@figure a.pdf alt=\"\"\n  [unconverted \"\\\\caption[短\\]{長}\" source=\"main.tex:1:38\"]\n"
        length (reasons "G10100" (importText "\\begin{figure}\\includegraphics{a.pdf}\\includegraphics{b.pdf}\\end{figure}\n")) @?= 1,
      testCase "root ADR 0835: characters that are no column are in the warning as they are written" $ do
        let r = importText "\\begin{tabular}{甲乙l@{丙}r}\n1 & 2\n\\end{tabular}\n"
        assertBool (show (reasons "G10103" r)) (any ("`甲乙`、`@{丙}`" `T.isInfixOf`) (reasons "G10103" r)),
      testCase "root ADR 0835: citations and the bibliography" $ do
        gm "甲\\cite{knuth84, lamport:94}。\n\n\\bibliographystyle{junsrt}\n\\bibliography{refs}\n" @?= "甲[cite knuth84 \"lamport:94\"]。\n\n@bibliography\n"
        gm "甲\\cite[p.~5]{a}乙\n" @?= "甲[unconverted \"\\\\cite[p.~5\\]{a}\" source=\"main.tex:1:2\"]乙\n",
      testCase "root ADR 0835: characters" $ do
        gm "\\verb|a]b|と\\LaTeX{}と\\LaTeX です。\n" @?= "[code: a\\]b]とLaTeXとLaTeXです。\n"
        gm "甲\\\\乙\\\\\n\n丙\n" @?= "甲\\\n乙\n\n丙\n"
        gm "\\ruby{漢字}{かんじ}\n" @?= "[ruby かんじ: 漢字]\n",
      testCase "root ADR 0835: percent signs that a dropped command stands between are no comment of Golem" $ do
        let signs = "\\%\\noindent \\%"
        gm ("\\chapter{" <> signs <> "}\n\\LaTeX{} 甲乙。\n") @?= "# \\%%\n\nLaTeX 甲乙。\n"
        gm ("甲" <> signs <> "乙\n") @?= "甲\\%%乙\n"
        gm ("\\begin{tabular}{l}" <> signs <> "\\end{tabular}\n") @?= "| \\%% |\n|:---|\n"
        gm ("\\emph{" <> signs <> "}と\\textbf{" <> signs <> "}\n") @?= "[italic: \\%%]と[strong: \\%%]\n"
        gm ("甲\\footnote{" <> signs <> "}\n") @?= "甲[note fn-1]\n\n@note fn-1\n  \\%%\n"
        gm ("\\%" <> signs <> "\\noindent \\%\n") @?= "\\%\\%\\%%\n"
        -- one sign alone, and those of a formula and of code, stay
        gm "100\\%\\noindent 、$\\%$\\%、\\verb|%%|\n" @?= "100%、[math: \\%]%、[code: \\%%]\n",
      testCase "root ADR 0835: the contents, the page breaks and the commands that are left out" $ do
        gm "\\tableofcontents\n\\clearpage\n\\newpage\n\\thispagestyle{empty}\n\\noindent 甲\n" @?= "@toc\n\n@page-break\n\n甲\n"
        length (reasons "G10103" (importText "\\pagestyle{plain}\\thispagestyle{empty}\\pagenumbering{roman}\\noindent\\centering 甲\n")) @?= 5,
      testCase "root ADR 0835: center and flushright" $ do
        gm "\\begin{center}\n甲\n\\end{center}\n" @?= "@style body align=\"center\"\n  甲\n"
        gm "\\begin{flushright}甲\\\\乙\\end{flushright}\n" @?= "@style body align=\"right\"\n  甲\\\n  乙\n",
      testCase "root ADR 0835: an equation with a label" $
        gm "\\begin{equation}\\label{eq:a}\nx=1\n\\end{equation}\n式\\ref{eq:a}\n" @?= "@label eq-a\n@math\n```tex\nx=1\n```\n\n式[ref-number eq-a]\n",
      testCase "root ADR 0835 A1: a formula of more than one line keeps its environment" $ do
        gm "\\begin{align}\n  a + b &= c \\\\\n  x + y &= z\n\\end{align}\n" @?= "@math\n```tex\n\\begin{align}\n  a + b &= c \\\\\n  x + y &= z\n\\end{align}\n```\n"
        forM_ ["align*", "gather", "gather*", "multline*"] $ \name ->
          gm ("\\begin{" <> name <> "}\na\\\\b\n\\end{" <> name <> "}\n") @?= "@math\n```tex\n\\begin{" <> name <> "}\na\\\\b\n\\end{" <> name <> "}\n```\n",
      testCase "root ADR 0835 I2: definitions in a formula that would grow without a limit are not expanded" $ do
        let bomb = T.concat ["{\\newcommand{\\a" <> T.replicate k "a" <> "}{" <> T.replicate 2 ("\\a" <> T.replicate (k + 1) "a") <> "}}" | k <- [0 .. 50]]
        forM_ ["align", "multline", "equation"] $ \name -> do
          done <- timeout 10000000 (evaluate (force (reasons "G10100" (importText ("\\begin{" <> name <> "}" <> bomb <> "\\a\\label{l}\\end{" <> name <> "}\n")))))
          assertBool (show done) (maybe False (any ("定義" `T.isInfixOf`)) done),
      testCase "root ADR 0835 A1: a formula that Golem cannot read is a mark with why" $ do
        forM_ [("\\[ a & b \\]", "列区切り"), ("\\begin{equation}a \\\\ b\\end{equation}", "行区切り"), ("\\[ a \\\\ b \\]", "行区切り"), ("\\begin{gather}\\qty{1}{m}\\\\b\\end{gather}", "\\qty"), ("$$\\newcommand{\\a}[x]{y}\\a$$", "定義"), ("\\[\n```\n\\]", "```")] $ \(source, why) -> do
          let r = importText (source <> "\n")
          gmOf r @?= "@unconverted source=\"main.tex:1:1\"\n```tex\n" <> T.replace "\n```" "\n ```" source <> "\n```\n"
          assertBool (show (reasons "G10100" r)) (any (why `T.isInfixOf`) (reasons "G10100" r))
        gm "長さ$\\SI{1}{m}$です。\n" @?= "長さ[unconverted \"$\\\\SI{1}{m}$\" source=\"main.tex:1:3\"]です。\n",
      testCase "root ADR 0835 A1: a label of a formula goes before it where the formula has one number" $ do
        gm "\\[ x \\tag{A}\\label{a} \\]\n\\ref{a}\n" @?= "@label a\n@math\n```tex\n\\begin{equation*} x \\tag{A} \\end{equation*}\n```\n\n[ref-number a]\n"
        gm "\\begin{equation}\n\\begin{cases}1 & 2\\\\3 & 4\\end{cases}\n\\label{a}\n\\end{equation}\n" @?= "@label a\n@math\n```tex\n\\begin{cases}1 & 2\\\\3 & 4\\end{cases}\n```\n"
        -- a label in a comment is no label
        gm "\\begin{equation}\nx % \\label{b}\n\\label{a}\n\\end{equation}\n" @?= "@label a\n@math\n```tex\nx % \\label{b}\n```\n",
      testCase "root ADR 0835 A1: a label of a row with a number stays in the row with its name" $ do
        let r = importText "\\begin{align}\na &= b \\label{eq:A} \\\\\nc &= d \\notag \\\\\ne &= f \\label{eq_b}\n\\end{align}\n式\\ref{eq:A}、\\ref{eq_b}\n"
        gmOf r @?= "@math\n```tex\n\\begin{align}\na &= b \\label{eq-a} \\\\\nc &= d \\notag \\\\\ne &= f \\label{eq_b}\n\\end{align}\n```\n\n式[ref-number eq-a]、[ref-number eq_b]\n"
        reasons "G10106" r @?= ["ラベル `eq:A` の名前を `eq-a` に変えました"]
        gm "\\begin{align*}\na \\tag{A}\\label{a}\n\\end{align*}\n\\ref{a}\n" @?= "@math\n```tex\n\\begin{align*}\na \\tag{A}\\label{a}\n\\end{align*}\n```\n\n[ref-number a]\n"
        -- its name is one of all the labels
        gm "\\section{甲}\\label{a:b}\n\\begin{gather}x\\label{a-b}\\end{gather}\n\\ref{a-b}\n" @?= "@label a-b\n# 甲\n\n@math\n```tex\n\\begin{gather}x\\label{a-b-2}\\end{gather}\n```\n\n[ref-number a-b-2]\n",
      testCase "root ADR 0835 A1: a formula has a number where TeX gives it one" $ do
        forM_ ["\\[x\\]", "$$x$$", "\\begin{equation*}x\\end{equation*}"] $ \source ->
          gm (source <> "\n") @?= "@math\n```tex\n\\begin{equation*}x\\end{equation*}\n```\n"
        -- the lines of multline have one number, at the last
        gm "\\begin{multline}\na \\label{l}\\\\[2pt]\nb\\\\\nc\n\\end{multline}\n\\ref{l}\n" @?= "@math\n```tex\n\\begin{multline}\n\\notag a \\\\[2pt]\n\\notag b\\\\\n\\label{l}c\n\\end{multline}\n```\n\n[ref-number l]\n"
        gm "\\begin{multline}a\\notag\\\\b\\end{multline}\n" @?= "@math\n```tex\n\\begin{multline*}a\\notag\\\\b\\end{multline*}\n```\n"
        gm "\\begin{multline}a\\tag{A}\\\\b\\end{multline}\n" @?= "@math\n```tex\n\\begin{multline}a\\tag{A}\\\\\\notag b\\end{multline}\n```\n",
      testCase "root ADR 0835 A1: a label that a formula cannot have is in a warning, and its reference is a mark"
        $ forM_
          [ ("\\begin{align}\na \\notag\\label{l:a}\\\\\nb \\nonumber\\label{l:b}\n\\end{align}", ["l:a", "l:b"]),
            ("\\begin{multline*}\na \\label{l:a}\\\\\nb\n\\end{multline*}", ["l:a"]),
            ("\\begin{equation}a\\tag*{A}\\label{l:a}\\end{equation}", ["l:a"]),
            ("\\begin{align*}\na \\label{l:a}\n\\end{align*}", ["l:a"]),
            ("\\begin{equation}a\\notag\\label{l:a}\\end{equation}", ["l:a"]),
            ("\\[ a \\label{l:a} \\]", ["l:a"]),
            ("$$ a \\label{l:a} $$", ["l:a"])
          ]
        $ \(source, labels) -> do
          let r = importText (source <> "\n\n" <> T.concat ["\\ref{" <> l <> "}" | l <- labels] <> "甲\n")
          assertBool (T.unpack (gmOf r)) ("@math\n" `T.isPrefixOf` gmOf r)
          assertBool (T.unpack (gmOf r)) (not (any (`T.isInfixOf` gmOf r) ["\\label", "@label", "[ref-number"]))
          length (reasons "G10100" r) @?= length labels
          length (reasons "G10106" r) @?= length labels
          forM_ labels $ \l -> assertBool (show (reasons "G10106" r)) (any (\w -> ("`" <> l <> "`") `T.isInfixOf` w && "落としました" `T.isInfixOf` w) (reasons "G10106" r)),
      testCase "root ADR 0835 A1: a formula in a line with a label is a mark, and so is its reference" $
        gm "甲$x\\label{a}$乙\\ref{a}\n" @?= "甲[unconverted \"$x\\\\label{a}$\" source=\"main.tex:1:2\"]乙[unconverted \"\\\\ref{a}\" source=\"main.tex:1:15\"]\n",
      testCase "root ADR 0835 A1: a figure and a table in center are as with centering" $ do
        let table = "\\begin{table}[htb]\n  \\begin{center}\n    \\caption{表}\n    \\label{tbl:a}\n    \\begin{tabular}{l}甲\\end{tabular}\n  \\end{center}\n\\end{table}\n"
        gm table @?= "@label tbl-a\n@caption 表\n| 甲 |\n|:---|\n"
        reasons "G10103" (importText table) @?= ["`table` の置き場所 `[htb]` を落としました", "`\\begin{center}` を落としました"]
        gm "\\begin{figure}\\begin{center}\\includegraphics{a.pdf}\\end{center}\\caption{図}\\label{a}\\end{figure}\n" @?= "@label a\n@figure a.pdf alt=\"\"\n  図\n"
        length (reasons "G10100" (importText "\\begin{figure}\\begin{center}\\includegraphics{a.pdf}\\includegraphics{b.pdf}\\end{center}\\end{figure}\n")) @?= 1,
      testCase "root ADR 0835 A1: a command before the first item is a mark before the list" $ do
        let list name marker = do
              let src = "\\begin{" <> name <> "}\n  \\setcounter{enumi}{3} % 注釈\n  \\centering\n  \\item 甲\n  \\item 乙\n\\end{" <> name <> "}\n"
              gm src @?= "@unconverted source=\"main.tex:2:3\"\n```tex\n\\setcounter{enumi}{3}\n```\n\n" <> marker <> " 甲\n" <> marker <> " 乙\n"
              reasons "G10103" (importText src) @?= ["`\\centering` を落としました"]
              assertBool "" (partitioned (encodeUtf8 src) (importText src))
              treatmentOf "\\setcounter" src @?= [Marked]
        list "enumerate" "+"
        list "itemize" "-"
        gm "前\n\\begin{enumerate}\\foo\\item 甲\\end{enumerate}\n" @?= "前\n\n@unconverted source=\"main.tex:2:18\"\n```tex\n\\foo\n```\n\n+ 甲\n"
        -- other text there, and a list without an item, are no list
        forM_ ["\\begin{itemize}\\itemsep0pt\\item 甲\\end{itemize}", "\\begin{itemize}\\foo\\end{itemize}"] $ \src ->
          gm (src <> "\n") @?= "@unconverted source=\"main.tex:1:1\"\n```tex\n" <> src <> "\n```\n",
      testCase "root ADR 0835 A2: the warning of a mark names the macros in it, and why they are not expanded" $ do
        let whys preamble body = reasons "G10100" (importText (preamble <> "\n" <> body <> "\n"))
            says parts ws = assertBool (show ws) (any (\w -> all (`T.isInfixOf` w) parts) ws)
        says ["`\\begin{quote}`", "`\\red`、`\\begin{z}`", "外側ごと印にした"] (whys "\\newcommand{\\red}[1]{\\emph{#1}}\\newenvironment{z}{甲}{乙}" "\\begin{quote}\\red{甲}\\begin{z}\\end{z}\\red{乙}\\end{quote}")
        says ["`\\foo`", "`\\x`", "中身の違う定義"] (whys "\\newcommand{\\x}{甲}\n\\renewcommand{\\x}{乙}" "前\\foo{\\x}後")
        -- the argument of a macro is in the source too
        says ["`\\begin{quote}`", "`\\red`、`\\bs`"] (whys "\\newcommand{\\red}[1]{\\emph{#1}}\\newcommand{\\bs}{甲}" "\\begin{quote}\\red{\\bs}\\end{quote}")
        -- what is no call, and the macro that is the mark, are not named
        assertBool "" (not (any ("中のマクロ" `T.isInfixOf`) (whys "\\newcommand{\\x}{甲}\n\\newcommand{\\y}{\\foo}" "\\y \\begin{quote}\\verb|\\x|% \\x\n\\end{quote}"))),
      testCase "root ADR 0835 A2: a command with no definition may have one in a file that could not be read" $ do
        let whys files source = reasons "G10100" (importWith (texFiles files) (encodeUtf8 source))
            document = "\\documentclass{/work/thesis}\n\\usepackage{graphicx,lab}\n\\begin{document}\n甲\\reffig{a}、\\vspace{1cm}、\\x{b}\n\\end{document}\n"
        whys [("lab.sty", "\\newcommand{\\x}[1]{\\hbox{#1}}\n")] document
          @?= [ "`\\reffig` を変換できなかったので、未変換の印にしました（対応していません。読めなかったファイルに定義があるかもしれません（`/work/thesis.cls`））",
                "`\\vspace` を変換できなかったので、未変換の印にしました（対応していません）",
                "`\\x` を変換できなかったので、未変換の印にしました（箱の命令 `\\hbox` を使います）"
              ]
        whys [] "\\usepackage{a,b}\n\\documentclass{../c}\n\\begin{document}\n\\begin{foo}\\end{foo}\n\\end{document}\n" @?= ["`\\begin{foo}` を変換できなかったので、未変換の印にしました（対応していません。読めなかったファイルに定義があるかもしれません（`../c.cls`））"]
        whys [] "\\usepackage{../a,../b,../c}\n\\documentclass{../d}\n\\begin{document}\n\\foo\n\\end{document}\n" @?= ["`\\foo` を変換できなかったので、未変換の印にしました（対応していません。読めなかったファイルに定義があるかもしれません（`../a.sty`、`../b.sty`、`../c.sty`、ほか 1 個））"]
        -- a package that is not in the folder is one of TeX
        whys [] "\\documentclass{jsreport}\n\\usepackage{graphicx}\n\\begin{document}\n\\texttt{a}\n\\end{document}\n" @?= ["`\\texttt` を変換できなかったので、未変換の印にしました（対応していません。読んだファイルに定義がありません）"]
        [w | w <- reasons "G10100" (importWith (Map.fromList [("a.sty", LatexFile (BS.pack [0xff]))]) "\\usepackage{a}\n\\begin{document}\n\\foo\n\\end{document}\n"), "`a.sty`" `T.isInfixOf` w] /= [] @?= True
        whys [] "甲\\reffig{a}\n" @?= ["`\\reffig` を変換できなかったので、未変換の印にしました（対応していません。読んだファイルに定義がありません）"],
      testCase "root ADR 0835: the commands that have nothing to be written as are marks" $
        forM_ ["\\maketitle", "\\listoffigures", "\\listoftables", "\\setcounter{page}{1}", "\\vspace{1cm}", "\\addcontentsline{toc}{chapter}{甲}", "\\appendix", "\\frontmatter", "\\mainmatter"] $ \command -> do
          gm (command <> "\n") @?= "@unconverted source=\"main.tex:1:1\"\n```tex\n" <> command <> "\n```\n"
          treatmentOf command command @?= [Marked],
      testCase "root ADR 0835: an environment of newtheorem is a paragraph of its style" $ do
        let src = "\\newtheorem{lemma}{補題}\n\n\\begin{lemma}\\label{lem:a}\n甲。\n\n乙。\n\\end{lemma}\n補題\\ref{lem:a}。\n"
        gm src @?= "@label lem-a\n@style lemma\n  甲。\n\n乙。\n\n補題[ref-number lem-a]。\n"
        [(ltEnvironment t, ltStyle t, ltName t, ltUsed t) | t <- liTheorems (importText src)] @?= [("lemma", "lemma", "補題", True)],
      testCase "root ADR 0855 I9: the style of a theorem is on its first paragraph or formula alone" $ do
        let theorem inner = gm ("\\newtheorem{thm}{定理}\n\\begin{thm}" <> inner <> "\\end{thm}\n")
        theorem "甲。\n\n乙。\n\\begin{itemize}\\item 丙\\end{itemize}\n丁" @?= "@style thm\n  甲。\n\n乙。\n\n- 丙\n\n丁\n"
        -- a formula takes no paragraph style by itself
        theorem "\\[x\\]である。" @?= "@style thm\n  \\ \n  @math\n  ```tex\n  \\begin{equation*}x\\end{equation*}\n  ```\n\nである。\n"
        theorem "\\label{t}\\begin{equation}\\label{e}x\\end{equation}" @?= "@label t\n@style thm\n  \\ \n  @label e\n  @math\n  ```tex\n  x\n  ```\n"
        gm "\\newtheorem{thm}{定理}\n\\begin{center}\\begin{thm}甲\\end{thm}\\end{center}\n" @?= "@style thm\n  甲\n",
      testCase "root ADR 0855 I9, root ADR 0835 A1: the formula that a theorem starts with has the labels of its rows, and the theorem its own" $ do
        let theorem inner = importText ("\\newtheorem{thm}{定理}[section]\n\\begin{thm}" <> inner <> "\\end{thm}\\ref{t}\\ref{x:1}\\ref{x_2}\n")
            rows = "\\begin{align}a \\label{x:1}\\\\ b \\label{x_2}\\end{align}"
            written = "@label t\n@style thm\n  \\ \n  @math\n  ```tex\n  \\begin{align}a \\label{x-1}\\\\ b \\label{x_2}\\end{align}\n  ```\n\n乙\n\n[ref-number t][ref-number x-1][ref-number x_2]\n"
        gmOf (theorem ("\\label{t}" <> rows <> "乙")) @?= written
        gmOf (theorem (rows <> "\\label{t}乙")) @?= written
        -- a label of a row is not that of the theorem
        gmOf (theorem (rows <> "乙")) @?= T.replace "@label t\n" "" written
        -- a row without a number loses its label there too
        let r = theorem "\\label{t}\\begin{align}a \\label{x:1}\\\\ b \\label{x_2}\\notag\\end{align}乙"
        assertBool (T.unpack (gmOf r)) ("  \\begin{align}a \\label{x-1}\\\\ b \\notag\\end{align}\n" `T.isInfixOf` gmOf r)
        length (filter ("`x_2` を落としました" `T.isInfixOf`) (reasons "G10106" r)) @?= 1
        length (reasons "G10100" r) @?= 1,
      testCase "root ADR 0855 I9, root ADR 0835 A1: a theorem that starts with a formula that Golem cannot read is a mark that says so" $ do
        let theorem inner = importText ("\\newtheorem{thm}{定理}[section]\n\\begin{thm}" <> inner <> "\\end{thm}\n")
        forM_ ["\\[\\qty{1}\\]乙", "\\label{t}\\noindent\\begin{align}\\qty{1}\\label{e}\\end{align}"] $ \inner ->
          reasons "G10100" (theorem inner) @?= ["`\\begin{thm}` を変換できなかったので、未変換の印にしました（定理の先頭の数式を写せません。Golem の数式では組めません: 未知の数式命令です: \\qty）"]
        -- in a line, and after the first paragraph, the formula alone is the mark
        gmOf (theorem "$\\qty{1}$である。\\[\\qty{2}\\]") @?= "@style thm\n  [unconverted \"$\\\\qty{1}$\" source=\"main.tex:2:12\"]である。\n\n@unconverted source=\"main.tex:2:25\"\n```tex\n\\[\\qty{2}\\]\n```\n",
      testCase "root ADR 0855 I9, root ADR 0835 A1: a list in a theorem has what stands before its items before it" $
        gm "\\newtheorem{thm}{定理}[section]\n\\begin{thm}甲\\begin{itemize}\\foo\\item 乙\\end{itemize}丙\\end{thm}\n"
          @?= "@style thm\n  甲\n\n[unconverted \"\\\\foo\" source=\"main.tex:2:28\"]\n\n- 乙\n\n丙\n",
      testCase "root ADR 0855, root ADR 0835 A2: no mark says that nothing defines a declared environment" $ do
        let whys source = reasons "G10100" (importText ("\\newtheorem{thm}{定理}[section]\n\\newtheorem*{rem*}{注}\n" <> source <> "\n"))
        forM_ ["thm", "rem*"] $ \name ->
          whys ("\\emph{\\begin{" <> name <> "}乙\\end{" <> name <> "}}") @?= ["`\\begin{" <> name <> "}` を変換できなかったので、未変換の印にしました（対応していません）"]
        whys "\\begin{other}乙\\end{other}" @?= ["`\\begin{other}` を変換できなかったので、未変換の印にしました（対応していません。読んだファイルに定義がありません）"],
      testCase "root ADR 0855 I9: a theorem in a list or a note, where Golem writes no head, is a mark" $
        forM_ ["\\begin{itemize}\\item 甲\\begin{thm}乙\\end{thm}\\end{itemize}", "甲\\footnote{\\begin{thm}乙\\end{thm}}"] $ \src -> do
          let r = importText ("\\newtheorem{thm}{定理}\n" <> src <> "\n")
          assertBool (T.unpack (gmOf r)) (not ("@style" `T.isInfixOf` gmOf r))
          length (reasons "G10100" r) @?= 1
          map ltUsed (liTheorems r) @?= [True],
      testCase "root ADR 0855 I9: a theorem that starts with another block, or is empty, is a mark, and its label is lost" $
        forM_ ["", "\\noindent", "\\begin{itemize}\\item 甲\\end{itemize}乙", "\\begin{tabular}{l}甲\\end{tabular}", "\\begin{thm}甲\\end{thm}", "\\begin{foo}甲\\end{foo}", "\\begin{center}甲\\end{center}", "\\section{甲}"] $ \inner -> do
          let environment = "\\begin{thm}\\label{t}" <> inner <> "\\end{thm}"
              r = importText ("\\newtheorem{thm}{定理}\n" <> environment <> "\n\n\\ref{t}\n")
          gmOf r @?= "@unconverted source=\"main.tex:2:1\"\n```tex\n" <> environment <> "\n```\n\n[unconverted \"\\\\ref{t}\" source=\"main.tex:4:1\"]\n"
          map ltUsed (liTheorems r) @?= [True],
      testCase "root ADR 0855: a theorem with a title is a mark, and is used" $ do
        let r = importText "\\newtheorem{thm}{定理}\n\\begin{thm}[題]甲\\end{thm}\n"
        map ltUsed (liTheorems r) @?= [True]
        length (reasons "G10100" r) @?= 1,
      testCase "root ADR 0855: the numbers and the words of the declarations" $ do
        let of' src = [(ltEnvironment t, ltName t, ltNumbered t, ltGroup t, length (ltRemarks t)) | t <- liTheorems (importText src)]
        of' "\\newtheorem*{rem}{注}\n\\newtheorem{thm}{定理}[section]\n\\newtheorem{lem}[thm]{補題}\n\\newtheorem{cor}[lem]{系}\n" @?= [("rem", "注", False, "rem", 0), ("thm", "定理", True, "thm", 0), ("lem", "補題", True, "thm", 0), ("cor", "系", True, "thm", 0)]
        -- the first level is that of the chapters where there are any
        of' "\\newtheorem{a}{甲}[chapter]\n\\newtheorem{b}{乙}[section]\n\\chapter{章}\n" @?= [("a", "甲", True, "a", 0), ("b", "乙", True, "b", 1)]
        of' "\\newtheorem{a}{甲}[chapter]\n\\section{節}\n" @?= [("a", "甲", True, "a", 1)]
        of' "\\newtheorem{a}{甲}\n\\newtheorem{b}[equation]{乙}\n\\newtheorem{c}[later]{丙}\n\\newtheorem{later}{丁}[section]\n" @?= [("a", "甲", True, "a", 1), ("b", "乙", True, "b", 1), ("c", "丙", True, "c", 1), ("later", "丁", True, "later", 0)]
        -- a word with a command left in it, or none, is the name
        of' "\\newtheorem{a}{\\textbf{甲}}[section]\n\\newtheorem{b}{ }[section]\n\\newtheorem{c}{甲\n\\#乙}[section]\n" @?= [("a", "a", True, "a", 1), ("b", "b", True, "b", 1), ("c", "甲 #乙", True, "c", 0)],
      testCase "root ADR 0855: declarations that nothing comes of are in a warning, and the first of a name is used" $ do
        let r = importText "\\newtheorem{thm}{定理}[section]\n\\newtheorem{thm}{命題}\n\\newtheorem{}{無名}\n\\newtheorem{figure}{図版}\n\\newtheorem{x}{余り}\n\\begin{thm}甲\\end{thm}\n"
        [ltName t | t <- liTheorems r, ltUsed t] @?= ["定理"]
        forM_ ["命題", "無名", "図版", "余り"] $ \shown -> length (filter (shown `T.isInfixOf`) (reasons "G10107" r)) @?= 1
        length (reasons "G10107" r) @?= 4,
      testCase "root ADR 0855: a declaration of a file that the text and a class read is in a warning when nothing uses it" $ do
        let files = texFiles [("lab.cls", "\\input{a}\n"), ("a.tex", "\\newtheorem{lemma}{補題}\n")]
            unused source = length (filter ("使っていません（宣言: \\newtheorem{lemma}{補題}）" `T.isInfixOf`) (reasons "G10107" (importWith files (encodeUtf8 source))))
        map unused ["\\documentclass{lab}\n\\input{a}\n", "\\input{a}\n\\documentclass{lab}\n", "\\documentclass{lab}\n"] @?= [1, 1, 0],
      testCase "root ADR 0886: a declaration in a closed place of the text is a mark, though a class reads its file too" $ do
        let files = texFiles [("lab.cls", "\\input{a}\n"), ("a.tex", "\\newtheorem{lemma}{補題}\n")]
            out = gmOf (importWith files (encodeUtf8 "\\documentclass{lab}\n\\begin{center}\\input{a}甲\\end{center}\n"))
        assertBool (T.unpack out) ("\\\\newtheorem" `T.isInfixOf` out && "甲" `T.isInfixOf` out),
      testCase "root ADR 0886: an input of a class is not one of the text at the same place of its file" $ do
        let files = texFiles [("lab.cls", "\\input{b}\n"), ("a.tex", "\\newcommand{\\x}{甲}\n"), ("b.tex", "乙\n")]
        gmOf (importWith files (encodeUtf8 "\\input{a}\n\\documentclass{lab}\n\\x\n")) @?= "甲\n",
      testCase "root ADR 0855: a bracket after a declaration that takes none stays in the text" $
        forM_ [("\\newtheorem{a}[b]{甲}[乙]", "乙"), ("\\newtheorem*{a}{甲}[乙]", "乙"), ("\\newtheorem*{a}[乙]{甲}", "newtheorem")] $ \(declared, left) -> do
          let out = gm (declared <> "\n\n\\begin{a}丙\\end{a}\n")
          assertBool (T.unpack out) (left `T.isInfixOf` out),
      testCase "root ADR 0835: a backslash that ends an input and a verb that does, are not of the command after the input" $
        forM_ ["甲\\", "甲\\verb", "甲\\verb*"] $ \content -> do
          let out = gmOf (importWith (texFiles [("a.tex", content)]) "\\input{a}\\emph{b}\\emph{c}\n")
          assertBool (T.unpack out) ("[italic: b][italic: c]" `T.isInfixOf` out),
      testCase "root ADR 0835 I2: a definition in an input that only a class reads for its definitions is in the mark" $ do
        let files = texFiles [("lab.cls", "\\input{a}\n"), ("a.tex", "\\newcommand{\\y}{丙}\n")]
            text = gmOf . importWith files . encodeUtf8 . ("\\documentclass{lab}\n" <>)
        -- an input in the text of a macro, and one in an argument that does not end
        text "\\newcommand{\\x}{\\input{a}乙}\n\\x\n" @?= "[unconverted \"\\\\newcommand{\\\\y}{丙}\" source=\"a.tex:1:1\"] 乙\n"
        let out = text "\\newenvironment{z{\n\\newtheorem{\\input{a}l}{乙}\n\\begin{document}\n丁\n\\end{document}\n"
        assertBool (T.unpack out) ("\\newcommand{\\y}{丙}" `T.isInfixOf` out),
      testCase "root ADR 0835 I2: a default value that the text of its definition has no place for is in a warning" $ do
        let tells source = length (filter ("の既定値 `甲` は使っていません" `T.isInfixOf`) (map cwReason (liWarnings (importText source))))
        map tells ["\\newcommand{\\x}[2][甲]{乙#2}\n\\x{丙}\n", "\\newcommand{\\x}[2][甲]{#1#2}\n\\x{丙}\n", "\\newcommand{\\x}[2][甲]{#1#2}\n\\x[丁]{丙}\n"] @?= [1, 0, 1],
      testCase "root ADR 0834: an end of an environment in a verb or a comment does not end it" $ do
        -- what follows was a comment, from the percent sign of the verb
        let open = "\\begin{z}\\verb|\\end{z}%| 乙\n"
        assertBool (T.unpack (gm open)) ("乙" `T.isInfixOf` gm open)
        gm "\\begin{equation}\nx % \\end{equation}\n+y\n\\end{equation}\n甲\n" @?= "@math\n```tex\nx % \\end{equation}\n+y\n```\n\n甲\n"
        -- a percent sign and a verb are text where the text is as it is written
        forM_ ["\\begin{lstlisting}\nf(\"%d\");\\end{lstlisting}", "\\begin{tabular}{l}\\begin{lstlisting}\n%\\verb|\\end{lstlisting}|\\end{tabular}"] $ \source ->
          let out = gm (source <> " 乙\n") in assertBool (T.unpack out) ("乙\n" `T.isSuffixOf` out),
      testCase "root ADR 0834: a definition whose calls are all in commands that are left out is told of" $ do
        let tells what source = length (filter (what `T.isInfixOf`) (map cwReason (liWarnings (importText source))))
            unused = "の定義を読みましたが、使っていません"
        forM_ ["\\pagestyle{\\y}", "\\emph{乙\\bibliographystyle{\\y}}", "\\begin{figure}\\pagestyle{\\y}\\includegraphics{a.png}\\end{figure}"] $ \dropped -> do
          tells unused ("\\newcommand{\\y}{甲}\n" <> dropped <> "\n") @?= 1
          tells unused ("\\newcommand{\\y}{甲}\n" <> dropped <> "\\y\n") @?= 0
        tells "の既定値 `甲` は使っていません" "\\newcommand{\\y}[1][甲]{#1}\n\\pagestyle{\\y}\\y[乙]\n" @?= 1
        -- a call that begins with such a command and has more is used
        tells unused "\\newcommand{\\y}{\\pagestyle{plain}甲}\n\\y\n" @?= 0
        tells unused "\\newcommand{\\y}{\\pagestyle{plain} \\pagestyle{empty}}\n\\y\n" @?= 1
        tells unused "\\newcommand{\\y}{}\n甲\\y\n" @?= 0,
      testCase "root ADR 0835 I1: the fuzzing knows a plant that ends the verb it is in, and a loss of it" $ do
        let called = [Plants [] [("lab.cls", 0, form)] [(mainFile, 1, 0)] [] [] | form <- [0 .. length probeForms - 1]]
            linked = [Plants [("a.tex", 1)] [] [] [(mainFile, 1, "a.tex", form)] [] | form <- [0 .. 3]]
            tried plants =
              [ (decodeUtf8 (plantedBytes main), out, lost planted out said, lost planted (without out) (map without said))
              | delimiter <- ["}", "{", "\\", "."],
                plant' <- plants,
                let planted = plant plant' (Map.fromList [(mainFile, encodeUtf8 ("甲\\verb" <> delimiter <> "丙")), ("a.tex", encodeUtf8 "丁")])
                    main = planted Map.! mainFile
                    result = importWith (LatexFile . plantedBytes <$> Map.delete mainFile planted) (plantedBytes main)
                    out = gmOf result
                    said = map cwReason (liWarnings result)
              ]
            -- the marker of the call
            without = T.replace "＜２００１＞" ""
        [(source, out, missing) | (source, out, missing, _) <- tried (called <> linked), not (null missing)] @?= []
        [source | (source, _, _, missing) <- tried called, null missing] @?= [],
      testCase "root ADR 0834: a command in the columns of a tabular is told of whole, and its name has no columns" $ do
        let r = importText "\\begin{tabular}{\\pcl{甲}l\\,r}\n甲 & 1\n\\end{tabular}\n"
        fmap decodeUtf8 (liSource r) @?= Just "| 甲 | 1 |\n|:---|---:|\n"
        assertBool (show (liWarnings r)) (any (("列の間の指定 `\\pcl{甲}`、`\\,`" `T.isInfixOf`) . cwReason) (liWarnings r)),
      testCase "root ADR 0855 I6: names in the characters of a style, those that can stay first" $ do
        let styles names = [ltStyle t | t <- liTheorems (importText (T.concat ["\\newtheorem{" <> n <> "}{語}\n" | n <- names]))]
        styles ["Thm", "thm", "定理", "1a", "code", "a \"b'", "thm*", "THM", "a定", "x-定-理", "*"] @?= ["thm-2", "thm", "u5b9a-u7406", "t-1a", "code-2", "a-b-", "thm-", "thm-3", "a-u5b9a", "x-u5b9a-u7406", "t--"]
        reasons "G10107" (importText "\\newtheorem{Thm}{語}\n\\begin{Thm}甲\\end{Thm}\n") @?= ["定理の環境 `Thm` の段落スタイルの名前を `thm` にしました"]
        gm "\\newtheorem{Thm}{語}\n\\begin{Thm}甲\\end{Thm}\n" @?= "@style thm\n  甲\n",
      testProperty "root ADR 0855 I6: made names are styles, each its own, and no style of Golem" . withTests 500 . property $ do
        names <- forAll (Gen.list (Range.linear 1 12) (Gen.choice [Gen.element ["body", "code", "toc-1", "Body", "thm", "thm-2", "Thm", "THM"], T.strip . T.pack <$> Gen.list (Range.linear 1 5) (Gen.choice [Gen.element ("aA1-*. '\"[定理" :: String), Gen.filter (`notElem` ("\\{}%\r\n" :: String)) Gen.unicode])]))
        let theorems = liTheorems (importText (T.concat ["\\newtheorem{" <> n <> "}{語}\n" | n <- names]))
            styles = map ltStyle theorems
        annotateShow styles
        sortOn id (map ltEnvironment theorems) === dedupe (filter (not . T.null) names)
        length (dedupe styles) === length styles
        Hedgehog.assert (all (\s -> isAsciiLower (T.head s) && T.all (\c -> isAsciiLower c || isDigit c || c == '-') s) styles)
        Hedgehog.assert (not (any (`elem` ["body", "verse", "caption", "sidenote", "table", "code", "display-math", "toc-1"]) styles)),
      definitionScopeTests,
      testCase "root ADR 0835 I4: labels that differ have names that differ" $ do
        let src = T.concat ["\\section{甲}\\label{" <> l <> "}\n" | l <- ["fig:a", "fig-a", "Fig:A"]] <> "\\ref{fig:a}、\\ref{fig-a}、\\ref{Fig:A}\n"
        [l | l <- T.lines (gm src), "@label" `T.isPrefixOf` l] @?= ["@label fig-a", "@label fig-a-2", "@label fig-a-3"]
        assertBool (T.unpack (gm src)) ("[ref-number fig-a]、[ref-number fig-a-2]、[ref-number fig-a-3]" `T.isInfixOf` gm src)
        length (reasons "G10106" (importText src)) @?= 3
        gm "\\section{甲}\\label{図}\n" @?= "@label \"-\"\n# 甲\n",
      testProperty "root ADR 0835 I4: made labels have names of the characters of Golem, each its own" . withTests 500 . property $ do
        labels <- forAll (dedupe <$> Gen.list (Range.linear 1 8) (T.pack <$> Gen.list (Range.linear 1 5) (Gen.element ("aA1:-_.2図" :: String))))
        let out = gm (T.concat ["\\section{甲}\\label{" <> l <> "}\n" | l <- labels])
            names = [T.dropAround (== '"') n | l <- T.lines out, Just n <- [T.stripPrefix "@label " l]]
        annotate (T.unpack out)
        length (dedupe names) === length labels
        Hedgehog.assert (all (\n -> not (T.null n) && T.all (\c -> isAsciiLower c || isDigit c || c `elem` ("-_" :: String)) n) names),
      fuzz fuzzing 1 "manuscripts of the range" genManuscripts,
      fuzz fuzzing 2 "broken manuscripts" genBroken,
      fuzz fuzzing 3 "definitions that call themselves and one another" genCalls,
      fuzz fuzzing 4 "bytes" genBytes
    ]

dedupe :: (Ord a) => [a] -> [a]
dedupe = Map.keys . Map.fromList . map (,())

-- ------------------------------------------------------------ the fuzzing

{- | A folder made at random: the input, main.tex, and the files that it may
read, each of which is always there, so that LATEX_FUZZ_INPUT keeps nothing of
the folder before.
-}
type Folder = Map FilePath ByteString

mainFile :: FilePath
mainFile = "main.tex"

-- | The files that go on with the text of the input, and the classes and packages, which have definitions alone.
textFiles, styleFiles :: [FilePath]
textFiles = ["a.tex", "b.tex"]
styleFiles = ["lab.cls", "lab.sty", "sub.sty"]

{- | One property for each kind of folder. The import neither throws nor takes
10 seconds, gives the same twice (I5), reads back without an error of the
syntax, and gives each byte of the text one treatment (I1). The last check
does not ask the import what it did: 'lost' finds in the source and the
warnings alone what the folder had.
-}
fuzz :: Fuzzing -> Word64 -> String -> Gen Folder -> TestTree
fuzz (Fuzzing seed tests folder) kind name gen =
  localOption (HedgehogReplay (Just (SkipNothing, Seed.from (seed `xor` (kind * 0x9E3779B97F4A7C15))))) $
    testProperty ("root ADR 0835 I1, I2, I5: fuzzing, " <> name) . withTests (fromIntegral tests) . property $ do
      drawn <- forAll (light . Map.mapWithKey (\path -> BS.take (if path == mainFile then 11000 else 1300)) <$> gen)
      plants <- forAll genPlants
      let planted = plant plants drawn
          files = fmap plantedBytes planted
          answers = Map.map LatexFile (Map.insert "self.tex" "\\input{self}" (Map.delete mainFile files))
          -- a function, so that a second import is made
          run () = importWith answers (files Map.! mainFile)
          output r = (maybe "" decodeUtf8 (liSource r), map cwReason (liWarnings r) <> concat [ltName t : ltRemarks t | t <- liTheorems r, ltUsed t], everyByte r)
          keep to = evalIO (forM_ folder (\at -> forM_ (Map.toList files) (\(path, bytes) -> BS.writeFile (at <> "/" <> to <> "/" <> path) bytes)))
      forM_ (Map.toList files) $ \(path, bytes) -> annotate (path <> ": " <> show bytes)
      Hedgehog.assert (sum (BS.length <$> files) <= 20000)
      keep "input"
      evalIO (keepInput [(path, content) | (path, LatexFile content) <- Map.toList answers] (files Map.! mainFile))
      result <- evalIO (try (timeout 10000000 (evaluate (let r = run () in force (output r) `seq` r))))
      let problems = case result of
            Left e -> [show (e :: SomeException)]
            Right Nothing -> ["over 10 seconds"]
            Right (Just r) ->
              let (source, said, whole) = output r
                  again = run ()
                  (_, _, ds) = parseAst (FileId 0) source
               in ["another import gives another result" | (liSource r, liDiagnostics r) /= (liSource again, liDiagnostics again)]
                    <> if isJust (liSource r)
                      then ["a byte without one treatment: " <> show (liTreatments r) | not whole] <> map (T.unpack . diagMessage) ds <> [path <> " has lost " <> show trace | (path, trace) <- lost planted source said]
                      else ["stopped with " <> show (codes r) | codes r `notElem` [["G10001"], ["G10108"]]]
      classify "converted" (either (const False) (maybe False (isJust . liSource)) result)
      unless (null problems) $ do
        keep "failed"
        forM_ result . mapM_ $ \r -> let (source, said, _) = output r in annotate (T.unpack (T.unlines (source : said)))
      problems === []

{- | Every byte of the input has one treatment, and every byte of a file has as
many as the text reads the file, which is once for most (root ADR 0835 I1).
-}
everyByte :: LatexImport -> Bool
everyByte r = and (zipWith covered (map snd (liFiles r)) (liTreatments r)) && all ((`partitioned` r) . snd) (take 1 (liFiles r))
  where
    covered bytes spans =
      all (\(ByteSpan s e, _) -> e > s) spans
        && case Map.toList (Map.filter (/= 0) (Map.fromListWith (+) (concat [[(s, 1 :: Int), (e, -1)] | (ByteSpan s e, _) <- spans]))) of
          [] -> True
          [(from, n), (to, m)] -> from == 0 && to == BS.length bytes && n == negate m
          _ -> False

{- | The folder with its largest file cut to half until no definition can write
more than 100,000 bytes: the longest group of the folder, which may be its
text, by the number of the calls of its name.

Root ADR 0879 has measured the shape: a macro of 9 KB of @\\q@ takes 3.57
seconds and 860 MB for 20 calls, and 2,080 MB for 29, far below the limit of
the expansions. That is known and stays, and would be found night after night.
Only that product is bounded: definitions that call one another, a long text
called ten times and a short one called often are still made, and what is
slow or large of them fails.
-}
light :: Folder -> Folder
light files
  | maximum (0 : [longest * calls name | name <- defined]) <= 100000 = files
  | otherwise = light (Map.adjust (\bytes -> BS.take (BS.length bytes `div` 2) bytes) largest files)
  where
    texts = map decodeUtf8Lenient (Map.elems files)
    (largest, _) = maximumBy (comparing (BS.length . snd)) (Map.toList files)
    following needle = concatMap (drop 1 . T.splitOn needle) texts
    defined = dedupe (filter (not . T.null) [T.takeWhile (`notElem` ("\\{}[#% \r\n" :: String)) t | definer <- ["\\newcommand", "\\renewcommand", "\\providecommand", "\\providecommand*", "\\def", "\\newenvironment"], opening <- ["{\\", "\\", "{"], t <- following (definer <> opening)])
    calls name = sum [length (following (opening <> name)) | opening <- ["\\", "\\begin{"]]
    longest = maximum (0 : map group texts)
    -- the bytes of the longest group of a text, one that does not end going on to the end of the text
    group t = go 0 [] (0 :: Int) (BS.unpack (encodeUtf8 t))
    go best starts at = \case
      0x7B : rest -> go best (at : starts) (at + 1) rest
      0x7D : rest | start : outer <- starts -> go (max best (at - start)) outer (at + 1) rest
      _ : rest -> go best starts (at + 1) rest
      [] -> maximum (best : [at - start | start <- starts])

-- | What is put in a made folder, at places from 0 to 1 of its files.
data Plants = Plants
  { plantWords :: ![(FilePath, Double)],
    -- | the definitions of the probes, by their forms
    plantProbes :: ![(FilePath, Double, Int)],
    plantCalls :: ![(FilePath, Double, Int)],
    -- | the commands that read the files: the file they are in, the file they read, and their form
    plantLinks :: ![(FilePath, Double, FilePath, Int)],
    -- | the package that each class and package reads first
    plantStyles :: ![(FilePath, FilePath)]
  }
  deriving stock (Show)

genPlants :: Gen Plants
genPlants = do
  let place = Gen.double (Range.constant 0 1)
      text = Gen.frequency [(3, pure mainFile), (2, Gen.element textFiles)]
  marks <- Gen.list (Range.linear 0 12) ((,) <$> text <*> place)
  probes <- Gen.list (Range.linear 0 6) ((,,) <$> Gen.frequency [(3, Gen.element styleFiles), (1, text)] <*> Gen.choice [pure 0, place] <*> Gen.int (Range.constant 0 (length probeForms - 1)))
  calls <- if null probes then pure [] else Gen.list (Range.linear 0 10) ((,,) <$> text <*> place <*> Gen.int (Range.constant 0 (length probes - 1)))
  let link from to = (from,,to,) <$> Gen.choice [pure 0, place] <*> Gen.int (Range.constant 0 3)
  links <- sequence [link mainFile "a.tex", Gen.element [mainFile, "a.tex"] >>= (`link` "b.tex"), Gen.element (mainFile : textFiles) >>= (`link` "lab.sty"), link mainFile "lab.cls"]
  styles <- Gen.subsequence [("lab.sty", "sub.sty"), ("lab.cls", "lab.sty"), ("sub.sty", "lab.cls")]
  chosen <- Gen.subsequence links
  pure (Plants marks probes calls chosen styles)

{- | A definition with a marker in it that a class, a package or the text has,
and a call of it with a marker of its own. The call is seen in the source or
the warnings as it was written, or by what the definition makes of it: the
markers of both, one after the other. So a call that is gone is found though
what was in it stays, and whatever the import says of itself.
-}
data Probe = Probe {probeDefinition :: Text, probeCall :: Text -> Text, probeResult :: Text -> [[Text]]}

probeForms :: [Text -> Text -> Probe]
probeForms =
  [ \n m -> Probe ("\\newcommand{\\" <> n <> "}[1]{" <> m <> "#1}") (call n) (\c -> [[m <> c]]),
    \n m -> Probe ("\\newcommand{\\" <> n <> "}[1]{\\emph{" <> m <> "#1}乙}") (call n) (\c -> [[m <> c]]),
    \n m -> Probe ("\\renewcommand\\" <> n <> "[2][既定]{" <> m <> "#2}") (call n) (\c -> [[m <> c]]),
    \n m -> Probe ("\\providecommand*{\\" <> n <> "}[1]{" <> m <> "#1}") (call n) (\c -> [[m <> c]]),
    \n m -> Probe ("\\long\\def\\" <> n <> "#1{" <> m <> "#1}") (call n) (\c -> [[m <> c]]),
    \n _ -> Probe ("\\def\\" <> n <> "#1{\\gdef\\" <> n <> "value{#1}}") (call n) (\c -> [["`\\" <> n <> "` の値は 「" <> c <> "」"]]),
    \n m -> Probe ("\\newcommand{\\" <> n <> "}[1]{\\hbox{" <> m <> "#1}}") (call n) (const []),
    \n m -> Probe ("\\def\\" <> n <> "#1{\\ifdraft " <> m <> "\\else #1\\fi}") (call n) (const []),
    \n m -> Probe ("\\newenvironment{" <> n <> "}{" <> m <> "}{" <> m <> "}") (environment n) (\c -> [[m <> c <> m]]),
    \n m -> Probe ("\\newtheorem{" <> n <> "}{" <> m <> "}[section]") (environment n) (const [["@style " <> n <> "\n", m]])
  ]
  where
    call n c = "\\" <> n <> "{" <> c <> "}"
    environment n c = "\\begin{" <> n <> "}" <> c <> "\\end{" <> n <> "}"

{- | What the source or the warnings must have of a file when the file is read:
all the texts of one of the lists.
-}
data Trace
  = Trace ![[Text]]
  | -- | a command that reads a file, what there is of it when it is there as it was written, and the file
    ReadsFile ![[Text]] !FilePath
  deriving stock (Eq, Show)

data Planted = Planted {plantedBytes :: !ByteString, plantedTraces :: ![Trace]}

{- | The folder with its plants, and the traces of those that are not in a
comment of TeX. A file that is not UTF-8 stays as it is. A marker has no
character of the name of a command, and nothing is put where TeX reads the next
character by itself.

Every class and package starts with a command that nothing defines, and with
the package it reads: whatever follows, the import reads both, and names the
command in a warning. It names those that the generators put on lines of their
own too ('unreadCommand').
-}
plant :: Plants -> Folder -> Map FilePath Planted
plant plants = Map.mapWithKey file
  where
    file path bytes
      | T.any (== '\xFFFD') text = Planted bytes [Trace [[quoted, "読みませんでした"]] | isStyle]
      | otherwise = Planted (encodeUtf8 (T.concat (start : inserted text 0 sites))) (startTraces <> [Trace [["`" <> c <> "`"]] | isStyle, c <- T.lines text, unreadCommand c] <> [orCut (lineBefore at i) piece trace | (i, (at, piece, Just trace)) <- zip [0 ..] sites, not (commented (T.takeWhileEnd (`notElem` ("\r\n" :: String)) (T.take at text)))])
      where
        text = decodeUtf8Lenient bytes
        isStyle = path `elem` styleFiles
        quoted = "`" <> T.dropEnd 4 (T.pack path) <> "`"
        first = "\\zq" <> T.filter isAsciiLower (T.pack path)
        nexts = [to | isStyle, (from, to) <- plantStyles plants, from == path]
        start = if isStyle then T.unlines (first : [loader (if ".cls" `T.isSuffixOf` T.pack to then "\\LoadClass" else "\\RequirePackage") to | to <- nexts]) else ""
        startTraces = if isStyle then Trace [["`" <> first <> "`"]] : map (ReadsFile []) nexts else []
        inserted t from = \case
          (at, piece, _) : rest -> T.take (at - from) (T.drop from t) : piece : inserted t at rest
          [] -> [T.drop from t]
        -- the line before a plant, with the plants before it
        lineBefore at i = T.takeWhileEnd (`notElem` ("\r\n" :: String)) (T.concat (inserted (T.take at text) 0 (take i sites)))
        -- what is put in, the marker of each being the number of its own
        sites =
          sortOn (\(at, _, _) -> at) . concat $
            [ [(at, m, Just (Trace [[m]])) | (n, (p, place)) <- zip [1 :: Int ..] (plantWords plants), p == path, let m = marker (1000 + n), at <- free place],
              [(at, probeDefinition (probe k), Nothing) | (k, (p, place, _)) <- zip [0 ..] (plantProbes plants), p == path, at <- whole place],
              [(at, c, Just (Trace ([c] : inColumns c m : probeResult (probe k) m))) | (n, (p, place, k)) <- zip [1 :: Int ..] (plantCalls plants), p == path, let m = marker (2000 + n), let c = probeCall (probe k) m, at <- whole place],
              [(at, l, Just (ReadsFile (asWritten l) to)) | (p, place, to, form) <- plantLinks plants, p == path, let l = link form to, at <- whole place]
            ]
        -- the columns of a tabular are left out with a warning that has each command, group and word by itself
        inColumns c m = let (before, rest) = T.breakOn m c in ["`" <> piece <> "`" | piece <- [before, m, T.drop (T.length m) rest]]
        free place = [at | let at = min (T.length text) (floor (place * fromIntegral (T.length text + 1))), let before = T.take at text, even (T.length (T.takeWhileEnd (== '\\') before)), not (any (`T.isSuffixOf` before) ["\\verb", "\\verb*", "\r"])]
        whole place = [at | at <- free place, let before = T.take at text, not (awaitsName before || "\\z" `T.isPrefixOf` T.takeWhileEnd (/= '\n') before)]

    probe k = let (_, _, form) = plantProbes plants !! k in (probeForms !! form) ("zp" <> T.singleton (toEnum (fromEnum 'a' + k))) (marker (3000 + k))
    marker n = "＜" <> T.map (\d -> toEnum (fromEnum d + 0xFEE0)) (T.pack (show n)) <> "＞"
    loader command to = command <> "{" <> T.dropEnd 4 (T.pack to) <> "}"
    link form to
      | to == "lab.cls" = loader (if even form then "\\documentclass" else "\\LoadClass") to
      | to `elem` styleFiles = loader (if even form then "\\usepackage" else "\\RequirePackage") to
      | otherwise = let name = T.dropEnd 4 (T.pack to) in ["\\input{./" <> name <> "}", "\\include{" <> name <> "}", "\\input{" <> name <> ".tex}", "\\input ./" <> name <> " "] !! form
    -- a name without braces is not in the mark of its command, but after it
    asWritten l = [T.strip l] : [["[unconverted \"\\input\"", T.strip (T.drop 6 l)] | "\\input " `T.isPrefixOf` l]
    commented line = withoutComment line /= line
    -- a plant with the delimiter of the verb it is in ends the verb, and is there in two parts
    orCut before piece = \case
      Trace ways -> Trace (ways <> cut before piece)
      ReadsFile written to -> ReadsFile (written <> cut before piece) to
    cut before piece =
      [ ("[code: " <> content <> inside <> "]") : filter (not . T.null) (T.split (`elem` ("\\{} " :: String)) (T.drop 1 rest))
      | Just (delimiter, content) <- [openVerb before],
        let (inside, rest) = T.break (== delimiter) piece,
        not (T.null rest)
      ]

-- | The delimiter of a verb that is open at the end of a line, and its text up to there.
openVerb :: Text -> Maybe (Char, Text)
openVerb line = case T.uncons (T.dropWhile (`notElem` ("\\%" :: String)) line) of
  Just ('\\', rest)
    | Just verb <- T.stripPrefix "verb" rest,
      Just (delimiter, body) <- T.uncons (fromMaybe verb (T.stripPrefix "*" verb)),
      not (isSpace delimiter || commandChar delimiter) ->
        let (content, end) = T.break (== delimiter) body in if T.null end then Just (delimiter, content) else openVerb (T.drop 1 end)
    | otherwise -> openVerb (T.drop 1 rest)
  _ -> Nothing

-- | A line up to its comment.
withoutComment :: Text -> Text
withoutComment line = case T.breakOn "%" line of
  (before, rest)
    | T.null rest || even (T.length (T.takeWhileEnd (== '\\') before)) -> before
    | otherwise -> before <> "%" <> withoutComment (T.drop 1 rest)

{- | Whether a command that defines another stands at the end of a text, and
would take the name of a command put there for that of its own.
-}
awaitsName :: Text -> Bool
awaitsName before = case lastName (trimmed before) of
  Just (name, rest) -> name `elem` definers || maybe False ((== "let") . fst) (lastName (trimmed rest))
  Nothing -> False
  where
    definers = ["newcommand", "renewcommand", "providecommand", "DeclareRobustCommand", "def", "gdef", "edef", "xdef", "let", "newif"]
    -- the text without the comments before its last line, and without what can stand between the two names
    trimmed = T.dropWhileEnd (\c -> isSpace c || c `elem` ("{*=" :: String)) . withoutComments
    withoutComments t = let (line, earlier) = (T.takeWhileEnd (`notElem` ("\r\n" :: String)) t, T.dropEnd (T.length line) t) in T.concat (map withoutComment (T.split (`elem` ("\r\n" :: String)) earlier)) <> line
    lastName t = case T.takeWhileEnd (\c -> isAsciiLower c || isAsciiUpper c || c == '@') t of
      "" -> Nothing
      name -> (name,) <$> (T.stripSuffix "\\" =<< T.stripSuffix name t)

-- | A line of a class or a package with nothing but a command of the generators that nothing defines.
unreadCommand :: Text -> Bool
unreadCommand line = maybe False (\n -> not (T.null n) && T.all isAsciiLower n) (T.stripPrefix "\\zu" line)

{- | The traces that neither the source nor a warning has. Those of the input
must be there. Those of another file must be there when a command that reads it
is, unless the command itself is there as it was written.

The marks escape what they show, so nothing here looks at the backslashes.
-}
lost :: Map FilePath Planted -> Text -> [Text] -> [(FilePath, Trace)]
lost planted source said = go [] [mainFile]
  where
    shown = map plain (source : said)
    plain = T.filter (/= '\\')
    has t = any (plain t `T.isInfixOf`) shown
    go seen = \case
      [] -> []
      path : rest
        | path `elem` seen -> go seen rest
        | otherwise ->
            let traces = maybe [] plantedTraces (Map.lookup path planted)
             in [(path, t) | t@(Trace ways) <- traces, not (any (all has) ways)] <> go (path : seen) (rest <> [to | ReadsFile written to <- traces, not (any (all has) written)])

folderOf :: Gen Text -> Gen Text -> Gen Text -> Gen Folder
folderOf input text style = Map.map encodeUtf8 . Map.fromList <$> sequence (((mainFile,) <$> input) : [(path,) <$> text | path <- textFiles] <> [(path,) <$> style | path <- styleFiles])

-- | A manuscript whose groups and environments end, with a template beside it.
genManuscripts :: Gen Folder
genManuscripts = folderOf genManuscript (Gen.choice [genManuscriptBody, (<>) . T.unlines <$> Gen.subsequence templateLines <*> genManuscriptBody]) genStyle

templateLines :: [Text]
templateLines = ["\\newcommand{\\x}[1]{甲#1乙}", "\\newcommand{\\y}[2][既定]{\\emph{#1}#2}", "\\newenvironment{z}{\\begin{center}}{\\end{center}}", "\\newtheorem{lemma}{補題}", "\\makeatletter\\def\\who#1{\\gdef\\@who{#1}}\\makeatother", "\\usepackage{lab}", "\\newcommand{\\bad}[1]{\\hbox{#1}}", "\\title{題}", "\\setlength{\\parindent}{1zw}"]

genManuscript :: Gen Text
genManuscript = do
  preamble <- T.unlines <$> Gen.subsequence templateLines
  body <- genManuscriptBody
  Gen.element [preamble <> body, "\\documentclass{lab}\n" <> preamble <> "\\begin{document}\n" <> body <> "\\end{document}\n"]

-- | A class or a package as the templates of theses write them, with commands that nothing defines among its lines.
genStyle :: Gen Text
genStyle = T.unlines . zipWith (\k -> fromMaybe ("\\zu" <> letters k)) [1 ..] <$> Gen.list (Range.linear 0 14) (Gen.frequency [(1, pure Nothing), (4, Just <$> Gen.element styleLines), (2, Just <$> Gen.element templateLines)])
  where
    styleLines =
      [ "\\NeedsTeXFormat{LaTeX2e}",
        "\\ProvidesPackage{lab}[2026/12/31 v1]",
        "\\DeclareOption{draft}{\\hoge}",
        "\\DeclareOption*{\\PassOptionsToClass{\\CurrentOption}{jsreport}}",
        "\\ProcessOptions\\relax",
        "\\LoadClass[a4paper]{jsreport}",
        "\\RequirePackage[dvipdfmx]{graphicx,sub}",
        "\\newcommand{\\lab}[1]{\\emph{#1}}",
        "\\renewcommand{\\y}[2][別]{#2\\textbf{#1}}",
        "\\renewcommand{\\section}{\\@startsection{section}{1}{\\z@}{1ex}{1ex}{\\normalfont}}",
        "\\newcommand{\\foo}{% 注釈 }\n  \\begin{center}甲\n\n  \\end{center}}",
        "\\def\\boss#1{\\gdef\\@boss{#1}}",
        "\\def\\pair#1#2{\\gdef\\@a{#1}\\gdef\\@b{#2}}",
        "\\def\\ymd#1/#2;{#1年#2月}",
        "\\long\\def\\@makecaption#1#2{\\hbox{#1：#2}}",
        "\\newenvironment{quote}{\\begin{itemize}\\item }{\\end{itemize}}",
        "\\renewenvironment{description}{甲}{乙}",
        "\\newtheorem{theorem}{定理}[section]",
        "\\newtheorem{lemma}[theorem]{補題}",
        "\\newif\\ifdraft",
        "\\ifdraft\\newcommand{\\bar}{甲}\\else\\newcommand{\\bar}{乙}\\fi",
        "\\if@twoside",
        "\\fi",
        "\\makeatletter",
        "\\makeatother",
        "\\AtBeginDocument{\\newcommand{\\late}{甲}}",
        "\\setlength{\\textwidth}{40zw}",
        "\\input{a}",
        "\\title{題}",
        "% 注釈 \\foo"
      ]

letters :: Int -> Text
letters = T.map (\d -> toEnum (fromEnum 'a' + fromEnum d - fromEnum '0')) . T.pack . show

genManuscriptBody :: Gen Text
genManuscriptBody = (<> "\n") . T.intercalate "\n" <$> Gen.list (Range.linear 0 8) (block (3 :: Int))
  where
    block depth =
      Gen.choice $
        [ (<> "\n") <$> line depth,
          (\c t -> "\\" <> c <> "{" <> t <> "}") <$> Gen.element ["chapter", "section", "subsection*", "subsubsection"] <*> line 0,
          Gen.element ["\\newpage", "\\clearpage", "\\tableofcontents", "\\maketitle", "\\bibliography{refs}", "\\pagestyle{plain}", "\\input{a}", "\\input{missing}", "\\input{../out}", "\\appendix", "", "% 注釈", "\\[ x = [0,1) \\]", "\\begin{equation}\\label{eq:a}x\\end{equation}", "\\begin{align}a &= b \\label{eq:b}\\\\ c &= d\\notag\\end{align}", "\\begin{align}a \\label{eq:c}\\\\ b \\label{eq:d}\\end{align}", "\\[ \\qty{1} & \\label{eq:e} \\]", "\\begin{multline}a \\label{eq:f}\\\\ b\\end{multline}", "\\ref{eq:d}\\ref{eq:f}", "\\begin{table}\\begin{center}\\caption{甲}\\begin{tabular}{l}乙\\end{tabular}\\end{center}\\end{table}", "\\begin{enumerate}\\setcounter{enumi}{3}\\noindent\\item 甲\\end{enumerate}"],
          (\t -> "\\begin{figure}[tb]\\centering\\includegraphics[width=5cm]{a.pdf}\\caption{" <> t <> "}\\label{fig:a}\\end{figure}") <$> line 1,
          (\t u -> "\\begin{table}\\caption{" <> t <> "}\\begin{tabular}{|l|r|}\\hline " <> u <> " & 1\\\\\\hline\\end{tabular}\\end{table}") <$> line 0 <*> line 1
        ]
          <> [environment depth | depth > 0]
    environment depth = do
      name <- Gen.element ["itemize", "enumerate", "center", "flushright", "lemma", "z", "quote", "description"]
      inner <- Gen.list (Range.linear 1 3) (block (depth - 1))
      let item = if name `elem` ["itemize", "enumerate", "description"] then "\\item " else ""
      pure ("\\begin{" <> name <> "}\n" <> T.intercalate "\n" (map (item <>) inner) <> "\n\\end{" <> name <> "}")
    line depth =
      T.concat
        <$> Gen.list
          (Range.linear 1 6)
          ( Gen.choice $
              [ Gen.element ["甲乙。", "a b", " ", "\\LaTeX", "\\LaTeX{} ", "\\ref{fig:a}", "\\cite{a,b}", "\\cite[1]{a}", "$x_1$", "\\verb|a]b|", "\\%", "\\\\", "\\url{https://example.com/}", "\\foo", "\\bar", "\\late", "\\ymd 1/2;", "\\ruby{漢字}{かんじ}", "\\who{山田}", "\\boss{山田}", "\\pair{甲}{乙}", "\\label{a}", "\"", "[", "]", "#", "|", "\\vspace{1cm}", "\\noindent "]
              ]
                <> [(\c t -> "\\" <> c <> "{" <> t <> "}") <$> Gen.element ["emph", "textbf", "footnote", "x", "y", "y[省]", "lab", "bad", "foo"] <*> line (depth - 1) | depth > (0 :: Int)]
          )

{- | A made manuscript with its template, or an example with its definitions in
a package, with bytes of the files left out, doubled, exchanged, or cut off.
-}
genBroken :: Gen Folder
genBroken = do
  start <- Gen.choice [genManuscripts, Gen.element examples >>= template, Gen.element examples >>= \(_, preamble, body, _, _) -> Map.insert mainFile (encodeUtf8 (inDocument preamble body)) <$> genManuscripts]
  changes <- Gen.list (Range.linear 1 8) ((,,,) <$> Gen.frequency [(1, pure mainFile), (1, Gen.element (Map.keys start))] <*> Gen.int (Range.constant 0 3) <*> Gen.double (Range.constant 0 1) <*> Gen.int (Range.linear 1 20))
  -- a change can put a command into a definition, so that nothing has to name it
  let unnamed = Map.map (encodeUtf8 . T.replace "\\zu" "\\zw" . decodeUtf8) start
  pure (foldl (\files (path, kind, place, n) -> Map.adjust (change (kind, place, n)) path files) unnamed changes)
  where
    template (_, preamble, body, _, _) = do
      files <- genManuscripts
      path <- Gen.element ["lab.sty", "lab.cls"]
      pure (Map.insert mainFile (encodeUtf8 (T.replace "{jsreport}" "{lab}" (inDocument "\\usepackage{lab}" body))) (Map.insert path (encodeUtf8 (preamble <> "\n")) files))
    change (kind, place, n) bytes =
      let (before, following) = BS.splitAt (floor (place * fromIntegral (BS.length bytes + 1))) bytes
          (piece, rest) = BS.splitAt n following
       in case kind :: Int of
            0 -> before <> rest
            1 -> before <> piece <> piece <> rest
            2 -> let (next, end) = BS.splitAt n rest in before <> next <> piece <> end
            _ -> before

-- | Definitions that call themselves and one another, over all the files, and files that read themselves and one another.
genCalls :: Gen Folder
genCalls = do
  n <- Gen.int (Range.linear 1 40)
  bodies <- Gen.list (Range.singleton n) (T.concat <$> Gen.list (Range.linear 0 4) (Gen.choice [Gen.element ["字", "#1", "\\emph{#1}", "\\input{self}", "\\input{a}", "{", "\\begin{itemize}\\item "], (\k -> "\\" <> name k <> "{#1}") <$> Gen.int (Range.constant 1 n)]))
  homes <- Gen.list (Range.singleton n) (Gen.frequency [(2, pure mainFile), (1, Gen.element textFiles), (3, Gen.element styleFiles)])
  let defined path = T.concat ["\\newcommand{\\" <> name k <> "}[1]{" <> body <> "}\n" | (k, home, body) <- zip3 [1 ..] homes bodies, home == path]
      calls = Gen.list (Range.linear 1 5) ((\k -> "\\" <> name k <> "{甲}") <$> Gen.int (Range.constant 1 n))
      reading = T.unlines <$> Gen.subsequence ["\\usepackage{lab}", "\\RequirePackage{sub}", "\\LoadClass{lab}", "\\zuin"]
  folder <- folderOf (T.intercalate "乙" <$> calls) (T.intercalate "乙" <$> Gen.subsequence ["\\input{b}", "甲"]) (pure "")
  heads <- sequence (Map.fromList [(path, reading) | path <- mainFile : styleFiles])
  pure (Map.mapWithKey (\path text -> encodeUtf8 (Map.findWithDefault "" path heads <> defined path) <> text <> "\n") folder)
  where
    name k = "m" <> letters k

-- | Files of any bytes, of any text, and of the pieces that open, close and break the constructs of LaTeX.
genBytes :: Gen Folder
genBytes = Map.fromList <$> sequence [(path,) <$> contents (if path == mainFile then 400 else 80) | path <- mainFile : textFiles <> styleFiles]
  where
    contents most =
      Gen.frequency
        [ (1, Gen.bytes (Range.linear 0 2000)),
          (1, encodeUtf8 <$> Gen.text (Range.linear 0 300) Gen.unicode),
          (6, encodeUtf8 . T.concat <$> Gen.list (Range.linear 0 most) (Gen.element pieces)),
          (2, BS.concat <$> Gen.list (Range.linear 0 most) (Gen.frequency [(200, encodeUtf8 <$> Gen.element pieces), (1, Gen.bytes (Range.linear 0 3))]))
        ]

pieces :: [Text]
pieces = sortOn T.length ["\\", "{", "}", "[", "]", "%", "\n", "\r\n", "$", "$$", "&", "#1", "~", "甲", "a", " ", "\\begin{", "\\end{", "\\begin{document}", "\\end{document}", "\\begin{figure}", "\\end{figure}", "\\item", "\\\\", "\\verb|", "\\newcommand", "\\newcommand{\\x}[1]{", "\\newenvironment{z}{", "\\begin{z}", "\\end{z}", "\\def\\x", "\\x", "\\x{", "\\section{", "\\label{", "\\ref{", "\\input{", "\\input{a}", "\\makeatletter", "\\usepackage{", "\\usepackage{lab}", "\\RequirePackage{", "\\LoadClass{", "\\DeclareOption{", "\\newtheorem{", "\\title{", "\\caption{", "\\if", "\\else", "\\fi"]

-- ------------------------------------------------------------ where a definition applies (root ADR 0886)

definitionScopeTests :: TestTree
definitionScopeTests =
  testGroup
    "where a definition applies"
    [ testCase "root ADR 0886 I5: a manuscript with no definition is as before" $
        readable [] "前の文。\n$x$ と\\emph{後}。\n" @?= "前の文。 [math: x] と[italic: 後]。\n",
      testCase "root ADR 0886 I2, I5: a definition applies after its end" $ do
        readable [] "\\newcommand{\\a}{あ}\\a\n" @?= "あ\n"
        readable [] "\\newcommand{\\k}{\\j}\\newcommand{\\j}{あ}\\k\n" @?= "あ\n",
      testCase "root ADR 0886 I2: a call before the definition is a mark that says so" $ do
        readable [] "前\\a\\newcommand{\\a}{あ}\n" @?= "前〔\\a〕\n"
        readable [] "\\a\\newcommand{\\a}{あ}\\a\n" @?= "〔\\a〕 あ\n"
        whys [] "\\a\\newcommand{\\a}{あ}\\a\n" @?= ["`\\a` を変換できなかったので、未変換の印にしました（この呼び出しより後で定義されています）"],
      testCase "root ADR 0886 I2: a command in the text of a macro is read where the macro is called" $
        readable [] "\\newcommand{\\k}{\\j}前\\k 、\\newcommand{\\j}{あ}\\k\n" @?= "前〔\\k〕 、あ\n",
      testCase "root ADR 0886 I2: the order holds for environments and for commands that store a value" $ do
        let environment = "\\newenvironment{z}{甲}{乙}\n"
            use = "\\begin{z}中\\end{z}\n"
        readable [] (environment <> use) @?= "甲中乙\n"
        assertBool (show (whys [] (use <> environment))) (any ("この呼び出しより後で" `T.isInfixOf`) (whys [] (use <> environment)))
        let store = "\\makeatletter\\def\\who#1{\\gdef\\@who{#1}}\\makeatother\n"
        length (reasons "G10104" (importText (store <> "\\who{山田}\n"))) @?= 1
        reasons "G10104" (importText ("\\who{山田}\n" <> store)) @?= []
        assertBool (show (whys [] ("\\who{山田}\n" <> store))) (any ("この呼び出しより後で" `T.isInfixOf`) (whys [] ("\\who{山田}\n" <> store))),
      testCase "root ADR 0886 I2: a definition in a formula applies nowhere" $
        forM_ [("$", "$"), ("$$", "$$"), ("\\(", "\\)"), ("\\[", "\\]")] $ \(open, close) -> do
          let src = open <> "\\newcommand{\\a}{x}\\a" <> close <> "\n\n前$\\a$と\\a 。\n"
          assertBool (T.unpack (readable [] src)) ("前〔$\\a$〕と〔\\a〕" `T.isInfixOf` readable [] src)
          assertBool (T.unpack (readable [] src)) (not ("[math: x]" `T.isInfixOf` readable [] src)),
      testCase "root ADR 0886 I2: a formula ends in its own braces, or at an empty line" $ do
        -- the grammar takes the rest of a document into the mark of a formula that does not end, so the formula is before the document
        let applied before = readable [] (inDocument (before <> "\\newcommand{\\a}{あ}") "前\\a。")
            applies before = assertBool (T.unpack (applied before)) ("前あ。" `T.isInfixOf` applied before)
            stays before = assertBool (T.unpack (applied before)) ("前〔\\a〕。" `T.isInfixOf` applied before)
        forM_ ["$", "$$", "\\(", "\\["] $ \open -> do
          forM_ ["\n\n", "\n \t\n", "% 注\n\n", "\\\n\n", "\r\n\r\n", "\r\r"] $ \line -> applies ("値は5" <> open <> "です。" <> line)
          applies ("{値は5" <> open <> "です。}")
          stays ("値は5" <> open <> "です。\n")
          stays ("値は5" <> open <> "です。\r\n字")
          stays ("値は5" <> open <> "です{字\n\n字}")
        applies "$x\\mbox{$y$}z$ $$x$$ \\(x\\) \\[x\\] $x$$y$\n"
        applies "\\\\[2pt]"
        stays "$x\\mbox{$y$}z",
      testCase "root ADR 0886 I5: dollar signs that start no formula are not counted" $
        forM_ ["\\verb|$|", "\\$", "% $\n", "\\begin{verbatim}\n$\n\\end{verbatim}\n"] $ \dollar -> do
          let src = "前" <> dollar <> "\\newcommand{\\a}{あ}\n後\\a。\n"
          assertBool (T.unpack (readable [] src)) ("後あ。" `T.isInfixOf` readable [] src),
      testCase "root ADR 0886 I2: a package that is loaded in a closed place applies nowhere" $
        forM_ ["\\ifdraft\\usepackage{my}\\fi", "{\\usepackage{my}}", "$x\\usepackage{my}$", "\\ifdraft\\input{loads}\\fi"] $ \load -> do
          let src = load <> "\n\n前\\s。\n"
          assertBool (T.unpack (readable package src)) ("前〔\\s〕。" `T.isInfixOf` readable package src),
      testCase "root ADR 0886 I2: a package that is loaded in a closed place and outside applies from the load outside" $ do
        forM_ ["my", "outer", "reads"] $ \name -> do
          let src = "\\ifdraft\\usepackage{" <> name <> "}\\fi\n\n前\\s。\n\n\\usepackage{" <> name <> "}\n後\\s。\n"
          assertBool (T.unpack (readable package src)) ("前〔\\s〕。" `T.isInfixOf` readable package src)
          assertBool (T.unpack (readable package src)) ("後字。" `T.isInfixOf` readable package src)
        -- the file that loads it is read in a group first
        let twice = readable package "{\\input{loads}}甲\\s。\\input{loads}乙\\s。\n"
        assertBool (T.unpack twice) ("甲〔\\s〕。" `T.isInfixOf` twice && "乙字。" `T.isInfixOf` twice)
        let inner = readable package "\\usepackage{my}\n{\\usepackage{my}}前\\s。\n"
        assertBool (T.unpack inner) ("前字。" `T.isInfixOf` inner)
        -- what a package has to say is said once
        let unread load = length (filter ("読まなかった命令" `T.isInfixOf`) (reasons "G10105" (importWith (texFiles package) (encodeUtf8 load))))
        unread "\\ifdraft\\usepackage{outer}\\fi\\usepackage{outer}\n" @?= unread "\\usepackage{outer}\n",
      testCase "root ADR 0886 I2, I4: the definitions of an input apply after it" $
        readable [("macros.tex", "\\newcommand{\\a}{あ}\n")] "前\\a 。\\input{macros}後\\a 。\n" @?= "前〔\\a〕 。 後あ。\n",
      testCase "root ADR 0886 I2, I4: a file that is read twice has its calls at two places" $ do
        readable [("a.tex", "\\a")] "\\input{a}、\\newcommand{\\a}{あ}\\input{a}\n" @?= "〔\\a〕、あ\n"
        -- a macro whose text cannot be converted at the first place is expanded at the second
        readable [("k.tex", "\\k")] "\\newcommand{\\k}{\\j}\\input{k}、\\newcommand{\\j}{あ}\\input{k}\n" @?= "〔\\k〕、あ\n",
      testCase "root ADR 0886 I5: an input that stays a mark has its definitions still" $ do
        let src = "\\input{open}\n\\end{center}\n\n前\\a。\n"
            files = [("open.tex", "\\newcommand{\\a}{あ}\n\\begin{center}\n中\n")]
        assertBool (T.unpack (readable files src)) ("前あ。" `T.isInfixOf` readable files src),
      testCase "root ADR 0886 I1: manuscripts share no definition, one after another or at once" $ do
        let sources = [("\\newcommand{\\a}{" <> body <> "}前\\a。\\s。\n", load) | (body, load) <- [("あ", ""), ("い", "\\usepackage{my}\n")]]
            inputs = [encodeUtf8 (load <> src) | (src, load) <- sources]
            run bytes = evaluate . force . liSource =<< importLatex (\p -> pure (fromMaybe LatexFileMissing (Map.lookup p (texFiles package)))) [] "main.tex" (FileId 0) bytes
        alone <- traverse run inputs
        map (fmap decodeUtf8) alone @?= map (Just . gmOf . importWith (texFiles package)) inputs
        assertBool (show alone) (and [maybe False ((("前" <> body <> "。") `T.isInfixOf`) . decodeUtf8) r | (r, body) <- zip alone ["あ", "い"]])
        backwards <- traverse run (reverse inputs)
        reverse backwards @?= alone
        waiting <- traverse (\bytes -> newEmptyMVar >>= \done -> done <$ forkIO (putMVar done =<< run bytes)) (concat (replicate 8 inputs))
        atOnce <- traverse takeMVar waiting
        atOnce @?= concat (replicate 8 alone),
      testProperty "root ADR 0886 I2, I5: the calls that are expanded are those of the model" . withTests 1000 . property $ do
        parts <- forAll genSmall
        annotate (T.unpack (render parts))
        let expected = modelCalls parts
            actual = results parts
        cover 10 "a call that is expanded" (any (isJust . snd) expected)
        cover 10 "a call that is not" (any (isNothing . snd) expected)
        length actual === length expected
        forM_ (zip expected actual) $ \((closed, body), result) ->
          -- a call in a closed place may be in a mark of what is around it
          if closed && isNothing result then success else result === body,
      testProperty "root ADR 0886 I3: the expanded calls are the same without the definitions in closed places" . withTests 1000 . property $ do
        parts <- forAll genSmall
        annotate (T.unpack (render parts))
        let open = withoutClosed parts
        cover 10 "a definition in a closed place" (open /= parts)
        forM_ (zip (results parts) (results open)) $ \(whole, without) -> when (isJust whole) (without === whole),
      testProperty "root ADR 0886 I4: an input is as its text in its place" . withTests 500 . property $ do
        Small preamble before <- forAll genSmall
        [between, file] <- traverse forAll [genBody, genBody]
        let reading = Small preamble (before <> [Reads] <> between <> [Reads])
        annotate (T.unpack (render reading))
        annotate (T.unpack (renderParts file))
        resultsWith [("file.tex", renderParts file)] reading === results (Small preamble (before <> file <> between <> file))
    ]
  where
    package =
      [ ("my.sty", "\\newcommand{\\s}{字}\n"),
        ("outer.sty", "\\RequirePackage{my}\n\\unknown\n"),
        ("reads.sty", "\\input{defines}\n"),
        ("defines.tex", "\\newcommand{\\s}{字}\n"),
        ("loads.tex", "\\usepackage{my}")
      ]
    whys files = reasons "G10100" . importWith (texFiles files) . encodeUtf8

-- | The source of an import, each mark as its LaTeX in 〔 〕.
readable :: [(FilePath, Text)] -> Text -> Text
readable files = marked . gmOf . importWith (texFiles files) . encodeUtf8
  where
    marked t = case T.breakOn "[unconverted \"" t of
      (before, rest)
        | T.null rest -> before
        | otherwise -> let (source, end) = T.breakOn "\" " (T.drop (T.length "[unconverted \"") rest) in before <> "〔" <> T.replace "\\\\" "\\" source <> "〕" <> marked (T.drop 1 (T.dropWhile (/= ']') end))

-- | The parts of a small manuscript whose groups, environments and conditions end.
data Part
  = -- | a command and its text
    Defines !Text !Text
  | Calls !Text
  | CallsInFormula !Text
  | -- | the package of 'resultsWith'
    Loads
  | -- | the file of 'resultsWith'
    Reads
  | -- | how a closed place starts and ends, and what is in it
    Closed !Text !Text ![Part]
  deriving stock (Eq, Show)

-- | A manuscript: what stands before its document, and the document.
data Small = Small ![Part] ![Part]
  deriving stock (Eq, Show)

-- | The calls are in the document only, and the formulas that do not end are before it, as the grammar takes the rest of a document into one.
genSmall :: Gen Small
genSmall = Small <$> Gen.list (Range.linear 0 4) (Gen.frequency [(4, genDefining), (1, genClosed [("5" <> open, "\n") | open <- ["$", "$$", "\\(", "\\["]] genDefining)]) <*> genBody

genBody :: Gen [Part]
genBody = Gen.list (Range.linear 0 10) (part (2 :: Int))
  where
    part depth =
      Gen.frequency $
        [(4, genDefining), (4, Calls <$> name), (2, CallsInFormula <$> name)]
          <> [ (1, inner)
             | depth > 0,
               inner <-
                 [ genClosed [("{", "}"), ("\\ifdraft\n", "\\fi"), ("\\begin{center}\n", "\\end{center}")] (part (depth - 1)),
                   genClosed [("$z", "$"), ("$$z", "$$"), ("\\(z", "\\)"), ("\\[z", "\\]")] genDefining
                 ]
             ]
    name = Gen.element ["a", "b", "k", "s"]

-- | A definition or a load; few of the definitions differ from the others of their name.
genDefining :: Gen Part
genDefining = Gen.choice [Defines "a" <$> Gen.frequency [(5, pure "x"), (1, pure "y")], pure (Defines "b" "y"), Defines "k" <$> Gen.frequency [(5, pure "\\a"), (1, pure "\\b")], pure (Defines "s" "x"), pure Loads]

genClosed :: [(Text, Text)] -> Gen Part -> Gen Part
genClosed places part = uncurry Closed <$> Gen.element places <*> Gen.list (Range.linear 0 2) part

render :: Small -> Text
render (Small preamble body) = inDocument (renderParts preamble) (renderParts body)

renderParts :: [Part] -> Text
renderParts = T.concat . map ((<> "\n") . part)
  where
    part = \case
      Defines name body -> "\\newcommand{\\" <> name <> "}{" <> body <> "}"
      Calls name -> "〈\\" <> name <> "〉"
      CallsInFormula name -> "〈$\\" <> name <> "$〉"
      Loads -> "\\usepackage{package}"
      Reads -> "\\input{file}"
      Closed start end parts -> start <> renderParts parts <> end

-- | What each call becomes in the source: the text of its expansion, or nothing.
results :: Small -> [Maybe Text]
results = resultsWith []

resultsWith :: [(FilePath, Text)] -> Small -> [Maybe Text]
resultsWith files = map (result . T.strip . T.takeWhile (/= '〉')) . drop 1 . T.splitOn "〈" . gmOf . importWith (texFiles (("package.sty", "\\newcommand{\\s}{x}\n") : files)) . encodeUtf8 . render
  where
    result t = let inner = fromMaybe t (T.stripSuffix "]" =<< T.stripPrefix "[math: " t) in if inner `elem` ["x", "y"] then Just inner else Nothing

-- | The parts without the definitions in closed places.
withoutClosed :: Small -> Small
withoutClosed (Small preamble body) = Small (map outside preamble) (map outside body)
  where
    outside = \case
      Closed start end parts -> Closed start end (concatMap calls parts)
      other -> other
    calls = \case
      Closed start end parts -> [Closed start end (concatMap calls parts)]
      other -> [other | not (defining other)]
    defining = \case
      Defines _ _ -> True
      Loads -> True
      _ -> False

{- | The calls in their order by the rules of root ADR 0886, without its text:
whether each is in a closed place, and the text of its expansion.
-}
modelCalls :: Small -> [(Bool, Maybe Text)]
modelCalls (Small preamble document) = [(closed, expansion at name) | (at, (closed, Just name)) <- zip [0 :: Int ..] (map (fmap called) flat)]
  where
    flat = flatten False (preamble <> document)
    flatten closed = concatMap $ \case
      Closed _ _ inner -> flatten True inner
      other -> [(closed, other)]
    called = \case
      Calls name -> Just name
      CallsInFormula name -> Just name
      _ -> Nothing

    loads = [(at, closed) | (at, (closed, Loads)) <- zip [0 ..] flat]
    -- the loads in closed places count only where there is none outside
    loaded = take 1 ([l | l@(_, False) <- loads] <> loads)
    definitions = [(at, closed, name, body) | (at, (closed, Defines name body)) <- zip [0 ..] flat] <> [(at, closed, "s", "x") | (at, closed) <- loaded]

    expansion at name = case [(from, closed, body) | (from, closed, n, body) <- definitions, n == name] of
      found@((_, _, body) : _)
        | all (\(_, closed, other) -> not closed && other == body) found,
          any (\(from, _, _) -> from < at) found ->
            maybe (Just body) (expansion at) (T.stripPrefix "\\" body)
      _ -> Nothing
