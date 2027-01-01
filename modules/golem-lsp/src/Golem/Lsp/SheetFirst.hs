{- | A sheet set before the whole book is evaluated (root ADR 0872). While
the evaluation of the whole book goes on, a request evaluates the sheets that
are laid out together, with those they import, and takes the numbers of the
rest from the last time the whole book was evaluated.
-}
module Golem.Lsp.SheetFirst
  ( Run,
    sameRun,
    runPublication,
    startRun,
    Early (..),
    evaluateEarly,
    recordOf,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent.STM (STM)
import Control.DeepSeq (rnf)
import Control.Exception (IOException, evaluate, try)
import Control.Monad (filterM)
import Data.ByteString qualified as BS
import Data.List (elemIndex)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time.Clock (UTCTime, getCurrentTime)
import Data.Unique (Unique, newUnique)
import Golem.Assemble (Book (..), Part (..), listsWholeBook)
import Golem.Assemble.Numbering (Numbering, onSheets)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Evaluate (Evaluated (..), Prepared (..), SheetRunner, assetRefs)
import Golem.Lsp.Schedule
import Golem.Lsp.SheetPdf (NumbersAre, SheetSetter (..), numbersFrom)
import Golem.Lsp.Workspace (Workspace (..), chosenPath, reparsed, sheetTexts)
import Golem.Project
import Golem.Syntax (FileId)
import System.Directory (getModificationTime)
import System.FilePath (takeExtension, (</>))

-- | One evaluation of the whole book, from when it starts S0.
data Run = Run
  { rnId :: !Unique,
    -- | when it started to read the project
    rnStarted :: !UTCTime,
    -- | the project as it is read: the publication, its files and the texts of the editor
    rnWorkspace :: !Workspace,
    rnPrepared :: !Prepared,
    rnShared :: !(Shared FileId EvalResult)
  }

sameRun :: Run -> Run -> Bool
sameRun a b = rnId a == rnId b

-- | The publication file that the run reads the project by (root ADR 0848).
runPublication :: Run -> Maybe FilePath
runPublication = wsPublication . rnWorkspace

{- | What runs S0 of the whole book, from the start of the reading of the
project: it gives the run to the action, for the requests that come from then
on, and evaluates the sheets that are open first. Each sheet starts when the
transaction of the publication goes on.
-}
startRun :: (Maybe FilePath -> STM ()) -> (Run -> IO ()) -> IO (Set FilePath) -> IO (Workspace -> SheetRunner)
startRun mayStart publish opened = do
  started <- getCurrentTime
  name <- newUnique
  pure $ \ws prepared -> do
    shared <- newShared
    publish (Run name started ws prepared shared)
    let files = filesByPath (prProject prepared)
    evaluateWhole (mayStart (wsPublication ws)) shared (sheetsOf prepared) (Set.fromList . Map.elems . Map.restrictKeys files . Set.map slashed <$> opened)

sheetsOf :: Prepared -> Sheets FileId EvalResult
sheetsOf prepared =
  Sheets
    { shOrder = projectOrder (prProject prepared),
      shImports = \fid -> map fst (Map.findWithDefault [] fid graph),
      shEvaluate = \done fid -> forced <$> prSheet prepared done fid
    }
  where
    ImportGraph graph = projectImports (prProject prepared)

forced :: EvalResult -> IO EvalResult
forced r = r <$ evaluate (rnf r)

-- | A path with the separators of a manuscript's name.
slashed :: FilePath -> Text
slashed = T.map (\c -> if c == '\\' then '/' else c) . T.pack

filesByPath :: Project -> Map Text FileId
filesByPath project = Map.fromList [(slashed (sfPath sf), fid) | (fid, sf) <- Map.toList (projectSources project)]

-- | A sheet evaluated with those laid out with it, without the rest of the book.
data Early = Early
  { eaEvaluated :: !Evaluated,
    eaNumbers :: !NumbersAre,
    -- | the project as the run reads it
    eaWorkspace :: !Workspace,
    -- | the texts of the editor, over the files that it reads
    eaTexts :: !(Map FilePath Text)
  }

{- | S0 and S1 of the sheets laid out together with the one asked for, with
the numbers of the record given; Nothing when the whole book is needed: a
sheet that lists what is in the book, a project that has a book filter or
cites in notes, or one that is read otherwise now than when the run started.
-}
evaluateEarly :: (FilePath -> IO (Maybe Text)) -> SheetSetter -> Maybe (Numbering Text) -> Run -> FilePath -> IO (Maybe Early)
evaluateEarly editorText setter record run sheet = case elemIndex (slashed sheet) paths of
  Just at | not (prNeedsWhole prepared) -> do
    let places = ssTogether setter paths at
        together = [fid | (i, fid) <- zip [0 ..] chapters, Set.member i places]
        order = sheetsWith sheets (Set.fromList together)
    now <- Map.fromList <$> traverse (\fid -> (fid,) <$> textNow fid) order
    let edited = Map.mapMaybeWithKey editedFrom now
    stale <- if any readsOthers (Map.toList edited) then pure True else inputsChanged editorText run
    if stale
      then pure Nothing
      else do
        let -- what an edited sheet gives to those that import it is not that of the run
            ownSheets = foldl' (\found fid -> if Map.member fid edited || any (`Set.member` found) (shImports sheets fid) then Set.insert fid found else found) Set.empty order
            current = project {projectSources = Map.union edited (projectSources project)}
            own done fid
              | Set.member fid ownSheets = forced . prEdited prepared done fid <$> Map.lookup fid (projectSources current)
              | otherwise = Nothing
        results <- evaluateAsked (rnShared run) sheets own order
        if or [listsWholeBook (erDocument r) | fid <- together, Just r <- [Map.lookup fid results]]
          then pure Nothing
          else
            pure . Just $
              Early
                { eaEvaluated = prPart prepared current results (Part places (onSheets (`Map.lookup` files) <$> record)),
                  eaNumbers = maybe (numbersFrom record sheetPath) (numbersFrom record . (paths !!)) (Set.lookupMin places),
                  eaWorkspace = rnWorkspace run,
                  eaTexts = Map.union (Map.fromList [(sfPath sf, sfText sf) | sf <- Map.elems edited]) (sheetTexts (rnWorkspace run))
                }
  _ -> pure Nothing
  where
    prepared = rnPrepared run
    project = prProject prepared
    sheets = sheetsOf prepared
    files = filesByPath project
    chapters = map fst (projectChapters project)
    paths = [maybe "" (slashed . sfPath) (Map.lookup fid (projectSources project)) | fid <- chapters]
    sheetPath = slashed sheet
    textNow fid = maybe (pure Nothing) (editorText . sfPath) (Map.lookup fid (projectSources project))
    editedFrom fid text = do
      sf <- Map.lookup fid (projectSources project)
      t <- text
      if t == sfText sf then Nothing else Just (reparsed project fid sf t)
    readsOthers (fid, sf) = case Map.lookup fid (projectSources project) of
      Just old -> importPaths sf /= importPaths old || assetRefs (sfAst sf) /= assetRefs (sfAst old)
      Nothing -> True
    importPaths sf = [isPath s | Right s <- importsOf (sfAst sf)]

{- | Whether a file that the project reads besides its sheets is not as the
run read it: written since, or with another text in the editor. The settings
of the project are read from the disk even if they are open, those of a
publication from the files it chose (root ADR 0848).
-}
inputsChanged :: (FilePath -> IO (Maybe Text)) -> Run -> IO Bool
inputsChanged editorText run = not . null <$> filterM changed (Set.toList (foldr Set.insert (prInputs (rnPrepared run)) (wsPublication ws)))
  where
    ws = rnWorkspace run
    file path = wsRoot ws </> chosenPath ws path
    changed path = do
      written <- try (getModificationTime (file path)) :: IO (Either IOException UTCTime)
      text <- if takeExtension path == ".toml" || takeExtension path == ".lock" then pure Nothing else editorText path
      case (written, text) of
        (Right at, _) | at > rnStarted run -> pure True
        (_, Just t) -> (/= Just t) . (Map.lookup path (wsOverlay ws) <|>) <$> diskText path
        _ -> pure False
    diskText path = do
      bytes <- try (BS.readFile (file path)) :: IO (Either IOException BS.ByteString)
      pure (either (const Nothing) (either (const Nothing) Just . TE.decodeUtf8') bytes)

-- | The numbers of a book that is evaluated whole, by the paths of its sheets.
recordOf :: Evaluated -> Maybe (Numbering Text)
recordOf e = onSheets (\fid -> slashed . sfPath <$> Map.lookup fid (projectSources (evProject e))) <$> (evBook e >>= bookNumbering)
