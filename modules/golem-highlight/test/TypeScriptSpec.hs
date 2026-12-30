-- | TODO: the specification.
module TypeScriptSpec (tests, opens) where

import Data.Text (Text)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests = testGroup "TypeScript" []

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = []
