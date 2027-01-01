{- | The PDFs that golem build wrote without an error, kept outside build/ in
@.golem/kept-pdf@, and what a build that writes no PDF says of them (root ADR
0800). Which are removed, which are shown and the text are pure functions;
the caller holds the lock of the project.
-}
module Golem.Driver.KeptPdf
  ( KeptPdfs (..),
    GolemBuild (..),
    KeptInput (..),
    keptInput,
    KeptRecord (..),
    encodeKeptRecord,
    decodeKeptRecord,
    KeptId (..),
    keptFolderName,
    parseKeptFolderName,
    supersededKept,
    shownKept,
    ShownKept (..),
    BuildNow (..),
    keptMessage,
    keptFacts,
    KeptSource (..),
    bookPdfOf,
    keepPdf,
    readShownKept,
  )
where

import Control.Exception (IOException, try)
import Control.Monad (filterM, forM, forM_, unless)
import Data.Aeson ((.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Encoding qualified as Json
import Data.Aeson.Types (parseMaybe)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isAscii, isDigit)
import Data.List (isPrefixOf, sort, sortOn, stripPrefix)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isNothing, listToMaybe, mapMaybe)
import Data.Ord (Down (..))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver.FontApproval (digest)
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (normalizeRelative)
import Golem.Syntax (Fact (..), Profile (..))
import System.Directory (createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, listDirectory, pathIsSymbolicLink, removeDirectoryRecursive, renameDirectory, renameFile)
import System.FilePath (dropExtension, isRelative, takeExtension, takeFileName, (</>))
import System.IO.Temp (withTempDirectory)
import Text.Read (readMaybe)

-- | What a build does with the kept PDFs (root ADR 0800).
data KeptPdfs
  = -- | neither: a check, a build in memory
    NoKeptPdfs
  | -- | only tell of them when no PDF is written: --snapshot-stdin and --font-approval
    TellKeptPdfs
  | -- | keep the PDFs written, too
    KeepPdfs
  deriving stock (Eq, Show)

-- | A golem: its version and the commit of its source, when it was built with GOLEM_COMMIT.
data GolemBuild = GolemBuild {gbVersion :: !Text, gbCommit :: !(Maybe Text)}
  deriving stock (Eq, Show)

-- | A file the build read. One outside the project is recorded without its place.
data KeptInput
  = InputPath !FilePath !Text
  | InputOutside !FilePath !Text
  deriving stock (Eq, Ord, Show)

-- | The record of a file read under a path, with the SHA-256 of its bytes. The path is written with / on every OS.
keptInput :: FilePath -> Text -> KeptInput
keptInput path
  | isRelative path, Right inside <- normalizeRelative path = InputPath inside
  | otherwise = InputOutside (takeFileName path)

-- | kept.json.
data KeptRecord = KeptRecord
  { krTarget :: !Text,
    krProfile :: !Profile,
    krMarks :: !Text,
    krGolem :: !GolemBuild,
    krPdfFile :: !Text,
    krPdfSha256 :: !Text,
    krInputs :: ![KeptInput]
  }
  deriving stock (Eq, Show)

-- | The bytes of kept.json, without a time or a place outside the project.
encodeKeptRecord :: KeptRecord -> BL.ByteString
encodeKeptRecord r =
  (<> "\n") . Json.encodingToLazyByteString . Json.pairs $
    "version" .= (1 :: Int)
      <> "target" .= krTarget r
      <> "profile" .= profileName (krProfile r)
      <> "marks" .= krMarks r
      <> Json.pair "golem" (Json.pairs ("version" .= gbVersion (krGolem r) <> "commit" .= gbCommit (krGolem r)))
      <> Json.pair "pdf" (Json.pairs ("file" .= krPdfFile r <> "sha256" .= krPdfSha256 r))
      <> Json.pair "inputs" (Json.list input (krInputs r))
  where
    input = \case
      InputPath path sha -> Json.pairs ("path" .= path <> "sha256" .= sha)
      InputOutside name sha -> Json.pairs ("name" .= name <> "sha256" .= sha)

-- | kept.json of the version 1, or Nothing.
decodeKeptRecord :: BS.ByteString -> Maybe KeptRecord
decodeKeptRecord bytes = Aeson.decodeStrict' bytes >>= parseMaybe record
  where
    record = Aeson.withObject "kept.json" $ \o -> do
      version <- o .: "version"
      unless (version == (1 :: Int)) (fail "version")
      golem <- o .: "golem"
      pdf <- o .: "pdf"
      KeptRecord
        <$> o .: "target"
        <*> (o .: "profile" >>= maybe (fail "profile") pure . profileOf)
        <*> o .: "marks"
        <*> (GolemBuild <$> golem .: "version" <*> golem .:? "commit")
        <*> pdf .: "file"
        <*> pdf .: "sha256"
        <*> (o .: "inputs" >>= mapM input)
    input = Aeson.withObject "input" $ \o -> do
      sha <- o .: "sha256"
      o .:? "path" >>= maybe ((`InputOutside` sha) <$> o .: "name") (pure . (`InputPath` sha))

profileName :: Profile -> Text
profileName = \case
  Dev -> "dev"
  Prod -> "prod"

profileOf :: Text -> Maybe Profile
profileOf = \case
  "dev" -> Just Dev
  "prod" -> Just Prod
  _ -> Nothing

-- | The number of a kept PDF, which grows in each output, and its profile.
data KeptId = KeptId {kiNumber :: !Int, kiProfile :: !Profile}
  deriving stock (Eq, Show)

keptFolderName :: KeptId -> FilePath
keptFolderName (KeptId n profile) = replicate (4 - length (show n)) '0' <> show n <> "-" <> T.unpack (profileName profile)

parseKeptFolderName :: FilePath -> Maybe KeptId
parseKeptFolderName name = case break (== '-') name of
  (digits, '-' : profile)
    | length digits >= 4,
      length digits <= 9,
      all (\c -> isAscii c && isDigit c) digits ->
        KeptId <$> readMaybe digits <*> profileOf (T.pack profile)
  _ -> Nothing

-- | The kept PDFs of an output to remove: all but the newest three of prod and the newest one of dev.
supersededKept :: [KeptId] -> [KeptId]
supersededKept kept = beyond 3 Prod <> beyond 1 Dev
  where
    beyond n profile = drop n (newestFirst [k | k <- kept, kiProfile k == profile])

-- | The kept PDFs of an output to show: the newest of prod, and the newest of dev when it is newer or alone.
shownKept :: [KeptId] -> [KeptId]
shownKept kept = case (newest Prod, newest Dev) of
  (Just prod, Just dev) | kiNumber dev < kiNumber prod -> [prod]
  (prod, dev) -> catMaybes [prod, dev]
  where
    newest profile = listToMaybe (newestFirst [k | k <- kept, kiProfile k == profile])

newestFirst :: [KeptId] -> [KeptId]
newestFirst = sortOn (Down . kiNumber)

-- | A kept PDF to show, compared with the files of now.
data ShownKept = ShownKept
  { skProfile :: !Profile,
    -- | the path of the PDF from the root of the project
    skPath :: !Text,
    -- | Nothing when kept.json cannot be read
    skRecord :: !(Maybe KeptRecord),
    -- | the paths whose files changed or are gone
    skChanged :: ![Text],
    -- | the names of the files outside the project, which are not compared
    skOutside :: ![Text]
  }
  deriving stock (Eq, Show)

-- | What the build that wrote no PDF is.
data BuildNow = BuildNow
  { bnGolem :: !GolemBuild,
    bnProfile :: !Profile,
    bnMarks :: !Text
  }
  deriving stock (Eq, Show)

-- | Whether two golems are the same: Nothing when a commit is not known.
sameGolem :: GolemBuild -> GolemBuild -> Maybe Bool
sameGolem a b
  | gbVersion a /= gbVersion b = Just False
  | otherwise = (==) <$> gbCommit a <*> gbCommit b

-- | The message of G08157.
keptMessage :: BuildNow -> [ShownKept] -> Text
keptMessage now kept =
  T.intercalate "\n  " $
    ["今回の PDF は書き出せませんでした。前に書き出せた PDF を残しています"]
      <> concatMap one kept
      <> ["今の原稿の PDF ではありません。入稿に使うなら、全ページを見て確かめてください"]
  where
    one k =
      skPath k : case skRecord k of
        Nothing -> [profileName (skProfile k) <> "、kept.json を読めないので、作った golem と、その後に変わった入力は分かりません"]
        Just r ->
          (profileName (skProfile k) <> "、トンボ " <> krMarks r <> "、golem " <> gbVersion (krGolem r) <> "（" <> golemNote (krGolem r) <> "）")
            : changes k r
              <> ["比べていない、プロジェクトの外の入力: " <> names (skOutside k) | not (null (skOutside k))]
    golemNote was =
      maybe "コミット不明" short (gbCommit was) <> "、" <> case sameGolem was (bnGolem now) of
        Just True -> "今と同じ"
        Just False -> "今は " <> gbVersion (bnGolem now) <> maybe "" (("、" <>) . short) (gbCommit (bnGolem now))
        Nothing -> "今と同じ golem かどうかは分かりません"
    short = T.take 9
    changes k r
      | not (null (skChanged k)) = ["その後に変わった入力: " <> names (skChanged k)]
      | not (null (skOutside k)) || sameGolem (krGolem r) (bnGolem now) /= Just False = ["その後に変わった入力: なし"]
      -- the options change the PDF as well, so golem is not the only difference
      | skProfile k /= bnProfile now || krMarks r /= bnMarks now = ["読んだ入力は同じで、golem と、プロファイルかトンボの指定が違います"]
      | otherwise = ["読んだ入力は同じで、golem だけが違います"]
    names xs = T.intercalate "、" (take 5 xs <> ["ほか " <> T.pack (show (length xs - 5)) <> " 件" | length xs > 5])

-- | The facts of G08157: what the message says, with every changed input.
keptFacts :: BuildNow -> [ShownKept] -> [(Text, Fact)]
keptFacts now kept =
  ("golem-version", FactText (gbVersion (bnGolem now)))
    : [("golem-commit", FactText c) | Just c <- [gbCommit (bnGolem now)]]
      <> concatMap one kept
  where
    one k =
      let key name = profileName (skProfile k) <> "-" <> name
       in (key "path", FactText (skPath k)) : case skRecord k of
            Nothing -> []
            Just r ->
              [(key "marks", FactText (krMarks r)), (key "golem-version", FactText (gbVersion (krGolem r)))]
                <> [(key "golem-commit", FactText c) | Just c <- [gbCommit (krGolem r)]]
                <> [(key "same-golem", FactBool same) | Just same <- [sameGolem (krGolem r) (bnGolem now)]]
                <> [(key "changed-inputs", FactTexts (skChanged k)), (key "outside-inputs", FactTexts (skOutside k))]

keptRoot :: FilePath
keptRoot = ".golem/kept-pdf"

{- | The first folder on the way to the kept PDFs of an output that is a
symbolic link or a file, with why nothing is written there.
-}
unsafeKeptFolder :: FilePath -> FilePath -> IO (Maybe Text)
unsafeKeptFolder root output = listToMaybe . catMaybes <$> mapM unsafe folders
  where
    folders = [".golem", keptRoot] <> [keptRoot <> "/" <> take end output | (end, '/') <- zip [0 ..] output] <> [keptRoot <> "/" <> output]
    unsafe folder = do
      link <- isLink (root </> folder)
      file <- doesFileExist (root </> folder)
      pure $
        if link
          then Just (T.pack folder <> " がシンボリックリンクです")
          else if file then Just (T.pack folder <> " に通常のファイルがあります") else Nothing

isLink :: FilePath -> IO Bool
isLink path = either (\(_ :: IOException) -> False) id <$> try (pathIsSymbolicLink path)

-- | The kept PDFs of an output with the names of their PDFs. A folder without a PDF is not one.
listKept :: FilePath -> IO [(KeptId, FilePath)]
listKept dir = do
  there <- doesDirectoryExist dir
  names <- if there then listDirectory dir else pure []
  fmap catMaybes . forM [(k, name) | name <- names, Just k <- [parseKeptFolderName name]] $ \(k, name) -> do
    real <- (&&) <$> doesDirectoryExist (dir </> name) <*> (not <$> isLink (dir </> name))
    files <- if real then sort <$> listDirectory (dir </> name) else pure []
    pdfs <- filterM (\file -> doesFileExist (dir </> name </> file)) files
    pure ((k,) <$> bookPdfOf pdfs)

{- | The PDF of the book among the files of a build: the one of the shortest
name, as those of its plates of finishing add to it (root ADR 0840), and
not the copy of a PDF of an insert (root ADR 0847) or the lines of the die
(root ADR 0843), unless plates have its name.
-}
bookPdfOf :: [FilePath] -> Maybe FilePath
bookPdfOf files = listToMaybe (sortOn (\file -> (beside file, length file)) pdfs)
  where
    pdfs = [file | file <- files, takeExtension file == ".pdf"]
    beside file = (isInsert file || file == "die.pdf") && not (any ((dropExtension file <> ".") `isPrefixOf`) (filter (/= file) pdfs))
    isInsert file = maybe False (all isDigit) (stripPrefix "insert-" (dropExtension file))

-- | A PDF to keep, with the files next to it.
data KeptSource = KeptSource
  { -- | the folder of the output under @.golem/kept-pdf@: @pdf@ or @pdf-outputs/\<name>@
    ksOutput :: !FilePath,
    ksTarget :: !Text,
    ksBuild :: !BuildNow,
    -- | the paths of the files written in build/, one of them the PDF
    ksFiles :: ![FilePath],
    -- | the files that the build read
    ksInputs :: ![(FilePath, BS.ByteString)]
  }

{- | Keep a PDF: written to a folder of another name, renamed, and only then
the superseded ones removed. Nothing is added when the newest of the profile
has the same bytes. The result is why it could not be done.
-}
keepPdf :: FilePath -> KeptSource -> IO (Maybe Text)
keepPdf root source =
  unsafeKeptFolder root (ksOutput source) >>= \case
    Just why -> pure (Just why)
    Nothing -> either (\(e :: IOException) -> Just (T.pack (show e))) (const Nothing) <$> try keep
  where
    dir = root </> keptRoot </> ksOutput source
    profile = bnProfile (ksBuild source)
    keep = do
      files <- mapM (\path -> (takeFileName path,) <$> BS.readFile path) (ksFiles source)
      kept <- map fst <$> listKept dir
      let previous = listToMaybe (newestFirst [k | k <- kept, kiProfile k == profile])
      same <- maybe (pure False) (holds files) previous
      -- a folder that is no longer a kept PDF has its number too
      taken <- mapMaybe parseKeptFolderName <$> (doesDirectoryExist dir >>= \there -> if there then listDirectory dir else pure [])
      let new = KeptId (maximum (0 : map kiNumber taken) + 1) profile
      unless same (add files (dir </> keptFolderName new))
      forM_ (supersededKept ([new | not same] <> kept)) $ \k -> removeDirectoryRecursive (dir </> keptFolderName k)
    holds files k = do
      let folder = dir </> keptFolderName k
      names <- listDirectory folder
      -- not .DS_Store, which Finder leaves in a folder it opened
      if sort [name | name <- names, name /= recordName, not ("." `isPrefixOf` name)] /= sort (map fst files)
        then pure False
        else allM (\(name, bytes) -> (== bytes) <$> BS.readFile (folder </> name)) files
    add files folder = do
      createDirectoryIfMissing True dir
      -- what a build that was killed left
      left <- filter (temporary `isPrefixOf`) <$> listDirectory dir
      forM_ left $ \name -> do
        link <- isLink (dir </> name)
        unless link (removeDirectoryRecursive (dir </> name))
      withTempDirectory dir temporary $ \temp -> do
        ignored <- (||) <$> isLink ignore <*> doesFileExist ignore
        unless ignored $ BS.writeFile (temp </> "ignore") "*\n" >> renameFile (temp </> "ignore") ignore
        let staged = temp </> "new"
        createDirectory staged
        forM_ files $ \(name, bytes) -> BS.writeFile (staged </> name) bytes
        BL.writeFile (staged </> recordName) (encodeKeptRecord (record files))
        renameDirectory staged folder
    temporary = ".new-"
    ignore = root </> keptRoot </> ".gitignore"
    record files =
      let (name, bytes) = fromMaybe ("", "") (bookPdfOf (map fst files) >>= \n -> (n,) <$> lookup n files)
       in KeptRecord
            { krTarget = ksTarget source,
              krProfile = profile,
              krMarks = bnMarks (ksBuild source),
              krGolem = bnGolem (ksBuild source),
              krPdfFile = T.pack name,
              krPdfSha256 = digest bytes,
              krInputs = sort [keptInput path (digest input) | (path, input) <- ksInputs source]
            }

recordName :: FilePath
recordName = "kept.json"

allM :: (a -> IO Bool) -> [a] -> IO Bool
allM test = \case
  [] -> pure True
  x : xs -> test x >>= \ok -> if ok then allM test xs else pure False

{- | The kept PDFs of an output to show, compared with the files of the
project as the build reads them. None behind a symbolic link.
-}
readShownKept :: FilePath -> Files -> FilePath -> IO [ShownKept]
readShownKept root files output = do
  unsafe <- unsafeKeptFolder root output
  found <- if isNothing unsafe then try (listKept dir) else pure (Right [])
  let kept = either (\(_ :: IOException) -> []) id found
      shown = [(k, pdf) | k <- shownKept (map fst kept), (k', pdf) <- kept, k' == k]
  records <- forM shown $ \(k, pdf) -> do
    bytes <- try (BS.readFile (dir </> keptFolderName k </> recordName))
    pure (k, pdf, either (\(_ :: IOException) -> Nothing) decodeKeptRecord bytes)
  -- each file is read once for the two of them
  now <- fmap Map.fromList . forM (dedupe [path | (_, _, Just r) <- records, InputPath path _ <- krInputs r]) $ \path -> do
    bytes <- try (filesRead files path)
    pure (path, either (\(_ :: IOException) -> Nothing) (Just . digest) bytes)
  pure
    [ ShownKept
        { skProfile = kiProfile k,
          skPath = T.pack (keptRoot <> "/" <> output <> "/" <> keptFolderName k <> "/" <> pdf),
          skRecord = record,
          skChanged = [T.pack path | Just r <- [record], InputPath path sha <- krInputs r, Map.lookup path now /= Just (Just sha)],
          skOutside = [T.pack name | Just r <- [record], InputOutside name _ <- krInputs r]
        }
    | (k, pdf, record) <- records
    ]
  where
    dir = root </> keptRoot </> output
    dedupe = Map.keys . Map.fromList . map (,())
