{-# LANGUAGE ForeignFunctionInterface #-}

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
    EmbedExportKind (..),
    EmbedAnnotationArg (..),
    EmbedAnnotation (..),
    EmbedTypeStruct (..),
    EmbedParam (..),
    EmbedExport (..),
    ResolvedExport (..),
    CompiledCtor (..),
    CompiledArtifact (..),
    loadEntry,
    entryExports,
    resolveExportKind,
    resolveCallArgs,
    callEntry,
    callEntryNamed,
    compileEntry,
    appendPrelude,
    relocateDiagnostic,
    closeEntry,
  )
where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (Term (..), decodeTerm, encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Exception (bracket, evaluate)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Unsafe (unsafePackCStringLen, unsafeUseAsCStringLen)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import Foreign.C.Types (CInt (..), CSize (..), CUChar)
import Foreign.Marshal.Alloc (alloca, mallocBytes)
import Foreign.Marshal.Utils (copyBytes)
import Foreign.Ptr (FunPtr, Ptr, castPtr, freeHaskellFunPtr, nullPtr)
import Foreign.Storable (peek, poke)
import Golem.Doc.IR (Block, Inline)
import Golem.Emet.Embed.Prelude
import Golem.Emet.Eval (Result (..))
import Golem.Emet.IR (decodeBlocks, decodeInlines, emptyCarried)
import Golem.Eval.Value (Value (..))
import Golem.Syntax (FileId (..), mkSpan)
import Numeric.Natural (Natural)
import Peg.Grammar.Check (check)
import Peg.Grammar.Interpret (Interpreter, interpretRecover, interpreter, interpreterKindName)
import Peg.Grammar.Parser (parseGrammar)
import Peg.Grammar.Templates (expandTemplates)
import Peg.Runtime.Entry (parseCborCst)
import Text.Read (readMaybe)

data EmetEngine

data EmetProgram

type HostEffectCallback =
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
  Ptr CChar ->
  CSize ->
  Ptr CChar ->
  CSize ->
  Ptr CChar ->
  CSize ->
  Ptr (Ptr CChar) ->
  Ptr CSize ->
  IO CInt

type CChar = Word8_

type Word8_ = CUChar

foreign import ccall safe "golem_emet_engine_new"
  c_engineNew :: IO (Ptr EmetEngine)

foreign import ccall safe "golem_emet_engine_free"
  c_engineFree :: Ptr EmetEngine -> IO ()

foreign import ccall safe "golem_emet_set_host_callback"
  c_setHostCallback :: Ptr EmetEngine -> FunPtr HostEffectCallback -> IO CInt

foreign import ccall safe "golem_emet_register_host_module"
  c_registerHostModule ::
    Ptr EmetEngine ->
    Ptr Word8_ ->
    CSize ->
    FunPtr HostModuleCallback ->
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

foreign import ccall safe "golem_emet_bytes_free"
  c_bytesFree :: Ptr Word8_ -> CSize -> CSize -> IO ()

type ParserCallback =
  Ptr Word8_ ->
  CSize ->
  Ptr (Ptr Word8_) ->
  Ptr CSize ->
  IO CInt

foreign import ccall safe "golem_emet_parser_is_registered"
  c_parserIsRegistered :: IO CInt

foreign import ccall safe "golem_emet_grammar_source"
  c_grammarSource :: Ptr (Ptr Word8_) -> Ptr CSize -> Ptr CSize -> IO CInt

foreign import ccall safe "golem_emet_set_parser_callback"
  c_setParserCallback :: FunPtr ParserCallback -> IO CInt

foreign import ccall "wrapper"
  mkParserCallback :: ParserCallback -> IO (FunPtr ParserCallback)

foreign import ccall "wrapper"
  mkHostEffectCallback :: HostEffectCallback -> IO (FunPtr HostEffectCallback)

foreign import ccall "wrapper"
  mkHostModuleCallback :: HostModuleCallback -> IO (FunPtr HostModuleCallback)

data EmbedEntry = EmbedEntry
  { eeEngine :: !(Ptr EmetEngine),
    eeProgram :: !(Ptr EmetProgram),
    eeEffectCb :: !(FunPtr HostEffectCallback),
    eeModuleCb :: !(FunPtr HostModuleCallback),
    eeExports :: ![EmbedExport]
  }

data EmbedExportKind
  = ExportInline
  | ExportBlock
  | ExportFilter
  deriving stock (Eq, Ord, Show)

data EmbedAnnotationArg = EmbedAnnotationArg
  { eaaKey :: !(Maybe Text),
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
  deriving stock (Eq, Show)

data EmbedArg
  = ArgUnit
  | ArgBool !Bool
  | ArgInt !Integer
  | ArgNat !Natural
  | ArgString !Text
  | ArgSymbol !Text
  | ArgList ![EmbedArg]
  deriving stock (Eq, Show)

data EmbedValue
  = ValUnit
  | ValBool !Bool
  | ValInt !Integer
  | ValRat !Rational
  | ValChar !Char
  | ValString !Text
  | ValSymbol !Text
  | ValTuple ![EmbedValue]
  | ValList ![EmbedValue]
  | ValInlines ![Inline]
  | ValBlocks ![Block]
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

-- | Register the embedded peg-hs interpreter as tett23/emet's parser callback once per process.
ensureParserCallback :: IO (Either EmbedError ())
ensureParserCallback = do
  registered <- c_parserIsRegistered
  if registered /= 0
    then pure (Right ())
    else do
      (rc, grammarBytes) <- callOutBytes c_grammarSource
      if rc /= 0 || BS.null grammarBytes
        then pure (Left (EmbedDecodeFailed "failed to load emet_grammar_source()"))
        else do
          let grammarText = TE.decodeUtf8Lenient grammarBytes
              built = do
                g0 <- parseGrammar grammarText
                g1 <- expandTemplates g0
                an <- check g1
                interpreter g1 an
          case built of
            Left diags ->
              pure (Left (EmbedDecodeFailed ("failed to initialize emet peg-hs interpreter: " <> T.pack (show diags))))
            Right ip -> do
              cb <- mkParserCallback (runPegParser ip)
              setRc <- c_setParserCallback cb
              if setRc /= 0
                then pure (Left (EmbedDecodeFailed "golem_emet_set_parser_callback failed"))
                else pure (Right ())

runPegParser :: Interpreter -> ParserCallback
runPegParser ip srcPtr srcLen outPtr outLen = do
  srcBytes <-
    if srcPtr == nullPtr || srcLen == 0
      then pure BS.empty
      else do
        packed <- unsafePackCStringLen (castPtr srcPtr, fromIntegral srcLen)
        evaluate (BS.copy packed)
  let (code, cborBytes) = parseCborCst (interpretRecover ip Nothing) (interpreterKindName ip) srcBytes
  unsafeUseAsCStringLen cborBytes $ \(ptr, len) -> do
    buf <- mallocBytes len
    copyBytes buf (castPtr ptr) len
    poke outPtr buf
    poke outLen (fromIntegral len)
  pure (fromIntegral code)

-- | Load an entry module and its import closure into an isolated emet project.
loadEntry :: FilePath -> Map FilePath Text -> IO (Either EmbedError EmbedEntry)
loadEntry entryPath closureSources = do
  reg <- ensureParserCallback
  case reg of
    Left err -> pure (Left err)
    Right () -> do
      engine <- c_engineNew
      loadEntryWithEngine entryPath closureSources engine

loadEntryWithEngine :: FilePath -> Map FilePath Text -> Ptr EmetEngine -> IO (Either EmbedError EmbedEntry)
loadEntryWithEngine entryPath closureSources engine =
  if engine == nullPtr
    then pure (Left (EmbedDecodeFailed "failed to allocate EmetEngine"))
    else do
      effCb <- mkHostEffectCallback defaultHostEffectHandler
      modCb <- mkHostModuleCallback defaultHostModuleHandler
      _ <- c_setHostCallback engine effCb
      (regRc, regBytes) <- withCborBytes hostModuleSpecTerm $ \ptr len ->
        callOutBytes (c_registerHostModule engine ptr len modCb)
      if regRc /= 0
        then do
          c_engineFree engine
          freeHaskellFunPtr effCb
          freeHaskellFunPtr modCb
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
          if loadRc /= 0 || prog == nullPtr
            then do
              c_engineFree engine
              freeHaskellFunPtr effCb
              freeHaskellFunPtr modCb
              let origByFile = Map.mapKeys T.pack closureSources
                  relocate d = case Map.lookup (edFile d) origByFile of
                    Just orig -> relocateDiagnostic orig d
                    Nothing -> d
              pure (Left (EmbedLoadFailed (map relocate (extractDiagnostics diagBytes))))
            else do
              exports <- queryEntryExports engine (T.pack entryPath) allFiles
              pure (Right (EmbedEntry engine prog effCb modCb exports))

prepareUserFile :: Ptr EmetEngine -> (FilePath, Text) -> IO (Text, Text)
prepareUserFile engine (path, src) = do
  let pathT = T.pack path
      queryTerm =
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

-- | Resolve the Golem export kind and public name from annotations or return type (root ADR 0730 I1).
resolveExportKind :: EmbedExport -> Either EmbedError (Maybe ResolvedExport)
resolveExportKind ex = do
  let kindAnns = filter (\a -> eaName a `elem` ["inline", "block", "filter"]) (exAnnotations ex)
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
        other -> Left (boundaryError "G03401" ("unknown export annotation: @" <> other) (exDeclarationLine ex))
      pubName <- case eaArgs ann of
        [] -> Right (exName ex)
        [EmbedAnnotationArg Nothing (TString alias)]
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

    parseParamName (EmbedAnnotationArg Nothing (TString s)) | not (T.null s) = Right s
    parseParamName _ = Left (boundaryError "G03401" ("invalid @params annotation on " <> exName ex) (exDeclarationLine ex))

    parseDefaults anns =
      concat
        <$> mapM parseDefaultAnn (filter (\a -> eaName a `elem` ["defaults", "default"]) anns)

    parseDefaultAnn ann = mapM parseDefaultArg (eaArgs ann)

    parseDefaultArg (EmbedAnnotationArg (Just k) valTerm) = do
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
callEntryNamed entry fnName posArgs namedArgs = do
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
      Right resolvedArgs -> callEntry entry (exName ex) resolvedArgs

queryEntryExports :: Ptr EmetEngine -> Text -> Map Text Text -> IO [EmbedExport]
queryEntryExports engine entryKey allFiles = do
  let reqTerm =
        TMap
          [ (TString "kind", TString "exports"),
            (TString "file", TString entryKey),
            (TString "files", TMap [(TString k, TString v) | (k, v) <- Map.toList allFiles])
          ]
  (rc, respBytes) <- withCborBytes reqTerm $ \ptr len ->
    callOutBytes (c_ideQueryCbor engine ptr len)
  if rc /= 0
    then pure []
    else pure (parseExportsResponse respBytes)

parseExportsResponse :: ByteString -> [EmbedExport]
parseExportsResponse bs = case decodeTermFromBytes bs of
  Right rootTerm
    | Just res <- lookupField "result" rootTerm,
      Just (TList items) <- lookupField "exports" res ->
        mapMaybe parseExport items
  _ -> []
  where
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
      pure (EmbedAnnotationArg key val)

    parseTypeStruct term = case lookupString "kind" term of
      Just "unit" -> TyUnit
      Just "con" ->
        let name = fromMaybe "" (lookupString "name" term)
            args = case lookupField "args" term of
              Just (TList xs) -> map parseTypeStruct xs
              _ -> []
         in TyCon name args
      Just "qual_con" ->
        let modPath = case lookupField "module" term of
              Just (TList xs) -> [s | TString s <- xs]
              _ -> []
            name = fromMaybe "" (lookupString "name" term)
            args = case lookupField "args" term of
              Just (TList xs) -> map parseTypeStruct xs
              _ -> []
         in TyQualCon modPath name args
      Just "list" ->
        let elemTy = maybe (TyOther "unknown") parseTypeStruct (lookupField "elem" term)
         in TyList elemTy
      Just "tuple" ->
        let elems = case lookupField "elems" term of
              Just (TList xs) -> map parseTypeStruct xs
              _ -> []
         in TyTuple elems
      Just other -> TyOther other
      Nothing -> TyOther "unknown"

-- | Call an exported function in the loaded entry module.
callEntry :: EmbedEntry -> Text -> [EmbedArg] -> IO (Either EmbedError EmbedValue)
callEntry entry fnName args = do
  let reqTerm =
        TMap
          [ (TString "fn", TString fnName),
            (TString "args", TList (map argToTerm args))
          ]
  (rc, respBytes) <- withCborBytes reqTerm $ \ptr len ->
    callOutBytes (c_callCbor (eeProgram entry) ptr len)
  case decodeTermFromBytes respBytes of
    Left err -> pure (Left (EmbedDecodeFailed err))
    Right term ->
      if rc /= 0
        then
          let errMsg = fromMaybe "call failed" (lookupString "error" term)
              diags = extractDiagnosticsFromTerm term
           in pure (Left (EmbedCallFailed errMsg diags))
        else case lookupField "value" term of
          Nothing -> pure (Left (EmbedDecodeFailed "missing `value` field in call response"))
          Just valTerm -> pure (decodeEmbedValue valTerm)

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
closeEntry entry = do
  c_programFree (eeProgram entry)
  c_engineFree (eeEngine entry)
  freeHaskellFunPtr (eeEffectCb entry)
  freeHaskellFunPtr (eeModuleCb entry)

defaultHostEffectHandler :: HostEffectCallback
defaultHostEffectHandler effPtr effLen opPtr opLen _ _ outPtr outLen = do
  eff <- peekUtf8 effPtr effLen
  op <- peekUtf8 opPtr opLen
  let reply = case (eff, op) of
        ("GolemSetting", "writingMode") -> TString "Horizontal"
        ("GolemSetting", "verticalNumbers") -> TString "Auto"
        _ -> TString ""
  writeCallbackCbor reply outPtr outLen
  pure 0

defaultHostModuleHandler :: HostModuleCallback
defaultHostModuleHandler _ _ _ _ _ _ outPtr outLen = do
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
                    [TMap [(TString "op", TString "call"), (TString "args", TList [TString "String"]), (TString "ret", TString "String")]]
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
            TMap [(TString "name", TString "GolemInline"), (TString "ops", TList [])],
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

decodeEmbedValue :: Term -> Either EmbedError EmbedValue
decodeEmbedValue = \case
  TList xs
    | not (null xs),
      all isGolemInlineTerm xs -> do
        rs <- mapM termToResult xs
        case decodeInlines emptyCarried (mkSpan (FileId 0) 0 0) (RList rs) of
          Left err -> Left (EmbedDecodeFailed err)
          Right ins -> Right (ValInlines ins)
    | not (null xs),
      all isGolemBlockTerm xs -> do
        rs <- mapM termToResult xs
        case decodeBlocks emptyCarried (mkSpan (FileId 0) 0 0) (RList rs) of
          Left err -> Left (EmbedDecodeFailed err)
          Right bs -> Right (ValBlocks bs)
    | otherwise -> ValList <$> mapM decodeEmbedValue xs
  TMap [(TString "$data", obj)]
    | isGolemInlineObj obj -> do
        r <- dataObjToResult obj
        case decodeInlines emptyCarried (mkSpan (FileId 0) 0 0) (RList [r]) of
          Left err -> Left (EmbedDecodeFailed err)
          Right ins -> Right (ValInlines ins)
    | isGolemBlockObj obj -> do
        r <- dataObjToResult obj
        case decodeBlocks emptyCarried (mkSpan (FileId 0) 0 0) (RList [r]) of
          Left err -> Left (EmbedDecodeFailed err)
          Right bs -> Right (ValBlocks bs)
    | otherwise ->
        let tName = fromMaybe "" (lookupString "type" obj)
            mName = lookupString "module" obj
         in Left (EmbedUnconvertibleData tName mName)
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
  TMap [(TString "$tuple", TList xs)] -> ValTuple <$> mapM decodeEmbedValue xs
  other -> Left (EmbedDecodeFailed ("unsupported CBOR value: " <> T.pack (show other)))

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

termToResult :: Term -> Either EmbedError Result
termToResult = \case
  TNull -> Right (RPrim VNil)
  TBool b -> Right (RPrim (VBool b))
  TInt i -> Right (RPrim (VInt (fromIntegral i)))
  TInteger i -> Right (RPrim (VInt i))
  TString s -> Right (RPrim (VString s))
  TList xs -> RList <$> mapM termToResult xs
  TMap [(TString "$nat", TString s)] -> case readMaybe (T.unpack s) of
    Just n -> Right (RPrim (VNat n))
    Nothing -> Left (EmbedDecodeFailed ("invalid $nat: " <> s))
  TMap [(TString "$int", TString s)] -> case readMaybe (T.unpack s) of
    Just i -> Right (RPrim (VInt i))
    Nothing -> Left (EmbedDecodeFailed ("invalid $int: " <> s))
  TMap [(TString "$rat", TString s)] -> case parseRationalText s of
    Just r -> Right (RPrim (VRat r))
    Nothing -> Left (EmbedDecodeFailed ("invalid $rat: " <> s))
  TMap [(TString "$char", TString s)] -> case T.uncons s of
    Just (c, rest) | T.null rest -> Right (RChar c)
    _ -> Left (EmbedDecodeFailed ("invalid $char: " <> s))
  TMap [(TString "$symbol", TString s)] -> Right (RPrim (VSymbol s))
  TMap [(TString "$tuple", TList xs)] -> RTuple <$> mapM termToResult xs
  TMap [(TString "$data", obj)] -> dataObjToResult obj
  other -> Left (EmbedDecodeFailed ("cannot convert CBOR value to Result: " <> T.pack (show other)))

dataObjToResult :: Term -> Either EmbedError Result
dataObjToResult obj =
  let tName = fromMaybe "" (lookupString "type" obj)
      ctor = fromMaybe "" (lookupString "ctor" obj)
      modName = lookupString "module" obj
      isAllowedModule =
        modName == Just "golem::types"
          || ctor `elem` ["Nothing", "Just"]
   in if not isAllowedModule
        then Left (EmbedUnconvertibleData tName modName)
        else case lookupField "fields" obj of
          Just (TList fs) -> RCon ctor <$> mapM termToResult fs
          _ -> Left (EmbedDecodeFailed ("missing fields in $data: " <> ctor))

parseRationalText :: Text -> Maybe Rational
parseRationalText s = case T.splitOn "/" s of
  [a] -> (% 1) <$> readMaybe (T.unpack a)
  [a, b] -> do
    num <- readMaybe (T.unpack a)
    den <- readMaybe (T.unpack b)
    if den == 0 then Nothing else Just (num % den)
  _ -> Nothing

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
