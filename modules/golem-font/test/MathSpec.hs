{-# LANGUAGE ForeignFunctionInterface #-}

{- | Tests for memoized OpenType MATH table queries (root ADR 0758).

Invariants I1, I2, I4, I5, and I6 are checked here; I3 (concurrent queries)
lives in "ConcurrencySpec".
-}
module MathSpec (mathTests) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString.Unsafe qualified as BU
import Data.Int (Int32)
import Data.Maybe (isNothing)
import Data.Word (Word32, Word8)
import Foreign.C.Types (CInt (..), CSize (..))
import Foreign.Marshal.Alloc (alloca)
import Foreign.Marshal.Array (allocaArray, peekArray, withArrayLen)
import Foreign.Ptr (Ptr, castPtr)
import Foreign.Storable (peek)
import Golem.Font
import NumGlyphs (numGlyphs)
import Test.Tasty
import Test.Tasty.HUnit

foreign import ccall safe "golem_test_math_has"
  c_testMathHas :: Ptr Word8 -> CSize -> IO CInt

foreign import ccall safe "golem_test_math_constant"
  c_testMathConstant :: Ptr Word8 -> CSize -> Word32 -> IO Int32

foreign import ccall safe "golem_test_math_italics"
  c_testMathItalics :: Ptr Word8 -> CSize -> Word32 -> IO Int32

foreign import ccall safe "golem_test_math_top_accent"
  c_testMathTopAccent :: Ptr Word8 -> CSize -> Word32 -> IO Int32

foreign import ccall safe "golem_test_math_extended"
  c_testMathExtended :: Ptr Word8 -> CSize -> Word32 -> IO CInt

foreign import ccall safe "golem_test_math_kern"
  c_testMathKern :: Ptr Word8 -> CSize -> Word32 -> Int32 -> Int32 -> IO Int32

foreign import ccall safe "golem_test_math_min_overlap"
  c_testMathMinOverlap :: Ptr Word8 -> CSize -> Int32 -> IO Int32

foreign import ccall safe "golem_test_math_variants"
  c_testMathVariants :: Ptr Word8 -> CSize -> Word32 -> Int32 -> Ptr Word32 -> Ptr Int32 -> CInt -> IO CInt

foreign import ccall safe "golem_test_math_assembly"
  c_testMathAssembly :: Ptr Word8 -> CSize -> Word32 -> Int32 -> Ptr Word32 -> Ptr Int32 -> CInt -> Ptr Int32 -> IO CInt

foreign import ccall safe "golem_test_math_kern_batch"
  c_testMathKernBatch :: Ptr Word8 -> CSize -> Word32 -> Int32 -> Ptr Int32 -> Ptr Int32 -> CInt -> IO Int32

withBytes :: ByteString -> (Ptr Word8 -> CSize -> IO a) -> IO a
withBytes bs f = BU.unsafeUseAsCStringLen bs $ \(p, n) -> f (castPtr p) (fromIntegral n)

directHas :: ByteString -> IO Bool
directHas bs = withBytes bs $ \p n -> (/= 0) <$> c_testMathHas p n

directConstant :: ByteString -> Int -> IO Int
directConstant bs i = withBytes bs $ \p n -> fromIntegral <$> c_testMathConstant p n (fromIntegral i)

directItalics :: ByteString -> Int -> IO Int
directItalics bs g = withBytes bs $ \p n -> fromIntegral <$> c_testMathItalics p n (fromIntegral g)

directTopAccent :: ByteString -> Int -> IO (Maybe Int)
directTopAccent bs g = withBytes bs $ \p n -> do
  v <- c_testMathTopAccent p n (fromIntegral g)
  pure (if v == minBound then Nothing else Just (fromIntegral v))

directExtended :: ByteString -> Int -> IO Bool
directExtended bs g = withBytes bs $ \p n -> (/= 0) <$> c_testMathExtended p n (fromIntegral g)

directKern :: ByteString -> Int -> Int -> Int -> IO Int
directKern bs g corner h = withBytes bs $ \p n ->
  fromIntegral <$> c_testMathKern p n (fromIntegral g) (fromIntegral corner) (fromIntegral h)

directMinOverlap :: ByteString -> Bool -> IO Int
directMinOverlap bs v = withBytes bs $ \p n ->
  fromIntegral <$> c_testMathMinOverlap p n (if v then 1 else 0)

directVariants :: ByteString -> Bool -> Int -> IO [(Int, Int)]
directVariants bs v g = withBytes bs $ \p n -> allocaArray 64 $ \gs -> allocaArray 64 $ \as -> do
  count <- fromIntegral <$> c_testMathVariants p n (fromIntegral g) (if v then 1 else 0) gs as 64
  glyphs <- map fromIntegral <$> peekArray count gs
  advs <- map fromIntegral <$> peekArray count as
  pure (zip glyphs advs)

directAssembly :: ByteString -> Bool -> Int -> IO ([MathPart], Int)
directAssembly bs v g = withBytes bs $ \p n -> allocaArray 64 $ \gs -> allocaArray 256 $ \vs -> alloca $ \ic -> do
  count <- fromIntegral <$> c_testMathAssembly p n (fromIntegral g) (if v then 1 else 0) gs vs 64 ic
  glyphs <- peekArray count gs
  values <- peekArray (4 * count) vs
  italic <- peek ic
  let part k gl = case map fromIntegral (take 4 (drop (4 * k) values)) of
        [a, b, c, d] -> MathPart (fromIntegral gl) a b c (d /= (0 :: Int))
        _ -> MathPart (fromIntegral gl) 0 0 0 False
  pure (zipWith part [0 ..] glyphs, fromIntegral italic)

directKernBatch :: ByteString -> Int -> Int -> [Int] -> IO [Int]
directKernBatch bs g corner heights = withBytes bs $ \p n ->
  withArrayLen (map fromIntegral heights) $ \len hs ->
    allocaArray len $ \out -> do
      rc <- c_testMathKernBatch p n (fromIntegral g) (fromIntegral corner) hs out (fromIntegral len)
      rc @?= 0
      map fromIntegral <$> peekArray len out

requireMathTable :: Font -> IO MathTable
requireMathTable f = case fontMathTable f of
  Just mt -> pure mt
  Nothing -> assertFailure "expected STIX2Math.otf to have a MATH table" >> fail "unreachable"

mathGlyphSample :: Font -> [Int]
mathGlyphSample f =
  let texts = ["x", "f", "α", "∫", "∑", "(", ")", "[", "]", "{", "}", "√", "←", "→", "̂", "̃"]
      shaped = concatMap (\t -> [g | (g, _, _) <- shapeUnits f (shapeRequest t)]) texts
   in 0 : shaped

mathTests :: Font -> Font -> TestTree
mathTests nonMath mathFont =
  testGroup
    "MATH table memoization (root ADR 0758)"
    [ testCase "root ADR 0758 I1: memoized MathTable matches direct FFI" $ do
        let bs = fontBytes mathFont
            gids = mathGlyphSample mathFont
        has <- directHas bs
        assertBool "direct sofel_math_has_data" has
        mt <- requireMathTable mathFont
        -- Run twice so both cold fill and cached hit paths are verified.
        forM_ [1 :: Int, 2] $ \roundNo -> do
          let label s = "round " <> show roundNo <> ": " <> s
          forM_ [0 .. 55] $ \i -> do
            expected <- directConstant bs i
            assertEqual (label ("mtConstant " <> show i)) expected (mtConstant mt i)
          forM_ [False, True] $ \v -> do
            expected <- directMinOverlap bs v
            assertEqual (label ("mtMinOverlap " <> show v)) expected (mtMinOverlap mt v)
          forM_ gids $ \g -> do
            expIt <- directItalics bs g
            expTa <- directTopAccent bs g
            expEx <- directExtended bs g
            assertEqual (label ("mtItalics " <> show g)) expIt (mtItalics mt g)
            assertEqual (label ("mtTopAccent " <> show g)) expTa (mtTopAccent mt g)
            assertEqual (label ("mtExtended " <> show g)) expEx (mtExtended mt g)
            forM_ [0 .. 3] $ \corner ->
              forM_ [-200, 0, 200, 600] $ \h -> do
                expK <- directKern bs g corner h
                assertEqual (label ("mtKern " <> show (g, corner, h))) expK (mtKern mt g corner h)
            forM_ [False, True] $ \v -> do
              expVar <- directVariants bs v g
              expAsm <- directAssembly bs v g
              assertEqual (label ("mtVariants " <> show (v, g))) expVar (mtVariants mt v g)
              assertEqual (label ("mtAssembly " <> show (v, g))) expAsm (mtAssembly mt v g),
      testCase "root ADR 0758 I2: non-math font returns Nothing" $ do
        assertBool "fontMathTable is Nothing" (isNothing (fontMathTable nonMath))
        sz <- fontMathKernCacheSize nonMath
        sz @?= Nothing,
      testCase "root ADR 0758 I4: repeated fontMathTable shares cache" $ do
        -- Fresh font instance so cache size starts at 0.
        fresh <- loadFont (fontBytes mathFont) >>= either (fail . show) pure
        mt1 <- requireMathTable fresh
        mt2 <- requireMathTable fresh
        sz0 <- fontMathKernCacheSize fresh
        sz0 @?= Just 0
        let g = case mathGlyphSample fresh of
              (_ : x : _) -> x
              _ -> 0
        map (mtConstant mt1) [0 .. 55] @?= map (mtConstant mt2) [0 .. 55]
        map (mtMinOverlap mt1) [False, True] @?= map (mtMinOverlap mt2) [False, True]
        mtItalics mt1 g @?= mtItalics mt2 g
        mtTopAccent mt1 g @?= mtTopAccent mt2 g
        mtExtended mt1 g @?= mtExtended mt2 g
        mtVariants mt1 False g @?= mtVariants mt2 False g
        mtVariants mt1 True g @?= mtVariants mt2 True g
        mtAssembly mt1 False g @?= mtAssembly mt2 False g
        mtAssembly mt1 True g @?= mtAssembly mt2 True g
        let v1 = mtKern mt1 g 0 123
        v1 `seq` pure ()
        sz1 <- fontMathKernCacheSize fresh
        sz1 @?= Just 1
        let v2 = mtKern mt2 g 0 123
        v2 @?= v1
        sz2 <- fontMathKernCacheSize fresh
        sz2 @?= Just 1,
      testCase "root ADR 0758 I5: out-of-range glyph and constant indices" $ do
        fresh <- loadFont (fontBytes mathFont) >>= either (fail . show) pure
        n <- numGlyphs fresh
        mt <- requireMathTable fresh
        mtConstant mt (-1) @?= 0
        mtConstant mt 56 @?= 0
        mtConstant mt 1000 @?= 0
        forM_ [-1, -100, n, n + 100] $ \g -> do
          -- Matches uncached direct sofel_math_* output without inserting into caches.
          -- Note: pinned sofel returns advance/2 (0) instead of INT32_MIN for out-of-range
          -- top_accent_attachment, so directTopAccent is Just 0.
          expTa <- directTopAccent (fontBytes fresh) g
          mtItalics mt g @?= 0
          mtTopAccent mt g @?= expTa
          mtExtended mt g @?= False
          mtKern mt g 0 100 @?= 0
          mtVariants mt False g @?= []
          mtVariants mt True g @?= []
          mtAssembly mt False g @?= ([], 0)
          mtAssembly mt True g @?= ([], 0)
        sz <- fontMathKernCacheSize fresh
        sz @?= Just 0,
      testCase "root ADR 0758 I6: mtKern cache stays bounded" $ do
        fresh <- loadFont (fontBytes mathFont) >>= either (fail . show) pure
        mt <- requireMathTable fresh
        let g = case mathGlyphSample fresh of
              (_ : x : _) -> x
              _ -> 0
            heights = [0 .. 4999]
            actual = map (mtKern mt g 0) heights
        expected <- directKernBatch (fontBytes fresh) g 0 heights
        actual @?= expected
        sz <- fontMathKernCacheSize fresh
        case sz of
          Nothing -> assertFailure "expected Just cache size for MATH font"
          Just count -> assertBool ("expected mtKern cache size <= 4096, got " <> show count) (count <= 4096 && count > 0)
    ]
