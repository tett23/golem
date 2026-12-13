module Main (main) where

import Control.Monad (unless)
import Data.Foldable (toList)
import Data.Text (Text)
import Golem.Markdown.Parse (parseMarkdown)
import Golem.Markdown.Tree (Inline (..))

main :: IO ()
main = do
  check
    "root ADR 0687 I1: inline destinations preserve title and punctuation"
    "[chapter](<a b.gm#section> \"label\") ![plate](a(b).png?rev=1#crop)"
    ["a b.gm#section", "a(b).png?rev=1#crop"]
  check
    "root ADR 0687 I1: used definitions resolve and code is literal"
    "[chapter][r]\n\n[r]: a.gm#section\n\n`[sample](example.gm)`\n\n    ![code](code.png)\n"
    ["a.gm#section"]

check :: String -> Text -> [Text] -> IO ()
check label source expected = do
  let actual = concatMap (concatMap (concatMap urls) . toList) (parseMarkdown source)
  unless (actual == expected) (fail (label ++ ": " ++ show actual))
  putStrLn label
  where
    urls = \case
      Link url _ xs -> url : concatMap urls xs
      Image _ url _ xs -> url : concatMap urls xs
      Emph xs -> concatMap urls xs
      Strong xs -> concatMap urls xs
      Strikethrough _ xs -> concatMap urls xs
      _ -> []
