-- | Source anchors over the pre-evaluation CST (root ADR 0663).
module Golem.Parser.Anchor
  ( Anchor (..),
    AnchorStep (..),
    anchorV1,
    resolveAnchorV1,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.IntMap.Strict qualified as IntMap
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser (parse)
import Golem.Parser.CST
import Golem.Parser.Read (checkText)
import Golem.Syntax.Sha256 (sha256)
import Golem.Syntax.Span (FileId (..))
import Numeric (showHex)

-- | A CST node kind and its zero-based index among siblings of that kind.
data AnchorStep = AnchorStep
  { anchorKind :: !Text,
    anchorIndex :: !Int
  }
  deriving stock (Eq, Show)

{- | A lowercase hexadecimal hash of the original bytes, the path from the
root (whose own path is empty), and a half-open byte range within the node.
-}
data Anchor = Anchor
  { anchorSha256 :: !Text,
    anchorPath :: ![AnchorStep],
    anchorStart :: !Int,
    anchorEnd :: !Int
  }
  deriving stock (Eq, Show)

{- | Anchor a byte range in the original UTF-8 source, including CRLF.
A cursor shared by adjacent nodes belongs to the node on the right. At
end of file it can belong to a node that ends there.
-}
anchorV1 :: ByteString -> (Int, Int) -> Maybe Anchor
anchorV1 source selected@(start, end) = do
  (cst, originalOffset) <- sourceTree source
  (steps, (nodeStart, _)) <- locateNode originalOffset cst selected
  pure (Anchor (hashHex source) steps (start - nodeStart) (end - nodeStart))

-- | Resolve a path to the absolute half-open range in the current source.
resolveAnchorV1 :: ByteString -> [AnchorStep] -> Maybe (Int, Int)
resolveAnchorV1 source steps = do
  (cst, originalOffset) <- sourceTree source
  (start, found) <- follow 0 cst steps
  pure (originalOffset start, originalOffset (start + nodeWidth found))
  where
    follow start current [] = Just (start, current)
    follow start current (step : rest) = do
      (_, childStart, child) <- find (\(route, _, _) -> route == step) (nodeChildrenAt start current)
      follow childStart child rest

locateNode :: (Int -> Int) -> Node -> (Int, Int) -> Maybe ([AnchorStep], (Int, Int))
locateNode originalOffset cst (start, end)
  | start < 0 || end < start || end > sourceEnd = Nothing
  | otherwise = Just (descend [] 0 cst)
  where
    sourceEnd = originalOffset (nodeWidth cst)
    descend steps offset current =
      case find isContaining (nodeChildrenAt offset current) of
        Just (step, childStart, child) -> descend (step : steps) childStart child
        Nothing -> (reverse steps, bounds offset current)
    bounds offset current = (originalOffset offset, originalOffset (offset + nodeWidth current))
    isContaining (_, offset, current) =
      let (low, high) = bounds offset current
       in low <= start
            && if start == end && end /= sourceEnd
              then end < high
              else end <= high

-- Tokens contribute to offsets, while paths address nodes.
nodeChildrenAt :: Int -> Node -> [(AnchorStep, Int, Node)]
nodeChildrenAt start = walk start Map.empty . nodeChildren
  where
    walk _ _ [] = []
    walk offset counts (element : rest) = case element of
      ElemToken _ -> walk (offset + elementWidth element) counts rest
      ElemNode child ->
        let kind = nodeKind child
            index = Map.findWithDefault 0 kind counts
         in (AnchorStep (T.pack (show kind)) index, offset, child)
              : walk (offset + nodeWidth child) (Map.insert kind (index + 1) counts) rest

-- The parser sees LF at each CRLF. The normalized LF maps to the CR byte,
-- and each boundary after it includes the extra byte.
sourceTree :: ByteString -> Maybe (Node, Int -> Int)
sourceTree source = do
  decoded <- either (const Nothing) Just (TE.decodeUtf8' source)
  let normalized = T.replace "\r\n" "\n" decoded
      fid = FileId 0
      crs = [lf - 1 | lf <- BS.elemIndices 10 source, lf > 0, BS.index source (lf - 1) == 13]
      normalizedCRs = IntMap.fromDistinctAscList (zip (zipWith (-) crs [0 ..]) [1 ..])
      originalOffset offset = offset + maybe 0 snd (IntMap.lookupLT offset normalizedCRs)
  case checkText fid normalized of
    [] -> Just (fst (parse fid normalized), originalOffset)
    _ -> Nothing

hashHex :: ByteString -> Text
hashHex = T.pack . concatMap hexByte . BS.unpack . sha256
  where
    hexByte byte = if byte < 16 then '0' : showHex byte "" else showHex byte ""
