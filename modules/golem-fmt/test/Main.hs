module Main (main) where

import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Fmt
import Golem.Parser (MathDelimiter (..), ParserOptions (..), noDelimiters, parse)
import Golem.Syntax
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import MigrateSpec (migrateTests, oldNotations)
import Peg.Grammar qualified as Grammar
import Peg.Grammar.Parser (parseGrammar)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

main :: IO ()
main = defaultMain (testGroup "golem-fmt" [tests, migrateTests])

-- | A source of no project.
format' :: Text -> FormatResult
format' = format noDelimiters

astFingerprintWith :: (Char -> Bool) -> Text -> Text
astFingerprintWith = astFingerprint noDelimiters

-- The alternatives come from the grammar used by the parser, not a second
-- handwritten list of accepted heading marks (Golem ADR 0310).
grammarHeadings :: IO [Text]
grammarHeadings = do
  source <- TIO.readFile "../golem-parser/grammar/Golem.hpeg"
  grammar <- either (fail . show) pure (parseGrammar source)
  let hashRules = [rule | rule <- Grammar.grammarRules grammar, Grammar.ruleName rule == "HashMark"]
  case hashRules of
    [rule] -> mapM headingLiteral (Grammar.ruleAlts rule)
    _ -> fail ("HashMark: expected one rule, found " <> show (length hashRules))
  where
    headingLiteral alt = case Grammar.altItems alt of
      [item] -> case Grammar.itemExpr item of
        Grammar.ELit literal _ -> pure literal
        expression -> fail ("HashMark: unsupported expression " <> show expression)
      items -> fail ("HashMark: unsupported alternative " <> show items)

grammarRoundTrips :: TestTree
grammarRoundTrips =
  testGroup
    "Golem ADR 0310"
    [ testCase "G1: generated manuscripts retain syntax (root ADR 0495 I3)" $ do
        marks <- grammarHeadings
        let letters = ["a", "漢", "😀"]
            manuscripts =
              ""
                : [mark <> " " <> letter <> "\n" | mark <- marks, letter <- letters]
                ++ [a <> "\n\n" <> b | a <- letters, b <- letters]
        mapM_
          ( \source -> case format' source of
              Formatted result -> do
                assertEqual ("source: " <> show source) [] (snd (parse (FileId 0) source))
                assertEqual ("source: " <> show source) (astFingerprintWith (const False) source) (astFingerprintWith (const False) result)
              Unformattable diagnostics -> assertFailure ("source: " <> show source <> ": " <> show diagnostics)
          )
          manuscripts,
      testCase "G2: generated manuscripts format idempotently" $ do
        marks <- grammarHeadings
        let letters = ["a", "漢", "😀"]
            manuscripts =
              ""
                : [mark <> " " <> letter <> "\n" | mark <- marks, letter <- letters]
                ++ [a <> "\n\n" <> b | a <- letters, b <- letters]
        mapM_
          ( \source -> case format' source of
              Formatted once -> case format' once of
                Formatted twice -> assertEqual ("source: " <> show source) once twice
                Unformattable diagnostics -> assertFailure ("source: " <> show source <> ": " <> show diagnostics)
              Unformattable diagnostics -> assertFailure ("source: " <> show source <> ": " <> show diagnostics)
          )
          manuscripts,
      testCase "G3: a seventh hash starts G01012 at its generated UTF-8 offset" $ do
        let prefixes = ["", "a\n\n", "漢\n\n", "😀\n\n"]
        mapM_
          ( \prefix -> do
              let source = prefix <> "####### a\n"
                  offset = BS.length (TE.encodeUtf8 prefix) + 6
                  positions = [spanStart (diagSpan issue) | issue <- snd (parse (FileId 0) source), diagCode issue == DiagnosticCode "G01012"]
              assertEqual ("source: " <> show source) [offset] positions
          )
          prefixes
    ]

spaces :: Gen Text
spaces = Gen.element ["", " ", "  ", "   "]

word :: Gen Text
word = Gen.element ["語", "word", "漢字", "\\a", "\\[", "x", "日本語の文", "a##36##", "\\##1##"]

inline :: Gen Text
inline =
  Gen.choice
    [ T.unwords <$> Gen.list (Range.linear 1 3) word,
      (\s1 w s2 -> "[strong" <> s1 <> ":" <> s2 <> w <> "]") <$> spaces <*> word <*> spaces,
      (\s1 s2 s3 a b -> "[ruby" <> s1 <> "漢字" <> s2 <> ":" <> s3 <> a <> "|" <> s3 <> b <> "]") <$> Gen.element [" ", "  "] <*> spaces <*> spaces <*> word <*> word,
      (\s -> "[=" <> s <> "1 + 2" <> s <> "]") <$> spaces
    ]

line :: Gen Text
line = ((<>) . T.concat <$> Gen.list (Range.linear 1 3) inline) <*> spaces

-- | Lines joined by newlines, some of them hard breaks (docs/adr ADR 0016).
paragraphLines :: Text -> Gen Text
paragraphLines indent = do
  ls <- Gen.list (Range.linear 1 3) line
  ends <- Gen.list (Range.singleton (length ls - 1)) (Gen.element ["\n", "\\\n", " \\\n"])
  pure (T.concat (zipWith (\l e -> l <> e <> indent) ls ends) <> last ls)

block :: Gen Text
block =
  Gen.choice
    [ paragraphLines "",
      ("- " <>) <$> paragraphLines "  ",
      (\l s -> "# " <> l <> s) <$> line <*> spaces,
      (\items -> T.intercalate "\n" ["- " <> i | i <- items]) <$> Gen.list (Range.linear 1 3) line,
      (\s1 s2 -> "@toc" <> s1 <> "depth=2" <> s2) <$> Gen.element [" ", "   "] <*> spaces,
      (\s -> "@set" <> s <> "v = 1") <$> Gen.element [" ", "    "],
      (\name stanzas -> name <> "\n" <> T.intercalate "\n\n" [T.intercalate "\n" ["  " <> l | l <- ls] | ls <- stanzas]) <$> Gen.element ["@style verse", "@verse"] <*> Gen.list (Range.linear 1 2) (Gen.list (Range.linear 1 3) line),
      pure "```\n  code  \n```",
      (\s1 s2 -> "|" <> s1 <> "a|b" <> s2 <> "|\n|---|---|\n|1" <> s2 <> "|" <> s1 <> "2|") <$> spaces <*> spaces
    ]

-- | The file settings at the top of a file (docs/adr ADR 0014).
settings :: Gen Text
settings = do
  ls <-
    Gen.list
      (Range.linear 0 3)
      ( Gen.choice
          [ (\s1 s2 -> "@manifest" <> s1 <> "paragraph-separator=line" <> s2) <$> Gen.element [" ", "   "] <*> spaces,
            (\s1 s2 s3 -> "@style-def" <> s1 <> "paragraph" <> s2 <> "letter" <> s3 <> "indent=1zw") <$> Gen.element [" ", "   "] <*> Gen.element [" ", "  "] <*> Gen.element [" ", "   "],
            pure "@style-def character term synthetic-bold=true"
          ]
      )
  end <- Gen.element ["\n", "\n\n"]
  pure (if null ls then "" else T.intercalate "\n" ls <> end)

document :: Gen Text
document = do
  header <- settings
  bs <- Gen.list (Range.linear 0 6) block
  seps <- Gen.list (Range.singleton (length bs)) (Gen.element ["\n\n", "\n\n\n", "\n \n\n"])
  lead <- Gen.element ["", "\n", "\n\n"]
  end <- Gen.element ["", "\n", "\n\n\n"]
  pure (lead <> header <> T.concat (zipWith (<>) bs seps) <> end)

formatted :: Text -> Text
formatted t = case format' t of
  Formatted r -> r
  Unformattable _ -> t

{- | Whether the formatter formatted the document; the properties pass
trivially on the others, so they must be few (docs/adr/0066).
-}
isFormatted :: FormatResult -> Bool
isFormatted = \case
  Formatted _ -> True
  Unformattable _ -> False

golden :: String -> Text -> TestTree
golden name src = goldenVsString name ("test/golden/" <> name <> ".gm") (pure (BL.fromStrict (TE.encodeUtf8 (formatted src))))

tests :: TestTree
tests =
  testGroup
    "golem-fmt (ADR 0001)"
    [ -- the escapes the formatter may remove are made text first (golem-parser ADR 0010)
      testProperty "output is unchanged: the AST is preserved" $ property $ do
        src <- forAll document
        cover 80 "formattable" (isFormatted (format' src))
        case format' src of
          Formatted r -> astFingerprintWith removableEscape r === astFingerprintWith removableEscape (preprocess src)
          Unformattable _ -> discard,
      testCase "Golem ADR 0351 I2: literal SrcSpan text remains part of the AST (root ADR 0495 I3)" $ do
        let pairs = [("SrcSpan {first}", "SrcSpan {other}"), ("SrcSpan {first", "SrcSpan {other")]
        mapM_ (\(a, b) -> assertBool (show (a, b)) (astFingerprintWith (const False) a /= astFingerprintWith (const False) b)) pairs,
      testCase "Golem ADR 0339 I2: comment boundaries and order format idempotently" $ do
        let source = "[cmd%%注%%]\n\n[cmd x %%注%% : 本文]\n\n[cmd \"x\"%%甲%%%%乙%%key=y]\n\n[= 1+%%注%%2]\n"
            expected = "[cmd %%注%%]\n\n[cmd x %%注%%: 本文]\n\n[cmd \"x\" %%甲%% %%乙%% key=y]\n\n[= 1+ %%注%% 2]\n"
        formatted source @?= expected
        formatted expected @?= expected,
      testCase "root ADR 0696 I4: formatting preserves quote and fence boundaries" $ do
        let source = "前。\n\n\n> 山を越え、  \n>   \n> 夜。\n本文。\n\n```quote\n山。\n\n\n夜。\n```\n\n```prose\n散文。\n```\n\n```\n> コード\n```\n"
            expected = "前。\n\n> 山を越え、\n>\n> 夜。\n本文。\n\n```quote\n山。\n\n夜。\n```\n\n```prose\n散文。\n```\n\n```\n> コード\n```\n"
        formatted source @?= expected
        formatted expected @?= expected
        astFingerprintWith (const False) expected @?= astFingerprintWith (const False) source
        -- a quote, a fence of prose and code are told apart
        let fingerprints = map (astFingerprintWith (const False)) ["```quote\n散文。\n```\n", "```prose\n散文。\n```\n", "```\n散文。\n```\n", "散文。\n"]
        length (filter id [a' == b' | (i, a') <- zip [0 :: Int ..] fingerprints, (j, b') <- zip [0 ..] fingerprints, i < j]) @?= 0,
      testCase "root ADR 0525: @path and the @style before it are formatted as other block commands" $ do
        let source = "前。\n\n\n@style   resume-rule\n@path   d=\"M 20 40 L 190 40\"   unit=mm\n"
        formatted source @?= "前。\n\n@style resume-rule\n@path d=\"M 20 40 L 190 40\" unit=mm\n"
        formatted (formatted source) @?= formatted source,
      testCase "root ADR 0657 I3: golem fmt keeps the AST of every old notation the rules of golem migrate rewrite" $
        mapM_
          ( \src -> case format' src of
              Formatted r -> assertEqual (T.unpack src) (astFingerprintWith removableEscape (preprocess src)) (astFingerprintWith removableEscape r)
              Unformattable ds -> assertFailure (show (src, ds))
          )
          [src | src <- oldNotations, not (T.isInfixOf "{a" src || T.isInfixOf "{  " src)],
      testCase "root ADR 0657 I3: golem fmt leaves the old notations as they are" $ do
        formatted "[ruby: 東/京 | とう/きょう]\n" @?= "[ruby: 東/京 | とう/きょう]\n"
        formatted "@import common/values.gm as v\n" @?= "@import common/values.gm as v\n"
        formatted "@import f.emet { total as total }\n" @?= "@import f.emet { total as total }\n"
        formatted "@table-style grid\n| a |\n|---|\n| b |\n" @?= "@table-style grid\n| a |\n|---|\n| b |\n"
        formatted "@style body\n@table-style grid\n| a |\n|---|\n| b |\n" @?= "@style body\n@table-style grid\n| a |\n|---|\n| b |\n"
        formatted "[index reading=えー: a\\/b]\n" @?= "[index reading=えー: a\\/b]\n",
      testCase "root ADR 0451 I6: a list of names is written { a, b }" $ do
        formatted "@import f.emet {a,b}\n" @?= "@import f.emet { a, b }\n"
        formatted "@import f.emet {  a ,b   }\n" @?= "@import f.emet { a, b }\n"
        formatted "@import f.emet { 名前,  tax-included }\n" @?= "@import f.emet { 名前, tax-included }\n"
        formatted "@import f.emet { a }\n" @?= "@import f.emet { a }\n",
      testCase "root ADR 0451 I6: a malformed @import and one with a comment are left alone" $ do
        formatted "@import f.emet { a b }\n" @?= "@import f.emet { a b }\n"
        formatted "@import f.emet {}\n" @?= "@import f.emet {}\n"
        formatted "@import f.emet as\n" @?= "@import f.emet as\n"
        formatted "@import f.emet %%注%% as f\n" @?= "@import f.emet %%注%% as f\n",
      testCase "root ADR 0451 I6: formatting the imports is idempotent" $
        mapM_ (\src -> formatted (formatted src) @?= formatted src) ["@import a.gm * as v\n", "@import f.emet {a,b}\n", "@import \"x.gm\"  *  as  w\n\n@import f.emet{ c }\n"],
      testCase "root ADR 0458 I6: an item with an alias is written a as b, an alias of its own name kept" $ do
        formatted "@import f.emet {a as b}\n" @?= "@import f.emet { a as b }\n"
        formatted "@import f.emet {  a   as   b ,c,d as e}\n" @?= "@import f.emet { a as b, c, d as e }\n"
        formatted "@import f.emet { as as b, c as as }\n" @?= "@import f.emet { as as b, c as as }\n"
        formatted "@import f.emet {x as x,y}\n" @?= "@import f.emet { x as x, y }\n",
      testCase "root ADR 0458 I6: a malformed list with as is left alone" $
        mapM_ (\src -> formatted src @?= src) ["@import f.emet { a as }\n", "@import f.emet { a as b as c }\n", "@import f.emet { as as }\n"],
      testCase "root ADR 0458 I6: formatting the aliases is idempotent" $
        mapM_ (\src -> formatted (formatted src) @?= formatted src) ["@import f.emet {a as b,c}\n", "@import f.emet { x as x }\n"],
      testCase "Golem ADR 0339 I5: missing quotes prevent rewriting" $
        case format' "[cmd key=x%%注%%]\n" of
          Unformattable ds -> map diagCode ds @?= [DiagnosticCode "G01102"]
          Formatted r -> assertFailure ("rewritten: " <> show r),
      testCase "Golem ADR 0339 I2: expression delimiters touch boundary comments" $ do
        formatted "[= ( %%前%% 1 %%後%% )]\n" @?= "[= (%%前%% 1 %%後%%)]\n"
        formatted "[= %%前%% 1 %%後%% ]\n" @?= "[=%%前%% 1 %%後%%]\n",
      testCase "Golem ADR 0339 I2: call and member comments keep their order" $ do
        formatted "[= f%%注%%(1)]\n" @?= "[= f %%注%% (1)]\n"
        formatted "[= values%%注%%.price]\n" @?= "[= values %%注%% .price]\n",
      testProperty "Golem ADR 0354 I3: table formatting is idempotent" $ property $ do
        src <- forAll document
        cover 80 "formattable" (isFormatted (format' src))
        let once = formatted src
        formatted once === once,
      testGroup
        "rules"
        [ golden "blank-lines" "\n\n# 見出し\n\n\n\n本文\n\n \n\n次の段落",
          golden "command-spacing" "[strong:   a] と [ruby   漢字  :かん|  じ]。[= 1 ]\n\n@toc    depth=2   \n\n@set   v = 1\n",
          testCase "ADR 0391 I2: set without @ is text and formatting keeps it" $
            formatted "set   x = 3\n" @?= "set   x = 3\n",
          golden "escapes" "\\a\\漢\\[\\]\\\\\\%と\\1\n\n\\1. 番号ではない\n",
          golden "trailing-whitespace" "@toc depth=2   \n\n- a  \n- b\t\n\n本文。  \n続き。 \n",
          golden "table-spacing" "| a|b |\n|---|:-:|\n|1|  2|\n",
          golden "file-settings" "@manifest   paragraph-separator=line\n@style-def   paragraph  letter   indent=1zw\n\n本文。\n",
          golden "verse" "@style verse\n\tFull fathom five thy father lies;  \n\tOf his bones are coral made;\t\n\n\n  Nothing of him that doth fade,\n  But doth suffer a sea-change \n",
          -- docs/adr ADR 0016
          golden "hard-breaks" "a\\\nb\n\n- a\\\n  b\n",
          -- docs/adr ADR 0046
          golden "blank-line-command" "あ\n@blank-line\nい\n\n@blank-line  2\n"
        ],
      testCase "@blank-line right after a paragraph is kept as written (docs/adr ADR 0046)" $
        formatted "あ\n@blank-line\nい\n" @?= "あ\n@blank-line\nい\n",
      testCase "root ADR 0693 I1, I2: formatting preserves prose and body" $ do
        let src = "@recipe.box \"a: b\" :   次の段落は [strong :  校正 ] の例です。  \n  二度目の校正。\n"
            want = "@recipe.box \"a: b\": 次の段落は [strong: 校正] の例です。\n  二度目の校正。\n"
        formatted src @?= want
        formatted want @?= want
        astFingerprintWith (const False) want @?= astFingerprintWith (const False) src,
      testCase "root ADR 0874 I4, I5: a space stands before the : of the prose right after a Symbol and nowhere else" $ do
        let symbols = [":em", ":\"文\"", "role=:em", "role=:\"文\"", "x :em", ":em :b", ":em role=:b", ":em %%注%%", "role=:em %%注%% %%注%%"]
            others = ["", "x", "\"x\"", "role=x", "[= :em]", "role=[= :em]", "*[[:em]]", "[strong: x]", "**[{role: :em}]", ":em x", ":em role=x", ":em [= :em]", "x %%注%%"]
            readsNoSymbol = ["", "x", "role=x", "role=:em", "[= :em]", "x %%注%%"]
            cases = [(name, args) | name <- ["[style", "[color", "[my.p", "[p", "@frame", "@my.lead"], args <- symbols <> others] <> [("[strong", args) | args <- readsNoSymbol]
        mapM_
          ( \(name, args) ->
              sequence_
                [ do
                    let head' = name <> (if T.null args then "" else " " <> args)
                        end = if "[" `T.isPrefixOf` name then "]" else ""
                        source = head' <> pre <> ":" <> post <> text <> end <> "\n"
                        want = head' <> (if args `elem` symbols then " :" else ":") <> " " <> text <> end <> "\n"
                    assertEqual (T.unpack source) want (formatted source)
                    assertEqual (T.unpack source) want (formatted want)
                    assertEqual (T.unpack source) (astFingerprintWith (const False) source) (astFingerprintWith (const False) want)
                | -- a : with a space before it and a literal right after it is a Symbol, and that of a block takes a space after it
                  (pre, post, text) <-
                    [("", "", "本文") | not ("@" `T.isPrefixOf` name)]
                      <> [(" ", " ", "本文"), ("   ", "  ", "本文")]
                      <> [("", " ", text) | text <- ["本文", "em", "\"q\"", ":em: 本", "[style :em : 語]", "%%注%% 本文"]]
                ]
          )
          cases,
      testCase "root ADR 0874 I4: the empty prose after a Symbol stays, and formatting again changes nothing" $
        mapM_
          ( \source -> do
              let once = formatted source
              assertBool (T.unpack source) (" :em :" `T.isInfixOf` once)
              assertEqual (T.unpack source) once (formatted once)
              assertEqual (T.unpack source) (astFingerprintWith (const False) source) (astFingerprintWith (const False) once)
          )
          ["[style :em:]\n", "[style :em :]\n", "[style :em : ]\n", "[my.p :em:|本]\n", "[style :em: %%注%%]\n", "[style :em:\n語]\n", "@frame :em:\n", "@frame :em : \n", "@my.lead :em:\n  本体。\n"],
      testCase "root ADR 0874 I5: a formula, a hash and a colon in the prose keep their spaces" $
        mapM_
          (\source -> formatted source @?= source)
          ["[math alt=\"a\": x]\n", "[p **[{role: :em}]: 本文]\n", "[= {a: :em, b: 1}]\n", "[strong: a :em: b]\n", "[p x %%注%%: 本文]\n"],
      testCase "root ADR 0398 A5: separator spelling and escape format idempotently" $ do
        let source = "前\n---   \n後\n\n\\---\n"
            once = formatted source
        once @?= "前\n---\n後\n\n\\---\n"
        formatted once @?= once,
      testCase "BOM, CRLF and tab indentation are fixed" $
        formatted "\xFEFF- a\r\n\t- b\r\n" @?= "- a\n  - b\n",
      -- golem-fmt ADR 0003
      testCase "a lone CR becomes LF; CRLF stays one line break" $ do
        formatted "a\rb\n" @?= "a\nb\n"
        formatted "a\r\nb\n" @?= "a\nb\n"
        formatted "a\r\r\nb\n" @?= "a\n\nb\n"
        formatted "a\r" @?= "a\n",
      testCase "only the BOM at the start and only the tabs of the indentation are fixed" $ do
        formatted "a\xFEFF\&b\n" @?= "a\xFEFF\&b\n"
        formatted "\xFEFF\xFEFF\&a\n" @?= "\xFEFF\&a\n"
        formatted "a\tb\n" @?= "a\tb\n"
        formatted "- a\n\t\t- b\tc\n" @?= "- a\n    - b\tc\n",
      testCase "an empty file stays empty; a file of blank lines becomes empty" $ do
        formatted "" @?= ""
        formatted "\n\n\n" @?= "",
      testCase "the escape of every digit stays" $
        mapM_ (\d -> formatted ("\\" <> T.singleton d <> "\n") @?= "\\" <> T.singleton d <> "\n") ['0' .. '9'],
      testCase "a file with syntax errors is not formatted" $
        case format' "[strong: a\n" of
          Unformattable ds -> assertBool "diagnostics" (not (null ds))
          Formatted r -> assertFailure ("formatted: " <> show r),
      testCase "root ADR 0603 I1: ##…## is text that formatting keeps; the escape of \\##1## stays" $
        mapM_
          ( \source -> do
              assertBool ("formattable: " <> show source) (isFormatted (format' source))
              let once = formatted source
              once @?= source
              astFingerprintWith (const False) once @?= astFingerprintWith (const False) source
              formatted once @?= once
          )
          [ "a##36## [number-text 36]\n",
            "a##0:tcy####47:kanji####804:kanji-digits##\n",
            "# 第##47:kanji##章\n\n本文##23:tcy##。\n",
            "| ##47:tcy## | [number-text 47 style=tcy] |\n|---|---|\n| ##804:kanji-digits## | ##23:kanji## |\n",
            "[code: ##47:tcy##]\n",
            "```\n##47:tcy##\n##804:kanji-digits##\n```\n",
            "\\##1##\n",
            "\\##47:tcy##\n",
            "a##047:tcy## ##47:## ##47:Tcy## ##47:tcy\n"
          ],
      -- golem-parser ADR 0013
      testCase "**[...] after a keyword argument is formatted" $
        case format' "[f k=v **[h]]\n" of
          Formatted _ -> pure ()
          Unformattable ds -> assertFailure (show ds),
      testGroup
        "@verse is not rewritten (ADR 0002)"
        [ testCase "@verse keeps its name" $
            formatted "@verse\n  a\n" @?= "@verse\n  a\n",
          testCase "only the formatting rules apply to @verse" $
            formatted "@verse   \n  a  \n" @?= "@verse\n  a\n",
          testCase "the AST of the source is kept (root ADR 0495 I3)" $
            let src = "@label song\n@verse\n  Full fathom five\n"
             in case format' src of
                  Formatted r -> astFingerprintWith (const False) r @?= astFingerprintWith (const False) src
                  Unformattable ds -> assertFailure (show ds)
        ],
      testGroup
        "escapes in the AST (golem-parser ADR 0010)"
        [ testCase "an escape of a plain character is removed" $
            formatted "\\あ\n" @?= "あ\n",
          testCase "escapes the evaluation reads are kept" $ do
            formatted "[ruby えー: a\\/b]\n" @?= "[ruby えー: a\\/b]\n"
            formatted "a\\ \n" @?= "a\\ \n"
            formatted "\\# 見出しではない\n" @?= "\\# 見出しではない\n",
          testCase "the characters the evaluation tells apart by an escape are not removable" $
            mapM_ (\c -> assertBool (show c) (not (removableEscape c))) ['/', ' ', '\t']
        ],
      testCase "code blocks and comments are untouched" $
        formatted "```\n  a   \n```\n\n本文%%  コメント   %%\n" @?= "```\n  a   \n```\n\n本文%%  コメント   %%\n",
      testCase "root ADR 0459 I7: the three forms of a body stay as they are" $
        mapM_
          (\s -> formatted s @?= s)
          [ "@stage-direction\n  一\n",
            "@stage-direction\n一\n",
            "@stage-direction\n:::\n一\n\n二\n:::\n",
            "@a\n:::\n@b\n:::\n一\n\n二\n:::\n\n三\n:::\n",
            "@a\n:::\n@figure x.png\n\n:::\n"
          ],
      testCase "root ADR 0459 I7: the blocks between ::: lines are formatted as a body without indentation (root ADR 0495 I3)" $ do
        let s = "@stage-direction   x\n:::\n一   \n\n\n\n二\n:::   \n"
        formatted s @?= "@stage-direction x\n:::\n一\n\n二\n:::\n"
        astFingerprintWith (const False) (formatted s) @?= astFingerprintWith (const False) s,
      tableTests,
      grammarRoundTrips,
      testCase "root ADR 0785: the formulas between declared delimiters keep their characters" $ do
        let opts = ParserOptions (Set.fromList [DollarInline, DollarDisplay])
            both src = case format opts src of
              Formatted t -> t
              Unformattable ds -> T.pack (show (map diagCode ds))
        mapM_
          (\src -> both src @?= src)
          [ "本文 $ a  b $ と $[strong :x] [0,1)$。\n",
            "$$\n  [strong :x]  \n$$\n",
            "$$ [strong :x]  %%  $$\n",
            "| $|x|$ | $a  b$ |\n|---|---|\n| c | d |\n",
            "値 \\$5 と $\\$5$。\n"
          ]
        -- what is around them is formatted
        both "[strong :$ x ]$ ]\n" @?= "[strong: $ x ]$]\n"
        -- without the delimiters the same characters are commands
        formatted "本文 $[strong :x]$。\n" @?= "本文 $[strong: x]$。\n",
      testCase "root ADR 0787 I6: the text of caption= of a tikz fence stays" $
        mapM_
          (\value -> let src = "@math\n```tikz alt=\"a\" caption=\"" <> value <> "\"\n```\n" in formatted src @?= src)
          [ "[math: A \\cap  B]",
            "\\\"引用\\\"  の例",
            "[math  alt=\\\"右 \\\\\\\"A\\\\\\\"\\\":\\tikz \\draw (0,0);]",
            "[link  \\\"https://example.com\\\":例]",
            "[= \\\"値\\\" ]",
            "[link \\\"a\\\nb\\\": 例]"
          ],
      testCase "root ADR 0784: the spaces around the TeX of a formula are canonical and its characters stay" $ do
        formatted "[math:x ]\n" @?= "[math: x]\n"
        formatted "[math:  a  b|c%%d ]\n" @?= "[math: a  b|c%%d]\n"
        formatted "[math:a\\ ]\n" @?= "[math: a\\ ]\n"
        formatted "a [math:x\n  y ] b\n" @?= "a [math: x\n  y] b\n"
        mapM_ (\s -> formatted (formatted s) @?= formatted s) ["[math:x ]\n", "[math:  a  b|c%%d ]\n", "[math:a\\ ]\n", "a [math:x\n  y ] b\n", "| [math:|x| ] | b |\n| --- | --- |\n"]
        formatted "$x $ と \\$5\n" @?= "$x $ と \\$5\n"
        case format' "[math: x[ ]\n" of
          Unformattable _ -> pure ()
          Formatted out -> assertFailure ("expected unformattable, got: " <> T.unpack out),
      testCase "root ADR 0786: the source of a picture in a line keeps its characters" $ do
        formatted "[math   alt=\"a  b\"  :\\tikz  \\fill (0,0)  circle (2pt) ; ]\n" @?= "[math alt=\"a  b\": \\tikz  \\fill (0,0)  circle (2pt) ;]\n"
        let kept = "a [math alt=\"図\": \\begin{tikzpicture}\n  \\draw (0,0)\n    -- (1,0);  % x\n\\end{tikzpicture}] b\n"
        formatted kept @?= kept,
      testCase "root ADR 0784: @math is formatted as the other attributes are" $ do
        let s = "@label   a\n@math   \n```tex\n x\n```\n"
        formatted s @?= "@label a\n@math\n```tex\n x\n```\n"
        astFingerprintWith (const False) (formatted s) @?= astFingerprintWith (const False) s
    ]

-- | The preprocessing of the table files (docs/adr/0186).
tableTests :: TestTree
tableTests =
  testGroup
    "the table files (docs/adr/0186)"
    [ testCase "the BOM is removed and CRLF becomes LF" $
        formatTable "\xFEFF\&a,b\r\n1,2\r\n" @?= "a,b\n1,2\n",
      testCase "a lone CR becomes LF; CRLF stays one line break" $ do
        formatTable "a,b\r1,2\r" @?= "a,b\n1,2\n"
        formatTable "a\r\r\nb" @?= "a\n\nb",
      testCase "tabs, spaces, blank lines and quotes are kept" $ do
        formatTable "a\tb\n\tz  \n" @?= "a\tb\n\tz  \n"
        formatTable "a,b\n\"x\n\n\ny  \",1\n\n\n  c ,\"d\"\"\"\n" @?= "a,b\n\"x\n\n\ny  \",1\n\n\n  c ,\"d\"\"\"\n",
      testCase "Golem ADR 0354 I1, I2: strip the whole leading run, keep interior BOMs" $ do
        formatTable "" @?= ""
        formatTable "\xFEFF\xFEFF" @?= ""
        formatTable "\xFEFF\xFEFF\xFEFF\&a\xFEFF\xFEFF\&b" @?= "a\xFEFF\xFEFF\&b"
        formatTable "\"\xFEFF\&a\",b" @?= "\"\xFEFF\&a\",b",
      testProperty "Golem ADR 0354 I3: table formatting is idempotent" $ property $ do
        src <- forAll tableText
        formatTable (formatTable src) === formatTable src
    ]

{- | The text of a table file: a BOM at the start or none, then cells,
separators, quotes and line breaks of every kind.
-}
tableText :: Gen Text
tableText = do
  bom <- Gen.element ["", "\xFEFF"]
  body <- T.concat <$> Gen.list (Range.linear 0 30) (Gen.element ["a", "x y", " ", ",", "\t", "\"", "\n", "\r\n", "\r", "\xFEFF", "語"])
  pure (bom <> body)
