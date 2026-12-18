{- | golem aleph (root ADR 0736): CLI subcommands exposing regex-matches-v1
and anchor-v1 as single-line JSON for Aleph.
-}
module Aleph
  ( AlephCommand (..),
    AlephAnchorCommand (..),
    runAleph,
  )
where

import Control.Exception (SomeException, try)
import Control.Monad (when)
import Data.Aeson qualified as J
import Data.Aeson.Types (parseEither, (.:))
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe)
import Data.Scientific qualified as Scientific
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Cli.Snapshot (parseSnapshot, snapshotFiles)
import Golem.Driver (Evaluated (..), evaluateProjectWith, sourceInfos, withEvaluatedSources)
import Golem.Driver.RegexMatches (MatchCandidate (..), MatchSpan (..), RegexMatches (..), regexMatchesV1)
import Golem.Parser.Anchor (Anchor (..), AnchorStep (..), anchorV1, resolveAnchorV1)
import Golem.Parser.Read (checkText)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Manifest qualified as PM
import Golem.Syntax (Diagnostic, FileId (..), LineCol (..), Profile (..), SourceInfo (..), jsonString, mkLineIndex, offsetToUtf16LineCol, renderJson)
import System.Directory (doesFileExist)
import System.Exit (ExitCode (..))
import System.FilePath (splitDirectories)
import System.IO (hSetBinaryMode, stderr, stdin)

data AlephCommand
  = AlephRegexMatches !(Maybe FilePath) !Bool
  | AlephAnchor !AlephAnchorCommand

data AlephAnchorCommand
  = AlephAnchorEncode !Int !Int !(Maybe FilePath)
  | AlephAnchorResolve !String !(Maybe FilePath)

runAleph :: (Map FileId SourceInfo -> [Diagnostic] -> IO ()) -> AlephCommand -> IO ExitCode
runAleph putHuman = \case
  AlephRegexMatches mProject useSnapshot -> runRegexMatches putHuman (fromMaybe "." mProject) useSnapshot
  AlephAnchor (AlephAnchorEncode start end mFile) -> runAnchorEncode start end mFile
  AlephAnchor (AlephAnchorResolve pathJson mFile) -> runAnchorResolve pathJson mFile

runRegexMatches :: (Map FileId SourceInfo -> [Diagnostic] -> IO ()) -> FilePath -> Bool -> IO ExitCode
runRegexMatches putHuman root useSnapshot = do
  mSnap <-
    if useSnapshot
      then Just . parseSnapshot <$> (hSetBinaryMode stdin True >> BS.getContents)
      else pure Nothing
  case sequence mSnap of
    Left why -> TIO.hPutStrLn stderr ("golem aleph regex-matches: " <> why) >> pure (ExitFailure 1)
    Right snap -> do
      let files = maybe (diskFiles root) (`snapshotFiles` diskFiles root) snap
      evaluateProjectWith files Map.empty Dev root >>= \case
        Left pf -> putHuman (pfSources pf) (pfDiagnostics pf) >> pure (ExitFailure 1)
        Right e -> do
          let project = evProject e
              slashed = T.intercalate "/" . map T.pack . splitDirectories
              orNothing :: IO a -> IO (Maybe a)
              orNothing act = either (\(_ :: SomeException) -> Nothing) Just <$> try act
              named name = fmap (name,)
          manuscripts <- traverse (\sf -> named ("manuscript:" <> slashed (sfPath sf)) <$> orNothing (filesRead files (sfPath sf))) (Map.elems (projectSources project))
          settings <- traverse (\f -> named ("settings:" <> T.pack f) <$> orNothing (filesRead files f)) ["manifest.toml", "style.toml"]
          lock <- traverse (\f -> named ("settings:" <> T.pack f) <$> orNothing (filesRead files f)) ["plugins.lock" | not (Map.null (PM.manifestPlugins (projectManifest project)))]
          extensions <- traverse (\(name, path) -> named ("extension:" <> name) <$> orNothing (filesRead files path)) [(name, path) | (name, d) <- Map.toList (PM.manifestPlugins (projectManifest project)), PM.PluginPath path <- [PM.pdSource d]]
          let inputs = catMaybes (manuscripts <> settings <> lock <> extensions)
              rm = regexMatchesV1 inputs e
              sources = Map.insert (evStyleFile e) (SourceInfo "style.toml" (mkLineIndex (evStyleText e))) (withEvaluatedSources e (sourceInfos project))
          TIO.putStrLn (encodeRegexMatches sources rm)
          pure ExitSuccess

encodeRegexMatches :: Map FileId SourceInfo -> RegexMatches -> Text
encodeRegexMatches sources rm =
  "{\"version\":1,\"input_sha256\":"
    <> jsonString (rmInputSha256 rm)
    <> ",\"diagnostics\":"
    <> T.stripEnd (renderJson sources (rmDiagnostics rm))
    <> ",\"candidates\":["
    <> T.intercalate "," (map encodeCandidate (rmCandidates rm))
    <> "]}"
  where
    encodeCandidate c =
      "{\"rule\":"
        <> tshow (mcRule c)
        <> ",\"paragraph\":"
        <> jsonString (mcParagraph c)
        <> ",\"spans\":["
        <> T.intercalate "," (map encodeSpan (mcSpans c))
        <> "],\"styled\":"
        <> jsonBool (mcStyled c)
        <> ",\"boxed\":"
        <> jsonBool (mcBoxed c)
        <> ",\"width_em\":"
        <> maybe "null" encodeRational (mcWidthEm c)
        <> ",\"reason\":"
        <> jsonString (mcReason c)
        <> ",\"conflict\":"
        <> maybe "null" tshow (mcConflict c)
        <> "}"
    encodeSpan s =
      "{\"file\":"
        <> jsonString (msFile s)
        <> ",\"start\":"
        <> tshow (msStart s)
        <> ",\"end\":"
        <> tshow (msEnd s)
        <> "}"
    jsonBool b = if b then "true" else "false"
    encodeRational r =
      case Scientific.fromRationalRepetendLimited 12 r of
        Right (s, Nothing) -> TE.decodeUtf8 (BL.toStrict (J.encode s))
        _ -> TE.decodeUtf8 (BL.toStrict (J.encode (fromRational r :: Double)))

runAnchorEncode :: Int -> Int -> Maybe FilePath -> IO ExitCode
runAnchorEncode start end mFile =
  readManuscript "golem aleph anchor encode" mFile >>= \case
    Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
    Right (bytes, decoded) ->
      case anchorV1 bytes (start, end) of
        Nothing -> TIO.hPutStrLn stderr "golem aleph anchor encode: 範囲が不正です" >> pure (ExitFailure 1)
        Just a -> do
          let li = mkLineIndex decoded
              startPos = offsetToUtf16LineCol li start
              endPos = offsetToUtf16LineCol li end
          TIO.putStrLn $
            "{\"sha256\":"
              <> jsonString (anchorSha256 a)
              <> ",\"path\":["
              <> T.intercalate "," (map encodeStep (anchorPath a))
              <> "],\"start\":"
              <> tshow (anchorStart a)
              <> ",\"end\":"
              <> tshow (anchorEnd a)
              <> ",\"start_pos\":"
              <> encodeLineCol startPos
              <> ",\"end_pos\":"
              <> encodeLineCol endPos
              <> "}"
          pure ExitSuccess
  where
    encodeStep s =
      "{\"kind\":"
        <> jsonString (anchorKind s)
        <> ",\"index\":"
        <> tshow (anchorIndex s)
        <> "}"

runAnchorResolve :: String -> Maybe FilePath -> IO ExitCode
runAnchorResolve pathJson mFile =
  case parseAnchorPath pathJson of
    Left why -> TIO.hPutStrLn stderr ("golem aleph anchor resolve: --path の JSON が不正です: " <> T.pack why) >> pure (ExitFailure 2)
    Right steps ->
      readManuscript "golem aleph anchor resolve" mFile >>= \case
        Left err -> TIO.hPutStrLn stderr err >> pure (ExitFailure 1)
        Right (bytes, decoded) ->
          case resolveAnchorV1 bytes steps of
            Nothing -> TIO.putStrLn "{\"found\":false}" >> pure ExitSuccess
            Just (absStart, absEnd) -> do
              let li = mkLineIndex decoded
                  startPos = offsetToUtf16LineCol li absStart
                  endPos = offsetToUtf16LineCol li absEnd
              TIO.putStrLn $
                "{\"found\":true,\"start\":"
                  <> tshow absStart
                  <> ",\"end\":"
                  <> tshow absEnd
                  <> ",\"start_pos\":"
                  <> encodeLineCol startPos
                  <> ",\"end_pos\":"
                  <> encodeLineCol endPos
                  <> "}"
              pure ExitSuccess

parseAnchorPath :: String -> Either String [AnchorStep]
parseAnchorPath raw = do
  val <- J.eitherDecodeStrict' (TE.encodeUtf8 (T.pack raw))
  parseEither (J.withArray "AnchorPath" (mapM parseStep . toList)) val
  where
    parseStep = J.withObject "AnchorStep" $ \o -> do
      kind <- o .: "kind"
      idx <- o .: "index"
      when (idx < 0) (fail "index must be non-negative")
      pure (AnchorStep kind idx)

readManuscript :: Text -> Maybe FilePath -> IO (Either Text (BS.ByteString, Text))
readManuscript prefix mFile = do
  eBytes <- case mFile of
    Nothing -> Right <$> (hSetBinaryMode stdin True >> BS.getContents)
    Just "-" -> Right <$> (hSetBinaryMode stdin True >> BS.getContents)
    Just path -> do
      exists <- doesFileExist path
      if exists
        then Right <$> BS.readFile path
        else pure (Left (prefix <> ": ファイルがありません: " <> T.pack path))
  pure $ do
    bytes <- eBytes
    decoded <- either (const (Left (prefix <> ": 不正な UTF-8 です"))) Right (TE.decodeUtf8' bytes)
    case checkText (FileId 0) decoded of
      [] -> Right (bytes, decoded)
      _ -> Left (prefix <> ": 原稿の文字列が不正です")

encodeLineCol :: LineCol -> Text
encodeLineCol (LineCol l c) =
  "{\"line\":" <> tshow l <> ",\"utf16_col\":" <> tshow c <> "}"

tshow :: (Show a) => a -> Text
tshow = T.pack . show
