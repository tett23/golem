{-# LANGUAGE CApiFFI #-}

{- | A wall-clock limit for the tests of a suite that does not depend on
the Haskell runtime (docs/adr ADR 0117).

'watchTests' records each test of a tree in a table in C when it starts
and when it ends. A POSIX thread of its own reads the table once a
second. When a test has run for longer than the limit, or when no test
has run for longer than the limit since the last one ended (a process
that does not exit), it writes to the standard error the names of the
tests that run, how long ago the Haskell runtime last ran a thread, and
aborts the process:

> watchdog: "group/name" has run for more than 300 seconds of wall-clock time
> watchdog: the Haskell runtime last ran a thread 812.3 seconds ago (it is stuck, not only the tests)
> watchdog: aborting the process

The first test starts a Haskell thread that tells the watchdog every 0.1
second that the runtime runs; the runtime is called stuck when it has
not for 2 seconds. A stuck runtime and tests that wait for each other
are different bugs, and the line tells them apart.

The thread takes no capability and calls no Haskell, so it fires when
every Haskell thread waits, when the runtime itself waits for a garbage
collection that never starts, and on SIGTERM-deaf processes. tasty's
'Test.Tasty.mkTimeout' and "Golem.TestSupport.TimeLimit" need a running
runtime and cannot.

The resources of the tree ('Test.Tasty.withResource') are watched too
(root ADR 0528): while one is being acquired or released, the time with
no test running is not counted, and it is counted again from the moment
it is done. They have no limit of their own, only that of the suite; a
report written while one is being acquired names its group:

> watchdog: a resource of the group "group" is being acquired or released, for 41 seconds

The limit only detects a suite that does not end (docs/adr ADR 0073): a
test that ends within it is not fast for that.

wasm32-wasi has no threads, so the watchdog cannot run there and the
tests run without it. The nightly workflow wasm-tests.yml stops each
suite from outside, with timeout around run-tests.mjs.
-}
module Golem.TestSupport.Watchdog
  ( watchTests,
    watchedName,
  )
where

import Control.Concurrent (forkIO, threadDelay)
import Control.Exception (bracket)
import Control.Monad (forever, void, when)
import Data.Coerce (coerce)
import Data.List (intercalate)
import Foreign.C.String (CString, withCString)
import Foreign.C.Types (CInt (..), CLong (..))
import System.Info (arch)
import Test.Tasty.Providers (IsTest (..), TestName)
import Test.Tasty.Runners (ResourceSpec (..), TestTree (..))

foreign import capi unsafe "golem_watchdog.h golem_watchdog_start" c_start :: CLong -> IO CInt

foreign import capi unsafe "golem_watchdog.h golem_watchdog_enter" c_enter :: CString -> IO CInt

foreign import capi unsafe "golem_watchdog.h golem_watchdog_acquire" c_acquire :: CString -> IO CInt

foreign import capi unsafe "golem_watchdog.h golem_watchdog_leave" c_leave :: CInt -> IO ()

foreign import capi unsafe "golem_watchdog.h golem_watchdog_beat" c_beat :: IO ()

-- | A test that the watchdog sees under a name: the names of its groups and its own, joined with /.
data Watched t = Watched Integer String t

instance (IsTest t) => IsTest (Watched t) where
  run opts (Watched limit name t) progress =
    watched limit (withCString name c_enter) "watchTests: more than 1024 tests run at once" (run opts t progress)

  -- the options of the test inside: Tagged's type is phantom, so coerce changes it
  testOptions = coerce (testOptions @t)

{- | Runs an action in a slot of the table, taken by the action given,
after starting the watchdog with the limit. The first action of a
process starts the heartbeat, which tells a stuck runtime from stuck
tests. On wasm32 it only runs the action.
-}
watched :: Integer -> IO CInt -> String -> IO a -> IO a
watched _ _ _ action | arch == "wasm32" = action
watched limit takeSlot full action = do
  started <- c_start (fromInteger limit)
  when (started < 0) (ioError (userError "watchTests: the watchdog thread could not be started"))
  when (started == 1) (void (forkIO (forever (c_beat >> threadDelay 100000))))
  bracket takeSlot c_leave $ \slot -> do
    when (slot < 0) (ioError (userError full))
    action

{- | Acquires or releases a resource of the group named, a time that the
watchdog does not count as time with no test running (root ADR 0528).
-}
acquiring :: Integer -> String -> IO a -> IO a
acquiring limit group = watched limit (withCString group c_acquire) "watchTests: more than 1024 tests and resources at once"

{- | The name the watchdog gives a test: the names of its groups, outermost
first, and its own, joined with /.
-}
watchedName :: [TestName] -> TestName -> String
watchedName groups name = intercalate "/" (groups <> [name])

{- | Every test of the tree under the watchdog, with a limit in seconds
(the first limit of a process is kept), and every resource, whose time
is not counted as time with no test running (root ADR 0528). The tree is
otherwise the same.
-}
watchTests :: Integer -> TestTree -> TestTree
watchTests limit = go []
  where
    go groups = \case
      SingleTest name t -> SingleTest name (Watched limit (watchedName groups name) t)
      TestGroup name ts -> TestGroup name (map (go (groups <> [name])) ts)
      PlusTestOptions f t -> PlusTestOptions f (go groups t)
      WithResource (ResourceSpec acquire release) k ->
        let around = acquiring limit (intercalate "/" groups)
         in WithResource (ResourceSpec (around acquire) (around . release)) (go groups . k)
      AskOptions k -> AskOptions (go groups . k)
      After d p t -> After d p (go groups t)
