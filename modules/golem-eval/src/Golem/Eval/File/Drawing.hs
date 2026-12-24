{- | Validate a layout drawing returned by Emet and resolve its paint
against the styles visible at the call (root ADR 0579).
-}
module Golem.Eval.File.Drawing (resolveDrawing) where

import Control.Monad (mfilter, unless)
import Data.Int (Int64)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Golem.Doc.Drawing qualified as D
import Golem.Eval.File.PdfProgram (resolvePdfProgram)
import Golem.Length (Unit (Pt), fromSp)
import Golem.Project.Style.Types (GradientDef (..), PrintPaint (..), PrintPlate (..), Style (..), Swatch (..), swatchInput)

resolveDrawing :: Style -> D.DeclaredDrawing -> Either Text D.ResolvedDrawing
resolveDrawing style = \case
  D.PdfProgram width height alt ops -> resolvePdfProgram color gradient width height alt ops
  D.Drawing width height alt items -> do
    unless (positive width && positive height) (Left "レイアウト図版の幅と高さには範囲内の正のポイント値が必要です")
    D.Drawing width height alt <$> traverse item items
  where
    item = \case
      D.Group matrix items' -> do
        unless (transformOk matrix) (Left "レイアウト図版の変換が不正です")
        D.Group matrix <$> traverse item items'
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
