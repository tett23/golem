{-# LANGUAGE OverloadedStrings #-}
module Hl.All (highlight) where

import Data.Text (Text)
import qualified Data.Text as T
import qualified Hl.Html
import qualified Hl.JavaScript
import qualified Hl.Markdown
import qualified Hl.Python
import qualified Hl.Rust
import qualified Hl.Shell
import Hl.Token
import qualified Hl.Yaml

-- | The tokens of the code, with embedded languages resolved. The result
-- always holds the whole text: a parse error cannot happen, and would give
-- one plain token.
highlight :: Text -> Text -> [(Kind, Text)]
highlight l s = case parser of
  Nothing -> [(Plain, s)]
  Just p -> maybe [(Plain, s)] (concatMap go) (p s)
  where
    go (Token k t) = [(k, t)]
    go (Embed l' t) = highlight l' t
    ok p = Just (either (const Nothing) (Just . toTokens) . p)
    parser
      | l `elem` ["rust", "rs"] = ok Hl.Rust.parse
      | l `elem` ["python", "py"] = ok Hl.Python.parse
      | l `elem` ["sh", "bash", "shell"] = ok Hl.Shell.parse
      | l `elem` ["markdown", "md"] = ok Hl.Markdown.parse
      | l `elem` ["javascript", "js"] = ok Hl.JavaScript.parse
      | l `elem` ["html"] = ok Hl.Html.parse
      | l `elem` ["yaml", "yml"] = ok Hl.Yaml.parse
      | otherwise = Nothing
