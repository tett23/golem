{- | golem-parser ADR 0016: Golem.Parser.Convert reads the green tree of
peg-hs. positionedConvert is the conversion that walked the positioned
view (syntaxChildrenWithTokens) before the ADR, kept here to compare the
two on the result of the same parser.
-}
module GreenConvertSpec (tests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Parser (parse)
import Golem.Parser.CST
import Golem.Parser.Convert (convert, kindForRule, kindForToken)
import Golem.Parser.Generated qualified as G
import Golem.Syntax
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import ParserSpec (fragment)
import Peg.Runtime.Syntax qualified as P
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog

-- | The conversion before golem-parser ADR 0016, over the positioned view.
positionedConvert :: P.SyntaxNode -> Node
positionedConvert root
  | G.nameOfSyntaxKind (P.syntaxKind root) == "File" = node NFile (children root)
  | otherwise = node NFile (element (P.NodeElement root))
  where
    children n = joinMath (concatMap element (P.syntaxChildrenWithTokens n))
    -- the TeX of a line of a formula is one token (root ADR 0784)
    joinMath = \case
      ElemToken (Token KMathText a) : ElemToken (Token KMathText b) : rest -> joinMath (token KMathText (a <> b) : rest)
      e : rest -> e : joinMath rest
      [] -> []
    element = \case
      P.TokenElement t -> [token (kindForToken (G.nameOfSyntaxKind (P.tokenKind t))) (P.tokenText t)]
      P.NodeElement m -> case kindForRule (G.nameOfSyntaxKind (P.syntaxKind m)) of
        Just k -> [ElemNode (node k (children m))]
        Nothing -> children m

-- | Every node and token with its kind and UTF-8 byte range, in order.
ranges :: Node -> [(Either SyntaxKind SyntaxKind, Int, Int)]
ranges = go 0
  where
    go start n =
      (Left (nodeKind n), start, start + nodeWidth n)
        : concat (zipWith child (scanl (+) start (map elementWidth (nodeChildren n))) (nodeChildren n))
    child offset = \case
      ElemNode m -> go offset m
      ElemToken t -> [(Right (tokKind t), offset, offset + elementWidth (ElemToken t))]

-- | I1: the two conversions agree, and the ranges are those of the bytes.
sameTree :: Text -> Assertion
sameTree src = do
  let (tree, _) = G.parseSyntaxRecover (False, False, False) src
      green = convert tree
      positioned = positionedConvert tree
      bytes = TE.encodeUtf8 src
  green @?= positioned
  ranges green @?= ranges positioned
  render green @?= src
  mapM_
    ( \case
        (Right _, s, e) -> assertBool "a token lies inside the input" (0 <= s && s <= e && e <= BS.length bytes)
        (Left _, s, e) -> assertBool "a node lies inside the input" (0 <= s && s <= e && e <= BS.length bytes)
    )
    (ranges green)
  mapM_
    ( \p -> case posText p of
        Just t ->
          let s = posSpan p
           in BS.take (spanEnd s - spanStart s) (BS.drop (spanStart s) bytes) @?= TE.encodeUtf8 t
        Nothing -> pure ()
    )
    (withPositions (FileId 0) green)

{- | I2: Golem.Parser.parse computes the diagnostics from the CST and the
syntax errors of the parser, so with the recovered tree of the positioned
conversion they are those before the ADR. They stay in order and inside
the input.
-}
sameDiagnostics :: Text -> Assertion
sameDiagnostics src = do
  let (tree, _) = G.parseSyntaxRecover (False, False, False) src
      (cst, diags) = parse (FileId 0) src
      starts = map (spanStart . diagSpan) diags
  cst @?= positionedConvert tree
  assertBool "the diagnostics are in order" (and (zipWith (<=) starts (drop 1 starts)))
  assertBool "the diagnostics lie inside the input" (all (\d -> spanEnd (diagSpan d) <= BS.length (TE.encodeUtf8 src)) diags)

-- | The inputs of the table of golem-parser ADR 0016.
inputs :: [Text]
inputs =
  [ "",
    "   ",
    " \t \n",
    "\t本文\n\n",
    "日本語の本文と[= 1 + 2 * (3 - 4)]の式。\n",
    "日本語の本文と[= 1 + 2 * (3 - 5)]の式。\n",
    "閉じ括弧を欠く[= (1 + 2]式。\n",
    "[= (1 + ",
    "[cmd a=1 *[x\n",
    "::: note\n本文\n"
  ]

-- | The two books of the samples.
books :: [FilePath]
books = ["../../samples" </> "tempest" </> "tempest.gm", "../../samples" </> "kanikosen" </> "kanikosen.gm"]

tests :: TestTree
tests =
  testGroup
    "golem-parser ADR 0016"
    [ testCase "golem-parser_adr0016_i1_table: the green and positioned conversions build the same CST" $
        mapM_ sameTree inputs,
      testCase "golem-parser_adr0016_i1_books: the two books convert alike" $
        mapM_ (\f -> TIO.readFile f >>= sameTree) books,
      testProperty "golem-parser_adr0016_i1_fragments: concatenations of fragments convert alike" $
        property $ do
          src <- forAll (T.concat <$> Gen.list (Range.linear 0 12) fragment)
          declared <- forAll ((,,) <$> Gen.bool <*> Gen.bool <*> Gen.bool)
          let (tree, _) = G.parseSyntaxRecover declared src
          convert tree === positionedConvert tree,
      testCase "golem-parser_adr0016_i2_table: the recovered tree and the diagnostics are kept" $
        mapM_ sameDiagnostics inputs,
      testProperty "golem-parser_adr0016_i2_fragments: the recovered tree of parse is that of the positioned conversion" $
        property $ do
          src <- forAll (T.concat <$> Gen.list (Range.linear 0 12) fragment)
          fst (parse (FileId 0) src) === positionedConvert (fst (G.parseSyntaxRecover (False, False, False) src))
    ]
