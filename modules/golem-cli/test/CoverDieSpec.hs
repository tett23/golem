-- | The die of golem cover (root ADR 0843): die.pdf and version 2 of finishing.json.
module CoverDieSpec (coverDieTests) where

import Codec.Compression.Zlib qualified as Zlib
import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict', toJSON)
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf, sort, tails)
import Data.Text qualified as T
import Golem.Pdf qualified as Pdf
import Numeric (showHex)
import System.Directory (doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)

-- | A cover of 205 by 150 mm, or a jacket of 255 by 150 mm, with more keys.
config :: ByteString -> [ByteString] -> ByteString
config kind more =
  "{"
    <> BS.intercalate
      ","
      ( [ "\"kind\": \"" <> kind <> "\"",
          "\"binding\": \"left\"",
          "\"widthMm\": 100",
          "\"heightMm\": 150",
          "\"bodyPaper\": {\"name\": \"body\", \"weight\": {\"grammageGsm\": 80}}",
          "\"outputPaper\": {\"name\": \"stock\", \"weight\": {\"grammageGsm\": 200}}",
          "\"spine\": {\"widthMm\": 5}",
          "\"bleedMm\": 3",
          "\"finish\": \"none\""
        ]
          <> [flap | kind == "jacket", flap <- ["\"frontFlapMm\": 20", "\"backFlapMm\": 30"]]
          <> more
      )
    <> "}"

die :: ByteString -> ByteString
die keys = "\"die\": {" <> keys <> "}"

window, outline :: ByteString
window = "\"M 120 40 C 126 40 130 44 130 50 C 130 56 126 60 120 60 Z\""
outline = "\"M 0 10 C 0 5 5 0 10 0 L 205 0 L 205 150 L 0 150 Z\""

-- | The exit, the errors and the files of golem cover.
covered :: ByteString -> IO (ExitCode, String, [(FilePath, ByteString)])
covered source = withSystemTempDirectory "golem-cover-die" $ \root -> do
  BS.writeFile (root </> "cover.json") source
  (code, _, err) <- readProcessWithExitCode "golem" ["cover", root </> "cover.json", "--output", root </> "out"] ""
  there <- doesDirectoryExist (root </> "out")
  names <- if there then sort <$> listDirectory (root </> "out") else pure []
  files <- traverse (\name -> (name,) <$> BS.readFile (root </> "out" </> name)) names
  pure (code, err, files)

made :: ByteString -> IO [(FilePath, ByteString)]
made source = do
  (code, err, files) <- covered source
  assertEqual err ExitSuccess code
  pure files

objectOf :: ByteString -> IO (KeyMap.KeyMap Value)
objectOf bytes = case eitherDecodeStrict' bytes of
  Right (Object fields) -> pure fields
  other -> assertFailure (show other)

hexOf :: ByteString -> T.Text
hexOf = T.pack . concatMap (\b -> (if b < 16 then "0" else "") <> showHex b "") . BS.unpack . Pdf.sha256

part :: FilePath -> [(FilePath, ByteString)] -> IO ByteString
part name files = maybe (assertFailure (show (map fst files))) pure (lookup name files)

-- | The content of the only page, which is the first stream that has an operator of a path.
content :: ByteString -> ByteString
content pdf = case BS.breakSubstring "stream\n" pdf of
  (_, rest) | BS.null rest -> ""
  (_, rest) ->
    let (body, more) = BS.breakSubstring "\nendstream" (BS.drop 7 rest)
     in if BC.take 1 body == "x" then BL.toStrict (Zlib.decompress (BL.fromStrict body)) else content (BS.drop 10 more)

-- | The path operators of a content stream, each as an element of a path of finishing.json.
commands :: ByteString -> [Value]
commands = go [] . BC.words
  where
    go _ [] = []
    go ns (w : ws) = case (lookup w [("m", "M"), ("l", "L"), ("c", "C"), ("h", "Z")], readMaybe (padded (BC.unpack w)) :: Maybe Double) of
      (Just name, _) -> toJSON (String name : map toJSON (if name == "Z" then [] else reverse ns)) : go [] ws
      (_, Just n) -> go (n : ns) ws
      _ -> go [] ws
    padded = \case
      '-' : ns -> '-' : padded ns
      '.' : ns -> "0." <> ns
      ns -> ns

coverDieTests :: TestTree
coverDieTests =
  testGroup
    "the die of golem cover (root ADR 0843)"
    [ testCase "root ADR 0843 I4, I5, A2: die.pdf and finishing.json have the same outline and window" $ do
        files <- made (config "cover" [die ("\"outline\": " <> outline <> ", \"windows\": [" <> window <> "]")])
        map fst files @?= ["cover.pdf", "die.pdf", "finishing.json"]
        line <- part "die.pdf" files
        cover <- part "cover.pdf" files
        fields <- objectOf =<< part "finishing.json" files
        KeyMap.lookup "version" fields @?= Just (Number 2)
        KeyMap.lookup "binding" fields @?= Just (String "left")
        case KeyMap.lookup "die" fields of
          Just (Object cut) -> do
            sort (KeyMap.keys cut) @?= ["corners", "outline", "pdf", "pdfSha256", "plate", "windows"]
            (KeyMap.lookup "corners" cut, KeyMap.lookup "plate" cut) @?= (Just Null, Just Null)
            (KeyMap.lookup "pdf" cut, KeyMap.lookup "pdfSha256" cut) @?= (Just (String "die.pdf"), Just (String (hexOf line)))
            case (KeyMap.lookup "outline" cut, KeyMap.lookup "windows" cut) of
              (Just (Array shape), Just (Array windows)) | [Array moon] <- toList windows -> do
                let expected = toList shape <> toList moon
                assertBool (show (expected, commands (content line))) (any (expected `isPrefixOf`) (tails (commands (content line))))
                -- 120 mm from the left of the trimmed sheet and 40 mm from its top, which is 153 mm up
                take 1 (toList moon) @?= [toJSON [String "M", Number 348.6614, Number 320.315]]
              other -> assertFailure (show other)
          other -> assertFailure (show other)
        [BC.takeWhile (/= ']') (snd (BS.breakSubstring name line)) | name <- ["/MediaBox", "/TrimBox", "/BleedBox"]] @?= [BC.takeWhile (/= ']') (snd (BS.breakSubstring name cover)) | name <- ["/MediaBox", "/TrimBox", "/BleedBox"]]
        forM_ ["0 0 0 1 K", "0.2835 w"] $ \operator -> assertBool (BC.unpack operator) (operator `BS.isInfixOf` content line),
      testCase "root ADR 0843 I2: the die leaves the PDF of the cover as it is" $ do
        plain <- part "cover.pdf" =<< made (config "cover" [])
        forM_ ["\"windows\": [" <> window <> "]", "\"cornerRadiusMm\": 5"] $ \keys ->
          (part "cover.pdf" =<< made (config "cover" [die keys])) >>= assertBool (BC.unpack keys) . (== plain),
      testCase "root ADR 0843 I4: rounded corners of a cover are the four of the sheet, and have no line" $
        forM_ ["\"cornerRadiusMm\": 5", "\"cornerRadiusMm\": 5, \"corners\": \"all\"", "\"cornerRadiusMm\": 5, \"corners\": \"fore-edge\""] $ \keys -> do
          files <- made (config "cover" [die keys])
          map fst files @?= ["cover.pdf", "finishing.json"]
          json <- part "finishing.json" files
          fields <- objectOf json
          case KeyMap.lookup "die" fields of
            Just (Object cut) -> do
              KeyMap.lookup "corners" cut @?= Just (Object (KeyMap.fromList [("radiusMm", Number 5), ("at", toJSON (map String ["topLeft", "topRight", "bottomRight", "bottomLeft"]))]))
              [KeyMap.lookup key cut | key <- ["outline", "plate", "pdf", "pdfSha256"]] @?= replicate 4 (Just Null)
            other -> assertFailure (show other),
      testCase "root ADR 0843: a jacket takes windows and an outline of its own size" $ do
        files <- made (config "jacket" [die ("\"windows\": [" <> window <> "]")])
        map fst files @?= ["die.pdf", "finishing.json", "jacket.pdf"],
      testCase "root ADR 0843 I1: a cover without a die is of version 1 as before" $ do
        files <- made (config "cover" [])
        map fst files @?= ["cover.pdf", "finishing.json"]
        fields <- objectOf =<< part "finishing.json" files
        (KeyMap.lookup "version" fields, KeyMap.member "die" fields) @?= (Just (Number 1), False),
      testCase "root ADR 0843 I7: a die that is wrong leaves no file"
        $ forM_
          [ ("cover", "", "die"),
            ("cover", "\"windows\": []", "die"),
            ("cover", "\"cornerRadiusMm\": 0", "cornerRadiusMm"),
            ("cover", "\"cornerRadiusMm\": 76", "半径"),
            ("cover", "\"corners\": \"all\"", "corners"),
            ("cover", "\"cornerRadiusMm\": 5, \"corners\": \"top\"", "corners"),
            ("cover", "\"cornerRadiusMm\": 5, \"outline\": " <> outline, "outline"),
            ("cover", "\"radius\": 5", "radius"),
            ("jacket", "\"cornerRadiusMm\": 5", "cornerRadiusMm"),
            ("cover", "\"outline\": \"M 0 0 Q\"", "outline"),
            ("cover", "\"outline\": \"M 0 0 L 205 0 L 205 150 L 0 150\"", "輪郭"),
            ("cover", "\"outline\": \"M 0 0 L 204.98 0 L 204.98 150 L 0 150 Z\"", "外接矩形"),
            ("cover", "\"windows\": [\"M 10 10 L 20 20 L 20 10 L 10 20 Z\"]", "窓"),
            ("cover", "\"windows\": [\"M 200 10 L 206 10 L 206 20 Z\"]", "窓"),
            ("cover", "\"windows\": [" <> window <> ", \"M 130 50 L 140 40 L 140 60 Z\"]", "窓")
          ]
        $ \(kind, keys, word) -> do
          (code, err, files) <- covered (config kind [die keys])
          assertEqual (BC.unpack keys) (ExitFailure 1) code
          assertBool (BC.unpack keys <> ": " <> err) (word `isInfixOf` err)
          files @?= []
    ]
