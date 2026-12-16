{- | Glyph widths, vertical metrics, and placement checks for G09114 (root ADR 0676).
Compares pre-subset font metrics (including composite/gaiji expectations)
against PDF W, DW, W2, and DW2 after rounding to 1/1000 em at 6 decimals.
-}
module Golem.Preflight.FontMetrics
  ( fontMetrics,
    roundMetric6,
  )
where

import Data.Bifunctor (bimap)
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Pdf (Obj, ObjOf (..))
import Golem.Preflight.FontSubset (Finding (..), PageFontUsage (..), PdfFontDict (..), PdfState (..), aggregateFindingsWith, collectPdfFontState, fieldOf, hexCode, numOf, sortNub)
import Golem.Preflight.FontTables (Verification (..))
import Golem.Preflight.Rules (Level (..), Rules (..))
import Golem.Preflight.View (ExpectedGlyph (..), FontExpectation (..), View (..))
import Golem.Syntax
import Golem.Syntax.Text (tshow)

-- | Round a rational metric in 1/1000 em to at most 6 decimals (half to even), matching Golem.Pdf.Writer.metricObj.
roundMetric6 :: Rational -> Rational
roundMetric6 r
  | denominator r == 1 = r
  | otherwise = round (r * 1000000) % 1000000

-- | G09114: verify glyph widths and vertical metrics against PDF W/DW/W2/DW2 (root ADR 0676).
fontMetrics :: Rules -> View -> [Diagnostic]
fontMetrics r v = case severity (ruFontMetrics r) of
  Nothing -> []
  Just sev ->
    let sp = vwStyleSpan v
     in case collectPdfFontState (vwPdf v) of
          Left reason ->
            [ (diagnostic "G09114" sev sp ("フォントの寸法を確かめられません（" <> reason <> "）"))
                { diagFacts =
                    [ ("verification", FactText "unchecked"),
                      ("stage", FactText "pdf"),
                      ("reason", FactText reason)
                    ]
                }
            ]
          Right st ->
            let byName = Map.fromList [(pfdBaseFont fd, fd) | fd <- Map.elems (psFonts st)]
                finds = concatMap (checkFontMetrics sev sp st byName) (vwFontExpectations v)
             in aggregateFindingsWith "G09114" "フォントの寸法を確かめられません: " "フォントの寸法が一致しません: " finds
  where
    severity = \case
      LevelError -> Just Error
      LevelWarning -> Just Warning
      LevelOff -> Nothing

checkFontMetrics :: Severity -> SrcSpan -> PdfState -> Map.Map Text PdfFontDict -> FontExpectation -> [Finding]
checkFontMetrics sev sp st byName fe =
  let evidenceFinds =
        [ Finding sev sp Unchecked "composite" (feFontName fe) (nonEmpty (feSourceSha256 fe)) (Just (feFaceIndex fe)) Nothing Nothing [] Nothing Nothing Nothing Nothing Nothing "合成フォントまたは外字の元の根拠がありません"
        | feIsComposite fe && not (feHasEvidence fe)
        ]
      pdfCheck = case Map.lookup (feFontName fe) byName of
        Nothing -> []
        Just fd ->
          let usages = Map.findWithDefault [] (pfdObjNum fd) (psUsage st)
              pages = sortNub [pfuPage u | u <- usages]
              objs = psObjects st
              cidDict = pfdCidDict fd
              dw = fromMaybe 1000 (cidDict >>= fieldOf objs "DW" >>= numOf)
              wMap = maybe Map.empty (parseW objs) (cidDict >>= fieldOf objs "W")
              (vyDef, w1Def) = case cidDict >>= fieldOf objs "DW2" of
                Just (OArr [vyObj, w1Obj]) -> (fromMaybe 880 (numOf vyObj), fromMaybe (-1000) (numOf w1Obj))
                _ -> (880, -1000)
              w2Map = maybe Map.empty (parseW2 objs) (cidDict >>= fieldOf objs "W2")
              finding stage reason tbl cid gid e a =
                Finding sev (egSpanOr sp) Violation stage (feFontName fe) (nonEmpty (feSourceSha256 fe)) (Just (feFaceIndex fe)) (Just tbl) (pfdCidObjNum fd) pages (Just (hexCode cid)) (Just cid) (Just gid) (Just e) (Just a) reason
              checkGlyph g =
                let cid = egSubsetGid g
                    gid = egOriginalGid g
                    expW = roundMetric6 (egAdvance g)
                    actW = roundMetric6 (Map.findWithDefault dw cid wMap)
                    wFind =
                      [ finding "metrics-w" "横の送り幅 (W/DW) が期待値と一致しません" "W" cid gid (formatMetric expW) (formatMetric actW)
                      | expW /= actW
                      ]
                    w2Finds =
                      if not (feVertical fe)
                        then []
                        else
                          let (actW1, actVx, actVy) = Map.findWithDefault (w1Def, 500, vyDef) cid w2Map
                              expW1 = roundMetric6 (egVerticalAdvance g)
                              (expVx, expVy) = bimap roundMetric6 roundMetric6 (egOrigin g)
                           in [ finding "metrics-w2" "縦の送り (W2/DW2) が期待値と一致しません" "W2" cid gid (formatMetric expW1) (formatMetric (roundMetric6 actW1))
                              | expW1 /= roundMetric6 actW1
                              ]
                                <> [ finding "metrics-w2" "縦の原点 X (W2) が期待値と一致しません" "W2" cid gid (formatMetric expVx) (formatMetric (roundMetric6 actVx))
                                   | expVx /= roundMetric6 actVx
                                   ]
                                <> [ finding "metrics-w2" "縦の原点 Y (W2/DW2) が期待値と一致しません" "W2" cid gid (formatMetric expVy) (formatMetric (roundMetric6 actVy))
                                   | expVy /= roundMetric6 actVy
                                   ]
                 in wFind <> w2Finds
              egSpanOr s = s
           in concatMap checkGlyph (feGlyphs fe)
   in evidenceFinds <> pdfCheck
  where
    nonEmpty t = if T.null t then Nothing else Just t

parseW :: IntMap.IntMap Obj -> Obj -> Map.Map Int Rational
parseW _ (OArr xs) = go xs Map.empty
  where
    go (OInt c : OArr ws : rest) m =
      let pairs = [(fromIntegral c + i, w) | (i, wObj) <- zip [0 ..] ws, Just w <- [numOf wObj]]
       in go rest (Map.union (Map.fromList pairs) m)
    go (OInt c1 : OInt c2 : wObj : rest) m
      | Just w <- numOf wObj,
        c2 >= c1 =
          let pairs = [(fromIntegral c, w) | c <- [c1 .. c2]]
           in go rest (Map.union (Map.fromList pairs) m)
    go (_ : rest) m = go rest m
    go [] m = m
parseW _ _ = Map.empty

parseW2 :: IntMap.IntMap Obj -> Obj -> Map.Map Int (Rational, Rational, Rational)
parseW2 _ (OArr xs) = go xs Map.empty
  where
    go (OInt c : OArr vs : rest) m =
      let triplets = triples (fromIntegral c) vs
       in go rest (Map.union (Map.fromList triplets) m)
    go (OInt c1 : OInt c2 : w1Obj : vxObj : vyObj : rest) m
      | Just w1 <- numOf w1Obj,
        Just vx <- numOf vxObj,
        Just vy <- numOf vyObj,
        c2 >= c1 =
          let entries = [(fromIntegral c, (w1, vx, vy)) | c <- [c1 .. c2]]
           in go rest (Map.union (Map.fromList entries) m)
    go (_ : rest) m = go rest m
    go [] m = m
    triples cid (w1Obj : vxObj : vyObj : rest)
      | Just w1 <- numOf w1Obj,
        Just vx <- numOf vxObj,
        Just vy <- numOf vyObj =
          (cid, (w1, vx, vy)) : triples (cid + 1) rest
    triples _ _ = []
parseW2 _ _ = Map.empty

formatMetric :: Rational -> Text
formatMetric r
  | denominator r == 1 = tshow (numerator r)
  | otherwise = tshow (fromRational r :: Double)
