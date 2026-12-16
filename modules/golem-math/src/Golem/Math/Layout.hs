{- | PROTOTYPE (proto-math branch): the layout of the tree with the
OpenType MATH table. The rules are those of TeX's Appendix G as
remembered, put onto the MATH constants as MathML Core and LuaTeX do;
none of them has been checked against the TeXbook or LuaTeX here. Every
length is in em of the size of the formula; a glyph carries its own scale.
-}
module Golem.Math.Layout
  ( MathFont (..),
    Part (..),
    Item (..),
    Box (..),
    layoutInline,
    layoutInlinePieces,
    Gap (..),
    layoutDisplay,
    layoutRows,
    missingChars,
    moved,
  )
where

import Data.List (transpose)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Math.Symbols
import Golem.Math.Syntax

-- | One part of a glyph assembly, in em.
data Part = Part {pGlyph :: !Int, pStart :: !Rational, pEnd :: !Rational, pAdvance :: !Rational, pExtender :: !Bool}

{- | The font of the formula: the face number of the math font, its MATH
constants (raw values by index in hb_ot_math_constant_t) and per-glyph
queries in em, and the shaping of \text in the fonts of the role.
-}
data MathFont = MathFont
  { mfFace :: !Int,
    mfConstantRaw :: Int -> Int,
    mfUnitsPerEm :: !Int,
    -- | the glyph of a character at a script level (0, 1, 2: @ssty@)
    mfGlyph :: Int -> Char -> Maybe Int,
    -- | advance and ink box (xMin, yMin, xMax, yMax) of a glyph, em
    mfMetrics :: Int -> (Rational, (Rational, Rational, Rational, Rational)),
    mfItalic :: Int -> Rational,
    mfTopAccent :: Int -> Maybe Rational,
    mfVariants :: Bool -> Int -> [(Int, Rational)],
    mfAssembly :: Bool -> Int -> ([Part], Rational),
    mfMinOverlap :: Bool -> Rational,
    {- | the cut-in kern of a glyph at a corner (0 top right, 1 top left,
    2 bottom right, 3 bottom left) at a height above its baseline, em
    -}
    mfKern :: Int -> Int -> Rational -> Rational,
    -- | \text: face, glyph, advance and ink box of each glyph, em
    mfText :: Text -> [(Int, Int, Rational, (Rational, Rational, Rational, Rational))]
  }

data Item
  = -- | x, y (baseline, y up), scale, face, glyph
    IGlyph !Rational !Rational !Rational !Int !Int
  | -- | x, y of the bottom left, width, height
    IRule !Rational !Rational !Rational !Rational
  | -- | a character the font does not have
    IMissing !Char
  deriving stock (Eq, Show)

data Box = Box
  { bW :: !Rational,
    bH :: !Rational,
    bD :: !Rational,
    bItalic :: !Rational,
    bItems :: [Item],
    -- | the top accent attachment of a box of one glyph
    bAttach :: !(Maybe Rational),
    -- | whether the box is one character (TeX's rule 18a)
    bChar :: !Bool
  }
  deriving stock (Eq, Show)

emptyBox :: Box
emptyBox = Box 0 0 0 0 [] Nothing False

missingChars :: Box -> [Char]
missingChars b = [c | IMissing c <- bItems b]

moved :: Rational -> Rational -> [Item] -> [Item]
moved dx dy = map $ \case
  IGlyph x y s f g -> IGlyph (x + dx) (y + dy) s f g
  IRule x y w h -> IRule (x + dx) (y + dy) w h
  i -> i

data Env = Env {eFont :: MathFont, eStyle :: Style, eCramped :: Bool}

scaleOf :: Env -> Rational
scaleOf e = case eStyle e of
  SScript -> fromIntegral (mfConstantRaw (eFont e) 0) / 100
  SScriptScript -> fromIntegral (mfConstantRaw (eFont e) 1) / 100
  _ -> 1

level :: Env -> Int
level e = case eStyle e of SScript -> 1; SScriptScript -> 2; _ -> 0

-- | A MATH constant in em at the size of the style.
k :: Env -> Int -> Rational
k e i = scaleOf e * fromIntegral (mfConstantRaw (eFont e) i) / fromIntegral (mfUnitsPerEm (eFont e))

axis :: Env -> Rational
axis e = k e 5

isDisplay :: Env -> Bool
isDisplay e = eStyle e == SDisplay

supEnv, subEnv, numEnv, denEnv, crampedEnv :: Env -> Env
supEnv e = e {eStyle = smaller (eStyle e)}
subEnv e = (supEnv e) {eCramped = True}
numEnv e = e {eStyle = case eStyle e of SDisplay -> SText; SText -> SScript; _ -> SScriptScript}
denEnv e = (numEnv e) {eCramped = True}
crampedEnv e = e {eCramped = True}

smaller :: Style -> Style
smaller = \case SDisplay -> SScript; SText -> SScript; _ -> SScriptScript

-- | Inline math: text style.
layoutInline :: MathFont -> [Node] -> Box
layoutInline f = layoutList (Env f SText False) Nothing

-- | One display formula: display style.
layoutDisplay :: MathFont -> [Node] -> Box
layoutDisplay f = layoutList (Env f SDisplay False) Nothing

{- | The rows of an align: the columns of all rows aligned, right and
left in turn, every row box as wide as the widest (PROTOTYPE: the
alignment of amsmath as remembered, 2 em between column pairs).
-}
layoutRows :: MathFont -> [[[Node]]] -> [Box]
layoutRows f rows =
  let e = Env f SDisplay False
      cells = [[layoutList e Nothing (if odd j then NGroup [] : c else c) | (j, c) <- zip [0 :: Int ..] r] | r <- rows]
      ncols = maximum (1 : map length cells)
      widths = [maximum (0 : [bW c | r <- cells, Just c <- [nth j r]]) | j <- [0 .. ncols - 1]]
      pairGap = 2
      xs = scanl (\x (j, w) -> x + w + (if odd j then pairGap else 0)) 0 (zip [0 :: Int ..] widths)
      total = if null widths then 0 else last xs - (if odd (ncols - 1) then pairGap else 0)
      row r =
        let placed =
              [ moved (if odd j then x else x + w - bW c) 0 (bItems c)
              | (j, c, x, w) <- zip4 [0 :: Int ..] r xs widths
              ]
         in Box total (maximum (0 : map bH r)) (maximum (0 : map bD r)) 0 (concat placed) Nothing False
   in map row cells
  where
    nth j xs = listToMaybe (drop j xs)
    zip4 (a : as) (b : bs) (c : cs) (d : ds) = (a, b, c, d) : zip4 as bs cs ds
    zip4 _ _ _ _ = []

-- ------------------------------------------------------------------ lists

{- | A piece of a list: an atom, a kern, the glue TeX puts between two
atoms (its width, stretch and shrink), or a change of style (\\scriptstyle
and the rest), which the spaces after it follow.
-}
data Piece = PAtom !AtomClass !Box | PKern !Rational | PGlue !Rational !Rational !Rational | PStyle !Style

{- | The glue after a piece of inline math: its width, stretch, shrink
and the penalty of a line break before it (10000: none).
-}
data Gap = Gap {gapWidth :: !Rational, gapStretch :: !Rational, gapShrink :: !Rational, gapPenalty :: !Int}
  deriving stock (Eq, Show)

-- | A list of nodes: atoms, the spaces between them by TeX's table, and the size of \middle.
layoutList :: Env -> Maybe (Rational, Rational) -> [Node] -> Box
layoutList env middle nodes = hpack (spacedAtoms env middle nodes)

{- | PROTOTYPE (proto-math branch): inline math cut at each glue TeX puts
between the atoms of its top level (medmuskip and thickmuskip, which
stretch and shrink in the line), and after each relation and binary
operator, where TeX may break a line (TeXbook chapter 18, rule 20 of
Appendix G): after a relation at \\relpenalty 500 unless a relation
follows it, after a binary operator at \\binoppenalty 700; never at a
space nor anywhere inside a subformula (a group, \\left and \\right).
Each piece a box and the glue after it; the operator is not repeated on
the next line.
-}
layoutInlinePieces :: MathFont -> [Node] -> [(Box, Gap)]
layoutInlinePieces f nodes = go [] (spacedAtoms (Env f SText False) Nothing nodes)
  where
    noGap = Gap 0 0 0 10000
    go acc = \case
      [] -> [(hpack (reverse acc), noGap) | not (null acc)]
      PGlue w y z : rest
        | any isAtom acc -> (hpack (reverse acc), Gap w y z (breakAfter acc rest)) : go [] rest
      p@PAtom {} : rest
        | breakAfter [p] rest < 10000,
          not (startsWithGlue rest) ->
            (hpack (reverse (p : acc)), Gap 0 0 0 (breakAfter [p] rest)) : go [] rest
      p : rest -> go (p : acc) rest
    isAtom = \case PAtom {} -> True; _ -> False
    startsWithGlue = \case
      PGlue {} : _ -> True
      PStyle _ : more -> startsWithGlue more
      _ -> False
    -- the penalty after the last atom of the pieces before (latest first) with the rest after it
    breakAfter :: [Piece] -> [Piece] -> Int
    breakAfter before rest = case ([c | PAtom c _ <- before], [c | PAtom c _ <- rest]) of
      (Rel : _, next : _) | next /= Rel -> 500
      (Bin : _, _ : _) -> 700
      _ -> 10000

-- | The atoms of a list with the spaces between them.
spacedAtoms :: Env -> Maybe (Rational, Rational) -> [Node] -> [Piece]
spacedAtoms env middle nodes = spaced env (reclass (go env nodes))
  where
    go e = \case
      [] -> []
      NStyle s : rest -> PStyle s : go e {eStyle = s} rest
      NSpace mu : rest -> PKern (mu / 18 * scaleOf e) : go e rest
      NMiddle d : rest -> PAtom Rel (middleBox e d) : go e rest
      n : rest -> uncurry PAtom (atom e n) : go e rest
    middleBox e d = case middle of
      Just (h, dp) -> delimiter e d (cover e h dp)
      Nothing -> delimiter e d 0

hpack :: [Piece] -> Box
hpack = foldl step emptyBox
  where
    widen acc w = acc {bW = bW acc + w, bChar = False, bAttach = Nothing}
    step acc = \case
      PKern w -> widen acc w
      PGlue w _ _ -> widen acc w
      PStyle _ -> acc
      PAtom _ b ->
        Box
          (bW acc + bW b)
          (max (bH acc) (bH b))
          (max (bD acc) (bD b))
          (bItalic b)
          (bItems acc <> moved (bW acc) 0 (bItems b))
          Nothing
          False

{- | Rules 5 and 6 of Appendix G: a Bin with nothing to bind on its left or
right is an Ord.
-}
reclass :: [Piece] -> [Piece]
reclass = go Nothing
  where
    go prev = \case
      [] -> []
      PAtom Bin b : rest
        | maybe True (`elem` [Bin, Op, Rel, Open, Punct]) prev || nextIsEnd rest -> PAtom Ord b : go (Just Ord) rest
      PAtom c b : rest -> PAtom c b : go (Just c) rest
      p : rest -> p : go prev rest
    nextIsEnd rest = case [c | PAtom c _ <- rest] of
      [] -> True
      c : _ -> c `elem` [Rel, Close, Punct]

{- | The spaces between atoms by TeX's table (TeXbook chapter 18): 1 thin
(\\thinmuskip 3 mu, a kern), 2 medium (\\medmuskip 4 mu plus 2 mu minus
4 mu), 3 thick (\\thickmuskip 5 mu plus 5 mu, which does not shrink), the
last two glue; the negative entries only in display and text styles, by
the style at the atom on the right (a \\scriptstyle in the list changes it).
-}
spaced :: Env -> [Piece] -> [Piece]
spaced env = go (eStyle env) Nothing
  where
    go st prev = \case
      [] -> []
      PKern w : rest -> PKern w : go st prev rest
      PGlue w y z : rest -> PGlue w y z : go st prev rest
      PStyle s : rest -> PStyle s : go s prev rest
      PAtom c b : rest ->
        let e = env {eStyle = st}
            sc = scaleOf e
            gap = maybe 0 (\p -> space st p c) prev
            glue = case gap of
              2 -> [PGlue (4 / 18 * sc) (2 / 18 * sc) (4 / 18 * sc)]
              3 -> [PGlue (5 / 18 * sc) (5 / 18 * sc) 0]
              1 -> [PKern (3 / 18 * sc)]
              _ -> []
         in glue <> (PAtom c b : go st (Just c) rest)
    space st l r = case table l r of
      n | n < 0 -> if st >= SScript then 0 else negate n
      n -> n
    -- negative: only in display and text styles
    table :: AtomClass -> AtomClass -> Int
    table l r = case (l, r) of
      (Ord, Op) -> 1
      (Ord, Bin) -> -2
      (Ord, Rel) -> -3
      (Ord, Inner) -> -1
      (Op, Ord) -> 1
      (Op, Op) -> 1
      (Op, Rel) -> -3
      (Op, Inner) -> -1
      (Bin, Ord) -> -2
      (Bin, Op) -> -2
      (Bin, Open) -> -2
      (Bin, Inner) -> -2
      (Rel, Ord) -> -3
      (Rel, Op) -> -3
      (Rel, Open) -> -3
      (Rel, Inner) -> -3
      (Close, Op) -> 1
      (Close, Bin) -> -2
      (Close, Rel) -> -3
      (Close, Inner) -> -1
      (Punct, Ord) -> -1
      (Punct, Op) -> -1
      (Punct, Rel) -> -1
      (Punct, Open) -> -1
      (Punct, Close) -> -1
      (Punct, Punct) -> -1
      (Punct, Inner) -> -1
      (Inner, Ord) -> -1
      (Inner, Op) -> 1
      (Inner, Bin) -> -2
      (Inner, Rel) -> -3
      (Inner, Open) -> -1
      (Inner, Punct) -> -1
      (Inner, Inner) -> -1
      _ -> 0

-- ------------------------------------------------------------------ atoms

atom :: Env -> Node -> (AtomClass, Box)
atom e = \case
  NChar v c cls -> (cls, charBox e (styleChar v c))
  NGroup ns -> (Ord, (layoutList e Nothing ns) {bChar = False})
  NClass cls ns -> (cls, (layoutList e Nothing ns) {bChar = False})
  NOver cls base up lo -> (cls, limits e ((layoutList e Nothing base) {bChar = False}) up lo)
  NXArrow c below above -> (Rel, xArrow e c below above)
  NWideArrow c over body -> (Ord, wideArrow e c over body)
  NInfer name prems concl lbl -> (Ord, inference e name prems concl lbl)
  NScripts base sup sub -> scripted e base sup sub
  NFrac kind st num den -> (Inner, fraction (maybe e (\s -> e {eStyle = s}) st) kind num den)
  NSqrt idx body -> (Ord, radical e idx body)
  NLeftRight l body r -> (Inner, leftRight e l body r)
  NMiddle d -> (Rel, delimiter e d 0)
  -- \\big and the rest as plain.tex makes them: \\left and \\right around a box 8.5, 11.5, 14.5 or 17.5 pt tall at 10 pt
  NBig n cls d -> (cls, delimiter e d (cover e ([0.85, 1.15, 1.45, 1.75] !! max 0 (min 3 (n - 1)) * scaleOf e) 0))
  NBigOp c _ _ -> (Op, bigOp e c)
  NOpName t _ _ -> (Op, opName e t)
  NVariant v ns -> (Ord, layoutList e Nothing (map (restyle v) ns))
  NText t -> (Ord, textBox e t)
  NSpace mu -> (Ord, emptyBox {bW = mu / 18 * scaleOf e})
  NStyle _ -> (Ord, emptyBox)
  NAccent c stretch body -> (Ord, accent e c stretch body)
  NOverline body -> (Ord, overline e body)
  NUnderline body -> (Ord, underline e body)
  NMatrix kind rows -> (Inner, matrix e kind rows)
  -- the space a \\\\[dim] asks below its row (a display row): the row's strut depth and the gap
  NRowGap g -> (Ord, emptyBox {bD = 0.36 * scaleOf e + g})
  NPhantom w v body ->
    let b = layoutList e Nothing body
     in (Ord, emptyBox {bW = if w then bW b else 0, bH = if v then bH b else 0, bD = if v then bD b else 0})
  NError _ -> (Ord, textBox e "?")

restyle :: Variant -> Node -> Node
restyle v = \case
  -- PROTOTYPE: a hyphen in a sans-serif or monospace name (a rule name such as T-App) is a hyphen, not a minus
  NChar VNormal '\x2212' Bin | v `elem` [VSans, VMono] -> NChar v '-' Ord
  NChar VNormal c cls -> NChar v c cls
  NGroup ns -> NGroup (map (restyle v) ns)
  NClass cls ns -> NClass cls (map (restyle v) ns)
  NScripts b sup sub -> NScripts (restyle v b) (map (restyle v) <$> sup) (map (restyle v) <$> sub)
  n -> n

glyphBox :: Env -> Rational -> Int -> Box
glyphBox e s g =
  let f = eFont e
      (adv, (_, y0, _, y1)) = mfMetrics f g
   in Box (adv * s) (max 0 y1 * s) (max 0 (negate y0) * s) (mfItalic f g * s) [IGlyph 0 0 s (mfFace f) g] ((* s) <$> mfTopAccent f g) True

charBox :: Env -> Char -> Box
charBox e c = case mfGlyph (eFont e) (level e) c of
  Just g -> glyphBox e (scaleOf e) g
  Nothing -> emptyBox {bW = scaleOf e / 2, bItems = [IMissing c]}

textBox :: Env -> Text -> Box
textBox e t =
  let s = scaleOf e
      gs = mfText (eFont e) t
      step (x, items, h, d) (face, g, adv, (_, y0, _, y1)) = (x + adv * s, IGlyph x 0 s face g : items, max h (y1 * s), max d (negate y0 * s))
      (w, its, hh, dd) = foldl step (0, [], 0, 0) gs
   in emptyBox {bW = w, bH = hh, bD = dd, bItems = reverse its}

opName :: Env -> Text -> Box
opName e t = layoutList e Nothing [NChar VUpright c Ord | c <- T.unpack t, c /= ' '] `withGap` T.any (== ' ') t
  where
    withGap b _ = b {bChar = False}

-- ------------------------------------------------------------------ operators

{- | A large operator: in display style the first variant at least
displayOperatorMinHeight tall; centred on the axis (rule 13).
-}
bigOp :: Env -> Char -> Box
bigOp e c = case mfGlyph (eFont e) 0 c of
  Nothing -> charBox e c
  Just g ->
    let f = eFont e
        s = scaleOf e
        chosen
          | isDisplay e =
              let vs = mfVariants f True g
                  minH = k e 3
               in maybe (maybe g fst (lastMay vs)) fst (listToMaybe [v | v@(_, a) <- vs, a * s >= minH])
          | otherwise = g
        b = glyphBox e s chosen
        shift = axis e - (bH b - bD b) / 2
     in -- rule 13 boxes the operator: its scripts go by the box (rule 18a's other case)
        b {bH = bH b + shift, bD = bD b - shift, bItems = moved 0 shift (bItems b), bChar = False}

headOr :: [[Box]] -> [Box]
headOr = \case
  r : _ -> r
  [] -> []

lastMay :: [a] -> Maybe a
lastMay [] = Nothing
lastMay xs = Just (last xs)

limitsOf :: Env -> Node -> Bool
limitsOf e = \case
  NBigOp _ d l -> fromMaybe (d && isDisplay e) l
  NOpName _ d l -> fromMaybe (d && isDisplay e) l
  -- PROTOTYPE: \\varprojlim and the other operators built of a group take limits in display style
  NClass Op _ -> isDisplay e
  _ -> False

scripted :: Env -> Node -> Maybe [Node] -> Maybe [Node] -> (AtomClass, Box)
scripted e baseNode sup sub =
  let (cls, base) = atom e baseNode
   in if limitsOf e baseNode then (cls, limits e base sup sub) else (cls, attachScripts' (isBigOp baseNode) e base sup sub)
  where
    isBigOp = \case
      NBigOp {} -> True
      _ -> False

-- | Limits above and below (rule 13a, with the MATH limit constants).
limits :: Env -> Box -> Maybe [Node] -> Maybe [Node] -> Box
limits e base sup sub =
  let up = layoutList (supEnv e) Nothing <$> sup
      lo = layoutList (subEnv e) Nothing <$> sub
      upShift u = bH base + max (k e 18 + bD u) (k e 19)
      loShift l = bD base + max (k e 20 + bH l) (k e 21)
      w = maximum (bW base : map bW (catMaybes' [up, lo]))
      ic = bItalic base
      centre b = (w - bW b) / 2
      items =
        moved (centre base) 0 (bItems base)
          <> maybe [] (\u -> moved (centre u + ic / 2) (upShift u) (bItems u)) up
          <> maybe [] (\l -> moved (centre l - ic / 2) (negate (loShift l)) (bItems l)) lo
   in Box w (maybe (bH base) (\u -> upShift u + bH u) up) (maybe (bD base) (\l -> loShift l + bD l) lo) 0 items Nothing False

catMaybes' :: [Maybe a] -> [a]
catMaybes' xs = [x | Just x <- xs]

{- | Scripts (rule 18) with the cut-in kerning of the MATH table
(MathKernInfo). PROTOTYPE: the rule is the OpenType one as remembered,
not checked against the specification: a superscript's kern is the sum of
the base's top-right kern and the script's bottom-left kern, taken at the
base's top and at the script's bottom, the larger (less cutting) of the
two; a subscript's the base's bottom-right and the script's top-left, at
the base's bottom and the script's top. Only a base of one glyph and the
first glyph of the script are kerned; the italic correction still moves
the superscript.
-}

{- | Scripts, for a large operator or not (see the next comment). A large operator's
italic correction does not move its superscript, which goes at its
advance; its subscript goes that much left of the advance (the OpenType
MATH convention for operators without limits, as Word and LuaTeX's
OpenType mode set them; STIX Two Math's display integral has an advance
of 1.032 em and an italic correction of 0.540 em).
-}
attachScripts' :: Bool -> Env -> Box -> Maybe [Node] -> Maybe [Node] -> Box
attachScripts' op e base sup sub =
  let up = layoutList (supEnv e) Nothing <$> sup
      lo = layoutList (subEnv e) Nothing <$> sub
      simple = bChar base
      v0 = if simple then 0 else bH base - k e 14
      u0 = if simple then 0 else bD base + k e 10
      supUp sb0 = maximum [v0, if eCramped e then k e 12 else k e 11, bD sb0 + k e 13]
      subDown l = maximum [u0, k e 8, bH l - k e 9]
      (v, u) = case (up, lo) of
        (Just su, Just sb) ->
          let v1 = supUp su
              u1 = max u0 (k e 8)
              gap = (v1 - bD su) - (bH sb - u1)
              -- too close: lift the superscript until its bottom reaches
              -- superscriptBottomMaxWithSubscript, then lower the subscript
              lift = if gap < k e 15 then max 0 (min (k e 15 - gap) (k e 16 - (v1 - bD su))) else 0
              drop' = max 0 (k e 15 - gap - lift)
           in (v1 + lift, u1 + drop')
        (Just su, Nothing) -> (supUp su, 0)
        (Nothing, Just sb) -> (0, subDown sb)
        (Nothing, Nothing) -> (0, 0)
      supX su = bW base + (if op then 0 else bItalic base) + supKern su
      subX sb = bW base - (if op then bItalic base else 0) + subKern sb
      supKern su =
        let bottom = v - bD su
         in kernAt [bH base, bottom] (\h -> cornerOf True 0 base h + cornerOf False 3 su (h - v))
      subKern sb =
        let top = bH sb - u
         in kernAt [negate (bD base), top] (\h -> cornerOf True 2 base h + cornerOf False 1 sb (h + u))
      kernAt hs f = maximum (map f hs)
      w = maximum (bW base : catMaybes' [(\su -> supX su + bW su) <$> up, (\sb -> subX sb + bW sb) <$> lo]) + k e 17
      items =
        bItems base
          <> maybe [] (\su -> moved (supX su) v (bItems su)) up
          <> maybe [] (\sb -> moved (subX sb) (negate u) (bItems sb)) lo
      -- the kern of the last glyph of the base (right corners) or the first
      -- glyph of a script (left corners) at a height above the box's baseline
      cornerOf right corner b h = case (right, bItems b) of
        (True, [IGlyph _ y s face g]) | bChar b, face == mfFace (eFont e) -> s * mfKern (eFont e) g corner ((h - y) / s)
        (False, IGlyph 0 y s face g : _) | face == mfFace (eFont e) -> s * mfKern (eFont e) g corner ((h - y) / s)
        _ -> 0
   in Box
        w
        (maximum (bH base : catMaybes' [(\su -> v + bH su) <$> up]))
        (maximum (bD base : catMaybes' [(\sb -> bD sb + u) <$> lo]))
        0
        items
        Nothing
        False

-- ------------------------------------------------------------------ fractions

{- | A fraction (rule 15 with the MATH fraction constants), with
\nulldelimiterspace (1.2 pt at 10 pt: 0.12 em) on each side as TeX puts it.
-}
fraction :: Env -> FracKind -> [Node] -> [Node] -> Box
fraction e kind numN denN =
  let num = layoutList (numEnv e) Nothing numN
      den = layoutList (denEnv e) Nothing denN
      d = isDisplay e
      pad = 0.12 * scaleOf e
      w = max (bW num) (bW den)
      (u, v, ruleItems) = case kind of
        FracRule ->
          let t = k e 38
              a = axis e
              u0 = max (k e (if d then 33 else 32)) (a + t / 2 + k e (if d then 37 else 36) + bD num)
              v0 = max (k e (if d then 35 else 34)) (bH den + k e (if d then 40 else 39) + t / 2 - a)
           in (u0, v0, [IRule pad (a - t / 2) w t])
        FracNoRule ->
          let u0 = k e (if d then 23 else 22)
              v0 = k e (if d then 25 else 24)
              gapMin = k e (if d then 27 else 26)
              gap = (u0 - bD num) - (bH den - v0)
              extra = if gap < gapMin then (gapMin - gap) / 2 else 0
           in (u0 + extra, v0 + extra, [])
      items = moved (pad + (w - bW num) / 2) u (bItems num) <> moved (pad + (w - bW den) / 2) (negate v) (bItems den) <> ruleItems
   in Box (w + 2 * pad) (u + bH num) (v + bD den) 0 items Nothing False

-- ------------------------------------------------------------------ radicals

radical :: Env -> Maybe [Node] -> [Node] -> Box
radical e idx bodyN =
  let body = layoutList (crampedEnv e) Nothing bodyN
      t = k e 51
      gap = k e (if isDisplay e then 50 else 49)
      target = bH body + bD body + gap + t
      sign = stretched e True '√' target
      total = bH sign + bD sign
      clearance = gap + max 0 (total - target) / 2
      ruleTop = bH body + clearance + t
      shift = ruleTop - bH sign
      signBottom = shift - bD sign
      index = layoutList (e {eStyle = SScriptScript, eCramped = False}) Nothing <$> idx
      (before, indexItems, indexH) = case index of
        Nothing -> (0, [], 0)
        Just ib ->
          let raise = fromIntegral (mfConstantRaw (eFont e) 55) / 100 * total
              kb = k e 53
              ka = k e 54
              y = signBottom + raise + bD ib
           in (max 0 (kb + bW ib + ka), moved kb y (bItems ib), y + bH ib)
      signX = before
      bodyX = signX + bW sign
      items = moved signX shift (bItems sign) <> [IRule bodyX (ruleTop - t) (bW body) t] <> moved bodyX 0 (bItems body) <> indexItems
   in Box (bodyX + bW body) (max indexH (ruleTop + k e 52)) (max (bD body) (negate signBottom)) 0 items Nothing False

-- ------------------------------------------------------------------ delimiters

-- | The size a delimiter must cover around the axis (rule 19: \delimiterfactor 901, \delimitershortfall 5 pt).
cover :: Env -> Rational -> Rational -> Rational
cover e h d =
  let delta = max (h - axis e) (d + axis e)
   in maximum [delta * 2 * 901 / 1000, 2 * delta - 0.5 * scaleOf e, k e 2]

leftRight :: Env -> Maybe Char -> [Node] -> Maybe Char -> Box
leftRight e l bodyN r =
  let first = layoutList e Nothing bodyN
      size = cover e (bH first) (bD first)
      body = if hasMiddle bodyN then layoutList e (Just (bH first, bD first)) bodyN else first
      open = delimiter e l size
      close = delimiter e r size
   in hpack [PAtom Open open, PAtom Ord body, PAtom Close close]
  where
    hasMiddle = any (\case NMiddle _ -> True; _ -> False)

-- | A delimiter of at least a size, centred on the axis; the null delimiter is 0.12 em wide.
delimiter :: Env -> Maybe Char -> Rational -> Box
delimiter e mc size = case mc of
  Nothing -> emptyBox {bW = 0.12 * scaleOf e}
  Just c ->
    let b = stretched e True c size
        shift = axis e - (bH b - bD b) / 2
     in if size <= 0 then charBox e c else b {bH = bH b + shift, bD = bD b - shift, bItems = moved 0 shift (bItems b), bChar = False}

{- | A glyph stretched along a direction to at least a size: the first
size variant that reaches it, else the assembly, else the largest variant.
Vertical: the box on the glyph's own baseline; horizontal: the advance.
-}
stretched :: Env -> Bool -> Char -> Rational -> Box
stretched e vertical c size = case mfGlyph (eFont e) 0 c of
  Nothing -> charBox e c
  Just g ->
    let f = eFont e
        s = scaleOf e
        vs = mfVariants f vertical g
        (parts, ic) = mfAssembly f vertical g
     in case [v | (v, a) <- vs, a * s >= size] of
          v : _ -> glyphBox e s v
          []
            | not (null parts) -> assemble e vertical parts (ic * s) size
            | Just (v, _) <- lastMay vs -> glyphBox e s v
            | otherwise -> glyphBox e s g

{- | An assembly: the extenders repeated the fewest times that reach the
size, the overlaps equal and at least the minimum connector overlap.
PROTOTYPE: vertical parts are stacked by the bottom of their ink; the
overlap is not capped by each joint's connector lengths.
-}
assemble :: Env -> Bool -> [Part] -> Rational -> Rational -> Box
assemble e vertical parts ic size =
  let f = eFont e
      s = scaleOf e
      minO = mfMinOverlap f vertical * s
      expandWith r = concat [if pExtender p then replicate r p else [p] | p <- parts]
      sizeOf qs = sum (map ((* s) . pAdvance) qs) - fromIntegral (max 0 (length qs - 1)) * minO
      reps = fromMaybe 200 (listToMaybe [r | r <- [0 .. 200], sizeOf (expandWith r) >= size])
      ps = expandWith reps
      n = length ps
      sumAdv = sum (map ((* s) . pAdvance) ps)
      overlap = if n <= 1 then 0 else max minO ((sumAdv - size) / fromIntegral (n - 1))
      total = sumAdv - fromIntegral (max 0 (n - 1)) * overlap
      offsets = scanl (\o p -> o + pAdvance p * s - overlap) 0 ps
      place (o, p) =
        let (_, (x0, y0, _, _)) = mfMetrics f (pGlyph p)
         in if vertical then IGlyph 0 (o - y0 * s) s (mfFace f) (pGlyph p) else IGlyph (o - min 0 x0 * s) 0 s (mfFace f) (pGlyph p)
      items = map place (zip offsets ps)
      width = maximum (0 : [fst (mfMetrics f (pGlyph p)) * s | p <- ps])
   in if vertical
        then Box width total 0 ic items Nothing False
        else Box total (maximum (0 : [let (_, (_, _, _, y1)) = mfMetrics f (pGlyph p) in y1 * s | p <- ps])) 0 0 items Nothing False

-- ------------------------------------------------------------------ arrows and inference rules

{- | PROTOTYPE: an extensible arrow (amsmath's \\xrightarrow): the arrow
stretched to its texts and 0.5 em more on each side, at least 1 em, the
texts in script style centred above and below it.
-}
xArrow :: Env -> Char -> Maybe [Node] -> [Node] -> Box
xArrow e c below above =
  let up = layoutList (supEnv e) Nothing above
      lo = layoutList (subEnv e) Nothing <$> below
      s = scaleOf e
      w = max s (maximum (bW up : map bW (catMaybes' [lo])) + s)
      arrow = (stretched e False c w) {bChar = False}
      centred = arrow {bW = max w (bW arrow)}
      gap = 0.15 * s
   in limitsWith gap e centred (if null above then Nothing else Just up) lo

{- | PROTOTYPE: an arrow as wide as its body over it (\\overrightarrow) or
under it (\\underleftarrow), 0.1 em from it.
-}
wideArrow :: Env -> Char -> Bool -> [Node] -> Box
wideArrow e c over bodyN =
  let body = layoutList e Nothing bodyN
      arrow = (stretched e False c (bW body)) {bChar = False}
      w = max (bW body) (bW arrow)
      gap = 0.1 * scaleOf e
      bodyItems = moved ((w - bW body) / 2) 0 (bItems body)
   in if over
        then let y = bH body + gap + bD arrow in Box w (y + bH arrow) (bD body) 0 (bodyItems <> moved ((w - bW arrow) / 2) y (bItems arrow)) Nothing False
        else let y = bD body + gap + bH arrow in Box w (bH body) (y + bD arrow) 0 (bodyItems <> moved ((w - bW arrow) / 2) (negate y) (bItems arrow)) Nothing False

-- | Boxes above and below a base, a fixed gap from it, centred on it.
limitsWith :: Rational -> Env -> Box -> Maybe Box -> Maybe Box -> Box
limitsWith gap _ base up lo =
  let w = maximum (bW base : map bW (catMaybes' [up, lo]))
      centre b = (w - bW b) / 2
      upY u = bH base + gap + bD u
      loY l = bD base + gap + bH l
      items =
        moved (centre base) 0 (bItems base)
          <> maybe [] (\u -> moved (centre u) (upY u) (bItems u)) up
          <> maybe [] (\l -> moved (centre l) (negate (loY l)) (bItems l)) lo
   in Box w (maybe (bH base) (\u -> upY u + bH u) up) (maybe (bD base) (\l -> loY l + bD l) lo) 0 items Nothing False

{- | PROTOTYPE: an inference rule (mathpartir's \\inferrule, proof.sty's
\\infer, bussproofs): the premises side by side 2 em apart on one
baseline, a rule of the fraction rule's thickness as wide as the wider of
the premises and the conclusion, the conclusion under it; 0.25 em
between the rule and each side. The box's baseline is the conclusion's,
so that rules stacked as premises stand on one baseline. The name in
script style left of the rule, a label right of it.
-}
inference :: Env -> Maybe [Node] -> [[Node]] -> [Node] -> Maybe [Node] -> Box
inference e name premsN conclN lbl =
  let s = scaleOf e
      prems = [layoutList e Nothing p | p <- premsN]
      quad2 = 2 * s
      premW = sum (map bW prems) + quad2 * fromIntegral (max 0 (length prems - 1))
      premH = maximum (0 : map bH prems)
      premD = maximum (0 : map bD prems)
      concl = layoutList e Nothing conclN
      t = k e 38
      gap = 0.25 * s
      ruleW = max premW (bW concl)
      nameB = layoutList (supEnv e) Nothing <$> name
      lblB = layoutList (supEnv e) Nothing <$> lbl
      left = maybe 0 (\b -> bW b + gap) nameB
      w = left + ruleW + maybe 0 (\b -> gap + bW b) lblB
      ruleY = bH concl + gap
      premY = ruleY + t + gap + (if null prems then 0 else premD)
      premX0 = left + (ruleW - premW) / 2
      premXs = scanl (\x b -> x + bW b + quad2) premX0 prems
      labelAt b x = moved x (ruleY + t / 2 - (bH b - bD b) / 2) (bItems b)
      items =
        concat [moved x premY (bItems b) | (b, x) <- zip prems premXs]
          <> [IRule left ruleY ruleW t]
          <> moved (left + (ruleW - bW concl) / 2) 0 (bItems concl)
          <> maybe [] (`labelAt` 0) nameB
          <> maybe [] (\b -> labelAt b (left + ruleW + gap)) lblB
   in Box w (if null prems then ruleY + t else premY + premH) (bD concl) 0 items Nothing False

-- ------------------------------------------------------------------ accents and bars

{- | An accent over its base: attached at the top accent attachment
points, raised by what the base has over accentBaseHeight.
-}
accent :: Env -> Char -> Bool -> [Node] -> Box
accent e c stretch bodyN =
  let base = layoutList (crampedEnv e) Nothing bodyN
      baseOne = case bodyN of
        [NChar v ch _] -> Just (charBox (crampedEnv e) (styleChar v ch))
        _ -> Nothing
      attachBase = fromMaybe (bW base / 2) (baseOne >>= bAttach)
      acc = if stretch then stretched e False c (bW base) else charBox e c
      f = eFont e
      s = scaleOf e
      (accInkL, accInkR, accTop) = case bItems acc of
        [IGlyph _ _ _ _ g] -> let (_, (x0, _, x1, y1)) = mfMetrics f g in (x0 * s, x1 * s, y1 * s)
        _ -> (0, bW acc, bH acc)
      attachAcc = case bItems acc of
        [IGlyph _ _ _ _ g] -> fromMaybe ((accInkL + accInkR) / 2) ((* s) <$> mfTopAccent f g)
        _ -> bW acc / 2
      raise = max 0 (bH base - k e 6)
      dx = attachBase - attachAcc
      items = bItems base <> moved dx raise (bItems acc)
   in Box (bW base) (max (bH base) (raise + accTop)) (bD base) (bItalic base) items Nothing False

overline :: Env -> [Node] -> Box
overline e bodyN =
  let body = layoutList (crampedEnv e) Nothing bodyN
      t = k e 44
      y = bH body + k e 43
   in body {bH = y + t + k e 45, bItems = bItems body <> [IRule 0 y (bW body) t], bChar = False, bAttach = Nothing}

underline :: Env -> [Node] -> Box
underline e bodyN =
  let body = layoutList e Nothing bodyN
      t = k e 47
      y = negate (bD body + k e 46 + t)
   in body {bD = negate y + k e 48, bItems = bItems body <> [IRule 0 y (bW body) t], bChar = False, bAttach = Nothing}

-- ------------------------------------------------------------------ matrices

{- | A matrix: cells in text style (display style for aligned and
gathered, script style for smallmatrix), centred columns 1 em apart, rows
on a strut of 0.84 em and 0.36 em (PROTOTYPE: amsmath's \arraycolsep and
the strut of 12 pt baselines as remembered), centred on the axis.
-}
matrix :: Env -> MatrixKind -> [[[Node]]] -> Box
matrix e kind rows =
  let cellEnv = case kind of
        MAligned -> e {eStyle = SDisplay}
        MGathered -> e {eStyle = SDisplay}
        MSmall -> e {eStyle = SScript}
        _ -> e {eStyle = if eStyle e == SDisplay then SText else eStyle e}
      s = scaleOf cellEnv
      -- the space a \\\\[dim] asks below a row, taken out of its cells
      gaps = [sum [g | c <- r, NRowGap g <- c] | r <- rows]
      noGap = filter (\case NRowGap _ -> False; _ -> True)
      cells = [[layoutList cellEnv Nothing (if kind == MAligned && odd j then NGroup [] : noGap c else noGap c) | (j, c) <- zip [0 :: Int ..] r] | r <- rows]
      ncols = maximum (1 : map length cells)
      cols = transpose cells
      widths = take ncols (map (maximum . (0 :) . map bW) cols <> repeat 0)
      gapAfter j = case kind of
        MAligned -> if odd j then 2 else 0
        MCases -> 1
        MSmall -> 0.5 * s
        _ -> 1
      xs = scanl (\x (j, w) -> x + w + gapAfter j) 0 (zip [0 :: Int ..] widths)
      width = if null widths then 0 else last xs - gapAfter (ncols - 1)
      jot = if kind `elem` [MAligned, MGathered] then 0.3 else 0
      -- the strut of a row: 0.7 and 0.3 of a 12 pt baselineskip at 10 pt,
      -- stretched by 1.2 in cases as amsmath does (from memory)
      stretch = if kind == MCases then 1.2 else 1
      rowH r = maximum (0.84 * s * stretch : map bH r)
      rowD r = maximum (0.36 * s * stretch : map bD r)
      -- TeX's rows: the struts' pitch, or the rows' own height and depth and
      -- \\lineskip (1 pt at 10 pt) when they do not fit in it; then the jot
      -- and the \\\\[dim] of the row above
      pitch = 1.2 * s * stretch
      lineskip = 0.1 * s
      step prev r = let need = rowD prev + rowH r in (if need > pitch then need + lineskip else pitch)
      steps = [step prev r + jot + g | (prev, r, g) <- zip3 cells (drop 1 cells) gaps]
      total = rowH (headOr cells) + sum steps + maybe 0 rowD (lastMay cells)
      top = axis e + total / 2
      baselines = scanl (-) (top - rowH (headOr cells)) steps
      align j w c = case kind of
        MAligned -> if odd j then 0 else w - bW c
        MCases -> 0
        _ -> (w - bW c) / 2
      items = concat [moved (x + align j w c) y (bItems c) | (r, y) <- zip cells baselines, (j, c, x, w) <- zip4' [0 :: Int ..] r xs widths]
      body = Box width top (total - top) 0 items Nothing False
      wrap l r = hpack [PAtom Open (delimiter e l size), PAtom Ord body, PAtom Close (delimiter e r size)]
      size = cover e (bH body) (bD body)
   in case kind of
        MParen -> wrap (Just '(') (Just ')')
        MBracket -> wrap (Just '[') (Just ']')
        MBrace -> wrap (Just '{') (Just '}')
        MVert -> wrap (Just '|') (Just '|')
        MDoubleVert -> wrap (Just '‖') (Just '‖')
        MCases -> hpack [PAtom Open (delimiter e (Just '{') size), PKern 0.2, PAtom Ord body, PAtom Close (delimiter e Nothing size)]
        _ -> body
  where
    zip4' (a : as) (b : bs) (c : cs) (d : ds) = (a, b, c, d) : zip4' as bs cs ds
    zip4' _ _ _ _ = []
