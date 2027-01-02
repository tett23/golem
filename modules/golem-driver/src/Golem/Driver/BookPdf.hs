{- | The PDF for print of a whole book for a process that stays (root ADR
0896): the files of @golem build --target pdf --no-notices --source-map@ of a
book that is evaluated, taking from the build before it what is the same.
-}
module Golem.Driver.BookPdf
  ( BookRequest (..),
    buildBook,
    BookOutput (..),
    BookState,

    -- * Written for a request
    BookPdfRequest (..),
    BookPdfOutcome (..),
    buildBookPdf,
    PageHashes (..),
  )
where

import Control.Exception (evaluate)
import Data.ByteString qualified as BS
import Data.Foldable (for_)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver
import Golem.Driver.BookState
import Golem.Driver.FontApproval (frozenFiles)
import Golem.Driver.SheetPdf (messageOf, replaceTogether, withTexts)
import Golem.Project
import Golem.Project.Files (Files)
import Golem.Syntax
import Golem.Syntax.Reuse (Reuse)
import Golem.Typeset (PageHashes (..))
import System.FilePath ((</>))

data BookRequest = BookRequest
  { -- | the folder of the project
    brRoot :: !FilePath,
    -- | the files that the evaluation read
    brFiles :: !Files,
    -- | the file of the publication from the root (root ADR 0848)
    brPublication :: !(Maybe FilePath),
    -- | told of the stages
    brTimings :: !(Maybe TimingsObserver)
  }

{- | The files of the book, or the diagnostics with the errors that stop it.
The bytes and the state are evaluated when it returns. The state is whole and
of this build: after an exception or an error the caller still has the one it
gave.
-}
buildBook :: Reuse BookState -> BookRequest -> Evaluated -> IO (Either [Diagnostic] (BookOutput, Maybe BookState))
buildBook reuse request e = do
  (result, held) <- buildForCaller reuse options e
  let found = brDiagnostics result
  case held of
    Just (made, after) | not (hasErrors found) -> do
      for_ [boPdf made, boLayoutMap made, boPages made, boPageValues made] (evaluate . BS.length)
      state <- traverse evaluate after
      pure (Right (made {boDiagnostics = found, boSources = brSources result}, state))
    _ -> pure (Left found)
  where
    options =
      (defaultOptions (brRoot request))
        { optFiles = brFiles request,
          optPublication = brPublication request,
          optNoNotices = True,
          optTimings = brTimings request
        }

-- | What golem/bookPdf asks for (root ADR 0897).
data BookPdfRequest = BookPdfRequest
  { bqBook :: !BookRequest,
    -- | the texts of the editor, over the files
    bqTexts :: !(Map FilePath Text),
    -- | where the four files go
    bqOutputDir :: !FilePath,
    -- | the fonts that may be used, by their SHA-256 and their faces
    bqApproved :: !(Set.Set (Text, Int))
  }

data BookPdfOutcome
  = BookPdfBuilt
      { bpoPdf :: !FilePath,
        bpoLayoutMap :: !FilePath,
        bpoPages :: !FilePath,
        bpoPageValues :: !FilePath,
        bpoHashes :: !PageHashes,
        -- | the diagnostics as @golem --json build@ writes them
        bpoDiagnostics :: !Text
      }
  | -- | the fonts to approve first; nothing is written
    BookPdfNeedsFonts ![PlannedFont]

{- | The files of the book in the folder asked for, or why there are none;
those that are there stay then as they are.
-}
buildBookPdf :: Reuse BookState -> BookPdfRequest -> Evaluated -> IO (Either [Text] (BookPdfOutcome, Maybe BookState))
buildBookPdf reuse request e = do
  (files, _, _) <- frozenFiles (withTexts (bqTexts request) (brFiles book))
  built <- buildBook reuse book {brFiles = files} e
  case built of
    Left ds -> pure (Left (map (messageOf paths) (filter isError ds)))
    Right (made, after) -> do
      wanted <- unapprovedFonts files (evStyle e) (manifestTargets (projectManifest project)) (bqApproved request) (boFonts made)
      case (wanted, boPageHashes made) of
        (Left why, _) -> pure (Left [why])
        (Right missing@(_ : _), _) -> pure (Right (BookPdfNeedsFonts missing, Nothing))
        (Right [], Nothing) -> pure (Left ["ページの比べかたがありません"])
        (Right [], Just hashes) -> do
          _ <- evaluate (foldr seq () (phPages hashes))
          -- the PDF last, so that it is never there without the files that tell of it
          replaceTogether (bqOutputDir request) [(layoutMapName, boLayoutMap made), (pagesName, boPages made), (pageValuesName, boPageValues made), (pdfName, boPdf made)]
          pure (Right (BookPdfBuilt (placed pdfName) (placed layoutMapName) (placed pagesName) (placed pageValuesName) hashes (renderJson (boSources made) (boDiagnostics made)), after))
  where
    book = bqBook request
    project = evProject e
    paths = Map.map (T.map (\c -> if c == '\\' then '/' else c) . T.pack . sfPath) (projectSources project)
    placed name = bqOutputDir request </> name
    pdfName = "book.pdf"
    layoutMapName = "layout-map.json"
    pagesName = "pages.json"
    pageValuesName = "page-values.json"
