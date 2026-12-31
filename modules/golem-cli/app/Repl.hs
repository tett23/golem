module Repl (run) where

import Control.Exception (AsyncException (UserInterrupt), throwIO, try, tryJust)
import Control.Monad (unless, when)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.Char (isAlpha, isAlphaNum, isControl, ord)
import Data.Either (fromRight)
import Data.IORef
import Data.List (intercalate, isPrefixOf, nub, partition, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Text.Lazy qualified as LT
import Data.Text.Lazy.IO qualified as LTIO
import Golem.Emet.Embed
  ( EmbedDiagnostic (..),
    EmbedError (..),
    EmbedIdeCompletion (..),
    EmbedIdeDocSymbol (..),
    EmbedIdeImport (..),
    EmbedValue (..),
    callEntry,
    closeEntry,
    ideCompletions,
    ideDocumentSymbols,
    ideImports,
    loadEntry,
  )
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Paths (normalizeRelative, resolveEntryInRoot)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..), Severity (..), mkSpan, spanEnd, spanStart)
import Numeric (showHex)
import System.Console.Haskeline qualified as H
import System.Directory (doesDirectoryExist, getCurrentDirectory, listDirectory)
import System.Exit
import System.FilePath (addTrailingPathSeparator, splitFileName, takeDirectory, takeExtension, (</>))
import System.IO
import System.IO.Error (tryIOError)

data Entry = Ready | More BS.ByteString [Diagnostic] | Declaration BS.ByteString

data Session = Session [(T.Text, BS.ByteString)] (Map.Map FilePath T.Text)

sessionFile :: FilePath
sessionFile = "<session>.emet"

collectSessionSources :: Files -> T.Text -> IO (Map.Map FilePath T.Text)
collectSessionSources files sessionSrc = go Map.empty [(sessionFile, sessionSrc)]
  where
    go acc [] = pure acc
    go acc ((path, txt) : rest)
      | Map.member path acc = go acc rest
      | otherwise = do
          imps <- ideImports path txt >>= either (const (pure [])) pure
          let relPaths =
                [ norm
                | imp <- imps,
                  Just rel <- [eiiRelativePath imp],
                  let joined = if path == sessionFile then T.unpack rel else takeDirectory path </> T.unpack rel,
                  Right norm <- [normalizeRelative joined]
                ]
          extra <- fmap concat . mapM readOne $ relPaths
          go (Map.insert path txt acc) (rest <> extra)
    readOne rel =
      filesResolve files rel >>= \case
        Left _ -> pure []
        Right resolved ->
          tryIOError (filesRead files resolved) >>= \case
            Left _ -> pure []
            Right bytes -> pure [(rel, TE.decodeUtf8Lenient bytes)]

embedDiagToRepl :: T.Text -> EmbedDiagnostic -> Diagnostic
embedDiagToRepl src ed =
  let linesList = T.splitOn "\n" src
      lineIdx = max 0 (edLine ed - 1)
      colIdx = max 0 (edColumn ed - 1)
      lineOffset = sum (map (\l -> BS.length (TE.encodeUtf8 l) + 1) (take lineIdx linesList))
      lineTxt = if lineIdx < length linesList then linesList !! lineIdx else ""
      colOffset = BS.length (TE.encodeUtf8 (T.take colIdx lineTxt))
      off = min (BS.length (TE.encodeUtf8 src)) (lineOffset + colOffset)
      sev
        | edSeverity ed == "Warning" = Warning
        | edSeverity ed == "Notice" = Notice
        | otherwise = Error
   in Diagnostic (DiagnosticCode (edCode ed)) sev (mkSpan (FileId 0) off off) (edMessage ed) [] [] []

declare :: Files -> IORef Session -> BS.ByteString -> IO Bool
declare files ref input = do
  let inputTxt = TE.decodeUtf8Lenient input
  Session previous _ <- readIORef ref
  entries <-
    if BS.null input
      then pure previous
      else do
        imps <- ideImports sessionFile inputTxt >>= either (const (pure [])) pure
        syms <- ideDocumentSymbols (Map.singleton sessionFile inputTxt) sessionFile >>= either (const (pure [])) pure
        let names =
              ["import " <> eiiRawTarget i | i <- imps]
                <> [eidsName s | s <- syms]
            key = case names of
              (n : _) -> n
              [] -> T.pack ("_decl_" <> show (length previous))
        pure (filter ((`notElem` names) . fst) previous <> [(key, input)])
  let source = B8.unlines (map snd entries)
      sourceTxt = TE.decodeUtf8Lenient source
  sources <- collectSessionSources files sourceTxt
  loadEntry sessionFile sources >>= \case
    Left (EmbedLoadFailed eds) -> mapM_ (report . embedDiagToRepl sourceTxt) eds >> pure False
    Left err -> TIO.hPutStrLn stderr (T.pack (show err)) >> pure False
    Right entry -> do
      closeEntry entry
      writeIORef ref (Session entries sources)
      pure True

showEmbedValue :: EmbedValue -> String
showEmbedValue = \case
  ValInt n -> show n
  ValRat r -> show (fromRational r :: Double)
  ValBool b -> if b then "True" else "False"
  ValChar c -> quoted '\'' [c]
  ValString s -> quoted '"' (T.unpack s)
  ValUnit -> "()"
  ValList xs -> "[" <> intercalate ", " (map showEmbedValue xs) <> "]"
  ValTuple xs -> "(" <> intercalate ", " (map showEmbedValue xs) <> ")"
  ValCon c [] -> T.unpack c
  ValCon c fields -> "(" <> unwords (T.unpack c : map showEmbedValue fields) <> ")"
  ValData _ _ c fields -> showEmbedValue (ValCon c fields)
  ValSymbol s -> ":" <> T.unpack s
  ValInlines _ -> "<inlines>"
  ValBlocks _ -> "<blocks>"
  where
    quoted q cs = q : concatMap (escape q) cs ++ [q]
    escape q c | c == q || c == '\\' = ['\\', c]
    escape _ '\n' = "\\n"
    escape _ '\t' = "\\t"
    escape _ c | isControl c = "\\u{" <> showHex (ord c) "}"
    escape _ c = [c]

report :: Diagnostic -> IO ()
report d = do
  let DiagnosticCode code = diagCode d
      sp = diagSpan d
      site = T.pack (" [" ++ show (spanStart sp) ++ "," ++ show (spanEnd sp) ++ "): ")
  TIO.hPutStrLn stderr (code <> site <> diagMessage d)

extractUnboundType :: Int -> EmbedDiagnostic -> Maybe T.Text
extractUnboundType sigLine ed
  | edCode ed == "emet/E02102",
    edLine ed == sigLine,
    Just rest <- T.stripPrefix "unbound type constructor `" (edMessage ed),
    let name = T.takeWhile (/= '`') rest,
    not (T.null name) =
      Just name
  | otherwise = Nothing

trimHorizSpaces :: T.Text -> T.Text
trimHorizSpaces = T.dropWhile isHorizSpace . T.dropWhileEnd isHorizSpace
  where
    isHorizSpace c = c == ' ' || c == '\t'

-- Read one line from non-interactive stdin without losing whether LF terminated it.
-- Only a single CR byte immediately preceding LF is removed (root ADR 0755).
readLineNonInteractive :: Handle -> IORef BS.ByteString -> IO (Maybe BS.ByteString)
readLineNonInteractive h bufRef = go []
  where
    go acc = do
      buf <- readIORef bufRef
      chunk <- if BS.null buf then BS.hGetSome h 4096 else pure buf
      if BS.null chunk
        then do
          writeIORef bufRef BS.empty
          pure $ if null acc then Nothing else Just (BS.concat (reverse acc))
        else case BS.elemIndex 10 chunk of
          Just idx -> do
            let (line, rest) = BS.splitAt idx chunk
            writeIORef bufRef (BS.drop 1 rest)
            let fullLine = BS.concat (reverse (line : acc))
            pure (Just (fromMaybe fullLine (BS.stripSuffix "\r" fullLine)))
          Nothing -> do
            writeIORef bufRef BS.empty
            go (chunk : acc)

submit :: Files -> Session -> Bool -> BS.ByteString -> IO (Bool, Entry)
submit files (Session declarations _) interactive input
  | BS.all (`elem` [32, 9, 10]) input = pure (True, Ready)
  | otherwise = do
      let declsTxt = TE.decodeUtf8Lenient (B8.unlines (map snd declarations))
          exprBody = T.intercalate " " (map trimHorizSpaces (T.lines (TE.decodeUtf8Lenient input)))
          probeSrc = declsTxt <> "pub replEval :: Unit\nreplEval = " <> exprBody <> "\n"
      probeSources <- collectSessionSources files probeSrc
      (inferredType, readsSettings) <-
        loadEntry sessionFile probeSources >>= \case
          Right entry -> closeEntry entry >> pure ("Unit", False)
          Left (EmbedLoadFailed eds) ->
            let extractFound msg =
                  case T.breakOn "found " msg of
                    (_, rest)
                      | not (T.null rest) ->
                          let raw = T.strip (T.drop 6 rest)
                              ty = case T.uncons raw of
                                Just ('`', inside) -> T.takeWhile (/= '`') inside
                                _ -> T.takeWhile (\c -> c /= '\n' && c /= ';' && c /= ')') raw
                           in if T.null ty then Nothing else Just (T.strip ty)
                    _ -> Nothing
                (effects, others) = partition ((== "emet/E04001") . edCode) eds
                onlyEffects = if null others then "Unit" else "Nat"
             in pure (fromMaybe onlyEffects (listToMaybe (mapMaybe (extractFound . edMessage) others)), any (("found `<GolemSetting>`" `T.isInfixOf`) . edMessage) effects)
          Left _ -> pure ("Nat", False)
      let sigLine = length (T.splitOn "\n" declsTxt)
          baseExprSrc = declsTxt <> "pub replEval :: " <> (if readsSettings then "<GolemSetting> " else "") <> inferredType <> "\nreplEval = " <> exprBody <> "\n"
          tryLoad extraTypes = do
            let suffix =
                  if null extraTypes
                    then ""
                    else "import golem::types::{" <> T.intercalate ", " extraTypes <> "}\n"
                -- the settings of a book without a style.toml are given to an expression (root ADR 0614)
                host = if readsSettings && "import golem_host" `notElem` map trimHorizSpaces (T.lines declsTxt) then "import golem_host\n" else ""
                src = baseExprSrc <> host <> suffix
            sources <- collectSessionSources files src
            res <- loadEntry sessionFile sources
            pure (src, res)
          loadWithPreludeTypes origEds extraTypes = do
            (src, res) <- tryLoad extraTypes
            case res of
              Right entry -> pure (src, Right entry)
              Left (EmbedLoadFailed eds) ->
                let newNames = [n | n <- nub (mapMaybe (extractUnboundType sigLine) eds), n `notElem` extraTypes]
                    firstErr = fromMaybe eds origEds
                 in if null newNames
                      then pure (baseExprSrc, Left (EmbedLoadFailed firstErr))
                      else loadWithPreludeTypes (Just firstErr) (extraTypes <> newNames)
              Left err -> pure (baseExprSrc, Left err)
      (exprSrc, loadRes) <- loadWithPreludeTypes Nothing []
      case loadRes of
        Left (EmbedLoadFailed eds) -> do
          let ds = map (embedDiagToRepl exprSrc) eds
          if incomplete input exprSrc eds
            then pure (True, More input ds)
            else mapM_ report ds >> pure (False, Ready)
        Left err -> TIO.hPutStrLn stderr (T.pack (show err)) >> pure (False, Ready)
        Right entry -> do
          res <- callEntry entry "replEval" []
          closeEntry entry
          case res of
            Left (EmbedCallFailed _ eds) -> mapM_ (report . embedDiagToRepl exprSrc) eds >> pure (False, Ready)
            Left err -> TIO.hPutStrLn stderr (T.pack (show err)) >> pure (False, Ready)
            Right value -> do
              when interactive (TIO.putStr "=> ")
              LTIO.hPutStrLn stdout (LT.pack (showEmbedValue value))
              hFlush stdout
              pure (True, Ready)

incomplete :: BS.ByteString -> T.Text -> [EmbedDiagnostic] -> Bool
incomplete rawInput src eds =
  let totalLines = max 1 (length (T.splitOn "\n" src))
      trimmed = T.stripEnd (TE.decodeUtf8Lenient rawInput)
      endsOpen = not (T.null trimmed) && T.last trimmed `elem` ("+-*/(=[{," :: String)
      atEnd ed =
        let code = edCode ed
         in (code `elem` ["emet/E01001", "emet/E01002"] || (code == "emet/E01009" && endsOpen)) && edLine ed >= totalLines - 1
   in not (null eds) && any atEnd eds

-- Haskeline supplies the prefix in reverse order, with the suffix left in the editor.
completeEntry :: FilePath -> Session -> Entry -> H.CompletionFunc IO
completeEntry root (Session declarations sources) entry (back, _) = do
  let left = reverse back
      typed = T.pack left
      lead = T.stripStart typed
      pending = case entry of Ready -> []; More src _ -> [src]; Declaration src -> [src]
      source = B8.unlines (map snd declarations <> pending) <> TE.encodeUtf8 typed
      sourceTxt = TE.decodeUtf8Lenient source
      (nameRev, rest) = span (\c -> isAlphaNum c || c == '_') back
      name = reverse nameRev
      inType = "::" `T.isInfixOf` typed
      lineCount = length (T.splitOn "\n" sourceTxt)
      lastLineLen = T.length (last (T.splitOn "\n" sourceTxt))
      kindOk k = if inType then k `elem` [7, 8] else k /= 7
      options prefix = map (\n -> H.Completion n n False) . sort . nub . filter (prefix `isPrefixOf`)
  case T.stripPrefix "import" lead >>= T.stripPrefix "\"" . T.stripStart of
    Just fragment | not (T.any (== '"') fragment) -> do
      let path = T.unpack fragment
          (dir, prefix) = splitFileName path
      resolved <- if null dir || dir == "./" then pure (Right ".") else resolveEntryInRoot root dir
      paths <- case resolved of
        Left _ -> pure []
        Right rel -> do
          listing <- tryIOError (listDirectory (root </> rel))
          concat
            <$> mapM
              ( \n -> do
                  safe <- resolveEntryInRoot root (dir </> n)
                  case safe of
                    Left _ -> pure []
                    Right target -> do
                      directory <- doesDirectoryExist (root </> target)
                      pure [if directory then addTrailingPathSeparator n else n | directory || takeExtension n == ".emet"]
              )
              (fromRight [] listing)
      pure (drop (length prefix) back, options prefix paths)
    _
      | literalOrComment left -> pure (back, [])
      | otherwise -> do
          -- The input is not a whole module, and emet resolves no import of a
          -- module with a syntax error. The names of the session, which every
          -- unqualified position of the input sees, come from the session alone
          -- (root ADR 0348 R7); the input adds the names that it binds.
          let candidates srcs line column = ideCompletions srcs sessionFile line column >>= either (const (pure [])) pure
              confirmed = Map.findWithDefault "" sessionFile sources
              qualified = case rest of
                '.' : _ -> True
                ':' : ':' : c : _ -> isAlphaNum c
                _ -> False
          known <- if qualified then pure [] else candidates sources (T.count "\n" confirmed) 0
          typing <- candidates (Map.insert sessionFile sourceTxt sources) (max 0 (lineCount - 1)) lastLineLen
          let names = [T.unpack (eicLabel item) | item <- known <> typing, kindOk (eicKind item)]
          pure (rest, options name names)
  where
    literalOrComment = outside
    outside [] = False
    outside ('-' : '-' : _) = True
    outside (c : cs) | c == '"' || c == '\'' = quoted c cs
    outside (_ : cs) = outside cs
    quoted _ [] = True
    quoted q ('\\' : _ : cs) = quoted q cs
    quoted q (c : cs) = if c == q then outside cs else quoted q cs

run :: IO ExitCode
run = do
  session <- newIORef (Session [] Map.empty)
  root <- getCurrentDirectory
  let files = diskFiles root
  _ <- declare files session BS.empty
  inputTTY <- hIsTerminalDevice stdin
  promptTTY <- hIsTerminalDevice stderr
  let interactive = inputTTY && promptTTY
  unless interactive (hSetBinaryMode stdin True)
  stdinBuf <- newIORef BS.empty
  let interrupt UserInterrupt | interactive = Just ()
      interrupt _ = Nothing
      cancel ok = hPutStrLn stderr "" >> loop ok Ready
      finish ok = pure (if ok then ExitSuccess else ExitFailure 1)
      loop !ok entry = do
        current <- readIORef session
        let prompt = case entry of Ready -> "emet> "; _ -> "....> "
            settings = H.Settings (completeEntry root current entry) Nothing False
            terminal = try (H.runInputT settings (H.withInterrupt (H.getInputLine prompt)))
            lineInput
              | interactive = terminal >>= \case Left H.Interrupt -> throwIO UserInterrupt; Right line -> pure (TE.encodeUtf8 . T.pack <$> line)
              | otherwise = readLineNonInteractive stdin stdinBuf
        tryJust interrupt lineInput >>= \case
          Left () -> cancel ok
          Right line -> consume ok entry line
      consume !ok entry = \case
        Nothing -> case entry of
          Ready -> finish ok
          More _ ds -> mapM_ report ds >> finish False
          Declaration src -> declare files session src >>= finish . (ok &&)
        Just s -> case entry of
          Declaration src
            | B8.all (`elem` [' ', '\t']) s -> do
                let srcTxt = TE.decodeUtf8Lenient src
                sources <- collectSessionSources files srcTxt
                loadEntry sessionFile sources >>= \case
                  Left (EmbedLoadFailed eds) | incomplete src srcTxt eds -> loop ok (Declaration (src <> "\n" <> s))
                  _ -> commit ok src
            | otherwise -> loop ok (Declaration (src <> "\n" <> s))
          Ready | "import" : _ <- B8.words s -> commit ok s
          Ready | declarationStart s -> loop ok (Declaration s)
          _ -> do
            let input = case entry of More previous _ -> previous <> "\n" <> s; _ -> s
            sess <- readIORef session
            tryJust interrupt (submit files sess interactive input) >>= \case
              Left () -> cancel ok
              Right (passed, next) -> loop (ok && passed) next
      commit ok src =
        tryJust interrupt (declare files session src) >>= \case
          Left () -> cancel ok
          Right passed -> loop (ok && passed) Ready
      declarationStart s = case B8.words s of
        word : _ | word `elem` ["pub", "data", "type"] -> True
        _ ->
          let trimmed = B8.dropWhile (`elem` [' ', '\t']) s
              (name, rest) = B8.break (`elem` [' ', '\t', ':']) trimmed
              ws = B8.takeWhile (`elem` [' ', '\t']) rest
              afterWs = B8.drop (BS.length ws) rest
              hasSpaceBefore = not (BS.null ws)
              hasSpaceAfter = case BS.stripPrefix "::" afterWs of
                Just r -> not (BS.null r) && B8.head r `elem` [' ', '\t']
                Nothing -> False
              isIdent = case B8.uncons name of
                Just (c, cs) -> (isAlpha c || c == '_') && B8.all (\x -> isAlphaNum x || x == '_' || x == '\'') cs
                Nothing -> False
           in isIdent && "::" `BS.isPrefixOf` afterWs && (hasSpaceBefore || hasSpaceAfter)
  loop True Ready
