{- | Suite lock file (root ADR 0665): pins the nine tools of the suite
(golem, aleph, sofel, shem, ktav, emet, mimoid, peg-hs, panini-lint) and
optional source dependencies in a canonical version-1 @suite.lock.toml@,
computes canonical commit-tree source SHA-256 digests, and separates the
pre-signing verification lock from the final lock via @verification-sha256@.
-}
module Golem.Project.SuiteLock
  ( Artifact (..),
    Tool (..),
    SourceDependency (..),
    SuiteLock (..),
    TreeEntry (..),
    requiredToolIds,
    isValidHex64,
    computeTreeSourceSha256,
    parseSuiteLock,
    renderSuiteLock,
    verificationDigest,
    finalizeSuiteLock,
    verifyVerificationHash,
    verifyToolArtifact,
    verifySuiteAbi,
  )
where

import Control.Monad (forM, unless, when)
import Data.Bits (shiftR, (.&.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isDigit)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64, Word8)
import Golem.Project.Manifest (readTomlTable)
import Golem.Project.Publication (sha256Hex)
import Toml.Semantics (Table' (..), Value' (..))

-- | A target-specific binary artifact and its SHA-256 digest.
data Artifact = Artifact
  { artifactName :: !Text,
    artifactSha256 :: !Text
  }
  deriving stock (Eq, Ord, Show)

-- | One tool entry in suite.lock.toml.
data Tool = Tool
  { toolRepository :: !Text,
    toolVersion :: !Text,
    toolCommit :: !Text,
    toolSourceSha256 :: !Text,
    toolPurpose :: !Text,
    toolDependencies :: ![Text],
    toolAbi :: !(Maybe Text),
    toolSourceOnly :: !Bool,
    toolArtifacts :: !(Map Text Artifact)
  }
  deriving stock (Eq, Ord, Show)

-- | An independent source dependency (such as Megillah embedded in Aleph).
data SourceDependency = SourceDependency
  { depRepository :: !Text,
    depVersion :: !Text,
    depCommit :: !Text,
    depSourceSha256 :: !Text
  }
  deriving stock (Eq, Ord, Show)

-- | Version 1 suite.lock.toml.
data SuiteLock = SuiteLock
  { suiteVersion :: !Int,
    suiteTools :: !(Map Text Tool),
    suiteSourceDependencies :: !(Map Text SourceDependency),
    suiteVerificationSha256 :: !(Maybe Text)
  }
  deriving stock (Eq, Ord, Show)

-- | One entry of a Git commit tree for source-sha256 computation.
data TreeEntry = TreeEntry
  { -- | Six-digit octal Git mode in ASCII (e.g. "100644", "100755", "120000", "160000").
    entryMode :: !ByteString,
    -- | Relative path in UTF-8 bytes.
    entryPath :: !ByteString,
    -- | Blob bytes, symlink target bytes, or lowercase hex commit ID for gitlinks.
    entryContent :: !ByteString
  }
  deriving stock (Eq, Show)

-- | The nine required tool IDs of the suite (sorted in UTF-8 order).
requiredToolIds :: [Text]
requiredToolIds =
  [ "aleph",
    "emet",
    "golem",
    "ktav",
    "mimoid",
    "panini-lint",
    "peg-hs",
    "shem",
    "sofel"
  ]

-- | True when the text is 64 lower-case hexadecimal characters.
isValidHex64 :: Text -> Bool
isValidHex64 t =
  T.length t == 64 && T.all (\c -> isDigit c || (isAsciiLower c && c <= 'f')) t

isValidOctalMode :: ByteString -> Bool
isValidOctalMode bs =
  BS.length bs == 6 && BS.all (\w -> w >= 0x30 && w <= 0x37) bs

word64BE :: Word64 -> ByteString
word64BE n =
  BS.pack
    [ byteAt 56,
      byteAt 48,
      byteAt 40,
      byteAt 32,
      byteAt 24,
      byteAt 16,
      byteAt 8,
      byteAt 0
    ]
  where
    byteAt :: Int -> Word8
    byteAt s = fromIntegral ((n `shiftR` s) .&. 0xff)

{- | Compute the canonical source SHA-256 of a commit tree (root ADR 0665):
entries sorted by relative path in UTF-8 byte order, each of mode, path and
content prefixed with its 64-bit big-endian byte length.
-}
computeTreeSourceSha256 :: [TreeEntry] -> Either Text Text
computeTreeSourceSha256 entries = do
  let sorted = sortOn entryPath entries
  checkDuplicates sorted
  chunks <- forM sorted $ \e -> do
    unless (isValidOctalMode (entryMode e)) $
      Left ("Git モードは 6 桁の八進表記でなければなりません: " <> TE.decodeUtf8Lenient (entryMode e))
    pure (prefixed (entryMode e) <> prefixed (entryPath e) <> prefixed (entryContent e))
  pure (sha256Hex (BS.concat chunks))
  where
    prefixed bs = word64BE (fromIntegral (BS.length bs)) <> bs
    checkDuplicates (x : y : xs)
      | entryPath x == entryPath y =
          Left ("ツリー内のパスが重複しています: " <> TE.decodeUtf8Lenient (entryPath x))
      | otherwise = checkDuplicates (y : xs)
    checkDuplicates _ = Right ()

-- | Parse and validate a version-1 @suite.lock.toml@.
parseSuiteLock :: Text -> Either [Text] SuiteLock
parseSuiteLock src = case readTomlTable src of
  Nothing -> Left ["suite.lock.toml を TOML として解釈できません"]
  Just root -> do
    let MkTable m = root
    checkUnknownKeys "suite.lock.toml" ["version", "verification-sha256", "tools", "source-dependencies"] m
    ver <- case Map.lookup "version" m of
      Just (_, Integer' _ 1) -> Right 1
      Just _ -> Left ["version は 1 でなければなりません"]
      Nothing -> Left ["version がありません"]
    verHash <- case Map.lookup "verification-sha256" m of
      Nothing -> Right Nothing
      Just (_, Text' _ h)
        | isValidHex64 h -> Right (Just h)
        | otherwise -> Left ["verification-sha256 は 64 桁の小文字十六進でなければなりません"]
      Just _ -> Left ["verification-sha256 は文字列でなければなりません"]
    toolsTable <- case Map.lookup "tools" m of
      Just (_, Table' _ t) -> Right t
      Just _ -> Left ["tools はテーブルでなければなりません"]
      Nothing -> Left ["tools がありません"]
    tools <- parseTools toolsTable
    deps <- case Map.lookup "source-dependencies" m of
      Nothing -> Right Map.empty
      Just (_, Table' _ t) -> parseSourceDeps t
      Just _ -> Left ["source-dependencies はテーブルでなければなりません"]
    Right
      SuiteLock
        { suiteVersion = ver,
          suiteTools = tools,
          suiteSourceDependencies = deps,
          suiteVerificationSha256 = verHash
        }

parseTools :: Table' a -> Either [Text] (Map Text Tool)
parseTools (MkTable m) = do
  let missing = filter (`Map.notMember` m) requiredToolIds
  unless (null missing) $
    Left ["必須のツールが不足しています: " <> T.intercalate ", " missing]
  entries <- forM (Map.toList m) $ \(tid, (_, v)) -> case v of
    Table' _ t -> (tid,) <$> parseTool tid t
    _ -> Left ["tools." <> tid <> " はテーブルでなければなりません"]
  Right (Map.fromList entries)

parseTool :: Text -> Table' a -> Either [Text] Tool
parseTool tid (MkTable m) = do
  let ctx = "tools." <> tid
  checkUnknownKeys
    ctx
    [ "repository",
      "version",
      "commit",
      "source-sha256",
      "purpose",
      "dependencies",
      "abi",
      "source-only",
      "artifacts"
    ]
    m
  repo <- reqText ctx "repository" m
  ver <- reqText ctx "version" m
  commit <- reqText ctx "commit" m
  srcSha <- reqHex64 ctx "source-sha256" m
  purpose <- reqText ctx "purpose" m
  deps <- reqTextList ctx "dependencies" m
  abi <- optText ctx "abi" m
  srcOnly <- reqBool ctx "source-only" m
  artifacts <- case Map.lookup "artifacts" m of
    Nothing -> Right Map.empty
    Just (_, Table' _ t) -> parseArtifacts ctx t
    Just _ -> Left [ctx <> ".artifacts はテーブルでなければなりません"]
  when (srcOnly && not (Map.null artifacts)) $
    Left [ctx <> ": source-only = true のときは artifacts を空にしなければなりません"]
  when (not srcOnly && Map.null artifacts) $
    Left [ctx <> ": source-only = false のときは artifacts が必要です"]
  Right
    Tool
      { toolRepository = repo,
        toolVersion = ver,
        toolCommit = commit,
        toolSourceSha256 = srcSha,
        toolPurpose = purpose,
        toolDependencies = deps,
        toolAbi = abi,
        toolSourceOnly = srcOnly,
        toolArtifacts = artifacts
      }

parseArtifacts :: Text -> Table' a -> Either [Text] (Map Text Artifact)
parseArtifacts ctx (MkTable m) = do
  entries <- forM (Map.toList m) $ \(target, (_, v)) -> case v of
    Table' _ (MkTable am) -> do
      let actx = ctx <> ".artifacts." <> target
      checkUnknownKeys actx ["name", "sha256"] am
      n <- reqText actx "name" am
      h <- reqHex64 actx "sha256" am
      Right (target, Artifact n h)
    _ -> Left [ctx <> ".artifacts." <> target <> " はテーブルでなければなりません"]
  Right (Map.fromList entries)

parseSourceDeps :: Table' a -> Either [Text] (Map Text SourceDependency)
parseSourceDeps (MkTable m) = do
  entries <- forM (Map.toList m) $ \(did, (_, v)) -> case v of
    Table' _ (MkTable dm) -> do
      let dctx = "source-dependencies." <> did
      checkUnknownKeys dctx ["repository", "version", "commit", "source-sha256"] dm
      repo <- reqText dctx "repository" dm
      ver <- reqText dctx "version" dm
      commit <- reqText dctx "commit" dm
      srcSha <- reqHex64 dctx "source-sha256" dm
      Right (did, SourceDependency repo ver commit srcSha)
    _ -> Left ["source-dependencies." <> did <> " はテーブルでなければなりません"]
  Right (Map.fromList entries)

checkUnknownKeys :: Text -> [Text] -> Map Text v -> Either [Text] ()
checkUnknownKeys ctx allowed m =
  case filter (`notElem` allowed) (Map.keys m) of
    [] -> Right ()
    ks -> Left [ctx <> " に未知のキーがあります: " <> T.intercalate ", " ks]

reqText :: Text -> Text -> Map Text (a, Value' a) -> Either [Text] Text
reqText ctx k m = case Map.lookup k m of
  Just (_, Text' _ t) | not (T.null t) -> Right t
  Just (_, Text' _ _) -> Left [ctx <> "." <> k <> " は空にできません"]
  Just _ -> Left [ctx <> "." <> k <> " は文字列でなければなりません"]
  Nothing -> Left [ctx <> "." <> k <> " がありません"]

optText :: Text -> Text -> Map Text (a, Value' a) -> Either [Text] (Maybe Text)
optText ctx k m = case Map.lookup k m of
  Nothing -> Right Nothing
  Just (_, Text' _ t) | not (T.null t) -> Right (Just t)
  Just (_, Text' _ _) -> Left [ctx <> "." <> k <> " は空にできません"]
  Just _ -> Left [ctx <> "." <> k <> " は文字列でなければなりません"]

reqHex64 :: Text -> Text -> Map Text (a, Value' a) -> Either [Text] Text
reqHex64 ctx k m = do
  t <- reqText ctx k m
  if isValidHex64 t
    then Right t
    else Left [ctx <> "." <> k <> " は 64 桁の小文字十六進でなければなりません"]

reqBool :: Text -> Text -> Map Text (a, Value' a) -> Either [Text] Bool
reqBool ctx k m = case Map.lookup k m of
  Just (_, Bool' _ b) -> Right b
  Just _ -> Left [ctx <> "." <> k <> " は真偽値でなければなりません"]
  Nothing -> Left [ctx <> "." <> k <> " がありません"]

reqTextList :: Text -> Text -> Map Text (a, Value' a) -> Either [Text] [Text]
reqTextList ctx k m = case Map.lookup k m of
  Just (_, List' _ vs) -> forM vs $ \case
    Text' _ t -> Right t
    _ -> Left [ctx <> "." <> k <> " の要素は文字列でなければなりません"]
  Just _ -> Left [ctx <> "." <> k <> " は配列でなければなりません"]
  Nothing -> Left [ctx <> "." <> k <> " がありません"]

{- | Render a 'SuiteLock' canonically: tools sorted by ID, targets sorted by
target triple, UTF-8, LF line endings, and a single trailing newline.
-}
renderSuiteLock :: SuiteLock -> Text
renderSuiteLock lock =
  T.intercalate "\n" sections <> "\n"
  where
    sections =
      [T.intercalate "\n" headerLines]
        <> map renderTool (Map.toAscList (suiteTools lock))
        <> map renderDep (Map.toAscList (suiteSourceDependencies lock))
    headerLines =
      catMaybes
        [ Just ("version = " <> T.pack (show (suiteVersion lock))),
          (\h -> "verification-sha256 = " <> tomlStr h) <$> suiteVerificationSha256 lock
        ]
    renderTool (tid, t) =
      T.intercalate "\n" . catMaybes $
        [ Just ("[tools." <> tomlKey tid <> "]"),
          Just ("repository = " <> tomlStr (toolRepository t)),
          Just ("version = " <> tomlStr (toolVersion t)),
          Just ("commit = " <> tomlStr (toolCommit t)),
          Just ("source-sha256 = " <> tomlStr (toolSourceSha256 t)),
          Just ("purpose = " <> tomlStr (toolPurpose t)),
          Just ("dependencies = [" <> T.intercalate ", " (map tomlStr (toolDependencies t)) <> "]"),
          (\a -> "abi = " <> tomlStr a) <$> toolAbi t,
          Just ("source-only = " <> if toolSourceOnly t then "true" else "false"),
          if Map.null (toolArtifacts t)
            then Just "artifacts = {}"
            else Nothing
        ]
          <> map (Just . renderArtifact tid) (Map.toAscList (toolArtifacts t))
    renderArtifact tid (target, art) =
      T.intercalate
        "\n"
        [ "[tools." <> tomlKey tid <> ".artifacts." <> tomlKey target <> "]",
          "name = " <> tomlStr (artifactName art),
          "sha256 = " <> tomlStr (artifactSha256 art)
        ]
    renderDep (did, d) =
      T.intercalate
        "\n"
        [ "[source-dependencies." <> tomlKey did <> "]",
          "repository = " <> tomlStr (depRepository d),
          "version = " <> tomlStr (depVersion d),
          "commit = " <> tomlStr (depCommit d),
          "source-sha256 = " <> tomlStr (depSourceSha256 d)
        ]
    tomlKey k
      | T.all (\c -> isAsciiLower c || isDigit c || c == '-' || c == '_') k && not (T.null k) = k
      | otherwise = tomlStr k
    tomlStr t = "\"" <> T.concatMap escape t <> "\""
    escape = \case
      '"' -> "\\\""
      '\\' -> "\\\\"
      '\n' -> "\\n"
      '\r' -> "\\r"
      '\t' -> "\\t"
      c -> T.singleton c

-- | Compute the SHA-256 digest of the canonical verification lock bytes.
verificationDigest :: SuiteLock -> Text
verificationDigest lock =
  sha256Hex (TE.encodeUtf8 (renderSuiteLock lock {suiteVerificationSha256 = Nothing}))

{- | Produce the final distribution lock from a verification lock by embedding
its @verification-sha256@ and filling in signed/finalized artifacts.
-}
finalizeSuiteLock :: SuiteLock -> Map (Text, Text) Artifact -> SuiteLock
finalizeSuiteLock verLock signedArtifacts =
  let vHash = verificationDigest verLock
      updateTool tid tool =
        let updated =
              Map.fromList
                [ (target, art)
                | ((t, target), art) <- Map.toList signedArtifacts,
                  t == tid
                ]
         in if Map.null updated
              then tool
              else tool {toolSourceOnly = False, toolArtifacts = Map.union updated (toolArtifacts tool)}
   in verLock
        { suiteTools = Map.mapWithKey updateTool (suiteTools verLock),
          suiteVerificationSha256 = Just vHash
        }

-- | Verify that a final lock's @verification-sha256@ matches the verification lock bytes.
verifyVerificationHash :: ByteString -> SuiteLock -> Either Text ()
verifyVerificationHash verLockBytes finalLock =
  case suiteVerificationSha256 finalLock of
    Nothing -> Left "最終ロックに verification-sha256 がありません"
    Just expected ->
      let actual = sha256Hex verLockBytes
       in if actual == expected
            then Right ()
            else Left ("検査用ロックの SHA-256 が一致しません（期待: " <> expected <> "、実際: " <> actual <> "）")

-- | Verify a downloaded tool artifact's bytes against the suite lock.
verifyToolArtifact :: SuiteLock -> Text -> Text -> ByteString -> Either Text ()
verifyToolArtifact lock tid target bytes =
  case Map.lookup tid (suiteTools lock) of
    Nothing -> Left ("suite.lock.toml にツールがありません: " <> tid)
    Just tool -> case Map.lookup target (toolArtifacts tool) of
      Nothing -> Left ("suite.lock.toml にターゲットの配布物がありません: " <> tid <> " / " <> target)
      Just art ->
        let actual = sha256Hex bytes
         in if actual == artifactSha256 art
              then Right ()
              else Left ("配布物の SHA-256 が一致しません（" <> tid <> " / " <> target <> "、期待: " <> artifactSha256 art <> "、実際: " <> actual <> "）")

-- | Verify that expected tool ABIs match the suite lock.
verifySuiteAbi :: Map Text Text -> SuiteLock -> Either [Text] ()
verifySuiteAbi expectedAbis lock =
  case errs of
    [] -> Right ()
    _ -> Left errs
  where
    errs = concatMap checkOne (Map.toList expectedAbis)
    checkOne (tid, expected) = case Map.lookup tid (suiteTools lock) of
      Nothing -> ["suite.lock.toml にツールがありません: " <> tid]
      Just tool -> case toolAbi tool of
        Nothing -> ["suite.lock.toml に ABI が記録されていません: " <> tid]
        Just actual
          | actual == expected -> []
          | otherwise -> ["ABI が一致しません（" <> tid <> "、期待: " <> expected <> "、実際: " <> actual <> "）"]
