{- | Validate a layout drawing returned by Emet and resolve its paint
against the styles visible at the call (root ADR 0579).
-}
module Golem.Eval.File.Drawing (resolveDrawing) where

import Control.Monad (unless, when)
import Data.Int (Int64)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Golem.Doc.Drawing qualified as D
import Golem.Length (Unit (Pt), fromSp)
import Golem.Project.Style.Types (GradientDef (..), Style (..), Swatch (..))

resolveDrawing :: Style -> D.DeclaredDrawing -> Either Text D.ResolvedDrawing
resolveDrawing style = \case
  D.Drawing width height alt items -> do
    unless (positive width && positive height) (Left "レイアウト図版の幅と高さには範囲内の正のポイント値が必要です")
    D.Drawing width height alt <$> traverse item items
  D.Program width height alt ops -> do
    unless (positive width && positive height) (Left "PDF の描画命令の図版の幅と高さには範囲内の正のポイント値が必要です")
    programOk ops
    D.Program width height alt <$> traverse operator ops
  where
    operator = \case
      D.OpFillColor name -> D.OpFillColor <$> color name
      D.OpStrokeColor name -> D.OpStrokeColor <$> color name
      D.OpShade name -> D.OpShade <$> gradient name
      D.OpGroup t ops -> D.OpGroup t <$> traverse operator ops
      D.OpMoveTo p -> pure (D.OpMoveTo p)
      D.OpLineTo p -> pure (D.OpLineTo p)
      D.OpCurveTo a b c -> pure (D.OpCurveTo a b c)
      D.OpClosePath -> pure D.OpClosePath
      D.OpRectangle p w h -> pure (D.OpRectangle p w h)
      D.OpStroke -> pure D.OpStroke
      D.OpFill r -> pure (D.OpFill r)
      D.OpFillStroke r -> pure (D.OpFillStroke r)
      D.OpEndPath -> pure D.OpEndPath
      D.OpClip r -> pure (D.OpClip r)
      D.OpLineWidth w -> pure (D.OpLineWidth w)
      D.OpLineCap c -> pure (D.OpLineCap c)
      D.OpLineJoin j -> pure (D.OpLineJoin j)
      D.OpMiterLimit m -> pure (D.OpMiterLimit m)
      D.OpDash ds phase -> pure (D.OpDash ds phase)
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
    color name = case Map.lookup name (stSwatches style) of
      Just (Swatch c) -> Right c
      Nothing -> Left ("スウォッチの名前がありません: " <> name)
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

{- | The operands and the order of the PDF drawing operators (root ADR
0580): a path starts with m or re and ends with a painting or a clip, in
each group; nothing but the construction of the path comes between them.
-}
programOk :: [D.Operator color gradient] -> Either Text ()
programOk = go False
  where
    go open [] = when open (Left "PDF の描画命令のパスを描かずに終わっています")
    go open (op : rest) = case op of
      D.OpMoveTo p -> point p >> go True rest
      D.OpRectangle p w h -> point p >> number w >> number h >> go True rest
      D.OpLineTo p -> inPath >> point p >> go True rest
      D.OpCurveTo a b c -> inPath >> mapM_ point [a, b, c] >> go True rest
      D.OpClosePath -> inPath >> go True rest
      D.OpStroke -> painting
      D.OpFill _ -> painting
      D.OpFillStroke _ -> painting
      D.OpEndPath -> painting
      D.OpClip _ -> inPath >> go False rest
      D.OpGroup t ops -> outside >> mapM_ matrix t >> go False ops >> go False rest
      D.OpLineWidth w -> outside >> unless (positive w) (Left "PDF の描画命令の線幅には範囲内の正のポイント値が必要です") >> go False rest
      D.OpMiterLimit m -> outside >> unless (m >= 1 && coordinate m) (Left "PDF の描画命令のマイター比には 1 以上の値が必要です") >> go False rest
      D.OpDash ds phase -> do
        outside
        unless (all (\d -> d >= 0 && coordinate d) ds && (null ds || any (> 0) ds) && phase >= 0 && coordinate phase) (Left "PDF の描画命令の破線には 0 以上の長さと位相が必要で、長さのすべてを 0 にはできません")
        go False rest
      D.OpLineCap _ -> outside >> go False rest
      D.OpLineJoin _ -> outside >> go False rest
      D.OpFillColor _ -> outside >> go False rest
      D.OpStrokeColor _ -> outside >> go False rest
      D.OpShade _ -> outside >> go False rest
      where
        inPath = unless open (Left "PDF の描画命令のパスは m か re で始めます")
        outside = when open (Left "PDF の描画命令のパスの構築の途中には、パスの構築のほかの命令を書けません")
        painting = inPath >> go False rest
    point (x, y) = number x >> number y
    number x = unless (coordinate x) (Left "PDF の描画命令の値が範囲の外です")
    matrix t = unless (transformOk t) (Left "PDF の描画命令の変換が不正です")
