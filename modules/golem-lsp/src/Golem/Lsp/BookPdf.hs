{- | The request golem/bookPdf (root ADR 0897): what is asked of the function
that sets the whole book, which the caller of the server gives, the states
that it leaves for the next request (root ADR 0896), and the pages that have
changed since the build a client has the images of.
-}
module Golem.Lsp.BookPdf
  ( BookSetter (..),
    BookAsk (..),
    BookAnswer (..),
    BookFiles (..),
    PageHash,
    changedPages,
    BookParams (..),
    bookParams,

    -- * The states between the requests
    Books,
    BookKey,
    newBooks,
    setBook,
    forgetBook,
    allowState,

    -- * How much is kept
    LiveBytes,
    LastUsed,
    Keep (..),
    decideKeep,
    Collected (..),
    lastMajorCollection,
  )
where

import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar
import Control.Exception (AsyncException (..), IOException, SomeAsyncException, SomeException, fromException, throwIO, try)
import Control.Monad (void, when)
import Data.Aeson ((.:), (.:?), (.=))
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString (ByteString)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time.Clock.POSIX (getPOSIXTime)
import Data.Word (Word32, Word64)
import GHC.Stats (GCDetails (..), RTSStats (..), getRTSStats, getRTSStatsEnabled)
import Golem.Evaluate (Evaluated)
import Golem.Project.Files (Files)
import Golem.Syntax.Reuse (Reuse (..))
import System.FilePath (isAbsolute)

{- | Sets a book and writes its files, with what it leaves for the next
build of the same book, or the reasons why there is none. An exception stops
it, and then it leaves the files that were there. The state is never looked
into here.
-}
data BookSetter = forall state. BookSetter
  { bkSet :: Reuse state -> BookAsk -> IO (Either [Text] (BookAnswer, Maybe state)),
    -- | the value of 'decideKeep' above which states are left
    bkLiveLimit :: !LiveBytes
  }

data BookAsk = BookAsk
  { baRoot :: !FilePath,
    -- | the publication file that the project was read by, from the root (root ADR 0848)
    baPublication :: !(Maybe FilePath),
    -- | the files that the evaluation read
    baFiles :: !Files,
    -- | the texts of the open documents
    baTexts :: !(Map FilePath Text),
    baEvaluated :: !Evaluated,
    baOutputDir :: !FilePath,
    baApprovedFonts :: ![(Text, Int)]
  }

data BookAnswer
  = -- | the files, the hash of what every page is drawn with, those of the pages, and the diagnostics as @golem --json build@ writes them
    BookBuilt !BookFiles !PageHash ![PageHash] ![J.Value]
  | -- | the fonts to approve first; nothing is written
    BookFontApproval ![J.Value]

data BookFiles = BookFiles
  { bfPdf :: !FilePath,
    bfLayoutMap :: !FilePath,
    bfPages :: !FilePath,
    bfPageValues :: !FilePath
  }

-- | A hash of what a page looks like: pages with the same hash are drawn the same.
type PageHash = ByteString

-- | The pages that are not the same as in the build before, by their numbers from 1, in order. A page that is no more has no number.
changedPages :: [PageHash] -> [PageHash] -> [Int]
changedPages before now = [n | (n, old, page) <- zip3 [1 ..] (map Just before <> repeat Nothing) now, old /= Just page]

data BookParams = BookParams
  { -- | the URI of the project
    bpRoot :: !Text,
    bpOutputDir :: !FilePath,
    bpApprovedFonts :: ![(Text, Int)],
    -- | the build that the client has the images of
    bpSince :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

bookParams :: J.Value -> Either String BookParams
bookParams = parseEither . J.withObject "BookPdfParams" $ \o ->
  BookParams
    <$> o .: "root"
    <*> (o .: "outputDir" >>= absolute)
    <*> (o .: "approvedFonts" >>= traverse (J.withObject "approvedFonts" (\f -> (,) <$> f .: "sha256" <*> f .: "face")))
    <*> o .:? "since"
  where
    absolute :: FilePath -> Parser FilePath
    absolute path
      | isAbsolute path = pure path
      | otherwise = fail "outputDir は絶対パスで指定してください"

-- | A project as the connection has it: its root, and which opening of it.
type BookKey = (FilePath, Int)

-- | How many bytes of values live.
type LiveBytes = Word64

-- | When a state was made, in the order of the builds.
type LastUsed = Word64

data Keep = KeepAll | Drop !BookKey | DropAndMark !BookKey
  deriving stock (Eq, Show)

{- | What to do with the states, from the limit, the values that live after a
collection of everything, and the books with a state. Of several, the one
used least lately goes; the only one goes for good.
-}
decideKeep :: LiveBytes -> LiveBytes -> [(BookKey, LastUsed)] -> Keep
decideKeep limit live held
  | live <= limit = KeepAll
  | otherwise = case sortOn snd held of
      [] -> KeepAll
      [(only, _)] -> DropAndMark only
      (oldest, _) : _ -> Drop oldest

-- | The collections of everything so far, and what lived after the last collection when it was one of them.
data Collected = Collected {clCount :: !Word32, clLive :: !(Maybe LiveBytes)}

-- | Nothing when the runtime counts none.
lastMajorCollection :: IO (Maybe Collected)
lastMajorCollection = do
  enabled <- getRTSStatsEnabled
  if not enabled
    then pure Nothing
    else do
      stats <- getRTSStats
      let details = gc stats
      pure (Just (Collected (major_gcs stats) (if gcdetails_gen details == oldestGeneration then Just (gcdetails_live_bytes details) else Nothing)))
  where
    -- the runtime of golem has the two generations of GHC's default
    oldestGeneration = 1

-- | What the last build of a book that was answered looks like, by its name.
data Answered = Answered !Text !PageHash ![PageHash]

data Book state = Book
  { -- | what the build before left, with when it was made
    bkState :: !(Maybe (state, LastUsed)),
    -- | whether states are left no more, as one alone was over the limit
    bkMarked :: !Bool,
    bkAnswered :: !(Maybe Answered)
  }

data Shelf state = Shelf
  { shBooks :: !(Map BookKey (Book state)),
    shClock :: !LastUsed,
    -- | the collections when the last build ended, until what lives is judged
    shJudge :: !(Maybe Word32)
  }

{- | The books of a connection with their states, each only the last. They are
in memory alone.
-}
data Books = forall state. Books !(Reuse state -> BookAsk -> IO (Either [Text] (BookAnswer, Maybe state))) !LiveBytes !(IO (Maybe Collected)) !Text !(MVar (Shelf state))

-- | No book yet; the action reads the last collection of everything.
newBooks :: IO (Maybe Collected) -> BookSetter -> IO Books
newBooks collected (BookSetter set limit) = do
  -- a name that no server before had: a client may still have images of its builds
  started <- getPOSIXTime
  Books set limit collected (T.pack (show (floor (started * 1000000) :: Integer))) <$> newMVar (Shelf Map.empty 0 Nothing)

{- | Sets a book from the state of its build before. The action that it gives
puts the new state in the place of that one and makes the result of the
request, compared with the build of the name given: until it is run, and
when the book is stopped or cannot be set, nothing is changed but that a
state is thrown away after an exception that it may be the cause of.
-}
setBook :: Books -> BookKey -> Maybe Text -> BookAsk -> IO (Either [Text] (IO J.Value))
setBook (Books set limit collected server shelf) key since ask = do
  judge
  reuse <- withMVar shelf $ \s -> pure $ case Map.lookup key (shBooks s) of
    Just book | bkMarked book -> FromScratch
    book -> Resident (fst <$> (bkState =<< book))
  outcome <- try (set reuse ask)
  case outcome of
    Left failure -> do
      when (suspect failure) (modifyMVar_ shelf (\s -> pure $! changeBook key (\book -> book {bkState = Nothing}) s))
      throwIO failure
    Right (Left reasons) -> pure (Left reasons)
    Right (Right (BookFontApproval fonts, _)) ->
      pure (Right (pure (J.object ["kind" .= ("font-approval" :: Text), publication, "fonts" .= fonts])))
    Right (Right (BookBuilt files whole pages diagnostics, after)) -> pure . Right $ do
      counted <- collected
      (revision, changed) <- modifyMVar shelf $ \s ->
        let !clock = shClock s + 1
            !name = server <> "-" <> T.pack (show clock)
            before = bkAnswered =<< Map.lookup key (shBooks s)
            changes = case before of
              Just (Answered old oldWhole oldPages) | Just old == since, oldWhole == whole -> J.toJSON (changedPages oldPages pages)
              _ -> J.toJSON ("all" :: Text)
            put book = book {bkState = (,clock) <$> after, bkAnswered = Just (Answered name whole pages)}
            -- the shelf is made here: one still to be made would hold the state before
            !changedShelf = (changeBook key put s) {shClock = clock, shJudge = if isJust after then clCount <$> counted else shJudge s}
         in pure (changedShelf, (name, changes))
      when (isJust after && isJust counted) (void (forkIO waitToJudge))
      pure $
        J.object
          [ "kind" .= ("built" :: Text),
            publication,
            "revision" .= revision,
            "pdf" .= bfPdf files,
            "layoutMap" .= bfLayoutMap files,
            "pages" .= bfPages files,
            "pageValues" .= bfPageValues files,
            "pageCount" .= length pages,
            "changed" .= changed,
            "diagnostics" .= diagnostics
          ]
  where
    publication = "publication" .= baPublication ask
    {- what a value that was kept may have caused. A request that was stopped
    and a file that could not be written are not of them. -}
    suspect :: SomeException -> Bool
    suspect e
      | Just reason <- fromException e = reason `elem` [HeapOverflow, StackOverflow]
      | Just (_ :: SomeAsyncException) <- fromException e = False
      | Just (_ :: IOException) <- fromException e = False
      | otherwise = True
    {- judges what lives once everything has been collected after a build,
    until nothing more has to go. No collection is asked for: the runtime
    makes one when the server has nothing to do. -}
    waitToJudge = do
      threadDelay 1000000
      judge
      waiting <- withMVar shelf (pure . isJust . shJudge)
      when waiting waitToJudge
    judge = do
      now <- collected
      modifyMVar_ shelf $ \s ->
        pure $! case (shJudge s, now) of
          (Just ended, Just (Collected count (Just live)))
            | count > ended ->
                let gone key' mark = (changeBook key' (\book -> book {bkState = Nothing, bkMarked = mark || bkMarked book}) s) {shJudge = Just count}
                 in case decideKeep limit live [(k, used) | (k, Book {bkState = Just (_, used)}) <- Map.toList (shBooks s)] of
                      KeepAll -> s {shJudge = Nothing}
                      Drop old -> gone old False
                      DropAndMark only -> gone only True
          _ -> s

changeBook :: BookKey -> (Book state -> Book state) -> Shelf state -> Shelf state
changeBook key change s = s {shBooks = Map.insert key (change (Map.findWithDefault (Book Nothing False Nothing) key (shBooks s))) (shBooks s)}

-- | A project that is closed leaves nothing.
forgetBook :: Books -> BookKey -> IO ()
forgetBook (Books _ _ _ _ shelf) key = modifyMVar_ shelf (\s -> pure $! s {shBooks = Map.delete key (shBooks s)})

-- | States of a book are left again, after its publication was chosen.
allowState :: Books -> BookKey -> IO ()
allowState (Books _ _ _ _ shelf) key = modifyMVar_ shelf (\s -> pure $! s {shBooks = Map.adjust (\book -> book {bkMarked = False}) key (shBooks s)})
