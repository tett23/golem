-- | PDF/X-4 document metadata and the document information crosswalk.
module Golem.Pdf.X4.Metadata (metadata) where

import Control.Monad (guard)
import Data.ByteString qualified as BS
import Data.Char (isAscii, isDigit, isSpace)
import Data.Either (fromRight)
import Data.List (find)
import Data.Maybe (fromMaybe, isNothing, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, defaultTimeLocale, parseTimeM)
import Golem.Pdf.Object
import Golem.Pdf.X4.Check
import Golem.Pdf.X4.Color (decodeObjectStream)
import Golem.Pdf.X4.Xml qualified as XML

metadata :: Resolver -> Location -> Obj -> Obj -> [X4Problem]
metadata get catalogLoc catalog trailer =
  ids <> infoUnreadable <> infoConformance <> case field "Metadata" catalog of
    Nothing -> [issue "6.10.1" "xmp-metadata" "Metadata" catalogLoc "文書カタログに XMP ストリームがありません"]
    Just raw ->
      let object = get raw
          l = catalogLoc {locationObject = objectNumber raw <|> locationObject catalogLoc}
          invalid rule = issue "6.10.6" rule "XMP" l
          pending = unchecked "6.10.6" "xmp-doctype" "XMP" l (reasonText PendingEvidence)
          skipped = unchecked "6.10.6" "xmp-xml" "XMP" l
       in [issue "6.10.1" "xmp-filter" "XMP" l "XMP のストリーム辞書に Filter を指定できません" | Right x <- [object], containsKey "Filter" x]
            <> case (object, decodeObjectStream get raw) of
              (Right OStream {}, Right bytes) -> case XML.parseXmlPacket bytes of
                Left reason -> [invalid "xmp-xml" reason]
                Right Nothing -> [pending, skipped "文書型宣言の実体参照は展開しません"]
                Right (Just doc) ->
                  [pending | XML.docHasDoctype doc]
                    <> checkPacket get l info doc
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
    info = fromRight Nothing infoResult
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
      [failWith "6.10.1" "xmp-prefix" "XMP の名前空間" ("規格が指定する接頭辞は " <> prefix <> " です") | (ns, _, actualPrefix) <- propertyNames, Just (prefix, _) <- [find ((== ns) . snd) schemas], actualPrefix /= prefix]
        <> [failWith "6.10.3" "xmp-packet-header" "XMP パケットヘッダー" "パケットヘッダーに bytes 属性が使われています" | any (forbiddenHeader "bytes") (XML.docProlog doc)]
        <> [failWith "6.10.3" "xmp-packet-header" "XMP パケットヘッダー" encodingAttribute | any (forbiddenHeader "encoding") (XML.docProlog doc)]
        <> [failWith "6.9" "xmp-trapped" "Trapped" "XMP の Trapped は True または False です" | property "pdf" "Trapped" Scalar `notElem` [Just "True", Just "False"]]
        <> [failWith "6.11" "xmp-version" "GTS_PDFXVersion" "XMP に PDF/X-4 のバージョンがありません" | property "pdfxid" "GTS_PDFXVersion" Scalar /= Just "PDF/X-4"]
        <> [failWith "6.11" "xmp-pdfxid-property" "pdfxid" "GTS_PDFXVersion 以外の PDF/X 識別プロパティがあります" | (ns, local, _) <- propertyNames, inNamespace "pdfxid" ns, local /= "GTS_PDFXVersion"]
        <> [failWith "6.10.4" "xmp-required" label "ファイルの識別に必要な値がありません" | (schema, label, shape) <- required, maybe True T.null (property schema label shape)]
        <> [failWith "6.10.4" "xmp-date" label "XMP の日付の書式が不正です" | label <- ["CreateDate", "ModifyDate", "MetadataDate"], Just d <- [property "xmp" label Scalar], not (T.null d), isNothing (xmpDate d)]
        <> concatMap checkInfo crosswalk
  where
    failWith clause rule label = issue clause rule label loc
    descriptions =
      [ desc
      | rdf <- descendants (XML.docRoot doc),
        isRdf "RDF" rdf,
        desc <- children rdf,
        isRdf "Description" desc,
        not (any nonDocument (XML.elAttrs desc))
      ]
    nonDocument attr =
      XML.atNs attr == rdfNamespace && XML.atName attr == "about" && not (T.null (XML.atValue attr))
    attributes = concatMap XML.elAttrs descriptions
    elements = concatMap children descriptions
    propertyNames =
      [(XML.atNs attr, XML.atName attr, XML.atPrefix attr) | attr <- attributes]
        <> [(XML.elNs el, XML.elName el, XML.elPrefix el) | el <- elements]
    property ns key shape = case shape of
      Scalar ->
        unique
          ( [XML.atValue attr | attr <- attributes, matches (XML.atNs attr) (XML.atName attr)]
              <> [value | el <- matchingElements, Just value <- [scalar el]]
          )
      Localized -> unique (mapMaybe localized matchingElements)
      OrderedFirst -> unique (mapMaybe orderedFirst matchingElements)
      where
        matches namespace local = inNamespace ns namespace && local == key
        matchingElements = [el | el <- elements, matches (XML.elNs el) (XML.elName el)]
    required = [("xmpMM", k, Scalar) | k <- ["DocumentID", "VersionID", "RenditionClass"]] <> [("xmp", k, Scalar) | k <- ["CreateDate", "ModifyDate", "MetadataDate"]] <> [("dc", "title", Localized)]
    checkInfo (infoKey, prefix, xmpKey, shape, equivalent) =
      case info >>= field infoKey of
        Nothing -> []
        Just raw ->
          let p = property prefix xmpKey shape
           in case (get raw, p) of
                (Left reason, _) -> [unchecked "6.10.2" "info-xmp-match" infoKey loc reason]
                (Right o, Just value) | equivalent o value -> []
                (Right ONull, _) -> []
                (_, Nothing) -> [failWith "6.10.2" "info-xmp-match" infoKey xmpValueMissing]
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

inNamespace :: Text -> Text -> Bool
inNamespace prefix ns = lookup prefix schemas == Just ns

rdfNamespace :: Text
rdfNamespace = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"

isRdf :: Text -> XML.Element -> Bool
isRdf key el = XML.elName el == key && XML.elNs el == rdfNamespace

children :: XML.Element -> [XML.Element]
children el = [child | XML.NElement child <- XML.elChildren el]

descendants :: XML.Element -> [XML.Element]
descendants el = el : concatMap descendants (children el)

unique :: [a] -> Maybe a
unique [x] = Just x
unique _ = Nothing

scalar :: XML.Element -> Maybe Text
scalar el = do
  guard (null (children el))
  pure (T.concat [v | XML.NText v <- XML.elChildren el])

localized :: XML.Element -> Maybe Text
localized el = do
  container <- unique (filter (isRdf "Alt") (children el))
  child <- unique [c | c <- children container, isRdf "li" c, any defaultLanguage (XML.elAttrs c)]
  scalar child
  where
    defaultLanguage attr = XML.atName attr == "lang" && XML.atNs attr == XML.xmlNs && XML.atValue attr == "x-default"

orderedFirst :: XML.Element -> Maybe Text
orderedFirst el = do
  container <- unique (filter (isRdf "Seq") (children el))
  child <- unique (children container)
  guard (isRdf "li" child)
  scalar child

forbiddenHeader :: Text -> XML.Instruction -> Bool
forbiddenHeader attribute (XML.Instruction "xpacket" body) = attribute `elem` attributes body
  where
    attributes t =
      case T.break (== '=') (T.dropWhile isSpace t) of
        (_, "") -> []
        (key, afterEq) ->
          T.strip key : case T.uncons (T.dropWhile isSpace (T.drop 1 afterEq)) of
            Just (q, rest) | q == '\'' || q == '"' -> attributes (T.drop 1 (T.dropWhile (/= q) rest))
            _ -> []
forbiddenHeader _ _ = False

-- The component count is part of equivalence (6.10.2).
type Date = (Int, UTCTime)

pdfDate :: Text -> Maybe Date
pdfDate text = do
  let (digits, zone) = T.span asciiDigit (fromMaybe text (T.stripPrefix "D:" text))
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
