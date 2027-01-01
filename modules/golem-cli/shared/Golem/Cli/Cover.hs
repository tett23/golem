{-# LANGUAGE CPP #-}

-- | The one-sheet cover and jacket command (root ADR 0697).
module Golem.Cli.Cover (CoverOutput (..), coverCommand) where

import Control.Exception qualified as Exception
import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Cli.Cover.Config (CoverPlan (..), parseCoverPlan, planJson, productionFile)
import Golem.Cli.Cover.Render (renderCover, sha256Hex)
import Golem.Project.Paths (pathErrorMessage, resolveInRoot)
import Golem.Project.Production (Instructions (..), edgesPhrase, readInstructions)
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
      loadPlan (takeDirectory config) raw >>= \case
        Left err -> pure (Left err)
        Right plan -> case output of
          CoverPlanOnly -> writePlan plan >> tellEdges plan >> pure (Right ())
          CoverFiles dir ->
            publishCover (takeDirectory config) dir plan >>= \case
              Left err -> pure (Left err)
              Right () -> Right <$> tellEdges plan
    -- whether a printer takes the two together is not in the files (root ADR 0845)
    tellEdges plan =
      forM_ (planProduction plan >>= inEdges) $ \edges ->
        TIO.hPutStrLn stderr (T.pack config <> ": 小口の加工は「" <> edgesPhrase edges <> "」、表紙の finish は " <> planFinish plan <> " です。一緒に注文できるかを、印刷所の条件と照らします")

writePlan :: CoverPlan -> IO ()
writePlan plan = BL.putStr (J.encode (planJson plan) <> "\n")

-- | The plan of a configuration, with the production.json its spine is read from (root ADR 0842).
loadPlan :: FilePath -> BS.ByteString -> IO (Either T.Text CoverPlan)
loadPlan root raw = case productionFile raw of
  Left err -> pure (Left err)
  Right Nothing -> pure (parseCoverPlan Nothing raw)
  Right (Just file) -> do
    instructions <- readProduction root file
    pure (instructions >>= \i -> parseCoverPlan (Just i) raw)

-- | The instructions next to the PDF they are of, whose digest is checked.
readProduction :: FilePath -> FilePath -> IO (Either T.Text Instructions)
readProduction root file =
  readInside root file >>= \case
    Left err -> pure (Left err)
    Right bytes -> case readInstructions bytes of
      Left err -> pure (Left (T.pack file <> ": " <> err))
      Right instructions -> do
        pdf <- readInside root (takeDirectory file </> T.unpack (inPdf instructions))
        pure $ do
          body <- pdf
          if sha256Hex body == inPdfSha256 instructions
            then Right instructions
            else Left (T.pack file <> ": pdfSha256 が、隣の " <> inPdf instructions <> " の SHA-256 と合いません。本文を組み直します")

-- | A file inside the directory of the configuration.
readInside :: FilePath -> FilePath -> IO (Either T.Text BS.ByteString)
readInside root file =
  resolveInRoot root file >>= \case
    Left err -> pure (Left (T.pack file <> ": " <> T.pack (pathErrorMessage err)))
    Right path -> Right <$> BS.readFile (root </> path)

readArtwork :: FilePath -> Maybe FilePath -> IO (Either T.Text (Maybe BS.ByteString))
readArtwork _ Nothing = pure (Right Nothing)
readArtwork root (Just artwork) = fmap Just <$> readInside root artwork

publishCover :: FilePath -> FilePath -> CoverPlan -> IO (Either T.Text ())
publishCover root output plan =
  readArtwork root (planArt plan) >>= \case
    Left err -> pure (Left err)
    Right artwork -> case renderCover plan artwork of
      Left err -> pure (Left err)
      Right (pdf, die, finishing) -> do
        let parent = takeDirectory output
        Directory.createDirectoryIfMissing True parent
        withTempDirectory parent ".golem-cover-" $ \tmp -> do
          let staged = tmp </> "out"
          Directory.createDirectory staged
          BS.writeFile (staged </> (T.unpack (planKind plan) <> ".pdf")) pdf
          forM_ die (BS.writeFile (staged </> "die.pdf"))
          BL.writeFile (staged </> "finishing.json") (J.encode finishing <> "\n")
          publishDirectory staged output
        pure (Right ())

publishDirectory :: FilePath -> FilePath -> IO ()
#if defined(mingw32_HOST_OS)
publishDirectory = Directory.renameDirectory
#else
publishDirectory staged output =
  Exception.mask_ $
    Exception.bracketOnError (Directory.createDirectory output) (const (Directory.removeDirectory output)) $ \() ->
      Directory.renameDirectory staged output
#endif
