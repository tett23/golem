module Repl (run) where

import Control.Exception (AsyncException (UserInterrupt), throwIO, try, tryJust)
import Control.Monad (unless, when)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.Char (isAlpha, isAlphaNum, isControl, isDigit, ord)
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
    callEntryShown,
    closeEntry,
    ideCompletions,
    ideDocumentSymbols,
    ideImports,
    loadEntry,
  )
import Golem.Eval.Expr (valueText)
import Golem.Eval.Value (Value (..))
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

{- | A diagnostic of a module of the session at its place in the input, in
UTF-8 bytes from the head (root ADR 0348). The input starts at a line of the
module, and each of its lines has a prefix of a number of columns; the first
line may have another. A place outside the input, as of a call that stops or
of another file, is the whole input.
-}
embedDiagToRepl :: Int -> (Int, Int) -> T.Text -> EmbedDiagnostic -> Diagnostic
embedDiagToRepl firstLine (firstPrefix, prefix) input ed = Diagnostic (DiagnosticCode (edCode ed)) sev place (edMessage ed) [] [] []
  where
    inputLines = T.splitOn "\n" input
    lineIdx = edLine ed - firstLine
    bytes = BS.length . TE.encodeUtf8
    place
      | lineIdx < 0 || edFile ed `notElem` ["", T.pack sessionFile] = mkSpan (FileId 0) 0 (bytes input)
      | otherwise = mkSpan (FileId 0) offset offset
    offset = case splitAt lineIdx inputLines of
      (before, line : _) -> sum (map ((+ 1) . bytes) before) + bytes (T.take (edColumn ed - 1 - (if lineIdx == 0 then firstPrefix else prefix)) line)
      _ -> bytes input
    sev
      | edSeverity ed == "Warning" = Warning
      | edSeverity ed == "Notice" = Notice
      | otherwise = Error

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
    Left (EmbedLoadFailed eds) -> do
      let firstLine = 1 + sum (map ((+ 1) . B8.count '\n' . snd) (init entries))
      mapM_ (report . embedDiagToRepl firstLine (0, 0) inputTxt) eds
      pure False
    Left err -> TIO.hPutStrLn stderr (T.pack (show err)) >> pure False
    Right entry -> do
      closeEntry entry
      writeIORef ref (Session entries sources)
      pure True

showEmbedValue :: EmbedValue -> String
showEmbedValue = \case
  ValInt n -> show n
  ValRat r -> T.unpack (valueText (VRat r))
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
  ValFunction -> "<function>"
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

{- | The types to write for the type that emet found. Its variables have names
that cannot be written: they are named, or, for a type whose variables have
constraints, taken as natural numbers. The value shown is the same.
-}
writableTypes :: T.Text -> (T.Text, Maybe T.Text)
writableTypes found
  | T.any (== '?') found = (T.filter (/= '?') found, Just (concrete found))
  | otherwise = (found, Nothing)
  where
    concrete ty = case T.breakOn "?" ty of
      (before, rest)
        | T.null rest -> before
        | "?t" `T.isPrefixOf` rest -> before <> "Nat" <> concrete (afterName rest)
        -- the variable of the rest of a row of effects
        | otherwise -> T.dropWhileEnd (`elem` [' ', '|']) before <> concrete (afterName rest)
    afterName = T.dropWhile isDigit . T.drop 2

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
          inputTxt = TE.decodeUtf8Lenient input
          equation = "replEval = "
          indent = "  "
          expr = T.intercalate ("\n" <> indent) (map blankTabs (T.splitOn "\n" inputTxt))
          sigLine = length (T.splitOn "\n" declsTxt)
          evalSource ty = declsTxt <> "replEval :: " <> ty <> "\n" <> equation <> expr <> "\n"
          inInput = embedDiagToRepl (sigLine + 1) (T.length equation, T.length indent) inputTxt
      probeSources <- collectSessionSources files (evalSource "Unit")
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
      let tryLoad ty extraTypes = do
            let suffix =
                  if null extraTypes
                    then ""
                    else "import golem::types::{" <> T.intercalate ", " extraTypes <> "}\n"
                -- the settings of a book without a style.toml are given to an expression (root ADR 0614)
                host = if readsSettings && "import golem_host" `notElem` map T.strip (T.lines declsTxt) then "import golem_host\n" else ""
                effects = if readsSettings then "<GolemSetting> " else ""
            sources <- collectSessionSources files (evalSource (effects <> ty) <> host <> suffix)
            loadEntry sessionFile sources
          loadWithPreludeTypes ty origEds extraTypes =
            tryLoad ty extraTypes >>= \case
              Left (EmbedLoadFailed eds) ->
                let newNames = [n | n <- nub (mapMaybe (extractUnboundType sigLine) eds), n `notElem` extraTypes]
                    firstErr = fromMaybe eds origEds
                 in if null newNames
                      then pure (Left (EmbedLoadFailed firstErr))
                      else loadWithPreludeTypes ty (Just firstErr) (extraTypes <> newNames)
              res -> pure res
          (named, other) = writableTypes inferredType
      loaded <-
        loadWithPreludeTypes named Nothing [] >>= \case
          failed@(Left (EmbedLoadFailed _)) | Just ty <- other -> either (const failed) Right <$> loadWithPreludeTypes ty Nothing []
          res -> pure res
      case loaded of
        Left (EmbedLoadFailed eds) -> do
          let ds = map inInput eds
          if incomplete input ds
            then pure (True, More input ds)
            else mapM_ report ds >> pure (False, Ready)
        Left err -> TIO.hPutStrLn stderr (T.pack (show err)) >> pure (False, Ready)
        Right entry -> do
          res <- callEntryShown entry "replEval" []
          closeEntry entry
          case res of
            Left (EmbedCallFailed _ eds) -> mapM_ (report . inInput) eds >> pure (False, Ready)
            Left err -> TIO.hPutStrLn stderr (T.pack (show err)) >> pure (False, Ready)
            Right value -> do
              when interactive (TIO.putStr "=> ")
              LTIO.hPutStrLn stdout (LT.pack (showEmbedValue value))
              hFlush stdout
              pure (True, Ready)
  where
    -- a tab around the text of a line is no error in a session; the places stay
    blankTabs line =
      let (lead, rest) = T.span isHorizSpace line
          body = T.dropWhileEnd isHorizSpace rest
          spaces t = T.replicate (T.length t) " "
       in spaces lead <> body
    isHorizSpace c = c == ' ' || c == '\t'

{- | Whether the parser wants more after the end of the input (root ADR
0348). For a case without the end of its alternatives, emet gives the place
of the expression, not that of the end.
-}
incomplete :: BS.ByteString -> [Diagnostic] -> Bool
incomplete input = any atEnd
  where
    end = BS.length (B8.dropWhileEnd (`elem` [' ', '\t', '\n']) input)
    atEnd d = diagCode d `elem` map DiagnosticCode ["emet/E01001", "emet/E01002", "emet/E01009"] && (spanStart (diagSpan d) >= end || openCase (TE.decodeUtf8Lenient (BS.drop (spanStart (diagSpan d)) input)))
    openCase text =
      let ws = tokens (T.unpack text)
       in "case" `elem` ws && (take 1 (reverse ws) == ["of"] || length (filter (== "{") ws) > length (filter (== "}") ws))
    -- the words and the braces, without strings and comments
    tokens = \case
      [] -> []
      '"' : rest -> tokens (afterString rest)
      '-' : '-' : rest -> tokens (dropWhile (/= '\n') rest)
      c : rest
        | c `elem` ['{', '}'] -> [c] : tokens rest
        | isAlpha c || c == '_' -> let (more, after) = span (\x -> isAlphaNum x || x `elem` ['_', '\'']) rest in (c : more) : tokens after
        | otherwise -> tokens rest
    afterString = \case
      '\\' : _ : rest -> afterString rest
      '"' : rest -> rest
      _ : rest -> afterString rest
      [] -> []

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
                  Left (EmbedLoadFailed eds) | incomplete src (map (embedDiagToRepl 1 (0, 0) srcTxt) eds) -> loop ok (Declaration (src <> "\n" <> s))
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
