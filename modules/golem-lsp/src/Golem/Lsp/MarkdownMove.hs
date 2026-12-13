-- | Plan Markdown destination edits using the CommonMark and GFM parser.
module Golem.Lsp.MarkdownMove (markdownEdits, relativeTarget) where

import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.Char (digitToInt, isAlpha, isAlphaNum, isAscii, isControl, isSpace, toUpper)
import Data.List (intercalate)
import Data.Maybe (catMaybes)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Lsp.FileRename (PathIssue (..))
import Golem.Markdown.Parse (parseLinkDestinations)
import Golem.Markdown.Tree (DestinationSpan (..))
import Numeric (showHex)
import System.FilePath (splitDirectories)

-- | The parser keeps the query and fragment outside the path's source span.
markdownEdits :: (FilePath -> Either String (Maybe FilePath)) -> Text -> Either PathIssue [(Int, Int, Text)]
markdownEdits rewrite = fmap catMaybes . traverse edit . parseLinkDestinations
  where
    edit (DestinationSpan start end, url)
      | T.null path || T.isPrefixOf "/" path || hasScheme path = Right Nothing
      | otherwise = first (PathIssue start end (T.unpack path)) $ do
          filePath <- decodePath path
          destination <- rewrite filePath
          pure (fmap (\p -> (start, end, encodePath p)) destination)
      where
        path = T.takeWhile (\c -> c /= '?' && c /= '#') url

hasScheme :: Text -> Bool
hasScheme path = case T.breakOn ":" path of
  (scheme, suffix)
    | not (T.null suffix),
      Just (firstChar, rest) <- T.uncons scheme ->
        isAscii firstChar && isAlpha firstChar && T.all schemeChar rest
  _ -> False
  where
    schemeChar c = isAscii c && (isAlphaNum c || elem c ("+-." :: String))

decodePath :: Text -> Either String FilePath
decodePath path = do
  decoded <- first (const "Markdown reference path is not UTF-8") (TE.decodeUtf8' (BS.pack (bytes (T.unpack path))))
  if T.any isControl decoded
    then Left "Markdown reference path contains a control character"
    else Right (T.unpack decoded)
  where
    bytes ('%' : a : b : rest)
      | hex a && hex b = fromIntegral (16 * digitToInt a + digitToInt b) : bytes rest
    bytes (c : rest) = BS.unpack (TE.encodeUtf8 (T.singleton c)) <> bytes rest
    bytes [] = []
    hex c = c `elem` ("0123456789abcdefABCDEF" :: String)

-- | The resulting path is valid as either a bare or an angle-bracket destination.
encodePath :: FilePath -> Text
encodePath = T.concatMap encode . T.pack
  where
    encode c
      | isSpace c || isControl c || elem c ("%?#:()<>\\|&" :: String) =
          T.concat (map encodeByte (BS.unpack (TE.encodeUtf8 (T.singleton c))))
      | otherwise = T.singleton c
    encodeByte b =
      let hex = map toUpper (showHex b "")
       in T.pack ('%' : replicate (2 - length hex) '0' <> hex)

{- | A link may reach another project in the same workspace. Write a URL path
with slashes independent of the host platform's filesystem separator.
-}
relativeTarget :: FilePath -> FilePath -> FilePath
relativeTarget fromDir target =
  case dropCommon (splitDirectories fromDir) (splitDirectories target) of
    ([], []) -> "."
    (from, to) -> intercalate "/" (map (const "..") from <> to)
  where
    dropCommon (a : as) (b : bs) | a == b = dropCommon as bs
    dropCommon as bs = (as, bs)
