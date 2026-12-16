{- | The projects of one language server connection (root ADR 0595): the
registered workspace folders, the project that answers for each open
document, and the generation of each live project. Everything here is
pure; the server gathers the facts about the disk ('Facts') and carries
out the 'Change' that 'reconcile' returns.
-}
module Golem.Lsp.Projects
  ( Owner (..),
    ownerRoot,
    Facts (..),
    Registry (..),
    Change (..),
    Stamp (..),
    emptyRegistry,
    within,
    ancestors,
    changeFolders,
    scopesOf,
    ownerOf,
    reconcile,
    openDocument,
    closeDocument,
    stampOf,
    liveEpoch,
  )
where

import Data.List (find, isPrefixOf, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import System.FilePath (splitDirectories, takeDirectory, takeExtension)

-- | Who answers for a document: a project root, or the document alone.
data Owner
  = -- | the directory that has manifest.toml
    Project !FilePath
  | -- | a .gm or .emet in a registered folder that no project contains
    Standalone !FilePath
  deriving stock (Eq, Ord, Show)

-- | The directory the owner's workspace opens at.
ownerRoot :: Owner -> FilePath
ownerRoot = \case
  Project r -> r
  Standalone d -> takeDirectory d

{- | What the server read from the disk: the directories that have
manifest.toml, and the documents whose real path (after symbolic links)
leaves every registered scope.
-}
data Facts = Facts
  { fcManifests :: !(Set FilePath),
    fcEscaped :: !(Set FilePath)
  }
  deriving stock (Eq, Show)

-- | The registered folders, the owner of each open document, and the generation of each live owner.
data Registry = Registry
  { rgFolders :: !(Set FilePath),
    rgDocs :: !(Map FilePath (Maybe Owner)),
    rgLive :: !(Map Owner Int),
    rgNext :: !Int
  }
  deriving stock (Eq, Show)

-- | What the server has to do after a 'reconcile'.
data Change = Change
  { -- | owners that are no longer live: their state is released and their diagnostics withdrawn
    chDropped :: ![Owner],
    -- | owners that became live
    chStarted :: ![Owner],
    -- | open documents whose owner changed: the document, the old and the new owner
    chMoved :: ![(FilePath, Maybe Owner, Maybe Owner)]
  }
  deriving stock (Eq, Show)

-- | The owner of a document and that owner's generation, when an answer was computed.
data Stamp = Stamp !Owner !Int
  deriving stock (Eq, Show)

emptyRegistry :: Registry
emptyRegistry = Registry Set.empty Map.empty Map.empty 0

-- | Whether the path is the base or below it, by whole directory components.
within :: FilePath -> FilePath -> Bool
within base path = splitDirectories base `isPrefixOf` splitDirectories path

-- | The path and each directory above it, the nearest first.
ancestors :: FilePath -> [FilePath]
ancestors p = p : if parent == p then [] else ancestors parent
  where
    parent = takeDirectory p

{- | One @workspace/didChangeWorkspaceFolders@: the removals, then the
additions. The same directory is one folder.
-}
changeFolders :: [FilePath] -> [FilePath] -> Set FilePath -> Set FilePath
changeFolders removed added folders = foldr Set.insert (foldr Set.delete folders removed) added

{- | The registered range of each folder: the nearest project that
contains the folder, or the folder itself.
-}
scopesOf :: Facts -> Set FilePath -> Set FilePath
scopesOf facts = Set.map (\f -> fromMaybe f (find (`Set.member` fcManifests facts) (ancestors f)))

{- | The owner of a document: the deepest project root that contains it in
the registered range; a .gm or .emet no project contains stands alone;
anything else, or a path out of the range, has none.
-}
ownerOf :: Facts -> Set FilePath -> FilePath -> Maybe Owner
ownerOf facts folders doc
  | doc `Set.member` fcEscaped facts = Nothing
  | otherwise = case sortOn (length . splitDirectories) [s | s <- Set.toList (scopesOf facts folders), within s doc] of
      [] -> Nothing
      top : _ -> case find (`Set.member` fcManifests facts) (takeWhile (within top) (ancestors (takeDirectory doc))) of
        Just r -> Just (Project r)
        Nothing
          | takeExtension doc `elem` [".gm", ".emet"] -> Just (Standalone doc)
          | otherwise -> Nothing

{- | The owners again after the folders, the open documents or the disk
changed. A project stays live while the registered range contains it;
a project a folder lies in is live from the registration; another
project becomes live when a document it owns opens; a document alone is
live while it is open. A dropped owner that comes back gets a new
generation.
-}
reconcile :: Facts -> Registry -> (Registry, Change)
reconcile facts reg = (reg', Change dropped started moved)
  where
    folders = rgFolders reg
    scopes = scopesOf facts folders
    owners = Map.mapWithKey (\d _ -> ownerOf facts folders d) (rgDocs reg)
    inScope r = any (`within` r) (Set.toList scopes)
    keep = \case
      Project r -> r `Set.member` fcManifests facts && inScope r
      Standalone d -> Map.lookup d owners == Just (Just (Standalone d))
    wanted =
      Set.fromList ([Project s | s <- Set.toList scopes, s `Set.member` fcManifests facts] <> catMaybes (Map.elems owners))
        <> Set.filter keep (Map.keysSet (rgLive reg))
    kept = Map.filterWithKey (\o _ -> o `Set.member` wanted) (rgLive reg)
    started = [o | o <- Set.toList wanted, not (o `Map.member` kept)]
    fresh = Map.fromList (zip started [rgNext reg ..])
    dropped = [o | o <- Map.keys (rgLive reg), not (o `Set.member` wanted)]
    moved = [(d, old, new) | (d, new) <- Map.toList owners, let old = Map.findWithDefault Nothing d (rgDocs reg), old /= new || maybe False (`elem` dropped) old]
    reg' = reg {rgDocs = owners, rgLive = Map.union kept fresh, rgNext = rgNext reg + length started}

-- | A document the client opened; its owner is decided by the next 'reconcile'.
openDocument :: FilePath -> Registry -> Registry
openDocument d reg = reg {rgDocs = Map.insertWith (\_ old -> old) d Nothing (rgDocs reg)}

-- | A document the client closed.
closeDocument :: FilePath -> Registry -> Registry
closeDocument d reg = reg {rgDocs = Map.delete d (rgDocs reg)}

-- | The owner of an open document and its generation now.
stampOf :: Registry -> FilePath -> Maybe Stamp
stampOf reg d = do
  o <- Map.findWithDefault Nothing d (rgDocs reg)
  Stamp o <$> Map.lookup o (rgLive reg)

-- | The generation of a live owner.
liveEpoch :: Registry -> Owner -> Maybe Int
liveEpoch reg o = Map.lookup o (rgLive reg)
