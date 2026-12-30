-- | The workers give what 'mapM' gives, and the exception of an element.
module WorkersSpec (workersTests) where

import Control.Exception (ErrorCall (..), throwIO, try)
import Control.Monad.IO.Class (liftIO)
import Golem.Typeset.Workers (mapWorkers)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

workersTests :: TestTree
workersTests =
  testGroup
    "Golem.Typeset.Workers"
    [ testProperty "the results are in the order of the elements" $
        property $ do
          xs <- forAll (Gen.list (Range.linear 0 300) (Gen.int (Range.linear 0 1000)))
          ys <- liftIO (mapWorkers (pure . (* 2)) xs)
          ys === map (* 2) xs,
      testCase "the exception of an element is thrown" $ do
        r <- try (mapWorkers (\x -> if x == 50 then throwIO (ErrorCall "stop") else pure x) [1 .. 100 :: Int])
        r @?= Left (ErrorCall "stop")
    ]
