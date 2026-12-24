{- | The preprocessor of "Golem.Cli.Commit" (root ADR 0800): GHC runs it with
the path of the module, the file to read and the file to write. It writes the
commit of GOLEM_COMMIT in the module, and the module as it is when the
variable is not set or empty.
-}
module Main (main) where

import Data.ByteString.Char8 qualified as B8
import Data.Maybe (fromMaybe)
import System.Environment (getArgs, lookupEnv)
import System.Exit (die)

main :: IO ()
main =
  getArgs >>= \case
    [_, input, output] -> do
      commit <- fromMaybe "" <$> lookupEnv "GOLEM_COMMIT"
      source <- B8.readFile input
      let (before, found) = B8.breakSubstring placeholder source
          rest = B8.drop (B8.length placeholder) found
      if B8.null found
        then die ("golem-embed-commit: no line to replace in " <> input)
        else
          if null commit
            then B8.writeFile output source
            else
              if length commit `elem` [40, 64] && all (`elem` ("0123456789abcdef" :: String)) commit
                then B8.writeFile output (before <> "golemCommit = Just \"" <> B8.pack commit <> "\"" <> rest)
                else die "golem-embed-commit: GOLEM_COMMIT is not a full commit ID in lower-case hexadecimal"
    _ -> die "usage: golem-embed-commit MODULE INPUT OUTPUT"
  where
    placeholder = "golemCommit = Nothing"
