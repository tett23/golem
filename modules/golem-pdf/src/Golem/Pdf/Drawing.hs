{- | Drawings of SVG figures in PDF operators (golem-pdf ADR 0009): paths
with their fill and stroke, and groups with a matrix and a clip. Colours
are sRGB, written in the ICCBased colour space GolemSRGB. Gradients use
clipped shadings. There is no text or transparency. Coordinates and matrices are
rounded to 1/65536 when they are written.
-}
module Golem.Pdf.Drawing
  ( Drawing (..),
    DrawItem (..),
    PdfOp (..),
    PathPaint (..),
    PathStroke (..),
    PathSeg (..),
    drawingContent,
    drawingContentForRecoloring,
    drawingGradients,
    drawingPlates,
    screenDrawing,
    drawnFromSvg,
  )
where

import Control.DeepSeq (NFData (..))
import Data.ByteString (ByteString)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Color (Rgb8)
import Golem.Color qualified as Color
import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..))
import Golem.Pdf.Gradient
import Golem.Pdf.Number (showRationalDigits)
import Golem.Pdf.Swatch
import Golem.Syntax.SameKey (SameKey)

-- | A drawing: its width and height, and what it draws, y downwards from the top left.
data Drawing = Drawing
  { drSize :: !(Rational, Rational),
    drItems :: ![DrawItem],
    {- | the matrix [a b c d e f] of the viewBox of an SVG into its size, applied
    to the items already (root ADR 0464); empty for a drawing that is not of
    an SVG (root ADR 0794)
    -} drViewBox :: ![Rational]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Whether a drawing is of an SVG, and not one Emet returned or one the page draws itself (root ADR 0794).
drawnFromSvg :: Drawing -> Bool
drawnFromSvg = not . null . drViewBox

data DrawItem
  = DrawPath !PathPaint ![PathSeg]
  | DrawGradient !FillRule !GradientGeometry ![(Rational, Rgb8)] ![PathSeg]
  | DrawProcessPath !(Maybe Swatch) !(Maybe (Swatch, Rational)) ![PathSeg]
  | -- | a gradient in swatches, process or of plates (root ADR 0793)
    DrawProcessGradient !GradientGeometry !GradientColors ![PathSeg]
  | -- | the matrix [a b c d e f], a clip (x, y, width, height) in the coordinates of the group, the items inside
    DrawGroup ![Rational] !(Maybe (Rational, Rational, Rational, Rational)) ![DrawItem]
  | DrawPdfOps ![PdfOp]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The colours of golem-color, which has no deepseq (root ADR 0474), are whole once they are evaluated.
instance NFData DrawItem where
  rnf = \case
    DrawPath paint segments -> rnf (paint, segments)
    DrawGradient rule geometry stops segments -> rule `seq` rnf (geometry, segments) `seq` rnfStops stops
    DrawProcessPath fill stroke segments -> rnf (fill, stroke, segments)
    DrawProcessGradient geometry colors segments -> rnf (geometry, colors, segments)
    DrawGroup matrix clip items -> rnf (matrix, clip, items)
    DrawPdfOps ops -> rnf ops

rnfStops :: [(Rational, Rgb8)] -> ()
rnfStops = foldr (\(at, color) rest -> rnf at `seq` color `seq` rest) ()

data PdfOp
  = PdfMove !(Rational, Rational)
  | PdfLine !(Rational, Rational)
  | PdfCurve !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | PdfClose
  | PdfRect !Rational !Rational !Rational !Rational
  | PdfStroke
  | PdfFill
  | PdfFillEvenOdd
  | PdfFillStroke
  | PdfFillStrokeEvenOdd
  | PdfEndPath
  | PdfClip
  | PdfClipEvenOdd
  | PdfSaveState
  | PdfRestoreState
  | PdfConcatMatrix ![Rational]
  | PdfLineWidth !Rational
  | PdfLineCap !Int
  | PdfLineJoin !Int
  | PdfMiterLimit !Rational
  | PdfDash ![Rational] !Rational
  | PdfFillColorSpace !Text
  | PdfFillProcessColor !Swatch
  | PdfFillRgbColor !Rgb8
  | PdfStrokeColorSpace !Text
  | PdfStrokeProcessColor !Swatch
  | PdfStrokeRgbColor !Rgb8
  | PdfProcessShading !GradientGeometry !GradientColors
  | PdfRgbShading !GradientGeometry ![(Rational, Rgb8)]
  | -- | the graphics state of overprint, put in by 'withOverprints' (root ADR 0792)
    PdfOverprint !Overprint
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance NFData PdfOp where
  rnf = \case
    PdfMove p -> rnf p
    PdfLine p -> rnf p
    PdfCurve p q r -> rnf (p, q, r)
    PdfClose -> ()
    PdfRect x y w h -> rnf (x, y, w, h)
    PdfStroke -> ()
    PdfFill -> ()
    PdfFillEvenOdd -> ()
    PdfFillStroke -> ()
    PdfFillStrokeEvenOdd -> ()
    PdfEndPath -> ()
    PdfClip -> ()
    PdfClipEvenOdd -> ()
    PdfSaveState -> ()
    PdfRestoreState -> ()
    PdfConcatMatrix matrix -> rnf matrix
    PdfLineWidth width -> rnf width
    PdfLineCap cap -> rnf cap
    PdfLineJoin join -> rnf join
    PdfMiterLimit limit -> rnf limit
    PdfDash dash phase -> rnf (dash, phase)
    PdfFillColorSpace space -> rnf space
    PdfFillProcessColor swatch -> rnf swatch
    PdfFillRgbColor color -> color `seq` ()
    PdfStrokeColorSpace space -> rnf space
    PdfStrokeProcessColor swatch -> rnf swatch
    PdfStrokeRgbColor color -> color `seq` ()
    PdfProcessShading geometry colors -> rnf (geometry, colors)
    PdfRgbShading geometry stops -> rnf geometry `seq` rnfStops stops
    PdfOverprint overprint -> rnf overprint

data PathPaint = PathPaint
  { -- | sRGB from 0 to 255
    ppFill :: !(Maybe Rgb8),
    ppFillRule :: !FillRule,
    ppStroke :: !(Maybe PathStroke)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance NFData PathPaint where
  rnf (PathPaint fill rule stroke) = maybe () (`seq` ()) fill `seq` rule `seq` rnf stroke

data PathStroke = PathStroke
  { psColor :: !Rgb8,
    psWidth :: !Rational,
    -- | written as J: 0 butt, 1 round, 2 square
    psCap :: !LineCap,
    -- | written as j: 0 miter, 1 round, 2 bevel
    psJoin :: !LineJoin,
    psMiterLimit :: !Rational,
    -- | empty for a solid line
    psDash :: ![Rational],
    psDashOffset :: !Rational
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance NFData PathStroke where
  rnf (PathStroke color width cap join limit dash offset) = color `seq` cap `seq` join `seq` rnf (width, limit, dash, offset)

data PathSeg
  = SegMove !(Rational, Rational)
  | SegLine !(Rational, Rational)
  | SegCurve !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | SegClose
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A number rounded to 1/65536.
fixed :: Rational -> B.Builder
fixed v = B.byteString (TE.encodeUtf8 (showRationalDigits 6 (round (v * 65536) % 65536)))

-- | A colour component from 0 to 255 as 0 to 1.
component :: Int -> Int -> B.Builder
component digits c = B.byteString (TE.encodeUtf8 (showRationalDigits digits (Color.sampleRatio c 255)))

{- | The content stream of a drawing: y turned upwards over its height,
then each item. Fill colours use @sc@ and stroke colours @SC@ in the
colour space GolemSRGB, which the resources must name.
-}
drawingContent :: Drawing -> ByteString
drawingContent = drawingContentWithPrecision 4 True

{- | Avoid an intermediate four-digit RGB rounding before process-colour conversion.
The ordinary writer retains its historical precision and byte output.
-}
drawingContentForRecoloring :: Drawing -> ByteString
drawingContentForRecoloring = drawingContentWithPrecision 12 False

drawingGradients :: Drawing -> Map Gradient Int
drawingGradients = gradientNames . concatMap gradients . drItems
  where
    gradients = \case
      DrawGradient _ geometry stops _ -> [Gradient geometry (RgbGradient stops)]
      DrawProcessGradient geometry colors _ -> [Gradient geometry colors]
      DrawProcessPath {} -> []
      DrawPath {} -> []
      DrawGroup _ _ inner -> concatMap gradients inner
      DrawPdfOps ops -> concatMap opGradients ops
    opGradients = \case
      PdfProcessShading geometry colors -> [Gradient geometry colors]
      PdfRgbShading geometry stops -> [Gradient geometry (RgbGradient stops)]
      _ -> []

{- | The colour spaces and the graphics states of plates a drawing uses
(root ADR 0792); nothing for a drawing in process colours without
overprint and for one on the screen.
-}
drawingPlates :: Drawing -> PlateUses
drawingPlates = foldMap item . drItems
  where
    item = \case
      DrawProcessPath fill stroke _ -> foldMap swatch fill <> foldMap (swatch . fst) stroke
      DrawGroup _ _ inner -> foldMap item inner
      DrawPdfOps ops -> foldMap op (withOverprints ops)
      DrawProcessGradient geometry colors _ -> gradientPlates (Gradient geometry colors)
      _ -> mempty
    swatch sw@(PrintSwatch _ _ overprint) = PlateUses [] (spaces sw) [overprint] []
    swatch _ = mempty
    op = \case
      PdfFillProcessColor sw -> PlateUses [] (spaces sw) [] []
      PdfStrokeProcessColor sw -> PlateUses [] (spaces sw) [] []
      PdfProcessShading geometry colors -> (gradientPlates (Gradient geometry colors)) {puStates = []}
      PdfOverprint overprint -> PlateUses [] [] [overprint] []
      _ -> mempty
    spaces sw = [map fst inks | inks@(_ : _) <- [swatchInks sw]]

-- | The swatches of an operator program in force, and the overprint written.
data ProgramColors = ProgramColors
  { pcFill :: !Swatch,
    pcStroke :: !Swatch,
    pcWritten :: !(Maybe Overprint)
  }

{- | The operators with the graphics state each painting operator needs put
before its path (root ADR 0792): between the first operator of a path and
the one that ends it the PDF allows no gs. @f@ paints with the state of
the fill swatch, @S@ with that of the stroke swatch, @B@ with the @op@ of
the one and the @OP@ of the other. Both share one OPM, which only a
process colour that overprints reads; when the two need different ones,
@B@ becomes @f@ and @S@ of the same path. @sh@ paints with the state of its
gradient (root ADR 0793).
A program without a swatch of plates or overprint is as it is.
-}
withOverprints :: [PdfOp] -> [PdfOp]
withOverprints ops
  | any prints ops = go (ProgramColors black black Nothing, []) ops
  | otherwise = ops
  where
    black = Swatch 0 0 0 100
    prints = \case
      PdfFillProcessColor PrintSwatch {} -> True
      PdfStrokeProcessColor PrintSwatch {} -> True
      PdfProcessShading _ PlateGradient {} -> True
      _ -> False
    go _ [] = []
    go state input@(op : rest)
      | constructs op,
        (path, end : rest') <- break endsPath input =
          let (colors, _) = foldl' after state path
              painted = paints colors path end
              (gs, before) = written state (take 1 (map fst painted))
              (gs', behind) = written (foldl' after before path) (drop 1 (map fst painted))
              again = [again' | (_, paint) <- drop 1 painted, again' <- gs' <> filter constructs path <> [paint]]
           in gs <> path <> maybe [end] (pure . snd) (listToMaybe painted) <> again <> go behind rest'
      | PdfProcessShading _ colors <- op = let (gs, state') = written state [fromMaybe knockout (gradientOverprint colors)] in gs <> (op : go state' rest)
      | otherwise = op : go (after state op) rest
    -- the state an operator needs, unless it is the one in force
    written state [] = ([], state)
    written state@(colors, stack) (overprint : _)
      | pcWritten colors == Just overprint = ([], state)
      | otherwise = ([PdfOverprint overprint], (colors {pcWritten = Just overprint}, stack))
    constructs = \case
      PdfMove _ -> True
      PdfLine _ -> True
      PdfCurve {} -> True
      PdfClose -> True
      PdfRect {} -> True
      _ -> False
    endsPath = (`elem` [PdfFill, PdfFillEvenOdd, PdfStroke, PdfFillStroke, PdfFillStrokeEvenOdd, PdfClip, PdfClipEvenOdd, PdfEndPath])
    after (colors, stack) = \case
      PdfSaveState -> (colors, colors : stack)
      PdfRestoreState | saved : outer <- stack -> (saved, outer)
      PdfFillProcessColor sw -> (colors {pcFill = sw}, stack)
      PdfStrokeProcessColor sw -> (colors {pcStroke = sw}, stack)
      -- the colour a colour space starts with does not overprint
      PdfFillColorSpace _ -> (colors {pcFill = black}, stack)
      PdfStrokeColorSpace _ -> (colors {pcStroke = black}, stack)
      _ -> (colors, stack)
    -- the painting operators the end of a path becomes, each with its state; none for a clip or n
    paints (ProgramColors fill stroke _) path op = case op of
      PdfFill -> [(swatchOverprint fill, op)]
      PdfFillEvenOdd -> [(swatchOverprint fill, op)]
      PdfStroke -> [(swatchOverprint stroke, op)]
      PdfFillStroke -> both PdfFill
      PdfFillStrokeEvenOdd -> both PdfFillEvenOdd
      _ -> []
      where
        Overprint _ fillOver fillMode = swatchOverprint fill
        Overprint strokeOver _ strokeMode = swatchOverprint stroke
        fillReads = fillOver && null (swatchInks fill)
        strokeReads = strokeOver && null (swatchInks stroke)
        both fillOnly
          | fillReads && strokeReads && fillMode /= strokeMode && not (any moves path) =
              [(swatchOverprint fill, fillOnly), (swatchOverprint stroke, PdfStroke)]
          | otherwise = [(Overprint strokeOver fillOver (if strokeReads && not fillReads then strokeMode else fillMode), op)]
    -- a path with these inside, which the PDF does not allow, cannot be written twice
    moves = \case
      PdfConcatMatrix {} -> True
      PdfSaveState -> True
      PdfRestoreState -> True
      _ -> False

drawingContentWithPrecision :: Int -> Bool -> Drawing -> ByteString
drawingContentWithPrecision digits straightCurves drawing@(Drawing (_, h) items _) =
  BL.toStrict (B.toLazyByteString ("1 0 0 -1 0 " <> fixed h <> " cm\n/GolemSRGB cs /GolemSRGB CS\n" <> mconcat (map item items)))
  where
    sp = B.char7 ' '
    nl = B.char7 '\n'
    names = drawingGradients drawing
    point (x, y) = fixed x <> sp <> fixed y
    name n = "/" <> B.byteString (TE.encodeUtf8 n)
    tints inks = mconcat [B.byteString (TE.encodeUtf8 (componentRatio t)) <> sp | (_, t) <- inks]
    spot inks = name (spotSpaceName (map fst inks))
    -- fill, or stroke, in a swatch: its colour operators inside a path of an Emet drawing
    fillWith sw = case swatchInks sw of
      [] -> process sw <> "k" <> nl
      inks -> spot inks <> " cs " <> tints inks <> "scn" <> nl
    strokeWith sw = case swatchInks sw of
      [] -> process sw <> "K "
      inks -> spot inks <> " CS " <> tints inks <> "SCN "
    overprints (Overprint stroke fill _) = stroke || fill
    state = \case
      PrintSwatch _ _ overprint -> name (overprintName overprint) <> " gs" <> nl
      _ -> mempty
    process sw = case sw of
      BlackTint t -> "0 0 0 " <> B.byteString (TE.encodeUtf8 (componentRatio t)) <> sp
      _ -> mconcat [fixed value <> sp | value <- processRatios sw]
    rgb c = let (r, g, b) = Color.rgb8Components c in component digits r <> sp <> component digits g <> sp <> component digits b
    item = \case
      DrawGroup m clip inner ->
        "q "
          <> mconcat [fixed v <> sp | v <- m]
          <> "cm"
          <> nl
          <> maybe mempty (\(x, y, w, hh) -> fixed x <> sp <> fixed y <> sp <> fixed w <> sp <> fixed hh <> " re W n" <> nl) clip
          <> mconcat (map item inner)
          <> "Q"
          <> nl
      DrawGradient rule geometry stops segs ->
        shadeClipped rule (\op -> mconcat (map seg segs) <> op <> nl) (Gradient geometry (RgbGradient stops)) (names Map.! Gradient geometry (RgbGradient stops))
      DrawProcessGradient geometry colors segs ->
        shadeClipped NonZero (\op -> mconcat (map seg segs) <> op <> nl) (Gradient geometry colors) (names Map.! Gradient geometry colors)
      -- each of the two paints with its own overprint (root ADR 0792)
      DrawProcessPath (Just fill) (Just stroke) segs
        | any (overprints . swatchOverprint) [fill, fst stroke] ->
            item (DrawProcessPath (Just fill) Nothing segs) <> item (DrawProcessPath Nothing (Just stroke) segs)
      DrawProcessPath fill stroke segs ->
        let paint = maybe mempty (\sw -> state sw <> fillWith sw) fill
            line = maybe mempty (\(sw, w) -> state sw <> strokeWith sw <> fixed w <> " w 0 J 0 j 4 M [] 0 d" <> nl) stroke
            op = case (fill, stroke) of
              (Just _, Just _) -> "B"
              (Just _, Nothing) -> "f"
              (Nothing, Just _) -> "S"
              (Nothing, Nothing) -> "n"
         in "q" <> nl <> paint <> line <> mconcat (map seg segs) <> op <> nl <> "Q" <> nl
      DrawPath p segs ->
        let fill = maybe mempty (\c -> rgb c <> " sc" <> nl) (ppFill p)
            stroke = case ppStroke p of
              Nothing -> mempty
              Just s ->
                rgb (psColor s)
                  <> " SC "
                  <> fixed (psWidth s)
                  <> " w "
                  <> B.intDec (capNumber (psCap s))
                  <> " J "
                  <> B.intDec (joinNumber (psJoin s))
                  <> " j "
                  <> fixed (psMiterLimit s)
                  <> " M ["
                  <> mconcat (zipWith (\i d -> (if i == (0 :: Int) then mempty else sp) <> fixed d) [0 ..] (psDash s))
                  <> "] "
                  <> fixed (psDashOffset s)
                  <> " d"
                  <> nl
            path = mconcat (map seg (strokeSegments p segs))
            op = case (ppFill p, ppStroke p) of
              (Just _, Just _) -> case ppFillRule p of NonZero -> "B"; EvenOdd -> "B*"
              (Just _, Nothing) -> case ppFillRule p of NonZero -> "f"; EvenOdd -> "f*"
              (Nothing, Just _) -> "S"
              (Nothing, Nothing) -> "n"
         in "q" <> nl <> fill <> stroke <> path <> op <> nl <> "Q" <> nl
      DrawPdfOps ops -> mconcat (map pdfOp (withOverprints ops))
    pdfOp = \case
      PdfMove p -> point p <> " m" <> nl
      PdfLine p -> point p <> " l" <> nl
      PdfCurve a b c -> point a <> sp <> point b <> sp <> point c <> " c" <> nl
      PdfClose -> "h" <> nl
      PdfRect x y w h' -> fixed x <> sp <> fixed y <> sp <> fixed w <> sp <> fixed h' <> " re" <> nl
      PdfStroke -> "S" <> nl
      PdfFill -> "f" <> nl
      PdfFillEvenOdd -> "f*" <> nl
      PdfFillStroke -> "B" <> nl
      PdfFillStrokeEvenOdd -> "B*" <> nl
      PdfEndPath -> "n" <> nl
      PdfClip -> "W n" <> nl
      PdfClipEvenOdd -> "W* n" <> nl
      PdfSaveState -> "q" <> nl
      PdfRestoreState -> "Q" <> nl
      PdfConcatMatrix m -> mconcat [fixed v <> sp | v <- m] <> "cm" <> nl
      PdfLineWidth w -> fixed w <> " w" <> nl
      PdfLineCap c -> B.intDec c <> " J" <> nl
      PdfLineJoin j -> B.intDec j <> " j" <> nl
      PdfMiterLimit m -> fixed m <> " M" <> nl
      PdfDash ds off ->
        "[" <> mconcat (zipWith (\i d -> (if i == (0 :: Int) then mempty else sp) <> fixed d) [0 ..] ds) <> "] " <> fixed off <> " d" <> nl
      PdfFillColorSpace cs -> "/" <> B.byteString (TE.encodeUtf8 cs) <> " cs" <> nl
      PdfFillProcessColor sw -> case swatchInks sw of
        [] -> "/DeviceCMYK cs " <> process sw <> "sc" <> nl
        _ -> fillWith sw
      PdfFillRgbColor c -> "/GolemSRGB cs " <> rgb c <> " sc" <> nl
      PdfStrokeColorSpace cs -> "/" <> B.byteString (TE.encodeUtf8 cs) <> " CS" <> nl
      PdfStrokeProcessColor sw -> case swatchInks sw of
        [] -> "/DeviceCMYK CS " <> process sw <> "SC" <> nl
        inks -> spot inks <> " CS " <> tints inks <> "SCN" <> nl
      PdfStrokeRgbColor c -> "/GolemSRGB CS " <> rgb c <> " SC" <> nl
      PdfProcessShading geometry colors ->
        "/Sh" <> B.intDec (names Map.! Gradient geometry colors) <> " sh" <> nl
      PdfRgbShading geometry stops ->
        "/Sh" <> B.intDec (names Map.! Gradient geometry (RgbGradient stops)) <> " sh" <> nl
      PdfOverprint overprint -> name (overprintName overprint) <> " gs" <> nl
    -- Preview can thicken an isolated horizontal or vertical line inside
    -- a native-size SVG Form. Collinear control points keep the same path,
    -- and fixed still writes both endpoints and the common axis as before.
    strokeSegments PathPaint {ppFill = Nothing, ppStroke = Just stroke} [SegMove start@(x0, y0), SegLine end@(x1, y1)]
      | straightCurves,
        psWidth stroke > 0,
        null (psDash stroke),
        start /= end,
        x0 == x1 || y0 == y1 =
          let at fraction = (x0 + fraction * (x1 - x0), y0 + fraction * (y1 - y0))
           in [SegMove start, SegCurve (at (1 / 4)) (at (3 / 4)) end]
    strokeSegments _ segs = segs
    seg = \case
      SegMove p -> point p <> " m" <> nl
      SegLine p -> point p <> " l" <> nl
      SegCurve a b c -> point a <> sp <> point b <> sp <> point c <> " c" <> nl
      SegClose -> "h" <> nl

-- | The number of J for a cap (ISO 32000-1 8.4.3.3).
capNumber :: LineCap -> Int
capNumber = \case
  ButtCap -> 0
  RoundCap -> 1
  SquareCap -> 2

-- | The number of j for a join (ISO 32000-1 8.4.3.4).
joinNumber :: LineJoin -> Int
joinNumber = \case
  MiterJoin -> 0
  RoundJoin -> 1
  BevelJoin -> 2

-- | Screen PDF uses the same sRGB conversion as the page's process marks.
screenDrawing :: Drawing -> Drawing
screenDrawing d = d {drItems = map screen (drItems d)}
  where
    rgb c = let (r, g, b) = Color.cmykPercentToRgb8 c in Color.rgb8Clamped r g b
    ink = rgb . alternateSwatch
    onScreen geometry colors = case screenGradient (Gradient geometry colors) of
      Gradient _ (RgbGradient stops) -> stops
      _ -> []
    screen = \case
      DrawProcessPath fill stroke segs ->
        DrawPath (PathPaint (ink <$> fill) NonZero ((\(sw, w) -> PathStroke (ink sw) w ButtCap MiterJoin 4 [] 0) <$> stroke)) segs
      DrawProcessGradient geometry colors segs -> DrawGradient NonZero geometry (onScreen geometry colors) segs
      DrawGroup matrix clip items -> DrawGroup matrix clip (map screen items)
      DrawPdfOps ops -> DrawPdfOps (map screenOp ops)
      item -> item
    screenOp = \case
      PdfFillProcessColor sw -> PdfFillRgbColor (ink sw)
      PdfStrokeProcessColor sw -> PdfStrokeRgbColor (ink sw)
      PdfProcessShading geometry colors -> PdfRgbShading geometry (onScreen geometry colors)
      op -> op
