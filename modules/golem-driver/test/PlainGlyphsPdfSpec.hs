{- | The PDF whose source map is written has the glyphs of its plain boxes
in arrays, and the PDF without one draws every glyph by the general path:
their bytes are the same (I1 of root ADR 0865).
-}
module PlainGlyphsPdfSpec (plainGlyphsPdfTests) where

import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Text qualified as T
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
