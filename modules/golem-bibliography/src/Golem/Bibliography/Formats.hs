{- | The conditional pieces of a bibliography declaration (root ADR 0470).
The reader takes the caller's table of field names, and the renderer takes
already formatted field values. Neither knows the entry data or the
selected style. Field identities remain available for per-field output styles.
-}
module Golem.Bibliography.Formats
  ( BibliographyPiece,
    parseBibliographyPiece,
    bibliographyPieceFields,
    bibliographyPieceNumberNotations,
    BibliographyFragment (..),
    renderBibliographyFragmentsDeferring,
    bibliographyEntryParts,
    bibliographyDoubledPeriods,
  )
where

import Data.Bifunctor (first)
import Data.Char (isSpace, ord, toLower)
import Data.List (sort)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Read qualified as TR
import Golem.Bibliography (EntryPart (..))
import Golem.Numerals.Format (Braces (..), Piece (..), Slot (..), formatReason, parseFormatWithNotations, unknownSlot)
import Golem.Numerals.Notation (Notation, notationName, notations, ordinalEnNotation, writeNumber)

-- | One conditional piece, parsed once; a slot keeps its name and @?@.
newtype BibliographyPiece = BibliographyPiece [Piece BibliographySlot]
  deriving stock (Eq, Show)

data BibliographySlot = FieldSlot !Text !Bool | AbsenceSlot !Text
  deriving stock (Eq, Show)

{- | Reads one piece using the common brace and notation syntax. Names
must be in the supplied table; @{volume?}@ is optional and
@{volume?:kanji}@ is its optional form with a notation. @{!DOI}@ keeps a
piece only when DOI is unavailable and never writes a value itself.
-}
parseBibliographyPiece :: [Text] -> Text -> Either Text BibliographyPiece
parseBibliographyPiece names source = do
  (pieces, _) <- first formatReason (parseFormatWithNotations (notations <> [ordinalEnNotation]) EscapesOnly table source)
  pure (BibliographyPiece pieces)
  where
    table written
      | Just name <- T.stripPrefix "!" written =
          if not (T.null name) && name `elem` names
            then Right (TextSlot (AbsenceSlot name))
            else Left (unknownSlot ("未知の不在条件です: {" <> written <> "}"))
    table written =
      let (name, optional) = maybe (written, False) (,True) (T.stripSuffix "?" written)
       in if not (T.null name) && name `elem` names
            then Right (NumberSlot (FieldSlot name optional))
            else Left (unknownSlot ("未知の差し込みです: {" <> written <> "}"))

{- | Literal punctuation, or a formatted value retaining its field identity,
with the markup set in its place (root ADR 0790).
-}
data BibliographyFragment a
  = BibliographyLiteral !Text
  | BibliographyField !Text !Text !(Maybe [a])
  deriving stock (Eq, Show)

{- | Apply per-field character styles without styling adjacent punctuation.
URL fields keep the existing URL behavior of each output, one part for the
whole value. Within one piece and outside URL values, text that starts with
@http://@ or @https://@ (in any case) is one URL part too, across literals
and other fields (root ADR 0626). It ends before white space, kanji, kana,
full-width punctuation, a URL value or the end of the piece; final @.@,
@,@, @;@ and @:@ stay outside. A URL part takes no field style; the text
around it keeps the parts of its fragments. A field with markup is one part:
a URL that touches its characters is not a part (root ADR 0790).
-}
bibliographyEntryParts :: Map Text Text -> [[BibliographyFragment a]] -> [EntryPart a]
bibliographyEntryParts styles = concatMap (concatMap run . runs)
  where
    runs fragments = case break isUrlField fragments of
      (texts, []) -> [Left texts]
      (texts, url : rest) -> Left texts : Right url : runs rest
    isUrlField = \case
      BibliographyField "URL" _ _ -> True
      _ -> False
    run = \case
      Right fragment -> [fragmentPart fragment (fragmentText fragment)]
      Left fragments -> case filter (not . touchesMarkup fragments) (pieceUrlSpans (T.concat (map fragmentText fragments))) of
        [] -> [fragmentPart fragment (fragmentText fragment) | fragment <- fragments]
        spans -> withUrls spans fragments
    boundsOf = scanl (+) 0 . map (T.length . fragmentText)
    touchesMarkup fragments (start, end) =
      let bounds = boundsOf fragments
       in or [from < end && start < to | (BibliographyField _ _ (Just _), from, to) <- zip3 fragments bounds (drop 1 bounds)]
    withUrls spans fragments =
      let bounds = boundsOf fragments
          located = zip3 fragments bounds (drop 1 bounds)
          whole = T.concat (map fragmentText fragments)
          cuts = nubOrd (sort (concat [[a, b] | (a, b) <- spans] <> bounds))
          segment (a, b) = case [s | s@(start, end) <- spans, start <= a, b <= end] of
            (start, end) : _
              | a == start -> [EntryUrl (slice start end whole)]
              | otherwise -> []
            [] -> [fragmentPart fragment (slice a b whole) | (fragment, from, to) <- located, from <= a, b <= to]
       in concatMap segment [(a, b) | (a, b) <- zip cuts (drop 1 cuts), a < b]
    fragmentPart fragment text = case fragment of
      BibliographyLiteral _ -> EntryText text
      BibliographyField name _ markup ->
        let part = if name == "URL" then EntryUrl text else maybe (EntryText text) (EntryMarkup text) markup
         in maybe part (\style -> EntryStyled style [part]) (Map.lookup name styles)
    slice a b = T.take (b - a) . T.drop a
    nubOrd = map NE.head . NE.group

fragmentText :: BibliographyFragment a -> Text
fragmentText = \case
  BibliographyLiteral text -> text
  BibliographyField _ text _ -> text

{- | The URLs of one run of a piece as character offsets (start, end):
from @http://@ or @https://@ in any case to the character before white
space, kanji, kana or full-width punctuation, or to the end of the run,
less final @.@, @,@, @;@ and @:@ (root ADR 0626).
-}
pieceUrlSpans :: Text -> [(Int, Int)]
pieceUrlSpans = go 0
  where
    go offset text = case [i | (i, rest) <- zip [0 ..] (T.tails text), startsUrl rest] of
      [] -> []
      i : _ ->
        let body = T.dropWhileEnd (`elem` (".,;:" :: String)) (T.takeWhile (not . endsUrl) (T.drop i text))
            start = offset + i
            end = start + T.length body
         in (start, end) : go end (T.drop (i + T.length body) text)
    startsUrl rest = any (\scheme -> T.map toLower (T.take (T.length scheme) rest) == scheme) ["http://", "https://"]

{- | White space, kanji, kana and full-width punctuation end a URL in a
piece (root ADR 0626).
-}
endsUrl :: Char -> Bool
endsUrl c =
  isSpace c
    || within 0x3000 0x30FF -- CJK symbols and punctuation, hiragana, katakana
    || within 0x31F0 0x31FF -- katakana phonetic extensions
    || within 0x3400 0x4DBF -- CJK unified ideographs extension A
    || within 0x4E00 0x9FFF -- CJK unified ideographs
    || within 0xF900 0xFAFF -- CJK compatibility ideographs
    || within 0xFF01 0xFF0F -- full-width punctuation
    || within 0xFF1A 0xFF20
    || within 0xFF3B 0xFF40
    || within 0xFF5B 0xFF9F -- full-width punctuation, half-width katakana
    || within 0x20000 0x3FFFF -- CJK unified ideographs, extensions B and later
  where
    within a b = let n = ord c in a <= n && n <= b

{- | Render the retained pieces, one list of fragments for each piece
(root ADR 0626 reads a URL within one piece). A missing required value removes its
entire piece, including punctuation; optional values alone vanish. Empty
values count as missing. Values are literal text, never formats. An
integer uses the requested notation; other values stay as written. Field
lookup can distinguish a plain value from an explicit number notation,
for example a month label from its numeric month (root ADR 0470).

Keep a selected field's literal value and explicit notation for a later
numbering pass. Other fields use the existing formatting and range checks.
Missing fields and conditional pieces are resolved before deferral. The
markup of a field goes with its value as written, not with a number that a
notation writes in its place (root ADR 0790).
-}
renderBibliographyFragmentsDeferring :: (Text -> Bool) -> (Text -> Maybe Notation -> Maybe Text) -> (Text -> Maybe [a]) -> [BibliographyPiece] -> Either Text [[(BibliographyFragment a, Maybe Notation)]]
renderBibliographyFragmentsDeferring defer value markup = traverse render
  where
    present name notation = value name notation >>= \t -> if T.null t then Nothing else Just t
    render (BibliographyPiece pieces)
      | any missing pieces = Right []
      | otherwise = concat <$> traverse substitute pieces
    missing = \case
      PLit _ -> False
      PText slot -> missingSlot slot Nothing
      PNumber slot notation -> missingSlot slot notation
    missingSlot (FieldSlot name optional) notation = not optional && isNothing (present name notation)
    missingSlot (AbsenceSlot name) _ = isJust (present name Nothing)
    substitute = \case
      PLit t -> Right [(fragment, Nothing) | fragment <- literal t]
      PText (AbsenceSlot _) -> Right []
      PNumber (AbsenceSlot _) _ -> Right []
      PText (FieldSlot name _) -> Right (field name (fromMaybe "" (present name Nothing)) Nothing)
      PNumber (FieldSlot name _) notation -> case present name notation of
        Nothing -> Right []
        Just t | defer name -> Right (field name t notation)
        Just t -> case (notation, integer t) of
          (Just n, Just k) -> case writeNumber n k of
            Just result -> Right [(BibliographyField name result Nothing, notation) | not (T.null result)]
            Nothing -> Left ("差し込み {" <> name <> "} の数を " <> notationName n <> " で表せません: " <> t)
          _ -> Right (field name t notation)
    integer t = case TR.signed TR.decimal t of
      Right (n, rest) | T.null rest -> Just (n :: Integer)
      _ -> Nothing

    literal t = [BibliographyLiteral t | not (T.null t)]
    field name t notation = [(BibliographyField name t (markup name), notation) | not (T.null t)]

-- | Referenced fields before conditional pieces are omitted.
bibliographyPieceFields :: BibliographyPiece -> [Text]
bibliographyPieceFields (BibliographyPiece pieces) = concatMap field pieces
  where
    field (PLit _) = []
    field (PText slot) = [slotName slot]
    field (PNumber slot _) = [slotName slot]
    slotName (FieldSlot name _) = name
    slotName (AbsenceSlot name) = name

{- | Only explicit number notations in parsed slots; literal escapes and
absence conditions do not select a number view (root ADR 0480 I5-I7).
-}
bibliographyPieceNumberNotations :: BibliographyPiece -> [(Text, Notation)]
bibliographyPieceNumberNotations (BibliographyPiece pieces) =
  [(name, notation) | PNumber (FieldSlot name _) (Just notation) <- pieces]

{- | The fields whose value ends with a period right before a literal that
starts with one (root ADR 0487), one name per place, in fragment order.
Omitted pieces are already gone, so the literal is the one written next.
Field pairs, literal pairs and a literal before a field are not looked at.
-}
bibliographyDoubledPeriods :: [BibliographyFragment a] -> [Text]
bibliographyDoubledPeriods fragments =
  [ name
  | (BibliographyField name value _, BibliographyLiteral next) <- zip fragments (drop 1 fragments),
    "." `T.isSuffixOf` value,
    "." `T.isPrefixOf` next
  ]
