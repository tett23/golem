{- | The code blocks that have no colours (root ADR 0856, root ADR 0873): a
warning for each block of a name there is no grammar for, or whose grammar
does not read it, in a book that gives colours to code.
-}
module Golem.Evaluate.CodeLanguages
  ( uncolouredLanguages,
  )
where

import Data.Functor.Const (Const (..))
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing, listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (Code (..), Document, codeText)
import Golem.Doc.Made (traverseLanguageSpans)
import Golem.Highlight (Language (..), Languages, Unread (..), languageNames, languageOf, tokenize)
import Golem.Project.Style.Types (CodeStyle (..), plainLanguageNames)
import Golem.Syntax (Diagnostic, Severity (..), SrcSpan (..), diagnostic)

{- | G04109 for a language without colours, and G04110 for a code that the
grammar a project added does not read to its end (root ADR 0873): one for
each block, at its language, or at the block that a function or a filter
made (root ADR 0856 I4, I5).
-}
uncolouredLanguages :: CodeStyle -> [Document] -> [Diagnostic]
uncolouredLanguages style docs
  | Map.null (cdColors style) = []
  | otherwise =
      -- a file imported twice is told of once
      nub (concatMap (\(sp, name, code) -> without sp name <> unread sp name code) (concatMap blocks docs))
  where
    known = cdLanguages style
    without sp name =
      [ diagnostic "G04109" Warning sp ("言語 " <> name <> " の色分けはありません。コードを色なしで組みます。" <> maybe "文法のファイルを style.toml の [code.grammars] に書くと、色が付きます" (<> " の書き誤りではありませんか") (misspelled known name))
      | isNothing (languageOf known name),
        T.toLower name `Set.notMember` plain
      ]
    -- the grammars of golem read every code (root ADR 0856 I2, root ADR 0873 I2)
    unread sp name code =
      [ diagnostic "G04110" Warning sp ("コードを言語 " <> name <> " の文法で最後まで読めないので、色なしで組みます（コードの " <> number line <> " 行 " <> number column <> " 桁）")
      | Just language@(Added _) <- [languageOf known name],
        Left (Unread line column) <- [tokenize known language (codeText code)]
      ]
    number = T.pack . show
    plain = Set.fromList (map T.toLower (plainLanguageNames <> cdPlainLanguages style))
    blocks = getConst . traverseLanguageSpans (\sp c -> Const [((fromMaybe sp (codeLangSpan c)) {spanNth = 0}, name, c) | Just name <- [codeLang c]])

-- | The first name of a language, in the order of characters, that is one slip from the name; both of three characters or more.
misspelled :: Languages -> Text -> Maybe Text
misspelled known written = listToMaybe [n | T.length name >= 3, n <- languageNames known, T.length n >= 3, slip (T.unpack name) (T.unpack n)]
  where
    name = T.toLower written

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
