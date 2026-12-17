{- | Recipe catalog loader, validator, and deduplicating copier (root ADR 0669).
Reads @extensions\/recipes.toml@, validates unique IDs, acyclic @requires@,
safe relative paths, and SHA-256 digests, and copies requested recipes in
UTF-8 byte order without duplicating shared files.
-}
module Golem.Emet.Recipes
  ( RecipeCatalog (..),
    Recipe (..),
    RecipeError (..),
    loadRecipeCatalog,
    copyRecipes,
  )
where

import Control.Monad (foldM, forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isHexDigit, toLower)
import Data.List (sortBy)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ord (comparing)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Word (Word8)
import Golem.Syntax.Sha256 (sha256)
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.FilePath (isAbsolute, splitDirectories, takeDirectory, (</>))

data Recipe = Recipe
  { rcId :: !Text,
    rcPurpose :: !Text,
    rcSource :: !FilePath,
    rcRequires :: ![Text],
    rcLicense :: !Text,
    rcPermissions :: ![Text],
    rcFiles :: !(Map FilePath Text)
  }
  deriving stock (Eq, Show)

data RecipeCatalog = RecipeCatalog
  { catVersion :: !Text,
    catRecipes :: ![Recipe]
  }
  deriving stock (Eq, Show)

data RecipeError
  = RecipeParseError !Text
  | RecipeDuplicateId !Text
  | RecipeUnknownId !Text
  | RecipeCycle ![Text]
  | RecipeUnsafePath !FilePath
  | RecipeMissingFile !FilePath
  | RecipeHashMismatch !FilePath !Text !Text
  deriving stock (Eq, Show)

-- | Load and validate @recipes.toml@ under the given extensions root directory.
loadRecipeCatalog :: FilePath -> IO (Either RecipeError RecipeCatalog)
loadRecipeCatalog extRoot = do
  let catalogPath = extRoot </> "recipes.toml"
  exists <- doesFileExist catalogPath
  if not exists
    then pure (Left (RecipeMissingFile catalogPath))
    else do
      raw <- TIO.readFile catalogPath
      case parseCatalogToml raw of
        Left err -> pure (Left err)
        Right cat -> validateCatalog extRoot cat

validateCatalog :: FilePath -> RecipeCatalog -> IO (Either RecipeError RecipeCatalog)
validateCatalog extRoot cat = do
  let sorted = sortBy (comparing (TE.encodeUtf8 . rcId)) (catRecipes cat)
  case checkUniqueIds Set.empty sorted of
    Left err -> pure (Left err)
    Right byId ->
      case checkCycles byId sorted of
        Left err -> pure (Left err)
        Right () -> do
          res <- mapM (verifyRecipeFiles extRoot) sorted
          case sequence res of
            Left err -> pure (Left err)
            Right _ -> pure (Right (cat {catRecipes = sorted}))

checkUniqueIds :: Set Text -> [Recipe] -> Either RecipeError (Map Text Recipe)
checkUniqueIds seen = go Map.empty seen
  where
    go acc _ [] = Right acc
    go acc s (r : rs)
      | rcId r `Set.member` s = Left (RecipeDuplicateId (rcId r))
      | otherwise = go (Map.insert (rcId r) r acc) (Set.insert (rcId r) s) rs

checkCycles :: Map Text Recipe -> [Recipe] -> Either RecipeError ()
checkCycles byId = mapM_ (\r -> dfs Set.empty [rcId r] (rcId r))
  where
    dfs visiting path rid
      | rid `Set.member` visiting = Left (RecipeCycle (reverse path))
      | otherwise = case Map.lookup rid byId of
          Nothing -> Left (RecipeUnknownId rid)
          Just r ->
            let visiting' = Set.insert rid visiting
             in mapM_ (\dep -> dfs visiting' (dep : path) dep) (rcRequires r)

verifyRecipeFiles :: FilePath -> Recipe -> IO (Either RecipeError ())
verifyRecipeFiles extRoot r = do
  let allPaths = rcSource r : Map.keys (rcFiles r)
  case mapM checkSafeRelative allPaths of
    Left err -> pure (Left err)
    Right _ ->
      if not (Map.member (rcSource r) (rcFiles r))
        then pure (Left (RecipeMissingFile (rcSource r)))
        else verifyMap (Map.toList (rcFiles r))
  where
    verifyMap [] = pure (Right ())
    verifyMap ((rel, expectedHex) : rest) = do
      let full = extRoot </> rel
      exists <- doesFileExist full
      if not exists
        then pure (Left (RecipeMissingFile rel))
        else do
          bytes <- BS.readFile full
          let actualHex = sha256Hex bytes
              normExpected = T.map toLower expectedHex
          if T.length normExpected /= 64 || not (T.all isHexDigit normExpected)
            then pure (Left (RecipeHashMismatch rel expectedHex actualHex))
            else
              if actualHex /= normExpected
                then pure (Left (RecipeHashMismatch rel normExpected actualHex))
                else verifyMap rest

checkSafeRelative :: FilePath -> Either RecipeError FilePath
checkSafeRelative p
  | null p || isAbsolute p || '\\' `elem` p = Left (RecipeUnsafePath p)
  | any (`elem` ["..", "."]) (splitDirectories p) = Left (RecipeUnsafePath p)
  | otherwise = Right p

{- | Copy the requested recipes and their transitive dependencies into @destDir@,
reading IDs in UTF-8 byte order and copying each relative path at most once.
-}
copyRecipes :: FilePath -> FilePath -> [Text] -> IO (Either RecipeError [FilePath])
copyRecipes extRoot destDir reqIds = do
  catRes <- loadRecipeCatalog extRoot
  case catRes of
    Left err -> pure (Left err)
    Right cat -> do
      let byId = Map.fromList [(rcId r, r) | r <- catRecipes cat]
          orderedRoots = sortBy (comparing TE.encodeUtf8) reqIds
      case collectClosure byId orderedRoots of
        Left err -> pure (Left err)
        Right recipes -> do
          let uniqueFiles =
                Set.toAscList $
                  Set.fromList [rel | r <- recipes, rel <- Map.keys (rcFiles r)]
          forM_ uniqueFiles $ \rel -> do
            let src = extRoot </> rel
                dst = destDir </> rel
            createDirectoryIfMissing True (takeDirectory dst)
            BS.readFile src >>= BS.writeFile dst
          pure (Right uniqueFiles)

collectClosure :: Map Text Recipe -> [Text] -> Either RecipeError [Recipe]
collectClosure byId roots = snd <$> foldM visit (Set.empty, []) roots
  where
    visit (seen, acc) rid
      | rid `Set.member` seen = pure (seen, acc)
      | otherwise = case Map.lookup rid byId of
          Nothing -> Left (RecipeUnknownId rid)
          Just r -> do
            let seen' = Set.insert rid seen
            (seen'', acc') <- foldM visit (seen', acc) (rcRequires r)
            pure (seen'', acc' <> [r])

sha256Hex :: ByteString -> Text
sha256Hex = T.pack . concatMap byteHex . BS.unpack . sha256
  where
    byteHex :: Word8 -> String
    byteHex w = [hexDigit (w `div` 16), hexDigit (w `mod` 16)]
    hexDigit n
      | n < 10 = toEnum (fromIntegral n + fromEnum '0')
      | otherwise = toEnum (fromIntegral n - 10 + fromEnum 'a')

data ParseState = ParseState
  { psVersion :: !(Maybe Text),
    psCurrent :: !(Maybe Recipe),
    psInFiles :: !Bool,
    psRecipes :: ![Recipe]
  }

parseCatalogToml :: Text -> Either RecipeError RecipeCatalog
parseCatalogToml raw = do
  st <- foldM step (ParseState Nothing Nothing False []) (T.lines raw)
  let allRecs = case psCurrent st of
        Nothing -> psRecipes st
        Just r -> psRecipes st <> [r]
  case psVersion st of
    Nothing -> Left (RecipeParseError "missing top-level `version`")
    Just v -> Right (RecipeCatalog v allRecs)
  where
    step st line0 =
      let line = T.strip line0
       in if T.null line || "#" `T.isPrefixOf` line
            then Right st
            else case line of
              "[[recipes]]" ->
                let flushed = maybe (psRecipes st) (\r -> psRecipes st <> [r]) (psCurrent st)
                    emptyRec = Recipe "" "" "" [] "" [] Map.empty
                 in Right st {psCurrent = Just emptyRec, psInFiles = False, psRecipes = flushed}
              "[recipes.files]" ->
                case psCurrent st of
                  Nothing -> Left (RecipeParseError "[recipes.files] without [[recipes]]")
                  Just _ -> Right st {psInFiles = True}
              _ -> case T.breakOn "=" line of
                (lhs, rhs)
                  | T.null rhs -> Left (RecipeParseError ("expected `=`: " <> line))
                  | otherwise ->
                      let keyRaw = T.strip lhs
                          valRaw = T.strip (T.drop 1 rhs)
                       in assignField st keyRaw valRaw

    assignField st keyRaw valRaw
      | psInFiles st = case (psCurrent st, parseTomlString keyRaw, parseTomlString valRaw) of
          (Just r, Just pathText, Just hashText) ->
            let path = T.unpack pathText
                files' = Map.insert path hashText (rcFiles r)
             in Right st {psCurrent = Just r {rcFiles = files'}}
          _ -> Left (RecipeParseError ("invalid [recipes.files] entry: " <> keyRaw))
      | Nothing <- psCurrent st,
        keyRaw == "version" =
          case parseTomlString valRaw of
            Just v -> Right st {psVersion = Just v}
            Nothing -> Left (RecipeParseError "invalid version string")
      | Just r <- psCurrent st = case keyRaw of
          "id" -> maybe (Left (RecipeParseError "invalid id")) (\v -> Right st {psCurrent = Just r {rcId = v}}) (parseTomlString valRaw)
          "purpose" -> maybe (Left (RecipeParseError "invalid purpose")) (\v -> Right st {psCurrent = Just r {rcPurpose = v}}) (parseTomlString valRaw)
          "source" -> maybe (Left (RecipeParseError "invalid source")) (\v -> Right st {psCurrent = Just r {rcSource = T.unpack v}}) (parseTomlString valRaw)
          "license" -> maybe (Left (RecipeParseError "invalid license")) (\v -> Right st {psCurrent = Just r {rcLicense = v}}) (parseTomlString valRaw)
          "requires" -> maybe (Left (RecipeParseError "invalid requires")) (\vs -> Right st {psCurrent = Just r {rcRequires = vs}}) (parseTomlStringList valRaw)
          "permissions" -> maybe (Left (RecipeParseError "invalid permissions")) (\vs -> Right st {psCurrent = Just r {rcPermissions = vs}}) (parseTomlStringList valRaw)
          other -> Left (RecipeParseError ("unknown recipe field: " <> other))
      | otherwise = Left (RecipeParseError ("unexpected line outside section: " <> keyRaw))

parseTomlString :: Text -> Maybe Text
parseTomlString t
  | T.length t >= 2,
    T.head t == '"',
    T.last t == '"' =
      Just (T.drop 1 (T.dropEnd 1 t))
  | otherwise = Nothing

parseTomlStringList :: Text -> Maybe [Text]
parseTomlStringList t
  | T.length t >= 2,
    T.head t == '[',
    T.last t == ']' =
      let inner = T.strip (T.drop 1 (T.dropEnd 1 t))
       in if T.null inner
            then Just []
            else mapM (parseTomlString . T.strip) (T.splitOn "," inner)
  | otherwise = Nothing
