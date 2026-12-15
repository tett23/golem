{- | The format of the galley (root ADR 0662): the bundled galley/style.toml
with [galley] of the style.toml of the project over it, key by key, and
the text area that the resolved values leave on the page. The final layout
reads none of this.
-}
module Golem.Project.Galley
  ( Galley (..),
    GalleyArea (..),
    bundledGalleyText,
    resolveGalley,
    galleyArea,
    withoutGalley,
  )
where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Project.Manifest (decodeStrictWith)
import Golem.Project.Style.Checks (styleSpanAt)
import Golem.Project.Style.Schema (styleSchema)
import Golem.Project.Style.Types (GalleySection (..), pageSizes)
import Golem.Syntax (Diagnostic, FileId (..), Severity (..), diagnostic)
import Numeric.Natural (Natural)
import Toml.Schema (FromValue (..), Scope (..), optKey, parseTableFromValue)

{- | The content of modules/golem-project/data/galley/style.toml, byte for
byte: the standard galley. A test compares the two.
-}
bundledGalleyText :: Text
bundledGalleyText =
  T.unlines
    [ "# The standard galley of root ADR 0662: golem build --galley takes each",
      "# key from here unless [galley] of the style.toml of the project writes it.",
      "[galley]",
      "paper = \"A4\"",
      "writing-mode = \"horizontal\"",
      "columns = 1",
      "font-size-pt = 11",
      "line-height-pt = 18",
      "margin-mm = [20, 20, 20, 20]",
      "redline-width-mm = 40",
      "redline-gap-mm = 5"
    ]

-- | The resolved format of the galley: every key has its value.
data Galley = Galley
  { gaPaper :: !Text,
    gaVertical :: !Bool,
    gaColumns :: !Natural,
    gaFontSizePt :: !Rational,
    gaLineHeightPt :: !Rational,
    -- | top, right, bottom and left
    gaMarginMm :: !(Rational, Rational, Rational, Rational),
    gaRedlineWidthMm :: !Rational,
    gaRedlineGapMm :: !Rational
  }
  deriving stock (Eq, Show)

{- | What the format leaves on the page, in sp: the page, the size of the
type and the line pitch, the characters of a line of a column, the lines,
the gap between the columns, the margins (top, right, bottom, left), and
the column of the redlines at the right of the page (its left edge and its
width), reserved whether redlines are printed or not.
-}
data GalleyArea = GalleyArea
  { gaPage :: !(Sp, Sp),
    gaFontSize :: !Sp,
    gaPitch :: !Sp,
    gaCharacters :: !Integer,
    gaLines :: !Integer,
    gaColumnGap :: !Sp,
    gaMargins :: !(Sp, Sp, Sp, Sp),
    gaRedlineColumn :: !(Sp, Sp)
  }
  deriving stock (Eq, Show)

newtype GalleyOnly = GalleyOnly (Maybe GalleySection)

instance FromValue GalleyOnly where
  fromValue = parseTableFromValue (GalleyOnly <$> optKey "galley")

-- | [galley] of a style.toml, or its errors (G03398).
sectionOf :: FileId -> Text -> Either [Diagnostic] (Maybe GalleySection)
sectionOf fid src = (\(GalleyOnly s) -> s) <$> decodeStrictWith styleSchema "G03398" (const "G03398") fid src

{- | The format of the galley of a project: the bundled values with those
[galley] of its style.toml writes over them, key by key. A format that
leaves no line or no character, or whose pitch is below the size of the
type, is G03398 at [galley], or at the start of style.toml without it.
-}
resolveGalley :: FileId -> Text -> Either [Diagnostic] Galley
resolveGalley fid src = do
  bundled <- sectionOf (FileId 0) bundledGalleyText
  own <- sectionOf fid src
  let pick f d = fromMaybe d (own >>= f)
      galley =
        Galley
          { gaPaper = pick gsPaper (fromMaybe "A4" (bundled >>= gsPaper)),
            gaVertical = pick gsVertical (fromMaybe False (bundled >>= gsVertical)),
            gaColumns = pick gsColumns (fromMaybe 1 (bundled >>= gsColumns)),
            gaFontSizePt = pick gsFontSizePt (fromMaybe 11 (bundled >>= gsFontSizePt)),
            gaLineHeightPt = pick gsLineHeightPt (fromMaybe 18 (bundled >>= gsLineHeightPt)),
            gaMarginMm = pick gsMarginMm (fromMaybe (20, 20, 20, 20) (bundled >>= gsMarginMm)),
            gaRedlineWidthMm = pick gsRedlineWidthMm (fromMaybe 40 (bundled >>= gsRedlineWidthMm)),
            gaRedlineGapMm = pick gsRedlineGapMm (fromMaybe 5 (bundled >>= gsRedlineGapMm))
          }
      area = galleyArea galley
      at = styleSpanAt fid src [ScopeKey "galley"]
      refuse = Left . pure . diagnostic "G03398" Error at
  if gaLineHeightPt galley < gaFontSizePt galley
    then refuse "[galley] の line-height-pt は font-size-pt 以上にしてください"
    else
      if gaCharacters area < 1 || gaLines area < 1
        then refuse ("[galley] の指定では本文の領域が残りません（一行の字数 " <> T.pack (show (max 0 (gaCharacters area))) <> "、行数 " <> T.pack (show (max 0 (gaLines area))) <> "）")
        else Right galley

{- | The text area of a format. The column of the redlines is at the right
of the page inside the right margin, the gap before it; the lines take
what is left between the margins. A line of a column is as many
characters as fit, a column a character apart from the next; the lines
are the first one and as many pitches as fit after it.
-}
galleyArea :: Galley -> GalleyArea
galleyArea g =
  GalleyArea
    { gaPage = (pw, ph),
      gaFontSize = fs,
      gaPitch = pitch,
      gaCharacters = characters,
      gaLines = lineCount,
      gaColumnGap = gap,
      gaMargins = (top, right, bottom, left),
      gaRedlineColumn = (pw - right - width, width)
    }
  where
    (wMm, hMm) = fromMaybe (210, 297) (lookup (gaPaper g) pageSizes)
    mm = toSp Mm
    (pw, ph) = (mm wMm, mm hMm)
    (top, right, bottom, left) = let (a, b, c, d) = gaMarginMm g in (mm a, mm b, mm c, mm d)
    width = mm (gaRedlineWidthMm g)
    fs = toSp Pt (gaFontSizePt g)
    pitch = toSp Pt (gaLineHeightPt g)
    cols = toInteger (gaColumns g)
    gap = if cols > 1 then fs else 0
    across = pw - left - right - width - mm (gaRedlineGapMm g)
    down = ph - top - bottom
    -- along the lines and across them
    (along, depth) = if gaVertical g then (down, across) else (across, down)
    characters = (unSp along - (cols - 1) * unSp gap) `div` (cols * unSp fs)
    lineCount = if depth < fs then 0 else (unSp depth - unSp fs) `div` unSp pitch + 1

{- | A style.toml without its table [galley]: the lines from the header
@[galley]@ to the next header of a table. The PDFs of the final layout and
of the galley take it as their input, so that [galley] changes neither the
final PDF nor, when it writes the bundled values, the galley.
-}
withoutGalley :: Text -> Text
withoutGalley src
  | any galleyHeader (T.lines src) = T.unlines (go False (T.lines src))
  | otherwise = src
  where
    go _ [] = []
    go inside (l : ls)
      | header l = if galleyHeader l then go True ls else l : go False ls
      | inside = go True ls
      | otherwise = l : go False ls
    header l = "[" `T.isPrefixOf` T.stripStart l
    galleyHeader l = T.strip (T.takeWhile (/= '#') l) == "[galley]"
