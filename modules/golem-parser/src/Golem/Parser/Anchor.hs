-- | Source anchors over the pre-evaluation CST (root ADR 0663).
module Golem.Parser.Anchor
  ( Anchor (..),
    AnchorStep (..),
    anchorV1,
    resolveAnchorV1,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (find)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Parser (parse)
import Golem.Parser.CST
import Golem.Parser.Read (checkText)
import Golem.Syntax.Sha256 (sha256)
import Golem.Syntax.Span (AnchorStep (..), FileId (..))
import Numeric (showHex)

{- | A lowercase hexadecimal hash of the original bytes, the path from the
root (whose own path is empty), and a half-open byte range within the node.
-}
data Anchor = Anchor
  { anchorSha256 :: !Text,
    anchorPath :: ![AnchorStep],
    anchorStart :: !Int,
    anchorEnd :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | Anchor a byte range in the original UTF-8 source, including CRLF.
A cursor shared by adjacent nodes belongs to the node on the right. At
end of file it can belong to a node that ends there.
-}
anchorV1 :: ByteString -> (Int, Int) -> Maybe Anchor
anchorV1 source selected@(start, end) = do
  cst <- sourceTree source
  (steps, (nodeStart, _)) <- locateNode cst selected
  pure (Anchor (hashHex source) steps (start - nodeStart) (end - nodeStart))

-- | Resolve a path to the absolute half-open range in the current source.
resolveAnchorV1 :: ByteString -> [AnchorStep] -> Maybe (Int, Int)
resolveAnchorV1 source steps = do
  cst <- sourceTree source
  (start, found) <- follow 0 cst steps
  pure (start, start + nodeWidth found)
  where
    follow start current [] = Just (start, current)
    follow start current (step : rest) = do
      (_, childStart, child) <- find (\(route, _, _) -> route == step) (nodeChildrenAt start current)
      follow childStart child rest

locateNode :: Node -> (Int, Int) -> Maybe ([AnchorStep], (Int, Int))
locateNode cst (start, end)
  | start < 0 || end < start || end > sourceEnd = Nothing
  | otherwise = Just (descend [] 0 cst)
  where
    sourceEnd = nodeWidth cst
    descend steps offset current =
      case find isContaining (nodeChildrenAt offset current) of
        Just (step, childStart, child) -> descend (step : steps) childStart child
        Nothing -> (reverse steps, bounds offset current)
    bounds offset current = (offset, offset + nodeWidth current)
    isContaining (_, offset, current) =
      let (low, high) = bounds offset current
       in low <= start
            && if start == end && end /= sourceEnd
              then end < high
              else end <= high

nodeChildrenAt :: Int -> Node -> [(AnchorStep, Int, Node)]
nodeChildrenAt start current = [(step, offset, child) | ChildNode offset step child <- indexedChildrenAt start current]

-- The parser reads CRLF as one newline of two bytes, so the offsets of
-- the CST are those of the original bytes (root ADR 0685).
sourceTree :: ByteString -> Maybe Node
sourceTree source = do
  decoded <- either (const Nothing) Just (TE.decodeUtf8' source)
  let fid = FileId 0
  case checkText fid decoded of
    [] -> Just (fst (parse fid decoded))
    _ -> Nothing

hashHex :: ByteString -> Text
hashHex = T.pack . concatMap hexByte . BS.unpack . sha256
  where
    hexByte byte = if byte < 16 then '0' : showHex byte "" else showHex byte ""
