module PositionEnumSpec (positionEnumTests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Lsp.Features qualified as Lsp
import Golem.Syntax (LineCol (..), mkLineIndex)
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

expected :: String -> Int -> (Int, LineCol, LineCol)
expected source count =
  let prefix = T.pack (take count source)
      lastLine = last (T.splitOn "\n" prefix)
      byte = BS.length (TE.encodeUtf8 prefix)
      line = T.count "\n" prefix
      column = BS.length (TE.encodeUtf16LE lastLine) `div` 2
      utf8Column = BS.length (TE.encodeUtf8 lastLine)
   in (byte, LineCol line utf8Column, LineCol line column)

positionEnumTests :: TestTree
positionEnumTests =
  testGroup
    "Source position enumeration"
    [ testCase "root ADR 0537 I1, I3: UTF-8 and UTF-16 round trip independent scalar boundaries" $ do
        length manuscripts @?= 403
        length boundaries @?= 1570
        forM_ boundaries $ \(source, count) -> do
          let index = mkLineIndex (T.pack source)
              (byte, utf8, utf16) = expected source count
              context = "source: " ++ show source ++ ", boundary: " ++ show count
          forM_ [(Lsp.Utf8, utf8), (Lsp.Utf16, utf16)] $ \(enc, position) -> do
            assertEqual context position (Lsp.toLineCol enc index byte)
            assertEqual context (Just byte) (Lsp.fromLineCol enc index position),
      testCase "root ADR 0537 I2: positions inside a scalar have no exact byte offset" $
        forM_ boundaries $ \(source, count) -> do
          let index = mkLineIndex (T.pack source)
              (_, LineCol line utf8, LineCol _ utf16) = expected source count
              context = "source: " ++ show source ++ ", boundary: " ++ show count
          forM_ (take 1 (drop count source)) $ \character -> do
            let scalar = T.singleton character
                byteWidth = BS.length (TE.encodeUtf8 scalar)
                utf16Width = BS.length (TE.encodeUtf16LE scalar) `div` 2
            forM_ [1 .. byteWidth - 1] $ \interior ->
              assertEqual context Nothing (Lsp.fromLineCol Lsp.Utf8 index (LineCol line (utf8 + interior)))
            forM_ [1 .. utf16Width - 1] $ \interior ->
              assertEqual context Nothing (Lsp.fromLineCol Lsp.Utf16 index (LineCol line (utf16 + interior))),
      testCase "root ADR 0537 I1: columns past the line snap to its last boundary" $
        forM_ boundaries $ \(source, count) ->
          case drop count source of
            [] -> checkLineEnd source count
            '\n' : _ -> checkLineEnd source count
            _ -> pure ()
    ]
  where
    checkLineEnd source count = do
      let index = mkLineIndex (T.pack source)
          (byte, utf8, utf16) = expected source count
      forM_ [(Lsp.Utf8, utf8), (Lsp.Utf16, utf16)] $ \(enc, LineCol line column) ->
        Lsp.fromLineCol enc index (LineCol line (column + 1)) @?= Just byte
