module LowerSpec (tests) where

import Data.List (isInfixOf)
import Data.Ratio ((%))
import Data.Text (Text)
import Golem.Parser
import Golem.Parser.AST
import Golem.Parser.CST
import Golem.Parser.Lower (lower)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

fid :: FileId
fid = FileId 0

ast :: Text -> [Block]
ast src = let (File _ bs, _, _) = parseAst fid src in map locValue bs

-- | The codes of the diagnostics of the parse.
codes :: Text -> [DiagnosticCode]
codes src = let (_, _, ds) = parseAst fid src in map diagCode ds

inl :: [Located Inline] -> [Inline]
inl = map locValue

paraTexts :: Text -> [[Inline]]
paraTexts src = [inl is | Paragraph is <- ast src]

-- | The paragraphs with their escapes made text (golem-parser ADR 0010).
plainParas :: Text -> [[Inline]]
plainParas src = [inl (plainEscapes is) | Paragraph is <- ast src]

stripE :: Located Expr -> Expr
stripE (Located _ e) = case e of
  EBinary o a b -> EBinary o (Located dummy (stripE a)) (Located dummy (stripE b))
  EUnary o a -> EUnary o (Located dummy (stripE a))
  other -> other
  where
    dummy = mkSpan fid 0 0

exprOf :: Text -> Expr
exprOf src = case paraTexts src of
  [[Expr e]] -> stripE e
  other -> error (show other)

-- | The AST without spans, for comparing sources that differ only in position.
shape :: Text -> String
shape src = erase (show (ast src))
  where
    erase t = case breakOn "SrcSpan {" t of
      (pre, "") -> pre
      (pre, rest) -> pre <> erase (drop 1 (dropWhile (/= '}') rest))
    breakOn pat = go ""
      where
        go acc rest@(c : cs)
          | take (length pat) rest == pat = (reverse acc, rest)
          | otherwise = go (c : acc) cs
        go acc [] = (reverse acc, "")

whitespaceTests :: TestTree
whitespaceTests =
  testGroup
    "insignificant whitespace (ADR 0006)"
    [ testCase "trailing whitespace of lines is dropped" $ do
        shape "本文。  \n続き\t\n" @?= shape "本文。\n続き\n"
        shape "# 見出し   \n" @?= shape "# 見出し\n"
        paraTexts "word  \n" @?= [[Text "word"]],
      testCase "table cell edges" $
        shape "| a|b |\n|---|---|\n| 1 | 2|\n" @?= shape "| a | b |\n|---|---|\n| 1 | 2 |\n",
      testCase "the end of prose slots" $
        shape "[ruby 漢字: かん | じ]\n" @?= shape "[ruby 漢字: かん|じ]\n",
      testCase "escaped and ideographic spaces stay" $ do
        plainParas "a\\ \n" @?= [[Text "a "]]
        paraTexts "a\x3000\n" @?= [[Text "a\x3000"]]
        shape "| \\ a |\n|---|\n" /= shape "| a |\n|---|\n" @?= True
    ]

-- | golem-parser ADR 0010.
escapeTests :: TestTree
escapeTests =
  testGroup
    "escaped characters stay in the AST (ADR 0010)"
    [ testCase "an escape is Escaped, and the text around it is not joined to it" $
        paraTexts "\\# 見出しではない \\[ x \\\\\n" @?= [[Escaped '#', Text " 見出しではない ", Escaped '[', Text " x ", Escaped '\\']],
      testCase "\\/ in the base of a ruby, with the span of its two bytes" $ case ast "[ruby: a\\/b|えー]\n" of
        [Paragraph [Located _ (Command _ [] [base, reading])]] -> do
          inl base @?= [Text "a", Escaped '/', Text "b"]
          [(spanStart sp, spanEnd sp) | Located sp (Escaped _) <- base] @?= [(8, 10)]
          inl reading @?= [Text "えー"]
        other -> assertFailure (show other),
      testCase "the name of the command does not matter" $ case paraTexts "[bold: a\\/b]\n" of
        [[Command _ [] [slot]]] -> inl slot @?= [Text "a", Escaped '/', Text "b"]
        other -> assertFailure (show other),
      testCase "\\%% is an escaped % and a text %" $
        paraTexts "a\\%%b\n" @?= [[Text "a", Escaped '%', Text "%b"]],
      testCase "plain escapes read the escaped characters back as text" $ do
        plainParas "\\# 見出しではない \\[ x \\\\\n" @?= [[Text "# 見出しではない [ x \\"]]
        plainParas "a\\%%b\n" @?= [[Text "a%%b"]]
        plainParas "[bold: a\\/b]\n" @?= paraTexts "[bold: a\\/b]\n",
      testCase "plain escapes join the text around them into one span" $ case ast "x\\[y\n" of
        [Paragraph is] -> plainEscapes is @?= [Located (mkSpan fid 0 4) (Text "x[y")]
        other -> assertFailure (show other),
      testCase "escapes become plain text only for the selected characters, in the whole file" $ do
        let (f, _, _) = parseAst fid "\\あ\\/[bold: \\い\\/]\n"
            File _ bs1 = plainEscapesIn (== 'あ') f
            File _ bs2 = plainEscapesIn (== 'い') f
        case map locValue bs1 of
          [Paragraph is] -> take 2 (inl is) @?= [Text "あ", Escaped '/']
          other -> assertFailure (show other)
        case map locValue bs2 of
          [Paragraph [_, _, Located _ (Command _ _ [slot])]] -> inl slot @?= [Text "い", Escaped '/']
          other -> assertFailure (show other)
    ]

tests :: TestTree
tests =
  testGroup
    "CST to AST (ADR 0005)"
    [ whitespaceTests,
      testCase "root ADR 0583 I2: block style and declaration names lower as Symbols" $ do
        let source = "@style-def paragraph :letter based-on=:body\n\n@frame :chapter-quote quote\n\n@master :letter\n\n@separator :rule\n"
            declarations =
              [ (locValue command, [name | Located _ (Positional (ExprArg (Located _ (ESymbol name)))) <- args])
              | BlockCommand command args _ _ <- ast source
              ]
        codes source @?= []
        declarations @?= [("style-def", ["letter"]), ("frame", ["chapter-quote"]), ("master", ["letter"]), ("separator", ["rule"])],
      testCase "root ADR 0603 I1: ##6## in the middle of text is plain text of its own spelling" $
        case ast "令和##6##年\n" of
          [Paragraph [Located sp (Text t)]] -> (t, spanStart sp, spanEnd sp) @?= ("令和##6##年", 0, 14)
          other -> assertFailure (show other),
      testCase "root ADR 0603 I1: styled and malformed ##…## stay text in a code slot, after an escape and in a code block" $ do
        case ast "[code: ##47:tcy##]\n" of
          [Paragraph [Located _ (Command name [] [slot])]] -> do
            locValue name @?= "code"
            inl slot @?= [Text "##47:tcy##"]
          other -> assertFailure (show other)
        paraTexts "前##47:kanji##後 ##12年 ##007##\n" @?= [[Text "前##47:kanji##後 ##12年 ##007##"]]
        plainParas "\\##47:tcy##\n" @?= [[Text "##47:tcy##"]]
        case ast "```\n##47:tcy##\n```\n" of
          [CodeBlock Nothing [] source] -> map locValue source @?= ["##47:tcy##"]
          other -> assertFailure (show other),
      testGroup
        "newlines in a paragraph become SoftBreak (docs/adr ADR 0003)"
        [ testCase "a paragraph" $
            paraTexts "a\nb\n" @?= [[Text "a", SoftBreak, Text "b"]],
          testCase "whitespace before the newline is dropped" $
            paraTexts "a  \nb\n" @?= [[Text "a", SoftBreak, Text "b"]],
          testCase "a prose slot" $ case paraTexts "[note: a\nb]\n" of
            [[Command _ [] [slot]]] -> inl slot @?= [Text "a", SoftBreak, Text "b"]
            other -> assertFailure (show other),
          testCase "Japanese text is not joined by the parser" $
            paraTexts "吾輩は猫である。\n名前はまだ無い。\n" @?= [[Text "吾輩は猫である。", SoftBreak, Text "名前はまだ無い。"]],
          testCase "the body of @verse" $ case ast "@verse\n  A\n  B\n\n  C\n" of
            [BlockCommand n [] Nothing [Located _ (Paragraph p1), Located _ (Paragraph p2)]] -> do
              locValue n @?= "verse"
              inl p1 @?= [Text "A", SoftBreak, Text "B"]
              inl p2 @?= [Text "C"]
            other -> assertFailure (show other)
        ],
      testGroup
        "hard breaks (docs/adr ADR 0016)"
        [ testCase "a backslash at the end of a line" $
            paraTexts "a\\\nb\n" @?= [[Text "a", HardBreak, Text "b"]],
          testCase "spaces and tabs around it are not text; the ideographic space is" $ do
            paraTexts "a  \\\n  b\n" @?= [[Text "a", HardBreak, Text "b"]]
            paraTexts "a\t\\\n\tb\n" @?= [[Text "a", HardBreak, Text "b"]]
            paraTexts "a\\\n\x3000\&b\n" @?= [[Text "a", HardBreak, Text "\x3000\&b"]],
          testCase "an escaped space is not a hard break" $
            plainParas "a\\ \nb\n" @?= [[Text "a ", SoftBreak, Text "b"]],
          testCase "an escaped backslash is not a hard break" $
            plainParas "a\\\\\nb\n" @?= [[Text "a\\", SoftBreak, Text "b"]],
          testCase "a hard break in a prose slot stays in the slot" $ case paraTexts "[note: a\\\nb]\n" of
            [[Command _ [] [slot]]] -> inl slot @?= [Text "a", HardBreak, Text "b"]
            other -> assertFailure (show other),
          testCase "a hard break at the start of a paragraph stays" $
            paraTexts "\\\na\n" @?= [[HardBreak, Text "a"]],
          testCase "the span is from the backslash to the end of the newline" $ case ast "a\\\nb\n" of
            [Paragraph [_, Located sp HardBreak, _]] -> (spanStart sp, spanEnd sp) @?= (1, 3)
            other -> assertFailure (show other)
        ],
      escapeTests,
      testCase "comments vanish, proofreading comments stay" $
        paraTexts "本文。%% 消える %%続き。%%= 校正 %%\n" @?= [[Text "本文。続き。", ProofComment "校正"]],
      testCase "root ADR 0783 I2: the first paragraph of an item ends with its line, before an empty line" $ do
        let ends src = [spanEnd sp | BulletList its <- ast src, Located sp (Paragraph _) : _ <- its]
        ends "- a\n\n  b\n" @?= [4]
        ends "- a\n  b\n  \n\n- c\n" @?= [8, 16],
      testCase "a paragraph of only a comment is dropped" $
        ast "%% メモ %%\n\n本文。\n" @?= [Paragraph [Located (mkSpan fid 14 23) (Text "本文。")]],
      testCase "heading level" $ case ast "## 節の題\n" of
        [Heading 2 is] -> inl is @?= [Text "節の題"]
        other -> assertFailure (show other),
      testCase "operator precedence" $ do
        let lit = Located (mkSpan fid 0 0) . ENat
        exprOf "[= -2 ** 2]\n" @?= EUnary Negate (Located (mkSpan fid 0 0) (EBinary Pow (lit 2) (lit 2)))
        exprOf "[= 1 - 2 - 3]\n" @?= EBinary Sub (Located (mkSpan fid 0 0) (EBinary Sub (lit 1) (lit 2))) (lit 3)
        exprOf "[= 2 ** 3 ** 2]\n" @?= EBinary Pow (lit 2) (Located (mkSpan fid 0 0) (EBinary Pow (lit 3) (lit 2))),
      testCase "literals" $ do
        exprOf "[= 2.675]\n" @?= ERat (2675 % 1000)
        exprOf "[= \"a\\\"b\"]\n" @?= EString "a\"b"
        exprOf "[= nil]\n" @?= ENil,
      -- docs/adr ADR 0101
      testCase "an integer literal is a natural number, a decimal an exact rational" $ do
        exprOf "[= 5]\n" @?= ENat 5
        exprOf "[= 0.1]\n" @?= ERat (1 % 10)
        exprOf "[= 2.50]\n" @?= ERat (5 % 2)
        exprOf "[= 3.0]\n" @?= ERat 3,
      testCase "an exponent is read exactly, and makes a rational (docs/adr ADR 0101)" $ do
        exprOf "[= 15e-1]\n" @?= ERat (3 % 2)
        exprOf "[= 1.5e3]\n" @?= ERat 1500
        exprOf "[= 1e0]\n" @?= ERat 1
        exprOf "[= 2e+2]\n" @?= ERat 200,
      testCase "an upper-case E is no exponent (docs/adr ADR 0101)" $ do
        -- 1 is the literal and E3 is left before the closing bracket: G01017
        let (_, _, ds) = parseAst fid "[= 1E3]\n"
        map diagCode ds @?= [DiagnosticCode "G01017"],
      testCase "commands with arguments and slots" $ case paraTexts "[number-text 10 style=tcy][ruby: 東/京|とう/きょう]\n" of
        [[Command n1 a1 [], Command n2 [] [s1, s2]]] -> do
          locValue n1 @?= "number-text"
          map locValue a1 @?= [Positional (Word "10"), Keyword (Located (mkSpan fid 16 21) "style") (Word "tcy")]
          locValue n2 @?= "ruby"
          (inl s1, inl s2) @?= ([Text "東/京"], [Text "とう/きょう"])
        other -> assertFailure (show other),
      -- the grammar is unchanged; @blank-line is a block command (docs/adr ADR 0046)
      testCase "@blank-line right after a paragraph ends it and is an attribute group of the next" $ do
        let (_, _, ds) = parseAst fid "あ\n@blank-line\nい\n"
        ds @?= []
        case ast "あ\n@blank-line\nい\n" of
          [Paragraph [Located _ (Text "あ")], Attributed [Located _ (BlockCommand (Located _ "blank-line") [] Nothing [])] (Just (Located _ (Paragraph [Located _ (Text "い")])))] -> pure ()
          other -> assertFailure (show other),
      testCase "@blank-line in the middle of a paragraph is no text of it" $
        case ast "あ\nい\n@blank-line 2\nう\n" of
          [Paragraph is, Attributed [Located _ (BlockCommand (Located _ "blank-line") [_] Nothing [])] (Just (Located _ (Paragraph [Located _ (Text "う")])))] ->
            assertBool (show is) (not ("blank-line" `isInfixOf` show (inl is)))
          other -> assertFailure (show other),
      testCase "set and attributed blocks" $ case ast "@set price = 100\n\n@label intro\n@nonumber\n# はじめに\n" of
        [SetVar n _, Attributed cmds (Just (Located _ (Heading 1 _)))] -> do
          locValue n @?= "price"
          length cmds @?= 2
        other -> assertFailure (show other),
      testCase "ADR 0391 I1, I2: only a line-start @set is a declaration" $ do
        case ast "@set x = 3\n\n[= x]\n" of
          [SetVar n _, Paragraph _] -> locValue n @?= "x"
          other -> assertFailure (show other)
        case ast "set x = 3\n\n[= x]\n" of
          [Paragraph _, Paragraph _] -> pure ()
          other -> assertFailure (show other)
        case ast "set x == 3\n" of
          [Paragraph _] -> pure ()
          other -> assertFailure (show other)
        case ast "# set x = 3\n" of
          [Heading 1 _] -> pure ()
          other -> assertFailure (show other),
      testCase "ADR 0391 I1: @set x = \"abc\" then [= x] is a SetVar and no diagnostic" $ do
        case ast "@set x = \"abc\"\n\n[= x]\n" of
          [SetVar n _, Paragraph _] -> locValue n @?= "x"
          other -> assertFailure (show other)
        codes "@set x = \"abc\"\n\n[= x]\n" @?= [],
      testCase "ADR 0391 I1: @set x = without an expression is G01020" $
        codes "@set x =\n" @?= [DiagnosticCode "G01020"],
      testCase "ADR 0391 I2: set x = \"abc\" is a paragraph" $ do
        case ast "set x = \"abc\"\n\n[= x]\n" of
          [Paragraph is, Paragraph _] -> inl is @?= [Text "set x = \"abc\""]
          other -> assertFailure (show other)
        codes "set x = \"abc\"\n\n[= x]\n" @?= [],
      testCase "ADR 0391 I2: set up is easy is a paragraph" $
        case ast "set up is easy\n" of
          [Paragraph is] -> inl is @?= [Text "set up is easy"]
          other -> assertFailure (show other),
      testCase "ADR 0391 I2: set xs = [1, 2] is a paragraph with G01021" $ do
        codes "set xs = [1, 2]\n" @?= [DiagnosticCode "G01021"]
        assertBool "no SetVar" (null [() | SetVar _ _ <- ast "set xs = [1, 2]\n"]),
      testCase "ADR 0391 I2: @set x = 3 in a code block is a line of it" $
        case ast "```\n@set x = 3\n```\n\n[= x]\n" of
          [CodeBlock _ _ ls, Paragraph _] -> map locValue ls @?= ["@set x = 3"]
          other -> assertFailure (show other),
      testCase "ADR 0391 I5: [= @x] is G01020" $
        codes "@set x = 1\n\n[= @x]\n" @?= [DiagnosticCode "G01020"],
      testCase "lists with nesting" $ case ast "- a\n- b\n  - c\n" of
        [BulletList [[Located _ (Paragraph _)], [Located _ (Paragraph _), Located _ (BulletList [_])]]] -> pure ()
        other -> assertFailure (show other),
      testCase "definition list groups" $ case ast "= A\n= B\n  共有。\n=:\n  二つ目。\n" of
        [DefList [DefGroup ts ds]] -> (length ts, length ds) @?= (2, 2)
        other -> assertFailure (show other),
      testCase "table alignments" $ case ast "| a | b | c |\n|:---|:---:|---:|\n| 1 | 2 | 3 |\n" of
        [Table al h [r]] -> (al, length h, length r) @?= ([AlignLeft, AlignCenter, AlignRight], 3, 3)
        other -> assertFailure (show other),
      testCase "code block content" $
        ast "- x\n\n  ```hs\n  a\n    b\n  ```\n" @?= ast "- x\n\n  ```hs\n  a\n    b\n  ```\n",
      testCase "code block in item strips indentation" $ case ast "```hs\na\n  b\n```\n" of
        [CodeBlock l [] c] -> (locValue <$> l, map locValue c) @?= (Just "hs", ["a", "  b"])
        other -> assertFailure (show other),
      -- golem-driver ADR 0023
      testCase "a code block with a language and keyword arguments" $ case ast "```haskell numbers=10 file=\"a.hs\"\nx\n```\n" of
        [CodeBlock l args c] -> do
          (locValue <$> l) @?= Just "haskell"
          [(locValue k, v) | Located _ (Keyword k v) <- args] @?= [("numbers", Word "10"), ("file", StringLit "a.hs")]
          map locValue c @?= ["x"]
        other -> assertFailure (show other),
      testCase "a code block with keyword arguments and no language" $ case ast "``` numbers=true\nx\n```\n" of
        [CodeBlock Nothing [Located _ (Keyword k (Word "true"))] _] -> locValue k @?= "numbers"
        other -> assertFailure (show other),
      testCase "a positional argument after the language is read, for the evaluation to report" $ case ast "```haskell foo\nx\n```\n" of
        [CodeBlock (Just (Located _ "haskell")) [Located _ (Positional (Word "foo"))] _] -> pure ()
        other -> assertFailure (show other),
      testCase "the lines of a code block have the spans of their source lines" $ case [b | Located _ b <- fileBlocks (let (f, _, _) = parseAst fid "```\nab\n  c\n```\n" in f)] of
        [CodeBlock Nothing [] [Located s1 "ab", Located s2 "  c"]] -> (spanStart s1, spanEnd s1, spanStart s2, spanEnd s2) @?= (4, 6, 7, 10)
        other -> assertFailure (show other),
      testCase "figure caption becomes the command body" $ case ast "@figure a.png alt=\"x\"\n  キャプション。\n" of
        [BlockCommand n args Nothing [Located _ (Paragraph _)]] -> (locValue n, length args) @?= ("figure", 2)
        other -> assertFailure (show other),
      testCase "root ADR 0693: a block command can take inline prose and a block body" $
        case ast "@recipe.box \"a: b\": 次の段落は [strong: 校正] の例です。\n  二度目の校正。\n" of
          [BlockCommand n [Located _ (Positional (StringLit "a: b"))] (Just (Located _ prose)) [Located _ (Paragraph body)]] -> do
            locValue n @?= "recipe.box"
            case inl prose of
              [Text "次の段落は ", Command (Located _ "strong") [] [[Located _ (Text "校正")]], Text " の例です。"] -> pure ()
              other -> assertFailure (show other)
            inl body @?= [Text "二度目の校正。"]
          other -> assertFailure (show other),
      testCase "@caption takes the rest of the line: words, escapes and = are positional text" $ do
        let words' src = case ast src of
              [BlockCommand n args Nothing []] | locValue n == "caption" -> Just [v | Located _ (Positional v) <- args]
              _ -> Nothing
        mapM_ (\src -> codes src @?= []) ["@caption 式 a = b の表\n", "@caption 式 a \\= b の表\n", "@caption C:\\\\dir\n", "@caption x=1 の表\n", "@caption \"a b\"\n"]
        words' "@caption x=1 の表\n" @?= Just [Word "x=1", Word "の表"]
        words' "@caption C:\\\\dir\n" @?= Just [Word "C:", Word "\\", Word "dir"]
        words' "@caption \"a b\"\n" @?= Just [StringLit "a b"]
        codes "@caption a [b\n" @?= codes "a [b\n",
      testCase "@toc-title takes the rest of the line as @caption does" $ do
        mapM_ (\src -> codes (src <> "# 題\n") @?= []) ["@toc-title 式 a = b\n", "@toc-title a \\= b\n", "@toc-title C:\\\\dir $HOME\n", "@toc-title x=1 [code: y]\n"]
        case ast "@toc-title x=1 の章\n" of
          [BlockCommand n args Nothing []] -> (locValue n, [v | Located _ (Positional v) <- args]) @?= ("toc-title", [Word "x=1", Word "の章"])
          other -> assertFailure (show other),
      testCase "root ADR 0398 I1: separator line is an independent block" $ do
        shape "前\n---\n後\n" @?= shape "前\n---   \n後\n"
        case ast "前\n---\n後\n" of
          [Paragraph _, Separator "default", Paragraph _] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0398 I2: escaped hyphens and code are not separators" $ do
        case ast "\\---\n```\n---\n```\n" of
          [Paragraph _, CodeBlock {}] -> pure ()
          other -> assertFailure (show other),
      -- golem-parser ADR 0009
      testCase "an expression slot with no expression is an error at the slot" $ do
        let cst = node NFile [ElemToken (Token KText "ab"), ElemNode (node NParagraph [ElemNode (node NExpr [token KExprOpen "[=", token KRBracket "]"])]), token KNewline "\n"]
            other = FileId 3
        case map locValue (fileBlocks (lower other cst)) of
          [Paragraph [Located _ (Expr (Located sp EError))]] -> sp @?= mkSpan other 2 2
          bs -> assertFailure (show bs)
    ]
