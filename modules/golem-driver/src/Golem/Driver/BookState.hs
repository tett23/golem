{- | What a build of the whole book for a process that stays gives beside its
files (root ADR 0896).
-}
module Golem.Driver.BookState
  ( BookState (..),
    BookOutput (..),
  )
where

import Data.ByteString (ByteString)
import Data.Map.Strict (Map)
import Golem.Driver.LayoutMap (MapKept)
import Golem.Pdf (StreamsKept)
import Golem.Syntax (Diagnostic, FileId, SourceInfo)
import Golem.Typeset (FontsKept, LayoutKept, PageHashes, PagesKept, PdfFontUse)

{- | What a build leaves for the next of the same book, each part of the
package that makes and reads it. It holds no part of the state before it.
-}
data BookState = BookState
  { bsFonts :: !FontsKept,
    bsLayout :: !LayoutKept,
    bsPages :: !PagesKept,
    bsStreams :: !StreamsKept,
    bsMap :: !MapKept
  }

-- | The files of a book, with the fonts that the PDF embeds and the warnings and the notices. The bytes are made when they are read.
data BookOutput = BookOutput
  { boPdf :: ByteString,
    boLayoutMap :: ByteString,
    -- | pages.json
    boPages :: ByteString,
    -- | page-values.json
    boPageValues :: ByteString,
    boPageCount :: !Int,
    boFonts :: ![PdfFontUse],
    -- | what the pages look like, of a build that leaves a state (root ADR 0897)
    boPageHashes :: !(Maybe PageHashes),
    boDiagnostics :: ![Diagnostic],
    -- | where the diagnostics point
    boSources :: !(Map FileId SourceInfo)
  }
