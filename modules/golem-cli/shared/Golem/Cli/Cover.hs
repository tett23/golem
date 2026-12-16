{-# LANGUAGE CPP #-}

-- | The one-sheet cover and jacket command (root ADR 0697).
module Golem.Cli.Cover (CoverOutput (..), coverCommand) where

import Control.Exception qualified as Exception
import Data.Aeson qualified as J
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
#if defined(darwin_HOST_OS) || defined(linux_HOST_OS)
import Foreign.C.Error (throwErrnoIfMinus1Retry_)
import Foreign.C.String (CString, withCString)
import Foreign.C.Types (CInt (..))
#endif
import Golem.Cli.Cover.Config (CoverPlan (..), parseCoverPlan, planJson)
import Golem.Cli.Cover.Render (renderCover)
import Golem.Project.Paths (pathErrorMessage, resolveInRoot)
import System.Directory qualified as Directory
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (stderr)
import System.IO.Temp (withTempDirectory)

data CoverOutput = CoverPlanOnly | CoverFiles FilePath

coverCommand :: FilePath -> CoverOutput -> IO ExitCode
coverCommand config output = do
  result <- Exception.try @Exception.IOException run
  case result of
    Left err -> report (T.pack (show err))
    Right (Left err) -> report err
    Right (Right ()) -> pure ExitSuccess
  where
    report err = TIO.hPutStrLn stderr (T.pack config <> ": " <> err) >> pure (ExitFailure 1)
    run = do
      raw <- BS.readFile config
      case parseCoverPlan raw of
        Left err -> pure (Left err)
        Right plan -> case output of
          CoverPlanOnly -> writePlan plan >> pure (Right ())
          CoverFiles dir -> publishCover (takeDirectory config) dir plan

writePlan :: CoverPlan -> IO ()
writePlan plan = BL.putStr (J.encode (planJson plan) <> "\n")

readArtwork :: FilePath -> Maybe FilePath -> IO (Either T.Text (Maybe BS.ByteString))
readArtwork _ Nothing = pure (Right Nothing)
readArtwork root (Just artwork) =
  resolveInRoot root artwork >>= \case
    Left err -> pure (Left (T.pack artwork <> ": " <> T.pack (pathErrorMessage err)))
    Right path -> Right . Just <$> BS.readFile (root </> path)

publishCover :: FilePath -> FilePath -> CoverPlan -> IO (Either T.Text ())
publishCover root output plan =
  readArtwork root (planArt plan) >>= \case
    Left err -> pure (Left err)
    Right artwork -> case renderCover plan artwork of
      Left err -> pure (Left err)
      Right (pdf, finishing) -> do
        let parent = takeDirectory output
        Directory.createDirectoryIfMissing True parent
        withTempDirectory parent ".golem-cover-" $ \tmp -> do
          let staged = tmp </> "out"
          Directory.createDirectory staged
          BS.writeFile (staged </> (T.unpack (planKind plan) <> ".pdf")) pdf
          BL.writeFile (staged </> "finishing.json") (J.encode finishing <> "\n")
          publishDirectory staged output
        pure (Right ())

publishDirectory :: FilePath -> FilePath -> IO ()
#if defined(darwin_HOST_OS) || defined(linux_HOST_OS)
publishDirectory staged output =
  withCString staged $ \source ->
    withCString output $ \destination ->
      throwErrnoIfMinus1Retry_ ("出力先に公開できません: " <> output) (replaceOutput source destination 0)

foreign import ccall safe "golem_replace_font_output" replaceOutput :: CString -> CString -> CInt -> IO CInt
#elif defined(mingw32_HOST_OS)
publishDirectory = Directory.renameDirectory
#else
publishDirectory staged output =
  Exception.mask_ $
    Exception.bracketOnError (Directory.createDirectory output) (const (Directory.removeDirectory output)) $ \() ->
      Directory.renameDirectory staged output
#endif
