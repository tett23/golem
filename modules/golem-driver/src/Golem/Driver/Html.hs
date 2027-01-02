{- | The values of style.toml as the settings of golem-html (docs/adr ADR
0090): golem-html does not depend on golem-project, so golem-driver turns
the styles into the types of golem-html, with lengths as CSS strings.
-}
module Golem.Driver.Html
  ( htmlCharStyles,
    htmlParaStyles,
    htmlHeadingStyles,
    htmlBox,
    htmlAnonymousStyle,
    figureSpaces,
    anonymousValues,
    htmlRule,
    htmlTableRules,
    htmlFeatures,
    rubyAlignCss,
    cssLength,
    cssFontSize,
  )
where

import Control.Monad (join)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (FigurePlacement (..), StyleRef (..), StyleValue (..))
import Golem.Html
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Project.Feature
  ( Feature (..),
    normalFeatures,
  )
import Golem.Project.Position (Position (..))
import Golem.Project.Style.Checks (fitCharacters)
import Golem.Project.Style.Local (LocalValue (..), anonymousParaDef)
import Golem.Project.Style.Resolve (TableRules (..), charStyleBackground)
import Golem.Project.Style.Types (BoxSide (..), CharStyleDef (..), DecorationSpec (..), Dim (..), Grid (..), GridAlignment (..), Kerning (..), LineBreaks (..), LineStyleDef (..), OpeningIndent (..), Page (..), ParaAlign (..), ParaStart (..), ParaStyleDef (..), ParagraphPitch (..), ParagraphSpacing (..), RuleSpec (..), RuleStyle (..), Style (..), Swatch (..), borderStyleName, builtinParaStyles, charStyle, dimToSp, figureSpacing, hasBox, headingParaName, headingParaStyle, isCodeCharStyle, pageBindingRight, paraStyle, resolvedParagraphPitch, resolvedParagraphSpacing)

-- | The character styles of a style, resolved for CSS (docs/adr ADR 0005).
htmlCharStyles :: Style -> Map Text HtmlCharStyle
htmlCharStyles style =
  Map.fromList
    [ (n, HtmlCharStyle (csFont d) (csSyntheticBold d == Just True) (csSyntheticItalic d == Just True) (csColor d) (htmlFeatures (csKerning d) (csTracking d) (csProportional d) (csBaselineShift d) (csFeatures d)) code background padding (elementOf (csPosition d)) (textDecoration style d) (csNoBreak d == Just True) (cssLength <$> csSize d))
    | n <- Map.keys (stCharStyles style),
      Just d <- [charStyle style n],
      let code = isCodeCharStyle style n
          -- the background and the padding of inline code (golem-driver ADR 0029)
          background = if code then charStyleBackground style n else Nothing
          padding = if code then cssLength <$> csPadding d else Nothing
          -- sup and sub (docs/adr/0269)
          elementOf = \case
            Just PositionSuperscript -> Just "sup"
            Just PositionSubscript -> Just "sub"
            _ -> Nothing
    ]

{- | A paragraph style without a name (root ADR 0467), resolved for CSS as
'htmlParaStyles' resolves the style that @style-def paragraph NAME+
based-on=NAME with the keys would define; no name of a style has +.
-}
htmlAnonymousStyle :: Style -> StyleRef -> Maybe HtmlParaStyle
htmlAnonymousStyle style r =
  let key = styleRefName r <> "+"
      st = style {stParaStyles = Map.insert key (anonymousParaDef style (styleRefName r) (anonymousValues r)) (stParaStyles style)}
   in Map.lookup key (htmlParaStyles st)

-- | The keys of a paragraph style without a name as @style-def reads them (root ADR 0467).
anonymousValues :: StyleRef -> [(Text, LocalValue)]
anonymousValues r = [(k, case v of StyleWord w -> LocalWord w; StyleString t -> LocalString t) | (k, v) <- Map.toAscList (styleRefKeys r)]

-- | Selected heading styles, with no paragraph-only properties (root ADR 0468).
htmlHeadingStyles :: Style -> Map Int HtmlHeadingStyle
htmlHeadingStyles style =
  Map.fromList
    [ (level, HtmlHeadingStyle name pitch (alignDecls bindingRight (fromMaybe ParaLeftJustified (psAlign d))) (htmlFeatures Nothing Nothing Nothing Nothing (psFeatures d)) (psFitCharacters d))
    | level <- Map.keys (stHeadings style),
      Just name <- [headingParaName style level],
      Just d <- [headingParaStyle style level],
      let pitch = case psLinePitch d of
            Just (PitchDim amount) -> Just (cssLength amount)
            _ -> Nothing
    ]
  where
    bindingRight = maybe False pageBindingRight (stPage style)

-- | The paragraph styles of a style, resolved for CSS (docs/adr ADR 0005, 0006).
htmlParaStyles :: Style -> Map Text HtmlParaStyle
htmlParaStyles style =
  Map.fromList
    [ ( n,
        HtmlParaStyle
          (psFont d)
          (psLineBreaks d == Just KeepLines)
          (fromMaybe 0 (psSpaceBetween d))
          (cssLength (fromMaybe (Zw 0) (psIndent d)))
          (cssLength (fromMaybe (Zw 0) (psFirstLineIndent d)))
          (htmlFeatures (psKerning d) (psTracking d) (psProportional d) (psBaselineShift d) (psFeatures d))
          (htmlRule style <$> join (psRuleBefore d))
          (htmlRule style <$> join (psRuleAfter d))
          (alignDecls bindingRight (fromMaybe ParaLeftJustified (psAlign d)))
          (fromMaybe 0 (psSpaceBefore d))
          (fromMaybe 0 (psSpaceAfter d))
          (cssLength (fromMaybe (Zw 0) (psEndIndent d)))
          (keepDecls d)
          (htmlBox style n d)
          (physicalParagraph d)
          (opening d)
          (fitCharacters d)
          ((,cssLength (fromMaybe (Abs 0) (psDropGap d))) <$> if isJust (psFitCharacters d) then Nothing else psDropLines d)
      )
    | n <- Map.keys (stParaStyles style),
      -- toc-<l> and display-math as built in write nothing: HTML is as before (docs/adr/0264, root ADR 0640)
      not (("toc-" `T.isPrefixOf` n || n == "display-math") && Map.lookup n (stParaStyles style) == Map.lookup n builtinParaStyles),
      Just d <- [paraStyle style (Just n)]
    ]
  where
    bindingRight = maybe False pageBindingRight (stPage style)
    -- the first-line indent of a paragraph that starts with an opening bracket (root ADR 0469, 0788)
    opening d = case fromMaybe OpeningNormal (psOpeningIndent d) of
      OpeningNormal -> HtmlOpeningNormal
      OpeningHalf -> HtmlOpeningHalf firstIndent
      OpeningTight -> HtmlOpeningTight firstIndent
      where
        firstIndent = case fromMaybe (Zw 0) (psFirstLineIndent d) of
          Zw r -> IndentEm r
          Abs sp -> IndentAbs sp
    physicalParagraph d
      | maybe False ((== AlignFree) . gridAlignment) (stPage style >>= pageGrid) = do
          pitch <- resolvedParagraphPitch style d
          before <- spacing d (psSpaceBefore d) (psSpaceBeforeDim d)
          after <- spacing d (psSpaceAfter d) (psSpaceAfterDim d)
          between <- spacing d (psSpaceBetween d) (psSpaceBetweenDim d)
          pure (HtmlPhysicalParagraph pitch before after between)
      | otherwise = Nothing
    spacing d count dimension = resolvedParagraphSpacing style d (maybe (SpacingLines (fromMaybe 0 count)) SpacingDim dimension)

{- | The spaces before and after a figure (root ADR 0641): its arguments
before [figures], lines on the grid, where a length takes the lines it
reaches into as in the PDF, and lengths in free placement. Nothing for a
space of 0 the figure does not write.
-}
figureSpaces :: Style -> FigurePlacement -> (Maybe HtmlSpace, Maybe HtmlSpace)
figureSpaces style placement =
  ( side (fpSpaceBefore placement) (stFigureSpaceBefore style) (stFigureSpaceBeforeDim style),
    side (fpSpaceAfter placement) (stFigureSpaceAfter style) (stFigureSpaceAfterDim style)
  )
  where
    side written count dimension = do
      amount <- figureSpacing written count dimension
      space <- resolved amount
      if isNothing written && space `elem` [SpaceLines 0, SpaceLength 0] then Nothing else Just space
    resolved amount
      | maybe False ((== AlignFree) . gridAlignment) (stPage style >>= pageGrid) = SpaceLength <$> inSp amount
      | otherwise = case amount of
          SpacingLines n -> Just (SpaceLines n)
          SpacingDim _ -> do
            pitch <- inSp (SpacingLines 1)
            n <- inSp amount
            pure (SpaceLines (fromInteger ((unSp n + unSp pitch - 1) `div` unSp pitch)))
    inSp amount = do
      d <- paraStyle style (Just "body")
      resolvedParagraphSpacing style d amount

{- | The box of a paragraph style that has one (docs/adr/0271): the key of
its settings resolved, in sp where the size of the grid is known, and the
declarations of div.box-<name>: the background, the padding, the border
of each side drawn, the indents as the margins along the line, and the
radius of each corner that is rounded, none for a radius of 0.
-}
htmlBox :: Style -> Text -> ParaStyleDef -> Maybe HtmlBox
htmlBox style n d
  | n == "code" || not (hasBox d) = Nothing
  | otherwise =
      let rgb sw = case Map.lookup sw (stSwatches style) of
            Just (Swatch cmyk) -> let (cr, cg, cb) = cmykToRgb cmyk in Just ("rgb(" <> T.pack (show cr) <> ", " <> T.pack (show cg) <> ", " <> T.pack (show cb) <> ")")
            Nothing -> Nothing
          padding = fromMaybe (Zw (1 / 2)) (psPadding d)
          width = fromMaybe (Abs 16384) (psBorderWidth d)
          lineStyle = borderStyleName (fromMaybe RuleSolid (psBorderStyle d))
          sides = [x | x <- [minBound .. maxBound], x `elem` fromMaybe [minBound .. maxBound] (psBorderSides d)]
          border = join (psBorder d)
          radius = fromMaybe (Abs 0) (psBorderRadius d)
          indent = fromMaybe (Zw 0) (psIndent d)
          endIndent = fromMaybe (Zw 0) (psEndIndent d)
          sideProperty = \case
            SideBefore -> "border-block-start"
            SideAfter -> "border-block-end"
            SideStart -> "border-inline-start"
            SideEnd -> "border-inline-end"
          -- a corner of two sides is rounded when both are drawn, every corner without a border
          corners =
            [ prop
            | (prop, a, b) <- [("border-start-start-radius", SideBefore, SideStart), ("border-start-end-radius", SideBefore, SideEnd), ("border-end-start-radius", SideAfter, SideStart), ("border-end-end-radius", SideAfter, SideEnd)],
              isNothing border || (a `elem` sides && b `elem` sides)
            ]
          zero = \case
            Zw 0 -> True
            Abs 0 -> True
            _ -> False
          -- the lengths in sp at the size of the style, where the grid gives it
          inSp = case stPage style >>= pageGrid of
            Just Grid {gridFontSize = Abs fs} | fs > 0 -> let size = maybe fs (dimToSp fs) (psSize d) in Left . dimToSp size
            _ -> Right
          key = T.pack (show (join (psBackground d), inSp padding, border, inSp width, lineStyle, sides, inSp radius, inSp indent, inSp endIndent))
          decls =
            ["background-color: " <> c | Just c <- [join (psBackground d) >>= rgb]]
              <> ["padding: " <> cssLength padding]
              <> [sideProperty x <> ": " <> cssLength width <> " " <> lineStyle <> maybe "" (" " <>) (rgb sw) | Just sw <- [border], x <- sides]
              <> ["margin-inline-start: " <> cssLength indent | not (zero indent)]
              <> ["margin-inline-end: " <> cssLength endIndent | not (zero endIndent)]
              <> [prop <> ": " <> cssLength radius | not (zero radius), prop <- corners]
       in Just (HtmlBox key decls)

{- | The CSS of the keep options of a paragraph style that are not their
defaults (docs/adr/0261): orphans and widows default to 2 in CSS too.
-}
keepDecls :: ParaStyleDef -> [Text]
keepDecls d =
  ["break-after: avoid" | maybe False (> 0) (psKeepWithNext d)]
    <> ["break-inside: avoid" | psKeepAllLines d == Just True]
    <> ["orphans: " <> T.pack (show n) | Just n <- [psKeepFirstLines d], n /= 2]
    <> ["widows: " <> T.pack (show n) | Just n <- [psKeepLastLines d], n /= 2]
    <> case psPageBreak d of
      Just StartColumn -> ["break-before: column"]
      Just StartPage -> ["break-before: page"]
      Just StartRecto -> ["break-before: recto"]
      Just StartVerso -> ["break-before: verso"]
      _ -> []

{- | The declarations of an alignment (docs/adr/0189): start and end follow
the writing; the spine is that of the first page, the left of a book
bound on the left.
-}
alignDecls :: Bool -> ParaAlign -> [Text]
alignDecls bindingRight = \case
  ParaLeft -> ["text-align: start"]
  ParaCenter -> ["text-align: center"]
  ParaRight -> ["text-align: end"]
  ParaLeftJustified -> defaultAlignDecls
  ParaCenterJustified -> ["text-align: justify", "text-align-last: center"]
  ParaRightJustified -> ["text-align: justify", "text-align-last: end"]
  ParaFullyJustified -> ["text-align: justify", "text-align-last: justify"]
  ParaTowardsSpine -> [if bindingRight then "text-align: right" else "text-align: left"]
  ParaAwayFromSpine -> [if bindingRight then "text-align: left" else "text-align: right"]
  -- every line spread between its characters, the last too (root ADR 0491)
  ParaDistributed -> ["text-align: justify", "text-align-last: justify", "text-justify: inter-character"]

{- | A line as a CSS border (golem-driver ADR 0028, root ADR 0526): its
weight in pt, its style as one of the border styles of CSS (solid and
wavy as solid, the styles of several lines as double, dashed, dotted and
japanese-dots as dotted) and its swatch as its RGB; a line without a
colour takes the colour of the text.
-}
cssBorder :: Style -> LineStyleDef -> Text
cssBorder style ls =
  let border = case lsdStyle ls of
        RuleSolid -> "solid"
        RuleMulti _ -> "double"
        RuleDashed _ _ -> "dashed"
        RuleDotted _ -> "dotted"
        RuleJapaneseDots _ -> "dotted"
        RuleWavy -> "solid"
      colour = case lsdColor ls >>= (`Map.lookup` stSwatches style) of
        Just (Swatch cmyk) -> let (cr, cg, cb) = cmykToRgb cmyk in " rgb(" <> T.pack (show cr) <> ", " <> T.pack (show cg) <> ", " <> T.pack (show cb) <> ")"
        Nothing -> ""
   in cssLength (Abs (lsdWeight ls)) <> " " <> border <> colour

-- | The rules of a table style as CSS borders, none for a rule not drawn (root ADR 0526).
htmlTableRules :: Style -> TableRules -> HtmlTableRules
htmlTableRules style r =
  let b f = maybe "none" (cssBorder style) (f r)
   in HtmlTableRules (b trFrameBefore) (b trFrameAfter) (b trFrameStart) (b trFrameEnd) (b trHeader) (b trRows) (b trColumns)

{- | A rule of a paragraph style or a heading for CSS (golem-driver ADR
0027, 0028, 0035): zw of the length and the indents as em, the line style as one of the border styles of CSS
and the swatch as its RGB; a rule without a colour takes the colour of
the text. Without a length the block is as wide as the line, or as the
rest of the line when an indent is written.
-}
htmlRule :: Style -> RuleSpec -> HtmlRule
htmlRule style r =
  let start = case rsStartIndent r of
        Zw 0 -> Nothing
        d -> Just (cssLength d)
      end = cssLength <$> rsEndIndent r
      width = case rsLength r of
        Just l -> Just (cssLength l)
        Nothing -> if isJust start || isJust end then Nothing else Just "100%"
      {- the spaces between the rule and the text (golem-driver ADR 0035): zw
      is a character of the size of the grid, in pt, or rem without one -}
      gridSize = case stPage style >>= pageGrid of
        Just Grid {gridFontSize = Abs fs} | fs > 0 -> Just fs
        _ -> Nothing
      space = \case
        Nothing -> "0"
        Just (Abs 0) -> "0"
        Just (Zw 0) -> "0"
        Just (Abs sp) -> cssLength (Abs sp)
        Just (Zw z) -> maybe (L.emText z <> "rem") (\fs -> cssLength (Abs (L.zwToSp fs z))) gridSize
   in HtmlRule
        { hrWidth = width,
          hrStartIndent = start,
          hrEndIndent = end,
          hrBorder = cssBorder style (LineStyleDef (rsWeight r) (rsColor r) (rsStyle r)),
          hrOuter = space (rsSpaceBefore r),
          hrInner = space (rsSpaceAfter r)
        }

{- | The underline and the strikethrough of a character style in CSS
(docs/adr/0270): the lines, then the style, the thickness and the colour
of the underline when there is one, else of the strikethrough; the offset
of the underline when it is not 0, and the right side for the underline of
a vertical book. false writes nothing: CSS cannot take a line of an outer
element off.
-}
textDecoration :: Style -> CharStyleDef -> [Text]
textDecoration style d =
  case [(n, x) | (n, Just (Just x)) <- [("underline", csUnderline d), ("line-through", csStrikethrough d)]] of
    [] -> []
    lines'@((_, first') : _) ->
      ["text-decoration-line: " <> T.unwords (map fst lines')]
        <> ["text-decoration-style: " <> s | let s = cssStyle (dsStyle first'), s /= "solid"]
        <> ["text-decoration-thickness: " <> cssLength (dsWeight first')]
        <> [ "text-decoration-color: rgb(" <> T.pack (show r) <> ", " <> T.pack (show g) <> ", " <> T.pack (show b) <> ")"
           | Just sw <- [dsColor first'],
             Just (Swatch cmyk) <- [Map.lookup sw (stSwatches style)],
             let (r, g, b) = cmykToRgb cmyk
           ]
        <> [ "text-underline-offset: " <> cssLength (dsOffset u)
           | Just (Just u) <- [csUnderline d],
             not (zeroDim (dsOffset u))
           ]
        <> ["text-underline-position: " <> dsSide u | maybe False pageVertical (stPage style), Just (Just u) <- [csUnderline d]]
  where
    zeroDim = \case
      Abs x -> x == 0
      Zw r -> r == 0
    cssStyle (name, multi) = case (name, multi) of
      (_, Just _) -> "double"
      ("dashed", _) -> "dashed"
      ("dotted", _) -> "dotted"
      ("japanese-dots", _) -> "dotted"
      ("wavy", _) -> "wavy"
      _ -> "solid"

-- | The keys of the spacing of characters (docs/adr/0020) and the OpenType features (docs/adr/0268) for CSS.
htmlFeatures :: Maybe Kerning -> Maybe Int -> Maybe Bool -> Maybe Dim -> [Feature] -> HtmlFeatures
htmlFeatures k t p b fs =
  HtmlFeatures
    { hfKerning =
        k >>= \case
          KernMetrics -> Just "metrics"
          KernJapaneseEqualWidth -> Just "japanese-equal-width"
          KernNone -> Just "none"
          KernOptical -> Nothing,
      hfTracking = t,
      hfProportional = p,
      hfBaselineShift = cssLength <$> b,
      hfOpenType = normalFeatures [(ftTag f, ftValue f) | f <- fs]
    }

-- | A ruby alignment of style.toml as a CSS ruby-align value (golem-layout ADR 0009).
rubyAlignCss :: Text -> Text
rubyAlignCss = \case
  "1:2:1" -> "space-around"
  "0:1:0" -> "space-between"
  "start" -> "start"
  _ -> "center"

{- | A length of style.toml in CSS: zw as em, other units as pt, with at
most four decimals (docs/adr ADR 0103).
-}
cssLength :: Dim -> Text
cssLength = \case
  Zw 0 -> "0"
  Abs 0 -> "0"
  Zw r -> L.emText r <> "em"
  Abs sp -> L.ptText sp <> "pt"

{- | A size of style.toml as a CSS font-size (golem-driver ADR 0010): zw as
em, an absolute size as its ratio to an absolute grid size in em, pt
without one.
-}
cssFontSize :: Style -> Dim -> Text
cssFontSize style = \case
  Zw 0 -> "0"
  Abs 0 -> "0"
  Zw r -> L.emText r <> "em"
  Abs sp -> case stPage style >>= pageGrid of
    Just Grid {gridFontSize = Abs fs} | fs > 0 -> L.emText (toRational (unSp sp) / toRational (unSp fs)) <> "em"
    _ -> cssLength (Abs sp)
