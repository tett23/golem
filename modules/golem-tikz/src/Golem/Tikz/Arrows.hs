{- | PROTOTYPE (proto-math branch): arrow tips of TikZ and of the
arrows.meta library, with the default sizes of pgflibraryarrows.meta (and
tikz-cd's "cm" tips), as filled or stroked shapes.
-}
module Golem.Tikz.Arrows
  ( TipKind (..),
    Tip (..),
    tip,
    parseArrows,
    TipShape (..),
    tipShapes,
  )
where

import Data.Char (isSpace)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.Geometry

data TipKind
  = -- | the default @>@ (Computer Modern Rightarrow, as TikZ's @to@)
    KTo
  | KStealth
  | KLatex
  | KBar
  | KHooks
  | KImplies
  | KCircle
  | -- | tikz-cd's @cm to@: a To whose length is 6.2 line widths
    KCmTo
  | -- | tikz-cd's hook: Hooks with a width of 10.8 and a length of 3.6 line widths, one side
    KCmHook
  deriving stock (Eq, Show)

data Tip = Tip
  { tKind :: !TipKind,
    tLength :: !(Maybe Double),
    tWidth :: !(Maybe Double),
    tScale :: !Double,
    tReversed :: !Bool,
    tSwap :: !Bool,
    tHarpoon :: !Bool,
    tOpen :: !Bool
  }
  deriving stock (Eq, Show)

tip :: TipKind -> Tip
tip k = Tip k Nothing Nothing 1 False False False False

{- | The tips at the start and at the end of an arrow specification such as
@->@, @<->@, @|-|@, @-{Stealth[length=3mm]}@, @{Hooks}-{To}@, @->>@; the
default tip for @>@ and @<@.
-}
parseArrows :: TipKind -> Text -> Maybe ([Tip], [Tip])
parseArrows def t0 = do
  let t = T.strip t0
  (a, b) <- splitDash t
  s <- side True a
  e <- side False b
  pure (s, e)
  where
    splitDash t = go 0 (0 :: Int) (T.unpack t)
      where
        go i depth = \case
          [] -> Nothing
          c : cs
            | c == '{' || c == '[' -> go (i + 1) (depth + 1) cs
            | c == '}' || c == ']' -> go (i + 1) (depth - 1) cs
            | c == '-' && depth == 0 -> Just (T.take i t, T.drop (i + 1) t)
            | otherwise -> go (i + 1) depth cs
    side isStart s = items isStart (T.strip s)
    items isStart s
      | T.null s = Just []
      | otherwise = do
          (one, rest) <- item isStart s
          (one :) <$> items isStart (T.strip rest)
    item isStart s = case T.uncons s of
      Just ('{', _) ->
        let (inside, rest) = braced s
         in (,rest) <$> named isStart inside
      Just ('>', rest) -> Just ((tip def) {tReversed = isStart}, rest)
      Just ('<', rest) -> Just ((tip def) {tReversed = not isStart}, rest)
      Just ('|', rest) -> Just (tip KBar, rest)
      Just ('o', rest) | T.null rest || T.head rest `elem` ("<>|" :: String) -> Just ((tip KCircle) {tOpen = True}, rest)
      Just ('*', rest) -> Just (tip KCircle, rest)
      _ ->
        let (w, rest) = T.span (\c -> c /= '{' && c /= '>' && c /= '<' && c /= '|') s
         in (,rest) <$> named isStart w
    named _ w0 =
      let (nm, opts) = T.breakOn "[" (T.strip w0)
          base = case T.strip nm of
            "Stealth" -> Just KStealth
            "stealth" -> Just KStealth
            "Latex" -> Just KLatex
            "LaTeX" -> Just KLatex
            "latex" -> Just KLatex
            "To" -> Just KTo
            "to" -> Just KTo
            "Computer Modern Rightarrow" -> Just KTo
            "Bar" -> Just KBar
            "Hooks" -> Just KHooks
            "hooks" -> Just KHooks
            "Implies" -> Just KImplies
            "implies" -> Just KImplies
            "Circle" -> Just KCircle
            "cm to" -> Just KCmTo
            "cm hook" -> Just KCmHook
            "cm hook'" -> Just KCmHook
            "" -> Nothing
            _ -> Nothing
       in case base of
            Nothing -> Nothing
            Just k -> tipOpts ((tip k) {tSwap = "'" `T.isSuffixOf` T.strip nm}) (T.dropEnd 1 (T.drop 1 opts))
    tipOpts tp o = foldl (\acc kv -> acc >>= opt kv) (Just tp) (filter (not . T.null) (map T.strip (T.splitOn "," o)))
    opt kv tp =
      let (k, v0) = T.breakOn "=" kv
          v = T.strip (T.drop 1 v0)
       in case T.strip k of
            "length" -> (\x -> tp {tLength = Just x}) <$> dimen v
            "width" -> (\x -> tp {tWidth = Just x}) <$> dimen v
            "scale" -> (\x -> tp {tScale = x}) <$> number v
            "reversed" -> Just tp {tReversed = not (tReversed tp)}
            "swap" -> Just tp {tSwap = True}
            "harpoon" -> Just tp {tHarpoon = True}
            "left" -> Just tp {tHarpoon = True}
            "right" -> Just tp {tHarpoon = True, tSwap = True}
            "open" -> Just tp {tOpen = True}
            "round" -> Just tp
            "sharp" -> Just tp
            _ -> Nothing
    number v = case reads (T.unpack v) :: [(Double, String)] of
      [(x, "")] -> Just x
      _ -> Nothing
    dimen v =
      let (n, u) = T.span (\c -> not (isSpace c) && c `notElem` ("cmptin" :: String)) (T.strip v)
          k = case T.strip u of
            "pt" -> Just 1
            "mm" -> Just (72.27 / 25.4)
            "cm" -> Just (72.27 / 2.54)
            "in" -> Just 72.27
            "" -> Just 1
            _ -> Nothing
       in (*) <$> number n <*> k
    braced s = go (0 :: Int) "" (T.drop 1 s)
      where
        go depth acc t = case T.uncons t of
          Nothing -> (acc, "")
          Just (c, rest)
            | c == '}' && depth == 0 -> (acc, rest)
            | c == '}' -> go (depth - 1) (T.snoc acc c) rest
            | c == '{' -> go (depth + 1) (T.snoc acc c) rest
            | otherwise -> go depth (T.snoc acc c) rest

-- | A shape of a tip: filled, or stroked with a width and round caps.
data TipShape = Filled ![Seg] | Stroked !Double ![Seg]
  deriving stock (Eq, Show)

{- | The shapes of the tips at a path's end, the end point and the unit
direction out of the path; the line width and the inner width of a double
line (0 when single); how far to pull the line back.
-}
tipShapes :: Double -> Double -> P -> P -> [Tip] -> ([TipShape], Double)
tipShapes lw inner end u = go end 0
  where
    go _ back [] = ([], back)
    go at back (t : rest) =
      let (shapes, retract, extent) = one at t
          next = sub at (scaleP extent u)
          (more, back') = go next (back + extent) rest
       in (shapes <> more, if null rest then back + retract else back')
    n = (negate (snd u), fst u)
    -- a point of the tip's frame: x along u (0 at the tip), y along n
    frame origin swap (x, y) = add origin (add (scaleP x u) (scaleP (if swap then negate y else y) n))
    one at t =
      let sc = tScale t
          rev = tReversed t
       in case tKind t of
            KTo -> cm at t (sc * fromMaybe (1.6 + 2.2 * lw) (tLength t)) rev
            KCmTo -> cm at t (sc * fromMaybe (6.2 * lw) (tLength t)) rev
            KStealth ->
              let l = sc * fromMaybe (3 + 4.5 * lw) (tLength t)
                  w = sc * fromMaybe (0.75 * l) (tWidth t)
                  inset = 0.325 * l
                  f = frame at (tSwap t)
                  pts = if rev then [(-l, 0), (0, w / 2), (-inset, 0), (0, -(w / 2))] else [(0, 0), (-l, w / 2), (-l + inset, 0), (-l, -(w / 2))]
               in ([poly (tOpen t) (map f pts)], if rev then 0 else l - inset, l)
            KLatex ->
              let l = sc * fromMaybe (3 + 4.5 * lw) (tLength t)
                  w = sc * fromMaybe (0.75 * l) (tWidth t)
                  f = frame at (tSwap t)
                  base = if rev then 0 else -l
                  tipX = if rev then -l else 0
                  segs =
                    [ SMove (f (tipX, 0)),
                      SCurve (f (lerpX tipX base 0.5, 0.17 * w)) (f (lerpX tipX base 0.9, 0.42 * w)) (f (base, w / 2)),
                      SLine (f (base, -(w / 2))),
                      SCurve (f (lerpX tipX base 0.9, -(0.42 * w))) (f (lerpX tipX base 0.5, -(0.17 * w))) (f (tipX, 0)),
                      SClose
                    ]
               in ([if tOpen t then Stroked lw segs else Filled segs], if rev then 0 else 0.75 * l, l)
            KBar ->
              let w = sc * fromMaybe (3 + 4 * lw) (tWidth t)
                  f = frame at False
               in ([Stroked lw [SMove (f (-(lw / 2), w / 2)), SLine (f (-(lw / 2), -(w / 2)))]], 0, lw)
            KCircle ->
              let r = sc * maybe (1.2 + 1.5 * lw) (/ 2) (tLength t)
                  c = sub at (scaleP r u)
                  segs = circleSegs c id r
               in ([if tOpen t then Stroked lw segs else Filled segs], 2 * r, 2 * r)
            KHooks -> hooks at t (sc * fromMaybe (0.75 + 1.25 * lw) (tLength t)) (sc * fromMaybe (4 * (0.75 + 1.25 * lw)) (tWidth t))
            KCmHook -> hooks at t {tHarpoon = True} (sc * fromMaybe (3.6 * lw) (tLength t)) (sc * fromMaybe (10.8 * lw) (tWidth t))
            KImplies ->
              let outer = 2 * lw + inner
                  a = 0.25 * outer + 0.25 * inner
                  b = 0.5 * outer - 0.5 * inner
                  tipEnd = 2.06 * a + 0.5 * b
                  origin = sub at (scaleP tipEnd u)
                  f (x, y) = frame origin False (x + 0.06 * a, y)
                  segs =
                    [ SMove (f (-(1.4 * a), 2.65 * a)),
                      SCurve (f (-(0.75 * a), 1.25 * a)) (f (a, 0.05 * a)) (f (2 * a, 0)),
                      SCurve (f (a, -(0.05 * a))) (f (-(0.75 * a), -(1.25 * a))) (f (-(1.4 * a), -(2.65 * a)))
                    ]
               in ([Stroked b segs], tipEnd - 0.4 * a, tipEnd + 1.4 * a)
    lerpX a b k = a + (b - a) * k
    poly open pts = case pts of
      p : more -> let segs = SMove p : map SLine more <> [SClose] in if open then Stroked lw segs else Filled segs
      [] -> Filled []
    -- Computer Modern Rightarrow: two curves, stroked with round caps; its tip is half a line width before the end
    cm at t l rev =
      let w = 2.096774 * l
          a = l - lw
          b = w - lw
          origin = sub at (scaleP (lw / 2) u)
          f (x, y) = frame origin (tSwap t) (if rev then negate x - a else x, y)
          upper = [SMove (f (-a, 0.5 * b)), SCurve (f (-(0.81731 * a), 0.2 * b)) (f (-(0.41019 * a), 0.05833333 * b)) (f (0, 0))]
          lower = [SCurve (f (-(0.41019 * a), -(0.05833333 * b))) (f (-(0.81731 * a), -(0.2 * b))) (f (-a, -(0.5 * b)))]
          segs = if tHarpoon t then upper else upper <> lower
       in ([Stroked lw segs], if rev then lw / 2 else lw, a + lw)
    -- a hook: half an ellipse curling back from the line's end
    hooks at t l w =
      let f = frame at (not (tSwap t))
          ry = w / 4
          half sgn =
            [ SMove (f (0, 0)),
              SCurve (f (0.5523 * l, 0)) (f (l, sgn * (ry - 0.5523 * ry))) (f (l, sgn * ry)),
              SCurve (f (l, sgn * (ry + 0.5523 * ry))) (f (0.5523 * l, sgn * 2 * ry)) (f (0, sgn * 2 * ry))
            ]
          segs = if tHarpoon t then half 1 else half 1 <> half (-1)
       in ([Stroked lw segs], 0, 0)
