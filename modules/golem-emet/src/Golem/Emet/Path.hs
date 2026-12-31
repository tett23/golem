{- | The paths of .emet: those of the requirement @file@, from the root of
the project (docs/adr/0161), and those of @import@, from the file that
writes them (root ADR 0890). The check is lexical, as golem-emet touches no
file system; the driver resolves the links of the files it reads.
-}
module Golem.Emet.Path
  ( normalizePath,
    importTarget,
    importPath,
  )
where

import Data.List (intercalate, isInfixOf, isPrefixOf)
import Data.Text (Text)
import System.FilePath (splitDirectories, takeDirectory, (</>))

{- | A path from the root of the project with @.@ and @..@ resolved:
absolute paths, URLs and paths that climb out of the root are errors
(G03003), with the words of the message.
-}
normalizePath :: FilePath -> Either Text FilePath
normalizePath p
  | "://" `isInfixOf` p = Left "URL は使えません"
  | "/" `isPrefixOf` p = Left "絶対パスは使えません"
  | otherwise = intercalate "/" . reverse <$> go [] (splitDirectories p)
  where
    go acc [] = Right acc
    go acc ("." : rest) = go acc rest
    go (_ : acc) (".." : rest) = go acc rest
    go [] (".." : _) = Left "プロジェクトルートの外を指しています"
    go acc (seg : rest) = go (seg : acc) rest

{- | The file that an @import@ names, from the root of the project: the path
counts from the directory of the file that writes it, @source@.
-}
importTarget :: FilePath -> FilePath -> Either Text FilePath
importTarget source written = normalizePath (takeDirectory source </> written)

{- | The shortest path with which @source@ imports @target@, both normalized
and from the root of the project.
-}
importPath :: FilePath -> FilePath -> FilePath
importPath source target = go (splitDirectories (takeDirectory source)) (splitDirectories target)
  where
    go (a : as) (b : bs) | a == b = go as bs
    go up down = intercalate "/" (map (const "..") (filter (/= ".") up) <> down)
