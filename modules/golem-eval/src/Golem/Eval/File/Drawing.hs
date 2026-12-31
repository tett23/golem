{- | Validate a layout drawing returned by Emet and resolve its paint
against the styles visible at the call (root ADR 0579). The formulas of
its labels are read with the macros of style.toml (root ADR 0808).
-}
module Golem.Eval.File.Drawing (resolveDrawing) where

import Control.Monad (mfilter, unless, when)
import Data.Bifunctor (first)
import Data.Char (isControl)
import Data.Foldable (fold)
import Data.Int (Int64)
import Data.List (nub)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text qualified as T
import Golem.Doc.Drawing qualified as D
import Golem.Eval.File.PdfProgram (resolvePdfProgram)
import Golem.Length (Unit (Pt), fromSp)
import Golem.Math.Syntax qualified as MS
import Golem.Project.Style.Types (GradientDef (..), PrintPaint (..), PrintPlate (..), Style (..), Swatch (..), swatchInput)
import Golem.Syntax (Diagnostic (..), Severity (Error), SrcSpan, diagnostic)

{- | The drawing, or its errors at the call: E06104 for a value it cannot
have, or those of the formulas of its labels, each with its source.
-}
resolveDrawing :: Style -> SrcSpan -> D.DeclaredDrawing -> Either [Diagnostic] D.ResolvedDrawing
resolveDrawing style sp declared = do
  resolved <- first (\why -> [diagnostic "E06104" Error sp why]) (resolved' declared)
  case nub (formulaErrors resolved) of
    [] -> Right (formulas resolved)
    ds -> Left ds
  where
    resolved' = \case
      D.PdfProgram width height alt ops -> resolvePdfProgram color gradient width height alt ops
      D.Drawing width height alt items -> do
        unless (positive width && positive height) (Left "レイアウト図版の幅と高さには範囲内の正のポイント値が必要です")
        D.Drawing width height alt <$> traverse item items
    macros = fst (MS.parseStyleMacros (stMathMacros style))
    item = \case
      D.Group matrix items' -> do
        unless (transformOk matrix) (Left "レイアウト図版の変換が不正です")
        D.Group matrix <$> traverse item items'
      D.Label st at parts -> do
        when (any (`Map.notMember` stFonts style) (D.lsFont st)) (Left ("[fonts] に役割の名前がありません: " <> fold (D.lsFont st)))
        unless (positive (D.lsSize st)) (Left "レイアウト図版のラベルの size には範囲内の正のポイント値が必要です")
        unless (coordinate (fst at) && coordinate (snd at)) (Left "レイアウト図版のラベルの座標が範囲の外にあります")
        when (or [T.any isControl t | D.LabelText t <- parts]) (Left "レイアウト図版のラベルの LabelText には改行、タブ、そのほかの制御文字を書けません")
        fill <- color (D.lsFill st)
        pure (D.Label st {D.lsFill = fill} at parts)
      D.Path fill stroke segs -> do
        unless (isJust fill || isJust stroke) (Left "レイアウト図版のパスには線か塗りが必要です")
        unless (pathOk (gradientOnly fill) segs) (Left "レイアウト図版のパスの形か座標が不正です")
        D.Path <$> traverse fillByName fill <*> traverse strokeByName stroke <*> pure segs
    fillByName = \case
      D.SolidFill name -> D.SolidFill <$> color name
      D.GradientFill name -> D.GradientFill <$> gradient name
    strokeByName (D.Stroke name width') = do
      unless (positive width') (Left "レイアウト図版の線幅には範囲内の正のポイント値が必要です")
      D.Stroke <$> color name <*> pure width'
    -- the plates and the overprint of the swatch go with it to the PDF (root ADR 0792)
    color name = case swatchInput style name of
      Just (Swatch c, paint) -> Right (D.Paint c (printInks <$> mfilter prints paint))
      Nothing -> Left ("スウォッチの名前がありません: " <> name)
    -- a process colour whose overprint keys say no is one without them
    prints (PrintPaint tints stroke fill _) = not (Map.null tints) || stroke || fill
    printInks (PrintPaint tints stroke fill mode) =
      D.PrintInks [(n, plateCmyk plate, tint) | (n, tint) <- Map.toAscList tints, Just plate <- [Map.lookup n (stPlates style)]] stroke fill mode
    gradient name = case Map.lookup name (stGradients style) of
      Nothing -> Left ("グラデーションの名前がありません: " <> name)
      Just (LinearGradient (a, b) stops) -> D.Axial (pt a) (pt b) <$> traverse stop (NonEmpty.toList stops)
      Just (RadialGradient c r stops) -> D.Concentric (pt c) (fromSp Pt r) <$> traverse stop (NonEmpty.toList stops)
    pt (x, y) = (fromSp Pt x, fromSp Pt y)
    stop (offset, name) = (offset,) <$> color name
    gradientOnly (Just D.GradientFill {}) = True
    gradientOnly _ = False

    -- the formulas of the labels, read as [math: …] is (root ADR 0808)
    read' = MS.parseMathWithDiags macros
    formulaErrors drawing =
      [ found {diagSpan = sp, diagRelated = [], diagMessage = diagMessage found <> "（図版のラベル「" <> source <> "」）"}
      | (_, parts) <- D.drawingLabels drawing,
        D.LabelMath source () <- parts,
        found <- map (MS.mathDiagnostic sp) (snd (read' source))
      ]
    formulas = \case
      D.PdfProgram width height alt ops -> D.PdfProgram width height alt ops
      D.Drawing width height alt items -> D.Drawing width height alt (map formulaItem items)
    formulaItem = \case
      D.Path fill stroke segs -> D.Path fill stroke segs
      D.Group matrix items -> D.Group matrix (map formulaItem items)
      D.Label st at parts -> D.Label st at (map formulaPart parts)
    formulaPart = \case
      D.LabelText t -> D.LabelText t
      D.LabelMath source () -> D.LabelMath source (MS.nodesToMathExpr (fst (read' source)))

coordinate :: Rational -> Bool
coordinate x = abs x <= toRational (maxBound :: Int64) / 65536

positive :: Rational -> Bool
positive x = x * 65536 >= 1 && coordinate x

transformOk :: D.Transform -> Bool
transformOk = \case
  D.Matrix a b c d e f -> a * d /= b * c && all coordinate [a, b, c, d, e, f]
  D.Translate x y -> all coordinate [x, y]
  D.Rotate a x y -> all coordinate [a, x, y]

-- A subpath starts with its move, contains at least a line or a curve,
-- and may close. A gradient needs every subpath to close.
pathOk :: Bool -> [D.Segment] -> Bool
pathOk needsClose segs = not (null segs) && subpaths segs
  where
    point (x, y) = coordinate x && coordinate y
    subpaths [] = True
    subpaths (D.MoveTo p : rest) = point p && open False rest
    subpaths _ = False
    open _ (D.LineTo p : rest) = point p && open True rest
    open _ (D.CurveTo a b c : rest) = all point [a, b, c] && open True rest
    open have (D.ClosePath : rest) = have && subpaths rest
    open have rest = have && not needsClose && subpaths rest
