{- | The registration colour of a PDF read from its bytes (golem-pdf ADR
0007, root ADR 0495 I3): for each page, its BleedBox and the rectangles
filled in a Separation /All colour space, in page coordinates. The tests
check the crop marks in the PDF the product writes with it, in place of a
check over the page content in golem-pdf.
-}
module RegistrationReader
  ( PtRect (..),
    pdfRegistration,
    checkRegistration,
  )
where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio ((%))
import StructureReader (PdfValue (..), pdfIndirect, pdfTokens, pdfValue)

-- | A rectangle by its lower left and upper right corners, in pt.
data PtRect = PtRect !Rational !Rational !Rational !Rational
  deriving stock (Eq, Show)

-- | A transformation matrix [a b c d e f] of PDF.
type Matrix = (Rational, Rational, Rational, Rational, Rational, Rational)

identity :: Matrix
identity = (1, 0, 0, 1, 0, 0)

-- | @m1 `times` m2@: m1 first, then m2 (the new CTM of cm is M × CTM).
times :: Matrix -> Matrix -> Matrix
times (a, b, c, d, e, f) (a', b', c', d', e', f') =
  (a * a' + b * c', a * b' + b * d', c * a' + d * c', c * b' + d * d', e * a' + f * c' + e', e * b' + f * d' + f')

-- | The rectangle x y w h of re, through a matrix, as its bounding box.
transformed :: Matrix -> (Rational, Rational, Rational, Rational) -> PtRect
transformed (a, b, c, d, e, f) (x, y, w, h) =
  let pts = [(a * px + c * py + e, b * px + d * py + f) | px <- [x, x + w], py <- [y, y + h]]
      xs = map fst pts
      ys = map snd pts
   in PtRect (minimum xs) (minimum ys) (maximum xs) (maximum ys)

-- | A PDF number as an exact rational.
number :: BS.ByteString -> Maybe Rational
number tok = case BC.uncons tok of
  Just ('-', r) -> negate <$> unsigned r
  Just ('+', r) -> unsigned r
  _ -> unsigned tok
  where
    unsigned t =
      let (i, rest) = BC.span (`elem` ['0' .. '9']) t
       in case BC.uncons rest of
            Nothing | not (BS.null i) -> Just (digits i % 1)
            Just ('.', frac)
              | BC.all (`elem` ['0' .. '9']) frac,
                not (BS.null i && BS.null frac) ->
                  Just ((digits i * 10 ^ BS.length frac + digits frac) % (10 ^ BS.length frac))
            _ -> Nothing
    digits t = if BS.null t then 0 else maybe 0 fst (BC.readInteger t)

{- | For each page of a PDF, in the order of /Kids: its BleedBox, and the
rectangles its content stream fills while the fill colour space is a
Separation /All of its resources, in page coordinates (the moves and turns
of cm added, q and Q saving and restoring them with the colour space).
-}
pdfRegistration :: BS.ByteString -> [(PtRect, [PtRect])]
pdfRegistration pdf = map pageOf pages
  where
    objs = pdfIndirect pdf
    value n = maybe (PdfAtom "null") fst (Map.lookup n objs)
    deref = \case
      PdfRef n -> value n
      v -> v
    get k = \case
      PdfDict kvs -> deref <$> lookup k kvs
      _ -> Nothing
    trailerRoot = case pdfValue (pdfTokens (snd (BS.breakSubstring "<<" (snd (BS.breakSubstring "trailer" pdf))))) of
      Just (PdfDict kvs, _) | Just (PdfRef n) <- lookup "/Root" kvs -> n
      _ -> 1
    pages = case get "/Kids" =<< get "/Pages" (value trailerRoot) of
      Just (PdfArray ks) -> map deref ks
      _ -> []
    pageOf p =
      let box = case get "/BleedBox" p of
            Just (PdfArray [PdfAtom x0, PdfAtom y0, PdfAtom x1, PdfAtom y1])
              | Just [x0', y0', x1', y1'] <- mapM number [x0, y0, x1, y1] -> PtRect x0' y0' x1' y1'
            _ -> PtRect 0 0 0 0
          spaces = case get "/ColorSpace" =<< get "/Resources" p of
            Just (PdfDict kvs) -> [k | (k, v) <- kvs, PdfArray (PdfAtom "/Separation" : PdfAtom "/All" : _) <- [deref v]]
            _ -> []
          stream = case p of
            PdfDict kvs | Just (PdfRef n) <- lookup "/Contents" kvs -> fromMaybe "" (snd =<< Map.lookup n objs)
            _ -> ""
       in (box, filled spaces (pdfTokens stream))

{- | The rectangles filled in one of the given colour spaces, read from the
tokens of a content stream.
-}
filled :: [BS.ByteString] -> [BS.ByteString] -> [PtRect]
filled spaces = go (identity, "") [] [] []
  where
    -- the graphics state (CTM, fill colour space), the saved states, the operands, the path
    go st@(ctm, cs) saved operands path = \case
      [] -> []
      t : rest -> case t of
        "q" -> go st (st : saved) [] path rest
        "Q" -> case saved of
          s : ss -> go s ss [] path rest
          [] -> go st [] [] path rest
        "cm"
          | Just [a, b, c, d, e, f] <- mapM number (reverse (take 6 operands)) ->
              go ((a, b, c, d, e, f) `times` ctm, cs) saved [] path rest
        "cs" | n : _ <- operands -> go (ctm, n) saved [] path rest
        _
          | t `elem` ["g", "rg", "k"] -> go (ctm, "") saved [] path rest
          | t == "re", Just [x, y, w, h] <- mapM number (reverse (take 4 operands)) -> go st saved [] (transformed ctm (x, y, w, h) : path) rest
          | t `elem` ["f", "F", "f*", "B", "B*", "b", "b*"] ->
              [r | cs `elem` spaces, r <- reverse path] <> go st saved [] [] rest
          | t `elem` ["n", "S", "s"] -> go st saved [] [] rest
          | isOperator t -> go st saved [] path rest
          | otherwise -> go st saved (t : operands) path rest
    isOperator t = case BC.uncons t of
      Just (c, _) -> (c `elem` ['a' .. 'z'] || c `elem` ['A' .. 'Z'] || c == '\'' || c == '"') && t /= "true" && t /= "false" && t /= "null"
      Nothing -> False

{- | The numbers (from 1) of the pages whose registration colour meets the
interior of their BleedBox; empty when the colour stays in the marks
(golem-pdf ADR 0007).
-}
checkRegistration :: BS.ByteString -> [Int]
checkRegistration pdf = [n | (n, (box, rs)) <- zip [1 ..] (pdfRegistration pdf), any (overlaps box) rs]
  where
    overlaps (PtRect x0 y0 x1 y1) (PtRect x0' y0' x1' y1') = x0 < x1' && x0' < x1 && y0 < y1' && y0' < y1
