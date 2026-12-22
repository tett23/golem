{- | golem build --list-targets (root ADR 0774): the names that --target
takes, whatever the working folder and the other options are, and the JSON
that other programs read.
-}
module ListTargetsSpec (listTargetsTests) where

import Control.Monad (forM_)
import Data.Aeson ((.=))
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectory, doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

listTargetsTests :: TestTree
listTargetsTests =
  testGroup
    "golem build --list-targets (root ADR 0774)"
    [ testCase "root ADR 0774 I1: --target takes each listed name, and refuses another with the list" $ do
        names <- map fst <$> listed
        assertBool "the list has names" (not (null names))
        forM_ names $ \name -> do
          (code, _, err) <- golemIn [] ["build", "--target", T.unpack name]
          assertBool (T.unpack name <> ": " <> err) (code /= ExitFailure 2)
        (code, out, err) <- golemIn [] ["build", "--target", "foo"]
        (code, out) @?= (ExitFailure 2, "")
        refusedNames (T.pack err) @?= names,
      testCase "root ADR 0774 I3, I4: the same list in every folder and with the other options, and no file changes" $
        forM_ [[], ["--format", "json"]] $ \format -> do
          (code, expected, err) <- golemIn [] (listing <> format)
          (code, err) @?= (ExitSuccess, "")
          assertBool "the list is not empty" (not (null expected))
          forM_ folders $ \(label, files, options) -> do
            result <- golemIn files (listing <> options <> format)
            assertEqual label (ExitSuccess, expected, "") result,
      testCase "root ADR 0774 I3: a wrong option beside --list-targets is a usage error" $
        forM_ [["--nope"], ["--target", "foo"], ["--format", "xml"]] $ \options -> do
          (code, out, _) <- golemIn [] (listing <> options)
          (code, out) @?= (ExitFailure 2, ""),
      testCase "root ADR 0774 I5: the JSON is one line and its version is the integer 1" $ do
        out <- listJson
        T.count "\n" out @?= 1
        assertBool "a newline at the end" ("\n" `T.isSuffixOf` out)
        case J.eitherDecodeStrict (TE.encodeUtf8 out) of
          Right (J.Object o) -> KeyMap.lookup "version" o @?= Just (J.Number 1)
          other -> assertFailure (show other),
      testCase "root ADR 0774 A1: the names and the defaults of the list" $ do
        out <- listJson
        J.eitherDecodeStrict (TE.encodeUtf8 out)
          @?= Right (J.object ["version" .= (1 :: Int), "targets" .= [J.object ["name" .= name, "default" .= made] | (name, made) <- catalog]]),
      testCase "root ADR 0774: the list for people has a name and its default in each line" $ do
        (code, out, err) <- golemIn [] listing
        (code, err) @?= (ExitSuccess, "")
        lines out
          @?= [ "html\t既定で作る",
                "epub\t既定で作る",
                "text\t既定で作る",
                "markdown\tマニフェストに [targets.markdown] があれば既定で作る",
                "pdf\t既定で作る",
                "pdf-screen\t既定で作らない"
              ]
    ]
  where
    catalog = [("html", "always"), ("epub", "always"), ("text", "always"), ("markdown", "declared"), ("pdf", "always"), ("pdf-screen", "never")] :: [(Text, Text)]
    folders =
      [ ("an empty folder", [], []),
        ("a manifest that is not TOML", [("manifest.toml", "[broken\n")], []),
        ("a project with a named PDF", [("manifest.toml", manifestToml testManifest {tmChapters = ["a.gm"]} <> "\n[pdf-outputs.press]\nfrom = \"pdf\"\n"), ("a.gm", "本文。\n")], []),
        ("the other options", [], ["--target", "pdf", "--timings", "t.json"])
      ]

listing :: [String]
listing = ["build", "--list-targets"]

-- | The JSON of the list in an empty folder.
listJson :: IO Text
listJson = do
  (code, out, err) <- golemIn [] (listing <> ["--format", "json"])
  (code, err) @?= (ExitSuccess, "")
  pure (T.pack out)

-- | The names and the defaults of the JSON, in order.
listed :: IO [(Text, Text)]
listed = do
  out <- listJson
  case J.eitherDecodeStrict (TE.encodeUtf8 out) of
    Right (J.Object o)
      | Just targets <- KeyMap.lookup "targets" o,
        J.Success items <- J.fromJSON targets ->
          mapM item items
    other -> assertFailure (show other)
  where
    item o
      | Just (J.String name) <- KeyMap.lookup "name" o, Just (J.String made) <- KeyMap.lookup "default" o = pure (name, made)
      | otherwise = assertFailure (show o)

-- | The names in the message that refuses a target: （html、epub、… のいずれか）.
refusedNames :: Text -> [Text]
refusedNames = T.splitOn "、" . T.takeWhile (/= ' ') . T.drop 1 . T.dropWhile (/= '（')

-- | Runs golem in a folder of the files, which must be the only ones, and the same, after it.
golemIn :: [(FilePath, Text)] -> [String] -> IO (ExitCode, String, String)
golemIn files args = withSystemTempDirectory "golem-list-targets" $ \parent -> do
  let dir = parent </> "work"
      bytes = [(name, TE.encodeUtf8 text) | (name, text) <- files]
  createDirectory dir
  mapM_ (\(name, content) -> BS.writeFile (dir </> name) content) bytes
  result <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""
  listDirectory parent >>= (@?= ["work"])
  names <- sort <$> listDirectory dir
  names @?= sort (map fst files)
  forM_ bytes $ \(name, content) -> do
    doesDirectoryExist (dir </> name) >>= (@?= False)
    BS.readFile (dir </> name) >>= (@?= content)
  pure result
