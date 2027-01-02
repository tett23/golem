{- | The formats of style.toml with slots in braces (docs/adr/0177): the
mark of a note, the numbers of a list, a running head and the numbers of
headings, figures, code blocks and folios. One reader for all of them;
each format passes the table of its slot names.
-}
module Golem.Numerals.Format
  ( Slot (..),
    Piece (..),
    Braces (..),
    Legacy (..),
    FormatCause (..),
    FormatError (..),
    unknownSlot,
    parseFormat,
    parseFormatWithNotations,
    singleNumber,
    escapeLiteral,
    MarkFormat (..),
    defaultMarkFormat,
    parseMarkFormat,
    renderMarkFormat,
    formatNumber,
    formatNumberIn,
    formatNumberWith,
    Count,
    formatCounts,
    formatRefCounts,
    formatTagNumber,
    Unwritable (..),
    NumberSlotName (..),
    numberFormatSlots,
    parseNumberFormatText,
    headingNumberFormatSlots,
    parseHeadingNumberFormatText,
    formatUsesChapter,
  )
where

import Control.DeepSeq (NFData)
import Data.Bifunctor (bimap, first)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Numerals.Notation
import Golem.Syntax.SameKey (SameKey)

-- | What a name in braces is, by the table of a format.
data Slot a
  = -- | a slot that writes text (a running head): no notation
    TextSlot a
  | -- | a number: @{<name>}@ or @{<name>:<notation>}@
    NumberSlot a
  | -- | a number in the notation of a sample (@{一}@ of [lists]): read, so that style.toml can report it as the retired form G03251 (ADR 0344)
    SampleSlot a Notation

-- | A piece of a format read: text, a text slot or a number slot with the notation written.
data Piece a
  = PLit !Text
  | PText a
  | PNumber a !(Maybe Notation)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | How braces themselves are written: by the escapes only, or also as
@{{@ and @}}@, which are read so that style.toml can report them as the retired forms G03250 and G03252 (ADR 0344).
-}
data Braces = EscapesOnly | DoubledToo
  deriving stock (Eq, Show)

-- | A way of writing to be retired that a format uses.
data Legacy
  = -- | @{{@ or @}}@
    LegacyBraces
  | -- | a sample in braces (@{一}@), as written, and its notation
    LegacySample !Text !Notation
  deriving stock (Eq, Show)

{- | Why a format does not read (root ADR 0413): one constructor for each
cause, so that a reader of style.toml can choose a code for it.
-}
data FormatCause
  = -- | the table of the format has no slot of the name (or the name is empty, as in @{:kanji}@)
    UnknownSlot
  | -- | a notation after the colon of a slot that writes text
    NotationOnText
  | -- | a notation not in the table of notations
    UnknownNotation
  | -- | a notation after the colon of a sample (@{一:kanji}@)
    NotationOnSample
  | -- | a @{@ not closed
    UnclosedBrace
  | -- | a @}@ without its @{@
    UnopenedBrace
  | -- | an empty slot @{}@
    EmptySlot
  | -- | a character after @\\@ that is not @{@, @}@ or @\\@
    BadEscape
  | -- | a @\\@ at the end of the format
    TrailingBackslash
  deriving stock (Eq, Show)

-- | The cause of an error of a format and its reason, in Japanese.
data FormatError = FormatError
  { formatCause :: !FormatCause,
    formatReason :: !Text
  }
  deriving stock (Eq, Show)

-- | A name the table of a format does not have, with the reason.
unknownSlot :: Text -> FormatError
unknownSlot = FormatError UnknownSlot

{- | Reads a format: text, escapes (@\\{@, @\\}@, @\\\\@) and slots in
braces, a number slot with a notation after a colon. The table gives the
slot of a name, or why it is wrong. 'Left' is the first error read from
the front, its cause and its reason in Japanese; the uses of the forms to
be retired come with the pieces.
-}
parseFormat :: Braces -> (Text -> Either FormatError (Slot a)) -> Text -> Either FormatError ([Piece a], [Legacy])
parseFormat = parseFormatWithNotations notations

{- | Reads with the caller's notation table. Bibliography declarations add
their own notations without extending the formats of marks or headings.
-}
parseFormatWithNotations :: [Notation] -> Braces -> (Text -> Either FormatError (Slot a)) -> Text -> Either FormatError ([Piece a], [Legacy])
parseFormatWithNotations allowed braces table = fmap finish . go [] [] . T.unpack
  where
    finish (ps, ls) = (merge (reverse ps), reverse ls)
    go ps ls = \case
      [] -> Right (ps, ls)
      '\\' : c : rest
        | c `elem` ("{}\\" :: String) -> go (PLit (T.singleton c) : ps) ls rest
        | otherwise -> Left (FormatError BadEscape ("\\ の後には {、}、\\ のどれかを書きます: \\" <> T.singleton c))
      ['\\'] -> Left (FormatError TrailingBackslash "書式の末尾に \\ があります。文字の \\ は \\\\ と書きます")
      '{' : '{' : rest | braces == DoubledToo -> go (PLit "{" : ps) (LegacyBraces : ls) rest
      '}' : '}' : rest | braces == DoubledToo -> go (PLit "}" : ps) (LegacyBraces : ls) rest
      '{' : rest -> case break (`elem` ("{}\\" :: String)) rest of
        (name, '}' : after) -> do
          (p, l) <- slot (T.pack name)
          go (p : ps) (maybe ls (: ls) l) after
        _ -> Left (FormatError UnclosedBrace "閉じていない { があります。文字の { は \\{ と書きます")
      '}' : _ -> Left (FormatError UnopenedBrace "対応する { のない } があります。文字の } は \\} と書きます")
      c : rest -> go (PLit (T.singleton c) : ps) ls rest
    slot written =
      let (name, colon) = T.breakOn ":" written
          notationOf = T.drop 1 colon
       in if T.null written
            then Left (FormatError EmptySlot "空の差し込み {} があります")
            else do
              s <- table name
              case s of
                TextSlot a
                  | T.null colon -> Right (PText a, Nothing)
                  | otherwise -> Left (FormatError NotationOnText ("数でない差し込みには表記を書けません: {" <> written <> "}"))
                NumberSlot a
                  | T.null colon -> Right (PNumber a Nothing, Nothing)
                  | otherwise -> case find ((== notationOf) . notationName) allowed of
                      Just n -> Right (PNumber a (Just n), Nothing)
                      Nothing -> Left (FormatError UnknownNotation ("表にない表記です: {" <> written <> "}。" <> T.intercalate "、" (map notationName allowed) <> " のどれかを書きます"))
                SampleSlot a n
                  | T.null colon -> Right (PNumber a (Just n), Just (LegacySample name n))
                  | otherwise -> Left (FormatError NotationOnSample ("表にない差し込みです: {" <> written <> "}"))
    merge = \case
      PLit a : PLit b : rest -> merge (PLit (a <> b) : rest)
      x : rest -> x : merge rest
      [] -> []

{- | The one number slot of a format and the text around it: the text
before, the slot, its notation and the text after.
-}
singleNumber :: [Piece a] -> Either Text (Text, a, Maybe Notation, Text)
singleNumber ps = case [() | PNumber {} <- ps] of
  [_] ->
    let (before, rest) = break isNumber ps
     in case rest of
          PNumber a n : after -> Right (literal before, a, n, literal after)
          _ -> Left "番号の差し込みがありません"
  [] -> Left "番号の差し込みがありません"
  _ -> Left "番号の差し込みが二つ以上あります"
  where
    isNumber = \case
      PNumber {} -> True
      _ -> False
    literal xs = T.concat [t | PLit t <- xs]

-- | Text as a format writes it: @{@, @}@ and @\\@ escaped.
escapeLiteral :: Text -> Text
escapeLiteral = T.concatMap (\c -> if c `elem` ("{}\\" :: String) then T.pack ['\\', c] else T.singleton c)

{- | The format of the mark of a note (@[notes] mark-format@): the text
before the number, its notation and the text after it. @{n}@ is Arabic
(golem-driver ADR 0025).
-}
data MarkFormat = MarkFormat
  { mfPrefix :: !Text,
    mfNotation :: !Notation,
    mfSuffix :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | @*{n}@.
defaultMarkFormat :: MarkFormat
defaultMarkFormat = MarkFormat "*" arabic ""

-- | Reads @[notes] mark-format@: exactly one @{n}@ or @{n:<notation>}@.
parseMarkFormat :: Text -> Either Text MarkFormat
parseMarkFormat t = do
  (ps, _) <- first formatReason (parseFormat EscapesOnly table t)
  (pre, (), n, suf) <- singleNumber ps
  pure (MarkFormat pre (fromMaybe arabic n) suf)
  where
    table = \case
      "n" -> Right (NumberSlot ())
      name -> Left (unknownSlot ("表にない差し込みです: {" <> name <> "}。注の番号は {n} か {n:<表記>} と書きます"))

-- | The mark format as style.toml writes it.
renderMarkFormat :: MarkFormat -> Text
renderMarkFormat (MarkFormat pre n suf) =
  escapeLiteral pre <> "{n" <> (if n == arabic then "" else ":" <> notationName n) <> "}" <> escapeLiteral suf

-- | What the slots of a number format of a heading, a figure, a code block or a folio write.
data NumberSlotName = SlotOwn | SlotLevel Int | SlotChapter
  deriving stock (Eq, Show)

-- | The slots of the number formats of figures, code blocks and folios: @{n}@, @{1}@, @{2}@ and @{chapter}@.
numberFormatSlots :: Text -> Either FormatError (Slot NumberSlotName)
numberFormatSlots = \case
  "n" -> Right (NumberSlot SlotOwn)
  "1" -> Right (NumberSlot (SlotLevel 0))
  "2" -> Right (NumberSlot (SlotLevel 1))
  "chapter" -> Right (NumberSlot SlotChapter)
  name -> Left (unknownSlot ("表にない差し込みです: {" <> name <> "}。{n}、{1}、{2}、{chapter} のどれかを書きます"))

-- | Reads a number format; 'Left' is the reason, in Japanese.
parseNumberFormatText :: Text -> Either Text [Piece NumberSlotName]
parseNumberFormatText t = bimap formatReason fst (parseFormat EscapesOnly numberFormatSlots t)

{- | The slots of the number formats of headings (docs/adr/0188): @{n}@,
@{1}@ to @{5}@ and @{chapter}@. Which of @{1}@ to @{5}@ a heading may
use depends on its level; style.toml checks that.
-}
headingNumberFormatSlots :: Text -> Either FormatError (Slot NumberSlotName)
headingNumberFormatSlots = \case
  "n" -> Right (NumberSlot SlotOwn)
  "chapter" -> Right (NumberSlot SlotChapter)
  name
    | [c] <- T.unpack name, c >= '1', c <= '5' -> Right (NumberSlot (SlotLevel (fromEnum c - fromEnum '1')))
    | otherwise -> Left (unknownSlot ("表にない差し込みです: {" <> name <> "}。{n}、{1} から {5}、{chapter} のどれかを書きます"))

-- | Reads a number format of a heading; 'Left' is the reason, in Japanese.
parseHeadingNumberFormatText :: Text -> Either Text [Piece NumberSlotName]
parseHeadingNumberFormatText t = bimap formatReason fst (parseFormat EscapesOnly headingNumberFormatSlots t)

-- | Whether a number format has a slot of the chapter (G04004).
formatUsesChapter :: Text -> Bool
formatUsesChapter t = either (const False) (any isChapter) (parseNumberFormatText t)
  where
    isChapter = \case
      PNumber SlotChapter _ -> True
      _ -> False

{- | A slot of a number format whose notation cannot write its number
(docs/adr/0213): the slot as written, such as @n:circled@, and the number.
-}
data Unwritable = Unwritable
  { -- | the slot as written, n:circled
    uwSlot :: !Text,
    uwNumber :: !Integer
  }
  deriving stock (Eq, Show)

{- | Fills a number format: the own number (the last of the levels), the
numbers of the levels and that of the chapter, each in its notation,
Arabic without one. A slot without its number writes nothing. A number its
notation cannot write is the 'Left' of the first such slot from the left
(docs/adr/0213), never written in another notation. A format that does
not read is its text. It reads the slots of headings, which hold those of
the other number formats.
-}
formatNumber :: Text -> [Integer] -> Maybe Integer -> Either Unwritable Text
formatNumber = formatNumberIn Nothing

{- | 'formatNumber' whose slots without a notation write their numbers in
the notation given, Arabic without one: the folio @{n}@ in the notation of
its section (docs/adr/0260). A number that notation cannot write is the
'Left' of its slot as written, without a notation, such as @n@.
-}
formatNumberIn :: Maybe Notation -> Text -> [Integer] -> Maybe Integer -> Either Unwritable Text
formatNumberIn = formatNumberWith id (T.pack . show)

{- | 'formatNumberIn' in pieces: the first function takes each text, and the
second each number of a slot without a notation when none is given (root ADR
0809).
-}
formatNumberWith :: (Monoid m) => (Text -> m) -> (Integer -> m) -> Maybe Notation -> Text -> [Integer] -> Maybe Integer -> Either Unwritable m
formatNumberWith text plain implicit fmt levels chapter = case parseHeadingNumberFormatText fmt of
  Left _ -> Right (text fmt)
  Right ps -> piecesWith mempty text plain implicit (map Just levels) (Just <$> chapter) ps

{- | A number that may not be known (root ADR 0872): Nothing is written as the
text given for it, whatever the notation of its slot.
-}
type Count = Maybe Integer

-- | 'formatNumber' of numbers that may not be known, with the text for those; the chapter is Nothing when there is none.
formatCounts :: Text -> Text -> [Count] -> Maybe Count -> Either Unwritable Text
formatCounts unknown fmt levels chapter = either (const (Right fmt)) (formatPieces unknown Nothing levels chapter) (parseHeadingNumberFormatText fmt)

{- | 'formatCounts' for @[ref-number]@ (root ADR 0641): strips any literal
pieces before the first slot and after the last slot.
-}
formatRefCounts :: Text -> Text -> [Count] -> Maybe Count -> Either Unwritable Text
formatRefCounts unknown fmt levels chapter = case parseHeadingNumberFormatText fmt of
  Left _ -> Right fmt
  Right ps ->
    let trimmed = reverse (dropWhile isLit (reverse (dropWhile isLit ps)))
     in if null trimmed
          then Right fmt
          else formatPieces unknown Nothing levels chapter trimmed
  where
    isLit = \case
      PLit _ -> True
      _ -> False

{- | Formats an explicit @\\tag{...}@ by replacing the span from the first
slot to the last slot of a number format with the tag text (root ADR 0641).
-}
formatTagNumber :: Text -> Text -> Text
formatTagNumber fmt tag = case parseHeadingNumberFormatText fmt of
  Left _ -> tag
  Right ps ->
    let (pre, rest) = span isLit ps
        post = reverse (takeWhile isLit (reverse rest))
     in T.concat [t | PLit t <- pre] <> tag <> T.concat [t | PLit t <- post]
  where
    isLit = \case
      PLit _ -> True
      _ -> False

formatPieces :: Text -> Maybe Notation -> [Count] -> Maybe Count -> [Piece NumberSlotName] -> Either Unwritable Text
formatPieces unknown = piecesWith unknown id (T.pack . show)

-- | 'formatPieces' for 'formatNumberWith'.
piecesWith :: (Monoid m) => m -> (Text -> m) -> (Integer -> m) -> Maybe Notation -> [Count] -> Maybe Count -> [Piece NumberSlotName] -> Either Unwritable m
piecesWith unknown text plain implicit levels chapter ps = mconcat <$> traverse fill ps
  where
    own = if null levels then Just 0 else last levels
    fill = \case
      PLit t -> Right (text t)
      PText _ -> Right mempty
      PNumber s n -> maybe (Right mempty) (written s n) (value s)
    value = \case
      SlotOwn -> Just own
      SlotLevel i -> case drop i levels of
        (x : _) -> Just x
        [] -> Nothing
      SlotChapter -> chapter
    written s n = maybe (Right unknown) (known s n)
    known s n k = case (n, implicit) of
      (Nothing, Nothing) -> Right (plain k)
      (Nothing, Just x) -> maybe (Left (Unwritable (slotText s) k)) (Right . text) (writeNumber x k)
      (Just x, _) -> maybe (Left (Unwritable (slotText s <> ":" <> notationName x) k)) (Right . text) (writeNumber x k)
    slotText = \case
      SlotOwn -> "n"
      SlotLevel i -> T.pack (show (i + 1))
      SlotChapter -> "chapter"
