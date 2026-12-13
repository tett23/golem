{-# LANGUAGE CPP #-}
{-# LANGUAGE ForeignFunctionInterface #-}

-- | The versioned, isolated font specimen path (root ADR 0688).
module Specimen (run) where

import Control.Exception (IOException, try)
import Data.Aeson qualified as J
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.ByteString.Lazy.Char8 qualified as BL8
import Data.Either (isLeft)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
#if defined(darwin_HOST_OS) && !defined(wasm32_HOST_ARCH)
import Foreign.C.Types (CInt (..))
#endif
import Golem.Driver (BuildInMemory (..), buildPdfInMemory)
import Golem.Syntax (renderJson)
import System.Exit (ExitCode (..))
import System.IO (hSetBinaryMode, stderr, stdin, stdout)

#if defined(darwin_HOST_OS) && !defined(wasm32_HOST_ARCH)
foreign import ccall safe "golem_specimen_isolate" isolate :: IO CInt
#endif

isolationAvailable :: IO Bool
#if defined(darwin_HOST_OS) && !defined(wasm32_HOST_ARCH)
isolationAvailable = (/= 0) <$> isolate
#else
isolationAvailable = pure False
#endif

run :: Bool -> IO ExitCode
run capabilities = do
  available <- isolationAvailable
  if capabilities
    then do
      BL8.putStrLn (J.encode (J.object ["version" J..= (1 :: Int), "available" J..= available]))
      pure ExitSuccess
    else
      if available
        then render
        else failWith "specimen-isolation-unavailable" "見本用の入出力制限を設定できません"

render :: IO ExitCode
render = do
  hSetBinaryMode stdin True
  hSetBinaryMode stdout True
  raw <- try readRequest :: IO (Either IOException (Maybe Specimen))
  case raw of
    Right (Just specimen) -> do
      result <- buildPdfInMemory (project specimen)
      TIO.hPutStr stderr (renderJson (bimSources result) (bimDiagnostics result))
      case bimPdf result of
        Nothing -> pure (ExitFailure 1)
        Just pdf -> BS.hPut stdout pdf >> pure ExitSuccess
    _ -> failWith "specimen-invalid-input" "見本原稿とフォントを契約版 1 の形式で渡してください"

failWith :: T.Text -> T.Text -> IO ExitCode
failWith code message = do
  BL8.hPutStrLn stderr (J.encode [J.object ["code" J..= code, "severity" J..= ("error" :: T.Text), "message" J..= message]])
  pure (ExitFailure 1)

data Specimen = Specimen BS.ByteString BS.ByteString BS.ByteString

{- | GSP1 followed by the manuscript, Japanese font and Latin font.
Each field is an unsigned 32-bit big-endian size followed by that many
bytes. Limit lengths before allocating and reject trailing data.
-}
readRequest :: IO (Maybe Specimen)
readRequest = do
  magic <- BS.hGet stdin 4
  if magic /= "GSP1"
    then pure Nothing
    else do
      inputs <- fields [256 * 1024, 32 * 1024 * 1024, 32 * 1024 * 1024]
      pure $ case inputs of
        Just [manuscript, ja, en]
          | not (BS.null manuscript),
            not (isLeft (TE.decodeUtf8' manuscript)),
            not (BS.null ja && BS.null en) ->
              Just (Specimen manuscript ja en)
        _ -> Nothing
  where
    fields [] = do
      rest <- BS.hGet stdin 1
      pure (if BS.null rest then Just [] else Nothing)
    fields (limit : limits) =
      field limit >>= \case
        Nothing -> pure Nothing
        Just bytes -> fmap (fmap (bytes :)) (fields limits)
    field maxSize = do
      prefix <- BS.hGet stdin 4
      let n = BS.foldl' (\k b -> k * 256 + fromIntegral b) (0 :: Integer) prefix
      if BS.length prefix /= 4 || n > maxSize
        then pure Nothing
        else do
          bytes <- BS.hGet stdin (fromIntegral n)
          pure (if fromIntegral (BS.length bytes) == n then Just bytes else Nothing)

project :: Specimen -> Map.Map FilePath BS.ByteString
project (Specimen manuscript japanese latin) =
  Map.fromList $
    [("manifest.toml", manifest), ("style.toml", style), ("sample.gm", manuscript)]
      <> [("japanese.font", japanese) | not (BS.null japanese)]
      <> [("latin.font", latin) | not (BS.null latin)]
  where
    style =
      B8.unlines
        ( [ "[page]",
            "size = \"A5\"",
            "binding = \"left\"",
            "writing-mode = \"horizontal\"",
            "[page.grid]",
            "font-size = \"18pt\"",
            "characters = 18",
            "lines = 18",
            "line-pitch = \"24pt\"",
            "columns = 1",
            "position = { top = \"18mm\", gutter = \"20mm\" }",
            "[fonts.body]"
          ]
            <> ["ja = \"japanese.font\"" | not (BS.null japanese)]
            <> ["latin = \"latin.font\"" | not (BS.null latin)]
        )

manifest :: BS.ByteString
manifest =
  B8.unlines
    [ "chapters = [\"sample.gm\"]",
      "[metadata]",
      "id = \"urn:uuid:ec46b779-cd90-442d-9c25-ad779a5cc090\"",
      "title = \"Font specimen\"",
      "language = \"ja\"",
      "date = 2000-01-01",
      "[targets.pdf]",
      "[source]",
      "paragraph-separator = \"line\""
    ]
