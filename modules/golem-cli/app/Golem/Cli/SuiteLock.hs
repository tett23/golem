{- | CLI subcommands for suite.lock.toml (root ADR 0665):
computing canonical commit-tree source SHA-256 digests, finalizing
verification locks with signed artifacts, and verifying locks, artifacts,
and tool ABIs.
-}
module Golem.Cli.SuiteLock
  ( SuiteLockCmd (..),
    ArtifactSpec (..),
    AbiSpec (..),
    suiteLockOptions,
    runSuiteLock,
  )
where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (IOException, throwIO, try)
import Control.Monad (forM, forM_, unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.Either (lefts)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Project.Publication (sha256Hex)
import Golem.Project.SuiteLock
  ( Artifact (..),
    SuiteLock (..),
    TreeEntry (..),
    computeTreeSourceSha256,
    finalizeSuiteLock,
    parseSuiteLock,
    renderSuiteLock,
    verifySuiteAbi,
    verifyToolArtifact,
    verifyVerificationHash,
  )
import Options.Applicative
import Options.Applicative.Extra (helperWith)
import System.Exit (ExitCode (..))
import System.FilePath (takeFileName)
import System.IO (hClose, hPutStrLn, hSetBinaryMode, stderr)
import System.Process
  ( CreateProcess (..),
    StdStream (..),
    createProcess,
    proc,
    waitForProcess,
  )
import Text.Read (readMaybe)

-- | Parsed @--artifact TOOL:TARGET=FILE@ specification.
data ArtifactSpec = ArtifactSpec
  { artTool :: !Text,
    artTarget :: !Text,
    artPath :: !FilePath
  }
  deriving stock (Eq, Show)

-- | Parsed @--abi TOOL=ABI@ specification.
data AbiSpec = AbiSpec
  { abiTool :: !Text,
    abiValue :: !Text
  }
  deriving stock (Eq, Show)

-- | Subcommands under @golem suite-lock@.
data SuiteLockCmd
  = SuiteLockTreeHash !FilePath !Text
  | SuiteLockFinalize !FilePath ![ArtifactSpec] !(Maybe FilePath)
  | SuiteLockVerify !FilePath !(Maybe FilePath) ![ArtifactSpec] ![AbiSpec]
  deriving stock (Eq, Show)

helpOpt :: Parser (a -> a)
helpOpt = helperWith (long "help" <> short 'h' <> help "このヘルプを表示する")

-- | Option parser for @golem suite-lock@.
suiteLockOptions :: Parser SuiteLockCmd
suiteLockOptions =
  subparser
    ( commandGroup "コマンド:"
        <> metavar "COMMAND"
        <> cmd "tree-hash" treeHashParser "Git ツリーの正規ソース SHA-256 を計算する"
        <> cmd "finalize" finalizeParser "検査用ロックに配布物と検証ハッシュを埋め込んで確定する"
        <> cmd "verify" verifyParser "suite.lock.toml・配布物・ABI を検証する"
    )
  where
    cmd name p desc = command name (info (p <**> helpOpt) (progDesc desc))

treeHashParser :: Parser SuiteLockCmd
treeHashParser =
  SuiteLockTreeHash
    <$> strOption (long "repo" <> metavar "DIR" <> value "." <> help "対象の Git リポジトリ（既定は現在のディレクトリ）")
    <*> (T.pack <$> strOption (long "commit" <> metavar "REF" <> value "HEAD" <> help "対象のコミットまたはツリー参照（既定は HEAD）"))

finalizeParser :: Parser SuiteLockCmd
finalizeParser =
  SuiteLockFinalize
    <$> strOption (long "verification-lock" <> metavar "FILE" <> help "署名前の検査用 suite.lock.toml")
    <*> many artifactOption
    <*> optional (strOption (long "out" <> short 'o' <> metavar "FILE" <> help "確定した最終ロックの出力先（省略時は標準出力）"))

verifyParser :: Parser SuiteLockCmd
verifyParser =
  SuiteLockVerify
    <$> strOption (long "lock" <> metavar "FILE" <> help "検証対象の suite.lock.toml")
    <*> optional (strOption (long "verification-lock" <> metavar "FILE" <> help "照合する署名前の検査用 suite.lock.toml"))
    <*> many artifactOption
    <*> many abiOption

artifactOption :: Parser ArtifactSpec
artifactOption =
  option
    (eitherReader parseArtifactSpec)
    (long "artifact" <> metavar "TOOL:TARGET=FILE" <> help "照合または登録する配布物（複数指定可）")

abiOption :: Parser AbiSpec
abiOption =
  option
    (eitherReader parseAbiSpec)
    (long "abi" <> metavar "TOOL=ABI" <> help "期待するツールの ABI（複数指定可）")

parseArtifactSpec :: String -> Either String ArtifactSpec
parseArtifactSpec raw =
  case break (== '=') raw of
    (lhs, '=' : path) | not (null path) ->
      case break (== ':') lhs of
        (tool, ':' : target)
          | not (null tool) && not (null target) ->
              Right (ArtifactSpec (T.pack tool) (T.pack target) path)
        _ -> Left ("--artifact は TOOL:TARGET=FILE の形式で指定してください: " <> raw)
    _ -> Left ("--artifact は TOOL:TARGET=FILE の形式で指定してください: " <> raw)

parseAbiSpec :: String -> Either String AbiSpec
parseAbiSpec raw =
  case break (== '=') raw of
    (tool, '=' : abi)
      | not (null tool) && not (null abi) ->
          Right (AbiSpec (T.pack tool) (T.pack abi))
    _ -> Left ("--abi は TOOL=ABI の形式で指定してください: " <> raw)

-- | Execute a @golem suite-lock@ subcommand.
runSuiteLock :: SuiteLockCmd -> IO ExitCode
runSuiteLock = \case
  SuiteLockTreeHash repo commitRef -> runTreeHash repo commitRef
  SuiteLockFinalize verPath artSpecs mOutPath -> runFinalize verPath artSpecs mOutPath
  SuiteLockVerify lockPath mVerPath artSpecs abiSpecs -> runVerify lockPath mVerPath artSpecs abiSpecs

runTreeHash :: FilePath -> Text -> IO ExitCode
runTreeHash repo commitRef = do
  lsRes <- runGitBytes repo ["ls-tree", "-r", "-z", T.unpack commitRef]
  case lsRes of
    Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
    Right rawTree -> case parseLsTreeRecords rawTree of
      Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
      Right records -> do
        let blobOids = [oid | (_, kind, oid, _) <- records, kind /= "commit"]
        blobsRes <- readGitBlobs repo blobOids
        case blobsRes of
          Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
          Right blobMap -> do
            let entries =
                  [ TreeEntry
                      { entryMode = mode,
                        entryPath = path,
                        entryContent = if kind == "commit" then oid else Map.findWithDefault BS.empty oid blobMap
                      }
                  | (mode, kind, oid, path) <- records
                  ]
            case computeTreeSourceSha256 entries of
              Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
              Right digest -> TIO.putStrLn digest >> pure ExitSuccess

runFinalize :: FilePath -> [ArtifactSpec] -> Maybe FilePath -> IO ExitCode
runFinalize verPath artSpecs mOutPath = do
  let label = "検査用 suite.lock.toml"
  rawRes <- readBytes label verPath
  case rawRes >>= \bs -> (bs,) <$> decodeUtf8Text label verPath bs of
    Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
    Right (verBytes, txt) -> case parseSuiteLock txt of
      Left errs -> mapM_ (TIO.hPutStrLn stderr) errs >> pure (ExitFailure 1)
      Right verLock
        | isJust (suiteVerificationSha256 verLock) -> do
            TIO.hPutStrLn stderr "検査用ロックに既に verification-sha256 が含まれています"
            pure (ExitFailure 1)
        | otherwise -> do
            artEntriesRes <- forM artSpecs $ \spec -> do
              bytesRes <- readBytes "配布物" (artPath spec)
              pure $ case bytesRes of
                Left err -> Left err
                Right bs ->
                  let name = T.pack (takeFileName (artPath spec))
                      art = Artifact name (sha256Hex bs)
                   in Right ((artTool spec, artTarget spec), art)
            case sequence artEntriesRes of
              Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
              Right artEntries -> do
                let finalLock = finalizeSuiteLock verBytes verLock (Map.fromList artEntries)
                    rendered = TE.encodeUtf8 (renderSuiteLock finalLock)
                case mOutPath of
                  Nothing -> BS.putStr rendered >> pure ExitSuccess
                  Just outPath -> do
                    writeRes <- try (BS.writeFile outPath rendered) :: IO (Either IOException ())
                    case writeRes of
                      Left e -> hPutStrLn stderr ("最終ロックを書き込めません: " <> outPath <> " (" <> show e <> ")") >> pure (ExitFailure 1)
                      Right () -> pure ExitSuccess

runVerify :: FilePath -> Maybe FilePath -> [ArtifactSpec] -> [AbiSpec] -> IO ExitCode
runVerify lockPath mVerPath artSpecs abiSpecs = do
  rawRes <- readTextUtf8 "suite.lock.toml" lockPath
  case rawRes of
    Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
    Right txt -> case parseSuiteLock txt of
      Left errs -> mapM_ (TIO.hPutStrLn stderr) errs >> pure (ExitFailure 1)
      Right lock -> do
        verErr <- case mVerPath of
          Nothing -> pure Nothing
          Just vp -> do
            bytesRes <- readBytes "検査用 suite.lock.toml" vp
            pure $ case bytesRes of
              Left err -> Just err
              Right verBytes -> either Just (const Nothing) (verifyVerificationHash verBytes lock)
        case verErr of
          Just err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
          Nothing -> do
            artErrs <- forM artSpecs $ \spec -> do
              bytesRes <- readBytes "配布物" (artPath spec)
              pure $ case bytesRes of
                Left err -> Left err
                Right bs -> verifyToolArtifact lock (artTool spec) (artTarget spec) bs
            case lefts artErrs of
              (e : _) -> TIO.hPutStrLn stderr e >> pure (ExitFailure 1)
              [] ->
                if null abiSpecs
                  then pure ExitSuccess
                  else
                    let expectedAbis = Map.fromList [(abiTool s, abiValue s) | s <- abiSpecs]
                     in case verifySuiteAbi expectedAbis lock of
                          Left errs -> mapM_ (TIO.hPutStrLn stderr) errs >> pure (ExitFailure 1)
                          Right () -> pure ExitSuccess

readBytes :: Text -> FilePath -> IO (Either Text ByteString)
readBytes label path = do
  res <- try (BS.readFile path) :: IO (Either IOException ByteString)
  pure $ case res of
    Left e -> Left (label <> "を読めません: " <> T.pack path <> " (" <> T.pack (show e) <> ")")
    Right bs -> Right bs

readTextUtf8 :: Text -> FilePath -> IO (Either Text Text)
readTextUtf8 label path = (>>= decodeUtf8Text label path) <$> readBytes label path

decodeUtf8Text :: Text -> FilePath -> ByteString -> Either Text Text
decodeUtf8Text label path bs = case TE.decodeUtf8' bs of
  Left _ -> Left (label <> "が UTF-8 として読めません: " <> T.pack path)
  Right t -> Right t

runGitBytes :: FilePath -> [String] -> IO (Either Text ByteString)
runGitBytes repo args = do
  res <- try $ do
    (_, Just hout, Just herr, ph) <-
      createProcess
        (proc "git" ("-C" : repo : args))
          { std_out = CreatePipe,
            std_err = CreatePipe
          }
    hSetBinaryMode hout True
    out <- BS.hGetContents hout
    err <- BS.hGetContents herr
    code <- waitForProcess ph
    pure (code, out, err)
  pure $ case res of
    Left (e :: IOException) -> Left ("git の実行に失敗しました: " <> T.pack (show e))
    Right (ExitSuccess, out, _) -> Right out
    Right (ExitFailure _, _, err) ->
      Left ("git コマンドが失敗しました: " <> TE.decodeUtf8Lenient err)

parseLsTreeRecords :: ByteString -> Either Text [(ByteString, ByteString, ByteString, ByteString)]
parseLsTreeRecords raw =
  mapM parseOne (filter (not . BS.null) (BS.split 0 raw))
  where
    parseOne recBytes =
      case BS.elemIndex 9 recBytes of
        Nothing -> Left "git ls-tree の出力形式が不正です（タブがありません）"
        Just tabIdx ->
          let (meta, rest) = BS.splitAt tabIdx recBytes
              path = BS.drop 1 rest
           in case B8.words meta of
                [mode, kind, oid] -> Right (mode, kind, oid, path)
                _ -> Left "git ls-tree のメタデータ形式が不正です"

readGitBlobs :: FilePath -> [ByteString] -> IO (Either Text (Map.Map ByteString ByteString))
readGitBlobs _ [] = pure (Right Map.empty)
readGitBlobs repo oids = do
  res <- try $ do
    (Just hin, Just hout, Just herr, ph) <-
      createProcess
        (proc "git" ["-C", repo, "cat-file", "--batch"])
          { std_in = CreatePipe,
            std_out = CreatePipe,
            std_err = CreatePipe
          }
    hSetBinaryMode hin True
    hSetBinaryMode hout True
    -- Write the object IDs and read stdout and stderr at the same time, so
    -- that no pipe fills while git waits for the other (root ADR 0768).
    written <- newEmptyMVar
    _ <- forkIO $ do
      res <- try (forM_ oids (\oid -> BS.hPut hin oid >> BS.hPut hin "\n") >> hClose hin)
      putMVar written (res :: Either IOException ())
    errRead <- newEmptyMVar
    _ <- forkIO $ try (BS.hGetContents herr) >>= putMVar errRead
    out <- BS.hGetContents hout
    errRes <- takeMVar errRead
    code <- waitForProcess ph
    takeMVar written >>= either throwIO pure
    err <- either (throwIO :: IOException -> IO ByteString) pure errRes
    pure (code, out, err)
  pure $ case res of
    Left (e :: IOException) -> Left ("git cat-file の実行に失敗しました: " <> T.pack (show e))
    Right (ExitFailure _, _, err) ->
      Left ("git cat-file が失敗しました: " <> TE.decodeUtf8Lenient err)
    Right (ExitSuccess, out, _) -> parseBatch oids out Map.empty
  where
    parseBatch [] _ acc = Right acc
    parseBatch (oid : restOids) buf acc =
      case BS.elemIndex 10 buf of
        Nothing -> Left "git cat-file --batch のヘッダが途中で切れています"
        Just nlIdx ->
          let (hdr, afterNl) = BS.splitAt nlIdx buf
              body = BS.drop 1 afterNl
           in case B8.words hdr of
                [respOid, "blob", sizeBs] ->
                  case readMaybe (B8.unpack sizeBs) of
                    Nothing -> Left "git cat-file --batch のサイズが数値ではありません"
                    Just sz ->
                      let (content, remAfterContent) = BS.splitAt sz body
                          remAfterLf = BS.drop 1 remAfterContent
                       in if BS.length content /= sz
                            then Left "git cat-file --batch の本体が途中で切れています"
                            else do
                              unless (respOid == oid) $
                                Left "git cat-file --batch のオブジェクト ID が一致しません"
                              parseBatch restOids remAfterLf (Map.insert oid content acc)
                _ -> Left ("git cat-file --batch が期待外の応答を返しました: " <> TE.decodeUtf8Lenient hdr)
