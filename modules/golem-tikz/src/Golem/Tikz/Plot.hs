{- | PROTOTYPE (proto-math branch): a basic subset of pgfplots read into
TikZ statements: @\\begin{axis}[...]@ with its box or middle axes, ticks
(automatic, or listed), tick labels, axis labels, a title, a major grid,
@\\addplot@ of expressions (domain, samples, samples at, variable),
parametric pairs and coordinates, marks, the default cycle list for
@\\addplot+@, @\\addlegendentry@, @\\legend@ and @legend entries@ with
@legend pos@, and other TikZ statements drawn in the axis's coordinates.
A direction with @xmode=log@ or @ymode=log@ has a logarithmic scale (root
ADR 0807): its values are written as they are, and placed by their logarithms.

Sizes (PROTOTYPE, from pgfplots' defaults where known): width 240pt and
height 207pt for the whole axis with its labels, the axis box 45pt and
35pt smaller unless @scale only axis@; ticks 0.15cm; no enlarged limits
unless @enlargelimits@ asks.
-}
module Golem.Tikz.Plot
  ( axisSource,
    AxisPiece (..),
    Direction (..),
    notPositive,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (foldM, unless, when)
import Data.Char (isSpace)
import Data.Foldable (traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.Expr
import Golem.Tikz.Math (expD, lnD)
import Golem.Tikz.Text
import Numeric (floatToDigits)

data Plot = Plot
  { plStyle :: ![(Text, Maybe Text)],
    -- | the styles that the body of the axis defines before it, as @\\tikzset@ takes them
    plDefined :: !Text,
    plRuns :: ![[(Double, Double)]],
    plMarks :: !(Maybe Text),
    plColor :: !Text,
    plForget :: !Bool,
    -- | only marks: the marks without the line
    plOnlyMarks :: !Bool
  }

-- | A part of an axis, in the order they are drawn: TikZ statements, and the coordinates they are written in.
data AxisPiece
  = -- | in the coordinates of the picture around the axis
    OnCanvas !Text
  | -- | in the values of the axis: of x and of y
    InAxis !Direction !Direction !Text

-- | How a direction of an axis places a value, in points from its lower left corner.
data Direction
  = -- | the length of 1, and the place of 0
    Even !Double !Double
  | -- | the place of a value above 0
    Logarithmic !(Double -> Double)

data Scale = Linear | Log10
  deriving stock (Eq)

-- | What becomes of a point that has no place; one that is 0 or less on a logarithmic scale is an error when it is not written.
data Unbounded = Discard | Jump | Unwritten
  deriving stock (Eq)

data AxisOpts = AxisOpts
  { axW :: !Double,
    axH :: !Double,
    axScaleOnly :: !Bool,
    axXMin, axXMax, axYMin, axYMax :: !(Maybe Double),
    axLines :: !Text,
    axXLabel, axYLabel, axTitle :: !(Maybe Text),
    axXTick, axYTick :: !(Maybe [Double]),
    axXTickLabels, axYTickLabels :: !(Maybe [Text]),
    axGridX, axGridY :: !Bool,
    axLegendPos :: !Text,
    axLegend :: ![Text],
    axDomain :: !(Maybe (Text, Text)),
    axSamples :: !Int,
    axEqual :: !Bool,
    axEnlarge :: !Bool,
    axClip :: !Bool,
    axUnbounded :: !Unbounded,
    axXScale, axYScale :: !Scale
  }

-- | The error of a value of 0 or less on a logarithmic scale.
notPositive :: Double -> Text
notPositive v = "G08816: 対数目盛りの軸に 0 以下の値は置けません: " <> if abs v < 1e-6 && v /= 0 then T.pack (show v) else showNum v

{- | The TikZ statements of an axis: its options and its body, given the
size of the type, the width of a node's text as set, and what the options of
a plot are after those of the @\\tikzset@ before it in the body: without its
styles, and with the definitions of the styles that hold there.
-}
axisSource :: Double -> (Text -> (Double, Double)) -> ([Text] -> [(Text, Maybe Text)] -> Either Text ([(Text, Maybe Text)], [(Text, Maybe Text)], Text)) -> Text -> Text -> Either Text [AxisPiece]
axisSource fs sizeOf styled o body = do
  ax <- foldM axisKey defaults (kvs o)
  let xLog = axXScale ax == Log10
      yLog = axYScale ax == Log10
  when ((xLog || yLog) && axEqual ax) (Left "G08812: 対数目盛りの軸では pgfplots の axis equal は使えません")
  when xLog (traverse_ positive (catMaybes [axXMin ax, axXMax ax] <> concat (axXTick ax)))
  when yLog (traverse_ positive (catMaybes [axYMin ax, axYMax ax] <> concat (axYTick ax)))
  (plots, legend0, others, _) <- foldM (statementOf ax) ([], [], [], []) (statements body)
  let legend = if null legend0 then axLegend ax else legend0
      allPts = concat (concatMap plRuns plots)
      finite = filter (\(x, y) -> not (isNaN x || isNaN y || isInfinite x || isInfinite y)) allPts
      dataX = map fst finite
      dataY = map snd finite
      span' lo hi = if hi - lo < 1e-9 then (lo - 1, hi + 1) else (lo, hi)
      (x0, x1) = span' (fromMaybe (minimum (0 : dataX)) (axXMin ax `orIf` nonEmpty dataX minimum)) (fromMaybe (maximum (1 : dataX)) (axXMax ax `orIf` nonEmpty dataX maximum))
      (y0, y1) = span' (fromMaybe (minimum (0 : dataY)) (axYMin ax `orIf` nonEmpty dataY minimum)) (fromMaybe (maximum (1 : dataY)) (axYMax ax `orIf` nonEmpty dataY maximum))
      enl lo hi isSet = if axEnlarge ax && not isSet then (lo - 0.1 * (hi - lo), hi + 0.1 * (hi - lo)) else (lo, hi)
  (xa, xb) <- if xLog then logRange (axEnlarge ax) (axXMin ax) (axXMax ax) dataX else pure (enl x0 x1 (isJust (axXMin ax)))
  (ya, yb) <- if yLog then logRange (axEnlarge ax) (axYMin ax) (axYMax ax) dataY else pure (enl y0 y1 (isJust (axYMin ax)))
  (xticks, xSmall) <- case axXTick ax of
    Just vs -> pure (vs, [])
    Nothing -> if xLog then logTicks "xtick" xa xb else pure (autoTicks xa xb, [])
  (yticks, ySmall) <- case axYTick ax of
    Just vs -> pure (vs, [])
    Nothing -> if yLog then logTicks "ytick" ya yb else pure (autoTicks ya yb, [])
  let bw0 = if axScaleOnly ax then axW ax else axW ax - 45
      bh0 = if axScaleOnly ax then axH ax else axH ax - 35
      (bw, bh) =
        if axEqual ax
          then let k = min (bw0 / (xb - xa)) (bh0 / (yb - ya)) in (k * (xb - xa), k * (yb - ya))
          else (bw0, bh0)
      sx = bw / (xb - xa)
      sy = bh / (yb - ya)
      px x = if xLog then logPlace xa xb bw x else (x - xa) * sx
      py y = if yLog then logPlace ya yb bh y else (y - ya) * sy
      at x y = "(@" <> num (px x) <> "," <> num (py y) <> ")"
      -- a tick that is written out of the range of a logarithmic scale is not drawn, as its label is not
      xDrawn = if xLog then filter (within True xa xb) xticks else xticks
      yDrawn = if yLog then filter (within True ya yb) yticks else yticks
      middle = axLines ax == "middle" || axLines ax == "center"
      leftLines = axLines ax == "left"
      noLines = axLines ax == "none"
      xAxisY = if middle && not yLog then clamp ya yb 0 else ya
      yAxisX = if middle && not xLog then clamp xa xb 0 else xa
      tickLabel isLog lo hi v = "$" <> (if isLog then fmtPower v else fmtNum (hi - lo) v) <> "$"
      xLabels = case axXTickLabels ax of
        Just ls -> zip xticks ls
        Nothing -> [(v, tickLabel xLog xa xb v) | v <- xticks, xLog || not (middle && abs v < 1e-9 && abs yAxisX < 1e-9)]
      yLabels = case axYTickLabels ax of
        Just ls -> zip yticks ls
        Nothing -> [(v, tickLabel yLog ya yb v) | v <- yticks, yLog || not (middle && abs v < 1e-9 && abs xAxisY < 1e-9)]
      gridLines =
        T.concat ["\\draw[gray!30, line width=0.2pt] " <> at v ya <> " -- " <> at v yb <> ";\n" | axGridX ax, v <- xDrawn]
          <> T.concat ["\\draw[gray!30, line width=0.2pt] " <> at xa v <> " -- " <> at xb v <> ";\n" | axGridY ax, v <- yDrawn]
      frame
        | noLines = ""
        | middle || leftLines =
            "\\draw[-{Stealth[length=4pt]}, line width=0.4pt] "
              <> at xa xAxisY
              <> " -- "
              <> at' (px xb + 6) (py xAxisY)
              <> ";\n"
              <> "\\draw[-{Stealth[length=4pt]}, line width=0.4pt] "
              <> at yAxisX ya
              <> " -- "
              <> at' (px yAxisX) (py yb + 6)
              <> ";\n"
        | otherwise = "\\draw[line width=0.4pt] " <> at xa ya <> " rectangle " <> at xb yb <> ";\n"
      ticks = ticksOf (0.15 * cm) xDrawn yDrawn <> ticksOf (0.1 * cm) xSmall ySmall
      ticksOf tickLen xs ys
        | noLines = ""
        | middle =
            T.concat ["\\draw[line width=0.4pt] " <> at' (px v) (py xAxisY - tickLen / 2) <> " -- " <> at' (px v) (py xAxisY + tickLen / 2) <> ";\n" | v <- xs]
              <> T.concat ["\\draw[line width=0.4pt] " <> at' (px yAxisX - tickLen / 2) (py v) <> " -- " <> at' (px yAxisX + tickLen / 2) (py v) <> ";\n" | v <- ys]
        | otherwise =
            T.concat ["\\draw[line width=0.4pt] " <> at' (px v) 0 <> " -- " <> at' (px v) tickLen <> ";\n" | v <- xs]
              <> T.concat ["\\draw[line width=0.4pt] " <> at' 0 (py v) <> " -- " <> at' tickLen (py v) <> ";\n" | v <- ys]
              <> ( if leftLines
                     then ""
                     else
                       T.concat ["\\draw[line width=0.4pt] " <> at' (px v) bh <> " -- " <> at' (px v) (bh - tickLen) <> ";\n" | v <- xs]
                         <> T.concat ["\\draw[line width=0.4pt] " <> at' bw (py v) <> " -- " <> at' (bw - tickLen) (py v) <> ";\n" | v <- ys]
                 )
      -- pgfplots' tick labels: TikZ nodes at the tick on the axis line, anchored north (x) and east (y), with
      -- TikZ's default inner sep (0.3333em) and outer sep (half of the 0.4pt line); no shift
      labelYAt = if middle then py xAxisY else 0
      labelXAt = if middle then px yAxisX else 0
      outerSep = 0.2
      innerSep = fs / 3
      shownX = [(v, l) | (v, l) <- xLabels, within xLog xa xb v]
      shownY = [(v, l) | (v, l) <- yLabels, within yLog ya yb v]
      tickLabels =
        T.concat ["\\node[anchor=north, outer sep=" <> num outerSep <> "pt] at " <> at' (px v) labelYAt <> " {" <> l <> "};\n" | (v, l) <- shownX]
          <> T.concat ["\\node[anchor=east, outer sep=" <> num outerSep <> "pt] at " <> at' labelXAt (py v) <> " {" <> l <> "};\n" | (v, l) <- shownY]
      -- pgfplots' ticklabel cs (compat 1.3 and later, labels near ticks): the outer edge of the tick label nodes,
      -- the tallest x tick label below the x axis and the widest y tick label left of the y axis
      tallest = maximum (0 : [snd (sizeOf l) | (_, l) <- shownX])
      widest = maximum (0 : [fst (sizeOf l) | (_, l) <- shownY])
      xTickEdge = if null shownX then 0 else outerSep + tallest + 2 * innerSep
      yTickEdge = if null shownY then 0 else outerSep + widest + 2 * innerSep
      axisLabels =
        maybe "" (\l -> if middle then "\\node[anchor=west] at " <> at' (px xb + 8) (py xAxisY) <> " {" <> l <> "};\n" else "\\node[anchor=north, outer sep=" <> num outerSep <> "pt] at " <> at' (bw / 2) (negate xTickEdge) <> " {" <> l <> "};\n") (axXLabel ax)
          <> maybe "" (\l -> if middle then "\\node[anchor=south] at " <> at' (px yAxisX) (py yb + 8) <> " {" <> l <> "};\n" else "\\node[anchor=south, rotate=90, outer sep=" <> num outerSep <> "pt] at " <> at' (negate yTickEdge) (bh / 2) <> " {" <> l <> "};\n") (axYLabel ax)
          <> maybe "" (\l -> "\\node[anchor=south] at " <> at' (bw / 2) (bh + 4) <> " {" <> l <> "};\n") (axTitle ax)
      plotSrc pl =
        let styleT = T.intercalate ", " (map kvText (plStyle pl))
            runSrc run = "plot coordinates {" <> T.unwords [at x y | (x, y) <- run] <> "}"
            line = if null (plRuns pl) || plOnlyMarks pl then "\\path[" <> styleT <> "];\n" else "\\draw[" <> styleT <> "] " <> T.unwords (map runSrc (filter (not . null) (plRuns pl))) <> ";\n"
            marks = case plMarks pl of
              Nothing -> ""
              Just m -> T.concat [markAt m (plColor pl) (px x) (py y) | (x, y) <- concat (plRuns pl), within xLog xa xb x, within yLog ya yb y]
         in withDefined pl (line <> marks)
      withDefined pl src = if T.null (plDefined pl) then src else "\\begin{scope}\\tikzset{" <> plDefined pl <> "}\n" <> src <> "\\end{scope}\n"
      plotsSrc = T.concat (map plotSrc (reverse plots))
      clipped =
        if axClip ax
          then "\\begin{scope}\\clip " <> at xa ya <> " rectangle " <> at xb yb <> ";\n" <> plotsSrc <> "\\end{scope}\n"
          else plotsSrc
      othersText = T.concat [s <> ";\n" | s <- reverse others]
      othersSrc =
        if null others
          then ""
          else
            "\\begin{scope}[x={("
              <> num sx
              <> "pt,0pt)}, y={(0pt,"
              <> num sy
              <> "pt)}, shift={("
              <> num (negate (xa * sx))
              <> "pt,"
              <> num (negate (ya * sy))
              <> "pt)}]\n"
              <> othersText
              <> "\\end{scope}\n"
      legendPlots = reverse (filter (not . plForget) plots)
      legendSrc
        | null legend = ""
        | otherwise =
            let (anchor, lx, ly) = case axLegendPos ax of
                  "north west" -> ("north west", 0.03 * bw, 0.97 * bh)
                  "south west" -> ("south west", 0.03 * bw, 0.03 * bh)
                  "south east" -> ("south east", 0.97 * bw, 0.03 * bh)
                  "outer north east" -> ("north west", bw + 6, bh)
                  _ -> ("north east", 0.97 * bw, 0.97 * bh)
                rows = [(i, e) | (i, e) <- zip [1 :: Int ..] legend, i <= length legendPlots]
                cells = T.concat ["|[minimum width=0.6cm, minimum height=0.8em, inner sep=0pt]| & {" <> e <> "} \\\\ " | (_, e) <- rows]
                samples =
                  T.concat
                    [ withDefined pl $
                        ( if plOnlyMarks pl
                            then ""
                            else "\\draw[" <> T.intercalate ", " (map kvText (filter (not . isPlotOnly . fst) (plStyle pl))) <> "] (golemlegend-" <> T.pack (show i) <> "-1.west) -- (golemlegend-" <> T.pack (show i) <> "-1.east);\n"
                        )
                          <> maybe "" (\m -> "\\path (golemlegend-" <> T.pack (show i) <> "-1.center) coordinate (golemlegendmark" <> T.pack (show i) <> ");\n" <> markAtName m (plColor pl) ("golemlegendmark" <> T.pack (show i))) (plMarks pl)
                    | ((i, _), pl) <- zip rows legendPlots
                    ]
             in "\\matrix[matrix of nodes, draw, fill=white, line width=0.4pt, inner sep=2pt, column sep=3pt, row sep=1pt, nodes={anchor=base west, inner sep=1.5pt}, anchor="
                  <> anchor
                  <> "] (golemlegend) at "
                  <> at' lx ly
                  <> " {"
                  <> cells
                  <> "};\n"
                  <> samples
      drawnFirst = gridLines <> clipped <> frame <> ticks <> tickLabels <> axisLabels
      direction isLog place s lo = if isLog then Logarithmic place else Even s (negate (lo * s))
  pure $
    if xLog || yLog
      then [OnCanvas drawnFirst, InAxis (direction xLog px sx xa) (direction yLog py sy ya) othersText, OnCanvas legendSrc]
      else [OnCanvas (drawnFirst <> othersSrc <> legendSrc)]
  where
    defaults = AxisOpts 240 207 False Nothing Nothing Nothing Nothing "box" Nothing Nothing Nothing Nothing Nothing Nothing Nothing False False "north east" [] Nothing 101 False False True Unwritten Linear Linear
    positive v = unless (v > 0) (Left (notPositive v))
    within isLog lo hi v
      | isLog = v >= lo * (1 - 1e-9) && v <= hi * (1 + 1e-9)
      | otherwise = v >= lo - 1e-9 && v <= hi + 1e-9
    logPlace lo hi len v = (lnD v - lnD lo) / (lnD hi - lnD lo) * len
    -- the ends of a logarithmic scale: those that are written, else those of the points
    logRange enlarge written0 written1 vs
      | lo > hi = Left ("G08816: 対数目盛りの軸の下の端が上の端より大きい値です: " <> T.pack (show lo) <> " と " <> T.pack (show hi))
      | low <= 0 || isInfinite high = Left "G08816: 対数目盛りの軸の範囲が、扱える数の範囲を超えます"
      | otherwise = Right (low, high)
      where
        lo = fromMaybe 1 (written0 `orIf` nonEmpty vs minimum)
        hi = fromMaybe 10 (written1 `orIf` nonEmpty vs maximum)
        (a, b) = if hi <= lo * (1 + 1e-9) then (lo / 10, hi * 10) else (lo, hi)
        wider = expD (0.1 * (lnD b - lnD a))
        (low, high) = if enlarge && not (isJust written0 || isJust written1) then (a / wider, b * wider) else (a, b)
    orIf a b = a <|> b
    nonEmpty xs f = if null xs then Nothing else Just (f xs)
    clamp lo hi v = max lo (min hi v)
    at' :: Double -> Double -> Text
    at' x y = "(@" <> num x <> "," <> num y <> ")"
    num :: Double -> Text
    num x = T.pack (show x)
    kvs t = [(T.strip k, if T.null v then Nothing else Just (T.strip (T.drop 1 v))) | item <- topSplit ',' t, not (T.null (T.strip item)), let (k, v) = breakEq item]
    breakEq item = case topBreak '=' item of
      Just (k, v) -> (k, "=" <> v)
      Nothing -> (item, "")
    kvText (k, v) = maybe k (\x -> k <> "=" <> x) v
    hasKey ps k = any ((== k) . fst) ps
    unbrace x0 =
      let x = T.strip x0
       in if "{" `T.isPrefixOf` x && "}" `T.isSuffixOf` x then T.strip (T.dropEnd 1 (T.drop 1 x)) else x
    numOf t = evalNumber Map.empty (unbrace t)
    dimOf t = (\(v, u) -> if u then v else v * cm) <$> evalExpr Map.empty (unbrace t)
    listOf t = case T.strip (unbrace t) of
      "\\empty" -> Right []
      "" -> Right []
      x -> traverse (evalNumber Map.empty) =<< expandRange x
    expandRange x =
      let items = map T.strip (topSplit ',' x)
       in case break (== "...") items of
            (before, "..." : after) -> do
              nums <- traverse (evalNumber Map.empty) before
              end <- maybe (Left "pgfplots の ... の後に終わりがありません") (evalNumber Map.empty) (case after of e : _ -> Just e; [] -> Nothing)
              let (a, step) = case reverse nums of
                    b : a' : _ -> (b, b - a')
                    [b] -> (b, 1)
                    [] -> (0, 1)
                  range = takeWhile (<= end + 1e-9) [a + step * fromIntegral k | k <- [1 :: Int ..]]
              pure (map showNum (nums <> range))
            _ -> pure items
    axisKey ax (k, mv) =
      let v = fromMaybe "" mv
       in case k of
            "width" -> (\x -> ax {axW = x}) <$> dimOf v
            "height" -> (\x -> ax {axH = x}) <$> dimOf v
            "scale only axis" -> (\b -> ax {axScaleOnly = b}) <$> boolOf k v
            "xmin" -> (\x -> ax {axXMin = Just x}) <$> numOf v
            "xmax" -> (\x -> ax {axXMax = Just x}) <$> numOf v
            "ymin" -> (\x -> ax {axYMin = Just x}) <$> numOf v
            "ymax" -> (\x -> ax {axYMax = Just x}) <$> numOf v
            "axis lines" -> (\x -> ax {axLines = x}) <$> oneOf k ["box", "middle", "center", "left", "none"] v
            "axis lines*" -> (\x -> ax {axLines = x}) <$> oneOf k ["box", "middle", "center", "left", "none"] v
            "axis x line" -> (\x -> ax {axLines = x}) <$> oneOf k ["box", "middle", "center", "left", "none"] v
            "axis y line" -> (\x -> ax {axLines = x}) <$> oneOf k ["box", "middle", "center", "left", "none"] v
            "xlabel" -> pure ax {axXLabel = Just (unbrace v)}
            "ylabel" -> pure ax {axYLabel = Just (unbrace v)}
            "title" -> pure ax {axTitle = Just (unbrace v)}
            "xtick" -> (\xs -> ax {axXTick = Just xs}) <$> listOf v
            "ytick" -> (\xs -> ax {axYTick = Just xs}) <$> listOf v
            "xticklabels" -> pure ax {axXTickLabels = Just (map T.strip (topSplit ',' (unbrace v)))}
            "yticklabels" -> pure ax {axYTickLabels = Just (map T.strip (topSplit ',' (unbrace v)))}
            "grid" -> (\x -> ax {axGridX = x /= "none", axGridY = x /= "none"}) <$> oneOf k ["major", "both", "none"] (if isJust mv then v else "major")
            "xmajorgrids" -> (\b -> ax {axGridX = b}) <$> boolOf k v
            "ymajorgrids" -> (\b -> ax {axGridY = b}) <$> boolOf k v
            "legend pos" -> (\x -> ax {axLegendPos = x}) <$> oneOf k ["north east", "north west", "south west", "south east", "outer north east"] v
            "legend entries" -> pure ax {axLegend = map T.strip (topSplit ',' (unbrace v))}
            "domain" -> case topSplit ':' v of
              [a, b] -> pure ax {axDomain = Just (a, b)}
              _ -> Left ("pgfplots の domain は a:b と書きます: " <> v)
            "samples" -> (\n -> ax {axSamples = n}) <$> samplesOf v
            "axis equal" -> (\b -> ax {axEqual = b}) <$> boolOf k v
            "axis equal image" -> (\b -> ax {axEqual = b}) <$> boolOf k v
            "enlargelimits" -> (\b -> ax {axEnlarge = b}) <$> boolOf k v
            "clip" -> (\b -> ax {axClip = b}) <$> boolOf k v
            "unbounded coords" -> (\x -> ax {axUnbounded = x}) <$> unboundedOf v
            "xmode" -> (\x -> ax {axXScale = x}) <$> scaleOf k v
            "ymode" -> (\x -> ax {axYScale = x}) <$> scaleOf k v
            "compat" -> pure ax
            _ -> Left ("G08812: pgfplots のオプションを知りません: " <> k)
    oneOf k known v
      | v `elem` known = pure v
      | otherwise = Left ("G08812: pgfplots の " <> k <> " の値を知りません: " <> v)
    unboundedOf v = (\x -> if x == "jump" then Jump else Discard) <$> oneOf "unbounded coords" ["jump", "discard"] v
    scaleOf k v = (\x -> if x == "log" then Log10 else Linear) <$> oneOf k ["normal", "linear", "log"] v
    boolOf k v = (/= "false") <$> oneOf k ["", "true", "false"] v
    samplesOf s = do
      v <- numOf s
      let k = round v :: Int
      if fromIntegral k /= v || k < 2 || k > 65535
        then Left ("G08821" <> ": samples は 2 以上 65535 以下の整数で指定します: " <> s)
        else pure k
    statements t = filter (not . T.null) (map T.strip (splitStatements t))
    splitStatements t = go' "" (T.unpack t) (0 :: Int)
      where
        go' acc s depth = case s of
          [] -> [T.pack (reverse acc)]
          '\\' : d : more -> go' (d : '\\' : acc) more depth
          ';' : more | depth == 0 -> T.pack (reverse acc) : go' "" more depth
          c : more | c `elem` ("{[(" :: String) -> go' (c : acc) more (depth + 1)
          c : more | c `elem` ("}])" :: String) -> go' (c : acc) more (depth - 1)
          c : more -> go' (c : acc) more depth
    statementOf ax (plots, legend, others, settings) s
      | Just _ <- T.stripPrefix "\\addplot3" s =
          Left ("G08820" <> ": 三次元プロットは範囲外です")
      | Just rest <- T.stripPrefix "\\addplot" s = do
          pl <- addplot ax (reverse settings) (length plots) rest
          pure (pl : plots, legend, others, settings)
      -- \\tikzset and \\tikzstyle end at their argument too, and hold for the plots and for the other statements after them
      | Just rest <- T.stripPrefix "\\tikzset" s,
        Right (inside, after) <- braced (T.stripStart rest) =
          foldM (statementOf ax) (plots, legend, T.dropEnd (T.length after) s : others, inside : settings) (statements after)
      | Just rest <- T.stripPrefix "\\tikzstyle" s,
        Right (name, r1) <- braced (T.stripStart rest),
        (inside, after) <- bracket (T.stripStart (fromMaybe r1 (T.stripPrefix "=" (T.stripStart r1)))) =
          foldM (statementOf ax) (plots, legend, T.dropEnd (T.length after) s : others, (name <> "/.style={" <> inside <> "}") : settings) (statements after)
      -- \\addlegendentry and \\legend are macros: they end at their argument, a ; after them is not needed
      | Just rest <- T.stripPrefix "\\addlegendentry" s = do
          let (o', named) = bracket (T.stripStart rest)
          unless (T.null (T.strip o')) (Left ("G08812: pgfplots の \\addlegendentry のオプションは使えません: " <> o'))
          (e, after) <- braced (T.stripStart named)
          foldM (statementOf ax) (plots, legend <> [e], others, settings) (statements after)
      | Just rest <- T.stripPrefix "\\legend" s = do
          (e, after) <- braced (T.stripStart rest)
          foldM (statementOf ax) (plots, legend <> map T.strip (topSplit ',' e), others, settings) (statements after)
      | otherwise = pure (plots, legend, s : others, settings)
    addplot ax settings n rest0 = do
      let (plus, rest1) = case T.stripPrefix "+" (T.stripStart rest0) of
            Just r -> (True, T.stripStart r)
            Nothing -> (False, T.stripStart rest0)
          (po, rest2) = bracket rest1
      (before, own, defined) <- styled settings (kvs po)
      let cycleStyle = if plus then cycleList !! (n `mod` length cycleList) else []
          style0 = before <> cycleStyle <> own
          onlyMarks = style0 `hasKey` "only marks"
          markOf = case [m | ("mark", Just m) <- style0] of
            [] -> if onlyMarks then Just "*" else Nothing
            ms -> if T.strip (last ms) == "none" then Nothing else Just (last ms)
          noMarks = any ((`elem` ["no marks", "no markers"]) . fst) style0
          colorOf' = case [c | (c, Nothing) <- style0, isColorName c] <> [c | ("color", Just c) <- style0] of
            [] -> "black"
            cs -> last cs
          variable = case [x | ("variable", Just x) <- style0] of
            x : _ -> fromMaybe x (T.stripPrefix "\\" x)
            [] -> "x"
          dom = case [d | ("domain", Just d) <- style0] of
            d : _ -> case topSplit ':' d of
              [a, b] -> Just (a, b)
              _ -> axDomain ax
            [] -> axDomain ax
          xLog = axXScale ax == Log10
          yLog = axYScale ax == Log10
          samplesE = case [s | ("samples", Just s) <- style0] of
            s : _ -> samplesOf s
            [] -> pure (axSamples ax)
          jump = axUnbounded ax == Jump || any (\(k, v) -> k == "unbounded coords" && v == Just "jump") style0
          restrictY = case [d | ("restrict y to domain", Just d) <- style0] of
            d : _ -> case topSplit ':' d of
              [a, b] -> either (const Nothing) Just ((,) <$> evalNumber Map.empty a <*> evalNumber Map.empty b)
              _ -> Nothing
            [] -> Nothing
          lineStyle = [("draw", Nothing), ("line width", Just "0.4pt")] <> filter (not . isPlotOnly . fst) style0
      xs <- case [s | ("samples at", Just s) <- style0] of
        s : _ -> do
          vs <- listOf s
          when xLog (traverse_ positive vs)
          pure vs
        []
          | xLog,
            Nothing <- dom -> do
              _ <- samplesE
              if "coordinates" `T.isPrefixOf` T.stripStart rest2
                then pure []
                else Left (notPositive (-5) <> "。domain を正の値で書いてください")
          | otherwise -> do
              let (from, to) = fromMaybe ("-5", "5") dom
              a <- evalNumber Map.empty from
              b <- evalNumber Map.empty to
              k <- samplesE
              when xLog (traverse_ positive [a, b])
              let at i
                    | not xLog = a + (b - a) * fromIntegral i / fromIntegral (k - 1)
                    | i == 0 = a
                    | i == k - 1 = b
                    | otherwise = expD (lnD a + (lnD b - lnD a) * fromIntegral i / fromIntegral (k - 1))
              pure (map at [0 .. k - 1])
      traverse_ (Left . ("G08812: \\addplot に " <>) . (<> " は使えません")) [k | (k, _) <- style0, k `elem` plotUndrawn]
      traverse_ (oneOf "mark" ["none", "*", "o", "square*", "square", "x", "+", "diamond*"] . T.strip) [m | ("mark", Just m) <- style0]
      pts0 <- dataOf variable xs (T.stripStart rest2)
      missingSemicolon (T.stripStart rest2)
      when yLog (traverse_ (\(lo, hi) -> traverse_ positive [lo, hi]) restrictY)
      unbounded <- case reverse [v | (k, v) <- style0, k == "unbounded coords"] of
        v : _ | xLog || yLog -> unboundedOf (fromMaybe "" v)
        _ -> pure (axUnbounded ax)
      let placeless (x, y) = [v | (True, v) <- [(xLog, x), (yLog, y)], v <= 0]
      when (unbounded == Unwritten) (traverse_ (Left . notPositive) (concatMap placeless pts0))
      let pts = if xLog || yLog then [if null (placeless p) then p else (0 / 0, 0 / 0) | p <- pts0] else pts0
          breaks = if xLog || yLog then unbounded == Jump else jump
          restricted = case restrictY of
            Just (lo, hi) -> [(x, if y < lo || y > hi then 0 / 0 else y) | (x, y) <- pts]
            Nothing -> pts
          bad (x, y) = isNaN x || isNaN y || isInfinite x || isInfinite y
          runs = if breaks then splitRuns bad restricted else [filter (not . bad) restricted]
      pure (Plot lineStyle defined runs (if noMarks then Nothing else markOf) colorOf' (any ((== "forget plot") . fst) style0) onlyMarks)
    splitRuns bad ps = filter (not . null) (go' ps)
      where
        go' xs = case break bad xs of
          (a, []) -> [a]
          (a, _ : more) -> a : go' more
    -- a command after a plot's data is a next statement whose ; is missing: pgfplots stops there too
    missingSemicolon t =
      let after = case T.uncons t of
            Just ('{', _) -> either (const "") snd (braced t)
            Just ('(', _) -> either (const "") snd (coordText t)
            _ -> case T.breakOn "{" t of
              (_, b) | not (T.null b) -> either (const "") snd (braced b)
              _ -> ""
          next = T.stripStart after
       in case T.uncons next of
            Just ('\\', _)
              | not ("\\closedcycle" `T.isPrefixOf` next) ->
                  Left ("G08810: pgfplots の \\addplot の後に ; がありません: " <> T.take 30 next)
            _ -> Right ()
    isColorName c = c `elem` ["black", "red", "blue", "green", "cyan", "magenta", "yellow", "gray", "orange", "purple", "brown", "teal", "violet", "olive", "darkgray", "lightgray"] || "!" `T.isInfixOf` c
    dataOf var xs t
      | Just r <- T.stripPrefix "coordinates" t = do
          (list, _) <- braced (T.stripStart r)
          coordsIn list
      | Just _ <- T.stripPrefix "table" t =
          Left ("G08819" <> ": 外部データの読み込みは範囲外です")
      | Just ('{', _) <- T.uncons t = do
          (e, _) <- braced t
          traverse (\x -> (x,) <$> evalOr (Map.fromList [(var, x)]) e) xs
      | Just ('(', _) <- T.uncons t = do
          (c, _) <- coordText t
          case topSplit ',' c of
            [a, b] -> traverse (\x -> (,) <$> evalOr (Map.fromList [(var, x)]) a <*> evalOr (Map.fromList [(var, x)]) b) xs
            _ -> Left ("pgfplots の座標を読めません: " <> c)
      | otherwise = Left ("pgfplots の \\addplot を読めません: " <> T.take 30 t)
    -- a value that is not a number (sqrt of a negative) is NaN, which breaks the plot
    evalOr vars e = case evalExpr vars (unbrace e) of
      Right (v, _) -> Right v
      Left err -> Left err
    coordsIn list = case T.uncons (T.stripStart list) of
      Nothing -> pure []
      Just _ -> do
        (c, rest) <- coordText (T.stripStart list)
        p <- case topSplit ',' c of
          [a, b] -> (,) <$> evalNumber Map.empty a <*> evalNumber Map.empty b
          _ -> Left ("pgfplots の座標を読めません: " <> c)
        (p :) <$> coordsIn rest
    markAt m col x y = markAtName m col ("@" <> num x <> "," <> num y)
    markAtName m col c =
      let size :: Double
          size = 2
          pos = "(" <> c <> ")"
       in case T.strip m of
            "*" -> "\\fill[" <> col <> "] " <> pos <> " circle (" <> num size <> "pt);\n"
            "o" -> "\\draw[" <> col <> ", line width=0.4pt] " <> pos <> " circle (" <> num size <> "pt);\n"
            "square*" -> "\\fill[" <> col <> "] ([shift={(-" <> num size <> "pt,-" <> num size <> "pt)}]" <> c <> ") rectangle ([shift={(" <> num size <> "pt," <> num size <> "pt)}]" <> c <> ");\n"
            "square" -> "\\draw[" <> col <> ", line width=0.4pt] ([shift={(-" <> num size <> "pt,-" <> num size <> "pt)}]" <> c <> ") rectangle ([shift={(" <> num size <> "pt," <> num size <> "pt)}]" <> c <> ");\n"
            "x" -> "\\draw[" <> col <> ", line width=0.4pt] ([shift={(-2pt,-2pt)}]" <> c <> ") -- ([shift={(2pt,2pt)}]" <> c <> ") ([shift={(-2pt,2pt)}]" <> c <> ") -- ([shift={(2pt,-2pt)}]" <> c <> ");\n"
            "+" -> "\\draw[" <> col <> ", line width=0.4pt] ([shift={(-2pt,0pt)}]" <> c <> ") -- ([shift={(2pt,0pt)}]" <> c <> ") ([shift={(0pt,2pt)}]" <> c <> ") -- ([shift={(0pt,-2pt)}]" <> c <> ");\n"
            "diamond*" -> "\\fill[" <> col <> "] ([shift={(0pt,2.5pt)}]" <> c <> ") -- ([shift={(2pt,0pt)}]" <> c <> ") -- ([shift={(0pt,-2.5pt)}]" <> c <> ") -- ([shift={(-2pt,0pt)}]" <> c <> ") -- cycle;\n"
            _ -> "\\fill[" <> col <> "] " <> pos <> " circle (" <> num size <> "pt);\n"
    cycleList =
      [ [("blue", Nothing), ("mark", Just "*")],
        [("red", Nothing), ("mark", Just "square*")],
        [("brown!60!black", Nothing), ("mark", Just "o")],
        [("black", Nothing), ("mark", Just "x")],
        [("blue", Nothing), ("mark", Just "diamond*")],
        [("red", Nothing), ("densely dashed", Nothing), ("mark", Just "*")]
      ]
    autoTicks lo hi =
      let raw = (hi - lo) / 5
          mag = 10 ^^ (floor (lnD raw / lnD 10) :: Integer)
          nrm = raw / mag
          step = (if nrm < 1.5 then 1 else if nrm < 3 then 2 else if nrm < 7 then 5 else 10) * mag
          first = fromIntegral (ceiling (lo / step - 1e-9) :: Integer) * step
       in takeWhile (<= hi + 1e-9 * step) [first + step * fromIntegral i | i <- [0 :: Int ..]]
    -- the ticks of a logarithmic scale, and the small ones between them: powers of ten, or, in a range with one of
    -- them or none, 1, 2 and 5 times powers of ten, or 1 to 9 times
    logTicks key lo hi = case filter (inside 1) exponents of
      ks@(_ : _ : _) ->
        let gap = case [g | g <- gaps, length (filter ((== 0) . (`mod` g)) ks) <= 6] of
              g : _ -> g
              [] -> 1
         in Right (map (multiple 1) (filter ((== 0) . (`mod` gap)) ks), if gap == 1 then among [2 .. 9] else [])
      _
        | vs@(_ : _ : _) <- among [1, 2, 5] -> Right (vs, [])
        | vs@(_ : _ : _) <- among [1 .. 9] -> Right (vs, [])
        | otherwise -> Left ("G08816: 対数目盛りの軸の範囲が狭く、目盛りを決められません。" <> key <> " に目盛りの値を書いてください")
      where
        exponents = [floor (lnD lo / lnD 10) - 1 .. ceiling (lnD hi / lnD 10) + 1] :: [Integer]
        gaps = [d * 10 ^ n | n <- [0 :: Integer ..], d <- [1, 2, 3, 5]]
        multiple :: Integer -> Integer -> Double
        multiple m k = fromRational (fromIntegral m * 10 ^^ k)
        inside m k = within True lo hi (multiple m k)
        among ms = [multiple m k | k <- exponents, m <- ms, inside m k]
    -- a tick of a logarithmic scale by all of its digits, as a multiple of a power of ten
    fmtPower :: Double -> Text
    fmtPower v = case floatToDigits 10 v of
      ([1], e) -> power e
      (ds, e) -> case T.splitAt 1 (T.concat (map (T.pack . show) ds)) of
        (whole, part) -> whole <> (if T.null part then "" else "." <> part) <> "\\cdot " <> power e
      where
        power e = "10^{" <> T.pack (show (e - 1)) <> "}"
    -- a tick to two decimals, and to as many more as tell the ticks of a short axis apart
    fmtNum :: Double -> Double -> Text
    fmtNum len v =
      let places = max 2 (2 - floor (lnD len / lnD 10 + 1e-9)) :: Int
          scaled = round (abs v * 10 ^^ places) :: Integer
          (whole, part) = scaled `divMod` (10 ^ places)
          decimals = T.dropWhileEnd (== '0') (T.justifyRight places '0' (T.pack (show part)))
       in (if v < 0 && scaled /= 0 then "-" else "") <> T.pack (show whole) <> (if T.null decimals then "" else "." <> decimals)

-- | The keys that change nothing of a plot, whose points and marks have their places from the axis.
plotUndrawn :: [Text]
plotUndrawn = ["mark size", "shift", "xshift", "yshift", "scale", "xscale", "yscale", "xslant", "yslant", "rotate", "rotate around", "x", "y"]

-- | The keys of a plot that are not TikZ's.
isPlotOnly :: Text -> Bool
isPlotOnly k =
  k
    `elem` [ "mark",
             "only marks",
             "no marks",
             "no markers",
             "domain",
             "samples",
             "samples at",
             "variable",
             "unbounded coords",
             "restrict y to domain",
             "forget plot"
           ]
    || T.all isSpace k
