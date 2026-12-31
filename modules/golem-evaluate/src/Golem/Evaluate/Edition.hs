{- | An edition of a book (root ADR 0848): a publication with output sets
another book of the same manuscripts, with folders of its own, and is told
where it and the book of manifest.toml part.
-}
module Golem.Evaluate.Edition
  ( Edition (..),
    RootManifest (..),
    buildDirOf,
    editionFile,
    encodeEdition,
    decodeEdition,
    editionNotices,
    chapterPaths,
    adjustmentCode,
  )
where

import Data.Aeson qualified as Aeson
import Data.Aeson.Encoding qualified as Json
import Data.Aeson.Types (parseMaybe)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Either (fromRight)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Eval.File.Context (Overrides, Space (..), callsBuiltin, noOverrides)
import Golem.Parser.AST qualified as A
import Golem.Project
import Golem.Project.Paths (normalizeRelative)
import Golem.Project.Publication (EditionName)
import Golem.Syntax

-- | The manifest.toml of the root as an edition is compared with it.
data RootManifest
  = -- | the edition reads it too
    SameManifest
  | -- | the edition has a manifest of its own
    OtherManifest !Manifest
  | -- | it cannot be read, and nothing is compared
    NoRootManifest

data Edition = Edition
  { edName :: !EditionName,
    -- | the publication file, from the root of the project
    edPublication :: !FilePath,
    -- | the manifest that the publication chose
    edManifest :: !(Maybe FilePath),
    edRoot :: !RootManifest
  }

-- | The folder of the outputs of a build.
buildDirOf :: Maybe EditionName -> FilePath
buildDirOf = maybe "build" (\name -> "build/editions/" <> T.unpack (pdfOutputNameText name))

-- | The file that names the publication file whose outputs are in the folder of an edition.
editionFile :: EditionName -> FilePath
editionFile name = buildDirOf (Just name) <> "/edition.json"

encodeEdition :: FilePath -> BL.ByteString
encodeEdition publication =
  Json.encodingToLazyByteString (Json.pairs (Json.pair "version" (Json.int 1) <> Json.pair "publication" (Json.string publication))) <> "\n"

-- | The publication file of edition.json, or Nothing for other bytes.
decodeEdition :: BS.ByteString -> Maybe FilePath
decodeEdition bytes = Aeson.decodeStrict' bytes >>= parseMaybe (Aeson.withObject "edition.json" (Aeson..: "publication"))

-- | The notice of the adjustments by hand, which golem preflight leaves out.
adjustmentCode :: Text
adjustmentCode = "G03441"

{- | What an edition and manifest.toml have apart: the sheets of one alone and
the order of the others (G03440), the adjustments by hand in each sheet that
both have (G03441) and one metadata.id for two books (G03442). The overrides
are the commands that a file calls instead of the built-in ones.
-}
editionNotices :: Map FileId Overrides -> Edition -> Project -> [Diagnostic]
editionNotices overrides edition project = case edRoot edition of
  NoRootManifest -> []
  SameManifest -> adjusted (const True)
  OtherManifest root ->
    let theirs = chapterPaths root
        here = Set.fromList ours
        there = Set.fromList theirs
        added = distinct [p | p <- ours, Set.notMember p there]
        missing = distinct [p | p <- theirs, Set.notMember p here]
        reordered = filter (`Set.member` there) ours /= filter (`Set.member` here) theirs
     in [ (diagnostic "G03440" Notice (at ["chapters"]) ("シートの並びがルートの manifest.toml と違います。" <> T.concat parts))
            { diagFacts = [("only-in-edition", FactTexts (map T.pack added)), ("only-in-root", FactTexts (map T.pack missing)), ("order-differs", FactBool reordered)]
            }
        | let parts =
                ["このエディションだけのシート: " <> names added <> "。" | not (null added)]
                  <> ["このエディションにないシート: " <> names missing <> "。" | not (null missing)]
                  <> ["共通のシートの順が違います。" | reordered],
          not (null parts)
        ]
          <> adjusted (`Set.member` there)
          <> [ diagnostic "G03442" Warning (at ["metadata", "id"]) "metadata.id がルートの manifest.toml と同じです。別の本なので、新しい値にします"
             | mdId (manifestMetadata manifest) == mdId (manifestMetadata root)
             ]
  where
    manifest = projectManifest project
    ours = chapterPaths manifest
    at = fromMaybe (mkSpan (projectManifestFile project) 0 0) . manifestValueSpan (projectManifestFile project) (projectManifestText project)
    names = T.intercalate "、" . map T.pack
    adjusted shared =
      [ (diagnostic adjustmentCode Notice first ("ルートの manifest.toml と共通のシートに、手で入れた改ページや行数の調整が " <> T.pack (show (length sites)) <> " 個あります。どちらの本にも適用されます"))
          { diagFacts = [("count", FactInt (toInteger (length sites)))]
          }
      | fid <- distinct [fid | ((fid, _), path) <- zip (projectChapters project) ours, shared path],
        Just file <- [Map.lookup fid (projectSources project)],
        let sites = adjustments (callsBuiltin (Map.findWithDefault noOverrides fid overrides) BlockSpace) (sfAst file),
        first : _ <- [sites]
      ]

-- | The chapter files of a manifest in their order, normalised.
chapterPaths :: Manifest -> [FilePath]
chapterPaths m = [fromRight p (normalizeRelative p) | (p, _, _) <- chapterFiles (manifestChapters m)]

-- | Each element once, where it is first.
distinct :: (Ord a) => [a] -> [a]
distinct = go Set.empty
  where
    go _ [] = []
    go seen (x : xs)
      | Set.member x seen = go seen xs
      | otherwise = x : go (Set.insert x seen) xs

{- | The places of the commands that move the breaks of the pages and the
columns by hand, in the order of the file.
-}
adjustments :: (Text -> Int -> Bool) -> A.File -> [SrcSpan]
adjustments calls (A.File _ blocks) = concatMap block blocks
  where
    block (A.Located sp b) = case b of
      A.BlockCommand (A.Located at name) _ _ body -> [sp | name `elem` counted, calls name (spanStart at)] <> concatMap block body
      A.Attributed commands target -> concatMap block commands <> foldMap block target
      A.Fenced _ body -> concatMap block body
      A.Quoted body -> concatMap block body
      A.ProseFence body -> concatMap block body
      A.BulletList items -> concatMap (concatMap block) items
      A.OrderedList items -> concatMap (concatMap block) items
      A.DefList groups -> concatMap (concatMap (concatMap block) . A.dgDefs) groups
      _ -> []
    counted = ["page-break", "column-break", "page-lines", "need-lines", "no-page-break"]
