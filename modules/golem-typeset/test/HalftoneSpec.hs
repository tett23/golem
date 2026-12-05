module HalftoneSpec (halftoneTests) where

import Codec.Picture.Jpg qualified as Jpeg
import Codec.Picture.Png qualified as Png
import Codec.Picture.Types qualified as J
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text qualified as T
import Data.Word (Word8)
import Golem.Length qualified as L
import Golem.Pdf qualified as P
import Golem.Project.Style.Types (Halftone (..), HalftonePlate (..), ProcessInk (..), processInks)
import Golem.Syntax
import Golem.Typeset.Halftone
import Test.Tasty
import Test.Tasty.HUnit

halftoneTests :: TestTree
halftoneTests =
  testGroup
    "screened raster data"
    [ testCase "root ADR 0574 I3: the exact 10-cycle cutoff, minimum projected size and zero beat" $ do
        source <- cmyk (\_ _ -> J.PixelCMYK8 128 128 0 0) 8
        cases
          source
          [ ([100, 105, 100, 100], 864, inches (2 % 5), inches (2 % 5), Just (["C", "M"], "5")),
            ([100, 110, 100, 100], 880, inches (1 % 5) + 1, inches (1 % 5) + 1, Just (["C", "M"], "10")),
            ([100, 110, 100, 100], 880, inches (19 % 100), inches (19 % 100), Nothing),
            ([100, 111, 100, 100], 888, inches (1 % 5) + 1, inches (1 % 5) + 1, Nothing),
            ([100, 100, 100, 100], 800, inches (1 % 4), inches (1 % 4), Nothing),
            ([100, 108, 100, 100], 864, inches (1 % 4), inches (1 % 16), Just (["C", "M"], "8"))
          ],
      testCase "root ADR 0574 I3: three inks produce a beat outside the pairwise range" $ do
        source <- cmyk (\_ _ -> J.PixelCMYK8 128 128 128 0) 8
        cases source [([100, 120, 215, 100], 1720, inches 1, inches 1, Just (["C", "M", "Y"], "5"))],
      testCase "root ADR 0574 I3: four inks produce a beat outside the two- and three-ink ranges" $ do
        source <- cmyk (\_ _ -> J.PixelCMYK8 128 128 128 128) 8
        cases source [([100, 130, 155, 190], 1520, inches (1 % 2), inches (1 % 2), Just (["C", "M", "Y", "K"], "5"))],
      testCase "root ADR 0574 I3: intermediate inks in different pixels do not overlap" $ do
        source <- cmyk (\x _ -> if x < 8 then J.PixelCMYK8 128 0 0 0 else J.PixelCMYK8 0 128 0 0) 16
        cases source [([100, 105, 100, 100], 864, inches (1 % 2), inches (1 % 2), Nothing)],
      testCase "root ADR 0574 I2: gray PNG and JPEG only use K and size the output after placement" $ do
        let png = BL.toStrict (Png.encodePng (J.generateImage (\x _ -> if x < 8 then 0 else 255 :: Word8) 16 8))
            jpg = BL.toStrict (Jpeg.encodeDirectJpegAtQualityWithMetadata 100 mempty (J.generateImage (\x _ -> if x < 8 then 0 else 255 :: Word8) 16 8))
            -- C is present but unused and would violate the DPI ratio.
            preset = Halftone 300 (Map.fromList [(Cyan, HalftonePlate 300 0 (0, 0)), (Black, HalftonePlate 37 0 (0, 0))])
        forM_ [png, jpg] $ \bytes -> do
          source <- readImage bytes
          (a, _) <- accepted =<< halftoneImage Nothing preset (inches (1 % 8), inches (1 % 16)) source
          (b, _) <- accepted =<< halftoneImage Nothing preset (inches (1 % 4), inches (1 % 8)) source
          (P.imgWidth a, P.imgHeight a) @?= (38, 19)
          (P.imgWidth b, P.imgHeight b) @?= (75, 38)
          BS.take 4 (P.imgData a) @?= BS.pack [0, 0, 0, 255]
          BS.take 4 (BS.drop (37 * 4) (P.imgData a)) @?= BS.replicate 4 0,
      testCase "root ADR 0574 I2: four CMYK plates and eight output pixels per period are required" $ do
        source <- cmyk (\_ _ -> J.PixelCMYK8 128 128 0 0) 8
        let size = (inches (1 % 8), inches (1 % 8))
        failure "版の設定" =<< halftoneImage Nothing (Halftone 800 Map.empty) size source
        failure "8 倍以上" =<< halftoneImage Nothing (screens 799 [100, 100, 100, 100]) size source
        _ <- accepted =<< halftoneImage Nothing (screens 800 [100, 100, 100, 100]) size source
        pure (),
      testCase "root ADR 0574 I2: the two pixel bounds are checked before their buffers" $ do
        let empty = P.ImageData 4096 4096 8 P.CsGray Nothing BS.empty False False Nothing
            valid = P.ImageData 1 1 8 P.CsGray Nothing (BS.singleton 128) False False Nothing
            preset = Halftone 1024 (Map.singleton Black (HalftonePlate 100 0 (0, 0)))
            tiny = (inches (1 % 64), inches (1 % 64))
        failure "途中" =<< halftoneImage Nothing preset tiny empty
        failure "元画像は 2^24" =<< halftoneImage Nothing preset tiny (empty {P.imgWidth = 4097})
        failure "版の設定" =<< halftoneImage Nothing (preset {htPlates = Map.empty}) (inches 4, inches 4) valid
        failure "網点に変換した画像は 2^24" =<< halftoneImage Nothing preset (inches 4 + 1, inches 4) valid
    ]
  where
    cases source specs = forM_ specs $ \(lpis, dpi, w, h, expected) -> do
      (_, m) <- accepted =<< halftoneImage Nothing (screens dpi lpis) (w, h) source
      let result = do
            reported <- moireNotice (mkSpan (FileId 1) 0 1) "press" <$> m
            FactTexts inks <- lookup "inks" (diagFacts reported)
            FactText hz <- lookup "cycles-per-inch" (diagFacts reported)
            pure (inks, hz)
      result @?= expected
    inches = L.toSp L.In

screens :: Int -> [Integer] -> Halftone
screens dpi frequencies = Halftone dpi (Map.fromList (zipWith (\(_, ink) lpi -> (ink, HalftonePlate lpi 0 (0, 0))) processInks frequencies))

cmyk :: (Int -> Int -> J.PixelCMYK8) -> Int -> IO P.ImageData
cmyk f w = readImage (BL.toStrict (Jpeg.encodeDirectJpegAtQualityWithMetadata 100 mempty (J.generateImage f w 8)))

readImage :: BS.ByteString -> IO P.ImageData
readImage = either assertFailure pure . P.readImage

accepted :: Either T.Text a -> IO a
accepted = either (assertFailure . T.unpack) pure

failure :: T.Text -> Either T.Text a -> Assertion
failure expected = \case
  Left why -> assertBool (T.unpack why) (expected `T.isInfixOf` why)
  Right _ -> assertFailure "screening should have failed"
