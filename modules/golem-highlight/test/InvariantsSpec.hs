-- | The invariants of every language (root ADR 0856).
module InvariantsSpec (tests) where

import Control.Exception (evaluate)
import Control.Monad (forM_, replicateM)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Highlight
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import System.Mem (getAllocationCounter, setAllocationCounter)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)
import Test.Tasty.Hedgehog (testProperty)

tests :: (Language -> [Text]) -> TestTree
tests opens =
  testGroup
    "invariants"
    [ testGroup
        "I1, I2: the texts of the tokens are the code"
        [ testGroup
            (show language)
            [ testProperty "any text" $ property $ do
                code <- forAll (Gen.text (Range.linear 0 200) (Gen.frequency [(8, Gen.element marks), (4, Gen.alphaNum), (1, Gen.unicodeAll)]))
                textOf language code === code,
              testCase "every text of up to 3 of the marks" $
                forM_ (concatMap (`replicateM` smallMarks) [0 .. 3]) $ \cs ->
                  let code = T.pack cs in assertEqual (show code) code (textOf language code)
            ]
        | language <- [minBound .. maxBound]
        ],
      testCase "I1: an empty code is a line without tokens" $
        forM_ [minBound .. maxBound] $
          \language -> assertEqual (show language) [[]] (tokenize language ""),
      testGroup
        "I3: twice the depth allocates less than three times as much"
        -- every way to open at a depth that takes little time, and the first one of each language at the depth of the ADR
        [ testCase (show language <> " " <> show open <> " " <> show depth) $ do
            _ <- allocated language (T.replicate 100 open)
            small <- allocated language (T.replicate depth open)
            large <- allocated language (T.replicate (2 * depth) open)
            assertBool (show (small, large)) (large < 3 * small)
        | language <- [minBound .. maxBound],
          (open, depth) <- [(open, 2000) | open <- opens language] <> [(open, 10000) | open <- take 1 (opens language)]
        ],
      testGroup
        "names"
        [ testCase "every name is one of a language alone, in any case" $
            forM_ [(l, n) | l <- [minBound .. maxBound], n <- languageNames l] $ \(l, n) -> do
              assertEqual (T.unpack n) (Just l) (languageOf n)
              assertEqual (T.unpack n) (Just l) (languageOf (T.toUpper n))
              assertEqual (T.unpack n) n (T.toLower n)
        ]
    ]
  where
    textOf language code = T.intercalate "\n" [T.concat [t | Token _ t <- line] | line <- tokenize language code]
    marks = "\"'`\\/*#-<>(){}[]=:;,.$%&|!?@+~^_ \t\r\n0159abefnrux" :: String
    smallMarks = "\"'\\/*#-<\n ` a0" :: String

-- | The bytes that the tokens of the code allocate.
allocated :: Language -> Text -> IO Integer
allocated language code = do
  _ <- evaluate (T.length code)
  setAllocationCounter maxBound
  before <- getAllocationCounter
  _ <- evaluate (sum [T.length t | line <- tokenize language code, Token _ t <- line])
  after <- getAllocationCounter
  pure (fromIntegral (before - after))
