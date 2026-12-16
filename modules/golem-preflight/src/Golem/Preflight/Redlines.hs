{- | The redlines of a book at preflight (root ADR 0678): the tickets of
@.golem/redlines/@ in the version 1 JSON of Aleph ADR 0246, checked
against their events and the manuscript. A ticket still open is G09115; a
ticket that cannot be read, whose history contradicts itself, or whose
applied proposal cannot be confirmed in the manuscript is G09116. The
functions are pure: golem-driver lists the directory and reads the
manuscripts the tickets name.
-}
module Golem.Preflight.Redlines
  ( Entry (..),
    Check (..),
    Finding (..),
    OpenTicket (..),
    openTickets,
    redlinesDir,
    ticketTargets,
    findings,
    changedDuring,
    redlineDiagnostics,
  )
where

import Control.Monad (unless, when)
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit, isHexDigit, ord)
import Data.Either (lefts)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Scientific (Scientific, floatingOrInteger)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector qualified as V
import Data.Word (Word16)
import Golem.Preflight.Rules (Level (..))
import Golem.Syntax (Diagnostic (..), Fact (..), FileId, Severity (..), diagnostic, mkSpan)
import Golem.Syntax.Sha256 (sha256)
import Numeric (showHex)

-- | The directory of the tickets, from the root of the project.
redlinesDir :: FilePath
redlinesDir = ".golem/redlines"

-- | One path of the listing: the bytes of a ticket, or why it cannot be one.
data Entry = EntryBytes !ByteString | EntryUnreadable !Text
  deriving stock (Eq, Show)

-- | What a ticket is to a submission.
data Check = Resolved | Open | Unverified !Text
  deriving stock (Eq, Show)

{- | A ticket that stops a submission: its code, ID, file, the manuscript it
names (or its own path when it has none), kind, status, reason and the
range of the manuscript that was confirmed. No body, name nor reply.
-}
data Finding = Finding
  { fiCode :: !Text,
    fiId :: !(Maybe Text),
    fiTicket :: !FilePath,
    fiPath :: !Text,
    fiKind :: !(Maybe Text),
    fiStatus :: !(Maybe Text),
    fiReason :: !Text,
    fiSpan :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Show)

-- ------------------------------------------------------------------ JSON

{- | RFC 8785: members sorted by their UTF-16 code units, strings escaped as
ECMAScript does, no whitespace. Numbers are integers of at most 2^53; any
other number is not canonicalised here.
-}
canonicalJson :: Value -> Maybe B.Builder
canonicalJson = \case
  Null -> Just "null"
  Bool b -> Just (if b then "true" else "false")
  String t -> Just (jsonString t)
  Number n -> case integral n of
    Just i | abs i <= 2 ^ (53 :: Int) -> Just (B.integerDec i)
    _ -> Nothing
  Array xs -> (\bs -> "[" <> commas bs <> "]") <$> mapM canonicalJson (V.toList xs)
  Object o ->
    (\bs -> "{" <> commas bs <> "}")
      <$> mapM (\(k, v) -> ((jsonString (Key.toText k) <> ":") <>) <$> canonicalJson v) (sortOn (utf16 . Key.toText . fst) (KM.toList o))
  where
    commas = mconcat . zipWith (\i b -> (if i == (0 :: Int) then mempty else ",") <> b) [0 ..]

integral :: Scientific -> Maybe Integer
integral n = case floatingOrInteger n :: Either Double Integer of
  Right i -> Just i
  Left _ -> Nothing

utf16 :: Text -> [Word16]
utf16 = concatMap unit . T.unpack
  where
    unit c
      | ord c < 0x10000 = [fromIntegral (ord c)]
      | otherwise = let n = ord c - 0x10000 in [fromIntegral (0xD800 + n `div` 0x400), fromIntegral (0xDC00 + n `mod` 0x400)]

jsonString :: Text -> B.Builder
jsonString t = "\"" <> T.foldr (\c b -> escape c <> b) mempty t <> "\""
  where
    escape = \case
      '"' -> "\\\""
      '\\' -> "\\\\"
      '\b' -> "\\b"
      '\f' -> "\\f"
      '\n' -> "\\n"
      '\r' -> "\\r"
      '\t' -> "\\t"
      c | ord c < 0x20 -> B.string7 ("\\u" <> pad (showHex (ord c) ""))
      c -> B.charUtf8 c
    pad s = replicate (4 - length s) '0' <> s

hexSha :: ByteString -> Text
hexSha = T.pack . concatMap (\w -> let s = showHex w "" in if length s == 1 then '0' : s else s) . BS.unpack . sha256

-- | The SHA-256 of the RFC 8785 form of a value.
canonicalSha :: Value -> Maybe Text
canonicalSha v = hexSha . BL.toStrict . B.toLazyByteString <$> canonicalJson v

-- | The ID of an event: the SHA-256 of its RFC 8785 form without @id@.
eventId :: KM.KeyMap Value -> Maybe Text
eventId o = canonicalSha (Object (KM.delete "id" o))

-- ------------------------------------------------------------------ tickets

data Event = Event
  { evId :: !Text,
    evType :: !Text,
    evActor :: !(KM.KeyMap Value),
    evParents :: ![Text],
    evChange :: !(KM.KeyMap Value)
  }

-- | The fields of a ticket that replaying its events decides.
stateKeys :: [Key.Key]
stateKeys = ["target_file", "anchor", "author", "created_at", "kind", "intent", "assignee", "status", "thread", "suggestion_text"]

eventTypes :: [Text]
eventTypes = ["create", "revise", "respond", "assign", "apply", "resolve", "reject", "reopen", "shift", "confirm", "merge"]

text :: Key.Key -> KM.KeyMap Value -> Maybe Text
text k o = case KM.lookup k o of
  Just (String t) -> Just t
  _ -> Nothing

object :: Key.Key -> KM.KeyMap Value -> Maybe (KM.KeyMap Value)
object k o = case KM.lookup k o of
  Just (Object x) -> Just x
  _ -> Nothing

-- | @rl-@ and a UUIDv7 in lower case.
validId :: Text -> Bool
validId t = case T.stripPrefix "rl-" t of
  Just u ->
    map T.length (T.splitOn "-" u) == [8, 4, 4, 4, 12]
      && T.all (\c -> c == '-' || isDigit c || c `elem` ['a' .. 'f']) u
      && T.index u 14 == '7'
      && T.index u 19 `elem` ['8', '9', 'a', 'b']
  Nothing -> False

-- | A relative path inside the project, with / between its parts.
relativePath :: Text -> Bool
relativePath t =
  not (T.null t)
    && not ("/" `T.isPrefixOf` t)
    && not (T.any (\c -> c == '\\' || c == '\0') t)
    && all (`notElem` ["", ".", ".."]) (T.splitOn "/" t)

hex64 :: Text -> Bool
hex64 t = T.length t == 64 && T.all (\c -> isHexDigit c && c `notElem` ['A' .. 'F']) t

-- | The ticket of a file: its ID, its fields and its events.
data Ticket = Ticket
  { tkId :: !Text,
    tkTop :: !(KM.KeyMap Value),
    tkEvents :: ![Event]
  }

-- | A ticket, or its ID when it is known and why it cannot be read.
parseTicket :: FilePath -> ByteString -> Either (Maybe Text, Text) Ticket
parseTicket path bytes = do
  top <- case Aeson.decodeStrict' bytes of
    Just (Object o) -> Right o
    _ -> Left (Nothing, "JSON のオブジェクトとして読めません")
  rid <- maybe (Left (Nothing, "redline_id がありません")) Right (text "redline_id" top)
  unless (validId rid) $ Left (Nothing, "redline_id が rl- と UUIDv7 の形ではありません")
  unless (path == redlinesDir <> "/" <> T.unpack rid <> ".json") $ Left (Nothing, "ファイル名と redline_id が一致しません")
  let bad why = Left (Just rid, why)
  unless (KM.lookup "version" top == Just (Number 1)) $ bad "未知の版です"
  raw <- case KM.lookup "events" top of
    Just (Array xs) -> Right (V.toList xs)
    _ -> bad "events がありません"
  events <- mapM (maybe (bad "イベントの形が正しくありません") Right . event rid) raw
  when (or [Just (evId e) /= eventId o | (Object o, e) <- zip raw events]) $ bad "イベントのハッシュが一致しません"
  pure (Ticket rid top events)
  where
    event rid = \case
      Object o -> do
        i <- text "id" o
        rid' <- text "redline_id" o
        ty <- text "type" o
        actor <- object "actor" o
        _ <- text "at" o
        change <- object "change" o
        parents <- case KM.lookup "parents" o of
          Just (Array ps) -> mapM (\case String p | hex64 p -> Just p; _ -> Nothing) (V.toList ps)
          _ -> Nothing
        if hex64 i && rid' == rid && ty `elem` eventTypes then Just (Event i ty actor parents change) else Nothing
      _ -> Nothing

{- | The events once each, parents first and, of the ones ready together,
the smaller ID first; or why the history cannot be replayed.
-}
ordered :: [Event] -> Either Text [Event]
ordered es0 = do
  let byId = Map.fromList [(evId e, e) | e <- es0]
      es = Map.elems byId
  unless (length [() | e <- es, evType e == "create"] == 1) $ Left "起票が一つではありません"
  unless (all shapeOk es) $ Left "イベントの親の数が種別に合いません"
  unless (all (all (`Map.member` byId) . evParents) es) $ Left "親のイベントがありません"
  go byId Set.empty []
  where
    shapeOk e = case evType e of
      "create" -> null (evParents e)
      "merge" -> length (evParents e) >= 2 && strictlyAscending (evParents e)
      _ -> length (evParents e) == 1
    strictlyAscending xs = and (zipWith (<) xs (drop 1 xs))
    go byId done acc
      | Map.size byId == Set.size done = Right (reverse acc)
      | otherwise = case [e | e <- Map.elems byId, not (evId e `Set.member` done), all (`Set.member` done) (evParents e)] of
          e : _ -> go byId (Set.insert (evId e) done) (e : acc)
          [] -> Left "履歴が循環しています"

-- | The state after an event, or why the event cannot be replayed.
step :: Maybe (KM.KeyMap Value) -> Event -> Either Text (KM.KeyMap Value)
step st e = case (evType e, st) of
  ("create", _) -> Right (evChange e)
  ("merge", _) -> need (object "state" c)
  (_, Nothing) -> Left "起票の前のイベントがあります"
  (ty, Just s) -> case ty of
    "revise" -> (\t -> KM.insert "suggestion_text" (String t) s) <$> need (text "suggestion_text" c)
    "respond" -> (\r -> KM.insert "thread" (Array (thread s <> V.singleton r)) s) <$> need (KM.lookup "reply" c)
    "assign" -> (\a -> KM.insert "assignee" a s) <$> need (KM.lookup "assignee" c)
    "apply" -> (\a -> KM.insert "status" "accepted" (KM.insert "anchor" (Object a) s)) <$> need (object "new" c)
    "resolve" -> Right (KM.insert "status" "accepted" s)
    "reject" -> Right (KM.insert "status" "rejected" s)
    "reopen" -> (\a -> KM.insert "status" "open" (KM.insert "anchor" (Object a) s)) <$> need (object "anchor" c)
    _ -> (\a -> KM.insert "anchor" (Object a) s) <$> need (object "anchor" c)
  where
    c = evChange e
    need = maybe (Left "イベントの変更の内容が足りません") Right
    thread s = case KM.lookup "thread" s of
      Just (Array xs) -> xs
      _ -> V.empty

replay :: [Event] -> Either Text (KM.KeyMap Value)
replay = \case
  [] -> Left "events が空です"
  e : es -> foldl (\acc x -> acc >>= \s -> step (Just s) x) (step Nothing e) es

-- | The events a head stands on: itself and its ancestors, in the order given.
ancestry :: [Event] -> Text -> [Event]
ancestry es h = filter ((`Set.member` closure) . evId) es
  where
    byId = Map.fromList [(evId e, e) | e <- es]
    closure = go Set.empty [h]
    go seen [] = seen
    go seen (i : is)
      | i `Set.member` seen = go seen is
      | otherwise = go (Set.insert i seen) (maybe [] evParents (Map.lookup i byId) <> is)

{- | The replayed state of a ticket. Heads that disagree on a field other
than the replies are a conflict to merge explicitly.
-}
replayed :: [Event] -> Either Text (KM.KeyMap Value)
replayed es = do
  let parents = Set.fromList (concatMap evParents es)
      heads = [evId e | e <- es, not (evId e `Set.member` parents)]
  states <- mapM (replay . ancestry es) heads
  case map (KM.delete "thread") states of
    s : rest | any (/= s) rest -> Left "並行する変更が統合されていません"
    _ -> replay es

-- ------------------------------------------------------------------ judging

-- | The range of an anchor in the manuscript, when the manuscript is the one it names and the quote is there.
rangeIn :: Maybe ByteString -> KM.KeyMap Value -> Either Text (Int, Int)
rangeIn manuscript a = do
  m <- maybe (Left "対象の原稿を読めません") Right manuscript
  unless (text "sha256" a == Just (hexSha m)) $ Left "原稿のハッシュが確定した位置と一致しません"
  (s, e) <- case KM.lookup "byte_range" a of
    Just (Array xs)
      | [Number x, Number y] <- V.toList xs,
        Just s <- integral x,
        Just e <- integral y,
        0 <= s && s <= e && e <= toInteger (BS.length m) ->
          Right (fromInteger s, fromInteger e)
    _ -> Left "原稿の範囲が原稿の外にあります"
  unless (Just (BS.take (e - s) (BS.drop s m)) == (TE.encodeUtf8 <$> text "exact" a)) $ Left "原稿の範囲が引用と一致しません"
  pure (s, e)

{- | An accepted proposal: applied, the quote right after equal to
suggestion_text, the latest anchor confirmed on the manuscript, a quote
changed after the application confirmed by a person with a reason, and a
deletion's fingerprint on the manuscript.
-}
applied :: Maybe ByteString -> [Event] -> KM.KeyMap Value -> Either Text (Int, Int)
applied manuscript es st = do
  (applyEvent, later) <- case break ((== "apply") . evType) (reverse es) of
    (afterLast, a : _) -> Right (a, reverse afterLast)
    (_, []) -> Left "採用した提案に反映のイベントがありません"
  newExact <- maybe (Left "反映のイベントに反映後の引用がありません") Right (object "new" (evChange applyEvent) >>= text "exact")
  unless (text "suggestion_text" st == Just newExact) $ Left "反映直後の引用が提案と一致しません"
  a <- maybe (Left "anchor がありません") Right (object "anchor" st)
  unless (text "state" a == Just "confirmed") $ Left "位置が確定していません"
  let exact = fromMaybe "" (text "exact" a)
      confirmed e =
        evType e == "confirm"
          && maybe False (not . T.null) (text "reason" (evChange e))
          && maybe False (not . T.null) (text "id" (evActor e))
          && (object "anchor" (evChange e) >>= text "exact") == Just exact
  when (exact /= newExact && not (any confirmed later)) $ Left "反映後の引用の変更が再確認されていません"
  range@(s, e) <- rangeIn manuscript a
  when (T.null newExact) $ do
    let m = fromMaybe BS.empty manuscript
        part k = text k a
        bytesOf k = TE.encodeUtf8 (fromMaybe "" (part k))
        fingerprint = canonicalSha (Array (V.fromList (map (maybe Null String . part) ["prefix", "exact", "suffix"])))
    unless (part "fingerprint" == fingerprint && bytesOf "prefix" `BS.isSuffixOf` BS.take s m && bytesOf "suffix" `BS.isPrefixOf` BS.drop e m) $
      Left "削除した位置の指紋が原稿と一致しません"
  pure range

-- | The check of a readable ticket and the range of the manuscript confirmed.
judge :: Map FilePath ByteString -> Ticket -> (Check, Maybe (Int, Int))
judge manuscripts tk = either (\why -> (Unverified why, Nothing)) id $ do
  es <- ordered (tkEvents tk)
  st <- replayed es
  unless (all (\k -> KM.lookup k top == KM.lookup k st) stateKeys) $ Left "status などの欄がイベントの再生結果と一致しません"
  unless (maybe False relativePath target) $ Left "target_file がプロジェクトの中の相対パスではありません"
  unless (kind `elem` map Just ["suggestion", "comment", "query"]) $ Left "未知の kind です"
  case text "status" top of
    Just "open" -> Right (Open, either (const Nothing) Just (maybe (Left "") (rangeIn manuscript) (object "anchor" st)))
    Just "rejected" -> Right (Resolved, Nothing)
    Just "accepted"
      | kind == Just "suggestion" -> (\r -> (Resolved, Just r)) <$> applied manuscript es st
      | otherwise -> Right (Resolved, Nothing)
    _ -> Left "未知の status です"
  where
    top = tkTop tk
    kind = text "kind" top
    target = text "target_file" top
    manuscript = target >>= \t -> Map.lookup (T.unpack t) manuscripts

-- | The manuscripts the readable tickets name, to read before 'findings'.
ticketTargets :: [(FilePath, Entry)] -> [FilePath]
ticketTargets es =
  Set.toAscList
    ( Set.fromList
        [ T.unpack t
        | (p, EntryBytes b) <- es,
          Right tk <- [parseTicket p b],
          Just t <- [text "target_file" (tkTop tk)],
          relativePath t
        ]
    )

{- | The tickets that stop a submission, in the UTF-8 order of their paths:
one per ID or unreadable path, G09116 over G09115.
-}
findings :: [(FilePath, Entry)] -> Map FilePath ByteString -> [Finding]
findings es manuscripts = mapMaybe one (sortOn fst es)
  where
    unverified p rid why = Finding "G09116" rid p (T.pack p) Nothing Nothing why Nothing
    one (p, EntryUnreadable why) = Just (unverified p Nothing why)
    one (p, EntryBytes b) = case parseTicket p b of
      Left (rid, why) -> Just (unverified p rid why)
      Right tk ->
        let top = tkTop tk
            target = text "target_file" top
            path = maybe (T.pack p) (\t -> if relativePath t then t else T.pack p) target
            finding code = Finding code (Just (tkId tk)) p path (text "kind" top) (text "status" top)
         in case judge manuscripts tk of
              (Resolved, _) -> Nothing
              (Open, sp) -> Just (finding "G09115" "未解決" sp)
              (Unverified why, _) -> Just (finding "G09116" why Nothing)

{- | An open ticket whose place on the manuscript is confirmed, as the
galley prints it (root ADR 0662): its ID, the manuscript, the UTF-8 byte
range, the name of its author, when it was raised, and its text: the kind
and the intent, and before and after for a proposal.
-}
data OpenTicket = OpenTicket
  { otId :: !Text,
    otFile :: !Text,
    otStart :: !Int,
    otEnd :: !Int,
    otAuthor :: !Text,
    otCreatedAt :: !Text,
    otText :: !Text
  }
  deriving stock (Eq, Show)

{- | The open tickets of the listing, in the UTF-8 order of their paths, or
each ticket that stops the galley with its ID (its path when it has none)
and why: one that preflight reports as G09116, or an open one whose place
is not confirmed on the manuscript.
-}
openTickets :: [(FilePath, Entry)] -> Map FilePath ByteString -> Either [(Text, Text)] [OpenTicket]
openTickets es manuscripts = case lefts results of
  [] -> Right [t | Right (Just t) <- results]
  stops -> Left stops
  where
    results = map one (sortOn fst es)
    one (p, EntryUnreadable why) = Left (T.pack p, why)
    one (p, EntryBytes b) = case parseTicket p b of
      Left (rid, why) -> Left (fromMaybe (T.pack p) rid, why)
      Right tk -> case judge manuscripts tk of
        (Resolved, _) -> Right Nothing
        (Unverified why, _) -> Left (tkId tk, why)
        (Open, Just (s, e))
          | (object "anchor" (tkTop tk) >>= text "state") == Just "confirmed" -> Right (Just (opened tk s e))
        (Open, _) -> Left (tkId tk, "位置が確定していません")
    opened tk s e =
      let top = tkTop tk
          field k = fromMaybe "" (text k top)
          label = case text "kind" top of
            Just "suggestion" -> "提案"
            Just "comment" -> "コメント"
            _ -> "疑問"
          exact = fromMaybe "" (object "anchor" top >>= text "exact")
          intent = if T.null (field "intent") then "" else "（" <> field "intent" <> "）"
          body
            | text "kind" top == Just "suggestion" = "「" <> exact <> "」→「" <> field "suggestion_text" <> "」"
            | T.null (field "suggestion_text") = ""
            | otherwise = "：" <> field "suggestion_text"
       in OpenTicket (tkId tk) (field "target_file") s e (fromMaybe "" (object "author" top >>= text "name")) (field "created_at") (label <> intent <> body)

-- | G09116 when the tickets listed after the check differ from the ones checked.
changedDuring :: [(FilePath, Entry)] -> [(FilePath, Entry)] -> [Finding]
changedDuring before after =
  [ Finding "G09116" Nothing redlinesDir (T.pack redlinesDir) Nothing Nothing "検査の間に赤字が変わりました" Nothing
  | sortOn fst before /= sortOn fst after
  ]

-- | G09115 and G09116 at the level of the rules, at the start of each ticket.
redlineDiagnostics :: Level -> (FilePath -> FileId) -> [Finding] -> [Diagnostic]
redlineDiagnostics level fileOf fs =
  [ (diagnostic (fiCode f) sev (mkSpan (fileOf (fiTicket f)) 0 0) (message f)) {diagFacts = facts f}
  | Just sev <- [severityOf level],
    f <- fs
  ]
  where
    severityOf = \case
      LevelError -> Just Error
      LevelWarning -> Just Warning
      LevelOff -> Nothing
    message f =
      (if fiCode f == "G09115" then "未解決の赤字があります: " else "反映を確認できない赤字があります: ")
        <> fromMaybe (fiPath f) (fiId f)
        <> "（"
        <> T.intercalate "、" (filter (not . T.null) [fromMaybe "" (fiKind f), fromMaybe "" (fiStatus f), if isJust (fiId f) then fiPath f else "", fiReason f])
        <> "）"
    facts f =
      [("redline-id", FactText i) | Just i <- [fiId f]]
        <> [("path", FactText (fiPath f))]
        <> [("kind", FactText k) | Just k <- [fiKind f]]
        <> [("status", FactText s) | Just s <- [fiStatus f]]
        <> [("reason", FactText (fiReason f))]
        <> [("span", FactInts [toInteger s, toInteger e]) | Just (s, e) <- [fiSpan f]]
