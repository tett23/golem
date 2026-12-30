{- | The PDF whose source map is written has the glyphs of its plain boxes
in arrays, and the PDF without one draws every glyph by the general path:
their bytes are the same (I1 of root ADR 0865). The runs of a line go over
its boxes (root ADR 0868): the text objects are read back from the PDF with
the characters, the fonts, the colours and the marks between them.
-}
module PlainGlyphsPdfSpec (plainGlyphsPdfTests, joinedRunsPdfTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (chr)
import Data.List (isSuffixOf)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

plainGlyphsPdfTests :: TestTree
plainGlyphsPdfTests =
  testGroup
    "the glyphs of plain boxes in arrays (root ADR 0865)"
    [ testCase (unwords ["root ADR 0865 I1:", name, "in", direction, "text"]) (sameWithSourceMap page source)
    | (direction, page) <- [("horizontal", horizontalStyle), ("vertical", pdfStyle)],
      (name, source) <- sources
    ]
  where
    sources =
      [ ("a line of one character", "あ"),
        ("ligatures and kerning", "office waffle AVAToday と fi の合字。"),
        ("boxes of the general path between plain ones", "漢字の[ruby かんじ: 漢字]と[kenten: 傍点]のある、長い段落の行。"),
        ("numbers and codes", "# 見出し\n\n- 一つ目\n- 二つ目\n\n+ 番号\n+ 番号\n\n本文と `code` と12の数字。"),
        ("punctuation at the ends of lines", T.replicate 8 "「東京」、（大阪）。京都・奈良―")
      ]

sameWithSourceMap :: BS.ByteString -> T.Text -> Assertion
sameWithSourceMap page source = do
  noto <- notoBytes
  sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  let style = page <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/sans.otf\"\n"
      pdf sourceMap = withSystemTempDirectory "golem-0865" $ \tmp -> do
        writeProject tmp miniManifest style (source <> "\n") [("fonts/noto.otf", noto), ("fonts/sans.otf", sans)]
        r <- build (defaultOptions tmp) {optSourceMap = sourceMap}
        any ("layout-map.json" `isSuffixOf`) (brWritten r) @?= sourceMap
        case filter (".pdf" `isSuffixOf`) (brWritten r) of
          [p] -> BS.readFile p
          _ -> assertFailure (show (brDiagnostics r))
  general <- pdf False
  arrays <- pdf True
  assertBool "the PDFs are not the same" (general == arrays)

{- | The marks (<name> and >), the colours (k) and the text objects of the
first page, each text object as its characters between brackets, in order.
-}
textObjects :: T.Text -> T.Text -> IO T.Text
textObjects style source = withSystemTempDirectory "golem-0868" $ \tmp -> do
  writeProject tmp miniManifest (pdfStyle <> TE.encodeUtf8 style) (source <> "\n") []
  r <- build (defaultOptions tmp) {optSourceMap = True, optFonts = fakeProvider}
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> do
      contents <- pageContents =<< BS.readFile p
      pure (T.concat (map (T.concat . go . BC.words) (take 1 contents)))
    _ -> assertFailure (show (brDiagnostics r))
  where
    go = \case
      "BT" : ws -> "[" : go ws
      "ET" : ws -> "]" : go ws
      "k" : ws -> "k" : go ws
      "EMC" : ws -> ">" : go ws
      ws@(w : _) | Just name <- BC.stripPrefix "/" w, "BDC" `elem` take 6 ws -> "<" : T.pack (BC.unpack name) : go (drop 1 (dropWhile (/= "BDC") ws))
      code : "Tj" : ws -> T.singleton (chr (read ("0x" <> BC.unpack (BC.filter (`notElem` ("<>" :: String)) code)))) : go ws
      _ : ws -> go ws
      [] -> []

joinedRunsPdfTests :: TestTree
joinedRunsPdfTests =
  testGroup
    "the runs of a line over its boxes (root ADR 0868)"
    [ testCase ("root ADR 0868 I1, I5: " <> name) (textObjects style source >>= (@?= expected))
    | (name, style, source, expected) <-
        [ ("two boxes of one font", "", "あい", "<P[あい]><Artifact[1]>"),
          ("a box of another colour", "\n[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n", "あ[color red: い]う", "<P[あ]k[い][う]><Artifact[1]>"),
          ("a box in a link", "", "あい[link \"https://example.com/\": うえ]おか", "<P[あい]><Link[うえ]><P[おか]><Artifact[1]>"),
          ("a box of the general path", "", "あい[ruby き: 木]うえ", "<P[あい]><RB[木]><RT[き]><P[うえ]><Artifact[1]>"),
          ("turned text between upright", "", "あいab cdうえ", "<P[あい][abcd][うえ]><Artifact[1]>")
        ]
    ]
