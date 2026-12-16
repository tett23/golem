{- | The math font from the loaded fonts, and the boxes of inline and display
formulas (root ADR 0640, root ADR 0643).

The math glyphs and OpenType @MATH@ table come from the Latin face of the
@[fonts.math]@ role; @\\text{...}@ runs are shaped in the surrounding role.
-}
module Golem.Typeset.Math
  ( mathFontOf,
    inlineMathBox,
    displayMathRows,
    mathMetricsEm,
    displayMathKey,
    phantomKey,
    numberKey,
    isDisplayKey,
    displayRowPosition,
    mathAltText,
    mathSourceText,
    inlineMathPieces,
    isPhantomKey,
    isNumberKey,
  )
where

import Data.Maybe (fromMaybe, isJust, listToMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (MathExpr, MathRow (..))
import Golem.Font
import Golem.Math.Layout
import Golem.Math.Syntax (Node (NText), mathExprToNodes, mathExprToTex)
import Golem.Typeset.Fonts
import Text.Read (readMaybe)

-- | The math font, if the role @math@ has a Latin face with an OpenType @MATH@ table.
mathFontOf :: LoadedFonts -> Text -> Maybe MathFont
mathFontOf fonts role = do
  face <- listToMaybe [shFace g | g <- lfShape fonts (Shaping "math" False [] False) "x"]
  font <- lfFontOf fonts face
  table <- fontMathTable font
  let upem = fontUnitsPerEm font
      em :: Int -> Rational
      em v = toInteger v % toInteger upem
      glyphOf lvl c =
        case shapeUnits font (ShapeRequest (T.singleton c) "Zmth" "" Horizontal ["ssty=" <> T.pack (show lvl) | lvl > 0]) of
          [(g, _, _)] | g /= 0 -> Just g
          _ -> Nothing
      metrics g = case glyphMetrics font g of
        Just m -> let (x0, y0, x1, y1) = gmBBox m in (em (gmAdvance m), (em x0, em y0, em x1, em y1))
        Nothing -> (0, (0, 0, 0, 0))
      textGlyphs t =
        [ (shFace s, shGlyph s, shAdvance s, fromMaybe (0, 0, 0, 0) (lfInkBox fonts (shFace s) (shGlyph s)))
        | s <- lfShape fonts (Shaping role False [] False) t
        ]
  pure
    MathFont
      { mfFace = face,
        mfConstantRaw = mtConstant table,
        mfUnitsPerEm = upem,
        mfGlyph = glyphOf,
        mfMetrics = metrics,
        mfItalic = em . mtItalics table,
        mfTopAccent = fmap em . mtTopAccent table,
        mfVariants = \v g -> [(x, em a) | (x, a) <- mtVariants table v g],
        mfAssembly = \v g ->
          let (ps, ic) = mtAssembly table v g
           in ([Part (mpGlyph p) (em (mpStart p)) (em (mpEnd p)) (em (mpAdvance p)) (mpExtender p) | p <- ps], em ic),
        mfMinOverlap = em . mtMinOverlap table,
        mfKern = \g corner h -> em (mtKern table g corner (round (h * fromIntegral upem))),
        mfText = textGlyphs
      }

-- | Key for one row of a display formula carried through line breaking.
displayMathKey :: Int -> Text -> [MathRow] -> Text
displayMathKey i env rows =
  "\0d\0" <> T.pack (show (i, env, map mathRowCells rows, tex))
  where
    tex = T.intercalate " \\\\ " [T.intercalate " & " (map mathExprToTex (mathRowCells r)) | r <- rows]

displayRowOf :: Text -> Maybe (Int, Text, [[MathExpr]], Text)
displayRowOf t = T.stripPrefix "\0d\0" t >>= readMaybe . T.unpack

-- | Key for an empty box as wide as a text in the surrounding role.
phantomKey :: Text -> Text
phantomKey t = "\0p\0" <> t

phantomOf :: Text -> Maybe Text
phantomOf = T.stripPrefix "\0p\0"

-- | Whether a box key is a phantom box ('phantomKey').
isPhantomKey :: Text -> Bool
isPhantomKey = isJust . phantomOf

-- | Key for a row number box of a display formula.
numberKey :: Text -> Text -> Text
numberKey widest n = "\0n\0" <> T.pack (show (widest, n))

numberOf :: Text -> Maybe (Text, Text)
numberOf t = T.stripPrefix "\0n\0" t >>= readMaybe . T.unpack

-- | Whether a box key is a display row number ('numberKey').
isNumberKey :: Text -> Bool
isNumberKey = isJust . numberOf

-- | Key for a piece of inline math cut for line breaking.
pieceKey :: Int -> MathExpr -> Text
pieceKey i expr = "\0i\0" <> T.pack (show (i, expr))

pieceOf :: Text -> Maybe (Int, MathExpr)
pieceOf t = T.stripPrefix "\0i\0" t >>= readMaybe . T.unpack

-- | Pieces of an inline math expression for line breaking, in em.
inlineMathPieces :: MathFont -> MathExpr -> [(Text, Rational, (Rational, Rational, Rational), Int)]
inlineMathPieces f expr =
  case layoutInlinePieces f (mathExprToNodes expr) of
    [] -> [(pieceKey 0 expr, 0, (0, 0, 0), 10000)]
    ps -> [(pieceKey i expr, bW b, (gapWidth g, gapStretch g, gapShrink g), gapPenalty g) | (i, (b, g)) <- zip [0 ..] ps]

-- | Row index (0-based) and total row count of a display key.
displayRowPosition :: Text -> Maybe (Int, Int)
displayRowPosition t = do
  (i, _, rows, _) <- displayRowOf t
  pure (i, length rows)

-- | Whether a box key is a row of a display formula.
isDisplayKey :: Text -> Bool
isDisplayKey = isJust . displayRowOf

-- | The @/Alt@ text of a @Formula@ structure element: expanded TeX, empty for non-math display parts.
mathAltText :: Text -> Text
mathAltText t
  | isJust (numberOf t) = ""
  | isJust (phantomOf t) = ""
  | otherwise = mathSourceText t

-- | The @ActualText@ of a math box: expanded TeX on the first piece/row, empty on continuations.
mathSourceText :: Text -> Text
mathSourceText t
  | Just _ <- phantomOf t = ""
  | Just (_, n) <- numberOf t = n
  | Just (i, expr) <- pieceOf t = if i == 0 then mathExprToTex expr else ""
  | Just (0, _, _, tex) <- displayRowOf t = tex
  | Just _ <- displayRowOf t = ""
  | otherwise = t

-- | The laid-out box of an inline math piece or display row.
inlineMathBox :: MathFont -> Text -> Box
inlineMathBox f t
  | Just x <- phantomOf t = Box (sum [a | (_, _, a, _) <- mfText f x]) 0 0 0 [] Nothing False
  | Just (w, n) <- numberOf t =
      let width = sum [a | (_, _, a, _) <- mfText f w]
          b = layoutInline f [NText n]
       in b {bW = width, bItems = moved (width - bW b) 0 (bItems b)}
  | Just (i, expr) <- pieceOf t =
      maybe (layoutInline f []) fst (listToMaybe (drop i (layoutInlinePieces f (mathExprToNodes expr))))
  | Just (i, env, rows, _) <- displayRowOf t =
      let boxes = layoutDisplayCells f env rows
       in fromMaybe (layoutInline f []) (listToMaybe (drop i boxes))
  | otherwise = layoutInline f []

layoutDisplayCells :: MathFont -> Text -> [[MathExpr]] -> [Box]
layoutDisplayCells f env rows = case rows of
  [cell] | [single] <- cell -> [layoutDisplay f (mathExprToNodes single)]
  _ | env == "gather" || env == "gather*" -> [layoutDisplay f (concatMap mathExprToNodes cell) | cell <- rows]
  _ -> layoutRows f (map (map mathExprToNodes) rows)

-- | The laid-out rows of a display formula: each box paired with its numbering flag, tag, and label.
displayMathRows :: MathFont -> Text -> [MathRow] -> [(Box, Bool, Maybe Text, Maybe Text)]
displayMathRows f env rows =
  let boxes = layoutDisplayCells f env (map mathRowCells rows)
   in [(b, mathRowNumbered r, mathRowTag r, mathRowLabel r) | (b, r) <- zip boxes rows]

-- | Width, height, and depth of a box in em.
mathMetricsEm :: Box -> (Rational, Rational, Rational)
mathMetricsEm b = (bW b, bH b, bD b)
