{- | Compile an Emet inline command (@String -> Inlines@) to a Golem Wasm plugin (root ADR 0557).

Uses 'Golem.Emet.Embed' (@tett23/emet@'s parser, typechecker, and @emet_compile_cbor@)
to produce a pure zero-import Wasm module, then wraps it with the Golem plugin ABI
(@golem_abi_version@, @golem_alloc@, @golem_dealloc@, @golem_describe@, @golem_invoke@).
-}
module Golem.Emet.Wasm
  ( compileEmetToWasm,
  )
where

import Codec.CBOR.Term (Term (..), encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Exception (bracket)
import Control.Monad (zipWithM_)
import Control.Monad.Writer.Strict (Writer, execWriter, tell)
import Data.Bifunctor (first)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (Builder)
import Data.ByteString.Builder qualified as BB
import Data.ByteString.Lazy qualified as BL
import Data.Int (Int32, Int64)
import Data.List (elemIndex, find)
import Data.Map.Strict (Map)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32, Word8)
import Golem.Emet.Embed
  ( CompiledArtifact (..),
    CompiledCtor (..),
    EmbedDiagnostic (..),
    EmbedEntry,
    EmbedError (..),
    EmbedExport (..),
    EmbedExportKind (..),
    EmbedTypeStruct (..),
    ResolvedExport (..),
    closeEntry,
    compileEntry,
    entryExports,
    loadEntry,
    resolveExportKind,
  )
import Golem.Syntax (Diagnostic (diagMessage))

golemAbiVersion :: Int32
golemAbiVersion = 9

mimoidTagString :: Int32
mimoidTagString = 0x53545200

-- | Compile an Emet entry module and its import closure into a Golem Wasm plugin.
compileEmetToWasm ::
  FilePath ->
  Map FilePath Text ->
  IO (Either [EmbedDiagnostic] (Text, ByteString))
compileEmetToWasm entryPath closureSources = do
  loaded <- loadEntry entryPath closureSources
  case loaded of
    Left err -> pure (Left (embedErrorDiags err))
    Right entry -> bracket (pure entry) closeEntry compileLoaded
  where
    embedErrorDiags = \case
      EmbedLoadFailed ds -> ds
      EmbedCallFailed msg [] -> [EmbedDiagnostic "G03403" "Error" msg (T.pack entryPath) 1 1]
      EmbedCallFailed _ ds -> ds
      EmbedUnconvertibleData tName _ -> [EmbedDiagnostic "G03403" "Error" ("unsupported data type: " <> tName) (T.pack entryPath) 1 1]
      EmbedDecodeFailed msg -> [EmbedDiagnostic "G03403" "Error" msg (T.pack entryPath) 1 1]
      EmbedRefused d -> [EmbedDiagnostic "G03403" "Error" (diagMessage d) (T.pack entryPath) 1 1]

    compileLoaded :: EmbedEntry -> IO (Either [EmbedDiagnostic] (Text, ByteString))
    compileLoaded entry = case validateSingleInlineExport (entryExports entry) of
      Left diags -> pure (Left diags)
      Right res -> do
        compiled <- compileEntry entry (reSourceName res)
        case compiled of
          Left err -> pure (Left (embedErrorDiags err))
          Right art ->
            case wrapGolemPluginAbi (rePublicName res) (reSourceName res) art of
              Left msg -> pure (Left [EmbedDiagnostic "G03403" "Error" msg (T.pack entryPath) (exDeclarationLine (reExport res)) 1])
              Right wasmBytes -> pure (Right (rePublicName res, wasmBytes))

    validateSingleInlineExport :: [EmbedExport] -> Either [EmbedDiagnostic] ResolvedExport
    validateSingleInlineExport = \case
      [] ->
        Left [EmbedDiagnostic "G03403" "Error" "公開するインラインコマンドが一つもありません" (T.pack entryPath) 1 1]
      (_ : second : _) ->
        Left
          [ EmbedDiagnostic
              "G03403"
              "Error"
              ("公開できるインラインコマンドは一つだけです: " <> exName second)
              (T.pack entryPath)
              (exDeclarationLine second)
              1
          ]
      [ex] -> case resolveExportKind ex of
        Left err -> Left (embedErrorDiags err)
        Right Nothing ->
          Left
            [ EmbedDiagnostic
                "G03403"
                "Error"
                ("公開コマンドの型は String -> Inlines である必要があります: " <> exName ex)
                (T.pack entryPath)
                (exDeclarationLine ex)
                1
            ]
        Right (Just res)
          | reKind res /= ExportInline ->
              Left
                [ EmbedDiagnostic
                    "G03403"
                    "Error"
                    ("インラインコマンドのみコンパイルできます: " <> exName ex)
                    (T.pack entryPath)
                    (exDeclarationLine ex)
                    1
                ]
          | not (isStringToInlines ex) ->
              Left
                [ EmbedDiagnostic
                    "G03403"
                    "Error"
                    ("公開コマンドの型は String -> Inlines である必要があります: " <> exName ex)
                    (T.pack entryPath)
                    (exDeclarationLine ex)
                    1
                ]
          | otherwise -> Right res

isStringToInlines :: EmbedExport -> Bool
isStringToInlines ex =
  exArity ex == 1
    && case exParams ex of
      [p] -> isStringType p && isInlinesType (exReturnType ex)
      _ -> False
  where
    isStringType (TyCon "String" []) = True
    isStringType _ = False

    isInlinesType = \case
      TyCon "Inlines" [] -> True
      TyQualCon ["golem", "types"] "Inlines" [] -> True
      TyList inner -> isInlineType inner
      TyCon "List" [inner] -> isInlineType inner
      _ -> False

    isInlineType = \case
      TyCon "Inline" [] -> True
      TyQualCon ["golem", "types"] "Inline" [] -> True
      _ -> False

-- ------------------------------------------------------------------
-- Wasm binary rewriting to add Golem Plugin ABI exports
-- ------------------------------------------------------------------

data WasmFuncType = WasmFuncType ![Word8] ![Word8]
  deriving stock (Eq, Show)

data WasmExportEntry = WasmExportEntry !ByteString !Word8 !Word32
  deriving stock (Eq, Show)

data WasmSection = WasmSection !Word8 !ByteString

wrapGolemPluginAbi :: Text -> Text -> CompiledArtifact -> Either Text ByteString
wrapGolemPluginAbi publicName sourceName art = do
  let raw = caWasm art
  sections <- parseWasmSections raw
  checkZeroImports sections
  origTypes <- maybe (Left "missing Wasm type section") parseTypeSection (lookupSection 1 sections)
  origFuncs <- maybe (Left "missing Wasm function section") parseFuncSection (lookupSection 3 sections)
  origExports <- maybe (Left "missing Wasm export section") parseExportSection (lookupSection 7 sections)
  origCodes <- maybe (Left "missing Wasm code section") parseCodeSection (lookupSection 10 sections)

  allocIdx <- findFuncExport "__mimoid_alloc" origExports
  entryIdx <- findFuncExport (TE.encodeUtf8 sourceName) origExports
  checkNoConflictingGolemExports origExports

  let nilTag = findCtorTag (\c -> ccName c == "Nil" && ccArity c == 0) 0 (caCtors art)
      consTag = findCtorTag (\c -> ccName c == "Cons" && ccArity c == 2) 1 (caCtors art)
      textTag = findCtorTag (\c -> (ccName c == "Text" || "::Text" `T.isSuffixOf` ccName c) && ccArity c == 1) 0xffffffff (caCtors art)

  let (types1, tyAbi) = internFuncType (WasmFuncType [] [valI32]) origTypes
      (types2, tyDealloc) = internFuncType (WasmFuncType [valI32, valI32] []) types1
      (types3, tyDescribe) = internFuncType (WasmFuncType [] [valI64]) types2
      (types4, tyMemCopy) = internFuncType (WasmFuncType [valI32, valI32, valI32] []) types3
      (types5, tySkipCbor) = internFuncType (WasmFuncType [valI32, valI32] [valI32]) types4
      (types6, tyCborHdrLen) = internFuncType (WasmFuncType [valI32] [valI32]) types5
      (types7, tyWriteCborHdr) = internFuncType (WasmFuncType [valI32, valI32, valI32] [valI32]) types6
      (types8, tyReadCborHdr) = internFuncType (WasmFuncType [valI32, valI32, valI32] [valI64]) types7
      (types9, tyInvoke) = internFuncType (WasmFuncType [valI32, valI32] [valI64]) types8

  let baseIdx = fromIntegral (length origFuncs) :: Word32
      fnAbi = baseIdx
      fnDealloc = baseIdx + 1
      fnDescribe = baseIdx + 2
      fnMemCopy = baseIdx + 3
      fnSkipCbor = baseIdx + 4
      fnCborHdrLen = baseIdx + 5
      fnWriteCborHdr = baseIdx + 6
      fnReadCborHdr = baseIdx + 7
      fnInvoke = baseIdx + 8

      newFuncTypes =
        origFuncs
          <> [ tyAbi,
               tyDealloc,
               tyDescribe,
               tyMemCopy,
               tySkipCbor,
               tyCborHdrLen,
               tyWriteCborHdr,
               tyReadCborHdr,
               tyInvoke
             ]

      newExports =
        origExports
          <> [ WasmExportEntry "golem_abi_version" 0x00 fnAbi,
               WasmExportEntry "golem_alloc" 0x00 allocIdx,
               WasmExportEntry "golem_dealloc" 0x00 fnDealloc,
               WasmExportEntry "golem_describe" 0x00 fnDescribe,
               WasmExportEntry "golem_invoke" 0x00 fnInvoke
             ]

      describeCbor =
        toStrictByteString (encodeTerm (TMap [(TString "commands", TList [TString publicName])]))

      newCodes =
        origCodes
          <> [ bodyAbi,
               bodyDealloc,
               bodyDescribe allocIdx describeCbor,
               bodyMemCopy,
               bodySkipCbor fnSkipCbor,
               bodyCborHdrLen,
               bodyWriteCborHdr,
               bodyReadCborHdr,
               bodyInvoke allocIdx entryIdx fnMemCopy fnSkipCbor fnCborHdrLen fnWriteCborHdr fnReadCborHdr nilTag consTag textTag
             ]

  let replaced =
        map
          ( \s@(WasmSection sid _) -> case sid of
              1 -> WasmSection 1 (encodeTypeSection types9)
              3 -> WasmSection 3 (encodeFuncSection newFuncTypes)
              7 -> WasmSection 7 (encodeExportSection newExports)
              10 -> WasmSection 10 (encodeCodeSection newCodes)
              _ -> s
          )
          sections
  pure (encodeWasmModule replaced)

findCtorTag :: (CompiledCtor -> Bool) -> Word32 -> [CompiledCtor] -> Word32
findCtorTag p defVal ctors = maybe defVal ccTag (find p ctors)

checkZeroImports :: [WasmSection] -> Either Text ()
checkZeroImports sections = case lookupSection 2 sections of
  Nothing -> Right ()
  Just bs -> case runParse parseUleb bs of
    Right (0, _) -> Right ()
    Right _ -> Left "compiled Wasm module unexpectedly contains imports"
    Left err -> Left err

checkNoConflictingGolemExports :: [WasmExportEntry] -> Either Text ()
checkNoConflictingGolemExports exps =
  let reserved = ["golem_abi_version", "golem_alloc", "golem_dealloc", "golem_describe", "golem_invoke"]
   in case [n | WasmExportEntry n _ _ <- exps, n `elem` reserved] of
        [] -> Right ()
        (dup : _) -> Left ("Wasm module already exports " <> TE.decodeUtf8Lenient dup)

findFuncExport :: ByteString -> [WasmExportEntry] -> Either Text Word32
findFuncExport target exps =
  case [idx | WasmExportEntry name 0x00 idx <- exps, name == target] of
    (idx : _) -> Right idx
    [] -> Left ("missing Wasm function export: " <> TE.decodeUtf8Lenient target)

internFuncType :: WasmFuncType -> [WasmFuncType] -> ([WasmFuncType], Word32)
internFuncType ft ts = case elemIndex ft ts of
  Just idx -> (ts, fromIntegral idx)
  Nothing -> (ts <> [ft], fromIntegral (length ts))

-- ------------------------------------------------------------------
-- Wasm value types & bytecode builders
-- ------------------------------------------------------------------

valI32, valI64 :: Word8
valI32 = 0x7f
valI64 = 0x7e

bodyAbi :: ByteString
bodyAbi = buildFuncBody [] $ do
  opI32Const golemAbiVersion

bodyDealloc :: ByteString
bodyDealloc = buildFuncBody [] (pure ())

bodyDescribe :: Word32 -> ByteString -> ByteString
bodyDescribe allocIdx describeCbor =
  let len = BS.length describeCbor
      writeByte :: Word32 -> Word8 -> Emit
      writeByte i b =
        opLocalGet 0 >> opI32Const (fromIntegral b) >> opI32Store8 i
   in buildFuncBody [(1, valI32)] $ do
        opI32Const (fromIntegral len)
        opCall allocIdx
        opLocalSet 0
        zipWithM_ writeByte [0 ..] (BS.unpack describeCbor)
        opLocalGet 0
        opI64ExtendI32U
        opI64Const 32
        opI64Shl
        opI64Const (fromIntegral len)
        opI64Or

-- (dst: i32, src: i32, len: i32) -> ()
bodyMemCopy :: ByteString
bodyMemCopy =
  -- local 3 = i
  buildFuncBody [(1, valI32)] $ do
    opI32Const 0
    opLocalSet 3
    opBlockVoid $
      opLoopVoid $ do
        opLocalGet 3
        opLocalGet 2
        opI32GeU
        opBrIf 1
        opLocalGet 0
        opLocalGet 3
        opI32Add
        opLocalGet 1
        opLocalGet 3
        opI32Add
        opI32Load8U 0
        opI32Store8 0
        opLocalGet 3
        opI32Const 1
        opI32Add
        opLocalSet 3
        opBr 0

-- (pos: i32, end: i32) -> nextPos: i32
bodySkipCbor :: Word32 -> ByteString
bodySkipCbor fnSkipCbor =
  -- locals: 2=b, 3=major, 4=ai, 5=next, 6=cnt (i32), 7=val64 (i64)
  buildFuncBody [(5, valI32), (1, valI64)] $ do
    -- if pos >= end -> unreachable
    opLocalGet 0
    opLocalGet 1
    opI32GeU
    opIfVoid opUnreachable (pure ())

    opLocalGet 0
    opI32Load8U 0
    opLocalTee 2
    opI32Const 5
    opI32ShrU
    opLocalSet 3
    opLocalGet 2
    opI32Const 0x1f
    opI32And
    opLocalSet 4

    -- decode argument into local 7 (i64) and next into local 5 (i32)
    opLocalGet 4
    opI32Const 24
    opI32LtU
    opIfVoid
      (opLocalGet 4 >> opI64ExtendI32U >> opLocalSet 7 >> opLocalGet 0 >> opI32Const 1 >> opI32Add >> opLocalSet 5)
      ( opLocalGet 4
          >> opI32Const 24
          >> opI32Eq
          >> opIfVoid
            ( opLocalGet 0
                >> opI32Const 2
                >> opI32Add
                >> opLocalTee 5
                >> opLocalGet 1
                >> opI32GtU
                >> opIfVoid opUnreachable (pure ())
                >> opLocalGet 0
                >> opI32Load8U 1
                >> opI64ExtendI32U
                >> opLocalSet 7
            )
            ( opLocalGet 4
                >> opI32Const 25
                >> opI32Eq
                >> opIfVoid
                  ( opLocalGet 0
                      >> opI32Const 3
                      >> opI32Add
                      >> opLocalTee 5
                      >> opLocalGet 1
                      >> opI32GtU
                      >> opIfVoid opUnreachable (pure ())
                      >> readBe16Expr (opLocalGet 0) 1
                      >> opI64ExtendI32U
                      >> opLocalSet 7
                  )
                  ( opLocalGet 4
                      >> opI32Const 26
                      >> opI32Eq
                      >> opIfVoid
                        ( opLocalGet 0
                            >> opI32Const 5
                            >> opI32Add
                            >> opLocalTee 5
                            >> opLocalGet 1
                            >> opI32GtU
                            >> opIfVoid opUnreachable (pure ())
                            >> readBe32Expr (opLocalGet 0) 1
                            >> opI64ExtendI32U
                            >> opLocalSet 7
                        )
                        ( opLocalGet 4
                            >> opI32Const 27
                            >> opI32Eq
                            >> opIfVoid
                              ( opLocalGet 0
                                  >> opI32Const 9
                                  >> opI32Add
                                  >> opLocalTee 5
                                  >> opLocalGet 1
                                  >> opI32GtU
                                  >> opIfVoid opUnreachable (pure ())
                                  >> readBe64Expr (opLocalGet 0) 1
                                  >> opLocalSet 7
                              )
                              opUnreachable
                        )
                  )
            )
      )

    opLocalGet 5
    opLocalGet 1
    opI32GtU
    opIfVoid opUnreachable (pure ())

    -- major 0, 1, 7 -> return next
    opLocalGet 3
    opI32Const 2
    opI32LtU
    opLocalGet 3
    opI32Const 7
    opI32Eq
    opI32Or
    opIfVoid (opLocalGet 5 >> opReturn) (pure ())

    -- major 2, 3 (bstr / tstr) -> next + i32(val64)
    opLocalGet 3
    opI32Const 2
    opI32Eq
    opLocalGet 3
    opI32Const 3
    opI32Eq
    opI32Or
    opIfVoid
      ( opLocalGet 7
          >> opI64Const 0x7fffffff
          >> opI64GtU
          >> opIfVoid opUnreachable (pure ())
          >> opLocalGet 5
          >> opLocalGet 7
          >> opI32WrapI64
          >> opI32Add
          >> opLocalTee 5
          >> opLocalGet 1
          >> opI32GtU
          >> opIfVoid opUnreachable (pure ())
          >> opLocalGet 5
          >> opReturn
      )
      (pure ())

    -- major 6 (tag) -> skip(next, end)
    opLocalGet 3
    opI32Const 6
    opI32Eq
    opIfVoid (opLocalGet 5 >> opLocalGet 1 >> opCall fnSkipCbor >> opReturn) (pure ())

    -- major 4 (array): cnt = i32(val64); major 5 (map): cnt = i32(val64) * 2
    opLocalGet 7
    opI64Const 0x3fffffff
    opI64GtU
    opIfVoid opUnreachable (pure ())

    opLocalGet 7
    opI32WrapI64
    opLocalSet 6
    opLocalGet 3
    opI32Const 5
    opI32Eq
    opIfVoid (opLocalGet 6 >> opI32Const 2 >> opI32Mul >> opLocalSet 6) (pure ())

    opBlockVoid $
      opLoopVoid $ do
        opLocalGet 6
        opI32Eqz
        opBrIf 1
        opLocalGet 5
        opLocalGet 1
        opCall fnSkipCbor
        opLocalSet 5
        opLocalGet 6
        opI32Const 1
        opI32Sub
        opLocalSet 6
        opBr 0
    opLocalGet 5

-- (len: i32) -> hdrLen: i32
bodyCborHdrLen :: ByteString
bodyCborHdrLen = buildFuncBody [] $ do
  opLocalGet 0
  opI32Const 24
  opI32LtU
  opIfVoid (opI32Const 1 >> opReturn) (pure ())
  opLocalGet 0
  opI32Const 256
  opI32LtU
  opIfVoid (opI32Const 2 >> opReturn) (pure ())
  opLocalGet 0
  opI32Const 65536
  opI32LtU
  opIfVoid (opI32Const 3 >> opReturn) (pure ())
  opI32Const 5

-- (dst: i32, majorShifted: i32, len: i32) -> nextDst: i32
bodyWriteCborHdr :: ByteString
bodyWriteCborHdr = buildFuncBody [] $ do
  opLocalGet 2
  opI32Const 24
  opI32LtU
  opIfVoid
    (opLocalGet 0 >> opLocalGet 1 >> opLocalGet 2 >> opI32Or >> opI32Store8 0 >> opLocalGet 0 >> opI32Const 1 >> opI32Add >> opReturn)
    (pure ())
  opLocalGet 2
  opI32Const 256
  opI32LtU
  opIfVoid
    ( opLocalGet 0
        >> opLocalGet 1
        >> opI32Const 24
        >> opI32Or
        >> opI32Store8 0
        >> opLocalGet 0
        >> opLocalGet 2
        >> opI32Store8 1
        >> opLocalGet 0
        >> opI32Const 2
        >> opI32Add
        >> opReturn
    )
    (pure ())
  opLocalGet 2
  opI32Const 65536
  opI32LtU
  opIfVoid
    ( opLocalGet 0
        >> opLocalGet 1
        >> opI32Const 25
        >> opI32Or
        >> opI32Store8 0
        >> opLocalGet 0
        >> opLocalGet 2
        >> opI32Const 8
        >> opI32ShrU
        >> opI32Store8 1
        >> opLocalGet 0
        >> opLocalGet 2
        >> opI32Const 0xff
        >> opI32And
        >> opI32Store8 2
        >> opLocalGet 0
        >> opI32Const 3
        >> opI32Add
        >> opReturn
    )
    (pure ())
  opLocalGet 0 >> opLocalGet 1 >> opI32Const 26 >> opI32Or >> opI32Store8 0
  opLocalGet 0 >> opLocalGet 2 >> opI32Const 24 >> opI32ShrU >> opI32Store8 1
  opLocalGet 0 >> opLocalGet 2 >> opI32Const 16 >> opI32ShrU >> opI32Const 0xff >> opI32And >> opI32Store8 2
  opLocalGet 0 >> opLocalGet 2 >> opI32Const 8 >> opI32ShrU >> opI32Const 0xff >> opI32And >> opI32Store8 3
  opLocalGet 0 >> opLocalGet 2 >> opI32Const 0xff >> opI32And >> opI32Store8 4
  opLocalGet 0 >> opI32Const 5 >> opI32Add

-- (pos: i32, end: i32, expectedMajor: i32) -> ((nextPos << 32) | val32): i64
bodyReadCborHdr :: ByteString
bodyReadCborHdr =
  -- locals: 3=b, 4=ai, 5=next, 6=val
  buildFuncBody [(4, valI32)] $ do
    opLocalGet 0
    opLocalGet 1
    opI32GeU
    opIfVoid opUnreachable (pure ())

    opLocalGet 0
    opI32Load8U 0
    opLocalTee 3
    opI32Const 5
    opI32ShrU
    opLocalGet 2
    opI32Ne
    opIfVoid opUnreachable (pure ())

    opLocalGet 3
    opI32Const 0x1f
    opI32And
    opLocalSet 4

    opLocalGet 4
    opI32Const 24
    opI32LtU
    opIfVoid
      (opLocalGet 4 >> opLocalSet 6 >> opLocalGet 0 >> opI32Const 1 >> opI32Add >> opLocalSet 5)
      ( opLocalGet 4
          >> opI32Const 24
          >> opI32Eq
          >> opIfVoid
            ( opLocalGet 0
                >> opI32Const 2
                >> opI32Add
                >> opLocalTee 5
                >> opLocalGet 1
                >> opI32GtU
                >> opIfVoid opUnreachable (pure ())
                >> opLocalGet 0
                >> opI32Load8U 1
                >> opLocalSet 6
            )
            ( opLocalGet 4
                >> opI32Const 25
                >> opI32Eq
                >> opIfVoid
                  ( opLocalGet 0
                      >> opI32Const 3
                      >> opI32Add
                      >> opLocalTee 5
                      >> opLocalGet 1
                      >> opI32GtU
                      >> opIfVoid opUnreachable (pure ())
                      >> readBe16Expr (opLocalGet 0) 1
                      >> opLocalSet 6
                  )
                  ( opLocalGet 4
                      >> opI32Const 26
                      >> opI32Eq
                      >> opIfVoid
                        ( opLocalGet 0
                            >> opI32Const 5
                            >> opI32Add
                            >> opLocalTee 5
                            >> opLocalGet 1
                            >> opI32GtU
                            >> opIfVoid opUnreachable (pure ())
                            >> readBe32Expr (opLocalGet 0) 1
                            >> opLocalSet 6
                        )
                        opUnreachable
                  )
            )
      )

    opLocalGet 5
    opLocalGet 1
    opI32GtU
    opIfVoid opUnreachable (pure ())

    opLocalGet 5
    opI64ExtendI32U
    opI64Const 32
    opI64Shl
    opLocalGet 6
    opI64ExtendI32U
    opI64Or

bodyInvoke ::
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  Word32 ->
  ByteString
bodyInvoke allocIdx entryIdx fnMemCopy fnSkipCbor fnCborHdrLen fnWriteCborHdr fnReadCborHdr nilTag consTag textTag =
  -- locals:
  -- 2=end, 3=pos, 4=argPtr, 5=argLen, 6=spanPtr, 7=spanLen,
  -- 8=sIn, 9=cur, 10=count, 11=itemsBytes, 12=head, 13=strObj, 14=slen,
  -- 15=outPtr, 16=w (all i32), 17=hdr64, 18=resList (i64)
  buildFuncBody [(15, valI32), (2, valI64)] $ do
    -- end = inPtr + inLen
    opLocalGet 0
    opLocalGet 1
    opI32Add
    opLocalSet 2

    -- root array [0, name, args, slots, span, context, data] (len 7)
    opLocalGet 0
    opLocalGet 2
    opI32Const 4
    opCall fnReadCborHdr
    opLocalTee 17
    opI32WrapI64
    opI32Const 7
    opI32Ne
    opIfVoid opUnreachable (pure ())
    opLocalGet 17
    opI64Const 32
    opI64ShrU
    opI32WrapI64
    opLocalSet 3

    -- skip elem 0 (0) and elem 1 (name)
    opLocalGet 3
    opLocalGet 2
    opCall fnSkipCbor
    opLocalGet 2
    opCall fnSkipCbor
    opLocalSet 3

    -- elem 2: args (array of length 1)
    opLocalGet 3
    opLocalGet 2
    opI32Const 4
    opCall fnReadCborHdr
    opLocalTee 17
    opI32WrapI64
    opI32Const 1
    opI32Ne
    opIfVoid opUnreachable (pure ())
    opLocalGet 17
    opI64Const 32
    opI64ShrU
    opI32WrapI64
    opLocalSet 3

    -- args[0]: [0, str] (array of length 2)
    opLocalGet 3
    opLocalGet 2
    opI32Const 4
    opCall fnReadCborHdr
    opLocalTee 17
    opI32WrapI64
    opI32Const 2
    opI32Ne
    opIfVoid opUnreachable (pure ())
    opLocalGet 17
    opI64Const 32
    opI64ShrU
    opI32WrapI64
    opLocalSet 3

    -- args[0][0] == 0 (positional)
    opLocalGet 3
    opLocalGet 2
    opI32Const 0
    opCall fnReadCborHdr
    opLocalTee 17
    opI32WrapI64
    opI32Const 0
    opI32Ne
    opIfVoid opUnreachable (pure ())
    opLocalGet 17
    opI64Const 32
    opI64ShrU
    opI32WrapI64
    opLocalSet 3

    -- args[0][1]: text string (major 3)
    opLocalGet 3
    opLocalGet 2
    opI32Const 3
    opCall fnReadCborHdr
    opLocalTee 17
    opI32WrapI64
    opLocalSet 5 -- argLen
    opLocalGet 17
    opI64Const 32
    opI64ShrU
    opI32WrapI64
    opLocalTee 4 -- argPtr
    opLocalGet 5
    opI32Add
    opLocalSet 3

    -- elem 3: slots (skip)
    opLocalGet 3
    opLocalGet 2
    opCall fnSkipCbor
    opLocalSet 6 -- spanPtr

    -- elem 4: span (record raw CBOR slice)
    opLocalGet 6
    opLocalGet 2
    opCall fnSkipCbor
    opLocalGet 6
    opI32Sub
    opLocalSet 7 -- spanLen

    -- allocate mimoid String object: 16 + ((argLen + 7) & ~7)
    opI32Const 16
    opLocalGet 5
    opI32Const 7
    opI32Add
    opI32Const (-8)
    opI32And
    opI32Add
    opCall allocIdx
    opLocalTee 8 -- sIn
    opI32Const 1
    opI32Store 0
    opLocalGet 8
    opI32Const mimoidTagString
    opI32Store 4
    opLocalGet 8
    opLocalGet 5
    opI32Store 8
    opLocalGet 8
    opI32Const 0
    opI32Store 12

    opLocalGet 8
    opI32Const 16
    opI32Add
    opLocalGet 4
    opLocalGet 5
    opCall fnMemCopy

    -- call entry function
    opLocalGet 8
    opI64ExtendI32U
    opCall entryIdx
    opLocalSet 18 -- resList

    -- Pass 1: count items and total CBOR bytes
    opLocalGet 18
    opI32WrapI64
    opLocalSet 9 -- cur
    opI32Const 0
    opLocalSet 10 -- count
    opI32Const 0
    opLocalSet 11 -- itemsBytes
    opBlockVoid $
      opLoopVoid $ do
        opLocalGet 9
        opI32Load 4 -- tag
        opI32Const (fromIntegral nilTag)
        opI32Eq
        opBrIf 1

        opLocalGet 9
        opI32Load 4
        opI32Const (fromIntegral consTag)
        opI32Ne
        opIfVoid opUnreachable (pure ())

        opLocalGet 9
        opI64Load 16
        opI32WrapI64
        opLocalTee 12 -- head
        opI32Load 4
        opI32Const (fromIntegral textTag)
        opI32Ne
        opIfVoid opUnreachable (pure ())

        opLocalGet 12
        opI64Load 16
        opI32WrapI64
        opLocalTee 13 -- strObj
        opI32Load 4
        opI32Const mimoidTagString
        opI32Ne
        opIfVoid opUnreachable (pure ())

        opLocalGet 13
        opI32Load 8
        opLocalTee 14 -- slen
        opCall fnCborHdrLen
        opLocalGet 14
        opI32Add
        opLocalGet 7 -- spanLen
        opI32Add
        opI32Const 2 -- 0x83, 0x00
        opI32Add
        opLocalGet 11
        opI32Add
        opLocalSet 11

        opLocalGet 10
        opI32Const 1
        opI32Add
        opLocalSet 10

        opLocalGet 9
        opI64Load 24
        opI32WrapI64
        opLocalSet 9
        opBr 0

    -- totalLen = 1 + hdrLen(count) + itemsBytes + 1
    opI32Const 2
    opLocalGet 10
    opCall fnCborHdrLen
    opI32Add
    opLocalGet 11
    opI32Add
    opLocalTee 11 -- totalLen
    opCall allocIdx
    opLocalTee 15 -- outPtr
    opI32Const 0x82
    opI32Store8 0

    opLocalGet 15
    opI32Const 1
    opI32Add
    opI32Const 0x80 -- major 4 (array)
    opLocalGet 10
    opCall fnWriteCborHdr
    opLocalSet 16 -- w

    -- Pass 2: encode each Inline.Text
    opLocalGet 18
    opI32WrapI64
    opLocalSet 9 -- cur
    opBlockVoid $
      opLoopVoid $ do
        opLocalGet 9
        opI32Load 4
        opI32Const (fromIntegral nilTag)
        opI32Eq
        opBrIf 1

        opLocalGet 9
        opI64Load 16
        opI32WrapI64
        opI64Load 16
        opI32WrapI64
        opLocalTee 13 -- strObj
        opI32Load 8
        opLocalSet 14 -- slen
        opLocalGet 16
        opI32Const 0x83
        opI32Store8 0
        opLocalGet 16
        opI32Const 0x00
        opI32Store8 1
        opLocalGet 16
        opI32Const 2
        opI32Add
        opLocalTee 16
        opLocalGet 6 -- spanPtr
        opLocalGet 7 -- spanLen
        opCall fnMemCopy
        opLocalGet 16
        opLocalGet 7
        opI32Add
        opI32Const 0x60 -- major 3 (tstr)
        opLocalGet 14
        opCall fnWriteCborHdr
        opLocalTee 16
        opLocalGet 13
        opI32Const 16
        opI32Add
        opLocalGet 14
        opCall fnMemCopy
        opLocalGet 16
        opLocalGet 14
        opI32Add
        opLocalSet 16

        opLocalGet 9
        opI64Load 24
        opI32WrapI64
        opLocalSet 9
        opBr 0

    -- trailing empty diagnostics array []
    opLocalGet 16
    opI32Const 0x80
    opI32Store8 0

    -- return (outPtr << 32) | totalLen
    opLocalGet 15
    opI64ExtendI32U
    opI64Const 32
    opI64Shl
    opLocalGet 11
    opI64ExtendI32U
    opI64Or

type Emit = Writer Builder ()

readBe16Expr :: Emit -> Word32 -> Emit
readBe16Expr base off = do
  base >> opI32Load8U off >> opI32Const 8 >> opI32Shl
  base >> opI32Load8U (off + 1) >> opI32Or

readBe32Expr :: Emit -> Word32 -> Emit
readBe32Expr base off = do
  base >> opI32Load8U off >> opI32Const 24 >> opI32Shl
  base >> opI32Load8U (off + 1) >> opI32Const 16 >> opI32Shl >> opI32Or
  base >> opI32Load8U (off + 2) >> opI32Const 8 >> opI32Shl >> opI32Or
  base >> opI32Load8U (off + 3) >> opI32Or

readBe64Expr :: Emit -> Word32 -> Emit
readBe64Expr base off = do
  readBe32Expr base off >> opI64ExtendI32U >> opI64Const 32 >> opI64Shl
  readBe32Expr base (off + 4) >> opI64ExtendI32U >> opI64Or

buildFuncBody :: [(Word32, Word8)] -> Emit -> ByteString
buildFuncBody locals expr =
  BL.toStrict
    $ BB.toLazyByteString
    $ putUleb (fromIntegral (length locals))
      <> foldMap (\(cnt, vt) -> putUleb cnt <> BB.word8 vt) locals
      <> execWriter expr
      <> BB.word8 0x0b

opUnreachable, opReturn :: Emit
opUnreachable = tell (BB.word8 0x00)
opReturn = tell (BB.word8 0x0f)

opBlockVoid, opLoopVoid :: Emit -> Emit
opBlockVoid inner = tell (BB.word8 0x02 <> BB.word8 0x40 <> execWriter inner <> BB.word8 0x0b)
opLoopVoid inner = tell (BB.word8 0x03 <> BB.word8 0x40 <> execWriter inner <> BB.word8 0x0b)

opIfVoid :: Emit -> Emit -> Emit
opIfVoid t f = tell (BB.word8 0x04 <> BB.word8 0x40 <> execWriter t <> BB.word8 0x05 <> execWriter f <> BB.word8 0x0b)

opBr, opBrIf, opCall, opLocalGet, opLocalSet, opLocalTee :: Word32 -> Emit
opBr d = tell (BB.word8 0x0c <> putUleb d)
opBrIf d = tell (BB.word8 0x0d <> putUleb d)
opCall idx = tell (BB.word8 0x10 <> putUleb idx)
opLocalGet idx = tell (BB.word8 0x20 <> putUleb idx)
opLocalSet idx = tell (BB.word8 0x21 <> putUleb idx)
opLocalTee idx = tell (BB.word8 0x22 <> putUleb idx)

opI32Load, opI64Load, opI32Load8U, opI32Store, opI32Store8 :: Word32 -> Emit
opI32Load off = tell (BB.word8 0x28 <> BB.word8 0x02 <> putUleb off)
opI64Load off = tell (BB.word8 0x29 <> BB.word8 0x03 <> putUleb off)
opI32Load8U off = tell (BB.word8 0x2d <> BB.word8 0x00 <> putUleb off)
opI32Store off = tell (BB.word8 0x36 <> BB.word8 0x02 <> putUleb off)
opI32Store8 off = tell (BB.word8 0x3a <> BB.word8 0x00 <> putUleb off)

opI32Const :: Int32 -> Emit
opI32Const n = tell (BB.word8 0x41 <> putSleb (fromIntegral n))

opI64Const :: Int64 -> Emit
opI64Const n = tell (BB.word8 0x42 <> putSleb n)

opI32Eqz, opI32Eq, opI32Ne, opI32LtU, opI32GtU, opI32GeU, opI64GtU :: Emit
opI32Eqz = tell (BB.word8 0x45)
opI32Eq = tell (BB.word8 0x46)
opI32Ne = tell (BB.word8 0x47)
opI32LtU = tell (BB.word8 0x49)
opI32GtU = tell (BB.word8 0x4b)
opI32GeU = tell (BB.word8 0x4f)
opI64GtU = tell (BB.word8 0x56)

opI32Add, opI32Sub, opI32Mul, opI32And, opI32Or, opI32Shl, opI32ShrU :: Emit
opI32Add = tell (BB.word8 0x6a)
opI32Sub = tell (BB.word8 0x6b)
opI32Mul = tell (BB.word8 0x6c)
opI32And = tell (BB.word8 0x71)
opI32Or = tell (BB.word8 0x72)
opI32Shl = tell (BB.word8 0x74)
opI32ShrU = tell (BB.word8 0x76)

opI64Or, opI64Shl, opI64ShrU, opI32WrapI64, opI64ExtendI32U :: Emit
opI64Or = tell (BB.word8 0x84)
opI64Shl = tell (BB.word8 0x86)
opI64ShrU = tell (BB.word8 0x88)
opI32WrapI64 = tell (BB.word8 0xa7)
opI64ExtendI32U = tell (BB.word8 0xad)

-- ------------------------------------------------------------------
-- Wasm section parser / encoder
-- ------------------------------------------------------------------

newtype Parser a = Parser {unParser :: ByteString -> Either Text (a, ByteString)}

instance Functor Parser where
  fmap f (Parser p) = Parser (fmap (first f) . p)

instance Applicative Parser where
  pure a = Parser (\bs -> Right (a, bs))
  Parser pf <*> Parser pa = Parser $ \bs -> do
    (f, bs1) <- pf bs
    (a, bs2) <- pa bs1
    pure (f a, bs2)

instance Monad Parser where
  Parser pa >>= f = Parser $ \bs -> do
    (a, bs1) <- pa bs
    unParser (f a) bs1

runParse :: Parser a -> ByteString -> Either Text (a, ByteString)
runParse = unParser

parseByte :: Parser Word8
parseByte = Parser $ \bs -> case BS.uncons bs of
  Just (b, rest) -> Right (b, rest)
  Nothing -> Left "unexpected EOF in Wasm binary"

parseBytes :: Int -> Parser ByteString
parseBytes n = Parser $ \bs ->
  if BS.length bs < n
    then Left "unexpected EOF in Wasm binary"
    else Right (BS.splitAt n bs)

parseUleb :: Parser Word32
parseUleb = go 0 0
  where
    go acc shift = do
      b <- parseByte
      let acc' = acc .|. (fromIntegral (b .&. 0x7f) `shiftL` shift)
      if b < 0x80
        then pure acc'
        else
          if shift >= 28
            then Parser (const (Left "LEB128 overflow"))
            else go acc' (shift + 7)

parseVec :: Parser a -> Parser [a]
parseVec p = do
  n <- parseUleb
  replicateM' (fromIntegral n) p
  where
    replicateM' :: Int -> Parser a -> Parser [a]
    replicateM' 0 _ = pure []
    replicateM' k act = do
      x <- act
      xs <- replicateM' (k - 1) act
      pure (x : xs)

parseWasmSections :: ByteString -> Either Text [WasmSection]
parseWasmSections bs
  | BS.take 8 bs /= BS.pack [0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00] =
      Left "invalid Wasm magic or version"
  | otherwise = go (BS.drop 8 bs)
  where
    go rest
      | BS.null rest = Right []
      | otherwise = do
          (secId, rest1) <- runParse parseByte rest
          (secLen, rest2) <- runParse parseUleb rest1
          (payload, rest3) <- runParse (parseBytes (fromIntegral secLen)) rest2
          (WasmSection secId payload :) <$> go rest3

lookupSection :: Word8 -> [WasmSection] -> Maybe ByteString
lookupSection target = foldr (\(WasmSection sid p) acc -> if sid == target then Just p else acc) Nothing

parseTypeSection :: ByteString -> Either Text [WasmFuncType]
parseTypeSection bs = fst <$> runParse (parseVec parseFuncType) bs
  where
    parseFuncType = do
      tag <- parseByte
      if tag /= 0x60
        then Parser (const (Left "invalid functype tag in Wasm type section"))
        else WasmFuncType <$> parseVec parseByte <*> parseVec parseByte

parseFuncSection :: ByteString -> Either Text [Word32]
parseFuncSection bs = fst <$> runParse (parseVec parseUleb) bs

parseExportSection :: ByteString -> Either Text [WasmExportEntry]
parseExportSection bs = fst <$> runParse (parseVec parseExp) bs
  where
    parseExp =
      WasmExportEntry
        <$> (parseUleb >>= parseBytes . fromIntegral)
        <*> parseByte
        <*> parseUleb

parseCodeSection :: ByteString -> Either Text [ByteString]
parseCodeSection bs = fst <$> runParse (parseVec parseBody) bs
  where
    parseBody = do
      bLen <- parseUleb
      parseBytes (fromIntegral bLen)

encodeTypeSection :: [WasmFuncType] -> ByteString
encodeTypeSection ts =
  BL.toStrict
    $ BB.toLazyByteString
    $ putUleb (fromIntegral (length ts)) <> foldMap enc ts
  where
    enc (WasmFuncType ps rs) =
      BB.word8 0x60
        <> putUleb (fromIntegral (length ps))
        <> foldMap BB.word8 ps
        <> putUleb (fromIntegral (length rs))
        <> foldMap BB.word8 rs

encodeFuncSection :: [Word32] -> ByteString
encodeFuncSection xs =
  BL.toStrict
    $ BB.toLazyByteString
    $ putUleb (fromIntegral (length xs)) <> foldMap putUleb xs

encodeExportSection :: [WasmExportEntry] -> ByteString
encodeExportSection exps =
  BL.toStrict
    $ BB.toLazyByteString
    $ putUleb (fromIntegral (length exps)) <> foldMap enc exps
  where
    enc (WasmExportEntry name kind idx) =
      putUleb (fromIntegral (BS.length name))
        <> BB.byteString name
        <> BB.word8 kind
        <> putUleb idx

encodeCodeSection :: [ByteString] -> ByteString
encodeCodeSection bodies =
  BL.toStrict
    $ BB.toLazyByteString
    $ putUleb (fromIntegral (length bodies)) <> foldMap enc bodies
  where
    enc body = putUleb (fromIntegral (BS.length body)) <> BB.byteString body

encodeWasmModule :: [WasmSection] -> ByteString
encodeWasmModule secs =
  BL.toStrict
    $ BB.toLazyByteString
    $ BB.byteString (BS.pack [0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00])
      <> foldMap encSec secs
  where
    encSec (WasmSection sid payload) =
      BB.word8 sid <> putUleb (fromIntegral (BS.length payload)) <> BB.byteString payload

putUleb :: Word32 -> Builder
putUleb n
  | n < 0x80 = BB.word8 (fromIntegral n)
  | otherwise = BB.word8 (fromIntegral ((n .&. 0x7f) .|. 0x80)) <> putUleb (n `shiftR` 7)

putSleb :: Int64 -> Builder
putSleb n =
  let byte = fromIntegral (n .&. 0x7f) :: Word8
      rest = n `shiftR` 7
      done = (rest == 0 && (byte .&. 0x40) == 0) || (rest == (-1) && (byte .&. 0x40) /= 0)
   in if done
        then BB.word8 byte
        else BB.word8 (byte .|. 0x80) <> putSleb rest
