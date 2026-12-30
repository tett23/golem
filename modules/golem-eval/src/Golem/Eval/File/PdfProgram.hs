{- | Validation and swatch/gradient resolution for typed PDF operator programs
returned from Emet (root ADR 0580, root ADR 0813).
-}
module Golem.Eval.File.PdfProgram
  ( resolvePdfProgram,
  )
where

import Control.Monad (forM_, unless, when)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.Drawing qualified as D

data State = State
  { stDepth :: !Int,
    stHasPath :: !Bool
  }

resolvePdfProgram ::
  (Text -> Either Text D.Paint) ->
  (Text -> Either Text D.Shading) ->
  Rational ->
  Rational ->
  Text ->
  [D.PdfOp Text Text] ->
  Either Text (D.Drawing D.Paint D.Shading math)
resolvePdfProgram resolveSwatch resolveGradient width height alt ops = do
  when (width <= 0 || height <= 0) $
    Left "描画の幅と高さは正の数にします"
  (resolvedOps, finalSt) <- go (State 0 False) ops
  when (stDepth finalSt /= 0) $
    Left "PDF の q が Q で閉じられていません"
  when (stHasPath finalSt) $
    Left "PDF のパスが描画または n で終わっていません"
  Right (D.PdfProgram width height alt resolvedOps)
  where
    go st [] = Right ([], st)
    go st (op : rest) = do
      when (stHasPath st) $
        forM_ (outsidePath op) $ \name ->
          Left ("PDF の " <> name <> " をパスの途中に置けません")
      (op', st') <- step st op
      (rest', finalSt) <- go st' rest
      Right (op' : rest', finalSt)

    step st = \case
      D.PdfMove x y -> Right (D.PdfMove x y, st {stHasPath = True})
      D.PdfLine x y -> do
        requirePath "l" st
        Right (D.PdfLine x y, st)
      D.PdfCurve x1 y1 x2 y2 x3 y3 -> do
        requirePath "c" st
        Right (D.PdfCurve x1 y1 x2 y2 x3 y3, st)
      D.PdfClose -> do
        requirePath "h" st
        Right (D.PdfClose, st)
      D.PdfRect x y w h -> Right (D.PdfRect x y w h, st {stHasPath = True})
      D.PdfStroke -> do
        requirePath "S" st
        Right (D.PdfStroke, st {stHasPath = False})
      D.PdfFill -> do
        requirePath "f" st
        Right (D.PdfFill, st {stHasPath = False})
      D.PdfFillEvenOdd -> do
        requirePath "f*" st
        Right (D.PdfFillEvenOdd, st {stHasPath = False})
      D.PdfFillStroke -> do
        requirePath "B" st
        Right (D.PdfFillStroke, st {stHasPath = False})
      D.PdfFillStrokeEvenOdd -> do
        requirePath "B*" st
        Right (D.PdfFillStrokeEvenOdd, st {stHasPath = False})
      D.PdfEndPath -> Right (D.PdfEndPath, st {stHasPath = False})
      D.PdfClip -> do
        requirePath "W" st
        Right (D.PdfClip, st {stHasPath = False})
      D.PdfClipEvenOdd -> do
        requirePath "W*" st
        Right (D.PdfClipEvenOdd, st {stHasPath = False})
      D.PdfSaveState -> Right (D.PdfSaveState, st {stDepth = stDepth st + 1})
      D.PdfRestoreState -> do
        when (stDepth st <= 0) $
          Left "PDF の Q が q と対応していません"
        Right (D.PdfRestoreState, st {stDepth = stDepth st - 1})
      D.PdfConcatMatrix a b c d e f -> do
        when (a * d == b * c) $ Left "PDF の cm の行列は逆行列を持つものにします"
        Right (D.PdfConcatMatrix a b c d e f, st)
      D.PdfLineWidth w -> do
        when (w < 0) $ Left "PDF の線幅 w は 0 以上にします"
        Right (D.PdfLineWidth w, st)
      D.PdfLineCap c -> do
        unless (c `elem` [0, 1, 2]) $ Left "PDF の線端 J は 0、1、2 のいずれかにします"
        Right (D.PdfLineCap c, st)
      D.PdfLineJoin j -> do
        unless (j `elem` [0, 1, 2]) $ Left "PDF の角の接続 j は 0、1、2 のいずれかにします"
        Right (D.PdfLineJoin j, st)
      D.PdfMiterLimit m -> do
        when (m < 1) $ Left "PDF のマイター比 M は 1 以上にします"
        Right (D.PdfMiterLimit m, st)
      D.PdfDash ds off -> do
        when (any (< 0) ds || (not (null ds) && all (== 0) ds)) $
          Left "PDF の破線 d の配列が不正です"
        Right (D.PdfDash ds (dashPhase ds off), st)
      D.PdfFillColorSpace cs -> do
        cs' <- checkColorSpace cs
        Right (D.PdfFillColorSpace cs', st)
      D.PdfFillColor name -> do
        c <- resolveSwatch name
        Right (D.PdfFillColor c, st)
      D.PdfStrokeColorSpace cs -> do
        cs' <- checkColorSpace cs
        Right (D.PdfStrokeColorSpace cs', st)
      D.PdfStrokeColor name -> do
        c <- resolveSwatch name
        Right (D.PdfStrokeColor c, st)
      D.PdfShading name -> do
        g <- resolveGradient name
        Right (D.PdfShading g, st)

    requirePath opName st =
      unless (stHasPath st) $
        Left ("PDF の " <> opName <> " の前にパスがありません")

    checkColorSpace raw =
      let name = fromMaybe raw (T.stripPrefix "/" raw)
       in if name `elem` ["GolemSRGB", "DeviceCMYK", "DeviceRGB", "DeviceGray"]
            then Right name
            else Left ("PDF の未知の色空間です: " <> raw)
      where
        fromMaybe d Nothing = d
        fromMaybe _ (Just x) = x

{- | The operator name of an operation that may not stand between the start of
a path and the operation that ends it, and nothing for the operations of a
path (ISO 32000-1, 8.2, figure 9; root ADR 0813). Every constructor is
listed, so a new one does not compile without a decision.
-}
outsidePath :: D.PdfOp color gradient -> Maybe Text
outsidePath = \case
  D.PdfMove {} -> Nothing
  D.PdfLine {} -> Nothing
  D.PdfCurve {} -> Nothing
  D.PdfClose -> Nothing
  D.PdfRect {} -> Nothing
  D.PdfStroke -> Nothing
  D.PdfFill -> Nothing
  D.PdfFillEvenOdd -> Nothing
  D.PdfFillStroke -> Nothing
  D.PdfFillStrokeEvenOdd -> Nothing
  D.PdfEndPath -> Nothing
  D.PdfClip -> Nothing
  D.PdfClipEvenOdd -> Nothing
  D.PdfSaveState -> Just "q"
  D.PdfRestoreState -> Just "Q"
  D.PdfConcatMatrix {} -> Just "cm"
  D.PdfLineWidth {} -> Just "w"
  D.PdfLineCap {} -> Just "J"
  D.PdfLineJoin {} -> Just "j"
  D.PdfMiterLimit {} -> Just "M"
  D.PdfDash {} -> Just "d"
  D.PdfFillColorSpace {} -> Just "cs"
  D.PdfFillColor {} -> Just "sc"
  D.PdfStrokeColorSpace {} -> Just "CS"
  D.PdfStrokeColor {} -> Just "SC"
  D.PdfShading {} -> Just "sh"

{- | The phase of a dash, with a negative one raised by twice the sum of the
lengths the fewest times that make it not negative. A solid line has no
lengths, and its negative phase is 0 (root ADR 0813).
-}
dashPhase :: [Rational] -> Rational -> Rational
dashPhase ds off
  | off >= 0 = off
  | period == 0 = 0
  | otherwise = off + period * fromInteger (ceiling (negate off / period))
  where
    period = 2 * sum ds
