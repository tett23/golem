{- | What ktav is told to list the fonts of an output (root ADR 0895): the
fonts of the plan, the fonts inside the PDF figures placed, and the file
that the list is of.
-}
module Golem.Driver.FontBom
  ( FontBom (..),
    FigureFonts (..),
    figureFontsOf,
    encodeFontBomInput,
    encodePlannedFont,
  )
where

import Data.Aeson qualified as J
import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver.FontApproval
import Golem.Driver.Version (golemVersion)
import Golem.Pdf (FigureContent (..), ImportedPage (..), importedFontNames)
import Golem.Preflight.View (ImageView (..), PageView (..), View (..))
import Golem.Project.Files (Files)

-- | The list of the fonts of an output, before ktav writes it.
data FontBom = FontBom
  { -- | the target as in the plan
    fbTarget :: !Text,
    -- | the place of the list, from the root of the project or of the stage
    fbPath :: !FilePath,
    -- | the name and the SHA-256 of the PDF or the EPUB; nothing for HTML, which is not one file
    fbArtifact :: !(Maybe (Text, Text)),
    fbFonts :: ![PlannedFont],
    fbFigureFonts :: ![FigureFonts]
  }

-- | The fonts inside a PDF figure, which ktav does not see.
data FigureFonts = FigureFonts
  { -- | the target as in the plan
    ffTarget :: !Text,
    -- | from the root of the project
    ffFigure :: !FilePath,
    -- | of the file of the figure
    ffSha256 :: !Text,
    -- | each once, sorted
    ffNames :: ![Text]
  }

{- | The fonts of the PDF figures that the pages of an output draw, a figure
for each file with the names of all its pages placed. The images are those
of the book that are not files of the project.
-}
figureFontsOf :: Files -> Map Text BS.ByteString -> Text -> View -> IO (Either Text [FigureFonts])
figureFontsOf files images target view = fmap together . sequence <$> mapM figure (Map.toList byFile)
  where
    -- a page once, however often it is placed; an SVG figure whose colours were changed is a page too
    pages =
      Map.fromList
        [ ((ivPath image, ipPage page), page)
        | image <- concatMap pvImages (vwPages view),
          ".pdf" `T.isSuffixOf` T.toLower (ivPath image),
          VectorFigure page <- [ivContent image]
        ]
    byFile = Map.fromListWith Set.union [(path, Set.fromList (importedFontNames page)) | ((path, _), page) <- Map.toList pages]
    figure (source, names) = do
      let path = T.unpack source
      file <- maybe (readPlannedFile files path) (pure . Right . (path,)) (Map.lookup source images)
      pure $ (\(place, bytes) -> (place, (digest bytes, names))) <$> file
    together found =
      [ FigureFonts target path sha (Set.toAscList names)
      | (path, (sha, names)) <- Map.toAscList (Map.fromListWith (\(sha, a) (_, b) -> (sha, Set.union a b)) found)
      ]

-- | The standard input of ktav license bom.
encodeFontBomInput :: FontBom -> J.Value
encodeFontBomInput bom =
  J.object
    [ "version" J..= (1 :: Int),
      "target" J..= fbTarget bom,
      "generator" J..= J.object ["name" J..= ("golem" :: Text), "version" J..= golemVersion],
      "artifact" J..= fmap (\(name, sha) -> J.object ["name" J..= name, "sha256" J..= sha]) (fbArtifact bom),
      "fonts" J..= map encodePlannedFont (fbFonts bom),
      "figureFonts" J..= [J.object ["figure" J..= ffFigure f, "sha256" J..= ffSha256 f, "names" J..= ffNames f] | f <- fbFigureFonts bom]
    ]

-- | A font of a plan (root ADR 0591).
encodePlannedFont :: PlannedFont -> J.Value
encodePlannedFont f =
  J.object
    [ "target" J..= pfTarget f,
      "role" J..= pfRole f,
      "path" J..= pfPath f,
      "face" J..= pfFace f,
      "sha256" J..= pfSha256 f,
      "use" J..= pfUse f,
      "documents" J..= map encodeDocument (pfDocuments f)
    ]
  where
    encodeDocument d = J.object ["path" J..= pdPath d, "sha256" J..= pdSha256 d]
