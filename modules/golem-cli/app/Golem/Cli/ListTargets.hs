-- | golem build --list-targets (root ADR 0774): the fixed names that --target takes.
module Golem.Cli.ListTargets (listTargets) where

import Data.Aeson (pairs, (.=))
import Data.Aeson.Encoding (encodingToLazyByteString, list, pair)
import Data.ByteString.Lazy.Char8 qualified as BL8
import Data.Text (Text)
import Data.Text.IO qualified as TIO
import Golem.Driver (Target, TargetDefault (..), targetCatalog, targetName)
import System.Exit (ExitCode (..))

-- | Writes the catalog of the targets, as one line of JSON or as a line for each target.
listTargets :: Bool -> IO ExitCode
listTargets json = do
  if json
    then BL8.putStrLn (encodingToLazyByteString (pairs ("version" .= (1 :: Int) <> pair "targets" (list target targetCatalog))))
    else mapM_ (TIO.putStrLn . line) targetCatalog
  pure ExitSuccess
  where
    target (t, made) = pairs ("name" .= targetName t <> "default" .= word made)

word :: TargetDefault -> Text
word = \case
  DefaultAlways -> "always"
  DefaultDeclared -> "declared"
  DefaultNever -> "never"

line :: (Target, TargetDefault) -> Text
line (t, made) =
  targetName t <> "\t" <> case made of
    DefaultAlways -> "既定で作る"
    DefaultDeclared -> "マニフェストに [targets." <> targetName t <> "] があれば既定で作る"
    DefaultNever -> "既定で作らない"
