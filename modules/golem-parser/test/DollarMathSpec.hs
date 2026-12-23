-- | The formulas between the delimiters that a plugin declares (root ADR 0785).
module DollarMathSpec (tests) where

import Control.Monad (forM_)
import Data.List (isInfixOf)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Parser
import Golem.Parser.AST
import Golem.Parser.CST (render)
import Golem.Syntax
import Hedgehog (forAll, property, withTests, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import MathSpec (alone, formulasWith, foundWith, holds, places, unevenPair, upTo)
import ParserSpec (fragment)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

declaring :: [MathDelimiter] -> ParserOptions
declaring = ParserOptions . Set.fromList

dollar, display, both :: ParserOptions
dollar = declaring [DollarInline]
display = declaring [DollarDisplay]
both = declaring [DollarInline, DollarDisplay]

-- | The four sets of delimiters.
every :: [ParserOptions]
every = [noDelimiters, dollar, display, both]

codes :: ParserOptions -> Text -> [Text]
codes opts src = [code | (code, _, _) <- foundWith opts src]

blocks :: ParserOptions -> Text -> [Block]
blocks opts src = case parseAstWith opts (FileId 0) src of
  (File _ bs, _, _) -> map locValue bs

-- | The inlines of the one paragraph of a source.
paragraph :: ParserOptions -> Text -> [Inline]
paragraph opts src = case blocks opts src of
  [Paragraph is] -> map locValue is
  other -> error (show other)

-- | The text of a paragraph without a command.
plain :: ParserOptions -> Text -> Text
plain opts src = T.concat (concatMap text (paragraph opts src))
  where
    text = \case
      Text t -> [t]
      Escaped c -> [T.singleton c]
      _ -> []

-- | The displayed formulas of a source: the attributes before each but @math, and its lines.
displays :: ParserOptions -> Text -> [([Text], [Text])]
displays opts src =
  [ ([name | BlockCommand (Located _ name) _ _ _ <- map locValue commands, name /= "math"], map locValue ls)
  | Attributed commands (Just (Located _ (CodeBlock Nothing [] ls))) <- blocks opts src,
    or [name == "math" | BlockCommand (Located _ name) _ _ _ <- map locValue commands]
  ]

-- | The sources of up to five characters but $ and spaces that do not end in a backslash.
short :: [String]
short = [s | s <- upTo 5 "a()[]|\\", last s /= '\\']

between :: Text -> Text
between s = "$" <> s <> "$"

place :: Text -> Text -> Text
place = T.replace "{}"

tests :: TestTree
tests =
  testGroup
    "formulas between declared delimiters (root ADR 0785)"
    [ testProperty "root ADR 0785 I1: without a delimiter $ is a character like any other" $ withTests 1000 $ property $ do
        src <- forAll (T.concat <$> Gen.list (Range.linear 0 20) fragment)
        let other = T.replace "$" "~"
            (ast, cst, ds) = parseAst (FileId 0) src
            (ast', cst', ds') = parseAst (FileId 0) (other src)
        other (T.pack (show (ast, cst, ds))) === T.pack (show (ast', cst', ds')),
      testCase "root ADR 0785 I1: without a delimiter $x$ is text" $
        forM_ ["$x$\n", "$$x$$\n", "$$\nx\n$$\n", "値 $5\n"] $ \src -> do
          codes noDelimiters src @?= []
          formulasWith noDelimiters src @?= []
          displays noDelimiters src @?= [],
      testCase "root ADR 0785 I2: a formula between $ is that of [math: ...]" $
        forM_ [dollar, both] $ \opts ->
          holds [T.pack s | s <- short, alone s == (0, 0), not (unevenPair s)] $ \s ->
            null (codes opts (between s)) && paragraph opts (between s) == paragraph opts ("[math: " <> s <> "]"),
      testCase "root ADR 0785 I2: the spaces and the lines around are read as in [math: ...]" $
        forM_ ["K[X]", "\\sqrt[3]{x}", " x ", "a\\ ", "a\nb", "\n a\n b \n", "a\\\\ b", "a\\\\  "] $ \s -> do
          codes dollar (between s <> "\n") @?= []
          paragraph dollar (between s <> "\n") @?= paragraph dollar ("[math: " <> s <> "]\n"),
      testCase "root ADR 0785 I3: every bracket, |, and %% is a character of the formula" $
        holds (map T.pack short <> ["a%%b", "%%", "[0,1)", "(0,1]", "a]b", "%%[|"]) $ \s ->
          and [null (codes dollar (between s)) && paragraph dollar (between s) == [MathInline s]],
      testCase "root ADR 0785 I3: a formula is the same in every place" $
        forM_ [p | p <- places, not ("[code:" `T.isInfixOf` p)] $ \p ->
          forM_ ["x", "|x|", "a]b", "[0,1)", "a%%b", "\\$5"] $ \s -> do
            assertEqual (show (p, s)) [] (codes dollar (place (between s) p))
            assertEqual (show (p, s)) [s] (formulasWith dollar (place (between s) p)),
      testCase "root ADR 0785 I3: a formula splits neither a cell nor a slot" $ do
        codes dollar "| $|x|$ | b |\n|---|---|\n| c | d |\n" @?= []
        case blocks dollar "[strong: $a]b$]\n" of
          [Paragraph [Located _ c@(Command {})]] -> assertBool (show c) ("MathInline \"a]b\"" `isInfixOf` show c)
          other -> assertFailure (show other),
      testCase "root ADR 0785 I3: the brackets of $ say nothing of a bare ] after it" $ do
        [c | c <- codes dollar "$[a$ と ]\n", c == "G02822"] @?= []
        [c | c <- codes dollar "[math: a] と $x$ ]\n", c == "G02822"] @?= ["G02822"],
      testCase "root ADR 0785 I3: a formula of nothing is G02801 at its two $" $ do
        foundWith dollar "a $$ b\n" @?= [("G02801", 2, 4)]
        foundWith dollar "a $ $ b\n" @?= [("G02801", 2, 5)]
        foundWith dollar "$$\n" @?= [("G02801", 0, 2)]
        foundWith both "a $$ b\n" @?= [("G02801", 2, 4)]
        foundWith both "$$x$$ の後\n" @?= [("G02801", 0, 2), ("G02801", 3, 5)]
        codes display "a $$ b\n" @?= []
        plain display "a $$ b\n" @?= "a $$ b",
      testCase "root ADR 0785 I3: a drawing in the text is G02823" $
        codes dollar "$\\begin{tikzpicture}\\end{tikzpicture}$\n" @?= ["G02823"],
      testCase "root ADR 0785 I4: \\$ is the character" $ do
        codes dollar "\\$5 と $x$\n" @?= []
        plain dollar "\\$5 と $x$\n" @?= "$5 と "
        formulasWith dollar "\\$5 と $x$\n" @?= ["x"]
        codes dollar "\\$5 と \\$6\n" @?= []
        formulasWith dollar "\\$5 と \\$6\n" @?= [],
      testCase "root ADR 0785 I4: \\$ in a formula is in its TeX" $
        paragraph dollar "$\\$5$\n" @?= [MathInline "\\$5"],
      testCase "root ADR 0785 I5: a $ that does not close is one error and a character" $ do
        foundWith dollar "値 $5\n" @?= [("G02800", 4, 5)]
        plain dollar "値 $5\n" @?= "値 $5"
        codes dollar "$a\n\nb$\n" @?= ["G02800", "G02800"]
        codes dollar "$" @?= ["G02800"]
        codes dollar "$a\\$ [strong: b]\n" @?= ["G02800"]
        plain dollar "$a\\$ [strong: b]\n" @?= "$a$ ",
      testCase "root ADR 0785 I5: a $ that does not close is one error in every place" $
        forM_ [p | p <- places, not ("[code:" `T.isInfixOf` p)] $ \p ->
          assertEqual (show p) ["G02800"] (codes dollar (place "$x" p)),
      testCase "root ADR 0785 I6: $ is a character in code, [math: ...], strings and code blocks" $
        forM_ [dollar, both] $ \opts ->
          forM_
            [ ("[code: $TAG と $x$]\n", []),
              ("[code: [strong: $x$] $]\n", []),
              ("[strong: [code: $x]]\n", []),
              ("[note id=\"$x\": y]\n", []),
              ("[ruby $よみ$: 字]\n", []),
              ("```\n$x\n$$\n```\n", []),
              ("```sh a=\"$x\"\n$x\n```\n", []),
              ("[math: \\text{$x$}]\n", ["\\text{$x$}"]),
              ("%% $x\n", []),
              ("[= \"$x\"]\n", [])
            ]
            $ \(src, formulas) -> do
              assertEqual (show src) [] [c | c <- codes opts src, "G028" `T.isPrefixOf` c]
              assertEqual (show src) formulas (formulasWith opts src)
              assertEqual (show src) [] (displays opts src),
      testCase "root ADR 0785 I7: the two forms of $$ are the fence after @math" $
        forM_ [display, both] $ \opts -> do
          forM_ ["$$\nx\n$$\n", "$$x$$\n", "$$x$$  \n", "$$ \nx\n$$", "  $$x$$\n", "  $$\n  x\n  $$\n"] $ \src -> do
            assertEqual (show src) [] (codes opts src)
            assertEqual (show src) [([], ["x"])] [(as, map T.strip ls) | (as, ls) <- displays opts src]
          displays opts "$$\na\n  b\n$$\n" @?= [([], ["a", "  b"])]
          displays opts "  $$\n  a\n    b\n  $$\n" @?= [([], ["a", "  b"])]
          -- deeper than the text, in a list and in a paragraph: the number of the blocks of the file
          forM_ [("- 項目\n    $$x$$\n", 1), ("- 項目\n\n    $$\n    x\n    $$\n", 1), ("@def:\n     $$x$$\n", 1), ("文\n  $$x$$\n文\n", 3), ("@label a\n:::\n  $$x$$\n:::\n", 1)] $ \(src, count) -> do
            assertEqual (show src) [] (codes opts src)
            assertEqual (show src) (count :: Int) (length (blocks opts src))
            let shown = T.pack (show (blocks opts src))
            assertEqual (show src) (1, True) (T.count "CodeBlock Nothing" shown, "\"x\"" `T.isInfixOf` shown)
          codes display "  x\n" @?= ["G01011"]
          -- the two $$ have the same indentation; the wrong indentation takes the lines after it
          codes display "  $$\n  x\n$$\n" @?= ["G02800", "G01011"]
          displays opts "$$\n$a$ $$ b\n$$\n" @?= [([], ["$a$ $$ b"])]
          displays opts "$$\n$$\n" @?= displays opts "@math\n```\n```\n"
          displays opts "@label eq\n$$x$$\n" @?= [(["label"], ["x"])]
          displays opts "@label eq\n$$\nx\n$$\n" @?= [(["label"], ["x"])],
      testCase "root ADR 0785 I7: $$ is read where a fence is"
        $ forM_
          [ ("- 項目\n\n  {}\n", "  "),
            ("@def:\n  {}\n", "  "),
            ("@label a\n:::\n{}\n:::\n", ""),
            ("前の文\n{}\n後の文\n", "")
          ]
        $ \(p, indentation) -> do
          let written ls = T.replace "{}" (T.intercalate ("\n" <> indentation) ls) p
              shape src = codes both src <> [T.pack (show (length (T.breakOnAll "CodeBlock Nothing" (shown src))))]
              shown src = let (file, _, _) = parseAstWith both (FileId 0) src in T.pack (show file)
          assertEqual (show p) (shape (written ["@math", "```", "x", "```"])) (shape (written ["$$", "x", "$$"]))
          assertEqual (show p) (shape (written ["@math", "```", "x", "```"])) (shape (written ["$$x$$"])),
      testCase "root ADR 0785 I7: a $$ line that does not close is one error and a paragraph" $
        forM_ [display, both] $ \opts -> do
          foundWith opts "$$\n\nx\n" @?= [("G02800", 0, 2)]
          foundWith opts "前\n\n$$\nx\n" @?= [("G02800", 5, 7)]
          foundWith opts "$$" @?= [("G02800", 0, 2)]
          blocks opts "$$\n\nx\n" @?= blocks noDelimiters "$$\n\nx\n"
          [() | Paragraph _ <- blocks opts "$$\nx\n"] @?= [(), ()],
      testCase "root ADR 0785 I7: $$ of nothing on one line is G02801" $ do
        foundWith display "$$ $$\n" @?= [("G02801", 0, 5)]
        foundWith both "$$$$\n" @?= [("G02801", 0, 4)],
      testCase "root ADR 0785: with $$ alone $x$ is text" $ do
        codes display "$x$ と $5\n" @?= []
        plain display "$x$ と $5\n" @?= "$x$ と $5",
      testProperty "root ADR 0785: every set of delimiters keeps the source" $ withTests 1000 $ property $ do
        src <- forAll (T.concat <$> Gen.list (Range.linear 0 20) fragment)
        opts <- forAll (Gen.element every)
        render (fst (parseWith opts (FileId 0) src)) === src
    ]
