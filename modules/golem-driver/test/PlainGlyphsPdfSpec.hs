{- | The PDF for print has the glyphs of its plain boxes in arrays, with a
source map or without one: the bytes are the same (root ADR 0868 I6). The
runs of a line go over its boxes (root ADR 0868), so the text objects differ
from those of a PDF of the general path, which flattens the colour glyphs;
the glyphs, their fonts, places and colours and the marks between them do
not.
-}
module PlainGlyphsPdfSpec (plainGlyphsPdfTests, joinedRunsPdfTests) where

import Data.Aeson qualified as J
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (chr)
import Data.List (isSuffixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Project (pdfOutputName)
import Golem.Syntax (isError)
import Support
import System.FilePath (takeFileName)
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

plainGlyphsPdfTests :: TestTree
plainGlyphsPdfTests =
  testGroup
    "the glyphs of plain boxes in arrays (root ADR 0865)"
    [ testCase (unwords [name, "in", direction, "text"]) (check page source)
    | (check, title) <- [(sameWithSourceMap, "root ADR 0865 I1:"), (sameAsGeneralPath, "root ADR 0868 I1, I5:")],
      (direction, page) <- [("horizontal", horizontalStyle), ("vertical", pdfStyle)],
      (name, source) <- [(unwords [title, about], text) | (about, text) <- sources]
    ]
  where
    sources =
      [ ("a line of one character", "あ"),
        ("ligatures and kerning", "office waffle AVAToday と fi の合字。"),
        ("boxes of the general path between plain ones", "漢字の[ruby かんじ: 漢字]と[kenten: 傍点]のある、長い段落の行。"),
        ("numbers and codes", "# 見出し\n\n- 一つ目\n- 二つ目\n\n+ 番号\n+ 番号\n\n本文と `code` と12の数字。"),
        ("punctuation at the ends of lines", T.replicate 8 "「東京」、（大阪）。京都・奈良―")
      ]

-- | The PDF of a book in two real fonts, built with a source map or without one.
realPdf :: Bool -> BS.ByteString -> BS.ByteString -> T.Text -> IO BS.ByteString
realPdf sourceMap manifest page source = do
  noto <- notoBytes
  sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  let style = page <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/sans.otf\"\n"
  withSystemTempDirectory "golem-0865" $ \tmp -> do
    writeProject tmp manifest style (source <> "\n") [("fonts/noto.otf", noto), ("fonts/sans.otf", sans)]
    r <- build (defaultOptions tmp) {optSourceMap = sourceMap}
    any ("layout-map.json" `isSuffixOf`) (brWritten r) @?= sourceMap
    case filter (".pdf" `isSuffixOf`) (brWritten r) of
      [p] -> BS.readFile p
      _ -> assertFailure (show (brDiagnostics r))

sameWithSourceMap :: BS.ByteString -> T.Text -> Assertion
sameWithSourceMap page source = do
  bare <- realPdf False miniManifest page source
  mapped <- realPdf True miniManifest page source
  assertBool "the PDFs are not the same" (bare == mapped)

-- | Against the PDF whose colour glyphs are flattened, which is drawn by the general path.
sameAsGeneralPath :: BS.ByteString -> T.Text -> Assertion
sameAsGeneralPath page source = do
  arrays <- realPdf False miniManifest page source
  general <- realPdf False (replaceIn "[targets.pdf]\n" "[targets.pdf]\ncolor-glyphs = \"flatten\"\n" miniManifest) page source
  drawn <- map drawnSteps <$> pageContents arrays
  assertBool "no glyph is drawn" (not (all null drawn))
  pageContents general >>= (drawn @?=) . map drawnSteps

{- | Each glyph of a content stream with the font, the matrix, the colours
and the other state it is drawn in, and the marks between the glyphs, in
order.
-}
drawnSteps :: BS.ByteString -> [(BS.ByteString, [BS.ByteString], Map BS.ByteString [BS.ByteString])]
drawnSteps = go Map.empty [] . BC.words
  where
    go state operands = \case
      [] -> []
      w : ws
        | w `elem` ["Tj", "BDC", "BMC", "EMC"] -> (w, reverse operands, if w == "Tj" then state else Map.empty) : go state [] ws
        | w `elem` ["BT", "ET", "q", "Q"] -> go state [] ws
        | w `elem` ["Tf", "Tm", "Tz", "Tr", "Tc", "Ts", "k", "K", "g", "G", "rg", "RG", "cs", "scn", "gs", "cm", "w"] -> go (Map.insert w (reverse operands) state) [] ws
        | otherwise -> go state (w : operands) ws

{- | The marks (<name> and >), the colours (k) and the text objects of the
first page, each text object as its characters between brackets, in order.
-}
textObjects :: T.Text -> T.Text -> IO T.Text
textObjects style source = do
  pdf <- fakePdf False "" (TE.encodeUtf8 style) source
  contents <- pageContents pdf
  pure (T.concat (map (T.concat . go . BC.words) (take 1 contents)))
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

-- | The files that a build of the vertical book writes, by their names.
fakeFiles :: (BuildOptions -> BuildOptions) -> BS.ByteString -> BS.ByteString -> T.Text -> IO (Map FilePath BS.ByteString)
fakeFiles options manifest style source = withSystemTempDirectory "golem-0868" $ \tmp -> do
  writeProject tmp (miniManifest <> manifest) (pdfStyle <> style) (source <> "\n") []
  r <- build (options (defaultOptions tmp) {optFonts = fakeProvider})
  filter isError (brDiagnostics r) @?= []
  Map.fromList <$> mapM (\p -> (takeFileName p,) <$> BS.readFile p) (brWritten r)

fakePdf :: Bool -> BS.ByteString -> BS.ByteString -> T.Text -> IO BS.ByteString
fakePdf sourceMap manifest style source = fakeFiles (\o -> o {optSourceMap = sourceMap}) manifest style source >>= onlyPdf

onlyPdf :: Map FilePath BS.ByteString -> IO BS.ByteString
onlyPdf files = case [bytes | (name, bytes) <- Map.toList files, ".pdf" `isSuffixOf` name] of
  [bytes] -> pure bytes
  _ -> assertFailure ("not one PDF: " <> show (Map.keys files))

joinedRunsPdfTests :: TestTree
joinedRunsPdfTests =
  testGroup
    "the runs of a line over its boxes (root ADR 0868)"
    ( [ testCase ("root ADR 0868 I1, I5: " <> name) (textObjects style source >>= (@?= expected))
      | (name, style, source, expected) <-
          [ ("two boxes of one font", "", "あい", "<P[あい]><Artifact[1]>"),
            ("a box of another size", "\n[character-styles.big]\nsize = \"1.5zw\"\n", "あ[style big: い]う", "<P[あ][い][う]><Artifact[1]>"),
            ("a box of another colour", "\n[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n", "あ[color red: い]う", "<P[あ]k[い][う]><Artifact[1]>"),
            ("a box in a link", "", "あい[link \"https://example.com/\": うえ]おか", "<P[あい]><Link[うえ]><P[おか]><Artifact[1]>"),
            ("a box of the general path", "", "あい[ruby き: 木]うえ", "<P[あい]><RB[木]><Artifact[き]><P[うえ]><Artifact[1]>"),
            ("turned text between upright", "", "あいab cdうえ", "<P[あい][abcd][うえ]><Artifact[1]>")
          ]
      ]
        <> [ testCase ("root ADR 0868 I6: " <> name) $ do
               bare <- fakePdf False "" "" source
               mapped <- fakePdf True "" "" source
               assertBool "the PDFs are not the same" (bare == mapped)
               contents <- pageContents bare
               sum (map (length . occurrences "BT") contents) @?= texts
           | (name, source, texts) <-
               [ ("a word concealed", "語の[hide: 秘密]ある行。", 3 :: Int),
                 ("the syntax of concealment in code alone", "語の `@hide` ある行。", 4),
                 ("a rectangle of a page concealed, by the general path", "語のある行。\n\n@hide page=1 x=0mm y=0mm width=10mm height=10mm", 7)
               ]
           ]
        <> [ testCase "root ADR 0868 I4: the source map of a named PDF of a book with a word concealed has the runs of the unnamed one" $ do
               let runsOf target = do
                     files <- fakeFiles (\o -> o {optSourceMap = True, optTargets = Just [target]}) "\n[pdf-outputs.press]\nfrom = \"pdf\"\n" "" "語の[hide: 秘密]ある行。"
                     json <- maybe (assertFailure "no layout-map.json") pure (Map.lookup "layout-map.json" files)
                     maybe (assertFailure "no runs") pure (J.decodeStrict json >>= Map.lookup ("runs" :: T.Text) :: Maybe J.Value)
               unnamed <- runsOf TargetPdf
               assertBool "the source map has no run" (unnamed /= J.toJSON ([] :: [J.Value]))
               press <- maybe (assertFailure "press is not a name") pure (pdfOutputName "press")
               runsOf (TargetNamedPdf press) >>= (@?= unnamed)
           ]
    )
