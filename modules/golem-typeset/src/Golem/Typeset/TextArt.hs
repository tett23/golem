{- | Pictures drawn with characters (root ADR 0602). A picture is not set
as a paragraph: each of its lines is shaped horizontally in the font role
of the picture, by the advances of the font alone, and its glyphs are
turned into the paths of one drawing, a line for each line of the source,
the lines one size apart. The PDF places the drawing as a figure, shrunk
as a whole to fit where it goes; HTML and EPUB write it as an SVG.
-}
module Golem.Typeset.TextArt
  ( textArtDrawing,
    textArtBook,
    textArtSource,
    textArtMinScale,
    textArtWebBook,
  )
where

import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Read qualified as TR
import Golem.Assemble (Book (..))
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR
import Golem.Font (GlyphOutline (..), NonOutlineGlyph (..), OutlineSegment (..))
import Golem.LayoutSpec (PageGeometry (..), baselineRatio, pageGeometry)
import Golem.Length (Sp, Unit (Pt), fromSp)
import Golem.Project.Style.Types (Style)
import Golem.Syntax
import Golem.Typeset.Fonts (FontProvider, LoadedFonts (..), PdfInput (..), Shaped (..), Shaping (..), bookTextArts, loadPdfFonts, textArtRole)
import Golem.Typeset.Svg (layoutDrawing, standaloneDrawingSvg)

{- | The features a picture is shaped without: kerning, ligatures and the
proportional metrics, so that its glyphs stand by their advances alone.
-}
plainFeatures :: [Text]
plainFeatures = ["-kern", "-liga", "-clig", "-calt", "-dlig", "-palt", "-vpal"]

{- | The drawing of a picture at a size, in points from the top left: as
wide as its widest line, a size high for each line. A tab is two spaces,
as in a code block. Left of the reason when a glyph has no outline.
-}
textArtDrawing :: LoadedFonts -> Style -> Sp -> TextArt -> Either Text D.ResolvedDrawing
textArtDrawing fonts style size t = do
  rows <- traverse row (zip [0 :: Integer ..] (taLines t))
  let width = maximum (0 : map fst rows)
      height = fromIntegral (length (taLines t)) * pt
  pure (D.Drawing width height (fromMaybe "" (taAlt t)) (concatMap snd rows))
  where
    pt = fromSp Pt size
    shaping = Shaping (textArtRole style t) False plainFeatures False
    row (i, line) = do
      let text = T.replace "\t" "  " line
          glyphs = if T.null text then [] else lfShape fonts shaping text
          starts = scanl (+) 0 (map shAdvance glyphs)
          baseline = (fromIntegral i + baselineRatio) * pt
      paths <- traverse (glyph baseline) (zip glyphs starts)
      pure (sum (map shAdvance glyphs) * pt, concat paths)
    glyph baseline (g, x) = case lfGlyphOutline fonts (shFace g) (shGlyph g) of
      OutlinePath segs ->
        let (ox, oy) = shOffset g
            at (ex, ey) = ((x + ox + ex) * pt, baseline - (oy + ey) * pt)
         in pure [D.Path (Just (D.SolidFill (D.processPaint (0, 0, 0, 100)))) Nothing ss | let ss = segments at segs, not (null ss)]
      OutlineUnconvertible kind -> Left ((if kind == ColorGlyph then "カラーのグリフ" else "ビットマップのグリフ") <> "は輪郭を持ちません: " <> shText g)
      OutlineReadFailure -> Left ("グリフの輪郭を読み取れません: " <> shText g)
    -- the segments in points; a quadratic curve as the cubic it is
    segments at = go (0, 0)
      where
        go _ [] = []
        go cur (s : rest) = case s of
          OutlineMove p -> D.MoveTo (at p) : go p rest
          OutlineLine p -> D.LineTo (at p) : go p rest
          OutlineQuad c p ->
            let c1 = mix cur c
                c2 = mix p c
             in D.CurveTo (at c1) (at c2) (at p) : go p rest
          OutlineCubic a b p -> D.CurveTo (at a) (at b) (at p) : go p rest
          OutlineClose -> D.ClosePath : go cur rest
        mix (ax, ay) (cx, cy) = (ax + 2 / 3 * (cx - ax), ay + 2 / 3 * (cy - ay))

{- | The source of the figure of the n-th picture of a book, with its least
scale, by which the layout knows the figure and its scale.
-}
textArtSource :: Int -> Rational -> Text
textArtSource n q = textArtPrefix <> T.pack (show n) <> ":" <> T.pack (show (numerator q)) <> "/" <> T.pack (show (denominator q))

textArtPrefix :: Text
textArtPrefix = "golem-text-art:"

-- | The least scale of the figure of a picture, by its source; Nothing for any other figure.
textArtMinScale :: Text -> Maybe Rational
textArtMinScale src = do
  rest <- T.stripPrefix textArtPrefix src
  [_, q] <- Just (T.splitOn ":" rest)
  [a, b] <- Just (T.splitOn "/" q)
  Right (n, "") <- Just (TR.decimal a)
  Right (d, "") <- Just (TR.decimal b)
  if d == 0 then Nothing else Just (n % d)

-- | The figure of a picture: its source, its reading (empty without one), no caption and no number.
textArtFigure :: Text -> TextArt -> Figure
textArtFigure src t = Figure (FigureFile src) Nothing (fromMaybe "" (taAlt t)) Nothing Nothing [] Nothing False True Nothing noPlacement

{- | A book with each picture drawn with characters a figure of its drawing
(root ADR 0602), numbered from 1 in the order of the book, its drawing
among the drawings of the book by the source the function gives the
number and the picture. A picture of no line or no width draws
nothing and is left out. G08127 at each picture with a glyph without an
outline.
-}
textArtBook :: (Int -> TextArt -> Text) -> LoadedFonts -> Style -> Sp -> Book -> Either [Diagnostic] Book
textArtBook sourceOf fonts style size book =
  case concat errors of
    [] -> Right book {bookDocs = docs, bookDrawings = Map.union (bookDrawings book) (Map.fromList (concat drawings))}
    ds -> Left ds
  where
    (docs, drawings, errors) = unzip3 (snd (mapAccumL doc 1 (bookDocs book)))
    doc k (Document fid bs) = let (k', (bs', ds, es)) = blocks k bs in (k', (Document fid bs', ds, es))
    blocks :: Int -> [Block] -> (Int, ([Block], [(Text, D.ResolvedDrawing)], [Diagnostic]))
    blocks k bs =
      let (k', rs) = mapAccumL block k bs
       in (k', (concat [b | (b, _, _) <- rs], concat [d | (_, d, _) <- rs], concat [e | (_, _, e) <- rs]))
    block k b@(Block sp lbl lang body) = case body of
      TextArtBlock t -> case textArtDrawing fonts style size t of
        Left why -> (k, ([], [], [diagnostic "G08127" Error sp why]))
        Right drawing
          | (w, h) <- D.drawingSize drawing,
            w <= 0 || h <= 0 ->
              (k, ([], [], []))
          | otherwise ->
              let src = sourceOf k t
               in (k + 1, ([Block sp lbl lang (FigureBlock (textArtFigure src t))], [(src, drawing)], []))
      BulletList items -> let (k', (is, d, e)) = listItems k items in (k', ([Block sp lbl lang (BulletList is)], d, e))
      OrderedList items -> let (k', (is, d, e)) = listItems k items in (k', ([Block sp lbl lang (OrderedList is)], d, e))
      DefList gs ->
        let (k', rs) = mapAccumL (\j g -> mapAccumL blocks j (dgDefs g)) k gs
         in (k', ([Block sp lbl lang (DefList [g {dgDefs = [x | (x, _, _) <- r]} | (g, r) <- zip gs rs])], concat [d | r <- rs, (_, d, _) <- r], concat [e | r <- rs, (_, _, e) <- r]))
      _ -> (k, ([b], [], []))
    listItems k items =
      let (k', rs) = mapAccumL (\j i -> blocks j (itemBlocks i)) k items
       in (k', ([i {itemBlocks = x} | (i, (x, _, _)) <- zip items rs], concat [d | (_, d, _) <- rs], concat [e | (_, _, e) <- rs]))

{- | The book of HTML and EPUB (root ADR 0602): each picture drawn with
characters a figure of an SVG image at images/golem-text-art/<n>.svg, as
an Emet drawing is written (root ADR 0586), its reading the alternative
text of the image, the image among the images of the book. A book of no
picture is as it is, and no font is loaded for it.
-}
textArtWebBook :: FontProvider -> PdfInput -> IO (Either [Diagnostic] Book)
textArtWebBook provider inp
  | null (bookTextArts book) = pure (Right book)
  | otherwise = case pageGeometry (piStyleFile inp) False (piStyle inp) of
      Left ds -> pure (Left ds)
      Right geom -> do
        loaded <- loadPdfFonts provider inp
        pure $ do
          fonts <- loaded
          drawn <- textArtBook web fonts (piStyle inp) (pgFontSize geom) book
          let made = Map.difference (bookDrawings drawn) (bookDrawings book)
              svg d = TE.encodeUtf8 (standaloneDrawingSvg (D.drawingSize d) [(Just (D.drawingAlt d), layoutDrawing d)])
          pure drawn {bookDrawings = bookDrawings book, bookImages = Map.union (bookImages book) (Map.map svg made)}
  where
    book = piBook inp
    web n _ = "images/golem-text-art/" <> T.pack (show n) <> ".svg"
