-- | The marks Git leaves in a file whose merge is not finished (root ADR 0853).
module Golem.Syntax.Conflict
  ( ConflictRegion (..),
    conflictRegions,
  )
where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Unsafe (lengthWord8)

{- | A conflict that is left. The numbers of the lines count from 0, both
ends included.
-}
data ConflictRegion = ConflictRegion
  { crOpenLine :: !Int,
    crCloseLine :: !Int,
    -- | the bytes of the line that opens, without its newline
    crOpen :: !(Int, Int),
    -- | the bytes of the line that closes, without its newline
    crClose :: !(Int, Int)
  }
  deriving stock (Eq, Show)

-- | What a line is; the line of the base (|||||||) changes nothing, and is another.
data Mark = Opens | Separates | Closes | Other

-- | Where the reading is: outside, before the line that separates, or after it.
data State = Outside | Front !Int !(Int, Int) | Back !Int !(Int, Int)

{- | The conflicts of a text, from its start: a line that opens, one that
separates and one that closes, in this order. A line that opens inside a
conflict starts it again, so that the innermost one is found; without the
line that closes there is none. A text without a line that opens costs a
search only.
-}
conflictRegions :: Text -> [ConflictRegion]
conflictRegions t
  | opening `T.isInfixOf` t = go Outside 0 0 (T.splitOn "\n" t)
  | otherwise = []
  where
    go :: State -> Int -> Int -> [Text] -> [ConflictRegion]
    go _ _ _ [] = []
    go st n start (l : rest) =
      -- the CR of a CRLF ends the line; one at the end of the text is a character
      let line = if null rest then l else fromMaybe l (T.stripSuffix "\r" l)
          range = (start, start + lengthWord8 line)
          next st' = go st' (n + 1) (start + lengthWord8 l + 1) rest
       in case (markOf line, st) of
            (Opens, _) -> next (Front n range)
            (Separates, Front o at) -> next (Back o at)
            (Closes, Back o at) -> ConflictRegion o n at range : next Outside
            (Closes, _) -> next Outside
            _ -> next st

markOf :: Text -> Mark
markOf line
  | named opening = Opens
  | line == "=======" = Separates
  | named ">>>>>>>" = Closes
  | otherwise = Other
  where
    -- the mark alone, or a space and anything after it
    named mark = case T.stripPrefix mark line of
      Just rest -> T.null rest || " " `T.isPrefixOf` rest
      Nothing -> False

opening :: Text
opening = "<<<<<<<"
