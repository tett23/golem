-- | The pure memoisation of golem-driver (docs/adr ADR 0034, docs/adr/0253).
module MemoSpec (memoTests) where

import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar)
import Control.Exception (evaluate)
import Control.Monad (forM_, replicateM)
import Data.Char (ord)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.List (nub)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Typeset (Shaping (..))
import Golem.Typeset.Memo
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import System.IO.Unsafe (unsafePerformIO)
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

-- | A function that counts how often it is evaluated (in the tests only).
counted :: IORef Int -> (Int -> Int) -> Int -> Int
counted ref f n = unsafePerformIO (atomicModifyIORef' ref (\c -> (c + 1, ())) >> pure (f n))
{-# NOINLINE counted #-}

-- | A list-keyed variant of 'counted' (in the tests only).
countedList :: IORef Int -> ([Int] -> a) -> [Int] -> a
countedList ref f ds = unsafePerformIO (atomicModifyIORef' ref (\c -> (c + 1, ())) >> pure (f ds))
{-# NOINLINE countedList #-}

-- | The roles of the fonts, in the order of the provider's table.
roles :: [Text]
roles = ["body", "ruby", "見出し"]

-- the boundaries of docs/adr/0253: the roles, the features, vertical and dual
shapings :: [Shaping]
shapings =
  [ Shaping role vertical extra dual
  | role <- ["body", "見出し", "", "none", T.replicate 40 "x"],
    vertical <- [False, True],
    extra <- [[], ["palt"], ["-liga", "+kern", "vpal"], ["", ""], ["kern=0"], ["パルト"], ["salt=2", "salt=65535"], ["salt=65536", "salt=02", "salt="]],
    dual <- [False, True]
  ]

texts :: [Text]
texts = ["", "a", "あ", "ab", "「、", "e\x0301", "葛\xE0100", T.singleton '\x10FFFF', "\x1F600\xFE0F", T.replicate 200 "組版"]

-- | The key of one digit back to the number.
one :: [Int] -> Int
one = \case
  (n : _) -> n
  [] -> 0

inRange :: [Int] -> Bool
inRange = all (\d -> d >= 0 && d < digitLimit)

-- | An OpenType tag of four ASCII characters, alone, after + or -, or with a value (docs/adr/0268).
genTag :: Gen Text
genTag = do
  tag <- Gen.text (Range.singleton 4) Gen.ascii
  Gen.choice
    [ (<> tag) <$> Gen.element ["", "+", "-"],
      (\n -> tag <> "=" <> T.pack (show n)) <$> Gen.int (Range.linear 0 65535)
    ]

genShaping :: Gen Shaping -> Gen (Shaping, Text)
genShaping g = (,) <$> g <*> Gen.text (Range.linear 0 30) Gen.unicode

-- | A shaping in a role of the table, with tags as its features (I3).
genInTable :: Gen Shaping
genInTable = Shaping <$> Gen.element roles <*> Gen.bool <*> Gen.list (Range.linear 0 4) genTag <*> Gen.bool

-- | Any shaping: any role, any features.
genAny :: Gen Shaping
genAny =
  Shaping
    <$> Gen.choice [Gen.element roles, Gen.text (Range.linear 0 8) Gen.unicode]
    <*> Gen.bool
    <*> Gen.list (Range.linear 0 4) (Gen.choice [genTag, Gen.text (Range.linear 0 6) Gen.unicode])
    <*> Gen.bool

memoTests :: TestTree
memoTests =
  testGroup
    "pure memoisation (docs/adr ADR 0034)"
    [ testCase "a memoised function gives the values of the function" $ do
        let f n = n * n - 7 * n + 3
            g = memoWith (: []) one f
        forM_ ([0 .. 5000] <> [digitLimit - 1, digitLimit - 4096]) $ \n -> g n @?= f n,
      testCase "a key outside the digits is computed, not remembered" $ do
        let f n = n + 1
            g = memoWith (: []) one f
        mapM_ (\n -> g n @?= f n) [-1, digitLimit, maxBound],
      testCase "the second look-up of a key does not evaluate the function again" $ do
        ref <- newIORef 0
        let g = memoWith (: []) one (counted ref (* 2))
        xs <- mapM (evaluate . g) [1, 2, 3, 1, 2, 3, 1]
        xs @?= [2, 4, 6, 2, 4, 6, 2]
        readIORef ref >>= (@?= 3),
      testCase "a key outside the digits is evaluated at every look-up" $ do
        ref <- newIORef 0
        let g = memoWith (: []) one (counted ref (* 2))
        mapM_ (evaluate . g) [-1, -1, -1]
        readIORef ref >>= (@?= 3),
      testCase "the values of keys never looked up are not evaluated" $ do
        let g = memoWith (: []) one (\n -> if n == 42 then 1 else error ("evaluated " <> show n))
        g (42 :: Int) @?= (1 :: Int),
      testCase "a text key of several digits" $ do
        let g = memoWith textDigits (T.pack . map toEnum . drop 1) T.length
        forM_ texts $ \t -> g t @?= T.length t,
      testCase "root ADR 0763 I2, I3: tiered radix boundaries are distinct and memoised" $ do
        let boundaries = [0, 7, 8, 63, 64, 511, 512, 4095, 4096, 32767, 32768, 262143, 262144, 2097151, 2097152, digitLimit - 1]
            f n = n * 31 + 17
        ref <- newIORef 0
        let g = memoWith (: []) one (counted ref f)
        firstPass <- mapM (evaluate . g) boundaries
        firstPass @?= map f boundaries
        length (nub firstPass) @?= length boundaries
        secondPass <- mapM (evaluate . g) boundaries
        secondPass @?= map f boundaries
        readIORef ref >>= (@?= length boundaries),
      testCase "root ADR 0763 I2: empty key is returned and memoised" $ do
        ref <- newIORef 0
        let g = memoWith id id (countedList ref length)
        r1 <- evaluate (g [])
        r2 <- evaluate (g [])
        (r1, r2) @?= (0, 0)
        readIORef ref >>= (@?= 1),
      testCase "root ADR 0763 I2: out-of-range digit after valid prefix is not memoised" $ do
        let badKeys = [[0, -1], [1, digitLimit], [7, -1, 0], [8, 0, maxBound]]
        ref <- newIORef 0
        let g = memoWith id id (countedList ref id)
        r1 <- mapM (evaluate . g) badKeys
        r2 <- mapM (evaluate . g) badKeys
        r1 @?= badKeys
        r2 @?= badKeys
        readIORef ref >>= (@?= 2 * length badKeys),
      testCase "root ADR 0763 I4: textDigits handles boundary Unicode texts" $
        forM_ texts $ \t ->
          textDigits t @?= T.length t : map ord (T.unpack t),
      testProperty "root ADR 0763 I4: textDigits via T.foldr matches unpack" . property $ do
        t <- forAll (Gen.text (Range.linear 0 100) Gen.unicode)
        textDigits t === T.length t : map ord (T.unpack t),
      testCase "root ADR 0763 I5: concurrent lookups are deterministic and race-free" $ do
        let keys = [[], [0], [7], [8], [63], [64], [511], [512], [4095], [4096], [32767], [32768], [262143], [262144], [2097151], [2097152], [digitLimit - 1], [0, 0, 1, 0x3042], [0, -1], [1, digitLimit]]
            f = foldr (\x acc -> acc * 31 + x) 17
            expected = map f keys
            g = memoWith id id f
        vars <- replicateM 8 newEmptyMVar
        forM_ vars $ \v -> forkIO $ do
          let rotated = take (length keys) (drop 3 (cycle keys))
          rs <- mapM (evaluate . g) keys
          rsRot <- mapM (evaluate . g) rotated
          putMVar v (rs, rsRot)
        results <- mapM takeMVar vars
        let expectedRot = take (length keys) (drop 3 (cycle expected))
        forM_ results $ \(rs, rsRot) -> do
          rs @?= expected
          rsRot @?= expectedRot,
      testGroup
        "the key of a shaping and a text (docs/adr/0253)"
        [ testCase "one character in the role body without features is four digits" $
            shapingTextKey roles (Shaping "body" False [] False, "あ") @?= [0, 0, 1, 0x3042],
          testCase "the role's number and the two bits are the first digit" $
            map (\(r, v, d) -> take 1 (shapingTextKey roles (Shaping r v [] d, "a"))) [("body", True, False), ("ruby", False, True), ("見出し", True, True)]
              @?= [[2], [5], [11]],
          testCase "a role outside the table has the number after the last and its name" $
            shapingTextKey roles (Shaping "none" False [] False, "a") @?= [12, 4, 110, 111, 110, 101, 0, 1, 97],
          testCase "a tag is two digits, the sign above the first fourteen bits" $
            map (\f -> drop 2 (shapingTextKey roles (Shaping "body" False [f] False, ""))) ["palt", "+kern", "-vpal"]
              @?= [[112 * 128 + 97, 108 * 128 + 116, 0], [1 * 16384 + 107 * 128 + 101, 114 * 128 + 110, 0], [2 * 16384 + 118 * 128 + 112, 97 * 128 + 108, 0]],
          testCase "a tag with a value has the sign 3 and the value as a third digit (docs/adr/0268)" $ do
            drop 2 (shapingTextKey roles (Shaping "body" False ["salt=2"] False, "")) @?= [3 * 16384 + 115 * 128 + 97, 108 * 128 + 116, 2, 0]
            let k = (Shaping "body" False ["onum", "salt=2", "-liga"] False, "ab")
            assertBool "in the digits" (inRange (shapingTextKey roles k))
            fromShapingTextKey roles (shapingTextKey roles k) @?= k,
          testCase "the boundaries: every key is decoded to itself" $
            forM_ shapings $ \s -> forM_ texts $ \t ->
              fromShapingTextKey roles (shapingTextKey roles (s, t)) @?= (s, t),
          testCase "the boundaries: different shapings and texts have different keys" $ do
            let keys = [shapingTextKey roles (s, t) | s <- shapings, t <- texts]
            length (nub keys) @?= length keys,
          testCase "the boundaries: a key is in the digits unless a feature is not a tag" $
            forM_ shapings $ \s -> forM_ texts $ \t ->
              (shExtra s, inRange (shapingTextKey roles (s, t))) @?= (shExtra s, all isTag (shExtra s)),
          testProperty "I2: a key is decoded to its shaping and text" . property $ do
            k <- forAll (genShaping genAny)
            fromShapingTextKey roles (shapingTextKey roles k) === k,
          testProperty "I2: different shapings and texts have different keys" . property $ do
            a <- forAll (genShaping genAny)
            b <- forAll (genShaping genAny)
            (a /= b) ==> (shapingTextKey roles a /= shapingTextKey roles b),
          testProperty "I3: a key of a role of the table, tags and code points is in the digits" . property $ do
            k <- forAll (genShaping genInTable)
            assert (inRange (shapingTextKey roles k))
        ]
    ]
  where
    isTag f = case T.unpack f of
      [_, _, _, _] -> T.all (< '\x80') f
      [s, _, _, _, _] -> s `elem` ("+-" :: String) && T.all (< '\x80') f
      a : b : c : d : '=' : n -> T.all (< '\x80') (T.pack [a, b, c, d]) && not (null n) && all (`elem` ("0123456789" :: String)) n && length n <= 5 && show (read n :: Int) == n && read n <= (65535 :: Int)
      _ -> False

infixr 0 ==>

(==>) :: (MonadTest m) => Bool -> Bool -> m ()
p ==> q = if p then assert q else success
