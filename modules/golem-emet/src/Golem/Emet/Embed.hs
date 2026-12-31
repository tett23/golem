{-# LANGUAGE ForeignFunctionInterface #-}
{-# LANGUAGE TupleSections #-}

{- | Embedded tett23/emet runtime and Golem prelude wrapper (root ADR 0659).
Provides 'loadEntry', 'callEntry', 'appendPrelude', 'relocateDiagnostic',
and 'closeEntry' over the pinned @libemet.a@ C ABI.
-}
module Golem.Emet.Embed
  ( EmbedEntry,
    EmbedDiagnostic (..),
    EmbedError (..),
    EmbedArg (..),
    EmbedValue (..),
    EmbedCallConfig (..),
    defaultEmbedCallConfig,
    EmbedExportKind (..),
    EmbedAnnotationArg (..),
    EmbedAnnotation (..),
    EmbedTypeStruct (..),
    EmbedParam (..),
    EmbedExport (..),
    EmbedDataType (..),
    EmbedConstructor (..),
    ResolvedExport (..),
    CompiledCtor (..),
    CompiledArtifact (..),
    EmbedIdePosition (..),
    EmbedIdeRange (..),
    EmbedIdeLocation (..),
    EmbedIdeHover (..),
    EmbedIdeCompletion (..),
    EmbedIdeDocSymbol (..),
    EmbedIdeTextEdit (..),
    EmbedIdeImport (..),
    EmbedIdeInlayHint (..),
    EmbedExplain (..),
    EmbedExplainError (..),
    loadEntry,
    inProcessParser,
    parseSource,
    writeDiskCst,
    entryExports,
    entryDataTypes,
    entryDiagnostics,
    formatEmbedSource,
    ideLint,
    isUserVirtualFile,
    ideSemanticTokens,
    ideDocumentSymbols,
    ideHover,
    ideDefinition,
    ideTypeDefinition,
    ideReferences,
    ideCompletions,
    ideRename,
    ideImports,
    ideInlayHints,
    resolveExportKind,
    resolveCallArgs,
    callEntry,
    callEntryWithConfig,
    callEntryWithWarnings,
    callEntryCollecting,
    callEntryData,
    callEntryShown,
    parseRationalText,
    callEntryNamed,
    callEntryNamedWithConfig,
    compileEntry,
    appendPrelude,
    relocateDiagnostic,
    closeEntry,
    explainEmetCode,
  )
where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (Term (..), decodeTerm, encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Concurrent.MVar (MVar, modifyMVar, newMVar, readMVar, withMVar)
import Control.Exception (SomeException, bracket, evaluate, try)
import Control.Monad (unless, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Unsafe (unsafePackCStringLen, unsafeUseAsCStringLen)
import Data.Either (fromRight)
import Data.Foldable (for_)
import Data.IORef (IORef, atomicModifyIORef', mkWeakIORef, newIORef, readIORef, writeIORef)
import Data.Int (Int64)
import Data.List (find, isPrefixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, mapMaybe)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Unique (hashUnique, newUnique)
import Data.Word (Word32, Word8)
import Foreign.C.Types (CInt (..), CSize (..), CUChar, CUIntPtr (..))
import Foreign.Marshal.Alloc (alloca, mallocBytes)
import Foreign.Marshal.Utils (copyBytes)
import Foreign.Ptr (FunPtr, Ptr, castPtr, nullPtr)
import Foreign.Storable (peek, poke)
import Golem.Emet.Embed.Prelude
import Golem.Emet.Host (BookSettings (..), EmbedValue (..), Handlers (..), noHandlers, settingConstructor)
import Golem.Emet.IR (decodeBlocksValue, decodeInlinesValue, emptyCarried)
import Golem.Syntax (Diagnostic (diagMessage), FileId (..), Severity (..), diagnostic, mkSpan)
import Golem.Syntax.Sha256 (sha256)
import Numeric.Natural (Natural)
import Peg.Grammar.Check qualified as PGCheck
import Peg.Grammar.Interpret qualified as PGInterp
import Peg.Grammar.Parser qualified as PGParser
import Peg.Grammar.Templates qualified as PGTemplates
import Peg.Runtime.Entry qualified as PREntry
import System.Directory (XdgDirectory (..), createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getXdgDirectory, listDirectory, renameFile)
import System.Environment (getExecutablePath, lookupEnv, setEnv)
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.IO.Unsafe (unsafePerformIO)
import System.Info (os)
import Text.Read (readMaybe)

data EmetEngine

data EmetProgram

type HostEffectCallback =
  CUIntPtr ->
  Ptr CChar ->
  CSize ->
  Ptr CChar ->
  CSize ->
  Ptr CChar ->
  CSize ->
  Ptr (Ptr CChar) ->
  Ptr CSize ->
  IO CInt

type HostModuleCallback =
  CUIntPtr ->
  Ptr CChar ->
  CSize ->
  Ptr CChar ->
  CSize ->
  Ptr CChar ->
  CSize ->
  Ptr (Ptr CChar) ->
  Ptr CSize ->
  IO CInt

type ParserCallback =
  Ptr Word8_ ->
  CSize ->
  Ptr (Ptr Word8_) ->
  Ptr CSize ->
  IO CInt

type CChar = Word8_

type Word8_ = CUChar

foreign import ccall safe "golem_emet_engine_new"
  c_engineNew :: IO (Ptr EmetEngine)

foreign import ccall safe "golem_emet_engine_free"
  c_engineFree :: Ptr EmetEngine -> IO ()

foreign import ccall safe "golem_emet_set_host_callback"
  c_setHostCallback :: Ptr EmetEngine -> FunPtr HostEffectCallback -> CUIntPtr -> IO CInt

foreign import ccall safe "golem_emet_register_host_module"
  c_registerHostModule ::
    Ptr EmetEngine ->
    Ptr Word8_ ->
    CSize ->
    FunPtr HostModuleCallback ->
    CUIntPtr ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_load_memory_project"
  c_loadMemoryProject ::
    Ptr EmetEngine ->
    Ptr Word8_ ->
    CSize ->
    Ptr (Ptr EmetProgram) ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_program_free"
  c_programFree :: Ptr EmetProgram -> IO ()

foreign import ccall safe "golem_emet_program_exports_cbor"
  c_programExportsCbor ::
    Ptr EmetProgram ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_call_cbor"
  c_callCbor ::
    Ptr EmetProgram ->
    Ptr Word8_ ->
    CSize ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_compile_cbor"
  c_compileCbor ::
    Ptr EmetProgram ->
    Ptr Word8_ ->
    CSize ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_ide_query_cbor"
  c_ideQueryCbor ::
    Ptr EmetEngine ->
    Ptr Word8_ ->
    CSize ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_explain_cbor"
  c_explainCbor ::
    Ptr Word8_ ->
    CSize ->
    Ptr (Ptr Word8_) ->
    Ptr CSize ->
    Ptr CSize ->
    IO CInt

foreign import ccall safe "golem_emet_bytes_free"
  c_bytesFree :: Ptr Word8_ -> CSize -> CSize -> IO ()

foreign import ccall safe "golem_emet_set_parser_callback"
  c_setParserCallback :: FunPtr ParserCallback -> IO CInt

foreign import ccall safe "golem_emet_grammar_source"
  c_grammarSource :: Ptr (Ptr Word8_) -> Ptr CSize -> Ptr CSize -> IO ()

foreign export ccall "golem_emet_hs_parse"
  hsParseCallback :: ParserCallback

foreign export ccall "golem_emet_hs_host_effect"
  hsHostEffectCallback :: HostEffectCallback

foreign export ccall "golem_emet_hs_host_module"
  hsHostModuleCallback :: HostModuleCallback

foreign import ccall safe "&golem_emet_hs_parse"
  c_hsParseCallback :: FunPtr ParserCallback

foreign import ccall safe "&golem_emet_hs_host_effect"
  c_hsHostEffectCallback :: FunPtr HostEffectCallback

foreign import ccall safe "&golem_emet_hs_host_module"
  c_hsHostModuleCallback :: FunPtr HostModuleCallback

data EmbedEntry = EmbedEntry
  { eeEngine :: !(Ptr EmetEngine),
    eeProgram :: !(Ptr EmetProgram),
    eeEntryKey :: !CUIntPtr,
    eeExports :: ![EmbedExport],
    eeDataTypes :: ![EmbedDataType],
    eeDiagnostics :: ![EmbedDiagnostic],
    eeHandlers :: !(IORef Handlers),
    eeWarnings :: !(IORef [Diagnostic]),
    -- | why the host stopped the call that runs
    eeRefused :: !(IORef (Maybe Diagnostic)),
    eeLock :: !(MVar ()),
    eeClosed :: !(IORef Bool)
  }

data EmbedCallConfig = EmbedCallConfig
  { eccHandlers :: !Handlers,
    eccStepLimit :: !(Maybe Int64),
    eccMaxReturnSpread :: !(Maybe Int64),
    eccAllowedEffects :: !(Maybe [Text])
  }

defaultEmbedCallConfig :: EmbedCallConfig
defaultEmbedCallConfig = EmbedCallConfig noHandlers Nothing Nothing Nothing

data EmbedExportKind
  = ExportInline
  | ExportBlock
  | ExportFilter
  | ExportBook
  deriving stock (Eq, Ord, Show)

data EmbedAnnotationArg = EmbedAnnotationArg
  { eaaKey :: !(Maybe Text),
    -- | whether the key is written as a string
    eaaKeyQuoted :: !Bool,
    eaaValue :: !Term
  }
  deriving stock (Eq, Show)

data EmbedAnnotation = EmbedAnnotation
  { eaName :: !Text,
    eaArgs :: ![EmbedAnnotationArg]
  }
  deriving stock (Eq, Show)

data EmbedTypeStruct
  = TyUnit
  | TyCon !Text ![EmbedTypeStruct]
  | TyQualCon ![Text] !Text ![EmbedTypeStruct]
  | -- | a data type of the package of the entry: its module, its name and its arguments (emet ADR 0184)
    TyData !Text !Text ![EmbedTypeStruct]
  | TyVar !Text
  | TyArrow !EmbedTypeStruct !EmbedTypeStruct
  | TyList !EmbedTypeStruct
  | TyTuple ![EmbedTypeStruct]
  | TyOther !Text
  deriving stock (Eq, Show)

data EmbedParam = EmbedParam
  { epName :: !(Maybe Text),
    epType :: !EmbedTypeStruct,
    epDefault :: !(Maybe EmbedArg)
  }
  deriving stock (Eq, Show)

data EmbedExport = EmbedExport
  { exName :: !Text,
    exSignature :: !Text,
    exArity :: !Int,
    exVisibility :: !Text,
    exAnnotations :: ![EmbedAnnotation],
    exParams :: ![EmbedTypeStruct],
    exReturnType :: !EmbedTypeStruct,
    exDeclarationLine :: !Int
  }
  deriving stock (Eq, Show)

-- | A declaration of a data type that is not private, in a module of the entry (emet ADR 0184).
data EmbedDataType = EmbedDataType
  { dtName :: !Text,
    dtModule :: !Text,
    dtFile :: !Text,
    dtVisibility :: !Text,
    dtConstructors :: ![EmbedConstructor]
  }
  deriving stock (Eq, Show)

data EmbedConstructor = EmbedConstructor
  { dcName :: !Text,
    dcFields :: ![EmbedTypeStruct],
    -- | the names of the fields of a record
    dcFieldNames :: !(Maybe [Text]),
    -- | the type of the values it makes
    dcResult :: !EmbedTypeStruct
  }
  deriving stock (Eq, Show)

data ResolvedExport = ResolvedExport
  { reSourceName :: !Text,
    rePublicName :: !Text,
    reKind :: !EmbedExportKind,
    reExport :: !EmbedExport
  }
  deriving stock (Eq, Show)

data CompiledCtor = CompiledCtor
  { ccName :: !Text,
    ccTag :: !Word32,
    ccArity :: !Word32
  }
  deriving stock (Eq, Show)

data CompiledArtifact = CompiledArtifact
  { caWasm :: !ByteString,
    caCtors :: ![CompiledCtor]
  }
  deriving stock (Eq, Show)

data EmbedDiagnostic = EmbedDiagnostic
  { edCode :: !Text,
    edSeverity :: !Text,
    edMessage :: !Text,
    edFile :: !Text,
    edLine :: !Int,
    edColumn :: !Int
  }
  deriving stock (Eq, Show)

data EmbedError
  = EmbedLoadFailed ![EmbedDiagnostic]
  | EmbedCallFailed !Text ![EmbedDiagnostic]
  | EmbedUnconvertibleData !Text !(Maybe Text)
  | EmbedDecodeFailed !Text
  | -- | the host stopped the evaluation: an effect it cannot handle here
    EmbedRefused !Diagnostic
  deriving stock (Eq, Show)

data EmbedArg
  = ArgUnit
  | ArgBool !Bool
  | ArgInt !Integer
  | ArgNat !Natural
  | ArgString !Text
  | ArgSymbol !Text
  | ArgList ![EmbedArg]
  | ArgValue !EmbedValue
  | -- | a value of a data type of the user: its module, its type, its constructor, the names of the fields of a record and its fields
    ArgData !Text !Text !Text !(Maybe [Text]) ![EmbedArg]
  deriving stock (Eq, Show)

-- | Append Golem prelude imports to a source file when it has no @golem::@ import.
appendPrelude :: Text -> [Text] -> Text
appendPrelude src imports
  | any (T.isPrefixOf "golem::") imports = src
  | otherwise =
      let suffix = T.intercalate "\n" preludeImportLines <> "\n"
       in if T.null src
            then suffix
            else
              if "\n" `T.isSuffixOf` src
                then src <> suffix
                else src <> "\n" <> suffix

-- | Map a diagnostic on appended prelude lines back to the end of the user's file.
relocateDiagnostic :: Text -> EmbedDiagnostic -> EmbedDiagnostic
relocateDiagnostic userSrc diag =
  let origLines = splitSourceLines userSrc
      nLines = length origLines
   in if edLine diag <= nLines
        then diag
        else
          let lastLen = maybe 0 T.length (lastMaybe origLines)
           in diag {edLine = max 1 nLines, edColumn = lastLen + 1}

splitSourceLines :: Text -> [Text]
splitSourceLines = T.splitOn "\n"

lastMaybe :: [a] -> Maybe a
lastMaybe [] = Nothing
lastMaybe [x] = Just x
lastMaybe (_ : xs) = lastMaybe xs

-- | Load an entry module and its import closure into an isolated emet project.
loadEntry :: FilePath -> Map FilePath Text -> IO (Either EmbedError EmbedEntry)
loadEntry entryPath closureSources = do
  ensurePegHsEnv
  engine <- c_engineNew
  if engine == nullPtr
    then pure (Left (EmbedDecodeFailed "failed to allocate EmetEngine"))
    else do
      handlersRef <- newIORef noHandlers
      warningsRef <- newIORef []
      refusedRef <- newIORef Nothing
      entryKey <- registerHostEntry handlersRef warningsRef refusedRef
      _ <- c_setHostCallback engine c_hsHostEffectCallback entryKey
      (regRc, regBytes) <- withCborBytes hostModuleSpecTerm $ \ptr len ->
        callOutBytes (c_registerHostModule engine ptr len c_hsHostModuleCallback entryKey)
      if regRc /= 0
        then do
          c_engineFree engine
          unregisterHostEntry entryKey
          pure (Left (EmbedLoadFailed (extractDiagnostics regBytes)))
        else do
          userPairs <- mapM (prepareUserFile engine) (Map.toList closureSources)
          let userMap = Map.fromList userPairs
              manifest =
                T.unlines
                  [ "[package]",
                    "name = \"user\"",
                    "version = \"0.1.0\"",
                    "entry = " <> quoteToml (T.pack entryPath),
                    "",
                    "[dependencies]",
                    "golem = { path = \"deps/golem\" }"
                  ]
              allFiles =
                Map.insert "emet.toml" manifest $
                  Map.union userMap golemPreludeFiles
              reqTerm =
                TMap
                  [ (TString "files", TMap [(TString k, TString v) | (k, v) <- Map.toList allFiles]),
                    (TString "closure_only", TBool True),
                    (TString "allowed_effects", TList (map TString golemAllowedEffects))
                  ]
          (loadRc, prog, diagBytes) <- alloca $ \progPtr ->
            withCborBytes reqTerm $ \ptr len -> do
              (rc, bytes) <- callOutBytes (c_loadMemoryProject engine ptr len progPtr)
              p <- peek progPtr
              pure (rc, p, bytes)
          let origByFile = Map.mapKeys T.pack closureSources
              relocate d = case Map.lookup (edFile d) origByFile of
                Just orig -> relocateDiagnostic orig d
                Nothing -> d
              loadDiags = map relocate (extractDiagnostics diagBytes)
          if loadRc /= 0 || prog == nullPtr
            then do
              c_engineFree engine
              unregisterHostEntry entryKey
              pure (Left (EmbedLoadFailed loadDiags))
            else do
              (exports, dataTypes, checkDiags) <- programExports prog
              let whereDiags =
                    [ relocate d
                    | d <- checkDiags,
                      edFile d `Map.member` origByFile,
                      edCode d == "emet/E02109"
                    ]
              lock <- newMVar ()
              closedRef <- newIORef False
              let entry = EmbedEntry engine prog entryKey exports dataTypes (loadDiags <> whereDiags) handlersRef warningsRef refusedRef lock closedRef
              _ <- mkWeakIORef closedRef (finalizeEntry entry)
              pure (Right entry)

prepareUserFile :: Ptr EmetEngine -> (FilePath, Text) -> IO (Text, Text)
prepareUserFile engine (path, src) = do
  let pathT = T.pack path
  if not ("golem::" `T.isInfixOf` src)
    then pure (pathT, appendPrelude src [])
    else do
      let queryTerm =
            TMap
              [ (TString "kind", TString "imports"),
                (TString "file", TString pathT),
                (TString "source", TString src)
              ]
      (rc, respBytes) <- withCborBytes queryTerm $ \ptr len ->
        callOutBytes (c_ideQueryCbor engine ptr len)
      let imports =
            if rc == 0
              then extractImportModules respBytes
              else []
      pure (pathT, appendPrelude src imports)

-- | Return the public exports reported by @tett23/emet@ for the loaded entry module.
entryExports :: EmbedEntry -> [EmbedExport]
entryExports = eeExports

-- | The data types that the modules of the loaded entry declare, but the private ones.
entryDataTypes :: EmbedEntry -> [EmbedDataType]
entryDataTypes = eeDataTypes

-- | Return diagnostics (e.g. notices/warnings) reported while loading the entry module.
entryDiagnostics :: EmbedEntry -> [EmbedDiagnostic]
entryDiagnostics = eeDiagnostics

-- | Format an @.emet@ source string using @tett23/emet@'s formatter.
formatEmbedSource :: FilePath -> Text -> IO (Either [EmbedDiagnostic] Text)
formatEmbedSource path src = do
  ensurePegHsEnv
  engine <- c_engineNew
  if engine == nullPtr
    then pure (Left [EmbedDiagnostic "emet/ENGINE" "Error" "failed to allocate EmetEngine" (T.pack path) 1 1])
    else do
      let reqTerm =
            TMap
              [ (TString "kind", TString "format"),
                (TString "file", TString (T.pack path)),
                (TString "source", TString src)
              ]
      (rc, respBytes) <- withCborBytes reqTerm $ \ptr len ->
        callOutBytes (c_ideQueryCbor engine ptr len)
      c_engineFree engine
      if rc /= 0
        then pure (Left (extractDiagnostics respBytes))
        else case decodeTermFromBytes respBytes of
          Right term | Just formatted <- lookupString "result" term -> pure (Right formatted)
          _ -> pure (Left [EmbedDiagnostic "emet/DECODE" "Error" "failed to decode format result" (T.pack path) 1 1])

-- | Resolve the Golem export kind and public name from annotations or return type (root ADR 0730 I1).
resolveExportKind :: EmbedExport -> Either EmbedError (Maybe ResolvedExport)
resolveExportKind ex = do
  let kindAnns = filter (\a -> eaName a `elem` ["inline", "block", "filter", "book"]) (exAnnotations ex)
  case kindAnns of
    [] ->
      pure $
        case inferKindFromReturnType (exReturnType ex) of
          Nothing -> Nothing
          Just k -> Just (ResolvedExport (exName ex) (exName ex) k ex)
    [ann] -> do
      k <- case eaName ann of
        "inline" -> Right ExportInline
        "block" -> Right ExportBlock
        "filter" -> Right ExportFilter
        "book" -> Right ExportBook
        other -> Left (boundaryError "G03401" ("unknown export annotation: @" <> other) (exDeclarationLine ex))
      pubName <- case eaArgs ann of
        [] -> Right (exName ex)
        [EmbedAnnotationArg Nothing _ (TString alias)]
          | not (T.null alias) -> Right alias
        _ ->
          Left
            ( boundaryError
                "G03401"
                ("invalid @" <> eaName ann <> " annotation argument on " <> exName ex)
                (exDeclarationLine ex)
            )
      pure (Just (ResolvedExport (exName ex) pubName k ex))
    _ ->
      Left
        ( boundaryError
            "G03401"
            ("conflicting export kind annotations on " <> exName ex)
            (exDeclarationLine ex)
        )

inferKindFromReturnType :: EmbedTypeStruct -> Maybe EmbedExportKind
inferKindFromReturnType ts
  | isInlineStruct ts = Just ExportInline
  | isBlockStruct ts = Just ExportBlock
  | otherwise = Nothing
  where
    isInlineStruct (TyCon "Inline" []) = True
    isInlineStruct (TyCon "Inlines" []) = True
    isInlineStruct (TyQualCon ["golem", "types"] "Inline" []) = True
    isInlineStruct (TyQualCon ["golem", "types"] "Inlines" []) = True
    isInlineStruct (TyList inner) = isInlineElement inner
    isInlineStruct (TyCon "List" [inner]) = isInlineElement inner
    isInlineStruct _ = False

    isInlineElement (TyCon "Inline" []) = True
    isInlineElement (TyQualCon ["golem", "types"] "Inline" []) = True
    isInlineElement _ = False

    isBlockStruct (TyCon "Block" []) = True
    isBlockStruct (TyCon "Blocks" []) = True
    isBlockStruct (TyQualCon ["golem", "types"] "Block" []) = True
    isBlockStruct (TyQualCon ["golem", "types"] "Blocks" []) = True
    isBlockStruct (TyList inner) = isBlockElement inner
    isBlockStruct (TyCon "List" [inner]) = isBlockElement inner
    isBlockStruct _ = False

    isBlockElement (TyCon "Block" []) = True
    isBlockElement (TyQualCon ["golem", "types"] "Block" []) = True
    isBlockElement _ = False

-- | Resolve positional, named, and default arguments for an export into a positional 'EmbedArg' list (root ADR 0730 I2).
resolveCallArgs :: EmbedExport -> [EmbedArg] -> [(Text, EmbedArg)] -> Either EmbedError [EmbedArg]
resolveCallArgs ex posArgs namedArgs = do
  params <- extractParams ex
  let arity = exArity ex
  if length posArgs > arity
    then
      Left
        ( boundaryError
            "G03402"
            ("too many positional arguments for " <> exName ex <> ": expected at most " <> T.pack (show arity))
            (exDeclarationLine ex)
        )
    else do
      let initialSlots :: Map Int EmbedArg
          initialSlots = Map.fromList (zip [0 ..] posArgs)
          namedLookup :: Map Text Int
          namedLookup =
            Map.fromList [(n, idx) | (idx, p) <- zip [0 ..] params, Just n <- [epName p]]
      filledSlots <- foldM (insertNamed namedLookup) initialSlots namedArgs
      mapM (finalizeSlot filledSlots) (zip [0 ..] params)
  where
    foldM _ acc [] = Right acc
    foldM f acc (x : xs) = case f acc x of
      Left err -> Left err
      Right acc' -> foldM f acc' xs

    insertNamed namedLookup slots (name, val) = case Map.lookup name namedLookup of
      Nothing ->
        Left
          ( boundaryError
              "G03402"
              ("unknown named argument `" <> name <> "` for " <> exName ex)
              (exDeclarationLine ex)
          )
      Just idx
        | Map.member idx slots ->
            Left
              ( boundaryError
                  "G03402"
                  ("duplicate argument `" <> name <> "` for " <> exName ex)
                  (exDeclarationLine ex)
              )
        | otherwise -> Right (Map.insert idx val slots)

    finalizeSlot slots (idx, p) = case Map.lookup idx slots of
      Just val -> Right val
      Nothing -> case epDefault p of
        Just defVal -> Right defVal
        Nothing ->
          let label = fromMaybe ("#" <> T.pack (show (idx + 1))) (epName p)
           in Left
                ( boundaryError
                    "G03402"
                    ("missing required argument `" <> label <> "` for " <> exName ex)
                    (exDeclarationLine ex)
                )

extractParams :: EmbedExport -> Either EmbedError [EmbedParam]
extractParams ex = do
  explicitNames <- parseParamNames (exAnnotations ex)
  defaults <- parseDefaults (exAnnotations ex)
  let arity = exArity ex
      paramTypes = take arity (exParams ex <> repeat (TyOther "unknown"))
      inferredNames
        | not (null explicitNames) = map Just explicitNames <> repeat Nothing
        | length defaults == arity = map (Just . fst) defaults
        | otherwise =
            let unnamedCount = max 0 (arity - length defaults)
             in replicate unnamedCount Nothing <> map (Just . fst) defaults
      defaultMap = Map.fromList defaults
      mkParam pName pTy =
        EmbedParam
          { epName = pName,
            epType = pTy,
            epDefault = pName >>= (`Map.lookup` defaultMap)
          }
  pure (zipWith mkParam (take arity inferredNames) paramTypes)
  where
    parseParamNames anns = case filter (\a -> eaName a == "params") anns of
      [] -> Right []
      [ann] -> mapM parseParamName (eaArgs ann)
      _ -> Left (boundaryError "G03401" ("duplicate @params annotation on " <> exName ex) (exDeclarationLine ex))

    parseParamName (EmbedAnnotationArg Nothing _ (TString s)) | not (T.null s) = Right s
    parseParamName _ = Left (boundaryError "G03401" ("invalid @params annotation on " <> exName ex) (exDeclarationLine ex))

    parseDefaults anns =
      concat
        <$> mapM parseDefaultAnn (filter (\a -> eaName a `elem` ["defaults", "default"]) anns)

    parseDefaultAnn ann = mapM parseDefaultArg (eaArgs ann)

    parseDefaultArg (EmbedAnnotationArg (Just k) _ valTerm) = do
      arg <- termToEmbedArg valTerm
      pure (k, arg)
    parseDefaultArg _ =
      Left (boundaryError "G03401" ("invalid @default annotation on " <> exName ex <> ": expected key = value") (exDeclarationLine ex))

    termToEmbedArg :: Term -> Either EmbedError EmbedArg
    termToEmbedArg TNull = Right ArgUnit
    termToEmbedArg (TBool b) = Right (ArgBool b)
    termToEmbedArg (TString s) = Right (ArgString s)
    termToEmbedArg (TInt i) = Right (ArgInt (fromIntegral i))
    termToEmbedArg (TInteger i) = Right (ArgInt i)
    termToEmbedArg (TList xs) = ArgList <$> mapM termToEmbedArg xs
    termToEmbedArg (TMap [(TString "$int", TString s)]) = case readMaybe (T.unpack s) of
      Just i -> Right (ArgInt i)
      Nothing -> Left (boundaryError "G03401" ("invalid @default integer: " <> s) (exDeclarationLine ex))
    termToEmbedArg other =
      Left (boundaryError "G03401" ("unsupported @default value: " <> T.pack (show other)) (exDeclarationLine ex))

boundaryError :: Text -> Text -> Int -> EmbedError
boundaryError code msg line =
  EmbedCallFailed msg [EmbedDiagnostic code "Error" msg "" line 1]

-- | Call an exported function using positional and named arguments with default resolution.
callEntryNamed :: EmbedEntry -> Text -> [EmbedArg] -> [(Text, EmbedArg)] -> IO (Either EmbedError EmbedValue)
callEntryNamed entry fnName posArgs namedArgs =
  fmap fst <$> callEntryNamedWithConfig entry defaultEmbedCallConfig fnName posArgs namedArgs

-- | Call an exported function using positional/named arguments and an explicit 'EmbedCallConfig'.
callEntryNamedWithConfig :: EmbedEntry -> EmbedCallConfig -> Text -> [EmbedArg] -> [(Text, EmbedArg)] -> IO (Either EmbedError (EmbedValue, Int64))
callEntryNamedWithConfig entry cfg fnName posArgs namedArgs = do
  let findMatching [] = Right Nothing
      findMatching (ex : rest)
        | exName ex == fnName = Right (Just ex)
        | otherwise = case resolveExportKind ex of
            Left err -> Left err
            Right (Just res) | rePublicName res == fnName -> Right (Just ex)
            Right _ -> findMatching rest
  case findMatching (eeExports entry) of
    Left err -> pure (Left err)
    Right Nothing ->
      pure (Left (boundaryError "G03402" ("unknown export: " <> fnName) 1))
    Right (Just ex) -> case resolveCallArgs ex posArgs namedArgs of
      Left err -> pure (Left err)
      Right resolvedArgs -> callEntryWithConfig entry cfg (exName ex) resolvedArgs

-- | The exports, the data types and the diagnostics that emet found when it loaded the program.
programExports :: Ptr EmetProgram -> IO ([EmbedExport], [EmbedDataType], [EmbedDiagnostic])
programExports prog = do
  (rc, respBytes) <- callOutBytes (c_programExportsCbor prog)
  pure $
    if rc /= 0
      then ([], [], [])
      else let (exports, dataTypes) = parseExportsResponse respBytes in (exports, dataTypes, extractExportsDiagnostics respBytes)

parseExportsResponse :: ByteString -> ([EmbedExport], [EmbedDataType])
parseExportsResponse bs = case decodeTermFromBytes bs of
  Right rootTerm
    | Just res <- lookupField "result" rootTerm ->
        (mapMaybe parseExport (listField "exports" res), mapMaybe parseDataType (listField "data_types" res))
  _ -> ([], [])
  where
    listField name term = case lookupField name term of
      Just (TList xs) -> xs
      _ -> []

    parseDataType item = do
      name <- lookupString "name" item
      modName <- lookupString "module" item
      file <- lookupString "file" item
      vis <- lookupString "visibility" item
      ctors <- mapM parseConstructor (listField "constructors" item)
      pure (EmbedDataType name modName file vis ctors)

    parseConstructor item = do
      name <- lookupString "name" item
      result <- lookupField "result" item
      fields <- mapM (lookupField "type") (listField "fields" item)
      let names = mapM (lookupString "name") (listField "fields" item)
      pure (EmbedConstructor name (map parseTypeStruct fields) (if null fields then Nothing else names) (parseTypeStruct result))

    -- a type of a module of the package of the entry, by where it is declared (emet ADR 0184)
    named term name args other = case lookupString "origin" term of
      Just origin | origin == "package" || "package::" `T.isPrefixOf` origin -> TyData origin name args
      _ -> other

    parseExport item = do
      name <- lookupString "name" item
      let sig = fromMaybe "" (lookupString "signature" item)
          arity = fromMaybe 0 (lookupInt "arity" item)
          vis = fromMaybe "pub" (lookupString "visibility" item)
          anns = case lookupField "annotations" item of
            Just (TList xs) -> mapMaybe parseAnn xs
            _ -> []
          params = case lookupField "params" item of
            Just (TList xs) -> map parseTypeStruct xs
            _ -> []
          retTy = maybe (TyOther "unknown") parseTypeStruct (lookupField "return_type" item)
          declLine = fromMaybe 1 (lookupInt "declaration_line" item)
      pure (EmbedExport name sig arity vis anns params retTy declLine)

    parseAnn item = do
      name <- lookupString "name" item
      let args = case lookupField "args" item of
            Just (TList xs) -> mapMaybe parseAnnArg xs
            _ -> []
      pure (EmbedAnnotation name args)

    parseAnnArg item = do
      let key = lookupString "key" item
      val <- lookupField "value" item
      pure (EmbedAnnotationArg key (lookupField "key_quoted" item == Just (TBool True)) val)

    parseTypeStruct term = case lookupString "kind" term of
      Just "unit" -> TyUnit
      Just "con" ->
        let name = fromMaybe "" (lookupString "name" term)
            args = case lookupField "args" term of
              Just (TList xs) -> map parseTypeStruct xs
              _ -> []
         in named term name args (TyCon name args)
      Just "qual_con" ->
        let modPath = case lookupField "module" term of
              Just (TList xs) -> [s | TString s <- xs]
              _ -> []
            name = fromMaybe "" (lookupString "name" term)
            args = case lookupField "args" term of
              Just (TList xs) -> map parseTypeStruct xs
              _ -> []
         in named term name args (TyQualCon modPath name args)
      Just "list" ->
        let elemTy = maybe (TyOther "unknown") parseTypeStruct (lookupField "elem" term)
         in TyList elemTy
      Just "tuple" ->
        let elems = case lookupField "elems" term of
              Just (TList xs) -> map parseTypeStruct xs
              _ -> []
         in TyTuple elems
      Just "var" -> TyVar (fromMaybe "" (lookupString "name" term))
      Just "arrow" -> TyArrow (part "param" term) (part "ret" term)
      Just other -> TyOther other
      Nothing -> TyOther "unknown"

    part name = maybe (TyOther "unknown") parseTypeStruct . lookupField name

-- | Call an exported function in the loaded entry module.
callEntry :: EmbedEntry -> Text -> [EmbedArg] -> IO (Either EmbedError EmbedValue)
callEntry entry fnName args =
  fmap fst <$> callEntryWithConfig entry defaultEmbedCallConfig fnName args

-- | Call an exported function in the loaded entry module with an explicit 'EmbedCallConfig'.
callEntryWithConfig :: EmbedEntry -> EmbedCallConfig -> Text -> [EmbedArg] -> IO (Either EmbedError (EmbedValue, Int64))
callEntryWithConfig entry cfg fnName args =
  fmap (\(v, s, _) -> (v, s)) <$> callEntryWithWarnings entry cfg fnName args

-- | Call an exported function in the loaded entry module, returning value, steps, and host warnings.
callEntryWithWarnings :: EmbedEntry -> EmbedCallConfig -> Text -> [EmbedArg] -> IO (Either EmbedError (EmbedValue, Int64, [Diagnostic]))
callEntryWithWarnings entry cfg fnName args = do
  (res, warnings) <- callEntryCollectingUsing decodeEmbedValue entry cfg fnName args
  pure ((\(v, steps) -> (v, steps, warnings)) <$> res)

{- | Like 'callEntryWithWarnings', but gives the diagnostics of the call also when it stops with an error,
and leaves @GolemInline@/@GolemBlock@ values as 'ValCon'/'ValList' for caller-side 'Carried' decoding.
-}
callEntryCollecting :: EmbedEntry -> EmbedCallConfig -> Text -> [EmbedArg] -> IO (Either EmbedError (EmbedValue, Int64), [Diagnostic])
callEntryCollecting = callEntryCollectingUsing (decodeEmbedValueWith False)

{- | Like 'callEntryWithConfig', but leaves the values of the data types of
the user as 'ValData', for the expressions of .gm (root ADR 0583).
-}
callEntryData :: EmbedEntry -> EmbedCallConfig -> Text -> [EmbedArg] -> IO (Either EmbedError (EmbedValue, Int64))
callEntryData entry cfg fnName args = fst <$> callEntryCollectingUsing (termToEmbedDataWith True) entry cfg fnName args

{- | Like 'callEntry', but gives every value that a session can show (root ADR
0348): the values of the data types of the user as 'ValCon', and the functions
as 'ValFunction'.
-}
callEntryShown :: EmbedEntry -> Text -> [EmbedArg] -> IO (Either EmbedError EmbedValue)
callEntryShown entry fnName args = fmap fst . fst <$> callEntryCollectingUsing decodeShownValue entry defaultEmbedCallConfig fnName args

callEntryCollectingUsing :: (Term -> Either EmbedError EmbedValue) -> EmbedEntry -> EmbedCallConfig -> Text -> [EmbedArg] -> IO (Either EmbedError (EmbedValue, Int64), [Diagnostic])
-- the request is made whole before the lock is taken: an argument that is not evaluated yet may call this entry
callEntryCollectingUsing decoder entry cfg fnName args = withCborBytes reqTerm $ \ptr len -> withMVar (eeLock entry) $ \_ -> do
  writeIORef (eeHandlers entry) (eccHandlers cfg)
  writeIORef (eeWarnings entry) []
  writeIORef (eeRefused entry) Nothing
  (rc, respBytes) <- callOutBytes (c_callCbor (eeProgram entry) ptr len)
  warnings <- reverse <$> readIORef (eeWarnings entry)
  refused <- readIORef (eeRefused entry)
  _ <- readIORef (eeClosed entry)
  fmap (,warnings) $ case decodeTermFromBytes respBytes of
    _ | rc /= 0, Just d <- refused -> pure (Left (EmbedRefused d))
    Left err -> pure (Left (EmbedDecodeFailed err))
    Right term ->
      if rc /= 0
        then
          let errMsg = fromMaybe "call failed" (lookupString "error" term)
              diags = extractDiagnosticsFromTerm term
           in pure (Left (EmbedCallFailed errMsg diags))
        else case lookupField "value" term of
          Nothing -> pure (Left (EmbedDecodeFailed "missing `value` field in call response"))
          Just valTerm ->
            let steps = maybe 0 fromIntegral (lookupField "stats" term >>= lookupInt "steps")
             in pure $ case decoder valTerm of
                  Left err -> Left err
                  Right v -> Right (v, steps)
  where
    configFields =
      [(TString "step_limit", TInteger (toInteger s)) | Just s <- [eccStepLimit cfg]]
        <> [(TString "max_return_spread", TInteger (toInteger sp)) | Just sp <- [eccMaxReturnSpread cfg]]
        <> [(TString "allowed_effects", TList (map TString es)) | Just es <- [eccAllowedEffects cfg]]
    reqTerm =
      TMap $
        [ (TString "fn", TString fnName),
          (TString "args", TList (map argToTerm args))
        ]
          <> [(TString "config", TMap configFields) | not (null configFields)]

-- | Compile a single exported function to a zero-import Wasm module via @emet_compile_cbor@.
compileEntry :: EmbedEntry -> Text -> IO (Either EmbedError CompiledArtifact)
compileEntry entry sourceName = do
  let reqTerm =
        TMap
          [ (TString "target", TString "wasm32-unknown-unknown"),
            (TString "emit", TString "wasm"),
            (TString "optimize", TBool True),
            (TString "entry_exports", TList [TString sourceName]),
            ( TString "constraints",
              TMap
                [ (TString "forbid_effects", TBool True),
                  (TString "forbid_host_imports", TBool True),
                  (TString "forbid_recursion", TBool True),
                  (TString "forbid_lazy", TBool True)
                ]
            )
          ]
  (rc, artBytes, respBytes) <- withCborBytes reqTerm $ \ptr len ->
    callTwoOutBytes (c_compileCbor (eeProgram entry) ptr len)
  case decodeTermFromBytes respBytes of
    Left err -> pure (Left (EmbedDecodeFailed err))
    Right term ->
      if rc /= 0
        then
          let errMsg = fromMaybe "compile failed" (lookupString "error" term)
              diags = extractDiagnosticsFromTerm term
           in pure (Left (EmbedCallFailed errMsg diags))
        else pure (Right (CompiledArtifact artBytes (extractCompiledCtors term)))
  where
    extractCompiledCtors term = case lookupField "abi" term >>= lookupField "ctors" of
      Just (TList items) -> mapMaybe parseCtor items
      _ -> []
    parseCtor item = do
      name <- lookupString "name" item
      tag <- lookupInt "tag" item
      arity <- lookupInt "arity" item
      pure (CompiledCtor name (fromIntegral tag) (fromIntegral arity))

    callTwoOutBytes action =
      alloca $ \p1 ->
        alloca $ \l1 ->
          alloca $ \c1 ->
            alloca $ \p2 ->
              alloca $ \l2 ->
                alloca $ \c2 -> do
                  poke p1 nullPtr
                  poke l1 0
                  poke c1 0
                  poke p2 nullPtr
                  poke l2 0
                  poke c2 0
                  rc <- action p1 l1 c1 p2 l2 c2
                  b1 <- takeOutBytes p1 l1 c1
                  b2 <- takeOutBytes p2 l2 c2
                  pure (rc, b1, b2)

    takeOutBytes ptrOut lenOut capOut = do
      ptr <- peek ptrOut
      len <- peek lenOut
      cap <- peek capOut
      if ptr == nullPtr || len == 0
        then pure BS.empty
        else bracket (pure ()) (\_ -> c_bytesFree ptr len cap) $ \_ -> do
          packed <- unsafePackCStringLen (castPtr ptr, fromIntegral len)
          evaluate (BS.copy packed)

-- | Release resources held by a loaded entry.
closeEntry :: EmbedEntry -> IO ()
closeEntry = finalizeEntry

finalizeEntry :: EmbedEntry -> IO ()
finalizeEntry entry = withMVar (eeLock entry) $ \_ -> do
  alreadyClosed <- atomicModifyIORef' (eeClosed entry) (True,)
  if alreadyClosed
    then pure ()
    else do
      c_programFree (eeProgram entry)
      c_engineFree (eeEngine entry)
      unregisterHostEntry (eeEntryKey entry)

{-# NOINLINE hostEntryRegistry #-}
hostEntryRegistry :: IORef (CUIntPtr, Map CUIntPtr (IORef Handlers, IORef [Diagnostic], IORef (Maybe Diagnostic)))
hostEntryRegistry = unsafePerformIO (newIORef (1, Map.empty))

registerHostEntry :: IORef Handlers -> IORef [Diagnostic] -> IORef (Maybe Diagnostic) -> IO CUIntPtr
registerHostEntry handlersRef warningsRef refusedRef =
  atomicModifyIORef' hostEntryRegistry $ \(nextKey, entries) ->
    ((nextKey + 1, Map.insert nextKey (handlersRef, warningsRef, refusedRef) entries), nextKey)

unregisterHostEntry :: CUIntPtr -> IO ()
unregisterHostEntry entryKey =
  atomicModifyIORef' hostEntryRegistry $ \(nextKey, entries) ->
    ((nextKey, Map.delete entryKey entries), ())

hsHostEffectCallback :: HostEffectCallback
hsHostEffectCallback entryKey effPtr effLen opPtr opLen argsPtr argsLen outPtr outLen = do
  (_, entries) <- readIORef hostEntryRegistry
  case Map.lookup entryKey entries of
    Nothing -> do
      writeCallbackCbor (TString "") outPtr outLen
      pure 0
    Just (handlersRef, warningsRef, refusedRef) ->
      handlersHostEffectHandler handlersRef warningsRef refusedRef entryKey effPtr effLen opPtr opLen argsPtr argsLen outPtr outLen

hsHostModuleCallback :: HostModuleCallback
hsHostModuleCallback = defaultHostModuleHandler

handlersHostEffectHandler :: IORef Handlers -> IORef [Diagnostic] -> IORef (Maybe Diagnostic) -> HostEffectCallback
handlersHostEffectHandler handlersRef warningsRef refusedRef _ effPtr effLen opPtr opLen argsPtr argsLen outPtr outLen = do
  eff <- peekUtf8 effPtr effLen
  op <- peekUtf8 opPtr opLen
  hs <- readIORef handlersRef
  argsTerm <-
    if argsPtr == nullPtr || argsLen == 0
      then pure (TList [])
      else do
        bs <- unsafePackCStringLen (castPtr argsPtr, fromIntegral argsLen)
        pure (fromRight (TList []) (decodeTermFromBytes bs))
  let settings = handleSettings hs
      callerSp = fromMaybe (mkSpan (FileId 0) 0 0) (handleCaller hs)
      answer = pure . Right
      refuse = pure . Left
  reply <- case (eff, op) of
    ("GolemSetting", "writingMode") -> answer (TString (settingConstructor (bookWritingMode settings)))
    ("GolemSetting", "verticalNumbers") -> answer (TString (settingConstructor (bookVerticalNumbers settings)))
    ("GolemFile", "read") -> case argsTerm of
      TList [TString path] -> case handleFile hs path of
        Just t -> answer (TString t)
        -- the path is a value, which the check of the source cannot see
        Nothing -> refuse (diagnostic "E05104" Error callerSp ("manifest.toml の [functions.requires] の file にないファイルです: " <> path))
      _ -> answer (TString "")
    ("GolemCommand", "call") -> case (handleCommand hs, argsTerm) of
      (Nothing, _) -> refuse (diagnostic "E05109" Error callerSp "この段階では使えない組み込みの要求です: command")
      (Just run, TList [spanTerm, TString payload]) ->
        run (fromRight ValUnit (termToEmbedData spanTerm)) payload >>= \case
          Left d -> refuse d
          Right (hid, ds) -> do
            atomicModifyIORef' warningsRef (\acc -> (reverse ds <> acc, ()))
            answer (TMap [(TString "$nat", TString (T.pack (show hid)))])
      _ -> answer (TMap [(TString "$nat", TString "0")])
    ("GolemInline", "warn") -> case argsTerm of
      TList [TString code, TString text] -> do
        let message = case code of
              "G02348" -> "表に無い絵文字の短縮名です: " <> text
              "G02350" -> "数の糖衣構文の形が合いません: " <> text
              "G02351" -> "ルビの糖衣構文に親文字か読みがありません: " <> text
              "G02352" -> "kunoji の引数が不正です: " <> text
              "G02831" -> "@aa の本体に、絵の行にできないものがあります: " <> text <> "。絵の全体を ``` で囲んで書きます"
              _ -> text
            sev = if code `elem` ["G02352", "G02831"] then Error else Warning
            d = diagnostic code sev callerSp message
        atomicModifyIORef' warningsRef (\ds -> (d : ds, ()))
        answer TNull
      _ -> answer TNull
    _ -> answer (TString "")
  case reply of
    Right term -> writeCallbackCbor term outPtr outLen >> pure 0
    -- a status other than 0 stops the evaluation with this text
    Left d -> do
      writeIORef refusedRef (Just d)
      writeCallbackCbor (TString (diagMessage d)) outPtr outLen
      pure 1

defaultHostModuleHandler :: HostModuleCallback
defaultHostModuleHandler _ _ _ _ _ _ _ outPtr outLen = do
  writeCallbackCbor TNull outPtr outLen
  pure 0

peekUtf8 :: Ptr Word8_ -> CSize -> IO Text
peekUtf8 ptr len
  | ptr == nullPtr || len == 0 = pure ""
  | otherwise = do
      bs <- unsafePackCStringLen (castPtr ptr, fromIntegral len)
      pure (TE.decodeUtf8 bs)

writeCallbackCbor :: Term -> Ptr (Ptr Word8_) -> Ptr CSize -> IO ()
writeCallbackCbor term outPtr outLen = do
  let bs = toStrictByteString (encodeTerm term)
  unsafeUseAsCStringLen bs $ \(srcPtr, len) -> do
    buf <- mallocBytes len
    copyBytes buf (castPtr srcPtr) len
    poke outPtr buf
    poke outLen (fromIntegral len)

hostModuleSpecTerm :: Term
hostModuleSpecTerm =
  TMap
    [ (TString "module_name", TString golemHostModuleName),
      (TString "opaque_types", TList []),
      (TString "functions", TList []),
      ( TString "effects",
        TList
          [ TMap
              [ (TString "name", TString "GolemSetting"),
                ( TString "ops",
                  TList
                    [ TMap [(TString "op", TString "writingMode"), (TString "args", TList [TString "Unit"]), (TString "ret", TString "String")],
                      TMap [(TString "op", TString "verticalNumbers"), (TString "args", TList [TString "Unit"]), (TString "ret", TString "String")]
                    ]
                )
              ],
            TMap
              [ (TString "name", TString "GolemCommand"),
                ( TString "ops",
                  TList
                    [TMap [(TString "op", TString "call"), (TString "args", TList [TString "a", TString "String"]), (TString "ret", TString "Nat")]]
                )
              ],
            TMap
              [ (TString "name", TString "GolemFile"),
                ( TString "ops",
                  TList
                    [TMap [(TString "op", TString "read"), (TString "args", TList [TString "String"]), (TString "ret", TString "String")]]
                )
              ],
            TMap [(TString "name", TString "GolemNote"), (TString "ops", TList [])],
            TMap
              [ (TString "name", TString "GolemInline"),
                ( TString "ops",
                  TList
                    [TMap [(TString "op", TString "warn"), (TString "args", TList [TString "String", TString "String"]), (TString "ret", TString "Unit")]]
                )
              ],
            TMap [(TString "name", TString "GolemBlock"), (TString "ops", TList [])]
          ]
      )
    ]

argToTerm :: EmbedArg -> Term
argToTerm = \case
  ArgUnit -> TNull
  ArgBool b -> TBool b
  ArgInt i -> TInteger i
  ArgNat n -> TMap [(TString "$nat", TString (T.pack (show n)))]
  ArgString s -> TString s
  ArgSymbol s -> TMap [(TString "$symbol", TString s)]
  ArgList xs -> TList (map argToTerm xs)
  ArgValue v -> embedValueToTerm v
  ArgData m ty ctor names fields -> dataTerm m ty ctor names (map argToTerm fields)

{- | A value of a data type of the user (emet ADR 0184). A pattern that names
the fields of a record finds them by the names that the value has.
-}
dataTerm :: Text -> Text -> Text -> Maybe [Text] -> [Term] -> Term
dataTerm m ty ctor names fields =
  TMap
    [ ( TString "$data",
        TMap $
          [(TString "type", TString ty), (TString "ctor", TString ctor), (TString "module", TString m), (TString "fields", TList fields)]
            <> [(TString "field_names", TList (map TString ns)) | Just ns <- [names]]
      )
    ]

embedValueToTerm :: EmbedValue -> Term
embedValueToTerm = \case
  ValUnit -> TNull
  ValBool b -> TBool b
  ValInt i ->
    if i >= 0
      then TMap [(TString "$nat", TString (T.pack (show i)))]
      else TInteger i
  ValRat r ->
    TMap [(TString "$rat", TString (T.pack (show (numerator r)) <> "/" <> T.pack (show (denominator r))))]
  ValChar c -> TMap [(TString "$char", TString (T.singleton c))]
  ValString s -> TString s
  ValSymbol s -> TMap [(TString "$symbol", TString s)]
  ValTuple xs -> TMap [(TString "$tuple", TList (map embedValueToTerm xs))]
  ValList xs -> TList (map embedValueToTerm xs)
  ValCon ctor fields ->
    let (tyName, modTerm) = golemDataInfo ctor
        (own, index) = case reverse fields of
          ValCon "$in" [ValInt i] : rest -> (reverse rest, Just i)
          _ -> (fields, Nothing)
        names = case index of
          Just i -> Just [carriedName, T.pack (show i)]
          Nothing -> Map.lookup ctor golemRecordFields
     in TMap
          [ ( TString "$data",
              TMap $
                [ (TString "type", TString tyName),
                  (TString "ctor", TString ctor),
                  (TString "module", modTerm),
                  (TString "fields", TList (map embedValueToTerm own))
                ]
                  <> [(TString "field_names", TList (map TString ns)) | Just ns <- [names]]
            )
          ]
  ValData m ty ctor fields -> dataTerm m ty ctor Nothing (map embedValueToTerm fields)
  ValInlines _ -> TList []
  ValBlocks _ -> TList []
  ValFunction -> TNull

{- | The name before the index of what a node carries (Golem.Emet.IR) in the
names of its fields. The constructors of the nodes have no names of fields,
so emet hands this list on with the value and no program can see it; a node
that a program makes has none. It tells two nodes of the same fields apart.
-}
carriedName :: Text
carriedName = "$in"

golemDataInfo :: Text -> (Text, Term)
golemDataInfo ctor = case ctor of
  "Nothing" -> ("Maybe", TNull)
  "Just" -> ("Maybe", TNull)
  "MonoRuby" -> ("RubyAnnotation", TString "golem::types")
  "GroupRuby" -> ("RubyAnnotation", TString "golem::types")
  "JukugoRuby" -> ("RubyAnnotation", TString "golem::types")
  "Sesame" -> ("KentenShape", TString "golem::types")
  "FilledCircle" -> ("KentenShape", TString "golem::types")
  "OpenCircle" -> ("KentenShape", TString "golem::types")
  "FilledTriangle" -> ("KentenShape", TString "golem::types")
  "OpenTriangle" -> ("KentenShape", TString "golem::types")
  "DoubleCircle" -> ("KentenShape", TString "golem::types")
  "Bullseye" -> ("KentenShape", TString "golem::types")
  "FilledDiamond" -> ("KentenShape", TString "golem::types")
  "OpenDiamond" -> ("KentenShape", TString "golem::types")
  "Roman" -> ("NumberStyle", TString "golem::types")
  "Kanji" -> ("NumberStyle", TString "golem::types")
  "Kansuji" -> ("NumberStyle", TString "golem::types")
  "Fullwidth" -> ("NumberStyle", TString "golem::types")
  "InlineTcy" -> ("TcyContent", TString "golem::types")
  "TcyText" -> ("TcyContent", TString "golem::types")
  "TcyNumber" -> ("TcyContent", TString "golem::types")
  "TcyRef" -> ("TcyContent", TString "golem::types")
  "CrossRef" -> ("RefKind", TString "golem::types")
  "PageRef" -> ("RefKind", TString "golem::types")
  "NormalIndex" -> ("IndexKind", TString "golem::types")
  "MainIndex" -> ("IndexKind", TString "golem::types")
  "AlignLeft" -> ("Alignment", TString "golem::types")
  "AlignCenter" -> ("Alignment", TString "golem::types")
  "AlignRight" -> ("Alignment", TString "golem::types")
  "Cell" -> ("TableCell", TString "golem::types")
  "DefGroup" -> ("DefGroup", TString "golem::types")
  "Figure" -> ("Figure", TString "golem::types")
  "ListItem" -> ("ListItem", TString "golem::types")
  "RawText" -> ("Deferred", TString "golem::types")
  "DeferredNumber" -> ("Deferred", TString "golem::types")
  "Paragraph" -> ("Block", TString "golem::types")
  "Heading" -> ("Block", TString "golem::types")
  "BulletList" -> ("Block", TString "golem::types")
  "OrderedList" -> ("Block", TString "golem::types")
  "DefList" -> ("Block", TString "golem::types")
  "TableBlock" -> ("Block", TString "golem::types")
  "CodeBlock" -> ("Block", TString "golem::types")
  "FigureBlock" -> ("Block", TString "golem::types")
  "FrameBlock" -> ("Block", TString "golem::types")
  "QuoteBlock" -> ("Block", TString "golem::types")
  "TocBlock" -> ("Block", TString "golem::types")
  "Separator" -> ("Block", TString "golem::types")
  "BlankLines" -> ("Block", TString "golem::types")
  "ChannelOutput" -> ("Block", TString "golem::types")
  "TableOfContents" -> ("ChannelOutput", TString "golem::types")
  "EndnotesOutput" -> ("ChannelOutput", TString "golem::types")
  "IndexOutput" -> ("ChannelOutput", TString "golem::types")
  "RawOutput" -> ("ChannelOutput", TString "golem::types")
  _ -> ("Inline", TString "golem::types")

decodeEmbedValue :: Term -> Either EmbedError EmbedValue
decodeEmbedValue = decodeEmbedValueWith True

decodeEmbedValueWith :: Bool -> Term -> Either EmbedError EmbedValue
decodeEmbedValueWith decodeIr = \case
  TList xs
    | decodeIr,
      not (null xs),
      all isGolemInlineTerm xs -> do
        rs <- mapM termToEmbedData xs
        case decodeInlinesValue emptyCarried (mkSpan (FileId 0) 0 0) (ValList rs) of
          Left err -> Left (EmbedDecodeFailed err)
          Right ins -> Right (ValInlines ins)
    | decodeIr,
      not (null xs),
      all isGolemBlockTerm xs -> do
        rs <- mapM termToEmbedData xs
        case decodeBlocksValue emptyCarried (mkSpan (FileId 0) 0 0) (ValList rs) of
          Left err -> Left (EmbedDecodeFailed err)
          Right bs -> Right (ValBlocks bs)
    | otherwise -> ValList <$> mapM (decodeEmbedValueWith decodeIr) xs
  TMap [(TString "$data", obj)]
    | decodeIr,
      isGolemInlineObj obj -> do
        r <- dataObjToEmbedData obj
        case decodeInlinesValue emptyCarried (mkSpan (FileId 0) 0 0) (ValList [r]) of
          Left err -> Left (EmbedDecodeFailed err)
          Right ins -> Right (ValInlines ins)
    | decodeIr,
      isGolemBlockObj obj -> do
        r <- dataObjToEmbedData obj
        case decodeBlocksValue emptyCarried (mkSpan (FileId 0) 0 0) (ValList [r]) of
          Left err -> Left (EmbedDecodeFailed err)
          Right bs -> Right (ValBlocks bs)
    | otherwise -> dataObjToEmbedData obj
  TNull -> Right ValUnit
  TBool b -> Right (ValBool b)
  TInt i -> Right (ValInt (fromIntegral i))
  TInteger i -> Right (ValInt i)
  TString s -> Right (ValString s)
  TMap [(TString "$nat", TString s)] -> case readMaybe (T.unpack s) of
    Just n -> Right (ValInt n)
    Nothing -> Left (EmbedDecodeFailed ("invalid $nat: " <> s))
  TMap [(TString "$int", TString s)] -> case readMaybe (T.unpack s) of
    Just i -> Right (ValInt i)
    Nothing -> Left (EmbedDecodeFailed ("invalid $int: " <> s))
  TMap [(TString "$rat", TString s)] -> case parseRationalText s of
    Just r -> Right (ValRat r)
    Nothing -> Left (EmbedDecodeFailed ("invalid $rat: " <> s))
  TMap [(TString "$char", TString s)] -> case T.uncons s of
    Just (c, rest) | T.null rest -> Right (ValChar c)
    _ -> Left (EmbedDecodeFailed ("invalid $char: " <> s))
  TMap [(TString "$symbol", TString s)] -> Right (ValSymbol s)
  TMap [(TString "$tuple", TList xs)] -> ValTuple <$> mapM (decodeEmbedValueWith decodeIr) xs
  other -> Left (EmbedDecodeFailed ("unsupported CBOR value: " <> T.pack (show other)))

decodeShownValue :: Term -> Either EmbedError EmbedValue
decodeShownValue term = case term of
  TMap [(TString "$function", _)] -> Right ValFunction
  TMap [(TString "$tuple", TList xs)] -> ValTuple <$> mapM decodeShownValue xs
  TList xs | not (all isGolemInlineTerm xs || all isGolemBlockTerm xs) -> ValList <$> mapM decodeShownValue xs
  TMap [(TString "$data", obj)]
    | not (isGolemInlineObj obj || isGolemBlockObj obj),
      Just ctor <- lookupString "ctor" obj,
      Just (TList fields) <- lookupField "fields" obj ->
        ValCon ctor <$> mapM decodeShownValue fields
  _ -> decodeEmbedValue term

isGolemInlineTerm :: Term -> Bool
isGolemInlineTerm (TMap [(TString "$data", obj)]) = isGolemInlineObj obj
isGolemInlineTerm _ = False

isGolemInlineObj :: Term -> Bool
isGolemInlineObj obj =
  lookupString "module" obj == Just "golem::types"
    && lookupString "type" obj == Just "Inline"

isGolemBlockTerm :: Term -> Bool
isGolemBlockTerm (TMap [(TString "$data", obj)]) = isGolemBlockObj obj
isGolemBlockTerm _ = False

isGolemBlockObj :: Term -> Bool
isGolemBlockObj obj =
  lookupString "module" obj == Just "golem::types"
    && lookupString "type" obj == Just "Block"

termToEmbedData :: Term -> Either EmbedError EmbedValue
termToEmbedData = termToEmbedDataWith False

-- | Whether the values of the data types of the user are 'ValData' or an error.
termToEmbedDataWith :: Bool -> Term -> Either EmbedError EmbedValue
termToEmbedDataWith own = \case
  TNull -> Right ValUnit
  TBool b -> Right (ValBool b)
  TInt i -> Right (ValInt (fromIntegral i))
  TInteger i -> Right (ValInt i)
  TString s -> Right (ValString s)
  TList xs -> ValList <$> mapM (termToEmbedDataWith own) xs
  TMap [(TString "$nat", TString s)] -> case readMaybe (T.unpack s) of
    Just n -> Right (ValInt n)
    Nothing -> Left (EmbedDecodeFailed ("invalid $nat: " <> s))
  TMap [(TString "$int", TString s)] -> case readMaybe (T.unpack s) of
    Just i -> Right (ValInt i)
    Nothing -> Left (EmbedDecodeFailed ("invalid $int: " <> s))
  TMap [(TString "$rat", TString s)] -> case parseRationalText s of
    Just r -> Right (ValRat r)
    Nothing -> Left (EmbedDecodeFailed ("invalid $rat: " <> s))
  TMap [(TString "$char", TString s)] -> case T.uncons s of
    Just (c, rest) | T.null rest -> Right (ValChar c)
    _ -> Left (EmbedDecodeFailed ("invalid $char: " <> s))
  TMap [(TString "$symbol", TString s)] -> Right (ValSymbol s)
  TMap [(TString "$tuple", TList xs)] -> ValTuple <$> mapM (termToEmbedDataWith own) xs
  TMap [(TString "$data", obj)] -> dataObjToEmbedDataWith own obj
  other -> Left (EmbedDecodeFailed ("cannot convert CBOR value to EmbedValue: " <> T.pack (show other)))

dataObjToEmbedData :: Term -> Either EmbedError EmbedValue
dataObjToEmbedData = dataObjToEmbedDataWith False

dataObjToEmbedDataWith :: Bool -> Term -> Either EmbedError EmbedValue
dataObjToEmbedDataWith own obj =
  let tName = fromMaybe "" (lookupString "type" obj)
      ctor = fromMaybe "" (lookupString "ctor" obj)
      modName = lookupString "module" obj
      isAllowedModule =
        modName `elem` [Just "golem::types", Just "golem::layout", Just "golem::pdf", Just "golem::setting"]
          || (isNothing modName && ctor `elem` ["Nothing", "Just"])
      carried = case lookupField "field_names" obj of
        Just (TList [TString name, TString i]) | name == carriedName, Just n <- readMaybe (T.unpack i) -> [ValCon "$in" [ValInt n]]
        _ -> []
   in if not isAllowedModule
        then case (own, modName, lookupField "fields" obj) of
          (True, Just m, Just (TList fs)) -> ValData m tName ctor <$> mapM (termToEmbedDataWith own) fs
          _ -> Left (EmbedUnconvertibleData tName modName)
        else case lookupField "fields" obj of
          Just (TList fs) -> ValCon ctor . (<> carried) <$> mapM (termToEmbedDataWith own) fs
          _ -> Left (EmbedDecodeFailed ("missing fields in $data: " <> ctor))

parseRationalText :: Text -> Maybe Rational
parseRationalText s = case T.splitOn "/" s of
  [a] -> (% 1) <$> readMaybe (T.unpack a)
  [a, b] -> do
    num <- readMaybe (T.unpack a)
    den <- readMaybe (T.unpack b)
    if den == 0 then Nothing else Just (num % den)
  _ -> Nothing

{-# NOINLINE parserInitLock #-}
parserInitLock :: MVar Bool
parserInitLock = unsafePerformIO (newMVar False)

{-# NOINLINE globalParserState #-}
globalParserState :: IORef (Maybe (Maybe PGInterp.Interpreter, Maybe FilePath, IORef (Map ByteString (Int, ByteString))))
globalParserState = unsafePerformIO (newIORef Nothing)

sha256Hex :: ByteString -> String
sha256Hex bs = concatMap byteHex (BS.unpack (sha256 bs))
  where
    hexDigit :: Word8 -> Char
    hexDigit n
      | n < 10 = toEnum (fromEnum '0' + fromIntegral n)
      | otherwise = toEnum (fromEnum 'a' + fromIntegral (n - 10))
    byteHex w = [hexDigit (w `div` 16), hexDigit (w `mod` 16)]

resolveCstCacheDir :: ByteString -> IO (Maybe FilePath)
resolveCstCacheDir gramBytes = do
  let gramKey = sha256Hex gramBytes
  eDir <- try @SomeException $ do
    base <- getXdgDirectory XdgCache ("golem" </> "emet-cst-v1" </> gramKey)
    createDirectoryIfMissing True base
    pure base
  pure (either (const Nothing) Just eDir)

readDiskCst :: FilePath -> ByteString -> IO (Maybe (Int, ByteString))
readDiskCst dir srcBs = do
  let path = dir </> (sha256Hex srcBs <> ".cbor")
  eBytes <- try @SomeException (BS.readFile path)
  pure $ case eBytes of
    Right raw
      | Just (codeW, payload) <- BS.uncons raw,
        codeW <= 2 ->
          Just (fromIntegral codeW, payload)
    _ -> Nothing

writeDiskCst :: FilePath -> ByteString -> (Int, ByteString) -> IO ()
writeDiskCst dir srcBs (code, cborBs) =
  when (code >= 0 && code <= 2) $ do
    let path = dir </> (sha256Hex srcBs <> ".cbor")
    _ <- try @SomeException $ do
      u <- newUnique
      let tmpPath = path <> ".tmp." <> show (hashUnique u)
      BS.writeFile tmpPath (BS.cons (fromIntegral code) cborBs)
      renameFile tmpPath path
    pure ()

hsParseCallback :: ParserCallback
hsParseCallback srcPtr srcLen outPtr outLen = do
  mState <- readIORef globalParserState
  case mState of
    Nothing -> do
      poke outPtr nullPtr
      poke outLen 0
      pure 2
    Just (mInterp, mCacheDir, cstCache) -> inProcessParser mInterp mCacheDir cstCache srcPtr srcLen outPtr outLen

{- | The parser callback of emet: the kept tree of the source, from the memory
or the disk, or the result of 'parseSource'. The interpreter is a thunk that
prepares the grammar of emet, and only a source without a kept tree needs it
(root ADR 0860).
-}
inProcessParser :: Maybe PGInterp.Interpreter -> Maybe FilePath -> IORef (Map ByteString (Int, ByteString)) -> ParserCallback
inProcessParser mInterp mCacheDir cstCache srcPtr srcLen outPtr outLen = do
  if srcPtr == nullPtr
    then pure 2
    else do
      bs <- unsafePackCStringLen (castPtr srcPtr, fromIntegral srcLen)
      cache <- readIORef cstCache
      (code, cborBs) <- case Map.lookup bs cache of
        Just cached -> pure cached
        Nothing -> do
          diskHit <- case mCacheDir of
            Just dir -> readDiskCst dir bs
            Nothing -> pure Nothing
          res <- case diskHit of
            Just cached -> pure cached
            Nothing -> do
              let parsed = parseSource mInterp bs
              for_ mCacheDir (\dir -> when (isJust mInterp) (writeDiskCst dir bs parsed))
              pure parsed
          when (Map.size cache < 2048) $ do
            let !key = BS.copy bs
            atomicModifyIORef' cstCache (\m -> if Map.size m < 2048 then (Map.insert key res m, ()) else (m, ()))
          pure res
      if BS.null cborBs
        then do
          poke outPtr nullPtr
          poke outLen 0
          pure (fromIntegral code)
        else do
          let len = BS.length cborBs
          buf <- mallocBytes len
          unsafeUseAsCStringLen cborBs $ \(p, l) -> copyBytes buf (castPtr p) l
          poke outPtr buf
          poke outLen (fromIntegral len)
          pure (fromIntegral code)

{- | Parse a source without a kept tree. Without an interpreter the status is
the 2 of a failed parser, which emet reports as E01014.
-}
parseSource :: Maybe PGInterp.Interpreter -> ByteString -> (Int, ByteString)
parseSource mInterp bs = case mInterp of
  Nothing -> (2, BS.empty)
  Just ip -> PREntry.parseCborCst (PGInterp.interpretRecover ip Nothing) (PGInterp.interpreterKindName ip) bs

{- | Register the parser callback. The grammar is not parsed here: the
interpreter is Nothing when the grammar of emet is broken, which is known at
the first source without a kept tree.
-}
ensureInProcessParser :: IO Bool
ensureInProcessParser = do
  done <- readMVar parserInitLock
  if done
    then pure True
    else modifyMVar parserInitLock $ \already ->
      if already
        then pure (True, True)
        else do
          (_, gramBytes) <- callOutBytes (\p l c -> c_grammarSource p l c >> pure 0)
          case TE.decodeUtf8' gramBytes of
            Left _ -> pure (False, False)
            Right gramTxt -> do
              let mInterp =
                    either (const Nothing) Just $
                      PGParser.parseGrammar gramTxt >>= PGTemplates.expandTemplates >>= \g -> PGCheck.check g >>= \a -> snd (PGInterp.interpreterIgnoringPredicates g a)
              mCacheDir <- resolveCstCacheDir gramBytes
              cstCache <- newIORef Map.empty
              writeIORef globalParserState (Just (mInterp, mCacheDir, cstCache))
              rc <- c_setParserCallback c_hsParseCallback
              if rc == 0
                then pure (True, True)
                else do
                  writeIORef globalParserState Nothing
                  pure (False, False)

ensurePegHsEnv :: IO ()
ensurePegHsEnv = do
  inProcOk <- ensureInProcessParser
  unless inProcOk $ do
    existing <- lookupEnv "PEG_HS"
    when (isNothing existing) $ do
      exe <- getExecutablePath
      case findDistDir exe of
        Nothing -> pure ()
        Just distDir -> do
          let planPath = distDir </> "cache" </> "plan.json"
              exeSuffix = if os == "mingw32" then "peg-hs.exe" else "peg-hs"
          hasPlan <- doesFileExist planPath
          planBin <-
            if hasPlan
              then do
                bytes <- BS.readFile planPath
                pure (extractPegHsBin exeSuffix (TE.decodeUtf8Lenient bytes))
              else pure Nothing
          foundBin <- case planBin of
            Just b -> do
              ok <- doesFileExist b
              if ok then pure (Just b) else findBuiltPegHs (distDir </> "build") exeSuffix
            Nothing -> findBuiltPegHs (distDir </> "build") exeSuffix
          for_ foundBin (setEnv "PEG_HS")
  where
    findBuiltPegHs buildDir exeSuffix = do
      hasBuild <- doesDirectoryExist buildDir
      if not hasBuild
        then pure Nothing
        else do
          platforms <- listDirectory buildDir
          goPlatforms buildDir exeSuffix platforms
    goPlatforms _ _ [] = pure Nothing
    goPlatforms buildDir exeSuffix (plat : rest) = do
      let platDir = buildDir </> plat
      hasPlat <- doesDirectoryExist platDir
      if not hasPlat
        then goPlatforms buildDir exeSuffix rest
        else do
          ghcs <- listDirectory platDir
          res <- goGhcs platDir exeSuffix ghcs
          case res of
            Just p -> pure (Just p)
            Nothing -> goPlatforms buildDir exeSuffix rest
    goGhcs _ _ [] = pure Nothing
    goGhcs platDir exeSuffix (ghcDir : rest) = do
      let gDir = platDir </> ghcDir
      hasGhc <- doesDirectoryExist gDir
      if not hasGhc
        then goGhcs platDir exeSuffix rest
        else do
          pkgs <- listDirectory gDir
          case find ("peg-hs" `isPrefixOf`) pkgs of
            Just pkg -> do
              let cand = gDir </> pkg </> "x" </> "peg-hs" </> "build" </> "peg-hs" </> exeSuffix
              ok <- doesFileExist cand
              if ok then pure (Just cand) else goGhcs platDir exeSuffix rest
            Nothing -> goGhcs platDir exeSuffix rest
    findDistDir p
      | takeFileName p == "dist-newstyle" = Just p
      | takeDirectory p == p = Nothing
      | otherwise = findDistDir (takeDirectory p)
    extractPegHsBin exeSuffix planText =
      let needle = T.pack (takeDirectory ("/" </> exeSuffix)) `seq` T.pack exeSuffix
          matchChunk t =
            let (_, after) = T.breakOn needle t
             in if T.null after
                  then Nothing
                  else
                    let before = T.take (T.length t - T.length after) t
                        prefix = T.reverse (T.takeWhile (\c -> c /= '"' && c /= '\n' && c /= '\r') (T.reverse before))
                        candidate = T.unpack (prefix <> needle)
                     in if takeFileName candidate == exeSuffix && ("bin" `T.isInfixOf` prefix || "peg-hs" `T.isInfixOf` prefix)
                          then Just candidate
                          else matchChunk (T.drop (T.length needle) after)
       in matchChunk planText

extractImportModules :: ByteString -> [Text]
extractImportModules bs = case decodeTermFromBytes bs of
  Right (TMap entries) -> case lookup "result" [(k, v) | (TString k, v) <- entries] of
    Just (TList items) -> mapMaybe importItemModule items
    _ -> []
  Right (TList items) -> mapMaybe importItemModule items
  _ -> []
  where
    importItemModule item = case lookupField "module_path" item of
      Just (TList segs) ->
        let parts = [s | TString s <- segs]
         in if null parts then Nothing else Just (T.intercalate "::" parts)
      _ -> Nothing

extractDiagnostics :: ByteString -> [EmbedDiagnostic]
extractDiagnostics bs = case decodeTermFromBytes bs of
  Right term -> extractDiagnosticsFromTerm term
  Left err -> [EmbedDiagnostic "emet/DECODE" "Error" err "" 1 1]

extractDiagnosticsFromTerm :: Term -> [EmbedDiagnostic]
extractDiagnosticsFromTerm term = case lookupField "diagnostics" term of
  Just (TList items) -> mapMaybe parseDiag items
  _ -> []
  where
    parseDiag item = do
      rawCode <- lookupString "code" item
      let code = if "emet/" `T.isPrefixOf` rawCode then rawCode else "emet/" <> rawCode
          sev = fromMaybe "Error" (lookupString "severity" item)
          msg = fromMaybe "" (lookupString "message" item)
          file = fromMaybe "" (lookupString "file" item)
          line = fromMaybe 1 (lookupInt "line" item)
          col = fromMaybe 1 (lookupInt "column" item)
      pure (EmbedDiagnostic code sev msg file line col)

-- | The diagnostics in the result of 'c_programExportsCbor'.
extractExportsDiagnostics :: ByteString -> [EmbedDiagnostic]
extractExportsDiagnostics bs = case decodeTermFromBytes bs of
  Right term
    | Just res <- lookupField "result" term,
      Just (TList items) <- lookupField "diagnostics" res ->
        mapMaybe parseDiag items
  _ -> []
  where
    parseDiag item = do
      rawCode <- lookupString "code" item
      let code = if "emet/" `T.isPrefixOf` rawCode then rawCode else "emet/" <> rawCode
          sev = fromMaybe "Error" (lookupString "severity" item)
          msg = fromMaybe "" (lookupString "message" item)
          file = fromMaybe "" (lookupString "file" item)
          line = fromMaybe 1 (lookupInt "line" item)
          col = fromMaybe 1 (lookupInt "column" item)
      pure (EmbedDiagnostic code sev msg file line col)

lookupField :: Text -> Term -> Maybe Term
lookupField key (TMap entries) = lookup key [(k, v) | (TString k, v) <- entries]
lookupField _ _ = Nothing

lookupString :: Text -> Term -> Maybe Text
lookupString key term = case lookupField key term of
  Just (TString s) -> Just s
  _ -> Nothing

lookupInt :: Text -> Term -> Maybe Int
lookupInt key term = case lookupField key term of
  Just (TInt i) -> Just i
  Just (TInteger i) -> Just (fromIntegral i)
  Just (TString s) -> readMaybe (T.unpack s)
  _ -> Nothing

quoteToml :: Text -> Text
quoteToml t = "\"" <> T.concatMap esc t <> "\""
  where
    esc '\\' = "\\\\"
    esc '"' = "\\\""
    esc c = T.singleton c

withCborBytes :: Term -> (Ptr Word8_ -> CSize -> IO a) -> IO a
withCborBytes term action = do
  let bs = toStrictByteString (encodeTerm term)
  unsafeUseAsCStringLen bs $ \(ptr, len) ->
    action (castPtr ptr) (fromIntegral len)

callOutBytes ::
  (Ptr (Ptr Word8_) -> Ptr CSize -> Ptr CSize -> IO CInt) ->
  IO (CInt, ByteString)
callOutBytes action =
  alloca $ \ptrOut ->
    alloca $ \lenOut ->
      alloca $ \capOut -> do
        poke ptrOut nullPtr
        poke lenOut 0
        poke capOut 0
        rc <- action ptrOut lenOut capOut
        ptr <- peek ptrOut
        len <- peek lenOut
        cap <- peek capOut
        bs <-
          if ptr == nullPtr || len == 0
            then pure BS.empty
            else bracket (pure ()) (\_ -> c_bytesFree ptr len cap) $ \_ -> do
              packed <- unsafePackCStringLen (castPtr ptr, fromIntegral len)
              evaluate (BS.copy packed)
        pure (rc, bs)

decodeTermFromBytes :: ByteString -> Either Text Term
decodeTermFromBytes bs = case deserialiseFromBytes decodeTerm (BL.fromStrict bs) of
  Left err -> Left (T.pack (show err))
  Right (rest, term)
    | BL.null rest -> Right term
    | otherwise -> Left "trailing bytes in CBOR response"

data EmbedIdePosition = EmbedIdePosition
  { eipLine :: !Int,
    eipColumn :: !Int
  }
  deriving stock (Eq, Show)

data EmbedIdeRange = EmbedIdeRange
  { eirStart :: !EmbedIdePosition,
    eirEnd :: !EmbedIdePosition
  }
  deriving stock (Eq, Show)

data EmbedIdeLocation = EmbedIdeLocation
  { eilFile :: !FilePath,
    eilRange :: !EmbedIdeRange
  }
  deriving stock (Eq, Show)

data EmbedIdeHover = EmbedIdeHover
  { eihContents :: !Text,
    eihRange :: !(Maybe EmbedIdeRange)
  }
  deriving stock (Eq, Show)

data EmbedIdeCompletion = EmbedIdeCompletion
  { eicLabel :: !Text,
    eicKind :: !Int,
    eicDetail :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

data EmbedIdeDocSymbol = EmbedIdeDocSymbol
  { eidsName :: !Text,
    eidsDetail :: !(Maybe Text),
    eidsKind :: !Int,
    eidsRange :: !EmbedIdeRange,
    eidsSelectionRange :: !EmbedIdeRange,
    eidsChildren :: ![EmbedIdeDocSymbol]
  }
  deriving stock (Eq, Show)

data EmbedIdeTextEdit = EmbedIdeTextEdit
  { eiteRange :: !EmbedIdeRange,
    eiteNewText :: !Text
  }
  deriving stock (Eq, Show)

data EmbedIdeImport = EmbedIdeImport
  { eiiLine :: !Int,
    eiiRelativePath :: !(Maybe Text),
    eiiRawTarget :: !Text
  }
  deriving stock (Eq, Show)

data EmbedIdeInlayHint = EmbedIdeInlayHint
  { eiihLine :: !Int,
    eiihCharacter :: !Int,
    eiihLabel :: !Text,
    eiihTooltip :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

-- | A query on a file and the files that it imports.
runIdeQuery :: Map FilePath Text -> FilePath -> Text -> [(Text, Term)] -> IO (Either EmbedError (Term, Map Text Text))
runIdeQuery sources path = runIdeQueryFrom path Map.empty sources path

{- | A query that needs every file of the project: the uses of a name are in
the files that import the one that declares it (docs/adr/0170). emet reads the
files that the entry reaches, so the entry imports them all, and none of their
names.
-}
runProjectIdeQuery :: Map FilePath Text -> FilePath -> Text -> [(Text, Term)] -> IO (Either EmbedError (Term, Map Text Text))
runProjectIdeQuery sources = runIdeQueryFrom projectEntry (Map.singleton (T.pack projectEntry) entry) sources
  where
    entry = T.concat ["import " <> quoteToml (T.pack p) <> " ()\n" | p <- Map.keys sources]

-- | The entry of 'runProjectIdeQuery', a name that no file of a project has.
projectEntry :: FilePath
projectEntry = "<project>.emet"

runIdeQueryFrom :: FilePath -> Map Text Text -> Map FilePath Text -> FilePath -> Text -> [(Text, Term)] -> IO (Either EmbedError (Term, Map Text Text))
runIdeQueryFrom entryPath entrySources sources path kind extraFields = do
  ensurePegHsEnv
  bracket c_engineNew (\e -> unless (e == nullPtr) (c_engineFree e)) $ \engine ->
    if engine == nullPtr
      then pure (Left (EmbedDecodeFailed "failed to allocate EmetEngine"))
      else do
        handlersRef <- newIORef noHandlers
        warningsRef <- newIORef []
        refusedRef <- newIORef Nothing
        bracket (registerHostEntry handlersRef warningsRef refusedRef) unregisterHostEntry $ \entryKey -> do
          _ <- c_setHostCallback engine c_hsHostEffectCallback entryKey
          (regRc, _) <- withCborBytes hostModuleSpecTerm $ \ptr len ->
            callOutBytes (c_registerHostModule engine ptr len c_hsHostModuleCallback entryKey)
          if regRc /= 0
            then pure (Left (EmbedDecodeFailed "failed to register golem_host for ide query"))
            else do
              userPairs <- mapM (prepareUserFile engine) (Map.toList sources)
              let userMap = Map.fromList userPairs
                  manifest =
                    T.unlines
                      [ "[package]",
                        "name = \"user\"",
                        "version = \"0.1.0\"",
                        "entry = " <> quoteToml (T.pack entryPath),
                        "",
                        "[dependencies]",
                        "golem = { path = \"deps/golem\" }"
                      ]
                  allFiles =
                    Map.insert "emet.toml" manifest $
                      Map.unions [userMap, entrySources, golemPreludeFiles]
                  reqTerm =
                    TMap $
                      [ (TString "kind", TString kind),
                        (TString "file", TString (T.pack path)),
                        (TString "files", TMap [(TString k, TString v) | (k, v) <- Map.toList allFiles]),
                        (TString "closure_only", TBool True),
                        (TString "allowed_effects", TList (map TString golemAllowedEffects))
                      ]
                        <> [(TString k, v) | (k, v) <- extraFields]
              (rc, respBytes) <- withCborBytes reqTerm $ \ptr len ->
                callOutBytes (c_ideQueryCbor engine ptr len)
              case decodeTermFromBytes respBytes of
                Left err -> pure (Left (EmbedDecodeFailed err))
                Right term ->
                  if rc /= 0
                    then
                      let errMsg = fromMaybe ("ide query `" <> kind <> "` failed") (lookupString "error" term)
                          diags = extractDiagnosticsFromTerm term
                       in pure (Left (EmbedCallFailed errMsg diags))
                    else case lookupField "result" term of
                      Nothing -> pure (Left (EmbedDecodeFailed "missing `result` field in ide query response"))
                      Just resTerm -> pure (Right (resTerm, userMap))

isUserVirtualFile :: FilePath -> Bool
isUserVirtualFile p =
  p `notElem` ["emet.toml", projectEntry] && not ("deps/golem/" `isPrefixOf` p) && not ("golem:" `isPrefixOf` p)

parseIdePosition :: Term -> Maybe EmbedIdePosition
parseIdePosition t = do
  l <- lookupInt "line" t
  c <- lookupInt "character" t
  pure (EmbedIdePosition l c)

parseIdeRange :: Term -> Maybe EmbedIdeRange
parseIdeRange t = do
  s <- lookupField "start" t >>= parseIdePosition
  e <- lookupField "end" t >>= parseIdePosition
  pure (EmbedIdeRange s e)

parseIdeLocation :: Term -> Maybe EmbedIdeLocation
parseIdeLocation t = do
  f <- T.unpack <$> lookupString "file" t
  r <- lookupField "range" t >>= parseIdeRange
  pure (EmbedIdeLocation f r)

parseIdeDocSymbol :: Term -> Maybe EmbedIdeDocSymbol
parseIdeDocSymbol t = do
  name <- lookupString "name" t
  kind <- lookupInt "kind" t
  r <- lookupField "range" t >>= parseIdeRange
  sr <- lookupField "selection_range" t >>= parseIdeRange
  let detail = lookupString "detail" t
      children = case lookupField "children" t of
        Just (TList xs) -> mapMaybe parseIdeDocSymbol xs
        _ -> []
  pure (EmbedIdeDocSymbol name detail kind r sr children)

parseIdeTextEdit :: Term -> Maybe EmbedIdeTextEdit
parseIdeTextEdit t = do
  r <- lookupField "range" t >>= parseIdeRange
  txt <- lookupString "new_text" t
  pure (EmbedIdeTextEdit r txt)

-- | The findings of emet in every file, whether or not another imports it.
ideLint :: Map FilePath Text -> IO (Either EmbedError [EmbedDiagnostic])
ideLint sources = case Map.keys sources of
  [] -> pure (Right [])
  _ ->
    runProjectIdeQuery sources projectEntry "lint" [] >>= \case
      Left err -> pure (Left err)
      Right (TList items, preparedByFile) ->
        let origByFile = Map.mapKeys T.pack sources
            isInjectedPreludeDiag d =
              case (Map.lookup (edFile d) origByFile, Map.lookup (edFile d) preparedByFile) of
                (Just orig, Just prep)
                  | prep /= orig ->
                      edLine d > length (T.lines orig)
                        && edCode d == "emet/E07101"
                _ -> False
            keepDiag d = isUserVirtualFile (T.unpack (edFile d)) && not (isInjectedPreludeDiag d)
            relocate d = case Map.lookup (edFile d) origByFile of
              Just orig -> relocateDiagnostic orig d
              Nothing -> d
            parseItem item = do
              rawCode <- lookupString "code" item
              let code = if "emet/" `T.isPrefixOf` rawCode then rawCode else "emet/" <> rawCode
                  sev = fromMaybe "Error" (lookupString "severity" item)
                  msg = fromMaybe "" (lookupString "message" item)
                  file = fromMaybe "" (lookupString "file" item)
                  line = fromMaybe 1 (lookupInt "line" item)
                  col = fromMaybe 1 (lookupInt "column" item)
              pure (EmbedDiagnostic code sev msg file line col)
         in pure (Right [relocate d | d <- mapMaybe parseItem items, keepDiag d])
      Right _ -> pure (Right [])

ideSemanticTokens :: Map FilePath Text -> FilePath -> IO (Either EmbedError [Int])
ideSemanticTokens sources path =
  runIdeQuery sources path "semantic_tokens" [] >>= \case
    Left err -> pure (Left err)
    Right (TList items, _) -> pure (Right (mapMaybe termToInt items))
    Right _ -> pure (Right [])
  where
    termToInt (TInt n) = Just n
    termToInt (TInteger n) = Just (fromInteger n)
    termToInt (TString s) = readMaybe (T.unpack s)
    termToInt _ = Nothing

ideDocumentSymbols :: Map FilePath Text -> FilePath -> IO (Either EmbedError [EmbedIdeDocSymbol])
ideDocumentSymbols sources path =
  runIdeQuery sources path "document_symbols" [] >>= \case
    Left err -> pure (Left err)
    Right (TList items, _) -> pure (Right (mapMaybe parseIdeDocSymbol items))
    Right _ -> pure (Right [])

ideHover :: Map FilePath Text -> FilePath -> Int -> Int -> IO (Either EmbedError (Maybe EmbedIdeHover))
ideHover sources path line char =
  runIdeQuery sources path "hover" [("line", TInt line), ("character", TInt char)] >>= \case
    Left err -> pure (Left err)
    Right (TNull, _) -> pure (Right Nothing)
    Right (t, _) ->
      case lookupString "contents" t of
        Nothing -> pure (Right Nothing)
        Just c -> pure (Right (Just (EmbedIdeHover c (lookupField "range" t >>= parseIdeRange))))

ideDefinition :: Map FilePath Text -> FilePath -> Int -> Int -> IO (Either EmbedError (Maybe EmbedIdeLocation))
ideDefinition sources path line char =
  runIdeQuery sources path "definition" [("line", TInt line), ("character", TInt char)] >>= \case
    Left err -> pure (Left err)
    Right (TNull, _) -> pure (Right Nothing)
    Right (t, _) ->
      case parseIdeLocation t of
        Just loc | isUserVirtualFile (eilFile loc) -> pure (Right (Just loc))
        _ -> pure (Right Nothing)

ideTypeDefinition :: Map FilePath Text -> FilePath -> Int -> Int -> IO (Either EmbedError [EmbedIdeLocation])
ideTypeDefinition sources path line char =
  runIdeQuery sources path "type_definition" [("line", TInt line), ("character", TInt char)] >>= \case
    Left err -> pure (Left err)
    Right (TList items, _) -> pure (Right [loc | loc <- mapMaybe parseIdeLocation items, isUserVirtualFile (eilFile loc)])
    Right _ -> pure (Right [])

ideReferences :: Map FilePath Text -> FilePath -> Int -> Int -> Bool -> IO (Either EmbedError [EmbedIdeLocation])
ideReferences sources path line char includeDecl =
  runProjectIdeQuery sources path "references" [("line", TInt line), ("character", TInt char), ("include_declaration", TBool includeDecl)] >>= \case
    Left err -> pure (Left err)
    Right (TList items, _) -> pure (Right [loc | loc <- mapMaybe parseIdeLocation items, isUserVirtualFile (eilFile loc)])
    Right _ -> pure (Right [])

ideCompletions :: Map FilePath Text -> FilePath -> Int -> Int -> IO (Either EmbedError [EmbedIdeCompletion])
ideCompletions sources path line char =
  runIdeQuery sources path "completions" [("line", TInt line), ("character", TInt char)] >>= \case
    Left err -> pure (Left err)
    Right (TList items, _) -> pure (Right (mapMaybe parseItem items))
    Right _ -> pure (Right [])
  where
    parseItem t = do
      lbl <- lookupString "label" t
      kind <- lookupInt "kind" t
      pure (EmbedIdeCompletion lbl kind (lookupString "detail" t))

ideRename :: Map FilePath Text -> FilePath -> Int -> Int -> Text -> IO (Either EmbedError (Map FilePath [EmbedIdeTextEdit]))
ideRename sources path line char newName =
  runProjectIdeQuery sources path "rename" [("line", TInt line), ("character", TInt char), ("new_name", TString newName)] >>= \case
    Left err -> pure (Left err)
    Right (TMap kvs, _) ->
      let pairs =
            [ (T.unpack f, mapMaybe parseIdeTextEdit edits)
            | (TString f, TList edits) <- kvs,
              isUserVirtualFile (T.unpack f)
            ]
       in pure (Right (Map.fromList pairs))
    Right _ -> pure (Right Map.empty)

ideImports :: FilePath -> Text -> IO (Either EmbedError [EmbedIdeImport])
ideImports path src = do
  ensurePegHsEnv
  bracket c_engineNew (\e -> unless (e == nullPtr) (c_engineFree e)) $ \engine ->
    if engine == nullPtr
      then pure (Left (EmbedDecodeFailed "failed to allocate EmetEngine"))
      else do
        let reqTerm =
              TMap
                [ (TString "kind", TString "imports"),
                  (TString "file", TString (T.pack path)),
                  (TString "source", TString src)
                ]
        (rc, respBytes) <- withCborBytes reqTerm $ \ptr len ->
          callOutBytes (c_ideQueryCbor engine ptr len)
        case decodeTermFromBytes respBytes of
          Left err -> pure (Left (EmbedDecodeFailed err))
          Right term ->
            if rc /= 0
              then pure (Left (EmbedCallFailed (fromMaybe "imports query failed" (lookupString "error" term)) (extractDiagnosticsFromTerm term)))
              else case lookupField "result" term of
                Just (TList items) -> pure (Right (mapMaybe parseImp items))
                _ -> pure (Right [])
  where
    parseImp t = do
      line <- lookupInt "line" t
      raw <- lookupString "raw_target" t
      let rel = lookupString "relative_path" t
      pure (EmbedIdeImport line rel raw)

data EmbedExplain = EmbedExplain
  { eeCode :: !Text,
    eeTitle :: !Text,
    eeCause :: !Text,
    eeExplanation :: !Text,
    eeExample :: !Text,
    eeText :: !Text
  }
  deriving stock (Eq, Show)

data EmbedExplainError
  = ExplainInvalidCode !Text
  | ExplainUnknownCode !Text
  | ExplainFailed !Text
  deriving stock (Eq, Show)

{- | Explain a built-in @tett23/emet@ diagnostic code (root ADR 0752).
The argument is the code without the @emet/@ prefix.
-}
explainEmetCode :: Text -> IO (Either EmbedExplainError EmbedExplain)
explainEmetCode rawCode = do
  let bs = TE.encodeUtf8 rawCode
  (rc, respBytes) <-
    callOutBytes $ \ptrOut lenOut capOut ->
      if BS.null bs
        then c_explainCbor nullPtr 0 ptrOut lenOut capOut
        else unsafeUseAsCStringLen bs $ \(ptr, len) ->
          c_explainCbor (castPtr ptr) (fromIntegral len) ptrOut lenOut capOut
  pure $ case rc of
    0 -> decodeExplainSuccess respBytes
    1 -> Left (ExplainUnknownCode (decodeExplainError "unknown diagnostic code" respBytes))
    2 -> Left (ExplainInvalidCode (decodeExplainError "invalid diagnostic code" respBytes))
    _ -> Left (ExplainFailed (decodeExplainError ("explain failed with status " <> T.pack (show rc)) respBytes))
  where
    decodeExplainSuccess bs = case decodeTermFromBytes bs of
      Left err -> Left (ExplainFailed ("failed to decode explain response: " <> err))
      Right term -> case (lookupString "code" term, lookupString "text" term) of
        (Just code, Just txt) ->
          Right
            EmbedExplain
              { eeCode = code,
                eeTitle = fromMaybe "" (lookupString "title" term),
                eeCause = fromMaybe "" (lookupString "cause" term),
                eeExplanation = fromMaybe "" (lookupString "explanation" term),
                eeExample = fromMaybe "" (lookupString "example" term),
                eeText = txt
              }
        _ -> Left (ExplainFailed "explain response missing required code or text field")

    decodeExplainError fallback bs = case decodeTermFromBytes bs of
      Right term -> fromMaybe fallback (lookupString "error" term)
      Left _ -> fallback

ideInlayHints ::
  Map FilePath Text ->
  FilePath ->
  Int ->
  Int ->
  Int ->
  Int ->
  IO (Either EmbedError [EmbedIdeInlayHint])
ideInlayHints sources path startLine startChar endLine endChar =
  let extra =
        [ ("line", TInt startLine),
          ("character", TInt startChar),
          ("end_line", TInt endLine),
          ("end_character", TInt endChar)
        ]
      userSrc = Map.findWithDefault "" path sources
   in runIdeQuery sources path "inlay_hints" extra >>= \case
        Left err -> pure (Left err)
        Right (TList items, _) ->
          pure (Right [h | h <- mapMaybe parseIdeInlayHint items, withinUserSource userSrc h])
        Right _ -> pure (Right [])
  where
    parseIdeInlayHint t = do
      line <- lookupInt "line" t
      char <- lookupInt "character" t
      lbl <- lookupString "label" t
      pure (EmbedIdeInlayHint line char lbl (lookupString "tooltip" t))

    withinUserSource userSrc h
      | T.null userSrc = False
      | eiihLine h < 0 || eiihCharacter h < 0 = False
      | otherwise =
          let origLines = splitSourceLines userSrc
              lastLineIdx = length origLines - 1
              lastLineUtf16Len = maybe 0 utf16CodeUnits (lastMaybe origLines)
           in eiihLine h < lastLineIdx
                || (eiihLine h == lastLineIdx && eiihCharacter h <= lastLineUtf16Len)

    utf16CodeUnits = T.foldl' (\acc c -> acc + if fromEnum c > 0xFFFF then 2 else 1) 0
