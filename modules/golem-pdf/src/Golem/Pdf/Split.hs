{- | A document parted by its plates of finishing (root ADR 0840): the PDF for
print without them, and the PDF of one of them in the black of DeviceCMYK.
Both keep every matrix, clip and shape of the document and leave out what
paints other plates.

The parts are right only for a document whose plates of finishing overprint,
are opaque and lie on the print, and whose images and shadings are not on a
plate of finishing and another colorant: the caller refuses the others.
-}
module Golem.Pdf.Split
  ( Repaint (..),
    withoutPlates,
    onePlate,
  )
where

import Data.ByteString qualified as BS
import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe, maybeToList)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Pdf.Drawing
import Golem.Pdf.Gradient
import Golem.Pdf.Image (ColorSpace (..), ImageData (..))
import Golem.Pdf.Import (FormContent (..), ImportedPage (..))
import Golem.Pdf.Rect (Rect)
import Golem.Pdf.Structure (StructElem (..))
import Golem.Pdf.Swatch
import Golem.Pdf.Writer
import Golem.Pdf.X4 (PdfX (..))

-- | How a page of a PDF figure that a swatch of plates paints is put on another swatch, or why it cannot be.
newtype Repaint = Repaint (Swatch -> ImportedPage -> Either Text ImportedPage)

-- | What a part keeps of the paints of a document, and in which colour.
data Part = Part
  { paSwatch :: Swatch -> Maybe Swatch,
    paGradient :: GradientColors -> Maybe GradientColors,
    paImage :: ImageData -> Maybe ImageData,
    paInks :: [SpotInk] -> [SpotInk],
    -- | whether it keeps the paints that no swatch of plates colours
    paPlain :: !Bool,
    paMarks :: [Rect] -> Mark
  }

-- | The document without plates: what the other colorants of the same swatches paint stays, on the colorants left.
withoutPlates :: Repaint -> Set Text -> Document -> Either Text Document
withoutPlates repaint plates = partOf repaint part
  where
    gone (SpotInk name _) = Set.member name plates
    part =
      Part
        { paSwatch = \case
            PrintSwatch alternate inks overprint
              | any (gone . fst) inks -> case filter (not . gone . fst) inks of
                  [] -> Nothing
                  left -> Just (PrintSwatch alternate left overprint)
            sw -> Just sw,
          paGradient = \case
            PlateGradient _ inks _ | any gone inks -> Nothing
            colors -> Just colors,
          paImage = \img -> case imgColor img of
            CsInks inks _ | any gone inks -> Nothing
            _ -> Just img,
          paInks = filter (not . gone),
          paPlain = True,
          paMarks = RegistrationRules
        }

{- | The pages given, from 1, with one plate alone: a tint of the plate is
that tint of the black of DeviceCMYK, 0 too, which takes away what is under
it, and the crop marks are in black. It has no links, no outline and no
structure; what it shows is an artifact.
-}
onePlate :: Repaint -> Text -> [Int] -> Document -> Either Text Document
onePlate repaint plate pages doc = partOf repaint part bare
  where
    bare =
      doc
        { docPages = [p {pageContent = map untagged (pageContent p), pageAnnots = []} | n <- pages, p <- take 1 (drop (n - 1) (docPages doc))],
          docPdfX = (\px -> px {pxPdfA = Nothing}) <$> docPdfX doc,
          docPdfUa = Nothing,
          docStructure = (docStructure doc) {seKids = []},
          docPageLabels = [],
          docOutline = []
        }
    untagged = \case
      Tagged _ ms -> Artifact Layout ms
      Moved move cs -> Moved move (map untagged cs)
      artifact -> artifact
    is (SpotInk name _) = name == plate
    part =
      Part
        { paSwatch = \sw -> case [t | (ink, t) <- swatchInks sw, is ink] of
            t : _ -> Just (BlackTint t)
            [] -> Nothing,
          paGradient = \case
            PlateGradient _ inks stops
              | any is inks ->
                  Just (PlateGradient knockout processInks [(at, (0, 0, 0, round (t * 100)), [0, 0, 0, t]) | (at, _, tints) <- stops, t <- take 1 [t' | (ink, t') <- zip inks tints, is ink]])
            _ -> Nothing,
          paImage = \img -> case imgColor img of
            CsInks inks _ | any is inks -> Just (blackImage (length (takeWhile (not . is) inks)) (length inks) img)
            _ -> Nothing,
          paInks = const [],
          paPlain = False,
          paMarks = \rects -> Saved [SetColor (BlackTint 65535), EdgeRules rects]
        }

-- | One channel of raw samples of 8 or 16 bits as the black of DeviceCMYK.
blackImage :: Int -> Int -> ImageData -> ImageData
blackImage channel channels img = img {imgColor = CsCmyk, imgData = samples, imgAlpha = Nothing}
  where
    width = max 1 (imgBits img `div` 8)
    pixels = BS.length (imgData img) `div` (channels * width)
    samples = fst (BS.unfoldrN (pixels * 4 * width) (\i -> Just (sampleAt i, i + 1)) 0)
    sampleAt i =
      let (pixel, rest) = i `divMod` (4 * width)
          byte = rest - 3 * width
       in if byte < 0 then 0 else BS.index (imgData img) ((pixel * channels + channel) * width + byte)

partOf :: Repaint -> Part -> Document -> Either Text Document
partOf (Repaint repaint) part doc = do
  forms <- Map.mapMaybe id <$> traverse form (docForms doc)
  let images = Map.mapMaybe (paImage part) (docImages doc)
      keep = Kept part (Map.keysSet forms) (Map.keysSet images)
  pure
    doc
      { docPages = [p {pageContent = snd (mapAccumL (keptContent keep) (paPlain part) (pageContent p))} | p <- docPages doc],
        docForms = forms,
        docImages = images
      }
  where
    form = \case
      DrawnForm drawing -> pure (DrawnForm <$> keptDrawing part drawing)
      ImportedForm page -> case ipBeforePlates page of
        Nothing -> pure (if paPlain part then Just (ImportedForm page) else Nothing)
        Just (before, swatch) -> case paSwatch part swatch of
          Nothing -> pure Nothing
          Just swatch'
            | swatch' == swatch -> pure (Just (ImportedForm page))
            | otherwise -> Just . ImportedForm <$> repaint swatch' before

data Kept = Kept Part (Set FormRef) (Set ImageRef)

-- | The state is whether the colour in force is kept: the pieces of a page hand it on, as the stream does.
keptContent :: Kept -> Bool -> Content -> (Bool, Content)
keptContent keep shown = \case
  Tagged leaf ms -> Tagged leaf <$> keptMarks keep shown ms
  Artifact kind ms -> Artifact kind <$> keptMarks keep shown ms
  Moved move cs -> (shown, Moved move (snd (mapAccumL (keptContent keep) shown cs)))

keptMarks :: Kept -> Bool -> [Mark] -> (Bool, [Mark])
keptMarks keep shown ms = concat <$> mapAccumL (keptMark keep) shown ms

keptMark :: Kept -> Bool -> Mark -> (Bool, [Mark])
keptMark keep@(Kept part forms images) shown mark = case mark of
  SetColor sw -> case paSwatch part sw of
    Just sw' -> (True, [SetColor sw'])
    -- the overprint of the colour left out stays in force for a process colour that sets none
    Nothing -> (False, [SetColor (PrintSwatch (0, 0, 0, 0) [] (swatchOverprint sw)) | paPlain part])
  SetRgbColor {} -> (paPlain part, [mark | paPlain part])
  DeclaredPlates inks -> (shown, [DeclaredPlates (paInks part inks)])
  SetOpacity _ -> (shown, [mark | paPlain part])
  GradientPath rule path (Gradient geometry colors) -> (shown, [GradientPath rule path (Gradient geometry colors') | Just colors' <- [paGradient part colors]])
  Image ref _ -> (shown, [mark | imageKept ref])
  Form ref _ -> (shown, [mark | Set.member ref forms])
  RegistrationRules rects -> (shown, [paMarks part rects])
  -- q and Q give the colour back
  Saved ms -> within Saved ms
  Clipped rect ms -> within (Clipped rect) ms
  ClippedPath path ms -> within (ClippedPath path) ms
  Translated x y ms -> within (Translated x y) ms
  Turned turn rect ms -> within (Turned turn rect) ms
  ActualText t ms -> around (ActualText t) ms
  ConcealableGlyphs rect uses ms -> around (ConcealableGlyphs rect uses) ms
  PendingText clusters ms -> around (PendingText clusters) ms
  ColourGlyphBox rect uses ms -> around (ColourGlyphBox rect uses) ms
  OutlineCluster d r t ms -> around (OutlineCluster d r t) ms
  PdfKitFormula d r t ms -> around (PdfKitFormula d r t) ms
  PdfKitCarrier {} -> (shown, [mark | paPlain part])
  GlyphSlice {} -> painted
  GlyphRun {} -> painted
  ScaledGlyphRun {} -> painted
  RotatedGlyphRun {} -> painted
  StyledGlyphRun {} -> painted
  TransformedGlyphRun {} -> painted
  Rule _ -> painted
  Disc {} -> painted
  FilledPath {} -> painted
  StrokedPath {} -> painted
  EdgeRules _ -> painted
  where
    painted = (shown, [mark | shown])
    imageKept ref = case ref of
      GlyphImageRef {} -> paPlain part
      ImageRef _ -> Set.member ref images
    within wrap ms = let (_, kept) = keptMarks keep shown ms in (shown, [wrap kept | any paints kept])
    -- what has nothing left to paint keeps no text, only the colours it hands on
    around wrap ms = let (shown', kept) = keptMarks keep shown ms in (shown', if any paints kept then [wrap kept] else kept)

-- | Whether a mark that is kept draws anything.
paints :: Mark -> Bool
paints = \case
  SetColor _ -> False
  SetRgbColor {} -> False
  SetOpacity _ -> False
  DeclaredPlates _ -> False
  PdfKitCarrier {} -> False
  _ -> True

-- | The drawing of a Form XObject; nothing when none of its paints is kept.
keptDrawing :: Part -> Drawing -> Maybe Drawing
keptDrawing part drawing = case mapMaybe item (drItems drawing) of
  [] -> Nothing
  items -> Just drawing {drItems = items}
  where
    plain x = if paPlain part then Just x else Nothing
    item it = case it of
      DrawPath {} -> plain it
      DrawGradient {} -> plain it
      DrawProcessPath fill stroke segs ->
        let fill' = fill >>= paSwatch part
            stroke' = stroke >>= \(sw, w) -> (,w) <$> paSwatch part sw
         in case (fill', stroke') of
              (Nothing, Nothing) -> Nothing
              _ -> Just (DrawProcessPath fill' stroke' segs)
      DrawProcessGradient geometry colors segs -> (\colors' -> DrawProcessGradient geometry colors' segs) <$> paGradient part colors
      DrawGroup matrix clip inner -> case mapMaybe item inner of
        [] -> Nothing
        kept -> Just (DrawGroup matrix clip kept)
      DrawPdfOps ops ->
        let kept = keptOps part ops
         in if any draws kept then Just (DrawPdfOps kept) else Nothing
    draws = \case
      PdfProcessShading {} -> True
      PdfRgbShading {} -> True
      op -> op `elem` [PdfFill, PdfFillEvenOdd, PdfStroke, PdfFillStroke, PdfFillStrokeEvenOdd]

-- | An operator program with the paints that are kept; a path whose paint is not kept ends without one.
keptOps :: Part -> [PdfOp] -> [PdfOp]
keptOps part = concat . snd . mapAccumL step ((plain, plain), [])
  where
    plain = paPlain part
    step state@(now@(fill, stroke), stack) op = case op of
      PdfSaveState -> ((now, now : stack), [op])
      PdfRestoreState -> case stack of
        outer : rest -> ((outer, rest), [op])
        [] -> (state, [op])
      PdfFillColorSpace _ -> (((plain, stroke), stack), [op | plain])
      PdfStrokeColorSpace _ -> (((fill, plain), stack), [op | plain])
      PdfFillRgbColor _ -> (((plain, stroke), stack), [op | plain])
      PdfStrokeRgbColor _ -> (((fill, plain), stack), [op | plain])
      PdfFillProcessColor sw -> let sw' = paSwatch part sw in (((isJust sw', stroke), stack), map PdfFillProcessColor (maybeToList sw'))
      PdfStrokeProcessColor sw -> let sw' = paSwatch part sw in (((fill, isJust sw'), stack), map PdfStrokeProcessColor (maybeToList sw'))
      PdfFill -> (state, [if fill then op else PdfEndPath])
      PdfFillEvenOdd -> (state, [if fill then op else PdfEndPath])
      PdfStroke -> (state, [if stroke then op else PdfEndPath])
      PdfFillStroke -> (state, [both NonZero now])
      PdfFillStrokeEvenOdd -> (state, [both EvenOdd now])
      PdfProcessShading geometry colors -> (state, [PdfProcessShading geometry colors' | Just colors' <- [paGradient part colors]])
      PdfRgbShading {} -> (state, [op | plain])
      _ -> (state, [op])
    both rule = \case
      (True, True) -> case rule of NonZero -> PdfFillStroke; EvenOdd -> PdfFillStrokeEvenOdd
      (True, False) -> case rule of NonZero -> PdfFill; EvenOdd -> PdfFillEvenOdd
      (False, True) -> PdfStroke
      (False, False) -> PdfEndPath
