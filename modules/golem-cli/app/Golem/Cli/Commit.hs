{-# OPTIONS_GHC -F -pgmF golem-embed-commit -fforce-recomp #-}

{- | The commit of the source that this golem was built from, for kept.json
(root ADR 0800). The preprocessor golem-embed-commit of this package writes
the value of the environment variable GOLEM_COMMIT in place of Nothing below.
GHC does not see that a variable changed, so it compiles this module in every
build of the executable that runs it.
-}
module Golem.Cli.Commit
  ( golemCommit,
  )
where

import Data.Text (Text)

golemCommit :: Maybe Text
golemCommit = Nothing
