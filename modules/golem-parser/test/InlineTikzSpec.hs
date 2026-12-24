-- | The pictures of TikZ in the text, [math alt="…": …] (root ADR 0786).
module InlineTikzSpec (tests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser
import Golem.Parser.AST
import Golem.Syntax
import MathSpec (foundWith, places)
import Test.Tasty
import Test.Tasty.HUnit

-- | What is in the one paragraph of a source.
paragraph :: Text -> [Inline]
paragraph src = case parseAst (FileId 0) src of
  (File _ [Located _ (Paragraph is)], _, _) -> map locValue is
  other -> error (show other)

codesOf :: Text -> [Text]
codesOf src = [code | (code, _, _) <- foundWith noDelimiters src]

-- | The alternate text, the lines of the body and the options of a picture alone in its paragraph.
picture :: Text -> Maybe (Maybe Text, [Text], Maybe Text)
picture src = case paragraph (src <> "\n") of
  [TikzInline alt body options] -> Just (alt, map locValue body, locValue <$> options)
  _ -> Nothing

-- | The text of a source at a span.
at :: Text -> SrcSpan -> Text
at src sp = TE.decodeUtf8 (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 src)))

tests :: TestTree
tests =
  testGroup
    "pictures of TikZ in the text (root ADR 0786)"
    [ testCase "root ADR 0786 I3: a picture is one of the four forms"
        $ forM_
          [ ("\\tikz[baseline=-0.5ex]{\\draw[->] (0,0) -- (0.5,0);}", ["\\draw[->] (0,0) -- (0.5,0);"], Just "baseline=-0.5ex"),
            ("\\tikz{}", [""], Nothing),
            ("\\tikz []\n{ x }", [" x "], Just ""),
            ("\\tikz{a{b}\\}c}", ["a{b}\\}c"], Nothing),
            ("\\tikz \\fill (0,0) circle (1.5pt);", ["\\fill (0,0) circle (1.5pt);"], Nothing),
            ("\\tikz[red]\\fill (0,0) circle (1.5pt);", ["\\fill (0,0) circle (1.5pt);"], Just "red"),
            ("\\tikz \\node[label={a;b}] at (0;0) {a\\;b;} \\;;", ["\\node[label={a;b}] at (0;0) {a\\;b;} \\;;"], Nothing),
            ("\\begin{tikzpicture}[scale=0.3]\\draw (0,0) rectangle (1,1);\\end{tikzpicture}", ["\\draw (0,0) rectangle (1,1);"], Just "scale=0.3"),
            ("\\begin{tikzpicture}\n\\draw (0,0);\n\\end{tikzpicture}", ["", "\\draw (0,0);", ""], Nothing),
            ("\\begin{tikzcd} A \\arrow[r, \"f\"] & B \\end{tikzcd}", ["\\begin{tikzcd} A \\arrow[r, \"f\"] & B \\end{tikzcd}"], Nothing),
            ("\\begin{tikzcd}[sep=small] A \\end{tikzcd}", ["\\begin{tikzcd}[sep=small] A \\end{tikzcd}"], Nothing),
            -- a comment ends at its line, as TikZ reads it
            ("\\tikz{a % }\nb}", ["a % }", "b"], Nothing),
            ("\\tikz \\draw (0,0) % ;\n-- (1,0);", ["\\draw (0,0) % ;", "-- (1,0);"], Nothing)
          ]
        $ \(tex, body, options) -> do
          let src = "[math alt=\"a\": " <> tex <> "]"
          (src, codesOf src, picture src) @?= (src, [], Just (Just "a", body, options)),
      testCase "root ADR 0786 I2: the body and the options are the same in \\tikz and tikzpicture" $
        forM_ ["", " ", "\\draw (0,0) -- (1,0);", "\n\\draw[->] (0,0);\n% }\n", "{\\node {$x$};}"] $ \body ->
          forM_ ["", "[]", "[scale=2, baseline=(X.base)]", "[a={[b]}]"] $ \o ->
            case (picture ("[math alt=\"a\": \\tikz" <> o <> "{" <> body <> "}]"), picture ("[math alt=\"a\": \\begin{tikzpicture}" <> o <> body <> "\\end{tikzpicture}]")) of
              (Just one, Just other) -> one @?= other
              other -> assertFailure (show (body, o, other)),
      testCase "root ADR 0786 I3: the alternate text is a string literal" $ do
        let altOf src = (\(alt, _, _) -> alt) <$> picture src
        altOf "[math alt=\"a \\\"b\\\"\": \\tikz{}]" @?= Just (Just "a \"b\"")
        altOf "[math \t alt=\"\" : \\tikz{}]" @?= Just (Just "")
        altOf "[math: \\tikz{}]" @?= Just Nothing,
      testCase "root ADR 0786 I3, I4: what is no picture is one error"
        $ forM_
          [ ("[math alt=\"a\": x + \\tikz \\draw (0,0);]", "G02823"),
            ("[math alt=\"a\": \\tikz \\draw (0,0); \\tikz \\draw (1,0);]", "G02823"),
            ("[math alt=\"a\": \\tikz{} + x]", "G02823"),
            ("[math: x \\begin{tikzcd} A \\end{tikzcd}]", "G02823"),
            ("[math alt=\"a\": \\begin{tikzcd} A \\end{tikzcd}x]", "G02823"),
            ("[math alt=\"a\": \\begin{tikzpicture}\\end{tikzpicture}x]", "G02823"),
            ("[math alt=\"a\": \\tikz{}x]", "G02823"),
            ("[math alt=\"a\": \\tikz \\draw (0,0)]", "G08810"),
            ("[math alt=\"a\": \\tikz]", "G08810"),
            ("[math: \\tikz]", "G08810"),
            ("[math alt=\"a\": \\tikz{\\draw (0,0);]", "G08810"),
            ("[math alt=\"a\": \\begin{tikzpicture}\\draw (0,0);]", "G08810"),
            ("[math alt=\"a\": \\begin{tikzcd} A \\end{tikzpicture}]", "G08810"),
            ("[math alt=\"a\":]", "G02801"),
            ("[math alt=\"a\": ]", "G02801"),
            -- the brackets come first
            ("[math alt=\"a\": \\tikz{\\node {$[0,1)$};}]", "G02822")
          ]
        $ \(src, code) -> do
          (src, codesOf (src <> "\n")) @?= (src, [code])
          (src, paragraph (src <> "\n")) @?= (src, [ErrorInline]),
      testCase "root ADR 0786 I3: the message of a picture beside something else" $ do
        let (_, _, ds) = parseAst (FileId 0) "[math alt=\"a\": x + \\tikz{}]\n"
        map diagMessage ds @?= ["TikZ の図は式やほかの図と混ぜて書けません。[math alt=\"…\": 図] に図を一つだけ書きます"],
      testCase "root ADR 0786 I3: \\tikz before a letter is no picture" $
        paragraph "[math: \\tikzset{a}]\n" @?= [MathInline "\\tikzset{a}"],
      testCase "root ADR 0786 I4: a formula with alt is a command, not a formula" $
        case paragraph "[math alt=\"x\": x^2]\n" of
          [Command (Located _ "math") [Located _ (Keyword (Located _ "alt") (StringLit "x"))] [[Located _ (MathInline "x^2")]]] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0786 I3: other arguments make no formula" $
        forM_ ["[math alt=\"a\"]", "[math alt=a: \\tikz{}]", "[math alt=\"a\" x=\"b\": \\tikz{}]", "[math alt=\"a\" alt=\"b\": \\tikz{}]", "[math x=\"b\": \\tikz{}]"] $ \src ->
          case paragraph (src <> "\n") of
            [Command (Located _ "math") (_ : _) _] -> codesOf src @?= []
            other -> assertFailure (show (src, other)),
      testCase "root ADR 0786 C2: [math alt=\"…\": in a formula is an error" $ do
        foundWith noDelimiters "[math: [0,1)] と [math alt=\"b\": (0,1]]\n" @?= [("G02822", 0, 39)]
        codesOf "[math: [math alt=\"a\": x]]\n" @?= ["G02822"]
        codesOf "[math: [math alt=a: x]]\n" @?= [],
      testCase "root ADR 0786 I3: a picture is the same in every place" $
        -- the quotes in the text of caption= are written \" (root ADR 0787 I3)
        forM_ [p | p <- places, not ("caption=" `T.isInfixOf` p)] $ \place -> do
          let src = T.replace "{}" "[math alt=\"a|b\": \\tikz[x=1]{|;\"}]" place
              (file, _, ds) = parseAst (FileId 0) src
          (src, map diagCode ds) @?= (src, [])
          assertBool (show file) ("TikzInline (Just \"a|b\")" `T.isInfixOf` T.pack (show file)),
      testCase "root ADR 0786 I12: the lines and the options are where they are written"
        $ forM_
          [ "あ[math alt=\"図\": \\tikz[あ=1] {一\n二三}] 後\n",
            "> あ[math alt=\"図\": \\begin{tikzpicture}[あ=1]一\n> 二三\\end{tikzpicture}]\n",
            "- あ[math alt=\"図\": \\tikz[あ=1]{一\r\n  二三}]\r\n"
          ]
        $ \src -> case parseAst (FileId 0) src of
          (file, _, []) -> case located file of
            Just (body, options) -> do
              map locValue body @?= ["一", "二三"]
              map (at src . locSpan) body @?= ["一", "二三"]
              fmap (at src . locSpan) options @?= Just "あ=1"
            Nothing -> assertFailure (show file)
          (_, _, ds) -> assertFailure (show ds),
      testCase "root ADR 0786: a picture between two $ is G02823" $ do
        let dollars = ParserOptions (Set.fromList [DollarInline, DollarDisplay])
        [code | (code, _, _) <- foundWith dollars "前 $\\tikz{\\draw (0,0);}$ 後\n"] @?= ["G02823"]
        [code | (code, _, _) <- foundWith dollars "[math alt=\"a\": \\tikz{\\node {$x$};}]\n"] @?= []
    ]
  where
    located (File _ bs) = case concatMap inBlock bs of
      x : _ -> Just x
      [] -> Nothing
    inBlock (Located _ b) = case b of
      Paragraph is -> [(body, options) | Located _ (TikzInline _ body options) <- is]
      Quoted bs -> concatMap inBlock bs
      BulletList items -> concatMap (concatMap inBlock) items
      _ -> []
