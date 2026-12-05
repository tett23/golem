-- | PDF/X-4 document metadata and the document information crosswalk.
module Golem.Pdf.X4.Metadata (metadata) where

import Control.Monad (guard)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isAscii, isDigit, isSpace)
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, defaultTimeLocale, parseTimeM)
import Golem.Pdf.Object
import Golem.Pdf.X4.Check
import Golem.Pdf.X4.Color (decodeObjectStream)
import Text.XML qualified as XML

metadata :: Resolver -> Location -> Obj -> Obj -> [X4Problem]
metadata get catalogLoc catalog trailer =
  ids <> infoUnreadable <> infoConformance <> case field "Metadata" catalog of
    Nothing -> [issue "6.10.1" "xmp-metadata" "Metadata" catalogLoc "文書カタログに XMP ストリームがありません"]
    Just raw ->
      let object = get raw
          l = catalogLoc {locationObject = objectNumber raw <|> locationObject catalogLoc}
          invalid rule reason = issue "6.10.6" rule "XMP" l reason
          skipped = unchecked "6.10.6" "xmp-xml" "XMP" l
       in [issue "6.10.1" "xmp-filter" "XMP" l "XMP のストリーム辞書に Filter を指定できません" | Right x <- [object], containsKey "Filter" x]
            <> case (object, decodeObjectStream get raw) of
              (Right OStream {}, Right bytes) -> case XML.parseLBS XML.def (BL.fromStrict bytes) of
                Left _ -> [invalid "xmp-xml" "XMP を XML として読めません"]
                Right doc -> checkPacket get l info doc
              (Right OStream {}, Left reason) -> [skipped reason]
              (Left reason, _) -> [skipped reason]
              _ -> [invalid "xmp-xml" "Metadata がストリームではありません"]
  where
    infoRef = field "Info" trailer
    loc = Location (infoRef >>= objectNumber) Nothing
    infoResult = traverse get infoRef >>= traverse infoDictionary
    infoDictionary obj@ODict {} = Right obj
    infoDictionary ONull = Right ONull
    infoDictionary _ = Left "文書情報辞書を読み取れません"
    info = either (const Nothing) id infoResult
    infoUnreadable =
      concat
        [ [ unchecked "6.10.2" "info-xmp-match" "文書情報辞書" loc reason,
            unchecked "6.11" "info-conformance" "文書情報辞書" loc reason
          ]
        | Left reason <- [infoResult]
        ]
    ids = case field "ID" trailer of
      Nothing -> badId Nothing
      Just raw -> case get raw of
        Left reason -> skipId raw reason
        Right (OArr [a, b]) -> concatMap checkId [a, b]
        _ -> badId (objectNumber raw)
    badId obj = [issue "6.10.4" "trailer-id" "トレーラーの ID" (Location obj Nothing) "有効なファイル識別子が二つ必要です"]
    skipId raw reason = [unchecked "6.10.4" "trailer-id" "トレーラーの ID" (Location (objectNumber raw) Nothing) reason]
    checkId raw = case get raw of
      Left reason -> skipId raw reason
      Right obj | maybe False (not . BS.null) (string obj) -> []
      _ -> badId (objectNumber raw)
    infoConformance =
      [issue "6.11" "info-conformance" "GTS_PDFXConformance" loc "文書情報辞書に GTS_PDFXConformance を含めることはできません" | Just x <- [info], containsKey "GTS_PDFXConformance" x]
    (<|>) (Just x) _ = Just x
    (<|>) Nothing y = y

checkPacket :: Resolver -> Location -> Maybe Obj -> XML.Document -> [X4Problem]
checkPacket get loc info doc
  | null descriptions = [failWith "6.10.6" "xmp-rdf" "XMP" "文書を表す rdf:Description がありません"]
  | otherwise =
      [failWith "6.10.1" "xmp-prefix" "XMP の名前空間" ("規格が指定する接頭辞は " <> prefix <> " です") | n <- propertyNames, Just (prefix, _) <- [find ((== XML.nameNamespace n) . Just . snd) schemas], XML.namePrefix n /= Just prefix]
        <> [failWith "6.10.3" "xmp-packet-header" "XMP パケットヘッダー" "bytes または encoding 属性が使われています" | any forbiddenHeader (XML.prologueBefore (XML.documentPrologue doc))]
        <> [failWith "6.9" "xmp-trapped" "Trapped" "XMP の Trapped は True または False です" | property "pdf" "Trapped" Scalar `notElem` [Just "True", Just "False"]]
        <> [failWith "6.11" "xmp-version" "GTS_PDFXVersion" "XMP に PDF/X-4 のバージョンがありません" | property "pdfxid" "GTS_PDFXVersion" Scalar /= Just "PDF/X-4"]
        <> [failWith "6.11" "xmp-pdfxid-property" "pdfxid" "GTS_PDFXVersion 以外の PDF/X 識別プロパティがあります" | n <- propertyNames, inNamespace "pdfxid" n, XML.nameLocalName n /= "GTS_PDFXVersion"]
        <> [failWith "6.10.4" "xmp-required" label "ファイルの識別に必要な値がありません" | (schema, label, shape) <- required, maybe True T.null (property schema label shape)]
        <> [failWith "6.10.4" "xmp-date" label "XMP の日付の書式が不正です" | label <- ["CreateDate", "ModifyDate", "MetadataDate"], Just d <- [property "xmp" label Scalar], not (T.null d), isNothing (xmpDate d)]
        <> concatMap checkInfo crosswalk
  where
    failWith clause rule label = issue clause rule label loc
    descriptions =
      [desc | rdf <- descendants (XML.documentRoot doc), isRdf "RDF" (XML.elementName rdf), desc <- children rdf, isRdf "Description" (XML.elementName desc), not (any nonDocument (Map.toList (XML.elementAttributes desc)))]
    nonDocument (n, value) = isRdf "about" n && not (T.null value)
    attributes = concatMap (Map.toList . XML.elementAttributes) descriptions
    elements = concatMap children descriptions
    propertyNames = map fst attributes <> map XML.elementName elements
    property ns key shape = case shape of
      Scalar -> unique ([value | (n, value) <- attributes, matches n] <> [value | el <- elements, matches (XML.elementName el), Just value <- [scalar el]])
      Localized -> unique (mapMaybe localized [el | el <- elements, matches (XML.elementName el)])
      OrderedFirst -> unique (mapMaybe orderedFirst [el | el <- elements, matches (XML.elementName el)])
      where
        matches n = inNamespace ns n && XML.nameLocalName n == key
    required = [("xmpMM", k, Scalar) | k <- ["DocumentID", "VersionID", "RenditionClass"]] <> [("xmp", k, Scalar) | k <- ["CreateDate", "ModifyDate", "MetadataDate"]] <> [("dc", "title", Localized)]
    checkInfo (infoKey, prefix, xmpKey, shape, equivalent) =
      case info >>= field infoKey of
        Nothing -> []
        Just raw ->
          let p = property prefix xmpKey shape
           in case (get raw, p) of
                (Left reason, _) -> [unchecked "6.10.2" "info-xmp-match" infoKey loc reason]
                (Right o, Just value) | equivalent o value -> []
                _ -> [failWith "6.10.2" "info-xmp-match" infoKey "文書情報辞書と XMP の値が一致しません"]

data Shape = Scalar | Localized | OrderedFirst

crosswalk :: [(Text, Text, Text, Shape, Obj -> Text -> Bool)]
crosswalk =
  [ ("Title", "dc", "title", Localized, textEquals),
    ("Author", "dc", "creator", OrderedFirst, textEquals),
    ("Subject", "dc", "description", Localized, textEquals),
    ("Keywords", "pdf", "Keywords", Scalar, textEquals),
    ("Creator", "xmp", "CreatorTool", Scalar, textEquals),
    ("Producer", "pdf", "Producer", Scalar, textEquals),
    ("CreationDate", "xmp", "CreateDate", Scalar, dateEquals),
    ("ModDate", "xmp", "ModifyDate", Scalar, dateEquals),
    ("Trapped", "pdf", "Trapped", Scalar, \o t -> name o == Just t),
    ("GTS_PDFXVersion", "pdfxid", "GTS_PDFXVersion", Scalar, \o t -> t == "PDF/X-4" && string o == Just "PDF/X-4")
  ]
  where
    textEquals o t = (string o >>= pdfText) == Just t
    dateEquals o t = case (string o >>= pdfText >>= pdfDate, xmpDate t) of
      (Just actual, Just expected) -> actual == expected
      _ -> False

schemas :: [(Text, Text)]
schemas =
  [ ("dc", "http://purl.org/dc/elements/1.1/"),
    ("pdf", "http://ns.adobe.com/pdf/1.3/"),
    ("xmp", "http://ns.adobe.com/xap/1.0/"),
    ("xmpMM", "http://ns.adobe.com/xap/1.0/mm/"),
    ("pdfxid", "http://www.npes.org/pdfx/ns/id/")
  ]

inNamespace :: Text -> XML.Name -> Bool
inNamespace prefix n = lookup prefix schemas == XML.nameNamespace n

isRdf :: Text -> XML.Name -> Bool
isRdf key n = XML.nameLocalName n == key && XML.nameNamespace n == Just "http://www.w3.org/1999/02/22-rdf-syntax-ns#"

children :: XML.Element -> [XML.Element]
children el = [child | XML.NodeElement child <- XML.elementNodes el]

descendants :: XML.Element -> [XML.Element]
descendants el = el : concatMap descendants (children el)

unique :: [a] -> Maybe a
unique [x] = Just x
unique _ = Nothing

scalar :: XML.Element -> Maybe Text
scalar el = do
  guard (null (children el))
  pure (T.concat [v | XML.NodeContent v <- XML.elementNodes el])

localized :: XML.Element -> Maybe Text
localized el = do
  container <- unique (filter (isRdf "Alt" . XML.elementName) (children el))
  child <- unique [c | c <- children container, isRdf "li" (XML.elementName c), Map.lookup lang (XML.elementAttributes c) == Just "x-default"]
  scalar child
  where
    lang = XML.Name "lang" (Just "http://www.w3.org/XML/1998/namespace") (Just "xml")

orderedFirst :: XML.Element -> Maybe Text
orderedFirst el = do
  container <- unique (filter (isRdf "Seq" . XML.elementName) (children el))
  child <- unique (children container)
  guard (isRdf "li" (XML.elementName child))
  scalar child

forbiddenHeader :: XML.Miscellaneous -> Bool
forbiddenHeader (XML.MiscInstruction (XML.Instruction "xpacket" body)) = any (`elem` ["bytes", "encoding"]) (attributes body)
  where
    attributes t =
      case T.break (== '=') (T.dropWhile isSpace t) of
        (_, "") -> []
        (key, afterEq) ->
          T.strip key : case T.uncons (T.dropWhile isSpace (T.drop 1 afterEq)) of
            Just (q, rest) | q == '\'' || q == '"' -> attributes (T.drop 1 (T.dropWhile (/= q) rest))
            _ -> []
forbiddenHeader _ = False

-- The component count is part of equivalence (6.10.2).
type Date = (Int, UTCTime)

pdfDate :: Text -> Maybe Date
pdfDate text = do
  let (digits, zone) = T.span asciiDigit (maybe text id (T.stripPrefix "D:" text))
      count = T.length digits
  format <- lookup count [(4, "%Y"), (6, "%Y%m"), (8, "%Y%m%d"), (10, "%Y%m%d%H"), (12, "%Y%m%d%H%M"), (14, "%Y%m%d%H%M%S")]
  timezone <- case zone of
    "" -> pure "+0000"
    "Z" -> pure "+0000"
    _ -> case T.unpack zone of
      [sign, a, b, '\'', c, d, '\''] | sign `elem` ['+', '-'] -> Just (T.pack [sign, a, b, c, d])
      [sign, a, b] | sign `elem` ['+', '-'] -> Just (T.pack [sign, a, b, '0', '0'])
      _ -> Nothing
  dt <- parseTimeM False defaultTimeLocale (format <> "%z") (T.unpack (digits <> timezone))
  pure (count, dt)

xmpDate :: Text -> Maybe Date
xmpDate text
  | T.any (== 'T') text = listToMaybe (mapMaybe parseCandidate formats)
  | otherwise = listToMaybe (mapMaybe parseCandidate [(8, "%Y-%m-%d"), (6, "%Y-%m"), (4, "%Y")])
  where
    formats = [(14, "%Y-%m-%dT%H:%M:%S%Q%Ez"), (12, "%Y-%m-%dT%H:%M%Ez"), (14, "%Y-%m-%dT%H:%M:%S%Q"), (12, "%Y-%m-%dT%H:%M")]
    input = maybe text (<> "+00:00") (T.stripSuffix "Z" text)
    parseCandidate (count, format) = (count,) <$> parseTimeM False defaultTimeLocale format (T.unpack input)

asciiDigit :: Char -> Bool
asciiDigit c = isAscii c && isDigit c
