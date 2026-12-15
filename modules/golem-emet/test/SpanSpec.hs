{- | The positions of Emet (root ADR 0609): Span, Inline.spanOf,
Block.spanOf, Inline.at and Block.at, the positions of the errors of the
evaluation (E04100, E04101, E04102) and of a pub fn whose value .gm cannot
take (E06101).
-}
module SpanSpec (spanTests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR qualified as D
import Golem.Doc.Validate (inlineSpan)
import Golem.Emet
import Golem.Emet.Gm (functionNamespaces)
import Golem.Emet.IR qualified as IR
import Golem.Eval.Functions (ArgType (..), ExprFunction (..), FunctionNamespace (..))
import Golem.Eval.Value (Value (..))
import Golem.Syntax
import Golem.Syntax.Span (textSegments, tokenOrigins, verbatimOrigins, withOrigins)
import Support (callSpan, callWith, failure, loadMany, nat, ok)
import Test.Tasty
import Test.Tasty.HUnit

-- | A text of five characters at bytes 10 to 15 of the .gm, each character its own byte.
five :: D.Inline
five = D.Text (verbatimOrigins (mkSpan (FileId 1) 10 15) "abcde") "abcde"

-- | A text with an escape: a, then # from the two bytes 21 to 23, then b.
escaped :: D.Inline
escaped =
  let a = verbatimOrigins (mkSpan (FileId 1) 20 21) "a"
      h = tokenOrigins (mkSpan (FileId 1) 21 23)
      b = verbatimOrigins (mkSpan (FileId 1) 23 24) "b"
   in D.Text (withOrigins (concatMap (uncurry textSegments) [(a, "a"), (h, "#"), (b, "b")]) (mkSpan (FileId 1) 20 24)) "a#b"

spanSrc :: Text
spanSrc =
  T.unlines
    [ "import Golem.Inline",
      "import Golem.Block",
      "spanOf :: Inline.Inline -> Nat -> Nat -> Inline.Span",
      "spanOf t s e = Inline.spanOf t s e",
      "blockSpan :: Block.Block -> Inline.Span",
      "blockSpan b = Block.spanOf b",
      "atThen :: Inline.Inline -> Nat -> Nat -> Inline.Inline",
      "atThen t s e = Inline.at (Inline.spanOf t s e) (Inline.Text \"x\")",
      "madeSpan :: Inline.Span",
      "madeSpan = Inline.spanOf (Inline.Text \"xyz\") 0 1",
      "reSpan :: Inline.Inline -> Nat -> Nat -> Inline.Span",
      "reSpan t s e = Inline.spanOf (atThen t s e) 0 1",
      "emptyAt :: Inline.Span",
      "emptyAt = Inline.spanOf (Inline.at (Inline.spanOf (Inline.Text \"y\") 0 1) (Inline.Text \"x\")) 0 1",
      "blockAt :: Block.Block -> Inline.Span",
      "blockAt b = Block.spanOf (Block.at (Block.spanOf b) (Block.Paragraph Nothing []))"
    ]

-- | Calls a function of spanSrc with inlines or blocks that came in, as a filter gives them.
callNodes :: Text -> [IR.Enc Result] -> [Result] -> IO (Either Diagnostic Result)
callNodes f nodes more = do
  let (args, carried) = IR.runEnc (sequence nodes)
      hs = noHandlers {handleNode = IR.hiddenSpan carried}
  callWith hs [("main.emet", spanSrc)] f (map one args <> more)
  where
    one = \case
      RList [x] -> x
      x -> x

inl :: D.Inline -> IR.Enc Result
inl i = IR.encodeInlines [i]

-- | The range a Span stands for, or Nothing for the empty Span.
rangeOf :: Result -> Maybe (Int, Int, Int)
rangeOf = \case
  RCon "$span" [RPrim (VNat f), RPrim (VNat a), RPrim (VNat b)] -> Just (fromIntegral f, fromIntegral a, fromIntegral b)
  RCon "$span" [] -> Nothing
  other -> error ("not a Span: " <> show other)

spanOfFive :: Integer -> Integer -> IO (Maybe (Int, Int, Int))
spanOfFive s e = rangeOf <$> (callNodes "spanOf" [inl five] [nat s, nat e] >>= ok)

spanTests :: TestTree
spanTests =
  testGroup
    "the positions of Emet (root ADR 0609)"
    [ testCase "root ADR 0609 I18: spanOf 2 2 of a text of five characters is the start of the third" $
        spanOfFive 2 2 >>= (@?= Just (1, 12, 12)),
      testCase "root ADR 0609 I18: spanOf 5 5 of a text of five characters is the end of the fifth" $
        spanOfFive 5 5 >>= (@?= Just (1, 15, 15)),
      testCase "root ADR 0609 I18: spanOf 0 0 of an empty text is the start of its range" $ do
        r <- callNodes "spanOf" [inl (D.Text (mkSpan (FileId 1) 7 7) "")] [nat 0, nat 0] >>= ok
        rangeOf r @?= Just (1, 7, 7),
      testCase "root ADR 0609 I2: spanOf 0 5 of a text of five characters is the whole text" $
        spanOfFive 0 5 >>= (@?= Just (1, 10, 15)),
      testCase "root ADR 0609 I2: spanOf of each range of a text maps to its bytes" $
        mapM_ (\(s, e) -> spanOfFive s e >>= (@?= Just (1, 10 + fromInteger s, 10 + fromInteger e))) [(s, e) | s <- [0 .. 4], e <- [s + 1 .. 5]],
      testCase "root ADR 0609 I2: the # of an escape maps to the two bytes of the escape" $ do
        r <- callNodes "spanOf" [inl escaped] [nat 1, nat 2] >>= ok
        rangeOf r @?= Just (1, 21, 23),
      testCase "root ADR 0609 I19: spanOf 0 6 of a text of five characters is one G02355 at the call, with the text as related" $ do
        d <- callNodes "spanOf" [inl five] [nat 0, nat 6] >>= failure
        diagCode d @?= DiagnosticCode "G02355"
        diagSpan d @?= mkSpan (FileId 100) (T.length (fst (T.breakOn "Inline.spanOf t s e" spanSrc))) (T.length (fst (T.breakOn "\nblockSpan ::" spanSrc)))
        diagRelated d @?= [(mkSpan (FileId 1) 10 15, "地の文の原稿の位置")],
      testCase "root ADR 0609 I19: spanOf 3 2 is one G02355" $ do
        d <- callNodes "spanOf" [inl five] [nat 3, nat 2] >>= failure
        diagCode d @?= DiagnosticCode "G02355"
        spanFile (diagSpan d) @?= FileId 100,
      testCase "root ADR 0609 I19: spanOf past the end of a text a filter made is G02355 without a related position" $ do
        d <- callWith noHandlers [("main.emet", spanSrc <> "bad :: Inline.Span\nbad = Inline.spanOf (Inline.Text \"ab\") 1 3\n")] "bad" [] >>= failure
        diagCode d @?= DiagnosticCode "G02355"
        diagRelated d @?= [],
      testCase "root ADR 0609 I6: spanOf of a text made in Emet is the empty Span" $ do
        r <- callWith noHandlers [("main.emet", spanSrc)] "madeSpan" [] >>= ok
        rangeOf r @?= Nothing,
      testCase "root ADR 0609 I6: at gives a text its range, which spanOf 0 1 gives back" $ do
        r <- callNodes "reSpan" [inl five] [nat 1, nat 3] >>= ok
        rangeOf r @?= Just (1, 11, 13),
      testCase "root ADR 0609 I6: at of the empty Span leaves the node as it is" $ do
        r <- callWith noHandlers [("main.emet", spanSrc)] "emptyAt" [] >>= ok
        rangeOf r @?= Nothing,
      testCase "root ADR 0609 I6: a text with at has that range when it is read back" $ do
        let (args, carried) = IR.runEnc (IR.encodeInlines [five])
            hs = noHandlers {handleNode = IR.hiddenSpan carried}
            arg = case args of
              RList [x] -> x
              x -> x
        r <- callWith hs [("main.emet", spanSrc)] "atThen" [arg, nat 1, nat 3] >>= ok
        fmap (map inlineSpan) (IR.decodeInlines carried callSpan (RList [r])) @?= Right [mkSpan (FileId 1) 11 13],
      testCase "root ADR 0609 I6: Block.spanOf gives the range of a block, and Block.at gives it to another" $ do
        let block = D.Block (mkSpan (FileId 1) 30 40) Nothing Nothing (D.Paragraph Nothing [five])
        r <- callNodes "blockSpan" [IR.encodeBlocks [block]] [] >>= ok
        rangeOf r @?= Just (1, 30, 40)
        r' <- callNodes "blockAt" [IR.encodeBlocks [block]] [] >>= ok
        rangeOf r' @?= Just (1, 30, 40),
      testCase "root ADR 0609 I9: E04100 is in the .emet, with the call as related" $ do
        d <- callWith noHandlers [("main.emet", "spin :: Nat -> Nat\nspin n = spin (n + 1)\n")] "spin" [nat 0] >>= failure
        diagCode d @?= DiagnosticCode "E04100"
        spanFile (diagSpan d) @?= FileId 100
        diagRelated d @?= [(callSpan, "呼び出しの元")],
      testCase "root ADR 0609 I9: E04101 is in the .emet, with the call as related" $ do
        d <- callWith noHandlers [("main.emet", "sum :: Int -> Int\nsum 0 = 0\nsum n = n + sum (n - 1)\n")] "sum" [nat 20000] >>= failure
        diagCode d @?= DiagnosticCode "E04101"
        spanFile (diagSpan d) @?= FileId 100
        diagRelated d @?= [(callSpan, "呼び出しの元")],
      testCase "root ADR 0609 I9: E04102 is in the .emet, with the call as related" $ do
        d <- callWith noHandlers [("main.emet", "f :: Nat\nf = a\n  where {\n    a :: Nat\n    a = a + 1\n  }\n")] "f" [] >>= failure
        diagCode d @?= DiagnosticCode "E04102"
        spanFile (diagSpan d) @?= FileId 100
        diagRelated d @?= [(callSpan, "呼び出しの元")],
      testCase "root ADR 0609 I9: a filter's E04101 has the value filter of [[filters]] as related" $ do
        let site = mkSpan (FileId 0) 40 40
        d <- callWith noHandlers {handleCaller = Just site} [("main.emet", "sum :: Int -> Int\nsum 0 = 0\nsum n = n + sum (n - 1)\n")] "sum" [nat 20000] >>= failure
        diagRelated d @?= [(site, "呼び出しの元")],
      testCase "root ADR 0609 I10: a pub fn whose value .gm cannot take is E06101 at the call, with the declaration as related" $ do
        let src = "pub fn same :: a -> a\nsame x = x\n"
        case loadMany [("main.emet", src)] of
          (_, Just p) -> case Map.lookup "same" . fnExpr =<< Map.lookup "main.emet" (functionNamespaces noHandlers p) of
            Just ExprPolymorphic {efCallAtType = callAt} -> case callAt ArgNat [VString "x"] callSpan of
              Left d -> do
                diagCode d @?= DiagnosticCode "E06101"
                diagSpan d @?= callSpan
                map snd (diagRelated d) @?= ["pub fn の宣言"]
                map (spanFile . fst) (diagRelated d) @?= [FileId 100]
              Right v -> assertFailure (show v)
            other -> assertFailure (show (fmap efSignature other))
          (ds, Nothing) -> assertFailure (show ds)
    ]
