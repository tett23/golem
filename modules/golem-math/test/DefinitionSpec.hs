-- | The definitions in a formula, which are for that formula only (root ADR 0884).
module DefinitionSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (MathExpr (..))
import Golem.Math.Syntax
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..))
import Golem.Syntax.Span (FileId (..), SrcSpan (..), mkSpan)
import Test.Tasty
import Test.Tasty.HUnit

-- | The code, the source it points at and the message of each diagnostic.
shown :: Text -> [MathDiag] -> [(Text, Text, Text)]
shown src ds = [(code, slice at, diagMessage d) | d <- map (mathDiagnostic whole) ds, let DiagnosticCode code = diagCode d; at = diagSpan d]
  where
    whole = mkSpan (FileId 0) 0 (BS.length (TE.encodeUtf8 src))
    slice (SrcSpan _ a b) = TE.decodeUtf8Lenient (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))

inline :: Map Text Macro -> Text -> (MathExpr, [(Text, Text, Text)])
inline ms src = let (nodes, ds) = parseMathWithDiags ms src in (nodesToMathExpr nodes, shown src ds)

display :: Map Text Macro -> Text -> ([[MathExpr]], [(Text, Text, Text)])
display ms src = let (Display rows, ds) = parseDisplayWithDiags ms src in (map (map nodesToMathExpr . drCells) rows, shown src ds)

codes :: [(Text, Text, Text)] -> [Text]
codes ds = [code | (code, _, _) <- ds]

-- | The codes in a line and in a display, which are the same.
codesOf :: Text -> IO [Text]
codesOf src = do
  let here = codes (snd (inline Map.empty src))
  codes (snd (display Map.empty src)) @?= here
  pure here

-- | The macros of @[math.macros]@ with one entry.
shared :: Text -> Text -> IO (Map Text Macro)
shared name body = case parseStyleMacros (Map.singleton name body) of
  (ms, []) -> pure ms
  (_, errs) -> assertFailure (show errs)

tests :: TestTree
tests =
  testGroup
    "definitions in a formula (root ADR 0884)"
    [ testCase "root ADR 0884 I3: a definition at the start is taken" $ do
        forM_ ["\\newcommand{\\a}{x}\\a", "\\renewcommand{\\a}{x} \\a", " % a note\n\\newcommand\\a{x}\n\\a", "\\newcommand{\\b}{x}\\newcommand{\\a}{\\b}\\a"] $ \src -> do
          inline Map.empty src @?= inline Map.empty "x"
          display Map.empty src @?= display Map.empty "x"
        inline Map.empty "\\DeclareMathOperator{\\a}{rank}\\a M" @?= inline Map.empty "\\operatorname{rank} M",
      testCase "root ADR 0884 I3: each other definition is one G02829 at its command, without G02802"
        $ forM_
          [ "{\\newcommand{\\a}{x}\\a}",
            "{\\newcommand{\\a}{x}}",
            "\\a + \\newcommand{\\a}{x}",
            "y \\newcommand{\\a}{x}",
            "\\frac{\\newcommand{\\a}{x} \\a}{\\a}",
            "\\left( \\newcommand{\\a}{x}\\a \\right)\\a",
            "\\text{\\newcommand{\\a}{x}}",
            "\\text{$\\newcommand{\\a}{x}\\a$}",
            "\\mathrm{\\newcommand{\\a}{x}\\a}"
          ]
        $ \src -> do
          let expected = [("G02829", "\\newcommand", "数式の中の定義は、式の先頭にだけ書けます: `\\a`")]
          assertEqual (T.unpack src) expected (snd (inline Map.empty src))
          assertEqual (T.unpack src) expected (snd (display Map.empty src)),
      testCase "root ADR 0884 I3: a definition in a cell is one G02829"
        $ forM_
          [ "\\begin{align} \\newcommand{\\a}{x} \\a &= \\a \\\\ \\a &= 1 \\end{align}",
            "\\begin{align} 1 &= \\newcommand{\\a}{x} \\a \\\\ \\a &= 1 \\end{align}",
            "\\begin{align} 1 &= 2 \\\\ \\a &= 1 \\newcommand{\\a}{x} \\end{align}"
          ]
        $ \src -> assertEqual (T.unpack src) ["G02829"] (codes (snd (display Map.empty src))),
      testCase "root ADR 0884 I3: one G02829 for each, also in the body of a macro" $ do
        codesOf "{\\newcommand{\\a}{x}\\newcommand{\\b}{y}}" >>= (@?= ["G02829", "G02829"])
        codesOf "\\newcommand{\\a}{\\newcommand{\\b}{y}x}\\a" >>= (@?= ["G02829"])
        codesOf "\\newcommand{\\a}{x}\\a{\\renewcommand{\\a}{y}}" >>= (@?= ["G02829"])
        codesOf "{\\newcommand}" >>= (@?= ["G02829"]),
      testCase "root ADR 0884 I3: every place of one definition among a call and groups" $
        forM_ [ts | n <- [1 .. 4], ts <- replicateM n ["\\newcommand{\\a}{x}", "\\a ", "{", "}", " "], length (filter (T.isPrefixOf "\\new") ts) == 1] $ \ts -> do
          let atStart = all (== " ") (takeWhile (not . T.isPrefixOf "\\new") ts)
              found = codes (snd (inline Map.empty (T.concat ts)))
          assertEqual (show ts) [() | not atStart] [() | "G02829" <- found]
          assertBool (show ts) ("G02802" `notElem` found),
      testCase "root ADR 0884 I3: a name defined twice is one G02815" $ do
        let twice = "`\\a` は、この式の中で定義済みです"
        forM_ ["\\newcommand{\\a}{x}\\newcommand{\\a}{y}\\a", "\\newcommand{\\a}{x}\\newcommand{\\a}{y}", "\\newcommand{\\a}{x}\\DeclareMathOperator{\\a}{y}\\a"] $ \src -> do
          snd (inline Map.empty src) @?= [("G02815", src, "原稿の数式マクロ定義が不正です: " <> twice)]
          snd (display Map.empty src) @?= [("G02815", src, "原稿の数式マクロ定義が不正です: " <> twice)],
      testCase "root ADR 0884 I3: after a definition that is not one, the next is still at the start" $
        forM_ ["\\newcommand{}{x}", "\\newcommand{ab}{x}", "\\newcommand*{\\b}{x}"] $ \bad ->
          codesOf (bad <> "\\newcommand{\\a}{x}\\a") >>= assertEqual (T.unpack bad) ["G02815"],
      testCase "a definition with a default value, or whose number of arguments is not one digit, is one G02815 with the reason" $ do
        let reason why src = do
              let expected = [("G02815", src, "原稿の数式マクロ定義が不正です: `\\a` " <> why)]
              assertEqual (T.unpack src) expected (snd (inline Map.empty src))
              assertEqual (T.unpack src) expected (snd (display Map.empty src))
        forM_ ["\\newcommand{\\a}[1][x]{y}\\a", "\\renewcommand\\a [2] [{]}] {#1#2} \\a{b}", "\\newcommand{\\a}[1][]{y}"] $
          reason "の引数には既定値を書けません"
        forM_ ["\\newcommand{\\a}[12]{y}\\a", "\\newcommand{\\a}[x]{y}\\a", "\\newcommand{\\a}[]{y}"] $
          reason "の引数の数は [0] から [9] の形で書きます"
        codesOf "{\\newcommand{\\a}[1][x]{y}\\a}" >>= (@?= ["G02829"])
        inline Map.empty "\\newcommand{\\a}{[}\\a" @?= inline Map.empty "[",
      testCase "root ADR 0884 I4: the definitions before \\begin are for every row" $
        display Map.empty "\\newcommand{\\a}[1]{x_{#1}}\n\\begin{align} \\a{1} &= 1 \\\\ \\a{2} &= 2 \\end{align}"
          @?= display Map.empty "\\begin{align} x_{1} &= 1 \\\\ x_{2} &= 2 \\end{align}",
      testCase "root ADR 0884 I4: a macro may use one that is defined after it" $
        inline Map.empty "\\newcommand{\\k}{\\j}\\newcommand{\\j}{1}\\k" @?= inline Map.empty "1",
      testCase "root ADR 0884 I4: the same tree by a definition and by [math.macros], with 0, 1, 2 and 9 arguments"
        $ forM_
          [ (0 :: Int, "\\mathbb{R}", "\\m + 1"),
            (1, "\\lVert #1 \\rVert", "\\m{x + y}"),
            (2, "\\langle #1,#2\\rangle", "\\m{a}{b} \\m cd"),
            (2, "\\frac{#2}{2}", "\\m{a}{b}"),
            (9, "#9#8#7#6#5#4#3#2#1", "\\m abcdefghi j")
          ]
        $ \(count, body, call) -> do
          ms <- shared "m" body
          let (tree, ds) = inline ms call
              definition = "\\newcommand{\\m}" <> (if count == 0 then "" else "[" <> T.pack (show count) <> "]") <> "{" <> body <> "}"
          ds @?= []
          inline Map.empty (definition <> call) @?= (tree, [])
          fst (display Map.empty (definition <> call)) @?= fst (display ms call),
      testCase "root ADR 0884 I4: #0 in [math.macros] is an error" $
        map fst (snd (parseStyleMacros (Map.fromList [("a", "#0"), ("b", "#1 #0"), ("c", "\\#0"), ("d", "#1")]))) @?= ["a", "b"],
      testCase "root ADR 0884 I4: the definition of the formula comes before [math.macros] and the commands" $ do
        ms <- shared "a" "y"
        inline ms "\\newcommand{\\a}{x}\\a" @?= inline Map.empty "x"
        inline ms "\\newcommand{\\pi}{x}\\pi" @?= inline Map.empty "x",
      testCase "root ADR 0884 I6: a formula of definitions alone is one G02830" $ do
        let message = "この式には定義しかありません。定義はほかの式に適用されないので、使う式の先頭か `style.toml` の `[math.macros]` に書きます"
        forM_ ["\\newcommand{\\a}{x}", " \\newcommand{\\a}{x} \n", "\\newcommand{\\a}{x}% a note\n\\DeclareMathOperator{\\b}{y}"] $ \src -> do
          inline Map.empty src @?= (MathSeq [], [("G02830", src, message)])
          snd (display Map.empty src) @?= [("G02830", src, message)]
        forM_ ["", " ", "% a note\n"] $ \src -> codesOf src >>= (@?= [])
        codesOf "\\newcommand{\\a}{x}\\newcommand{}{y}" >>= (@?= ["G02815"])
    ]
