{- | Nested kagi brackets set in short glyphs (root ADR 0632): which
brackets of a sequence of characters are nested, and the CID of the
short glyph of each in Adobe-Japan1.
-}
module Golem.Layout.NestedKagi
  ( isKagi,
    shortKagi,
    shortKagiCid,
  )
where

import Data.List (mapAccumL)

-- | The four kagi brackets: 「」『』.
isKagi :: Char -> Bool
isKagi = (`elem` ("「」『』" :: String))

{- | Whether each character of a sequence is set in its short glyph, read
from the front with a stack of the opening brackets (root ADR 0632): an
opening bracket is short when the stack is not empty, and is pushed; a
closing bracket pops the stack only when its top is its pair, and is short
when the stack left is not empty; any other closing bracket is not short
and leaves the stack. No other character is short, nor moves the stack.
-}
shortKagi :: [Char] -> [Bool]
shortKagi = snd . mapAccumL step []
  where
    step stack c
      | c `elem` ("「『" :: String) = (c : stack, not (null stack))
      | Just open <- lookup c [('」', '「'), ('』', '『')] = case stack of
          top : rest | top == open -> (rest, not (null rest))
          _ -> (stack, False)
      | otherwise = (stack, False)

{- | The CID in Adobe-Japan1 of the short glyph of a kagi bracket, in
vertical text when the flag is set (root ADR 0632): 12123 to 12126
horizontal, 12133 to 12136 vertical.
-}
shortKagiCid :: Bool -> Char -> Maybe Int
shortKagiCid vertical c = (+ if vertical then 10 else 0) <$> lookup c (zip "「」『』" [12123 ..])
