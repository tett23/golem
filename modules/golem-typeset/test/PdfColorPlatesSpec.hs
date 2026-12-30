{- | Imported PDF figures on the plates of a swatch (root ADR 0837): the
operators, images, shadings and masks take the colour space of the plates,
and what plates cannot have is named.
-}
module PdfColorPlatesSpec (pdfColorPlatesTests) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Maybe (isJust)
import Data.Text qualified as T
import Golem.Doc.Drawing (PrintInks (..))
import Golem.Pdf qualified as P
import Golem.Typeset.PdfColor (PlatedPage (..), plateImportedPage, repaintPlates)
import Test.Tasty
import Test.Tasty.HUnit

-- | Half of gold and all of silver, whose fills overprint.
both :: PrintInks
both = PrintInks [("Gold", (0, 20000, 50000, 0), 32768), ("Silver", (0, 0, 0, 30000), 65535)] False True 0

gold :: PrintInks
gold = PrintInks [("Gold", (0, 20000, 50000, 0), 65535)] False False 0

pdfColorPlatesTests :: [TestTree]
pdfColorPlatesTests =
  [ testCase "root ADR 0837 I1: fills, strokes and the colour at the start are on the plates, and a gs of the figure does not undo the overprint" $ do
      p <- plated both (page "1 0 0 rg 0 0 1 1 re f 1 0 0 RG /S gs 0 0 m 1 1 l S" [("ExtGState", P.ODict [("S", P.ODict [("LW", P.OInt 2), ("OP", P.OBool True)])])] [])
      let ends = [last (BS.split 32 l) | l <- BS.split 10 (P.ipContent p), not (BS.null l)]
      filter (`elem` ["scn", "SCN", "gs"]) ends @?= ["gs", "scn", "SCN", "scn", "SCN", "gs", "gs"]
      assertBool "no process colour" (not (any (`BS.isInfixOf` P.ipContent p) [" k", " K"]))
      let spaces = [names | (_, P.OArr (P.OName "DeviceN" : P.OArr names : _)) <- P.ipObjects p]
      spaces @?= [[P.OName "Gold", P.OName "Silver"]]
      P.ipColors p @?= [],
    testCase "root ADR 0840 I2, I6: the black of a plate has its tints, knocks out whatever the figure sets, and takes shadings and images" $ do
      let black resources objects content = either (assertFailure . T.unpack) pure (repaintPlates (P.BlackTint 32768) (page content resources objects))
      p <- black [("ExtGState", P.ODict [("S", P.ODict [("OP", P.OBool True)])])] [] "/S gs 0 g 0 0 1 1 re f 1 g 0 0 1 1 re f"
      let ends = [last (BS.split 32 l) | l <- BS.split 10 (P.ipContent p), not (BS.null l)]
      filter (`elem` ["k", "K", "scn", "SCN", "gs"]) ends @?= ["gs", "k", "K", "gs", "gs", "k", "k"]
      [l | l <- BS.split 10 (P.ipContent p), " k" `BS.isSuffixOf` l] @?= ["0 0 0 0.50000763 k", "0 0 0 0.50000763 k", "0 0 0 0 k"]
      [lookup "OP" fields | (key, P.ODict fields) <- P.ipObjects p, key < 0, isJust (lookup "OPM" fields)] @?= [Just (P.OBool False)]
      shaded <- black [("Shading", P.ODict [("Sh", P.ORef 9)])] [(9, axial [0] [1])] "/Sh sh"
      [space | (key, P.ODict fields) <- P.ipObjects shaded, key < 0, Just _ <- [lookup "Coords" fields], Just space <- [lookup "ColorSpace" fields]] @?= [P.OName "DeviceCMYK"]
      placed <- black [("XObject", P.ODict [("Im", P.ORef 1)])] [(1, P.OStream (imageFields 2 1) (BS.pack [0, 255]))] "/Im Do"
      [(lookup "ColorSpace" fields, bytes) | (key, P.OStream fields bytes) <- P.ipObjects placed, key < 0] @?= [(Just (P.OName "DeviceCMYK"), BS.pack [0, 0, 0, 128, 0, 0, 0, 0])],
    testCase "root ADR 0837 I1: a tone is the swatch at black and none at white, in proportion between" $
      forM_ [("0", "1"), ("0.25", "0.75"), ("1", "0")] $ \(level, amount) -> do
        p <- plated gold (page (level <> " g 0 0 1 1 re f") [] [])
        assertBool (show (level, P.ipContent p)) ((" " <> amount <> " scn\n") `BS.isInfixOf` (P.ipContent p <> "\n")),
    testCase "root ADR 0837 I1: a gray shading is of the plates" $ do
      p <- plated gold (page "/Sh sh" [("Shading", P.ODict [("Sh", P.ORef 9)])] [(9, axial [0] [1])])
      [numbers c | (key, P.ODict fields) <- P.ipObjects p, key < 0, Just _ <- [lookup "Coords" fields], Just (P.ODict function) <- [lookup "Function" fields], Just c <- [lookup "C0" function, lookup "C1" function]] @?= [[1], [0]]
      [space | (key, P.ODict fields) <- P.ipObjects p, key < 0, Just _ <- [lookup "Coords" fields], Just space <- [lookup "ColorSpace" fields]] @?= [P.ORef at | (at, P.OArr (P.OName "Separation" : _)) <- P.ipObjects p],
    testCase "root ADR 0837 I1: a colour key mask is a stencil, not a soft mask" $ do
      let image = P.OStream (imageFields 2 1 <> [("Mask", P.OArr (map P.OInt [255, 255]))]) (BS.pack [0, 255])
      p <- plated gold (page "/Im Do" [("XObject", P.ODict [("Im", P.ORef 1)])] [(1, image)])
      let images = [fields | (key, P.OStream fields _) <- P.ipObjects p, key < 0, isJust (lookup "ColorSpace" fields)]
      map (lookup "SMask") images @?= [Nothing]
      [bytes | fields <- images, Just (P.ORef key) <- [lookup "Mask" fields], (key', P.OStream stencil bytes) <- P.ipObjects p, key == key', lookup "ImageMask" stencil == Just (P.OBool True)] @?= [BS.pack [0x40]],
    testCase "root ADR 0837 I1: what plates cannot have is named for a figure of one colour, and left alone in one of many" $ do
      let state fields = [("ExtGState", P.ODict [("S", P.ODict fields)])]
          soft = P.ODict [("S", P.OName "Luminosity"), ("G", P.ORef 5)]
          group = (5, P.OStream [("Type", P.OName "XObject"), ("Subtype", P.OName "Form"), ("BBox", P.OArr (map P.OInt [0, 0, 1, 1])), ("Group", P.ODict [("S", P.OName "Transparency"), ("CS", P.OName "DeviceGray")]), ("Resources", P.ODict [])] "1 g 0 0 1 1 re f")
          cases =
            [ ("不透明度", page "/S gs 0 g 0 0 1 1 re f" (state [("ca", P.OReal "0.99")]) []),
              ("Multiply", page "/S gs 0 g 0 0 1 1 re f" (state [("BM", P.OName "Multiply")]) []),
              ("soft mask", page "/S gs 0 g 0 0 1 1 re f" (state [("SMask", soft)]) [group]),
              ("Tiling Pattern", page "/Pattern cs /P scn 0 0 1 1 re f" [("Pattern", P.ODict [("P", P.ORef 5)])] [(5, tiling)])
            ]
      forM_ cases $ \(what, figure) -> do
        case plateImportedPage gold figure of
          Right (PlatesUnfit why) -> assertBool (T.unpack why) (what `T.isInfixOf` why)
          other -> assertFailure (T.unpack what <> ": " <> described other)
      -- an opacity set and not painted with, and one of the stroke for a fill, are no reason
      forM_ [page "q /S gs Q 0 g 0 0 1 1 re f" (state [("ca", P.OReal "0.5")]) [], page "/S gs 0 g 0 0 1 1 re f" (state [("CA", P.OReal "0.5")]) []] (plated gold)
      case plateImportedPage gold (page "/S gs 0 g 0 0 1 1 re f 1 0 0 rg 0 0 1 1 re f" (state [("ca", P.OReal "0.5")]) []) of
        Right PlatesUnused -> pure ()
        other -> assertFailure (described other)
  ]
  where
    numbers = \case
      P.OArr values -> [n | value <- values, Just n <- [number value]]
      _ -> []
    number = \case
      P.OInt n -> Just (fromInteger n :: Double)
      P.OReal t -> case reads (T.unpack t) of
        [(n, "")] -> Just n
        _ -> Nothing
      _ -> Nothing

plated :: PrintInks -> P.ImportedPage -> IO P.ImportedPage
plated inks figure = case plateImportedPage inks figure of
  Right (OnPlates p) -> pure p
  other -> assertFailure (described other)

described :: Either T.Text PlatedPage -> String
described = \case
  Left why -> "G08113: " <> T.unpack why
  Right PlatesUnused -> "not of one colour"
  Right (PlatesUnfit why) -> "G08160: " <> T.unpack why
  Right (OnPlates p) -> show p

page :: ByteString -> [(T.Text, P.ObjOf P.ObjNum)] -> [(P.ObjNum, P.ObjOf P.ObjNum)] -> P.ImportedPage
page content resources objects = P.ImportedPage "source" 1 (0, 0, 30, 10) 0 (30, 10) (P.ODict resources) Nothing content objects [P.UseGray] 0 Nothing

axial :: [Integer] -> [Integer] -> P.ObjOf P.ObjNum
axial c0 c1 = P.ODict [("ShadingType", P.OInt 2), ("ColorSpace", P.OName "DeviceGray"), ("Coords", P.OArr (map P.OInt [0, 0, 1, 0])), ("Function", P.ODict [("FunctionType", P.OInt 2), ("Domain", P.OArr (map P.OInt [0, 1])), ("C0", P.OArr (map P.OInt c0)), ("C1", P.OArr (map P.OInt c1)), ("N", P.OInt 1)])]

tiling :: P.ObjOf P.ObjNum
tiling = P.OStream [("Type", P.OName "Pattern"), ("PatternType", P.OInt 1), ("PaintType", P.OInt 1), ("TilingType", P.OInt 1), ("BBox", P.OArr (map P.OInt [0, 0, 5, 5])), ("XStep", P.OInt 5), ("YStep", P.OInt 5), ("Resources", P.ODict [])] "0 g 0 0 1 1 re f"

imageFields :: Integer -> Integer -> [(T.Text, P.ObjOf P.ObjNum)]
imageFields w h = [("Type", P.OName "XObject"), ("Subtype", P.OName "Image"), ("Width", P.OInt w), ("Height", P.OInt h), ("BitsPerComponent", P.OInt 8), ("ColorSpace", P.OName "DeviceGray")]
