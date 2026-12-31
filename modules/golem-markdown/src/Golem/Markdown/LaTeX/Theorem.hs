{- | The environments of @\\newtheorem@ as paragraph styles (root ADR 0855):
the names of the styles, the words of the heads, and what the settings of
Golem cannot say of their numbers.
-}
module Golem.Markdown.LaTeX.Theorem
  ( LatexTheorem (..),
    latexTheorems,
    theoremStyleNames,
    declarationRemarks,
  )
where

import Data.Char (isAscii, isAsciiLower, isAsciiUpper, isDigit, ord, toLower)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Markdown.LaTeX.Expand (Place, Remark (..), Theorem (..), TheoremNumbers (..))
import Golem.Markdown.LaTeX.Generated qualified as TexGen
import Golem.Markdown.LaTeX.Macro (mappedEnvironments)
import Golem.Markdown.LaTeX.Syntax
import Golem.Syntax.Text (tshow)
import Numeric (showHex)

-- | An environment that a manuscript declares, for the settings of its style.
data LatexTheorem = LatexTheorem
  { ltEnvironment :: !Text,
    ltStyle :: !Text,
    -- | the word of the head
    ltName :: !Text,
    ltNumbered :: !Bool,
    -- | the style of the environment whose counter the group has: its own, but for an environment that goes on with the numbers of another
    ltGroup :: !Text,
    -- | whether the text has the environment, converted or in a mark
    ltUsed :: !Bool,
    ltAt :: !Place,
    ltEnd :: !Int,
    -- | what the settings do not say as the manuscript does
    ltRemarks :: ![Text]
  }
  deriving stock (Eq, Show)

{- | The first declarations of the environments, in their order, with their
styles. The second argument is the counter whose headings are of the first
level, the third the environments of the text.
-}
latexTheorems :: Map Text Text -> Text -> Set Text -> [Theorem] -> [LatexTheorem]
latexTheorems names chapters used = go Map.empty
  where
    -- the group of each environment that a later one can go on with
    go groups = \case
      [] -> []
      t : rest
        | Just style <- Map.lookup (theoremName t) names,
          theoremName t `Map.notMember` groups ->
            let (group, numbers) = numbering groups style t
                (shown, inPlain) = wordOf t
             in LatexTheorem
                  { ltEnvironment = theoremName t,
                    ltStyle = style,
                    ltName = shown,
                    ltNumbered = theoremNumbers t /= Unnumbered,
                    ltGroup = group,
                    ltUsed = theoremName t `Set.member` used,
                    ltAt = theoremAt t,
                    ltEnd = theoremEnd t,
                    ltRemarks = inPlain <> numbers
                  }
                  : go (Map.insert (theoremName t) (if theoremNumbers t == Unnumbered then Nothing else Just group) groups) rest
        | otherwise -> go groups rest

    numbering groups style t = case theoremNumbers t of
      Unnumbered -> (style, [])
      OwnNumbers Nothing -> (style, [said "原稿では通しですが、章ごとの番号になります"])
      OwnNumbers (Just within)
        | within == chapters -> (style, [])
        | otherwise -> (style, [said ("原稿では `" <> within <> "` ごとですが、その単位では数え直さず、章ごとの番号になります")])
      NumbersOf other
        | Just (Just group) <- Map.lookup other groups -> (group, [])
        | otherwise -> (style, [said ("原稿では `" <> other <> "` と共通ですが、共有せず、章ごとの番号になります")])
      where
        said what = "定理の環境 `" <> theoremName t <> "` の番号は、" <> what

    wordOf t = case plainWord (theoremWord t) of
      Just shown -> (shown, [])
      Nothing -> (theoremName t, ["定理の環境 `" <> theoremName t <> "` の頭書きの語" <> (if T.null (T.strip (theoremWord t)) then "が空" else " `" <> T.unwords (T.words (theoremWord t)) <> "` を文字だけにできない") <> "ので、環境の名前を語にしました"])

-- | The word of a head, when it is characters only.
plainWord :: Text -> Maybe Text
plainWord t = case TexGen.parse (T.map (\c -> if c `elem` ("\r\n" :: String) then ' ' else c) t) of
  Right (TexBodyOnly nodes) | Just parts <- traverse plain nodes, shown <- T.strip (T.concat parts), not (T.null shown) -> Just shown
  _ -> Nothing
  where
    plain = \case
      TexText _ x -> Just x
      _ -> Nothing

{- | The styles of the environments, each its own: a name that Golem takes as
it is stays, and the others are written in its characters, in order. The
first argument is the names that are taken before.
-}
theoremStyleNames :: Set Text -> [Text] -> Map Text Text
theoremStyleNames builtin environments = go (Map.fromSet id asTheyAre) (builtin <> asTheyAre) Map.empty environments
  where
    asTheyAre = Set.fromList [e | e <- environments, written e == e, e `Set.notMember` builtin]
    -- the last number of each name says where to go on
    go names taken counts = \case
      [] -> names
      e : rest
        | e `Map.member` names -> go names taken counts rest
        | base `Set.notMember` taken -> given base counts
        | otherwise -> let (k, name) = next (Map.findWithDefault 2 base counts) in given name (Map.insert base (k + 1) counts)
        where
          base = written e
          given name counts' = go (Map.insert e name names) (Set.insert name taken) counts' rest
          next k = let name = base <> "-" <> tshow (k :: Int) in if name `Set.member` taken then next (k + 1) else (k, name)

-- | A name in the characters of a style.
written :: Text -> Text
written t = if maybe False (isAsciiLower . fst) (T.uncons name) then name else "t-" <> name
  where
    name = T.concat (apart (pieces t))
    pieces s = case T.uncons s of
      Nothing -> []
      Just (c, rest)
        | allowed c -> let (these, others) = T.span allowed s in T.map lower these : pieces others
        | isAscii c -> "-" : pieces (T.dropWhile (\x -> isAscii x && not (allowed x)) rest)
        | otherwise -> "u" <> T.pack (showHex (ord c) "") : pieces rest
    -- a hyphen between two parts, but where one has it already
    apart = \case
      a : b : rest | not ("-" `T.isSuffixOf` a || "-" `T.isPrefixOf` b) -> a : "-" : apart (b : rest)
      a : rest -> a : apart rest
      [] -> []
    lower c = if isAsciiUpper c then toLower c else c
    allowed c = isAsciiLower c || isAsciiUpper c || isDigit c || c == '-'

{- | What to say of the declarations themselves: the names that changed, and
the declarations that nothing comes of. A declaration of a class or a
package that the text does not use is not told of.
-}
declarationRemarks :: Map Text Text -> Set Text -> [Theorem] -> [Remark]
declarationRemarks names used = go Set.empty
  where
    go seen = \case
      [] -> []
      t : rest -> [Remark "G10107" (fst (theoremAt t)) (snd (theoremAt t), theoremEnd t) text | Just text <- [remark seen t]] <> go (Set.insert (theoremName t) seen) rest

    remark seen t
      | theoremInStyle t && not isUsed = Nothing
      | T.null name = Just ("名前のない定理の宣言を使いませんでした" <> source)
      | name `Set.member` mappedEnvironments = Just (environment <> "には決まった写し方があるので、定理の宣言を使いませんでした" <> source)
      | name `Set.member` seen = Just ("定理の" <> environment <> "の宣言が重なっているので、最初の宣言を使いました" <> source)
      | not isUsed = Just ("定理の" <> environment <> "の宣言を読みましたが、使っていません" <> source)
      | Just style <- Map.lookup name names, style /= name = Just ("定理の" <> environment <> "の段落スタイルの名前を `" <> style <> "` にしました")
      | otherwise = Nothing
      where
        name = theoremName t
        isUsed = name `Set.member` used
        environment = "環境 `" <> name <> "` "
        source = "（宣言: " <> theoremSource t <> "）"
