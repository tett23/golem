{- | What a PDF paints with, read from its objects before they are written
(docs/adr ADR 0232): every fill and stroke of the content streams of its
pages with the colour space and the colour at that time, the fonts it does
not embed, and the spot colorants of its colour spaces. golem preflight
reads them for G09019 to G09021, the tests of golem-driver for the plates
Golem draws on. The images a page paints with their colour spaces, and
what is transparent in a page and in the Form XObjects it calls, are read
the same way for G09107 and G09109 (root ADR 0644), and so are the plates
that get ink, for G08162 and G09117 (root ADR 0837), and the region of each
paint with its overprint and transparency, for the plates of finishing
(root ADR 0838).
-}
module Golem.Pdf.Paint
  ( Paint (..),
    PaintSource (..),
    PaintSpace (..),
    paintsOf,
    operatorCount,
    PageImage (..),
    pageImagesOf,
    Transparency (..),
    TransparencyKind (..),
    transparenciesOf,
    unembeddedFonts,
    spotColorants,
    paintedPlates,
    PaintArea (..),
    paintAreas,
  )
where

import Control.Applicative ((<|>))
import Data.Array (Array, bounds, listArray, (!))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Geometry (FillRule (..))
import Golem.Geometry.Painted (Region)
import Golem.Pdf.Canvas
import Golem.Pdf.Image (inflateUpTo)
import Golem.Pdf.Import (contentOperations, inlineImageParts, unescapeName)
import Golem.Pdf.Object

-- | Where a paint is: the content stream of a page, or a Form XObject called from it by @Do@.
data PaintSource
  = PageContent
  | -- | the names of the XObject resources, from the one the page calls
    FormXObject ![Text]
  deriving stock (Eq, Ord, Show)

-- | The colour space of a paint.
data PaintSpace
  = PsDeviceGray
  | PsDeviceRgb
  | PsDeviceCmyk
  | -- | ICCBased with its number of components; CalGray is one, CalRGB three
    PsIccBased !Int
  | PsLab
  | -- | Separation and its colorant
    PsSeparation !Text
  | -- | DeviceN and its colorants
    PsDeviceN ![Text]
  | PsPattern
  | PsIndexed
  | -- | a colour space the reading does not know, or a resource not found, by its name
    PsUnknown !Text
  deriving stock (Eq, Ord, Show)

-- | A fill or a stroke (docs/adr ADR 0232).
data Paint = Paint
  { -- | the page of the PDF, from 1
    paPage :: !Int,
    -- | the operator that paints: f, f*, B, B*, b, b*, S, s, Tj, TJ, ', ", sh
    paOperator :: !Text,
    paSource :: !PaintSource,
    paSpace :: !PaintSpace,
    -- | the components of the colour, as the stream writes them
    paComponents :: ![Text]
  }
  deriving stock (Eq, Show)

{- | An image a content stream paints with @Do@ (root ADR 0644): its page,
where it is painted from, the name of its XObject resource and its colour
space, that of the base for an Indexed image. An image mask has no colour
space of its own and is not one.
-}
data PageImage = PageImage
  { pimPage :: !Int,
    pimSource :: !PaintSource,
    pimName :: !Text,
    pimSpace :: !PaintSpace
  }
  deriving stock (Eq, Show)

-- | What is transparent (root ADR 0644).
data TransparencyKind
  = -- | an image with a soft mask, by the name of its XObject resource
    SoftMaskImage !Text
  | -- | a graphics state with a soft mask, by the name of its resource
    SoftMaskState !Text
  | -- | a graphics state with @ca@ or @CA@ below 1: its name, the key and the value
    ConstantAlpha !Text !Text !Rational
  | -- | a graphics state with a blend mode other than Normal (or Compatible): its name and the mode
    BlendMode !Text !Text
  deriving stock (Eq, Show)

-- | Something transparent, on a page, painted from its content stream or a Form XObject (root ADR 0644).
data Transparency = Transparency
  { trPage :: !Int,
    trSource :: !PaintSource,
    trKind :: !TransparencyKind
  }
  deriving stock (Eq, Show)

{- | A fill, a stroke, a text, a shading or an image with where it paints
(root ADR 0838). The fields are lazy: the region is worked out only when it
is compared.
-}
data PaintArea = PaintArea
  { -- | the page of the PDF, from 1
    parPage :: !Int,
    -- | the colorants of its Separation or DeviceN; nothing for another colour space
    parColorants :: Maybe [Text],
    -- | those with an amount that is not 0
    parInked :: [Text],
    -- | those with an amount between none and all of it, somewhere in the paint (root ADR 0840)
    parPartial :: [Text],
    -- | an image or a shading, whose colour is not one of the operators (root ADR 0840)
    parSampled :: Bool,
    -- | the overprint of its operator: @OP@ for a stroke, else @op@
    parOverprint :: Bool,
    -- | an opacity below 1, a soft mask or a blend mode other than Normal
    parTransparent :: Bool,
    -- | in sp, from the origin of the default user space
    parRegion :: Region
  }
  deriving stock (Eq, Show)

-- | What the reading of the content streams finds, in the order painted.
data Event = EvPaint !Paint | EvImage !PageImage | EvTransparency !Transparency | EvPlates ![(Text, Amount)] | EvArea !PaintArea

-- | How much of a plate a paint has, when it has some: all of it everywhere it has any, or a part.
data Amount = Whole | Part
  deriving stock (Eq, Show)

-- ------------------------------------------------------------------ objects

newtype Objs = Objs (Array Int Obj)

objsOf :: PdfObjects -> Objs
objsOf (PdfObjects _ os _) = Objs (listArray (1, length os) os)

deref :: Objs -> Obj -> Obj
deref (Objs a) = \case
  ORef n | let (lo, hi) = bounds a, n >= lo, n <= hi -> a ! n
  o -> o

dictOf :: Obj -> [(Text, Obj)]
dictOf = \case
  ODict kvs -> kvs
  OStream kvs _ -> kvs
  _ -> []

look :: Objs -> Text -> Obj -> Maybe Obj
look os k o = deref os <$> lookup k (dictOf o)

-- | A name of a PDF as Text: its escapes undone, UTF-8 where it is.
readableName :: Text -> Text
readableName = TE.decodeUtf8Lenient . unescapeName . TE.encodeUtf8

-- | The most bytes a content stream is inflated to.
maxContentBytes :: Int
maxContentBytes = 256 * 1024 * 1024

-- | How deep Form XObjects are followed inside each other.
maxFormDepth :: Int
maxFormDepth = 16

-- | The data of a stream, inflated when it is Flate; nothing for other filters.
streamData :: Objs -> Obj -> Maybe ByteString
streamData os = \case
  OStream kvs b -> case deref os <$> lookup "Filter" kvs of
    Nothing -> Just b
    Just (OName "FlateDecode") -> either (const Nothing) Just (inflateUpTo maxContentBytes b)
    Just (OArr [f]) | deref os f == OName "FlateDecode" -> either (const Nothing) Just (inflateUpTo maxContentBytes b)
    Just (OArr []) -> Just b
    _ -> Nothing
  _ -> Nothing

-- | The pages, in the order of the objects (as 'Golem.Pdf.X4.verify' numbers them).
pagesOf :: PdfObjects -> [Obj]
pagesOf (PdfObjects _ os _) = [o | o <- os, lookup "Type" (dictOf o) == Just (OName "Page")]

-- | How many operators the content streams of the pages have, those of their Form XObjects left out (root ADR 0831).
operatorCount :: PdfObjects -> Int
operatorCount pdf = sum [maybe 0 length (contentOperations (pageContent os p)) | p <- pagesOf pdf]
  where
    os = objsOf pdf

-- | The resources of a page, inherited from the page tree when it has none.
pageResources :: Objs -> Obj -> Obj
pageResources os = go (0 :: Int)
  where
    go d p = case look os "Resources" p of
      Just r -> r
      Nothing | d < 64, Just parent <- look os "Parent" p -> go (d + 1) parent
      Nothing -> ODict []

-- | The content of a page: its stream, or its array of streams joined by white space.
pageContent :: Objs -> Obj -> ByteString
pageContent os p = case look os "Contents" p of
  Just (OArr xs) -> BS.intercalate "\n" (mapMaybe (streamData os . deref os) xs)
  Just s -> fromMaybe "" (streamData os s)
  Nothing -> ""

-- ------------------------------------------------------------------ colour spaces

-- | A colour space and the colour it starts with after cs or CS.
spaceOf :: Objs -> Obj -> Obj -> (PaintSpace, [Text])
spaceOf os res nameObj = case nameObj of
  OName "DeviceGray" -> (PsDeviceGray, ["0"])
  OName "DeviceRGB" -> (PsDeviceRgb, ["0", "0", "0"])
  OName "DeviceCMYK" -> (PsDeviceCmyk, ["0", "0", "0", "1"])
  OName "Pattern" -> (PsPattern, [])
  OName n -> maybe (PsUnknown n, []) family (look os "ColorSpace" res >>= look os n)
  o -> family o
  where
    family o = case deref os o of
      OName "DeviceGray" -> (PsDeviceGray, ["0"])
      OName "DeviceRGB" -> (PsDeviceRgb, ["0", "0", "0"])
      OName "DeviceCMYK" -> (PsDeviceCmyk, ["0", "0", "0", "1"])
      OName "Pattern" -> (PsPattern, [])
      OArr (f : rest) -> case (deref os f, map (deref os) rest) of
        (OName "ICCBased", s : _) ->
          let n = case look os "N" s of
                Just (OInt k) -> fromInteger k
                _ -> 0
           in (PsIccBased n, replicate n "0")
        (OName "CalGray", _) -> (PsIccBased 1, ["0"])
        (OName "CalRGB", _) -> (PsIccBased 3, ["0", "0", "0"])
        (OName "Lab", _) -> (PsLab, ["0", "0", "0"])
        (OName "Separation", OName c : _) -> (PsSeparation (readableName c), ["1"])
        (OName "DeviceN", OArr cs : _) ->
          let names = [readableName c | OName c <- map (deref os) cs]
           in (PsDeviceN names, map (const "1") names)
        (OName "Indexed", _) -> (PsIndexed, ["0"])
        (OName "Pattern", _) -> (PsPattern, [])
        (OName n, _) -> (PsUnknown n, [])
        _ -> (PsUnknown "", [])
      OName n -> (PsUnknown n, [])
      _ -> (PsUnknown "", [])

-- ------------------------------------------------------------------ paints

data Gs = Gs
  { gsFill :: !(PaintSpace, [Text]),
    gsStroke :: !(PaintSpace, [Text]),
    gsRender :: !Int,
    -- | where the operators paint, followed only for 'paintAreas'
    gsPlace :: !(Maybe Place)
  }

-- | The canvas and what a graphics state says of the paints on it.
data Place = Place
  { plCanvas :: !Canvas,
    plStrokeOverprint :: !Bool,
    plFillOverprint :: !Bool,
    plStrokeAlpha :: !Rational,
    plFillAlpha :: !Rational,
    plSoftMask :: !Bool,
    plBlended :: !Bool,
    -- | the transparency group around it is painted transparently
    plInTransparent :: !Bool
  }

initialGs :: Maybe Place -> Gs
initialGs = Gs (PsDeviceGray, ["0"]) (PsDeviceGray, ["0"]) 0

-- | What is drawn of a glyph of a page by the name of its font resource and its code: its box in em, or nothing for a glyph without ink.
type GlyphBoxes = Text -> Int -> Maybe (Rational, Rational, Rational, Rational)

nameOperand :: ByteString -> Maybe Text
nameOperand b = case BS.uncons b of
  Just (47, n) -> Just (TE.decodeUtf8Lenient n)
  _ -> Nothing

{- | Every fill and stroke of the pages, in the order they are painted
(docs/adr ADR 0232). q and Q save and restore the colours and the text
rendering mode; a Form XObject is read with the colours of its caller,
which come back after its Do. Images paint nothing here; a text rendering
mode of 3 or 7 neither.
-}
paintsOf :: PdfObjects -> [Paint]
paintsOf pdf = [p | EvPaint p <- eventsOf pdf]

{- | The images the content streams of the pages paint, in the order
painted, each with its colour space (root ADR 0644).
-}
pageImagesOf :: PdfObjects -> [PageImage]
pageImagesOf pdf = [i | EvImage i <- eventsOf pdf]

{- | What is transparent in the content streams of the pages and the Form
XObjects they call, in the order painted (root ADR 0644): an image with a
soft mask, and a graphics state set with @gs@ that has a soft mask, a
@ca@ or @CA@ below 1, or a blend mode other than Normal and Compatible.
-}
transparenciesOf :: PdfObjects -> [Transparency]
transparenciesOf pdf = [t | EvTransparency t <- eventsOf pdf]

{- | The colorants of Separation and DeviceN that the pages paint with an
amount that is not 0 (root ADR 0837): in the fills, the strokes and the
text, the shadings, the tiling patterns, the images and the image masks, of
the pages and the Form XObjects they call. What cannot be read counts as
painted.
-}
paintedPlates :: PdfObjects -> Set Text
paintedPlates pdf = Set.fromList [name | EvPlates plates <- eventsOf pdf, (name, _) <- plates]

{- | Every paint of the pages with its place, in the order painted (root ADR
0838): the fills, the strokes, the texts, the shadings and the images, of
the pages and the Form XObjects they call, but not of the tiling patterns
and the Type 3 glyphs, which Golem does not write. A path covers its shape
in its clips, an image the parallelogram it is placed in, a text the box
of each glyph. The boxes of the glyphs of the pages are given; those of a
figure are of the advance and the ascent and descent of its font.
-}
paintAreas :: GlyphBoxes -> PdfObjects -> [PaintArea]
paintAreas glyphBoxes pdf = [a | EvArea a <- eventsIn (Just glyphBoxes) pdf]

eventsOf :: PdfObjects -> [Event]
eventsOf = eventsIn Nothing

eventsIn :: Maybe GlyphBoxes -> PdfObjects -> [Event]
eventsIn placing pdf =
  concat
    [ snd (run i PageContent 0 (pageResources os p) (initialGs (startOn p <$ placing)) (pageContent os p))
    | (i, p) <- zip [1 ..] (pagesOf pdf)
    ]
  where
    os = objsOf pdf
    startOn p = Place (newCanvas (mediaBoxOf (0 :: Int) p)) False False 1 1 False False False
    mediaBoxOf d p = case look os "MediaBox" p of
      Just (OArr xs) -> mapMaybe (number . deref os) xs
      _ | d < 64, Just parent <- look os "Parent" p -> mediaBoxOf (d + 1) parent
      _ -> []
    number = \case
      OInt v -> Just (fromInteger v)
      OReal t -> numeral (TE.encodeUtf8 t)
      _ -> Nothing
    run :: Int -> PaintSource -> Int -> Obj -> Gs -> ByteString -> (Gs, [Event])
    run page src depth res gs0 content = case contentOperations content of
      Nothing -> (gs0, [])
      Just ops -> let (gs', _, out) = foldl' placed (gs0, [], []) ops in (gs', concat (reverse out))
      where
        paint op (sp, cs) = EvPaint (Paint page op src sp cs)
        fillAndStroke op gs = [paint op (gsFill gs), paint op (gsStroke gs)]
        -- the plates of the same paints, whose colour may be a pattern
        inked gs = concatMap (\case EvPaint p -> [EvPlates (colourPlates gs (paSpace p) (paComponents p))]; _ -> [])
        colourPlates gs space components = case space of
          PsPattern
            | n : _ <- reverse components,
              Just name <- nameOperand (TE.encodeUtf8 n),
              Just pattern' <- look os "Pattern" res >>= look os name ->
                patternPlates gs pattern'
          _ -> inksOf space (map (\c -> if T.any (`elem` ['1' .. '9']) c then Just (if numeral (TE.encodeUtf8 c) == Just 1 then Whole else Part) else Nothing) components)
        patternPlates gs pattern' = case look os "PatternType" pattern' of
          Just (OInt 2) -> maybe [] shadingPlates (look os "Shading" pattern')
          _
            | depth < maxFormDepth,
              Just content' <- streamData os pattern' ->
                let (_, inner) = run page src (depth + 1) (fromMaybe res (look os "Resources" pattern')) gs {gsFill = (PsDeviceGray, ["0"]), gsStroke = (PsDeviceGray, ["0"]), gsPlace = Nothing} content'
                 in concat [names | EvPlates names <- inner]
            | otherwise -> []
        shadingPlates shading = case look os "ColorSpace" shading of
          Nothing -> []
          Just space -> let (sp, initial) = spaceOf os res space in inksOf sp (fromMaybe (map (const (Just Part)) initial) (look os "Function" shading >>= functionInks os))
        imagePlates x = case look os "ColorSpace" x of
          Nothing -> []
          Just space -> case space of
            OArr (family : base : _ : table : _)
              | deref os family == OName "Indexed" ->
                  let (sp, initial) = spaceOf os res (deref os base)
                   in inksOf sp (samplesInks (length initial) 8 (case deref os table of OStr bytes -> Just bytes; other -> streamData os other))
            _ ->
              let (sp, initial) = spaceOf os res space
                  depthOf = case look os "BitsPerComponent" x of Just (OInt b) -> fromInteger b; _ -> 0
                  plain = not (any (isJust . (\k -> look os k x)) ["Decode", "DecodeParms"])
               in inksOf sp (samplesInks (length initial) depthOf (if plain then streamData os x else Nothing))
        textPaints op gs = case gsRender gs of
          m | m `elem` [0, 4] -> [paint op (gsFill gs)]
          m | m `elem` [1, 5] -> [paint op (gsStroke gs)]
          m | m `elem` [2, 6] -> fillAndStroke op gs
          _ -> []
        transparent = EvTransparency . Transparency page src
        stateEvents n state =
          [transparent (SoftMaskState n) | Just m <- [look os "SMask" state], m /= OName "None"]
            <> [transparent (ConstantAlpha n k v) | k <- ["ca", "CA"], Just v <- [look os k state >>= number], v < 1]
            <> [transparent (BlendMode n mode) | Just b <- [look os "BM" state], mode <- take 1 (blendModes b), mode `notElem` ["Normal", "Compatible"]]
        blendModes = \case
          OName b -> [b]
          OArr bs -> [b | OName b <- map (deref os) bs]
          _ -> []
        imageSpace x = case look os "ColorSpace" x of
          Just o -> case deref os o of
            OArr (f : base : _) | deref os f == OName "Indexed" -> fst (spaceOf os res (deref os base))
            other -> fst (spaceOf os res other)
          Nothing -> PsUnknown ""
        {- 'step', then the canvas and the area of the operator when they
        are followed; q, Q and the operators of colour are all of 'step' -}
        placed state@(gs, _, _) operation@(op, args) = case gsPlace gs of
          Nothing -> step state operation
          Just place
            | (gs', stack, out) <- step state operation,
              op `notElem` ["q", "Q"] ->
                let (areas, place') = paintedAt gs place op args
                 in (gs' {gsPlace = Just place'}, stack, if null areas then out else map EvArea areas : out)
            | otherwise -> step state operation
        paintedAt gs place op args
          | op `elem` ["f", "F"] = (path [filling NonZero], after)
          | op == "f*" = (path [filling EvenOdd], after)
          | op `elem` ["S", "s"] = (path [stroking], after)
          | op `elem` ["B", "b"] = (path [filling NonZero, stroking], after)
          | op `elem` ["B*", "b*"] = (path [filling EvenOdd, stroking], after)
          | op `elem` ["Tj", "TJ", "'", "\""] =
              let canvas = plCanvas after
                  ((inside, outline), shownOn) = shown (typeFace (typeName canvas)) op args canvas
                  areas = case gsRender gs of
                    m
                      | m `elem` [0, 4] -> [fillArea (colourOf gs (gsFill gs)) inside]
                      | m `elem` [1, 5] -> [strokeArea (colourOf gs (gsStroke gs)) outline]
                      | m `elem` [2, 6] -> [fillArea (colourOf gs (gsFill gs)) inside, strokeArea (colourOf gs (gsStroke gs)) outline]
                    _ -> []
               in (areas, after {plCanvas = shownOn})
          | op == "sh", Just n <- named, Just shading <- look os "Shading" res >>= look os n = ([(fillArea (shadingColour shading) (wholeClip here)) {parSampled = True}], place)
          | op == "gs", Just n <- named, Just state <- look os "ExtGState" res >>= look os n = ([], stated state place)
          | op == "Do",
            Just n <- named,
            Just x <- look os "XObject" res >>= look os n,
            look os "Subtype" x == Just (OName "Image") =
              ([(fillArea (if look os "ImageMask" x == Just (OBool True) then colourOf gs (gsFill gs) else (colorantsOf (imageSpace x), imagePlates x)) (unitSquare here)) {parTransparent = faint plFillAlpha || isJust (look os "SMask" x), parSampled = look os "ImageMask" x /= Just (OBool True)}], place)
          | op == "BI",
            [inline] <- args =
              let mask = maybe False ((== Just (OBool True)) . lookup "ImageMask" . fst) (inlineImageParts inline)
               in ([fillArea (if mask then colourOf gs (gsFill gs) else (Nothing, [])) (unitSquare here)], place)
          | otherwise = ([], after)
          where
            here = plCanvas place
            after = place {plCanvas = setState op args here}
            named = case args of [a] -> nameOperand a; _ -> Nothing
            -- s, b and b* close the path first
            shape = if op `elem` ["s", "b", "b*"] then setState "h" [] here else here
            path = map ($ shape)
            filling rule canvas = area plFillOverprint plFillAlpha (colourOf gs (gsFill gs)) (painted (Filling rule) canvas) `sampledBy` gsFill gs
            stroking canvas = area plStrokeOverprint plStrokeAlpha (colourOf gs (gsStroke gs)) (painted Stroking canvas) `sampledBy` gsStroke gs
            sampledBy a (space, _) = a {parSampled = isPattern space && isJust (parColorants a)}
            isPattern = \case PsPattern -> True; _ -> False
            fillArea = area plFillOverprint plFillAlpha
            strokeArea = area plStrokeOverprint plStrokeAlpha
            area overprint alpha (colorants, inkedPlates) = PaintArea page colorants (map fst inkedPlates) [plate | (plate, Part) <- inkedPlates] False (overprint place) (faint alpha)
            faint alpha = alpha place < 1 || plSoftMask place || plBlended place || plInTransparent place
        -- the colorants of a colour and those with ink
        colourOf gs (space, components) = (colorants, colourPlates gs space components)
          where
            colorants = case space of
              PsPattern
                | n : _ <- reverse components,
                  Just shading <- nameOperand (TE.encodeUtf8 n) >>= \name -> look os "Pattern" res >>= look os name >>= look os "Shading" ->
                    fst (shadingColour shading)
              _ -> colorantsOf space
        shadingColour shading = (look os "ColorSpace" shading >>= colorantsOf . fst . spaceOf os res, shadingPlates shading)
        stated state place =
          place
            { plStrokeOverprint = maybe (plStrokeOverprint place) (== OBool True) stroke,
              -- OP alone sets both (ISO 32000-1 8.6.7)
              plFillOverprint = maybe (plFillOverprint place) (== OBool True) (look os "op" state <|> stroke),
              plStrokeAlpha = fromMaybe (plStrokeAlpha place) (look os "CA" state >>= number),
              plFillAlpha = fromMaybe (plFillAlpha place) (look os "ca" state >>= number),
              plSoftMask = maybe (plSoftMask place) (/= OName "None") (look os "SMask" state),
              plBlended = maybe (plBlended place) (any (`notElem` ["Normal", "Compatible"]) . take 1 . blendModes) (look os "BM" state),
              plCanvas = foldl' line (plCanvas place) [("LW", "w"), ("LC", "J"), ("LJ", "j"), ("ML", "M")]
            }
          where
            stroke = look os "OP" state
            line canvas (key, op) = case look os key state of
              Just (OInt v) -> setState op [TE.encodeUtf8 (T.pack (show v))] canvas
              Just (OReal t) -> setState op [TE.encodeUtf8 t] canvas
              _ -> canvas
        -- the figure is drawn in its own matrix and box; the state of a transparency group starts anew inside it
        entered x gs = gs {gsPlace = enter <$> gsPlace gs}
          where
            enter place =
              let inside = place {plCanvas = clipped (numbers "BBox") (moved (numbers "Matrix") (plCanvas place))}
               in if isJust (look os "Group" x)
                    then inside {plInTransparent = plFillAlpha place < 1 || plSoftMask place || plBlended place || plInTransparent place, plStrokeAlpha = 1, plFillAlpha = 1, plSoftMask = False, plBlended = False}
                    else inside
            numbers key = case look os key x of
              Just (OArr xs) -> mapMaybe (number . deref os) xs
              _ -> []
        typeFace name = case (src, placing) of
          -- the fonts of a page are those of Golem, whose glyphs have their boxes
          (PageContent, Just glyphBoxes) -> face {tfBox = glyphBoxes name}
          _ -> face
          where
            face = Map.findWithDefault (TypeFace False (const Nothing) (const 0) Nothing) name typeFaces
        typeFaces :: Map Text TypeFace
        typeFaces = Map.fromList [(n, typeFaceOf os font) | Just fonts <- [look os "Font" res], (n, ref) <- dictOf fonts, let font = deref os ref]
        step (gs, stack, out) (opB, args) =
          let op = TE.decodeLatin1 opB
              argsT = map TE.decodeLatin1 args
              same = (gs, stack, out)
              with gs' = (gs', stack, out)
              emit ps = (gs, stack, ps : out)
              paintEach state ps = emit (ps <> inked state ps)
           in case op of
                "q" -> (gs, gs : stack, out)
                "Q" -> case stack of
                  g : rest -> (g, rest, out)
                  [] -> same
                "g" -> with gs {gsFill = (PsDeviceGray, argsT)}
                "G" -> with gs {gsStroke = (PsDeviceGray, argsT)}
                "rg" -> with gs {gsFill = (PsDeviceRgb, argsT)}
                "RG" -> with gs {gsStroke = (PsDeviceRgb, argsT)}
                "k" -> with gs {gsFill = (PsDeviceCmyk, argsT)}
                "K" -> with gs {gsStroke = (PsDeviceCmyk, argsT)}
                "cs" | [a] <- args, Just n <- nameOperand a -> with gs {gsFill = spaceOf os res (OName n)}
                "CS" | [a] <- args, Just n <- nameOperand a -> with gs {gsStroke = spaceOf os res (OName n)}
                _ | op `elem` ["sc", "scn"] -> with gs {gsFill = (fst (gsFill gs), argsT)}
                _ | op `elem` ["SC", "SCN"] -> with gs {gsStroke = (fst (gsStroke gs), argsT)}
                "Tr" | [a] <- args, [(m, "")] <- reads (show' a) -> with gs {gsRender = m}
                _ | op `elem` ["f", "F", "f*"] -> paintEach gs [paint op (gsFill gs)]
                _ | op `elem` ["S", "s"] -> paintEach gs [paint op (gsStroke gs)]
                _ | op `elem` ["B", "B*", "b", "b*"] -> paintEach gs (fillAndStroke op gs)
                _ | op `elem` ["Tj", "TJ", "'", "\""] -> paintEach gs (textPaints op gs)
                "sh"
                  | [a] <- args,
                    Just n <- nameOperand a ->
                      let shading = look os "Shading" res >>= look os n
                       in emit (paint op (maybe (gsFill gs) (spaceOf os res) (shading >>= look os "ColorSpace")) : [EvPlates (maybe [] shadingPlates shading)])
                "gs"
                  | [a] <- args,
                    Just n <- nameOperand a,
                    Just state <- look os "ExtGState" res >>= look os n ->
                      emit (stateEvents n state)
                "Do"
                  | [a] <- args,
                    Just n <- nameOperand a,
                    Just x <- look os "XObject" res >>= look os n,
                    look os "Subtype" x == Just (OName "Image") ->
                      emit
                        ( [EvImage (PageImage page src n (imageSpace x)) | look os "ImageMask" x /= Just (OBool True)]
                            <> [transparent (SoftMaskImage n) | Just _ <- [look os "SMask" x]]
                            <> (if look os "ImageMask" x == Just (OBool True) then inked gs [paint op (gsFill gs)] else [EvPlates (imagePlates x)])
                        )
                "Do"
                  | [a] <- args,
                    Just n <- nameOperand a,
                    depth < maxFormDepth,
                    Just x <- look os "XObject" res >>= look os n,
                    look os "Subtype" x == Just (OName "Form") ->
                      let inner = case src of
                            PageContent -> FormXObject [n]
                            FormXObject ns -> FormXObject (ns <> [n])
                          res' = fromMaybe res (look os "Resources" x)
                          (_, ps) = run page inner (depth + 1) res' (entered x gs) (fromMaybe "" (streamData os x))
                       in emit ps
                _ -> same
        show' = T.unpack . TE.decodeLatin1

-- | The colorants of a Separation or a DeviceN; nothing for another colour space.
colorantsOf :: PaintSpace -> Maybe [Text]
colorantsOf = \case
  PsSeparation name -> Just [name]
  PsDeviceN names -> Just names
  _ -> Nothing

{- | The glyphs of a font of a PDF by its dictionary: the advances, and the
advance and the ascent and descent as the box of each. The codes of a
composite font are read as two bytes, those of Identity-H and Identity-V.
-}
typeFaceOf :: Objs -> Obj -> TypeFace
typeFaceOf os font = case look os "DescendantFonts" font of
  Just (OArr (d : _)) ->
    let cid = deref os d
        widths = compact 1 (items "W" cid)
        wide code = maybe (fromMaybe 1000 (look os "DW" cid >>= amount)) (sum . take 1) (Map.lookup code widths) / 1000
        (y, w) = case items "DW2" cid of
          [a, b] | Just a' <- amount a, Just b' <- amount b -> (a', b')
          _ -> (880, -1000)
        verticals = compact 3 (items "W2" cid)
        down code = case Map.lookup code verticals of
          Just [w', x, y'] -> (w' / 1000, (x / 1000, y' / 1000))
          _ -> (w / 1000, (wide code / 2, y / 1000))
        vertical = case look os "Encoding" font of
          Just (OName n) | "-V" `T.isSuffixOf` n -> Just down
          _ -> Nothing
     in TypeFace True (boxOf cid wide) wide vertical
  _ ->
    let first = maybe 0 round (look os "FirstChar" font >>= amount)
        widths = Map.fromList (zip [first :: Int ..] (map (fromMaybe 0 . amount) (items "Widths" font)))
        wide code = fromMaybe (fromMaybe 0 (look os "FontDescriptor" font >>= look os "MissingWidth" >>= amount)) (Map.lookup code widths) / 1000
     in TypeFace False (boxOf font wide) wide Nothing
  where
    amount o = case deref os o of
      OInt v -> Just (fromInteger v :: Rational)
      OReal t -> numeral (TE.encodeUtf8 t)
      _ -> Nothing
    items key o = case look os key o of
      Just (OArr xs) -> map (deref os) xs
      _ -> []
    boxOf o wide code =
      let of' key ifNone = fromMaybe ifNone (look os "FontDescriptor" o >>= look os key >>= amount) / 1000
       in if wide code == 0 then Nothing else Just (0, of' "Descent" (-250), wide code, of' "Ascent" 1000)
    -- c [a b ...] gives codes from c their n numbers each, c d a ... the codes from c to d the same n
    compact :: Int -> [Obj] -> Map Int [Rational]
    compact n = Map.fromList . go
      where
        go = \case
          c : OArr xs : rest | Just c' <- amount c -> zip [round c' ..] (chunks (map (fromMaybe 0 . amount) xs)) <> go rest
          c : d : rest
            | Just c' <- amount c, Just d' <- amount d, (own, rest') <- splitAt n rest, length own == n -> [(code, map (fromMaybe 0 . amount) own) | code <- [max 0 (round c') .. min 65535 (round d')]] <> go rest'
          _ -> []
        chunks xs = case splitAt n xs of
          (own, rest) | length own == n -> own : chunks rest
          _ -> []

-- | The colorants of a colour space of plates whose components have ink, with how much.
inksOf :: PaintSpace -> [Maybe Amount] -> [(Text, Amount)]
inksOf space inks = case space of
  PsSeparation name -> take 1 [(name, amount) | Just amount <- inks]
  PsDeviceN names -> [(name, amount) | (name, Just amount) <- zip names inks]
  _ -> []

-- | How much ink the components of a shading function have; nothing for a function that is not read.
functionInks :: Objs -> Obj -> Maybe [Maybe Amount]
functionInks os = go (0 :: Int)
  where
    go depth function
      | depth > 8 = Nothing
      | otherwise = case deref os function of
          OArr fs -> concat <$> mapM (go (depth + 1)) fs
          o -> case look os "FunctionType" o of
            Just (OInt 2) -> Just (zipWith both (ends [Nothing] "C0" o) (ends [Just Whole] "C1" o))
            Just (OInt 3) | Just (OArr fs) <- look os "Functions" o -> mapM (go (depth + 1)) fs >>= union
            _ -> Nothing
    ends absent key o = case look os key o of
      Just (OArr values) -> map (inked . deref os) values
      _ -> absent
    inked = \case
      OInt v -> if v == 0 then Nothing else Just (if v == 1 then Whole else Part)
      OReal t | T.all (`notElem` ['1' .. '9']) t -> Nothing
      OReal t | numeral (TE.encodeUtf8 t) == Just 1 -> Just Whole
      _ -> Just Part
    -- from one to the other a shading paints all there is between
    both a b = if a == b then a else Just Part
    union = \case
      [] -> Nothing
      first : rest -> Just (foldl' (zipWith both) first rest)

-- | How much ink the channels of samples of 8 or 16 bits have; a part in every one when the samples are not read.
samplesInks :: Int -> Int -> Maybe ByteString -> [Maybe Amount]
samplesInks channels bits samples = case samples of
  Just bytes | channels > 0, bits `elem` [8, 16] -> [amountOf (channel bytes i) | i <- [0 .. channels - 1]]
  _ -> replicate channels (Just Part)
  where
    width = bits `div` 8
    amountOf samples'
      | BS.all (== 0) samples' = Nothing
      | BS.all (`elem` [0, 255]) samples', width == 1 || and [BS.index samples' k == BS.index samples' (k + 1) | k <- [0, 2 .. BS.length samples' - 2]] = Just Whole
      | otherwise = Just Part
    channel bytes i
      | channels == 1 = bytes
      | otherwise = fst (BS.unfoldrN (BS.length bytes `div` channels) (\k -> let (at, byte) = k `divMod` width in (,k + 1) <$> bytes BS.!? ((at * channels + i) * width + byte)) 0)

-- ------------------------------------------------------------------ fonts and spot colours

{- | The FontName of each font descriptor with none of FontFile, FontFile2
and FontFile3, in the order of the objects (golem-cli ADR 0006, docs/adr
ADR 0232).
-}
unembeddedFonts :: PdfObjects -> [Text]
unembeddedFonts (PdfObjects _ objects _) =
  [ case lookup "FontName" (dictOf o) of
      Just (OName n) -> n
      _ -> "名前のないフォント"
  | o <- objects,
    lookup "Type" (dictOf o) == Just (OName "FontDescriptor"),
    not (any (\k -> any ((== k) . fst) (dictOf o)) ["FontFile", "FontFile2", "FontFile3"])
  ]

{- | The colorants of the Separation and DeviceN colour spaces of all the
objects, used or not, each once in the order found (docs/adr ADR 0232):
not All and None, and not the process colorants Cyan, Magenta, Yellow
and Black, which are no plate of their own. The family, the colorant and
the colorants may be references.
-}
spotColorants :: PdfObjects -> [Text]
spotColorants pdf@(PdfObjects _ objects trailer) = nubOrdered (concatMap colorants (trailer : objects))
  where
    os = objsOf pdf
    colorants = \case
      OArr (family : named : rest)
        | OName "Separation" <- deref os family, OName c <- deref os named -> spot c <> concatMap colorants rest
        | OName "DeviceN" <- deref os family, OArr cs <- deref os named -> concat [spot c | OName c <- map (deref os) cs] <> concatMap colorants rest
      OArr xs -> concatMap colorants xs
      ODict kvs -> concatMap (colorants . snd) kvs
      OStream kvs _ -> concatMap (colorants . snd) kvs
      _ -> []
    spot c =
      let n = readableName c
       in [n | n `notElem` ["All", "None", "Cyan", "Magenta", "Yellow", "Black"]]
    nubOrdered = reverse . foldl' (\acc x -> if x `elem` acc then acc else x : acc) []
