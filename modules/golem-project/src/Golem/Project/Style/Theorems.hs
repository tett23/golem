{- | The settings of the theorems of a manuscript that style.toml does not
have, as tables to put after its text (root ADR 0855). The text that is
there is never changed: the tables are added only when the whole reads back
as the values of before with the new ones.
-}
module Golem.Project.Style.Theorems
  ( DeclaredTheorem (..),
    AddedTheorem (..),
    TheoremPlan (..),
    planTheorems,
  )
where

import Control.Monad ((<=<))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.Char (isControl, ord)
import Data.List (find)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Numerals.Format (formatNumber)
import Golem.Parser.Read (ReadFailure (..), readTomlFile)
import Golem.Syntax.Diagnostic (Diagnostic (..))
import Golem.Syntax.Span (FileId (..))
import Golem.Syntax.Text (tshow)
import Numeric (showHex)
import Toml (forgetTableAnns)
import Toml qualified
import Toml.Semantics (Table, Table' (..), Value, Value' (..))

-- | An environment that a manuscript declares.
data DeclaredTheorem = DeclaredTheorem
  { dtEnvironment :: !Text,
    -- | its paragraph style
    dtStyle :: !Text,
    -- | the word of its head
    dtName :: !Text,
    dtNumbered :: !Bool,
    -- | the style of the environment whose numbers it goes on with, or its own
    dtGroup :: !Text,
    -- | whether the manuscript uses it: only such a one is added
    dtUsed :: !Bool
  }
  deriving stock (Eq, Show)

-- | An environment whose paragraph style is added.
data AddedTheorem = AddedTheorem
  { atEnvironment :: !Text,
    atStyle :: !Text,
    -- | the word of the head
    atName :: !Text,
    -- | the head in chapter 1 with the number 1
    atExample :: !Text,
    atNumbered :: !Bool,
    -- | the word of the environment whose numbers it goes on with
    atShares :: !(Maybe Text),
    -- | whether its head is added too, and was not there
    atNewHead :: !Bool
  }
  deriving stock (Eq, Show)

data TheoremPlan = TheoremPlan
  { -- | the tables to show, with no newline before them; empty when none is missing
    tpToml :: !Text,
    {- | what to put right after the text of style.toml, with the newlines
    that it needs, or why nothing can be put there
    -} tpAppend :: !(Either Text Text),
    tpAdded :: ![AddedTheorem],
    -- | the used styles that style.toml has without a head
    tpHeadless :: ![Text]
  }
  deriving stock (Eq, Show)

{- | The settings to add to the bytes of style.toml, empty for a file that is
not there. For bytes that cannot be read, those of every used environment.
-}
planTheorems :: [DeclaredTheorem] -> ByteString -> TheoremPlan
planTheorems declared bytes =
  TheoremPlan
    { tpToml = toml,
      tpAppend = appended,
      tpAdded = map added missing,
      tpHeadless = [dtStyle d | d <- used, hasStyle d, not (hasHead d)]
    }
  where
    original = readTable bytes
    now = either (const emptyTable) snd original
    theorems = tablesOf "theorems" now
    styles = tablesOf "paragraph-styles" now
    used = filter dtUsed declared
    hasStyle d = Map.member (dtStyle d) styles
    hasHead d = Map.member (dtStyle d) theorems
    missing = filter (not . hasStyle) used

    -- the settings of the heads to add, by their styles
    heads = Map.fromList [(dtStyle d, setting d) | d <- missing, not (hasHead d)]
    setting d
      | not (dtNumbered d) = [("name", Text (dtName d)), ("numbered", Bool False)]
      | otherwise = [("name", Text (dtName d)), ("counter", Text counter)] <> [("number", Text number) | number /= defaultNumber]
      where
        (counter, number) = Map.findWithDefault (dtGroup d, defaultNumber) (dtGroup d) counters

    -- the counter and the format of each group that a new head is of
    counters = snd (foldl count (Set.empty, Map.empty) [dtStyle d | d <- declared, dtStyle d `Set.member` counted])
    counted = Set.fromList [dtGroup d | d <- missing, dtNumbered d, not (hasHead d)]
    members = Map.fromListWith (flip (<>)) [(dtGroup d, [dtStyle d]) | d <- declared]
    count (taken, known) group = case mapMaybe (settingOf <=< (`Map.lookup` theorems)) (Map.findWithDefault [] group members) of
      there : _ -> (taken, Map.insert group there known)
      [] ->
        let free name = name `Set.notMember` taken && all ((== Just group) . (`Map.lookup` groups)) (Map.findWithDefault [] name users)
            counter = fromMaybe group (find free (group : [group <> "-" <> tshow k | k <- [2 :: Int ..]]))
         in (Set.insert counter taken, Map.insert group (counter, defaultNumber) known)
    groups = Map.fromList [(dtStyle d, dtGroup d) | d <- declared]
    -- the styles that use each counter now
    users = Map.fromListWith (<>) [(counter, [style]) | (style, value) <- Map.toList theorems, Just (counter, _) <- [settingOf value]]

    after = put "paragraph-styles" [(dtStyle d, tableOf []) | d <- missing] (put "theorems" (Map.toList (Map.map tableOf heads)) now)
    headsAfter = tablesOf "theorems" after

    toml = T.intercalate "\n" (concatMap tables missing)
    tables d =
      ("[paragraph-styles." <> dtStyle d <> "]\n")
        : ["[theorems." <> dtStyle d <> "]\n" <> T.concat [key <> " = " <> written value <> "\n" | (key, value) <- keys] | Just keys <- [Map.lookup (dtStyle d) heads]]

    appended
      | T.null toml = Right ""
      | otherwise = do
          (text, _) <- original
          let end
                | T.null text = ""
                | "\n" `T.isSuffixOf` text = "\n"
                | otherwise = "\n\n"
          case readTable (TE.encodeUtf8 (text <> end <> toml)) of
            Right (_, table) | table == after -> Right (end <> toml)
            _ -> Left "style.toml の今の書き方では、末尾に足した設定を読めません"

    added d =
      AddedTheorem
        { atEnvironment = dtEnvironment d,
          atStyle = dtStyle d,
          atName = nameOf d,
          atExample = headOf d,
          atNumbered = numbered d,
          atShares = nameOf <$> (sharedWith d =<< Map.lookup (dtGroup d) owners),
          atNewHead = Map.member (dtStyle d) heads
        }
    owners = Map.fromList [(dtStyle d, d) | d <- declared]
    -- the environment that the group is of, unless its setting counts otherwise
    sharedWith d owner
      | dtStyle owner == dtStyle d || not (numbered d) = Nothing
      | Just value <- headAfter owner, (fst <$> settingOf value) /= (fmap fst . settingOf =<< headAfter d) = Nothing
      | otherwise = Just owner

    headAfter d = Map.lookup (dtStyle d) headsAfter
    nameOf d = fromMaybe (dtName d) (textAt "name" =<< headAfter d)
    numbered d = maybe (dtNumbered d) isNumbered (headAfter d)
    headOf d
      | numbered d, Right number <- formatNumber (maybe defaultNumber snd (settingOf =<< headAfter d)) [1] (Just 1), not (T.null number) = nameOf d <> " " <> number
      | otherwise = nameOf d

-- | The number of [theorems.<name>] without one (root ADR 0641).
defaultNumber :: Text
defaultNumber = "{chapter}.{n}"

-- | The counter and the format of the number of a setting; nothing for one that counts nothing.
settingOf :: Value -> Maybe (Text, Text)
settingOf value
  | isNothing counter && not (isNumbered value) = Nothing
  | otherwise = Just (fromMaybe "theorem" counter, fromMaybe defaultNumber (textAt "number" value))
  where
    counter = textAt "counter" value

isNumbered :: Value -> Bool
isNumbered value = keyAt "numbered" value /= Just (Bool False)

keyAt :: Text -> Value -> Maybe Value
keyAt key = \case
  Table (MkTable entries) -> snd <$> Map.lookup key entries
  _ -> Nothing

textAt :: Text -> Value -> Maybe Text
textAt key value = case keyAt key value of
  Just (Text t) -> Just t
  _ -> Nothing

-- ------------------------------------------------------------ TOML

emptyTable :: Table
emptyTable = MkTable Map.empty

-- | The text of style.toml and its values, or why Golem does not read it as TOML.
readTable :: ByteString -> Either Text (Text, Table)
readTable bytes = do
  text <- first (\failed -> unread <> T.concat ["（" <> diagMessage d <> "）" | d <- take 1 (rfDiagnostics failed)]) (readTomlFile (FileId 0) "style.toml" bytes)
  either (const (Left unread)) (Right . (text,) . forgetTableAnns) (Toml.parse text)
  where
    unread = "style.toml を TOML として読めません"

-- | The entries of a table at the top; none for a value that is no table.
tablesOf :: Text -> Table -> Map Text Value
tablesOf key (MkTable top) = case snd <$> Map.lookup key top of
  Just (Table (MkTable entries)) -> Map.map snd entries
  _ -> Map.empty

-- | A table with entries put in a table of its top; none make no table.
put :: Text -> [(Text, Value)] -> Table -> Table
put key entries table@(MkTable top)
  | null entries = table
  | otherwise = MkTable (Map.insert key ((), Table (MkTable (Map.map ((),) (Map.fromList entries <> tablesOf key table)))) top)

tableOf :: [(Text, Value)] -> Value
tableOf entries = Table (MkTable (Map.fromList [(k, ((), v)) | (k, v) <- entries]))

-- | A value of a setting to add, a string or a boolean.
written :: Value -> Text
written = \case
  Text t -> "\"" <> T.concatMap character t <> "\""
  Bool b -> if b then "true" else "false"
  _ -> "\"\""
  where
    character c
      | c == '"' || c == '\\' = T.pack ['\\', c]
      | isControl c = "\\u" <> T.justifyRight 4 '0' (T.pack (showHex (ord c) ""))
      | otherwise = T.singleton c
