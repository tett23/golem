{- | The order of S0 of the sheets while requests wait (root ADR 0872), with
functions in place of S0 that start and end when the test lets them.
-}
module ScheduleSpec (scheduleTests) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar
import Control.Exception (AsyncException (ThreadKilled), throwIO, try)
import Control.Monad (forM_, void)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Lsp.Schedule
import System.Timeout (timeout)
import Test.Tasty
import Test.Tasty.HUnit

scheduleTests :: TestTree
scheduleTests =
  testGroup
    "the order of the sheets (root ADR 0872)"
    [ testCase "root ADR 0872 I2: a request starts its sheets and their imports alone, and is answered while the sheet the whole book has started goes on" $ inTime $ do
        t <- newTrace
        shared <- newShared
        asked <- newAsked
        whole <- background (evaluateWhole (noneAsked asked) shared (heldSheets t) (pure Set.empty))
        startedNow t "a"
        got <- newEmptyMVar
        _ <- forkIO (whileAsked asked (evaluateAsked shared (heldSheets t) noOwn (sheetsWith (heldSheets t) (Set.singleton "c"))) >>= putMVar got)
        startedNow t "v"
        release t "v"
        startedNow t "c"
        release t "c"
        takeMVar got >>= (@?= Map.fromList [("v", "v"), ("c", "cv")])
        startedSoFar t >>= (@?= ["a", "v", "c"])
        forM_ ["a", "b", "d"] (release t)
        takeMVar whole >>= (@?= everything)
        startedSoFar t >>= (@?= ["a", "v", "c", "b", "d"]),
      testCase "root ADR 0872 I2: while a request evaluates its sheet, the whole book starts no other when the one it had started ends" $ inTime $ do
        t <- newTrace
        shared <- newShared
        asked <- newAsked
        whole <- background (evaluateWhole (noneAsked asked) shared (heldSheets t) (pure Set.empty))
        startedNow t "a"
        got <- newEmptyMVar
        _ <- forkIO (whileAsked asked (evaluateAsked shared (heldSheets t) noOwn ["d"]) >>= putMVar got)
        startedNow t "d"
        release t "a"
        -- the whole book would start v here
        next <- timeout 200000 (takeMVar (trStarted t))
        next @?= Nothing
        release t "d"
        takeMVar got >>= (@?= Map.singleton "d" "d")
        forM_ ["v", "b", "c"] (release t)
        takeMVar whole >>= (@?= everything),
      testCase "root ADR 0872 I2, I4: a request waits for its sheet when the whole book has started it, and takes that result" $ inTime $ do
        t <- newTrace
        shared <- newShared
        asked <- newAsked
        whole <- background (evaluateWhole (noneAsked asked) shared (heldSheets t) (pure Set.empty))
        startedNow t "a"
        got <- background (whileAsked asked (evaluateAsked shared (heldSheets t) noOwn ["a"]))
        release t "a"
        takeMVar got >>= (@?= Map.singleton "a" "a")
        forM_ ["v", "b", "c", "d"] (release t)
        takeMVar whole >>= (@?= everything)
        startedSoFar t >>= (@?= ["a", "v", "b", "c", "d"]),
      testCase "root ADR 0872 I4: a sheet whose request was stopped is evaluated by the whole book" $ inTime $ do
        shared <- newShared
        asked <- newAsked
        let stopped = sheets (\_ _ -> throwIO ThreadKilled)
        r <- try (whileAsked asked (evaluateAsked shared stopped noOwn ["a"]))
        r @?= Left ThreadKilled
        evaluateWhole (noneAsked asked) shared (sheets (const pure)) (pure Set.empty) >>= (@?= everything),
      testCase "root ADR 0872 I4: a sheet with a text of the request alone is not the whole book's" $ inTime $ do
        shared <- newShared
        asked <- newAsked
        let all' = sheets (const pure)
            own done = \case
              "v" -> Just (pure "w")
              "c" -> Just (pure ("c" <> Map.findWithDefault "" "v" done))
              _ -> Nothing
        evaluateAsked shared all' own ["v", "c"] >>= (@?= Map.fromList [("v", "w"), ("c", "cw")])
        evaluateWhole (noneAsked asked) shared all' (pure Set.empty) >>= (@?= everything),
      testCase "root ADR 0872 I4: the whole book starts with the open sheets and what they import, also with one opened meanwhile" $ inTime $ do
        t <- newTrace
        shared <- newShared
        asked <- newAsked
        opened <- newIORef (Set.singleton "c")
        whole <- background (evaluateWhole (noneAsked asked) shared (heldSheets t) (readIORef opened))
        startedNow t "v"
        atomicModifyIORef' opened (const (Set.fromList ["c", "d"], ()))
        forM_ ["v", "c", "d", "a", "b"] (release t)
        takeMVar whole >>= (@?= everything)
        startedSoFar t >>= (@?= ["v", "c", "d", "a", "b"])
    ]
  where
    noOwn _ _ = Nothing
    everything = Map.fromList [("a", "a"), ("v", "v"), ("b", "b"), ("c", "cv"), ("d", "d")]
    inTime act = timeout 60000000 act >>= maybe (assertFailure "it does not end") pure

-- | Five sheets, one of which imports v.
sheets :: (String -> String -> IO String) -> Sheets String String
sheets act =
  Sheets
    { shOrder = ["a", "v", "b", "c", "d"],
      shImports = \k -> ["v" | k == "c"],
      shEvaluate = \done k -> Just (act k (k <> (if k == "c" then Map.findWithDefault "" "v" done else "")))
    }

-- | The sheets started, in order; each start, told to the test; and what lets each end.
data Trace = Trace
  { trStarts :: MVar [String],
    trStarted :: MVar String,
    trEnds :: Map String (MVar ())
  }

newTrace :: IO Trace
newTrace = Trace <$> newMVar [] <*> newEmptyMVar <*> traverse (const newEmptyMVar) (Map.fromList [(k, ()) | k <- ["a", "v", "b", "c", "d"]])

heldSheets :: Trace -> Sheets String String
heldSheets t = sheets $ \k v -> do
  modifyMVar_ (trStarts t) (pure . (<> [k]))
  void (tryPutMVar (trStarted t) k)
  v <$ takeMVar (trEnds t Map.! k)

startedNow :: Trace -> String -> Assertion
startedNow t k = takeMVar (trStarted t) >>= (@?= k)

release :: Trace -> String -> IO ()
release t k = void (tryTakeMVar (trStarted t)) >> putMVar (trEnds t Map.! k) ()

startedSoFar :: Trace -> IO [String]
startedSoFar = readMVar . trStarts

background :: IO a -> IO (MVar a)
background act = do
  done <- newEmptyMVar
  _ <- forkIO (act >>= putMVar done)
  pure done
