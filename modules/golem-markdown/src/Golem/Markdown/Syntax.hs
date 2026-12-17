-- | Raw syntax segments produced by the peg-hs generated Markdown parser.
module Golem.Markdown.Syntax
  ( MdSegment (..),
    ZennKind (..),
    parseFenceInfo,
  )
where

import Data.Text (Text)
import Data.Text qualified as T
import Peg.Runtime (Span)

-- | A top-level or nested segment recognized by @Markdown.hpeg@.
data MdSegment
  = MdCodeFence !Span !(Maybe Text) !(Maybe Text) !Text !Bool
  | MdZennMessage !Span ![MdSegment]
  | MdZennAlert !Span ![MdSegment]
  | MdZennDetails !Span !Text ![MdSegment]
  | MdZennMath !Span !Text
  | MdZennEmbed !Span
  | MdZennRaw !Span !Text
  | MdLine !Span !Text
  deriving stock (Eq, Show)

-- | Header kind of a Zenn @:::@ container.
data ZennKind
  = ZennKindMessage
  | ZennKindAlert
  | ZennKindDetails !Text
  | ZennKindUnknown
  deriving stock (Eq, Ord, Show)

{- | Split a fenced code info string into language and optional Zenn
filename (@lang:filename@).
-}
parseFenceInfo :: Text -> (Maybe Text, Maybe Text)
parseFenceInfo raw =
  let trimmed = T.strip raw
   in case T.breakOn ":" trimmed of
        (before, rest)
          | T.null rest ->
              let lang = T.takeWhile (not . (`elem` (" \t" :: String))) trimmed
               in (if T.null lang then Nothing else Just lang, Nothing)
          | otherwise ->
              let lang = T.strip before
                  file = T.strip (T.drop 1 rest)
               in ( if T.null lang then Nothing else Just lang,
                    if T.null file then Nothing else Just file
                  )
