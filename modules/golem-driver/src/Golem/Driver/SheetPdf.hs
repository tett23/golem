{- | The PDF of one sheet of a book that is evaluated already, for the
screen (root ADR 0830). It is written with its layout map to the folder
given and nowhere else, and nothing is kept between two of them.
-}
module Golem.Driver.SheetPdf
  ( SheetRequest (..),
    SheetOutcome (..),
    PagesAre (..),
    buildSheetPdf,
    loadPageValues,

    -- * For the PDF of the book
    withTexts,
    messageOf,
    replaceTogether,
  )
where

import Control.Exception (IOException, catch, evaluate, mask_, onException, try)
import Control.Monad (when)
import Data.ByteString qualified as BS
import Data.Foldable (for_)
import Data.List (elemIndex)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..))
import Golem.Doc.IR (Document (..))
import Golem.Driver
import Golem.Driver.FontApproval (frozenFiles)
import Golem.Driver.PageValues
import Golem.Driver.Version (golemVersion)
import Golem.Layout.PageLabel (PageLabel (..), pageLabelText)
import Golem.Preflight.View (FontView (..), View (..))
import Golem.Project
import Golem.Project.Files (Files (..))
import Golem.Project.Style.Fonts (FontFile (..), fontFilesWithLicenses)
import Golem.Project.Style.Types (FontRole (..), Style (..), UnicodeFontRule (..))
import Golem.Syntax
import Golem.Typeset (PreparedPdf (..))
import Golem.Typeset.BookPages (BookPages (..), SheetPages (..), noPages, sheetInput)
import Golem.Typeset.Draw (SourceMapUse (..), preparePdfOutputsWithSourceMapTimed)
import Golem.Unicode.Undecided (withQuestionMarks)
import System.Directory (createDirectoryIfMissing, doesFileExist, removeFile, renameFile)
import System.FilePath ((</>))
import System.IO.Temp (withTempDirectory)

data SheetRequest = SheetRequest
  { -- | the folder of the project
    srRoot :: !FilePath,
    -- | the files that the evaluation read, with the settings of the publication chosen (root ADR 0848)
    srFiles :: !Files,
    -- | the texts of the editor, over those files
    srTexts :: !(Map FilePath Text),
    -- | the sheet, as a path of the project
    srSheet :: !FilePath,
    -- | where the PDF and its layout map go
    srOutputDir :: !FilePath,
    -- | what the last build of the whole book recorded
    srPageValues :: !(Maybe PageValues),
    -- | the fonts that may be used, by their SHA-256 and their faces
    srApproved :: !(Set.Set (Text, Int))
  }

-- | How the page numbers of the rest of the book are known.
data PagesAre = PagesCurrent | PagesProvisional | PagesNone
  deriving stock (Eq, Show)

data SheetOutcome
  = SheetBuilt
      { soPdf :: !FilePath,
        soLayoutMap :: !FilePath,
        -- | the place of the first page in the book and its number as written
        soFirstPage :: !(Int, Text),
        soPages :: !PagesAre,
        -- | whether the sheet starts where the last layout of the whole book put it
        soPlaceKnown :: !Bool
      }
  | -- | the fonts to approve first; nothing is written
    SheetNeedsFonts ![PlannedFont]

-- | The PDF of the sheet, or why there is none; a file that is there stays then as it is.
buildSheetPdf :: SheetRequest -> Evaluated -> IO (Either [Text] SheetOutcome)
buildSheetPdf request e = do
  (files, _, _) <- frozenFiles (withTexts (srTexts request) (srFiles request))
  let opts = (defaultOptions (srRoot request)) {optFiles = files, optSourceMap = True}
      project = evProject e
      paths = Map.map (T.map (\c -> if c == '\\' then '/' else c) . T.pack . sfPath) (projectSources project)
      report = map (messageOf paths)
  prepared <- printInput opts e
  case (,) <$> prepared <*> maybe (Left []) Right (evBook e) of
    Left ds -> pure (Left (report ds))
    Right (input, book) -> do
      let documents = map docFile (bookDocs book)
          asked = listToMaybe [fid | (fid, sf) <- Map.toList (projectSources project), sfPath sf == srSheet request]
      case asked >>= \fid -> (fid,) <$> elemIndex fid documents of
        Nothing -> pure (Left ["原稿の一覧にないファイルです: " <> T.pack (srSheet request)])
        Just (fid, at) -> do
          inputs <- layoutInputs opts e (styleFonts (evStyle e))
          let recorded = srPageValues request
              (fonts, others) = (filter (isFont . fst) inputs, filter (not . isFont . fst) inputs)
              known = maybe noPages (pagesInBook paths book) recorded
              place = sheetPlace known documents at
              pagesAre = case recorded of
                Nothing -> PagesNone
                Just values
                  | sameInputs others fonts values -> PagesCurrent
                  | otherwise -> PagesProvisional
              declared = manifestTargets (projectManifest project)
              alone = sheetInput known (plFirstPage place) fid (plDocuments place) input
          rendered <- preparePdfOutputsWithSourceMapTimed WithSourceMap Set.empty Nothing Nothing True Nothing (pdfVersionFor declared False, pdfVersionFor declared True) [] golemVersion (optFonts opts) alone
          case rendered of
            Left ds -> pure (Left (report ds))
            Right ((output, _, view, _, _), uses) -> do
              wanted <- unapprovedFonts files (evStyle e) declared (srApproved request) uses
              case (wanted, [spFirst s | pages <- foldMap pure (pdfBookPages output), s <- bpSheets pages, spFile s == fid]) of
                (Left why, _) -> pure (Left [why])
                (Right missing@(_ : _), _) -> pure (Right (SheetNeedsFonts missing))
                (Right [], []) -> pure (Left ["組むと中身のあるページがありません: " <> T.pack (srSheet request)])
                (Right [], firstPage : _) -> do
                  pdf <- evaluate (pdfBytes output)
                  used <- layoutInputs opts e (map (T.unpack . fvPath) (vwFonts view))
                  let layoutMap = layoutMapFrom "final" e pdf view used
                  _ <- evaluate layoutMap
                  -- the map first, so that a PDF is never there without its own
                  replaceTogether (srOutputDir request) [("layout-map.json", layoutMap), ("sheet.pdf", pdf)]
                  let placed name = srOutputDir request </> name
                  pure (Right (SheetBuilt (placed "sheet.pdf") (placed "layout-map.json") (plIndex firstPage, withQuestionMarks (pageLabelText firstPage)) pagesAre (plKnown place)))
  where
    isFont = ("font:" `T.isPrefixOf`)

-- | A diagnostic as the reason of a request that failed, with the name of its file.
messageOf :: Map FileId Text -> Diagnostic -> Text
messageOf paths d =
  let DiagnosticCode code = diagCode d
   in code <> maybe "" (" " <>) (Map.lookup (spanFile (diagSpan d)) paths) <> ": " <> diagMessage d

-- | What a page-values.json records; Nothing when it cannot be read.
loadPageValues :: FilePath -> IO (Maybe PageValues)
loadPageValues path = do
  bytes <- try (BS.readFile path) :: IO (Either IOException BS.ByteString)
  pure (either (const Nothing) readPageValues bytes)

-- | The files of the project with the texts of the editor in place of theirs.
withTexts :: Map FilePath Text -> Files -> Files
withTexts texts files =
  files
    { filesRead = \path -> maybe (filesRead files path) (pure . TE.encodeUtf8) (Map.lookup path texts),
      filesSize = \path -> maybe (filesSize files path) (pure . toInteger . BS.length . TE.encodeUtf8) (Map.lookup path texts)
    }

-- | Every font file that a style names.
styleFonts :: Style -> [FilePath]
styleFonts style = Set.toList . Set.fromList $ map ffPath (fontFilesWithLicenses style) <> [ufFont rule | role <- Map.elems (stFonts style), rule <- frUnicodeFonts role]

{- | Files put in a folder together: all are written beside those that are
there before any takes its place, and when one cannot, those that have are
put back.
-}
replaceTogether :: FilePath -> [(FilePath, BS.ByteString)] -> IO ()
replaceTogether dir files = do
  createDirectoryIfMissing True dir
  withTempDirectory dir ".golem-sheet-" $ \temp -> do
    let new name = temp </> ("new-" <> name)
        old name = temp </> ("old-" <> name)
        move = renameWithRetry platformRetryDelays renameFile
        replace [] = pure ()
        replace (name : rest) = do
          exists <- doesFileExist (dir </> name)
          when exists (move (dir </> name) (old name))
          let restore = if exists then move (old name) (dir </> name) else removeFile (dir </> name) `catch` \(_ :: IOException) -> pure ()
          (move (new name) (dir </> name) >> replace rest) `onException` restore
    for_ files $ \(name, bytes) -> BS.writeFile (new name) bytes
    mask_ (replace (map fst files))
