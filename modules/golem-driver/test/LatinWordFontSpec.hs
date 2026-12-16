{- | I1 to I3 of root ADR 0628: outside a language span, a character of
both scripts that joins a Latin word is drawn in the Latin font of its
role; one whose nearest characters on both sides are Japanese, or that has
none, and the characters inside a span, are drawn as before. The PDF is
built with Noto Serif JP for Japanese and Source Sans Pro for Latin; the
font of each glyph drawn is read from its font resource, and its
character from the ToUnicode of that font, its hexadecimal digits in
upper case.
-}
module LatinWordFontSpec (latinWordFontTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (toUpper)
import Data.Text qualified as T
import PdfSpec (fontResources)
import Support
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

-- | The body role: Noto Serif JP for Japanese, Source Sans Pro for Latin.
fontsStyle :: BS.ByteString
fontsStyle = "\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/sans.otf\"\n"

fontFiles :: IO [(FilePath, BS.ByteString)]
fontFiles = do
  noto <- notoBytes
  sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  pure [("fonts/noto.otf", noto), ("fonts/sans.otf", sans)]

-- | The font a glyph is drawn in.
data Face = Latin | Japanese
  deriving stock (Eq, Show)

hex :: Int -> BS.ByteString
hex = BC.pack . printf "%04X"

{- | The characters of a list drawn in the PDF of a source, in the order
of the content stream, each with the font it is drawn in.
-}
facesOf :: BS.ByteString -> [Char] -> T.Text -> IO [(Char, Face)]
facesOf page chars source = do
  files <- fontFiles
  pdf <- miniPdf realProvider True (page <> fontsStyle) source files
  resources <- fontResources pdf
  content <- BS.concat <$> pageContents pdf
  let faceOf dict
        | "SourceSansPro" `BS.isInfixOf` dict = Just Latin
        | "NotoSerifJP" `BS.isInfixOf` dict = Just Japanese
        | otherwise = Nothing
  pure
    [ x
    | d <- drawnGlyphs content,
      -- the first entry of the ToUnicode of the glyph that gives a character of the list
      x <-
        take
          1
          [ (c, f)
          | (n, dict, cmap) <- resources,
            n == dFont d,
            Just f <- [faceOf dict],
            c <- chars,
            ("<" <> hex (dGlyph d) <> "> <" <> hex (fromEnum c) <> ">") `BS.isInfixOf` BC.map toUpper cmap
          ]
    ]

-- | The characters of both scripts (docs/adr ADR 0187).
dual :: [Char]
dual = "‘’“”«»‹›—–‐‑…"

-- | A case of the table: the page, the source and the characters of both scripts with their fonts.
check :: String -> BS.ByteString -> T.Text -> [(Char, Face)] -> TestTree
check name page source expected = testCase name $ do
  faces <- facesOf page dual (source <> "\n")
  faces @?= expected

latinWordFontTests :: TestTree
latinWordFontTests =
  testGroup
    "the characters of both scripts in a Latin word outside a span are set in the Latin font (root ADR 0628)"
    [ check "root ADR 0628 I1: He said “Tokyo” and ‘yes’. in a book of ja" horizontalStyle "He said “Tokyo” and ‘yes’." [('“', Latin), ('”', Latin), ('‘', Latin), ('’', Latin)],
      check "root ADR 0628 I1: a paragraph of “Tokyo” alone" horizontalStyle "“Tokyo”" [('“', Latin), ('”', Latin)],
      check "root ADR 0628 I1: ’tis, a word whose first character is of both scripts" horizontalStyle "’tis" [('’', Latin)],
      check "root ADR 0628 I1: “[lang en: Tokyo]”, the quotation marks outside the span" horizontalStyle "“[lang en: Tokyo]”" [('“', Latin), ('”', Latin)],
      check "root ADR 0628 I1: He said “Tokyo”. in vertical text, in the turned Latin word" pdfStyle "He said “Tokyo”." [('“', Latin), ('”', Latin)],
      check "root ADR 0628 I1 and I2: “Tokyo、東京”, the opening Latin and the closing Japanese" horizontalStyle "“Tokyo、東京”" [('“', Latin), ('”', Japanese)],
      check "root ADR 0628 I2: “東京”と言った。, Japanese on both sides" horizontalStyle "“東京”と言った。" [('“', Japanese), ('”', Japanese)],
      check "root ADR 0628 I2: a paragraph of “ alone" horizontalStyle "“" [('“', Japanese)],
      check "root ADR 0628 I2: ‹Tokyo›, the guillemets set as before" horizontalStyle "‹Tokyo›" [('‹', Japanese), ('›', Japanese)],
      check "root ADR 0628 I3: [lang en: “Tokyo”]" horizontalStyle "[lang en: “Tokyo”]" [('“', Latin), ('”', Latin)],
      check "root ADR 0628 I3: [lang ja: “Tokyo”]" horizontalStyle "[lang ja: “Tokyo”]" [('“', Japanese), ('”', Japanese)],
      testCase "root ADR 0628 I3: the characters not of both scripts keep their fonts" $ do
        faces <- facesOf horizontalStyle "Tokyo東京" "“Tokyo、東京”\n"
        faces @?= [(c, Latin) | c <- "Tokyo"] <> [('東', Japanese), ('京', Japanese)]
    ]
