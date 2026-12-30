{- | Where the operators of a content stream paint (root ADR 0838): the
matrix, the path, the clips, the line and the text state they set, and the
region a fill, a stroke, a text or an image covers, in sp from the origin of
the default user space.
-}
module Golem.Pdf.Canvas
  ( Canvas,
    newCanvas,
    setState,
    moved,
    clipped,
    Painting (..),
    painted,
    wholeClip,
    unitSquare,
    TypeFace (..),
    typeName,
    shown,
    numeral,
  )
where

import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (mapAccumL)
import Data.Maybe (catMaybes, fromMaybe, isNothing, mapMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..))
import Golem.Geometry.Painted
import Golem.Geometry.Polygon (RPoint)
import Golem.Pdf.Import (contentOperand)
import Golem.Pdf.Object

data Canvas = Canvas
  { cvMatrix :: !Affine,
    -- | what is not clipped away; the box of the page is not among them
    cvClips :: ![Shape],
    cvPage :: !Shape,
    -- | the subpaths of the path in sp, the last first, the points of each the last first
    cvPath :: ![Line],
    -- | the last point of the path in the user space, for the operator @v@
    cvAt :: !RPoint,
    -- | the rule of a W or W* that waits for the end of the path
    cvClipping :: !(Maybe FillRule),
    cvPen :: !Pen,
    cvType :: !TypeState
  }

data TypeState = TypeState
  { tyName :: !Text,
    tySize :: !Rational,
    tyScale :: !Rational,
    tyChar :: !Rational,
    tyWord :: !Rational,
    tyRise :: !Rational,
    tyLeading :: !Rational,
    tyMatrix :: !Affine,
    tyLine :: !Affine
  }

still :: Affine
still = Affine 1 0 0 1 0 0

-- | The state a page starts with, from its MediaBox in pt.
newCanvas :: [Rational] -> Canvas
newCanvas mediaBox =
  Canvas
    { cvMatrix = points,
      cvClips = [],
      cvPage = rectangle points (case mediaBox of [x0, y0, x1, y1] -> (x0, y0, x1, y1); _ -> (0, 0, 0, 0)),
      cvPath = [],
      cvAt = (0, 0),
      cvClipping = Nothing,
      cvPen = Pen 1 ButtCap MiterJoin 10 [] 0,
      cvType = TypeState "" 0 1 0 0 0 0 still still
    }
  where
    points = Affine 65536 0 0 65536 0 0

-- | A number as a content stream writes it.
numeral :: ByteString -> Maybe Rational
numeral raw = case BC.uncons raw of
  Just ('-', rest) -> negate <$> plain rest
  Just ('+', rest) -> plain rest
  _ -> plain raw
  where
    plain t
      | BS.length t > 60 = Nothing
      | otherwise =
          let (whole, rest) = BC.span digit t
              fraction = BS.drop 1 rest
           in if BC.all digit fraction && (BS.null rest || BC.head rest == '.') && not (BS.null whole && BS.null fraction)
                then Just (value (whole <> fraction) % 10 ^ BS.length fraction)
                else Nothing
    digit c = c >= '0' && c <= '9'
    value = maybe 0 fst . BC.readInteger

-- | A matrix [a b c d e f] put inside that of the canvas; other numbers change nothing.
moved :: [Rational] -> Canvas -> Canvas
moved = \case
  [a, b, c, d, e, f] -> \cv -> cv {cvMatrix = Affine a b c d e f `andThen` cvMatrix cv}
  _ -> id

-- | A clip to the box [x0 y0 x1 y1] of the user space.
clipped :: [Rational] -> Canvas -> Canvas
clipped = \case
  [x0, y0, x1, y1] -> \cv -> cv {cvClips = rectangle (cvMatrix cv) (x0, y0, x1, y1) : cvClips cv}
  _ -> id

rectangle :: Affine -> (Rational, Rational, Rational, Rational) -> Shape
rectangle matrix box = boxes [corners matrix box]

corners :: Affine -> (Rational, Rational, Rational, Rational) -> [RPoint]
corners matrix (x0, y0, x1, y1) = map (transform matrix) [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]

{- | The canvas after an operator that sets what a paint covers, and after
one that ends a path. The other operators leave it as it is.
-}
setState :: ByteString -> [ByteString] -> Canvas -> Canvas
setState op args cv = case (op, mapMaybe numeral args) of
  ("cm", m) -> moved m cv
  ("m", [x, y]) -> cv {cvPath = Line False [at (x, y)] : cvPath cv, cvAt = (x, y)}
  ("l", [x, y]) -> extended (x, y) [at (x, y)]
  ("c", [a, b, c, d, x, y]) -> curve (a, b) (c, d) (x, y)
  ("v", [c, d, x, y]) -> curve (cvAt cv) (c, d) (x, y)
  ("y", [a, b, x, y]) -> curve (a, b) (x, y) (x, y)
  ("h", _) -> closed
  ("re", [x, y, w, h]) -> cv {cvPath = Line True (reverse (corners (cvMatrix cv) (x, y, x + w, y + h))) : cvPath cv, cvAt = (x, y)}
  ("W", _) -> cv {cvClipping = Just NonZero}
  ("W*", _) -> cv {cvClipping = Just EvenOdd}
  ("w", [w]) -> pen (\p -> p {penWidth = w})
  ("J", [n]) -> pen (\p -> p {penCap = if n == 1 then RoundCap else if n == 2 then SquareCap else ButtCap})
  ("j", [n]) -> pen (\p -> p {penJoin = if n == 1 then RoundJoin else if n == 2 then BevelJoin else MiterJoin})
  ("M", [m]) -> pen (\p -> p {penMiter = m})
  ("d", _) | [dash, phase] <- args, Just (OArr ds) <- contentOperand dash -> pen (\p -> p {penDash = mapMaybe objNumber ds, penPhase = max 0 (fromMaybe 0 (numeral phase))})
  ("BT", _) -> typed (\t -> t {tyMatrix = still, tyLine = still})
  ("Tf", [size]) | name : _ <- args -> typed (\t -> t {tyName = TE.decodeUtf8Lenient (BS.drop 1 name), tySize = size})
  ("Tz", [z]) -> typed (\t -> t {tyScale = z / 100})
  ("Tc", [c]) -> typed (\t -> t {tyChar = c})
  ("Tw", [w]) -> typed (\t -> t {tyWord = w})
  ("Ts", [r]) -> typed (\t -> t {tyRise = r})
  ("TL", [l]) -> typed (\t -> t {tyLeading = l})
  ("Tm", [a, b, c, d, e, f]) -> typed (\t -> t {tyMatrix = Affine a b c d e f, tyLine = Affine a b c d e f})
  ("Td", [x, y]) -> typed (nextLine x y)
  ("TD", [x, y]) -> typed (nextLine x y . (\t -> t {tyLeading = negate y}))
  ("T*", _) -> typed ownLine
  ("'", _) -> typed ownLine
  ("\"", w : c : _) -> typed (ownLine . (\t -> t {tyWord = w, tyChar = c}))
  _
    | op `elem` ["f", "F", "f*", "S", "s", "B", "B*", "b", "b*", "n"] ->
        cv {cvPath = [], cvClipping = Nothing, cvClips = [filled rule (map linePoints (cvPath cv)) | Just rule <- [cvClipping cv]] <> cvClips cv}
    | otherwise -> cv
  where
    at = transform (cvMatrix cv)
    pen f = cv {cvPen = f (cvPen cv)}
    typed f = cv {cvType = f (cvType cv)}
    ownLine t = nextLine 0 (negate (tyLeading t)) t
    nextLine x y t = let m = Affine 1 0 0 1 x y `andThen` tyLine t in t {tyMatrix = m, tyLine = m}
    -- the points come in order and the path has the last first; after h a line starts where the closed one did
    extended end new = case cvPath cv of
      Line False ps : rest -> cv {cvPath = Line False (reverse new <> ps) : rest, cvAt = end}
      path@(Line True ps@(_ : _) : _) -> cv {cvPath = Line False (reverse new <> [last ps]) : path, cvAt = end}
      _ -> cv
    curve a b end = case cvPath cv of
      Line closedBefore ps@(p : _) : _ -> extended end (flatCurve (if closedBefore then last ps else p, at a, at b, at end))
      _ -> cv
    closed = case cvPath cv of
      Line _ ps : rest -> cv {cvPath = Line True ps : rest}
      [] -> cv

objNumber :: Obj -> Maybe Rational
objNumber = \case
  OInt n -> Just (fromInteger n)
  OReal t -> numeral (TE.encodeUtf8 t)
  _ -> Nothing

data Painting = Filling !FillRule | Stroking

-- | What a fill or a stroke of the path covers.
painted :: Painting -> Canvas -> Region
painted painting cv = region (path : cvClips cv)
  where
    path = case painting of
      Filling rule -> filled rule (map linePoints (cvPath cv))
      Stroking -> stroked (cvMatrix cv) (cvPen cv) [l {linePoints = reverse (linePoints l)} | l <- reverse (cvPath cv)]

-- | All that is not clipped away, as a shading paints.
wholeClip :: Canvas -> Region
wholeClip cv = region (cvPage cv : cvClips cv)

-- | The unit square, where an image is painted.
unitSquare :: Canvas -> Region
unitSquare cv = region (rectangle (cvMatrix cv) (0, 0, 1, 1) : cvClips cv)

{- | The glyphs of a font by their codes, in em: what a text covers of
each, from its origin on the baseline (nothing for one without ink), the
advance, and for vertical writing the advance downwards and the origin of
the vertical mode.
-}
data TypeFace = TypeFace
  { tfWide :: !Bool,
    tfBox :: Int -> Maybe (Rational, Rational, Rational, Rational),
    tfAdvance :: Int -> Rational,
    tfVertical :: !(Maybe (Int -> (Rational, (Rational, Rational))))
  }

-- | The name of the font resource of the text.
typeName :: Canvas -> Text
typeName = tyName . cvType

{- | What a text covers, the box of each glyph, filled and stroked, and the
canvas after it. A stroke is wider by half the line on each side.
-}
shown :: TypeFace -> ByteString -> [ByteString] -> Canvas -> ((Region, Region), Canvas)
shown face op args cv = ((covered 0, covered (penWidth (cvPen cv) / 2)), cv {cvType = ty {tyMatrix = end}})
  where
    ty = cvType cv
    texts = case (op, mapMaybe contentOperand args) of
      ("TJ", [OArr xs]) -> xs
      (_, xs) -> drop (length xs - 1) xs
    (end, glyphs) = mapAccumL glyph (tyMatrix ty) (concatMap codes texts)
    codes = \case
      OStr s -> map Right (split s)
      OHex s -> map Right (split s)
      o -> [Left n | Just n <- [objNumber o]]
    split s
      | tfWide face = [fromIntegral a `shiftL` 8 .|. fromIntegral b | (a, b) <- pairs (BS.unpack s)]
      | otherwise = map fromIntegral (BS.unpack s)
    pairs = \case
      a : b : rest -> (a, b) : pairs rest
      _ -> []
    glyph m = \case
      Left n -> let back = negate n / 1000 * tySize ty in (after m back, Nothing)
      Right code ->
        let spacing = tyChar ty + (if code == 32 && not (tfWide face) then tyWord ty else 0)
            (step, (vx, vy)) = case tfVertical face of
              Nothing -> (tfAdvance face code, (0, 0))
              Just vertical -> vertical code
            place (x, y) = transform m ((x - vx) * tySize ty * tyScale ty, (y - vy) * tySize ty + tyRise ty)
            box = [boxAround (map place [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]) | Just (x0, y0, x1, y1) <- [tfBox face code]]
         in (after m (step * tySize ty + spacing), Just box)
    after m step = (if isNothing (tfVertical face) then Affine 1 0 0 1 (step * tyScale ty) 0 else Affine 1 0 0 1 0 step) `andThen` m
    boxAround ps = (minimum (map fst ps), minimum (map snd ps), maximum (map fst ps), maximum (map snd ps))
    covered wider = region (boxes [corners (cvMatrix cv) (x0 - wider, y0 - wider, x1 + wider, y1 + wider) | (x0, y0, x1, y1) <- concat (catMaybes glyphs)] : cvClips cv)
