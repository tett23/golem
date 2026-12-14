-- | Manuscripts with CRLF (root ADR 0685).
module CrlfSpec (tests) where

import Data.ByteString qualified as BS
import Data.Either (fromLeft)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser
import Golem.Parser.AST (Block (..), File (..), Inline (..), Located (..))
import Golem.Parser.Anchor (anchorEnd, anchorPath, anchorStart, anchorV1, resolveAnchorV1)
import Golem.Parser.CST
import Golem.Parser.Read (checkText, readSource)
import Golem.Syntax
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import ParserSpec (fragment)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

fid :: FileId
fid = FileId 0

-- | Every LF as CRLF.
crlf :: Text -> Text
crlf = T.replace "\n" "\r\n"

-- | Every other LF as CRLF, starting with the first.
mixed :: Text -> Text
mixed t = case T.splitOn "\n" t of
  [] -> t
  (p : ps) -> p <> T.concat (zipWith (<>) (cycle ["\r\n", "\n"]) ps)

{- | The AST without its source positions: the shown value with every
span removed, so that only the values are compared.
-}
withoutSpans :: File -> Text
withoutSpans = strip . T.pack . show
  where
    strip t = case T.breakOn "SrcSpan {" t of
      (pre, rest)
        | T.null rest -> pre
        | otherwise -> pre <> strip (T.drop 1 (T.dropWhile (/= '}') rest))

-- | The AST values and the diagnostics without their positions.
meaning :: Text -> (Text, [(DiagnosticCode, Text)])
meaning src = let (f, _, ds) = parseAst fid src in (withoutSpans f, [(diagCode d, diagMessage d) | d <- ds])

-- | Constructs whose values or lines end at a newline.
samples :: [Text]
samples =
  [ "一行目\n二行目\n\n次の段落\n",
    "強制\\\n改行\n",
    "本文 %% 複数行の\nコメント %% 続き\n",
    "本文 %%= 複数行の\n校正 %% 続き\n",
    "```haskell\nmain = pure ()\n  x\n```\n",
    "# 見出し\n\n- 一\n- 二\n  続き\n\n+ 三\n",
    "= 語\n=: 説明\n",
    "| a | b |\n|---|---|\n| 1 | 2 |\n",
    "@label a\n:::\n本文\n\n# 見出し\n:::\n",
    "[ruby x=\"a\\\nb\": 東|とう]\n",
    "[strong: x\n",
    "\\\n",
    "あ\n\n",
    "> 引用の\n> 二行目\n>\n> 次の段落\n\n後\n",
    "```quote\n一\n続き\n\n二\n```\n"
  ]

located :: [Diagnostic] -> [(DiagnosticCode, Int, Int)]
located = map (\d -> (diagCode d, spanStart (diagSpan d), spanEnd (diagSpan d)))

tests :: TestTree
tests =
  testGroup
    "CRLF manuscripts (root ADR 0685)"
    [ testCase "root_adr0685_i1_newlines: LF, CRLF and mixed give the same AST values" $
        mapM_
          ( \src -> do
              let expected = meaning src
              meaning (crlf src) @?= expected
              meaning (mixed src) @?= expected
          )
          samples,
      testProperty "root_adr0685_i1_newlines: the same AST values on arbitrary fragments" $ withTests 300 $ property $ do
        src <- forAll (T.concat <$> Gen.list (Range.linear 0 30) fragment)
        meaning (crlf src) === meaning src
        meaning (mixed src) === meaning src,
      testCase "root_adr0685_i1_newlines: the line after CRLF starts at byte 9, line 1, column 0" $ do
        let src = "絵😀\r\n二行目\n"
            (cst, ds) = parse fid src
        ds @?= []
        [spanStart sp | Positioned sp KText _ (Just "二行目") <- withPositions fid cst] @?= [9]
        offsetToUtf16LineCol (mkLineIndex src) 9 @?= LineCol 1 0
        offsetToLineCol (mkLineIndex src) 9 @?= LineCol 1 0,
      testCase "root_adr0685_i1_newlines: a code line and a comment hold LF" $ do
        let (File _ bs, _, _) = parseAst fid "```\r\na\r\nb\r\n```\r\n\r\n本文 %%= 一\r\n二 %%\r\n"
        case map locValue bs of
          [CodeBlock _ _ ls, Paragraph is] -> do
            map locValue ls @?= ["a", "b"]
            map (\(Located sp _) -> (spanStart sp, spanEnd sp)) ls @?= [(5, 6), (8, 9)]
            [t | ProofComment t <- map locValue is] @?= ["一\n二"]
          other -> assertFailure (show other),
      testCase "root_adr0685_i2_cst: the CST gives back the original text" $
        mapM_
          (\src -> mapM_ (\s -> render (fst (parse fid s)) @?= s) [src, crlf src, mixed src])
          ("あ\r\n\r\n" : samples),
      testCase "root_adr0685_i2_cst: a blank line after a paragraph keeps both CRLF" $ do
        let src = "あ\r\n\r\n"
            (cst, ds) = parse fid src
            (File _ bs, _, _) = parseAst fid src
        ds @?= []
        render cst @?= src
        [t | Positioned _ KNewline _ (Just t) <- withPositions fid cst] @?= ["\r\n", "\r\n"]
        let (lfFile, _, _) = parseAst fid "あ\n\n"
        length bs @?= 1
        withoutSpans (File fid bs) @?= withoutSpans lfFile,
      testProperty "root_adr0685_i2_cst: lossless on arbitrary fragments with CRLF" $ withTests 300 $ property $ do
        src <- forAll (crlf . T.concat <$> Gen.list (Range.linear 0 30) fragment)
        render (fst (parse fid src)) === src,
      testCase "root_adr0685_i2_cst: the ranges of diagnostics and anchors are in the original bytes" $ do
        let src = "漢😀\r\n\r\n  い\r\n"
            bytes = TE.encodeUtf8 src
        -- the extra space starts after two CRLF: 7 + 2 + 2 bytes
        map (\(c, s, _) -> (c, s)) (located (snd (parse fid src))) @?= [(DiagnosticCode "G01011", 11)]
        let range = (11, 12)
        case anchorV1 bytes range of
          Nothing -> assertFailure "no anchor"
          Just a -> do
            case resolveAnchorV1 bytes (anchorPath a) of
              Nothing -> assertFailure "no range"
              Just (s, _) -> (s + anchorStart a, s + anchorEnd a) @?= range
        let prose = TE.encodeUtf8 "絵😀\r\n二行目\r\n\r\n漢字\r\n"
        -- 漢字 starts after 7 + 2 + 9 + 2 + 2 bytes
        case anchorV1 prose (22, 28) of
          Nothing -> assertFailure "no anchor"
          Just a -> do
            Just (s, _) <- pure (resolveAnchorV1 prose (anchorPath a))
            (s + anchorStart a, s + anchorEnd a) @?= (22, 28)
            TE.decodeUtf8 (BS.take (anchorEnd a - anchorStart a) (BS.drop (s + anchorStart a) prose)) @?= "漢字",
      testCase "root_adr0685_i3_bare_cr: G01003 points at the first bare CR" $ do
        let diags = fromLeft [] . readSource fid
        located (diags (TE.encodeUtf8 "あ\r\nい\rう")) @?= [(DiagnosticCode "G01003", 8, 9)]
        located (diags "a\r\nb\r\nc\r") @?= [(DiagnosticCode "G01003", 7, 8)]
        located (diags "\r\n\r") @?= [(DiagnosticCode "G01003", 2, 3)]
        map (map fixTitle . diagFixes) (diags "a\r\nb\rc\n") @?= [["golem fmt で LF に直す"]],
      testCase "root_adr0685_i3_bare_cr: the order of BOM, UTF-8 and CR is kept" $ do
        let diags = fromLeft [] . readSource fid
        located (diags "\xEF\xBB\xBF\&a\r\nb\r") @?= [(DiagnosticCode "G01002", 0, 3)]
        located (diags "a\r\n\xFF\rb") @?= [(DiagnosticCode "G01001", 3, 4)]
        located (diags "a\rb\xFF") @?= [(DiagnosticCode "G01001", 3, 4)],
      testCase "root_adr0685_i3_bare_cr: CRLF alone is read, and checking a text agrees with reading its bytes" $ do
        readSource fid "a\r\nb\r\n" @?= Right "a\r\nb\r\n"
        readSource fid (TE.encodeUtf8 "絵😀\r\n二行目\n") @?= Right "絵😀\r\n二行目\n"
        mapM_
          (\t -> checkText fid t @?= fromLeft [] (readSource fid (TE.encodeUtf8 t)))
          ["本文\r\n", "本文\r", "\xFEFF本文\r\n", "あ\r\nい\rう", "\r\r\n"]
    ]
