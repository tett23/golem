-- | The values of [index] that are text of the source (root ADR 0789).
module ProseArgSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser
import Golem.Parser.AST
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | An index mark in a paragraph, with a value written after sub=.
source :: Text -> Text
source value = "あ[index reading=え sub-reading=え sub=" <> value <> ": 語]\n"

-- | The values of sub=, see= and see-sub= of the index marks of the paragraphs.
values :: Text -> [ArgValue]
values src =
  let (File _ bs, _, _) = parseAst (FileId 0) src
   in [ v
      | Located _ (Paragraph is) <- bs,
        Located _ (Command (Located _ "index") args _) <- is,
        Located _ (Keyword (Located _ key) v) <- args,
        key `elem` ["sub", "see", "see-sub"]
      ]

-- | The inlines without their places, adjacent texts joined.
shape :: [Located Inline] -> [Text]
shape = joined . map (piece . locValue)
  where
    piece = \case
      Text t -> (True, t)
      Escaped c -> (True, T.singleton c)
      Command (Located _ n) _ slots -> (False, "[" <> n <> ": " <> T.intercalate "|" (map (T.concat . shape) slots) <> "]")
      MathInline t -> (False, "[math: " <> t <> "]")
      other -> (False, T.pack (show other))
    joined = \case
      (True, a) : (True, b) : rest -> joined ((True, a <> b) : rest)
      (_, a) : rest -> a : joined rest
      [] -> []

-- | The bytes of a source in a span.
slice :: Text -> SrcSpan -> Text
slice src sp = TE.decodeUtf8Lenient (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 src)))

read1 :: Text -> [Text]
read1 value = case values (source value) of
  [ProseArg _ is []] -> shape is
  other -> ["not read: " <> T.pack (show other)]

tests :: TestTree
tests =
  testGroup
    "the values of [index] that are text of the source (root ADR 0789)"
    [ testCase "root ADR 0789: a string literal is read as the text of a caption" $ do
        read1 "\"[upright: SM]の店\"" @?= ["[upright: SM]", "の店"]
        read1 "\"店の[upright: SM]\"" @?= ["店の", "[upright: SM]"]
        read1 "\"[strong: a [upright: SM]]\"" @?= ["[strong: a [upright: SM]]"]
        read1 "\"[math: E=mc^2]\"" @?= ["[math: E=mc^2]"]
        -- \" is the character of a quote
        read1 "\"\\\"[upright: SM]\\\"\"" @?= ["\"", "[upright: SM]", "\""]
        read1 "\"\\[a\\]\"" @?= ["[a]"],
      testCase "root ADR 0789: the spaces of a value stay as they are written" $
        forM_ [(a, b, c) | a <- gaps, b <- gaps, c <- gaps] $ \(a, b, c) ->
          read1 ("\"" <> a <> "[upright: S]" <> b <> "[upright: M]" <> c <> "\"")
            @?= filter (not . T.null) [a, "[upright: S]", b, "[upright: M]", c],
      testCase "root ADR 0789: a value without markup stays a word or a string" $
        forM_ ["SM", "\"SM\"", "\"S M\"", "\" SM \"", "\"\""] $ \value ->
          case values (source value) of
            [Word _] -> pure ()
            [StringLit _] -> pure ()
            other -> assertFailure (T.unpack value <> ": " <> show other),
      testCase "root ADR 0789: every value of up to four pieces keeps its text and its places" $
        forM_ (concatMap (`replicateM` ["a", " ", "あ", "[upright: SM]", "\\[", "\\\""]) [1 .. 4 :: Int]) $ \pieces -> do
          let value = T.concat pieces
              src = source ("\"" <> value <> "\"")
              text = T.replace "\\" "" value
          case values src of
            [StringLit t] -> t @?= text
            [ProseArg (StringLit _) is []] -> do
              T.concat (shape is) @?= text
              T.concat [slice src sp | Located sp _ <- is] @?= value
            other -> assertFailure (T.unpack value <> ": " <> show other),
      testCase "root ADR 0789: see= and see-sub= are read, and reading= is not" $ do
        let src = "[index reading=\"[a]\" see=\"[upright: SM]\" see-sub=\"[upright: MS]\": 語]\n"
        [shape is | ProseArg _ is _ <- values src] @?= [["[upright: SM]"], ["[upright: MS]"]]
        length (T.breakOnAll "ProseArg" (T.pack (show (parseAst (FileId 0) src)))) @?= 2,
      testCase "root ADR 0790: prefix= and suffix= of [cite] are read, and its other values are not" $ do
        let args src = let (File _ bs, _, _) = parseAst (FileId 0) src in [(key, v) | Located _ (Paragraph is) <- bs, Located _ (Command (Located _ "cite") as _) <- is, Located _ (Keyword (Located _ key) v) <- as]
        [(key, shape is) | (key, ProseArg _ is _) <- args "あ[cite a prefix=\"[strong: 参] \" suffix=\" [upright: SM]\" page=\"[a]\"]\n"] @?= [("prefix", ["[strong: 参]", " "]), ("suffix", [" ", "[upright: SM]"])]
        args "あ[cite a prefix=\"see \" suffix=see]\n" @?= [("prefix", StringLit "see "), ("suffix", Word "see")],
      testCase "root ADR 0789: an index mark is read wherever a text is"
        $ forM_
          [ "# 章" <> m,
            "- 項" <> m,
            "1. 項" <> m,
            "= 語" <> m <> "\n  義",
            "= 語\n  義" <> m,
            "| 表" <> m <> " |\n| --- |\n| 値 |",
            "| 表 |\n| --- |\n| 値" <> m <> " |",
            "[strong: あ" <> m <> "]",
            "@caption 図" <> m,
            "@quote\n  あ" <> m,
            "[note: " <> m <> "]"
          ]
        $ \src -> assertBool (T.unpack src) ("ProseArg" `T.isInfixOf` T.pack (show (let (f, _, _) = parseAst (FileId 0) (src <> "\n") in f))),
      testCase "root ADR 0789: a syntax error of a value is told at its place" $ do
        let src = source "\"a[upright: SM\""
        case values src of
          [ProseArg _ _ ds@(_ : _)] -> forM_ ds $ \d -> do
            let sp = diagSpan d
            assertBool (show sp) (spanStart sp >= 30 && spanEnd sp <= BS.length (TE.encodeUtf8 src))
          other -> assertFailure (show other)
    ]
  where
    gaps = ["", " ", "  ", "　"]
    m = "[index reading=え sub-reading=え sub=\"[upright: SM]\": 語]"
