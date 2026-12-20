{- | Tests for root ADR 0757 (sofel_shape_plan_t cache and buffer pool). -}
module ShapeCacheSpec (shapeCacheTests) where

import Data.ByteString (ByteString)
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Word (Word8)
import Foreign.C.Types (CInt (..), CSize (..))
import Foreign.Ptr (Ptr, castPtr)
import Golem.Font
import Test.Tasty
import Test.Tasty.HUnit

foreign import ccall safe "golem_test_shape_cache_i3_eviction"
  c_i3Eviction :: Ptr Word8 -> CSize -> IO CInt

foreign import ccall safe "golem_test_shape_cache_i3_concurrency"
  c_i3Concurrency :: Ptr Word8 -> CSize -> IO CInt

foreign import ccall safe "golem_test_shape_cache_i4_set_coords"
  c_i4SetCoords :: Ptr Word8 -> CSize -> IO CInt

foreign import ccall safe "golem_test_shape_cache_i5_lang_key"
  c_i5LangKey :: Ptr Word8 -> CSize -> IO CInt

foreign import ccall safe "golem_test_shape_cache_i6_boundaries"
  c_i6Boundaries :: Ptr Word8 -> CSize -> IO CInt

runCheck :: (Ptr Word8 -> CSize -> IO CInt) -> ByteString -> IO Int
runCheck fn bs =
  unsafeUseAsCStringLen bs $ \(p, n) ->
    fromIntegral <$> fn (castPtr p) (fromIntegral n)

shapeCacheTests :: Font -> ByteString -> ByteString -> TestTree
shapeCacheTests noto sansBytes serifBytes =
  testGroup
    "shape plan cache and buffer pool (root ADR 0757)"
    [ testCase "root ADR 0757 I1: cached shapeUnits matches uncached output" $ do
        let reqs =
              [ (shapeRequest "「日本語の組版」、ー。") {srFeatures = ["palt"], srLanguage = "ja"},
                (shapeRequest "「日本語の組版」、ー。") {srDirection = Vertical, srFeatures = ["vpal"], srLanguage = "ja"},
                (shapeRequest "office AVA Typography") {srFeatures = ["-liga"], srLanguage = "en"},
                (shapeRequest "office AVA Typography") {srFeatures = ["ssty=1"], srLanguage = ""},
                (shapeRequest "'CURTAIN") {srLanguage = ""}
              ]
            firstRun = map (shapeUnits noto) reqs
            secondRun = map (shapeUnits noto) reqs
            thirdRun = map (shapeUnits noto) reqs
        secondRun @?= firstRun
        thirdRun @?= firstRun,
      testCase "root ADR 0757 I3: plan cache eviction and buffer pool bounds" $ do
        rcEv <- runCheck c_i3Eviction sansBytes
        rcEv @?= 0
        rcConc <- runCheck c_i3Concurrency (fontBytes noto)
        rcConc @?= 0,
      testCase "root ADR 0757 I4: set_coords invalidates cached shape plans" $ do
        rc <- runCheck c_i4SetCoords serifBytes
        rc @?= 0,
      testCase "root ADR 0757 I5: unspecified language stays distinct" $ do
        rc <- runCheck c_i5LangKey (fontBytes noto)
        rc @?= 0,
      testCase "root ADR 0757 I6: buffer reuse boundaries and error paths" $ do
        rc <- runCheck c_i6Boundaries sansBytes
        rc @?= 0
    ]
