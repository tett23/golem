{-# LANGUAGE CApiFFI #-}

{- | Fonts through sofel (root ADR 0581): loading from bytes, the embedding licence check, shaping,
metrics, subsetting with retained glyph ids, subset name tags and
ToUnicode mappings. The FFI is confined here. Loading and subsetting are
IO, called at the edges; what is fixed once a font is open is read while
loading. Only the queries that the pure layout makes as it goes
('shapeUnits', 'glyphVerticalOrigin', 'glyphMetrics') are wrapped as pure
functions with unsafePerformIO (docs/adr ADR 0034). Pure functions may be
evaluated on any capability at once, so the C layer holds a lock per font
around the outline work area and CFF metrics cache. Shaping and
subsetting use separate work areas and share read-only font data.

Positions and dimensions are returned in font units, the dimensionless
numbers of an em divided into upem; this package holds no length. The
caller multiplies them by the size of type (docs/adr ADR 0114).
-}
module Golem.Font
  ( Font,
    FontError (..),
    loadFont,
    loadFontAt,
    loadWebFontAt,
    fontEmbeddingRestrictions,
    FontInstance (..),
    defaultInstance,
    InstanceError (..),
    Axis (..),
    fontAxes,
    fontCoordinates,
    CoordinatesUse (..),
    fontCoordinatesFor,
    fontInstanceErrors,
    fontInstanceNames,
    fontInstanceCoordinates,
    fontUnitsPerEm,
    fontIsCff,
    fontIsCff2,
    fontExtents,
    fontEmBoxCentral,
    fontBytes,
    fontPostScriptName,
    CidSystemInfo (..),
    fontCidSystemInfo,
    Direction (..),
    ShapeRequest (..),
    shapeRequest,
    shapeUnits,
    fontHasFeature,
    glyphVerticalOrigin,
    GlyphMetrics (..),
    glyphMetrics,
    GlyphOutline (..),
    NonOutlineGlyph (..),
    OutlineSegment (..),
    glyphOutline,
    glyphLayerOutline,
    ColourFormat (..),
    PaintColour (..),
    ColourStop (..),
    Extend (..),
    PaintCommand (..),
    GlyphPaint (..),
    glyphPaint,
    BitmapFormat (..),
    GlyphBitmap (..),
    glyphBitmap,
    fontHasColour,
    glyphCid,
    glyphForCid,
    variationGlyph,
    subsetFont,
    subsetTag,
    MathPart (..),
    MathTable (..),
    fontMathTable,
    fontMathKernCacheSize,
  )
where

import Control.DeepSeq (NFData)
import Control.Exception (bracket)
import Data.Array.Unboxed (UArray, assocs, bounds, inRange, listArray, (!))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.Either (fromLeft, fromRight)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Foreign
import Foreign.C.ConstPtr (ConstPtr (..))
import Foreign.C.String (CString, peekCString, withCString)
import Foreign.C.Types
import GHC.Generics (Generic)
import Golem.Font.Cff (BareCffMetadata (..), bareCffMetadata)
import System.IO.Unsafe (unsafePerformIO)

data CFont

foreign import capi safe "golem_font.h golem_font_open" c_open :: Ptr Word8 -> CSize -> Word16 -> IO (Ptr CFont)

foreign import capi unsafe "golem_font.h &golem_font_close" c_close :: FunPtr (Ptr CFont -> IO ())

foreign import capi unsafe "golem_font.h golem_font_upem" c_upem :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_fstype" c_fstype :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_is_cff" c_isCff :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_is_cff2" c_isCff2 :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_num_glyphs" c_numGlyphs :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_extents" c_extents :: Ptr CFont -> Ptr Int32 -> Ptr Int32 -> Ptr Int32 -> IO ()

foreign import capi unsafe "golem_font.h golem_font_embox_central" c_emboxCentral :: Ptr CFont -> IO CInt

foreign import capi safe "golem_font.h golem_font_glyph_metrics" c_metrics :: Ptr CFont -> Word32 -> Ptr Int32 -> IO CInt

foreign import capi safe "golem_font.h golem_font_glyph_outline"
  c_outline :: Ptr CFont -> Word32 -> Ptr (Ptr Int32) -> Ptr CSize -> Ptr Word32 -> IO CInt

foreign import capi safe "golem_font.h golem_font_glyph_layer_outline"
  c_layerOutline :: Ptr CFont -> Word32 -> Ptr (Ptr Int32) -> Ptr CSize -> Ptr Word32 -> IO CInt

foreign import capi safe "golem_font.h golem_font_paint_glyph"
  c_paintGlyph :: Ptr CFont -> Word32 -> Ptr (Ptr CDouble) -> Ptr CSize -> Ptr (Ptr CDouble) -> Ptr CSize -> Ptr (Ptr Word8) -> Ptr CSize -> IO CInt

foreign import capi safe "golem_font.h golem_font_has_colour" c_hasColour :: Ptr CFont -> IO CInt

foreign import capi safe "golem_font.h golem_font_glyph_bitmap"
  c_glyphBitmap :: Ptr CFont -> Word32 -> Ptr (Ptr Word8) -> Ptr CSize -> Ptr Int32 -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_variation_glyph" c_variationGlyph :: Ptr CFont -> Word32 -> Word32 -> Ptr Word32 -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_v_origin" c_vOrigin :: Ptr CFont -> Word32 -> Ptr Int32 -> Ptr Int32 -> IO ()

foreign import capi unsafe "golem_font.h golem_font_shape"
  c_shape :: Ptr CFont -> CString -> CInt -> CString -> CString -> CInt -> CString -> CInt -> Ptr Word32 -> Ptr Word32 -> Ptr Int32 -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_feature_tags" c_featureTags :: Ptr CFont -> Ptr Word32 -> CInt -> IO CInt

foreign import capi safe "golem_font.h golem_font_subset" c_subset :: Ptr CFont -> Ptr Word32 -> CInt -> Ptr CSize -> IO (Ptr Word8)

foreign import capi unsafe "golem_font.h golem_font_postscript_name" c_psName :: Ptr CFont -> IO CString

foreign import capi unsafe "golem_font.h golem_font_cid" c_cid :: Ptr CFont -> Word32 -> IO Word32

foreign import capi unsafe "golem_font.h golem_font_is_cid_keyed" c_isCidKeyed :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_ros" c_ros :: Ptr CFont -> Ptr (ConstPtr CChar) -> Ptr (ConstPtr CChar) -> Ptr CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_free" c_free :: Ptr Word8 -> IO ()

foreign import capi unsafe "golem_font.h golem_font_axes" c_axes :: Ptr CFont -> Ptr Int32 -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_instances" c_instances :: Ptr CFont -> Ptr Int32 -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_name" c_name :: Ptr CFont -> CUInt -> CString -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_set_coords" c_setCoords :: Ptr CFont -> Ptr Int32 -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_coords_for" c_coordsFor :: Ptr CFont -> CInt -> Ptr CFloat -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_math_has" c_mathHas :: Ptr CFont -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_math_constant" c_mathConstant :: Ptr CFont -> Word32 -> IO Int32

foreign import capi unsafe "golem_font.h golem_font_math_italics" c_mathItalics :: Ptr CFont -> Word32 -> IO Int32

foreign import capi unsafe "golem_font.h golem_font_math_top_accent" c_mathTopAccent :: Ptr CFont -> Word32 -> IO Int32

foreign import capi unsafe "golem_font.h golem_font_math_extended" c_mathExtended :: Ptr CFont -> Word32 -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_math_kern" c_mathKern :: Ptr CFont -> Word32 -> Int32 -> Int32 -> IO Int32

foreign import capi unsafe "golem_font.h golem_font_math_min_overlap" c_mathMinOverlap :: Ptr CFont -> Int32 -> IO Int32

foreign import capi unsafe "golem_font.h golem_font_math_variants" c_mathVariants :: Ptr CFont -> Word32 -> Int32 -> Ptr Word32 -> Ptr Int32 -> CInt -> IO CInt

foreign import capi unsafe "golem_font.h golem_font_math_assembly" c_mathAssembly :: Ptr CFont -> Word32 -> Int32 -> Ptr Word32 -> Ptr Int32 -> CInt -> Ptr Int32 -> IO CInt

data Font = Font
  { fontPtr :: !(ForeignPtr CFont),
    fontBytes :: !ByteString,
    fontUnitsPerEm :: !Int,
    fontIsCff :: !Bool,
    -- | whether the font has CFF2 outlines, which the PDF does not take (golem-font ADR 0003)
    fontIsCff2 :: !Bool,
    -- | ascender, descender, cap height in font units
    fontExtents :: !(Int, Int, Int),
    fontPostScriptName :: !Text,
    -- | the ROS of a CID-keyed CFF font; Nothing for any other font (golem-pdf ADR 0006)
    fontCidSystemInfo :: !(Maybe CidSystemInfo),
    {- | The height of the centre of the ideographic em box above the
    baseline, in font units (golem-driver ADR 0015): the ideoEmboxCentral
    baseline for horizontal Han text, from the BASE table or the
    backend's fallback when the font has none.
    -} fontEmBoxCentral :: !Int,
    -- | the CID of every glyph of a CID-keyed font, read while loading (docs/adr ADR 0034)
    fontCids :: !(Maybe (UArray Int Int)),
    -- | The reverse charset, built only when a CID is written explicitly.
    fontCidGlyphs :: IntMap.IntMap (Maybe Int),
    -- | the tags of the FeatureList of GSUB and GPOS, read while loading (docs/adr/0268)
    fontFeatureTags :: !(Set.Set Text),
    -- | the axes of fvar: tag, minimum, default, maximum in 16.16 (Golem ADR 0358)
    fontAxisRecords :: ![(Text, Int32, Int32, Int32)],
    -- | the named instances of fvar by their English names, with their coordinates (Golem ADR 0358)
    fontNamedInstances :: ![(Text, [Int32])],
    -- | the coordinates the font is set at, in 16.16 in the order of fvar (Golem ADR 0358)
    fontCoordinateValues :: ![Int32],
    -- | glyph count read while loading, used to guard the MATH caches (root ADR 0758)
    fontNumGlyphs :: !Int,
    -- | per-font MATH table cache, absent when the font has no MATH table (root ADR 0758)
    fontMathCache :: !(Maybe MathCache)
  }

{- | Separate horizontal and vertical glyph-keyed caches so keys stay plain
glyph IDs and never overflow 32-bit @Int@ on @wasm32@ (root ADR 0758).
-}
data DirCache a = DirCache
  { dcHoriz :: !(IORef (IntMap.IntMap a)),
    dcVert :: !(IORef (IntMap.IntMap a))
  }

-- | Per-font memoization state for OpenType @MATH@ queries (root ADR 0758).
data MathCache = MathCache
  { mcConstants :: !(UArray Int Int),
    mcMinOverlap :: !(Int, Int),
    mcItalics :: !(IORef (IntMap.IntMap Int)),
    mcTopAccent :: !(IORef (IntMap.IntMap (Maybe Int))),
    mcExtended :: !(IORef (IntMap.IntMap Bool)),
    mcVariants :: !(DirCache [(Int, Int)]),
    mcAssembly :: !(DirCache ([MathPart], Int)),
    mcKern :: !(IORef (Int, Map.Map (Int, Int, Int) Int))
  }

-- | Maximum number of cached @mtKern@ entries per font (root ADR 0758).
mathKernCacheCap :: Int
mathKernCacheCap = 4096

-- | The Registry, Ordering and Supplement of a CID-keyed font.
data CidSystemInfo = CidSystemInfo
  { csiRegistry :: !Text,
    csiOrdering :: !Text,
    csiSupplement :: !Int
  }
  deriving stock (Eq, Show)

data FontError
  = Unreadable
  | -- | the OS/2 fsType forbids embedding (restricted licence or bitmap only)
    EmbeddingRestricted !Int
  | InstanceErrors ![InstanceError]
  deriving stock (Eq, Show)

{- | Reads a font from its bytes (never from a path, ADR 0001). IO, called
where the bytes are read (docs/adr ADR 0034).
-}
loadFont :: ByteString -> IO (Either FontError Font)
loadFont = loadFontAt defaultInstance

{- | Reads a font from its bytes and sets it at the instance (Golem ADR
0358): shaping, the metrics and the subset all take the same coordinates.
A font that is not variable takes the default instance alone.
-}
loadFontAt :: FontInstance -> ByteString -> IO (Either FontError Font)
loadFontAt = loadFontAtWith True

-- | Web output copies the whole file, so no-subsetting does not forbid it.
loadWebFontAt :: FontInstance -> ByteString -> IO (Either FontError Font)
loadWebFontAt = loadFontAtWith False

-- | Read the PDF and Web embedding restrictions without loading glyph data.
fontEmbeddingRestrictions :: ByteString -> IO (Either FontError (Maybe Int, Maybe Int))
fontEmbeddingRestrictions bytes = do
  p <- openFont bytes
  if p == nullPtr
    then pure (Left Unreadable)
    else do
      fp <- newForeignPtr c_close p
      fsType <- fromIntegral <$> c_fstype p
      touchForeignPtr fp
      let restriction subset = if embeddingRestricted subset fsType then Just fsType else Nothing
      pure (Right (restriction True, restriction False))

openFont :: ByteString -> IO (Ptr CFont)
openFont bytes =
  BU.unsafeUseAsCStringLen bytes $ \(ptr, len) ->
    c_open (castPtr ptr) (fromIntegral len) (maybe 1000 bareCffPpem (bareCffMetadata bytes))

loadFontAtWith :: Bool -> FontInstance -> ByteString -> IO (Either FontError Font)
loadFontAtWith subset inst bytes = do
  let bare = bareCffMetadata bytes
      applyBare f = case bare of
        Nothing -> f
        Just metadata ->
          f
            { fontPostScriptName = maybe (fontPostScriptName f) TE.decodeUtf8Lenient (bareCffName metadata),
              fontExtents = bareCffExtents metadata
            }
  p <- openFont bytes
  if p == nullPtr
    then pure (Left Unreadable)
    else do
      fp <- newForeignPtr c_close p
      fsType <- fromIntegral <$> c_fstype p
      (axes, named) <- readVariations p
      case resolveInstance axes named inst of
        _ | embeddingRestricted subset fsType -> pure (Left (EmbeddingRestricted fsType))
        Left errs -> pure (Left (InstanceErrors errs))
        Right coords -> do
          set <- if null coords then pure 0 else withArrayLen coords (\n arr -> c_setCoords p arr (fromIntegral n))
          if set /= 0 then pure (Left Unreadable) else Right . applyBare <$> loadRest fp p bytes axes named coords

loadRest :: ForeignPtr CFont -> Ptr CFont -> ByteString -> [(Text, Int32, Int32, Int32)] -> [(Text, [Int32])] -> [Int32] -> IO Font
loadRest fp p bytes axes named coords = do
  upem <- fromIntegral <$> c_upem p
  cff <- (/= 0) <$> c_isCff p
  cff2 <- (/= 0) <$> c_isCff2 p
  n <- fromIntegral <$> c_numGlyphs p
  ext <- allocaArray 3 $ \arr -> do
    c_extents p arr (arr `plusPtr` 4) (arr `plusPtr` 8)
    [a, d, c] <- peekArray 3 arr
    pure (fromIntegral a, fromIntegral d, fromIntegral c)
  ps <- T.pack <$> (c_psName p >>= peekCString)
  ros <- alloca $ \rp -> alloca $ \op -> alloca $ \sp -> do
    r <- c_ros p rp op sp
    if r /= 0
      then pure Nothing
      else do
        registry <- peek rp >>= peekCString . unConstPtr
        ordering <- peek op >>= peekCString . unConstPtr
        supplement <- fromIntegral <$> peek sp
        pure (cidSystemInfo registry ordering supplement)
  central <- fromIntegral <$> c_emboxCentral p
  cidKeyed <- (/= 0) <$> c_isCidKeyed p
  cids <-
    if cidKeyed && n > 0
      then Just . listArray (0, n - 1) <$> mapM (fmap fromIntegral . c_cid p . fromIntegral) [0 .. n - 1]
      else pure Nothing
  -- the feature list, of any script and language system (docs/adr/0268)
  count <- fromIntegral <$> c_featureTags p nullPtr 0
  tags <- allocaArray (max 1 count) $ \arr -> do
    _ <- c_featureTags p arr (fromIntegral count)
    Set.fromList . map tagText <$> peekArray count arr
  -- the OpenType MATH table cache, read once while loading (root ADR 0758)
  hasMath <- (/= 0) <$> c_mathHas p
  mathCache <-
    if not hasMath
      then pure Nothing
      else do
        cs <- mapM (fmap fromIntegral . c_mathConstant p . fromIntegral) [0 .. 55 :: Int]
        let !constants = listArray (0, 55) cs
        !moH <- fromIntegral <$> c_mathMinOverlap p 0
        !moV <- fromIntegral <$> c_mathMinOverlap p 1
        italicsRef <- newIORef IntMap.empty
        topAccentRef <- newIORef IntMap.empty
        extendedRef <- newIORef IntMap.empty
        varH <- newIORef IntMap.empty
        varV <- newIORef IntMap.empty
        asmH <- newIORef IntMap.empty
        asmV <- newIORef IntMap.empty
        kernRef <- newIORef (0, Map.empty)
        pure
          ( Just
              MathCache
                { mcConstants = constants,
                  mcMinOverlap = (moH, moV),
                  mcItalics = italicsRef,
                  mcTopAccent = topAccentRef,
                  mcExtended = extendedRef,
                  mcVariants = DirCache varH varV,
                  mcAssembly = DirCache asmH asmV,
                  mcKern = kernRef
                }
          )
  touchForeignPtr fp
  pure (Font fp bytes upem cff cff2 ext ps ros central cids (cidGlyphs ros cids) tags axes named coords n mathCache)
  where
    cidGlyphs (Just _) (Just cids) = IntMap.fromListWith (\_ _ -> Nothing) [(cid, Just gid) | (gid, cid) <- assocs cids, cid >= 0, cid <= 65535]
    cidGlyphs _ _ = IntMap.empty

{- | Whether fsType forbids Golem to embed the font (golem-driver ADR 0016),
as the OpenType specification reads it: bits 0 to 3 are usage permissions
and the least restrictive one set applies, so bit 1 (restricted licence
embedding) forbids only without bit 2 (preview and print) or bit 3
(editable); bit 8 forbids subsetting in PDF; bit 9
allows bitmap embedding only.
-}
embeddingRestricted :: Bool -> Int -> Bool
embeddingRestricted subset fsType =
  (set 1 && not (set 2) && not (set 3)) || (subset && set 8) || set 9
  where
    set = testBit fsType

{- | A ROS that a PDF string can hold as it is: printable ASCII and a
supplement that is not negative (golem-pdf ADR 0006).
-}
cidSystemInfo :: String -> String -> Int -> Maybe CidSystemInfo
cidSystemInfo registry ordering supplement
  | all printable registry && all printable ordering && supplement >= 0 = Just (CidSystemInfo (T.pack registry) (T.pack ordering) supplement)
  | otherwise = Nothing
  where
    printable c = c >= ' ' && c <= '~'

data Direction = Horizontal | Vertical
  deriving stock (Eq, Show)

data ShapeRequest = ShapeRequest
  { srText :: !Text,
    srScript :: !Text,
    srLanguage :: !Text,
    srDirection :: !Direction,
    -- | OpenType feature strings such as @"palt"@ or @"-liga"@
    srFeatures :: ![Text]
  }
  deriving stock (Eq, Show)

shapeRequest :: Text -> ShapeRequest
shapeRequest t = ShapeRequest t "" "" Horizontal []

{- | Glyph ids, clusters (byte offsets in the UTF-8 text) and (x advance,
y advance, x offset, y offset) in font units. Shaping needs no size: the
caller multiplies the units by the size of type (docs/adr ADR 0114). The
vertical direction enables @vert@ (the shaper does so for top-to-bottom
text).
-}
shapeUnits :: Font -> ShapeRequest -> [(Int, Int, (Int, Int, Int, Int))]
shapeUnits f req = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  BU.unsafeUseAsCStringLen (TE.encodeUtf8 (srText req)) $ \(txt, len) ->
    withCString (T.unpack (srScript req)) $ \script ->
      withCString (T.unpack (srLanguage req)) $ \lang ->
        withCString (T.unpack (T.intercalate "," (srFeatures req))) $ \feats -> do
          let attempt cap =
                allocaArray cap $ \gids -> allocaArray cap $ \clusters -> allocaArray (4 * cap) $ \pos -> do
                  n <- c_shape p txt (fromIntegral len) script lang (if srDirection req == Vertical then 1 else 0) feats (fromIntegral (length (srFeatures req))) gids clusters pos (fromIntegral cap)
                  if n < 0
                    then pure (Left (fromIntegral (negate n - 1) :: Int))
                    else do
                      gs <- peekArray (fromIntegral n) gids
                      cs <- peekArray (fromIntegral n) clusters
                      ps <- peekArray (4 * fromIntegral n) pos
                      pure (Right [(fromIntegral g, fromIntegral c, quad (drop (4 * i) ps)) | (i, g, c) <- zip3 [0 ..] gs cs])
              quad (a : b : c : d : _) = (fromIntegral a, fromIntegral b, fromIntegral c, fromIntegral d)
              quad _ = (0, 0, 0, 0)
          r <- attempt (max 16 (2 * len + 8))
          case r of
            Right xs -> pure xs
            Left needed -> fromRight [] <$> attempt needed

{- | Whether the FeatureList of the GSUB or the GPOS table of the font has
an OpenType feature tag, of any script and language system (docs/adr/0268).
-}
fontHasFeature :: Font -> Text -> Bool
fontHasFeature f tag = Set.member tag (fontFeatureTags f)

{- | The vertical origin (x, y) of a glyph in font units, as
the shaping backend gives it (golem-driver ADR 0020): vertical
shaping subtracts it from the offsets of each glyph, so adding it back
gives the GPOS placement alone.
-}
glyphVerticalOrigin :: Font -> Int -> (Int, Int)
glyphVerticalOrigin f gid = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  alloca $ \px -> alloca $ \py -> do
    c_vOrigin p (fromIntegral gid) px py
    x <- peek px
    y <- peek py
    pure (fromIntegral x, fromIntegral y)

data GlyphMetrics = GlyphMetrics
  { gmAdvance :: !Int,
    gmVerticalAdvance :: !Int,
    -- | xMin, yMin, xMax, yMax
    gmBBox :: !(Int, Int, Int, Int),
    -- | Whether the glyph has a nonempty outline for monochrome drawing.
    gmHasOutline :: !Bool
  }
  deriving stock (Eq)

{- | The numeric snapshot of the metrics is part of the reproducibility
check of golem-font ADR 0390. The outline flag is tested independently.
-}
instance Show GlyphMetrics where
  showsPrec d (GlyphMetrics advance vertical bbox _) =
    showParen (d > 10) $
      showString "GlyphMetrics {gmAdvance = "
        . shows advance
        . showString ", gmVerticalAdvance = "
        . shows vertical
        . showString ", gmBBox = "
        . shows bbox
        . showString "}"

-- | Glyph metrics in font units.
glyphMetrics :: Font -> Int -> Maybe GlyphMetrics
glyphMetrics f gid = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  allocaArray 7 $ \arr -> do
    r <- c_metrics p (fromIntegral gid) arr
    if r /= 0
      then pure Nothing
      else do
        [h, v, x0, y0, x1, y1, outline] <- map fromIntegral <$> peekArray 7 arr
        pure (Just (GlyphMetrics h v (x0, y0, x1, y1) (outline /= (0 :: Int))))

-- | Segments in em coordinates, with the baseline as the origin.
data OutlineSegment
  = OutlineMove !(Rational, Rational)
  | OutlineLine !(Rational, Rational)
  | OutlineQuad !(Rational, Rational) !(Rational, Rational)
  | OutlineCubic !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | OutlineClose
  deriving stock (Eq, Show)

data GlyphOutline
  = OutlinePath ![OutlineSegment]
  | OutlineUnconvertible !NonOutlineGlyph
  | OutlineReadFailure
  deriving stock (Eq, Show)

data NonOutlineGlyph = ColorGlyph | BitmapGlyph
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

-- | The contours of this glyph at the loaded face's current coordinates.
glyphOutline :: Font -> Int -> GlyphOutline
glyphOutline = readOutline c_outline

{- | The contours of a glyph that a colour glyph clips or fills with (root
ADR 0596): as 'glyphOutline', also for a glyph that has colour paint.
-}
glyphLayerOutline :: Font -> Int -> GlyphOutline
glyphLayerOutline = readOutline c_layerOutline

readOutline :: (Ptr CFont -> Word32 -> Ptr (Ptr Int32) -> Ptr CSize -> Ptr Word32 -> IO CInt) -> Font -> Int -> GlyphOutline
readOutline c_read f gid = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  alloca $ \out -> alloca $ \count -> alloca $ \units -> do
    result <- c_read p (fromIntegral gid) out count units
    case result of
      0 -> bracket (peek out) free $ \buf -> do
        n <- fromIntegral <$> peek count
        u <- toInteger <$> peek units
        let point x y = (toInteger x % u, toInteger y % u)
            readSegments [] = Just []
            readSegments (tag : x : y : a : b : c : d : rest) = do
              s <- case tag of
                0 -> Just (OutlineMove (point x y))
                1 -> Just (OutlineLine (point x y))
                2 -> Just (OutlineQuad (point x y) (point a b))
                3 -> Just (OutlineCubic (point x y) (point a b) (point c d))
                4 -> Just OutlineClose
                _ -> Nothing
              (s :) <$> readSegments rest
            readSegments _ = Nothing
        maybe OutlineReadFailure OutlinePath . readSegments <$> peekArray (7 * n) buf
      1 -> pure (OutlineUnconvertible ColorGlyph)
      2 -> pure (OutlineUnconvertible BitmapGlyph)
      _ -> pure OutlineReadFailure

-- | What a colour glyph is painted from (root ADR 0596, root ADR 0594).
data ColourFormat = ColrV1 | ColrV0 | SvgColour | CbdtColour | SbixColour
  deriving stock (Eq, Ord, Show)

{- | A colour of a paint: an sRGB colour of the palette, not premultiplied,
its alpha already multiplied by the alpha of the paint; or the colour of
the text at the alpha of the paint.
-}
data PaintColour = PaletteColour !Word8 !Word8 !Word8 !Word8 | ForegroundColour !Double
  deriving stock (Eq, Ord, Show)

data ColourStop = ColourStop {csOffset :: !Double, csColour :: !PaintColour}
  deriving stock (Eq, Ord, Show)

data Extend = ExtendPad | ExtendRepeat | ExtendReflect
  deriving stock (Eq, Ord, Show)

{- | One paint command of a colour glyph, as sofel_paint_glyph gives it, in
font units with y up. A transform is (xx, yx, xy, yy, dx, dy): x' = xx x +
xy y + dx, y' = yx x + yy y + dy. Angles of a sweep are in radians.
-}
data PaintCommand
  = PushTransform !(Double, Double, Double, Double, Double, Double)
  | PopTransform
  | PushClipGlyph !Int
  | PushClipRectangle !(Double, Double, Double, Double)
  | PopClip
  | FillSolid !PaintColour
  | FillLinear !(Double, Double) !(Double, Double) !(Double, Double) !Extend ![ColourStop]
  | FillRadial !(Double, Double) !Double !(Double, Double) !Double !Extend ![ColourStop]
  | FillSweep !(Double, Double) !Double !Double !Extend ![ColourStop]
  | FillGlyph !Int !PaintColour
  | -- | a PNG (format 0), an SVG (1) or a gzip SVG (2), its pixel size and its extents in font units (x and y bearing, width and height)
    PaintImage !Int !ByteString !Int !Int !(Maybe (Int, Int, Int, Int))
  | PushGroup
  | -- | the composite mode of the group, 0 to 27 as in COLR
    PopGroup !Int
  | -- | a PaintColrGlyph that sofel could not paint (a cycle)
    PaintColourGlyphFailed !Int
  | PaintUnknown !Int
  deriving stock (Eq, Show)

data GlyphPaint = NoGlyphPaint | GlyphPaint !ColourFormat ![PaintCommand] | GlyphPaintFailure
  deriving stock (Eq, Show)

{- | The paint of a colour glyph at the loaded face's coordinates, palette 0
of CPAL and the largest strike of bitmaps (root ADR 0596). The commands
are copied from sofel's list, which is freed before this returns.
-}
glyphPaint :: Font -> Int -> GlyphPaint
glyphPaint f gid = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  alloca $ \cmds -> alloca $ \ncmds -> alloca $ \stops -> alloca $ \nstops -> alloca $ \bytes -> alloca $ \nbytes -> do
    result <- c_paintGlyph p (fromIntegral gid) cmds ncmds stops nstops bytes nbytes
    if result < 0
      then pure GlyphPaintFailure
      else bracket (peek cmds) free $ \cp -> bracket (peek stops) free $ \sp -> bracket (peek bytes) free $ \bp -> do
        n <- fromIntegral <$> peek ncmds
        ns <- fromIntegral <$> peek nstops
        nb <- fromIntegral <$> peek nbytes
        cs <- map realToFrac <$> peekArray (28 * n) cp
        ss <- map realToFrac <$> peekArray (7 * ns) sp
        bs <- BS.packCStringLen (castPtr bp, nb)
        let commands = decodePaint (chunks 28 cs) (chunks 7 ss) bs
        pure $ case (result :: CInt) of
          0 -> NoGlyphPaint
          1 -> GlyphPaint ColrV1 commands
          2 -> GlyphPaint ColrV0 commands
          3 -> GlyphPaint SvgColour commands
          4 -> GlyphPaint CbdtColour commands
          5 -> GlyphPaint SbixColour commands
          _ -> GlyphPaintFailure
  where
    chunks k xs = case splitAt k xs of
      ([], _) -> []
      (c, rest) -> c : chunks k rest

decodePaint :: [[Double]] -> [[Double]] -> ByteString -> [PaintCommand]
decodePaint commands stopRows bytes = go commands stopRows
  where
    go [] _ = []
    go (c : rest) ss =
      let n = int (c !! 25)
          (mine, others) = splitAt n ss
       in command c (map stop mine) : go rest others
    int = round :: Double -> Int
    colour pal r g b a alpha
      | int pal < 0 = ForegroundColour alpha
      | otherwise = PaletteColour (byte r) (byte g) (byte b) (byte a)
    byte = fromIntegral . int
    stop s = case s of
      [o, r, g, b, a, pal, alpha] -> ColourStop o (colour pal r g b a alpha)
      _ -> ColourStop 0 (ForegroundColour 0)
    extend m = case int m of
      1 -> ExtendRepeat
      2 -> ExtendReflect
      _ -> ExtendPad
    command c stops = case c of
      (kind : glyph : mode : pal : r : g : b : a : alpha : rest) ->
        let vs = take 9 rest
            v i = vs !! i
            ext = drop 9 rest
         in case int kind of
              0 -> PushTransform (v 0, v 1, v 2, v 3, v 4, v 5)
              1 -> PopTransform
              2 -> PushClipGlyph (int glyph)
              3 -> PushClipRectangle (v 0, v 1, v 2, v 3)
              4 -> PopClip
              5 -> FillSolid (colour pal r g b a alpha)
              6 -> FillLinear (v 0, v 1) (v 2, v 3) (v 4, v 5) (extend mode) stops
              7 -> FillRadial (v 0, v 1) (v 2) (v 3, v 4) (v 5) (extend mode) stops
              8 -> FillSweep (v 0, v 1) (v 2) (v 3) (extend mode) stops
              9 -> FillGlyph (int glyph) (colour pal r g b a alpha)
              10 -> case ext of
                (has : x : y : w : h : width : height : _ : offset : len : _) ->
                  PaintImage
                    (int mode)
                    (BS.take (int len) (BS.drop (int offset) bytes))
                    (int width)
                    (int height)
                    (if int has /= 0 then Just (int x, int y, int w, int h) else Nothing)
                _ -> PaintUnknown 10
              11 -> PushGroup
              12 -> PopGroup (int mode)
              13 -> PaintColourGlyphFailed (int glyph)
              k -> PaintUnknown k
      _ -> PaintUnknown (-1)

{- | Whether a font has glyphs of COLR, CBDT or sbix (root ADR 0596, root
ADR 0594), read once when its faces are made ready for drawing.
-}
fontHasColour :: Font -> IO Bool
fontHasColour f = withForeignPtr (fontPtr f) $ fmap (/= 0) . c_hasColour

data BitmapFormat = BitmapPng | BitmapJpeg
  deriving stock (Eq, Ord, Show)

{- | The image of a bitmap glyph (root ADR 0594), in pixels of its strike:
y up from the baseline, the bearings to the top left corner.
-}
data GlyphBitmap = GlyphBitmap
  { gbFormat :: !BitmapFormat,
    gbData :: !ByteString,
    gbWidth :: !Int,
    gbHeight :: !Int,
    gbBearingX :: !Int,
    gbBearingY :: !Int,
    gbAdvance :: !Int,
    gbVerticalBearingX :: !Int,
    gbVerticalBearingY :: !Int,
    gbVerticalAdvance :: !Int,
    gbPpemX :: !Int,
    gbPpemY :: !Int
  }
  deriving stock (Eq, Show)

{- | The PNG or JPEG of a glyph in the largest strike that has one, the
first of equal strikes, @dupe@ records of sbix followed (root ADR 0594).
-}
glyphBitmap :: Font -> Int -> Maybe GlyphBitmap
glyphBitmap f gid = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  alloca $ \out -> alloca $ \len -> allocaArray 10 $ \info -> do
    result <- c_glyphBitmap p (fromIntegral gid) out len info
    if result <= 0
      then pure Nothing
      else bracket (peek out) free $ \buf -> do
        n <- fromIntegral <$> peek len
        bytes <- BS.packCStringLen (castPtr buf, n)
        vs <- map fromIntegral <$> peekArray 10 info
        pure $ case vs of
          [w, h, bx, by, adv, vbx, vby, vadv, px, py] ->
            Just (GlyphBitmap (if result == 1 then BitmapPng else BitmapJpeg) bytes w h bx by adv vbx vby vadv px py)
          _ -> Nothing

{- | The CID of a glyph in a CID-keyed CFF font (the character code in the
PDF with Identity encodings); the glyph id in any other font, and for a
glyph id outside the font, as a 32-bit glyph id.
-}
glyphCid :: Font -> Int -> Int
glyphCid f gid = case fontCids f of
  Just cids | inRange (bounds cids) gid, let cid = cids ! gid, cid >= 0, cid <= 65535 -> cid
  _ -> fromIntegral (fromIntegral gid :: Word32)

-- | The glyph of a CID that occurs exactly once in a CID-keyed charset.
glyphForCid :: Font -> Int -> Maybe Int
glyphForCid f cid = fromMaybe Nothing (IntMap.lookup cid (fontCidGlyphs f))

-- | The glyph of an explicit format 14 mapping, including a default mapping.
variationGlyph :: Font -> Char -> Char -> Maybe Int
variationGlyph f base selector = unsafePerformIO $ withForeignPtr (fontPtr f) $ \p ->
  alloca $ \out -> do
    result <- c_variationGlyph p (fromIntegral (fromEnum base)) (fromIntegral (fromEnum selector)) out
    if result == 0 then Just . fromIntegral <$> peek out else pure Nothing

{- | A subset with only the glyphs (and .notdef), glyph ids kept (ADR 0002).
IO, called when the PDF is written (docs/adr ADR 0034).
-}
subsetFont :: Font -> [Int] -> IO (Maybe ByteString)
subsetFont f gids = withForeignPtr (fontPtr f) $ \p ->
  withArrayLen (map fromIntegral (Map.keys (Map.fromList [(g, ()) | g <- 0 : gids]))) $ \n arr ->
    alloca $ \lenPtr -> do
      out <- c_subset p arr (fromIntegral n) lenPtr
      if out == nullPtr
        then pure Nothing
        else bracket (pure out) c_free $ \o -> do
          len <- peek lenPtr
          Just <$> BS.packCStringLen (castPtr o, fromIntegral len)

-- | The six-letter subset prefix, from a hash of the glyph set (ADR 0002).
subsetTag :: [Int] -> Text
subsetTag gids =
  let set = Map.keys (Map.fromList [(g, ()) | g <- gids])
      h = foldl' (\acc g -> (acc `xor` fromIntegral g) * 1099511628211) (14695981039346656037 :: Word64) set
   in T.pack (take 6 (letters h))
  where
    letters x = toEnum (fromEnum 'A' + fromIntegral (x `mod` 26)) : letters (x `div` 26)

{- | The instance of a variable font that a role asks for (Golem ADR 0358):
a named instance of fvar, by its English subfamily name as it is written,
and the coordinates of axes by their tags, which override those of the
instance. The axes written neither by the instance nor by a coordinate are
at their defaults.
-}
data FontInstance = FontInstance
  { fiName :: !(Maybe Text),
    fiAxes :: ![(Text, Double)]
  }
  deriving stock (Eq, Ord, Show)

-- | No instance and no coordinate: the default of every axis.
defaultInstance :: FontInstance
defaultInstance = FontInstance Nothing []

-- | Why a font cannot be set at an instance (Golem ADR 0358).
data InstanceError
  = -- | the font has no named instance of the name (a font that is not variable has none)
    UnknownInstance !Text
  | -- | the font has no axis of the tag
    UnknownAxis !Text
  | -- | the value lies outside the minimum and the maximum of the axis
    AxisOutOfRange !Text !Double !(Double, Double)
  deriving stock (Eq, Show)

-- | An axis of fvar; the values are its 16.16 numbers.
data Axis = Axis
  { axisTag :: !Text,
    axisMinimum :: !Double,
    axisDefault :: !Double,
    axisMaximum :: !Double
  }
  deriving stock (Eq, Show)

-- | The holders of the coordinates (Golem ADR 0358, I1).
data CoordinatesUse
  = -- | the location used for shaping
    CoordinatesShaping
  | -- | the location used for metrics
    CoordinatesMetrics
  | -- | the input of the subset that the PDF embeds
    CoordinatesSubset
  deriving stock (Eq, Show)

{- | The coordinates of every axis, in the order of fvar, as 16.16 numbers;
or every reason the instance is not in the font, the name first and then
the axes in the order they are written.
-}
resolveInstance :: [(Text, Int32, Int32, Int32)] -> [(Text, [Int32])] -> FontInstance -> Either [InstanceError] [Int32]
resolveInstance axes named (FontInstance name written) =
  case nameErrors <> concatMap axisErrors written of
    [] -> Right [maybe base fixedOf (lookup tag written) | ((tag, _, _, _), base) <- zip axes start]
    errs -> Left errs
  where
    defaults = [d | (_, _, d, _) <- axes]
    start = maybe defaults (\n -> fromMaybe defaults (lookup n named)) name
    nameErrors = [UnknownInstance n | Just n <- [name], Nothing <- [lookup n named]]
    axisErrors (tag, v) = case [(lo, hi) | (t, lo, _, hi) <- axes, t == tag] of
      [] -> [UnknownAxis tag]
      (lo, hi) : _
        | v < fromFixed lo || v > fromFixed hi -> [AxisOutOfRange tag v (fromFixed lo, fromFixed hi)]
        | otherwise -> []
    -- in the precision of fvar; within the axis, so within Int32
    fixedOf v = fromInteger (round (toRational v * 65536))

fromFixed :: Int32 -> Double
fromFixed c = fromIntegral c / 65536

tagText :: Word32 -> Text
tagText w = T.pack [toEnum (fromIntegral ((w `shiftR` s) .&. 0xFF)) | s <- [24, 16, 8, 0]]

-- | The axes of fvar and the named instances with their English names.
readVariations :: Ptr CFont -> IO ([(Text, Int32, Int32, Int32)], [(Text, [Int32])])
readVariations p = do
  count <- fromIntegral <$> c_axes p nullPtr 0
  axes <- allocaArray (max 1 (4 * count)) $ \arr -> do
    _ <- c_axes p arr (fromIntegral count)
    vs <- peekArray (4 * count) arr
    pure [(tagText (fromIntegral t), lo, d, hi) | [t, lo, d, hi] <- chunks 4 vs]
  n <- fromIntegral <$> c_instances p nullPtr 0
  let per = 1 + count
  insts <- allocaArray (max 1 (per * n)) $ \arr -> do
    _ <- c_instances p arr (fromIntegral (per * n))
    vs <- peekArray (per * n) arr
    sequence [(,cs) <$> nameOf (fromIntegral i) | i : cs <- chunks per vs]
  pure (axes, insts)
  where
    chunks k xs = case splitAt k xs of
      (a, rest) | length a == k -> a : chunks k rest
      _ -> []
    nameOf i = do
      len <- c_name p i nullPtr 0
      allocaBytes (fromIntegral len + 1) $ \buf -> do
        _ <- c_name p i buf (len + 1)
        TE.decodeUtf8Lenient <$> BS.packCStringLen (buf, fromIntegral len)

{- | The coordinates as one of shaping, the metrics and the subset holds
them, as floats converted from the 16.16 values of fvar (Golem ADR
0358, I1). The subsetting coordinates are read from its input.

The tests use it to check invariant 1 of root ADR 0358; the product does
not use it (root ADR 0504).
-}
fontCoordinatesFor :: CoordinatesUse -> Font -> IO [(Text, Float)]
fontCoordinatesFor use f = withForeignPtr (fontPtr f) $ \p -> do
  let n = length (fontAxes f)
      which = case use of CoordinatesShaping -> 0; CoordinatesMetrics -> 1; CoordinatesSubset -> 2
  allocaArray (max 1 n) $ \arr -> do
    got <- fromIntegral <$> c_coordsFor p which arr (fromIntegral n)
    vs <- peekArray (max 0 (min n got)) arr
    pure (zip (map axisTag (fontAxes f)) [realToFrac v | v <- vs])

-- | The axes of fvar, in its order; none for a font that is not variable (Golem ADR 0358).
fontAxes :: Font -> [Axis]
fontAxes f = [Axis t (fromFixed lo) (fromFixed d) (fromFixed hi) | (t, lo, d, hi) <- fontAxisRecords f]

{- | The coordinates the font is set at, every axis in the order of fvar, in
the precision of fvar (16.16) (Golem ADR 0358).
-}
fontCoordinates :: Font -> [(Text, Double)]
fontCoordinates f = zip [t | (t, _, _, _) <- fontAxisRecords f] (map fromFixed (fontCoordinateValues f))

-- | English names of the font's named variable instances.
fontInstanceNames :: Font -> [Text]
fontInstanceNames = map fst . fontNamedInstances

-- | Resolve a named instance and its overrides in the same coordinates used when loading it.
fontInstanceCoordinates :: Font -> FontInstance -> Either [InstanceError] [(Text, Double)]
fontInstanceCoordinates f inst =
  zip [t | (t, _, _, _) <- fontAxisRecords f] . map fromFixed <$> resolveInstance (fontAxisRecords f) (fontNamedInstances f) inst

-- | Why the font cannot be set at the instance; none when it can (Golem ADR 0358).
fontInstanceErrors :: Font -> FontInstance -> [InstanceError]
fontInstanceErrors f inst = fromLeft [] (resolveInstance (fontAxisRecords f) (fontNamedInstances f) inst)

-- | One glyph piece of an extensible math glyph assembly (root ADR 0640).
data MathPart = MathPart
  { mpGlyph :: !Int,
    mpStart :: !Int,
    mpEnd :: !Int,
    mpAdvance :: !Int,
    mpExtender :: !Bool
  }
  deriving stock (Eq, Show)

-- | The OpenType MATH table of a font, read through sofel's @sofel_math_*@ functions in font units (root ADR 0640).
data MathTable = MathTable
  { mtConstant :: Int -> Int,
    mtItalics :: Int -> Int,
    mtTopAccent :: Int -> Maybe Int,
    mtExtended :: Int -> Bool,
    mtKern :: Int -> Int -> Int -> Int,
    mtVariants :: Bool -> Int -> [(Int, Int)],
    mtAssembly :: Bool -> Int -> ([MathPart], Int),
    mtMinOverlap :: Bool -> Int
  }

-- | The MATH table of a font, if it has one (root ADR 0640, root ADR 0758).
fontMathTable :: Font -> Maybe MathTable
fontMathTable f = case fontMathCache f of
  Nothing -> Nothing
  Just mc ->
    Just
      MathTable
        { mtConstant = \i -> if inRange (bounds (mcConstants mc)) i then mcConstants mc ! i else 0,
          mtItalics = \g ->
            let query = fromIntegral <$> withPtr (\p -> c_mathItalics p (fromIntegral g))
             in io $ if inGlyphRange g then memoIntMap (mcItalics mc) g query else query,
          mtTopAccent = \g ->
            let query = do
                  v <- withPtr (\p -> c_mathTopAccent p (fromIntegral g))
                  pure $ if v == minBound then Nothing else let !x = fromIntegral v in Just x
             in io $ if inGlyphRange g then memoIntMap (mcTopAccent mc) g query else query,
          mtExtended = \g ->
            let query = (/= 0) <$> withPtr (\p -> c_mathExtended p (fromIntegral g))
             in io $ if inGlyphRange g then memoIntMap (mcExtended mc) g query else query,
          mtKern = \g corner h ->
            let query = fromIntegral <$> withPtr (\p -> c_mathKern p (fromIntegral g) (fromIntegral corner) (fromIntegral h))
             in io $ if inGlyphRange g then memoKern (mcKern mc) (g, corner, h) query else query,
          mtVariants = \v g ->
            let query = withPtr $ \p -> allocaArray 64 $ \gs -> allocaArray 64 $ \as -> do
                  n <- c_mathVariants p (fromIntegral g) (if v then 1 else 0) gs as 64
                  glyphs <- map fromIntegral <$> peekArray (fromIntegral n) gs
                  advances <- map fromIntegral <$> peekArray (fromIntegral n) as
                  let xs = zip glyphs advances
                  foldr (\(a, b) r -> a `seq` b `seq` r) () xs `seq` pure xs
             in io $ if inGlyphRange g then memoIntMap (pickDir (mcVariants mc) v) g query else query,
          mtAssembly = \v g ->
            let query = withPtr $ \p -> allocaArray 64 $ \gs -> allocaArray 256 $ \vs -> alloca $ \ic -> do
                  n <- fromIntegral <$> c_mathAssembly p (fromIntegral g) (if v then 1 else 0) gs vs 64 ic
                  glyphs <- peekArray n gs
                  values <- peekArray (4 * n) vs
                  italic <- fromIntegral <$> peek ic
                  let part k gl = case map fromIntegral (take 4 (drop (4 * k) values)) of
                        [a, b, c, d] -> MathPart (fromIntegral gl) a b c (d /= (0 :: Int))
                        _ -> MathPart (fromIntegral gl) 0 0 0 False
                      parts = zipWith part [0 ..] glyphs
                  foldr seq () parts `seq` italic `seq` pure (parts, italic)
             in io $ if inGlyphRange g then memoIntMap (pickDir (mcAssembly mc) v) g query else query,
          mtMinOverlap = \v -> if v then snd (mcMinOverlap mc) else fst (mcMinOverlap mc)
        }
  where
    io :: IO a -> a
    io = unsafePerformIO
    withPtr :: (Ptr CFont -> IO a) -> IO a
    withPtr = withForeignPtr (fontPtr f)
    inGlyphRange :: Int -> Bool
    inGlyphRange g = g >= 0 && g < fontNumGlyphs f
    pickDir :: DirCache a -> Bool -> IORef (IntMap.IntMap a)
    pickDir dc v = if v then dcVert dc else dcHoriz dc
    memoIntMap :: IORef (IntMap.IntMap a) -> Int -> IO a -> IO a
    memoIntMap ref k compute = do
      m <- readIORef ref
      case IntMap.lookup k m of
        Just val -> pure val
        Nothing -> do
          !val <- compute
          atomicModifyIORef' ref $ \m' ->
            case IntMap.lookup k m' of
              Just existing -> (m', existing)
              Nothing -> (IntMap.insert k val m', val)
    memoKern :: IORef (Int, Map.Map (Int, Int, Int) Int) -> (Int, Int, Int) -> IO Int -> IO Int
    memoKern ref k compute = do
      (sz, m) <- readIORef ref
      case Map.lookup k m of
        Just val -> pure val
        Nothing -> do
          !val <- compute
          if sz >= mathKernCacheCap
            then pure val
            else atomicModifyIORef' ref $ \s@(sz', m') ->
              case Map.lookup k m' of
                Just existing -> (s, existing)
                Nothing
                  | sz' >= mathKernCacheCap -> (s, val)
                  | otherwise -> ((sz' + 1, Map.insert k val m'), val)

{- | Number of entries currently cached in @mtKern@, or @Nothing@ when the font has no @MATH@ table.
Exposed for tests of root ADR 0758 I2 and I6.
-}
fontMathKernCacheSize :: Font -> IO (Maybe Int)
fontMathKernCacheSize f = case fontMathCache f of
  Nothing -> pure Nothing
  Just mc -> Just . Map.size . snd <$> readIORef (mcKern mc)
