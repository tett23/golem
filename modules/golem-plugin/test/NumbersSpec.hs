{- | The numbers between the host and a plugin (docs/adr ADR 0101): the
arguments of the three number types as a plugin receives them, and the
floats a plugin writes in a deferred expression.
-}
module NumbersSpec (numberTests) where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (Term (..), decodeTerm)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.Cbor (documentTerm)
import Golem.Doc.IR hiding (abiVersion)
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Parser.AST qualified as A
import Golem.Plugin
import Golem.Syntax
import Golem.TestSupport.Wat (needsWat2wasm, watToWasm)
import Support (callSpan, cbor)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

load :: FilePath -> IO Plugin
load name = do
  src <- TIO.readFile ("test/plugins/" <> name)
  wasm <- watToWasm src >>= either (assertFailure . T.unpack) pure
  loadPlugin wasm >>= either (assertFailure . show) pure

-- | fixed.wat answering every call with the response; shout and upper.
answering :: ByteString -> IO Plugin
answering response = do
  src <- TIO.readFile "test/plugins/fixed.wat"
  let describe = cbor (TMap [(TString "commands", TList [TString "shout"]), (TString "filters", TList [TString "upper"])])
      escape = T.pack . concatMap (printf "\\%02x") . BS.unpack
      filled =
        T.replace "{{ABI}}" (T.pack (show abiVersion))
          . T.replace "{{DESCRIBE}}" (escape describe)
          . T.replace "{{DESCRIBE_LEN}}" (T.pack (show (BS.length describe)))
          . T.replace "{{RESPONSE}}" (escape response)
          . T.replace "{{RESPONSE_LEN}}" (T.pack (show (BS.length response)))
          $ src
  wasm <- watToWasm filled >>= either (assertFailure . T.unpack) pure
  loadPlugin wasm >>= either (assertFailure . show) pure

-- | The values of the positional arguments of a command request as echo.wat sends them back.
argumentsSent :: Plugin -> [Value] -> IO [Term]
argumentsSent p vs = (\args -> [v | TList [_, v] <- args]) <$> argumentTerms p (map PluginPositional vs)

-- | The arguments of a command request as echo.wat sends them back.
argumentTerms :: Plugin -> [PluginArg] -> IO [Term]
argumentTerms p as = do
  req <- either (assertFailure . show) pure (commandRequest p "echo" as [] callSpan)
  out <- either (assertFailure . show) pure (invokeRaw p req)
  case deserialiseFromBytes decodeTerm (BL.fromStrict out) of
    Right (_, TList [_, _, TList args, _, _, _, _]) -> pure args
    other -> assertFailure (show other)

{- | The @value@ of the CDDL read back, as a plugin reads its arguments
(docs/adr ADR 0113): an integer as 'VInt', a rational of tag 30 in
lowest terms, and a range as a map of exactly first and last whose first
is not after its last. The host writes values and never reads them; this
is the reading the schema asks of a plugin, the oracle of 'valueTerm' in
the tests (root ADR 0495).
-}
termValue :: Term -> Either Text Value
termValue = \case
  TInt i -> Right (VInt (toInteger i))
  TInteger i | inInt64 i -> Right (VInt i)
  TTagged 30 (TList [n, d])
    | Just a <- int64 n, Just b <- int64 d, b >= 1, gcd a b == 1 -> Right (VRat (fromInteger a / fromInteger b))
  TString t -> Right (VString t)
  TBool b -> Right (VBool b)
  TNull -> Right VNil
  TList ts -> VArray <$> mapM termValue ts
  TMap kvs -> case kvs of
    [(TString "first", f), (TString "last", l)]
      | Just a <- int64 f, Just b <- int64 l -> if a > b then Left "範囲の first が last より大きくなっています" else Right (VRange a b)
    _ -> Left "範囲のキーは first と last の二つです"
  _ -> Left "値の形が不正です"
  where
    int64 = \case
      TInt i -> Just (toInteger i)
      TInteger i | fitsInt64 i -> Just i
      _ -> Nothing
    fitsInt64 i = i >= -9223372036854775808 && i <= 9223372036854775807

-- | A reason of 'termValue' as an error of a plugin, to compose with 'valueTerm'.
first' :: Either Text Value -> Either PluginError Value
first' = either (Left . BadOutput) Right

-- | A deferred expression with its term replaced by the given one.
deferredWith :: Term -> Term
deferredWith e = TList [TList [TInt 11, spanT, e]]
  where
    spanT = TList [TInt 1, TInt 10, TInt 20]

floatExpr :: Term -> Term
floatExpr = TList . ([TInt 1, TList [TInt 1, TInt 10, TInt 20]] <>) . pure

numberTests :: TestTree
numberTests =
  testGroup
    "numbers between the host and a plugin (docs/adr ADR 0101)"
    [ needsWat2wasm $ testCase "root ADR 0479 A2, I4: an actual Wasm plugin returns both TCY contents" $ do
        let value = TTagged 30 (TList [TInt 1, TInt 3])
            inline = TList [TInt 8, TList [TInt 1, TInt 10, TInt 20], TList [TInt 1, value]]
            literal = TList [TInt 8, TList [TInt 1, TInt 10, TInt 20], TList [TInt 0, TString "001"]]
        p <- answering (cbor (TList [TList [literal, inline], TList []]))
        fmap fst (callCommand p "shout" [] [] callSpan) @?= Right [Tcy callSpan (TcyLiteral "001"), Tcy callSpan (TcyNumber (1 % 3))],
      needsWat2wasm $ testCase "root ADR 0479 I3, I4: actual Wasm rejects legacy and malformed TCY" $
        mapM_
          ( \inline -> do
              p <- answering (cbor (TList [TList [inline], TList []]))
              case callCommand p "shout" [] [] callSpan of
                Left (BadOutput _) -> pure ()
                other -> assertFailure (show other)
          )
          [ TList [TInt 8, TList [TInt 1, TInt 10, TInt 20], TString "001"],
            TList [TInt 9, TList [TInt 1, TInt 10, TInt 20], TTagged 30 (TList [TInt 12, TInt 1]), TInt 2],
            TList [TInt 8, TList [TInt 1, TInt 10, TInt 20], TList [TInt 1, TTagged 30 (TList [TInt 2, TInt 4])]]
          ],
      needsWat2wasm $ testCase "root ADR 0478 I6: actual Wasm plugin rejects malformed rational Number payloads" $
        mapM_
          ( \value -> do
              let inline = TList [TInt 9, TList [TInt 1, TInt 10, TInt 20], value, TNull]
              p <- answering (cbor (TList [TList [inline], TList []]))
              case callCommand p "shout" [] [] callSpan of
                Left (BadOutput _) -> pure ()
                other -> assertFailure (show other)
          )
          [TInt 1, TTagged 30 (TList [TInt 1, TInt 0]), TTagged 30 (TList [TInt 1, TInt (-1)]), TTagged 30 (TList [TInt 2, TInt 4]), TTagged 30 (TList [TInteger (2 ^ (63 :: Int)), TInt 1])],
      needsWat2wasm $ testCase "a rational argument is tag 30, an integral one too; a natural number is an integer" $ do
        p <- load "echo.wat"
        args <- argumentsSent p [VRat (1 % 2), VRat 5, VNat 5, VInt (-5)]
        args @?= [TTagged 30 (TList [TInt 1, TInt 2]), TTagged 30 (TList [TInt 5, TInt 1]), TInt 5, TInt (-5)],
      -- docs/adr ADR 0113
      needsWat2wasm $ testCase "a range argument is the map of first and last" $ do
        p <- load "echo.wat"
        args <- argumentsSent p [VRange 1 3, VArray [VRange (-2) 5]]
        args @?= [TMap [(TString "first", TInt 1), (TString "last", TInt 3)], TList [TMap [(TString "first", TInt (-2)), (TString "last", TInt 5)]]],
      testCase "docs/adr ADR 0113, root ADR 0495 I3: the value of the CDDL is read back, and a wrong range is no value" $ do
        termValue (TMap [(TString "first", TInt 1), (TString "last", TInt 3)]) @?= Right (VRange 1 3)
        termValue (TMap [(TString "first", TInt 4), (TString "last", TInt 3)]) @?= Left "範囲の first が last より大きくなっています"
        termValue (TMap [(TString "first", TInt 1)]) @?= Left "範囲のキーは first と last の二つです"
        termValue (TMap [(TString "first", TInt 1), (TString "end", TInt 3)]) @?= Left "範囲のキーは first と last の二つです"
        termValue (TMap [(TString "first", TInt 1), (TString "last", TInt 3), (TString "step", TInt 1)]) @?= Left "範囲のキーは first と last の二つです"
        mapM_ (\v -> (v, valueTerm v >>= first' . termValue) @?= (v, Right v)) [VInt 3, VRat (1 % 2), VString "a", VBool True, VNil, VArray [VInt 1, VRange 2 3]],
      needsWat2wasm $ testCase "a keyword argument is [1, key, value] in the order of the source (golem-doc.cddl, docs/adr/0110)" $ do
        p <- load "echo.wat"
        args <- argumentTerms p [PluginPositional (VNat 1), PluginKeyword "style" (VString "tcy"), PluginPositional (VString "x")]
        args @?= [TList [TInt 0, TInt 1], TList [TInt 1, TString "style", TString "tcy"], TList [TInt 0, TString "x"]],
      needsWat2wasm $ testCase "a keyword argument first and a positional one after it keep their order (docs/adr/0110)" $ do
        p <- load "echo.wat"
        args <- argumentTerms p [PluginKeyword "n" (VNat 3), PluginPositional (VBool True)]
        args @?= [TList [TInt 1, TString "n", TInt 3], TList [TInt 0, TBool True]],
      needsWat2wasm $ testCase "a double in the answer is its exact rational, equal to the one of the request" $ do
        let half = DeferredExpr (A.Located callSpan (A.ERat (1 % 2)))
        p <- answering (cbor (TList [deferredWith (floatExpr (TDouble 0.5)), TList []]))
        fmap fst (callCommand p "shout" [] [[Deferred callSpan half]] callSpan) @?= Right [Deferred callSpan half],
      needsWat2wasm $ testCase "a double whose rational the request does not have is a DeferredExpr not in it" $ do
        let half = DeferredExpr (A.Located callSpan (A.ERat (1 % 2)))
        p <- answering (cbor (TList [deferredWith (floatExpr (TDouble 1e-300)), TList []]))
        callCommand p "shout" [] [[Deferred callSpan half]] callSpan @?= Left (BadOutput "要求にない DeferredExpr を含んでいます"),
      needsWat2wasm $ testCase "NaN and the infinities in the answer of a command" $
        mapM_
          ( \(t, v) -> do
              p <- answering (cbor (TList [deferredWith (floatExpr t), TList []]))
              callCommand p "shout" [] [] callSpan @?= Left (NonFiniteFloat v)
          )
          nonFinite,
      needsWat2wasm $ testCase "NaN and the infinities in the answer of a filter" $
        mapM_
          ( \(t, v) -> do
              let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])]
                  body = TList [TInt 10, TNull, deferredWith (floatExpr t)]
              docT <- case documentTerm doc of
                TList [ver, f, TList [TList [s, l, g, _]]] -> pure (TList [ver, f, TList [TList [s, l, g, body]]])
                other -> assertFailure (show other)
              p <- answering (cbor (TList [docT, TList []]))
              applyFilter p "upper" doc @?= Left (NonFiniteFloat v)
          )
          nonFinite,
      -- the audit of 2026-10-28, F-02 and F-09: the decoder rejects what the
      -- types Rational and Natural cannot hold, before Golem.Doc.Validate
      needsWat2wasm $ testCase "a rational not in lowest terms in the answer is rejected by the decoder" $ do
        p <- answering (cbor (TList [deferredWith (TList [TInt 13, TList [TInt 1, TInt 10, TInt 20], TTagged 30 (TList [TInt 2, TInt 4])]), TList []]))
        callCommand p "shout" [] [] callSpan @?= Left (BadOutput "スキーマに合いません: 有理数が既約ではありません"),
      needsWat2wasm $ testCase "a negative natural number in the answer is rejected by the decoder" $ do
        p <- answering (cbor (TList [TList [TList [TInt 18, TList [TInt 1, TInt 10, TInt 20], TNull, TInt (-1)]], TList []]))
        callCommand p "shout" [] [] callSpan @?= Left (BadOutput "スキーマに合いません: 自然数"),
      needsWat2wasm $ testCase "the reason of a float without a finite value" $
        describePluginError (NonFiniteFloat "NaN") @?= "遅延した式に有限でない浮動小数点数（NaN）があります",
      needsWat2wasm $ testCase "nonfinite.wat answers a command and a filter with NaN, Infinity and -Infinity" $ do
        p <- load "nonfinite.wat"
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])]
        mapM_
          ( \(name, v) -> do
              callCommand p name [] [] callSpan @?= Left (NonFiniteFloat v)
              applyFilter p name doc @?= Left (NonFiniteFloat v)
          )
          [("nan", "NaN"), ("inf", "Infinity"), ("ninf", "-Infinity")]
    ]
  where
    nonFinite = [(TDouble (0 / 0), "NaN"), (TDouble (1 / 0), "Infinity"), (TDouble (negate (1 / 0)), "-Infinity"), (TFloat (1 / 0), "Infinity"), (THalf (0 / 0), "NaN")]
