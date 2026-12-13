-- | BibTeX to CSL-JSON conversion for root ADR 0682.
module Golem.Cli.BibtexImport (run) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit, isSpace)
import Data.List (intersperse, mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Bibliography (CslEntry (ceId))
import Golem.Bibliography.Csl (CslJsonError (..), decodeCslRecords, recordEntry)
import Golem.Cli.Bibtex.Generated qualified as Bibtex
import Golem.Cli.Bibtex.Source (Field (..), Item (..))
import Golem.Cli.NewFile (writeNew)
import Golem.Syntax.Chars (codePointText, firstUnwritable)
import Golem.Syntax.Read (invalidOffset)
import Peg.Runtime (ParseError (parseErrorPos), Pos (..), Span (..))
import System.Exit (ExitCode (..))
import System.IO (hPrint, hPutStrLn, stderr)
import System.IO.Error (tryIOError)

data Issue = Issue !Pos !Bool !Text

err :: Span -> Text -> Issue
err = issue True

warn :: Span -> Text -> Issue
warn = issue False

issue :: Bool -> Span -> Text -> Issue
issue fatal range = Issue (spanStart range) fatal

isError :: Issue -> Bool
isError (Issue _ fatal _) = fatal

report :: FilePath -> Issue -> IO ()
report input (Issue pos fatal message) =
  hPutStrLn stderr $
    input
      <> ":"
      <> show (posLine pos)
      <> ":"
      <> show (posColumn pos)
      <> ": "
      <> (if fatal then "error: " else "warning: ")
      <> T.unpack message

run :: FilePath -> FilePath -> IO ExitCode
run input output = do
  result <- tryIOError $ do
    source <- BS.readFile input
    let (issues, converted) = convert source
    forM_ issues (report input)
    case converted of
      Nothing -> pure (ExitFailure 1)
      Just bytes -> writeNew output bytes >> pure ExitSuccess
  case result of
    Left problem -> hPrint stderr problem >> pure (ExitFailure 1)
    Right code -> pure code

convert :: ByteString -> ([Issue], Maybe ByteString)
convert bytes = case TE.decodeUtf8' bytes of
  Left _ ->
    let offset = invalidOffset bytes
        prefix = BS.take offset bytes
        line = BS.count 10 prefix + 1
        column = T.length (TE.decodeUtf8 (BS.takeWhileEnd (/= 10) prefix)) + 1
     in ([Issue (Pos offset line column) True "UTF-8 として不正なバイト列があります"], Nothing)
  Right text -> case Bibtex.parse text of
    Left parseError -> ([Issue (parseErrorPos parseError) True "BibTeX の構文が不正です"], Nothing)
    Right items -> convertItems items

convertItems :: [Item] -> ([Issue], Maybe ByteString)
convertItems items
  | any isError issues = (issues, Nothing)
  | otherwise = case decodeCslRecords encoded of
      Left (CslUnwritable c path _) -> failReadback ("出力に書けない文字 " <> codePointText c <> " があります: " <> path)
      Left _ -> failReadback "変換した CSL-JSON を読み戻せません"
      Right records
        | map (ceId . recordEntry) records == keys -> (issues, Just (BL.toStrict encoded))
        | otherwise -> failReadback "変換した CSL-JSON の引用キーが入力と一致しません"
  where
    (_, results) = mapAccumL convertItem Set.empty items
    issues = sortIssues (concatMap fst results)
    keys = [key | Entry _ _ key _ <- items]
    encoded = B.toLazyByteString (render (Array (mapMaybe snd results)) <> B.char8 '\n')
    failReadback message =
      let start = case items of
            Entry range _ _ _ : _ -> spanStart range
            _ -> Pos 0 1 1
       in (sortIssues (Issue start True message : issues), Nothing)
    sortIssues = sortOn (\(Issue pos _ _) -> posOffset pos)

convertItem :: Set.Set Text -> Item -> (Set.Set Text, ([Issue], Maybe Json))
convertItem seen (Unsupported range kind) =
  (seen, ([err range ("対応していない BibTeX の指示です: @" <> kind)], Nothing))
convertItem seen (Entry range kind key fields) =
  (Set.insert key seen, result)
  where
    keyIssues =
      [err range ("同じ引用キーが既にあります: " <> key) | Set.member key seen]
        <> unwritable range key
    result = case Map.lookup kind entryTypes of
      Nothing -> (keyIssues <> [err range ("対応していない BibTeX の項目です: @" <> kind)], Nothing)
      Just cslType ->
        let header = Map.fromList ([("id", String key), ("type", String cslType)] <> [("genre", String kind) | cslType == "thesis"])
            (_, attrs, reports) = foldl' convertField (Set.empty, header, []) fields
         in (keyIssues <> reverse reports, Just (Object attrs))

entryTypes :: Map Text Text
entryTypes =
  Map.fromList
    [ ("article", "article-journal"),
      ("book", "book"),
      ("incollection", "chapter"),
      ("inproceedings", "paper-conference"),
      ("phdthesis", "thesis"),
      ("mastersthesis", "thesis"),
      ("techreport", "report"),
      ("misc", "document")
    ]

convertField :: (Set.Set Text, Map Text Json, [Issue]) -> Field -> (Set.Set Text, Map Text Json, [Issue])
convertField (seen, attrs, issues) (Field range name raw) =
  (Set.insert name seen, attrs', reverse newIssues <> issues)
  where
    (attrs', newIssues)
      | Set.member name seen = invalid ("同じ BibTeX のフィールドが既にあります: " <> name)
      | T.null (T.strip raw) = invalid ("値のない BibTeX のフィールドです: " <> name)
      | name == "crossref" = invalid "crossref は使えません"
      | Just (dest, value) <- fieldValue name raw =
          if Map.member dest attrs
            then invalid ("同じ CSL-JSON フィールドに変換されます: " <> dest)
            else case value of
              Left problem -> invalid problem
              Right (json, warnings) ->
                ( Map.insert dest json attrs,
                  [warn range ("TeX の制御綴りをそのまま残します: " <> name) | T.any (== '\\') raw]
                    <> map (warn range) warnings
                    <> unwritable range raw
                )
      | otherwise = (attrs, [warn range ("対応していない BibTeX のフィールドを省きます: " <> name)])
    invalid reason = (attrs, [err range reason])

unwritable :: Span -> Text -> [Issue]
unwritable range raw =
  [err range ("出力に書けない文字があります: " <> codePointText c) | Just c <- [firstUnwritable raw]]

fieldValue :: Text -> Text -> Maybe (Text, Either Text (Json, [Text]))
fieldValue name raw = case name of
  "author" -> Just (name, namesValue raw)
  "editor" -> Just (name, namesValue raw)
  "year" -> Just ("issued", yearValue raw)
  _ -> (,Right (String raw, [])) <$> Map.lookup name fieldKeys

fieldKeys :: Map Text Text
fieldKeys =
  Map.fromList
    [ ("title", "title"),
      ("volume", "volume"),
      ("publisher", "publisher"),
      ("school", "publisher"),
      ("institution", "publisher"),
      ("journal", "container-title"),
      ("booktitle", "container-title"),
      ("number", "issue"),
      ("pages", "page"),
      ("address", "publisher-place"),
      ("doi", "DOI"),
      ("url", "URL"),
      ("isbn", "ISBN"),
      ("issn", "ISSN")
    ]

yearValue :: Text -> Either Text (Json, [Text])
yearValue raw
  | not (T.null digits),
    T.length digits <= 4,
    T.all isDigit raw =
      let year = T.foldl' (\n c -> n * 10 + fromEnum c - fromEnum '0') 0 digits
       in Right (Object (Map.singleton "date-parts" (Array [Array [Number year]])), [])
  | otherwise = Left "year は 1 から 9999 までの十進年に限ります"
  where
    digits = T.dropWhile (== '0') raw

namesValue :: Text -> Either Text (Json, [Text])
namesValue raw = do
  converted <- traverse nameValue (splitOutside andSeparator raw)
  pure (Array (map fst converted), concatMap snd converted)
  where
    andSeparator (Just previous) remaining
      | isSpace previous,
        Just after <- T.stripPrefix "and" remaining,
        Just (c, _) <- T.uncons after,
        isSpace c =
          Just after
    andSeparator _ _ = Nothing

nameValue :: Text -> Either Text (Json, [Text])
nameValue raw
  | T.null cleaned = Left "空の名前は使えません"
  | wrappedInBraces name =
      pure (literal, [])
  | [family, given] <- commaParts =
      person family given
  | [_] <- commaParts,
    [given, family] <- splitOutside spaceSeparator name =
      person family given
  | otherwise =
      pure (literal, ["名前の姓と名を特定できないため入力の並びを保ちます: " <> name])
  where
    name = T.strip raw
    cleaned = cleanName name
    commaParts = splitOutside (const (T.stripPrefix ",")) name
    literal = Object (Map.singleton "literal" (String cleaned))
    person family given
      | T.null lastName || T.null firstName = Left "空の名前は使えません"
      | otherwise = pure (Object (Map.fromList [("family", String lastName), ("given", String firstName)]), [])
      where
        lastName = cleanName family
        firstName = cleanName given
    spaceSeparator _ t
      | initialSpace t = Just (T.dropWhile isSpace t)
      | otherwise = Nothing
    initialSpace = maybe False (isSpace . fst) . T.uncons

-- | A single braced group enclosing the whole name denotes an organization.
wrappedInBraces :: Text -> Bool
wrappedInBraces raw = maybe False (scan (1 :: Int)) (T.stripPrefix "{" raw)
  where
    scan depth remaining = case T.uncons remaining of
      Nothing -> False
      Just ('{', rest) -> scan (depth + 1) rest
      Just ('}', rest) | depth == 1 -> T.null rest
      Just ('}', rest) -> scan (depth - 1) rest
      Just ('\\', rest) -> scan depth (T.drop 1 rest)
      Just (_, rest) -> scan depth rest

cleanName :: Text -> Text
cleanName = T.strip . T.pack . dropBraces . T.unpack
  where
    dropBraces ('\\' : c : cs) = '\\' : c : dropBraces cs
    dropBraces (c : cs) | c `elem` ['{', '}'] = dropBraces cs
    dropBraces (c : cs) = c : dropBraces cs
    dropBraces [] = []

{- | Split only outside balanced braces. The grammar has already checked
that the braces are balanced and that a backslash quotes the next character.
-}
splitOutside :: (Maybe Char -> Text -> Maybe Text) -> Text -> [Text]
splitOutside separator = scan (0 :: Int) Nothing []
  where
    scan depth previous rev remaining
      | depth == 0,
        Just rest <- separator previous remaining =
          chunk rev : scan depth (Just ' ') [] rest
      | otherwise = case T.uncons remaining of
          Nothing -> [chunk rev]
          Just ('\\', rest)
            | Just (c, after) <- T.uncons rest ->
                scan depth (Just c) (c : '\\' : rev) after
          Just (c, rest) ->
            scan (adjust depth c) (Just c) (c : rev) rest
    chunk = T.pack . reverse
    adjust depth '{' = depth + 1
    adjust depth '}' = depth - 1
    adjust depth _ = depth

-- | Only the JSON value types used by the BibTeX mapping.
data Json = Object !(Map Text Json) | Array ![Json] | String !Text | Number !Int

render :: Json -> B.Builder
render = \case
  Object fields ->
    enclosed '{' '}' [quoted key <> B.char8 ':' <> render value | (key, value) <- sortOn (TE.encodeUtf8 . fst) (Map.toList fields)]
  Array values -> enclosed '[' ']' (map render values)
  String value -> quoted value
  Number number -> B.intDec number
  where
    enclosed left right xs = B.char8 left <> mconcat (intersperse (B.char8 ',') xs) <> B.char8 right

quoted :: Text -> B.Builder
quoted value = B.char8 '"' <> T.foldr (\c rest -> escape c <> rest) mempty value <> B.char8 '"'
  where
    escape '"' = B.string8 "\\\""
    escape '\\' = B.string8 "\\\\"
    escape c
      | c < ' ' = B.string8 "\\u00" <> B.word8HexFixed (fromIntegral (fromEnum c))
      | otherwise = B.charUtf8 c
