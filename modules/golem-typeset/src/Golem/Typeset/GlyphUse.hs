-- | The glyphs a page draws, with what the checks and the source map read of each.
module Golem.Typeset.GlyphUse
  ( GlyphUse (..),
    OutlineStatus (..),
    RunGlyph,
    drawnAsMarks,
    keptInOutline,
  )
where

import Control.DeepSeq (NFData (..))
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Font (NonOutlineGlyph)
import Golem.Layout.Look (Look)
import Golem.LayoutSpec (Rect)
import Golem.Length (Sp)
import Golem.Pdf qualified as P
import Golem.Preflight.View qualified as V
import Golem.Project.Style.Resolve (SizeSource)
import Golem.Syntax (SrcSpan)
import Golem.Typeset.ColourGlyph (ColourIssue, ColourKind)
import Golem.Typeset.TextLayer (ClusterPart)

{- | A glyph drawn: its font reference, glyph and text (for embedding),
and its face, size and swatch (for the view of golem preflight).
-}
data OutlineStatus
  = RegularGlyph
  | OutlinedGlyph
  | UnsupportedOutline !SrcSpan !NonOutlineGlyph
  | FailedOutline !SrcSpan
  | {- | drawn in colour (root ADR 0596), inside an outline command then (root
    ADR 0598); on the first glyph of a cluster that selects the text
    presentation with U+FE0E, the first character of the cluster and the
    face of its colour glyph, for G08139 (root ADR 0638)
    -}
    ColouredGlyph !ColourKind !(Maybe (SrcSpan, NonOutlineGlyph)) !(Maybe (Char, Int))
  | -- | a colour glyph drawn by its outline, and why (root ADR 0596)
    ColourFallback !ColourIssue !(Maybe (SrcSpan, NonOutlineGlyph))
  deriving stock (Eq, Ord, Generic)
  deriving anyclass (NFData)

-- | Whether a glyph is drawn as marks of its own rather than text of its font (root ADR 0588, root ADR 0596).
drawnAsMarks :: OutlineStatus -> Bool
drawnAsMarks = \case
  OutlinedGlyph -> True
  ColouredGlyph {} -> True
  _ -> False

-- | The outline command a glyph kept by its own drawing is inside, if any (G08128, root ADR 0598, root ADR 0600).
keptInOutline :: OutlineStatus -> Maybe (SrcSpan, NonOutlineGlyph)
keptInOutline = \case
  UnsupportedOutline sp kind -> Just (sp, kind)
  ColouredGlyph _ inside _ -> inside
  ColourFallback _ inside -> inside
  _ -> Nothing

type RunGlyph = (P.FontRef, Int, Text, ClusterPart, OutlineStatus, Rect)

data GlyphUse = GlyphUse
  { guRef :: !P.FontRef,
    guGlyph :: !Int,
    guText :: !Text,
    guFace :: !Int,
    guSize :: !Sp,
    guColor :: !(Maybe Text),
    -- | which glyph of its cluster the glyph is (golem-driver ADR 0030)
    guPart :: !ClusterPart,
    -- | the definition that decided the size, the part and the place in the source (golem-cli ADR 0008)
    guSizeSource :: !SizeSource,
    guGlyphPart :: !V.GlyphPart,
    guSpan :: !SrcSpan,
    -- | the characters of the cluster the glyph is drawn from where the source has them, else 'guSpan' (golem-pdf ADR 0019)
    guAt :: !SrcSpan,
    -- | the look the glyph is drawn in, for G08103 (docs/adr/0268)
    guLook :: Look,
    guOutlineStatus :: !OutlineStatus,
    -- | the em box of the glyph along its advance, on the page before its frame (root ADR 0663)
    guBox :: !Rect,
    {- | the places in the source of the characters of the glyph, nothing
    for a generated one; nothing when they are not known (root ADR 0663)
    -} guOrigins :: !(Maybe [Maybe SrcSpan]),
    -- | the glyph is of the cluster of the glyph before it, as a digit of a tate-chu-yoko after the first (root ADR 0663)
    guJoined :: !Bool
  }

-- | A rectangle of golem-geometry, which has no deepseq (root ADR 0437), is whole once it is evaluated.
instance NFData GlyphUse where
  rnf (GlyphUse font glyph text face size color part sizeSource glyphPart at cluster look outline box origins cont) =
    box `seq` rnf (font, glyph, text, face, size, color) `seq` rnf (part, sizeSource, glyphPart, at, cluster) `seq` rnf (look, outline, origins, cont)
