{- | Figures on pages of their own that cover them (root ADR 0509): extent
covers the trimmed page or the page with its bleed, spread the two pages
of a spread from the first even page after it; the pages have no lines of
text, running head, folio or notes.
-}
module FigurePageSpec (tests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (FigureExtent (..))
import Golem.Driver
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Preflight.View (LineView (..), PageView (..), View (..))
import Golem.Syntax (DiagnosticCode (..), diagCode)
import Golem.Typeset (PdfLayout (..), PlacedFigure (..))
import Golem.Typeset.Flow.Types (PageFigure (..))
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

figureWith :: T.Text -> T.Text
figureWith args = "@figure images/tiny.jpg alt=\"t\"" <> args <> "\n  キャプション。\n\n"

-- the pages of a layout with their figure slots and whether they have lines
pagesOf :: PdfLayout -> [(Int, [Int], Bool)]
pagesOf pl = [(poNumber p, [fid | (_, SPageFigure fid) <- poSlots p], any isLine (poSlots p)) | p <- gridPages pl]
  where
    isLine = \case
      (_, SLine _) -> True
      _ -> False

tests :: TestTree
tests =
  testGroup
    "figures on pages of their own (root ADR 0509)"
    [ testCase "root ADR 0509 I8: extent=trim takes a page with nothing else on it" $ do
        img <- tinyImage
        (_, pl) <- layoutOk horizontal24 (longPara 2 <> figureWith " extent=trim" <> longPara 2) img
        let pages = pagesOf pl
        [(n, hasLines) | (n, fids@(_ : _), hasLines) <- pages, not (null fids)] @?= [(2, False)]
        [pgfExtent <$> pfPageFigure pf | pf <- Map.elems (plFigures pl)] @?= [Just ExtentTrim],
      testCase "root ADR 0509 I1, I8: spread takes the first even page after it and the page after that, the text flowing before" $ do
        img <- tinyImage
        -- the figure is written on page 1: the spread is pages 2 and 3; the text after it goes on on page 1 and page 4
        (_, pl) <- layoutOk horizontal24 (longPara 2 <> figureWith " spread=true" <> longPara 2) img
        let pages = pagesOf pl
        [(n, length fids, hasLines) | (n, fids, hasLines) <- pages, not (null fids)] @?= [(2, 1, False), (3, 1, False)]
        [pgfHalf <$> pfPageFigure pf | pf <- Map.elems (plFigures pl)] @?= [Just 0, Just 1]
        [hasLines | (1, _, hasLines) <- pages] @?= [True],
      testCase "root ADR 0509 I1, I8: in free placement too, spread takes pages 2 and 3 and extent a page of its own" $ do
        img <- tinyImage
        let free = replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" horizontal24
        (_, pl) <- layoutOk free (longPara 2 <> figureWith " spread=true" <> longPara 2) img
        [(n, hasLines) | (n, _ : _, hasLines) <- freePages pl] @?= [(2, False), (3, False)]
        (_, pl') <- layoutOk free (longPara 2 <> figureWith " extent=trim" <> longPara 2) img
        [(n, hasLines) | (n, _ : _, hasLines) <- freePages pl'] @?= [(2, False)],
      testCase "root ADR 0509 A1: the samples of horizontal and vertical writing (specimens/figure-extent) build, with a spread and a page of extent" $
        forM_ ["horizontal", "vertical"] $ \mode -> do
          let dir = "../../examples/driver/specimens/figure-extent/" <> mode <> "/"
          style <- BS.readFile (dir <> "style.toml")
          source <- TE.decodeUtf8 <$> BS.readFile (dir <> "chapters/01-figures.gm")
          images <- mapM (\f -> ("images/" <> f,) <$> BS.readFile (dir <> "images/" <> f)) ["landscape.svg", "tall.svg", "wide.svg"]
          -- the fonts of the sample are copied in by hand (../README.md); the tests set it in their own
          let withoutFonts = BC.unlines [l | l <- BC.lines style, not ("ja = " `BS.isPrefixOf` l || "latin = " `BS.isPrefixOf` l || l == "[fonts.body]")]
          (_, pl) <- layoutOk withoutFonts source images
          [(pgfSpread g, pgfHalf g, pgfExtent g) | pf <- Map.elems (plFigures pl), Just g <- [pfPageFigure pf]]
            @?= [(True, 0, ExtentBleed), (True, 1, ExtentBleed), (False, 0, ExtentBleed)],
      testCase "root ADR 0509 I1: a spread written on an even page waits for the next even page" $ do
        img <- tinyImage
        -- page 1 full, the figure written on page 2: pages 4 and 5
        (_, pl) <- layoutOk horizontal24 (longPara 80 <> figureWith " spread=true" <> longPara 2) img
        [n | (n, _ : _, _) <- pagesOf pl] @?= [4, 5],
      testCase "root ADR 0509 I6: spread in a book of single pages is G07149 once, on one page" $ do
        img <- tinyImage
        (_, pl) <- layoutOk (replaceIn "gutter = \"20mm\"" "left = \"20mm\"" (replaceIn "binding = \"left\"" "layout = \"single\"" horizontal24)) (figureWith " spread=true" <> longPara 2) img
        filter (== DiagnosticCode "G07149") (map diagCode (plNotices pl)) @?= [DiagnosticCode "G07149"]
        [length fids | (_, fids@(_ : _), _) <- pagesOf pl] @?= [1]
        [pgfSpread <$> pfPageFigure pf | pf <- Map.elems (plFigures pl)] @?= [Just False],
      testCase "root ADR 0509 I8: the page of a figure of extent has no running head and no folio, the other pages have" $ do
        img <- tinyImage
        let style = horizontal24 <> "\n[masters.body]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\nrunning-head = { position = \"top-center\", content = [\"H\"] }\n"
        withSystemTempDirectory "golem-extent" $ \tmp -> do
          writeProject tmp miniManifest style (longPara 2 <> figureWith " extent=bleed" <> longPara 80) img
          p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
          v <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
          let kinds pv = [lvKind l | l <- pvLines pv]
          [(pvIndex pv, "ノンブル" `elem` kinds pv, "柱" `elem` kinds pv, "本文の行" `elem` kinds pv) | pv <- vwPages v]
            @?= [(1, True, True, True), (2, False, False, False), (3, True, True, True)]
    ]
  where
    -- 'pagesOf' for a layout in free placement
    freePages pl = [(poNumber p, [fid | (_, SPageFigure fid) <- poSlots p], any isLine (poSlots p)) | p <- plPages pl]
    isLine = \case
      (_, SLine _) -> True
      _ -> False
