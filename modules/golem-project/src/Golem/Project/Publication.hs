{- | Publication profiles (root ADR 0664): a version 1 TOML file selects
at most one profile for each of the label, the series, the book, the role
and the author, and the profiles replace the inputs of the project by the
units of each key. What is resolved is fixed in publication.lock.json, or
in a file of its own for an edition (root ADR 0848).
-}
module Golem.Project.Publication
  ( Layer (..),
    Key (..),
    layerName,
    keyName,
    FontRecipe (..),
    Resource (..),
    EditionName,
    Profile (..),
    Publication (..),
    PublicationError (..),
    validIdentifier,
    parsePublication,
    selectedProfiles,
    styleFilesOf,
    Resolved (..),
    resolvePublication,
    resolvedFilesOf,
    resolvedManifest,
    selectedEdition,
    mentionsEdition,
    restyled,
    renderStyle,
    styleOrigin,
    lockFileNameOf,
    LockInput (..),
    renderLock,
    sha256Hex,
  )
where

import Control.Monad (unless, void)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isDigit, toLower)
import Data.Either (lefts, rights)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, mapMaybe, maybeToList)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Manifest (PdfOutputName, pdfOutputName, readTomlTable)
import Golem.Project.Paths (normalizeRelative)
import Golem.Syntax (LineCol (..), lineColToOffset, mkLineIndex)
import Golem.Syntax.Sha256 (sha256)
import Numeric (showHex)
import System.FilePath (takeBaseName, takeFileName)
import Toml.Pretty (prettyToml)
import Toml.Semantics (Table' (..), Value' (..), valueAnn)
import Toml.Syntax (Position (..))

-- | The layers, in the order they are read: a later one replaces an earlier one.
data Layer = LayerLabel | LayerSeries | LayerBook | LayerRole | LayerAuthor
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | What a profile replaces, each by its own unit.
data Key = KeyTrim | KeyStyle | KeyFonts | KeyPreflight | KeyLint | KeyExtensions | KeyRegex | KeyManifest | KeyOutput
  deriving stock (Eq, Ord, Show, Enum, Bounded)

layerName :: Layer -> Text
layerName = \case
  LayerLabel -> "label"
  LayerSeries -> "series"
  LayerBook -> "book"
  LayerRole -> "role"
  LayerAuthor -> "author"

keyName :: Key -> Text
keyName = \case
  KeyTrim -> "trim"
  KeyStyle -> "style"
  KeyFonts -> "fonts"
  KeyPreflight -> "preflight"
  KeyLint -> "lint"
  KeyExtensions -> "extensions"
  KeyRegex -> "regex"
  KeyManifest -> "manifest"
  KeyOutput -> "output"

{- | The name of an edition, a folder of build/editions: of the form of
[pdf-outputs.\<name>], whose reserved names it refuses too (root ADR 0848).
-}
type EditionName = PdfOutputName

{- | The font of one role: the ktav recipe and its sources, which are only
fixed, and the table that replaces the role in style.toml.
-}
data FontRecipe = FontRecipe
  { fontRecipe :: !(Maybe FilePath),
    fontSources :: ![FilePath],
    fontFace :: !(Table' ())
  }
  deriving stock (Eq, Show)

data Resource
  = File !FilePath
  | Size !Text !Text
  | ByRole !(Map Text FontRecipe)
  | Ordered ![FilePath]
  | ByParagraph !(Map Text [Value' ()])
  | Name !EditionName
  deriving stock (Eq, Show)

data Profile = Profile
  { profileKind :: !Layer,
    profileLocked :: ![Key],
    profileResources :: !(Map Key Resource)
  }
  deriving stock (Eq, Show)

data Publication = Publication
  { pubSelection :: !(Map Layer Text),
    pubProfiles :: !(Map Text Profile)
  }
  deriving stock (Eq, Show)

-- | Why a publication cannot be resolved: the code, where, and the message.
data PublicationError = PublicationError
  { pubErrorCode :: !Text,
    pubErrorPosition :: !(Maybe Position),
    pubErrorMessage :: !Text
  }
  deriving stock (Eq, Show)

-- | An ID matches [a-z][a-z0-9_-]* as a whole.
validIdentifier :: Text -> Bool
validIdentifier t = case T.uncons t of
  Just (c, rest) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '_' || x == '-') rest
  Nothing -> False

syntaxError :: Maybe Position -> Text -> PublicationError
syntaxError = PublicationError "G03420"

collect :: [Either [PublicationError] a] -> Either [PublicationError] [a]
collect xs = case concat (lefts xs) of
  [] -> Right (rights xs)
  es -> Left es

{- | Reads a publication file: its keys, the IDs, then the selection, whose
duplicates, kinds and undefined references are refused before anything is
resolved.
-}
parsePublication :: Text -> Either [PublicationError] Publication
parsePublication src = case readTomlTable src of
  Nothing -> Left [syntaxError Nothing "出版プロファイルを TOML として読めません"]
  Just (MkTable top) -> do
    let unknown = [syntaxError (Just p) ("出版プロファイルの未知のキーです: " <> k) | (k, (p, _)) <- Map.toList top, k `notElem` ["version", "selection", "profiles"]]
        version = case Map.lookup "version" top of
          Just (_, Integer' _ 1) -> []
          Just (p, _) -> [syntaxError (Just p) "出版プロファイルの version は 1 です"]
          Nothing -> [syntaxError Nothing "出版プロファイルに version = 1 がありません"]
    unless (null (unknown <> version)) (Left (unknown <> version))
    selection <- maybe (Right []) (uncurry selectionOf) (Map.lookup "selection" top)
    profiles <- maybe (Right []) (uncurry profilesOf) (Map.lookup "profiles" top)
    let defined = Map.fromList profiles
        dups = [syntaxError Nothing ("同じ ID を二つの層で選んでいます: " <> i) | i <- nub (map snd selection), length (filter ((== i) . snd) selection) > 1]
        refs =
          [ syntaxError Nothing $ case Map.lookup i defined of
              Nothing -> "選んだプロファイルが定義されていません: " <> layerName l <> " = " <> i
              Just prof -> "プロファイル " <> i <> " の kind は " <> layerName (profileKind prof) <> " で、" <> layerName l <> " には選べません"
          | (l, i) <- selection,
            maybe True ((/= l) . profileKind) (Map.lookup i defined)
          ]
    unless (null (dups <> refs)) (Left (dups <> refs))
    pure (Publication (Map.fromList selection) defined)
  where
    selectionOf p = \case
      Table' _ (MkTable m) -> collect [entry k q v | (k, (q, v)) <- Map.toList m]
      _ -> Left [syntaxError (Just p) "selection はテーブルです"]
      where
        entry k q v = case (lookup k [(layerName l, l) | l <- [minBound .. maxBound]], v) of
          (Nothing, _) -> Left [syntaxError (Just q) ("selection の未知の層です: " <> k)]
          (Just l, Text' _ i)
            | validIdentifier i -> Right (l, i)
            | otherwise -> Left [syntaxError (Just (valueAnn v)) ("ID は [a-z][a-z0-9_-]* の形です: " <> i)]
          (Just _, _) -> Left [syntaxError (Just (valueAnn v)) ("selection の " <> k <> " は ID の文字列です")]
    profilesOf p = \case
      Table' _ (MkTable m) -> collect [if validIdentifier i then (,) i <$> profileOf i v else Left [syntaxError (Just q) ("ID は [a-z][a-z0-9_-]* の形です: " <> i)] | (i, (q, v)) <- Map.toList m]
      _ -> Left [syntaxError (Just p) "profiles はテーブルです"]

profileOf :: Text -> Value' Position -> Either [PublicationError] Profile
profileOf i = \case
  Table' p (MkTable m) -> do
    let keys = [(keyName k, k) | k <- [minBound .. maxBound]]
        unknown = [syntaxError (Just q) ("プロファイル " <> i <> " の未知のキーです: " <> k) | (k, (q, _)) <- Map.toList m, k `notElem` ["kind", "locked"] <> map fst keys]
    unless (null unknown) (Left unknown)
    kind <- case Map.lookup "kind" m of
      Just (_, Text' q t) -> maybe (Left [syntaxError (Just q) ("kind は label、series、book、role、author のどれかです: " <> t)]) Right (lookup t [(layerName l, l) | l <- [minBound .. maxBound]])
      Just (q, _) -> Left [syntaxError (Just q) "kind は文字列です"]
      Nothing -> Left [syntaxError (Just p) ("プロファイル " <> i <> " に kind がありません")]
    locked <- case Map.lookup "locked" m of
      Nothing -> Right []
      Just (_, List' q vs) -> do
        ks <- collect [maybe (Left [syntaxError (Just (valueAnn v)) "locked の値はキーの名前です"]) Right (textOf v >>= (`lookup` keys)) | v <- vs]
        if length (nub ks) == length ks then Right ks else Left [syntaxError (Just q) "locked に同じキーが二度あります"]
      Just (q, _) -> Left [syntaxError (Just q) "locked はキーの名前の配列です"]
    resources <- collect [(,) k <$> resourceOf k v | (n, k) <- keys, Just (_, v) <- [Map.lookup n m]]
    pure (Profile kind locked (Map.fromList resources))
  v -> Left [syntaxError (Just (valueAnn v)) ("プロファイル " <> i <> " はテーブルです")]

textOf :: Value' l -> Maybe Text
textOf = \case
  Text' _ t -> Just t
  _ -> Nothing

pathOf :: Value' Position -> Either [PublicationError] FilePath
pathOf v = case v of
  Text' _ t -> either (const (Left [syntaxError (Just (valueAnn v)) ("パスはプロジェクトの中の相対パスです: " <> t)])) Right (normalizeRelative (T.unpack t))
  _ -> Left [syntaxError (Just (valueAnn v)) "パスは文字列です"]

resourceOf :: Key -> Value' Position -> Either [PublicationError] Resource
resourceOf k v = case k of
  KeyTrim -> case v of
    Table' _ (MkTable m)
      | Map.keys m == ["height", "width"],
        Just w <- textOf . snd =<< Map.lookup "width" m,
        Just h <- textOf . snd =<< Map.lookup "height" m ->
          Right (Size w h)
    _ -> bad "trim は width と height の文字列だけを持つテーブルです"
  KeyFonts -> case v of
    Table' _ (MkTable m) -> ByRole . Map.fromList <$> collect [(,) r <$> recipeOf rv | (r, (_, rv)) <- Map.toList m]
    _ -> bad "fonts は役割ごとのテーブルです"
  KeyExtensions -> case v of
    List' _ vs -> Ordered <$> collect (map pathOf vs)
    _ -> bad "extensions はパスの配列です"
  KeyRegex -> case v of
    Table' _ (MkTable m) -> ByParagraph . Map.fromList <$> collect [(,) n <$> rulesOf rv | (n, (_, rv)) <- Map.toList m]
    _ -> bad "regex は段落スタイルごとの規則の配列です"
  KeyManifest -> do
    path <- pathOf v
    -- a folder with a manifest.toml is a project of its own, on a file system without case too
    if map toLower (takeFileName path) == "manifest.toml" && path /= "manifest.toml"
      then bad ("manifest に、ルートのほかの manifest.toml は使えません。そのフォルダーが別のプロジェクトになります: " <> T.pack path)
      else Right (File path)
  KeyOutput -> case v of
    Text' _ t -> maybe (bad ("output は、小文字で始まり、小文字、数字、- だけからなる名前です。con などの予約名は使えません: " <> t)) (Right . Name) (pdfOutputName t)
    _ -> bad "output は名前の文字列です"
  _ -> File <$> pathOf v
  where
    bad msg = Left [syntaxError (Just (valueAnn v)) msg]
    recipeOf = \case
      Table' _ (MkTable m) -> do
        recipe <- traverse (pathOf . snd) (Map.lookup "recipe" m)
        sources <- case Map.lookup "sources" m of
          Nothing -> Right []
          Just (_, List' _ vs) -> collect (map pathOf vs)
          Just (q, _) -> Left [syntaxError (Just q) "sources はパスの配列です"]
        _ <- collect [pathOf fv | n <- fontFileKeys, Just (_, fv) <- [Map.lookup n m]]
        let face = MkTable (Map.map (\(_, fv) -> ((), void fv)) (foldr Map.delete m ["recipe", "sources"]))
        pure (FontRecipe recipe sources face)
      rv -> Left [syntaxError (Just (valueAnn rv)) "fonts の役割はテーブルです"]
    rulesOf = \case
      List' _ vs
        | all isTable vs -> Right (map (() <$) vs)
      rv -> Left [syntaxError (Just (valueAnn rv)) "regex の値は規則のテーブルの配列です"]
    isTable = \case
      Table' _ _ -> True
      _ -> False

-- | The keys of a role of style.toml that name a file.
fontFileKeys :: [Text]
fontFileKeys = ["ja", "latin", "ja-license", "latin-license"]

-- | The selected profiles in the order of the layers, each with the name of its origin.
selectedProfiles :: Publication -> [(Text, Profile)]
selectedProfiles pub =
  [ (layerName l <> ":" <> i, prof)
  | (l, i) <- Map.toAscList (pubSelection pub),
    Just prof <- [Map.lookup i (pubProfiles pub)]
  ]

-- | The style files the selected profiles name, which are read before resolving.
styleFilesOf :: Publication -> [FilePath]
styleFilesOf pub = nub [p | (_, prof) <- selectedProfiles pub, Just (File p) <- [Map.lookup KeyStyle (profileResources prof)]]

{- | What a selection resolves to. The style is there when a layer gives
style, trim, fonts or regex; without them the project is read as it is.
-}
data Resolved = Resolved
  { resolvedResources :: !(Map Key Resource),
    resolvedStyle :: !(Maybe (Table' ())),
    resolvedOrigins :: !(Map Key [Text])
  }
  deriving stock (Eq, Show)

-- | The value of one key in the resolved inputs, against which a lock compares.
type Projection = (Maybe Resource, Maybe (Value' ()))

{- | Resolves the selected layers in order over the project's style.toml.
A key that a layer locks keeps the value it had after that layer: a later
layer that changes it, directly or through a replaced style, is refused.
A manifest without an output is refused too: its book would be written over
the one of manifest.toml (root ADR 0848).
-}
resolvePublication :: Map FilePath (Table' ()) -> Maybe (Table' ()) -> Publication -> Either [PublicationError] Resolved
resolvePublication styles projectStyle pub = case errors <> homeless of
  [] -> Right (Resolved resources (if any (`Map.member` resources) styleKeys then Just (effective resources) else Nothing) origins)
  es -> Left es
  where
    styleKeys = KeyStyle : overlayKeys
    homeless =
      [ syntaxError Nothing (T.intercalate "、" (Map.findWithDefault [] KeyManifest origins) <> " が manifest を選んでいますが、output がありません。output にエディションの名前を書きます")
      | Map.member KeyManifest resources,
        not (Map.member KeyOutput resources)
      ]
    (resources, origins, _, errors) = foldl' step (Map.empty, Map.empty, Map.empty, []) (selectedProfiles pub)
    step (res, orig, locks, errs) (origin, prof) =
      let res' = Map.unionWith merge (profileResources prof) res
          orig' = Map.unionWith (flip (<>)) (Map.map (const [origin]) (profileResources prof)) orig
          broken =
            [ PublicationError "G03421" Nothing (origin <> " が " <> lockedBy <> " で固定した " <> keyName k <> " を変えます")
            | (k, (lockedBy, before)) <- Map.toList locks,
              projection res' k /= before
            ]
          locks' = Map.union locks (Map.fromList [(k, (origin, projection res' k)) | k <- profileLocked prof])
       in (res', orig', locks', errs <> broken)
    merge new old = case (new, old) of
      (ByRole n, ByRole o) -> ByRole (Map.union n o)
      (ByParagraph n, ByParagraph o) -> ByParagraph (Map.union n o)
      _ -> new
    base res = case Map.lookup KeyStyle res of
      Just (File p) -> Map.lookup p styles
      _ -> projectStyle
    effective res = overlay res (fromMaybe (MkTable Map.empty) (base res))
    projection :: Map Key Resource -> Key -> Projection
    projection res k =
      ( Map.lookup k res,
        case k of
          KeyStyle -> Table' () <$> base res
          KeyTrim -> lookupPath ["page", "size"] (effective res)
          KeyFonts -> lookupPath ["fonts"] (effective res)
          KeyRegex -> Just (Table' () (MkTable (Map.fromList [(n, ((), r)) | (n, ((), Table' () t)) <- tableList (lookupPath ["paragraph-styles"] (effective res)), Just r <- [lookupPath ["regex-styles"] t]])))
          _ -> Nothing
      )
    tableList = \case
      Just (Table' () (MkTable m)) -> Map.toList m
      _ -> []

-- | The keys written over the style table that the style names.
overlayKeys :: [Key]
overlayKeys = [KeyTrim, KeyFonts, KeyRegex]

-- | The trim, then the fonts, then the regex styles over a style table.
overlay :: Map Key Resource -> Table' () -> Table' ()
overlay res = withRegex . withFonts . withTrim
  where
    withTrim t = case Map.lookup KeyTrim res of
      Just (Size w h) -> setPath ["page", "size"] (Table' () (MkTable (Map.fromList [("width", ((), Text' () w)), ("height", ((), Text' () h))]))) t
      _ -> t
    withFonts t = case Map.lookup KeyFonts res of
      Just (ByRole roles) -> foldl' (\acc (r, f) -> setPath ["fonts", r] (Table' () (fontFace f)) acc) t (Map.toList roles)
      _ -> t
    withRegex t = case Map.lookup KeyRegex res of
      Just (ByParagraph paras) -> foldl' (\acc (n, rules) -> setPath ["paragraph-styles", n, "regex-styles"] (List' () rules) acc) t (Map.toList paras)
      _ -> t

lookupPath :: [Text] -> Table' () -> Maybe (Value' ())
lookupPath path (MkTable m) = case path of
  [] -> Nothing
  [k] -> snd <$> Map.lookup k m
  k : rest -> case Map.lookup k m of
    Just (_, Table' () t) -> lookupPath rest t
    _ -> Nothing

setPath :: [Text] -> Value' () -> Table' () -> Table' ()
setPath path v (MkTable m) = case path of
  [] -> MkTable m
  [k] -> MkTable (Map.insert k ((), v) m)
  k : rest ->
    let inner = case Map.lookup k m of
          Just (_, Table' () t) -> t
          _ -> MkTable Map.empty
     in MkTable (Map.insert k ((), Table' () (setPath rest v inner)) m)

-- | style.toml of the resolved style.
renderStyle :: Table' () -> Text
renderStyle = T.pack . show . prettyToml

{- | The files the resolved inputs name, besides the initial ones of the
project: the style, the preflight, the lint, the extensions in their
order, and the recipes, sources and font files of the roles.
-}
resolvedFilesOf :: Resolved -> [FilePath]
resolvedFilesOf r = nub (concatMap files (Map.elems (resolvedResources r)))
  where
    files = \case
      File p -> [p]
      Ordered ps -> ps
      ByRole roles -> concat [maybeToList (fontRecipe f) <> fontSources f <> faceFiles (fontFace f) | f <- Map.elems roles]
      _ -> []
    faceFiles (MkTable m) = mapMaybe (\n -> T.unpack <$> (textOf . snd =<< Map.lookup n m)) fontFileKeys

-- | The manifest that a layer chose instead of manifest.toml (root ADR 0848).
resolvedManifest :: Resolved -> Maybe FilePath
resolvedManifest r = case Map.lookup KeyManifest (resolvedResources r) of
  Just (File p) -> Just p
  _ -> Nothing

-- | The edition, when a layer gives output: the last one (root ADR 0848).
selectedEdition :: Publication -> Maybe EditionName
selectedEdition pub = case reverse [n | (_, prof) <- selectedProfiles pub, Just (Name n) <- [Map.lookup KeyOutput (profileResources prof)]] of
  n : _ -> Just n
  [] -> Nothing

{- | Whether a profile of a publication file that cannot be resolved writes a
key of the editions, so that the outputs of manifest.toml are not its own
(root ADR 0848).
-}
mentionsEdition :: Text -> Bool
mentionsEdition src = case readTomlTable src of
  Just (MkTable top) | Just (_, Table' _ (MkTable profiles)) <- Map.lookup "profiles" top -> or [Map.member k m | (_, Table' _ (MkTable m)) <- Map.elems profiles, k <- [keyName KeyManifest, keyName KeyOutput]]
  _ -> False

-- | Whether a key is written over the style, so that its text is not that of the file.
restyled :: Resolved -> Bool
restyled r = any (`Map.member` resolvedResources r) overlayKeys

{- | Where an offset of a style written by 'renderStyle' is in the text of
the file it was made from (root ADR 0848): the same distance from the key or
the value that the offset follows. For a key that the file does not have, as
a layer wrote it, the place of the nearest table around it.
-}
styleOrigin :: Text -> Text -> Int -> Int
styleOrigin file rendered offset = case [site | site@(_, _, at) <- sitesOf rendered, at <= offset] of
  [] -> 0
  before ->
    let (path, value, at) = last (sortOnOffset before)
     in case lookup (path, value) known of
          Just start -> min (BS.length (TE.encodeUtf8 file)) (start + offset - at)
          Nothing -> fromMaybe 0 (firstJust [lookup (up, False) known | up <- drop 1 (parents path)])
  where
    known = [((path, value), at) | (path, value, at) <- sitesOf file]
    parents path = [take n path | n <- [length path, length path - 1 .. 1]]
    sortOnOffset = map snd . Map.toAscList . Map.fromList . map (\site@(path, value, at) -> ((at, value, length path), site))
    firstJust = foldr (\x rest -> if isJust x then x else rest) Nothing

-- | The offsets of the keys (False) and the values (True) of a TOML text by their paths.
sitesOf :: Text -> [([Text], Bool, Int)]
sitesOf src = maybe [] (table []) (readTomlTable src)
  where
    index = mkLineIndex src
    offset (Position _ l c) = fromMaybe 0 (lineColToOffset index (LineCol (l - 1) (c - 1)))
    table path (MkTable m) = concat [(path <> [k], False, offset p) : value (path <> [k]) v | (k, (p, v)) <- Map.toList m]
    value path v = case v of
      Table' _ t -> table path t
      List' _ vs -> (path, True, offset (valueAnn v)) : concat (zipWith (\i -> value (path <> [T.pack (show (i :: Int))])) [0 ..] vs)
      _ -> [(path, True, offset (valueAnn v))]

{- | The name of the file that fixes the inputs of a publication file, next
to it: publication.lock.json, or one of its own for an edition, apart from
that of a publication.toml without output (root ADR 0848).
-}
lockFileNameOf :: FilePath -> Maybe EditionName -> FilePath
lockFileNameOf file edition
  | isNothing edition = "publication.lock.json"
  | otherwise = takeBaseName file <> ".edition.lock.json"

-- | What the file of the fixed inputs records besides the resolution.
data LockInput = LockInput
  { lockFiles :: !(Map FilePath ByteString),
    lockTools :: !(Map Text Text),
    lockSuiteSha256 :: !(Maybe Text)
  }

-- | A JSON value whose objects are written in the UTF-8 order of their keys.
data Json = JText Text | JNumber Integer | JArray [Json] | JObject (Map Text Json)

{- | The file of the fixed inputs: the version, the selection, the origin of each
key, the SHA-256 of each file, the tools, the order of the extensions, and
optionally the SHA-256 of the verification suite.lock.toml (root ADR 0665).
No date and no absolute path, so the same selection over the same files
gives the same bytes wherever the project is.
-}
renderLock :: Publication -> Resolved -> LockInput -> Text
renderLock pub r input = render 0 lock <> "\n"
  where
    lock =
      JObject . Map.fromList $
        [ ("version", JNumber 1),
          ("selection", JObject (Map.fromList [(layerName l, JText i) | (l, i) <- Map.toList (pubSelection pub)])),
          ("origins", JObject (Map.fromList [(keyName k, JArray (map JText os)) | (k, os) <- Map.toList (resolvedOrigins r)])),
          ("files", JObject (Map.fromList [(T.pack p, JText (sha256Hex b)) | (p, b) <- Map.toList (lockFiles input)])),
          ("tools", JObject (Map.map JText (lockTools input))),
          ("extensions", JArray [JText (T.pack p) | Just (Ordered ps) <- [Map.lookup KeyExtensions (resolvedResources r)], p <- ps])
        ]
          <> [("suiteSha256", JText h) | Just h <- [lockSuiteSha256 input]]
    render :: Int -> Json -> Text
    render n = \case
      JText t -> quote t
      JNumber i -> T.pack (show i)
      JArray [] -> "[]"
      JArray xs -> "[\n" <> T.intercalate ",\n" [pad (n + 1) <> render (n + 1) x | x <- xs] <> "\n" <> pad n <> "]"
      JObject m
        | Map.null m -> "{}"
        | otherwise -> "{\n" <> T.intercalate ",\n" [pad (n + 1) <> quote k <> ": " <> render (n + 1) x | (k, x) <- Map.toAscList m] <> "\n" <> pad n <> "}"
    pad n = T.replicate (2 * n) " "
    quote t = "\"" <> T.concatMap escape t <> "\""
    escape = \case
      '"' -> "\\\""
      '\\' -> "\\\\"
      '\n' -> "\\n"
      '\r' -> "\\r"
      '\t' -> "\\t"
      c
        | c < ' ' -> "\\u" <> T.justifyRight 4 '0' (T.pack (showHex (fromEnum c) ""))
        | otherwise -> T.singleton c

-- | The SHA-256 of bytes in lower-case hexadecimal.
sha256Hex :: ByteString -> Text
sha256Hex = T.pack . concatMap (\w -> [hexDigit (w `div` 16), hexDigit (w `mod` 16)]) . BS.unpack . sha256
  where
    hexDigit d = "0123456789abcdef" !! fromIntegral d
