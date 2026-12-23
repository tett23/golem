{- | The plugins of a project in a Golem built without them (the flag
plugins of golem-evaluate off, docs/adr/0199, root ADR 0434): the wasm build. The names
and types are those of src-plugins/Golem/Evaluate/Plugins.hs; what that
module takes from golem-plugin is copied here, so that this build does
not depend on golem-plugin. A project without [plugins] and without
filters of plugins in [[filters]] loads as with plugins: no plugin, and
the filters of the .emet (docs/adr/0162). Any other gets G06106 at the
top of manifest.toml.
-}
module Golem.Evaluate.Plugins
  ( DescribedPlugins (dpSyntax),
    describePlugins,
    loadPlugins,
    LoadedPlugins (..),
    FunctionFilter,
    HostContext (..),
    defaultCacheDir,
    maxDataBytes,
  )
where

import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR (Document (..))
import Golem.Eval.File.Context (PluginHook (..), noPlugins)
import Golem.Eval.Functions (CommandHandler)
import Golem.Parser.Options (ParserOptions, noDelimiters)
import Golem.Project.Manifest
import Golem.Syntax

-- | As in src-plugins/Golem/Evaluate/Plugins.hs.
data LoadedPlugins = LoadedPlugins
  { lpHook :: !(Either [Diagnostic] PluginHook),
    lpWarnings :: ![Diagnostic],
    lpSources :: !(Map.Map FileId SourceInfo)
  }

-- | As in src-plugins/Golem/Evaluate/Plugins.hs.
type FunctionFilter = FilePath -> Text -> Maybe SrcSpan -> FilePath -> CommandHandler -> Document -> Maybe (Either [Diagnostic] (Document, [Diagnostic], CommandHandler))

-- | The type of golem-plugin, of the same form (docs/adr/0121).
data HostContext = HostContext
  { hcWritingMode :: !Text,
    hcVerticalNumbers :: !Text
  }
  deriving stock (Eq, Show)

-- | No cache: no plugin is read.
defaultCacheDir :: IO FilePath
defaultCacheDir = pure ""

-- | The value of golem-plugin (docs/adr/0105): the limit of [functions.requires] (docs/adr/0161).
maxDataBytes :: Int64
maxDataBytes = 64 * 1024 * 1024

-- | The filters of [[filters]] of the .emet over the document of a file, in their order (docs/adr/0162).
filtersOver :: FunctionFilter -> Manifest -> CommandHandler -> FilePath -> Document -> Either [Diagnostic] (Document, [Diagnostic], CommandHandler)
filtersOver functionFilter manifest commands0 path doc0 =
  foldl
    ( \acc f -> case acc of
        Left ds -> Left ds
        Right (doc, ws, h)
          | path `notElem` fdFiles f -> Right (doc, ws, h)
          | otherwise -> case fdSource f of
              FilterPlugin _ -> Right (doc, ws, h)
              FilterFunction emet -> case functionFilter emet (fdFilter f) (fdFilterSpan f) path h doc of
                Just (Left ds) -> Left ds
                Just (Right (doc', ws', h')) -> Right (doc', ws <> ws', h')
                Nothing -> Right (doc, ws, h)
    )
    (Right (doc0, [], commands0))
    (manifestFilters manifest)

-- | As in src-plugins/Golem/Evaluate/Plugins.hs, with no plugin read.
newtype DescribedPlugins = DescribedPlugins
  { dpSyntax :: Either (FileId -> [Diagnostic]) ParserOptions
  }

-- | The arguments of src-plugins/Golem/Evaluate/Plugins.hs; only the FileId of manifest.toml and the manifest are used.
describePlugins :: FilePath -> FilePath -> FileId -> Text -> Text -> Manifest -> IO DescribedPlugins
describePlugins _ _ mfid _ _ manifest = pure (DescribedPlugins (if Map.null (manifestPlugins manifest) then Right noDelimiters else Left (const [noPluginsHere mfid])))

{- | The arguments of src-plugins/Golem/Evaluate/Plugins.hs; only the FileId
of manifest.toml, the filters of the .emet and the manifest are used.
-}
loadPlugins :: DescribedPlugins -> FilePath -> Map.Map FilePath Text -> FileId -> Text -> FileId -> FileId -> HostContext -> FunctionFilter -> Manifest -> IO LoadedPlugins
loadPlugins _ _ _ mfid _ _ _ _ functionFilter manifest
  | Map.null (manifestPlugins manifest) && null [() | FilterDecl (FilterPlugin _) _ _ _ _ _ <- manifestFilters manifest] =
      pure (LoadedPlugins (Right noPlugins {phApplyFilters = filtersOver functionFilter manifest}) [] Map.empty)
  | otherwise =
      pure (LoadedPlugins (Left [noPluginsHere mfid]) [] Map.empty)

noPluginsHere :: FileId -> Diagnostic
noPluginsHere mfid = diagnostic "G06106" Error (mkSpan mfid 0 0) "このビルドの Golem にはプラグインの機能がありません"
