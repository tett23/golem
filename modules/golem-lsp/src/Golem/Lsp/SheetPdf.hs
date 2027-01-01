{- | The request golem/sheetPdf (root ADR 0830): what is asked of the
function that sets one sheet, which the caller of the server gives, the
sheets that are set before the whole book is evaluated (root ADR 0872), and
the running of one such job at a time.
-}
module Golem.Lsp.SheetPdf
  ( SheetTypesetter,
    SheetSetter (..),
    SheetAsk (..),
    SheetAnswer (..),
    NumbersAre (..),
    numbersFrom,
    SheetParams (..),
    sheetParams,
    Jobs,
    newJobs,
    replaceJob,
    stopJobs,
  )
where

import Control.Concurrent (ThreadId, forkIOWithUnmask, killThread)
import Control.Concurrent.MVar
import Control.Exception (SomeException, finally, mask_, try, uninterruptibleMask_)
import Control.Monad (forM_, void, when)
import Data.Aeson ((.:), (.:?))
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.Map.Strict (Map)
import Data.Set (Set)
import Data.Text (Text)
import Golem.Assemble.Numbering (Numbering (..), SheetNumbering (..))
import Golem.Evaluate (Evaluated)
import Golem.Project.Files (Files)
import System.FilePath (isAbsolute)

-- | Reads what the last build of the whole book recorded, at the path of the request, to set a sheet with it.
type SheetTypesetter = Maybe FilePath -> IO SheetSetter

data SheetSetter = SheetSetter
  { {- | the places among the sheets of the book, given by their paths, of
    those that are laid out together with the one at a place
    -} ssTogether :: [Text] -> Int -> Set Int,
    {- | the numbers of the book that were recorded, by the paths of its sheets
    (root ADR 0872), when they are of the publication given (root ADR 0848)
    -} ssNumbering :: Maybe FilePath -> Maybe (Numbering Text),
    {- | sets a sheet and writes it, with the result of the request or why
    there is none. An asynchronous exception stops it, and then it leaves the
    files that were there.
    -} ssSet :: SheetAsk -> IO (Either [Text] SheetAnswer)
  }

-- | The result of a request, and whether it wrote a PDF.
data SheetAnswer = SheetAnswer {anWritten :: !Bool, anResult :: !J.Value}

-- | What the numbers of a PDF of a sheet are from (root ADR 0872).
data NumbersAre
  = -- | the whole book, evaluated
    NumbersCurrent
  | -- | the last time the whole book was
    NumbersProvisional
  | -- | nothing that was recorded of the sheet
    NumbersNone
  deriving stock (Eq, Show)

data SheetAsk = SheetAsk
  { saRoot :: !FilePath,
    -- | the publication file that the project was read by, from the root (root ADR 0848)
    saPublication :: !(Maybe FilePath),
    -- | the files that the evaluation read
    saFiles :: !Files,
    -- | the texts of the open documents
    saTexts :: !(Map FilePath Text),
    saEvaluated :: !Evaluated,
    -- | the sheet, relative to the root
    saSheet :: !FilePath,
    saOutputDir :: !FilePath,
    saApprovedFonts :: ![(Text, Int)],
    saNumbers :: !NumbersAre
  }

-- | The parameters of the request, with the URI of the sheet.
data SheetParams = SheetParams
  { spUri :: !Text,
    spOutputDir :: !FilePath,
    spPageValues :: !(Maybe FilePath),
    spApprovedFonts :: ![(Text, Int)]
  }
  deriving stock (Eq, Show)

sheetParams :: J.Value -> Either String SheetParams
sheetParams = parseEither . J.withObject "SheetPdfParams" $ \o ->
  SheetParams
    <$> (o .: "textDocument" >>= J.withObject "textDocument" (.: "uri"))
    <*> (o .: "outputDir" >>= absolute "outputDir")
    <*> (o .:? "pageValues" >>= traverse (absolute "pageValues"))
    <*> (o .: "approvedFonts" >>= traverse (J.withObject "approvedFonts" (\f -> (,) <$> f .: "sha256" <*> f .: "face")))
  where
    absolute :: String -> FilePath -> Parser FilePath
    absolute name path
      | isAbsolute path = pure path
      | otherwise = fail (name <> " は絶対パスで指定してください")

-- | What the numbers of a part of the book are from, by its first sheet.
numbersFrom :: (Eq sheet) => Maybe (Numbering sheet) -> sheet -> NumbersAre
numbersFrom record first
  | any (any ((== first) . snSheet) . nmSheets) record = NumbersProvisional
  | otherwise = NumbersNone

-- | The job of a project that runs, if any: what it is for, its thread and its end.
newtype Jobs k = Jobs (MVar (Maybe (k, ThreadId, MVar ())))

newJobs :: IO (Jobs k)
newJobs = Jobs <$> newMVar Nothing

{- | Runs a job in a thread of its own, after the job before it has been
stopped and has ended, so that two never run at once. The second function is
given how the job ended, also when it was stopped.
-}
replaceJob :: Jobs k -> k -> IO a -> (Either SomeException a -> IO ()) -> IO ()
replaceJob (Jobs current) key job ended = modifyMVar_ current $ \previous -> mask_ $ do
  done <- newEmptyMVar
  -- masked from its start: one stopped before its job began is answered too
  thread <- forkIOWithUnmask $ \unmask ->
    ( do
        -- not to be interrupted, or a job stopped here would let the next one start before this one's predecessor has ended
        uninterruptibleMask_ (forM_ previous (\(_, t, end) -> killThread t >> readMVar end))
        try (unmask job) >>= ended
    )
      `finally` putMVar done ()
  pure (Just (key, thread, done))

-- | Stops the job that runs when it is one of those asked for, without waiting for its end.
stopJobs :: Jobs k -> (k -> Bool) -> IO ()
stopJobs (Jobs current) chosen = withMVar current $ \running ->
  forM_ running $ \(key, thread, _) -> when (chosen key) (void (forkIOWithUnmask (\_ -> killThread thread)))
