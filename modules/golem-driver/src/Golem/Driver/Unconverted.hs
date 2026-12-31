{- | The outputs of a book with marks of what an import could not convert (root
ADR 0834): a build in dev that has some writes them under names that say so.
-}
module Golem.Driver.Unconverted
  ( isUnconverted,
    unconvertedStops,
    draftName,
    remainingFile,
    remainingText,
    draftSummary,
  )
where

import Data.List (nub, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Syntax
import Golem.Syntax.Text (tshow)
import System.FilePath (splitExtension)

-- | Whether the diagnostic is that of a mark left in the manuscript.
isUnconverted :: Diagnostic -> Bool
isUnconverted d = diagCode d == DiagnosticCode "G02827"

-- | The diagnostic of a mark as an error, for a build with --force-print in any profile.
unconvertedStops :: Diagnostic -> Diagnostic
unconvertedStops d
  | isUnconverted d = d {diagSeverity = Error}
  | otherwise = d

-- | The name of an output of a book that has the diagnostics: @-unconverted@ before its extension when marks are left.
draftName :: [Diagnostic] -> FilePath -> FilePath
draftName ds path
  | any isUnconverted ds = let (base, extension) = splitExtension path in base <> "-unconverted" <> extension
  | otherwise = path

-- | The file beside the outputs whose names other files link to, HTML and Markdown.
remainingFile :: FilePath
remainingFile = "UNCONVERTED.txt"

{- | The text of 'remainingFile': a line for each mark left, with its place in
the manuscript.
-}
remainingText :: Map FileId SourceInfo -> [Diagnostic] -> Text
remainingText sources ds =
  T.unlines (summaryLine (length marks) : "" : map line marks)
  where
    marks = nub (sortOn diagSpan (filter isUnconverted ds))
    line d = maybe "" (place (diagSpan d)) (Map.lookup (spanFile (diagSpan d)) sources) <> diagMessage d
    place sp source =
      let LineCol row column = offsetToLineCol (siLines source) (spanStart sp)
       in T.pack (siPath source) <> ":" <> tshow (row + 1) <> ":" <> tshow (column + 1) <> ": "

{- | The last line of a build that wrote outputs of a book with marks left, in
the human format. Not a notice, so --no-notices keeps it.
-}
draftSummary :: [FilePath] -> [Diagnostic] -> Maybe Text
draftSummary written ds = case length (filter isUnconverted ds) of
  n | n > 0, not (null written) -> Just (summaryLine n)
  _ -> Nothing

summaryLine :: Int -> Text
summaryLine n = "書きかけの出力: 変換できなかった箇所が " <> tshow n <> " 件残っています。提出には使えません"
