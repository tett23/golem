{- | The checks of golem preflight (golem-cli ADR 0006): pure functions from
the rules and a view of the PDF to diagnostics G09002 to G09021. A check
reports a cause once, at its first place, with every page in the fact
@pdf-pages@ and the first ten pages in the message.
-}
module Golem.Preflight
  ( check,
    CheckRun (..),
    PageWork (..),
    checkRuns,
    checkBleed,
    printImageNotice,
    pageChecks,
    MissingGlyph (..),
    missingGlyphs,
    characterText,
    missingInPictures,
    OverfullLine (..),
    overfullLine,
    pagesPhrase,
    pagesFact,
    splitFaults,
    colouredEdges,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString (ByteString)
import Data.Char (isControl, isMark)
import Data.List (minimumBy, nub, nubBy, sortOn, tails)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, maybeToList)
import Data.Ord (comparing)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Color qualified as Color
import Golem.Geometry.Folds (Folds (..))
import Golem.Geometry.Outline (Edge, dieTolerance, edgeDistance2, entersRect, insidePolygon, rectDistance2)
import Golem.Geometry.Painted (Box (..), overlap, regionParts, regionReach)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Pdf (ColorSpace (..), ColorUse (..), Drawing (..), DrawingUse (..), FigureContent (..), ImageData (..), ImportedPage (..), PageImage (..), Paint (..), PaintArea (..), PaintSource (..), PaintSpace (..), Transparency (..), TransparencyKind (..), X4Problem (..), drawingUse, drawnFromSvg, reasonText, swatchUse, thinnestLine, x4Clause, x4Ledger, x4Object, x4Page, x4Reason, x4Rule, x4Unchecked)
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.FontMetrics (fontMetrics)
import Golem.Preflight.FontSubset (fontSubset)
import Golem.Preflight.Rules
import Golem.Preflight.View
import Golem.Project.Die (Die (..), dieOutlineEdges, dieWindowEdges)
import Golem.Project.Production (EdgeSide (..))
import Golem.Project.Style.Resolve (sizeSourcePath, sizeSourceText)
import Golem.Syntax
import Golem.Syntax.Text (tshow)

check :: Rules -> View -> [Diagnostic]
check r = concatMap ckFound . checkRuns r

-- | One check, by its name in preflight.toml, with the pages whose shapes it compares.
data CheckRun = CheckRun
  { ckName :: !Text,
    -- | whether it goes page by page through the paints, which the checks share
    ckByPage :: !Bool,
    ckPages :: [PageWork],
    ckFound :: [Diagnostic]
  }

-- | What a check does on one page: evaluating 'pwDone' does the part of 'ckFound' that is of the page.
data PageWork = PageWork
  { pwPage :: !Int,
    pwAreas :: Int,
    pwDone :: ()
  }

-- | The checks in the order of their diagnostics.
checkRuns :: Rules -> View -> [CheckRun]
checkRuns r v =
  [ CheckRun "glyph-missing" False [] (glyphMissing r v),
    CheckRun "font-formats" False [] (fontFormats r v),
    CheckRun "type-size" False [] (typeSize r v),
    CheckRun "image-resolution" False [] (imageResolution r v),
    CheckRun "image-resolution-max" False [] (imageResolutionMax r v),
    CheckRun "image-color-space" False [] (imageColorSpace r v),
    CheckRun "image-icc" False [] (imageIcc r v),
    CheckRun "bleed-size" False [] (bleedSize r v),
    CheckRun "bleed-trim-hazard" False [] (trimHazard r v),
    CheckRun "live-area" False [] (liveArea r v),
    CheckRun "overfull-lines" False [] (overfullLines r v),
    CheckRun "pdf-x" False [] (pdfX r v),
    CheckRun "ink-coverage" False [] (inkCoverage r v),
    CheckRun "page-count" False [] (pageCount r v),
    CheckRun "blank-pages" False [] (blankPages r v),
    CheckRun "stroke-weight" False [] (strokeWeight r v),
    CheckRun "font-embedding" False [] (fontEmbedding r v),
    CheckRun "spot-colors" False [] (spotColors r v),
    CheckRun "cmy-plates" False [] (cmyPlates r v),
    CheckRun "page-image-color-space" False [] (pageImageColorSpace r v),
    CheckRun "page-rgb-paint" False [] (pageRgbPaint r v),
    CheckRun "transparency" False [] (transparency r v),
    CheckRun "font-subset" False [] (fontSubset r v),
    CheckRun "font-metrics" False [] (fontMetrics r v),
    CheckRun "unused-plates" False [] (unusedPlates r v),
    CheckRun "finishing-plates" (ruFinishingPlates r /= LevelOff) (if ruFinishingPlates r == LevelOff then [] else map snd covered) (finishingPlates r v (concatMap fst covered)),
    CheckRun "finishing-limits" (ruFinishingLimits r /= LevelOff) (if ruFinishingLimits r == LevelOff then [] else map snd clearances) (finishingLimits r v (concatMap fst clearances)),
    CheckRun "die-clearance" False [] (dieClearance r v),
    CheckRun "die-bleed" False [] (dieBleed r v)
  ]
  where
    covered = coveredPages v
    clearances = clearancePages r v

-- | Enabled rules that need the page view, in the order used by 'check'.
pageChecks :: Rules -> [Text]
pageChecks r =
  [ name
  | (name, enabled) <-
      [ ("glyph-missing", on ruGlyphMissing),
        ("font-formats", on ruFontFormats),
        ("type-size", on ruTypeSize),
        ("image-resolution", any activeTier [ruResolutionColor r, ruResolutionGray r, ruResolutionBitmap r]),
        ("image-resolution-max", on ruImageResolutionMax),
        ("image-color-space", on ruImageColorSpace),
        ("image-icc", on ruImageIcc),
        ("bleed-trim-hazard", on ruBleedTrimHazard),
        ("live-area", on ruLiveArea),
        ("overfull-lines", on ruOverfullLines),
        ("pdf-x", on ruPdfX),
        ("ink-coverage", on ruInkCoverage),
        ("page-count", on ruPageCount),
        ("blank-pages", on ruBlankPages),
        ("stroke-weight", on ruStrokeWeight),
        ("font-embedding", on ruFontEmbedding),
        ("spot-colors", on ruSpotColors),
        ("cmy-plates", on ruCmyPlates),
        ("font-tables", on ruFontTables),
        ("page-image-color-space", on ruPageImageColorSpace),
        ("page-rgb-paint", on ruPageRgbPaint),
        ("transparency", on ruTransparency),
        ("font-subset", on ruFontSubset),
        ("font-metrics", on ruFontMetrics),
        ("unused-plates", on ruUnusedPlates),
        ("finishing-plates", on ruFinishingPlates),
        ("finishing-limits", on ruFinishingLimits),
        ("die-clearance", on ruDieClearance),
        ("die-bleed", on ruDieBleed)
      ],
    enabled
  ]
  where
    on field = field r /= LevelOff
    activeTier t = tierErrorBelow t > 0 || tierWarningBelow t > 0

-- ------------------------------------------------------------------ helpers

severityOf :: Level -> Maybe Severity
severityOf = \case
  LevelError -> Just Error
  LevelWarning -> Just Warning
  LevelOff -> Nothing

-- | A diagnostic at a level; nothing when the check is off.
at :: Level -> Text -> SrcSpan -> Text -> [(Text, Fact)] -> [Diagnostic]
at level code sp msg facts = [(diagnostic code sev sp msg) {diagFacts = facts} | Just sev <- [severityOf level]]

{- | Groups by a key in the order of the first occurrence, with the pages of
each group in order.
-}
groups :: (Ord k) => [(k, Int, a)] -> [(k, [Int], [a])]
groups xs =
  [(k, Set.toAscList ps, reverse as) | (k, (_, ps, as)) <- sortOn (\(_, (i, _, _)) -> i) (Map.toList byKey)]
  where
    -- the index of the first occurrence, the pages and the values in reverse,
    -- in time n log n of the input (the security audit of 2026-10-24)
    byKey = foldl' step Map.empty (zip [0 :: Int ..] xs)
    step m (i, (k, p, a)) = Map.alter (Just . maybe (i, Set.singleton p, [a]) (add p a)) k m
    add p a (i, ps, as) = let ps' = Set.insert p ps in ps' `seq` (i, ps', a : as)

{- | @PDF の 1、2 ページ目@: at most ten pages, then @ほか <n> ページ@
(golem-cli ADR 0006).
-}
pagesPhrase :: [Int] -> Text
pagesPhrase ps =
  let shown = take 10 ps
      rest = length ps - length shown
   in "PDF の " <> T.intercalate "、" (map tshow shown) <> " ページ目" <> (if rest > 0 then "ほか " <> tshow rest <> " ページ" else "")

pagesFact :: [Int] -> (Text, Fact)
pagesFact ps = ("pdf-pages", FactInts (map toInteger ps))

-- | A length in mm to two decimals, half to even (docs/adr ADR 0103).
mmText :: Sp -> Text
mmText = L.mmText

{- | The effective resolution: the pixels over the inches placed, the
smaller of the two, cut down. A turned image lies across its rectangle
(golem-driver ADR 0034).
-}
ppiOf :: ImageView -> ImageData -> Integer
ppiOf iv img =
  let Rect _ _ rw rh = ivRect iv
      (w, h) = if ivTurned iv then (rh, rw) else (rw, rh)
      per px sz = if sz <= 0 then 0 else floor (toRational px / L.fromSp L.In sz)
   in min (per (imgWidth img) w) (per (imgHeight img) h)

data Kind = KColor | KGray | KBitmap
  deriving stock (Eq)

kindOf :: ImageData -> Kind
kindOf img = case imgColor img of
  CsGray | imgBits img == 1 -> KBitmap
  CsGray -> KGray
  _ -> KColor

-- | The image of a PNG or JPEG figure; a PDF figure has none (golem-pdf ADR 0008).
raster :: ImageView -> Maybe ImageData
raster iv = case ivContent iv of
  RasterFigure img -> Just img
  VectorFigure _ -> Nothing
  SvgFigure _ -> Nothing

images :: View -> [(Int, ImageView)]
images v = [(pvIndex p, iv) | p <- vwPages v, iv <- pvImages p]

-- | One diagnostic per @figure: its first placement, with the pages it is on.
perFigure :: View -> (ImageView -> Maybe a) -> [(ImageView, [Int], a)]
perFigure v f =
  [ (iv, ps, a)
  | (_, ps, (iv, a) : _) <- groups [(ivSpan iv, n, (iv, a)) | (n, iv) <- images v, Just a <- [f iv]]
  ]

-- ------------------------------------------------------------------ the checks

{- | A character drawn as glyph 0 (.notdef), once per code point and font
file: where the first is, the message and the facts that G09002 and the
G08100 of golem build share (docs/adr 0081).
-}
data MissingGlyph = MissingGlyph
  { mgSpan :: !SrcSpan,
    mgMessage :: !Text,
    mgFacts :: ![(Text, Fact)]
  }
  deriving stock (Eq, Show)

-- | The characters of a view drawn as glyph 0, per character and font.
missingGlyphs :: View -> [MissingGlyph]
missingGlyphs v =
  [ missingGlyph (gvLineSpan g) t font (pagesPhrase ps) [pagesFact ps] (length gs)
  | ((t, font), ps, gs@(g : _)) <- groups [((gvText gl, gvFont gl), pvIndex p, gl) | p <- vwPages v, gl <- pvGlyphs p, gvGlyph gl == 0]
  ]

{- | The characters of the pictures of HTML and EPUB drawn as glyph 0, from
where each is, its text and the file of its font, per character and font
(root ADR 0804).
-}
missingInPictures :: [(SrcSpan, Text, FilePath)] -> [MissingGlyph]
missingInPictures found =
  [ missingGlyph place t (T.pack font) "HTML と EPUB の図" [] (length places)
  | ((t, font), _, places@(place : _)) <- groups [((t, font), 0, place) | (place, t, font) <- found]
  ]

-- | A character without a glyph as messages name it: its code point, and itself when it shows.
characterText :: Text -> Text
characterText t = codePointText c <> (if isControl c || isMark c then "" else "「" <> T.singleton c <> "」")
  where
    c = maybe ' ' fst (T.uncons t)

-- | One character without a glyph: where the first is, its text and font, where it is drawn in words and in facts, and how many there are.
missingGlyph :: SrcSpan -> Text -> Text -> Text -> [(Text, Fact)] -> Int -> MissingGlyph
missingGlyph sp t font place facts count =
  MissingGlyph sp msg ([("code-point", FactText cp), ("font", FactText font)] <> facts <> [("count", FactInt (toInteger count))])
  where
    c = maybe ' ' fst (T.uncons t)
    cp = codePointText c
    msg = "フォントにグリフのない文字です: " <> characterText t <> "（" <> font <> "、" <> place <> "）"

-- | G09002: glyph 0 (.notdef), per character and font.
glyphMissing :: Rules -> View -> [Diagnostic]
glyphMissing r v = concat [at (ruGlyphMissing r) "G09002" (mgSpan m) (mgMessage m) (mgFacts m) | m <- missingGlyphs v]

-- | G09003: an embedded font of a form the rules do not allow.
fontFormats :: Rules -> View -> [Diagnostic]
fontFormats r v =
  concat
    [ at (ruFontFormats r) "G09003" (vwStyleSpan v) ("この設定では使えない形式のフォントです: " <> fvPath f <> "（" <> fvFormat f <> "）") [("font", FactText (fvPath f))]
    | f <- nubOnPath (vwFonts v),
      fvFormat f `notElem` ruFontFormatsAllowed r
    ]
  where
    nubOnPath = foldr (\f acc -> f : filter ((/= fvPath f) . fvPath) acc) []

{- | The number of inks of a colour: the default black is one, a swatch of
plates has those with an amount that is not 0, whatever their alternates
(root ADR 0838).
-}
inks :: View -> Maybe (Text, Cmyk) -> Int
inks v = \case
  Nothing -> 1
  Just (name, (c, m, y, k)) -> case Map.lookup name (vwSwatchPlates v) of
    Just plates -> length (filter (/= 0) (Map.elems plates))
    Nothing -> length (filter (/= 0) [c, m, y, k])

{- | G09004: text smaller than min-size, only in two inks or more with
multi-ink-only. One per definition that decided the size, part (the text,
a ruby, a kenten mark) and swatch (golem-cli ADR 0008), at the character
of the group first in the source, in the order of the source: the
groups and their places do not move with the page breaks; only the
pages of a message do.
-}
typeSize :: Rules -> View -> [Diagnostic]
typeSize r v =
  concat
    [ at (ruTypeSize r) "G09004" (gvSpan g) msg [("size", FactText (mmText (gvSize g))), ("source", FactText (sizeSourcePath src)), ("part", FactText (partName part)), pagesFact ps]
    | ((src, part, _, _), ps, g) <- sortOn (\(k, _, g) -> (gvSpan g, k)) firsts,
      let msg = "文字が小さすぎます: " <> mmText (gvSize g) <> "（" <> mmText (ruTypeSizeMin r) <> " 未満、" <> sourcePhrase src part <> "、色 " <> maybe "なし" fst (gvColor g) <> "、" <> pagesPhrase ps <> "）"
    ]
  where
    small =
      [ ((gvSizeSource gl, gvPart gl, fmap fst (gvColor gl), figureOf gl), pvIndex p, gl)
      | p <- vwPages v,
        gl <- pvGlyphs p,
        gvSize gl < ruTypeSizeMin r,
        not (ruTypeSizeMultiInkOnly r) || inks v (gvColor gl) >= 2
      ]
    -- the type of each drawing is a definition of its own (root ADR 0808)
    figureOf gl = if gvSizeSource gl == SourceFigure then Just (gvSpan gl) else Nothing
    -- the character first in the source; of two at one place, the smaller
    firsts = [(k, ps, minimumBy (comparing (\g -> (gvSpan g, gvSize g))) gs) | (k, ps, gs@(_ : _)) <- groups small]

-- | The definition and the part of G09004: @文字スタイル b の size のルビ@.
sourcePhrase :: SizeSource -> GlyphPart -> Text
sourcePhrase src = \case
  PartBase -> sizeSourceText src
  PartRuby -> sizeSourceText src <> " のルビ"
  PartWarichu -> sizeSourceText src <> " の割注"
  PartKenten -> sizeSourceText src <> " の圏点"

-- | The part of a glyph in the facts of G09004.
partName :: GlyphPart -> Text
partName = \case
  PartBase -> "base"
  PartRuby -> "ruby"
  PartWarichu -> "warichu"
  PartKenten -> "kenten"

-- | A print build checks each original placement before the page is clipped.
printImageNotice :: ImageView -> Maybe Diagnostic
printImageNotice iv = do
  img <- raster iv
  let ppi = ppiOf iv img
      (kind, limit) = case kindOf img of
        KColor -> ("カラー", 300)
        KGray -> ("グレースケール", 600)
        KBitmap -> ("二値", 1200)
      msg = "印刷用の画像の実効解像度が足りません: " <> ivPath iv <> "（" <> kind <> "、" <> tshow ppi <> "ppi、" <> tshow limit <> "ppi 未満）"
      facts = [("kind", FactText kind), ("ppi", FactInt ppi), ("limit", FactInt limit)]
  if ppi < limit
    then Just ((notice "G07151" (ivSpan iv) msg) {diagFacts = facts})
    else Nothing

-- | G09006: the effective resolution below a threshold of the kind of the image.
imageResolution :: Rules -> View -> [Diagnostic]
imageResolution r v =
  [ (diagnostic "G09006" sev (ivSpan iv) msg) {diagFacts = [("ppi", FactInt ppi), ("limit", FactInt (toInteger limit)), ("pixels", FactInts [toInteger (imgWidth img), toInteger (imgHeight img)]), pagesFact ps]}
  | (iv, ps, (img, ppi, sev, limit)) <- perFigure v below,
    let msg = "図版の実効の解像度が足りません: " <> ivPath iv <> "（" <> tshow ppi <> "ppi、" <> tshow limit <> "ppi 未満、" <> pagesPhrase ps <> "）"
  ]
  where
    -- PNG and JPEG only: the images inside a PDF figure are not checked
    below iv = do
      img <- raster iv
      let ppi = ppiOf iv img
          Tier e w = case kindOf img of
            KColor -> ruResolutionColor r
            KGray -> ruResolutionGray r
            KBitmap -> ruResolutionBitmap r
      if e > 0 && ppi < toInteger e
        then Just (img, ppi, Error, e)
        else if w > 0 && ppi < toInteger w then Just (img, ppi, Warning, w) else Nothing

-- | G09007: the effective resolution above the maximum of the kind of the image.
imageResolutionMax :: Rules -> View -> [Diagnostic]
imageResolutionMax r v =
  concat
    [ at (ruImageResolutionMax r) "G09007" (ivSpan iv) msg [("ppi", FactInt ppi), ("limit", FactInt (toInteger limit)), ("pixels", FactInts [toInteger (imgWidth img), toInteger (imgHeight img)]), pagesFact ps]
    | (iv, ps, (img, ppi, limit)) <- perFigure v above,
      let msg = "図版の実効の解像度が高すぎます: " <> ivPath iv <> "（" <> tshow ppi <> "ppi、" <> tshow limit <> "ppi 超）"
    ]
  where
    above iv = do
      img <- raster iv
      let ppi = ppiOf iv img
          limit = case kindOf img of
            KColor -> ruColorMax r
            KGray -> ruGrayMax r
            KBitmap -> ruBitmapMax r
      if limit > 0 && ppi > toInteger limit then Just (img, ppi, limit) else Nothing

-- | The name of the colour space of an image; none for plates, which G09020 has (root ADR 0837).
colorSpaceName :: ColorSpace -> [Text]
colorSpaceName = \case
  CsGray -> ["gray"]
  CsRgb -> ["rgb"]
  CsIndexed _ -> ["rgb"]
  CsCmyk -> ["cmyk"]
  CsInks {} -> []

{- | The name of a colour space of a PDF figure (golem-pdf ADR 0008): an
ICC profile by its number of components, DeviceRGB replaced by sRGB is rgb.
-}
colorUseName :: ColorUse -> Text
colorUseName = \case
  UseGray -> "gray"
  UseRgb -> "rgb"
  UseCmyk -> "cmyk"
  UseIcc 1 _ -> "gray"
  UseIcc 3 _ -> "rgb"
  UseIcc 4 _ -> "cmyk"
  UseIcc _ _ -> "icc"
  UseLab -> "lab"

{- | G09008: an image in a colour space the rules do not allow; for a PDF
figure and a drawing of Emet with its labels (root ADR 0794, root ADR 0808),
all of them in one. TikZ and
@hide have no items here: the page draws them, and G09021 and G09108 read it.
-}
imageColorSpace :: Rules -> View -> [Diagnostic]
imageColorSpace r v =
  concat
    [ at (ruImageColorSpace r) "G09008" (ivSpan iv) ("この設定では使えない色空間の図版です: " <> ivPath iv <> "（" <> cs <> "）。Golem は画像の色を変換しないので、CMYK に変換した画像に替えます") [("color-space", FactText cs), pagesFact ps]
    | (iv, ps, cs) <- perFigure v disallowed
    ]
  where
    disallowed iv = case filter (`notElem` ruColorSpacesAllowed r) (spacesOf iv) of
      [] -> Nothing
      cs -> Just (T.intercalate "、" cs)
    spacesOf iv = case ivContent iv of
      RasterFigure img -> colorSpaceName (imgColor img)
      VectorFigure page -> nub (map colorUseName (ipColors page))
      SvgFigure drawing
        -- an SVG figure is sRGB (golem-pdf ADR 0009)
        | drawnFromSvg drawing -> ["rgb"]
        | otherwise -> let used = duSpaces (drawingUse drawing <> foldMap swatchUse (ivLabelPaints iv)) in [colorUseName c | c <- [UseGray, UseRgb, UseCmyk], c `elem` used]

-- | G09009: a CMYK image with a profile other than the output intent's.
imageIcc :: Rules -> View -> [Diagnostic]
imageIcc r v = case vwIntentProfile v of
  Nothing -> []
  Just intent ->
    concat
      [ at (ruImageIcc r) "G09009" (ivSpan iv) ("出力インテントと違う ICC プロファイルを持つ CMYK の図版です: " <> ivPath iv <> "。印刷の工程で色が変換されることがあります") [pagesFact ps]
      | (iv, ps, ()) <- perFigure v (differs intent)
      ]
  where
    differs :: ByteString -> ImageView -> Maybe ()
    differs intent iv = case ivContent iv of
      RasterFigure img -> case (imgColor img, imgIcc img) of
        (CsCmyk, Just p) | p /= intent -> Just ()
        _ -> Nothing
      VectorFigure page
        | any (\case UseIcc 4 p -> p /= intent; _ -> False) (ipColors page) -> Just ()
        | otherwise -> Nothing
      SvgFigure _ -> Nothing

-- | G09010: [page] bleed below min.
bleedSize :: Rules -> View -> [Diagnostic]
bleedSize r v = checkBleed r (vwStyleSpan v) (vwBleed v)

checkBleed :: Rules -> SrcSpan -> Sp -> [Diagnostic]
checkBleed r sp bleed =
  [ d
  | bleed < ruBleedMin r,
    d <- at (ruBleedSize r) "G09010" sp ("塗り足しの幅が足りません: " <> mmText bleed <> "（" <> mmText (ruBleedMin r) <> " 以上にします）") []
  ]

{- | The distance of each edge of a rectangle from the same edge of the
trimmed page, inside positive: top, bottom, then physical left/right
or the fore-edge/gutter in facing mode (root ADR 0400).
-}
edges :: PageView -> Rect -> [(Text, Sp)]
edges p (Rect x y w h) =
  let Rect tx ty tw th = pvTrim p
      left = x - tx
      right = (tx + tw) - (x + w)
      horizontal = case pvGutterLeft p of
        Nothing -> [("左", left), ("右", right)]
        Just gutterLeft ->
          let (gutter, outer) = if gutterLeft then (left, right) else (right, left)
           in [("小口", outer), (gutterEdge, gutter)]
   in [("天", (ty + th) - (y + h)), ("地", y - ty)] <> horizontal

{- | The pages with a figure or a fill that goes on over the trim line of each
of the sides, by their numbers in the PDF (root ADR 0845).
-}
colouredEdges :: [EdgeSide] -> View -> [(EdgeSide, [Int])]
colouredEdges sides v = [(side, ps) | side <- sides, let ps = [pvIndex p | p <- vwPages v, any (goesOver p side) (pvFills p <> map ivDrawn (pvImages p))], not (null ps)]
  where
    goesOver p side (Rect x y w h) =
      let Rect tx ty tw th = pvTrim p
          level = y < ty + th && y + h > ty
          upright = x < tx + tw && x + w > tx
          left = level && x < tx && x + w > tx
          right = level && x < tx + tw && x + w > tx + tw
       in case side of
            Head -> upright && y < ty + th && y + h > ty + th
            Tail -> upright && y < ty && y + h > ty
            Fore -> case pvGutterLeft p of
              Just True -> right
              Just False -> left
              -- a single page may be bound on either side
              Nothing -> left || right

-- | G09011: an edge of an image near the trim line that does not reach the bleed line.
trimHazard :: Rules -> View -> [Diagnostic]
trimHazard r v =
  concat
    [ at (ruBleedTrimHazard r) "G09011" (ivSpan iv) ("図版が仕上がりの線の近くにあり、塗り足しまで届いていません: " <> ivPath iv <> "（" <> edge <> "、仕上がりの線から " <> mmText e <> "、" <> pagesPhrase ps <> "）") [pagesFact ps]
    | (iv, ps, (edge, e)) <- perFigure' hazard
    ]
  where
    d = ruTrimHazardDistance r
    b = vwBleed v
    -- -B < e < d; an edge on the trim line (e = 0) also without bleed, as the tests of the ADR ask
    hazard p iv = case [(edge, e) | (edge, e) <- edges p (ivRect iv), e < d, negate b < e || e >= 0] of
      (x : _) -> Just x
      [] -> Nothing
    perFigure' f =
      [ (iv, ps, a)
      | (_, ps, (iv, a) : _) <- groups [(ivSpan iv, pvIndex p, (iv, a)) | p <- vwPages v, iv <- pvImages p, Just a <- [f p iv]]
      ]

-- | G09012: lines of text and rules outside the safe area.
liveArea :: Rules -> View -> [Diagnostic]
liveArea r v =
  concat
    [ at (ruLiveArea r) "G09012" sp ("文字が仕上がりの線に近すぎます: " <> kind <> "（" <> edge <> "、仕上がりの線から " <> mmText e <> "、" <> pagesPhrase ps <> "）") [pagesFact ps]
    | ((kind, edge), ps, (sp, e) : _) <-
        groups
          ( [((lvKind l, edge), pvIndex p, (lvSpan l, e)) | p <- vwPages v, l <- pvLines p, (edge, e) <- take 1 (outside p (lvKind l == frameLineKind && acrossGutter p (lvRect l)) (lvRect l))]
              <> [((rvKind ru, edge), pvIndex p, (vwStyleSpan v, e)) | p <- vwPages v, ru <- pvRules p, (edge, e) <- take 1 (outside p (rvGutter ru /= RuleInPage) (rvRect ru))]
          )
    ]
  where
    {- a line of a text frame across the gutter, and its decorations, are not
    measured at the gutter of a page with the other page of its spread (root ADR 0492) -}
    outside p across rect = [(edge, e) | (edge, e) <- edges p rect, e < ruLiveAreaDistance r, not (across && pvSpreadPartner p && edge == gutterEdge)]
    acrossGutter p rect = any (\(edge, e) -> edge == gutterEdge && e < 0) (edges p rect)

{- | G09123: the text nearer than min to a line of the die that is not along
an edge of the trimmed page, and the text that is cut off: past the
outline on the trimmed page, in a window, or with a line through it (root
ADR 0843).
-}
dieClearance :: Rules -> View -> [Diagnostic]
dieClearance r v
  | ruDieClearance r == LevelOff = []
  | otherwise =
      [ d
      | ((kind, cut), ps, found@((sp, _) : _)) <- groups [((lvKind l, isNothing distance), pvIndex p, (lvSpan l, distance)) | (p, die, es) <- diePages v, l <- pvLines p, Just distance <- [told p die es (lvRect l)]],
        d <-
          if cut
            then at (ruDieClearance r) "G09123" sp ("文字が型で切り落とされます: " <> kind <> "（" <> pagesPhrase ps <> "）") [pagesFact ps]
            else at (ruDieClearance r) "G09123" sp ("文字が型の線に近すぎます: " <> kind <> "（型の線から " <> mmText (minimum [e | (_, Just e) <- found]) <> "、" <> pagesPhrase ps <> "）") [pagesFact ps]
      ]
  where
    least = ruDieClearanceMin r
    -- the distance of a rectangle that is too near, and none for one that is cut off
    told p die es rect
      | cutOff p die rect || any (entersRect rect) es = Just Nothing
      | otherwise = Just <$> nearest least [rectDistance2 rect e | e <- es, near rect e]
    -- only an edge whose box is near can be near
    near (Rect x y w h) ((ax, ay), (bx, by)) = min ax bx < inSp (x + w + least) && max ax bx > inSp (x - least) && min ay by < inSp (y + h + least) && max ay by > inSp (y - least)
    cutOff p die (Rect x y w h) =
      any (`insidePolygon` middle) (dieHolePolygons die)
        || or [not (insidePolygon (dieOutlinePolygon die) c) | c <- [(inSp a, inSp b) | a <- [x, x + w], b <- [y, y + h]], onPage p c]
      where
        middle = (inSp x + inSp w / 2, inSp y + inSp h / 2)
    -- the die is as large as the trimmed page to 0.01 mm
    onPage p (a, b) = let Rect x y w h = pvTrim p in inSp x + slack < a && a < inSp (x + w) - slack && inSp y + slack < b && b < inSp (y + h) - slack
    slack = 10 * dieTolerance + 1

{- | G09124: a side of a figure or of a fill nearer than the bleed to a line
of the die that is not along an edge of the trimmed page, but for a side at
the edge of the bleed or past it (root ADR 0843).
-}
dieBleed :: Rules -> View -> [Diagnostic]
dieBleed r v
  | ruDieBleed r == LevelOff = []
  | otherwise =
      [ d
      | (path, ps, found@((sp, _) : _)) <- groups [(path, pvIndex p, (sp, e)) | (p, _, es) <- diePages v, (path, sp, rect) <- painted p, Just e <- [nearest (vwBleed v) [edgeDistance2 side e | side <- sidesIn p rect, e <- es]]],
        d <-
          at
            (ruDieBleed r)
            "G09124"
            sp
            (maybe "塗りの端が型の線に近すぎます（" (\name -> "図版の端が型の線に近すぎます: " <> name <> "（") path <> "型の線から " <> mmText (minimum (map snd found)) <> "、" <> pagesPhrase ps <> "）")
            [pagesFact ps]
      ]
  where
    painted p = [(Just (ivPath iv), ivSpan iv, ivDrawn iv) | iv <- pvImages p] <> [(Nothing, vwStyleSpan v, rect) | rect <- pvFills p]
    sidesIn p (Rect x y w h) =
      let Rect tx ty tw th = pvTrim p
          b = vwBleed v
          (left, right, bottom, top) = (inSp x, inSp (x + w), inSp y, inSp (y + h))
       in [((left, bottom), (left, top)) | x > tx - b]
            <> [((right, bottom), (right, top)) | x + w < tx + tw + b]
            <> [((left, bottom), (right, bottom)) | y > ty - b]
            <> [((left, top), (right, top)) | y + h < ty + th + b]

-- | The pages with a die, each with the lines of it that the checks of the trimmed page do not see.
diePages :: View -> [(PageView, Die, [Edge])]
diePages v = [(p, die, dieOutlineEdges die <> dieWindowEdges die) | p <- vwPages v, Just die <- [pvDie p]]

-- | The least of the distances, given by their squares, when it is under a limit; in whole sp, rounded down.
nearest :: Sp -> [Rational] -> Maybe Sp
nearest limit squares = case [s | s <- squares, s < inSp limit * inSp limit] of
  [] -> Nothing
  ss -> Just (Sp (floor (sqrt (fromRational (minimum ss) :: Double))))

inSp :: Sp -> Rational
inSp = toRational . L.unSp

-- | The name of the gutter among 'edges'.
gutterEdge :: Text
gutterEdge = "のど"

{- | A line that sticks out past its measure (docs/adr ADR 0210): where,
the message and the facts that G09013 and the G07105 of golem build
share. The amount is in mm rounded up, so that a line 1sp over is
@0.01mm@ over.
-}
data OverfullLine = OverfullLine
  { olSpan :: !SrcSpan,
    olMessage :: !Text,
    olFacts :: ![(Text, Fact)]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The overfull line on a page of the PDF (from 1), by its amount and where.
overfullLine :: Int -> Sp -> SrcSpan -> OverfullLine
overfullLine page amount sp =
  OverfullLine sp ("行が行長から " <> L.mmCeilText amount <> " はみ出しています（" <> pagesPhrase [page] <> "）") [("overfull", FactText (L.mmCeilText amount)), pagesFact [page]]

-- | G09013: a line overfull after line breaking.
overfullLines :: Rules -> View -> [Diagnostic]
overfullLines r v =
  concat
    [ at (ruOverfullLines r) "G09013" (olSpan o) (olMessage o) (olFacts o)
    | p <- vwPages v,
      l <- pvLines p,
      Just (amount, sp) <- [lvOverfull l],
      let o = overfullLine (pvIndex p) amount sp
    ]

{- | G09014: the PDF/X-4 requirements; one diagnostic when the output
intent is missing. The embedding of the fonts is G09019's (docs/adr ADR
0232), so that one cause has one code.
-}
pdfX :: Rules -> View -> [Diagnostic]
pdfX r v
  | ruPdfX r == LevelOff = []
  | otherwise = case vwIntentProfile v of
      Nothing -> at (ruPdfX r) "G09014" (vwStyleSpan v) "PDF/X-4 の要件を満たしていません: 出力インテントがありません（style.toml の [color] に intent を書きます）" [("requirement", FactText "出力インテント")]
      Just _ ->
        concat
          [ at (ruPdfX r) "G09014" (vwStyleSpan v) (message p) (pdfXFacts p)
          | p <- vwX4 v,
            not (isEmbedding p) || x4Unchecked p
          ]
  where
    message p =
      (if x4Unchecked p then "PDF/X-4 の要件を検査できませんでした: " else "PDF/X-4 の要件を満たしていません: ")
        <> x4Requirement p
        <> "（"
        <> x4Detail p
        <> "）"
        <> pdfXLocation p

isEmbedding :: X4Problem -> Bool
isEmbedding p = x4Rule p == "font-not-embedded"

pdfXFacts :: X4Problem -> [(Text, Fact)]
pdfXFacts p =
  [("requirement", FactText (x4Requirement p))]
    <> [("iso-clause", FactText (x4Clause p)) | not (T.null (x4Clause p))]
    <> [("rule", FactText (x4Rule p)) | not (T.null (x4Rule p))]
    <> [("verification", FactText (if x4Unchecked p then "unchecked" else "violation")) | not (T.null (x4Rule p))]
    <> [("ledger-rule", FactText (x4Ledger p)) | not (T.null (x4Ledger p))]
    <> [("unchecked-reason", FactText (reasonText r)) | x4Unchecked p, Just r <- [x4Reason p]]
    <> [("pdf-object", FactInt (toInteger n)) | Just n <- [x4Object p]]
    <> [pagesFact [n] | Just n <- [x4Page p]]

pdfXLocation :: X4Problem -> Text
pdfXLocation p =
  if null parts then "" else "（" <> T.intercalate "、" parts <> "）"
  where
    parts =
      ["ISO 15930-7:2010 " <> x4Clause p | not (T.null (x4Clause p))]
        <> [pagesPhrase [n] | Just n <- [x4Page p]]
        <> ["オブジェクト " <> tshow n | Just n <- [x4Object p]]

-- | G09015: the total ink of a swatch used, on the pages or in a drawing of Emet (root ADR 0794); a swatch of plates lays none of its alternates (root ADR 0838).
inkCoverage :: Rules -> View -> [Diagnostic]
inkCoverage r v
  | ruInkCoverage r == LevelOff = []
  | otherwise =
      concat
        [ at (ruInkCoverage r) "G09015" (vwStyleSpan v) ("色の総インキ量が多すぎます: " <> name <> "（" <> tshow total <> "%、" <> tshow (ruInkMax r) <> "% 超）") [("total", FactInt (toInteger total))]
        | (name, (c, m, y, k)) <- Map.toList (Map.union (vwSwatchesUsed v) (vwFigureSwatches v)),
          name `Map.notMember` vwSwatchPlates v,
          let total = c + m + y + k,
          toInteger total > toInteger (ruInkMax r)
        ]

-- | G09016: the pages are not a multiple of multiple-of.
pageCount :: Rules -> View -> [Diagnostic]
pageCount r v =
  let n = length (vwPages v)
      -- multiple-of is at most 1000000 (Golem.Preflight.Rules.countOf)
      m = max 1 (fromIntegral (ruPageMultiple r))
      short = (m - n `mod` m) `mod` m
   in [ d
      | short /= 0,
        d <- at (ruPageCount r) "G09016" (vwManifestSpan v) ("ページ数が " <> tshow m <> " の倍数ではありません: " <> tshow n <> "（あと " <> tshow short <> " ページ）") [("pages", FactInt (toInteger n))]
      ]

-- | G09017: the blank pages, together.
blankPages :: Rules -> View -> [Diagnostic]
blankPages r v = case [pvIndex p | p <- vwPages v, pvBlank p] of
  [] -> []
  ps -> at (ruBlankPages r) "G09017" (vwManifestSpan v) ("空白のページです（" <> pagesPhrase ps <> "）") [pagesFact ps]

{- | G09018: rules thinner than min, per kind; not the decorations drawn
again on the other page of a spread (root ADR 0492). Then the drawings of
Emet with a line thinner than min on the paper, one per figure with its
thinnest line (root ADR 0794); one command can return more than one, so
the path tells them apart. A line of a plate of finishing whose role has a
min-line is measured by it instead, in G09121 (root ADR 0838).
-}
strokeWeight :: Rules -> View -> [Diagnostic]
strokeWeight r v
  | ruStrokeWeight r == LevelOff = []
  | otherwise =
      concat
        ( [ thin (vwStyleSpan v) kind w ps
          | (kind, ps, w : _) <- groups [(rvKind ru, pvIndex p, rvWeight ru) | p <- vwPages v, ru <- pvRules p, rvGutter ru /= RuleAcrossFromPartner, rvWeight ru < ruStrokeMin r, not (limited (rvPlates ru))]
          ]
            <> [ thin sp ("図版の線 " <> path) (minimum ws) ps
               | ((sp, path), ps, ws@(_ : _)) <- groups [((ivSpan iv, ivPath iv), n, w) | (n, iv) <- images v, Just w <- [figureLine (not . limited) iv], w < ruStrokeMin r]
               ]
        )
  where
    limited = any (maybe False (\limit -> ruFinishingLimits r /= LevelOff && isJust (flMinLine limit)) . limitOf r v)
    thin sp what w ps = at (ruStrokeWeight r) "G09018" sp ("線が細すぎます: " <> what <> "（" <> mmText w <> "、" <> mmText (ruStrokeMin r) <> " 未満、" <> pagesPhrase ps <> "）") [pagesFact ps]

-- | The thinnest line of a drawing of Emet, of those whose plates are asked for, as it is on the paper (root ADR 0794).
figureLine :: ([Text] -> Bool) -> ImageView -> Maybe Sp
figureLine wanted iv = case ivContent iv of
  SvgFigure drawing | not (drawnFromSvg drawing) -> drawingLine wanted iv drawing
  _ -> Nothing

-- | The thinnest line of the drawing of a figure, whole and before it is turned.
drawingLine :: ([Text] -> Bool) -> ImageView -> Drawing -> Maybe Sp
drawingLine wanted iv drawing =
  let (width, height) = drSize drawing
      Rect _ _ rw rh = ivPlaced iv
      (w, h) = if ivTurned iv then (rh, rw) else (rw, rh)
   in thinnestLine wanted (fromInteger (L.unSp w) / width, fromInteger (L.unSp h) / height) (drawingUse drawing)

-- | Each once, in the order of the first.
nubOrdered :: (Eq a) => [a] -> [a]
nubOrdered = reverse . foldl' (\acc x -> if x `elem` acc then acc else x : acc) []

-- | G09019: a font descriptor with none of FontFile, FontFile2 and FontFile3, one per FontName (docs/adr ADR 0232).
fontEmbedding :: Rules -> View -> [Diagnostic]
fontEmbedding r v
  | ruFontEmbedding r == LevelOff = []
  | otherwise =
      concat
        [ at (ruFontEmbedding r) "G09019" (vwStyleSpan v) ("フォントを埋め込んでいません: " <> name <> maybe "" pdfXLocation finding) (("font", FactText name) : maybe [] pdfXFacts finding)
        | (name, finding) <- nubBy (\l r' -> fst l == fst r') findings
        ]
  where
    findings = case vwIntentProfile v of
      Nothing -> [(name, Nothing) | name <- vwUnembeddedFonts v]
      Just _ -> [(x4Detail p, Just p) | p <- vwX4 v, isEmbedding p, not (x4Unchecked p)]

-- | G09020: a spot colour space, one per colorant (docs/adr ADR 0232).
spotColors :: Rules -> View -> [Diagnostic]
spotColors r v =
  concat
    [ at (ruSpotColors r) "G09020" (vwStyleSpan v) ("特色の色空間があります: " <> name) [("colorant", FactText name)]
    | name <- nubOrdered (vwSpotColorants v),
      not (maybe False (\role -> (name, role) `Set.member` allowed) (Map.lookup name (vwSpotRoles v)))
    ]
  where
    allowed = Set.fromList (ruSpotColorsAllowed r)

{- | G09117: a plate of style.toml that no page paints with an amount that is
not 0, one per plate (root ADR 0837).
-}
unusedPlates :: Rules -> View -> [Diagnostic]
unusedPlates r v
  -- off reads no content stream (the view is lazy)
  | ruUnusedPlates r == LevelOff = []
  | otherwise =
      concat
        [ at (ruUnusedPlates r) "G09117" (vwStyleSpan v) ("どのページも塗らない版があります: " <> name) [("colorant", FactText name)]
        | name <- unpaintedPlates v
        ]

-- ------------------------------------------------------------------ the plates of finishing

-- | The role of a plate that paints no ink: neither spot nor white (root ADR 0838).
finishingRole :: View -> Text -> Maybe Text
finishingRole v plate = case Map.lookup plate (vwSpotRoles v) of
  Just role | role `elem` finishingRoles -> Just role
  _ -> Nothing

-- | What the rules write for the role of a plate of finishing.
limitOf :: Rules -> View -> Text -> Maybe FinishingLimit
limitOf r v plate = do
  role <- finishingRole v plate
  Map.lookup role (Map.fromList [(flRole l, l) | l <- ruFinishingRoles r])

{- | The paints with their plates of finishing that get an amount that is not
0; none is read when no page paints such a plate.
-}
finishingAreas :: View -> [(PaintArea, [Text])]
finishingAreas v
  | null (paintedFinishing v) = []
  | otherwise = [(a, filter (isJust . finishingRole v) (parInked a)) | a <- vwPaintAreas v]

-- | The plates of finishing the pages paint, in the order of their names, with their roles.
paintedFinishing :: View -> [(Text, Text)]
paintedFinishing v = [(plate, role) | plate <- Set.toAscList (vwPaintedPlates v), Just role <- [finishingRole v plate]]

{- | Whether a paint is of the print: all but the marks of the trim, and
the paints whose colorants are of finishing and whose other ones get
nothing. One without a colorant of finishing knocks out what is under it
even at 0.
-}
isPrint :: View -> PaintArea -> Bool
isPrint v a = case parColorants a of
  Nothing -> True
  Just colorants
    | "All" `elem` colorants -> False
    | any finishing colorants -> any (\c -> not (finishing c) && c /= "None") (parInked a)
    | otherwise -> any (/= "None") colorants
  where
    finishing = isJust . finishingRole v

{- | G09118 to G09120: a plate of finishing painted without overprint, or
transparently, or with print over it later on its page; one per plate and
kind, with their pages (root ADR 0838).
-}
finishingPlates :: Rules -> View -> [(Text, Int)] -> [Diagnostic]
finishingPlates r v covered
  -- off reads no content stream (the view is lazy)
  | ruFinishingPlates r == LevelOff = []
  | otherwise =
      report "G09118" "加工版が下の印刷を抜きます" "スウォッチの overprint-fill と overprint-stroke を true にします" (painted' (not . parOverprint))
        <> report "G09119" "加工版を透明に塗っています" "不透明度を 1 に、描画モードを Normal にし、soft mask を外します" (painted' parTransparent)
        <> report "G09120" "加工版の上に印刷内容を描いています" "加工版を、重なる印刷内容の後に描きます" covered
  where
    areas = finishingAreas v
    painted' wrong = [(plate, parPage a) | (a, plates) <- areas, not (null plates), wrong a, plate <- plates]
    report code what remedy found =
      concat
        [ at (ruFinishingPlates r) code (vwStyleSpan v) (what <> ": " <> plate <> "（" <> pagesPhrase ps <> "）。" <> remedy) [("colorant", FactText plate), pagesFact ps]
        | (plate, ps, _) <- sortOn (\(plate, _, _) -> plate) (groups [(plate, page, ()) | (plate, page) <- found])
        ]

{- | Why the plates of finishing cannot each have a PDF of its own (root ADR
0840), whatever preflight.toml says of them: G08163, one per plate and
kind, with their pages. What a plate would lose or hide is what G09118 to
G09120 find, and here at a tint of 0 too, which takes away what is under it;
the Bool is whether a tint is only of none or all of a plate.
-}
splitFaults :: Bool -> View -> [Diagnostic]
splitFaults solid v =
  report "下の印刷を抜く塗りがあります" "スウォッチの overprint-fill と overprint-stroke を true にします" (touching (not . parOverprint) knocking)
    <> report "透明な塗りがあります" "不透明度を 1 に、描画モードを Normal にし、soft mask を外します" (touching parTransparent finishingOf)
    <> report "加工版の上に印刷内容を描いています" "加工版を、重なる印刷内容の後に描きます" (coveredFinishing v)
    <> report "ほかの色材と一つのシェーディングか画像に入っています" "加工版のシェーディングと画像を、ほかの色材と別に描きます" (touching (\a -> parSampled a && maybe False ((> 1) . length) (parColorants a)) finishingOf)
    <> report "濃度が 0 でも 65535 でもない塗りがあります" "濃度を 65535 にするか、[targets.pdf] に finishing-plate-tints = \"any\" と書きます" (if solid then touching (const True) (filter isFinishing . parPartial) else [])
    <> report "高さの版は、墨の濃度では高さを伝えられません" "finishing-plates を \"in-pdf\" にするか、height の版を塗りません" [found | found@(plate, _) <- touching (const True) parInked, finishingRole v plate == Just "height"]
  where
    isFinishing = isJust . finishingRole v
    finishingOf = filter isFinishing . fromMaybe [] . parColorants
    -- a paint of another colorant too knocks out as much without the plate
    knocking a = [plate | plate <- finishingOf a, plate `elem` parInked a || all isFinishing (fromMaybe [] (parColorants a))]
    touching wrong plates = [(plate, parPage a) | a <- vwPaintAreas v, wrong a, plate <- plates a]
    report what remedy found =
      [ (diagnostic "G08163" Error (vwStyleSpan v) ("加工版を別の PDF に分けられません: " <> plate <> "（" <> pagesPhrase ps <> "）。" <> what <> "。" <> remedy)) {diagFacts = [("colorant", FactText plate), pagesFact ps]}
      | (plate, ps, _) <- sortOn (\(plate, _, _) -> plate) (groups [(plate, page, ()) | (plate, page) <- found])
      ]

-- | The plates of finishing with print over them later on the page, with the page.
coveredFinishing :: View -> [(Text, Int)]
coveredFinishing = concatMap fst . coveredPages

-- | 'coveredFinishing' page by page, each with what it takes.
coveredPages :: View -> [([(Text, Int)], PageWork)]
coveredPages v =
  [ (found, pageWork page (map fst onPage) (foldr (\(a, plates) rest -> (null plates || (parOverprint a `seq` parTransparent a)) `seq` rest) (length found `seq` ()) onPage))
  | (page, onPage) <- areasByPage v,
    let found = [(plate, page) | (plate, _) <- paintedFinishing v, or [overlap (parRegion a) (parRegion b) | (a, plates) : later <- tails onPage, plate `elem` plates, (b, _) <- later, isPrint v b]]
  ]

areasByPage :: View -> [(Int, [(PaintArea, [Text])])]
areasByPage v = Map.toAscList (Map.map reverse (Map.fromListWith (<>) [(parPage a, [area]) | area@(a, _) <- finishingAreas v]))

pageWork :: Int -> [PaintArea] -> () -> PageWork
pageWork page areas = PageWork page (length areas)

data Clearance = EdgeClearance | FoldClearance
  deriving stock (Eq)

{- | G09121: a line of a plate of finishing thinner than the min-line of its
role, or a paint of it nearer than its clearances to an edge of the
trimmed page or to a fold; and G09122, a notice for each role painted
without a value of the printer (root ADR 0838).
-}
finishingLimits :: Rules -> View -> [(Clearance, Text, Int, Sp)] -> [Diagnostic]
finishingLimits r v clearances
  | ruFinishingLimits r == LevelOff = []
  | otherwise = thinRules <> thinDrawings <> near "加工版が仕上がりの線に近すぎます" flEdgeClearance EdgeClearance <> near "加工版が折りの位置に近すぎます" flFoldClearance FoldClearance <> unwritten
  where
    painted' = paintedFinishing v
    frames = Map.fromList (zip [1 ..] (vwFrames v))
    limits = [(plate, role, limit) | (plate, role) <- painted', Just limit <- [limitOf r v plate]]
    warn sp what plate role found least ps =
      at (ruFinishingLimits r) "G09121" sp (what <> ": " <> plate <> "（用途 " <> role <> "、" <> mmText found <> "、" <> mmText least <> " 未満、" <> pagesPhrase ps <> "）") [("colorant", FactText plate), ("role", FactText role), pagesFact ps]
    thinRules =
      concat
        [ warn (vwStyleSpan v) ("加工版の線が細すぎます: " <> kind) plate role (minimum ws) least ps
        | (plate, role, limit) <- limits,
          Just least <- [flMinLine limit],
          (kind, ps, ws@(_ : _)) <- groups [(rvKind ru, pvIndex p, rvWeight ru) | p <- vwPages v, ru <- pvRules p, rvGutter ru /= RuleAcrossFromPartner, plate `elem` rvPlates ru, rvWeight ru < least]
        ]
    thinDrawings =
      concat
        [ warn sp ("加工版の線が細すぎます: 図版の線 " <> path) plate role (minimum ws) least ps
        | (plate, role, limit) <- limits,
          Just least <- [flMinLine limit],
          ((sp, path), ps, ws@(_ : _)) <- groups [((ivSpan iv, ivPath iv), n, w) | (n, iv) <- images v, SvgFigure drawing <- [ivContent iv], Just w <- [drawingLine (plate `elem`) iv drawing], w < least]
        ]
    -- the paints of a plate nearer than a clearance, the nearest with the pages of them all
    near what clearance kind =
      concat
        [ warn (vwStyleSpan v) what plate role (minimum ds) least ps
        | (plate, role, limit) <- limits,
          not (onEdges role),
          Just least <- [clearance limit],
          (_, ps, ds@(_ : _)) <- groups [((), page, d) | (kind', plate', page, d) <- clearances, kind' == kind, plate' == plate]
        ]
    folded role = or [True | (a, plates) <- finishingAreas v, any ((== Just role) . finishingRole v) plates, Just frame <- [Map.lookup (parPage a) frames], Just (Folds xs ys) <- [pfFolds frame], not (null xs && null ys)]
    unwritten =
      [ (notice "G09122" (vwStyleSpan v) ("加工版の用途に印刷所の値がありません: " <> role <> "（" <> T.intercalate "、" keys <> "）。印刷所に確かめて、preflight.toml の [finishing-limits] の roles に書きます")) {diagFacts = [("role", FactText role), ("keys", FactTexts keys)]}
      | role <- finishingRoles,
        plate : _ <- [[plate | (plate, role') <- painted', role' == role]],
        let written field = maybe False (isJust . field) (limitOf r v plate)
            keys = ["min-line" | not (written flMinLine)] <> ["edge-clearance" | not (written flEdgeClearance), not (onEdges role)] <> ["fold-clearance" | not (written flFoldClearance), not (onEdges role), folded role],
        not (null keys)
      ]

-- the lines that cut, crease and perforate are on the edges and the folds (root ADR 0843)
onEdges :: Text -> Bool
onEdges = (`elem` ["cut", "crease", "perforate"])

-- | The paints of finishing nearer than a clearance of their plate, page by page, each with what it takes.
clearancePages :: Rules -> View -> [([(Clearance, Text, Int, Sp)], PageWork)]
clearancePages r v =
  [ (found, pageWork page [a | (a, _ : _) <- onPage] (foldr (\(_, _, _, d) rest -> d `seq` rest) () found))
  | (page, onPage) <- areasByPage v,
    let found =
          [ (kind, plate, page, Sp (floor d))
          | (plate, role) <- paintedFinishing v,
            not (onEdges role),
            Just limit <- [limitOf r v plate],
            (kind, Just least, distances) <- [(EdgeClearance, flEdgeClearance limit, fromEdges), (FoldClearance, flFoldClearance limit, fromFolds)],
            (a, plates) <- onPage,
            plate `elem` plates,
            Just frame <- [Map.lookup page frames],
            Just d <- [nearer (fromInteger (L.unSp least)) (distances frame) (parRegion a)]
          ]
  ]
  where
    frames = Map.fromList (zip [1 ..] (vwFrames v))
    -- the distance when it is under the least; the box that the paint can reach is tried first, as the parts of a stroke take long
    nearer least distance covered = do
      let below d = if d < least then Just d else Nothing
      _ <- distance (maybeToList (regionReach covered)) >>= below
      distance (regionParts covered) >>= below
    fromEdges frame covered =
      let Rect tx ty tw th = pfTrimBox frame
       in case [d | Box x0 y0 x1 y1 <- covered, d <- [x0 - inSp tx, y0 - inSp ty, inSp (tx + tw) - x1, inSp (ty + th) - y1]] of
            [] -> Nothing
            ds -> Just (max 0 (minimum ds))
    fromFolds frame covered =
      case [d | Just (Folds xs ys) <- [pfFolds frame], Box x0 y0 x1 y1 <- covered, d <- [away (inSp x) x0 x1 | x <- xs] <> [away (inSp y) y0 y1 | y <- ys]] of
        [] -> Nothing
        ds -> Just (minimum ds)
    away line low high = maximum [0, low - line, line - high]

{- | G09021: a colour of the content of a page on the C, M or Y plate, one
per colour space and components in the order they first appear, with
their pages (docs/adr ADR 0232). The colorants of the plates of finishing are
not counted (root ADR 0838). The colours inside Form XObjects (the PDF
and SVG figures) and the images are G09008's.
-}
cmyPlates :: Rules -> View -> [Diagnostic]
cmyPlates r v
  -- off reads no content stream (the view is lazy)
  | ruCmyPlates r == LevelOff = []
  | otherwise =
      concat
        [ at (ruCmyPlates r) "G09021" (vwStyleSpan v) ("C、M、Y の版に出る色があります: " <> swatch sp cs <> color <> "（" <> pagesPhrase ps <> "）") [("color", FactText color), pagesFact ps]
        | ((sp, cs), ps, _) <- groups [((paSpace p, paComponents p), paPage p, ()) | p <- vwPaints v, paSource p == PageContent, onCmy (isJust . finishingRole v) (paSpace p) (paComponents p)],
          let color = T.unwords (spaceName sp : cs)
        ]
  where
    swatch sp cs = case (sp, mapM decimal cs) of
      (PsDeviceCmyk, Just [c, m, y, k]) ->
        case [name | (name, (c', m', y', k')) <- Map.toList (vwSwatchesUsed v), map Color.percentRatio [c', m', y', k'] == [c, m, y, k]] of
          name : _ -> name <> "、"
          [] -> ""
      _ -> ""

{- | G09107: an image the content stream of a page paints itself, not a
figure, in a colour space the @allowed@ of [image-color-space] does not
have, one per colour space in the order they first appear, with their pages
(root ADR 0644). The colour emoji drawn as images are such images. An
Indexed image is named by its base.
-}
pageImageColorSpace :: Rules -> View -> [Diagnostic]
pageImageColorSpace r v
  | ruPageImageColorSpace r == LevelOff = []
  | otherwise =
      concat
        [ at (ruPageImageColorSpace r) "G09107" (vwStyleSpan v) ("この設定では使えない色空間の画像がページにあります: " <> cs <> "（" <> pagesPhrase ps <> "）") [("color-space", FactText cs), pagesFact ps]
        | (cs, ps, _) <- groups [(name, pimPage i, ()) | i <- vwPageImages v, pimSource i == PageContent, let name = paintSpaceName (pimSpace i), name `notElem` ruColorSpacesAllowed r]
        ]

{- | G09108: a fill or stroke of the content stream of a page in an RGB
colour space (DeviceRGB, CalRGB or an ICCBased space of three components),
one per colour space in the order they first appear, with their pages
(root ADR 0644). The colours inside Form XObjects (the figures) are not
read.
-}
pageRgbPaint :: Rules -> View -> [Diagnostic]
pageRgbPaint r v
  | ruPageRgbPaint r == LevelOff = []
  | otherwise =
      concat
        [ at (ruPageRgbPaint r) "G09108" (vwStyleSpan v) ("ページに RGB の色があります: " <> spaceName sp <> "（" <> pagesPhrase ps <> "）") [("color-space", FactText (spaceName sp)), pagesFact ps]
        | (sp, ps, _) <- groups [(paSpace p, paPage p, ()) | p <- vwPaints v, paSource p == PageContent, paSpace p `elem` [PsDeviceRgb, PsIccBased 3]]
        ]

{- | G09109: something transparent in a page or a figure (a soft mask, a
constant alpha below 1, a blend mode other than Normal), one per kind in
the order they first appear, with their pages (root ADR 0644).
-}
transparency :: Rules -> View -> [Diagnostic]
transparency r v
  | ruTransparency r == LevelOff = []
  | otherwise =
      concat
        [ at (ruTransparency r) "G09109" (vwStyleSpan v) ("透明を使っています: " <> kind <> "（" <> pagesPhrase ps <> "）") [("transparency", FactText kind), pagesFact ps]
        | (kind, ps, _) <- groups [(kindName (trKind t), trPage t, ()) | t <- vwTransparencies v]
        ]
  where
    kindName = \case
      SoftMaskImage _ -> "画像の soft mask"
      SoftMaskState _ -> "グラフィックス状態の soft mask"
      ConstantAlpha _ k _ -> k <> " が 1 未満"
      BlendMode _ mode -> "描画モード " <> mode

{- | The name of the colour space of an image in the words of @allowed@
(root ADR 0644): an ICC profile by its number of components, as
'colorUseName' names one.
-}
paintSpaceName :: PaintSpace -> Text
paintSpaceName = \case
  PsDeviceGray -> "gray"
  PsDeviceRgb -> "rgb"
  PsDeviceCmyk -> "cmyk"
  PsIccBased 1 -> "gray"
  PsIccBased 3 -> "rgb"
  PsIccBased 4 -> "cmyk"
  PsIccBased _ -> "icc"
  PsLab -> "lab"
  other -> spaceName other

{- | Whether a colour is on the C, M or Y plate (docs/adr ADR 0232), by which
colorants are of finishing: a colour of those alone is not (root ADR 0838).
-}
onCmy :: (Text -> Bool) -> PaintSpace -> [Text] -> Bool
onCmy finishing sp cs = case sp of
  PsDeviceGray -> False
  PsIccBased 1 -> False
  PsSeparation "All" -> False
  PsSeparation c | finishing c -> False
  PsDeviceN names | not (null names), all finishing names -> False
  PsDeviceCmyk -> not (all isZero (take 3 cs))
  PsIccBased 4 -> not (all isZero (take 3 cs))
  _ -> True
  where
    isZero t = decimal t == Just 0

-- | A number as a content stream writes it: an integer or a decimal, with a sign.
decimal :: Text -> Maybe Rational
decimal t0 =
  let (sign, t) = case T.uncons t0 of
        Just ('-', rest) -> (-1, rest)
        Just ('+', rest) -> (1, rest)
        _ -> (1, t0)
      (i, f) = T.breakOn "." t
      f' = T.drop 1 f
      digits = T.all (`elem` ['0' .. '9'])
      value x = if T.null x then 0 else read (T.unpack x) :: Integer
   in if digits i && digits f' && not (T.null i && T.null f') && T.length t <= 40
        then Just (sign * (fromInteger (value i) + fromInteger (value f') / 10 ^ T.length f'))
        else Nothing

-- | The name of a colour space in the message of G09021.
spaceName :: PaintSpace -> Text
spaceName = \case
  PsDeviceGray -> "DeviceGray"
  PsDeviceRgb -> "DeviceRGB"
  PsDeviceCmyk -> "DeviceCMYK"
  PsIccBased _ -> "ICCBased"
  PsLab -> "Lab"
  PsSeparation c -> "Separation " <> c
  PsDeviceN cs -> T.unwords ("DeviceN" : cs)
  PsPattern -> "Pattern"
  PsIndexed -> "Indexed"
  PsUnknown n -> n
