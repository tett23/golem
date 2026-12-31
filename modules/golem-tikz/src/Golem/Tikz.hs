{- | PROTOTYPE (proto-math branch): the TikZ language read and drawn into a
Golem drawing, in points from the top left.

What it reads (no TeX macro expansion, no packages besides those below):

* statements: @\\draw@, @\\fill@, @\\filldraw@, @\\shade@, @\\shadedraw@,
  @\\path@, @\\clip@, @\\node@, @\\coordinate@, @\\matrix@,
  @\\useasboundingbox@, @\\foreach@ (with @count@, @evaluate@ and
  @remember@), @\\begin{scope}[...]@, @\\tikzset@, @\\tikzstyle@,
  @\\pgfmathsetmacro@, @\\pgfmathparse@, @\\usetikzlibrary@ (accepted, everything here is built in);
* path operations: @--@, @-|@, @|-@, @to[...]@ (bend left/right, in, out,
  looseness, min and max distance, loops: @loop above@ and the others,
  a target @()@ that is the start), @edge@, @..controls .. and ..@, @rectangle@, @circle@,
  @ellipse@, @arc@, @grid@, @plot@, @cycle@, nodes and coordinates on
  paths; lines, curves and corners met at the borders of named nodes;
* coordinates: @(x,y)@ with units, @(a:r)@, @+@ and @++@, nodes and their
  anchors (compass, angles, base, mid), @(a -| b)@, @(a |- b)@, and calc's
  @($...$)@ (sums, scalars, @!t!@, @!d!@, @!t!angle:@, projections);
* options: styles (@/.style@, @/.append style@, @/.default@, @every
  node@, @every path@, @every label@), transforms (shift, xshift, yshift,
  scale, xscale, yscale, rotate, rotate around, x, y), colours (Golem's
  swatches, TikZ's names, @a!50!b@), widths, dashes, opacity, double
  lines (of paths and of nodes' borders), rounded corners, shorten,
  shadings (axis, radial, ball, by their colour keys), arrow tips (arrows.meta: Stealth,
  Latex, To, Bar, Hooks, Implies, Circle), node shapes (rectangle,
  circle, ellipse, diamond, regular polygon, coordinate, asymmetrical
  rectangle), node placement (above=, positioning's @right=of a@, @node
  distance@, @on grid@, auto, swap, sloped, pos), labels, decorations
  (brace, zigzag, snake), automata's @state@, @initial@ and @accepting@;
* comments as TeX reads them: @%@ drops the rest of its line and its end;
* libraries: tikz-cd (@\\begin{tikzcd}@, "Golem.Tikz.Cd") and basic
  pgfplots (@\\begin{axis}@, "Golem.Tikz.Plot").

Errors (placeholder codes, one for each cause): G08991 for a statement
it does not know, G08992 for an @\\addplot@ whose @;@ is missing before
the next statement, the codes of the node's content ('nbProblems'), and
G08990 for the rest.

Guesses, marked PROTOTYPE: numbers are 'Double'; a clip limits the
bounding box to the clip path; the shapes of the tips are those of
arrows.meta at their default sizes, without their line joins.
-}
module Golem.Tikz
  ( NodeBox (..),
    TextLine (..),
    TikzEnv (..),
    compileTikz,
    compileInlineTikz,
    evalExpr,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (foldM, unless, when)
import Data.Bifunctor (first)
import Data.Char (isAlpha, isAsciiLower, isAsciiUpper, isSpace)
import Data.Either (fromRight)
import Data.Foldable (traverse_)
import Data.List (mapAccumL, nub, nubBy, partition, (\\))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe, maybeToList)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (LocatedText (..))
import Golem.Syntax.Span (FileId (..), SrcSpan (..))
import Golem.Tikz.Arrows
import Golem.Tikz.Cd (tikzcdBaseline, tikzcdSource)
import Golem.Tikz.Color (noPlateMessage, resolveColor)
import Golem.Tikz.Expr hiding (cosD, sinD)
import Golem.Tikz.Geometry
import Golem.Tikz.IR
import Golem.Tikz.Label
import Golem.Tikz.Math (atan2D, piD, sqrtD)
import Golem.Tikz.Plot (AxisPiece (..), Direction (..), axisSource, notPositive)
import Golem.Tikz.Text
import Numeric (showFFloat)

type Color = TikzColor

data NodeBox = NodeBox
  { nbWidth :: !Double,
    nbHeight :: !Double,
    nbDepth :: !Double,
    nbTop :: !Double
  }
  deriving stock (Eq, Show)

-- | A line of the type of a node of @text width@ (root ADR 0805): the width of what is in it, its height, depth, spacing top, and its parts.
data TextLine = TextLine
  { txWidth :: !Double,
    txHeight :: !Double,
    txDepth :: !Double,
    txTop :: !Double,
    txRuns :: ![LabelRun]
  }
  deriving stock (Eq, Show)

data TikzEnv = TikzEnv
  { -- | a swatch of Golem by its name, with its plates and its overprint in a picture for print (root ADR 0837)
    teColor :: Text -> Maybe TikzColor,
    -- | the colour of type in character styles, the outermost first, when they have one
    teStyleColor :: [Text] -> Maybe TikzColor,
    -- | the content of a node set in Golem's fonts
    teNode :: [LabelRun] -> NodeBox,
    -- | the content of a node broken into lines of a width as a paragraph of the body, in the alignment of @align@ (root ADR 0805)
    teLines :: Double -> Text -> [LabelRun] -> [TextLine],
    -- | the file of the picture, whose character styles its type has (root ADR 0805)
    teFile :: !FileId,
    -- | the size of the type, in points, for em
    teFontSize :: !Double,
    -- | project-wide styles from style.toml [tikz.styles]
    teStyles :: !(Map Text Text)
  }

-- ------------------------------------------------------------------ drawn things

data Paint = Paint
  { paFill :: !(Maybe Color),
    paStroke :: !(Maybe Color),
    paWidth :: !Double,
    paDash :: !([Double], Double),
    paFillA :: !Double,
    paStrokeA :: !Double,
    paCap :: !(Maybe LineCapStyle),
    paJoin :: !(Maybe LineJoinStyle)
  }

data Drawn
  = DPath !Paint ![Seg]
  | -- | A straight double line: rail and gap colours and widths, and its endpoints.
    DDoubleLine !Color !Color !Double !Double !P !P
  | -- | a node's content: the matrix from its box, its size, its role, its colour and opacity, and its lines from the start of the first one
    DText !M !NodeBox !Text !Color !Double ![(P, [LabelRun])]
  | DClip ![Seg] ![Drawn]

-- ------------------------------------------------------------------ options

data CSpec = CNone | CCur | CCol !Color

type KV = (Text, Maybe Text)

data StyleDef = StyleDef !Text !(Maybe Text)

data Opts = Opts
  { oDraw :: !CSpec,
    oFill :: !CSpec,
    oColor :: !Color,
    oTextColor :: !(Maybe Color),
    oWidth :: !Double,
    oDash :: !(Maybe [Maybe Double]),
    oDashPhase :: !Double,
    oTips :: !([Tip], [Tip]),
    oTipDefault :: !TipKind,
    oDouble :: !(Maybe Color),
    oDoubleDist :: !Double,
    oFillA :: !Double,
    oDrawA :: !Double,
    -- | the opacity of the type, that of the fill when not written
    oTextA :: !(Maybe Double),
    oDomain :: !(Maybe (Text, Text)),
    oSamples :: !Int,
    oSamplesAt :: !(Maybe Text),
    oVariable :: !Text,
    oSmooth :: !Bool,
    oRadius :: !(Maybe Text),
    oXRadius :: !(Maybe Text),
    oYRadius :: !(Maybe Text),
    oStartAngle :: !(Maybe Text),
    oEndAngle :: !(Maybe Text),
    oDeltaAngle :: !(Maybe Text),
    oStep :: !(Maybe (Text, Text)),
    oBend :: !(Maybe Double),
    oIn :: !(Maybe Double),
    oOut :: !(Maybe Double),
    oLooseness :: !Double,
    oMinDist :: !Double,
    oMaxDist :: !(Maybe Double),
    -- | automata's initial: where (an angle), its text, its distance
    oInitial :: !(Maybe (Double, Text, Double)),
    oShortenS :: !Double,
    oShortenE :: !Double,
    -- | tikz-cd's shift left: the line moved to its left by this much
    oShiftLeft :: !Double,
    oRounded :: !(Maybe Double),
    oDecorate :: !Bool,
    oDecoration :: ![KV],
    oClip :: !Bool,
    oCap :: !(Maybe LineCapStyle),
    oJoin :: !(Maybe LineJoinStyle),
    oM :: !M,
    oX :: !(Maybe P),
    oY :: !(Maybe P),
    oUseBB :: !Bool,
    oPre :: !(Maybe [KV]),
    -- node keys
    oAnchor :: !(Maybe Text),
    oPlace :: !(Maybe (Text, Maybe Text, Maybe Text)),
    oPos :: !(Maybe Double),
    oAuto :: !Bool,
    oSwap :: !Bool,
    oSloped :: !Bool,
    oShape :: !Shape,
    oAsym :: !Bool,
    oInnerX :: !(Maybe Double),
    oInnerY :: !(Maybe Double),
    oOuter :: !Double,
    oMinW :: !Double,
    oMinH :: !Double,
    oFontScale :: !Double,
    -- | the character styles of @font=@, the outermost first
    oFontStyle :: ![Text],
    oTextWidth :: !(Maybe Double),
    oLabels :: ![Text],
    -- | labels joined to the node by a line, their distance and the options of the line
    oPins :: ![Text],
    oPinDist :: !Double,
    oPinEdge :: ![KV],
    oNodeDist :: !(Double, Double),
    oOnGrid :: !Bool,
    oAlign :: !Text,
    oLabelDist :: !Double,
    -- matrix keys
    oMatrixOf :: !(Maybe Bool),
    oRowSep :: !Double,
    oColSep :: !Double,
    oNodes :: ![KV]
  }

opts0 :: TikzEnv -> Opts
opts0 env =
  Opts
    { oDraw = CNone,
      oFill = CNone,
      oColor = black,
      oTextColor = Nothing,
      oWidth = 0.4,
      oDash = Nothing,
      oDashPhase = 0,
      oTips = ([], []),
      oTipDefault = KTo,
      oDouble = Nothing,
      oDoubleDist = 0.6,
      oFillA = 1,
      oDrawA = 1,
      oTextA = Nothing,
      oDomain = Nothing,
      oSamples = 25,
      oSamplesAt = Nothing,
      oVariable = "x",
      oSmooth = False,
      oRadius = Nothing,
      oXRadius = Nothing,
      oYRadius = Nothing,
      oStartAngle = Nothing,
      oEndAngle = Nothing,
      oDeltaAngle = Nothing,
      oStep = Nothing,
      oBend = Nothing,
      oIn = Nothing,
      oOut = Nothing,
      oLooseness = 1,
      oMinDist = 0,
      oMaxDist = Nothing,
      oInitial = Nothing,
      oShortenS = 0,
      oShortenE = 0,
      oShiftLeft = 0,
      oRounded = Nothing,
      oDecorate = False,
      oDecoration = [],
      oClip = False,
      oCap = Nothing,
      oJoin = Nothing,
      oM = idM,
      oX = Nothing,
      oY = Nothing,
      oUseBB = False,
      oPre = Nothing,
      oAnchor = Nothing,
      oPlace = Nothing,
      oPos = Nothing,
      oAuto = False,
      oSwap = False,
      oSloped = False,
      oShape = ShRect,
      oAsym = False,
      oInnerX = Nothing,
      oInnerY = Nothing,
      oOuter = -1,
      oMinW = 0,
      oMinH = 0,
      oFontScale = 1,
      oFontStyle = [],
      oTextWidth = Nothing,
      oLabels = [],
      oPins = [],
      oPinDist = 3 * 0.43 * teFontSize env,
      oPinEdge = [],
      oNodeDist = (cm, cm),
      oOnGrid = False,
      oAlign = "",
      oLabelDist = 0,
      oMatrixOf = Nothing,
      oRowSep = 0,
      oColSep = 0,
      oNodes = []
    }

-- | The options a node takes from its path and scope.
nodeBase :: TikzEnv -> Opts -> Opts
nodeBase env o =
  (opts0 env)
    { oColor = oColor o,
      oTextColor = oTextColor o,
      oFontScale = oFontScale o,
      oFontStyle = oFontStyle o,
      oTextWidth = oTextWidth o,
      oNodeDist = oNodeDist o,
      oOnGrid = oOnGrid o,
      oAuto = oAuto o,
      oSwap = oSwap o,
      oSloped = oSloped o,
      oFillA = oFillA o,
      oDrawA = oDrawA o,
      oTextA = oTextA o,
      oTipDefault = oTipDefault o,
      oAlign = oAlign o,
      oShape = oShape o,
      oAsym = oAsym o,
      oInnerX = oInnerX o,
      oInnerY = oInnerY o,
      oOuter = oOuter o,
      oMinW = oMinW o,
      oMinH = oMinH o,
      oAnchor = oAnchor o,
      oLabelDist = oLabelDist o,
      oPinDist = oPinDist o,
      oPinEdge = oPinEdge o
    }

-- | The keys that change the coordinate system, which a scope folds into its matrix.
isTransformKey :: Text -> Bool
isTransformKey = (`elem` transformKeys)

transformKeys :: [Text]
transformKeys = ["shift", "xshift", "yshift", "scale", "xscale", "yscale", "rotate", "rotate around", "x", "y", "xslant", "yslant", "cm", "shift only", "reset cm"]

parseKVs :: Text -> [KV]
parseKVs t = mapMaybe one (topSplit ',' t)
  where
    one item =
      let s = T.strip item
       in if T.null s
            then Nothing
            else case T.uncons s of
              Just ('"', _) -> Just (s, Nothing)
              _ -> case topBreak '=' s of
                Just (k, v) -> Just (normKey k, Just (T.strip v))
                Nothing -> Just (normKey s, Nothing)

normKey :: Text -> Text
normKey k0 =
  let k = T.unwords (T.words k0)
      stripped = foldl' (\acc p -> fromMaybe acc (T.stripPrefix p acc)) k ["/tikz/commutative diagrams/", "/tikz/", "/pgf/decoration/", "/pgf/", "/pgfplots/"]
   in stripped

{- | The options with their styles expanded, and the styles as the list
defines them (a definition holds for the rest of the list).
-}
expandKVs :: Map Text StyleDef -> [KV] -> Either Text ([KV], Map Text StyleDef)
expandKVs = go (0 :: Int)
  where
    go depth styles kvs
      | depth > 30 = Left "TikZ のスタイルの展開が深すぎます"
      | otherwise = case kvs of
          [] -> pure ([], styles)
          (k, v) : rest
            | Just name <- T.stripSuffix "/.style" k -> go depth (Map.insert (normKey name) (StyleDef (unbrace (fromMaybe "" v)) (defaultOf (normKey name) styles)) styles) rest
            | Just name <- T.stripSuffix "/.append style" k ->
                let n = normKey name
                 in case Map.lookup n styles of
                      Nothing -> Left (undefinedStyle <> name)
                      Just (StyleDef old d) -> go depth (Map.insert n (StyleDef (old <> "," <> unbrace (fromMaybe "" v)) d) styles) rest
            | Just name <- T.stripSuffix "/.default" k ->
                let n = normKey name
                    StyleDef body _ = Map.findWithDefault (StyleDef "" Nothing) n styles
                 in go depth (Map.insert n (StyleDef body (unbrace <$> v)) styles) rest
            | Just (StyleDef body d) <- Map.lookup k styles -> do
                let arg = maybe (fromMaybe "" d) unbrace v
                    inner = parseKVs (T.replace "#1" arg body)
                (expanded, styles') <- go (depth + 1) styles inner
                (more, styles'') <- go depth styles' rest
                pure (expanded <> more, styles'')
            | otherwise -> do
                (more, styles') <- go depth styles rest
                pure ((k, v) : more, styles')
    defaultOf n styles = case Map.lookup n styles of
      Just (StyleDef _ d) -> d
      Nothing -> Nothing

-- | The starts of the errors that a name has where no definition of a style applies; the name follows.
unknownOption, undefinedStyle :: Text
unknownOption = "G08812" <> ": TikZ のオプションを知りません: "
undefinedStyle = "G08813" <> ": 未定義のスタイルです: "

builtinStyles :: Map Text StyleDef
builtinStyles =
  Map.fromList
    [ ("help lines", StyleDef "color=gray, line width=0.2pt" Nothing),
      ("every node", StyleDef "" Nothing),
      ("every path", StyleDef "" Nothing),
      ("every label", StyleDef "" Nothing),
      ("every pin", StyleDef "" Nothing),
      ("every pin edge", StyleDef "help lines" Nothing),
      ("every edge", StyleDef "draw" Nothing),
      ("every matrix", StyleDef "" Nothing),
      -- topaths: a loop goes back to its start
      ("loop", StyleDef "looseness=8, min distance=5mm, every loop" Nothing),
      ("every loop", StyleDef "->, shorten >=1pt" Nothing),
      ("loop above", StyleDef "loop, out=105, in=75" Nothing),
      ("loop below", StyleDef "loop, out=285, in=255" Nothing),
      ("loop left", StyleDef "loop, out=195, in=165" Nothing),
      ("loop right", StyleDef "loop, out=15, in=-15" Nothing),
      -- automata (tikzlibraryautomata.code.tex)
      ("state", StyleDef "state without output" Nothing),
      ("state without output", StyleDef "circle, draw, minimum size=2.5em, every state" Nothing),
      ("every state", StyleDef "" Nothing),
      ("accepting", StyleDef "accepting by double" Nothing),
      ("initial", StyleDef "initial by arrow" Nothing),
      ("initial above", StyleDef "initial by arrow, initial where=above" Nothing),
      ("initial below", StyleDef "initial by arrow, initial where=below" Nothing),
      ("initial left", StyleDef "initial by arrow, initial where=left" Nothing),
      ("initial right", StyleDef "initial by arrow, initial where=right" Nothing)
    ]

unbrace :: Text -> Text
unbrace t0 =
  let t = T.strip t0
   in case T.uncons t of
        Just ('{', _) | T.last t == '}', fst (matching '{' '}' (T.drop 1 t)) == T.dropEnd 1 (T.drop 1 t) -> T.dropEnd 1 (T.drop 1 t)
        _ -> t

-- | One option applied.
applyKV :: TikzEnv -> Opts -> KV -> Either Text Opts
applyKV env o (k, mv) = case k of
  _ | isNothing mv, Just (s, e) <- parseArrows (oTipDefault o) k -> pure o {oTips = (s, e)}
  ">" -> (\t -> o {oTipDefault = t}) <$> tipName v
  "draw" -> if hasV then (\c -> o {oDraw = c}) <$> cspec v else pure o {oDraw = CCur}
  "fill" -> if hasV then (\c -> o {oFill = c}) <$> cspec v else pure o {oFill = CCur}
  "color" -> (\c -> o {oColor = c, oTextColor = Nothing}) <$> color v
  "text" -> (\c -> o {oTextColor = Just c}) <$> color v
  "line width" -> (\x -> o {oWidth = x}) <$> dim v
  "ultra thin" -> pure o {oWidth = 0.1}
  "very thin" -> pure o {oWidth = 0.2}
  "thin" -> pure o {oWidth = 0.4}
  "semithick" -> pure o {oWidth = 0.6}
  "thick" -> pure o {oWidth = 0.8}
  "very thick" -> pure o {oWidth = 1.2}
  "ultra thick" -> pure o {oWidth = 1.6}
  "solid" -> pure o {oDash = Just []}
  "dashed" -> pure o {oDash = Just [Just 3, Just 3]}
  "densely dashed" -> pure o {oDash = Just [Just 3, Just 2]}
  "loosely dashed" -> pure o {oDash = Just [Just 3, Just 6]}
  "dotted" -> pure o {oDash = Just [Nothing, Just 2]}
  "densely dotted" -> pure o {oDash = Just [Nothing, Just 1]}
  "loosely dotted" -> pure o {oDash = Just [Nothing, Just 4]}
  "dash dot" -> pure o {oDash = Just [Just 3, Just 2, Nothing, Just 2]}
  "dash dot dot" -> pure o {oDash = Just [Just 3, Just 2, Nothing, Just 2, Nothing, Just 2]}
  "densely dash dot" -> pure o {oDash = Just [Just 3, Just 1, Nothing, Just 1]}
  "loosely dash dot" -> pure o {oDash = Just [Just 3, Just 4, Nothing, Just 4]}
  "dashdotted" -> pure o {oDash = Just [Just 3, Just 2, Nothing, Just 2]}
  "densely dashdotted" -> pure o {oDash = Just [Just 3, Just 1, Nothing, Just 1]}
  "loosely dashdotted" -> pure o {oDash = Just [Just 3, Just 4, Nothing, Just 4]}
  "densely dash dot dot" -> pure o {oDash = Just [Just 3, Just 1, Nothing, Just 1, Nothing, Just 1]}
  "loosely dash dot dot" -> pure o {oDash = Just [Just 3, Just 4, Nothing, Just 4, Nothing, Just 4]}
  "dashdotdotted" -> pure o {oDash = Just [Just 3, Just 2, Nothing, Just 2, Nothing, Just 2]}
  "densely dashdotdotted" -> pure o {oDash = Just [Just 3, Just 1, Nothing, Just 1, Nothing, Just 1]}
  "loosely dashdotdotted" -> pure o {oDash = Just [Just 3, Just 4, Nothing, Just 4, Nothing, Just 4]}
  "dash pattern" -> (\ds -> o {oDash = Just ds}) <$> dashPattern v
  "dash phase" -> (\x -> o {oDashPhase = x}) <$> dim v
  "dash" -> if v == "solid" then pure o {oDash = Just []} else (\ds -> o {oDash = Just ds}) <$> dashPattern v
  "double" -> (\c -> o {oDouble = Just c}) <$> (if hasV then color v else pure white)
  "double distance" -> (\x -> o {oDouble = Just (fromMaybe white (oDouble o)), oDoubleDist = x}) <$> dim v
  "double equal sign distance" -> pure o {oDoubleDist = 1.8}
  "opacity" -> (\x -> o {oFillA = x, oDrawA = x}) <$> num v
  "fill opacity" -> (\x -> o {oFillA = x}) <$> num v
  "draw opacity" -> (\x -> o {oDrawA = x}) <$> num v
  "text opacity" -> (\x -> o {oTextA = Just x}) <$> num v
  "transparent" -> pure o {oFillA = 0, oDrawA = 0}
  "semitransparent" -> pure o {oFillA = 0.5, oDrawA = 0.5}
  "nearly transparent" -> pure o {oFillA = 0.25, oDrawA = 0.25}
  "nearly opaque" -> pure o {oFillA = 0.75, oDrawA = 0.75}
  "domain" -> case topSplit ':' v of
    [a, b] -> pure o {oDomain = Just (a, b)}
    _ -> Left ("TikZ の domain は a:b と書きます: " <> v)
  "samples" -> (\x -> o {oSamples = round x}) <$> num v
  "samples at" -> pure o {oSamplesAt = Just (unbrace v)}
  "variable" -> pure o {oVariable = fromMaybe v (T.stripPrefix "\\" v)}
  "smooth" -> pure o {oSmooth = True}
  "sharp plot" -> pure o {oSmooth = False}
  "radius" -> pure o {oRadius = Just v, oXRadius = Just v, oYRadius = Just v}
  "x radius" -> pure o {oXRadius = Just v}
  "y radius" -> pure o {oYRadius = Just v}
  "start angle" -> pure o {oStartAngle = Just v}
  "end angle" -> pure o {oEndAngle = Just v}
  "delta angle" -> pure o {oDeltaAngle = Just v}
  "step" -> pure o {oStep = Just (v, v)}
  "xstep" -> pure o {oStep = Just (v, maybe "1" snd (oStep o))}
  "ystep" -> pure o {oStep = Just (maybe "1" fst (oStep o), v)}
  "bend left" -> (\a -> o {oBend = Just a}) <$> (if hasV then num v else pure 30)
  "bend right" -> (\a -> o {oBend = Just (negate a)}) <$> (if hasV then num v else pure 30)
  "in" -> (\a -> o {oIn = Just a}) <$> num v
  "out" -> (\a -> o {oOut = Just a}) <$> num v
  "looseness" -> (\a -> o {oLooseness = a}) <$> num v
  "min distance" -> (\x -> o {oMinDist = x}) <$> dim v
  "max distance" -> (\x -> o {oMaxDist = Just x}) <$> dim v
  "accepting by double" -> pure o {oDouble = Just (fromMaybe white (oDouble o))}
  "initial by arrow" -> pure o {oInitial = Just (fromMaybe (180, "start", 3 * 0.43 * teFontSize env) (oInitial o))}
  "initial text" -> pure o {oInitial = Just ((\(a, _, d) -> (a, unbrace v, d)) (initialOf o))}
  "initial distance" -> (\x -> o {oInitial = Just ((\(a, t, _) -> (a, t, x)) (initialOf o))}) <$> dim v
  "initial where" -> case lookup v whereAngles of
    Just a -> pure o {oInitial = Just ((\(_, t, d) -> (a, t, d)) (initialOf o))}
    Nothing -> Left ("TikZ の initial where を知りません: " <> v)
  "shorten <" -> (\x -> o {oShortenS = x}) <$> dim v
  "shorten >" -> (\x -> o {oShortenE = x}) <$> dim v
  "shift left" -> (\x -> o {oShiftLeft = x}) <$> dim v
  "rounded corners" -> (\x -> o {oRounded = Just x}) <$> (if hasV then dim v else pure 4)
  "sharp corners" -> pure o {oRounded = Nothing}
  "decorate" -> pure o {oDecorate = True}
  "decoration" -> pure o {oDecoration = parseKVs (unbrace v)}
  "clip" -> pure o {oClip = True}
  "use as bounding box" -> pure o {oUseBB = True}
  "line cap" ->
    (\c -> o {oCap = Just c}) <$> case v of
      "round" -> pure TikzCapRound
      "rect" -> pure TikzCapSquare
      "butt" -> pure TikzCapButt
      _ -> Left ("G08812" <> ": TikZ の line cap を知りません: " <> v)
  "line join" ->
    (\j -> o {oJoin = Just j}) <$> case v of
      "round" -> pure TikzJoinRound
      "bevel" -> pure TikzJoinBevel
      "miter" -> pure TikzJoinMiter
      _ -> Left ("G08812" <> ": TikZ の line join を知りません: " <> v)
  "preaction" -> pure o {oPre = Just (parseKVs (unbrace v))}
  -- transforms
  "shift" -> do
    (dx, dy) <- shiftVec (unbrace v)
    pure o {oM = mulM (oM o) (translateM (dx, dy))}
  "xshift" -> (\x -> o {oM = mulM (oM o) (translateM (x, 0))}) <$> dim v
  "yshift" -> (\y -> o {oM = mulM (oM o) (translateM (0, y))}) <$> dim v
  "scale" -> (\s -> o {oM = mulM (oM o) (scaleM s s)}) <$> num v
  "xscale" -> (\s -> o {oM = mulM (oM o) (scaleM s 1)}) <$> num v
  "yscale" -> (\s -> o {oM = mulM (oM o) (scaleM 1 s)}) <$> num v
  "xslant" -> (\s -> o {oM = mulM (oM o) (M 1 0 s 1 0 0)}) <$> num v
  "yslant" -> (\s -> o {oM = mulM (oM o) (M 1 s 0 1 0 0)}) <$> num v
  "rotate" -> (\a -> o {oM = mulM (oM o) (rotateM a)}) <$> num v
  "rotate around" -> case topBreak ':' (unbrace v) of
    Just (a, c) -> do
      ang <- num a
      p <- shiftVec (T.strip c)
      pure o {oM = mulM (oM o) (mulM (translateM p) (mulM (rotateM ang) (translateM (scaleP (-1) p))))}
    Nothing -> Left ("TikZ の rotate around は {角:(x,y)} と書きます: " <> v)
  "x" -> (\p -> o {oX = Just p}) <$> unitVec True (unbrace v)
  "y" -> (\p -> o {oY = Just p}) <$> unitVec False (unbrace v)
  "transform shape" -> unread "枠と字の変形は、ノードの rotate と scale に書く"
  -- nodes
  "anchor" -> pure o {oAnchor = Just v, oPlace = Nothing}
  "pos" -> (\x -> o {oPos = Just x}) <$> num v
  "midway" -> pure o {oPos = Just 0.5}
  "near start" -> pure o {oPos = Just 0.25}
  "near end" -> pure o {oPos = Just 0.75}
  "very near start" -> pure o {oPos = Just 0.125}
  "very near end" -> pure o {oPos = Just 0.875}
  "at start" -> pure o {oPos = Just 0}
  "at end" -> pure o {oPos = Just 1}
  "auto" -> pure o {oAuto = v /= "false", oSwap = v == "right"}
  "swap" -> pure o {oSwap = not (oSwap o)}
  "'" -> pure o {oSwap = not (oSwap o)}
  "sloped" -> pure o {oSloped = True}
  "shape" -> shapeKey v
  "inner sep" -> (\x -> o {oInnerX = Just x, oInnerY = Just x}) <$> dim v
  "inner xsep" -> (\x -> o {oInnerX = Just x}) <$> dim v
  "inner ysep" -> (\x -> o {oInnerY = Just x}) <$> dim v
  "outer sep" -> (\x -> o {oOuter = x}) <$> dim v
  "minimum size" -> (\x -> o {oMinW = x, oMinH = x}) <$> dim v
  "minimum width" -> (\x -> o {oMinW = x}) <$> dim v
  "minimum height" -> (\x -> o {oMinH = x}) <$> dim v
  "font" -> fontKey v
  "align"
    | v `elem` ["left", "center", "right", "flush left", "flush center", "flush right", "justify"] -> pure o {oAlign = v}
    | otherwise -> Left ("G08812: TikZ の align は left、center、right、justify のどれかで書きます: " <> v)
  "text width"
    | Just "" <- unbrace <$> mv -> pure o {oTextWidth = Nothing}
    | otherwise -> do
        w <- dim v
        if w > 0 then pure o {oTextWidth = Just w} else Left ("G08816: TikZ の text width は正の長さで書きます: " <> v)
  "text centered" -> pure o {oAlign = "center"}
  "label" -> pure o {oLabels = oLabels o <> [unbrace v]}
  "pin" -> pure o {oPins = oPins o <> [unbrace v]}
  "pin distance" -> (\x -> o {oPinDist = x}) <$> dim v
  "pin edge" -> pure o {oPinEdge = oPinEdge o <> parseKVs (unbrace v)}
  "label distance" -> (\x -> o {oLabelDist = x}) <$> dim v
  "node distance" -> case T.splitOn " and " v of
    [a, b] -> (\x y -> o {oNodeDist = (y, x)}) <$> dim a <*> dim b
    _ -> (\x -> o {oNodeDist = (x, x)}) <$> dim v
  "on grid" -> pure o {oOnGrid = v /= "false"}
  "name" -> pure o
  "regular polygon sides" -> (\n -> o {oShape = ShPolygon (round n)}) <$> num v
  "baseline" -> pure o
  -- matrices
  "matrix of nodes" -> pure o {oMatrixOf = Just False}
  "matrix of math nodes" -> pure o {oMatrixOf = Just True}
  "row sep" -> (\x -> o {oRowSep = x}) <$> dim (dropBetween v)
  "column sep" -> (\x -> o {oColSep = x}) <$> dim (dropBetween v)
  "nodes" -> pure o {oNodes = oNodes o <> parseKVs (unbrace v)}
  "ampersand replacement" -> pure o
  _
    | k `elem` ["rectangle", "circle", "ellipse", "diamond", "coordinate", "regular polygon", "asymmetrical rectangle"] -> shapeKey k
    | Just d <- placement k -> placeKey d
    | not hasV, Right c <- color k -> pure o {oColor = c, oTextColor = Nothing}
    | not hasV, Left (code, msg) <- resolveColor (teColor env) k, code `elem` ["G08160", "G08815"] -> Left (code <> ": " <> msg)
    | otherwise -> Left (unknownOption <> k <> maybe "" ("=" <>) mv)
  where
    v = fromMaybe "" mv
    hasV = isJust mv
    unread fix = Left ("G08812: TikZ の " <> k <> " は使えません。" <> fix)
    initialOf x = fromMaybe (180, "start", 3 * 0.43 * teFontSize env) (oInitial x)
    whereAngles = [("left", 180), ("right", 0), ("above", 90), ("below", 270)]
    color = colorOf env
    cspec t = case t of
      "none" -> Right CNone
      _ -> CCol <$> color t
    num t = fst <$> evalExpr Map.empty (unbrace t)
    dim t = fst <$> evalExpr Map.empty (unbrace t)
    dropBetween t = T.strip (fromMaybe t (T.stripSuffix ",between origins" t))
    tipName t = case parseArrows KTo ("-" <> t) of
      Just (_, [tp]) -> Right (tKind tp)
      _ -> Left ("TikZ の矢じりを知りません: " <> t)
    shapeKey s = case s of
      "rectangle" -> pure o {oShape = ShRect, oAsym = False}
      "asymmetrical rectangle" -> pure o {oShape = ShRect, oAsym = True}
      "circle" -> pure o {oShape = ShCircle}
      "ellipse" -> pure o {oShape = ShEllipse}
      "diamond" -> pure o {oShape = ShDiamond}
      "coordinate" -> pure o {oShape = ShCoordinate}
      "regular polygon" -> pure o {oShape = case oShape o of ShPolygon n -> ShPolygon n; _ -> ShPolygon 5}
      _ -> Left ("TikZ のノードの形を知りません: " <> s)
    fontKey t = case T.splitOn "\\" (T.filter (not . isSpace) (unbrace t)) of
      [""] -> pure o {oFontScale = 1, oFontStyle = []}
      "" : names
        | all (\n -> isJust (lookup n labelSizes) || isJust (lookup n labelStyles)) names ->
            pure o {oFontScale = foldl' (\_ s -> s) 1 (mapMaybe (`lookup` labelSizes) names), oFontStyle = nub (mapMaybe (`lookup` labelStyles) names)}
      _ -> Left ("G08812: TikZ の font には、\\small のような字の大きさの命令と、\\bfseries、\\itshape だけを書きます: " <> t)
    placeKey dir = case mv of
      Nothing -> pure o {oPlace = Just (dir, Nothing, Nothing), oAnchor = Nothing}
      Just val -> case T.breakOn "of " val of
        (d, rest)
          | not (T.null rest) ->
              let target = T.strip (T.drop 3 rest)
                  d' = T.strip d
               in pure o {oPlace = Just (dir, if T.null d' then Nothing else Just d', Just target), oAnchor = Nothing}
        _ -> pure o {oPlace = Just (dir, Just val, Nothing), oAnchor = Nothing}
    placement = \case
      "above" -> Just "above"
      "below" -> Just "below"
      "left" -> Just "left"
      "right" -> Just "right"
      "above left" -> Just "above left"
      "above right" -> Just "above right"
      "below left" -> Just "below left"
      "below right" -> Just "below right"
      _ -> Nothing
    dashPattern t = go [] (T.words t)
      where
        go acc = \case
          [] -> if null acc then Left ("TikZ の dash pattern が空です: " <> t) else pure (reverse acc)
          w : lenT : rest
            | w `elem` ["on", "off"] ->
                if "\\pgflinewidth" `T.isInfixOf` lenT
                  then
                    let factor = T.strip (T.replace "\\pgflinewidth" "" lenT)
                     in if T.null factor then go (Nothing : acc) rest else (\x -> go (Just (x * oWidth o) : acc) rest) =<< num factor
                  else (\x -> go (Just x : acc) rest) =<< dim lenT
          _ -> Left ("TikZ の dash pattern を読めません: " <> t)
    -- a vector (x,y) in points, unitless numbers in cm
    shiftVec t = case coordInner t of
      Just inner -> case topSplit ',' inner of
        [a, b] -> (,) <$> len a <*> len b
        _ -> Left ("TikZ の shift を読めません: " <> t)
      Nothing -> Left ("TikZ の shift を読めません: " <> t)
    coordInner t = T.stripSuffix ")" =<< T.stripPrefix "(" (T.strip t)
    len t = (\(x, u) -> if u then x else x * cm) <$> evalExpr Map.empty t
    unitVec isX t = case coordInner t of
      Just inner -> case topSplit ',' inner of
        [a, b] -> (,) <$> len a <*> len b
        _ -> Left ("TikZ の x、y を読めません: " <> t)
      Nothing -> (\l -> if isX then (l, 0) else (0, l)) <$> len t

-- ------------------------------------------------------------------ colours

black, white :: Color
black = processColor (CmykColor 0 0 0 10000)
white = processColor (CmykColor 0 0 0 0)

colorOf :: TikzEnv -> Text -> Either Text Color
colorOf env t = case resolveColor (teColor env) t of
  Right c -> Right c
  Left (code, msg) -> Left (code <> ": " <> msg)

-- ------------------------------------------------------------------ state

data Ctx = Ctx
  { cM :: !M,
    cX :: !P,
    cY :: !P,
    cKVs :: ![KV],
    cStyles :: !(Map Text StyleDef),
    -- | in an axis with a logarithmic scale: for x and for y, the place of a value on the scale, or nothing for an even one
    cAxis :: !(Maybe (Maybe (Double -> Double), Maybe (Double -> Double))),
    -- | in a pass of a loop, with no scope in between, where a clip is an error (root ADR 0885)
    cLoop :: !Bool
  }

data St = St
  { stNodes :: !(Map Text NodeGeom),
    stDrawn :: ![Drawn],
    stCtx :: !Ctx,
    stBBox :: !(Maybe [P]),
    -- | the labels of the statement that have commands that are not read, the last first: what is written, and the commands
    stUnread :: ![(Text, [Text])],
    -- | the labels of styles with such commands that already have their errors
    stStyleLabels :: ![Text],
    -- | by how much the lines of the nodes of the statement are longer than their @text width@, the last first
    stOverfull :: ![Double],
    -- | those of the statements before it, the last first
    stOverfullAt :: ![(SrcSpan, Double)],
    -- | the styles that the picture has defined so far and their places, the last first: also those that no longer apply, for the errors of their names
    stDefined :: ![(Text, SrcSpan)]
  }

{- | The places of what starts so many characters before the end of a text.
In a pass of a loop an error is at the loop, and a definition on its line.
-}
data Places = Places
  { plError :: Int -> SrcSpan,
    plDefinition :: Int -> SrcSpan
  }

-- | A picture that stands as a figure: its box has a margin, and its baseline is not read.
compileTikz :: TikzEnv -> Maybe LocatedText -> [LocatedText] -> Either [TikzDiagnostic] TikzFigure
compileTikz = compileAs False

-- | A picture in a line (root ADR 0786): its box is what is drawn, and its options say where the baseline of the line is.
compileInlineTikz :: TikzEnv -> Maybe LocatedText -> [LocatedText] -> Either [TikzDiagnostic] TikzFigure
compileInlineTikz = compileAs True

compileAs :: Bool -> TikzEnv -> Maybe LocatedText -> [LocatedText] -> Either [TikzDiagnostic] TikzFigure
compileAs inline env mOpts bodyLines =
  let kept = stripComments [(sp, l) | LocatedText sp src <- bodyLines, l <- T.splitOn "\n" src]
      src1 = T.concat (map snd kept)
      optTxt = maybe "" locText mOpts
      defaultSpan = case bodyLines of
        (LocatedText sp _ : _) -> sp
        [] -> maybe (SrcSpan (FileId 0) 0 0) locSpan mOpts
      envStyles = Map.map (`StyleDef` Nothing) (teStyles env)
      ctx0 = Ctx idM (cm, 0) (0, cm) [] (Map.union envStyles builtinStyles) Nothing False
      st0 = St Map.empty [] ctx0 Nothing [] [] [] [] []
      bodyTrimmed = T.strip src1
      -- the line of the source that the last n characters of the body start on
      placeOf n = lineAt (T.length (T.stripEnd src1) - n) kept
      lineAt n = \case
        [] -> defaultSpan
        (sp, l) : more
          | n < T.length l || null more -> sp
          | otherwise -> lineAt (n - T.length l) more
   in if T.null bodyTrimmed && T.null (T.strip optTxt)
        then Right (TikzFigure 0 0 0 [] [] (teFile env))
        else
          let isCd = "\\begin{tikzcd}" `T.isPrefixOf` bodyTrimmed
              bodyResult =
                if isCd
                  then tikzcdSource (teFontSize env) bodyTrimmed
                  else Right bodyTrimmed
           in case bodyResult of
                Left why -> Left [toDiag defaultSpan why]
                Right body ->
                  let (optErrs, st1) = case scopeIn env "scope " beside st0 optTxt of
                        Left why -> ([toDiag (maybe defaultSpan locSpan mOpts) why], st0)
                        Right s -> ([], s)
                      (runErrs, stFinal) = runRecover env (if isCd then Places (const defaultSpan) (const defaultSpan) else Places placeOf placeOf) st1 body
                      allErrs = optErrs <> runErrs
                   in if not (null allErrs)
                        then Left allErrs
                        else
                          let drawn = reverse (stDrawn stFinal)
                              pts = fromMaybe (concatMap drawnPoints drawn) (stBBox stFinal)
                              margin = if inline then 0 else 0.5
                              box@(minX, maxX, minY, maxY)
                                | null pts = (0, 0, 0, 0)
                                | otherwise = (minimum (map fst pts) - margin, maximum (map fst pts) + margin, minimum (map snd pts) - margin, maximum (map snd pts) + margin)
                              out (x, y) = (x - minX, maxY - y)
                              items = if null pts then [] else concatMap (toFigureItems out []) drawn
                              written = pictureBaseline (cStyles (stCtx st0)) optTxt <|> (if isCd then tikzcdBaseline bodyTrimmed else Nothing)
                              baseline
                                | not inline = Right minY
                                | isNothing written && isCd = Right (cdBaseline (stNodes stFinal))
                                | otherwise = baselineAt env stFinal box written
                           in case baseline of
                                Left why -> Left [toDiag (maybe defaultSpan locSpan mOpts) why]
                                Right y -> Right (TikzFigure (maxX - minX) (maxY - minY) (y - minY) items (reverse (stOverfullAt stFinal)) (teFile env))

-- | The value of the last @baseline@ of the options of a picture, 'Nothing' inside for one without a value.
pictureBaseline :: Map Text StyleDef -> Text -> Maybe (Maybe Text)
pictureBaseline styles o = case expandKVs styles (parseKVs o) of
  Right (kvs, _) -> listToMaybe [v | ("baseline", v) <- reverse kvs]
  Left _ -> Nothing

-- | The y of the baseline of tikz-cd without @baseline@: that of the text of a single row, or 0.
cdBaseline :: Map Text NodeGeom -> Double
cdBaseline nodes = case Map.lookup "tikzcd-1-1" nodes of
  Just g | Map.notMember "tikzcd-2-1" nodes -> ngBase g
  _ -> 0

{- | The y of the canvas that goes on the baseline of the line. The
transformations and the vectors of the options do not apply to a number or
to a coordinate of numbers, as in TikZ.
-}
baselineAt :: TikzEnv -> St -> (Double, Double, Double, Double) -> Maybe (Maybe Text) -> Either Text Double
baselineAt env st (minX, maxX, minY, maxY) written = case fmap (unbrace . fromMaybe "") written of
  Nothing -> Right minY
  Just "default" -> Right minY
  Just "" -> Right 0
  Just v -> either (Left . unread v) Right $ case T.stripPrefix "(" v >>= T.stripSuffix ")" of
    Just at -> snd . fst <$> coordAt env st {stNodes = Map.insert "current bounding box" pictureBox (stNodes st), stCtx = plain} (Frame idM (cm, 0) (0, cm)) at
    Nothing -> fst <$> evalExpr Map.empty v
  where
    plain = (stCtx st) {cM = idM, cX = (cm, 0), cY = (0, cm)}
    (halfW, halfH) = ((maxX - minX) / 2, (maxY - minY) / 2)
    pictureBox = NodeGeom (minX + halfW, minY + halfH) halfW halfW halfH halfH ShRect minY
    unread v why
      | "G08817" `T.isPrefixOf` why = why
      | otherwise = "G08812: baseline の値を読めません: " <> v

toDiag :: SrcSpan -> Text -> TikzDiagnostic
toDiag sp raw = case T.breakOn ": " raw of
  (c, rest)
    | c == "G08160" || "G088" `T.isPrefixOf` c,
      T.length c == 6,
      not (T.null rest) ->
        TikzDiagnostic c sp (T.drop 2 rest) []
  _ -> TikzDiagnostic "G08810" sp raw []

-- | The lines without their comments, each with its span: a comment takes the end of its line and the indent of the next one with it.
stripComments :: [(SrcSpan, Text)] -> [(SrcSpan, Text)]
stripComments = \case
  [] -> []
  (sp, l) : more -> case cut "" l of
    (kept, True) -> (sp, kept) : stripComments (mapHead (fmap T.stripStart) more)
    (kept, False) -> (sp, if null more then kept else kept <> "\n") : stripComments more
  where
    mapHead f = \case
      x : xs -> f x : xs
      [] -> []
    cut acc t = case T.breakOn "%" t of
      (a, b)
        | T.null b -> (acc <> a, False)
        | odd (T.length (T.takeWhileEnd (== '\\') a)) -> cut (acc <> a <> "%") (T.drop 1 b)
        | otherwise -> (acc <> a, True)

drawnPoints :: Drawn -> [P]
drawnPoints = \case
  DPath pa segs -> padded (maybe 0 (const (paWidth pa / 2)) (paStroke pa)) (concatMap segPoints segs)
  DDoubleLine _ _ width gap start end -> padded ((2 * width + gap) / 2) [start, end]
  DText m nb _ _ _ _ -> map (appM m) [(0, nbHeight nb), (nbWidth nb, nbHeight nb), (0, negate (nbDepth nb)), (nbWidth nb, negate (nbDepth nb))]
  DClip segs inner ->
    let cps = concatMap segPoints segs
        ips = concatMap drawnPoints inner
     in if null cps || null ips
          then []
          else
            let (x0, x1, y0, y1) = (minimum (map fst cps), maximum (map fst cps), minimum (map snd cps), maximum (map snd cps))
                (a0, a1, b0, b1) = (minimum (map fst ips), maximum (map fst ips), minimum (map snd ips), maximum (map snd ips))
             in [(max x0 a0, max y0 b0), (min x1 a1, min y1 b1)]
  where
    padded w ps = concat [[(x - w, y - w), (x + w, y + w)] | (x, y) <- ps]

{- | A statement that paints a colour of plates with an opacity under 1 is an
error (root ADR 0837): the state before it and after it.
-}
opaquePlates :: TikzEnv -> St -> St -> Either Text St
opaquePlates env before after = case concatMap seeThrough (take (length (stDrawn after) - length (stDrawn before)) (stDrawn after)) of
  (what, plates, opacity) : _ -> Left ("G08160: " <> noPlateMessage what plates ("不透明度 " <> showNum opacity))
  [] -> Right after
  where
    seeThrough = \case
      DPath pa segs
        | null segs -> []
        | otherwise -> found "塗り" (pathOpacity pa) (paFill pa) <> found "線" (pathOpacity pa) (paStroke pa)
      DDoubleLine {} -> []
      DText _ _ _ ink opacity runs -> concat [found "文字" opacity (Just c) | (_, line) <- runs, run <- line, let c = typeColour ink run]
      DClip _ inner -> concatMap seeThrough inner
    -- a formula is in the colour of the node
    typeColour ink run = case lrPart run of
      Literal _ -> fromMaybe ink (teStyleColor env (lrStyle run))
      _ -> ink
    found what opacity colour = [(what, plates, opacity) | opacity < 1, Just c <- [colour], let plates = tikzPlates c, not (null plates)]

-- | The one opacity that a path is drawn with.
pathOpacity :: Paint -> Double
pathOpacity pa = min (paFillA pa) (paStrokeA pa)

toFigureItems :: (P -> Point) -> [Segment] -> Drawn -> [TikzItem]
toFigureItems out clipSegs = \case
  DPath pa segs
    | not (null segs),
      isJust (paFill pa) || isJust (paStroke pa) ->
        let ls = uncurry LineStyle (paDash pa) (fromMaybe TikzCapButt (paCap pa)) (fromMaybe TikzJoinMiter (paJoin pa))
         in [PathItem (TikzPath (map convSeg segs) (paStroke pa) (paFill pa) (paWidth pa) ls (pathOpacity pa) clipSegs)]
    | otherwise -> []
  DDoubleLine ink gapColor width gap start end ->
    let (dx, dy) = norm (sub end start)
        offset p dist' = add p (scaleP dist' (negate dy, dx))
        band col low high =
          PathItem
            ( TikzPath
                [ Move (out (offset start low)),
                  Line (out (offset end low)),
                  Line (out (offset end high)),
                  Line (out (offset start high)),
                  Close
                ]
                Nothing
                (Just col)
                0
                (LineStyle [] 0 TikzCapButt TikzJoinMiter)
                1
                clipSegs
            )
        halfGap = gap / 2
        outside = halfGap + width
     in [band gapColor (-halfGap) halfGap, band ink (-outside) (-halfGap), band ink halfGap outside]
  DText m@(M a b c d _ _) _ role ink opacity runs ->
    [LabelItem (TikzLabel (out (appM m at)) (a, b, c, d) role ink opacity clipSegs line) | (at, line) <- runs]
  DClip segs inner ->
    let clipSegs' = clipSegs <> map convSeg segs
     in concatMap (toFigureItems out clipSegs') inner
  where
    convSeg = \case
      SMove p -> Move (out p)
      SLine p -> Line (out p)
      SCurve a b c -> Curve (out a) (out b) (out c)
      SClose -> Close

-- ------------------------------------------------------------------ statements

{- | Enter a scope: its options folded into the context. The options of
@\\tikzset@ are those of a scope from there to the end of the one around it;
the errors name which of the two it is.
-}
scopeIn :: TikzEnv -> Text -> [Text] -> St -> Text -> Either Text St
scopeIn env what undrawn st o = do
  let ctx = stCtx st
  (kvs, styles) <- expandKVs (cStyles ctx) (parseKVs o)
  opts <- foldM (applyKV env) (opts0 env) kvs
  traverse_ (undrawnKey what undrawn . fst) kvs
  traverse_ (logTransform st) kvs
  let m = mulM (cM ctx) (oM opts)
      ctx' = ctx {cM = m, cX = fromMaybe (cX ctx) (oX opts), cY = fromMaybe (cY ctx) (oY opts), cKVs = cKVs ctx <> filter (not . isTransformKey . fst) kvs, cStyles = styles}
  pure st {stCtx = ctx'}

{- | The statements run one after another, an error of one not stopping the
next. The styles that a pass of a loop defines end with the pass (root ADR
0885), and so do those of a scope and of an axis with it.
-}
runRecover :: TikzEnv -> Places -> St -> Text -> ([TikzDiagnostic], St)
runRecover env place st t0 = case T.stripStart t0 of
  t
    | T.null t -> ([], st)
    | Just rest <- T.stripPrefix "\\foreach" t ->
        case loopOf rest >>= \loop -> (loop,) <$> (traverse (traverse (fmap round . evalNumber Map.empty)) =<< foreachOpts (loopOpts loop)) of
          Left why -> ([toDiag sp why], st)
          Right (loop, fopts) ->
            let names = loopNames loop
             in case expandList (loList loop) >>= foreachBindings names fopts of
                  Left why ->
                    let (errs', st') = runRecover env place st (loAfter loop)
                     in (toDiag sp why : errs', st')
                  Right binds ->
                    let inside s b = let src = replaceIn b (loBody loop) in runRecover env (inPass loop src) s {stCtx = (stCtx s) {cLoop = True}} src
                        pass s b = let (e, s') = inside s b in (s' {stCtx = stCtx s}, passErrors sp names (fst . inside s) b e)
                        (st1, passes) = mapAccumL pass st binds
                        (e2, st2) = runRecover env place st1 (loAfter loop)
                     in (onceEach sp passes <> e2, st2)
    | Just rest <- T.stripPrefix "\\begin{scope}" t ->
        let (o, r1) = bracket (T.stripStart rest)
            (body, r2) = environment "scope" r1
         in case scopeIn env "scope " beside st o of
              Left why ->
                let (e2, st2) = runRecover env place st r2
                 in (problem st why : e2, st2)
              Right inner ->
                let further = (+ (T.length r1 - T.length body))
                    (e1, st1) = runRecover env (Places (plError place . further) (plDefinition place . further)) (define (T.length r1) o inner {stCtx = (stCtx inner) {cLoop = False}}) body
                    (e2, st2) = runRecover env place st1 {stCtx = stCtx st} r2
                 in (e1 <> e2, st2)
    | (name, modes, rest) : _ <- [(n, m, r) | (n, m) <- axisNames, Just r <- [T.stripPrefix ("\\begin{" <> n <> "}") t]] ->
        let (own, r1) = bracket (T.stripStart rest)
            (body, r2) = environment name r1
            o = modes <> own
         in case axisSource (teFontSize env) (\txt -> let nb = nodeBox (nodeText env (opts0 env) (readLabel 1 [] txt)) in (nbWidth nb, nbHeight nb + nbDepth nb)) (plotOptions env st) o body of
              Left why ->
                let (e2, st2) = runRecover env place st r2
                 in (toDiag sp why : e2, st2)
              Right pieces ->
                let (st1, e1) = mapAccumL (axisPiece sp) st pieces
                    (e2, st2) = runRecover env place st1 r2
                 in (concat e1 <> e2, st2)
    | Just rest <- T.stripPrefix "\\begin{" t ->
        let (envName, r1) = T.breakOn "}" rest
            (_, r2) = environment envName (T.drop 1 r1)
            (e2, st2) = runRecover env place st r2
         in (TikzDiagnostic "G08818" sp ("未対応の TikZ 環境です: " <> envName) [] : e2, st2)
    | Just rest <- T.stripPrefix "\\tikzset" t ->
        case braced (T.stripStart rest) of
          Left why -> ([toDiag sp why], st)
          Right (inside, r1) ->
            case scopeIn env "\\tikzset " (beside <> ["clip"]) st inside of
              Left why ->
                -- the styles that it defines do not have a second error where they are used
                let defined = case expandKVs (cStyles (stCtx st)) (filter (isJust . definedStyle . fst) (parseKVs inside)) of
                      Right (_, styles) -> define (T.length r1) inside st {stCtx = (stCtx st) {cStyles = styles}}
                      Left _ -> st
                    (e2, st2) = runRecover env place defined (dropSemicolon r1)
                 in (problem st why : e2, st2)
              Right st1 -> runRecover env place (define (T.length r1) inside st1) (dropSemicolon r1)
    | Just rest <- T.stripPrefix "\\tikzstyle" t ->
        case braced (T.stripStart rest) of
          Left why -> ([toDiag sp why], st)
          Right (name, r1) ->
            let r2 = T.stripStart (fromMaybe r1 (T.stripPrefix "=" (T.stripStart r1)))
                (o, r3) = bracket r2
                style = (normKey name, plDefinition place (T.length t))
             in case expandKVs (cStyles (stCtx st)) [(fst style <> "/.style", Just ("{" <> o <> "}"))] of
                  Left why ->
                    let (e2, st2) = runRecover env place st (dropSemicolon r3)
                     in (toDiag sp why : e2, st2)
                  Right (_, styles) -> runRecover env place st {stCtx = (stCtx st) {cStyles = styles}, stDefined = style : stDefined st} (dropSemicolon r3)
    | Just found <- namedValueOf t ->
        case found of
          Left why -> ([toDiag sp why], st)
          Right named ->
            let after = dropSemicolon (nvAfter named)
             in case evalNumber Map.empty (nvExpr named) of
                  Left why ->
                    let (e2, st2) = runRecover env place st after
                     in (toDiag sp why : e2, st2)
                  Right v ->
                    let src = replaceIn [(nvName named, decimal v)] after
                        back = max 1 . sameLine src after
                     in runRecover env (Places (plError place . back) (plDefinition place . back)) st src
    | Just _ <- T.stripPrefix "\\usetikzlibrary" t ->
        let (_, rest) = statement t
            (e2, st2) = runRecover env place st rest
         in (TikzDiagnostic "G08811" sp "\\usetikzlibrary は使えません" [] : e2, st2)
    | Just (name, rest) <- prefixAny ["\\usepgfplotslibrary", "\\pgfplotsset"] t ->
        let (e2, st2) = runRecover env place st (either (const "") (dropSemicolon . snd) (braced (T.stripStart rest)))
         in (TikzDiagnostic "G08811" sp (name <> " は使えません") [] : e2, st2)
    | otherwise ->
        let (s, rest) = statement t
            failed why =
              let (e2, st2) = runRecover env place st rest
               in (problem st why : map (unreadCommand sp) (concatMap (ltUnread . readLabel 1 []) (writtenLabels (T.strip s))) <> e2, st2)
         in if isClip st (T.strip s)
              then case clipInLoop st >> clipCommand env st (T.strip s) >>= \(st0, segs) -> (,segs) <$> opaquePlates env st st0 of
                Left why -> failed why
                Right (st0, segs) ->
                  let (e1, st1) = unreadLabels sp s st0
                      (e2, st2) = runRecover env place st1 {stDrawn = []} rest
                   in (e1 <> e2, st2 {stDrawn = DClip segs (reverse (stDrawn st2)) : stDrawn st1})
              else case command env st (T.strip s) >>= opaquePlates env st of
                Left why -> failed why
                Right st0 ->
                  let (e1, st1) = unreadLabels sp s st0
                      (e2, st2) = runRecover env place st1 rest
                   in (e1 <> e2, st2)
    where
      sp = plError place (T.length t)
      -- an error, with where the style of its name was defined when that no longer applies
      problem s why =
        (toDiag sp why)
          { tdRelated =
              [ (at, "この定義は、書いた \\foreach の一回、scope、axis の中だけで適用されます")
              | Just name <- [missingStyle why],
                Map.notMember name (cStyles (stCtx s)),
                Just at <- [lookup name (stDefined s)]
              ]
          }
      -- the definitions of a list of options in brackets, which so many characters follow
      define after o s = s {stDefined = reverse (definitions (plDefinition place . (+ (after + 1))) o) <> stDefined s}
      inPass loop src =
        let closing = if loBraced loop then 1 else 0
         in Places (const sp) (\n -> plDefinition place (T.length (loAfter loop) + max 1 (closing + sameLine src (loBody loop) n)))
  where
    -- the environments of an axis, and the options that each writes first
    axisNames = [("axis", ""), ("semilogxaxis", "xmode=log,"), ("semilogyaxis", "ymode=log,"), ("loglogaxis", "xmode=log,ymode=log,")]
    -- a part of an axis, in the coordinates of the picture or in those of the axis, which end with it
    axisPiece sp s piece =
      let ctx = stCtx s
          (inner, src) = case piece of
            OnCanvas t -> (ctx, t)
            InAxis dx dy t ->
              let (ux, x0, fx) = axisUnits dx
                  (uy, y0, fy) = axisUnits dy
               in (ctx {cM = mulM (cM ctx) (translateM (x0, y0)), cX = (ux, 0), cY = (0, uy), cAxis = Just (fx, fy)}, t)
          (es, s') = runRecover env (Places (const sp) (const sp)) s {stCtx = inner {cLoop = False}} src
       in (s' {stCtx = ctx}, es)
    axisUnits = \case
      Even unit origin -> (unit, origin, Nothing)
      Logarithmic f -> (1, 0, Just f)
    -- the errors of a pass of a loop, those of the commands in the values of its variables apart: the ones that the pass without these commands does not have
    passErrors sp names inside b e
      | null e || null inValues = (e, [])
      | otherwise = (own, [c | c <- inValues, tdMessage (unreadCommand sp c) `elem` map tdMessage (e \\ own)])
      where
        inValues = concat [fst (labelCommands v) | (n, v) <- b, n `elem` names]
        own = inside [(n, snd (labelCommands v)) | (n, v) <- b]
    -- what is written once is one error: those of the first pass that has some, and the commands that only later ones have
    onceEach sp passes = foldl' more [] (map fst passes) <> map (unreadCommand sp) (concatMap snd passes)
      where
        more [] es = es
        more got es = got <> [d | d <- es \\ got, tdCode d == "G08811"]
    -- the errors of the labels of a statement, whose lines that are too long get its place; a label of a style has them once, however many nodes have the style
    unreadLabels sp s drawn =
      let (own, styled) = partition ((`T.isInfixOf` s) . fst) (reverse (stUnread drawn))
          new = nubBy (\a b -> fst a == fst b) [l | l <- styled, fst l `notElem` stStyleLabels drawn]
       in (map (unreadCommand sp) (concatMap snd (own <> new)), drawn {stUnread = [], stStyleLabels = map fst new <> stStyleLabels drawn, stOverfull = [], stOverfullAt = map (sp,) (stOverfull drawn) <> stOverfullAt drawn})
    clipInLoop s = when (cLoop (stCtx s)) (Left ("G08823" <> ": \\foreach の中の \\clip は、一回ごとに \\begin{scope} と \\end{scope} で囲みます"))
    dropSemicolon x = let y = T.stripStart x in fromMaybe y (T.stripPrefix ";" y)
    prefixAny ps x = case [(p, rest) | p <- ps, Just rest <- [T.stripPrefix p x]] of
      found : _ -> Just found
      [] -> Nothing
    isClip s0 s = "\\clip" `T.isPrefixOf` s || (any (`T.isPrefixOf` s) ["\\path", "\\draw", "\\fill", "\\filldraw"] && hasClipOpt s0 s)
    -- the options of a path clip also by a style, and those of its scope do not
    hasClipOpt s0 s =
      let (o, _) = bracket (T.stripStart (T.dropWhile isAlpha (T.drop 1 s)))
       in either (const False) (any ((== "clip") . fst) . fst) (expandKVs (cStyles (stCtx s0)) (("every path", Nothing) : parseKVs o))

{- | The options of a plot, without its styles: those of each @\\tikzset@ that
its axis has before it, its own, and the definitions of styles that hold
there. A @\\tikzset@ with an error has it where it is written, and not again
in each plot.
-}
plotOptions :: TikzEnv -> St -> [Text] -> [KV] -> Either Text ([KV], [KV], Text)
plotOptions env st settings own = do
  let known = snd (foldl' keep (st, []) settings)
      keep (s, ts) t = either (const (s, ts)) (,ts <> [t]) (scopeIn env "\\tikzset " (beside <> ["clip"]) s t)
      written = concatMap parseKVs known
  (before, styles) <- expandKVs (cStyles (stCtx st)) written
  (after, _) <- expandKVs styles (map (first normKey) own)
  pure (before, after, T.intercalate ", " [k <> maybe "" ("=" <>) v | (k, v) <- written, isJust (definedStyle k)])

-- | The name of the style that a key defines, or changes.
definedStyle :: Text -> Maybe Text
definedStyle k = normKey <$> listToMaybe (mapMaybe (`T.stripSuffix` k) ["/.style", "/.append style", "/.default"])

-- | The styles that a list of options defines, with the places of what starts so many characters before its end.
definitions :: (Int -> SrcSpan) -> Text -> [(Text, SrcSpan)]
definitions at o =
  [ (name, at (n - T.length (T.takeWhile isSpace item)))
  | (item, n) <- zip items (scanr (\i after -> T.length i + 1 + after) (-1) items),
    (k, _) <- parseKVs item,
    Just name <- [definedStyle k]
  ]
  where
    items = topSplit ',' o

-- | The name in the error of an option or of a style that is not known.
missingStyle :: Text -> Maybe Text
missingStyle why = normKey <$> ((option <$> T.stripPrefix unknownOption why) <|> T.stripPrefix undefinedStyle why)
  where
    option o = maybe o fst (topBreak '=' o)

{- | How many characters before the end of the second text the line ends that
in the first starts so many before its end: the texts have the same lines.
-}
sameLine :: Text -> Text -> Int -> Int
sameLine src body n = case T.count "\n" (T.takeEnd n src) of
  0 -> 0
  below -> sum (map ((+ 1) . T.length) (take below (reverse (T.splitOn "\n" body))))

-- | The error of a command that a label does not have.
unreadCommand :: SrcSpan -> Text -> TikzDiagnostic
unreadCommand sp name = TikzDiagnostic "G08811" sp ("TikZ のノードの字で使えない命令です: " <> name <> fix) []
  where
    fix
      | name == "\\\\" = "。改行は波括弧の外に書き、行の間隔は \\\\[2pt] のように単位を付ける"
      | name `elem` ["\\textcolor", "\\color"] = "。ノードを分けて色を付ける"
      | otherwise = ""

-- | The labels that a statement writes, for one that is not drawn because of another error.
writtenLabels :: Text -> [Text]
writtenLabels s0 = case T.stripPrefix "\\matrix" s0 of
  Just rest | Right (spec, _) <- nodeSpec rest -> if ("matrix of math nodes", Nothing) `elem` nsOpts spec then [] else concatMap (map (\c -> either (const c) nsText (cellSpec c))) (matrixCells (nsText spec))
  _ -> go (T.dropWhile (== '\\') s0)
  where
    go t = case T.uncons t of
      Nothing -> []
      Just (c, rest)
        | isAlpha c,
          (word, after) <- T.span isAlpha t ->
            if word == "node" then either (const (go after)) (\(spec, more) -> nsText spec : mapMaybe labelOf (nsOpts spec) <> go more) (nodeSpec after) else go after
        | c == '[' -> go (snd (bracket t))
        | c == '(' -> go (either (const rest) snd (coordText t))
        | c == '{' -> go (either (const rest) snd (braced t))
        | otherwise -> go rest
    labelOf (k, v)
      | k `elem` ["label", "pin"] = labelWords <$> v
      | otherwise = Nothing
    labelWords v = let rest = snd (bracket (unbrace v)) in unbrace (maybe rest snd (topBreak ':' rest))

-- | A loop as it is written after @\\foreach@, in the order of its parts.
data Loop = Loop
  { -- | the variables, with the spaces around them
    loVars :: !Text,
    loOpts :: !(Maybe Text),
    -- | the @in@, with the spaces around it
    loIn :: !Text,
    loList :: !Text,
    loGap :: !Text,
    loBody :: !Text,
    -- | whether the body is in braces; else it is one statement or one loop
    loBraced :: !Bool,
    loAfter :: !Text
  }

loopOf :: Text -> Either Text Loop
loopOf rest = do
  let (lead, r0) = T.span isSpace rest
      (vars, r1) = T.break (\c -> c == '[' || isSpace c) r0
      (gap, r2) = T.span isSpace r1
      (opts, r3) = if "[" `T.isPrefixOf` r2 then first Just (bracket r2) else (Nothing, r2)
      (gapIn, r4) = T.span isSpace r3
  r5 <- maybe (Left ("\\foreach の in がありません: " <> T.take 30 r0)) pure (T.stripPrefix "in" r4)
  let (gapList, r6) = T.span isSpace r5
  (list, r7) <- braced r6
  let (gapBody, r8) = T.span isSpace r7
      loop = Loop (lead <> vars <> gap) opts (gapIn <> "in" <> gapList) list gapBody
  if "{" `T.isPrefixOf` r8
    then (\(body, after) -> loop body True after) <$> braced r8
    else pure $ case loopOf <$> T.stripPrefix "\\foreach" r8 of
      Just (Right inner) -> loop (loopText inner) False (loAfter inner)
      _ -> let (s, after) = statement r8 in loop (s <> ";") False after

-- | The text of a loop, without what follows it.
loopText :: Loop -> Text
loopText loop = "\\foreach" <> loVars loop <> maybe "" (\o -> "[" <> o <> "]") (loOpts loop) <> loIn loop <> "{" <> loList loop <> "}" <> loGap loop <> (if loBraced loop then "{" <> loBody loop <> "}" else loBody loop)

loopOpts :: Loop -> Text
loopOpts = fromMaybe "" . loOpts

-- | The variables of a loop.
loopNames :: Loop -> [Text]
loopNames loop = map T.strip (T.splitOn "/" (T.strip (loVars loop)))

{- | A command that gives the value of an expression a name (root ADR 0642):
@\\pgfmathsetmacro@ that of its first argument, and @\\pgfmathparse@
@\\pgfmathresult@.
-}
data NamedValue = NamedValue
  { -- | the command as it is written, up to the expression
    nvHead :: !Text,
    nvName :: !Text,
    nvExpr :: !Text,
    nvAfter :: !Text
  }

-- | A number as a node can have it in its text, without an exponent.
decimal :: Double -> Text
decimal v = if T.any (== 'e') (showNum v) then T.pack (showFFloat Nothing v "") else showNum v

-- | The command that a text starts with, 'Nothing' when it is another one.
namedValueOf :: Text -> Maybe (Either Text NamedValue)
namedValueOf t
  | Just rest <- after "\\pgfmathsetmacro" = Just $ do
      let r0 = T.stripStart rest
      (name, r1) <- if "{" `T.isPrefixOf` r0 then first T.strip <$> braced r0 else pure (T.splitAt (1 + T.length (T.takeWhile isLetter (T.drop 1 r0))) r0)
      unless (isName name) (Left ("\\pgfmathsetmacro は \\pgfmathsetmacro{\\名前}{式} と書きます: " <> T.take 30 r0))
      valued name (T.stripStart r1)
  | Just rest <- after "\\pgfmathparse" = Just (valued "\\pgfmathresult" (T.stripStart rest))
  | otherwise = Nothing
  where
    after name = case T.stripPrefix name t of
      Just rest | not (T.any isLetter (T.take 1 rest)) -> Just rest
      _ -> Nothing
    valued name r = uncurry (NamedValue (T.dropEnd (T.length r) t) name) <$> braced r
    isName n = T.take 1 n == "\\" && T.length n > 1 && T.all isLetter (T.drop 1 n)
    isLetter c = isAsciiLower c || isAsciiUpper c

{- | The values of names put in a text: those of the variables of a loop, or
one of a command. An inner loop that declares a name keeps it: there the
value is only in what is read before the name has its own, its list, the
first value of @remember@ and the expression of @using@ (root ADR 0885). A
command in the text that gives the name another value does so up to the end
of its environment or of its loop.
-}
replaceIn :: [(Text, Text)] -> Text -> Text
replaceIn [] = id
replaceIn vs = go []
  where
    go seen t = case T.breakOn "\\" t of
      (a, b)
        | T.null b -> done (a : seen)
        | Just (Right loop) <- loopOf <$> T.stripPrefix "\\foreach" b -> done (a : seen) <> loopText (inLoop loop) <> go [] (loAfter loop)
        | Just rest <- T.stripPrefix "\\begin{" b,
          (name, r1) <- T.breakOn "}" rest,
          (body, after) <- environment name (T.drop 1 r1) ->
            done (a : seen) <> "\\begin{" <> name <> "}" <> replaceIn vs body <> "\\end{" <> name <> "}" <> go [] after
        | Just (Right named) <- namedValueOf b ->
            done (a : seen) <> nvHead named <> "{" <> substAll vs (nvExpr named) <> "}" <> replaceIn (filter ((/= nvName named) . fst) vs) (nvAfter named)
        | otherwise -> go (T.take 2 b : a : seen) (T.drop 2 b)
    done = substAll vs . T.concat . reverse
    inLoop loop =
      loop
        { loOpts = T.intercalate "," . snd . mapAccumL (option own) known . topSplit ',' . substAll free <$> loOpts loop,
          loList = substAll vs (loList loop),
          loBody = replaceIn free (loBody loop)
        }
      where
        opts = fromRight [] (foreachOpts (loopOpts loop))
        names = loopNames loop
        (own, free) = partition ((`elem` names <> map declared opts) . fst) vs
        -- the names that have their values before the first evaluate
        known = names <> [declared o | o <- opts, not (isEvaluate o)]
    option own known item = case foreachOpts item of
      Right [FEvaluate _ name _] | (a, b) <- T.breakOn " using " item -> (name : known, a <> substAll (filter ((`notElem` known) . fst) own) b)
      Right [FRemember {}] | (a, b) <- T.breakOn "(initially" item -> (known, a <> substAll own b)
      _ -> (known, item)
    isEvaluate = \case
      FEvaluate {} -> True
      _ -> False

-- | The options of \\foreach: count, with its first number, evaluate and remember.
data ForeachOpt n
  = FCount !Text !n
  | FEvaluate !Text !Text !Text
  | FRemember !Text !Text !Text
  deriving stock (Functor, Foldable, Traversable)

-- | The name that an option gives a value.
declared :: ForeachOpt n -> Text
declared = \case
  FCount v _ -> v
  FEvaluate _ t _ -> t
  FRemember _ t _ -> t

foreachOpts :: Text -> Either Text [ForeachOpt Text]
foreachOpts o = traverse one (parseKVs o)
  where
    one = \case
      ("count", Just c) -> case T.words (T.replace "from" " from " c) of
        [v] -> pure (FCount (cs v) "1")
        [v, "from", n] -> pure (FCount (cs v) n)
        _ -> Left ("\\foreach の count を読めません: " <> c)
      ("evaluate", Just e) -> case T.breakOn " as " e of
        (v, rest) | not (T.null rest) -> case T.breakOn " using " (T.drop 4 rest) of
          (t, ex) | not (T.null ex) -> pure (FEvaluate (cs v) (cs t) (T.strip (T.drop 7 ex)))
          (t, _) -> pure (FEvaluate (cs v) (cs t) (cs v))
        (v, _) -> pure (FEvaluate (cs v) (cs v) (cs v))
      ("remember", Just e) -> case T.breakOn " as " e of
        (v, rest)
          | not (T.null rest) ->
              let (t, ini) = T.breakOn "(initially" (T.drop 4 rest)
                  initial = T.strip (fromMaybe "" (T.stripSuffix ")" (T.strip (T.drop 10 ini))))
               in pure (FRemember (cs v) (cs t) initial)
        _ -> Left ("\\foreach の remember は \\x as \\y と書きます: " <> e)
      (k, v) -> Left ("\\foreach のオプションを知りません: " <> k <> maybe "" ("=" <>) v)
    cs c = "\\" <> fromMaybe (T.strip c) (T.stripPrefix "\\" (T.strip c))

{- | The names and values of each pass of \\foreach: its variables, its
count, its evaluated variables (an expression of the values) and the
values it remembers from the pass before.
-}
foreachBindings :: [Text] -> [ForeachOpt Int] -> [Text] -> Either Text [[(Text, Text)]]
foreachBindings names fopts values = sequence (snd (mapAccumLE step [] (zip [0 :: Int ..] values)))
  where
    mapAccumLE f acc xs = case xs of
      [] -> (acc, [])
      x : more -> let (acc', y) = f acc x; (acc'', ys) = mapAccumLE f acc' more in (acc'', y : ys)
    step prev (i, v) =
      let base = zip names (map unbrace (if length names > 1 then braceSplit '/' v else [v]))
          counts = [(c, T.pack (show (from + i))) | FCount c from <- fopts]
          remembered = [(t, fromMaybe ini (lookup src prev)) | FRemember src t ini <- fopts]
          evaluated = foldM (\bs (src, t, ex) -> (\x -> bs <> [(t, showNum x)]) <$> evalNumber Map.empty (substAll bs (if src == t && ex == src then src else ex))) (base <> counts <> remembered) [(src, t, ex) | FEvaluate src t ex <- fopts]
          -- an evaluated variable of the same name replaces the value
          final = reverse . nubFirst . reverse <$> evaluated
       in (fromRight prev final, final)
    nubFirst = foldr (\(k, x) acc -> (k, x) : filter ((/= k) . fst) acc) []

-- | The body of an environment up to its matching end, and what follows it.
environment :: Text -> Text -> (Text, Text)
environment name = go (0 :: Int) []
  where
    open = "\\begin{" <> name <> "}"
    close = "\\end{" <> name <> "}"
    go depth acc t = case T.breakOn "\\" t of
      (before, rest)
        | T.null rest -> (T.concat (reverse (before : acc)), "")
        | Just after <- T.stripPrefix close rest ->
            if depth == 0
              then (T.concat (reverse (before : acc)), after)
              else go (depth - 1) (close : before : acc) after
        | Just after <- T.stripPrefix open rest ->
            go (depth + 1) (open : before : acc) after
        | otherwise ->
            let (bs, after) = T.splitAt 1 rest
             in go depth (bs : before : acc) after

-- | A statement up to its semicolon at the top level, and what follows it.
statement :: Text -> (Text, Text)
statement = go (0 :: Int) []
  where
    go depth acc t = case T.uncons t of
      Nothing -> (T.pack (reverse acc), "")
      Just (c, rest)
        | c == ';' && depth == 0 -> (T.pack (reverse acc), rest)
        | c == '\\', Just (d, rest') <- T.uncons rest -> go depth (d : c : acc) rest'
        | c `elem` ("{[(" :: String) -> go (depth + 1) (c : acc) rest
        | c `elem` ("}])" :: String) -> go (depth - 1) (c : acc) rest
        | otherwise -> go depth (c : acc) rest

-- | The items of a list of \foreach, with a..b ranges by the step of the first two.
expandList :: Text -> Either Text [Text]
expandList t =
  let items = map T.strip (topSplit ',' t)
   in case break (== "...") items of
        (before, "..." : after) -> do
          nums <- traverse (evalNumber Map.empty) before
          end <- case after of
            e : _ -> evalNumber Map.empty e
            [] -> Left "\\foreach の ... の後に終わりがありません"
          let (a, step) = case reverse nums of
                b : a' : _ -> (b, b - a')
                [b] -> (b, if end >= b then 1 else -1)
                [] -> (0, 1)
              range = takeWhile (\x -> if step > 0 then x <= end + 1e-9 else x >= end - 1e-9) [a + step * fromIntegral k | k <- [1 :: Int ..]]
          pure (take (length before - 1) before <> [showNum (if null nums then a else last nums)] <> map showNum range <> drop 1 after)
        _ -> pure (filter (not . T.null) items)

substAll :: [(Text, Text)] -> Text -> Text
substAll vs t = foldl' (\acc (n, v) -> subst n v acc) t vs

-- | Each command @name@ replaced by the value; the second backslash of a line break starts none.
subst :: Text -> Text -> Text -> Text
subst name value = go
  where
    go t = case T.breakOn "\\" t of
      (a, b)
        | T.null b -> a
        | Just after <- T.stripPrefix name b, not (startsLetter after) -> a <> value <> go after
        | otherwise -> a <> T.take 2 b <> go (T.drop 2 b)
    startsLetter = maybe False (\(c, _) -> isAsciiLower c || isAsciiUpper c) . T.uncons

command :: TikzEnv -> St -> Text -> Either Text St
command env st t
  | T.null t = pure st
  | Just rest <- T.stripPrefix "\\draw" t = pathCmd [("draw", Nothing)] rest
  | Just rest <- T.stripPrefix "\\filldraw" t = pathCmd [("draw", Nothing), ("fill", Nothing)] rest
  | Just rest <- T.stripPrefix "\\fill" t = pathCmd [("fill", Nothing)] rest
  | Just _ <- T.stripPrefix "\\shadedraw" t = Left "G08811: シェーディングは範囲外です"
  | Just _ <- T.stripPrefix "\\shade" t = Left "G08811: シェーディングは範囲外です"
  | Just rest <- T.stripPrefix "\\path" t = pathCmd [] rest
  | Just rest <- T.stripPrefix "\\useasboundingbox" t = pathCmd [("use as bounding box", Nothing)] rest
  | Just rest <- T.stripPrefix "\\node" t = pathCmd [] ("node" <> rest)
  | Just rest <- T.stripPrefix "\\coordinate" t = pathCmd [] ("coordinate" <> rest)
  | Just rest <- T.stripPrefix "\\matrix" t = matrixCmd env st rest
  | otherwise = Left ("G08811: TikZ の命令を知りません: " <> T.takeWhile (not . isSpace) t)
  where
    pathCmd defaults rest = do
      let (o, rest') = bracket (T.stripStart rest)
      (opts, styles) <- pathOpts env st (defaults <> parseKVs o)
      (st', segs, after) <- buildPath env st {stCtx = (stCtx st) {cStyles = styles}} opts rest'
      drawnPath <- paintPath env opts segs
      let st'' = st' {stCtx = stCtx st}
      if oUseBB opts
        then pure st'' {stBBox = Just (concatMap segPoints segs), stDrawn = reverse after <> stDrawn st''}
        else pure st'' {stDrawn = reverse after <> reverse drawnPath <> stDrawn st''}

-- | The options of a path: the scope's, every path's, its own.
pathOpts :: TikzEnv -> St -> [KV] -> Either Text (Opts, Map Text StyleDef)
pathOpts env st own = do
  let ctx = stCtx st
  (kvs, styles) <- expandKVs (cStyles ctx) (cKVs ctx <> [("every path", Nothing)] <> own)
  o <- foldM (applyKV env) (opts0 env) kvs
  traverse_ (undrawnKey "パス" beside . fst) kvs
  traverse_ (logTransform st) kvs
  pure (o, styles)

clipCommand :: TikzEnv -> St -> Text -> Either Text (St, [Seg])
clipCommand env st t = do
  let (cmdName, rest) = T.span (\c -> isAlpha c || c == '\\') t
      defaults = case cmdName of
        "\\draw" -> [("draw", Nothing)]
        "\\filldraw" -> [("draw", Nothing), ("fill", Nothing)]
        "\\fill" -> [("fill", Nothing)]
        _ -> []
      (o, rest') = bracket (T.stripStart rest)
  (opts, _) <- pathOpts env st (defaults <> parseKVs o)
  (st', segs, after) <- buildPath env st opts rest'
  drawnPath <- paintPath env opts segs
  pure (st' {stDrawn = reverse after <> reverse drawnPath <> stDrawn st'}, segs)

-- ------------------------------------------------------------------ painting

-- | The drawn things of a path: its decoration, its rounded corners, its double line and its tips.
paintPath :: TikzEnv -> Opts -> [Seg] -> Either Text [Drawn]
paintPath env opts segs0 = do
  segs1 <- if oDecorate opts then decorate (oDecoration opts) segs0 else pure segs0
  pre <- maybe (pure (const [])) preaction (oPre opts)
  let strokeC = case oDraw opts of
        CNone -> Nothing
        CCur -> Just (oColor opts)
        CCol c -> Just c
      fillC = case oFill opts of
        CNone -> Nothing
        CCur -> Just (oColor opts)
        CCol c -> Just c
      segs2 = maybe segs1 (`roundCorners` segs1) (oRounded opts)
      lw = oWidth opts
      inner = maybe 0 (const (oDoubleDist opts)) (oDouble opts)
      (lineSegs, tipDrawn) = case strokeC of
        Just c | not (oDecorate opts) -> tips c lw inner segs2
        _ -> (segs2, [])
      dash = (maybe [] (map (fromMaybe lw)) (oDash opts), oDashPhase opts)
      base w col dsh = Paint Nothing (Just col) w dsh (oFillA opts) (oDrawA opts) (oCap opts) (oJoin opts)
      fillPath = [DPath (Paint (Just c) Nothing lw ([], 0) (oFillA opts) 1 Nothing Nothing) segs2 | Just c <- [fillC]]
      strokesE = case strokeC of
        Nothing -> Right []
        Just c -> case oDouble opts of
          Nothing -> Right [DPath (base lw c dash) lineSegs]
          Just dc
            | inner <= 0 || lw <= 0 -> Left "G08816: 二重線の間隔と線幅は正の数で指定します"
            | [SMove start, SLine end] <- lineSegs,
              start == end ->
                Left "G08816: 二重線の始点と終点が一致しています"
            | not (null (fst dash)) -> Left ("G08812" <> ": 破線の二重線は範囲外です")
            | oDrawA opts < 1 -> Left ("G08812" <> ": 不透明度が 1 未満の二重線は範囲外です")
            | any (/= TikzCapButt) (oCap opts) -> Left ("G08812" <> ": 平らでない線端の二重線は範囲外です")
            | [SMove start, SLine end] <- lineSegs ->
                Right [DDoubleLine c dc lw inner start end]
            | otherwise -> Left ("G08812" <> ": 曲線や複数線分の二重線は範囲外です")
  strokes <- strokesE
  pure (if hasDrawn segs2 then pre (\w c -> DPath (base w c ([], 0)) lineSegs) <> fillPath <> strokes <> tipDrawn else [])
  where
    -- the line drawn under the path: only one that is drawn is read
    preaction kvs = do
      po <- foldM (applyKV env) (opts0 env) kvs
      case oDraw po of
        CCol c -> pure (\line -> [line (oWidth po) c])
        CCur -> pure (\line -> [line (oWidth po) (oColor po)])
        CNone -> Left ("G08812" <> ": preaction は draw を持つものだけを読みます")
    hasDrawn = any (\case SLine _ -> True; SCurve {} -> True; SClose -> True; _ -> False)
    tips c lw inner segs =
      let (starts, ends) = oTips opts
          shS = oShortenS opts
          shE = oShortenE opts
          start0 = case segs of
            SMove p : _ -> p
            _ -> (0, 0)
          -- the end of the path and its direction
          endInfo s = case lastDrawn s of
            Just (p0, sg) -> Just (endDir p0 sg)
            Nothing -> Nothing
          startInfo s = case firstDrawn s of
            Just (p0, sg) -> Just (startDir p0 sg)
            Nothing -> Nothing
          segsA = shortenEnd shE start0 (shortenStart shS start0 segs)
          (endShapes, endBack) = case (ends, endInfo segsA) of
            (_ : _, Just (e, u)) -> tipShapes lw inner e u ends
            _ -> ([], 0)
          (startShapes, startBack) = case (starts, startInfo segsA) of
            (_ : _, Just (e, u)) -> tipShapes lw inner e u starts
            _ -> ([], 0)
          startA = case segsA of
            SMove p : _ -> p
            _ -> start0
          segsB = shortenStart startBack startA (shortenEnd endBack startA segsA)
          draw = \case
            Filled ss -> DPath (Paint (Just c) Nothing lw ([], 0) (oDrawA opts) 1 Nothing Nothing) ss
            Stroked w ss -> DPath (Paint Nothing (Just c) w ([], 0) 1 (oDrawA opts) (Just TikzCapRound) (Just TikzJoinRound)) ss
       in (segsB, map draw (endShapes <> startShapes))
    pairs s = zip (scanl segEnd (0, 0) s) s
    lastDrawn s = case reverse [(p0, sg) | (p0, sg) <- pairs s, isDrawnSeg sg] of
      x : _ -> Just x
      [] -> Nothing
    firstDrawn s = case [(p0, sg) | (p0, sg) <- pairs s, isDrawnSeg sg] of
      x : _ -> Just x
      [] -> Nothing
    isDrawnSeg = \case SLine _ -> True; SCurve {} -> True; _ -> False
    endDir p0 = \case
      SLine p -> (p, norm (sub p p0))
      SCurve a b p ->
        let back
              | dist b p > 1e-6 = b
              | dist a p > 1e-6 = a
              | otherwise = p0
         in (p, norm (sub p (chordPoint p0 a b p back)))
      _ -> (p0, (1, 0))
    startDir p0 = \case
      SLine p -> (p0, norm (sub p0 p))
      SCurve a b p ->
        let fwd
              | dist a p0 > 1e-6 = a
              | dist b p0 > 1e-6 = b
              | otherwise = p
         in (p0, norm (sub p0 (chordPointStart p0 a b p fwd)))
      _ -> (p0, (1, 0))
    -- the point a tip's length back along a curve, for the direction of the tip (its chord)
    chordPoint p0 a b p fallback =
      let l = 3 + 4.5 * oWidth opts
          pts = [bezier p0 a b p (1 - fromIntegral k / 200) | k <- [1 .. 200 :: Int]]
       in case dropWhile (\q -> dist q p < l) pts of
            q : _ -> q
            [] -> fallback
    chordPointStart p0 a b p fallback =
      let l = 3 + 4.5 * oWidth opts
          pts = [bezier p0 a b p (fromIntegral k / 200) | k <- [1 .. 200 :: Int]]
       in case dropWhile (\q -> dist q p0 < l) pts of
            q : _ -> q
            [] -> fallback

-- | A path decorated: brace, zigzag or snake (each along the straight line from the first to the last point).
decorate :: [KV] -> [Seg] -> Either Text [Seg]
decorate kvs segs = do
  traverse_ known kvs
  name <- case [k | (k, Nothing) <- kvs, k `elem` names] <> [n | ("name", Just n) <- kvs] of
    k : _ -> pure k
    [] -> Left ("G08812" <> ": decoration の種類がありません（brace、zigzag、snake を読みます）")
  amp <- val "amplitude" 2.5
  aspect <- val "aspect" 0.5
  raise <- val "raise" 0
  segLen <- val "segment length" 10
  pure $ case pointsOf segs of
    p0 : more@(_ : _) | name == "brace" -> brace amp aspect raise p0 (last more)
    ps@(_ : _ : _) -> wave amp segLen (name == "snake") ps
    _ -> segs
  where
    names = ["brace", "zigzag", "snake"]
    known = \case
      (k, Nothing) | k `elem` "mirror" : names -> pure ()
      ("name", Just n) | n `elem` names -> pure ()
      (k, Just _) | k `elem` ["amplitude", "aspect", "raise", "segment length"] -> pure ()
      (k, v) -> Left ("G08812" <> ": decoration を知りません: " <> k <> maybe "" ("=" <>) v)
    val k d = maybe (pure d) (fmap fst . evalExpr Map.empty) (lookup k [(a, b) | (a, Just b) <- kvs])
    mirror = any ((== "mirror") . fst) kvs
    pointsOf = map snd . filter (\(_, s) -> isPt s) . map (\s -> (s, endOf s))
      where
        isPt _ = True
    endOf = \case
      SMove p -> p
      SLine p -> p
      SCurve _ _ p -> p
      SClose -> (0, 0)
    brace amp aspect raise p0 p1 =
      let u = norm (sub p1 p0)
          n0 = (negate (snd u), fst u)
          n = if mirror then scaleP (-1) n0 else n0
          l = dist p0 p1
          a = amp
          f (x, y) = add p0 (add (scaleP x u) (scaleP (y + raise) n))
          m = aspect * l
       in [ SMove (f (0, 0)),
            SCurve (f (0.15 * a, 0.3 * a)) (f (0.5 * a, 0.5 * a)) (f (a, 0.5 * a)),
            SLine (f (m - a, 0.5 * a)),
            SCurve (f (m - 0.5 * a, 0.5 * a)) (f (m - 0.15 * a, 0.7 * a)) (f (m, a)),
            SCurve (f (m + 0.15 * a, 0.7 * a)) (f (m + 0.5 * a, 0.5 * a)) (f (m + a, 0.5 * a)),
            SLine (f (l - a, 0.5 * a)),
            SCurve (f (l - 0.5 * a, 0.5 * a)) (f (l - 0.15 * a, 0.3 * a)) (f (l, 0))
          ]
    wave amp segLen smoothW = \case
      [] -> []
      ps@(p0 : _) ->
        let p1 = foldl (\_ q -> q) p0 ps
            u = norm (sub p1 p0)
            n = (negate (snd u), fst u)
            l = dist p0 p1
            k = max 1 (round (l / segLen) :: Int)
            sl = l / fromIntegral k
            f (x, y) = add p0 (add (scaleP x u) (scaleP y n))
            zig = [SLine (f ((fromIntegral i + 0.25) * sl, amp)) | i <- [0 .. k - 1]] `interleave` [SLine (f ((fromIntegral i + 0.75) * sl, negate amp)) | i <- [0 .. k - 1]]
            snake =
              concat
                [ [ SCurve (f (x0 + 0.1 * sl, amp)) (f (x0 + 0.4 * sl, amp)) (f (x0 + 0.5 * sl, 0)),
                    SCurve (f (x0 + 0.6 * sl, negate amp)) (f (x0 + 0.9 * sl, negate amp)) (f (x0 + sl, 0))
                  ]
                | i <- [0 .. k - 1],
                  let x0 = fromIntegral i * sl
                ]
         in SMove p0 : (if smoothW then snake else zig <> [SLine p1])
    interleave (a : as) (b : bs) = a : b : interleave as bs
    interleave as [] = as
    interleave [] bs = bs

-- ------------------------------------------------------------------ paths

-- | The frame of coordinates: the matrix, the unit vectors.
data Frame = Frame !M !P !P

frameOf :: St -> Opts -> Frame
frameOf st o =
  let ctx = stCtx st
   in Frame (mulM (cM ctx) (oM o)) (fromMaybe (cX ctx) (oX o)) (fromMaybe (cY ctx) (oY o))

data PS = PS
  { psCur :: !(Maybe P),
    psCurNode :: !(Maybe NodeGeom),
    psStart :: !(Maybe P),
    psSegs :: ![Seg],
    psPiece :: !(Maybe Piece),
    psAfter :: ![Drawn]
  }

data Kind = KLine | KHV | KVH | KToOp

-- | A path read: the state with its nodes, its segments, and the things drawn after it (nodes, edges).
buildPath :: TikzEnv -> St -> Opts -> Text -> Either Text (St, [Seg], [Drawn])
buildPath env st0 opts src = do
  (st, ps) <- go st0 (PS Nothing Nothing Nothing [] Nothing []) (T.stripStart src)
  pure (st, reverse (psSegs ps), reverse (psAfter ps))
  where
    frame = frameOf st0 opts
    Frame fm _ _ = frame
    go st ps t0 = case T.stripStart t0 of
      t
        | T.null t -> pure (st, ps)
        | Just ('[', _) <- T.uncons t -> Left ("G08812: TikZ のパスの途中の [" <> fst (bracket t) <> "] は使えません。命令の直後の [...] に書く")
        | Just rest <- T.stripPrefix "++" t -> do
            (c, rest') <- coordText (T.stripStart rest)
            d <- vecOf st frame c
            let p = add (fromMaybe (0, 0) (psCur ps)) d
            go st (moveTo ps p Nothing) rest'
        | Just rest <- T.stripPrefix "+" t,
          Just ('(', _) <- T.uncons (T.stripStart rest) -> do
            (c, rest') <- coordText (T.stripStart rest)
            d <- vecOf st frame c
            go st (moveTo ps (add (fromMaybe (0, 0) (psCur ps)) d) Nothing) rest'
        | Just ('(', _) <- T.uncons t -> do
            (c, rest) <- coordText t
            (p, g) <- coordAt env st frame c
            go st (moveTo ps p g) rest
        | Just rest <- T.stripPrefix "--" t,
          Just r1 <- T.stripPrefix "plot" (T.stripStart rest),
          startsOp r1 ->
            plotOp True st ps r1
        | Just rest <- T.stripPrefix "--" t -> lineOp st ps KLine opts rest
        | Just rest <- T.stripPrefix "-|" t -> lineOp st ps KHV opts rest
        | Just rest <- T.stripPrefix "|-" t -> lineOp st ps KVH opts rest
        | Just rest <- T.stripPrefix "to" t,
          startsOp rest -> do
            let (o, r1) = bracket (T.stripStart rest)
            topts <- subOpts "to " st o
            lineOp st ps KToOp topts r1
        | Just rest <- T.stripPrefix "edge" t,
          startsOp rest -> do
            let (o, r1) = bracket (T.stripStart rest)
            eopts <- subOpts "edge " st ("every edge," <> o)
            (st', edgePs) <- lineOp' st ps {psSegs = maybe [] (\p -> [SMove p]) (psCur ps), psAfter = []} KToOp eopts r1
            let segs = reverse (psSegs (fst' edgePs))
            drawnEdge <- paintPath env eopts segs
            go st' ps {psAfter = psAfter (fst' edgePs) <> reverse drawnEdge <> psAfter ps} (snd' edgePs)
        | Just rest <- T.stripPrefix ".." t -> do
            r2 <- maybe (Left "TikZ の .. の後に controls がありません") pure (T.stripPrefix "controls" (T.stripStart rest))
            (c1, r3) <- ctrl st ps (T.stripStart r2)
            let r4 = T.stripStart r3
            (c2, r6) <- case T.stripPrefix "and" r4 of
              Just r5 -> ctrl st ps (T.stripStart r5)
              Nothing -> pure (c1, r4)
            r7 <- maybe (Left "TikZ の controls の後に .. がありません") pure (T.stripPrefix ".." (T.stripStart r6))
            ((p, g), r8) <- target st ps (T.stripStart r7)
            let p0 = fromMaybe (0, 0) (psCur ps)
                s0 = maybe p0 (`borderToward` c1) (psCurNode ps)
                e = maybe p (`borderToward` c2) g
                ps1 = fixStart ps p0 s0
                s = SCurve c1 c2 e
            go st ps1 {psSegs = s : psSegs ps1, psCur = Just p, psCurNode = g, psPiece = Just (s0, [s])} r8
        | Just rest <- T.stripPrefix "cycle" t -> go st ps {psSegs = SClose : psSegs ps, psCur = psStart ps, psCurNode = Nothing} rest
        | Just rest <- T.stripPrefix "rectangle" t -> do
            ((p1, _), rest') <- target st ps (T.stripStart rest)
            let p0 = fromMaybe (0, 0) (psCur ps)
                inv = invM fm
                (x0, y0) = appM inv p0
                (x1, y1) = appM inv p1
                cs = map (appM fm) [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
                segs = case cs of
                  c0 : csRest -> SMove c0 : map SLine csRest <> [SClose]
                  [] -> []
            go st ps {psSegs = reverse segs <> psSegs ps, psCur = Just p1, psCurNode = Nothing, psPiece = Just (p0, drop 1 segs)} rest'
        | Just rest <- T.stripPrefix "circle" t -> do
            ((rx, ry), rest') <- radii st (T.stripStart rest)
            let c = fromMaybe (0, 0) (psCur ps)
            go st ps {psSegs = reverse (ellipseSegs c (linM fm) rx ry) <> psSegs ps} rest'
        | Just rest <- T.stripPrefix "ellipse" t -> do
            ((rx, ry), rest') <- radii st (T.stripStart rest)
            let c = fromMaybe (0, 0) (psCur ps)
            go st ps {psSegs = reverse (ellipseSegs c (linM fm) rx ry) <> psSegs ps} rest'
        | Just rest <- T.stripPrefix "arc" t -> do
            logRefused st " arc "
            ((a, b, rx, ry), rest') <- arcOf st (T.stripStart rest)
            let p0 = fromMaybe (0, 0) (psCur ps)
                c = sub p0 (linM fm (rx * cosD a, ry * sinD a))
                segs = arcSegs c (linM fm) rx ry a b
                end = add c (linM fm (rx * cosD b, ry * sinD b))
            go st ps {psSegs = reverse segs <> psSegs ps, psCur = Just end, psCurNode = Nothing, psPiece = Just (p0, segs)} rest'
        | Just rest <- T.stripPrefix "grid" t -> do
            logRefused st " grid "
            let (o, r1) = bracket (T.stripStart rest)
            gopts <- subOpts "grid " st o
            ((p1, _), rest') <- target st ps (T.stripStart r1)
            let (sx, sy) = fromMaybe ("1", "1") (oStep gopts)
            stepX <- lenOf sx
            stepY <- lenOf sy
            let inv = invM fm
                (x0, y0) = appM inv (fromMaybe (0, 0) (psCur ps))
                (x1, y1) = appM inv p1
                Frame _ xv yv = frame
                ux = fst xv
                uy = snd yv
                between a b s = takeWhile (<= max a b + 1e-6) [fromIntegral (ceiling (min a b / s - 1e-6) :: Integer) * s + s * fromIntegral k | k <- [0 :: Int ..]]
                sxl = stepX / ux * ux
                syl = stepY / uy * uy
                segs = concat [map (mapSeg (appM fm)) [SMove (x, min y0 y1), SLine (x, max y0 y1)] | x <- between x0 x1 sxl] <> concat [map (mapSeg (appM fm)) [SMove (min x0 x1, y), SLine (max x0 x1, y)] | y <- between y0 y1 syl]
            go st ps {psSegs = reverse segs <> psSegs ps, psCur = Just p1, psCurNode = Nothing} rest'
        | Just rest <- T.stripPrefix "plot" t -> plotOp False st ps rest
        | Just rest <- T.stripPrefix "node" t -> do
            (spec, rest') <- nodeSpec rest
            (st', drawn, ps') <- placeOnPath st ps spec
            go st' ps' {psAfter = reverse drawn <> psAfter ps'} rest'
        | Just rest <- T.stripPrefix "coordinate" t -> do
            (spec, rest') <- nodeSpec' True rest
            (st', drawn, ps') <- placeOnPath st ps spec
            go st' ps' {psAfter = reverse drawn <> psAfter ps'} rest'
        | otherwise -> Left ("TikZ のパスを読めません: " <> T.take 30 t)
    -- a plot starts a new piece at its first point, or after -- goes on from the current one
    plotOp joined st ps rest = do
      logRefused st " plot "
      let (o, r1) = bracket (T.stripStart rest)
      popts <- subOpts "plot " st o
      (runs, rest') <- plotPoints st popts (T.stripStart r1)
      let segsOf pts = case pts of
            [] -> []
            p : more
              | oSmooth popts || oSmooth opts -> smoothSegs (p : more)
              | otherwise -> SMove p : map SLine more
          firstPt = listToMaybe (concat runs)
          (ps1, segs) = case (concatMap segsOf runs, psCur ps) of
            (SMove p : more, Just p0) | joined -> (fixStart ps p0 (maybe p0 (`borderToward` p) (psCurNode ps)), SLine p : more)
            (all', _) -> (ps, all')
          lastPt = listToMaybe (reverse (concat runs)) `orElse` psCur ps
      go st ps1 {psSegs = reverse segs <> psSegs ps1, psCur = lastPt, psCurNode = Nothing, psStart = psStart ps `orElse` firstPt} rest'
    fst' (a, _) = a
    snd' (_, b) = b
    orElse a b = a <|> b
    startsOp rest = case T.uncons rest of
      Just (c, _) -> not (isAlpha c)
      Nothing -> True
    -- the options of a part of the path, which has no coordinate system of its own
    subOpts what = partOpts (undrawnKey what transformKeys)
    partOpts check st o = do
      (kvs, _) <- expandKVs (cStyles (stCtx st)) (parseKVs o)
      traverse_ (check . fst) kvs
      foldM (applyKV env) opts kvs
    lenOf x = (\(v, u) -> if u then v else v * cm) <$> evalExpr Map.empty x
    moveTo ps p g = ps {psSegs = SMove p : psSegs ps, psCur = Just p, psStart = Just p, psCurNode = g}
    -- a path from a node starts at its border: its last move replaced, or a new move
    fixStart ps p0 s0
      | dist p0 s0 < 1e-9 = ps
      | otherwise = case psSegs ps of
          SMove q : more | dist q p0 < 1e-9 -> ps {psSegs = SMove s0 : more}
          other -> ps {psSegs = SMove s0 : other}
    target st ps t = case T.stripPrefix "++" t of
      Just x -> do
        (c, rest) <- coordText (T.stripStart x)
        d <- vecOf st frame c
        pure ((add (fromMaybe (0, 0) (psCur ps)) d, Nothing), rest)
      Nothing -> case T.stripPrefix "+" t of
        Just x | Just ('(', _) <- T.uncons (T.stripStart x) -> do
          (c, rest) <- coordText (T.stripStart x)
          d <- vecOf st frame c
          pure ((add (fromMaybe (0, 0) (psCur ps)) d, Nothing), rest)
        _ -> do
          (c, rest) <- coordText t
          -- () is the point the piece starts at (a loop's target)
          p <-
            if T.null (T.strip c)
              then pure (fromMaybe (0, 0) (psCur ps), psCurNode ps)
              else coordAt env st frame c
          pure (p, rest)
    ctrl st ps t = do
      ((p, _), rest) <- target st ps t
      pure (p, rest)
    lineOp st ps kind kopts rest = do
      (st', (ps', rest')) <- lineOp' st ps kind kopts rest
      go st' ps' rest'
    lineOp' st ps kind kopts rest = do
      let r2 = T.stripStart rest
      -- nodes between the operation and its target sit on the new piece, midway unless they say where
      (pending, r3) <- nodesBefore r2
      case T.stripPrefix "cycle" r3 of
        Just r4 -> do
          let p0 = fromMaybe (0, 0) (psCur ps)
              p1 = fromMaybe p0 (psStart ps)
              ps1 = ps {psSegs = SClose : psSegs ps, psCur = psStart ps, psCurNode = Nothing, psPiece = Just (p0, [SLine p1])}
          (st', ps2) <- foldM (\(s, q) spec -> placeOnPathMid s q spec) (st, ps1) pending
          pure (st', (ps2, r4))
        Nothing -> do
          (tgt, r4) <- target st ps r3
          let ps1 = connect ps kind kopts tgt
          (st', ps2) <- foldM (\(s, q) spec -> placeOnPathMid s q spec) (st, ps1) pending
          pure (st', (ps2, r4))
    nodesBefore t = case T.stripPrefix "node" t of
      Just rest -> do
        (spec, rest') <- nodeSpec rest
        (more, rest'') <- nodesBefore (T.stripStart rest')
        pure (spec : more, rest'')
      Nothing -> pure ([], t)
    placeOnPathMid st ps spec = do
      let spec' = spec {nsMid = True}
      (st', drawn, ps') <- placeOnPath st ps spec'
      pure (st', ps' {psAfter = reverse drawn <> psAfter ps'})
    connect ps kind kopts (p1, gB) =
      let p0 = fromMaybe (0, 0) (psCur ps)
          gA = psCurNode ps
          shiftL = oShiftLeft kopts
          off = let (ux, uy) = norm (sub p1 p0) in scaleP shiftL (negate uy, ux)
          straight
            | shiftL /= 0 =
                let q0 = add p0 off
                    q1 = add p1 off
                 in (maybe q0 (\g -> exitAlong g q0 q1) gA, [SLine (maybe q1 (\g -> exitAlong g q1 q0) gB)])
            | otherwise =
                let s = maybe p0 (`borderToward` p1) gA
                    e = maybe p1 (`borderToward` p0) gB
                 in (s, [SLine e])
          (s0, segs) = case kind of
            KLine -> straight
            KHV ->
              let k = (fst p1, snd p0)
               in (maybe p0 (`borderToward` k) gA, [SLine k, SLine (maybe p1 (`borderToward` k) gB)])
            KVH ->
              let k = (fst p0, snd p1)
               in (maybe p0 (`borderToward` k) gA, [SLine k, SLine (maybe p1 (`borderToward` k) gB)])
            KToOp
              | isNothing (oBend kopts) && isNothing (oIn kopts) && isNothing (oOut kopts) -> straight
              | otherwise ->
                  let base = angleOf p0 p1
                      bend = fromMaybe 0 (oBend kopts)
                      outA = fromMaybe (base + bend) (oOut kopts)
                      inA = fromMaybe (base + 180 - bend) (oIn kopts)
                      s = maybe p0 (`borderAngle` outA) gA
                      e = maybe p1 (`borderAngle` inA) gB
                      d = maybe id min (oMaxDist kopts) (max (oMinDist kopts) (dist s e * 0.3915 * oLooseness kopts))
                      c1 = add s (scaleP d (dirOf outA))
                      c2 = add e (scaleP d (dirOf inA))
                   in (add s off, [SCurve (add c1 off) (add c2 off) (add e off)])
          ps1 = fixStart ps p0 s0
       in ps1 {psSegs = reverse segs <> psSegs ps1, psCur = Just p1, psCurNode = gB, psPiece = Just (s0, segs)}
    radii st t = case T.uncons t of
      Just ('(', _) -> do
        (ct, rest) <- coordText t
        case T.splitOn " and " ct of
          [a, b] -> (,rest) <$> ((,) <$> radius a <*> radius b)
          _ -> (\x -> ((x, x), rest)) <$> radius ct
      Just ('[', _) -> do
        let (o, rest) = bracket t
        copts <- subOpts "circle と ellipse " st o
        rs <- radiiOf copts
        pure (rs, rest)
      _ -> (,t) <$> radiiOf opts
    radiiOf o = case (oXRadius o, oYRadius o) of
      (Just a, Just b) -> (,) <$> radius a <*> radius b
      _ -> Left "TikZ の circle、ellipse に radius がありません"
    radius x = do
      (v, u) <- evalExpr Map.empty x
      unless u (logRefused st0 "単位の無い半径")
      let Frame _ xv _ = frame
      pure (if u then v else v * sqrtD (fst xv * fst xv + snd xv * snd xv))
    arcOf st t = case T.uncons t of
      Just ('(', _) -> do
        (ct, rest) <- coordText t
        case T.splitOn ":" ct of
          [a, b, rad] -> do
            a' <- evalNumber Map.empty a
            b' <- evalNumber Map.empty b
            (rx, ry) <- case T.splitOn " and " rad of
              [x, y] -> (,) <$> radius x <*> radius y
              _ -> (\x -> (x, x)) <$> radius rad
            pure ((a', b', rx, ry), rest)
          _ -> Left "TikZ の arc は (始めの角:終わりの角:半径) と書きます"
      _ -> do
        let (o, rest) = bracket t
        aopts <- partOpts (const (pure ())) st o
        let pick f = maybe (Left "TikZ の arc の start angle、end angle、radius が足りません") (evalNumber Map.empty) (f aopts)
        a <- pick oStartAngle
        b <- case (oEndAngle aopts, oDeltaAngle aopts) of
          (Just e, _) -> evalNumber Map.empty e
          (Nothing, Just dlt) -> (a +) <$> evalNumber Map.empty dlt
          _ -> Left "TikZ の arc に end angle も delta angle もありません"
        (rx, ry) <- radiiOf aopts
        pure ((a, b, rx, ry), rest)
    -- the runs of a plot: broken where a value is not a number
    plotPoints st popts t = case T.stripPrefix "coordinates" t of
      Just rest -> do
        (list, rest') <- braced (T.stripStart rest)
        pts <- coordsIn st list
        pure ([pts], rest')
      Nothing -> do
        (ct, rest) <- coordText t
        let o = popts
        xs <- case oSamplesAt o of
          Just list -> expandList list >>= traverse (evalNumber Map.empty)
          Nothing -> do
            (a, b) <- maybe (pure ("-5", "5")) pure (oDomain o)
            av <- evalNumber Map.empty a
            bv <- evalNumber Map.empty b
            let n = max 2 (oSamples o)
            pure [av + (bv - av) * fromIntegral k / fromIntegral (n - 1) | k <- [0 .. n - 1]]
        pts <- traverse (\x -> coordWithVars env st frame (Map.fromList [(oVariable o, x)]) ct) xs
        let runs = splitRuns pts
        pure (runs, rest)
    splitRuns ps = filter (not . null) (go' ps)
      where
        go' xs = case break bad xs of
          (a, []) -> [a]
          (a, _ : more) -> a : go' more
        bad (x, y) = isNaN x || isNaN y || isInfinite x || isInfinite y
    coordsIn st list = case T.uncons (T.stripStart list) of
      Nothing -> pure []
      Just _ -> do
        (ct, rest) <- coordText (T.stripStart list)
        (p, _) <- coordAt env st frame ct
        (p :) <$> coordsIn st rest
    -- a node on the path: at its point, or on the last piece at its pos
    placeOnPath st ps spec = do
      let base = nodeBase env opts
      (st', drawn) <- placeNode env st frame base spec (psCur ps) (psPiece ps)
      pure (st', drawn, ps)

-- ------------------------------------------------------------------ nodes

data NodeSpec = NodeSpec
  { nsOpts :: ![KV],
    nsName :: !(Maybe Text),
    nsAt :: !(Maybe Text),
    nsText :: !Text,
    nsCoordinate :: !Bool,
    nsMid :: !Bool
  }

nodeSpec :: Text -> Either Text (NodeSpec, Text)
nodeSpec = nodeSpec' False

-- | The parts of a node after the word node: options, name, at, text, in any order up to the text.
nodeSpec' :: Bool -> Text -> Either Text (NodeSpec, Text)
nodeSpec' isCoord = go (NodeSpec [] Nothing Nothing "" isCoord False) . T.stripStart
  where
    go spec t = case T.uncons t of
      Just ('[', _) -> let (o, rest) = bracket t in go spec {nsOpts = nsOpts spec <> parseKVs o} (T.stripStart rest)
      Just ('(', _) -> do
        (n, rest) <- coordText t
        go spec {nsName = Just (T.strip n)} (T.stripStart rest)
      Just ('{', _) | not isCoord -> do
        (txt, rest) <- braced t
        pure (spec {nsText = txt}, rest)
      _
        | Just rest <- T.stripPrefix "at" t,
          startsCoord rest -> do
            (c, rest') <- coordText (T.stripStart rest)
            go spec {nsAt = Just c} (T.stripStart rest')
        | isCoord -> pure (spec, t)
        | otherwise -> Left ("TikZ のノードに {文字} がありません: " <> T.take 20 t)
    startsCoord rest = case T.uncons (T.stripStart rest) of
      Just ('(', _) -> True
      _ -> False

{- | A node placed: its geometry registered under its name, and what it
draws (its shape, its text, its labels).
-}
placeNode :: TikzEnv -> St -> Frame -> Opts -> NodeSpec -> Maybe P -> Maybe Piece -> Either Text (St, [Drawn])
placeNode env st frame base spec cur piece = do
  let ctx = stCtx st
  (kvs, _) <- expandKVs (cStyles ctx) ([("every node", Nothing) | not (nsCoordinate spec)] <> [("coordinate", Nothing) | nsCoordinate spec] <> nsOpts spec)
  o <- foldM (applyKV env) base kvs
  traverse_ (undrawnKey "ノード" pathOnly . fst) kvs
  traverse_ (logTransform st) [kv | kv@("shift", _) <- kvs]
  atP <- traverse (fmap fst . coordAt env st frame) (nsAt spec)
  let fs = teFontSize env
      isMath = oMatrixOf o == Just True
      label
        | nsCoordinate spec = LabelText [] []
        | isMath = formulaLabel (oFontScale o) (nsText spec)
        | otherwise = readLabel (oFontScale o) (oFontStyle o) (nsText spec)
      NodeText nb runs over = nodeText env o label
  unless (isBlankLabel label) (traverse_ (labelTransform "字のあるノード" ["shift", "xshift", "yshift", "rotate", "scale"] . fst) kvs)
  let shapeOf = if nsCoordinate spec then ShCoordinate else oShape o
      geom0 = nodeGeometry fs o shapeOf nb
      onPiece = case (piece, oPos o, nsMid spec) of
        (Just pc, Just t, _) -> Just (pc, t)
        (Just pc, Nothing, True) -> Just (pc, 0.5)
        _ -> Nothing
      p0 = case (atP, onPiece) of
        (Just p, _) -> p
        (Nothing, Just (pc, t)) -> along pc t
        _ -> fromMaybe (0, 0) cur
      tangent = uncurry tangentAt <$> onPiece
      autoAnchor = case tangent of
        Just (dx, dy)
          | oAuto o && isNothing (oAnchor o) && isNothing (oPlace o) ->
              let nrm = if oSwap o then (dy, negate dx) else (negate dy, dx)
               in Just (compassAnchor (angleOf (0, 0) nrm + 180))
        _ -> Nothing
      -- the transformations of the node itself, about its anchor, after the turn of the path (sloped)
      own = case tangent of
        Just (dx, dy) | oSloped o -> let a = atan2D dy dx * 180 / piD in mulM (rotateM (if a > 90 then a - 180 else if a < -90 then a + 180 else a)) (oM o)
        _ -> oM o
  (anchorName, p) <- case oPlace o of
    Nothing -> pure (fromMaybe (fromMaybe "center" autoAnchor) (oAnchor o), p0)
    Just (dir, dval, Nothing) -> do
      d <- maybe (pure 0) dimOf dval
      pure (oppositeOf dir, add p0 (scaleP d (dirVec dir)))
    Just (dir, dval, Just of') -> do
      (q, g) <- coordAt env st frame of'
      (dv, dh) <- case dval of
        Nothing -> pure (oNodeDist o)
        Just dv' -> case T.splitOn " and " dv' of
          [a, b] -> (,) <$> dimOf a <*> dimOf b
          _ -> (\x -> (x, x)) <$> dimOf dv'
      let (ux, uy) = dirVec dir
          offset = (ux * dh, uy * dv)
          from = case g of
            Just gg | not (oOnGrid o) -> fromMaybe q (anchorPoint (fs * 0.43) gg (anchorOfDir dir))
            _ -> q
      pure (if oOnGrid o then "center" else oppositeOf dir, add from offset)
  off0 <- maybe (Left ("TikZ のアンカーを知りません: " <> anchorName)) pure (anchorPoint (fs * 0.43) geom0 anchorName)
  let c = placedAt own p off0
      placed = moveGeom c geom0
      g = moveGeom c (scaleGeom own geom0)
      named = maybe id (`Map.insert` g) (nodeName kvs spec)
      st1 = noteUnread (nsText spec) label st {stNodes = named (stNodes st), stOverfull = reverse over <> stOverfull st}
      ownM = about c own
      shape = [d | shapeOf /= ShCoordinate, d <- nodePaths o ownM (shrink (outerSep o) placed)]
      textBL = (fst c - nbWidth nb / 2, ngBase placed)
      textM = mulM ownM (translateM textBL)
      text = [DText textM nb (if isMath then "math" else "node") (textColor o) (textOpacity o) runs | not (null runs)]
  (stL, labels) <- foldM (besides "every label" (oLabelDist o) g) (st1, []) (oLabels o)
  (st2, pins) <- foldM (pin o g) (stL, []) (oPins o)
  (st3, initial) <- case oInitial o of
    Nothing -> pure (st2, [])
    Just (angle, txt, d) -> do
      let tipAt = borderAngle g angle
          tailAt = add tipAt (scaleP d (dirOf angle))
      ao <- foldM (applyKV env) (nodeBase env o) [("draw", Nothing), ("->", Nothing)]
      arrow <- paintPath env ao [SMove tailAt, SLine tipAt]
      let tspec = NodeSpec [("anchor", Just (compassAnchor (angle + 180)))] Nothing Nothing txt False False
      (s', d') <- placeNode env st2 (Frame idM (cm, 0) (0, cm)) base tspec (Just tailAt) Nothing
      pure (s', arrow <> d')
  pure (st3, shape <> text <> labels <> pins <> initial)
  where
    dimOf x = (\(v, u) -> if u then v else v * cm) <$> evalExpr Map.empty (unbrace x)
    besides style far g (s, acc) spec0 = do
      (angle, lo, txt) <- labelSpec spec0
      let at = add (borderAngle g angle) (scaleP far (dirOf angle))
          lspec = NodeSpec ([(style, Nothing), ("anchor", Just (compassAnchor (angle + 180)))] <> lo) Nothing Nothing txt False False
      (s', d) <- placeNode env s (Frame idM (cm, 0) (0, cm)) base lspec (Just at) Nothing
      pure (s', acc <> d)
    -- a label at the distance of a pin, and the line from the node to it
    pin o g (s, acc) spec0 = do
      (angle, _, _) <- labelSpec spec0
      (kvs, _) <- expandKVs (cStyles (stCtx s)) ([("draw", Nothing), ("every pin edge", Nothing)] <> oPinEdge o)
      eo <- foldM (applyKV env) (opts0 env) kvs
      traverse_ (undrawnKey "pin edge " ["bend left", "bend right", "in", "out", "looseness"] . fst) kvs
      let from = borderAngle g angle
      line <- paintPath env eo [SMove from, SLine (add from (scaleP (oPinDist o) (dirOf angle)))]
      besides "every pin" (oPinDist o) g (s, acc <> line) spec0
    labelSpec spec0 = do
      let (lo, rest) = bracket (T.strip spec0)
          (posT, txt) = case topBreak ':' rest of
            Just (a, b) -> (T.strip a, T.strip b)
            Nothing -> ("above", T.strip rest)
      angle <- case lookup posT labelAngles of
        Just a -> pure a
        Nothing -> either (const (Left ("G08812" <> ": label と pin の位置を読めません: " <> posT))) pure (evalNumber Map.empty posT)
      pure (angle, parseKVs lo, unbrace txt)
    labelAngles =
      [ (name, 45 * fromIntegral k)
      | (k, ns) <- zip [0 :: Int ..] [["right", "east"], ["above right", "north east"], ["above", "north"], ["above left", "north west"], ["left", "west"], ["below left", "south west"], ["below", "south"], ["below right", "south east"]],
        name <- ns
      ]
    oppositeOf = \case
      "above" -> "south"
      "below" -> "north"
      "left" -> "east"
      "right" -> "west"
      "above left" -> "south east"
      "above right" -> "south west"
      "below left" -> "north east"
      "below right" -> "north west"
      _ -> "center"
    anchorOfDir = \case
      "above" -> "north"
      "below" -> "south"
      "left" -> "west"
      "right" -> "east"
      "above left" -> "north west"
      "above right" -> "north east"
      "below left" -> "south west"
      "below right" -> "south east"
      _ -> "center"
    dirVec = \case
      "above" -> (0, 1)
      "below" -> (0, -1)
      "left" -> (-1, 0)
      "right" -> (1, 0)
      "above left" -> (-1, 1)
      "above right" -> (1, 1)
      "below left" -> (-1, -1)
      "below right" -> (1, -1)
      _ -> (0, 0)

{- | The background path of a node, under its transformation. A node
neither drawn nor filled still makes it, which counts in the picture's
bounding box (pgf's \\pgfnode). A double border is the line as wide as
both and the gap, and the gap drawn over it in its colour.
-}
nodePaths :: Opts -> M -> NodeGeom -> [Drawn]
nodePaths o m geom =
  DPath (Paint (inkOf (oFill o)) stroke strokeW dash (oFillA o) (oDrawA o) (oCap o) (oJoin o)) path
    : [DPath (Paint Nothing (Just gap) (oDoubleDist o) ([], 0) 1 (oDrawA o) Nothing Nothing) path | isJust stroke, Just gap <- [oDouble o]]
  where
    path = map (mapSeg (appM m)) (maybe id roundCorners (oRounded o) (shapeSegs geom))
    stroke = inkOf (oDraw o)
    dash = (maybe [] (map (fromMaybe (oWidth o))) (oDash o), oDashPhase o)
    strokeW = maybe (oWidth o) (const (2 * oWidth o + oDoubleDist o)) (oDouble o)
    inkOf = \case
      CNone -> Nothing
      CCur -> Just (oColor o)
      CCol c -> Just c

-- | The keys of the shape and the size of a node, which a matrix does not take: they are those of its cells, in @nodes=@.
nodeSize :: [Text]
nodeSize = ["shape", "circle", "ellipse", "diamond", "coordinate", "regular polygon", "regular polygon sides", "asymmetrical rectangle", "minimum size", "minimum width", "minimum height", "outer sep"]

-- | The error of a key that would change nothing of what it is written on.
undrawnKey :: Text -> [Text] -> Text -> Either Text ()
undrawnKey what keys k
  | k `elem` keys = Left ("G08812: " <> what <> "に " <> k <> " は使えません")
  | otherwise = pure ()

-- | The keys of a path that the border of a node does not take.
pathOnly :: [Text]
pathOnly = ["preaction", "decorate", "clip", "use as bounding box"]

-- | The keys that put a node, or something beside it, in a place, which only a node takes.
beside :: [Text]
beside = ["label", "pin", "initial by arrow", "initial text", "initial distance", "initial where", "above", "below", "left", "right", "above left", "above right", "below left", "below right"]

-- | The error of a transformation that is not among those that a node takes.
labelTransform :: Text -> [Text] -> Text -> Either Text ()
labelTransform what taken k
  | isTransformKey k && k `notElem` taken = Left ("G08812: " <> what <> "に " <> k <> " は使えません。" <> T.intercalate "、" taken <> " のどれかで書く")
  | otherwise = pure ()

-- | The name of a node: in parentheses, or its last @name=@.
nodeName :: [KV] -> NodeSpec -> Maybe Text
nodeName kvs spec = nsName spec <|> listToMaybe [unbrace n | ("name", Just n) <- reverse kvs]

-- | The label of a node with the commands that are not read, kept for the errors of its statement.
noteUnread :: Text -> LabelText -> St -> St
noteUnread written label st
  | null (ltUnread label) = st
  | otherwise = st {stUnread = (written, ltUnread label) : stUnread st}

-- | The colour and the opacity of the type of a node.
textColor :: Opts -> Color
textColor o = fromMaybe (oColor o) (oTextColor o)

textOpacity :: Opts -> Double
textOpacity o = fromMaybe (oFillA o) (oTextA o)

-- | The text of a node: its box, its lines that have type, from the start of the first line on its baseline, and by how much lines are longer than its @text width@.
data NodeText = NodeText
  { nodeBox :: !NodeBox,
    _nodeLines :: ![(P, [LabelRun])],
    _nodeOverfull :: ![Double]
  }

{- | The text of a node set by its @align@, @font=@ and @text width@. The
lines use a base pitch of 1.2 times the size of @font=@, widened for
the adjacent line metrics (root ADR 0820). With @text width@ (root ADR
0805) the box is as wide as that, whatever is in it, and a line of the
source is a paragraph broken in it; a line that is too long starts where
the box does.
-}
nodeText :: TikzEnv -> Opts -> LabelText -> NodeText
nodeText env o label = case (oTextWidth o, ltLines label) of
  (_, []) -> NodeText (NodeBox 0 0 0 0) [] []
  (Nothing, [(_, runs)]) -> let line = lineOf runs in NodeText (boxOf line) [((0, 0), runs) | not (null (txRuns line))] []
  (Nothing, rows) ->
    let set = [(gap, lineOf runs) | (gap, runs) <- rows]
     in stacked (maximum (map (txWidth . snd) set)) set
  (Just w, rows) -> stacked w [row | (gap, runs) <- rows, row <- zip (gap : repeat 0) (broken w (trimLine runs))]
  where
    lineOf runs = case trimLine runs of
      [] -> blank
      line -> let NodeBox w h d top = teNode env line in TextLine w h d top line
    blank = TextLine 0 0 0 0 []
    broken w = \case
      [] -> [blank]
      line -> teLines env w (if T.null (oAlign o) then "left" else oAlign o) line
    boxOf line = NodeBox (txWidth line) (txHeight line) (txDepth line) (txTop line)
    em = oFontScale o * teFontSize env
    pitch = 1.2 * oFontScale o * teFontSize env
    separation upper lower
      | required - pitch > 1e-5 = required
      | otherwise = pitch
      where
        required = txDepth upper + txTop lower + 0.07 * em
    stacked width rows =
      let ls = map snd rows
          downs = case rows of
            [] -> []
            (firstGap, _) : rest ->
              scanl (\y (upper, (gap, lower)) -> y + separation upper lower + gap) firstGap (zip ls rest)
          align
            | T.null (oAlign o) && isJust (oTextWidth o) = ["left"]
            | otherwise = T.words (oAlign o)
          start line
            -- without text width, each line of justify is the last of its paragraph
            | "left" `elem` align || "justify" `elem` align = 0
            | "right" `elem` align = max 0 (width - txWidth line)
            | otherwise = max 0 ((width - txWidth line) / 2)
       in NodeText
            ( NodeBox
                width
                (maximum (zipWith (\l y -> txHeight l - y) ls downs))
                (maximum (zipWith (\l y -> txDepth l + y) ls downs))
                (maximum (zipWith (\l y -> txTop l - y) ls downs))
            )
            [((start l, negate y), txRuns l) | (l, y) <- zip ls downs, not (null (txRuns l))]
            -- half an sp and more, the least that a rounding of the width does not make
            [over | l <- ls, let over = txWidth l - width, over > 1e-5]

-- | The linear part of a matrix.
linearOf :: M -> M
linearOf (M a b c d _ _) = M a b c d 0 0

-- | The turn and the scaling of a matrix, about a point.
about :: P -> M -> M
about c m = mulM (translateM c) (mulM (linearOf m) (translateM (scaleP (-1) c)))

-- | Where the centre of a node comes to be: its own transformations are about its anchor, which is at the point.
placedAt :: M -> P -> P -> P
placedAt own@(M _ _ _ _ e f) p anchor = add (sub p (linM own anchor)) (e, f)

-- | The geometry of a scaled node; its turn is not in it, and lines meet it as if it were upright.
scaleGeom :: M -> NodeGeom -> NodeGeom
scaleGeom (M a b c d _ _) g
  | abs (sx - 1) < 1e-9 && abs (sy - 1) < 1e-9 = g
  | otherwise = g {ngL = sx * ngL g, ngR = sx * ngR g, ngT = sy * ngT g, ngB = sy * ngB g, ngBase = sy * ngBase g}
  where
    (sx, sy) = (dist (a, b) (0, 0), dist (c, d) (0, 0))

-- | The geometry of a node's shape around its text, centred at the origin.
nodeGeometry :: Double -> Opts -> Shape -> NodeBox -> NodeGeom
nodeGeometry fs o shape nb =
  let w = nbWidth nb
      empty = w == 0 && nbHeight nb == 0 && nbDepth nb == 0
      -- an empty node has no text, so no height either (TikZ's empty box)
      h = if empty then 0 else nbHeight nb
      d = if empty then 0 else nbDepth nb
      isx = fromMaybe (fs / 3) (oInnerX o)
      isy = fromMaybe (fs / 3) (oInnerY o)
      out = outerSep o
      axis = 0.25 * fs
   in case shape of
        ShCoordinate -> NodeGeom (0, 0) 0 0 0 0 ShCoordinate 0
        _ | empty && oMinW o == 0 && oMinH o == 0 && shape == ShRect && isJust (oInnerX o) && oInnerX o == Just 0 -> NodeGeom (0, 0) 0 0 0 0 ShCoordinate 0
        ShRect
          | oAsym o ->
              let hw = max (w / 2 + isx) (oMinW o / 2) + out
                  t = max (h + isy - axis) (oMinH o / 2) + out
                  b = max (d + isy + axis) (oMinH o / 2) + out
               in NodeGeom (0, 0) hw hw t b ShRect (negate axis)
          | otherwise ->
              let hw = max (w / 2 + isx) (oMinW o / 2) + out
                  hh = max ((h + d) / 2 + isy) (oMinH o / 2) + out
               in NodeGeom (0, 0) hw hw hh hh ShRect (negate ((h - d) / 2))
        ShCircle ->
          let rr = max (sqrtD ((w / 2 + isx) ^ (2 :: Int) + ((h + d) / 2 + isy) ^ (2 :: Int))) (max (oMinW o) (oMinH o) / 2) + out
           in NodeGeom (0, 0) rr rr rr rr ShCircle (negate ((h - d) / 2))
        ShEllipse ->
          let rx = max ((w / 2 + isx) * sqrtD 2) (oMinW o / 2) + out
              ry = max (((h + d) / 2 + isy) * sqrtD 2) (oMinH o / 2) + out
           in NodeGeom (0, 0) rx rx ry ry ShEllipse (negate ((h - d) / 2))
        ShDiamond ->
          let s = max ((w / 2 + isx) + ((h + d) / 2 + isy)) (max (oMinW o) (oMinH o) / 2) + out
           in NodeGeom (0, 0) s s s s ShDiamond (negate ((h - d) / 2))
        ShPolygon n ->
          let rr = max (sqrtD ((w / 2 + isx) ^ (2 :: Int) + ((h + d) / 2 + isy) ^ (2 :: Int)) / cosD (180 / fromIntegral n)) (max (oMinW o) (oMinH o) / 2) + out
           in NodeGeom (0, 0) rr rr rr rr (ShPolygon n) (negate ((h - d) / 2))

moveGeom :: P -> NodeGeom -> NodeGeom
moveGeom c g = g {ngC = add c (ngC g), ngBase = snd c + ngBase g}

-- | A node's outer sep: as set, else half its line width (pgf's @.5\\pgflinewidth@).
outerSep :: Opts -> Double
outerSep o = if oOuter o < 0 then 0.5 * oWidth o else oOuter o

shrink :: Double -> NodeGeom -> NodeGeom
shrink d g = g {ngL = ngL g - d, ngR = ngR g - d, ngT = ngT g - d, ngB = ngB g - d}

-- ------------------------------------------------------------------ matrices

{- | @\\matrix[matrix of (math) nodes] (name) at (p) {a & b \\\\ c & d \\\\};@:
cells named name-row-column, columns centred, rows on their baselines.
-}
matrixCmd :: TikzEnv -> St -> Text -> Either Text St
matrixCmd env st rest0 = do
  (spec0, after) <- nodeSpec rest0
  let ctx = stCtx st
  (kvs, styles) <- expandKVs (cStyles ctx) (cKVs ctx <> [("every matrix", Nothing)] <> nsOpts spec0)
  o <- foldM (applyKV env) (opts0 env) kvs
  traverse_ (labelTransform "\\matrix " ["shift", "xshift", "yshift"] . fst) kvs
  (own, _) <- expandKVs (cStyles ctx) (("every matrix", Nothing) : nsOpts spec0)
  traverse_ (undrawnKey "\\matrix " (pathOnly <> beside <> nodeSize) . fst) own
  isMath <- maybe (Left "TikZ の \\matrix は matrix of nodes か matrix of math nodes で書きます") pure (oMatrixOf o)
  let frame = frameOf st (opts0 env)
      name = fromMaybe "matrix" (nodeName kvs spec0)
      rows = matrixCells (nsText spec0)
      fs = teFontSize env
      cellBase = (nodeBase env o) {oAnchor = Nothing}
  cells <-
    traverse
      ( \(i, row) ->
          traverse
            ( \(j, cell) -> do
                spec <- cellSpec cell
                let content = nsText spec
                if T.null (T.strip content) && null (nsOpts spec) && isNothing (nsName spec)
                  then pure Nothing
                  else do
                    (ckvs, _) <- expandKVs styles ([("every node", Nothing)] <> oNodes o <> nsOpts spec)
                    co <- foldM (applyKV env) cellBase ckvs
                    traverse_ (undrawnKey "行列のセル" (pathOnly <> beside) . fst) ckvs
                    -- the row stands on the baselines of its cells
                    unless
                      (fromMaybe "base" (oAnchor co) `elem` ["base", "base west", "base east"])
                      (Left ("G08812: 行列のセルに anchor=" <> fromMaybe "" (oAnchor co) <> " は使えません。base、base west、base east のどれかで書く"))
                    let text = if isMath then formulaLabel (oFontScale co) content else readLabel (oFontScale co) (oFontStyle co) (T.strip content)
                        NodeText nb runs over = nodeText env co text
                        g0 = nodeGeometry fs co (oShape co) nb
                        -- the cells of a column line up at their anchors, and a cell without one stands on its baseline
                        anchor = fromMaybe (0, ngBase g0) (anchorPoint (fs * 0.43) g0 (fromMaybe "base" (oAnchor co)))
                        g = moveGeom (placedAt (oM co) (0, snd anchor) anchor) g0
                    unless (null runs) (traverse_ (labelTransform "字のあるセル" ["shift", "xshift", "yshift", "rotate", "scale"] . fst) ckvs)
                    pure (Just (Cell i j (nodeName ckvs spec) co nb runs g (ngBase g0) (T.strip content, text) over))
            )
            (zip [1 :: Int ..] row)
      )
      (zip [1 :: Int ..] rows)
  let flat = concatMap catMaybes cells
      nCols = maximum (1 : map length rows)
      -- the cells line up by their pictures' bounding boxes: their background paths, without the outer sep
      corners cell =
        let (NodeGeom (x, y) l r t b _ _, sep) = (clGeom cell, outerSep (clOpts cell))
         in [appM (turnOf cell (clGeom cell)) (px, py) | px <- [x - (l - sep), x + (r - sep)], py <- [y - (b - sep), y + (t - sep)]]
      colL j = maximum (0 : [negate (minimum (map fst (corners cell))) | cell <- flat, clCol cell == j])
      colR j = maximum (0 : [maximum (map fst (corners cell)) | cell <- flat, clCol cell == j])
      rowT i = maximum (0 : [maximum (map snd (corners cell)) - clBase cell | cell <- flat, clRow cell == i])
      rowB i = maximum (0 : [clBase cell - minimum (map snd (corners cell)) | cell <- flat, clRow cell == i])
      xs = scanl (\x j -> x + colR (j - 1) + oColSep o + colL j) 0 [2 .. nCols]
      ys = scanl (\y i -> y - rowB (i - 1) - oRowSep o - rowT i) 0 [2 .. length rows]
      minX = negate (colL 1)
      maxX = last xs + colR nCols
      maxY = rowT 1
      minY = last ys - rowB (length rows)
      centre = ((minX + maxX) / 2, (minY + maxY) / 2)
  traverse_ (logTransform st) [kv | kv@("shift", _) <- kvs]
  at <- traverse (fmap fst . coordAt env st frame) (nsAt spec0)
  let p = fromMaybe (0, 0) at
      -- the matrix's anchor (centre unless it says) at its point
      mgeom0 = NodeGeom centre ((maxX - minX) / 2) ((maxX - minX) / 2) ((maxY - minY) / 2) ((maxY - minY) / 2) ShRect 0
      padX = fromMaybe 0 (oInnerX o)
      padY = fromMaybe 0 (oInnerY o)
      anchorOff = fromMaybe centre (anchorPoint (fs * 0.43) mgeom0 {ngL = ngL mgeom0 + padX, ngR = ngR mgeom0 + padX, ngT = ngT mgeom0 + padY, ngB = ngB mgeom0 + padY} (fromMaybe "center" (oAnchor o)))
      shift = add (sub p anchorOff) (let M _ _ _ _ e f = oM o in (e, f))
      placed =
        [ (cell, moveGeom (add shift (xs !! (clCol cell - 1), ys !! (clRow cell - 1))) (g {ngC = sub (ngC g) (0, clBase cell), ngBase = ngBase g - clBase cell}))
        | cell <- flat,
          let g = clGeom cell
        ]
      nodes =
        Map.fromList
          ( (name, moveGeom shift mgeom0 {ngC = centre})
              : [ (n, moveGeom (ngC g) (scaleGeom (oM (clOpts cell)) g {ngC = (0, 0), ngBase = ngBase g - snd (ngC g)}))
                | (cell, g) <- placed,
                  n <- (name <> "-" <> tshow (clRow cell) <> "-" <> tshow (clCol cell)) : maybeToList (clName cell)
                ]
          )
      drawCell (cell, g) =
        let co = clOpts cell
            start = (fst (ngC g) - nbWidth (clBox cell) / 2, ngBase g)
         in nodePaths co (turnOf cell g) (shrink (outerSep co) g)
              <> [DText (mulM (turnOf cell g) (translateM start)) (clBox cell) (if isMath then "math" else "node") (textColor co) (textOpacity co) (clRuns cell) | not (null (clRuns cell))]
      frameG = (moveGeom shift mgeom0 {ngC = centre}) {ngL = (maxX - minX) / 2 + padX, ngR = (maxX - minX) / 2 + padX, ngT = (maxY - minY) / 2 + padY, ngB = (maxY - minY) / 2 + padY}
      drawn = nodePaths o idM frameG <> concatMap drawCell placed
  let noted = foldl' (\s cell -> uncurry noteUnread (clText cell) s {stOverfull = reverse (clOverfull cell) <> stOverfull s}) st flat
      st' = noted {stNodes = Map.union nodes (stNodes st), stDrawn = reverse drawn <> stDrawn st}
  if T.null (T.strip after) then pure st' else Left ("TikZ の \\matrix の後を読めません: " <> T.take 20 after)
  where
    tshow :: Int -> Text
    tshow = T.pack . show
    -- the turn and the scaling of a cell, about its centre
    turnOf cell g = about (ngC g) (oM (clOpts cell))

-- | A cell of a matrix: its row and column, its box, its lines, its geometry before it is turned with its anchor over the origin, where its baseline is, its label as written and as read, and by how much its lines are too long.
data Cell = Cell
  { clRow :: !Int,
    clCol :: !Int,
    clName :: !(Maybe Text),
    clOpts :: !Opts,
    clBox :: !NodeBox,
    clRuns :: ![(P, [LabelRun])],
    clGeom :: !NodeGeom,
    clBase :: !Double,
    clText :: !(Text, LabelText),
    clOverfull :: ![Double]
  }

-- | A cell: its options and its name between bars, if it has them, and its content.
cellSpec :: Text -> Either Text NodeSpec
cellSpec c = case T.breakOn "|" <$> T.stripPrefix "|" (T.strip c) of
  Just (o, more) -> do
    (spec, _) <- nodeSpec (o <> "{}")
    traverse_ (const (Left "G08812: 行列のセルに at は使えません")) (nsAt spec)
    pure spec {nsText = T.drop 1 more}
  Nothing -> pure (NodeSpec [] Nothing Nothing (T.strip c) False False)

-- | The rows of the cells of a matrix, those of no cell left out.
matrixCells :: Text -> [[Text]]
matrixCells = filter (not . all (T.null . T.strip)) . map (topSplit '&' . T.replace "\\&" "&") . splitRows
  where
    splitRows b = go' "" (T.unpack b) (0 :: Int)
      where
        go' acc s depth = case s of
          [] -> [T.pack (reverse acc)]
          '\\' : '\\' : more | depth == 0 -> T.pack (reverse acc) : go' "" (dropGap more) depth
          '{' : more -> go' ('{' : acc) more (depth + 1)
          '}' : more -> go' ('}' : acc) more (depth - 1)
          c : more -> go' (c : acc) more depth
        dropGap s = case dropWhile isSpace s of
          '[' : more -> drop 1 (dropWhile (/= ']') more)
          _ -> s

-- ------------------------------------------------------------------ coordinates

-- | A point in the canvas, and the node when the coordinate is a node's name.
coordAt :: TikzEnv -> St -> Frame -> Text -> Either Text (P, Maybe NodeGeom)
coordAt env st frame = coordAtVars env st frame Map.empty

coordWithVars :: TikzEnv -> St -> Frame -> Map Text Double -> Text -> Either Text P
coordWithVars env st frame vars ct = fst <$> coordAtVars env st frame vars ct

coordAtVars :: TikzEnv -> St -> Frame -> Map Text Double -> Text -> Either Text (P, Maybe NodeGeom)
coordAtVars env st frame@(Frame fm _ _) vars ct0 =
  let ct = T.strip ct0
   in case () of
        _
          | Just inner <- T.stripPrefix "$" ct >>= T.stripSuffix "$" -> logRefused st " calc の座標" >> (,Nothing) <$> calc env st frame vars inner
          | Just ('[', _) <- T.uncons ct -> do
              let (o, rest) = bracket ct
              (kvs, _) <- expandKVs (cStyles (stCtx st)) (parseKVs o)
              co <- foldM (applyKV env) (opts0 env) kvs
              traverse_ (logTransform st) kvs
              (p, _) <- coordAtVars env st frame vars rest
              let M _ _ _ _ e f = oM co
                  lin = linM (oM co) (0, 0)
              pure (add p (add (e, f) lin), Nothing)
          | Just abs' <- T.stripPrefix "@" ct -> case topSplit ',' abs' of
              -- points on the canvas of the scope: its transformations apply, its x and y vectors do not
              [x, y] -> (\a b -> (appM (cM (stCtx st)) (a, b), Nothing)) <$> evalNumber vars x <*> evalNumber vars y
              _ -> Left ("TikZ の座標を読めません: (" <> ct <> ")")
          | Just rest <- T.stripPrefix "axis cs:" ct -> coordAtVars env st frame vars rest
          | Just (a, b) <- breakPerp "-|" ct -> do
              (pa, _) <- coordAtVars env st frame vars a
              (pb, _) <- coordAtVars env st frame vars b
              pure ((fst pb, snd pa), Nothing)
          | Just (a, b) <- breakPerp "|-" ct -> do
              (pa, _) <- coordAtVars env st frame vars a
              (pb, _) <- coordAtVars env st frame vars b
              pure ((fst pa, snd pb), Nothing)
          | Just g <- Map.lookup ct (stNodes st) -> pure (ngC g, if ngShape g == ShCoordinate then Nothing else Just g)
          | (n, a) <- T.breakOnEnd "." ct,
            not (T.null n),
            Just g <- Map.lookup (T.dropEnd 1 n) (stNodes st) ->
              case anchorPoint (teFontSize env * 0.43) g a of
                Just p -> pure (p, Nothing)
                Nothing -> Left ("TikZ のアンカーを知りません: " <> a)
          | otherwise -> do
              v <- maybe (vecVars vars frame ct) (axisVec vars frame ct) (cAxis (stCtx st))
              let M _ _ _ _ e f = fm
              pure (add (e, f) v, Nothing)
  where
    breakPerp op t = case T.breakOn op t of
      (a, b) | not (T.null b), not (T.null (T.strip a)) -> Just (T.strip a, T.strip (T.drop 2 b))
      _ -> Nothing

-- | The vector of a relative coordinate in the frame (its linear part only).
vecOf :: St -> Frame -> Text -> Either Text P
vecOf st frame c = logRefused st "相対座標（+ と ++）" >> vecVars Map.empty frame c

-- | What has no meaning on a logarithmic scale, where a length is not a difference of values.
logRefused :: St -> Text -> Either Text ()
logRefused st what = when (isJust (cAxis (stCtx st))) (Left ("G08812: 対数目盛りの軸の中では" <> what <> "は使えません"))

-- | A key that changes the coordinate system by a number and not by a length has no meaning on a logarithmic scale either.
logTransform :: St -> KV -> Either Text ()
logTransform st (k, v)
  | k == "shift" = unless (maybe False ofLengths v) (logRefused st "単位の無い shift")
  | k `elem` ["xshift", "yshift"] = pure ()
  | otherwise = when (isTransformKey k) (logRefused st (" " <> k <> " "))
  where
    ofLengths t = all (either (const False) snd . evalExpr Map.empty) (topSplit ',' (T.dropAround (`elem` ("{() }" :: String)) t))

-- | A coordinate of an axis with a logarithmic scale, given the places of its values.
axisVec :: Map Text Double -> Frame -> Text -> (Maybe (Double -> Double), Maybe (Double -> Double)) -> Either Text P
axisVec vars frame@(Frame fm xv yv) ct (fx, fy)
  | [_, _] <- topSplit ':' ct = Left ("G08812: 対数目盛りの軸の中では極座標は使えません: (" <> ct <> ")")
  | [x, y] <- topSplit ',' ct = do
      a <- maybe (vecVars vars frame (x <> ",0")) (scaled xv x) fx
      b <- maybe (vecVars vars frame ("0," <> y)) (scaled yv y) fy
      pure (add a b)
  | otherwise = vecVars vars frame ct
  where
    scaled unit t place = do
      (v, u) <- evalExpr vars t
      when u (Left ("G08812: 対数目盛りの向きの座標には、単位の無い値を書きます: (" <> ct <> ")"))
      when (v <= 0) (Left (notPositive v))
      pure (linM fm (scaleP (place v) unit))

vecVars :: Map Text Double -> Frame -> Text -> Either Text P
vecVars vars (Frame fm xv yv) ct
  | [a, rad] <- topSplit ':' ct = do
      ang <- evalNumber vars a
      case T.splitOn " and " rad of
        [rx, ry] -> do
          x <- comp xv rx
          y <- comp yv ry
          pure (linM fm (add (scaleP (cosD ang) x) (scaleP (sinD ang) y)))
        _ -> do
          (v, u) <- evalExpr vars rad
          pure (linM fm (if u then (v * cosD ang, v * sinD ang) else add (scaleP (v * cosD ang) xv) (scaleP (v * sinD ang) yv)))
  | [x, y] <- topSplit ',' ct = do
      xp <- comp xv x
      yp <- comp yv y
      pure (linM fm (add xp yp))
  | otherwise = Left ("G08817" <> ": TikZ のノードまたは座標を知りません: (" <> ct <> ")")
  where
    comp unit t = do
      (v, u) <- evalExpr vars t
      pure (if u then (if unit == xv then (v, 0) else (0, v)) else scaleP v unit)

-- | calc: a sum of scaled coordinates with partway, distance, rotation and projection modifiers.
calc :: TikzEnv -> St -> Frame -> Map Text Double -> Text -> Either Text P
calc env st frame vars src = go (0, 0) 1 (T.strip src)
  where
    go acc sign t
      | T.null t = pure acc
      | otherwise = do
          (factor, r1) <- scalar (T.stripStart t)
          (p, r2) <- coordWithMods (T.stripStart r1)
          let acc' = add acc (scaleP (sign * factor) p)
              r3 = T.stripStart r2
          case T.uncons r3 of
            Nothing -> pure acc'
            Just ('+', more) -> go acc' 1 more
            Just ('-', more) -> go acc' (-1) more
            _ -> Left ("TikZ の calc を読めません: " <> src)
    scalar t = case T.uncons t of
      Just ('(', _) -> pure (1, t)
      Just ('{', _) -> do
        (e, rest) <- braced t
        v <- evalNumber vars e
        rest' <- maybe (Left "TikZ の calc の数の後に * がありません") pure (T.stripPrefix "*" (T.stripStart rest))
        pure (v, rest')
      _ -> do
        let (e, rest) = T.breakOn "*" t
        if T.null rest || T.any (== '(') e
          then Left ("TikZ の calc を読めません: " <> src)
          else (,T.drop 1 rest) <$> evalNumber vars e
    coordWithMods t = do
      (c, rest) <- coordText t
      p <- point c
      mods p (T.stripStart rest)
    mods p t = case T.uncons t of
      Just ('!', more) -> do
        let (m, rest) = T.breakOn "!" more
        rest1 <- maybe (Left "TikZ の calc の ! が閉じていません") pure (T.stripPrefix "!" rest)
        let (angleT, rest2) = case T.breakOn ":" (T.stripStart rest1) of
              (a, b) | not (T.null b), not (T.any (== '(') a) -> (Just a, T.drop 1 b)
              _ -> (Nothing, rest1)
        (c, rest3) <- coordText (T.stripStart rest2)
        q0 <- point c
        q <- case angleT of
          Nothing -> pure q0
          Just a -> do
            ang <- evalNumber vars a
            pure (add p (rotateV ang (sub q0 p)))
        p' <- case T.uncons (T.strip m) of
          Just ('(', _) -> do
            (pc, _) <- coordText (T.strip m)
            proj <- point pc
            let u = norm (sub q p)
                k = fst (sub proj p) * fst u + snd (sub proj p) * snd u
            pure (add p (scaleP k u))
          _ -> do
            (v, u) <- evalExpr vars m
            pure (if u then add p (scaleP v (norm (sub q p))) else add p (scaleP v (sub q p)))
        mods p' (T.stripStart rest3)
      _ -> pure (p, t)
    point c = fst <$> coordAtVars env st frame vars c
    rotateV a (x, y) = (x * cosD a - y * sinD a, x * sinD a + y * cosD a)
