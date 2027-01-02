{- | The text of a LaTeX manuscript before its grammar (root ADR 0835): the
files that it reads put in their places, the definitions and the values taken
out, and the macros that only insert their arguments expanded. Each part of
the text knows where it came from, so that a mark has the source as it was
written.

The files are read twice: first for the definitions, since a command is
expanded only when no other definition of its name differs, then for the text.
A definition applies to the calls after it (root ADR 0886), so the first
reading also says which names are defined after each place that defines some.
-}
module Golem.Markdown.LaTeX.Expand
  ( -- * Files
    LatexFile (..),
    largestFile,
    mostFiles,
    largestText,
    besideInput,

    -- * Reading
    Manuscript,
    Stop (..),
    readManuscript,
    manuscriptFiles,
    Theorem (..),
    TheoremNumbers (..),
    manuscriptTheorems,
    theoremDeclarations,

    -- * Expanding
    Place,
    Point,
    Treatment (..),
    Remark (..),
    Outside (..),
    Expansion (..),
    DefinitionUse (..),
    expandManuscript,
    copiedRanges,
    Origin (..),
    originOf,
    expandedCalls,
    nearestOrigin,
    markWhy,
  )
where

import Control.Monad (forM_, unless, when, (<=<))
import Control.Monad.Except (ExceptT, runExceptT, throwError)
import Control.Monad.State.Strict (StateT, execStateT, get, gets, lift, modify', put)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isControl, isSpace)
import Data.Functor ((<&>))
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (dropWhileEnd, nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Foreign (lengthWord8)
import Golem.Markdown.LaTeX.Macro
import Golem.Syntax.Text (tshow)

-- | What the reader of the files beside the input answers for a path.
data LatexFile
  = LatexFile !ByteString
  | LatexFileMissing
  | -- | the path leaves the folder of the input, by a link
    LatexFileOutside
  | -- | the file is over 'largestFile'
    LatexFileTooLarge
  | -- | the size of a file that golem does not hand over, since the files would be over 'mostFiles' or 'largestText' with it (root ADR 0883)
    LatexFileWithheld !Int
  deriving stock (Eq, Show)

-- | The limits of root ADR 0835, for what is not trusted; that of the expansions is of root ADR 0879.
largestFile, mostFiles, deepest, mostExpansions, largestText :: Int
largestFile = 4 * 1024 * 1024
mostFiles = 1000
deepest = 100
mostExpansions = 10000
largestText = 16 * 1024 * 1024

-- | A file by its number, 0 being the input, and an offset in it.
type Place = (Int, Int)

-- | Why nothing is written: a limit, at a range of a file, or a file that is not UTF-8.
data Stop
  = StopAtLimit !Text !Int !(Int, Int)
  | StopAtBytes !Int
  deriving stock (Eq, Show)

-- | What becomes of a byte of the manuscript (root ADR 0835 I1).
data Treatment = Converted | Expanded | TakenAsValue | LeftOutWithWarning | Marked | ReadAsDefinition | CommentOrBlank
  deriving stock (Eq, Ord, Show)

-- | A warning that no output has a place for: its code, its file, its range and its text.
data Remark = Remark
  { remarkCode :: !Text,
    remarkFile :: !Int,
    remarkRange :: !(Int, Int),
    remarkText :: !Text
  }
  deriving stock (Eq, Show)

-- ------------------------------------------------------------ reading

data SourceFile = SourceFile
  { fileName :: !Text,
    fileBytes :: !ByteString,
    -- | none for bytes that are not UTF-8
    fileText :: !(Maybe Text)
  }

-- | A definition where it stands, whether it is in a closed place (a group, an environment, a condition or a formula), and whether a class or a package has it.
data Found = Found
  { foundDefinition :: !Definition,
    foundAt :: !Place,
    foundEnd :: !Int,
    foundLocal :: !Bool,
    foundInStyle :: !Bool,
    -- | the class or the package that has it, read in a closed place
    foundInClosed :: !(Maybe Int)
  }

-- | How @\\newtheorem@ numbers an environment: not at all, or with a counter of its own or another's (root ADR 0855).
data TheoremNumbers
  = Unnumbered
  | -- | in all of the manuscript, or in each of what the counter counts
    OwnNumbers !(Maybe Text)
  | -- | the counter of an environment, or another one
    NumbersOf !Text
  deriving stock (Eq, Show)

-- | A declaration of @\\newtheorem@: its environment, the word of its head, its numbers, its source on one line, and where it stands.
data Theorem = Theorem
  { theoremName :: !Text,
    theoremWord :: !Text,
    theoremNumbers :: !TheoremNumbers,
    theoremSource :: !Text,
    theoremAt :: !Place,
    theoremEnd :: !Int,
    theoremInStyle :: !Bool
  }

{- | A reading of a file, 0 being that of the input, and an offset in it. A
file that is read twice has its text at two places of the manuscript.
-}
type Point = (Int, Int)

-- | The files, their definitions, and what the reading has to say.
data Manuscript = Manuscript
  { msFiles :: !(IntMap SourceFile),
    msPaths :: !(Map FilePath (Either Text Int)),
    msReads :: !Int,
    msSize :: !Int,
    msFound :: ![Found],
    msTheorems :: ![Theorem],
    -- | where the text has them
    msDeclarations :: !(Set Point),
    -- | the classes and the packages that are read, and whether only in closed places
    msStyles :: !(Map Int Bool),
    -- | where the commands stand that load classes and packages, those in what is not read as the text left out
    msLoaders :: !(Set Place),
    -- | the names that are defined outside of closed places
    msDefined :: !(Set (Bool, Text)),
    -- | these names after each definition, each input and each load
    msDefinedAfter :: !(Map Point (Set (Bool, Text))),
    -- | the reading that each input starts
    msInputs :: !(Map Point Int),
    msNotices :: ![Remark],
    -- | the classes and the packages that are not read, the last first, but for those that are not there
    msUnread :: ![Text],
    msHasDocument :: !Bool
  }

manuscriptFiles :: Manuscript -> [(Text, ByteString)]
manuscriptFiles m = [(fileName f, fileBytes f) | f <- IntMap.elems (msFiles m)]

-- | The environments that @\\newtheorem@ declares, by their names: the first declaration of each.
manuscriptTheorems :: Manuscript -> Map Text Theorem
manuscriptTheorems m = Map.fromListWith (\_ old -> old) [(theoremName t, t) | t <- theoremDeclarations m, not (T.null (theoremName t) || theoremName t `Set.member` mappedEnvironments)]

{- | The declarations of @\\newtheorem@ in their order, a file that is read
twice having them once. One of a file that a class or a package reads is of the
text when the text reads the file too.
-}
theoremDeclarations :: Manuscript -> [Theorem]
theoremDeclarations m = [t {theoremInStyle = theoremAt t `Set.notMember` inText} | t <- go Set.empty (reverse (msTheorems m))]
  where
    inText = Set.fromList [theoremAt t | t <- msTheorems m, not (theoremInStyle t)]
    go seen = \case
      t : rest
        | theoremAt t `Set.member` seen -> go seen rest
        | otherwise -> t : go (Set.insert (theoremAt t) seen) rest
      [] -> []

type Reader m = FilePath -> m LatexFile

type M s m = StateT s (ExceptT (Manuscript, Stop) m)

-- | How a state holds the manuscript.
data Holds s = Holds {held :: s -> Manuscript, hold :: Manuscript -> s -> s}

{- | Read the input and the files it names, for their definitions. The name of
the input is how the files beside it are named too.
-}
readManuscript :: (Monad m) => Reader m -> Text -> ByteString -> Text -> m (Either (Manuscript, Stop) Manuscript)
readManuscript reader name bytes text = runExceptT (execStateT (collect (Collecting reader False False Nothing 0) 0 text) start)
  where
    start = Manuscript (IntMap.singleton 0 (SourceFile name bytes (Just text))) Map.empty 0 (lengthWord8 text) [] [] Set.empty Map.empty Set.empty Set.empty Map.empty Map.empty [] [] False

data Collecting m = Collecting
  { collectReader :: Reader m,
    collectInStyle :: !Bool,
    -- | whether the file is read in a closed place
    collectLocal :: !Bool,
    -- | the class or the package around, when it is read in a closed place
    collectInClosed :: !(Maybe Int),
    collectReading :: !Int
  }

-- | The commands that load classes and packages, with the ending of their files.
loaders :: [(Text, Text)]
loaders = [("documentclass", ".cls"), ("LoadClass", ".cls"), ("usepackage", ".sty"), ("RequirePackage", ".sty")]

-- | The environments whose text is no TeX.
verbatims :: [Text]
verbatims = ["verbatim", "verbatim*", "lstlisting", "comment"]

{- | The groups, the conditions and the environments that are open, the braces
of these groups, and the formula that is open outside of braces. A definition
in braces is in a closed place already, whatever formulas are in them.
-}
data Open = Open
  { openGroups :: !Int,
    openConditions :: !Int,
    openEnvironments :: !Int,
    openBraces :: !Int,
    openFormula :: !(Maybe Text)
  }

isClosedPlace :: Open -> Bool
isClosedPlace open = openGroups open + openConditions open + openEnvironments open > 0 || isJust (openFormula open)

-- | What a piece of the text that is no command by its name opens and closes, given what follows it.
afterPiece :: Lexeme -> Text -> Text -> Open -> Open
afterPiece lexeme raw rest open@(Open groups _ _ braces formula) = case lexeme of
  OpenBrace -> open {openGroups = groups + 1, openBraces = braces + 1}
  -- a brace that nothing opened ends the formula too
  CloseBrace -> open {openGroups = max 0 (groups - 1), openBraces = max 0 (braces - 1), openFormula = if braces == 0 then Nothing else formula}
  _ | braces > 0 -> open
  Plain -> open {openFormula = afterDollars raw formula}
  Symbol -> open {openFormula = beforeLine (afterSymbol formula)}
  _ -> open {openFormula = beforeLine formula}
  where
    -- a formula is kept as what ends it, and an empty line ends every one
    afterSymbol = \case
      Nothing -> lookup raw [("\\(", "\\)"), ("\\[", "\\]")]
      Just end | end == raw -> Nothing
      other -> other

    afterDollars t f = case T.uncons (T.dropWhile (`notElem` ("$\r\n" :: String)) t) of
      Nothing -> f
      Just ('$', after) -> case (f, T.stripPrefix "$" after) of
        (Nothing, Just display) -> afterDollars display (Just "$$")
        (Nothing, Nothing) -> afterDollars after (Just "$")
        (Just "$", _) -> afterDollars after Nothing
        (Just "$$", Just display) -> afterDollars display Nothing
        _ -> afterDollars after f
      Just (c, after)
        | c == '\r', "\n" `T.isPrefixOf` after -> afterDollars after f
        | otherwise -> afterDollars after (if emptyLine after then Nothing else f)

    -- a comment has the end of its line, and a backslash may have it
    beforeLine f = if T.takeEnd 1 raw `elem` ["\n", "\r"] && emptyLine rest then Nothing else f

    emptyLine t = T.take 1 (T.dropWhile (`elem` (" \t" :: String)) t) `elem` ["\n", "\r"]

collect :: (Monad m) => Collecting m -> Int -> Text -> M Manuscript m ()
collect env file text = do
  unread <- go False (Open 0 0 0 0 Nothing) [] text
  when (collectInStyle env && not (null unread)) $
    notice (Remark "G10105" file (0, lengthWord8 text) ("このファイルの中の、読まなかった命令: " <> T.intercalate "、" ["`\\" <> c <> "`" | c <- nub (reverse unread)]))
  where
    own = Holds id const
    offset rest = lengthWord8 text - lengthWord8 rest
    notice n = modify' $ \m -> m {msNotices = n : msNotices m}

    go at open unread t = case nextLexeme at t of
      Nothing -> pure unread
      Just (Command word, _, rest) -> command word rest
      Just (lexeme, raw, rest) -> go at (afterPiece lexeme raw rest open) unread rest
      where
        same = go at open unread
        local = collectLocal env || isClosedPlace open
        -- a class or a package is not in the text, so no place in it is asked for
        passed = unless (collectInStyle env) . modify' $ \m -> m {msDefinedAfter = Map.insert (collectReading env, offset t) (msDefined m) (msDefinedAfter m)}

        command word rest
          | Just (d, end) <- readDefinition at word rest = do
              let closed = local || isJust (collectInClosed env)
                  found = Found d (file, offset t) (offset end) closed (collectInStyle env) (collectInClosed env)
              modify' $ \m -> m {msFound = found : msFound m, msDefined = if closed then msDefined m else Set.insert (nameOf found) (msDefined m)}
              passed
              same end
          | word == "verb", Just end <- readVerb rest = same end
          | word == "begin", Just (name, after) <- readEnvironmentName rest = begin name after
          | word == "end",
            Just ("document", after) <- readEnvironmentName rest = do
              -- the text goes on after an end of a document that did not begin, as 'walk' reads it
              ends <- if file == 0 then gets msHasDocument else pure False
              if ends then pure unread else same after
          | word == "end", Just (_, after) <- readEnvironmentName rest = go at open {openEnvironments = max 0 (openEnvironments open - 1)} unread after
          | word `elem` ["begingroup", "bgroup"] = go at open {openGroups = openGroups open + 1} unread rest
          | word `elem` ["endgroup", "egroup"] = go at open {openGroups = max 0 (openGroups open - 1)} unread rest
          | word == "makeatletter" = go True open unread rest
          | word == "makeatother" = go False open unread rest
          | word == "newif", Just (Command _, _, after) <- nextLexeme at (skipArgumentSpace rest) = same after
          | opensCondition word = go at open {openConditions = openConditions open + 1} unread rest
          | word == "fi" = go at open {openConditions = max 0 (openConditions open - 1)} unread rest
          | word == "newtheorem",
            Just (name, shown, numbers, end) <- readTheorem rest = do
              unless (local || collectInStyle env) . modify' $ \m -> m {msDeclarations = Set.insert (collectReading env, offset t) (msDeclarations m)}
              unless local . modify' $ \m -> m {msTheorems = Theorem name shown numbers (oneLine (textUpTo t end)) (file, offset t) (offset end) (collectInStyle env) : msTheorems m}
              same end
          | Just ending <- lookup word loaders,
            Just (options, names, end) <- readLoader rest = do
              modify' $ \m -> m {msLoaders = Set.insert (file, offset t) (msLoaders m)}
              load local word ending (offset t, offset end) options names
              passed
              same end
          | word `elem` ["input", "include"],
            Just (path, end) <- readPath rest = do
              found <- fetch (collectReader env) own file (offset t, offset end) (inputPaths path)
              forM_ (either (const Nothing) Just found) $ \child -> do
                content <- readable own child
                -- the number of the files read so far is that of this reading
                reading <- gets msReads
                unless (collectInStyle env) . modify' $ \m -> m {msInputs = Map.insert (collectReading env, offset t) reading (msInputs m)}
                collect env {collectLocal = local, collectReading = reading} child content
              passed
              same end
          | otherwise = go at open (if collectInStyle env then word : unread else unread) rest

        begin name after
          | name `elem` verbatims = same (afterVerbatim name after)
          | name == "document" = do
              when (file == 0) (modify' (\m -> m {msHasDocument = True}))
              same after
          | otherwise = go at open {openEnvironments = openEnvironments open + 1} unread after

    load local word ending range options names = do
      results <- traverse (\name -> (name,) <$> style (name <> ending)) names
      let others = [(n, why) | (n, Just why) <- results]
          beside = [n | (n, Nothing) <- results]
          shown ns = "`\\" <> word <> "` の " <> T.intercalate "、" ["`" <> n <> "`" | n <- ns]
      unless (null others) . notice . Remark "G10105" file range $
        shown (map fst others) <> (if T.null options then "" else "（指定 `" <> oneLine options <> "`）") <> " は読みませんでした（" <> T.intercalate "、" (nub (map snd others)) <> "）"
      unless (null beside || T.null options) . notice . Remark "G10105" file range $
        shown beside <> " からは定義だけを読みました。指定 `" <> oneLine options <> "` は使いません"
      where
        -- why a class or a package is not read
        style path =
          fetch (collectReader env) own file range (pure <$> pathWithin path) >>= \case
            Left why -> unreadFile path why
            Right child -> do
              content <- gets (fileText <=< IntMap.lookup child . msFiles)
              before <- gets (Map.lookup child . msStyles)
              let closed = local || isJust (collectInClosed env)
              case content of
                Nothing -> unreadFile path "UTF-8 として読めません"
                Just inner -> Nothing <$ unless (maybe False ((closed ||) . not) before) (readStyle closed (isJust before) child inner)

        -- a load outside of closed places reads again what was read in one, in the place of it; the notices are the same
        readStyle closed again child inner = do
          notices <- gets msNotices
          modify' $ \m -> m {msStyles = Map.insert child closed (msStyles m), msFound = (if again then filter ((/= Just child) . foundInClosed) else id) (msFound m)}
          collect env {collectInStyle = True, collectLocal = False, collectInClosed = if closed then Just child else Nothing} child inner
          when again (modify' (\m -> m {msNotices = notices}))

        unreadFile path why = Just why <$ unless (why == missingFile) (modify' (\m -> m {msUnread = path : msUnread m}))

-- | The text of a file; a file of the manuscript that is not UTF-8 stops the import.
readable :: (Monad m) => Holds s -> Int -> M s m Text
readable own child = do
  m <- gets (held own)
  maybe (throwError (m, StopAtBytes child)) pure (fileText =<< IntMap.lookup child (msFiles m))

{- | The file at the first of the paths that there is, by its number, or why
none is read. Each time counts for the limits, though a file is read once.
-}
fetch :: (Monad m) => Reader m -> Holds s -> Int -> (Int, Int) -> Either Text [FilePath] -> M s m (Either Text Int)
fetch reader own file range = either (pure . Left) go
  where
    go = \case
      [] -> pure (Left missingFile)
      path : others -> do
        known <- gets (Map.lookup path . msPaths . held own)
        answer <- maybe (ask path) pure known
        case answer of
          Right child -> Right child <$ count child
          Left reason
            | reason == missingFile -> go others
            | otherwise -> pure (Left reason)

    ask path =
      lift (lift (reader path)) >>= \case
        LatexFileMissing -> remember path (Left missingFile)
        LatexFileOutside -> remember path (Left outsideFolder)
        LatexFileTooLarge -> tooLarge
        -- what golem has handed over, this side has counted too, so one of the limits stops it
        LatexFileWithheld size -> counted size >> stop textLimit
        LatexFile bytes
          | BS.length bytes > largestFile -> tooLarge
          | otherwise -> do
              child <- gets (IntMap.size . msFiles . held own)
              update $ \m -> m {msFiles = IntMap.insert child (SourceFile (besideInput (maybe "" fileName (IntMap.lookup 0 (msFiles m))) path) bytes (either (const Nothing) Just (TE.decodeUtf8' bytes))) (msFiles m)}
              remember path (Right child)

    remember path answer = answer <$ update (\m -> m {msPaths = Map.insert path answer (msPaths m)})

    count child = counted . maybe 0 (BS.length . fileBytes) . IntMap.lookup child =<< gets (msFiles . held own)

    counted size = do
      update $ \m -> m {msReads = msReads m + 1, msSize = msSize m + size}
      m <- gets (held own)
      when (msReads m > mostFiles) (stop ("読むファイルの数の上限 " <> tshow mostFiles))
      when (msSize m > largestText) (stop textLimit)

    tooLarge = stop "一つのファイルの大きさの上限 4 MiB"

    stop why = do
      m <- gets (held own)
      throwError (m, StopAtLimit why file range)

    update f = modify' (\s -> hold own (f (held own s)) s)

-- | The name of a file beside the input, for the input as it is named.
besideInput :: Text -> FilePath -> Text
besideInput input path = T.dropWhileEnd (`notElem` ("/\\" :: String)) input <> T.pack path

textLimit :: Text
textLimit = "展開した後の文字列の合計の上限 16 MiB"

missingFile :: Text
missingFile = "ファイルが見つかりません"

outsideFolder :: Text
outsideFolder = "入力のフォルダの外のファイルは読みません"

-- | The path from the folder of the input, or why it is none.
pathWithin :: Text -> Either Text FilePath
pathWithin written
  | T.null path || T.any (\c -> isControl c || c `elem` ("\\{}#$%" :: String)) path = Left unnamed
  | T.take 1 path `elem` ["/", "~"] || T.any (== ':') path = Left outsideFolder
  | otherwise = go [] (T.splitOn "/" path)
  where
    path = T.dropAround (== '"') (T.strip written)
    unnamed = "ファイルの名前として読めません"
    go folders = \case
      []
        | null folders -> Left unnamed
        | otherwise -> Right (T.unpack (T.intercalate "/" (reverse folders)))
      part : rest
        | part `elem` ["", "."] -> go folders rest
        | part == ".." -> if null folders then Left outsideFolder else go (drop 1 folders) rest
        | otherwise -> go (part : folders) rest

-- | The paths that TeX tries for an input.
inputPaths :: Text -> Either Text [FilePath]
inputPaths written = do
  path <- pathWithin written
  pure (if ".tex" `T.isSuffixOf` T.pack path then [path] else [path <> ".tex", path])

-- | The path after @\\input@, in braces or up to a space, and what follows it.
readPath :: Text -> Maybe (Text, Text)
readPath t
  | "{" `T.isPrefixOf` start = readGroup start
  | T.null path || lengthWord8 start == lengthWord8 t = Nothing
  | otherwise = Just (path, T.drop (T.length path) start)
  where
    start = T.dropWhile (`elem` (" \t" :: String)) t
    path = T.takeWhile (\c -> not (isSpace c) && c `notElem` ("\\{}%[]$&#" :: String)) start

-- | The options and the names of a command that loads files, and what follows it.
readLoader :: Text -> Maybe (Text, [Text], Text)
readLoader t = do
  let (options, rest) = fromMaybe ("", t) (readOptional (skipArgumentSpace t))
  (names, after) <- readGroup (skipArgumentSpace rest)
  -- a date after the name is no text
  let (date, end) = fromMaybe ("", after) (readOptional after)
  pure (T.intercalate ", " (filter (not . T.null) [options, date]), filter (not . T.null) (map T.strip (T.splitOn "," names)), end)

-- | The name of the environment that @\\newtheorem@ declares, the word of its head and its numbers, and what follows the declaration.
readTheorem :: Text -> Maybe (Text, Text, TheoremNumbers, Text)
readTheorem t = do
  (name, rest) <- readGroup (skipArgumentSpace (fromMaybe t unnumbered))
  let (shared, afterShared) = if isJust unnumbered then (Nothing, rest) else optional rest
  (shown, after) <- readGroup (skipArgumentSpace afterShared)
  -- a second one is text to TeX
  let (within, end) = if isJust unnumbered || isJust shared then (Nothing, after) else optional after
      numbers = if isJust unnumbered then Unnumbered else maybe (OwnNumbers within) NumbersOf shared
  pure (T.strip name, shown, numbers, end)
  where
    unnumbered = T.stripPrefix "*" t
    optional s = maybe (Nothing, s) (\(value, rest) -> (Just (T.strip value), rest)) (readOptional (skipArgumentSpace s))

-- | What follows the end of an environment that is no TeX; nothing when it does not end.
afterVerbatim :: Text -> Text -> Text
afterVerbatim name t = T.drop (T.length close) (snd (T.breakOn close t))
  where
    close = "\\end{" <> name <> "}"

oneLine :: Text -> Text
oneLine = T.unwords . T.words

-- | The groups that a command takes, and what follows them.
readGroups :: Int -> Text -> Maybe ([Text], Text)
readGroups n t
  | n <= 0 = Just ([], t)
  | otherwise = do
      (value, rest) <- readGroup (skipArgumentSpace t)
      (more, end) <- readGroups (n - 1) rest
      pure (value : more, end)

-- ------------------------------------------------------------ expanding

-- | What a call of a name means.
data Meaning
  = Insert !Definition
  | Store !Definition
  | Refuse !Text

-- | The text, where its parts came from, and what was taken out of it.
data Expansion = Expansion
  { exText :: !Text,
    exManuscript :: !Manuscript,
    exSegments :: !(IntMap Segment),
    exFrames :: !(IntMap Frame),
    -- | what stands before the document environment and is not read
    exOutside :: !(Maybe Outside),
    -- | the ranges of the files that are not in the text as they are
    exTaken :: ![(Origin, Treatment)],
    exNotices :: ![Remark],
    -- | why a call stays as it is, by the place it starts at
    exReasons :: !(Map Place Text),
    exDefinitions :: ![DefinitionUse],
    -- | the macros that only insert their arguments, and why one is never expanded
    exMacros :: !(Map (Bool, Text) (Maybe Text)),
    exDefined :: !(Set (Bool, Text))
  }

-- | A mark of ranges of the manuscript that do not follow one another.
data Outside = Outside {outsideOrigin :: !Origin, outsideSource :: !Text}
  deriving stock (Eq, Show)

{- | A definition that is taken out of the manuscript: the ranges of the text
that its calls became, and those that took its default, and what to say when
no output has any.
-}
data DefinitionUse = DefinitionUse {useCalls :: ![(Int, Int)], useDefaults :: ![(Int, Int)], useNotice :: !Remark, useDefaultNotice :: !(Maybe Remark)}

-- | A part of the text: its length, its frame, and its offset in the file of the frame.
data Segment = Segment !Int !Int !Int

{- | Where a part of the text was read: a file, or the text of a macro. A frame
has the frame its call stands in, and the range of the call there.
-}
data Frame = Frame
  { frameFile :: !(Maybe Int),
    frameReading :: !Int,
    frameParent :: !(Maybe Int),
    -- | the range of the call
    frameCall :: !(Int, Int)
  }

-- | The frame of a space or a newline that is in no file.
nowhere :: Int
nowhere = -1

data Expanding = Expanding
  { eManuscript :: !Manuscript,
    eFrames :: !(IntMap Frame),
    eExpansions :: !Int,
    eBodies :: !Int,
    eText :: ![Text],
    eSize :: !Int,
    eSegments :: !(IntMap Segment),
    -- | the reading and the offset where the last text ended
    eNext :: !(Maybe (Int, Int)),
    eInCommand :: !Bool,
    eInComment :: !Bool,
    eAtLineStart :: !Bool,
    -- | what is kept of the text before the document environment, the last first, and whether it is blank
    eKept :: ![(Place, Text, Bool)],
    eTaken :: ![(Origin, Treatment)],
    eNotices :: ![Remark],
    eReasons :: !(Map Place Text),
    eUses :: ![((Bool, Text), (Int, Int), Bool)],
    -- | the names that are defined before this place
    eDefined :: !(Set (Bool, Text))
  }

-- | The reading of a text: a file, or the text of a macro.
data Context = Context
  { cFrame :: !Int,
    cFile :: !(Maybe Int),
    cReading :: !Int,
    -- | the number of this reading, and the size of its text
    cBody :: !Int,
    cSize :: !Int,
    cDepth :: !Int,
    -- | whether this is before the document environment
    cKeeps :: !Bool,
    cRoot :: !Bool,
    -- | the text and the frame for the ends of the expanded environments, by the size of what is left at each
    cEnds :: !(IntMap (Text, Int))
  }

-- | Whether a definition is of an environment, and its name.
nameOf :: Found -> (Bool, Text)
nameOf f = (defEnvironment (foundDefinition f), defName (foundDefinition f))

shownName :: (Bool, Text) -> Text
shownName (environment, name) = if environment then "`\\begin{" <> name <> "}`" else "`\\" <> name <> "`"

mapped :: (Bool, Text) -> Bool
mapped (environment, name) = name `Set.member` (if environment then mappedEnvironments else mappedCommands)

meanings :: Manuscript -> Map (Bool, Text) Meaning
meanings m = Map.map meaning (Map.fromListWith (flip (<>)) [(nameOf f, [f]) | f <- reverse (msFound m), not (mapped (nameOf f))])
  where
    meaning found
      | any foundLocal found = Refuse "グループか条件分岐の中で定義されています"
      | all storesArguments definitions, [n] <- nub (map defArguments definitions), d : _ <- definitions, defArguments d == n = Store d
      | length (nub [d {defProblem = Nothing} | d <- definitions]) > 1 = Refuse "中身の違う定義がほかにもあります"
      | d : _ <- definitions = maybe (Insert d) Refuse (defProblem d)
      | otherwise = Refuse "定義がありません"
      where
        definitions = map foundDefinition found

{- | The text with the files in their places and the macros expanded, but for
the calls at the places given, which say why they stay.
-}
expandManuscript :: (Monad m) => Reader m -> Manuscript -> Map Point Text -> m (Either (Manuscript, Stop) Expansion)
expandManuscript reader manuscript refused = fmap finished <$> runExceptT (execStateT expanding start)
  where
    own = Holds eManuscript (\m s -> s {eManuscript = m})
    expanding = do
      text <- readable own 0
      walk (Context 0 (Just 0) 0 0 (lengthWord8 text) 0 (msHasDocument manuscript) True IntMap.empty) False text
    start =
      Expanding
        { eManuscript = manuscript {msReads = 0, msSize = maybe 0 (BS.length . fileBytes) (IntMap.lookup 0 (msFiles manuscript))},
          eFrames = IntMap.singleton 0 (Frame (Just 0) 0 Nothing (0, 0)),
          eExpansions = 0,
          eBodies = 0,
          eText = [],
          eSize = 0,
          eSegments = IntMap.empty,
          eNext = Nothing,
          eInCommand = False,
          eInComment = False,
          eAtLineStart = True,
          eKept = [],
          eTaken = [],
          eNotices = [],
          eReasons = Map.empty,
          eUses = [],
          eDefined = Set.empty
        }

    finished s =
      Expansion
        { exText = T.concat (reverse (eText s)),
          exManuscript = eManuscript s,
          exSegments = eSegments s,
          exFrames = eFrames s,
          exOutside = outsideOf kept,
          exTaken = [(Origin file (at, at + lengthWord8 t), if blank then CommentOrBlank else Marked) | ((file, at), t, blank) <- kept] <> eTaken s,
          exNotices = reverse (msNotices manuscript) <> redefined <> reverse (eNotices s),
          exReasons = eReasons s,
          exDefinitions = definitionUses (eUses s),
          exMacros = macros,
          exDefined = defined
        }
      where
        kept = reverse (eKept s)

    known = meanings manuscript
    defined = Set.fromList (map nameOf (msFound manuscript)) <> Set.mapMonotonic (True,) (Map.keysSet (manuscriptTheorems manuscript))
    macros = Map.mapMaybeWithKey insertable known
    insertable name = \case
      Insert _ -> Just Nothing
      Refuse why | name `Set.notMember` beyond -> Just (Just why)
      _ -> Nothing
    beyond = Set.fromList [nameOf f | f <- msFound manuscript, isJust (defProblem (foundDefinition f))]

    -- the definitions that are taken out of the text: those that a call can use, and those of the names that the table writes.
    -- One of a file that a class or a package alone reads for its definitions stays, since no warning tells of it.
    taken = Set.fromList [foundAt f | f <- msFound manuscript, not (foundInStyle f), usable f]
    usable f
      | foundLocal f = False
      | mapped (nameOf f) = isNothing (defProblem (foundDefinition f)) || storesArguments (foundDefinition f)
      | otherwise = case Map.lookup (nameOf f) known of
          Just (Refuse _) -> False
          _ -> True
    isTaken f = foundAt f `Set.member` taken

    -- what is kept, without the comments and the blanks around it
    outsideOf kept = case dropWhileEnd isBlank (dropWhile isBlank kept) of
      [] -> Nothing
      pieces@(((file, at), first, _) : _) ->
        let source = T.concat [t | (_, t, _) <- pieces]
            end = maximum [from + lengthWord8 (T.stripEnd t) | ((f, from), t, _) <- pieces, f == file]
         in Just (Outside (Origin file (at + lengthWord8 (T.takeWhile isSpace first), end)) (T.strip source))
      where
        isBlank (_, _, blank) = blank

    -- a definition of a name of the table says that the table is used
    redefined =
      [ definitionNotice f (shownName (nameOf f) <> " は定義し直されていますが、決まった写し方を使いました" <> (if ownSource f then "（定義: " <> definitionSource f <> "）" else ""))
      | f <- filter ownSource again <> Map.elems (Map.fromListWith (\_ old -> old) [(nameOf f, f) | f <- again, not (ownSource f), nameOf f `notElem` map nameOf (filter ownSource again)])
      ]
      where
        again = [f | f <- reverse (msFound manuscript), mapped (nameOf f)]
        ownSource f = isTaken f && not (foundInStyle f)

    definitionNotice f = Remark "G10105" (fst (foundAt f)) (snd (foundAt f), foundEnd f)
    definitionSource f = maybe "" (oneLine . TE.decodeUtf8Lenient . BS.take (foundEnd f - snd (foundAt f)) . BS.drop (snd (foundAt f)) . fileBytes) (IntMap.lookup (fst (foundAt f)) (msFiles manuscript))

    definitionUses uses =
      [ DefinitionUse
          [at | (name, at, _) <- uses, name == nameOf f]
          [at | (name, at, True) <- uses, name == nameOf f]
          (definitionNotice f (shownName (nameOf f) <> " の定義を読みましたが、使っていません（定義: " <> definitionSource f <> "）"))
          ((\d -> definitionNotice f (shownName (nameOf f) <> " の既定値 `" <> oneLine d <> "` は使っていません")) <$> defDefault (foundDefinition f))
      | f <- reverse (msFound manuscript),
        not (foundInStyle f || mapped (nameOf f)),
        isTaken f
      ]

    walk ctx at t = case nextLexeme at t of
      Nothing -> pure ()
      Just (Command word, _, rest) -> command ctx at t word rest
      Just (lexeme, raw, rest) -> copy ctx t raw (lexeme == Comment || T.all isSpace raw) >> walk ctx at rest

    command ctx at t word rest
      | word == "verb" = through (fromMaybe rest (readVerb rest))
      | word == "begin", Just (name, after) <- readEnvironmentName rest = begin name after
      | word == "end",
        Just (ending, frame) <- IntMap.lookup (lengthWord8 t) (cEnds ctx),
        Just (_, after) <- readEnvironmentName rest = do
          take' ctx t after Expanded
          grow ctx t after ending
          insert ctx {cFrame = frame} ending
          walk ctx at after
      -- what follows the document environment is no text to TeX
      | word == "end", cRoot ctx, msHasDocument manuscript, not (cKeeps ctx), Just ("document", _) <- readEnvironmentName rest = copy ctx t t False
      | Just (_, end) <- readDefinition at word rest = passed >> if maybe False (`Set.member` taken) here then consume end ReadAsDefinition else through end
      | word == "makeatletter" = takenOut rest ReadAsDefinition >>= walk ctx True
      | word == "makeatother" = takenOut rest ReadAsDefinition >>= walk ctx False
      | word == "newtheorem",
        maybe False (`Set.member` msDeclarations manuscript) point,
        Just (_, _, _, end) <- readTheorem rest =
          consume end ReadAsDefinition
      | isJust (lookup word loaders), maybe False (`Set.member` msLoaders manuscript) here, Just (_, _, end) <- readLoader rest = passed >> consume end ReadAsDefinition
      | word `elem` ["title", "author", "date"], Just (values, end) <- readGroups 1 rest = value values end
      | word `elem` ["input", "include"], isNothing refusedHere, Just (path, end) <- readPath rest = include path end
      -- an input that stays as it is has its definitions still
      | mapped (False, word) || isJust refusedHere = passed >> asItIs refusedHere
      | otherwise =
          meaningOf (False, word) >>= \case
            Just (Store d) -> maybe (asItIs (Just unread)) (uncurry value) (readGroups (defArguments d) rest)
            Just (Insert d) | not (cKeeps ctx) -> maybe (asItIs (Just unread)) (call d) (readCall d rest)
            Just (Refuse why) -> asItIs (Just why)
            _ -> asItIs Nothing
      where
        here = (,offset ctx t) <$> cFile ctx
        point = (cReading ctx, offset ctx t) <$ cFile ctx
        refusedHere = (`Map.lookup` refused) =<< point
        unread = "引数を読み切れません"

        passed = forM_ ((`Map.lookup` msDefinedAfter manuscript) =<< point) $ \names -> modify' (\s -> s {eDefined = names})

        -- a definition applies only to the calls after it
        meaningOf name =
          gets (Set.member name . eDefined) <&> \before -> case Map.lookup name known of
            Just meaning | not before, expands meaning -> Just (Refuse "この呼び出しより後で定義されています")
            other -> other
        expands = \case
          Refuse _ -> False
          _ -> True

        -- the text up to an end as it is
        through end = copy ctx t (textUpTo t end) False >> walk ctx at end

        asItIs why = because why >> through rest
        because why = forM_ ((,) <$> here <*> why) $ \(place, w) -> modify' (\s -> s {eReasons = Map.insert place w (eReasons s)})

        takenOut end treatment = take' ctx t end treatment >> afterBlankLine ctx end
        consume end treatment = takenOut end treatment >>= walk ctx at

        value values end = do
          Origin file range <- gets (position ctx t end)
          say (Remark "G10104" file range ("`\\" <> word <> "` の値は " <> T.intercalate "、" ["「" <> oneLine v <> "」" | v <- values] <> " です"))
          consume end TakenAsValue

        call d c = do
          let end = if defArguments d == 0 then afterName (callRest c) else callRest c
          take' ctx t (callRest c) Expanded
          take' ctx (callRest c) end CommentOrBlank
          frame <- enter ctx t (callRest c)
          use t d c (callRest c) (expandInto ctx t (callRest c) frame (callText c))
          walk ctx at end

        use from d c end putText = do
          -- a default value that the text has no place for is not used by the call either
          let placed = 1 `elem` argumentNumbers (defBody d) || maybe True (T.null . T.strip) (defDefault d)
          let unused = [(k, v) | (k, v) <- zip [1 :: Int ..] (callArguments c), k `notElem` argumentNumbers (defBody d), not (T.null (T.strip v)), k > 1 || not (callTookDefault c)]
          unless (null unused) $ do
            Origin file range <- gets (position ctx from end)
            say (Remark "G10103" file range (shownName (defEnvironment d, defName d) <> " の展開で使わない" <> T.intercalate "、" ["引数 " <> tshow k <> " の `" <> oneLine v <> "`" | (k, v) <- unused] <> " を落としました"))
          textStart <- gets eSize
          () <- putText
          modify' $ \s -> s {eUses = ((defEnvironment d, defName d), (textStart, eSize s), callTookDefault c && placed) : eUses s}

        include path end = do
          Origin file range <- gets (position ctx t end)
          found <- fetch reader own file range (inputPaths path)
          case found of
            Left why -> asItIs (Just why)
            Right child -> do
              content <- readable own child
              take' ctx t end Converted
              -- the first reading does not know an input in the text of a macro; its calls are at one place for each file
              let reading = fromMaybe (-1 - child) ((`Map.lookup` msInputs manuscript) =<< point)
              frame <- newFrame (Frame (Just child) reading (Just (cFrame ctx)) (offset ctx t, offset ctx end))
              body <- newBody
              -- the end of the file and the end of the line of the command are one space to TeX
              let endsLine = isJust (lineEnd end)
                  shown = if endsLine then withoutLastNewline content else content
                  inner = ctx {cFrame = frame, cFile = Just child, cReading = reading, cBody = body, cSize = lengthWord8 content, cRoot = False, cEnds = IntMap.empty}
              walk inner {cSize = lengthWord8 shown} False shown
              when (lengthWord8 shown < lengthWord8 content) $
                modify' (\s -> s {eTaken = (Origin child (lengthWord8 shown, lengthWord8 content), CommentOrBlank) : eTaken s})
              inComment <- gets eInComment
              -- a backslash and a verb that end the file are before the end of its line, not before what follows
              let endsOpen = odd (T.length (T.takeWhileEnd (== '\\') shown)) || any (`T.isSuffixOf` shown) ["\\verb", "\\verb*"]
              when ((inComment || endsOpen) && not endsLine) (glue "\n")
              passed
              walk ctx at end

        begin name after
          | name `elem` verbatims = through (afterVerbatim name after)
          | name == "document",
            cRoot ctx,
            cKeeps ctx = do
              modify' (\s -> s {eAtLineStart = False})
              let body = ctx {cKeeps = False}
              copy body t (textUpTo t after) False
              walk body at after
          | cKeeps ctx || mapped (True, name) || isJust refusedHere = beginAsItIs refusedHere
          | otherwise =
              meaningOf (True, name) >>= \case
                Just (Insert d)
                  | Just c <- readCall d after,
                    Just (endAt, afterEnd) <- endOfEnvironment name (callRest c) -> do
                      take' ctx t (callRest c) Expanded
                      frame <- enter ctx t afterEnd
                      use t d c (callRest c) (expandInto ctx t (callRest c) frame (callText c))
                      walk ctx {cEnds = IntMap.insert (lengthWord8 endAt) (defEnding d, frame) (cEnds ctx)} at (callRest c)
                  | otherwise -> beginAsItIs (Just unread)
                Just (Refuse why) -> beginAsItIs (Just why)
                _ -> beginAsItIs Nothing
          where
            beginAsItIs why = because why >> through after

    say n = modify' $ \s -> s {eNotices = n : eNotices s}

    offset ctx rest = cSize ctx - lengthWord8 rest

    -- the range from one rest of the text to another, or the call around the text of a macro
    position ctx t end s = case cFile ctx of
      Just file -> Origin file (offset ctx t, offset ctx end)
      Nothing -> callOrigin (eFrames s) (cFrame ctx)

    -- a range of a file that is not in the text
    take' ctx t end treatment =
      forM_ (cFile ctx) $ \file ->
        when (lengthWord8 end < lengthWord8 t) (modify' (\s -> s {eTaken = (Origin file (offset ctx t, offset ctx end), treatment) : eTaken s}))

    -- the rest of a line that had nothing but what was taken out of it
    afterBlankLine ctx t = do
      atStart <- gets eAtLineStart
      case lineEnd t of
        Just end | atStart -> end <$ take' ctx t end CommentOrBlank
        _ -> pure t

    lineEnd t = case T.uncons (T.dropWhile (`elem` (" \t" :: String)) t) of
      Just ('\r', rest) -> Just (fromMaybe rest (T.stripPrefix "\n" rest))
      Just ('\n', rest) -> Just rest
      _ -> Nothing

    withoutLastNewline t = case T.stripSuffix "\r\n" t of
      Just before -> before
      Nothing -> if T.takeEnd 1 t `elem` ["\n", "\r"] then T.dropEnd 1 t else t

    -- TeX passes over the spaces after a name, and over one end of a line
    afterName t =
      let next = T.dropWhile (`elem` (" \t" :: String)) t
       in case lineEnd next of
            Just rest | isNothing (lineEnd rest) -> T.dropWhile (`elem` (" \t" :: String)) rest
            Just _ -> next
            Nothing -> next

    newFrame frame = do
      n <- gets (maybe 0 ((+ 1) . fst) . IntMap.lookupMax . eFrames)
      n <$ modify' (\s -> s {eFrames = IntMap.insert n frame (eFrames s)})

    newBody = modify' (\s -> s {eBodies = eBodies s + 1}) >> gets eBodies

    -- the frame of a call: a call in the text of a macro is part of the call around it
    enter ctx t end
      | isNothing (cFile ctx) = pure (cFrame ctx)
      | otherwise = newFrame (Frame Nothing (cReading ctx) (Just (cFrame ctx)) (offset ctx t, offset ctx end))

    expandInto ctx t end frame text = do
      s <- get
      let Origin file range = position ctx t end s
          stop why = throwError (eManuscript s, StopAtLimit why file range)
      when (cDepth ctx >= deepest) (stop ("展開の深さの上限 " <> tshow deepest))
      when (eExpansions s >= mostExpansions) (stop ("展開の回数の上限 " <> tshow mostExpansions))
      grow ctx t end text
      modify' $ \e -> e {eExpansions = eExpansions e + 1}
      insert ctx {cFrame = frame} text

    -- count a text that is put in for the limit of the whole text
    grow ctx t end text = do
      s <- get
      let Origin file range = position ctx t end s
          size = msSize (eManuscript s) + lengthWord8 text
      when (size > largestText) (throwError (eManuscript s, StopAtLimit textLimit file range))
      put s {eManuscript = (eManuscript s) {msSize = size}}

    insert ctx text = do
      body <- newBody
      walk ctx {cFile = Nothing, cBody = body, cSize = lengthWord8 text, cDepth = cDepth ctx + 1, cRoot = False, cEnds = IntMap.empty} False text

    copy ctx t raw blank
      | T.null raw = pure ()
      | cKeeps ctx = forM_ (cFile ctx) $ \file -> modify' $ \s -> s {eKept = ((file, offset ctx t), raw, blank) : eKept s, eAtLineStart = startsLine raw (eAtLineStart s)}
      | otherwise = do
          let from = offset ctx t
          joined <- gets ((== Just (cBody ctx, from)) . eNext)
          split <- gets eInCommand
          when (not joined && split && startsWithLetter raw) (glue " ")
          modify' $ \s ->
            s
              { eText = raw : eText s,
                eSize = eSize s + lengthWord8 raw,
                eSegments = segment (joined || isNothing (cFile ctx)) (eSize s) (Segment (lengthWord8 raw) (cFrame ctx) from) (eSegments s),
                eNext = Just (cBody ctx, from + lengthWord8 raw),
                eInCommand = endsInCommand raw,
                eInComment = "%" `T.isPrefixOf` raw && T.takeEnd 1 raw `notElem` ["\n", "\r"],
                eAtLineStart = startsLine raw (eAtLineStart s)
              }

    startsLine raw before
      | T.any newlineChar raw = T.all isSpace (T.takeWhileEnd (not . newlineChar) raw)
      | otherwise = before && T.all isSpace raw
      where
        newlineChar c = c == '\n' || c == '\r'

    glue space = modify' $ \s ->
      s
        { eText = space : eText s,
          eSize = eSize s + 1,
          eSegments = segment False (eSize s) (Segment 1 nowhere 0) (eSegments s),
          eNext = Nothing,
          eInCommand = False,
          eInComment = False
        }

    -- a segment that goes on with the last one is one with it
    segment goesOn at new@(Segment size frame _) segments = case IntMap.lookupMax segments of
      Just (before, Segment n f o) | goesOn, f == frame -> IntMap.insert before (Segment (n + size) f o) segments
      _ -> IntMap.insert at new segments

{- | Where the @\\end@ of an environment starts, whose @\\begin@ was read, and
what follows it. Environments of the same name in it end first.
-}
endOfEnvironment :: Text -> Text -> Maybe (Text, Text)
endOfEnvironment name = go (0 :: Int)
  where
    go depth t = do
      (lexeme, _, rest) <- nextLexeme False t
      case lexeme of
        Command "verb" | Just end <- readVerb rest -> go depth end
        Command "begin"
          | Just (n, after) <- readEnvironmentName rest ->
              go (if n == name then depth + 1 else depth) (if n `elem` verbatims then afterVerbatim n after else after)
        Command "end"
          | Just (n, after) <- readEnvironmentName rest,
            n == name ->
              if depth == 0 then Just (t, after) else go (depth - 1) after
        _ -> go depth rest

-- ------------------------------------------------------------ origins

-- | A range of a file, by its number.
data Origin = Origin !Int !(Int, Int)
  deriving stock (Eq, Ord, Show)

-- | The ranges of the text that a file has as they are, each with its range in the file.
copiedRanges :: Expansion -> [((Int, Int), Origin)]
copiedRanges ex = [((at, at + n), Origin file (from, from + n)) | (at, Segment n frame from) <- IntMap.toAscList (exSegments ex), Just file <- [frameFile =<< IntMap.lookup frame (exFrames ex)]]

{- | The range of a file that a range of the text was read from, or the places
of the calls that have only a part of it: a mark there would have a source
that is in no file.
-}
originOf :: Expansion -> (Int, Int) -> Either [Point] Origin
originOf ex (from, to) = case (firstFrom from, lastBefore to) of
  (Just (a, Segment _ f o), Just (b, Segment n g p))
    | common : _ <- [frame | frame <- outer f, frame `elem` outer g] ->
        case (frameFile =<< IntMap.lookup common (exFrames ex), concatMap (take 1 . reverse . takeWhile (/= common)) [outer f, outer g]) of
          (Just file, []) -> Right (Origin file (o + max 0 (from - a), p + min n (to - b)))
          (Just _, below) -> Left (nub (concatMap callPlace below))
          (Nothing, _) -> Left (callPlace common)
  _ -> Right (Origin 0 (0, 0))
  where
    firstFrom at = case IntMap.lookupLE at (exSegments ex) of
      Just s@(start, Segment n f _) | f /= nowhere, start + n > at -> Just s
      _ -> after at
    after at = IntMap.lookupGT at (exSegments ex) >>= \s@(start, Segment _ f _) -> if f == nowhere then after start else Just s
    lastBefore at = IntMap.lookupLT at (exSegments ex) >>= \s@(start, Segment _ f _) -> if f == nowhere then lastBefore start else Just s
    -- a frame and those around it, from the inside
    outer frame = frame : maybe [] outer (frameParent =<< IntMap.lookup frame (exFrames ex))
    callPlace frame = [(frameReading around, start) | (around, (start, _)) <- maybe [] pure (callIn (exFrames ex) frame)]

-- | The calls and the inputs whose text is in the text.
expandedCalls :: Expansion -> [Point]
expandedCalls ex = [(frameReading around, start) | frame <- IntMap.keys (exFrames ex), Just (around, (start, _)) <- [callIn (exFrames ex) frame]]

-- | The call of a frame, or the call around it that a file has.
callOrigin :: IntMap Frame -> Int -> Origin
callOrigin frames frame = fromMaybe (Origin 0 (0, 0)) $ do
  (around, range) <- callIn frames frame
  file <- frameFile around
  pure (Origin file range)

-- | The same call, with the frame of the file.
callIn :: IntMap Frame -> Int -> Maybe (Frame, (Int, Int))
callIn frames frame = do
  Frame {frameParent = Just parent, frameCall = range} <- IntMap.lookup frame frames
  around <- IntMap.lookup parent frames
  if isJust (frameFile around) then Just (around, range) else callIn frames parent

-- | The range that a warning of a range of the text points at: the call, for what an expansion has.
nearestOrigin :: Expansion -> (Int, Int) -> Origin
nearestOrigin ex range@(from, to) = case originOf ex range of
  Right origin -> origin
  Left _ -> case IntMap.lookupLE from (exSegments ex) of
    Just (at, Segment n frame o) -> case frameFile =<< IntMap.lookup frame (exFrames ex) of
      Just file -> Origin file (o + min n (from - at), o + min n (to - at))
      Nothing -> callOrigin (exFrames ex) frame
    Nothing -> Origin 0 (0, 0)

-- ------------------------------------------------------------ marks

{- | Why a source is a mark, with what the definitions say of it (root ADR 0835
A2): that nothing read defines the command, or the files that could not be read,
where its definition may be; and the macros in the source, which are not
expanded.
-}
markWhy :: Expansion -> Text -> Text -> Text
markWhy ex raw why = T.intercalate "。" (own : outsideMark <> refusedMacros)
  where
    (heads, inner) = splitAt 1 (commandsIn raw)
    own
      | why == "対応していません", [Just name] <- heads, not (mapped (starless name)), name `Set.notMember` exDefined ex = why <> if null unread then "。読んだファイルに定義がありません" else "。読めなかったファイルに定義があるかもしれません（" <> T.intercalate "、" ["`" <> f <> "`" | f <- take 3 unread] <> (if length unread > 3 then "、ほか " <> tshow (length unread - 3) <> " 個" else "") <> "）"
      | otherwise = why
    starless = fmap (T.dropWhileEnd (== '*'))
    -- G10105 names them all
    unread = nub (reverse (msUnread (exManuscript ex)))

    macros = [(name, reason) | name <- nub (catMaybes inner), Just reason <- [Map.lookup name (exMacros ex)]]
    outsideMark = ["中のマクロ " <> T.intercalate "、" (map shownName names) <> " は、外側ごと印にしたので展開していません" | names@(_ : _) <- [[n | (n, Nothing) <- macros]]]
    refusedMacros = ["中のマクロ " <> shownName n <> " は展開していません（" <> reason <> "）" | (n, Just reason) <- macros]

{- | The calls in a source, commands and environments, in order; the first is
nothing where the source does not start with one.
-}
commandsIn :: Text -> [Maybe (Bool, Text)]
commandsIn raw = case nextLexeme False raw of
  Just (Command _, _, _) -> go raw
  _ -> Nothing : go raw
  where
    go t = case nextLexeme False t of
      Nothing -> []
      Just (Command word, _, rest)
        | word == "verb", Just end <- readVerb rest -> go end
        | word == "begin", Just (name, after) <- readEnvironmentName rest -> Just (True, name) : go (if name `elem` verbatims then afterVerbatim name after else after)
        | word == "end", Just (_, after) <- readEnvironmentName rest -> go after
        | Just (_, end) <- readDefinition False word rest -> Just (False, word) : go end
        | otherwise -> Just (False, word) : go rest
      Just (_, _, rest) -> go rest
