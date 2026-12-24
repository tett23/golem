-- | The formulas in the text, [math: …] (root ADR 0784).
module MathSpec (tests, alone, formulasWith, foundWith, holds, places, unevenPair, upTo) where

import Control.Monad (forM_, replicateM)
import Data.List (isPrefixOf, tails)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Parser
import Golem.Parser.AST
import Golem.Parser.CST (SyntaxKind (..), Token (..), tokens)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | The formulas of a source in their order, wherever they are in the AST.
formulas :: Text -> [Text]
formulas = formulasWith noDelimiters

formulasWith :: ParserOptions -> Text -> [Text]
formulasWith opts src =
  let (file, _, _) = parseAstWith opts (FileId 0) src
   in [T.pack tex | rest <- tails (show file), Just written <- [dropPrefix "MathInline " rest], (tex, _) <- take 1 (reads written)]
  where
    dropPrefix p s = if p `isPrefixOf` s then Just (drop (length p) s) else Nothing

found :: Text -> [(Text, Int, Int)]
found = foundWith noDelimiters

foundWith :: ParserOptions -> Text -> [(Text, Int, Int)]
foundWith opts src =
  let (_, _, ds) = parseAstWith opts (FileId 0) src
   in [(code, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds, let DiagnosticCode code = diagCode d]

codesOf :: Text -> [Text]
codesOf src = [code | (code, _, _) <- found src]

-- | The inlines of the one paragraph of a source.
paragraph :: Text -> [Inline]
paragraph src = case parseAst (FileId 0) src of
  (File _ [Located _ (Paragraph is)], _, _) -> map locValue is
  other -> error (show other)

-- | Every TeX of up to n of the characters.
upTo :: Int -> [Char] -> [String]
upTo n cs = concat [replicateM k cs | k <- [1 .. n]]

-- | The TeX without the spaces around it, but the one after a backslash.
trimmed :: String -> String
trimmed = back . dropWhile (== ' ')
  where
    back s = case span (== ' ') (reverse s) of
      (_ : _, rest@('\\' : _)) -> reverse (' ' : rest)
      (_, rest) -> reverse rest

-- | The numbers of the [ and of the ] without the other of their pair.
alone :: String -> (Int, Int)
alone = go 0 0
  where
    go open closed = \case
      '[' : rest -> go (open + 1) closed rest
      ']' : rest
        | open > 0 -> go (open - 1) closed rest
        | otherwise -> go open (closed + 1) rest
      _ : rest -> go open closed rest
      [] -> (open, closed :: Int)

-- | Whether a pair of square brackets holds different numbers of ( and ) outside its inner pairs.
unevenPair :: String -> Bool
unevenPair s = or [maybe False (/= 0) (inside (0 :: Int) (0 :: Int) rest) | '[' : rest <- tails s]
  where
    inside depth n = \case
      '[' : rest -> inside (depth + 1) n rest
      ']' : rest
        | depth == 0 -> Just n
        | otherwise -> inside (depth - 1) n rest
      '(' : rest | depth == 0 -> inside depth (n + 1) rest
      ')' : rest | depth == 0 -> inside depth (n - 1) rest
      _ : rest -> inside depth n rest
      [] -> Nothing

short :: [String]
short = upTo 5 "a()[]|\\ "

asFormula :: String -> Text
asFormula s = "[math: " <> T.pack s <> "]\n"

-- | Fails with the first inputs that break a property.
holds :: (Show a) => [a] -> (a -> Bool) -> Assertion
holds inputs p = case filter (not . p) inputs of
  [] -> pure ()
  bad -> assertFailure (show (length bad) <> " of " <> show (length inputs) <> " inputs, for example " <> show (take 5 bad))

-- | The places a formula can be written in, with the formula for {}.
places :: [Text]
places =
  [ "前 {} 後\n",
    "# 題 {}\n",
    "- 項目 {}\n",
    "+ 項目 {}\n",
    "= 用語 {}\n  説明\n",
    "| {} | b |\n|---|---|\n| c | d |\n",
    "| a | b |\n|---|---|\n| c | {} |\n",
    "> 引用 {}\n",
    "```quote\n引用 {}\n```\n",
    "```prose\n文 {}\n```\n",
    "@caption 表 {}\n| a |\n|---|\n| b |\n",
    "@toc-title 題 {}\n# 題\n",
    "@math\n```tikz alt=\"線\" caption=\"図 {}\"\n```\n",
    "@def: 本文 {}\n",
    "[strong: {}]\n",
    "[ruby よみ: {}]\n",
    "[note: 前 [strong: {}] 後]\n",
    "[code: {}]\n"
  ]

tests :: TestTree
tests =
  testGroup
    "formulas in the text (root ADR 0784)"
    [ testCase "root ADR 0784 I1, I2: the TeX of a formula is what is written in it" $
        holds [s | s <- short, not (null (trimmed s)), alone s == (0, 0), not (unevenPair s)] $ \s ->
          let src = asFormula s in null (codesOf src) && paragraph src == [MathInline (T.pack (trimmed s))],
      testCase "root ADR 0784 I4: a bracket without its pair is an error" $
        holds [s | s <- short, oneSided (alone s), last s /= '\\'] $
          \s -> codesOf (asFormula s) /= [],
      testCase "root ADR 0784 I5: the error of a bracket is at the formula" $
        holds [s | s <- short, oneSided (alone s), last s /= '\\', fst (alone s) > 0 || '[' `notElem` s] $ \s ->
          or [from == 0 && code `elem` ["G02801", "G02822"] | (code, from, _) <- found (asFormula s)],
      testCase "root ADR 0784 I6: a pair of brackets around uneven parentheses is an error" $
        holds [s | s <- short, snd (alone s) == 0, unevenPair s] $
          \s -> "G02822" `elem` codesOf (asFormula s),
      testCase "root ADR 0784 I1: the spaces around the TeX are not in it" $ do
        forM_ ["[math: x]\n", "[math:x]\n", "[math:  x  ]\n", "[math : x]\n", "[math:\tx\t]\n"] $ \src -> do
          codesOf src @?= []
          paragraph src @?= [MathInline "x"]
        paragraph "[math: a\\ ]\n" @?= [MathInline "a\\ "],
      testCase "root ADR 0784 I1: the brackets of TeX are written as they are" $
        forM_ ["K[X]", "\\sqrt[3]{x}", "\\begin{matrix} a \\\\[2pt] b \\end{matrix}", "\\lbrack 0,1)", "(0,1\\rbrack", "[0,1) \\cup (1,2]", "\\text{1)}", "\\left\\lbrack 0,1\\right\\rbrack"] $ \tex -> do
          let src = "[math: " <> tex <> "]\n"
          (tex, codesOf src, formulas src) @?= (tex, [], [tex]),
      testCase "root ADR 0784 I1: the range of a formula is that of its TeX" $
        case parseAst (FileId 0) "あ[math:  x + y ]\n" of
          (File _ [Located _ (Paragraph [_, Located sp (MathInline "x + y")])], _, []) -> (spanStart sp, spanEnd sp) @?= (11, 16)
          other -> assertFailure (show other),
      testCase "root ADR 0784 I2: no character of the TeX is read as Golem" $
        forM_ ["a%%b%%c", "a%%b", "%%=x%%", "@x", "$", "$x$", "\"", "a|b", "\\{x\\}", "[= x]", "[!x]", "[strong: x]", "\\%"] $ \tex -> do
          forM_ [p | p <- places, not ("\"" `T.isInfixOf` tex && "caption=" `T.isInfixOf` p)] $ \place -> do
            let src = T.replace "{}" ("[math: " <> tex <> "]") place
            (src, codesOf src, formulas src) @?= (src, [], [tex]),
      testCase "root ADR 0784 I3: a formula is the same in every place" $
        holds [(place, s) | place <- places, s <- upTo 3 "a()[]|\\ ", not (null (trimmed s)), alone s == (0, 0), not (unevenPair s)] $ \(place, s) ->
          let src = T.replace "{}" ("[math: " <> T.pack s <> "]") place in null (codesOf src) && formulas src == [T.pack (trimmed s)],
      testCase "root ADR 0784 I3: a cell and a slot are not parted by a formula" $ do
        case parseAst (FileId 0) "| [math: |x|] | b |\n|---|---|\n| [math: a|b] | [strong: [math: a|b]] |\n" of
          (File _ [Located _ (Table _ [[Located _ (MathInline "|x|")], [_]] [[[Located _ (MathInline "a|b")], [Located _ (Command _ [] [[Located _ (MathInline "a|b")]])]]])], _, []) -> pure ()
          other -> assertFailure (show other)
        case paragraph "[strong: [math: a|b]]\n" of
          [Command _ [] [[Located _ (MathInline "a|b")]]] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0784: a formula goes over the lines of its paragraph" $ do
        formulas "前 [math: a\nb] 後\n" @?= ["a\nb"]
        formulas "[math: [a\n]b]\n" @?= ["[a\n]b"]
        formulas "- [math: a\n  b]\n" @?= ["a\nb"]
        formulas "> [math: a\n> b]\n" @?= ["a\nb"]
        formulas "```quote\n[math: a\nb]\n```\n" @?= ["a\nb"]
        formulas "```prose\n[math: a\n> b]\n```\n" @?= ["a\n> b"]
        formulas "[math: a\r\nb]\r\n" @?= ["a\nb"],
      testCase "root ADR 0784 C1: a formula that does not close is one error at its start" $ do
        forM_ ["[math: [0,1)]\n", "[math: [0,1)]", "[math: a\n\nb]\n", "[math: a\n= b]\n", "[math: a\n+ b]\n", "[math: [[[a\n", "[math:\n", "[math: a [\n"] $ \src ->
          (src, found src) @?= (src, [("G02822", 0, 6)])
        found "前 [math: [a\n続き ] と [ \n\n次\n" @?= [("G02822", 4, 10)]
        formulas "[math: [0,1)]\n\n[math: x]\n" @?= ["x"]
        found "[strong: [math: [a]\n\n次\n" @?= [("G02822", 9, 15), ("G01017", 19, 19)],
      testCase "root ADR 0784 C2: a formula in a formula is an error" $ do
        found "[math: [0,1)] と [math: (0,1]]\n" @?= [("G02822", 0, 31)]
        found "[math: [math : x]]\n" @?= [("G02822", 0, 18)]
        found "[math: [mathx: x]]\n" @?= [],
      testCase "root ADR 0784 C3, I6: brackets around uneven parentheses" $ do
        found "[note: 区間 [math: [0,1)]]\n" @?= [("G02822", 14, 28), ("G01017", 29, 29)]
        found "[math: [\\lbrack a]]\n" @?= [("G02822", 0, 19)]
        found "[math: [\\lbrack a)]]\n" @?= []
        found "[math: [([)] ]]\n" @?= [("G02822", 0, 15)],
      testCase "root ADR 0784 C4: a bare ] after a formula" $ do
        found "[math: (0,1]]\n" @?= [("G02822", 0, 12)]
        found "- [math: (0,1]]\n" @?= [("G02822", 2, 14)]
        found "# [math: (0,1]]\n" @?= [("G02822", 2, 14)]
        found "= [math: (0,1]]\n  説明\n" @?= [("G02822", 2, 14)]
        found "| [math: (0,1]] | ] |\n|---|---|\n| ] | b |\n" @?= [("G02822", 2, 14)]
        found "@caption [math: (0,1]]\n| a |\n|---|\n| b |\n" @?= [("G02822", 9, 21)]
        found "[strong: [math: (0,1]]]\n" @?= [("G02822", 9, 21)]
        found "[math: x] a ] b ]\n" @?= [("G02822", 0, 9)]
        found "[math: x] a ] [math: y] b ]\n" @?= [("G02822", 0, 9), ("G02822", 14, 23)]
        forM_ ["[math: x] と \\[1]\n", "[math: x] \\]\n", "] [math: x]\n", "- [math: x]\n  - ]\n", "[strong: a]]\n", "本文の ] は字\n"] $ \src -> (src, found src) @?= (src, [])
        let (_, _, ds) = parseAst (FileId 0) "[math: (0,1]] ]\n"
        [[(spanStart sp, spanEnd sp) | (sp, _) <- diagRelated d] | d <- ds] @?= [[(12, 13)]],
      testCase "root ADR 0784: the message of the brackets" $ do
        let (_, _, ds) = parseAst (FileId 0) "[math: (0,1]]\n"
        map diagMessage ds @?= ["数式の角括弧が対応していません。対応しない [ と ] は \\lbrack と \\rbrack と書きます"],
      testCase "root ADR 0784: an empty formula is G02801" $ do
        found "[math:]\n" @?= [("G02801", 0, 7)]
        found "[math: ]\n" @?= [("G02801", 0, 8)]
        codesOf "[math: ]0,1[]\n" @?= ["G02801", "G01021"],
      testCase "root ADR 0784, root ADR 0786: a picture of TikZ in a formula is G02823 alone" $ do
        forM_ ["\\tikz \\draw (0,0);", "\\begin{tikzpicture}[x]\\end{tikzpicture}", "\\begin{tikzcd}\\end{tikzcd}"] $ \tex ->
          (tex, codesOf ("[math: x " <> tex <> "] ]\n")) @?= (tex, ["G02823"])
        codesOf "[math: \\tikzset]\n" @?= [],
      testCase "root ADR 0784: [math] without a colon after its name is no formula" $
        forM_ ["[math]\n", "[math x]\n", "[math x: y]\n", "[math x=1]\n", "[mathx: y]\n", "[ns.math: y]\n"] $
          \src -> (src, codesOf src, formulas src) @?= (src, [], []),
      testCase "root ADR 0784 I7: $ is a character in every place" $
        forM_ [T.replace "{}" t p | p <- places, t <- ["$", "$5 と $6", "$x$", "$$", "[code: $TAG]"]] $
          \src -> (src, codesOf src, formulas src) @?= (src, [], []),
      testCase "root ADR 0784 I7: \\$ is the character $" $
        paragraph "値は $5 と \\$6 と $x$\n" @?= [Text "値は $5 と ", Escaped '$', Text "6 と $x$"],
      testCase "root ADR 0784 I8: the caption of a tikz fence is read only after @math" $ do
        let captions src =
              let (file, _, _) = parseAst (FileId 0) src
               in length (T.breakOnAll "CaptionArg" (T.pack (show file)))
            fence = "```tikz caption=\"[math: x]\" alt=\"a\"\n```\n"
        captions fence @?= 0
        captions ("@label a\n" <> fence) @?= 0
        captions ("@math\n" <> fence) @?= 1
        captions ("@label a\n@math\n@lang ja\n" <> fence) @?= 1
        captions ("- a\n\n  @math\n  " <> T.replace "\n```" "\n  ```" fence) @?= 1,
      testCase "root ADR 0784: the TeX of a line is one token of the tree" $ do
        let texts src = [t | Token KMathText t <- tokens (fst (parse (FileId 0) src))]
        texts "前 [math: K[X] + \\sqrt[ 3 ]{x} ]\n" @?= ["K[X] + \\sqrt[ 3 ]{x}"]
        texts "[math: [a\nb] c]\n" @?= ["[a", "b] c"]
    ]
  where
    oneSided = \case
      (0, 0) -> False
      (o, c) -> o == 0 || c == 0
