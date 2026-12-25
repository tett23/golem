{- | The XML subset used by XMP packets, including namespaces, character
references and processing instructions. The parser never resolves entities
from a DTD or an external source. The tree reader is based on the SVG parser.
-}
module Golem.Pdf.X4.Xml
  ( Element (..),
    Attr (..),
    Node (..),
    Document (..),
    Instruction (..),
    parseXmlPacket,
    mapXmlPacket,
    xmlNs,
  )
where

import Control.Monad (unless, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (chr, isDigit, isHexDigit)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Numeric (readHex)

data Element = Element
  { -- | the namespace (empty for none)
    elNs :: !Text,
    -- | the local name
    elName :: !Text,
    elPrefix :: !Text,
    elAttrs :: ![Attr],
    elChildren :: ![Node]
  }
  deriving stock (Eq, Show)

data Attr = Attr
  { atNs :: !Text,
    atName :: !Text,
    atPrefix :: !Text,
    atValue :: !Text
  }
  deriving stock (Eq, Show)

data Node
  = NElement !Element
  | -- | text and CDATA, with references resolved
    NText !Text
  deriving stock (Eq, Show)

data Document = Document
  { docRoot :: !Element,
    docProlog :: ![Instruction],
    docHasDoctype :: !Bool
  }
  deriving stock (Eq, Show)

data Instruction = Instruction !Text !Text
  deriving stock (Eq, Show)

-- | The namespace of the @xml:@ prefix.
xmlNs :: Text
xmlNs = "http://www.w3.org/XML/1998/namespace"

type P a = Text -> Either Text (a, Text)

{- | Read a Unicode XML packet with its original namespace prefixes and
prolog instructions. XMP packets may use UTF-8, UTF-16 or UTF-32.
-}
parseXmlPacket :: ByteString -> Either Text (Maybe Document)
parseXmlPacket bytes = do
  (encoding, decoded) <- decodePacket bytes
  unless (T.all xmlChar decoded) (Left "XML に使えない文字があります")
  parseDocument encoding (T.replace "\r" "\n" (T.replace "\r\n" "\n" decoded))

{- | A packet changed as UTF-8 and written in the encoding it has, with its
byte order mark (root ADR 0799). One that cannot be decoded is changed as it is.
-}
mapXmlPacket :: (ByteString -> ByteString) -> ByteString -> ByteString
mapXmlPacket change bytes = case decodePacket bytes of
  Right (names, decoded)
    | Just encode <- listToMaybe (mapMaybe (`lookup` encoders) names) ->
        let mark = BS.take (BS.length bytes - BS.length (encode decoded)) bytes
         in mark <> encode (TE.decodeUtf8Lenient (change (TE.encodeUtf8 decoded)))
  _ -> change bytes
  where
    encoders = [("utf-16le", TE.encodeUtf16LE), ("utf-16be", TE.encodeUtf16BE), ("utf-32le", TE.encodeUtf32LE), ("utf-32be", TE.encodeUtf32BE)]

utf8 :: ByteString -> Either Text Text
utf8 bytes = either (const (Left "UTF-8 として読めません")) Right (TE.decodeUtf8' (fromMaybe bytes (BS.stripPrefix "\xef\xbb\xbf" bytes)))

decodePacket :: ByteString -> Either Text ([Text], Text)
decodePacket bytes
  | Just body <- BS.stripPrefix "\x00\x00\xfe\xff" bytes = utf32 False body
  | Just body <- BS.stripPrefix "\xff\xfe\x00\x00" bytes = utf32 True body
  | Just body <- BS.stripPrefix "\xfe\xff" bytes = utf16 False body
  | Just body <- BS.stripPrefix "\xff\xfe" bytes = utf16 True body
  | "\x00\x00\x00<" `BS.isPrefixOf` bytes = utf32 False bytes
  | "<\x00\x00\x00" `BS.isPrefixOf` bytes = utf32 True bytes
  | "\x00<\x00" `BS.isPrefixOf` bytes = utf16 False bytes
  | "<\x00" `BS.isPrefixOf` bytes = utf16 True bytes
  | otherwise = (["utf-8", "utf8"],) <$> utf8 bytes
  where
    utf16 little body =
      let len = BS.length body
          high i = BS.index body (i + if little then 1 else 0)
          valid i
            | i == len = True
            | w >= 0xd8 && w <= 0xdb =
                i + 2 < len && high (i + 2) >= 0xdc && high (i + 2) <= 0xdf && valid (i + 4)
            | w >= 0xdc && w <= 0xdf = False
            | otherwise = valid (i + 2)
            where
              w = high i
          endian = if little then "utf-16le" else "utf-16be"
       in if even len && valid 0
            then Right (["utf-16", endian], (if little then TE.decodeUtf16LE else TE.decodeUtf16BE) body)
            else Left "UTF-16 として読めません"
    utf32 little body =
      let len = BS.length body
          endian = if little then "utf-32le" else "utf-32be"
          valid i
            | i == len = True
            | otherwise = n <= 0x10ffff && (n < 0xd800 || n > 0xdfff) && valid (i + 4)
            where
              indices = if little then [i + 3, i + 2, i + 1, i] else [i, i + 1, i + 2, i + 3]
              n = foldl' (\acc p -> acc * 256 + fromIntegral (BS.index body p)) (0 :: Integer) indices
       in if len `mod` 4 == 0 && valid 0
            then Right (["utf-32", endian], (if little then TE.decodeUtf32LE else TE.decodeUtf32BE) body)
            else Left "UTF-32 として読めません"

xmlChar :: Char -> Bool
xmlChar c =
  c `elem` ['\t', '\n', '\r'] || c >= '\x20' && c <= '\xd7ff' || c >= '\xe000' && c <= '\xfffd' || c >= '\x10000'

parseDocument :: [Text] -> Text -> Either Text (Maybe Document)
parseDocument encodings decoded = do
  start <- declaration encodings decoded
  (prolog, next) <- misc [] start
  (hasDoctype, before, root) <- case T.stripPrefix "<!DOCTYPE" next of
    Nothing -> pure (False, prolog, next)
    Just body -> do
      rest <- doctype body
      (instructions, after) <- misc prolog rest
      pure (True, instructions, after)
  case element Map.empty root of
    Left err | hasDoctype && "知らない実体参照です:" `T.isPrefixOf` err -> Right Nothing
    Left err -> Left err
    Right (el, rest) -> do
      (_, end) <- misc [] rest
      unless (T.null end) (Left "ルートの要素の後に余分なものがあります")
      pure (Just (Document el (reverse before) hasDoctype))

{- | Recognise a document type declaration in the prolog only. Read just
the name and optional external identifier, never the referenced resource.
-}
doctype :: Text -> Either Text Text
doctype input = do
  start <- spaced input
  let (n, rest) = T.span isNameChar start
  unless (validQName n) invalid
  after <- case skipSpace rest of
    t | Just suffix <- T.stripPrefix "SYSTEM" t -> spaced suffix >>= literal
    t | Just suffix <- T.stripPrefix "PUBLIC" t -> spaced suffix >>= literal >>= spaced >>= literal
    t -> pure t
  end <- case T.stripPrefix "[" (skipSpace after) of
    Nothing -> pure after
    Just body -> skipSubset body
  maybe invalid Right (T.stripPrefix ">" (skipSpace end))
  where
    -- Skip opaque declarations. A ']' in a quote, comment or processing
    -- instruction does not terminate the internal subset.
    skipSubset t = case T.dropWhile (\c -> c `notElem` ("<]\"'" :: String)) t of
      s | Just body <- T.stripPrefix "]" s -> pure body
      s | Just body <- T.stripPrefix "<!--" s -> comment body >>= skipSubset . snd
      s | Just body <- T.stripPrefix "<?" s -> instruction body >>= skipSubset . snd
      s | Just body <- T.stripPrefix "<" s -> skipSubset body
      s -> literal s >>= skipSubset
    invalid = Left "文書型宣言が不正です"
    spaced t = case T.uncons t of
      Just (c, body) | isSpace c -> Right (skipSpace body)
      _ -> invalid
    literal t = case T.uncons t of
      Just (q, body) | q == '\'' || q == '"' -> snd <$> upTo "文書型宣言の引用符" (T.singleton q) body
      _ -> invalid

isSpace :: Char -> Bool
isSpace c = c `elem` [' ', '\t', '\n', '\r']

skipSpace :: Text -> Text
skipSpace = T.dropWhile isSpace

-- | Up to and past a delimiter.
upTo :: Text -> Text -> P Text
upTo what delimiter input =
  let (before, after) = T.breakOn delimiter input
   in if T.null after
        then Left (what <> "が閉じていません")
        else Right (before, T.drop (T.length delimiter) after)

declaration :: [Text] -> Text -> Either Text Text
declaration encodings input
  | "<?xml" `T.isPrefixOf` input,
    Just (first, _) <- T.uncons (T.drop 5 input),
    isSpace first = do
      (decl, rest) <- upTo "XML の宣言" "?>" (T.drop 5 input)
      (attrs, end) <- attributes decl
      unless (T.null end && valid attrs) (Left "XML の宣言が不正か、文字コードが一致しません")
      pure rest
  | otherwise = Right input
  where
    valid (("version", "1.0") : attrs) =
      let (encoding, standalone) = case attrs of
            ("encoding", value) : other -> (T.toLower value `elem` encodings, other)
            _ -> (True, attrs)
       in encoding && standalone `elem` [[], [("standalone", "yes")], [("standalone", "no")]]
    valid _ = False

comment :: P Text
comment input = do
  (body, rest) <- upTo "コメント" "-->" input
  when ("--" `T.isInfixOf` body || "-" `T.isSuffixOf` body) (Left "コメントに -- は使えません")
  pure (body, rest)

misc :: [Instruction] -> P [Instruction]
misc acc input
  | Just start <- T.stripPrefix "<!--" t = comment start >>= misc acc . snd
  | Just start <- T.stripPrefix "<?" t = do
      (pi', rest) <- instruction start
      misc (pi' : acc) rest
  | otherwise = Right (acc, t)
  where
    t = skipSpace input

instruction :: P Instruction
instruction input = do
  (body, rest) <- upTo "処理命令" "?>" input
  let (target, contents) = T.span isNameChar body
  unless
    (T.toLower target /= "xml" && validNameWith (\c -> c == ':' || xmlNameStart c) target && maybe True (isSpace . fst) (T.uncons contents))
    (Left "処理命令の名前が不正です")
  pure (Instruction target (skipSpace contents), rest)

validQName :: Text -> Bool
validQName value = case T.splitOn ":" value of
  [name] -> ncName name
  [prefix, name] -> ncName prefix && ncName name
  _ -> False
  where
    ncName = validNameWith xmlNameStart

validNameWith :: (Char -> Bool) -> Text -> Bool
validNameWith start value =
  case T.uncons value of
    Just (c, rest) -> start c && T.all (\x -> start x || xmlNameContinuation x) rest
    Nothing -> False

xmlNameStart :: Char -> Bool
xmlNameStart c =
  c == '_' || any (\(lo, hi) -> c >= lo && c <= hi) ranges
  where
    ranges =
      [ ('A', 'Z'),
        ('a', 'z'),
        ('\xc0', '\xd6'),
        ('\xd8', '\xf6'),
        ('\xf8', '\x2ff'),
        ('\x370', '\x37d'),
        ('\x37f', '\x1fff'),
        ('\x200c', '\x200d'),
        ('\x2070', '\x218f'),
        ('\x2c00', '\x2fef'),
        ('\x3001', '\xd7ff'),
        ('\xf900', '\xfdcf'),
        ('\xfdf0', '\xfffd'),
        ('\x10000', '\xeffff')
      ]

xmlNameContinuation :: Char -> Bool
xmlNameContinuation c =
  c `elem` ['-', '.', '\xb7'] || isDigit c || c >= '\x300' && c <= '\x36f' || c >= '\x203f' && c <= '\x2040'

isNameChar :: Char -> Bool
isNameChar c = c == ':' || xmlNameStart c || xmlNameContinuation c

attributes :: P [(Text, Text)]
attributes = go [] Set.empty
  where
    go acc seen input = do
      let t = skipSpace input
          (name, start) = T.span isNameChar t
      if T.null name
        then pure (reverse acc, t)
        else do
          unless (maybe False (isSpace . fst) (T.uncons input) && validQName name) (Left "属性の名前や区切りが不正です")
          equals <- maybe (Left ("属性の値がありません: " <> name)) Right (T.stripPrefix "=" (skipSpace start))
          case T.uncons (skipSpace equals) of
            Just (q, value) | q == '"' || q == '\'' -> do
              (raw, rest) <- upTo "属性の値" (T.singleton q) value
              when ("<" `T.isInfixOf` raw) (Left "属性値に < は使えません")
              unless (Set.notMember name seen) (Left ("属性が重なっています: " <> name))
              normalized <- references (T.map (\c -> if isSpace c then ' ' else c) raw)
              go ((name, normalized) : acc) (Set.insert name seen) rest
            _ -> Left ("属性の値が引用符で囲まれていません: " <> name)

-- | An element with the namespace declarations in scope.
element :: Map Text Text -> P Element
element scope input = do
  start <- maybe (Left "要素がありません") Right (T.stripPrefix "<" input)
  let (qname, suffix) = T.span isNameChar start
  unless (validQName qname) (Left "要素の名前が不正です")
  (attrs, rest) <- attributes suffix
  let declarations = [(nsPrefix n, v) | (n, v) <- attrs, isNsDecl n]
      scope' = Map.union (Map.fromList declarations) scope
      resolve defaultNs name = case T.breakOn ":" name of
        (_, "") -> Right (defaultNs, name, "")
        ("xml", local) -> Right (xmlNs, T.drop 1 local, "xml")
        (prefix, local) -> case Map.lookup prefix scope' of
          Just ns -> Right (ns, T.drop 1 local, prefix)
          Nothing -> Left ("名前空間が宣言されていません: " <> prefix)
      attr (n, value) = do
        (ns, local, prefix) <- resolve "" n
        pure (Attr ns local prefix value)
  when (any badDeclaration declarations) (Left "名前空間の宣言が不正です")
  (ns, local, prefix) <- resolve (Map.findWithDefault "" "" scope') qname
  resolved <- traverse attr [(n, v) | (n, v) <- attrs, not (isNsDecl n)]
  unless (Set.size (Set.fromList (map (\a -> (atNs a, atName a)) resolved)) == length resolved) (Left "属性の展開名が重なっています")
  let mk = Element ns local prefix resolved
  case (T.stripPrefix "/>" rest, T.stripPrefix ">" rest) of
    (Just end, _) -> Right (mk [], end)
    (_, Just body) -> do
      (nodes, closing) <- content scope' [] body
      close <- maybe (Left ("終わりのタグがありません: " <> qname)) Right (T.stripPrefix ("</" <> qname) closing)
      end <- maybe (Left ("終わりのタグが壊れています: " <> qname)) Right (T.stripPrefix ">" (skipSpace close))
      Right (mk nodes, end)
    _ -> Left ("開始のタグが壊れています: " <> qname)
  where
    isNsDecl n = n == "xmlns" || "xmlns:" `T.isPrefixOf` n
    nsPrefix n = if n == "xmlns" then "" else T.drop 6 n
    badDeclaration (p, uri) =
      p == "xmlns"
        || uri == "http://www.w3.org/2000/xmlns/"
        || (p == "xml") /= (uri == xmlNs)
        || not (T.null p) && T.null uri

content :: Map Text Text -> [Node] -> P [Node]
content scope acc t
  | T.null t = Left "要素が閉じていません"
  | "</" `T.isPrefixOf` t = Right (reverse acc, t)
  | Just start <- T.stripPrefix "<!--" t = comment start >>= content scope acc . snd
  | Just start <- T.stripPrefix "<![CDATA[" t = do
      (body, rest) <- upTo "CDATA" "]]>" start
      content scope (NText body : acc) rest
  | Just start <- T.stripPrefix "<?" t = instruction start >>= content scope acc . snd
  | "<!" `T.isPrefixOf` t = Left "要素の中に置けない宣言があります"
  | "<" `T.isPrefixOf` t = do
      (el, rest) <- element scope t
      content scope (NElement el : acc) rest
  | otherwise = do
      let (raw, rest) = T.breakOn "<" t
      when ("]]>" `T.isInfixOf` raw) (Left "テキストに ]]> は使えません")
      decoded <- references raw
      content scope (NText decoded : acc) rest

-- | Character references and the five predefined entities.
references :: Text -> Either Text Text
references t
  | not ("&" `T.isInfixOf` t) = Right t
  | otherwise = T.concat <$> pieces t
  where
    -- the pieces, joined once: joining at each reference is quadratic (security audit 2026-10-18, C9)
    pieces s
      | not ("&" `T.isInfixOf` s) = Right [s]
      | otherwise =
          let (before, after) = T.breakOn "&" s
              (ref, rest) = T.breakOn ";" (T.drop 1 after)
           in if T.null rest
                then Left "参照が閉じていません"
                else do
                  c <- resolve ref
                  (\r -> before : c : r) <$> pieces (T.drop 1 rest)
    resolve ref = case ref of
      "lt" -> Right "<"
      "gt" -> Right ">"
      "amp" -> Right "&"
      "quot" -> Right "\""
      "apos" -> Right "'"
      _
        | Just h <- T.stripPrefix "#x" ref, not (T.null h), T.all isHexDigit h -> hexCode (T.dropWhile (== '0') h)
        | Just d <- T.stripPrefix "#" ref, not (T.null d), T.all isDigit d -> decimalCode (T.dropWhile (== '0') d)
        | otherwise -> Left ("知らない実体参照です: &" <> ref <> ";")
    hexCode h
      | T.length h <= 6, [(n, "")] <- readHex (T.unpack h) = codePoint n
      | otherwise = Left "文字参照が不正です"
    decimalCode d
      | not (T.null d) && T.length d <= 7 = codePoint (read (T.unpack d))
      | otherwise = Left "文字参照が不正です"
    codePoint :: Int -> Either Text Text
    codePoint n
      | n == 0 || n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF) = Left "文字参照が不正です"
      | not (xmlChar (chr n)) = Left "XML に使えない文字参照です"
      | otherwise = Right (T.singleton (chr n))
