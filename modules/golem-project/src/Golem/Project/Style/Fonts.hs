-- | Loading style.toml, its font files and the checks of the line pitch (root ADR 0497).
module Golem.Project.Style.Fonts
  ( loadStyle,
    fontFiles,
    FontFile (..),
    fontFilesWithLicenses,
    fontLicenseKeyDiagnostics,
    linePitchDiagnostics,
  )
where

import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Style.Checks
import Golem.Project.Style.Resolve
import Golem.Project.Style.Types
import Golem.Syntax
import Toml qualified
import Toml.Schema
import Prelude hiding (fail)

{- | Reads style.toml from the project root; a missing file means the
defaults. The files it names are not looked for here: each target checks
the files it uses (golem-project ADR 0004).
-}
loadStyle :: FileId -> Maybe Text -> Either [Diagnostic] Style
loadStyle fid = maybe (Right defaultStyle) (parseStyle fid)

-- | Font files named by [fonts]: role, then Japanese, Latin and IPA (root ADR 0601), roles in name order.
fontFiles :: Style -> [(Text, FilePath)]
fontFiles s = [(r, p) | (r, FontRole {frJa = ja, frLatin = la, frIpa = ipa}) <- Map.toAscList (stFonts s), Just p <- [ja, la, ipa]]

-- | A font file of a role with the key it is written in and its license document (root ADR 0433).
data FontFile = FontFile
  { ffRole :: !Text,
    -- | ja, latin or ipa
    ffKey :: !Text,
    ffPath :: !FilePath,
    -- | the value of ja-license, latin-license or ipa-license
    ffLicense :: !(Maybe FilePath)
  }
  deriving stock (Eq, Show)

-- | The font files of 'fontFiles', in its order, with their license documents (root ADR 0433).
fontFilesWithLicenses :: Style -> [FontFile]
fontFilesWithLicenses s =
  [ FontFile r k p l
  | (r, fr) <- Map.toAscList (stFonts s),
    (k, Just p, l) <- [("ja", frJa fr, frJaLicense fr), ("latin", frLatin fr, frLatinLicense fr), ("ipa", frIpa fr, frIpaLicense fr)]
  ]

{- | G03282 (root ADRs 0433 and 0448): one for each @present@ font file
whose role has no license document for its key, whether or not the
outputs embed the fonts; the callers ask that. At the top of style.toml, a
warning in the editor and an error when the build selects the font. The language server, which
looks at no file, takes every font as present.
-}
fontLicenseKeyDiagnostics :: FileId -> Style -> (FilePath -> Bool) -> [Diagnostic]
fontLicenseKeyDiagnostics fid style present =
  [ diagnostic "G03282" Warning (mkSpan fid 0 0) ("フォントのライセンスの文書を指定していません: [fonts." <> ffRole f <> "] の " <> ffKey f <> "-license（" <> T.pack (ffPath f) <> "）")
  | f <- fontFilesWithLicenses style,
    present (ffPath f),
    isNothing (ffLicense f)
  ]

{- | G03308 (root ADR 0489): a warning for each paragraph style, and for
each heading level, of free placement whose line pitch is smaller than
the size it sets, as resolved for the typesetting.
-}
linePitchDiagnostics :: FileId -> Text -> Style -> [Diagnostic]
linePitchDiagnostics fid src s = case stPage s >>= pageGrid of
  Just g
    | gridAlignment g == AlignFree ->
        let fs = dimToSp 0 (gridFontSize g)
            -- the styles whose line pitch is already G03006 (paragraphDimensionChecks)
            invalid = [n | (_, n, _, _) <- paragraphDimensionChecks s]
            -- the nearest style of the chain that writes line-pitch in style.toml, the resolved style;
            -- the auto of the built-in body is written by none
            pitched n = [(w, d) | n `notElem` invalid, w <- take 1 [x | (x, _) <- namedChainOf paraParent (stParaStyles s) n, writesPitch x], Just d <- [paraStyle s (Just n)]]
            g03308 w = diagnostic "G03308" Warning (at (paraKey w "line-pitch"))
         in [ g03308 w ("段落スタイル " <> n <> " の行送り（line-pitch）が文字の大きさ（size）より小さいので、この段落スタイルの段落は行の字面が重なります")
            | n <- Map.keys (stParaStyles s),
              (w, d) <- pitched n,
              Just p <- [resolvedParagraphPitch s d],
              p < maybe fs (dimToSp fs) (psSize d)
            ]
              <> [ g03308 w ("見出し " <> T.pack (show level) <> " の行送り（段落スタイル " <> n <> " の line-pitch）が文字の大きさ（size）より小さいので、二行以上の見出しは行の字面が重なります")
                 | (level, h) <- Map.toAscList (stHeadings s),
                   Just n <- [hsParagraphStyle h],
                   Map.member n (stParaStyles s),
                   let size = dimToSp fs (fromMaybe (headingDefaultSize level) (hsSize h)),
                   (w, d) <- pitched n,
                   -- zw of the pitch is the size of the heading, as the typesetting sets it
                   Just p <- [resolvedParagraphPitch s d {psSize = Just (Abs size)}],
                   p < size
                 ]
  _ -> []
  where
    at = styleSpanAt fid src
    tree = either (const Nothing) Just (Toml.parse src)
    writesPitch n = case tree >>= Map.lookup "paragraph-styles" . unTable of
      Just (_, Table' _ styles) | Just (_, Table' _ d) <- Map.lookup n (unTable styles) -> Map.member "line-pitch" (unTable d)
      _ -> False
    unTable (MkTable t) = t

{- | The default size of the headings of a level, as golem-typeset's
headingDefaults sets it (golem-driver ADR 0032), copied to compare it with
the line pitch (root ADR 0489).
-}
headingDefaultSize :: Int -> Dim
headingDefaultSize = \case
  1 -> Zw (3 % 2)
  2 -> Zw (5 % 4)
  _ -> Zw 1
