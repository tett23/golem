-- | The names of the languages of golem.
module NamesSpec (tests) where

import Control.Monad (forM_)
import Data.Text qualified as T
import Golem.Highlight
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

tests :: TestTree
tests = testCase "names: every name is one of a language alone, in any case" $
  forM_ [(l, n) | l <- [minBound .. maxBound], n <- bundledNames l] $ \(l, n) -> do
    assertEqual (T.unpack n) (Just (Bundled l)) (languageOf builtIn n)
    assertEqual (T.unpack n) (Just (Bundled l)) (languageOf builtIn (T.toUpper n))
    assertEqual (T.unpack n) n (T.toLower n)
