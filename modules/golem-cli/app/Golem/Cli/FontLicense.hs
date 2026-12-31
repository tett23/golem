{-# LANGUAGE CPP #-}

-- | Project font licensing for standalone builds (root ADR 0592).
module Golem.Cli.FontLicense
  ( FontLicenseOptions (..),
    fontCheckConfigured,
    buildWithKtav,
  )
where

import Control.Exception qualified as Exception
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Project.Files (Files (..))
import Golem.Project.Manifest (manifestCheckFontLicenses, parseManifest)
import Golem.Syntax (Diagnostic, FileId (..), Severity (Error), diagnostic, mkSpan)
#if !defined(mingw32_HOST_OS)
import Control.Concurrent (forkFinally, newEmptyMVar, putMVar, takeMVar)
import Control.Monad (forM, forM_, unless)
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (nub)
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import Data.Text qualified as T
import Foreign.C.Error (throwErrnoIfMinus1Retry_)
import Foreign.C.String (CString)
import Foreign.C.Types (CInt (..))
import GHC.Foreign (withCString)
import GHC.IO.Encoding (getFileSystemEncoding)
import Golem.Evaluate.Edition (Edition (..))
import Golem.Driver.Galley (galleyDir)
import System.Directory (canonicalizePath, copyFileWithMetadata, createDirectory, createDirectoryIfMissing, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Error (isDoesNotExistError)
import System.IO.Temp (withTempDirectory)
import System.Posix.Files (FileStatus, getSymbolicLinkStatus, isDirectory, isRegularFile)
import System.Posix.IO (OpenMode (ReadOnly), closeFd, defaultFileFlags, openFd)
import System.Posix.Types (Fd (..))
import System.Process (CreateProcess (..), StdStream (CreatePipe, NoStream), proc, waitForProcess, withCreateProcess)
#endif

data FontLicenseOptions = FontLicenseOptions
  { checkFonts :: !Bool,
    ktavExecutable :: !FilePath,
    ktavStateDirectory :: !(Maybe FilePath)
  }

-- | Whether a manifest, as the files of the project are read, asks for the check by ktav.
fontCheckConfigured :: Files -> FilePath -> IO Bool
fontCheckConfigured files manifest =
  filesResolve files manifest >>= \case
    Left _ -> pure False
    Right path -> do
      readResult <- Exception.try @Exception.IOException (filesRead files path)
      pure $ either (const False) (either (const False) manifestCheckFontLicenses . parseManifest (FileId 0) . TE.decodeUtf8Lenient) readResult

failure :: Text -> Diagnostic
failure = diagnostic "G08126" Error (mkSpan (FileId 0) 0 0)

#if defined(mingw32_HOST_OS)
buildWithKtav :: FontLicenseOptions -> BuildOptions -> IO BuildResult
buildWithKtav _ opts =
  tellOfKeptPdfs opts (BuildResult [failure "Windows ではスタンドアロンビルドのフォント許諾公開に対応していません"] Map.empty [])
#else
buildWithKtav :: FontLicenseOptions -> BuildOptions -> IO BuildResult
buildWithKtav ktav opts =
  Exception.try @Exception.IOException checked >>= \case
    Left err -> tellOfKeptPdfs opts (BuildResult [failure (T.pack (show err))] Map.empty [])
    Right result -> pure result
  where
    checked = do
      root <- canonicalizePath (optRoot opts)
      withProjectLock root $
        withTempDirectory root ".golem-font-check-" $ \stage -> do
          approved <- newIORef ([], Nothing)
          let verify targets fonts = do
                checkedFonts <- forM (nub fonts) $ \font -> (font,) <$> checkFont ktav root font
                let reasons = [failure (fontMessage font why) | (font, Left why) <- checkedFonts]
                    permissions = [(font, ident) | (font, Right (Just ident)) <- checkedFonts]
                writeIORef approved (reasons, Just (targets, permissions))
                pure (null reasons)
              prepare result = do
                (_, grants) <- readIORef approved
                case grants of
                  Just (targets, permissions) -> do
                    publish <- preparePublication root stage (selectedOutputs targets) result
                    revoked <- forM permissions $ \(font, ident) ->
                      checkFont ktav root font >>= \case
                        Right (Just current) | ident == current -> pure Nothing
                        Right _ -> pure (Just (fontMessage font "個別許可が変更または取り消されました"))
                        Left why -> pure (Just (fontMessage font why))
                    pure $ case catMaybes revoked of
                      [] -> Right publish
                      why : _ -> Left why
                  Nothing -> pure (Left "ktav で確認した出力計画を取得できません")
          result <- buildWithFontApprovalAndPublish stage verify prepare opts
          (reasons, _) <- readIORef approved
          pure result {brDiagnostics = brDiagnostics result <> reasons}

    -- the plan of a galley names the PDF for print, which it leaves as it was (root ADR 0777)
    selectedOutputs targets
      | isJust (optGalley opts) = [galleyDir edition]
      | otherwise = map (targetOutputDir edition) targets
    edition = edName <$> optEdition opts

fontMessage :: PlannedFont -> Text -> Text
fontMessage font why = pfTarget font <> " " <> T.pack (pfPath font) <> "（フェイス " <> T.pack (show (pfFace font)) <> "）: " <> why

checkFont :: FontLicenseOptions -> FilePath -> PlannedFont -> IO (Either Text (Maybe Text))
checkFont ktav root font = case (pfTarget font, pfUse font) of
  (target, "pdf-subset") | isPdf target -> run "pdf" "embedded" []
  (target, "pdf-whole") | isPdf target -> run "pdf" "embedded" ["--whole-font"]
  ("html", "html-bundle") -> run "html" "bundled" []
  ("epub", "epub-bundle") -> run "epub" "bundled" []
  _ -> pure (Left "出力計画のフォント用途が不明です")
  where
    -- a named PDF is asked about as the unnamed ones are (root ADR 0775)
    isPdf target = target `elem` ["pdf", "pdf-screen"] || "pdf:" `T.isPrefixOf` target
    run format usage extra = do
      let args =
            ["license", "check", "--json", "--format", format, "--font-use", usage]
              <> extra
              <> maybe [] (\dir -> ["--state-dir", dir]) (ktavStateDirectory ktav)
              <> [ "--project",
                   root,
                   "--font-path",
                   pfPath font,
                   "--face",
                   show (pfFace font),
                   "--sha256",
                   T.unpack (pfSha256 font)
                 ]
      result <- Exception.try @Exception.IOException (runKtav root (ktavExecutable ktav) args)
      pure $ case result of
        Left err -> Left ("ktav を起動できません: " <> T.pack (show err))
        Right (ExitFailure _, _, err) -> Left ("ktav の判定に失敗しました: " <> T.strip (TE.decodeUtf8Lenient err))
        Right (ExitSuccess, json, _) ->
          case J.eitherDecodeStrict' json >>= parseEither (readAnswer (T.pack format) (T.pack usage) font) of
            Left _ -> Left "ktav の用途別の許諾結果を読み取れません"
            Right answer -> answer

runKtav :: FilePath -> FilePath -> [String] -> IO (ExitCode, BS.ByteString, BS.ByteString)
runKtav root executable args =
  withCreateProcess command $ \_ output errors process ->
    case (output, errors) of
      (Just out, Just err) -> do
        captured <- newEmptyMVar
        _ <- forkFinally (BS.hGetContents err) (putMVar captured)
        json <- BS.hGetContents out
        diagnostics <- takeMVar captured >>= either Exception.throwIO pure
        exit <- waitForProcess process
        pure (exit, json, diagnostics)
      _ -> ioError (userError "ktav の出力を取得できません")
  where
    command = (proc executable args) {cwd = Just root, std_in = NoStream, std_out = CreatePipe, std_err = CreatePipe}

readAnswer :: Text -> Text -> PlannedFont -> J.Value -> Parser (Either Text (Maybe Text))
readAnswer format usage font = J.withObject "ktav license report" $ \report -> do
  receivedFormat <- report J..: "format"
  receivedUsage <- report J..: "usage"
  fonts <- report J..: "fonts"
  case fonts of
    [row] | receivedFormat == format && receivedUsage == usage -> J.withObject "font report" (readFont report) row
    _ -> pure (Left badIdentity)
  where
    badIdentity = "ktav が報告したフォントまたは用途が出力計画と一致しません"
    readFont report row = do
      face <- row J..: "face"
      digest <- row J..: "sha256"
      (status, reason) <- row J..: "selection" >>= J.withObject "selection" (\obj -> (,) <$> obj J..: "status" <*> obj J..:? "reason")
      case () of
        _
          | face /= pfFace font -> pure (Left badIdentity)
          | (status :: Text) /= "enabled" ->
              pure (Left ("ktav がこの用途での使用を許可していません（" <> fromMaybe "判定不能" reason <> "）"))
          | digest /= pfSha256 font -> pure (Left badIdentity)
          | otherwise -> do
              permission <- row J..:? "manual_permission_id"
              bodyCredit <- row J..: "body_credit_required"
              reportStatus <- report J..: "status"
              rowStatus <- row J..: "status"
              documents <- (++) <$> report J..: "documents" <*> row J..: "documents"
              required <- catMaybes <$> traverse requiredDocument documents
              pure (validate permission bodyCredit [reportStatus, rowStatus] required)
    validate permission bodyCredit statuses required
      | bodyCredit /= Just False || any (`notElem` (["none", "required"] :: [Text])) statuses =
          Left "ktav が必要な許諾や記載の条件を確認できません"
      | maybe False T.null permission = Left "ktav が報告した個別許可を確認できません"
      | (null required && "required" `elem` statuses) || not (all (hasDocument permission) required) =
          Left "ktav が要求するライセンス文書を成果物に含められません"
      | otherwise = Right permission
    requiredDocument = J.withObject "license document" $ \document -> do
      required <- document J..: "required"
      if required
        then Just <$> ((,) <$> document J..: "path" <*> document J..: "sha256")
        else pure Nothing
    hasDocument permission (path, digest) =
      any (\document -> pdSha256 document == digest && (isNothing permission || pdPath document == path)) (pfDocuments font)

{- | Put unselected outputs alongside the staged results before publication.
Readers then see the previous directory or the complete new directory. The
selected outputs are folders under build, relative to the root (root ADR
0775): everything outside them is kept.
-}
preparePublication :: FilePath -> FilePath -> [FilePath] -> BuildResult -> IO (IO ())
preparePublication _ _ _ result | null (brWritten result) = pure (pure ())
preparePublication root stage selected _ = do
  let output = root </> "build"
      staged = stage </> "build"
      -- build and every folder on the way to a selected one, the outer first
      parents = nub [take end path | path <- selected, (end, '/') <- zip [0 ..] path]
      keep folder = do
        entries <- listDirectory (root </> folder)
        forM_ [folder </> entry | entry <- entries, (folder </> entry) `notElem` selected] $ \path ->
          if path `elem` parents
            then createDirectoryIfMissing False (stage </> path) >> keep path
            else copyOutput (root </> path) (stage </> path)
  previous <- fileStatus output
  forM_ (parents <> selected) $ \path -> do
    found <- fileStatus (root </> path)
    unless (maybe True isDirectory found) $
      ioError (userError ("出力先が通常のディレクトリではありません: " <> path))
  unless (isNothing previous) (keep "build")
  encoding <- getFileSystemEncoding
  pure $ withCString encoding staged $ \src -> withCString encoding output $ \dst ->
    throwErrnoIfMinus1Retry_ "出力を公開できません" (replaceOutput src dst (maybe 0 (const 1) previous))

copyOutput :: FilePath -> FilePath -> IO ()
copyOutput src dst = do
  status <- getSymbolicLinkStatus src
  if isDirectory status
    then do
      createDirectory dst
      entries <- listDirectory src
      forM_ entries $ \entry -> copyOutput (src </> entry) (dst </> entry)
    else
      if isRegularFile status
        then copyFileWithMetadata src dst
        else ioError (userError ("出力先に通常でない項目があります: " <> src))

fileStatus :: FilePath -> IO (Maybe FileStatus)
fileStatus path =
  Exception.try (getSymbolicLinkStatus path) >>= \case
    Left e | isDoesNotExistError e -> pure Nothing
    Left e -> ioError e
    Right status -> pure (Just status)

withProjectLock :: FilePath -> IO a -> IO a
withProjectLock path action = Exception.bracket (openFd path ReadOnly defaultFileFlags) closeFd $ \(Fd fd) -> do
  throwErrnoIfMinus1Retry_ "公開用のロックを取得できません" (lockDirectory fd)
  action

foreign import ccall safe "golem_lock_font_output" lockDirectory :: CInt -> IO CInt

foreign import ccall safe "golem_replace_font_output" replaceOutput :: CString -> CString -> CInt -> IO CInt
#endif
