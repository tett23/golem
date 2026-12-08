{- | The examples of a specification file in the format of the CommonMark
specification: a block fenced by 32 backticks and @example@, the Markdown,
a line with a dot, and the HTML (root ADR 0607, テスト設計).
-}
module SpecExamples (Example (..), readExamples) where

import Data.Text (Text)
import Data.Text qualified as T

data Example = Example
  { exNumber :: Int,
    exSection :: Text,
    -- | the word after @example@, empty for none
    exKind :: Text,
    exMarkdown :: Text,
    exHtml :: Text
  }
  deriving stock (Show)

fence :: Text
fence = T.replicate 32 "`"

-- | The examples of the file, numbered from 1 in order.
readExamples :: Text -> [Example]
readExamples = zipWith number [1 ..] . go "" . T.lines
  where
    number n e = e {exNumber = n}
    go section = \case
      [] -> []
      (l : ls)
        | Just kind <- T.stripPrefix (fence <> " example") l ->
            let (md, rest) = break (== ".") ls
                (html, rest') = break (== fence) (drop 1 rest)
             in Example 0 section (T.strip kind) (body md) (body html) : go section (drop 1 rest')
        | "#" `T.isPrefixOf` l -> go (T.strip (T.dropWhile (== '#') l)) ls
        | otherwise -> go section ls
    body = T.replace "→" "\t" . T.concat . map (<> "\n")
