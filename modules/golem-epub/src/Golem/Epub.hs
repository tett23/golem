{- | EPUB 3.3 packaging over the XHTML output (golem-epub ADR 0001).
The same inputs produce the same bytes with the same build (Golem ADR 0361).
-}
module Golem.Epub
  ( EpubConfig (..),
    EpubCreator (..),
    packageDocumentWithProperties,
    navDocument,
    containerXml,
    writeEpubWith,
  )
where

import Codec.Archive.Zip
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (toLower)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time.Calendar (Day, showGregorian)
import Golem.Assemble
import Golem.Assemble.Plain (inlineText)
import Golem.Html
import Golem.Numerals.Numbering (formatSeparator, formatTitle, titleSeparator)
import Golem.Syntax.Span
import System.FilePath (takeExtension, (</>))

data EpubCreator = EpubCreator
  { ecName :: !Text,
    ecReading :: !(Maybe Text),
    ecRole :: !Text
  }

data EpubConfig = EpubConfig
  { epIdentifier :: !Text, -- urn:isbn:... or the manifest id
    epTitle :: !Text,
    epTitleReading :: !(Maybe Text),
    epLanguage :: !Text,
    epDate :: !Day,
    epPublisher :: !(Maybe Text),
    epCreators :: ![EpubCreator],
    -- | dc:contributor, with the role as a MARC relator code (docs/adr ADR 0033)
    epContributors :: ![EpubCreator],
    epVertical :: !Bool,
    epPageList :: ![(Text, FilePath, Text)]
  }

containerXml :: Text
containerXml =
  T.unlines
    [ "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
      "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">",
      "<rootfiles><rootfile full-path=\"OEBPS/package.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>",
      "</container>"
    ]

mediaType :: FilePath -> Text
mediaType p = case map toLower (takeExtension p) of
  ".xhtml" -> "application/xhtml+xml"
  ".css" -> "text/css"
  ".png" -> "image/png"
  ".jpg" -> "image/jpeg"
  ".jpeg" -> "image/jpeg"
  ".svg" -> "image/svg+xml"
  ".otf" -> "font/otf"
  ".ttf" -> "font/ttf"
  ".woff2" -> "font/woff2"
  _ -> "application/octet-stream"

{- | The media type of a license document of a font (root ADR 0433):
text/markdown for .md, text/plain for any other extension, whatever
'mediaType' gives the extension.
-}
licenseMediaType :: FilePath -> Text
licenseMediaType p = if map toLower (takeExtension p) == ".md" then "text/markdown" else "text/plain"

itemId :: Int -> Text
itemId i = "item" <> T.pack (show i)

{- | The package document whose items of @licenses@ are license documents
of fonts, of the media type 'licenseMediaType' (root ADR 0433).
Pages keep the order of the book (spine).
-}
packageDocumentWithProperties :: EpubConfig -> [FilePath] -> [FilePath] -> [FilePath] -> [FilePath] -> Text
packageDocumentWithProperties cfg licenses mathPages pages others =
  let items = zip [1 :: Int ..] (pages <> others)
      -- dc:creator or dc:contributor, its role and its reading (docs/adr ADR 0033)
      person element prefix (i, c) =
        let ident = prefix <> T.pack (show i)
         in [ "<dc:" <> element <> " id=\"" <> ident <> "\">" <> escapeXml (ecName c) <> "</dc:" <> element <> ">",
              "<meta refines=\"#" <> ident <> "\" property=\"role\" scheme=\"marc:relators\">" <> escapeXml (ecRole c) <> "</meta>"
            ]
              <> ["<meta refines=\"#" <> ident <> "\" property=\"file-as\">" <> escapeXml r <> "</meta>" | Just r <- [ecReading c]]
   in T.unlines $
        [ "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
          "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"bookid\" xml:lang=\"" <> escapeXml (epLanguage cfg) <> "\">",
          "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">",
          "<dc:identifier id=\"bookid\">" <> escapeXml (epIdentifier cfg) <> "</dc:identifier>",
          "<dc:title id=\"title\">" <> escapeXml (epTitle cfg) <> "</dc:title>"
        ]
          <> ["<meta refines=\"#title\" property=\"file-as\">" <> escapeXml r <> "</meta>" | Just r <- [epTitleReading cfg]]
          <> ["<dc:language>" <> escapeXml (epLanguage cfg) <> "</dc:language>"]
          <> concatMap (person "creator" "creator") (zip [1 :: Int ..] (epCreators cfg))
          <> concatMap (person "contributor" "contributor") (zip [1 :: Int ..] (epContributors cfg))
          <> ["<dc:publisher>" <> escapeXml p <> "</dc:publisher>" | Just p <- [epPublisher cfg]]
          <> [ "<meta property=\"dcterms:modified\">" <> T.pack (showGregorian (epDate cfg)) <> "T00:00:00Z</meta>",
               "</metadata>",
               "<manifest>",
               "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>"
             ]
          <> ["<item id=\"" <> itemId i <> "\" href=\"" <> escapeXml (T.pack p) <> "\" media-type=\"" <> (if p `elem` licenses then licenseMediaType p else mediaType p) <> "\"" <> (if p `elem` mathPages then " properties=\"mathml\"" else "") <> "/>" | (i, p) <- items]
          <> ["</manifest>", "<spine" <> (if epVertical cfg then " page-progression-direction=\"rtl\"" else "") <> ">"]
          <> ["<itemref idref=\"" <> itemId i <> "\"/>" | (i, p) <- items, p `elem` pages]
          <> ["</spine>", "</package>"]

-- | The navigation document: the TOC channel, nested by level.
navDocument :: EpubConfig -> FileTable -> Book -> Text
navDocument cfg ft book =
  T.unlines $
    [ "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
      "<!DOCTYPE html>",
      "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"" <> escapeXml (epLanguage cfg) <> "\" xml:lang=\"" <> escapeXml (epLanguage cfg) <> "\">",
      "<head><meta charset=\"UTF-8\"/><title>" <> escapeXml (epTitle cfg) <> "</title></head>",
      "<body>",
      "<nav epub:type=\"toc\" id=\"toc\">",
      "<h1>" <> escapeXml (epTitle cfg) <> "</h1>",
      -- within the depth of @toc (golem-epub ADR 0002)
      nested (tocWithinDepth book),
      "</nav>"
    ]
      <> [pageList | not (null (epPageList cfg))]
      <> ["</body>", "</html>"]
  where
    pageList
      | null (epPageList cfg) = ""
      | otherwise =
          "<nav epub:type=\"page-list\" id=\"page-list\"><ol>"
            <> T.concat ["<li><a href=\"" <> escapeXml (T.pack file) <> "#" <> escapeXml anchor <> "\">" <> escapeXml label <> "</a></li>" | (label, file, anchor) <- epPageList cfg]
            <> "</ol></nav>"
    entry e =
      "<a href=\""
        <> escapeXml (T.pack (pagePath ft (teFile e)))
        <> "#"
        <> escapeXml (teAnchor e)
        <> "\">"
        <> numbered e
        <> "</a>"
    -- the number and the separator before the title, or the format of the level (root ADR 0463);
    -- the language spans stay, for assistive technologies (docs/adr ADR 0187)
    numbered e =
      let key = (teFile e, Just (teLevel e))
          separator = Map.lookup key (bookTitleSeparators book)
       in case (teNumber e, Map.lookup key (bookTitleFormats book)) of
            (Just n, Just format) -> formatTitle escapeXml (escapeXml n) (titleWithLanguages (teTitle e)) (formatSeparator (epLanguage cfg) separator) format
            _ -> maybe "" (\n -> escapeXml (n <> titleSeparator (epLanguage cfg) separator n (foldMap inlineText (teTitle e)))) (teNumber e) <> titleWithLanguages (teTitle e)
    nested [] = "<ol><li><a href=\"#toc\">" <> escapeXml (epTitle cfg) <> "</a></li></ol>"
    nested es = "<ol>" <> go es <> "</ol>"
    go [] = ""
    go (e : rest) =
      let (children, after) = span ((> teLevel e) . teLevel) rest
       in "<li>" <> entry e <> (if null children then "" else "<ol>" <> go children <> "</ol>") <> "</li>" <> go after

{- | Writes the EPUB, reading the assets with the build's reader; approved
builds supply the same immutable inputs they presented in the font plan
(root ADR 0591).
-}
writeEpubWith :: (FilePath -> IO BS.ByteString) -> FilePath -> EpubConfig -> FileTable -> Book -> XhtmlSite -> IO ()
writeEpubWith readAsset out cfg ft book site = do
  -- the images plugins made come from the book (docs/adr/0123)
  -- the assets go in by their output path, whatever order the site lists them in (Golem ADR 0361)
  let orderedAssets = sortOn fst (siteAssets site)
  assets <- mapM (\(o, src) -> (o,) <$> maybe (readAsset src) pure (Map.lookup (T.pack src) (bookImages book))) orderedAssets
  let pages = map fst (sitePages site)
      mathPages = [p | (p, content) <- sitePages site, "<math " `T.isInfixOf` content || "<math>" `T.isInfixOf` content]
      others = "style.css" : map fst assets
      text p t = toEntry ("OEBPS" </> p) 0 (BL.fromStrict (TE.encodeUtf8 t))
      mimetype = (toEntry "mimetype" 0 "application/epub+zip") {eCompressionMethod = NoCompression}
      entries =
        [ mimetype,
          toEntry "META-INF/container.xml" 0 (BL.fromStrict (TE.encodeUtf8 containerXml)),
          text "package.opf" (packageDocumentWithProperties cfg (siteLicenses site) mathPages pages others),
          text "nav.xhtml" (navDocument cfg ft book),
          text "style.css" (siteCss site)
        ]
          <> [text p t | (p, t) <- sitePages site]
          <> [toEntry ("OEBPS" </> p) 0 (BL.fromStrict b) | (p, b) <- assets]
      archive = emptyArchive {zEntries = entries}
  BL.writeFile out (fromArchive archive)
