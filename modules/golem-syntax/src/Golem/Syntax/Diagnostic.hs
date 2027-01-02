module Golem.Syntax.Diagnostic
  ( Severity (..),
    DiagnosticCode (..),
    Diagnostic (..),
    Fix (..),
    Fact (..),
    Profile (..),
    diagnostic,
    settleDiagnostic,
    madeHereMessage,
    isCodeShape,
    codeShapeWording,
    notice,
    noticeCodes,
    silenceNotices,
    infoDiagnostic,
    infoCodes,
    dropInfo,
    silenceInfo,
    isError,
    hasErrors,
    adjustForProfile,
    sortDiagnostics,
    finishDiagnostics,
    plainRanges,
    profileDependentCodes,
    preflightCodes,
  )
where

import Control.DeepSeq (NFData)
import Data.Bifunctor (first)
import Data.Char (isDigit)
import Data.List (sortOn)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Span

{- | A notice is below a warning (golem-syntax ADR 0002): something the
author may want to know, which needs no fixing. An info is below a notice
(docs/adr 0104): a record of what the processor did by the rules, which the
author need not know, given with --verbose only. Neither changes the exit
code, and only notices and infos can be silenced.
-}
data Severity = Error | Warning | Notice | Info
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | @G@ followed by five digits (docs/adr 0061). The upper two digits name
the source (01 syntax, 02 eval, 03 project, 04 document, 05 lint, 06 plugin,
07 layout, 08 output, 09 preflight); the lower three are the number in it.
Numbers 000 to 099 are the codes of four digits written with a 0 inserted;
new codes take 100 to 999. A code is never reused for another meaning.

The codes of .emet, the language of functions, are @E@ followed by five
digits in the same form (docs/adr/0160): 01 syntax, 02 names and types, 03
the exhaustiveness of patterns, 04 the limits of evaluation and cycles; the
numbers in a stage start at 100.
-}
newtype DiagnosticCode = DiagnosticCode Text
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Fix = Fix
  { fixTitle :: !Text,
    fixEdits :: ![(SrcSpan, Text)]
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A value a machine reads from a diagnostic (golem-cli ADR 0006): a page
number, a measured value, a path, whether --force-print passed the error
(root ADR 0798).
-}
data Fact = FactInt !Integer | FactText !Text | FactInts ![Integer] | FactTexts ![Text] | FactBool !Bool
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Diagnostic = Diagnostic
  { diagCode :: !DiagnosticCode,
    diagSeverity :: !Severity,
    diagSpan :: !SrcSpan,
    diagMessage :: !Text,
    diagRelated :: ![(SrcSpan, Text)],
    diagFixes :: ![Fix],
    -- | facts for machines (golem-cli ADR 0006); none is not written to JSON
    diagFacts :: ![(Text, Fact)]
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Profile = Dev | Prod
  deriving stock (Eq, Ord, Show)

{- | Whether a text has the form of a code: @G@ or @E@ and five digits
(docs/adr 0061, docs/adr/0160).
-}
isCodeShape :: Text -> Bool
isCodeShape t = T.length t == 6 && T.take 1 t `elem` ["G", "E"] && T.all isDigit (T.drop 1 t)

{- | How the messages on a text that is not 'isCodeShape' name the shape of
a code (docs/adr/0176). It is next to 'isCodeShape' so that a new prefix
changes both.
-}
codeShapeWording :: Text
codeShapeWording = "G か E の後に 5 桁の数字"

diagnostic :: Text -> Severity -> SrcSpan -> Text -> Diagnostic
diagnostic code sev sp msg = settleDiagnostic (Diagnostic (DiagnosticCode code) sev sp msg [] [] [])

{- | A diagnostic about a node a filter made (root ADR 0609): at a range the
node borrowed, with the construction position as one related position
('madeHereMessage'); at the construction position for a node without any
range. Other diagnostics are as they are, and so is one settled before.
-}
settleDiagnostic :: Diagnostic -> Diagnostic
settleDiagnostic d = case spanMade (diagSpan d) of
  Unmade -> d
  Borrowed c -> d {diagSpan = plainSpan (diagSpan d), diagRelated = diagRelated d <> [(plainSpan c, madeHereMessage)]}
  Placeless c -> d {diagSpan = plainSpan c}

-- | The message of the related position of a node a filter made (root ADR 0609).
madeHereMessage :: Text
madeHereMessage = "フィルタがこのノードを作った"

-- | A diagnostic of severity 'Notice'; its code must be in 'noticeCodes'.
notice :: Text -> SrcSpan -> Text -> Diagnostic
notice code = diagnostic code Notice

{- | The codes of the notices (golem-syntax ADR 0002), in one place as
'profileDependentCodes'. silence-notices of the manifest accepts these
only, and docs/diagnostics/ must agree with them (a golem-driver test).
-}
noticeCodes :: [DiagnosticCode]
noticeCodes =
  map
    DiagnosticCode
    [ "G02062", -- a @style-def overrides a style of style.toml or a built-in one
      "G02063", -- [tcy: ...] of ASCII digits only
      "G02064", -- an escaped space at the start of a line in a paragraph that keeps its lines
      "G02079", -- an escaped space at the end of a line in a paragraph that keeps its lines
      "G02094", -- @blank-line written in a row (docs/adr ADR 0046)
      "G03023", -- no style.toml
      "G03100", -- a zero indent of caption or sidenote (golem-driver ADR 0043)
      "G03120", -- no paragraph-separator in [source] (docs/adr/0193)
      "G03134", -- golem new kept an existing .gitignore (docs/adr/0273)
      "G03440", -- the sheets of an edition are not those of manifest.toml (root ADR 0848)
      "G03441", -- adjustments by hand in a sheet that an edition shares (root ADR 0848)
      "G04007", -- @number equal to the automatic number
      "G04008", -- page breaks at the very end of the book
      "G04009", -- @blank-line at the very end of the book (docs/adr ADR 0046)
      "G04011", -- @blank-line of as many lines as a page or more (docs/adr ADR 0047)
      "G05101", -- a line of a paragraph that starts with a number and a period (root ADR 0647)
      "G07030", -- a line of a code block wrapped (golem-driver ADR 0017)
      "G07039", -- a figure fitted to the column (golem-driver ADR 0034)
      "G07045", -- kenten with ruby, not drawn in the PDF (golem-driver ADR 0019)
      "G07046", -- a block with rules broken or a heading rule left out (golem-driver ADR 0027)
      "G07100", -- a heading taller than the rest of its column (golem-layout ADR 0020)
      "G07101", -- a dash of a double dash without ink, its lines not joined (docs/adr ADR 0172)
      "G07112", -- a paragraph of keep-all-lines broken, as an empty column does not hold it (docs/adr/0261)
      "G07113", -- a first or last part shorter than its keep, in an empty column (docs/adr/0261)
      "G07123", -- a soft hyphen without a letter on either side, not a break (docs/adr ADR 0272)
      "G07124", -- a soft hyphen in or next to text that does not break, not a break (docs/adr ADR 0272, ADR 0297)
      "G07126", -- the ink of JLReq's punctuation reaches the character next to it (docs/adr/0302)
      "G07133", -- a book part falls back after an empty retention unit fails (root ADR 0401)
      "G07151", -- low effective resolution in a print PDF (root ADR 0548)
      "G07153", -- possible moiré in a halftoned figure (root ADR 0574)
      "G07168", -- the screen PDF shows the alternate colors of the plates (root ADR 0660)
      "G07170", -- the box of a heading past the area of its grid lines (root ADR 0720)
      "G07171", -- a table broken where no break keeps keep-first-rows and keep-last-rows (root ADR 0646)
      "G08008", -- code in the body role without [fonts.code] (golem-driver ADR 0017)
      "G08139", -- a cluster with U+FE0E drawn in colour, its font without the text glyph (root ADR 0638)
      "G08168", -- a figure or a fill over the trim line of an edge that is dyed or gilded (root ADR 0845)
      "G08803", -- inline math taller or deeper than the line pitch (root ADR 0640)
      "G09122", -- a role of the plates of finishing without the values of the printer (root ADR 0838)
      "E02109" -- a binding of where of .emet that nothing uses (docs/adr/0160)
    ]

{- | The single place where notices are silenced: those whose codes are in
the set, or every notice with 'Nothing' (--no-notices). Errors and warnings
are always kept.
-}
silenceNotices :: Maybe (Set DiagnosticCode) -> [Diagnostic] -> [Diagnostic]
silenceNotices codes = filter keep
  where
    keep d = diagSeverity d /= Notice || maybe False (not . Set.member (diagCode d)) codes

-- | A diagnostic of severity 'Info'; its code must be in 'infoCodes'.
infoDiagnostic :: Text -> SrcSpan -> Text -> Diagnostic
infoDiagnostic code = diagnostic code Info

{- | The codes of the infos (docs/adr 0104), in one place as 'noticeCodes'.
silence-info of the manifest accepts these only, and docs/diagnostics/
must agree with them (a golem-driver test).
-}
infoCodes :: [DiagnosticCode]
infoCodes =
  [ DiagnosticCode "G01031", -- one block alone between ::: lines (root ADR 0459)
    DiagnosticCode "G02254", -- a zero-line run of @blank-line (Golem ADR 0345)
    DiagnosticCode "G05100", -- missing space at a comment boundary (docs/adr/0339)
    DiagnosticCode "G07047", -- blank lines dropped at the top of a column (docs/adr ADR 0046)
    DiagnosticCode "E05108" -- a requirement of a signature of .emet that its body does not use (docs/adr/0161)
  ]

-- | Drops every info: a run without --verbose (docs/adr 0104).
dropInfo :: [Diagnostic] -> [Diagnostic]
dropInfo = filter ((/= Info) . diagSeverity)

{- | Drops the infos whose codes are in the set (silence-info, docs/adr
0104). Diagnostics of the other severities are always kept.
-}
silenceInfo :: Set DiagnosticCode -> [Diagnostic] -> [Diagnostic]
silenceInfo codes = filter (\d -> diagSeverity d /= Info || not (Set.member (diagCode d) codes))

isError :: Diagnostic -> Bool
isError = (== Error) . diagSeverity

hasErrors :: [Diagnostic] -> Bool
hasErrors = any isError

{- | Codes whose severity depends on the profile: an error in prod, and in
dev the severity they are reported with, a warning but for G08100 of a
PDF/X-4, which is an error in every profile (golem-pdf ADR 0019).
-}
profileDependentCodes :: [DiagnosticCode]
profileDependentCodes =
  [ DiagnosticCode "G05004", -- unreferenced label
    DiagnosticCode "G03010", -- a font missing from HTML and EPUB (golem-project ADR 0004)
    DiagnosticCode "G08100", -- a character the font of the PDF has not (docs/adr 0081)
    DiagnosticCode "G08103", -- an OpenType feature the font of the PDF has not (docs/adr/0268)
    DiagnosticCode "G07127", -- caption indents that leave no character (docs/adr/0389)
    DiagnosticCode "G07128", -- sidenote indents that leave no character (docs/adr/0389)
    DiagnosticCode "G07139", -- text left past the last frame of a thread (root ADR 0674)
    DiagnosticCode "G01105", -- a conflict of Git in the lines of a code (root ADR 0853)
    DiagnosticCode "G02827" -- a mark of what an import could not convert (root ADR 0834)
  ]

{- | The codes of golem preflight whose severity the preflight rules decide:
G09002 to G09021 but G09005, retired (golem-pdf ADR 0008), G09107 to
G09109 (root ADR 0644), G09112, G09113, and G09114 of font integrity (root ADR 0676),
G09115 and G09116 of the redlines (root ADR 0678), G09117 of the plates
that no page paints (root ADR 0837), G09118 to G09121 of the plates of
finishing (root ADR 0838), and G09123 and G09124 of the die (root ADR 0843)
(golem-cli ADR 0006). They are neither notices nor profile-dependent, and
docs/diagnostics/ must agree with them (a golem-driver test).
-}
preflightCodes :: [DiagnosticCode]
preflightCodes =
  [DiagnosticCode (T.pack ("G090" <> pad n)) | n <- [2 .. 21 :: Int], n /= 5]
    <> map DiagnosticCode ["G09107", "G09108", "G09109", "G09112", "G09113", "G09114", "G09115", "G09116", "G09117", "G09118", "G09119", "G09120", "G09121", "G09123", "G09124"]
  where
    pad n = (if n < 10 then "0" else "") <> show n

-- | The single place where the build profile changes severities.
adjustForProfile :: Profile -> Diagnostic -> Diagnostic
adjustForProfile prof d
  | diagCode d `elem` profileDependentCodes =
      d {diagSeverity = if prof == Prod then Error else diagSeverity d}
  | otherwise = d

{- | The diagnostic with every range at the order 0 (root ADR 0810): the order
tells the nodes of a book apart, and nothing outside has it.
-}
plainRanges :: Diagnostic -> Diagnostic
plainRanges d =
  d
    { diagSpan = plain (diagSpan d),
      diagRelated = map (first plain) (diagRelated d),
      diagFixes = [f {fixEdits = map (first plain) (fixEdits f)} | f <- diagFixes d]
    }
  where
    plain sp = sp {spanNth = 0}

{- | The single place where a command finishes its list of diagnostics
(docs/adr 0104): the profile, then the notices silenced by silence-notices
or by --no-notices ('Nothing'), then the infos of silence-info, then every
info unless @verbose@ (--verbose), sorted. golem build, check, lint and
inspect all finish with it, so that each applies the same silencing at the
same point.
-}
finishDiagnostics :: Profile -> Maybe (Set DiagnosticCode) -> Set DiagnosticCode -> Bool -> [Diagnostic] -> [Diagnostic]
finishDiagnostics prof silenced silencedInfo verbose =
  sortDiagnostics
    . (if verbose then id else dropInfo)
    . silenceInfo silencedInfo
    . silenceNotices silenced
    . map (plainRanges . adjustForProfile prof . settleDiagnostic)

{- | Deterministic order: errors and warnings first, notices after them
(golem-syntax ADR 0002), infos last (docs/adr 0104); within each, the code,
then the file, the start, the end, the message and the rest (golem-syntax
ADR 0003). Errors and warnings are not told apart: they mix in the order of
their codes. The kept PDF of a build that wrote none is told of after all of
them (root ADR 0800).
-}
sortDiagnostics :: [Diagnostic] -> [Diagnostic]
sortDiagnostics ds = placeArguments orderedArguments codeOrder
  where
    codeOrder = sortOn codeKey ds
    -- Stable ties retain declaration order for missing arguments at one site.
    orderedArguments = sortOn argumentKey (filter isArgumentError ds)
    codeKey d =
      ( tier d,
        diagCode d,
        spanFile (diagSpan d),
        spanStart (diagSpan d),
        spanEnd (diagSpan d),
        diagMessage d,
        show (diagSeverity d, diagRelated d, diagFixes d, diagFacts d)
      )
    -- ADR 0351 I8 changes only the relative order of argument errors.
    -- Every other diagnostic keeps the order specified by ADR 0003.
    argumentKey d =
      ( tier d,
        spanFile (diagSpan d),
        spanStart (diagSpan d),
        argumentPriority (diagCode d),
        spanEnd (diagSpan d),
        diagCode d
      )
    argumentPriority = \case
      DiagnosticCode "G02119" -> 0 :: Int -- unknown name
      DiagnosticCode "G02077" -> 1 -- duplicate
      DiagnosticCode "G02121" -> 2 -- wrong type
      _ -> 3 -- missing positional argument
    isArgumentError d = diagCode d `elem` map DiagnosticCode ["G02119", "G02077", "G02121", "G02120"]
    placeArguments (a : as) (d : rest) | isArgumentError d = a : placeArguments as rest
    placeArguments as (d : rest) = d : placeArguments as rest
    placeArguments _ [] = []
    tier :: Diagnostic -> Int
    tier d = case diagSeverity d of
      _ | diagCode d == DiagnosticCode "G08157" -> 3
      Notice -> 1
      Info -> 2
      _ -> 0
