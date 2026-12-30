-- | TODO: the specification.
module HtmlSpec (tests, opens) where

import Data.Text (Text)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests = testGroup "Html" []

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = []
