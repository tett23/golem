-- | The inlines of a heading in the running heads of the PDF (root ADR 0791).
module RunningHeadMarkupSpec (runningHeadMarkupTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.LayoutSpec (Rect (..))
import Golem.Length (Sp)
import Golem.Preflight.View
import Golem.Syntax
import Golem.Typeset (PdfLayout (..))
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

runningHeadMarkupTests :: [TestTree]
runningHeadMarkupTests =
  [ testCase "root ADR 0791 A1: the running head has the formula of its heading, in both writing modes" $
      forM_ [verticalStyle, horizontalStyle] $ \base -> do
        heads <- drop 1 <$> drawnHeads (withHead (mathFont base) shortHead) (titled "有限体 [math: \\mathbb{F}_p]")
        assertBool "more pages than one" (length heads > 1)
        forM_ heads $ \glyphs -> do
          [hgText g | g <- glyphs, not (hgMath g)] @?= ["有", "限", "体"]
          length (filter hgMath glyphs) @?= 2,
    testCase "root ADR 0791 A1: a formula and a style in the short title alone are in the running head" $ do
      heads <- drawnHeads (withHead (mathFont horizontalStyle <> accent) shortHead) ("@toc-title [strong: 短][color accent: 題][math: x^2]\n" <> titled "長い題")
      let glyphs = heads !! 1
      [(hgText g, hgColour g) | g <- take 2 glyphs] @?= [("短", Nothing), ("題", Just ["0", "0.8", "1", "0"])]
      map hgMath (drop 2 glyphs) @?= [True, True],
    testCase "root ADR 0791 A1: a missing font for the formula of a short title is reported" $ do
      (codes, _) <- buildMini fakeProvider False horizontalStyle ("@toc-title [math: x]\n" <> titled "長い題") []
      assertBool (show codes) (DiagnosticCode "G08800" `elem` codes),
    testCase "root ADR 0791 I2: keep books with plain headings" $
      forM_ [verticalStyle, horizontalStyle] $ \base -> do
        let source = titled "[upright: SM]と[ruby かんじ: 漢字]と[tcy: 12]"
        copied <- miniPdf fakeProvider True (withHead base shortHead) source fakeFontFiles
        written <- miniPdf fakeProvider True (withHead base (TE.encodeUtf8 "content = [\"SMと漢字と12\"]")) source fakeFontFiles
        -- the pages of one and the other, whose instance IDs differ
        (==) <$> inflateAll copied <*> inflateAll written >>= assertBool "the same content",
    testCase "root ADR 0791 I4: keep the pages of the body" $
      forM_ [verticalStyle, horizontalStyle] $ \base -> do
        let source = titled "題[math: \\frac{\\frac{a}{b}}{\\frac{c}{d}}][index reading=だい: 題]"
        withoutHead <- layoutOf (mathFont base) source
        withHeads <- layoutOf (withHead (mathFont base) shortHead) source
        show (plPages withHeads) @?= show (plPages withoutHead)
        show (plLines withHeads) @?= show (plLines withoutHead)
        -- the line of the running head does not move either
        tall <- viewed (withHead (mathFont base) shortHead) source
        plain <- viewed (withHead (mathFont base) shortHead) (titled "題")
        map headHeight (drop 1 tall) @?= map headHeight (take (length tall - 1) (drop 1 plain)),
    testCase "root ADR 0791 I4: a running head of a style, a formula and code is aligned by its width at each end" $ do
      let title = "[strong: 題][math: x][code: ab]"
          place position = headRects <$> viewed (withHeadAt position (mathFont horizontalStyle) shortHead) (titled title)
      left <- place "top-left"
      right <- place "top-right"
      centre <- place "top-center"
      forM_ (zip3 left right centre) $ \((x, w), (x', w'), (c, w'')) -> do
        [w', w''] @?= [w, w]
        assertBool "in the middle" (abs ((x + x') - 2 * c) <= 1),
    testCase "root ADR 0791 I5: format numbered running heads" $ do
      heads <- drawnHeads (withHead (mathFont horizontalStyle <> numbered) "content = \"heading.1.numbered\"") (titled "体[math: x]")
      -- the format has the title twice, and both have the formula
      T.concat [if hgMath g then "＊" else hgText g | g <- heads !! 1] @?= "体＊（1）体＊"
  ]
  where
    shortHead = "content = \"heading.1.short\""
    withHead = withHeadAt "top-center"
    withHeadAt :: BS.ByteString -> BS.ByteString -> BS.ByteString -> BS.ByteString
    withHeadAt position style content = style <> "\n[masters.body]\nrunning-head = { position = \"" <> position <> "\", " <> content <> " }\n"
    accent = "\n[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n"
    numbered = TE.encodeUtf8 "\n[headings.1]\nnumber = \"{n}\"\ntitle-format = \"{title}（{number}）{title}\"\n"
    verticalStyle = foldr (uncurry replaceIn) horizontalStyle [("\"left\"", "\"right\""), ("\"horizontal\"", "\"vertical\""), ("lines = 30", "lines = 20")]
    titled title = "# " <> title <> "\n\n" <> T.replicate 1500 "本文" <> "\n"
    headLines page = [l | l <- pvLines page, lvKind l == "柱"]
    headHeight page = [(rectY r, rectH r) | l <- headLines page, let r = lvRect l]
    headRects pages = [(rectX r, rectW r) | page <- drop 1 pages, l <- headLines page, let r = lvRect l] :: [(Sp, Sp)]
    mathFont style = style <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n\n[fonts.math]\nlatin = \"fonts/math.otf\"\n"

fontFiles :: IO [(FilePath, BS.ByteString)]
fontFiles =
  traverse
    (\(to, from) -> (to,) <$> BS.readFile ("../../samples/math/fonts/" <> from))
    [("fonts/ja.otf", "NotoSerifJP-Regular.otf"), ("fonts/latin.otf", "SourceSerif4-Regular.otf"), ("fonts/math.otf", "STIX2Math.otf")]

-- | A glyph of a running head: its text, whether its font is that of the formulas, and its colour of ink when one is set.
data HeadGlyph = HeadGlyph {hgText :: T.Text, hgMath :: Bool, hgColour :: Maybe [BS.ByteString]}

-- | The glyphs of the running head of each page, read from the PDF: those of its artifacts, as the style has no folio.
drawnHeads :: BS.ByteString -> T.Text -> IO [[HeadGlyph]]
drawnHeads style source = do
  pdf <- fontFiles >>= miniPdf realProvider True style source
  let objects = pdfIndirect pdf
      deref = \case
        PdfRef n -> maybe (PdfAtom "null") fst (Map.lookup n objects)
        v -> v
      entries v = case deref v of
        PdfDict kvs -> kvs
        _ -> []
      at k v = fromMaybe (PdfAtom "null") (lookup k (entries v))
      streamAt k v = case at k v of
        PdfRef n -> fromMaybe "" (Map.lookup n objects >>= snd)
        _ -> ""
      pages = [page | (page, _) <- Map.elems objects, lookup "/Type" (entries page) == Just (PdfAtom "/Page")]
      fontsOf page = Map.fromList [(name, (cmapEntries (streamAt "/ToUnicode" font), nameOf (at "/BaseFont" font))) | (name, font) <- entries (at "/Font" (at "/Resources" page))]
      nameOf = \case
        PdfAtom name -> name
        _ -> ""
  pure [headOf (fontsOf page) (pdfTokens (streamAt "/Contents" page)) | page <- pages]

-- | The glyphs painted in the artifacts of a content stream; the text of a formula is there again, not painted (3 Tr).
headOf :: Map.Map BS.ByteString (Map.Map Int T.Text, BS.ByteString) -> [BS.ByteString] -> [HeadGlyph]
headOf fonts = go "" True Nothing [] []
  where
    go _ _ _ _ _ [] = []
    go font painted colour marks operands (t : ts) = case t of
      "BDC" -> go font painted colour (("/Artifact" `elem` operands) : marks) [] ts
      "EMC" -> go font painted colour (drop 1 marks) [] ts
      "Tf" -> go (last ("" : operands)) painted colour marks [] ts
      "Tr" -> go font (operands /= ["3"]) colour marks [] ts
      "k" -> go font painted (Just (reverse operands)) marks [] ts
      "Q" -> go font True Nothing marks [] ts
      "Tj" -> [glyph font colour code | painted, or marks, code <- take 1 operands] <> go font painted colour marks [] ts
      _
        | t `elem` ["BT", "ET", "Tm", "q", "Tz", "w", "re", "f", "cm"] -> go font painted colour marks [] ts
        | otherwise -> go font painted colour marks (t : operands) ts
    glyph font colour code =
      let (texts, name) = Map.findWithDefault (Map.empty, "") font fonts
       in HeadGlyph (Map.findWithDefault "\xFFFD" (hexDigits (BC.filter (`notElem` ("<>" :: String)) code)) texts) ("STIX" `BS.isInfixOf` name) colour

-- | The pages of a book as golem preflight sees them.
viewed :: BS.ByteString -> T.Text -> IO [PageView]
viewed style source = withSystemTempDirectory "golem-running-head" $ \tmp -> do
  fonts <- fontFiles
  writeProject tmp miniManifest style source fonts
  p <- preflight (defaultPreflightOptions tmp) {poFonts = realProvider}
  maybe (assertFailure (show (prDiagnostics p))) (pure . vwPages) (prView p)

layoutOf :: BS.ByteString -> T.Text -> IO PdfLayout
layoutOf style source = do
  fonts <- fontFiles
  layoutMiniFonts realProvider miniManifest style source fonts >>= either (assertFailure . show) (pure . snd)
