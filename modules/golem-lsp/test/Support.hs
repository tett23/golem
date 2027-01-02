-- | The helpers that the tests of golem-lsp share (docs/adr/0173).
module Support (codesOf, noTypesetters, renameAt, renameAtIO) where

import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Golem.Lsp.Features (Location, RenameError, RenameTargetIO (..), resolveRename, resolveRenameIO, runRename)
import Golem.Lsp.Server (Typesetters (..))
import Golem.Lsp.Workspace (Workspace, diagnosticsFor)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..))

-- | The codes of the diagnostics of a file of the workspace.
codesOf :: Workspace -> FilePath -> [Text]
codesOf ws p = [c | d <- fromMaybe [] (Map.lookup p (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]

-- | A server that sets no PDF.
noTypesetters :: Typesetters
noTypesetters = Typesetters Nothing Nothing

-- | Request the same resolution and edits as the LSP rename handler.
renameAt :: Workspace -> Maybe Text -> Maybe Text -> FilePath -> Int -> Text -> Either RenameError [(Location, Text)]
renameAt ws manifest style path off new = do
  target <- resolveRename ws manifest style path off
  runRename target new

-- | IO variant of 'renameAt', supporting @.emet@ files via @tett23/emet@.
renameAtIO :: Workspace -> Maybe Text -> Maybe Text -> FilePath -> Int -> Text -> IO (Either RenameError [(Location, Text)])
renameAtIO ws manifest style path off new = do
  res <- resolveRenameIO ws manifest style path off
  case res of
    Left err -> pure (Left err)
    Right target -> runRenameIO target new
