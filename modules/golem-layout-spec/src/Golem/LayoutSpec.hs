{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DerivingStrategies #-}

{- | Page geometry from style.toml (golem-layout-spec ADR 0001): the type
area, its position, the line grid, columns, the sidenote column and the
positions of running heads and folios. All lengths are sp; the origin
is the bottom-left corner of the page, as in PDF.
-}
module Golem.LayoutSpec
  ( Rect (..),
    Side (..),
    Align (..),
    PageAnchor (..),
    MasterGeometry (..),
    PageGeometry (..),
    pgBindingRight,
    gutterSideFor,
    spreadPartner,
    HiddenFolioGeometry (..),
    pageGeometry,
    gutterSide,
    typeAreaFor,
    columnsFor,
    sidenoteAreaFor,
    baselineRatio,
    runningHeadBaselines,
    Shape (..),
    ShapeContent (..),
    pathShape,
  )
where

import Control.Monad (join)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Geometry (Path, Rect (..))
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (CharStyleDef (..), Dim (..), FrameXFrom (..), Grid (..), GridPosition (..), HeadingStyle (..), HiddenFolio (..), HiddenFolioPages (..), LineStyleDef (..), MasterDef (..), MasterPlace (..), Page (..), PageLayout (..), ParaStyleDef (..), PathDef (..), RuleSpec (..), RunningContent (..), RunningHeadDef (..), SidenoteStyle (..), Style (..), baselineRatio, charStyle, dimToSp, effectiveHiddenFolio, pageBindingRight, pageTrimSize, paraStyle, styleColumnCount, styleVertical)
import Golem.Syntax
import Golem.Syntax.SameKey (SameKey)

data Side = SideLeft | SideRight
  deriving stock (Eq, Show)

data Align = AlignStart | AlignCenter | AlignEnd
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | A point and how text is aligned to it horizontally.
data PageAnchor = PageAnchor {anX :: !Sp, anY :: !Sp, anAlign :: !Align}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

data MasterGeometry = MasterGeometry
  { -- | the contents of odd and even pages and their anchors (golem-driver ADR 0014); no anchors for a head the markup of a frame puts (root ADR 0809)
    mgRunningHead :: !(Maybe (RunningContent, RunningContent, Maybe (PageAnchor, PageAnchor))),
    -- | number format and the anchors on odd and even pages; no anchors for a folio the markup of a frame puts (root ADR 0809)
    mgFolio :: !(Maybe (Text, Maybe (PageAnchor, PageAnchor))),
    -- | the character style of the running head, the same on odd and even pages (docs/adr/0364)
    mgHeadStyle :: !(Maybe Text),
    -- | the character style of the folio (docs/adr/0364)
    mgFolioStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

data PageGeometry = PageGeometry
  { pgPageSize :: !(Sp, Sp),
    pgVertical :: !Bool,
    pgLayout :: !PageLayout,
    pgFontSize :: !Sp,
    pgLinePitch :: !Sp,
    -- | the type area of odd pages
    pgTypeArea :: !Rect,
    -- | the type area of even pages
    pgTypeAreaEven :: !Rect,
    {- | line positions measured from the type area: in horizontal writing
    the baselines from its top edge, in vertical writing the centre
    lines from its right edge. The same on every page and column, so
    lines align across a spread.
    -} pgLineGrid :: ![Sp],
    -- | columns of odd pages, in reading order
    pgColumns :: ![Rect],
    pgColumnsEven :: ![Rect],
    -- | the sidenote column of odd and even pages
    pgSidenotes :: !(Maybe (Rect, Rect)),
    pgMasters :: !(Map Text MasterGeometry),
    {- | the hidden folios (golem-driver ADR 0021): only when they are
    enabled and the PDF has crop marks
    -} pgHiddenFolio :: !(Maybe HiddenFolioGeometry),
    -- | the grid lines between the text and the footnotes (golem-driver ADR 0024)
    pgNoteSeparator :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The hidden folios of a PDF with crop marks (golem-driver ADR 0021).
data HiddenFolioGeometry = HiddenFolioGeometry
  { -- | the size of the digits and their advance down the column
    hgSize :: !Sp,
    -- | from the trim line of the gutter to the centre line of the column
    hgGutter :: !Sp,
    -- | on every page, not only on the pages without a folio
    hgAll :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

{- | Which side of the page the gutter is on. Pages of a right-bound book
turn to the left, so an odd page is the left page of a spread and its
binding edge is on its right; a left-bound book is the mirror image.
-}
gutterSide :: Bool -> Int -> Side
gutterSide bindingRight page
  | bindingRight == odd page = SideRight
  | otherwise = SideLeft

-- | Single pages have no binding edge (root ADR 0400).
gutterSideFor :: PageLayout -> Int -> Maybe Side
gutterSideFor SinglePage _ = Nothing
gutterSideFor layout p = Just (gutterSide (layout == FacingRight) p)

{- | The other page of the spread of physical page n (from 1) of a book of
@total@ pages (root ADR 0492): an even page faces the page after it, an
odd page from the third the page before it; the first page, a last even
page and every page of single pages (root ADR 0400) have none. The other
page is on the side of the gutter ('gutterSideFor').
-}
spreadPartner :: PageLayout -> Int -> Int -> Maybe Int
spreadPartner SinglePage _ _ = Nothing
spreadPartner _ total n
  | even n && n + 1 <= total = Just (n + 1)
  | odd n && n >= 3 = Just (n - 1)
  | otherwise = Nothing

pgBindingRight :: PageGeometry -> Bool
pgBindingRight = (== FacingRight) . pgLayout

typeAreaFor :: PageGeometry -> Int -> Rect
typeAreaFor g p = if odd p then pgTypeArea g else pgTypeAreaEven g

columnsFor :: PageGeometry -> Int -> [Rect]
columnsFor g p = if odd p then pgColumns g else pgColumnsEven g

sidenoteAreaFor :: PageGeometry -> Int -> Maybe Rect
sidenoteAreaFor g p = (\(o, e) -> if odd p then o else e) <$> pgSidenotes g

{- | The page geometry, or an error at the top of @fid@: style.toml, or the
manifest without one (golem-driver ADR 0016). The first condition that
fails is reported, alone, its code by the cause (root ADR 0547): G07001
without [page] or [page.grid], G07155 for a value of the grid, G07156 for
a type area out of the page, G07157 for sidenotes the page cannot have,
G07158 for the footnote rule, G07159 for a paragraph or heading rule. The page size and the positions of master
pages were checked when style.toml was read (G03017, G03018).
-}
pageGeometry :: FileId -> Bool -> Style -> Either [Diagnostic] PageGeometry
pageGeometry fid marks style = case stPage style of
  Nothing -> Left [err "style.toml に [page] がないため、版面を計算できません"]
  Just page -> case pageGrid page of
    Nothing -> Left [err "style.toml に [page.grid] がないため、版面を計算できません"]
    Just grid -> geometry page grid (pageTrimSize page)
  where
    err = errOf "G07001"
    errOf code = diagnostic code Error (mkSpan fid 0 0)
    geometry page grid (pw, ph) = do
      fs <- case gridFontSize grid of
        Abs s | s > 0 -> Right s
        _ -> Left [errOf "G07155" "文字の大きさは絶対的な寸法で書いてください"]
      let n = toInteger (gridCharacters grid)
          nLines = toInteger (gridLines grid)
          cols = toInteger (styleColumnCount style)
          pitch = dimToSp fs (gridLinePitch grid)
          gap = maybe 0 (dimToSp fs) (gridColumnGap grid)
          vertical = styleVertical style
          lineDepth = pitch * fromInteger (nLines - 1) + fs -- across the lines
          cellAdvance = maybe fs (dimToSp fs) (gridCharacterAdvance grid)
          columnLength = cellAdvance * fromInteger (n - 1) + fs -- the final cell ends at its unchanged glyph size (root ADR 0380)
          (taW, taH)
            | vertical = (lineDepth, fromInteger cols * columnLength + fromInteger (cols - 1) * gap)
            | otherwise = (fromInteger cols * columnLength + fromInteger (cols - 1) * gap, lineDepth)
          top = dimToSp fs (gridTop grid)
          layout = pageLayout page
          bindingRight = pageBindingRight page
          areaOn p =
            let y = ph - top - taH
                x = case gridPosition grid of
                  LeftPosition d -> dimToSp fs d
                  RightPosition d -> pw - dimToSp fs d - taW
                  GutterPosition d -> case gutterSide bindingRight p of
                    SideLeft -> dimToSp fs d
                    SideRight -> pw - dimToSp fs d - taW
             in Rect x y taW taH
          odd' = areaOn 1
          even' = areaOn 2
          columnsOf (Rect x y _ _)
            | vertical = [Rect x (y + taH - fromInteger (i + 1) * columnLength - fromInteger i * gap) taW columnLength | i <- [0 .. cols - 1]]
            | otherwise =
                -- columns run in the line direction: left to right
                [Rect (x + fromInteger i * (columnLength + gap)) y columnLength taH | i <- [0 .. cols - 1]]
          grid'
            | vertical = [fromInteger i * pitch + Sp (unSp fs `div` 2) | i <- [0 .. nLines - 1]]
            | otherwise = [fromInteger i * pitch + Sp (round (fromInteger (unSp fs) * baselineRatio)) | i <- [0 .. nLines - 1]]
          overflow (Rect x y w h) = x < 0 || y < 0 || x + w > pw || y + h > ph
      if n <= 0 || nLines <= 0 || cols <= 0 || pitch < fs
        then Left [errOf "G07155" "字数、行数、段数は 1 以上、行送りは文字の大きさ以上にしてください"]
        else
          if overflow odd' || overflow even'
            then Left [errOf "G07156" "版面がページからはみ出しています"]
            else do
              sidenotes <- case stSidenotes style of
                Nothing -> Right Nothing
                Just _ | vertical -> Left [errOf "G07157" "縦組みの版面には傍注の領域を設けられません"]
                -- no sidenote column on a page of columns (docs/adr ADR 0018)
                Just _ | cols > 1 -> Left [errOf "G07157" "段組みの版面には傍注の領域を設けられません"]
                Just sn -> do
                  let w = dimToSp fs (snWidth sn)
                      g = dimToSp fs (snGap sn)
                      placeOn p r@(Rect x y _ h)
                        | snSide sn == "left" = Rect (x - g - w) y w h
                        | snSide sn == "right" = Rect (x + rectW r + g) y w h
                        | otherwise = case gutterSide bindingRight p of
                            SideLeft -> Rect (x + rectW r + g) y w h -- fore-edge on the right
                            SideRight -> Rect (x - g - w) y w h
                      so = placeOn 1 odd'
                      se = placeOn 2 even'
                  if overflow so || overflow se
                    then Left [errOf "G07156" "版面と傍注の領域の合計がページからはみ出しています"]
                    else Right (Just (so, se))
              {- the rule before footnotes no longer than a line of a column, and
              the grid lines of the separator (golem-driver ADR 0024) -}
              separator <- case stNotesRule style of
                Nothing -> Right 1
                Just rule
                  | maybe 0 (dimToSp fs) (rsLength rule) > columnLength -> Left [errOf "G07158" "脚注の区切り線の length が行長を超えます"]
                  | otherwise -> Right (separatorLines fs pitch rule)
              -- paragraph and heading rules inside the trim and half the gap (golem-driver ADR 0027)
              let margins =
                    let side (Rect x y w h) = (x, pw - x - w, ph - y - h, y)
                        (l1, r1, t1, b1) = side odd'
                        (l2, r2, t2, b2) = side even'
                     in (min l1 l2, min r1 r2, min t1 t2, min b1 b2)
              mapM_ (\m -> Left [errOf "G07159" m]) (take 1 (ruleChecks style fs columnLength (cols > 1) gap vertical margins))
              let masters = Map.map (masterGeometry ph bindingRight odd' even') (stMasters style)
              runningHeadFits style fid ph fs pitch masters
              hidden <- if layout == SinglePage then Right Nothing else hiddenFolioGeometry fid marks style pw bindingRight [(1, odd' : maybe [] (pure . fst) sidenotes), (2, even' : maybe [] (pure . snd) sidenotes)]
              Right
                PageGeometry
                  { pgPageSize = (pw, ph),
                    pgVertical = vertical,
                    pgLayout = layout,
                    pgFontSize = fs,
                    pgLinePitch = pitch,
                    pgTypeArea = odd',
                    pgTypeAreaEven = even',
                    pgLineGrid = grid',
                    pgColumns = columnsOf odd',
                    pgColumnsEven = columnsOf even',
                    pgSidenotes = sidenotes,
                    pgMasters = masters,
                    pgHiddenFolio = hidden,
                    pgNoteSeparator = separator
                  }

{- | The messages of the paragraph and heading rules that go out of the
trim or over half the column gap (golem-driver ADR 0027): the paragraph
styles by name, then the headings by level. Along the line, the start
and the end of a rule from its indents and length, zw at the size of the
style; across the lines, a rule out of its column (keep-in-column =
false) takes its inner space and weight from the margin. Margins are
the narrower of the odd and even pages: left, right, top, bottom.
-}
ruleChecks :: Style -> Sp -> Sp -> Bool -> Sp -> Bool -> (Sp, Sp, Sp, Sp) -> [Text]
ruleChecks style fs measure columned gap vertical (ml, mr, mt, mb) =
  [ owner <> " の罫線が" <> problem
  | (owner, size, before, r) <- rules,
    Just problem <- [check size before r]
  ]
  where
    rules =
      [ ("段落スタイル " <> n, maybe fs (dimToSp fs) (psSize d), True, r)
      | n <- Map.keys (stParaStyles style),
        Just d <- [paraStyle style (Just n)],
        Just r <- [join (psRuleBefore d)]
      ]
        <> [ ("段落スタイル " <> n, maybe fs (dimToSp fs) (psSize d), False, r)
           | n <- Map.keys (stParaStyles style),
             Just d <- [paraStyle style (Just n)],
             Just r <- [join (psRuleAfter d)]
           ]
        <> [ ("見出し " <> T.pack (show l), maybe fs (dimToSp fs) (hsSize h), b, r)
           | (l, h) <- Map.toList (stHeadings style),
             (b, Just r) <- [(True, hsRuleBefore h), (False, hsRuleAfter h)]
           ]
    -- along the lines: the start and end margins; across: the margin before or after the lines
    (startRoom, endRoom) = if vertical then (mt, mb) else (ml, mr)
    (beforeRoom, afterRoom) = if vertical then (mr, ml) else (mt, mb)
    check size before r =
      let start = dimToSp size (rsStartIndent r)
          len = maybe (measure - start - maybe 0 (dimToSp size) (rsEndIndent r)) (dimToSp size) (rsLength r)
          outStart = max 0 (negate start)
          outEnd = max 0 (start + len - measure)
          inner = maybe 0 (dimToSp fs) (if before then rsSpaceAfter r else rsSpaceBefore r)
          across = inner + rsWeight r
          room = if before then beforeRoom else afterRoom
       in if outStart > startRoom || outEnd > endRoom || (not (rsKeepInColumn r) && across > room)
            then Just "仕上がりの線を超えます"
            else
              if columned && 2 * max outStart outEnd > gap
                then Just "段間の半分を超えます"
                else Nothing

{- | Whether the anchor of a running head is in the head margin rather than
the foot margin: the middle of the head margin is above the middle of
the page, the middle of the foot margin below it.
-}
anchorAtHead :: Sp -> PageAnchor -> Bool
anchorAtHead ph a = 2 * anY a > ph

{- | The baselines of the lines of a running head (golem-driver ADR 0022),
in their order, at a pitch: the line nearest the type area is on the
anchor, the others go out towards the edge of the page.
-}
runningHeadBaselines :: Sp -> Sp -> PageAnchor -> Int -> [Sp]
runningHeadBaselines ph pitch a n
  | anchorAtHead ph a = [anY a + fromIntegral (n - 1 - i) * pitch | i <- [0 .. n - 1]]
  | otherwise = [anY a - fromIntegral i * pitch | i <- [0 .. n - 1]]

{- | G07052 (golem-driver ADR 0022): the em box of the outermost line of a
running head (the size times 'baselineRatio' above the baseline, the
rest below) out of the trimmed page, for the most lines a format has.
-}
runningHeadFits :: Style -> FileId -> Sp -> Sp -> Sp -> Map Text MasterGeometry -> Either [Diagnostic] ()
runningHeadFits style fid ph fs pitch masters =
  if any outside [(a, n, char) | MasterGeometry (Just (co, ce, Just (a1, a2))) _ char _ <- Map.elems masters, (c, a) <- [(co, a1), (ce, a2)], let n = linesOf c, n > 0]
    then Left [diagnostic "G07052" Error (mkSpan fid 0 0) "柱の行がページからはみ出しています。行の数を減らすか、天（または地）の余白を広げてください"]
    else Right ()
  where
    linesOf = \case
      RunningLines ls -> length ls
      RunningNone -> 0
    outside (a, n, char) =
      let size = maybe fs (dimToSp fs) (char >>= charStyle style >>= csSize)
          above = Sp (round (fromInteger (unSp size) * baselineRatio))
          bs = runningHeadBaselines ph pitch a n
       in maximum bs + above > ph || minimum bs - (size - above) < 0

{- | The grid lines between the text and the footnotes (golem-driver ADR
0024): one without spaces; with them, the fewest lines n for which the
distance from the em box of the last line of the text to that of the
first footnote line, n * pitch + (pitch - size), holds space-before,
the weight and space-after.
-}
separatorLines :: Sp -> Sp -> RuleSpec -> Int
separatorLines fs pitch rule = case (rsSpaceBefore rule, rsSpaceAfter rule) of
  (Nothing, Nothing) -> 1
  (b, a) ->
    let need = maybe 0 (dimToSp fs) b + rsWeight rule + maybe 0 (dimToSp fs) a - (pitch - fs)
     in max 1 (fromInteger (negate (negate (unSp need) `div` unSp pitch)))

{- | The hidden folios (golem-driver ADR 0021): only with crop marks and
when enabled; G07050 at the top of @fid@ when the column of digits (half
the size on each side of its centre line) overlaps, across the page, the
type area or the sidenote column of an odd or an even page.
-}
hiddenFolioGeometry :: FileId -> Bool -> Style -> Sp -> Bool -> [(Int, [Rect])] -> Either [Diagnostic] (Maybe HiddenFolioGeometry)
hiddenFolioGeometry fid marks style pw bindingRight areas = case effectiveHiddenFolio style of
  HiddenFolio True pages (Abs size) (Abs gutter) _ _ _
    | marks ->
        let centre p = case gutterSide bindingRight p of
              SideLeft -> gutter
              SideRight -> pw - gutter
            overlaps p (Rect x _ w _) = centre p - Sp (unSp size `div` 2) < x + w && centre p + Sp (unSp size `div` 2) > x
         in if or [overlaps p r | (p, rs) <- areas, r <- rs]
              then Left [diagnostic "G07050" Error (mkSpan fid 0 0) "隠しノンブルが版面に重なります。[hidden-folio] の gutter を小さくするか、ノドの余白を広げてください"]
              else Right (Just (HiddenFolioGeometry size gutter (pages == HiddenAll)))
  _ -> Right Nothing

{- | Positions such as @top-outside@: vertically the middle of the head or
foot margin; horizontally the outer (fore-edge), inner (gutter) edge or
the centre of the type area. What the markup of a frame puts has none (root
ADR 0809).
-}
masterGeometry :: Sp -> Bool -> Rect -> Rect -> MasterDef -> MasterGeometry
masterGeometry ph bindingRight oddArea evenArea md =
  MasterGeometry (head' <$> mdRunningHead md) (place <$> mdFolio md) (mdRunningHead md >>= rhCharacterStyle) (mdFolioCharacterStyle md)
  where
    head' rh = (rhOdd rh, rhEven rh, anchors (rhPosition rh))
    place (pos, content) = (content, anchors pos)
    anchors = \case
      PlaceInFrame -> Nothing
      PlaceAt pos -> Just (anchor pos 1 oddArea, anchor pos 2 evenArea)
    anchor pos p (Rect x y w h) =
      let (vert, horiz) = T.breakOn "-" pos
          ay = if vert == "top" then Sp (unSp (y + h + ph) `div` 2) else Sp (unSp y `div` 2)
          gutterLeft = gutterSide bindingRight p == SideLeft
          (ax, al) = case horiz of
            "-left" -> (x, AlignStart)
            "-right" -> (x + w, AlignEnd)
            "-outside" -> if gutterLeft then (x + w, AlignEnd) else (x, AlignStart)
            "-inside" -> if gutterLeft then (x, AlignStart) else (x + w, AlignEnd)
            _ -> (x + Sp (unSp w `div` 2), AlignCenter)
       in PageAnchor ax ay al

{- | What a shape holds (root ADR 0525): nothing (a path, a rule), or the
text of a text frame, which the frame sets ('Golem.Typeset.Flow.Frames'), or the
image of a frame that holds one (root ADR 0527).
-}
data ShapeContent = NoContent | TextContent | ImageContent
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

{- | A shape of the layout (root ADR 0525): its path in sp, the origin at
the top of the trimmed page and y going down; where its x is measured
from (inside and outside mirror it on the pages whose spine is on the
right and on the left); its line style, if it has one; and what it holds.
Only the line style and what it holds are drawn: a shape without a line
style draws no line. A text frame is a shape that holds text, a rule a
shape of one segment that holds nothing, and a path of [paths] or of the
manuscript a shape that holds nothing.
-}
data Shape = Shape
  { shPath :: !Path,
    shXFrom :: !FrameXFrom,
    shLineStyle :: !(Maybe LineStyleDef),
    shContent :: !ShapeContent
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The shape of a path of [paths] (root ADR 0525), its line style looked up in [line-styles]; none without a path.
pathShape :: Style -> PathDef -> Maybe Shape
pathShape st pd = do
  p <- pdPath pd
  pure (Shape p (pdXFrom pd) (pdLineStyle pd >>= (`Map.lookup` stLineStyles st)) NoContent)
