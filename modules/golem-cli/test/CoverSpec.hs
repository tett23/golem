module CoverSpec (coverTests) where

import Data.Aeson (Value (..), eitherDecodeStrict', object, toJSON, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Ratio ((%))
import Data.Text qualified as T
import Golem.Cli.Cover.Config
import Golem.Pdf qualified as Pdf
import Numeric (showHex)
import System.Directory (createDirectory, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

coverTests :: TestTree
coverTests =
  testGroup
    "golem cover (root ADR 0697)"
    [ testGroup
        "root ADR 0697 I1: calculate the spine from physical leaves"
        [ testCase "97 and 98 pages use 49 leaves, with a signed correction" $ do
            width (automatic "97" "") >>= (@?= 49 % 10)
            width (automatic "98" ", \"adjustmentMm\": 0.125") >>= (@?= 201 % 40)
            width (automatic "97" ", \"adjustmentMm\": -0.1") >>= (@?= 24 % 5),
          testCase "an explicit decimal does not require paper thickness" $
            checked (config "cover" "left" "" "{\"widthMm\": 4.125}" []) >>= (@?= 33 % 8) . planSpineMm,
          testCase "automatic spine requires thickness and positive physical pages and width" $ do
            rejects "thicknessMm" (config "cover" "left" "" (automatic "97" "") [])
            rejects "bodyPages" (config "cover" "left" thickness (automatic "0" "") [])
            rejects "bodyPages" (config "cover" "left" thickness (automatic "1.5" "") [])
            rejects "spine" (config "cover" "left" thickness (automatic "2" ", \"adjustmentMm\": -1") [])
        ],
      testGroup
        "root ADR 0697 I2, I3: resolve panels and validate trim boxes"
        [ testCase "binding reverses the panel order while keeping each panel's width" $ do
            right <- checked (config "jacket" "right" thickness explicit jacket)
            left <- checked (config "jacket" "left" thickness explicit jacket)
            planPanels right
              @?= zip ["front-flap", "front", "spine", "back", "back-flap"] (panels [7, 27, 127, 132, 232] [20, 100, 5, 100, 30])
            planPanels left
              @?= zip ["back-flap", "back", "spine", "front", "front-flap"] (panels [7, 37, 137, 142, 242] [30, 100, 5, 100, 20])
            planMedia right @?= MmRect 0 0 270 165
            planTrim right @?= MmRect 7 9 255 150
            planBleed right @?= MmRect 4 6 261 156,
          testCase "default media and trim include bleed on all sides" $ do
            p <- checked (config "cover" "right" thickness explicit [])
            planMedia p @?= MmRect 0 0 211 156
            planTrim p @?= MmRect 3 3 205 150
            planBleed p @?= planMedia p
            planPanels p
              @?= zip ["front", "spine", "back"] [MmRect 3 3 100 150, MmRect 103 3 5 150, MmRect 108 3 100 150],
          testCase "trim must match the panel total and bleed must fit even by one millimetre" $ do
            rejects "trim" (config "cover" "left" thickness explicit ["\"trim\": {\"leftMm\": 3, \"topMm\": 3, \"widthMm\": 204, \"heightMm\": 150}"])
            rejects "media" (config "cover" "left" thickness explicit ["\"media\": {\"widthMm\": 210, \"heightMm\": 156}"])
            rejects "media" (config "cover" "left" thickness explicit ["\"trim\": {\"leftMm\": 2, \"topMm\": 3, \"widthMm\": 205, \"heightMm\": 150}"])
        ],
      testCase "paper grammage and ream units stay distinct in plan JSON" $ do
        p <- checked (config "cover" "left" thickness explicit [])
        case planJson p of
          Object fields -> do
            KeyMap.lookup "bodyPaper" fields @?= Just (object ["name" .= ("body" :: T.Text), "thicknessMm" .= (0.1 :: Double), "weight" .= object ["grammageGsm" .= (80 :: Int)]])
            KeyMap.lookup "outputPaper" fields
              @?= Just (object ["name" .= ("stock" :: T.Text), "weight" .= object ["kg" .= (110 :: Int), "widthMm" .= (788 :: Int), "heightMm" .= (1091 :: Int), "sheets" .= (1000 :: Int)]])
            KeyMap.lookup "finish" fields @?= Just (String "pp-matte")
            KeyMap.lookup "template" fields @?= Just (Bool True)
          _ -> assertFailure "expected a plan object",
      testCase "reject ambiguous and incomplete settings before planning" $ do
        rejects "spine" (config "cover" "left" thickness "{\"widthMm\": 5, \"bodyPages\": 30}" [])
        rejects "backFlapMm" (config "jacket" "left" thickness explicit ["\"frontFlapMm\": 20"])
        rejects "frontFlapMm" (config "cover" "left" thickness explicit ["\"frontFlapMm\": 20"])
        rejects "widthMm" (config "cover" "left" thickness "{\"widthMm\": 1e1000000}" [])
        rejects "artwork" (config "cover" "left" thickness explicit ["\"artwork\": \"../outside.pdf\""]),
      testCase "root ADR 0697 I4, I5: keep lamination out of print marks" $
        withSystemTempDirectory "golem-cover-test" $ \root -> do
          let input = root </> "jacket.json"
              matte = root </> "matte"
              gloss = root </> "gloss"
              src = config "jacket" "right" thickness explicit jacket
              (prefix, suffix) = BS.breakSubstring "pp-matte" src
              glossy = prefix <> "pp-gloss" <> BS.drop (BS.length "pp-matte") suffix
          BS.writeFile input src
          writeBundle input matte
          BS.writeFile input glossy
          writeBundle input gloss
          pdf <- BS.readFile (matte </> "jacket.pdf")
          BS.readFile (gloss </> "jacket.pdf") >>= (@?= pdf)
          checkFinishing "pp-matte" pdf matte
          checkFinishing "pp-gloss" pdf gloss
          let existing = root </> "existing"
          createDirectory existing
          (failed, _, _) <- readProcessWithExitCode "golem" ["cover", input, "--output", existing] ""
          failed @?= ExitFailure 1
          listDirectory existing >>= (@?= [])
    ]
  where
    width input = planSpineMm <$> checked (config "cover" "left" thickness input [])

writeBundle :: FilePath -> FilePath -> IO ()
writeBundle input output = do
  (status, _, err) <- readProcessWithExitCode "golem" ["cover", input, "--output", output] ""
  assertBool err (status == ExitSuccess)

checkFinishing :: T.Text -> ByteString -> FilePath -> IO ()
checkFinishing finish pdf root = do
  decoded <- eitherDecodeStrict' <$> BS.readFile (root </> "finishing.json")
  case decoded of
    Right (Object fields) -> do
      KeyMap.lookup "finish" fields @?= Just (String finish)
      KeyMap.lookup "pdfSha256" fields @?= Just (String (T.pack (concatMap hexByte (BS.unpack (Pdf.sha256 pdf)))))
      checkBox fields "trimBox" "/TrimBox [19.8425 17.0079 742.6772 442.2047]" [19.8425, 17.0079, 742.6772, 442.2047]
      checkBox fields "bleedBox" "/BleedBox [11.3386 8.5039 751.1811 450.7087]" [11.3386, 8.5039, 751.1811, 450.7087]
    Right _ -> assertFailure "expected a finishing object"
    Left err -> assertFailure err
  where
    hexByte byte = (if byte < 16 then "0" else "") <> showHex byte ""
    checkBox fields key serialized coords = do
      KeyMap.lookup key fields @?= Just (toJSON (coords :: [Double]))
      assertBool (BC.unpack serialized) (serialized `BS.isInfixOf` pdf)

checked :: ByteString -> IO CoverPlan
checked = either (assertFailure . T.unpack) pure . parseCoverPlan

rejects :: T.Text -> ByteString -> IO ()
rejects area src = case parseCoverPlan src of
  Left detail -> assertBool "configuration error names the relevant field" (area `T.isInfixOf` detail)
  Right _ -> assertFailure ("accepted invalid " <> T.unpack area)

config :: ByteString -> ByteString -> ByteString -> ByteString -> [ByteString] -> ByteString
config kind binding bodyThickness spine extras =
  "{" <> BS.intercalate "," (base <> extras) <> "}"
  where
    base =
      [ "\"kind\": \"" <> kind <> "\"",
        "\"binding\": \"" <> binding <> "\"",
        "\"widthMm\": 100",
        "\"heightMm\": 150",
        "\"bodyPaper\": {\"name\": \"body\", \"weight\": {\"grammageGsm\": 80}" <> bodyThickness <> "}",
        "\"outputPaper\": {\"name\": \"stock\", \"weight\": {\"kg\": 110, \"widthMm\": 788, \"heightMm\": 1091, \"sheets\": 1000}}",
        "\"spine\": " <> spine,
        "\"bleedMm\": 3",
        "\"finish\": \"pp-matte\""
      ]

thickness :: ByteString
thickness = ", \"thicknessMm\": 0.1"

automatic :: ByteString -> ByteString -> ByteString
automatic pages rest = "{\"bodyPages\": " <> pages <> rest <> "}"

explicit :: ByteString
explicit = "{\"widthMm\": 5}"

jacket :: [ByteString]
jacket =
  [ "\"frontFlapMm\": 20",
    "\"backFlapMm\": 30",
    "\"trim\": {\"leftMm\": 7, \"topMm\": 9, \"widthMm\": 255, \"heightMm\": 150}",
    "\"media\": {\"widthMm\": 270, \"heightMm\": 165}"
  ]

panels :: [Rational] -> [Rational] -> [MmRect]
panels = zipWith (\x w -> MmRect x 9 w 150)
