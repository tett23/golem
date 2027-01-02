-- | The composition of a unit of the body: its lines, alignment, indents, drop caps and fitted characters (root ADR 0497).
module Golem.Typeset.Flow.Units
  ( isLatin,
    noIndent,
    alignToSpine,
    paraLayoutAlign,
    frameLineShifts,
    listInner,
    unitLineWidth,
    unitEndIndent,
    unitLineIndent,
    composeUnit,
    composeUnitIn,
    unitTextEnv,
    unitDropLines,
    dropInsetAt,
    dropStartCorrections,
    dropCorrectionAt,
    padDropLines,
    dropCapMetrics,
    initialItems,
    unitParaStyle,
    ownerStyle,
    unitAlign,
    unitSpine,
    unitFitted,
    breakUnit,
    breakAlignedIn,
    fitAlign,
    fitWarnings,
    fillDistributeWarnings,
    topParagraph,
  )
where

import Data.Containers.ListUtils (nubOrdOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Doc.IR
import Golem.Layout.Align qualified as A
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.Paginate
import Golem.LayoutSpec (PageGeometry (..), Side (..), baselineRatio, gutterSide, pgBindingRight)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Project.Style.Checks (fitCharacters)
import Golem.Project.Style.Types (Composition (..), Dim (..), ParaAlign (..), ParaStyleDef (..), Style (..), dimToSp, headingParaStyle, paraStyle, resolvedParagraphPitch)
import Golem.Syntax
import Golem.Typeset.Flow.Input
import Golem.Typeset.Flow.Notes
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId)
import Golem.Typeset.Fonts
import Golem.Unicode.CharClass (isLatinClass)

-- | Whether a character is Latin in a look: of the language of its span (docs/adr ADR 0187).
isLatin :: Look -> Char -> Bool
isLatin look = isLatinClass . lookClass look

noIndent :: Indent
noIndent = Indent 0 0 0 ParaLeftJustified False

{- | How golem-layout breaks and sets the lines of a unit (docs/adr/0189): a
paragraph by the align of its style, those towards and away from the
spine as left until their page is known; any other unit left-justified.
-}
layoutAlign :: UnitKind -> A.ParaAlign
layoutAlign = \case
  UPara i -> alignOf i
  USeparator appearance -> A.Ragged $ case appearance of
    SeparatorTextAppearance _ _ "start" _ _ -> A.LineStart
    SeparatorTextAppearance _ _ "end" _ _ -> A.LineEnd
    SeparatorRuleAppearance _ _ "start" _ _ _ _ -> A.LineStart
    SeparatorRuleAppearance _ _ "end" _ _ _ _ -> A.LineEnd
    _ -> A.LineCenter
  -- an entry of the table of contents by the align of its style (docs/adr/0264)
  UTocEntry _ _ i _ -> alignOf i
  _ -> A.Justified (Just A.LineStart)
  where
    alignOf = paraLayoutAlign . inAlign

{- | How golem-layout breaks and sets the lines of an align of a paragraph
style (docs/adr/0189): those towards and away from the spine as left
until their page is known.
-}
paraLayoutAlign :: ParaAlign -> A.ParaAlign
paraLayoutAlign = \case
  ParaLeft -> A.Ragged A.LineStart
  ParaCenter -> A.Ragged A.LineCenter
  ParaRight -> A.Ragged A.LineEnd
  ParaLeftJustified -> A.Justified (Just A.LineStart)
  ParaCenterJustified -> A.Justified (Just A.LineCenter)
  ParaRightJustified -> A.Justified (Just A.LineEnd)
  ParaFullyJustified -> A.Justified Nothing
  ParaTowardsSpine -> A.Ragged A.LineStart
  ParaAwayFromSpine -> A.Ragged A.LineStart
  ParaDistributed -> A.Distributed

-- | Whether the lines of a unit go towards the spine (True) or away from it (False) (docs/adr/0189).
spineOf :: UnitKind -> Maybe Bool
spineOf = \case
  UPara Indent {inAlign = ParaTowardsSpine} -> Just True
  UPara Indent {inAlign = ParaAwayFromSpine} -> Just False
  _ -> Nothing

{- | The lines aligned towards or away from the spine, moved on the page
they are set on (docs/adr/0189): to the side of the spine of the page or
to the other side, by 'gutterSide' as the running heads and sidenotes.
The books are horizontal, so the start of a line is its left.
-}
alignToSpine :: PageGeometry -> [PageOutAt Sp] -> Map Int SetLine -> Map Int SetLine
alignToSpine geom pages lines' = foldl' move lines' [(lid, poNumber p) | p <- pages, (_, SLine lid) <- poSlots p]
  where
    move m (lid, n) = Map.adjust (at n) lid m
    at n sl = case slSpine sl of
      Just towards -> sl {slIndent = slIndent sl + spineShift (pgBindingRight geom) n towards (slLine sl), slSpine = Nothing}
      Nothing -> sl

{- | How far a line set towards (True) or away from (False) the spine moves
on page n of a book bound on the right or not: its slack when the side
it goes to is the end of the line, the right (docs/adr/0189).
-}
spineShift :: Bool -> Int -> Bool -> Line -> Sp
spineShift bindingRight n towards l =
  let gutterLeft = gutterSide bindingRight n == SideLeft
   in if towards /= gutterLeft then A.lineSlack l else 0

{- | How far each line of a paragraph of an align set in a text frame on
page n moves toward the end of its line (root ADR 0624): a line not
justified by the slack of its line ('A.lineShift'), the last as the last
of a paragraph of the body; a line towards or away from the spine of a
horizontal frame to the side of the spine of its page, or the other side
('spineShift'), and of a vertical frame from its start, as left.
-}
frameLineShifts :: Bool -> Int -> Bool -> ParaAlign -> [Line] -> [Sp]
frameLineShifts bindingRight n vertical a ls =
  [ A.lineShift (paraLayoutAlign a) (k == length ls - 1) l + spine l
  | (k, l) <- zip [0 :: Int ..] ls
  ]
  where
    spine l = case a of
      ParaTowardsSpine | not vertical -> spineShift bindingRight n True l
      ParaAwayFromSpine | not vertical -> spineShift bindingRight n False l
      _ -> 0

-- | Mi: the width of the innermost list around a unit (golem-driver ADR 0013).
listInner :: Map Int Sp -> Unit -> Sp
listInner widths u = case reverse (uLists u) of
  (lid : _) -> Map.findWithDefault 0 lid widths
  [] -> 0

{- | L*(i): the width of line k of a unit of the kind; the first line is
shortened by the indent and the first-line indent, the others by the
indent (docs/adr ADR 0006), every line by the end indent (docs/adr/0189);
a table of contents entry also by the reserve for its page number
(golem-driver ADR 0009).
-}
unitLineWidth :: SetEnv -> UnitKind -> Int -> Sp
unitLineWidth se kind k = case kind of
  UIndexEntry m -> m
  -- the reserve of the page number of an entry of the table of contents (docs/adr/0264)
  _ -> seMeasure se - unitLineIndent (pgFontSize (biGeom (seBook se))) kind k - unitEndIndent kind - (case kind of UTocEntry _ _ _ r -> r; _ -> 0)

-- | The end indent of the lines of a unit of the kind (docs/adr/0189).
unitEndIndent :: UnitKind -> Sp
unitEndIndent = \case
  UPara i -> inEnd i
  UTocEntry _ _ i _ -> inEnd i
  _ -> 0

-- | How far line k of a unit of the kind starts from the line start, at the font size of the grid.
unitLineIndent :: Sp -> UnitKind -> Int -> Sp
unitLineIndent _ = \case
  UPara Indent {inStart = s, inFirst = f} -> \k -> if k == (0 :: Int) then s + f else s
  UTerm ind -> const (inStart ind)
  -- an entry of the table of contents by its style (docs/adr/0264)
  UTocEntry _ _ Indent {inStart = s, inFirst = f} _ -> \k -> if k == (0 :: Int) then s + f else s
  _ -> const 0

{- | The marker of a list item: its boxes and an empty box up to Mi, before
the text with no glue or penalty between them (golem-driver ADR 0013).
-}
markerItems :: ComposeEnv -> Sp -> Unit -> [Item]
markerItems env inner u = case uMarker u of
  Nothing -> []
  Just m ->
    let boxes = [b | b@Box {} <- fst (composeInlines env {ceSite = markerSite (uIndex u), ceLabelInlines = 0} m)]
        w = sum (map itemWidth boxes)
     in boxes <> [Box (inner - w) (BoxContent "" False 0 0 (fromEnum KindText) (ceLook env) 0 0 [] 0 0 (uSource u, uSpan u) Nothing noLeaf (spanStart (uSpan u)) Nothing Nothing Nothing)]

{- | Composes a unit and breaks it into lines of the widths, with its notes,
sidenotes and index marks. A unit in a box is composed and broken as with
hanging-punctuation = false: its edge is the inner edge of the box, not the
type area (docs/adr/0279).
-}
composeUnit :: UnitInput -> Composed
composeUnit input = composeUnitIn se (\k -> unitLineWidth se (uKind u) k - uncurry (+) (cut k)) (fst . cut) u
  where
    u = uoUnit (uiOwn input)
    se = unitSetEnv input
    -- the lines under the frames of wrap around are shorter by their cuts (root ADR 0438)
    cuts = Map.findWithDefault Map.empty (uIndex u) (brCuts (seRefs se))
    cut k = Map.findWithDefault (0, 0) k cuts

-- | 'composeUnit' in lines of the widths, which start so far from the start of the column.
composeUnitIn :: SetEnv -> (Int -> Sp) -> (Int -> Sp) -> Unit -> Composed
composeUnitIn se lineWidth lineStart u =
  let boxed = isJust (uBox u)
      env = unitTextEnv se u
      params
        | boxed = (seParams se) {pProtrusion = compProtrusion (stComposition (biStyle (seBook se)))}
        | otherwise = seParams se
      marker = markerItems env (listInner (biWidths (seBook se)) u) u
      -- the anchors count the items of the text; the marker comes first
      shift = length marker
      capComposition = dropComposition se u
      (textItems0, anchors0) = maybe (composeInlines env (uInlines u)) (\(_, _, its, as) -> (its, as)) capComposition
      inset = (\(n, cut, _, _) -> (n, cut)) <$> capComposition
      corrections = dropStartCorrections (maybe 0 fst inset) lineStart
      actualWidth k = lineWidth k - dropInsetAt inset k - dropCorrectionAt corrections k
      {- numbered per page, the mark of a note at the end of a chapter is one
      box of the reserved width (docs/adr/0383); one box too when its
      number is set flat (docs/adr/0381) -}
      textItems1 = case [(ch, n) | Frame _ (FEndNote ch _ _ n) _ <- uFrames u] of
        (ch, n) : _ | noteMarkBoxed (uStyle u) (ceVertical env) n -> markLabelBox env ch n textItems0
        _ -> textItems0
      -- a paragraph of fit-characters that fits, its anchors at the items they went to (root ADR 0466)
      (textItems, anchors) = case unitFit u of
        Just n | not (fitBroken u), Just (fitted, at) <- fitItems env (fitWidth n u) textItems1 -> (fitted, map (anchorAt at) anchors0)
        -- a fill of a paragraph of fit-characters takes no width (root ADR 0491)
        Just _ -> (map noFill textItems1, anchors0)
        _ -> (textItems1, anchors0)
      noFill x = if isFillGlue x then Penalty 0 infPenalty NoHyphen else x
      items = marker <> textItems
      breaks = breakUnit env u (adjustedParams (uStyle u) (case uKind u of UHeading {} -> Nothing; _ -> uParaStyle u) params) actualWidth items
      lines' = padDropLines (maybe 0 fst inset) actualWidth (brLines breaks)
      attached = [(i + shift, a) | (i, a) <- unitAttached se u anchors]
   in Composed lines' (attachedNotes attached) (attachedSidenotes attached) (attachedMarks attached) anchors items shift (brPositions breaks) 0 False Nothing inset (maybe 0 (\(_, _, its, _) -> length (takeWhile (\case Box 0 _ -> True; _ -> False) its)) capComposition) corrections

{- | The environment the text of a unit is composed in: a unit in a box
with hanging-punctuation = false (docs/adr/0279).
-}
unitTextEnv :: SetEnv -> Unit -> ComposeEnv
unitTextEnv se u = (unitEnv se u) {ceSizeSource = uSource u, ceSite = unitSiteOf u, ceHanging = ceHanging (unitEnv se u) && isNothing (uBox u)}

-- | Applicable drop caps, excluding later kept source lines and the fit conflict (root ADR 0465).
unitDropLines :: Unit -> Maybe Int
unitDropLines u = case uKind u of
  UPara _
    | topParagraph u,
      maybe True (== 0) (uStanza u),
      -- the first text of the paragraph (root ADR 0783)
      maybe True ppFirst (uPart u),
      Just d <- paraStyle (uStyle u) (uParaStyle u),
      Just n <- psDropLines d,
      isNothing (psFitCharacters d),
      isJust (splitInitialText (uInlines u)) ->
        Just n
  _ -> Nothing

-- | The inset of a body line beside its drop cap (root ADR 0465).
dropInsetAt :: Maybe (Int, Sp) -> Int -> Sp
dropInsetAt inset k = case inset of
  Just (n, width) | k < n -> width
  _ -> 0

{- | The initial is kept clear of the greatest start exclusion in its rows.
The same start edge then protects it from every adjacent body row,
including a row after a short figure ends (root ADR 0465 I4).
-}
dropStartCorrections :: Int -> (Int -> Sp) -> [Sp]
dropStartCorrections n start =
  let starts = [start k | k <- [0 .. n - 1]]
      widest = maximum (0 : starts)
   in map (widest -) starts

-- | No extra inset after the initial's rows.
dropCorrectionAt :: [Sp] -> Int -> Sp
dropCorrectionAt corrections k = fromMaybe 0 (listToMaybe (drop k corrections))

-- | Short drop-cap paragraphs reserve the empty rows of the initial (root ADR 0465).
padDropLines :: Int -> (Int -> Sp) -> [Line] -> [Line]
padDropLines n width ls = case ls of
  template : _ -> ls <> [template {lineItems = [], lineRatio = 0, lineTarget = width k, lineExpansion = 0, lineProtrusion = (0, 0), lineOverflow = 0, lineEdge = (0, 0)} | k <- [length ls .. n - 1]]
  [] -> []

{- | Size and baseline shift of an initial (root ADR 0465), for n >= 1
and positive cap-height ratios. Latin capitals align at the first and
last baselines; the other initials align the outside edges of the em boxes.
-}
dropCapMetrics :: Bool -> Bool -> Sp -> Sp -> Int -> Rational -> Rational -> (Sp, Sp)
dropCapMetrics vertical latin bodySize pitch n bodyCap initialCap =
  let extra = fromIntegral (n - 1) * pitch
      capitals = latin && not vertical
      size = if capitals then Sp (round ((toRational (unSp bodySize) * bodyCap + toRational (unSp extra)) / initialCap)) else bodySize + extra
      baseline
        | capitals = negate extra
        | vertical = Sp (unSp (bodySize - size) `div` 2)
        | otherwise = L.zwToSp (bodySize - size) baselineRatio
   in (size, baseline)

{- | The initial grapheme placed beside the first n body lines. Its boxes
have no advance in the body: their negative inner offset places them in
the reserved inset. Both parts retain the leaves of the split inline
structure, including the anchors of the body (root ADR 0465).
-}
dropComposition :: SetEnv -> Unit -> Maybe (Int, Sp, [Item], [Anchor])
dropComposition se u = do
  n <- unitDropLines u
  let geom = biGeom (seBook se)
      pitch = fromMaybe (pgLinePitch geom) (paraStyle (uStyle u) (uParaStyle u) >>= resolvedParagraphPitch (uStyle u))
  (cut, items, anchors) <- initialItems (biFonts (seBook se)) (pgVertical geom) pitch (unitTextEnv se u) (uStyle u) (uParaStyle u) (uSpan u) n (uInlines u)
  pure (n, cut, items, anchors)

{- | The items of a paragraph of a drop cap of n lines, composed in an
environment whose look is that of its body, in a writing mode (vertical
or not), at a line pitch, of a paragraph style: its initial grapheme
before the rest of its text, and the inset of its first n lines (the
advance of the initial and drop-gap). Nothing when it starts with no
text. A paragraph of the body ('dropComposition') and one of a text
frame (root ADR 0510) take the same initial.
-}
initialItems :: LoadedFonts -> Bool -> Sp -> ComposeEnv -> Style -> Maybe T.Text -> SrcSpan -> Int -> [Inline] -> Maybe (Sp, [Item], [Anchor])
initialItems fonts vertical pitch env style para sp n inlines = do
  (capText, rest) <- splitInitialText inlines
  let textLook = ceLook env
      bodySize = lkSize textLook
      chosenLook = maybe textLook (\name -> restyle style textLook (CharStyle sp name [])) (paraStyle style para >>= psInitialStyle)
      initialFont look = look {lkFace = lkFace chosenLook, lkLatinFace = lkLatinFace chosenLook, lkSynthetic = lkSynthetic chosenLook, lkLatinSynthetic = lkLatinSynthetic chosenLook, lkSize = bodySize}
      initialEnv = env {ceLook = initialFont chosenLook, ceRestyle = \look inline -> initialFont (ceRestyle env look inline)}
      (initial, _) = composeInlines initialEnv capText
      original = [(w, c) | Box w c <- initial]
  (_, firstBox) <- listToMaybe original
  let initialLook = bcLook firstBox
      capHeight look text = fromMaybe 1 (listToMaybe [h | glyph <- lfShape fonts (shapingForFonts fonts False look (maybe 'H' fst (T.uncons text))) text, let h = lfCapHeight fonts (shFace glyph), h > 0])
      latin = not vertical && maybe False (isLatin initialLook . fst) (T.uncons (bcText firstBox))
      (size, baseline) = dropCapMetrics vertical latin bodySize pitch n (capHeight textLook "H") (capHeight initialLook (bcText firstBox))
      scaled = [(Sp (round (toRational (unSp w) * toRational (unSp size) / toRational (unSp (lkSize (bcLook c))))), c) | (w, c) <- original]
      advance = sum (map fst scaled)
      gap = maybe 0 (dimToSp bodySize) (paraStyle style para >>= psDropGap)
      cut = advance + gap
      prefix = [Box 0 c {bcLook = (bcLook c) {lkSize = size, lkBaselineShift = baseline}, bcPadStart = offset - cut, bcPadEnd = 0, bcExpandable = False, bcProtrudeStart = 0, bcProtrudeEnd = 0, bcEdgeStart = 0, bcEdgeEnd = 0, bcSource = (ceSizeSource env, snd (bcSource c))} | ((_, c), offset) <- zip scaled (scanl (+) 0 (map fst scaled))]
      (body, anchors) = composeInlines env rest
      offsetLeaf = maximum (0 : [leafIndex (bcLeaf c) | (_, c) <- original])
      shifted = [case item of Box w c -> Box w c {bcLeaf = (bcLeaf c) {leafIndex = leafIndex (bcLeaf c) + offsetLeaf}}; _ -> item | item <- body]
  pure (cut, prefix <> shifted, map (anchorAt (+ length prefix)) anchors)

{- | The fit-characters of a unit (root ADR 0466): of a paragraph at the
top of the document, or of the body of @style put in place there, whose
style, resolved, has it and no drop-lines. A list item, a table cell, a
caption, a note, a frame and an entry of a channel are no such units.
-}
unitFit :: Unit -> Maybe Int
unitFit u = case uKind u of
  UPara _ | topParagraph u -> unitParaStyle u >>= fitCharacters
  UHeading level _ _ -> headingParaStyle (uStyle u) level >>= fitCharacters
  _ -> Nothing

-- | Headings may use only the keys listed in root ADR 0468.
unitParaStyle :: Unit -> Maybe ParaStyleDef
unitParaStyle u = case uKind u of
  UHeading level _ _ | Just d <- headingParaStyle (uStyle u) level -> Just d {psSize = Just (Abs (lkSize (uLook u)))}
  _ -> paraStyle (uStyle u) (uParaStyle u)

-- | The paragraph style of the paragraph a unit is of: for a formula in a paragraph that of the paragraph, not display-math (root ADR 0783).
ownerStyle :: Unit -> Maybe T.Text
ownerStyle u = maybe (uParaStyle u) ppStyle (uPart u)

-- | The alignment of a selected heading style (root ADR 0468).
unitAlign :: Unit -> A.ParaAlign
unitAlign u = case uKind u of
  UHeading level _ _ | Just d <- headingParaStyle (uStyle u) level -> layoutAlign (UPara noIndent {inAlign = fromMaybe ParaLeftJustified (psAlign d)})
  _ -> layoutAlign (uKind u)

-- | Spine-dependent alignment also applies to selected headings (root ADR 0468).
unitSpine :: Unit -> Maybe Bool
unitSpine u = case uKind u of
  UHeading level _ _ | Just d <- headingParaStyle (uStyle u) level -> spineOf (UPara noIndent {inAlign = fromMaybe ParaLeftJustified (psAlign d)})
  _ -> spineOf (uKind u)

-- | The width of a paragraph of fit-characters: so many characters of its size (root ADR 0466).
fitWidth :: Int -> Unit -> Sp
fitWidth n u = fromIntegral n * lkSize (uLook u)

{- | Whether a paragraph of fit-characters is not fitted for its line
breaks (root ADR 0466): a line of a paragraph that keeps its lines and
has more than one, or a paragraph with a line break.
-}
fitBroken :: Unit -> Bool
fitBroken u = any (\(Frame _ k _) -> k == FPara) (uFrames u) || any hasLineBreak (uInlines u)
  where
    hasLineBreak :: Inline -> Bool
    hasLineBreak = \case
      LineBreak _ -> True
      Kenten _ _ ys -> any hasLineBreak ys
      Color _ _ ys -> any hasLineBreak ys
      CharStyle _ _ ys -> any hasLineBreak ys
      OpenTypeFeatures _ _ _ ys -> any hasLineBreak ys
      FontAxes _ _ _ ys -> any hasLineBreak ys
      FontFallback _ _ ys -> any hasLineBreak ys
      Outlined _ ys -> any hasLineBreak ys
      Link _ _ ys -> any hasLineBreak ys
      Lang _ _ ys -> any hasLineBreak ys
      Resolved _ _ _ ys -> any hasLineBreak ys
      Distribute _ _ ys -> any hasLineBreak ys
      Boxed _ _ ys -> any hasLineBreak ys
      _ -> False

-- | The text items of a paragraph of fit-characters fitted to its width, when it fits (root ADR 0466).
unitFitted :: SetEnv -> Unit -> Maybe ([Item], Int -> Int)
unitFitted se u = case unitFit u of
  Just n | not (fitBroken u) -> let env = unitTextEnv se u in fitItems env (fitWidth n u) (fst (composeInlines env (uInlines u)))
  _ -> Nothing

{- | The items of a unit broken into lines by its alignment
('A.breakAligned'); the lines of a distributed paragraph spread
('distributeLine') and their boxes of [distribute] opened after (root
ADR 0491).
-}
breakUnit :: ComposeEnv -> Unit -> Params -> (Int -> Sp) -> [Item] -> Breaks
breakUnit env u = breakAlignedIn env (unitAlign u)

{- | Items broken into lines by an alignment ('A.breakAligned'): the lines
of distributed spread ('distributeLine') and their boxes of [distribute]
opened after (root ADR 0491). The lines of the body ('breakUnit') and of
text frames (root ADR 0624).
-}
breakAlignedIn :: ComposeEnv -> A.ParaAlign -> Params -> (Int -> Sp) -> [Item] -> Breaks
breakAlignedIn env a ps width items =
  let breaks = A.breakAligned a ps width items
   in if a == A.Distributed then breaks {brLines = map (flattenLine . distributeLine env) (brLines breaks)} else breaks

{- | A set line of a distributed paragraph (root ADR 0491): what the line
leaves, its natural width counted as 'A.lineSlack' counts it, spread
between its graphemes as fit-characters spreads them ('fitItemsWith'),
the hyphen at its end a grapheme, the punctuation that sticks out kept
sticking out and left out of the graphemes. A line with a fill, and one
that shrinks, as it is. The items of the line keep their number for
'lineIndexOfItems': those added are marked as opened, those taken out
stand as penalties of no width at the start.
-}
distributeLine :: ComposeEnv -> Line -> Line
distributeLine env l
  | any isFillGlue its || rest < 0 = l
  | otherwise = case fitItemsWith (FitEnds True (protS > 0) (protE > 0)) env width its of
      Just (fitted, _) -> l {lineItems = counted fitted, lineRatio = 0, lineExpansion = 0, lineOverflow = 0}
      Nothing -> l
  where
    its = lineItems l
    (protS, protE) = lineProtrusion l
    (edgeS, edgeE) = lineEdge l
    lastIx = length its - 1
    isPenalty = \case
      Penalty {} -> True
      _ -> False
    natural = sum [itemWidth it | (i, it) <- zip [0 :: Int ..] its, not (isPenalty it) || i == lastIx] - protS - protE + edgeS + edgeE
    rest = lineTarget l - natural
    width = lineTarget l + protS + protE - edgeS - edgeE
    before = length (filter (not . isOpened) its)
    counted xs =
      let extra = length xs - before
          openable = \case
            Box _ c -> isNothing (bcInner c)
            _ -> False
          mark n = \case
            [] -> []
            x@(Box w c) : more | n > 0, openable x -> Box w c {bcInner = Just (0, [])} : mark (n - 1) more
            x : more -> x : mark n more
       in if extra >= 0 then reverse (mark extra (reverse xs)) else replicate (negate extra) (Penalty 0 infPenalty NoHyphen) <> xs

{- | The align of a fitted line (root ADR 0466): ragged, put as the align
puts the last line of a paragraph; fully justified at the start, and
towards and away from the spine as they are.
-}
fitAlign :: ParaAlign -> ParaAlign
fitAlign = \case
  ParaLeftJustified -> ParaLeft
  ParaCenterJustified -> ParaCenter
  ParaRightJustified -> ParaRight
  ParaFullyJustified -> ParaLeft
  -- root ADR 0491
  ParaDistributed -> ParaLeft
  a -> a

-- | An anchor at the item an item went to.
anchorAt :: (Int -> Int) -> Anchor -> Anchor
anchorAt at = \case
  AnchorNote i n s b -> AnchorNote (at i) n s b
  AnchorSidenote i n s b -> AnchorSidenote (at i) n s b
  AnchorPageRef i t -> AnchorPageRef (at i) t
  AnchorIndex i s -> AnchorIndex (at i) s

{- | G07144 (root ADR 0466): a paragraph of fit-characters that is not
fitted, for its line breaks or for its graphemes wider than its width,
once for each paragraph, at its block, in the order of the units.
-}
fitWarnings :: SetEnv -> [(UnitId, Unit)] -> [Diagnostic]
fitWarnings se units =
  [ diagnostic "G07144" Warning (uSpan u) ("段落の字が fit-characters の " <> T.pack (show n) <> " 字分の幅に収まらないので、字取りをしません")
  | u <- nubOrdOn uSpan [u' | (_, u') <- units, isJust (unitFit u')],
    fitBroken u || isNothing (unitFitted se u),
    Just n <- [unitFit u]
  ]

{- | G07147 and G07146 (root ADR 0491): each [fill] of a paragraph of
fit-characters, an error at the fill; then each [distribute] whose
phrase is longer than its width, a warning once for each, at it. In the
order of the units, of the units whose inlines hold them.
-}
fillDistributeWarnings :: SetEnv -> [(UnitId, Unit)] -> [Diagnostic]
fillDistributeWarnings se units =
  [ diagnostic "G07147" Error sp "fit-characters の段落には fill を置けません"
  | u <- nubOrdOn uSpan [u' | (_, u') <- units, isJust (unitFit u')],
    sp <- concatMap fillsIn (uInlines u)
  ]
    <> nubOrdOn
      diagSpan
      [ diagnostic "G07146" Warning sp ("語句が distribute の幅 " <> maybe (L.ptText w <> "pt") widthText (lookup sp written) <> " に収まらないので、割り付けません")
      | u <- nubOrdOn uSpan [u' | (_, u') <- units, not (all (null . distributesIn) (uInlines u'))],
        let written = concatMap distributesIn (uInlines u),
        Box bw c <- fst (composeInlines (unitTextEnv se u) (uInlines u)),
        boxKind c == KindDistribute,
        Just (w, _) <- [bcInner c],
        bw > w,
        let sp = snd (bcSource c)
      ]
  where
    fillsIn = \case
      Fill sp -> [sp]
      HideInline sp _ -> [sp]
      Kenten _ _ xs -> concatMap fillsIn xs
      Color _ _ xs -> concatMap fillsIn xs
      CharStyle _ _ xs -> concatMap fillsIn xs
      OpenTypeFeatures _ _ _ xs -> concatMap fillsIn xs
      FontAxes _ _ _ xs -> concatMap fillsIn xs
      FontFallback _ _ xs -> concatMap fillsIn xs
      Outlined _ xs -> concatMap fillsIn xs
      Link _ _ xs -> concatMap fillsIn xs
      Lang _ _ xs -> concatMap fillsIn xs
      Resolved _ _ _ xs -> concatMap fillsIn xs
      _ -> []
    -- the distributes and their widths, a distribute in one too
    distributesIn = \case
      Distribute sp w xs -> (sp, w) : concatMap distributesIn xs
      Kenten _ _ xs -> concatMap distributesIn xs
      Color _ _ xs -> concatMap distributesIn xs
      CharStyle _ _ xs -> concatMap distributesIn xs
      OpenTypeFeatures _ _ _ xs -> concatMap distributesIn xs
      FontAxes _ _ _ xs -> concatMap distributesIn xs
      FontFallback _ _ xs -> concatMap distributesIn xs
      Outlined _ xs -> concatMap distributesIn xs
      Link _ _ xs -> concatMap distributesIn xs
      Lang _ _ xs -> concatMap distributesIn xs
      Resolved _ _ _ xs -> concatMap distributesIn xs
      _ -> []
    -- the width as the IR keeps it: in zw, or in pt
    widthText = \case
      AkiZw r -> L.emText r <> "zw"
      AkiAbs x -> L.ptText x <> "pt"

{- | The place of the text of a unit in the structure tree (docs/adr ADR
0183): none for the title of the notes at the end of a chapter, which is
an artifact.
-}
unitSiteOf :: Unit -> [Int]
unitSiteOf u = case uKind u of
  UNotesTitle _ -> []
  _ -> unitSite (uIndex u)

{- | Whether a paragraph takes keep-with-next and page-break
(docs/adr/0261): one at the top of the document, not in a list, a
definition list, a note at the end of a chapter or a list of a channel.
-}
topParagraph :: Unit -> Bool
topParagraph u = null (uLists u) && all (\(Frame _ k _) -> k `elem` [FPara, FQuote, FTocByHand, FTocItem]) (uFrames u)
