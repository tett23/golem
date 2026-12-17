{- | The expanded size of the values Emet returns to .gm (root ADR 0612):
the size of a value as a tree without sharing, compared with the limit of
the call before the value is read back, E04103 when it is over.

The expanded size of a value is the smallest limit that 'withinSpread'
takes it within; the tests find it so, and compute no size of their own.
-}
module SpreadSpec (spreadTests, lengthsFor, paragraph, paragraphBase, sharedList) where

import Control.Exception (evaluate)
import Control.Monad (void)
import Data.Either (fromLeft)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR qualified as D
import Golem.Emet
import Golem.Emet.Gm (filterFuel, filterOf, functionNamespaces, separatorFunction, withinSpread)
import Golem.Eval.Functions (BlockFunction (..), CommandCall (..), CommandHandler (..), ExprFunction (..), FunctionNamespace (..), InlineFunction (..))
import Golem.Eval.Value (Value (..))
import Golem.Syntax
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support (callSpan, loadMany, ok)
import Support qualified as S
import System.Mem (getAllocationCounter, setAllocationCounter)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

-- | The expanded size of a value: the smallest limit 'withinSpread' takes it within.
spreadOf :: Result -> Integer
spreadOf v = search 0 (upper 1)
  where
    upper n = if withinSpread n v then n else upper (n * 2)
    -- the smallest in (lo, hi] that takes the value within, withinSpread hi v being true
    search lo hi
      | hi - lo <= 1 = hi
      | otherwise =
          let mid = (lo + hi) `div` 2
           in if withinSpread mid v then search lo mid else search mid hi

str :: Text -> Result
str = RPrim . VString

-- | A small value of the four kinds of the definition.
genResult :: Gen Result
genResult =
  Gen.recursive
    Gen.choice
    [ str <$> Gen.text (Range.linear 0 5) Gen.alpha,
      RChar <$> Gen.alpha,
      pure (RPrim (VBool True))
    ]
    [ RList <$> Gen.list (Range.linear 0 4) genResult,
      RTuple <$> Gen.list (Range.linear 0 3) genResult,
      RCon "C" <$> Gen.list (Range.linear 0 3) genResult
    ]

-- | The same value, each node made again: nothing in it is shared.
rebuilt :: Result -> Result
rebuilt = \case
  RPrim (VString s) -> RPrim (VString (T.copy s))
  RPrim v -> RPrim v
  RChar c -> RChar c
  RCon k fs -> RCon (T.copy k) (map rebuilt fs)
  RList xs -> RList (map rebuilt xs)
  RTuple xs -> RTuple (map rebuilt xs)
  RFun -> RFun

-- | A value with its subtree put in twice, shared.
sharing :: Result -> Result
sharing v = RList [v, v]

-- | The program of main.emet; fails the test when it does not load.
program :: Text -> IO Program
program src = case loadMany [("main.emet", src)] of
  (ds, Just p) | not (any isError ds) -> pure p
  (ds, _) -> assertFailure (show ds) >> fail "unreachable"

namespace :: Program -> IO FunctionNamespace
namespace p = maybe (assertFailure "no main.emet" >> fail "unreachable") pure (Map.lookup "main.emet" (functionNamespaces noHandlers p))

-- | The export of a name of main.emet.
exportOf :: Program -> Text -> IO Export
exportOf p name = case [e | e <- Map.findWithDefault [] "main.emet" (programExports p), exName e == name] of
  e : _ -> pure e
  [] -> assertFailure ("no export " <> T.unpack name) >> fail "unreachable"

-- | The value a function of main.emet returns, as the evaluation gives it.
valueOf :: Text -> Text -> IO Result
valueOf src f = S.call src f [] >>= ok

codesOf :: [Diagnostic] -> [Text]
codesOf ds = [c | DiagnosticCode c <- map diagCode ds]

{- | The lengths of the strings of a list of elements whose expanded size
is the base of one and the length of its string, n of length m and one
more, so that the list is of the expanded size given.
-}
lengthsFor :: Integer -> Integer -> Integer -> (Integer, Integer)
lengthsFor base m total =
  let items = total - 1
      n = (items - base) `div` (base + m)
   in (n, items - n * (base + m) - base)

-- | A string literal of so many characters.
literal :: Integer -> Text
literal n = "\"" <> T.replicate (fromInteger n) "a" <> "\""

{- | Elements shared n times and one more, of a constructor given its
string (the source of an expression of the type of the elements).
-}
sharedList :: (Text -> Text) -> Text -> Integer -> Integer -> Integer -> Text
sharedList make ty n m m' =
  T.unlines
    [ "big :: String",
      "big = " <> literal m,
      "pick :: " <> ty <> " -> Int -> " <> ty,
      "pick x i = x",
      "items :: List " <> ty,
      "items = List.map (pick (" <> make "big" <> ")) (List.range 1 " <> T.pack (show n) <> ") ++ [" <> make (literal m') <> "]"
    ]

paragraph :: Text -> Text
paragraph s = "Block.Paragraph Nothing (Inline.text " <> s <> ")"

-- | The base of a paragraph: the expanded size of a paragraph of one character, less the character.
paragraphBase :: IO Integer
paragraphBase = subtract 1 . spreadOf <$> valueOf "import Golem.Inline\nimport Golem.Block\none :: Block.Block\none = Block.Paragraph Nothing (Inline.text \"a\")\n" "one"

-- | A handler of the commands of a filter that calls none.
noCommands :: CommandHandler
noCommands = CommandHandler Set.empty Map.empty Set.empty (\_ _ _ _ -> CommandCall [] [] 0 noCommands)

-- | The place of the value filter of an item of [[filters]], or of the command of a separator style.
site :: SrcSpan
site = mkSpan (FileId 0) 40 40

-- | A function nesting a text so that it holds 2^k of it, shared.
nestSource :: Int -> Text
nestSource k =
  T.unlines
    [ "import Golem.Inline",
      "pub inline big :: Inlines",
      "big = [nest " <> T.pack (show k) <> " (Inline.Text \"a\")]",
      "nest :: Int -> Inline.Inline -> Inline.Inline",
      "nest k t",
      "  | k <= 0 = t",
      "  | otherwise = nest (k - 1) (Inline.Lang \"ja\" [t, t])"
    ]

inlineOf :: Program -> Text -> IO InlineFunction
inlineOf p name = namespace p >>= maybe (assertFailure ("no inline " <> T.unpack name) >> fail "unreachable") pure . Map.lookup name . fnInline

blockOf :: Program -> Text -> IO BlockFunction
blockOf p name = namespace p >>= maybe (assertFailure ("no block " <> T.unpack name) >> fail "unreachable") pure . Map.lookup name . fnBlock

-- | The metered call of an inline command without arguments.
meteredInline :: InlineFunction -> Maybe Int64 -> (Either [Diagnostic] [D.Inline], [Diagnostic], Int64)
meteredInline f limit = case f of
  MeteredInlineFunction {ifCallMetered = c} -> c limit [] [] callSpan
  InlineFunction {} -> (Left [], [], -1)

meteredBlock :: BlockFunction -> Maybe Int64 -> Either [Diagnostic] Int
meteredBlock f limit = case f of
  MeteredBlockFunction {bfCallMetered = c} -> let (r, _, _) = c limit [] Nothing [] callSpan in length <$> r
  DrawingBlockFunction {bfCallDrawing = c} -> fmap (const 1) (fst (c limit [] Nothing [] callSpan))
  BlockFunction {} -> Left []

-- | One E04103, from the declaration in main.emet, with the caller as related.
assertE04103 :: SrcSpan -> Int64 -> Text -> [Diagnostic] -> Assertion
assertE04103 caller limit name ds = case ds of
  [d] -> do
    diagCode d @?= DiagnosticCode "E04103"
    spanFile (diagSpan d) @?= FileId 100
    diagRelated d @?= [(caller, "呼び出しの元")]
    assertBool (show (diagMessage d)) (("関数が返した値の延べの大きさが上限（" <> T.pack (show limit) <> "）を超えました: " <> name <> "（main.emet:") `T.isPrefixOf` diagMessage d)
  _ -> assertFailure (show ds)

spreadTests :: TestTree
spreadTests =
  testGroup
    "the expanded size of the values Emet returns to .gm (root ADR 0612)"
    [ testProperty "root ADR 0612 I1: a value shared and the same value made again are of the same expanded size" $ property $ do
        v <- forAll genResult
        spreadOf (sharing v) === spreadOf (RList [v, rebuilt v])
        spreadOf v === spreadOf (rebuilt v),
      testCase "root ADR 0612 I1, I5: the expanded size of the four kinds of the definition, counted by hand" $ do
        -- strings: 1 and the characters
        map (spreadOf . str) ["", "a", "abc", "あい"] @?= [1, 2, 4, 3]
        -- the other atoms and characters: 1
        map spreadOf [RPrim (VBool False), RChar 'x', RPrim (VSymbol "s")] @?= [1, 1, 1]
        -- lists and tuples: 1 and the elements
        map spreadOf [RList [], RList [str "ab"], RTuple [RChar 'x', str ""], RList [RList [], RList []]] @?= [1, 4, 3, 3]
        -- constructors: 1 and the fields
        map spreadOf [RCon "Nothing" [], RCon "Just" [str "a"], RCon "P" [RCon "Q" [], RList [RChar 'c']]] @?= [1, 3, 4]
        -- the limit is an Integer: past 2^63, 2^64 and 2^100 nothing wraps round
        let v = RList [str "abc"]
        [withinSpread l v | l <- [2 ^ (63 :: Int), 2 ^ (64 :: Int), 2 ^ (100 :: Int), 4, 5]] @?= [True, True, True, False, True]
        [withinSpread l v | l <- [0, -1, -(2 ^ (64 :: Int))]] @?= [False, False, False],
      testCase "root ADR 0612 I3, I5: a value of an expanded size past 2^70, shared, is over 2^64 and within no limit of Int64" $ do
        p <- program (nestSource 70)
        f <- inlineOf p "big"
        let (r, _, _) = meteredInline f (Just 1000)
        either codesOf (const []) r @?= ["E04103"],
      testCase "root ADR 0612 I2, I3, I9: an inline command of an expanded size of the limit passes as before, one more is E04103 alone" $ do
        let src = "import Golem.Inline\n" <> sharedList ("Inline.Text " <>) "Inline.Inline" 40 50 7 <> "pub inline many :: Inlines\nmany = items\n"
        s <- spreadOf <$> valueOf src "many"
        p <- program src
        f <- inlineOf p "many"
        let (whole, ws, spent) = meteredInline f Nothing
            atLimit = meteredInline f (Just (fromInteger s))
            (over, _, _) = meteredInline f (Just (fromInteger s - 1))
        assertBool ("the steps are under the limit: " <> show (spent, s)) (toInteger spent < s - 1)
        fmap length whole @?= Right 41
        atLimit @?= (whole, ws, spent)
        assertE04103 callSpan (fromInteger s - 1) "many" (fromLeft [] over),
      testCase "root ADR 0612 I2, I3, I9: a block command of an expanded size of the limit passes, one more is E04103 alone" $ do
        let src = "import Golem.Inline\nimport Golem.Block\n" <> sharedList paragraph "Block.Block" 40 50 7 <> "pub block many :: Blocks\nmany = items\n"
        s <- spreadOf <$> valueOf src "many"
        p <- program src
        f <- blockOf p "many"
        meteredBlock f Nothing @?= Right 41
        meteredBlock f (Just (fromInteger s)) @?= Right 41
        either codesOf (const []) (meteredBlock f (Just (fromInteger s - 1))) @?= ["E04103"],
      testCase "root ADR 0612 I2, I3, I9: a block command of a drawing of an expanded size of the limit passes, one more is E04103 alone" $ do
        let path = "Layout.Path Nothing Nothing [Layout.MoveTo 0 0, Layout.LineTo 30 0, Layout.ClosePath]"
            src =
              T.unlines
                [ "import Golem.Layout",
                  "pick :: Layout.Item -> Int -> Layout.Item",
                  "pick x i = x",
                  "pub block fig :: Layout.Drawing",
                  "fig = Layout.Drawing 50 50 \"alt\" (List.map (pick (" <> path <> ")) (List.range 1 40))"
                ]
        s <- spreadOf <$> valueOf src "fig"
        p <- program src
        f <- blockOf p "fig"
        meteredBlock f Nothing @?= Right 1
        meteredBlock f (Just (fromInteger s)) @?= Right 1
        either codesOf (const []) (meteredBlock f (Just (fromInteger s - 1))) @?= ["E04103"],
      testCase "root ADR 0612 I2, I3, I9: a pub fn of the expanded size of the limit of a call passes, one more is E04103 and no value" $ do
        let limit = toInteger stepLimit
            (n, m') = lengthsFor 1 10000 limit
            source m'' = sharedList id "String" n 10000 m'' <> "pub fn rep :: List String\nrep = items\n"
        -- 9999 strings of 10000 characters: 1 + 9999 × 10001
        (n, m') @?= (9998, 10000)
        let callRep m'' = do
              p <- program (source m'')
              ns <- namespace p
              case Map.lookup "rep" (fnExpr ns) of
                Just ExprFunction {efCall = c} -> pure (c [] callSpan)
                _ -> assertFailure "no pub fn rep" >> fail "unreachable"
        atLimit <- callRep m'
        case atLimit of
          Right (VArray xs) -> length xs @?= 9999
          other -> assertFailure (show (void other))
        over <- callRep (m' + 1)
        case over of
          Left d -> assertE04103 callSpan stepLimit "rep" [d]
          Right _ -> assertFailure "a value past the limit",
      testCase "root ADR 0612 I2, I3, I7, I9: a separator definition of the expanded size of the limit passes, one more is E04103 at the command of style.toml" $ do
        base <- paragraphBase
        let limit = toInteger stepLimit
            (n, m') = lengthsFor base 10000 limit
            source m'' = "import Golem.Inline\nimport Golem.Block\n" <> sharedList paragraph "Block.Block" n 10000 m'' <> "pub block sep :: Blocks\nsep = items\n"
            callSep m'' = do
              p <- program (source m'')
              e <- exportOf p "sep"
              pure (bfCall (separatorFunction noHandlers p site e) [] Nothing [] callSpan)
        atLimit <- callSep m'
        fmap length atLimit @?= Right (fromInteger n + 1)
        over <- callSep (m' + 1)
        assertE04103 site stepLimit "sep" (fromLeft [] over),
      testCase "root ADR 0612 I2, I9: a filter that returns its document as it is passes as before" $ do
        p <- program "import Golem.Block\npub filter f :: Blocks -> Blocks\nf bs = bs\n"
        let doc = D.Document (FileId 1) [D.Block callSpan Nothing Nothing (D.Paragraph Nothing [D.Text callSpan "本文"])]
        case filterOf noHandlers p "main.emet" "f" of
          Just run -> case run (Just site) 10 noCommands doc of
            Right (doc', ws, _) -> (map D.blockBody (D.docBlocks doc'), ws) @?= (map D.blockBody (D.docBlocks doc), [])
            Left ds -> assertFailure (show ds)
          Nothing -> assertFailure "no filter f",
      testCase "root ADR 0612 I2, I3, I7, I9: a filter of the expanded size of its limit passes, one more is E04103 at the value filter" $ do
        base <- paragraphBase
        let bytes = 10
            limit = filterFuel bytes
            (n, m') = lengthsFor base 10000 (toInteger limit)
            source m'' = "import Golem.Inline\nimport Golem.Block\n" <> sharedList paragraph "Block.Block" n 10000 m'' <> "pub filter f :: Blocks -> Blocks\nf bs = items\n"
            doc = D.Document (FileId 1) []
            runFilter m'' = do
              p <- program (source m'')
              case filterOf noHandlers p "main.emet" "f" of
                Just run -> pure (run (Just site) bytes noCommands doc)
                Nothing -> assertFailure "no filter f" >> fail "unreachable"
        atLimit <- runFilter m'
        either (Left . codesOf) (\(d, _, _) -> Right (length (D.docBlocks d))) atLimit @?= Right (fromInteger n + 1)
        over <- runFilter (m' + 1)
        assertE04103 site limit "f" (fromLeft [] over),
      testCase "root ADR 0612 I3, I4, I5: nest 70 of an inline command is E04103, within 64 MiB" $ do
        p <- program (nestSource 70)
        f <- inlineOf p "big"
        setAllocationCounter 0
        start <- getAllocationCounter
        (r, _, _) <- evaluate (meteredInline f (Just 100000))
        codes <- evaluate (either codesOf (const []) r)
        end <- getAllocationCounter
        codes @?= ["E04103"]
        assertBool ("allocated " <> show (start - end)) (start - end <= 64 * 1024 * 1024),
      testCase "root ADR 0612 I3, I9: nest 70 of an inline command is E04103 at the limit of a call" $ do
        p <- program (nestSource 70)
        f <- inlineOf p "big"
        case f of
          MeteredInlineFunction {ifCall = c} -> either codesOf (const []) (c [] [] callSpan) @?= ["E04103"]
          _ -> assertFailure "not metered",
      testCase "root ADR 0612 I6: an evaluation that stops at the limit of steps is E04100 alone" $ do
        p <- program "import Golem.Inline\npub inline spin :: Inlines\nspin = loop 0\nloop :: Int -> Inlines\nloop n = loop (n + 1)\n"
        f <- inlineOf p "spin"
        let (r, _, _) = meteredInline f (Just 100000)
        either codesOf (const []) r @?= ["E04100"],
      testCase "root ADR 0612 I7: E04103 is at the declaration, with the call as related, the same twice" $ do
        let src = nestSource 70
        p <- program src
        f <- inlineOf p "big"
        let once = meteredInline f (Just 1000)
            (r, _, _) = once
            ds = fromLeft [] r
        assertE04103 callSpan 1000 "big" ds
        -- the declaration of big, from its signature on line 2
        map (\d -> T.isPrefixOf "pub inline big" (T.drop (spanStart (diagSpan d)) src)) ds @?= [True]
        map diagMessage ds @?= ["関数が返した値の延べの大きさが上限（1000）を超えました: big（main.emet:2）"]
        let (r', _, _) = meteredInline f (Just 1000)
        fromLeft [] r' @?= ds
    ]
