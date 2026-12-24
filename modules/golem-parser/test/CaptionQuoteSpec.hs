-- | The string literals in the caption= of a tikz fence, written \"…\" (root ADR 0787).
module CaptionQuoteSpec (tests) where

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

before :: Text
before = "@math\n```tikz alt=\"図\" caption=\""

-- | A fence with the value written in its caption=.
fence :: Text -> Text
fence value = before <> value <> "\"\n\\draw (0,0);\n```\n"

-- | The inlines of the caption and the diagnostics, in the places of the file.
caption :: Text -> ([Located Inline], [Diagnostic])
caption value =
  let (File _ bs, _, ds) = parseAst (FileId 0) (fence value)
   in (concat [is | Located _ (Attributed _ (Just (Located _ (CodeBlock _ args _)))) <- bs, Located _ (Keyword _ (CaptionArg is)) <- args], ds)

{- | The same value as the text of @caption, at the same place of a file. No "
is read as a quote: each has a backslash before it. A \" of a formula is
the character.
-}
asText :: Text -> ([Located Inline], [Diagnostic])
asText value =
  let line = "\n\n@caption "
      (File _ bs, _, ds) = parseAst (FileId 0) (T.replicate (bytes before - bytes line) "a" <> line <> value <> "\n")
   in (map (fmap unquoted) (concat [captionInlines args | Located _ (BlockCommand (Located _ "caption") args _ _) <- concatMap commands bs]), ds)
  where
    commands b = case locValue b of
      Attributed attrs _ -> attrs
      _ -> [b]
    unquoted = \case
      MathInline t -> MathInline (T.replace "\\\"" "\"" t)
      Command n args slots -> Command n args (map (map (fmap unquoted)) slots)
      other -> other

bytes :: Text -> Int
bytes = BS.length . TE.encodeUtf8

codes :: [Diagnostic] -> [Text]
codes ds = [code | Diagnostic {diagCode = DiagnosticCode code} <- ds]

-- | The shown inlines without their ranges.
erased :: [Located Inline] -> Text
erased = T.concat . dropRanges . T.splitOn "SrcSpan {" . T.pack . show
  where
    dropRanges = \case
      x : xs -> x : map (T.drop 1 . T.dropWhile (/= '}')) xs
      [] -> []

-- | Fails with the first inputs that do not hold.
holds :: (Eq a, Show a) => [a] -> (a -> Bool) -> Assertion
holds inputs p = take 5 (filter (not . p) inputs) @?= []

-- | A text as a string literal of a caption=.
literal :: Text -> Text
literal v = "\\\"" <> T.replace "\"" "\\\\\\\"" (T.replace "\\" "\\\\\\\\" v) <> "\\\""

-- | The one positional string of the one command of a caption.
argument :: Text -> Maybe Text
argument value = case caption value of
  ([Located _ (Command _ [Located _ (Positional (StringLit t))] _)], []) -> Just t
  _ -> Nothing

tests :: TestTree
tests =
  testGroup
    "string literals in the caption of a tikz fence (root ADR 0787)"
    [ testCase "root ADR 0787 I1: a value without a syntax error is read as before" $ do
        let pieces = ["\\\"", "[x ", "[= ", "[math ", "alt=", ":", "]", "a", "\\\\", " ", "%%"]
            values = [v | n <- [1 .. 4], ps <- replicateM n pieces, let v = T.concat ps, not (T.null (T.strip v)), (_, []) <- [asText v]]
        assertBool "values without an error" (length values > 1000)
        holds values (\v -> caption v == asText v)
        forM_ ["共通部分 [math: A \\cap B]", "\\\"引用\\\" の例", "\\\"引用\\\"", "[strong: \\\"引用\\\"] と [math: \\\"x\\\"]"] $ \v ->
          caption v @?= asText v,
      testCase "root ADR 0787 I3: a formula and a picture are those of @caption" $ do
        -- a ] that no [ opens ends the formula: what is after it is text
        let formulas = [T.pack s | n <- [1 .. 4], s <- replicateM n "a\"[]\\ ", not ("\\\"" `T.isInfixOf` T.pack s), whole (0 :: Int) s]
            whole open = \case
              '[' : rest -> whole (open + 1) rest
              ']' : rest -> open > 0 && whole (open - 1) rest
              _ : rest -> whole open rest
              [] -> True
            pictures = ["\\tikz \\node {\"a\"};", "\\tikz[\"b\"]{\"a\" \"b\"}", "\\begin{tikzcd} A \\arrow[r, \"f\"] & B \\end{tikzcd}"]
            same written plain =
              let (is, ds) = caption written
                  (is', ds') = asText plain
               in (erased is, codes ds) == (erased is', codes ds')
        holds formulas (\s -> same ("[math: " <> T.replace "\"" "\\\"" s <> "]") ("[math: " <> s <> "]"))
        holds (formulas <> pictures) (\s -> same ("[math alt=\\\"a\\\": " <> T.replace "\"" "\\\"" s <> "]") ("[math alt=\"a\": " <> s <> "]"))
        -- in the value of an argument
        holds pictures (\s -> same ("[note x=[math alt=\\\"a\\\": " <> T.replace "\"" "\\\"" s <> "]: b]") ("[note x=[math alt=\"a\": " <> s <> "]: b]"))
        case fst (caption "[note x=[math: \\\"q\\\"]: a]") of
          [Located _ (Command _ [Located _ (Keyword _ (CommandArg (Located _ (MathInline "\"q\""))))] _)] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0787 I4: a string is the text written in it" $ do
        holds [T.pack v | n <- [0 .. 4], v <- replicateM n "a\"\\]:% "] (\v -> argument ("[x " <> literal v <> ": b]") == Just v)
        case fst (caption "[math alt=\\\"\\\\\\\"A\\\\\\\" と \\\\\\\\\\\": \\tikz{}]") of
          [Located _ (TikzInline (Just "\"A\" と \\") _ _)] -> pure ()
          other -> assertFailure (show other)
        case caption "[= \\\"値\\\"]" of
          ([Located _ (Expr (Located _ (EString "値")))], []) -> pure ()
          other -> assertFailure (show other)
        case caption "[style :\\\"潮 影\\\": 字]" of
          ([Located _ (Command _ [Located _ (Positional (ExprArg (Located _ (ESymbol "潮 影"))))] _)], []) -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0787: the escapes in a string"
        $ forM_
          [ ("\\x", "x"),
            ("\\\\x", "x"),
            ("\\\\\\x", "x"),
            ("a\\\nb", "a b"),
            ("a\\\r\nb", "a b"),
            ("a\\\\\\\nb", "a b"),
            ("a\\\\\\\r\nb", "a b"),
            ("a]:%%[b", "a]:%%[b")
          ]
        $ \(written, value) -> (written, argument ("[x \\\"" <> written <> "\\\": 例]")) @?= (written, Just value),
      testCase "root ADR 0787 I5: the ranges are in the value" $ do
        let start = bytes before
            within value sp = start <= spanStart sp && spanEnd sp <= start + bytes value
            ranges = \case
              Located sp (Command name args slots) -> sp : locSpan name : map locSpan args <> concatMap (concatMap ranges) slots
              Located sp _ -> [sp]
        forM_ ["日本語 [link \\\"https://例\\\": 例]", "日本語 [math alt=\\\"図\\\": \\tikz[x]{a}] 後", "日本語 [link \\\"https: 例]", "日本語 [= \\\"値]", "[link \\\\\\\"u\\\\\\\": 例]"] $ \value -> do
          let (is, ds) = caption value
          forM_ (concatMap ranges is <> map diagSpan ds) $ \sp -> assertBool (show (value, sp)) (within value sp)
        case caption "日本語 [link \\\"u\\\": 例]" of
          ([_, _, Located _ (Command _ [Located sp _] _)], []) -> (spanStart sp - start, spanEnd sp - start) @?= (bytes "日本語 [link ", bytes "日本語 [link \\\"u\\\"")
          other -> assertFailure (show other)
        -- a quote that does not close is not read, and the error is where it was
        forM_ ["日本語 [link \\\"https: 例]", "[link \\\\\\\"u\\\\\\\": 例]", "[= \\\"値]"] $ \value -> do
          let (is, ds) = caption value
          assertBool (T.unpack value) (not (null ds))
          (is, ds) @?= asText value,
      testCase "root ADR 0787: the quotes of the fix of G01102 are those of the value" $ do
        let value = "[link a%%b%%: x]"
        [[t | (_, t) <- fixEdits f] | d <- snd (caption value), f <- diagFixes d] @?= [["\\\"a%%b%%\\\""]]
        argument "[link \\\"a%%b%%\\\": x]" @?= Just "a%%b%%",
      testCase "root ADR 0787: a comment after a string of an expression" $
        codes (snd (caption "[= \\\"a%%b\\\" + %% c]")) @?= codes (snd (asText "[= \"a%%b\" + %% c]"))
    ]
