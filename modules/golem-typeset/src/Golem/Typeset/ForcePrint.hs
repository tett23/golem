{- | The errors that golem build --force-print passes (root ADR 0798): those
found after every page is drawn that leave the print as it is. A code joins
the list by an ADR only, after its source shows that no page changes.
-}
module Golem.Typeset.ForcePrint
  ( ForceCode,
    forceCodes,
    forceCodeText,
    forcedCode,
    splitForced,
    isForced,
  )
where

import Data.Either (partitionEithers)
import Data.List (find)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Syntax

-- | An error that can be passed; there is no value for any other code.
data ForceCode
  = -- | G07107: content that is not in the structure tree
    ForceOrphans
  | -- | G07120: a link or a bookmark without its destination
    ForceDestinations
  | -- | G08134: a metric of a font that is not a terminating decimal
    ForceMetrics
  deriving stock (Bounded, Enum, Eq, Ord, Show)

forceCodes :: [ForceCode]
forceCodes = [minBound .. maxBound]

forceCodeText :: ForceCode -> Text
forceCodeText = \case
  ForceOrphans -> "G07107"
  ForceDestinations -> "G07120"
  ForceMetrics -> "G08134"

forcedCode :: Text -> Maybe ForceCode
forcedCode t = find ((== t) . forceCodeText) forceCodes

{- | The diagnostics that stop the PDF and the errors that are passed, as
warnings: those of the codes named. @declared@ is whether the PDF declares
PDF\/A or PDF\/UA, which content outside the structure tree and a link
without its destination would break, so these two then stop it.
-}
splitForced :: Bool -> Set ForceCode -> [Diagnostic] -> ([Diagnostic], [Diagnostic])
splitForced declared named = partitionEithers . map split
  where
    split d = case find (`Set.member` named) (codeOf d) of
      Just code
        | declared && code /= ForceMetrics -> Left d {diagMessage = diagMessage d <> "。pdfa か pdfua を宣言した本では --force-print で通しません。manifest.toml の [targets.pdf] の宣言を外せば通せます"}
        | otherwise -> Right d {diagSeverity = Warning, diagMessage = "強制出力: " <> diagMessage d <> lost code, diagFacts = diagFacts d <> [("forced", FactBool True)]}
      Nothing -> Left d
    -- a note in the base of a ruby is reported by these two, and its mark is not on the page, a known defect
    lost code = if code == ForceMetrics then "" else "。ルビの親文字の中に注を書いた本では、注の印が紙面から欠けるので、入稿せずに注をルビの外へ移してください"
    codeOf d = let DiagnosticCode c = diagCode d in forcedCode c

-- | Whether 'splitForced' passed the diagnostic.
isForced :: Diagnostic -> Bool
isForced d = lookup "forced" (diagFacts d) == Just (FactBool True)
