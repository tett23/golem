{- | The languages of the code blocks that have no colours (root ADR 0856):
a warning for each block of a name golem has no grammar for, in a book that
gives colours to code.
-}
module Golem.Evaluate.CodeLanguages
  ( uncolouredLanguages,
  )
where

import Data.Functor.Const (Const (..))
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing, listToMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (Code (..), Document)
import Golem.Doc.Made (traverseLanguageSpans)
import Golem.Highlight (languageNames, languageOf)
import Golem.Project.Style.Types (CodeStyle (..), plainLanguageNames)
import Golem.Syntax (Diagnostic, Severity (..), SrcSpan (..), diagnostic)

-- | G04109: one for each block, at its language, or at the block that a function or a filter made (root ADR 0856 I4, I5).
uncolouredLanguages :: CodeStyle -> [Document] -> [Diagnostic]
uncolouredLanguages style docs
  | Map.null (cdColors style) = []
  | otherwise =
      [ diagnostic "G04109" Warning sp ("言語 " <> name <> " の色分けはありません。コードを色なしで組みます" <> foldMap (\near -> "。" <> near <> " の書き誤りではありませんか") (misspelled name))
      | -- a file imported twice is told of once
        (sp, name) <- nub (concatMap languages docs),
        isNothing (languageOf name),
        T.toLower name `Set.notMember` plain
      ]
  where
    plain = Set.fromList (map T.toLower (plainLanguageNames <> cdPlainLanguages style))
    languages = getConst . traverseLanguageSpans (\sp c -> Const [((fromMaybe sp (codeLangSpan c)) {spanNth = 0}, name) | Just name <- [codeLang c]])

-- | The first name of a language, in the order of characters, that is one slip from the name; both of three characters or more.
misspelled :: Text -> Maybe Text
misspelled written = listToMaybe [n | n <- Set.toAscList longNames, slip (T.unpack name) (T.unpack n)]
  where
    name = T.toLower written
    longNames
      | T.length name >= 3 = knownNames
      | otherwise = Set.empty

knownNames :: Set Text
knownNames = Set.fromList (concatMap (filter ((>= 3) . T.length) . languageNames) [minBound .. maxBound])

-- | One character replaced, inserted or deleted, or two neighbours swapped.
slip :: String -> String -> Bool
slip (a : as) (b : bs)
  | a == b = slip as bs
  | otherwise = as == bs || as == b : bs || a : as == bs || swapped
  where
    swapped = case (as, bs) of
      (a' : as', b' : bs') -> a == b' && a' == b && as' == bs'
      _ -> False
slip [] [_] = True
slip [_] [] = True
slip _ _ = False
