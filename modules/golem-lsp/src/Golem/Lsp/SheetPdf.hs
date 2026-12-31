{- | The request golem/sheetPdf (root ADR 0830): what is asked of the
function that sets one sheet, which the caller of the server gives, and the
running of one such job at a time.
-}
module Golem.Lsp.SheetPdf
  ( SheetTypesetter,
    SheetAsk (..),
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
import Data.Text (Text)
import Golem.Evaluate (Evaluated)
import Golem.Project.Files (Files)
import System.FilePath (isAbsolute)

{- | Sets a sheet and writes it, with the result of the request or why there
is none. An asynchronous exception stops it, and then it leaves the files
that were there.
-}
type SheetTypesetter = SheetAsk -> IO (Either [Text] J.Value)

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
    saPageValues :: !(Maybe FilePath),
    saApprovedFonts :: ![(Text, Int)]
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
