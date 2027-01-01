{- | The character that stands for a number the book has not decided yet
(root ADR 0872). It is set as a question mark in every measure, and told
apart from the question marks of the manuscript only where it is drawn.
U+FFFF is no character of a manuscript: the evaluation refuses it.
-}
module Golem.Unicode.Undecided
  ( undecidedMark,
    undecidedText,
    isUndecided,
    withQuestionMark,
    withQuestionMarks,
  )
where

import Data.Text (Text)
import Data.Text qualified as T

undecidedMark :: Char
undecidedMark = '\xFFFF'

undecidedText :: Text
undecidedText = T.singleton undecidedMark

isUndecided :: Text -> Bool
isUndecided = T.any (== undecidedMark)

-- | A character as it is set.
withQuestionMark :: Char -> Char
withQuestionMark c = if c == undecidedMark then '?' else c

-- | A text as it is read.
withQuestionMarks :: Text -> Text
withQuestionMarks t = if isUndecided t then T.map withQuestionMark t else t
