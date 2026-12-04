-- | U2 of the conversions of source positions (root ADR 0311), on
-- 'pagesJson' of golem-typeset: moved from the tests of golem-lsp, with its
-- name and its checks, by root ADR 0494.
module PositionEnumSpec (positionEnumTests) where

import Control.Monad (replicateM)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax (FileId (..), LineCol (..))
import Golem.Typeset (pagesJson)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertEqual, testCase, (@?=))

family :: String
family = "👨\x200d👩\x200d👧\x200d👦"

manuscripts :: [String]
manuscripts =
  concat [replicateM n "a漢😀\n\x0301\xE0100\x200D" | n <- [0 .. 3]]
    ++ [family, "a" ++ family ++ "漢", "😀\n" ++ family ++ "\n" ++ family]

-- The seven scalars through length three plus three family emoji examples
-- yield 403 manuscripts and 1570 scalar boundaries.
boundaries :: [(String, Int)]
boundaries = [(source, count) | source <- manuscripts, count <- [0 .. length source]]

expected :: String -> Int -> (Int, LineCol)
expected source count =
  let prefix = T.pack (take count source)
      lastLine = last (T.splitOn "\n" prefix)
      byte = BS.length (TE.encodeUtf8 prefix)
      line = T.count "\n" prefix
      column = BS.length (TE.encodeUtf16LE lastLine) `div` 2
   in (byte, LineCol line column)

positionEnumTests :: TestTree
positionEnumTests =
  testGroup
    "Golem ADR 0311"
    [ testCase "root ADR 0537 I3: pagesJson uses independent UTF-16 positions at every scalar boundary" $ do
        length manuscripts @?= 403
        length boundaries @?= 1570
        mapM_
          ( \(source, count) -> do
              let (byte, LineCol line column) = expected source count
                  fid = FileId 0
                  actual = pagesJson (Map.singleton fid ("in.gm", T.pack source)) [Just (fid, byte)]
                  value = T.pack . show
                  want =
                    "[{\"page\":1,\"file\":\"in.gm\",\"line\":"
                      <> value line
                      <> ",\"character\":"
                      <> value column
                      <> "}]\n"
              assertEqual ("source: " ++ show source ++ ", boundary: " ++ show count) want actual
          )
          boundaries
    ]
