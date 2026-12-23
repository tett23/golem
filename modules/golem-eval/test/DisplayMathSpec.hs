{- | A displayed formula that touches a line of text is a part of its
paragraph, and the theorems the paragraphs make (root ADR 0783).
-}
module DisplayMathSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Eval.Functions
import Golem.Parser.SourceSettings
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Resolve (paraLineBreaks)
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

ctx :: ParagraphSeparator -> EvalContext
ctx separator =
  baseCtx
    { ctxSource = SourceSettings separator,
      ctxStyle = style,
      ctxParaStyles = paraLineBreaks style,
      ctxFunctions = FunctionTable (Map.singleton "functions/f.emet" namespace) False Set.empty
    }
  where
    style =
      either (error . show) id . parseStyle (FileId 9) $
        T.concat
          [ "[paragraph-styles.body]\n",
            "[paragraph-styles.proof]\n",
            "[paragraph-styles.theorem]\n",
            "[paragraph-styles.claim]\n",
            "[paragraph-styles.lead]\nnext-style = \"proof\"\n",
            "[paragraph-styles.verse]\nline-breaks = \"keep\"\n",
            "[theorems.proof]\nname = \"証明\"\nnumbered = false\nqed = true\n",
            "[theorems.theorem]\nname = \"定理\"\nnumbered = true\n",
            "[theorems.claim]\nname = \"主張\"\nnumbered = true\nqed = true\n",
            "[frames.box]\nx = \"0pt\"\ny = \"0pt\"\nwidth = \"36pt\"\nheight = \"24pt\"\n"
          ]
    namespace =
      FunctionNamespace
        Map.empty
        ( Map.fromList
            [ ("two", BlockFunction noParams False False "" (\_ _ _ sp -> Right [Block sp Nothing Nothing (Paragraph Nothing [Text sp t]) | t <- ["a", "b"]])),
              ("proved", BlockFunction noParams False False "" (\_ _ _ sp -> Right [Block sp Nothing Nothing (TheoremBlock "proof" (TheoremHead (Just (TheoremTitle "証明" Nothing)) True) [Text sp "p"])]))
            ]
        )
        Map.empty
        Map.empty

both :: [ParagraphSeparator]
both = [BlankLineSeparated, LineSeparated]

{- | The blocks as text: P for a paragraph and T for a theorem, with the
style after a colon and the parts in brackets, M for a displayed formula, the
label of a block or a formula after #, and the lines broken by /.
-}
shape :: [Block] -> Text
shape = T.unwords . map block
  where
    block b = maybe "" ("#" <>) (blockLabel b) <> body (blockBody b)
    body = \case
      Paragraph st is -> "P" <> maybe "" ((":" <>) . styleRefName) st <> inlines is
      TheoremBlock st _ is -> "T:" <> styleRefName st <> inlines is
      MathBlock f -> "M{" <> mathBlockSource f <> "}"
      Heading _ _ is -> "H" <> inlines is
      BulletList items -> "L(" <> T.intercalate ", " (map (shape . itemBlocks) items) <> ")"
      DefList gs -> "D(" <> T.intercalate ", " [shape d | g <- gs, d <- dgDefs g] <> ")"
      QuoteBlock bs -> "Q(" <> shape bs <> ")"
      BlankLines n -> "B" <> T.pack (show n)
      CodeBlock _ -> "C"
      FigureBlock _ -> "F"
      other -> T.takeWhile (/= ' ') (T.pack (show other))
    inlines is = "[" <> T.concat (map inline is) <> "]"
    inline = \case
      Text _ t -> t
      LineBreak _ -> "/"
      DisplayMath _ l f -> maybe "" ("#" <>) l <> "{" <> mathBlockSource f <> "}"
      _ -> "?"

shapes :: ParagraphSeparator -> Text -> ([Text], Text)
shapes separator source = let (ds, r) = evalSource (ctx separator) source in (map diagCodeText ds, shape (resultBlocks r))

expect :: [ParagraphSeparator] -> Text -> Text -> Assertion
expect separators source expected = forM_ separators $ \s -> shapes s source @?= ([], expected)

-- | A displayed formula of one letter.
m :: Text -> Text
m x = "@math\n```\n" <> x <> "\n```\n"

-- | The warnings of joined theorems: where they are and what is said there, and the related place.
joined :: Text -> [(Text, [Text])]
joined source =
  [ (at (diagSpan d), [at sp | (sp, "この @style と一つの定理になります") <- diagRelated d])
  | separator <- take 1 both,
    d <- fst (evalSource (ctx separator) source),
    diagCodeText d == "G02825"
  ]
  where
    at sp = T.pack (show (1 + T.count "\n" (decodeUpTo (spanStart sp))))
    decodeUpTo n = go n source
    go n t = case T.uncons t of
      Just (c, rest) | n > 0 -> T.cons c (go (n - utf8 c) rest)
      _ -> ""
    utf8 c
      | c < '\x80' = 1
      | c < '\x800' = 2
      | c < '\x10000' = 3
      | otherwise = 4 :: Int

tests :: TestTree
tests =
  testGroup
    "root ADR 0783 displayed formulas in paragraphs"
    [ testCase "root ADR 0783 I1: a formula and the lines of text that touch it are one paragraph" $ do
        expect both ("a\n" <> m "x" <> "b\n") "P[a{x}b]"
        expect both ("a\n" <> m "x") "P[a{x}]"
        expect both (m "x" <> "b\n") "P[{x}b]"
        expect both ("a\n" <> m "x" <> m "y" <> "b\n") "P[a{x}{y}b]"
        expect both ("a\n" <> "@label eq\n" <> m "x" <> "b\n") "P[a#eq{x}b]"
        expect both ("a\n" <> "@math\n@label eq\n```tex\nx\n```\n" <> "b\n") "P[a#eq{x}b]"
        expect both ("a\n" <> m "x" <> "@label t\nb\n") "P[a{x}] #tP[b]"
        expect both ("@label t\na\n" <> m "x" <> "b\n") "#tP[a{x}b]",
      testCase "root ADR 0783 I1: a formula no line of text touches is a block of its own" $ do
        expect both (m "x") "M{x}"
        expect both (m "x" <> m "y") "M{x} M{y}"
        expect both ("# h\n" <> m "x") "H[h] M{x}"
        expect both ("# h\n" <> m "x" <> "b\n") "H[h] P[{x}b]"
        expect both ("> q\n" <> m "x") "Q(P[q]) M{x}",
      testCase "root ADR 0783 I1: an ordinary line break ends a paragraph in the line style only" $ do
        let source = "a\nb\n" <> m "x" <> "c\nd\n"
        expect [LineSeparated] source "P[a] P[b{x}c] P[d]"
        expect [BlankLineSeparated] source "P[ab{x}cd]"
        expect [LineSeparated] ("a\n" <> m "x" <> "b\nc\n" <> m "y" <> "d\n") "P[a{x}b] P[c{y}d]"
        expect [LineSeparated] ("a\n" <> m "x" <> "b\n" <> m "y" <> "d\n") "P[a{x}b{y}d]",
      testCase "root ADR 0783 I1: the same lines in an item, a definition and a quote" $ do
        expect both "- a\n  @math\n  ```\n  x\n  ```\n  b\n" "L(P[a{x}b])"
        expect both "- a\n\n  @math\n  ```\n  x\n  ```\n\n  b\n" "L(P[a] M{x} P[b])"
        -- one paragraph needs no ::: lines
        forM_ both $ \s -> shapes s ("@style proof\n:::\na\n" <> m "x" <> "b\n:::\n") @?= (["G01031"], "T:proof[a{x}b]"),
      testCase "root ADR 0783 I1: @style and @lang before a formula begin a block, and @style takes the whole paragraph" $ do
        expect both ("a\n@style proof\n" <> m "x" <> "b\n") "P[a] T:proof[{x}b]"
        expect both ("a\n@lang en\n" <> m "x" <> "b\n") "P[a] P[{x}b]"
        expect both ("@style proof\na\n" <> m "x" <> "b\n") "T:proof[a{x}b]"
        expect both ("@style proof\n@label eq\n" <> m "x" <> "b\n") "T:proof[#eq{x}b]"
        expect both ("@style lead\na\n\nb\n" <> m "x" <> "c\n") "P:lead[a] T:proof[b{x}c]",
      testCase "root ADR 0783 I1: a style that keeps its lines keeps those of each part" $
        expect [BlankLineSeparated] ("@style verse\na\nb\n" <> m "x" <> "c\nd\n") "P:verse[a/b{x}c/d]",
      testCase "root ADR 0783 I1: a fence that is no displayed formula ends the paragraph" $ do
        expect both "a\n```\nx\n```\nb\n" "P[a] C P[b]"
        expect both "a\n@math\n```tikz alt=\"d\"\n\\draw (0,0) -- (1,1);\n```\nb\n" "P[a] F P[b]",
      testCase "root ADR 0783 I1: the span of the paragraph covers its parts, and each formula keeps its own" $ do
        let source = "aa\n" <> m "x" <> "bb\n"
            spans = [(spanStart (blockSpan b), spanEnd (blockSpan b), [(spanStart s, spanEnd s) | DisplayMath s _ _ <- is]) | b <- resultBlocks (evalResult (ctx LineSeparated) source), Paragraph _ is <- [blockBody b]]
        spans @?= [(0, 21, [(9, 19)])],
      testCase "root ADR 0783 I1: a paragraph of an unknown style is reported once" $ do
        let c = (ctx BlankLineSeparated) {ctxStyle = ctxStyle baseCtx, ctxParaStyles = Map.empty}
        map diagCodeText (fst (evalSource c ("@style none\na\n" <> m "x" <> "b\n"))) @?= ["G02047"],
      testCase "root ADR 0783 I2: an empty line parts a formula from the text" $ do
        expect both ("a\n\n" <> m "x" <> "\nb\n") "P[a] M{x} P[b]"
        expect both ("a\n" <> m "x" <> "\nb\n") "P[a{x}] P[b]"
        expect both ("a\n\n" <> m "x" <> "b\n") "P[a] P[{x}b]",
      testCase "root ADR 0783 I3: lines of one are the same in both styles" $
        forM_ ["a\n" <> m "x" <> "b\n", "a\n\n" <> m "x" <> "b\n", m "x" <> "b\n" <> m "y"] $ \source ->
          resultBodies (evalResult (ctx LineSeparated) source) @?= resultBodies (evalResult (ctx BlankLineSeparated) source),
      testCase "root ADR 0783 I4: a formula in a note, a frame and a content is as before" $ do
        fst (shapes BlankLineSeparated "a[note n]\n\n@note n\n:::\nb\n@math\n```\nx\n```\n:::\n") @?= ["G02141"]
        fst (shapes BlankLineSeparated "@frame box\n:::\na\n@math\n```\nx\n```\n:::\n") @?= ["G02256"],
      testCase "root ADR 0783 I8: a list, a quote and a definition list hold no theorem" $ do
        expect both "@style theorem\n- a\n- b\n" "L(P:theorem[a], P:theorem[b])"
        expect both "- a\n\n  @style proof\n  b\n" "L(P[a] P:proof[b])"
        expect both "@style proof\n:::\na\n\n- b\n\n> c\n:::\n" "T:proof[a] L(P:proof[b]) Q(P:proof[c])"
        expect both "@style proof\n= t\n  d\n" "D(P:proof[d])",
      testCase "root ADR 0783 I15: a warning at each @style but the first of one theorem" $ do
        joined "@style proof\na\n\n@style proof\nb\n" @?= [("4", ["1"])]
        joined "@style proof\na\n\n@style proof\nb\n\n@style proof\nc\n" @?= [("4", ["1"]), ("7", ["1"])]
        joined "@style proof\na\n\n@blank-line 0\n\n@style proof\nb\n" @?= [("6", ["1"])]
        joined ("@style proof\na\n\n" <> m "x" <> "\n@style proof\nb\n") @?= [("9", ["1"])]
        joined "@lang en\n:::\n@style proof\na\n\n@style proof\nb\n:::\n" @?= [("6", ["3"])]
        joined "@style lead\nz\n\na\n" @?= []
        joined "@style proof next-style=proof\na\n\nb\n\n@style proof\nc\n" @?= [("6", ["1"])],
      testCase "root ADR 0783 I15: no warning for theorems that are apart, of one @style, or without qed" $
        forM_
          [ "@style proof\na\n\n@blank-line\n\n@style proof\nb\n",
            "@style proof\na\n\nb\n\n@style proof\nc\n",
            "@style proof\na\n\n- b\n\n@style proof\nc\n",
            "@style proof\na\n\n@style claim\nb\n",
            "@style theorem\na\n\n@style theorem\nb\n",
            "@style proof\n:::\na\n\n@style proof\nb\n:::\n",
            "- a\n\n  @style proof\n  b\n\n  @style proof\n  c\n",
            "@import functions/f.emet * as f\n\n@f.proved\n\n@style proof\nb\n",
            "@import functions/f.emet * as f\n\n@style proof\n:::\n@f.two\n:::\n"
          ]
          (\source -> (source, joined source) @?= (source, [])),
      testCase "root ADR 0783 I15: the message names the style, as a warning in every profile" $
        [(diagSeverity d, diagMessage d) | d <- fst (evalSource (ctx BlankLineSeparated) "@style proof\na\n\n@style proof\nb\n")]
          @?= [(Warning, "前の @style proof と一つの定理になるので、頭書きが出ません。別の定理なら前に @blank-line を書き、続きなら一つの @style の ::: に入れます")]
    ]
