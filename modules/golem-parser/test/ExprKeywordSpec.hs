{- | The keyword arguments of a call in the expression context (root ADR
0613, root ADR 0618): the order of the arguments (G01019), a comparison
in a positional argument, the spaces around =, and the spans of the
keyword arguments and of their names.
-}
module ExprKeywordSpec (tests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser
import Golem.Parser.AST
import Golem.Syntax
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog

fid :: FileId
fid = FileId 0

-- | The source of an inline expression of a call.
source :: Text -> Text
source e = "[= " <> e <> "]\n"

-- | The expression of @[= e]@ and the diagnostics of the source.
parsedExpr :: Text -> (Maybe (Located Expr), [Diagnostic])
parsedExpr e =
  let (File _ bs, _, ds) = parseAst fid (source e)
   in (firstExpr bs, ds)
  where
    firstExpr = \case
      [Located _ (Paragraph is)] -> case [x | Located _ (Expr x) <- is] of
        [x] -> Just x
        _ -> Nothing
      _ -> Nothing

-- | The expression of @[= e]@, which must have no diagnostics.
exprOf :: Text -> IO (Located Expr)
exprOf e = case parsedExpr e of
  (Just x, []) -> pure x
  (x, ds) -> assertFailure ("not one expression without diagnostics: " <> show (x, ds))

noSpan :: SrcSpan
noSpan = mkSpan fid 0 0

-- | An expression with every span set to 'noSpan' (root ADR 0618: 0613 I9 compares the ASTs without spans).
unspanned :: Located Expr -> Located Expr
unspanned (Located _ e) = Located noSpan $ case e of
  EArray es -> EArray (map unspanned es)
  EHash kvs -> EHash [(k, unspanned v) | (k, v) <- kvs]
  ECall f es kws -> ECall f (map unspanned es) [Located noSpan (k, unspanned v) | Located _ (k, v) <- kws]
  EUnary o x -> EUnary o (unspanned x)
  EBinary o a b -> EBinary o (unspanned a) (unspanned b)
  ERange a b -> ERange (unspanned a) (unspanned b)
  other -> other

-- | The keyword arguments of an expression, at any depth, outer first.
keywordsIn :: Located Expr -> [Located (Name, Located Expr)]
keywordsIn (Located _ e) = case e of
  EArray es -> concatMap keywordsIn es
  EHash kvs -> concatMap (keywordsIn . snd) kvs
  ECall _ es kws -> kws <> concatMap keywordsIn es <> concatMap (keywordsIn . snd . locValue) kws
  EUnary _ x -> keywordsIn x
  EBinary _ a b -> keywordsIn a <> keywordsIn b
  ERange a b -> keywordsIn a <> keywordsIn b
  _ -> []

-- | The bytes of the source of @[= e]@ in a span.
bytesAt :: Text -> SrcSpan -> BS.ByteString
bytesAt e sp = BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 (source e)))

-- | The span of the keyword argument and that of its name, as offsets.
spansOf :: Located (Name, Located Expr) -> ((Int, Int), (Int, Int))
spansOf kw@(Located sp _) = ((spanStart sp, spanEnd sp), (spanStart (keywordNameSpan kw), spanEnd (keywordNameSpan kw)))

-- | root ADR 0618 I2, I3: the span from the first byte of the name to the end of the value, and the bytes of the name span are the name.
spansHold :: Text -> Located (Name, Located Expr) -> Bool
spansHold e kw@(Located sp (name, value)) =
  bytesAt e sp `startsWith` TE.encodeUtf8 name
    && spanEnd sp == spanEnd (locSpan value)
    && bytesAt e (keywordNameSpan kw) == TE.encodeUtf8 name
  where
    startsWith = flip BS.isPrefixOf

diagCodeText :: Diagnostic -> Text
diagCodeText d = let DiagnosticCode c = diagCode d in c

g01019 :: Text
g01019 = "位置引数は、key=value より前に書きます"

-- | A name of the expression context that is no keyword.
genName :: Gen Text
genName = do
  first <- Gen.element ("abxyz_" :: String)
  rest <- Gen.string (Range.linear 0 4) (Gen.element ("ab01_" :: String))
  pure (T.pack (first : rest))

genSpaces :: Gen Text
genSpaces = Gen.element ["", " ", "  "]

tests :: TestTree
tests =
  testGroup
    "keyword arguments of expression calls (root ADR 0613, root ADR 0618)"
    [ testCase "root ADR 0613 I3: a positional argument after a keyword argument is one G01019, from the comma to the end of the arguments skipped" $ do
        let (x, ds) = parsedExpr "yen(tax=false, 1000)"
        [(diagCodeText d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds] @?= [("G01019", 16, 22)]
        map diagMessage ds @?= [g01019]
        fmap unspanned x @?= Just (unspanned (Located noSpan (ECall "yen" [] [Located noSpan ("tax", Located noSpan (EBool False))]))),
      testCase "root ADR 0613 I3: several arguments after a keyword argument, with commas and brackets inside, are one G01019 and are not in the AST" $ do
        let (x, ds) = parsedExpr "f(1, a=1, 2, g(3, 4), [5, 6], b=2)"
        [(diagCodeText d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds] @?= [("G01019", 11, 36)]
        fmap unspanned x @?= Just (Located noSpan (ECall "f" [Located noSpan (ENat 1)] [Located noSpan ("a", Located noSpan (ENat 1))])),
      testCase "root ADR 0613 I3: G01019 in a call of a namespace and in a nested call; a call without the error has none" $ do
        map diagCodeText (snd (parsedExpr "book.yen(tax=false, 1000)")) @?= ["G01019"]
        map diagCodeText (snd (parsedExpr "f(g(a=1, 2), 3)")) @?= ["G01019"]
        map diagCodeText (snd (parsedExpr "f(1, 2, a=1, b=g(3, c=4))")) @?= [],
      testProperty "root ADR 0613 I8: f(a==b) has one positional argument, the comparison, and no keyword argument" $ property $ do
        a <- forAll genName
        b <- forAll genName
        s1 <- forAll genSpaces
        s2 <- forAll genSpaces
        let e = "f(" <> a <> s1 <> "==" <> s2 <> b <> ")"
        fmap unspanned (fst (parsedExpr e)) === Just (Located noSpan (ECall "f" [Located noSpan (EBinary OpEq (Located noSpan (EVar [a])) (Located noSpan (EVar [b])))] []))
        snd (parsedExpr e) === [],
      testCase "root ADR 0613 I9, root ADR 0618 I5: the spaces around = do not change the AST without spans" $ do
        let same xs = do
              asts <- mapM (fmap unspanned . exprOf) xs
              mapM_ (@?= take 1 asts) [[a] | a <- asts]
        same ["f(a =1)", "f(a= 1)", "f(a=1)", "f(a = 1)"]
        same ["yen(1000, tax = false)", "yen(1000, tax=false)"]
        x <- exprOf "f(a=1)"
        unspanned x @?= Located noSpan (ECall "f" [] [Located noSpan ("a", Located noSpan (ENat 1))]),
      testCase "root ADR 0618 I2, I3: the spans of the boundary inputs" $ do
        empty <- exprOf "f()"
        keywordsIn empty @?= []
        one <- exprOf "f(a=1)"
        map spansOf (keywordsIn one) @?= [((5, 8), (5, 6))]
        spaced <- exprOf "f(tax = false)"
        map spansOf (keywordsIn spaced) @?= [((5, 16), (5, 8))]
        two <- exprOf "f(1, x=2, y=3)"
        map spansOf (keywordsIn two) @?= [((8, 11), (8, 9)), ((13, 16), (13, 14))]
        nested <- exprOf "f(g(x=1), y=2)"
        map spansOf (keywordsIn nested) @?= [((13, 16), (13, 14)), ((7, 10), (7, 8))]
        mapM_
          (\e -> exprOf e >>= \x -> mapM_ (\kw -> assertBool (show (e, kw)) (spansHold e kw)) (keywordsIn x))
          ["f(a=1)", "f(tax = false)", "f(a =1)", "f(a= 1)", "f(1, x=2, y=3)", "f(g(x=1), y=2)", "book.yen(1000, unit=\"円\", tax=1 > 2)"],
      testProperty "root ADR 0618 I2, I3, I5: any spaces around = keep the spans of the names and the AST without spans" $ property $ do
        names <- forAll (Gen.list (Range.linear 1 3) genName)
        spaced <- forAll (traverse (const ((,) <$> genSpaces <*> genSpaces)) names)
        let call ss = "f(1, " <> T.intercalate ", " [n <> a <> "=" <> b <> "[1, 2]" | (n, (a, b)) <- zip names ss] <> ")"
            e = call spaced
            plain = call (map (const ("", "")) names)
        case (parsedExpr e, parsedExpr plain) of
          ((Just x, []), (Just y, [])) -> do
            map (fst . locValue) (keywordsIn x) === names
            assert (all (spansHold e) (keywordsIn x))
            unspanned x === unspanned y
          other -> do
            annotateShow other
            failure,
      testCase "G01019 of the expression context has its own message, and that of the command arguments is unchanged" $ do
        labelCode (Just "call_arg_order") @?= ("G01019", g01019)
        fst (labelCode (Just "arg_order")) @?= "G01019"
    ]
