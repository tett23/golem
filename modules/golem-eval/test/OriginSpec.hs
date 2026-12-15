{- | The tables of the origins of the texts the evaluation makes from the
source (root ADR 0609): what @Inline.spanOf@ gives for them, through
'originSpan', which the built-in uses.
-}
module OriginSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Eval.File.Inline (mergeText)
import Golem.Eval.RegexStyle (applyInitialStyles, regexStylesWithMatches)
import Golem.Project.Style.Types (ParaStyleDef (..), Style (..), defaultStyle, noParaDef)
import Golem.Regex (compile)
import Golem.Syntax
import Golem.Syntax.Span (tokenOrigins, verbatimOrigins)
import Support (baseCtx, evalResult, resultBlocks)
import Test.Tasty
import Test.Tasty.HUnit

ctx :: EvalContext
ctx = baseCtx {ctxCharStyles = Set.fromList ["strong"]}

-- | The texts of the paragraphs of a source, with their spans, in order.
texts :: Text -> [(SrcSpan, Text)]
texts src = concat [[(s, t) | Text s t <- deep is] | Block _ _ _ (Paragraph _ is) <- resultBlocks (evalResult ctx src)]
  where
    deep = concatMap (\i -> i : deep (children i))
    children = \case
      CharStyle _ _ xs -> xs
      _ -> []

-- | The one text of a source whose string is this.
textOf :: Text -> Text -> IO (SrcSpan, Text)
textOf src x = case [p | p@(_, t) <- texts src, t == x] of
  [p] -> pure p
  ps -> assertFailure ("texts of " <> show src <> ": " <> show (texts src) <> " " <> show ps) >> fail "unreachable"

-- | Every non-empty range of characters of a text.
ranges :: Text -> [(Int, Int)]
ranges t = [(a, b) | a <- [0 .. T.length t - 1], b <- [a + 1 .. T.length t]]

tests :: TestTree
tests =
  testGroup
    "root ADR 0609: the tables of the origins of texts"
    [ testCase "root ADR 0609 I2: spanOf 0 1 of a text of one character is its range" $ do
        (sp, t) <- textOf "a\n" "a"
        originSpan sp t 0 1 @?= Just (mkSpan (FileId 1) 0 1),
      testCase "root ADR 0609 I2: spanOf 0 5 of a text of five characters is the whole text" $ do
        (sp, t) <- textOf "abcde\n" "abcde"
        originSpan sp t 0 5 @?= Just (mkSpan (FileId 1) 0 5),
      testCase "root ADR 0609 I2: the # of \\# maps to the two bytes of the escape" $ do
        (sp, t) <- textOf "a\\#b\n" "a#b"
        originSpan sp t 1 2 @?= Just (mkSpan (FileId 1) 1 3)
        originSpan sp t 2 3 @?= Just (mkSpan (FileId 1) 3 4),
      testCase "root ADR 0609 I2: each character maps to its bytes, multi-byte too" $ do
        let src = "あいう\n"
        (sp, t) <- textOf src "あいう"
        [originSpan sp t a b | (a, b) <- ranges t] @?= [Just (mkSpan (FileId 1) (3 * a) (3 * b)) | (a, b) <- ranges t],
      testCase "root ADR 0609 I2, I4: the b of [strong: a]b on the third line maps to that b" $ do
        let src = "x\n\n[strong: a]b\n"
            off = T.length "x\n\n[strong: a]"
        (sp, t) <- textOf src "b"
        originSpan sp t 0 1 @?= Just (mkSpan (FileId 1) off (off + 1))
        (asp, at) <- textOf src "a"
        originSpan asp at 0 1 @?= Just (mkSpan (FileId 1) (T.length "x\n\n[strong: ") (T.length "x\n\n[strong: a")),
      testCase "root ADR 0609 I2: a text over two lines maps each side of the dropped break to its line" $ do
        -- a soft break makes no character (docs/adr ADR 0003): ab and cd join
        -- into abcd, and the range across the break covers the break
        (sp, t) <- textOf "ab\ncd\n" "abcd"
        originSpan sp t 0 2 @?= Just (mkSpan (FileId 1) 0 2)
        originSpan sp t 2 4 @?= Just (mkSpan (FileId 1) 3 5)
        originSpan sp t 1 3 @?= Just (mkSpan (FileId 1) 1 4),
      testCase "root ADR 0609 I3: a character the evaluation made maps to the range of its node" $ do
        let src = "[= \"zz\"]\n"
        case texts src of
          [(sp, t)] -> do
            t @?= "zz"
            originSpan sp t 0 2 @?= Just (plainSpan sp)
            originSpan sp t 1 2 @?= Just (plainSpan sp)
          other -> assertFailure (show other),
      testCase "root ADR 0609 I4: joining two texts joins their tables" $ do
        let a = verbatimOrigins (mkSpan (FileId 1) 0 2) "ab"
            b = tokenOrigins (mkSpan (FileId 1) 2 4)
            c = mkSpan (FileId 1) 4 9
        case mergeText [Text a "ab", Text b "#", Text c "zz"] of
          [Text abc t] -> do
            t @?= "ab#zz"
            charSpans abc t @?= charSpans a "ab" <> charSpans b "#" <> charSpans c "zz"
          other -> assertFailure (show other),
      testCase "root ADR 0609 I5: the texts a regex style splits keep the origins of their characters" $ do
        let src = "a12\\#3b\n"
            r = Map.fromList [("body", [(either (error . show) id (compile "[0-9#]+"), "n", Nothing)])]
            doc = erDocumentOf src
        splitKeeps doc (snd (regexStylesWithMatches r doc)),
      testCase "root ADR 0609 I5: the texts the initial style splits keep the origins of their characters" $ do
        let src = "あいう\n"
            style = defaultStyle {stParaStyles = Map.insert "body" noParaDef {psInitialStyle = Just "big"} (stParaStyles defaultStyle)}
            doc = erDocumentOf src
        splitKeeps doc (applyInitialStyles style doc),
      testCase "root ADR 0609 I18: spanOf 0 0 of an empty text is the start of its range" $
        originSpan (mkSpan (FileId 1) 4 4) "" 0 0 @?= Just (mkSpan (FileId 1) 4 4),
      testCase "root ADR 0609 I18: spanOf 2 2 of a text of five characters is the start of the third" $ do
        (sp, t) <- textOf "abcde\n" "abcde"
        originSpan sp t 2 2 @?= Just (mkSpan (FileId 1) 2 2),
      testCase "root ADR 0609 I18: spanOf 5 5 of a text of five characters is the end of the fifth" $ do
        (sp, t) <- textOf "a\\#cde\n" "a#cde"
        originSpan sp t 5 5 @?= Just (mkSpan (FileId 1) 6 6),
      testCase "root ADR 0609 I19: spanOf past the end or backwards has no range" $ do
        (sp, t) <- textOf "abcde\n" "abcde"
        originSpan sp t 0 6 @?= Nothing
        originSpan sp t 3 2 @?= Nothing
    ]
  where
    erDocumentOf src = Document (FileId 1) (resultBlocks (evalResult ctx src))

-- | Each character of the texts after the split maps where it did before.
splitKeeps :: Document -> Document -> Assertion
splitKeeps before split = do
  let flat d = concat [flatten is | Block _ _ _ (Paragraph _ is) <- docBlocks d]
      flatten = concatMap $ \case
        Text s t -> [(s, t)]
        CharStyle _ _ xs -> flatten xs
        _ -> []
      chars = concatMap (\(s, t) -> [originSpan s t i (i + 1) | i <- [0 .. T.length t - 1]])
  assertBool "the split made more than one text" (length (flat split) > length (flat before))
  chars (flat split) @?= chars (flat before)
