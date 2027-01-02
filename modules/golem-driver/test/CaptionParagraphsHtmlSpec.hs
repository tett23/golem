{- | The paragraphs of captions and sidenotes in HTML and EPUB, against
those of the PDF (root ADR 0506): I3 and I5.
-}
module CaptionParagraphsHtmlSpec (captionParagraphsHtmlTests) where

import Codec.Archive.Zip (findEntryByPath, fromEntry, toArchive)
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (Book (..))
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.IR
import Golem.Driver
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (PdfInput (..))
import Golem.Typeset.Flow.Heads (numberedParagraphs)
import Golem.Typeset.Flow.Types (titleForms)
import Golem.Typeset.Fonts (bookLanguage)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | An SVG of 300 by 100 with an unpainted frame.
wideSvg :: [(FilePath, BS.ByteString)]
wideSvg = [("images/wide.svg", TE.encodeUtf8 "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"300\" height=\"100\"><rect width=\"300\" height=\"100\" fill=\"none\"/></svg>")]

-- | A project of HTML and EPUB.
webManifest :: BS.ByteString
webManifest = TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["html", "epub"]})

-- | horizontalStyle with the numbers of figures and the keys of caption and sidenote.
styleWith :: BS.ByteString -> BS.ByteString -> BS.ByteString
styleWith captionKeys sidenoteKeys =
  horizontalStyle
    <> TE.encodeUtf8 "\n[figures]\nnumber = \"図{n}\"\n"
    <> "\n[paragraph-styles.caption]\n"
    <> captionKeys
    <> "\n[paragraph-styles.sidenote]\n"
    <> sidenoteKeys

-- | The texts of the paragraphs of the caption of the one figure of the PDF.
pdfParagraphs :: BS.ByteString -> Text -> IO [Text]
pdfParagraphs style source = do
  r <- withMiniInput fakeProvider webManifest style source wideSvg $ \inp _ _ ->
    let book = piBook inp
     in pure
          [ map (foldMap inlineText) (numberedParagraphs (titleForms book) (bookLanguage inp) sp (Nothing, Nothing) (Map.lookup sp (bookFigures book)) [is | Block _ _ _ (Paragraph _ is) <- figCaption fig])
          | Document _ bs <- bookDocs book,
            Block sp _ _ (FigureBlock fig) <- bs
          ]
  case r of
    Right [ps] -> pure ps
    Right other -> assertFailure ("not one figure but " <> show (length other))
    Left ds -> assertFailure (show (map diagCode ds))

-- | The chapter and the style sheet of HTML, and the style sheet of EPUB.
webOutputs :: BS.ByteString -> Text -> IO (Text, Text, Text)
webOutputs style source = withSystemTempDirectory "golem-captions" $ \tmp -> do
  writeProject tmp webManifest style source wideSvg
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  page <- TIO.readFile (tmp </> "build/html/a.html")
  css <- TIO.readFile (tmp </> "build/html/style.css")
  archive <- toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub/book.epub")
  epubCss <- maybe (assertFailure "no style.css in the EPUB") (pure . TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/style.css" archive)
  pure (page, css, epubCss)

-- | The texts of the .para elements of the figcaptions of a page, without their tags.
htmlParagraphs :: Text -> [Text]
htmlParagraphs page =
  [ stripTags (T.drop 1 (T.dropWhile (/= '>') p))
  | caption <- drop 1 (T.splitOn "<figcaption" page),
    p <- drop 1 (T.splitOn "<span class=\"para\"" (fst (T.breakOn "</figcaption>" caption)))
  ]
  where
    -- the text outside the tags
    stripTags t = case T.splitOn "<" t of
      h : rest -> h <> T.concat [T.drop 1 (T.dropWhile (/= '>') x) | x <- rest]
      [] -> t

-- | The rules of root ADR 0506 in a style sheet.
captionRules :: Text -> [Text]
captionRules css =
  [ l
  | l <- T.lines css,
    any (`T.isInfixOf` l) ["figcaption .para", "caption .para", ".sidenote"],
    any (`T.isInfixOf` l) ["padding-inline", "text-indent", "margin-block-start"]
  ]

-- | The captions of the table of I3: a name, the keys of caption and the source.
captionTable :: [(String, Text, Text)]
captionTable =
  [ ("two paragraphs and a number", "", "@figure images/wide.svg alt=\"t\"\n:::\n一つめ。\n\n二つめ。\n:::\n"),
    ("no paragraph, a number only", "", "@figure images/wide.svg alt=\"t\"\n"),
    ("one paragraph", "", "@figure images/wide.svg alt=\"t\"\n  一つ。\n"),
    ("title-format", "title-format = \"{title}（{number}）\"\n", "@figure images/wide.svg alt=\"t\"\n:::\n一つめ。\n\n二つめ。\n:::\n")
  ]

captionParagraphsHtmlTests :: [TestTree]
captionParagraphsHtmlTests =
  [ testCase "root ADR 0506 I3: the .para of a caption are the paragraphs of the PDF" $
      forM_ captionTable $ \(name, keys, source) -> do
        let style = styleWith (TE.encodeUtf8 keys) ""
        pdf <- pdfParagraphs style source
        (page, _, _) <- webOutputs style source
        (name, htmlParagraphs page) @?= (name, pdf),
    testCase "root ADR 0506 I5: HTML and EPUB of the same input have the same rules" $ do
      let style = styleWith "indent = \"1zw\"\nfirst-line-indent = \"1zw\"\nend-indent = \"1zw\"\nspace-between = 1\n" "indent = \"1zw\"\n"
      (_, css, epubCss) <- webOutputs style "本文[sidenote: 注]。\n\n@figure images/wide.svg alt=\"t\"\n  一つ。\n"
      assertBool "the rules are written" (length (captionRules css) >= 3)
      captionRules epubCss @?= captionRules css
  ]
