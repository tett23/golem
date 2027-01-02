-- | The styles written in a file (root ADR 0497).
module Golem.Project.Style.Local
  ( LocalStyles (..),
    noLocalStyles,
    StyleKind (..),
    LocalValue (..),
    charStyleKeys,
    paraStyleKeys,
    regexStyleKeys,
    gradientStyleKeys,
    localGradientDef,
    localStyleDef,
    localStyleDefWithValues,
    anonymousParaDef,
    paraStyleWith,
    layoutValueNames,
    localRegexStyleDef,
    withLocalStyles,
    checkLocalStyles,
    checkLocalRegexStyles,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Data.Char (isAsciiLower, isDigit)
import Data.Either (isRight)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Project.Manifest (maxNaturalInt, messageCode)
import Golem.Project.Style.Checks
import Golem.Project.Style.Resolve
import Golem.Project.Style.Schema
import Golem.Project.Style.Types
import Golem.Project.TomlMessage (schemaMessage)
import Golem.Project.TomlSchema
import Golem.Syntax.SameKey (SameKey)
import Numeric (readFloat, readSigned)
import Toml.Schema
import Prelude hiding (fail)

{- | Styles defined in a file (docs/adr ADR 0014). A name of style.toml or
a built-in style has only the keys written, laid over the definition of
the same name by 'withLocalStyles'.
-}
data LocalStyles = LocalStyles
  { lsCharStyles :: !(Map Text CharStyleDef),
    lsParaStyles :: !(Map Text ParaStyleDef),
    -- | the regex styles of @style-def regex by paragraph style, in the order written (docs/adr ADR 0015)
    lsRegexStyles :: !(Map Text [RegexStyleDef]),
    -- | the hyphenation exceptions of @hyphenation-exceptions by language tag (docs/adr ADR 0272)
    lsHyphenationExceptions :: !(Map Text [Text]),
    -- | Complete local declarations that can shadow a project gradient (root ADR 0576).
    lsGradients :: !(Map Text GradientDef)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

noLocalStyles :: LocalStyles
noLocalStyles = LocalStyles Map.empty Map.empty Map.empty Map.empty Map.empty

-- | The kind of a style @style-def defines.
data StyleKind = CharacterKind | ParagraphKind
  deriving stock (Eq, Show)

-- | A value in the source: a word or a string.
data LocalValue = LocalWord Text | LocalString Text
  deriving stock (Eq, Show)

-- | The keys @style-def takes, as style.toml's (for completion).
charStyleKeys, paraStyleKeys, regexStyleKeys :: [Text]
-- features, an array in style.toml, is one string of elements separated by commas in @style-def (docs/adr/0268)
charStyleKeys = scalarKeys charStyleNode <> ["features", "underline", "strikethrough"]
-- border-sides, an array too, is one string of sides separated by commas (docs/adr/0271), and so are shrink-order and stretch-order, a stage of a name each (docs/adr/0278)
paraStyleKeys = scalarKeys paraStyleNode <> ["features", "border-sides", "shrink-order", "stretch-order"]
regexStyleKeys = scalarKeys regexStyleNode

gradientStyleKeys :: [Text]
gradientStyleKeys = map fst gradientFields

{- | Expand the comma-separated arguments into the same shape as style.toml.
Each error carries its code, the code of its cause of style.toml (root ADR
0547, 'schemaCauseCode'), and the written key, if it can be identified; a
stop not written as position:name is G03006.
-}
localGradientDef :: [(Text, LocalValue)] -> Either [(Text, Text, Text)] GradientDef
localGradientDef kvs = do
  fields <- traverse field kvs
  case runMatcher (fromValue (Table (table fields))) of
    Failure es -> Left (map message es)
    Success [] gradient -> Right gradient
    Success ws _ -> Left (map message ws)
  where
    field (key, value)
      | key `elem` ["from", "to", "center"] = Right (key, List (map Text (parts value)))
      | key == "stops" = do
          stops <- traverse stop (parts value)
          pure (key, List stops)
      | otherwise = Right (key, Text (raw value))
    stop t = case T.splitOn ":" t of
      [position, color]
        | [(value, "")] <- readSigned readFloat (T.unpack (T.strip position)),
          not (T.null (T.strip color)) ->
            Right (Table (table [("at", Double value), ("color", Text (T.strip color))]))
      _ -> Left [("G03006", "stops", "停止点は 0:色名,1:色名 のように書きます")]
    parts = map T.strip . T.splitOn "," . raw
    raw = \case
      LocalString t -> t
      LocalWord t -> t
    message (MatchMessage _ path coded) =
      let (code, msg) = messageCode "G03006" coded
       in (code, case path of ScopeKey k : _ -> k; _ -> "", schemaMessage path msg)

{- | The keys of one @style-def as a TOML table, read with the 'FromValue'
of style.toml: a string is a string, the words true and false are
booleans, a word of digits (with a leading -) is an integer, any other
word is a string. Errors are (code, message): G03021 for the keys of
kerning, tracking and baseline shift (docs/adr/0020), the code of the
cause of the others (root ADR 0547, 'messageCode'), G03006 otherwise.
regex-styles is a key @style-def paragraph does not have, G03136 as
another unknown key: the regex styles of a file are @style-def regex
(docs/adr ADR 0015, root ADR 0547).
-}
localStyleDef :: StyleKind -> [(Text, LocalValue)] -> Either [(Text, Text)] (Either CharStyleDef ParaStyleDef)
localStyleDef kind kvs = case kind of
  CharacterKind -> Left <$> readLocal kvs
  ParagraphKind
    | any ((== "regex-styles") . fst) kvs -> Left [("G03136", "知らないキーです: regex-styles。正規表現スタイルは @style-def regex で書きます")]
    | otherwise -> Right <$> readLocal kvs

-- | Read @style-def with the declarations loaded from style.toml (ADR 0346).
localStyleDefWithValues :: Style -> StyleKind -> [(Text, LocalValue)] -> Either [(Text, Text)] (Either CharStyleDef ParaStyleDef)
localStyleDefWithValues style kind kvs = do
  values <- traverse replace kvs
  localStyleDef kind values
  where
    prefix = case kind of CharacterKind -> "character-styles"; ParagraphKind -> "paragraph-styles"
    replace (key, value) = case (quantityKindAt [prefix, "local", key], value) of
      (_, LocalWord "auto") | kind == ParagraphKind && key == "line-pitch" -> Right (key, value)
      (_, LocalString "auto") | kind == ParagraphKind && key == "line-pitch" -> Right (key, value)
      (_, LocalWord name) | kind == ParagraphKind && key `elem` ["space-between", "space-before", "space-after"], Just (LengthKind, QuantityText lengthText) <- Map.lookup name (stLayoutValues style) -> Right (key, LocalString lengthText)
      (_, LocalString name) | kind == ParagraphKind && key `elem` ["space-between", "space-before", "space-after"], Just (LengthKind, QuantityText lengthText) <- Map.lookup name (stLayoutValues style) -> Right (key, LocalString lengthText)
      (Just wanted, LocalWord name) -> named key wanted name value
      (Just wanted, LocalString name) -> named key wanted name value
      _ -> Right (key, value)
    named key CountKind expression _ | "+" `T.isInfixOf` expression = do
      parts <- traverse countPart (T.splitOn "+" expression)
      let total = sum parts
      if total > toInteger maxNaturalInt
        then Left [("G03256", "行数が上限を超えています")]
        else Right (key, LocalWord (T.pack (show total)))
    named key wanted name original = case Map.lookup name (stLayoutValues style) of
      Nothing
        | validName name -> Left [("G03257", "値の名前がありません: " <> name)]
        | otherwise -> Right (key, original)
      Just (actual, item)
        | wanted /= actual -> Left [("G03258", "値 " <> name <> " の種類が違います: 要求 " <> kindText wanted <> "、実際 " <> kindText actual)]
        | otherwise -> Right (key, case item of QuantityText t -> LocalString t; QuantityCount n -> LocalWord (T.pack (show n)))
    kindText LengthKind = "length"
    kindText AkiKind = "aki"
    kindText CountKind = "count"
    validName name = case T.uncons name of
      Just (first, rest) -> isAsciiLower first && T.all (\c -> isAsciiLower c || isDigit c || c == '-') rest
      Nothing -> False
    countPart part
      | let digits = T.strip part, not (T.null digits), T.all isDigit digits = Right (read (T.unpack (T.strip part)))
      | otherwise = case Map.lookup (T.strip part) (stLayoutValues style) of
          Just (CountKind, QuantityCount n) -> Right n
          Just (actual, _) -> Left [("G03258", "値 " <> T.strip part <> " の種類が違います: 要求 count、実際 " <> kindText actual)]
          Nothing -> Left [("G03257", "値の名前がありません: " <> T.strip part)]

{- | The definition of a paragraph style without a name (root ADR 0467):
the keys of the named arguments of @style, based on the named style, as
@style-def paragraph t based-on=name with the keys would define t. A key
that cannot be read is left out, as the evaluation has reported it.
-}
anonymousParaDef :: Style -> Text -> [(Text, LocalValue)] -> ParaStyleDef
anonymousParaDef style name kvs =
  let readable = [kv | kv <- kvs, isRight (localStyleDefWithValues style ParagraphKind [kv])]
      defOf xs = case localStyleDefWithValues style ParagraphKind xs of
        Right (Right d) -> Just d
        _ -> Nothing
   in case defOf readable <|> defOf [] of
        Just d -> d {psBasedOn = Just name}
        -- no keys are always read
        Nothing -> error "anonymousParaDef: no keys"

{- | A paragraph style resolved through based-on, as 'paraStyle', with the
keys of @style over it (root ADR 0467); without keys it is 'paraStyle'.
-}
paraStyleWith :: Style -> Maybe Text -> [(Text, LocalValue)] -> Maybe ParaStyleDef
paraStyleWith style name [] = paraStyle style name
paraStyleWith style name kvs =
  let n = fromMaybe "body" name
      -- no style name has +, so the key names no style of the book
      key = n <> "+"
   in paraStyle style {stParaStyles = Map.insert key (anonymousParaDef style n kvs) (stParaStyles style)} (Just key)

-- | Names of declarations that a style key can accept (ADR 0346).
layoutValueNames :: Style -> StyleKind -> Text -> [Text]
layoutValueNames style kind key =
  [ name
  | (name, (actual, _)) <- Map.toList (stLayoutValues style),
    actual `elem` (if isParagraphSpacingPath [prefix, "local", key] then [LengthKind, CountKind] else catMaybes [quantityKindAt [prefix, "local", key]])
  ]
  where
    prefix = case kind of CharacterKind -> "character-styles"; ParagraphKind -> "paragraph-styles"

{- | The keys of one @style-def regex (docs/adr ADR 0015), read as a regex
style of style.toml; each error with its code (root ADR 0547).
-}
localRegexStyleDef :: [(Text, LocalValue)] -> Either [(Text, Text)] RegexStyleDef
localRegexStyleDef = readLocal

readLocal :: (FromValue a) => [(Text, LocalValue)] -> Either [(Text, Text)] a
readLocal kvs = run (Table (table [(k, value k v) | (k, v) <- kvs]))
  where
    run :: (FromValue a) => Value -> Either [(Text, Text)] a
    run v = case runMatcher (fromValue v) of
      Failure es -> Left (map message es)
      Success [] a -> Right a
      Success ws _ -> Left (map message ws)
    -- a negative number at a natural key is G02103 (docs/adr ADR 0102, docs/adr/0261)
    message (MatchMessage _ path coded) =
      let (code, msg) = messageCode (codeOf path) coded
       in (if msg == "integer out of range for Natural" then "G02103" else code, schemaMessage path msg)
    codeOf = \case
      ScopeKey k : _ | k `elem` featureKeys -> "G03021"
      -- an element of features that does not read (docs/adr/0268)
      ScopeKey "features" : ScopeIndex _ : _ -> "G03124"
      _ -> "G03006"
    -- features is one string of elements separated by commas (docs/adr/0268)
    value k v
      | k `elem` ["features", "border-sides", "shrink-order", "stretch-order"] = case v of
          LocalString t -> List (map Text (T.splitOn "," t))
          LocalWord t -> List (map Text (T.splitOn "," t))
      | otherwise = tomlValue v
    tomlValue = \case
      LocalString t -> Text t
      LocalWord "true" -> Bool True
      LocalWord "false" -> Bool False
      LocalWord w
        | isInteger w -> Integer (read (T.unpack w))
        | otherwise -> Text w
    isInteger w =
      let digits = fromMaybe w (T.stripPrefix "-" w)
       in not (T.null digits) && T.all isDigit digits

{- | The styles of style.toml with the definitions of a file over them:
the same name by 'overChar' and 'overPara' (the keys written win), a new
name added.
-}
withLocalStyles :: Style -> LocalStyles -> Style
withLocalStyles s ls =
  let laid =
        s
          { stCharStyles = Map.unionWith overChar (lsCharStyles ls) (stCharStyles s),
            stParaStyles = Map.unionWith overPara (lsParaStyles ls) (stParaStyles s)
          }
      -- the regex styles of the file after those the style resolves to (docs/adr ADR 0015)
      added p rs d = d {psRegexStyles = Just (fromMaybe [] (paraStyle laid (Just p) >>= psRegexStyles) <> rs)}
   in laid {stParaStyles = Map.foldrWithKey (\p rs -> Map.adjust (added p rs) p) (stParaStyles laid) (lsRegexStyles ls)}

{- | The checks of style.toml on the styles of a file laid over it, less
those style.toml has by itself: (code, the name of the style, message).
-}
checkLocalStyles :: Style -> LocalStyles -> [(Text, Text, Text)]
checkLocalStyles s ls =
  let base = checksOf s
      -- the indents of table, as written (golem-driver ADR 0043, docs/adr/0367)
      indents = [("G03144", n, captionIndentMessage n k) | (n, k) <- captionIndentKeys (lsParaStyles ls)]
   in nub (indents <> [c | c <- checksOf (withLocalStyles s ls {lsRegexStyles = Map.empty}), c `notElem` base])
  where
    -- the paths are of style.toml; the errors of a file are at its @style-def
    checksOf st = [(code, n, m) | (code, n, _, m) <- styleChecks "@style-def の" st]

{- | The errors of the regex styles of a file (docs/adr ADR 0015): the
paragraph style, the place of the regex style among those the file adds
to it (from 0), the code and the message. The paragraph style must exist
(G03013); the character styles of the file count.
-}
checkLocalRegexStyles :: Style -> LocalStyles -> [(Text, Int, Text, Text)]
checkLocalRegexStyles s ls =
  let combined = withLocalStyles s ls {lsRegexStyles = Map.empty}
   in concat
        [ if Map.member p (stParaStyles combined)
            then [(p, i, code, m) | (code, _, m) <- regexStyleErrors owner combined p i r]
            else [(p, i, "G03013", owner <> "スタイルの参照が不正です: 正規表現スタイルの段落スタイルがありません: " <> p)]
        | (p, rs) <- Map.toList (lsRegexStyles ls),
          (i, r) <- zip [0 ..] rs
        ]
  where
    owner = "@style-def の"
